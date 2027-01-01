#!/usr/bin/env bash
# shellcheck shell=bash
# Core-specific part of guest.sh (which loads this file): which nodes take a
# guest, and where a guest's traffic comes from with Xray.
#
# Xray counts every user by itself (the Stats API, keyed "NODE:USER"), and
# user_limits.sh already moves those counters into its ledger with running
# totals. A guest's numbers are the totals of its users on every node plus
# what Xray has counted since the last collection. Deleting a node takes its
# share of the totals away; the panel then waits until the numbers pass the
# highest it has seen before it counts again.

# Protocols where one more user leaves the existing credentials as they are.
# shellcheck disable=SC2034
SBM_GUEST_JQ_OK='
  def guest_ok:
    (.protocol|IN("vless","vmess","trojan","hysteria2","vmess-ws-cf","vless-ws-cf"))
    or (.protocol=="shadowsocks" and (.credential_mode // "legacy")=="multi");
  # Behind Cloudflare (tunnel_node_supported).
  def guest_cf: (.protocol|endswith("-cf")) or .cloudflare==true;
  # Shadowsocks 2022 with AES can hold several users once it has a server key.
  def guest_ready:
    if .protocol=="shadowsocks" and .enabled==true and (.credential_mode // "legacy")=="legacy"
      and ((.method // "")|startswith("2022-blake3-aes-")) then .credential_mode="multi" else . end;
'

# Before the list is applied (the lock is held): the ledger gets a mark that
# tells the panel when the totals started again.
guest_engine_prepare() {
  local candidate=$1
  [[ $(jq '(.guests // [])|length' "$candidate") != 0 ]] || return 0
  user_usage_update_unlocked '.guest_epoch //= $epoch' --arg epoch "$(random_hex 8)" \
    || log_warn '用户流量账本不可写，这台机器上的分享用户暂不计流量。'
}

# After the list changed: forget the totals of guests that are gone.
guest_engine_after() {
  [[ -s "$SBM_USER_USAGE" ]] || return 0
  user_usage_update_unlocked '
    ([($state[0].guests // [])[].id]) as $ids
    | .users |= with_entries(select((.key|capture(":guest-(?<id>[a-z0-9]+)$").id // null) as $g | $g==null or ($ids|index($g))!=null))
    | if ($ids|length)==0 then del(.guest_epoch) else . end
  ' --slurpfile state "$SBM_STATE"
}

# Addresses a guest may not come from: rules put before all others.
guest_engine_rules() {
  jq -c '[(.guests // [])[] | select(.enabled==true and ((.blocked // [])|length)>0)
    | {type:"field",user:["regexp:[:@]guest-"+.id+"$"],source:.blocked,outboundTag:"block"}]' "$1"
}

# {ID: [address, …]} of the guests connected at this moment.
guest_engine_ips() {
  local key ips map='{}' online
  if [[ $EUID -ne 0 ]] || ! user_limits_xray_ready; then printf '{}\n'; return 0; fi
  # Who is connected at all, in one call: "user>>>NODE:USER>>>online".
  online=$(user_limits_xray_api statsgetallonlineusers) || online=unknown
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    [[ "$online" == unknown || "$online" == *">>>$key>>>"* || "$online" == *">>>${key/:/@}>>>"* ]] || continue
    ips=$(user_limits_online_ips "$key")
    [[ "$ips" != '[]' ]] || continue
    map=$(jq -c --arg id "${key##*:guest-}" --argjson ips "$ips" '.[$id]=(((.[$id] // []) + $ips)|unique)' <<<"$map") || return 1
  done < <(jq -r '.nodes[]? | select(.enabled==true) | .id as $n | .users[] | select(.enabled==true and (.id|startswith("guest-"))) | "\($n):\(.id)"' "$SBM_STATE")
  printf '%s\n' "$map"
}

guest_engine_uninstall() { return 0; }

# Xray keeps its counters in memory. Each time the panel asks, they are moved
# into the ledger if nobody else holds the lock, so that a crash or a reboot
# loses a minute of counting at most.
guest_engine_collect() {
  [[ $EUID -eq 0 && $(jq '(.guests // [])|length' "$SBM_STATE" 2>/dev/null) != 0 ]] || return 0
  ensure_runtime_dirs
  (
    exec 9>"$SBM_LOCK"
    flock -n 9 || exit 0
    user_usage_collect_unlocked || true
  ) || true
}

# What guest.sh reports. The ledger is read before Xray so that a collection
# running in between can only make this answer too small, never too large.
guest_engine_usage() {
  local stored='{"epoch":"","users":{}}' live='{}' output metered=false
  guest_engine_collect
  if [[ -s "$SBM_USER_USAGE" ]] && user_usage_validate "$SBM_USER_USAGE"; then
    stored=$(jq -c '{epoch:(.guest_epoch // ""), users:(.users | with_entries(select(.key|test(":guest-[a-z0-9]+$"))))}' "$SBM_USER_USAGE") || return 1
  fi
  if [[ $EUID -eq 0 ]] && user_limits_xray_ready; then
    [[ $(jq -r '.epoch' <<<"$stored") == '' ]] || metered=true
    if output=$(user_limits_xray_api statsquery -pattern 'user>>>'); then
      live=$(jq -c '
        [(.stat // [])[] | (.name|split(">>>")) as $p
          | select(($p|length)==4 and $p[0]=="user" and $p[2]=="traffic" and ($p[1]|test("[:@]guest-[a-z0-9]+$")))
          | {id:($p[1]|capture("[:@]guest-(?<id>[a-z0-9]+)$").id), dir:$p[3], value:((.value // 0)|tonumber)}]
        | group_by(.id) | map({key:.[0].id, value:{
            upload_bytes:([.[]|select(.dir=="uplink").value]|add // 0),
            download_bytes:([.[]|select(.dir=="downlink").value]|add // 0)}}) | from_entries' <<<"$output" 2>/dev/null) || live='{}'
      [[ -n "$live" ]] || live='{}'
    fi
  fi
  jq -nc --argjson stored "$stored" --argjson live "$live" --argjson metered "$metered" '
    ([$stored.users | to_entries[] | {id:(.key|capture(":guest-(?<id>[a-z0-9]+)$").id),
        up:(.value.total_upload_bytes // 0), down:(.value.total_download_bytes // 0)}]
      | group_by(.id) | map({key:.[0].id, value:{upload_bytes:(map(.up)|add), download_bytes:(map(.down)|add)}}) | from_entries) as $ledger
    | {epoch:$stored.epoch, metered:$metered,
       guests:([($ledger|keys[]), ($live|keys[])] | unique | map({key:., value:{
         upload_bytes:(($ledger[.].upload_bytes // 0) + ($live[.].upload_bytes // 0)),
         download_bytes:(($ledger[.].download_bytes // 0) + ($live[.].download_bytes // 0))}}) | from_entries)}'
}
