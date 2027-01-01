#!/usr/bin/env bash
# shellcheck shell=bash

# Outbound settings in the shape current Xray accepts. 26.12.22 dropped the
# nested settings.vnext / settings.servers and moved Mux from the outbound to
# settings.multiplex; imported JSON and older state may still use the former.
# xray_mux writes both spellings, so the same profile works in older clients.
XRAY_OUTBOUND_JQ='
  def xray_flat:
    def lift($k): .settings[$k][0] as $e |
      .settings=((.settings|del(.[$k])) + ($e.users[0] // {}) + ($e|del(.users)|with_entries(select(.value!=null))));
    def single($k): (.settings[$k]|type)=="array" and (.settings[$k]|length)==1 and
      ((.settings[$k][0]|type)=="object") and ((.settings[$k][0].users // [])|type)=="array" and ((.settings[$k][0].users // [])|length)<=1;
    if (.settings|type)!="object" then .
    elif ((.protocol // "vless")|IN("vless","vmess")) and single("vnext") then lift("vnext")
    elif ((.protocol // "vless")|IN("trojan","shadowsocks","socks","http")) and single("servers") then lift("servers")
    else . end;
  def xray_mux:
    if ((.protocol // "")|IN("vless","vmess")|not) or (.settings|type)!="object" then .
    elif ((.settings.multiplex // {})|length)>0 then .settings.multiplex as $m |
      .mux={enabled:true,concurrency:(if ($m.maxInnerConns // 0)==0 then -1 else $m.maxInnerConns end),
        xudpConcurrency:($m.xudpMaxInnerConns // 0),xudpProxyUDP443:($m.xudpProxyUDP443 // "reject")}
    elif (.mux|type)=="object" and .mux.enabled==true then .mux as $m |
      .settings.multiplex=({maxInnerConns:(($m.concurrency // 0) | if .==0 then 8 elif .<0 then 0 else . end),
        xudpMaxInnerConns:([$m.xudpConcurrency // 0,0]|max)}
        + (if ($m.xudpProxyUDP443 // "")=="" then {} else {xudpProxyUDP443:$m.xudpProxyUDP443} end))
    else . end;
'

xray_arch() {
  case "$(uname -m)" in
    x86_64|amd64) printf '64\n' ;;
    aarch64|arm64) printf 'arm64-v8a\n' ;;
    armv7l|armv7|armhf) printf 'arm32-v7a\n' ;;
    i386|i486|i586|i686) printf '32\n' ;;
    *) die "Xray 暂不支持的 CPU 架构：$(uname -m)" ;;
  esac
}

xray_release_json() {
  local version=${1:-latest}
  if [[ "$version" == latest ]]; then github_api 'https://api.github.com/repos/XTLS/Xray-core/releases/latest'
  else github_api "https://api.github.com/repos/XTLS/Xray-core/releases/tags/v${version#v}"; fi
}

xray_current_version() {
  local output
  [[ -x "$SBM_XRAY_BIN" ]] || return 0
  output=$("$SBM_XRAY_BIN" version 2>/dev/null) || return 1
  [[ "$output" =~ Xray[[:space:]]+([0-9]{2,4}\.[0-9]+\.[0-9]+) ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}

xray_asset_name() {
  case "$2" in
    64|32|arm64-v8a|arm32-v7a) printf 'Xray-linux-%s.zip\n' "$2" ;;
    *) return 1 ;;
  esac
}

xray_download_version() (
  local requested=${1:-latest} arch json version name url digest expected work target size
  dependency_require_feature xray >&2 || return 1
  arch=$(xray_arch) || return 1
  json=$(xray_release_json "$requested") || { log_error '无法获取 Xray 官方 Release。'; return 1; }
  version=$(jq -r '.tag_name // empty | ltrimstr("v")' <<<"$json") || return 1
  [[ "$version" =~ ^[0-9]{2,4}\.[0-9]+\.[0-9]+$ ]] || { log_error "无效 Xray 版本：$version"; return 1; }
  name=$(xray_asset_name "$version" "$arch") || return 1
  url=$(jq -r --arg n "$name" 'first(.assets[] | select(.name==$n) | .browser_download_url) // empty' <<<"$json") || return 1
  digest=$(jq -r --arg n "$name" 'first(.assets[] | select(.name==$n) | .digest) // empty' <<<"$json") || return 1
  [[ "$url" == "https://github.com/XTLS/Xray-core/releases/download/"* ]] || { log_error '缺少官方 Xray 下载地址。'; return 1; }
  target="$SBM_CORE_DIR/xray/$version/xray"
  if [[ -x "$target" ]]; then
    "$target" version >/dev/null 2>&1 || return 1
    printf '%s\n' "$target"
    return 0
  fi
  mkdir -p "$SBM_CACHE" "$SBM_CORE_DIR/xray" || return 1
  size=$(jq -r --arg n "$name" 'first(.assets[] | select(.name==$n) | .size) // 0' <<<"$json") || return 1
  [[ "$size" =~ ^[1-9][0-9]*$ ]] || return 1
  core_check_free_space "$SBM_CACHE" "$((size + 40000000))" || return 1
  core_check_free_space "$SBM_CORE_DIR" 40000000 || return 1
  work=$(mktemp -d "$SBM_CACHE/xray.XXXXXX") || return 1
  trap 'rm -rf -- "$work"; rm -f -- "$target.new"' EXIT
  download_file_with_retries "$url" "$work/core.zip" "Xray $version" 5 || return 1
  if [[ "$digest" != sha256:* ]]; then
    url=$(jq -r --arg n "$name.dgst" 'first(.assets[] | select(.name==$n) | .browser_download_url) // empty' <<<"$json") || return 1
    [[ "$url" == "https://github.com/XTLS/Xray-core/releases/download/"* ]] || { log_error 'Xray Release 缺少 SHA-256 摘要。'; return 1; }
    download_file_with_retries "$url" "$work/digest" 'Xray 摘要' 5 || return 1
    expected=$(awk -F= '/^SHA2?-256=/{gsub(/[[:space:]]/, "", $2); print tolower($2); exit}' "$work/digest") || return 1
    [[ "$expected" =~ ^[a-f0-9]{64}$ ]] || { log_error 'Xray SHA-256 摘要无效。'; return 1; }
    digest="sha256:$expected"
  fi
  verify_asset_digest "$work/core.zip" "$digest" || { log_error 'Xray 下载摘要不匹配。'; return 1; }
  # Routing is generated locally; the large geoip/geosite databases are unused.
  install -d -m 0755 "$SBM_CORE_DIR/xray/$version" || return 1
  unzip -p "$work/core.zip" xray >"$target.new" || return 1
  chmod 0755 "$target.new" || return 1
  "$target.new" version >/dev/null 2>&1 || { log_error 'Xray 无法在当前架构运行。'; return 1; }
  mv -f "$target.new" "$target" || return 1
  ensure_program_permissions || return 1
  artifact_record xray "$version" "https://github.com/XTLS/Xray-core/releases/download/v$version/$name" "$digest" "$target" >&2 || return 1
  printf '%s\n' "$target"
)

xray_prune_versions() {
  local active directory
  [[ -d "$SBM_CORE_DIR/xray" ]] || return 0
  # A failed recovery may still need the previous executable until repaired.
  [[ -z $(find "$SBM_BACKUPS" -name .recovery-pending -print -quit 2>/dev/null) ]] || return 0
  active=$(readlink -f "$SBM_XRAY_BIN" 2>/dev/null || true)
  [[ "$active" == "$SBM_CORE_DIR/xray/"* ]] || return 0
  # Only the active build is kept; an update removes the old one once the new
  # build runs (a failed update switches back before this is reached).
  for directory in "$SBM_CORE_DIR/xray"/*; do
    [[ -d "$directory" && ! -L "$directory" ]] || continue
    [[ "$active" == "$directory/xray" ]] || rm -rf -- "$directory" || return 1
  done
}

xray_node_override() {
  jq -c --arg direction "$2" '(.xray // {})[$direction] // {}' <<<"$1"
}

xray_apply_override() {
  local rendered=$1 override=$2
  jq -e 'type=="object" and (.settings==null or (.settings|type)=="object") and (.streamSettings==null or (.streamSettings|type)=="object")' <<<"$override" >/dev/null || {
    log_error 'Xray 扩展及 settings/streamSettings 必须是 JSON 对象。'; return 1;
  }
  jq --argjson override "$override" '
    . as $base | . * ($override
      | if .settings==null then del(.settings) else . end
      | if .streamSettings==null then del(.streamSettings) else . end
      | del(.protocol,.tag,.listen,.port,.settings.clients,.settings.accounts,.settings.password))
    | .protocol=$base.protocol | .tag=$base.tag | .listen=$base.listen | .port=$base.port
    | .settings=((.settings // {})
        + (if $base.settings.clients!=null then {clients:$base.settings.clients} else {} end)
        + (if $base.settings.accounts!=null then {accounts:$base.settings.accounts} else {} end)
        + (if $base.settings.password!=null then {password:$base.settings.password} else {} end))
  ' <<<"$rendered"
}

# Per-protocol Xray inbounds. Client `email` is "<node>:<user>" for every
# protocol so the Stats API and per-user limits work uniformly.
xray_tls_settings() {
  local domain=$1 alpn=${2:-}
  jq -n --arg cert "$SBM_CERTS/$domain/fullchain.pem" --arg key "$SBM_CERTS/$domain/key.pem" --arg alpn "$alpn" \
    '{security:"tls",tlsSettings:({certificates:[{certificateFile:$cert,keyFile:$key}]}
      + (if $alpn=="" then {} else {alpn:($alpn|split(","))} end))}'
}

xray_protocol_inbound() {
  local node=$1 credentials=$2 secret=$3 id protocol base clients domain mode
  id=$(jq -r '.id' <<<"$node"); protocol=$(jq -r '.protocol' <<<"$node"); domain=$(jq -r '.domain // ""' <<<"$node")
  base=$(jq -n --arg tag "in-$id" --arg listen "$(jq -r '.listen // "::"' <<<"$node")" --argjson port "$(jq -r '.port' <<<"$node")" \
    '{tag:$tag,listen:$listen,port:$port}') || return 1
  case "$protocol" in
    vmess)
      clients=$(jq --arg n "$id" '[.[] | {id:.uuid,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" '. + {protocol:"vmess",settings:{clients:$c}}' <<<"$base";;
    vmess-ws-cf)
      clients=$(jq --arg n "$id" '[.[] | {id:.uuid,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --arg path "$(jq -r '.ws_path' <<<"$node")" \
        '. + {protocol:"vmess",settings:{clients:$c},streamSettings:{network:"ws",wsSettings:{path:$path}}}' <<<"$base";;
    vless-ws-cf)
      clients=$(jq --arg n "$id" '[.[] | {id:.uuid,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --arg path "$(jq -r '.ws_path' <<<"$node")" \
        '. + {protocol:"vless",settings:{clients:$c,decryption:"none"},streamSettings:{network:"ws",wsSettings:{path:$path}}}' <<<"$base";;
    trojan)
      clients=$(jq --arg n "$id" '[.[] | {password,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --argjson tls "$(xray_tls_settings "$domain")" \
        '. + {protocol:"trojan",settings:{clients:$c},streamSettings:({network:"raw"}+$tls)}' <<<"$base";;
    shadowsocks)
      mode=$(jq -r '.credential_mode // "legacy"' <<<"$node")
      if [[ $(jq -r '.method' <<<"$node") != 2022-* ]]; then
        # Classic AEAD: every client carries its own method and password.
        clients=$(jq --arg n "$id" --arg method "$(jq -r '.method' <<<"$node")" '[.[] | {method:$method,password,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
        jq --argjson c "$clients" \
          --arg network "$(jq -r 'if (.network // "tcp")=="udp" then "udp" else "tcp,udp" end' <<<"$node")" \
          '. + {protocol:"shadowsocks",settings:{clients:$c,network:$network}}' <<<"$base"
      elif [[ "$mode" == multi ]]; then
        clients=$(jq --arg n "$id" '[.[] | {password,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
        jq --argjson c "$clients" --arg method "$(jq -r '.method' <<<"$node")" --arg psk "$(jq -r '.server_password' <<<"$secret")" \
          --arg network "$(jq -r 'if (.network // "tcp")=="udp" then "udp" elif (.network // "tcp")=="tcp" then "tcp,udp" else .network end' <<<"$node")" \
          '. + {protocol:"shadowsocks",settings:{method:$method,password:$psk,clients:$c,network:$network}}' <<<"$base"
      else
        jq --arg n "$id" --argjson u "$(jq -c '.[0]' <<<"$credentials")" --arg method "$(jq -r '.method' <<<"$node")" \
          --arg network "$(jq -r 'if (.network // "tcp")=="udp" then "udp" else "tcp,udp" end' <<<"$node")" \
          '. + {protocol:"shadowsocks",settings:{method:$method,password:$u.password,email:($n+":"+$u.id),level:0,network:$network}}' <<<"$base"
      fi;;
    hysteria2)
      if [[ $(jq -r '.obfs.type // ""' <<<"$node") == salamander && -z $(jq -r '.obfs_password // ""' <<<"$secret") ]]; then
        log_error "Hysteria2 节点 $id 启用了 Salamander 但缺少混淆密码；请重新执行 xm node set $id --obfs salamander。"; return 1
      fi
      clients=$(jq --arg n "$id" '[.[] | {auth:.password,email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --argjson tls "$(xray_tls_settings "$domain" h3)" --arg obfs "$(jq -r '.obfs.type // ""' <<<"$node")" \
        --arg obfs_password "$(jq -r '.obfs_password // ""' <<<"$secret")" --arg masquerade "$(jq -r '.masquerade // ""' <<<"$node")" '
        . + {protocol:"hysteria",settings:{version:2,clients:$c},
             streamSettings:({network:"hysteria",hysteriaSettings:({version:2}
               + (if $masquerade=="" then {} else {masquerade:{type:"proxy",url:$masquerade,rewriteHost:true}} end))} + $tls
               + (if $obfs=="salamander" then {finalmask:{udp:[{type:"salamander",settings:{password:$obfs_password}}]}} else {} end))}' <<<"$base";;
    socks|mixed)
      clients=$(jq '[.[] | {user:.username,pass:.password}]' <<<"$credentials") || return 1
      jq --argjson a "$clients" '. + {protocol:"socks",settings:{auth:"password",accounts:$a,udp:true}}' <<<"$base";;
    http)
      clients=$(jq '[.[] | {user:.username,pass:.password}]' <<<"$credentials") || return 1
      jq --argjson a "$clients" '. + {protocol:"http",settings:{accounts:$a}}' <<<"$base";;
    masque)
      # MASQUE rejects ":" in emails; "@" is outside the id charset, and the
      # Stats collector maps it back to "<node>:<user>".
      clients=$(jq --arg n "$id" '[.[] | {pass:.password,email:($n+"@"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --argjson tls "$(xray_tls_settings "$domain" h3)" --arg subnet "$(jq -r '.subnet' <<<"$node")" --argjson mtu "$(jq -r '.mtu // 1280' <<<"$node")" \
        '. + {protocol:"masque",settings:{address:[($subnet|sub("\\.0/24$";".1/24"))],mtu:$mtu,users:$c},
              streamSettings:({network:"masque",masqueSettings:{path:"/.well-known/masque/ip/*/*/"}} + $tls)}' <<<"$base";;
    wireguard)
      # Userspace stack only: never create a host interface or routes.
      clients=$(jq --arg n "$id" '[.[] | {publicKey:.public_key,allowedIPs:[.address+"/32"],email:($n+":"+.id),level:0}]' <<<"$credentials") || return 1
      jq --argjson c "$clients" --arg sk "$(jq -r '.private_key' <<<"$secret")" --argjson mtu "$(jq -r '.mtu // 1420' <<<"$node")" \
        '. + {protocol:"wireguard",settings:{secretKey:$sk,mtu:$mtu,noKernelTun:true,peers:$c}}' <<<"$base";;
    tunnel)
      jq --argjson n "$node" '. + {protocol:"tunnel",settings:{address:$n.target_address,port:$n.target_port,network:$n.network,followRedirect:($n.follow_redirect // false)}}' <<<"$base";;
    *) log_error "Xray 不支持此协议：$protocol"; return 1;;
  esac
}

# Protocols whose transport and security are fully configurable (3x-ui
# parity): VLESS, generic VMess, Trojan and Shadowsocks share one stream
# builder; Hysteria, SOCKS/HTTP and the CF-tunnel VMess keep fixed streams.
xray_stream_protocol() { [[ "$1" =~ ^(vless|vmess|trojan|shadowsocks)$ ]]; }

xray_node_security() {
  jq -r 'if .security!=null then .security elif .protocol=="trojan" then "tls" else "none" end' <<<"$1"
}

# An XHTTP node behind Cloudflare serves cloudflared over TLS with HTTP/2 on
# loopback. The certificate is self-signed and only ever seen by cloudflared
# (noTLSVerify); clients keep getting Cloudflare's certificate.
xray_cf_origin_tls() {
  local node=$1 inbound=$2 file="$SBM_SECRETS/cf-origin-cert.json"
  tunnel_node_origin_h2 "$node" || { printf '%s\n' "$inbound"; return 0; }
  if ! jq -e '.certificate and .key' "$file" >/dev/null 2>&1; then
    [[ -x "$SBM_XRAY_BIN" ]] || { log_error '生成回源证书需要 Xray。'; return 1; }
    (umask 077; "$SBM_XRAY_BIN" tls cert --domain=localhost --expire=87600h >"$file.$" && jq -e '.certificate and .key' "$file.$" >/dev/null && mv -f "$file.$" "$file") || { rm -f "$file.$"; log_error '回源证书生成失败。'; return 1; }
  fi
  jq -c --slurpfile c "$file" '.streamSettings.security="tls" | .streamSettings.tlsSettings={alpn:["h2"],certificates:[$c[0]]}' <<<"$inbound"
}

xray_inbound_for_node() {
  local node=$1 credentials=$2 secret=$3 id domain rendered users security flow target protocol
  protocol=$(jq -r '.protocol' <<<"$node")
  if ! xray_stream_protocol "$protocol"; then
    rendered=$(xray_protocol_inbound "$node" "$credentials" "$secret") || return 1
    xray_apply_override "$rendered" "$(xray_node_override "$node" inbound)"
    return $?
  fi
  id=$(jq -r '.id' <<<"$node"); domain=$(jq -r '.domain // ""' <<<"$node")
  flow=$(jq -r '.flow // ""' <<<"$node"); security=$(xray_node_security "$node")
  if [[ "$protocol" == vless ]]; then
    # email is the per-user Stats API key; keep it unique across nodes.
    users=$(jq --arg flow "$flow" --arg node "$id" '[.[] | {id:.uuid,email:($node+":"+.id),level:0} + (if $flow=="" then {} else {flow:$flow} end)]' <<<"$credentials") || return 1
    rendered=$(jq -n --arg tag "in-$id" --arg listen "$(jq -r '.listen // "::"' <<<"$node")" \
      --argjson port "$(jq -r '.port' <<<"$node")" --argjson clients "$users" \
      '{tag:$tag,listen:$listen,port:$port,protocol:"vless",settings:{clients:$clients,decryption:"none"},streamSettings:{network:"raw"}}') || return 1
  else
    # Reuse the protocol settings, then rebuild the stream generically.
    rendered=$(xray_protocol_inbound "$node" "$credentials" "$secret" | jq '.streamSettings={network:"raw"}') || return 1
  fi
  if [[ "$security" == reality ]]; then
    target=$(format_hostport "$(jq -r '.handshake_server' <<<"$node")" "$(jq -r '.handshake_port' <<<"$node")") || return 1
    # Other local websites behind the same REALITY target are valid SNIs too.
    rendered=$(jq --arg target "$target" --arg server_name "$domain" --argjson extra "$(jq -c '.reality_server_names // []' <<<"$node")" \
      --arg private "$(jq -r '.reality_private_key' <<<"$secret")" --arg short_id "$(jq -r '.reality_short_id' <<<"$secret")" \
      --argjson xver "$(jq -c '.reality_xver // 0' <<<"$node")" \
      '.streamSettings += {security:"reality",realitySettings:{show:false,target:$target,xver:$xver,serverNames:([$server_name]+($extra-[$server_name])),privateKey:$private,shortIds:[$short_id]}}' <<<"$rendered") || return 1
    # An external target relays every unrecognised connection, so throttle
    # that path after a page's worth of data; nobody can use this server as a
    # free relay. Loopback targets (sharing 443 with local websites) only reach
    # this host's own sites and stay unlimited. Values set in the node's
    # extension override these.
    if ! [[ "$(jq -r '.handshake_server // ""' <<<"$node")" =~ ^(127\.|::1$|localhost$) ]]; then
      rendered=$(jq --argjson after "${SBM_REALITY_FALLBACK_AFTER:-524288}" --argjson rate "${SBM_REALITY_FALLBACK_RATE:-32768}" \
        '.streamSettings.realitySettings += {limitFallbackUpload:{afterBytes:$after,bytesPerSec:$rate},limitFallbackDownload:{afterBytes:$after,bytesPerSec:$rate}}' <<<"$rendered") || return 1
    fi
  elif [[ "$security" == tls ]]; then
    rendered=$(jq --arg cert "$SBM_CERTS/$domain/fullchain.pem" --arg key "$SBM_CERTS/$domain/key.pem" \
      '.streamSettings += {security:"tls",tlsSettings:{certificates:[{certificateFile:$cert,keyFile:$key}]}}' <<<"$rendered") || return 1
  fi
  rendered=$(xray_apply_override "$rendered" "$(xray_node_override "$node" inbound)") || return 1
  # Manager-only keys inside the extension: additions to what the manager
  # generates (certificate entry, REALITY short IDs and names). They are folded
  # into the real fields here and never reach Xray under their own names.
  rendered=$(jq '
    def uniq: reduce .[] as $x ([]; if index($x) then . else . + [$x] end);
    (.streamSettings.tlsSettings.certOptions // {}) as $cert
    | if .streamSettings.realitySettings!=null then
        .streamSettings.realitySettings |= (.shortIds=((.shortIds // []) + (.extraShortIds // []) | uniq)
          | .serverNames=((.serverNames // []) + (.extraServerNames // []) | uniq)
          | del(.extraShortIds,.extraServerNames))
      else . end
    # udphop and turn are client-side masks; the server keeps listening on its port.
    | if (.streamSettings.finalmask.udp // null)!=null then
        .streamSettings.finalmask.udp |= map(select(.type|IN("udphop","turn")|not))
        | if (.streamSettings.finalmask.udp|length)==0 then del(.streamSettings.finalmask.udp) else . end
        | if (.streamSettings.finalmask|length)==0 then del(.streamSettings.finalmask) else . end
      else . end
    | if .streamSettings.tlsSettings!=null then
        .streamSettings.tlsSettings |= ((if ($cert|length)>0 then
            .certificates=[(.certificates // [])[] | . + ($cert|with_entries(select(.key|IN("ocspStapling","oneTimeLoading","buildChain"))))] else . end)
          | del(.certOptions))
      else . end' <<<"$rendered") || return 1
  local stream
  stream=$(vless_stream_normalize "$(jq -c '.streamSettings' <<<"$rendered")") || return 1
  # Fallbacks need an explicit HTTP/1.1 ALPN; add h2 only for h2 fallbacks.
  jq --argjson stream "$stream" '.streamSettings=$stream
    | if ((.settings.fallbacks // [])|length)>0 and .streamSettings.security=="tls" and .streamSettings.tlsSettings.alpn==null then
        .streamSettings.tlsSettings.alpn=(if any(.settings.fallbacks[]; .alpn=="h2") then ["h2","http/1.1"] else ["http/1.1"] end)
      else . end' <<<"$rendered"
}

# Rendered inbounds are cached by content. The key hashes the manager
# version, certificate directory, the effective node JSON and the raw bytes
# of its user and node secret files, so a cache hit needs no jq at all and
# any change to inputs produces a new key.
xray_render_config() {
  local state=$1 output=$2 id node users dir key file credentials secret nsec inbound inbounds u
  local -a rendered=() files=()
  dir=$(vless_cache_dir 2>/dev/null) || dir=''
  # One pass: effective node (443-mux route applied) and enabled user ids.
  while IFS=$'\t' read -r id node users; do
    files=(); for u in $users; do files+=("$(state_user_secret_path "$id" "$u")"); done
    nsec=$(state_secret_path "$id"); file=''
    if [[ -n "$dir" ]]; then
      key=$({ printf '%s\0' render "$SBM_VERSION" "$SBM_CERTS" "$node"; cat -- "${files[@]}" 2>/dev/null; [[ ! -r "$nsec" ]] || cat -- "$nsec"; } | sha256sum | awk '{print $1}')
      file="$dir/$key.inbound.json"
    fi
    if [[ -n "$file" && -s "$file" ]]; then
      inbound=$(<"$file")
    else
      credentials=$(node_enabled_credentials "$node") || return 1
      secret='{}'; [[ ! -r "$nsec" ]] || secret=$(state_get_secret "$id") || return 1
      inbound=$(xray_inbound_for_node "$node" "$credentials" "$secret") || return 1
      [[ -z "$file" ]] || { (umask 077; printf '%s\n' "$inbound" >"$file.$$" && mv -f "$file.$$" "$file") 2>/dev/null || rm -f "$file.$$"; }
    fi
    inbound=$(xray_cf_origin_tls "$node" "$inbound") || return 1
    rendered+=("$inbound")
  done < <(jq -r '(.nginx_stream.enabled // false) as $mux | (.nginx_stream.routes // []) as $routes |
    .nodes[]? | select(.enabled==true and any(.users[]?; .enabled==true)) | . as $n |
    ([$routes[] | select(.node_id==$n.id)] | first) as $r |
    (if $mux and $r != null then .listen="127.0.0.1" | .port=$r.backend_port else . end) |
    [.id, tojson, ([.users[] | select(.enabled==true) | .id] | join(" "))] | join("\t")' "$state")
  if (( ${#rendered[@]} )); then inbounds=$(printf '%s\n' "${rendered[@]}" | jq -cs .) || return 1; else inbounds='[]'; fi
  local routing='{"outbounds":[{"tag":"direct","protocol":"freedom"}]}'
  if declare -F xray_routing_render >/dev/null 2>&1; then routing=$(xray_routing_render "$state") || return 1; fi
  # The API (private socket) reads per-user traffic and applies node changes.
  # Shared manager settings apply to both cores: log level and the direct
  # outbound's IP family preference.
  local loglevel ip_strategy
  case "$(jq -r '.settings.log_level // "info"' "$state")" in
    trace|debug) loglevel=debug;; info) loglevel=info;; warn) loglevel=warning;; *) loglevel=error;;
  esac
  case "$(jq -r '.settings.outbound_ip_strategy // "prefer_ipv4"' "$state")" in
    prefer_ipv6) ip_strategy=UseIPv6v4;; ipv4_only) ip_strategy=UseIPv4;; *) ip_strategy=UseIPv4v6;;
  esac
  routing=$(jq -c --arg s "$ip_strategy" '.outbounds |= map(if .tag=="direct" or .tag=="direct-lan" then .streamSettings.sockopt.domainStrategy=$s else . end)' <<<"$routing") || return 1
  if declare -F guest_engine_rules >/dev/null 2>&1; then
    routing=$(jq -c --argjson front "$(guest_engine_rules "$state")" 'if ($front|length)>0 then .routing.rules=($front + (.routing.rules // [])) else . end' <<<"$routing") || return 1
  fi
  jq -n --argjson access "$(jq -r '.settings.xray_access_log // false' "$state")" --argjson inbounds "$inbounds" --argjson routing "$routing" --arg loglevel "$loglevel" --arg api "$SBM_XRAY_API_SOCKET,0600" '{
    log:({loglevel:$loglevel} + (if $access then {} else {access:"none"} end)),
    api:{tag:"api",services:["StatsService","HandlerService","RoutingService"]},
    stats:{},
    # Xray closes a connection that was quiet for connIdle seconds (300 unless
    # told otherwise), which ends SSH, push and chat connections.
    policy:{levels:{"0":{connIdle:3600,statsUserUplink:true,statsUserDownlink:true,statsUserOnline:true}},
      system:{statsInboundUplink:true,statsInboundDownlink:true,statsOutboundUplink:true,statsOutboundDownlink:true}},
    # Cloudflare closes a WebSocket after 100 quiet seconds.
    inbounds:(($inbounds | map(if .streamSettings.network=="ws" then .streamSettings.wsSettings.heartbeatPeriod //= 30 else . end)) + [{tag:"api-in",listen:$api,protocol:"dokodemo-door",settings:{address:"127.0.0.1"}}])}
    + ($routing | .routing.rules=([{type:"field",inboundTag:["api-in"],outboundTag:"api"}] + (.routing.rules // [])))' >"$output" || return 1
  chmod 0640 "$output" && set_group_if_exists "$SBM_SERVICE_USER" "$output"
}

# Current Xray infers the config format from the file extension and rejects
# extensionless candidates even with -format json. BusyBox mktemp lacks
# --suffix, so test a config.json copy inside a private temporary directory.
xray_test_config() (
  local bin=$1 config=$2 log=$3 dir
  mkdir -p "$SBM_RUN" || return 1
  dir=$(mktemp -d "$SBM_RUN/xray-test.XXXXXX") || return 1
  trap 'rm -rf -- "$dir"' EXIT
  chmod 0700 "$dir" && cp "$config" "$dir/config.json" || return 1
  XRAY_LOCATION_ASSET="${SBM_XRAY_ASSET_DIR:-$SBM_VAR/xray-assets}" "$bin" run -test -config "$dir/config.json" >"$log" 2>&1
)

xray_validate_config() {
  xray_test_config "$1" "$2" "$SBM_RUN/xray-config-check.log" || {
    log_error "Xray 配置检查失败；日志：$SBM_RUN/xray-config-check.log"; return 1;
  }
}

xray_write_service() {
  local backend=$1 unit
  unit=$(service_file_path "$SBM_XRAY_SERVICE") || return 1
  case "$backend" in
    systemd)
      mkdir -p "$SBM_SYSTEMD_DIR" || return 1
      cat >"$unit.new" <<EOF_UNIT || return 1
[Unit]
Description=xray-manager Xray-core service
Documentation=https://xtls.github.io/
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
User=$SBM_SERVICE_USER
Group=$SBM_SERVICE_USER
Environment=XRAY_LOCATION_ASSET=$SBM_XRAY_ASSET_DIR
ExecStart=$SBM_XRAY_BIN run -config $SBM_CONFIG
Restart=on-failure
RestartSec=3s
LimitNOFILE=1048576
TasksMax=1024
MemoryAccounting=true
TasksAccounting=true
UMask=0027
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
LockPersonality=true
RestrictSUIDSGID=true
RestrictRealtime=true
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK
ReadOnlyPaths=$SBM_ETC $SBM_LIB
RuntimeDirectory=${SBM_CORE_RUNTIME_DIR#/run/}
RuntimeDirectoryMode=0700

[Install]
WantedBy=multi-user.target
EOF_UNIT
      chmod 0644 "$unit.new" && mv -f "$unit.new" "$unit" || return 1 ;;
    openrc)
      dependency_require_feature low-port || return 1
      setcap cap_net_bind_service=+ep "$(readlink -f "$SBM_XRAY_BIN")" || {
        log_error '无法授予 Xray 低端口能力，未切换为 root 服务。'; return 1;
      }
      write_openrc_supervised_service "$unit" 'xray-manager xray' 'xray-manager Xray-core service' /bin/sh "$SBM_LIB/libexec/xray_run.sh $SBM_XRAY_API_SOCKET $SBM_XRAY_ASSET_DIR $SBM_XRAY_BIN $SBM_CONFIG" "$SBM_SERVICE_USER" "$SBM_XRAY_LOG" "$SBM_XRAY_ERROR_LOG" 'after firewall' '' "$SBM_VAR" \
        "checkpath --directory --mode 0700 --owner $SBM_SERVICE_USER:$SBM_SERVICE_USER $SBM_CORE_RUNTIME_DIR" || return 1 ;;
    *) log_error 'Xray 需要 systemd 或 OpenRC。'; return 1 ;;
  esac
}

xray_api() {
  XRAY_LOCATION_ASSET="${SBM_XRAY_ASSET_DIR:-$SBM_VAR/xray-assets}" "$SBM_XRAY_BIN" api "$1" -s "unix://$SBM_XRAY_API_SOCKET" -t 5 "${@:2}"
}

xray_program_sum() { service_inputs_sum "$SBM_XRAY_SERVICE" "$SBM_XRAY_BIN"; }

xray_running_record() (
  umask 077
  jq -n --arg program "$(xray_program_sum)" --slurpfile config "$SBM_CONFIG" '{program:$program,config:$config[0]}' >"$SBM_XRAY_RUNNING.new" \
    && mv -f "$SBM_XRAY_RUNNING.new" "$SBM_XRAY_RUNNING"
)

# Replace inbounds, and the routing rules when "routing" is given, in the
# running process. PLAN: {remove:[tag],cut:[port],add:[inbound],routing?}.
# Xray keeps the established connections of a removed inbound, so ports whose
# credentials were withdrawn are cut here, while nothing listens on them.
xray_hot_swap() (
  local plan=$1 dir log="$SBM_RUN/xray-hot.log" port
  local -a tags=()
  dir=$(mktemp -d "$SBM_RUN/xray-hot.XXXXXX") || return 1
  trap 'rm -rf -- "$dir"' EXIT
  chmod 0700 "$dir" && jq '{inbounds:.add}' <<<"$plan" >"$dir/add.json" || return 1
  mapfile -t tags < <(jq -r '.remove[]' <<<"$plan")
  if jq -e '.routing!=null' <<<"$plan" >/dev/null; then
    jq '{routing:.routing}' <<<"$plan" >"$dir/rules.json" && xray_api adrules "$dir/rules.json" >"$log" 2>&1 || return 1
  fi
  if (( ${#tags[@]} )); then xray_api rmi "${tags[@]}" >"$log" 2>&1 || return 1; fi
  while IFS= read -r port; do
    [[ "$port" =~ ^[0-9]+$ ]] && command_exists ss || return 1
    ss -K -Htn state established "( sport = :$port )" >/dev/null 2>&1 || return 1
    [[ -z $(ss -Htn state established "( sport = :$port )") ]] || return 1
  done < <(jq -r '.cut[]' <<<"$plan")
  jq -e '.add|length==0' <<<"$plan" >/dev/null || xray_api adi "$dir/add.json" >"$log" 2>&1 || return 1
)

# Apply a configuration that differs from the running one only in its inbounds
# and (without balancers, which would start over) its routing rules
# without a restart, so other nodes keep their connections. Any failure makes
# the caller restart Xray, which always ends in the configuration on disk.
xray_hot_apply() {
  local plan
  [[ -S "$SBM_XRAY_API_SOCKET" && -s "$SBM_XRAY_RUNNING" ]] && service_active "$SBM_XRAY_SERVICE" || return 1
  [[ $(jq -r '.program' "$SBM_XRAY_RUNNING") == "$(xray_program_sum)" ]] || return 1
  plan=$(jq -c --slurpfile new "$SBM_CONFIG" '
    def bytag: map({key:.tag,value:.})|from_entries;
    def people: [(.settings // {})|(.clients,.users,.accounts)|arrays|.[]];
    def rest: (.settings // {})|del(.clients,.users,.accounts);
    .config as $o | $new[0] as $n
    | ($o.routing.rules != $n.routing.rules) as $rules
    | if ($o|del(.inbounds,.routing.rules)) != ($n|del(.inbounds,.routing.rules)) or ($rules and $n.routing.balancers!=null) or any(($o.inbounds+$n.inbounds)[]; .tag==null) then empty else
        ($o.inbounds|bytag) as $a | ($n.inbounds|bytag) as $b
        | if ($a==$b and ($rules|not)) or $a["api-in"]!=$b["api-in"] or ($b|length)!=($n.inbounds|length) then empty else
            {remove:[$a|keys[] as $t|select($a[$t]!=$b[$t])|$t],
             cut:[$a|keys[] as $t|$a[$t] as $x|$b[$t] as $y|select($x!=$y)
               |select($y==null or ($x|rest)!=($y|rest) or (($x|people)-($y|people)|length)>0)|$x.port],
             add:[$n.inbounds[]|select(.!=$a[.tag])]}
              + (if $rules then {routing:{rules:$n.routing.rules}} else {} end)
          end end' "$SBM_XRAY_RUNNING") || return 1
  [[ -n "$plan" ]] && xray_hot_swap "$plan" && service_active "$SBM_XRAY_SERVICE" && xray_running_record
}

# A renewed certificate: reload it into the nodes that use it.
core_cert_updated() {
  local plan
  plan=$(jq -c --arg dir "$SBM_CERTS/$1/" '
    [.inbounds[]|select(any(.. | strings; startswith($dir)))] | {remove:map(.tag),cut:[],add:.}' "$SBM_CONFIG") || return 1
  jq -e '.add|length>0' <<<"$plan" >/dev/null || return 0
  if [[ -S "$SBM_XRAY_API_SOCKET" ]] && xray_hot_swap "$plan"; then return 0; fi
  xray_service_reconcile 1
}

xray_service_reconcile() {
  local restart=${1:-1}
  [[ "$SBM_SKIP_INIT" != 1 ]] || return 0
  if ! xray_runtime_required; then
    if service_exists "$SBM_XRAY_SERVICE"; then
      service_disable "$SBM_XRAY_SERVICE" && service_stop "$SBM_XRAY_SERVICE" || return 1
      service_reset_failed "$SBM_XRAY_SERVICE"
    fi
    return 0
  fi
  [[ -x "$SBM_XRAY_BIN" && -s "$SBM_XRAY_CONFIG" ]] || { log_error 'Xray 程序或 VLESS 配置缺失。'; return 1; }
  if [[ "$restart" == 0 ]] && service_active "$SBM_XRAY_SERVICE"; then return 0; fi
  xray_write_service "$(init_system)" && service_reload_manager && service_enable "$SBM_XRAY_SERVICE" || return 1
  if xray_hot_apply; then rm -f "$SBM_RESTART_PENDING"; log_info '只更新了有变化的节点，其他节点的连接不受影响。'; return 0; fi
  # Restarting drops in-memory counters; fold them into the ledger first.
  if declare -F user_usage_collect_unlocked >/dev/null 2>&1; then user_usage_collect_unlocked || true; fi
  rm -f "$SBM_XRAY_RUNNING"
  service_restart "$SBM_XRAY_SERVICE" && service_wait_active "$SBM_XRAY_SERVICE" 20 2 || {
    service_failure_report "$SBM_XRAY_SERVICE"; return 1;
  }
  rm -f "$SBM_RESTART_PENDING"
  xray_running_record || log_warn '未能记录 Xray 的运行配置，下次改动节点会重启 Xray。'
}

xray_render_validate() (
  local output=${1:-$SBM_XRAY_CONFIG} config
  mkdir -p "$(dirname "$output")" || return 1
  config=$(mktemp "$(dirname "$output")/.xray-config.XXXXXX") || return 1
  trap 'rm -f -- "$config"' EXIT
  xray_render_config "$SBM_STATE" "$config" && xray_validate_config "$SBM_XRAY_BIN" "$config" || return 1
  mv -f "$config" "$output"
)

# Switch the managed binary to TARGET after checking the current config with
# it; restore the previous binary and runtime snapshot on any failure.
_xray_switch_to() {
  local target=$1 old config backup rc=0
  old=$(readlink -f "$SBM_XRAY_BIN" 2>/dev/null || true)
  [[ -L "$SBM_XRAY_BIN" || ! -e "$SBM_XRAY_BIN" ]] || { log_error "已有非托管 Xray 程序：$SBM_XRAY_BIN，拒绝覆盖。"; return 1; }
  if [[ "$old" == "$target" ]]; then log_ok "Xray 已是 $(xray_current_version)"; return 0; fi
  config=$(mktemp "$SBM_RUN/xray-candidate.XXXXXX") || return 1
  render_config_from_state "$SBM_STATE" "$config" && xray_validate_config "$target" "$config" || { rm -f "$config"; return 1; }
  backup=$(snapshot_create core-switch) || { rm -f "$config"; return 1; }
  touch "$backup/force-core-restart" || { rm -f "$config"; rm -rf -- "$backup"; return 1; }
  mkdir -p -m 0755 "$(dirname "$SBM_XRAY_BIN")" || { rm -f "$config"; rm -rf -- "$backup"; return 1; }
  if ln -sfn "$target" "$SBM_XRAY_BIN.new" && mv -Tf "$SBM_XRAY_BIN.new" "$SBM_XRAY_BIN"; then
    safe_install_file "$config" "$SBM_CONFIG" 0640 && set_group_if_exists "$SBM_SERVICE_USER" "$SBM_CONFIG" || rc=1
    (( rc != 0 )) || xray_service_reconcile 1 || rc=1
  else rc=1; fi
  rm -f "$config"
  if (( rc != 0 )); then
    if [[ -n "$old" && -x "$old" ]]; then ln -sfn "$old" "$SBM_XRAY_BIN.new" && mv -Tf "$SBM_XRAY_BIN.new" "$SBM_XRAY_BIN" || return 1
    else rm -f "$SBM_XRAY_BIN"; fi
    if snapshot_restore "$backup"; then rm -rf -- "$backup"
    else touch "$backup/.recovery-pending"; log_error "Xray 恢复未完成，临时恢复记录最多保留 23 小时：$backup"; fi
    return 1
  fi
  rm -rf -- "$backup"
  xray_prune_versions || return 1
  log_ok "Xray 已切换到 $(xray_current_version)"
}

# First install (setup or a transaction that needs the core): link only.
_xray_install_binary() {
  local target
  [[ ! -x "$SBM_XRAY_BIN" ]] || return 0
  target=$(xray_download_version latest) || return 1
  mkdir -p -m 0755 "$(dirname "$SBM_XRAY_BIN")" && ln -sfn "$target" "$SBM_XRAY_BIN.new" && mv -Tf "$SBM_XRAY_BIN.new" "$SBM_XRAY_BIN"
}

_xray_install() {
  local version=${1:-latest} target
  target=$(xray_download_version "$version") || return 1
  if ! _xray_switch_to "$target"; then
    # Do not leave a build that is not in use on disk.
    [[ "$(readlink -f "$SBM_XRAY_BIN" 2>/dev/null || true)" == "$target" ]] || rm -rf -- "$(dirname "$target")"
    return 1
  fi
}
xray_install() { require_root; with_lock _xray_install "${1:-latest}"; }

xray_latest_version() { xray_release_json latest | jq -r '.tag_name // empty | ltrimstr("v")'; }

xray_status() {
  if [[ ! -x "$SBM_XRAY_BIN" ]]; then printf 'Xray：未安装\n'; return 0; fi
  printf 'Xray：%s\n服务：%s\n配置：%s\n' "$(xray_current_version || printf '未知版本')" "$(status_service_state "$SBM_SERVICE")" "$SBM_CONFIG"
}

# Same policy semantics as sb-manager's core updates: manual / notify /
# patch (same minor series) / stable (any newer release).
xray_auto_update() {
  [[ -x "$SBM_XRAY_BIN" ]] || return 0
  local policy current latest
  policy=$(jq -r '.settings.core_update_policy // "notify"' "$SBM_STATE") || return 1
  [[ "$policy" != manual ]] || return 0
  current=$(xray_current_version) || return 1
  latest=$(xray_latest_version) || return 1
  [[ -n "$latest" && "$current" != "$latest" ]] && version_ge "$latest" "$current" || return 0
  mkdir -p "$SBM_VAR/updates"
  jq -n --arg now "$(now_iso)" --arg current "$current" --arg latest "$latest" --arg policy "$policy" \
    '{checked_at:$now,current:$current,latest:$latest,policy:$policy}' >"$SBM_VAR/updates/xray.json"
  case "$policy" in
    notify) log_warn "发现 Xray 更新：$current → $latest；运行 xm core update。" ;;
    patch) [[ "${latest%.*}" == "${current%.*}" ]] || { log_warn "Xray $latest 不属于当前 ${current%.*} 系列，patch 策略不自动更新。"; return 0; }
      with_lock _xray_install "$latest" ;;
    stable) with_lock _xray_install "$latest" ;;
  esac
}
