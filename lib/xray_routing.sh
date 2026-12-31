#!/usr/bin/env bash
# shellcheck shell=bash

# Xray outbounds, balancers and routing for the VLESS runtime.
#
# State keeps only routing structure (.xray_routing). Outbound objects can
# carry passwords and WireGuard private keys, so they live in a 0600 secrets
# file. Rendering combines both and the whole Xray config is checked with
# `xray run -test` before installation.

SBM_XRAY_OUTBOUNDS_SECRET="${SBM_XRAY_OUTBOUNDS_SECRET:-$SBM_SECRETS/xray-outbounds.json}"
XRAY_RESERVED_TAGS='["direct","direct-lan","block","api","api-in"]'
# What nobody may reach through "direct": this machine, its private networks
# and the cloud's metadata services (Xray checks the resolved address). It
# blocks part of this by itself for some protocols only. "direct-lan" is the
# same exit without the check, for rules that name addresses (route add --ip)
# and for port forwards.
XRAY_PRIVATE_CIDR='["0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","168.63.129.16/32","169.254.0.0/16","172.16.0.0/12","192.0.0.0/24","192.168.0.0/16","224.0.0.0/4","::/127","fc00::/7","fe80::/10","ff00::/8"]'

xray_outbounds_read() {
  if [[ -s "$SBM_XRAY_OUTBOUNDS_SECRET" ]]; then jq -c "$XRAY_OUTBOUND_JQ"'map_values(xray_flat|xray_mux)' "$SBM_XRAY_OUTBOUNDS_SECRET"
  else printf '{}\n'; fi
}

xray_outbounds_write() {
  local json=$1 tmp
  mkdir -p "$SBM_SECRETS" || return 1
  tmp=$(mktemp "$SBM_SECRETS/.xray-outbounds.XXXXXX") || return 1
  jq -e 'type=="object"' <<<"$json" >/dev/null 2>&1 && jq . <<<"$json" >"$tmp" || { rm -f "$tmp"; return 1; }
  chmod 0600 "$tmp" && must_mv -f "$tmp" "$SBM_XRAY_OUTBOUNDS_SECRET" || { rm -f "$tmp"; return 1; }
}

xray_routing_validate_tag() {
  [[ "$1" =~ ^[a-z0-9][a-z0-9._-]{0,47}$ ]] || { log_error '标签只能包含小写字母、数字、点、下划线和连字符。'; return 1; }
  jq -e --arg tag "$1" --argjson reserved "$XRAY_RESERVED_TAGS" '$reserved|index($tag)==null' <<<'null' >/dev/null \
    || { log_error "保留标签不可使用：$1"; return 1; }
}

xray_routing_validate_state() {
  local state=$1 outbounds
  # A restored or hand-edited state may reference geo rules without the data.
  if xray_geo_required "$state" && ! xray_geo_installed; then
    log_error '路由规则使用 geosite:/geoip:，但 geo 数据未安装；请运行 xm xray geo update。'; return 1
  fi
  outbounds=$(xray_outbounds_read) || return 1
  jq -e --argjson outbounds "$outbounds" --argjson reserved "$XRAY_RESERVED_TAGS" '
    (.xray_routing // {}) as $r |
    ($r.outbounds // []) as $o | ($r.balancers // []) as $b | ($r.rules // []) as $rules |
    ([$o[].tag] + $reserved) as $out_tags | [$b[].tag] as $bal_tags |
    def target_ok: . as $t | ($t.outbound!=null and ($out_tags|index($t.outbound))!=null and $t.balancer==null)
                or ($t.balancer!=null and ($bal_tags|index($t.balancer))!=null and $t.outbound==null);
    ($o|type=="array") and ($b|type=="array") and ($rules|type=="array")
    and ([$o[].tag]|length)==([$o[].tag]|unique|length)
    and ($bal_tags|length)==($bal_tags|unique|length)
    and all($o[]; . as $x | ($x.tag|type=="string") and ($outbounds[$x.tag]!=null)
      and (($x.via // null)==null or ($x.via!=$x.tag and ([$o[].tag]|index($x.via))!=null)))
    and all($b[]; (.tag|type=="string") and (.selectors|type=="array" and length>0)
      and all(.selectors[]; . as $s | ([$o[].tag]+["direct"])|index($s)!=null)
      and (.strategy|IN("random","roundRobin","leastPing","leastLoad"))
      and (. as $x | $x.fallback==null or ($out_tags|index($x.fallback))!=null))
    and all($rules[]; type=="object" and target_ok
      and ([.node,.user,.domain,.ip,.network,.port]|map(select(.!=null))|length)>0)
    and (($r.default // null)==null or ($r.default|target_ok))
    and (($r.domain_strategy // "AsIs")|IN("AsIs","IPIfNonMatch","IPOnDemand"))
    and (($r.dns // null)==null or ($r.dns|type=="object"
      and (.servers|type=="array" and length>0 and length<=8 and all(.[]; type=="string" and length<=200)))
      and ((.query_strategy // "UseIP")|IN("UseIP","UseIPv4","UseIPv6"))
      and ((.fakedns // false)|type=="boolean"))
  ' "$state" >/dev/null || { log_error 'Xray 出站/路由状态无效：请检查出站、负载均衡、规则与默认出口引用。'; return 1; }
}

# Translate structured rules into native Xray routing rules.
xray_routing_render() {
  local state=$1 outbounds check=finalRules
  outbounds=$(xray_outbounds_read) || return 1
  # Renamed in 26.12.22; the old name still works there but logs a warning.
  ! version_ge "$(core_current_version || true)" 26.12.22 || check=firewall
  jq -c --argjson secret "$outbounds" --argjson cidr "$XRAY_PRIVATE_CIDR" --arg check "$check" '
    (.xray_routing // {}) as $r |
    def target: if .balancer!=null then {balancerTag:.balancer} else {outboundTag:.outbound} end;
    def via($o): if ($o.via // null)==null then . else
      if (.protocol|IN("freedom","blackhole","dns")) then .
      else .streamSettings=((.streamSettings // {}) | .sockopt=((.sockopt // {}) + {dialerProxy:$o.via})) end end;
    ([($r.outbounds // [])[] | . as $o | ($secret[$o.tag] + {tag:$o.tag}) | via($o)]) as $custom |
    ($r.balancers // []) as $balancers |
    [.nodes[]? | select(.enabled==true and .protocol=="tunnel") | "in-"+.id] as $forwards |
    def names_ips: .ip!=null and (.ip|tostring|contains("!")|not); # "not in China" is no wish for the LAN
    def lan: if .outboundTag=="direct" and names_ips then .outboundTag="direct-lan" else . end;
    {
      outbounds: ([{tag:"direct",protocol:"freedom",settings:{($check):[{action:"block",ip:$cidr}]}}]
        + (if ($forwards|length)>0 or any(($r.rules // [])[]; .outbound=="direct" and names_ips)
           then [{tag:"direct-lan",protocol:"freedom",settings:{($check):[{action:"allow"}]}}] else [] end) + $custom + [{tag:"block",protocol:"blackhole"}]),
      routing: ({domainStrategy:($r.domain_strategy // "AsIs"),
        rules: (
          [($r.rules // [])[] |
            ({type:"field"}
              + (if .node!=null then {inboundTag:["in-"+.node]} else {} end)
              + (if .user!=null then {user:[.user]} else {} end)
              + (if .domain!=null then {domain:(.domain|split(","))} else {} end)
              + (if .ip!=null then {ip:(.ip|split(","))} else {} end)
              + (if .network!=null then {network:.network} else {} end)
              + (if .port!=null then {port:.port} else {} end)
              + target | lan)] +
          (if ($forwards|length)>0 and (($r.default // null)==null or $r.default.outbound=="direct")
           then [{type:"field",inboundTag:$forwards,outboundTag:"direct-lan"}] else [] end) +
          (if ($r.default // null)==null then [] else [{type:"field",network:"tcp,udp"} + ($r.default|target)] end))}
        + (if ($balancers|length)==0 then {} else {balancers:[$balancers[] |
            {tag,selector:.selectors,strategy:{type:.strategy}} + (if .fallback==null then {} else {fallbackTag:.fallback} end)]} end)),
      observatory_tags: ([$balancers[] | select(.strategy|IN("leastPing","leastLoad")) | .selectors[]] | unique)
    }
    | if (.observatory_tags|length)>0 then
        .burstObservatory={subjectSelector:.observatory_tags,
          pingConfig:{destination:"https://www.gstatic.com/generate_204",interval:"1m",sampling:3,timeout:"5s"}}
      else . end
    | del(.observatory_tags)
    # Built-in DNS (3x-ui DNS tab); FakeDNS adds a pool and serves it first.
    | if ($r.dns // null)==null then . else
        .dns=({servers:((if $r.dns.fakedns then ["fakedns"] else [] end) + $r.dns.servers), queryStrategy:($r.dns.query_strategy // "UseIP")})
        | if $r.dns.fakedns then .fakedns=[{ipPool:"198.18.0.0/15",poolSize:65535}] else . end
      end
  ' "$state"
}

_xray_routing_commit() {
  local state_program=$1 outbounds=$2 candidate
  shift 2
  candidate=$(state_candidate) || return 1
  jq "$@" ".xray_routing=(.xray_routing // {outbounds:[],balancers:[],rules:[]}) | $state_program" "$SBM_STATE" >"$candidate" || { rm -f "$candidate"; return 1; }
  if [[ -n "$outbounds" ]]; then xray_outbounds_write "$outbounds" || { rm -f "$candidate"; return 1; }; fi
  if ! apply_candidate_state "$candidate" xray-routing; then rm -f "$candidate"; return 1; fi
  rm -f "$candidate"
}

_xray_outbound_add() {
  local tag=$1 json=$2 via=${3:-} outbounds protocol
  xray_routing_validate_tag "$tag" || return 1
  jq -e --arg tag "$tag" '[(.xray_routing.outbounds // [])[].tag]|index($tag)==null' "$SBM_STATE" >/dev/null || { log_error "出站已存在：$tag"; return 1; }
  json=$(node_json_argument "$json") || return 1
  jq -e 'type=="object" and (.protocol|type=="string")' <<<"$json" >/dev/null || { log_error '出站必须是含 protocol 的 Xray outbound 对象。'; return 1; }
  protocol=$(jq -r '.protocol' <<<"$json")
  json=$(jq -c 'del(.tag)' <<<"$json") || return 1
  outbounds=$(xray_outbounds_read | jq -c --arg tag "$tag" --argjson ob "$json" '.[$tag]=$ob') || return 1
  _xray_routing_commit '.xray_routing.outbounds += [{tag:$tag,protocol:$protocol,via:(if $via=="" then null else $via end)}]' "$outbounds" \
    --arg tag "$tag" --arg protocol "$protocol" --arg via "$via" || return 1
  log_ok "已添加 Xray 出站：$tag（$protocol）"
}

_xray_outbound_remove() {
  local tag=$1 outbounds
  jq -e --arg tag "$tag" 'any((.xray_routing.outbounds // [])[]; .tag==$tag)' "$SBM_STATE" >/dev/null || { log_error "出站不存在：$tag"; return 1; }
  jq -e --arg tag "$tag" '(.xray_routing // {}) as $r |
    any(($r.outbounds // [])[]; .via==$tag) or any(($r.balancers // [])[]; (.selectors|index($tag))!=null or .fallback==$tag)
    or any(($r.rules // [])[]; .outbound==$tag) or ($r.default.outbound // "")==$tag' "$SBM_STATE" >/dev/null \
    && { log_error "出站 $tag 仍被链式、负载均衡、规则或默认出口引用。"; return 1; }
  outbounds=$(xray_outbounds_read | jq -c --arg tag "$tag" 'del(.[$tag])') || return 1
  _xray_routing_commit '.xray_routing.outbounds |= map(select(.tag!=$tag))' "$outbounds" --arg tag "$tag" || return 1
  log_ok "已删除 Xray 出站：$tag"
}

# WARP through Xray's native WireGuard outbound. Registration talks to
# Cloudflare's public client API only after confirmation; manual import is
# available for existing wgcf/WARP credentials.
xray_warp_outbound_json() {
  local private=$1 v4=$2 v6=$3 peer=$4 endpoint=$5 reserved=$6
  jq -cn --arg private "$private" --arg v4 "$v4" --arg v6 "$v6" --arg peer "$peer" --arg endpoint "$endpoint" --arg reserved "$reserved" '
    {protocol:"wireguard",settings:({
      secretKey:$private,
      address:([$v4,$v6]|map(select(.!=""))|map(if test(":") then .+"/128" else .+"/32" end)),
      peers:[{publicKey:$peer,endpoint:$endpoint,allowedIPs:["0.0.0.0/0","::/0"]}],
      mtu:1280,
      noKernelTun:true,
      domainStrategy:"ForceIP"}
     + (if $reserved=="" then {} else {reserved:($reserved|split(",")|map(tonumber))} end))}'
}

xray_warp_register() {
  local keys private public install response
  [[ -x "$SBM_XRAY_BIN" ]] || { log_error '请先安装 Xray。'; return 1; }
  require_command curl
  keys=$("$SBM_XRAY_BIN" wg 2>/dev/null) || { log_error '无法用 Xray 生成 WireGuard 密钥。'; return 1; }
  private=$(awk -F': *' 'tolower($1) ~ /private/ {print $2; exit}' <<<"$keys")
  public=$(awk -F': *' 'tolower($1) ~ /public/ {print $2; exit}' <<<"$keys")
  [[ -n "$private" && -n "$public" ]] || { log_error '无法解析 Xray WireGuard 密钥输出。'; return 1; }
  install=$(random_hex 11)
  response=$(curl --fail --silent --show-error --connect-timeout 10 --max-time 20 \
    -H 'Content-Type: application/json' -H 'CF-Client-Version: a-6.30-3596' \
    --data "$(jq -cn --arg key "$public" --arg install "$install" --arg tos "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" \
      '{key:$key,install_id:$install,fcm_token:"",tos:$tos,type:"Android",locale:"en_US"}')" \
    https://api.cloudflareclient.com/v0a2158/reg) || { log_error 'WARP 注册失败。'; return 1; }
  jq -ce --arg private "$private" '
    .config as $c | select($c.peers[0].public_key!=null and $c.interface.addresses.v4!=null) |
    {private:$private,v4:$c.interface.addresses.v4,v6:($c.interface.addresses.v6 // ""),
     peer:$c.peers[0].public_key,endpoint:($c.peers[0].endpoint.host // "engage.cloudflareclient.com:2408"),
     client_id:($c.client_id // "")}
  ' <<<"$response" | {
    # client_id is 3 raw bytes; jq @base64d decodes text, so decode bytes here.
    local info client reserved=''
    info=$(cat) && [[ -n "$info" ]] || return 1
    client=$(jq -r '.client_id' <<<"$info")
    if [[ -n "$client" ]]; then
      reserved=$(printf '%s' "$client" | base64 -d 2>/dev/null | od -An -tu1 | tr -s ' \n' ',' | sed 's/^,//; s/,$//')
      [[ "$reserved" =~ ^[0-9]{1,3},[0-9]{1,3},[0-9]{1,3}$ ]] || { log_error 'WARP client_id 无法解析为 reserved。'; return 1; }
    fi
    jq -c --arg reserved "$reserved" 'del(.client_id) + {reserved:$reserved}' <<<"$info"
  } || { log_error 'WARP 注册返回格式无法识别。'; return 1; }
}

xray_warp_cli() {
  local tag=warp via='' private='' v4='' v6='' peer='bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=' endpoint='engage.cloudflareclient.com:2408' reserved='' register=0 info json
  while (($#)); do
    case "$1" in
      --tag) tag=${2:?}; shift 2;;
      --register) register=1; shift;;
      --private-key) private=${2:?}; shift 2;;
      --address-v4) v4=${2:?}; shift 2;;
      --address-v6) v6=${2:?}; shift 2;;
      --peer-public-key) peer=${2:?}; shift 2;;
      --endpoint) endpoint=${2:?}; shift 2;;
      --reserved) reserved=${2:?}; shift 2;;
      --via) via=${2:?}; shift 2;;
      *) usage_die '用法：xm xray warp [--tag TAG] --register | --private-key KEY --address-v4 IP [--address-v6 IP] [--reserved a,b,c] [--peer-public-key KEY] [--endpoint HOST:PORT]';;
    esac
  done
  require_root
  if [[ "$register" == 1 ]]; then
    confirm '将向 Cloudflare WARP 注册一个新的免费设备并获取 WireGuard 配置，继续？' N || return 0
    info=$(xray_warp_register) || return 1
    private=$(jq -r '.private' <<<"$info"); v4=$(jq -r '.v4' <<<"$info"); v6=$(jq -r '.v6' <<<"$info")
    peer=$(jq -r '.peer' <<<"$info"); endpoint=$(jq -r '.endpoint' <<<"$info"); reserved=$(jq -r '.reserved' <<<"$info")
  fi
  [[ -n "$private" && -n "$v4" ]] || usage_die '需要 --register，或提供 --private-key 与 --address-v4。'
  [[ -z "$reserved" || "$reserved" =~ ^[0-9]{1,3},[0-9]{1,3},[0-9]{1,3}$ ]] || usage_die 'reserved 格式为三个 0-255 数字，如 1,2,3。'
  json=$(xray_warp_outbound_json "$private" "$v4" "$v6" "$peer" "$endpoint" "$reserved") || return 1
  with_state_transaction xray-warp _xray_outbound_add "$tag" "$json" "$via"
}

_xray_balancer_set() {
  local tag=$1 selectors=$2 strategy=${3:-random} fallback=${4:-}
  xray_routing_validate_tag "$tag" || return 1
  case "$strategy" in random|roundRobin|leastPing|leastLoad) ;; *) log_error '策略只能是 random、roundRobin、leastPing、leastLoad。'; return 1;; esac
  _xray_routing_commit '.xray_routing.balancers=((.xray_routing.balancers // [])|map(select(.tag!=$tag))) + [{tag:$tag,selectors:($selectors|split(",")),strategy:$strategy,fallback:(if $fallback=="" then null else $fallback end)}]' '' \
    --arg tag "$tag" --arg selectors "$selectors" --arg strategy "$strategy" --arg fallback "$fallback" || return 1
  log_ok "已设置负载均衡：$tag（$strategy）"
}

_xray_balancer_remove() {
  local tag=$1
  jq -e --arg tag "$tag" '(.xray_routing // {}) as $r | any(($r.rules // [])[]; .balancer==$tag) or ($r.default.balancer // "")==$tag' "$SBM_STATE" >/dev/null \
    && { log_error "负载均衡 $tag 仍被规则或默认出口引用。"; return 1; }
  _xray_routing_commit '.xray_routing.balancers |= map(select(.tag!=$tag))' '' --arg tag "$tag" || return 1
  log_ok "已删除负载均衡：$tag"
}

xray_route_target_json() {
  case "$1" in
    balancer:*) jq -cn --arg tag "${1#balancer:}" '{balancer:$tag,outbound:null}';;
    *) jq -cn --arg tag "$1" '{outbound:$tag,balancer:null}';;
  esac
}

_xray_route_add() {
  local target='' rule='{}' value
  while (($#)); do
    case "$1" in
      --node) state_node_exists "${2:?}" || { log_error "节点不存在：$2"; return 1; }; rule=$(jq -c --arg v "$2" '.node=$v' <<<"$rule"); shift 2;;
      --user)
        value=${2:?}; [[ "$value" == *:* ]] && state_user_exists "${value%%:*}" "${value#*:}" || { log_error '--user 格式为 NODE_ID:USER_ID，且用户须存在。'; return 1; }
        rule=$(jq -c --arg v "$value" '.user=$v' <<<"$rule"); shift 2;;
      --domain)
        value=${2:?}; [[ "$value" =~ ^((domain|full|keyword|regexp|geosite):[^,]+)(,(domain|full|keyword|regexp|geosite):[^,]+)*$ ]] \
          || { log_error '域名规则使用 domain:/full:/keyword:/regexp:/geosite: 前缀，多个用逗号分隔。'; return 1; }
        [[ ! "$value" =~ (^|,)geosite: ]] || xray_geo_installed || { log_error 'geosite: 规则需要 geo 数据，请先运行 xm xray geo update。'; return 1; }
        rule=$(jq -c --arg v "$value" '.domain=$v' <<<"$rule"); shift 2;;
      --ip)
        value=${2:?}; [[ "$value" =~ ^((geoip:[a-zA-Z0-9!_-]+|[0-9a-fA-F:./]+)(,|$))+$ ]] || { log_error 'IP 规则须为 CIDR 或 geoip:CODE，多个用逗号分隔。'; return 1; }
        [[ ! "$value" =~ (^|,)geoip: ]] || xray_geo_installed || { log_error 'geoip: 规则需要 geo 数据，请先运行 xm xray geo update。'; return 1; }
        rule=$(jq -c --arg v "$value" '.ip=$v' <<<"$rule"); shift 2;;
      --network) [[ "${2:?}" =~ ^(tcp|udp|tcp,udp)$ ]] || { log_error 'network 只能是 tcp、udp 或 tcp,udp。'; return 1; }; rule=$(jq -c --arg v "$2" '.network=$v' <<<"$rule"); shift 2;;
      --port) [[ "${2:?}" =~ ^[0-9,-]+$ ]] || { log_error '端口规则格式如 443 或 1000-2000,8443。'; return 1; }; rule=$(jq -c --arg v "$2" '.port=$v' <<<"$rule"); shift 2;;
      --to) target=$(xray_route_target_json "${2:?}") || return 1; shift 2;;
      *) log_error "未知路由参数：$1"; return 1;;
    esac
  done
  [[ -n "$target" ]] || { log_error '请用 --to OUTBOUND 或 --to balancer:TAG 指定出口。'; return 1; }
  [[ "$rule" != '{}' ]] || { log_error '至少需要一个匹配条件。'; return 1; }
  _xray_routing_commit '.xray_routing.rules += [$rule + $target]' '' --argjson rule "$rule" --argjson target "$target" || return 1
  log_ok '已添加 Xray 路由规则。'
}

_xray_route_remove() {
  local index=$1
  [[ "$index" =~ ^[1-9][0-9]*$ ]] || { log_error '请输入规则序号。'; return 1; }
  jq -e --argjson i "$index" '(.xray_routing.rules // [])|length>=$i' "$SBM_STATE" >/dev/null || { log_error "规则不存在：$index"; return 1; }
  _xray_routing_commit '.xray_routing.rules |= del(.[$i-1])' '' --argjson i "$index" || return 1
  log_ok "已删除规则 $index"
}

_xray_route_default() {
  local target
  if [[ "$1" == direct ]]; then
    _xray_routing_commit '.xray_routing.default=null' '' || return 1
  else
    target=$(xray_route_target_json "$1") || return 1
    _xray_routing_commit '.xray_routing.default=$target' '' --argjson target "$target" || return 1
  fi
  log_ok "默认出口：$1"
}

xray_routing_show() {
  local json=${1:-0}
  if [[ "$json" == 1 ]]; then jq '.xray_routing // {outbounds:[],balancers:[],rules:[],default:null}' "$SBM_STATE"; return $?; fi
  jq -r '(.xray_routing // {}) as $r |
    "出站：", (($r.outbounds // [])[] | "  \(.tag)  \(.protocol)" + (if .via then "  经由 \(.via)" else "" end)),
    "负载均衡：", (($r.balancers // [])[] | "  \(.tag)  \(.strategy)  [\(.selectors|join(","))]" + (if .fallback then "  回退 \(.fallback)" else "" end)),
    "规则：", (($r.rules // []) | to_entries[] | "  \(.key+1). " + ([.value | to_entries[] | select(.value!=null and (.key|IN("outbound","balancer")|not)) | "\(.key)=\(.value)"]|join(" ")) + " -> " + (if .value.balancer then "balancer:"+.value.balancer else .value.outbound end)),
    "默认出口：" + (if $r.default==null then "direct" elif $r.default.balancer then "balancer:"+$r.default.balancer else $r.default.outbound end)' "$SBM_STATE"
}

xray_routing_cli() {
  local area=${1:-show} action=${2:-}
  case "$area" in
    show) xray_routing_show "$([[ ${2:-} == --json ]] && echo 1 || echo 0)";;
    outbound)
      case "$action" in
        add)
          local tag=${3:-} json='' via=''
          shift 3 || usage_die '用法：xm xray outbound add TAG --json JSON|@FILE [--via TAG]'
          while (($#)); do case "$1" in --json) json=${2:?}; shift 2;; --via) via=${2:?}; shift 2;; *) usage_die "未知参数：$1";; esac; done
          [[ -n "$tag" && -n "$json" ]] || usage_die '用法：xm xray outbound add TAG --json JSON|@FILE [--via TAG]'
          require_root; with_state_transaction xray-outbound _xray_outbound_add "$tag" "$json" "$via";;
        remove) [[ -n "${3:-}" ]] || usage_die '用法：xm xray outbound remove TAG'; require_root; with_state_transaction xray-outbound _xray_outbound_remove "$3";;
        test) require_root; xray_outbound_test "${3:-}";;
        sub) shift 2; xray_outsub_cli "$@";;
        *) usage_die '用法：xm xray outbound add|remove ...';;
      esac;;
    balancer)
      case "$action" in
        set)
          local tag=${3:-} selectors='' strategy=random fallback=''
          shift 3 || usage_die '用法：xm xray balancer set TAG --selectors a,b [--strategy random|roundRobin|leastPing|leastLoad] [--fallback TAG]'
          while (($#)); do case "$1" in --selectors) selectors=${2:?}; shift 2;; --strategy) strategy=${2:?}; shift 2;; --fallback) fallback=${2:?}; shift 2;; *) usage_die "未知参数：$1";; esac; done
          [[ -n "$tag" && -n "$selectors" ]] || usage_die '缺少 TAG 或 --selectors。'
          require_root; with_state_transaction xray-balancer _xray_balancer_set "$tag" "$selectors" "$strategy" "$fallback";;
        remove) [[ -n "${3:-}" ]] || usage_die '用法：xm xray balancer remove TAG'; require_root; with_state_transaction xray-balancer _xray_balancer_remove "$3";;
        *) usage_die '用法：xm xray balancer set|remove ...';;
      esac;;
    route)
      case "$action" in
        add) shift 2; require_root; with_state_transaction xray-route _xray_route_add "$@";;
        remove) [[ -n "${3:-}" ]] || usage_die '用法：xm xray route remove INDEX'; require_root; with_state_transaction xray-route _xray_route_remove "$3";;
        default) [[ -n "${3:-}" ]] || usage_die '用法：xm xray route default direct|OUTBOUND|balancer:TAG'; require_root; with_state_transaction xray-route _xray_route_default "$3";;
        test) shift 2; require_root; xray_route_test "$@";;
        strategy) xray_route_strategy "${3:-}";;
        *) usage_die '用法：xm xray route add|remove|default|test ...';;
      esac;;
    *) usage_die '用法：xm xray routing|outbound|balancer|route ...';;
  esac
}


# Connectivity test for outbounds (3x-ui "test outbound"): each tag gets a
# throwaway loopback SOCKS inbound routed to it; the full outbound list is
# kept so chained (--via) outbounds work. Nothing touches the live service.
xray_outbound_test() (
  local only=${1:-} routing tags tag dir port pid='' result url="${SBM_XRAY_TEST_URL:-https://www.gstatic.com/generate_204}" failed=0
  [[ -x "$SBM_XRAY_BIN" ]] || die 'Xray 尚未安装。'
  routing=$(xray_routing_render "$SBM_STATE") || return 1
  tags=$(jq -r '.outbounds[] | select(.protocol!="blackhole") | .tag' <<<"$routing")
  if [[ -n "$only" ]]; then grep -qxF "$only" <<<"$tags" || die "出站不存在：$only"; tags=$only; fi
  dir=$(mktemp -d "$SBM_RUN/outbound-test.XXXXXX") || return 1
  pid=''
  trap '[[ -z "$pid" ]] || kill "$pid" 2>/dev/null || true; rm -rf -- "$dir"' EXIT
  printf '%-20s %-10s %s\n' 出站 结果 耗时
  while IFS= read -r tag; do
    port=$(node_choose_port tcp) || return 1
    jq --arg tag "$tag" --argjson port "$port" '{log:{loglevel:"none"},
      inbounds:[{tag:"test-in",listen:"127.0.0.1",port:$port,protocol:"socks",settings:{udp:false}}],
      outbounds:([.outbounds[] | select(.tag==$tag)] + [.outbounds[] | select(.tag!=$tag)]),
      routing:{rules:[{type:"field",inboundTag:["test-in"],outboundTag:$tag}]}}' <<<"$routing" >"$dir/config.json" || return 1
    XRAY_LOCATION_ASSET="${SBM_XRAY_ASSET_DIR:-$SBM_VAR/xray-assets}" "$SBM_XRAY_BIN" run -config "$dir/config.json" >"$dir/log" 2>&1 & pid=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do ss -H -ltn 2>/dev/null | pipe_has ":$port " && break; sleep 0.2; done
    if result=$(curl -s -o /dev/null -w '%{http_code} %{time_total}' --max-time 10 -x "socks5h://127.0.0.1:$port" "$url") \
      && [[ "${result%% *}" =~ ^(204|200)$ ]]; then
      printf '%-20s %-10s %s ms\n' "$tag" 通 "$(awk -v t="${result#* }" 'BEGIN{printf "%.0f", t*1000}')"
    else
      printf '%-20s %-10s %s\n' "$tag" 不通 "$([[ "${result%% *}" == 000 ]] && echo '连接失败或超时' || echo "HTTP ${result%% *}")"; failed=1
    fi
    kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; pid=''
  done <<<"$tags"
  return "$failed"
)


# Which outbound would the live rules pick for DOMAIN|IP[:PORT]? A throwaway
# core runs the current routing with every outbound replaced by a blackhole of
# the same tag, so no traffic leaves; the access log records the decision.
# Rules scoped to a node or user (inboundTag/user) cannot match this probe.
xray_route_test() (
  local target=${1:?用法：xm xray route test DOMAIN|IP[:PORT] [--network tcp|udp]} host port routing dir pid='' lport line
  host=${target%:*}; port=${target##*:}; [[ "$port" != "$target" && "$port" =~ ^[0-9]+$ ]] || { host=$target; port=443; }
  host=${host#[}; host=${host%]}
  validate_domain "$host" || validate_ipv4 "$host" || validate_ipv6 "$host" || die "无效目标：$host"
  [[ -x "$SBM_XRAY_BIN" ]] || die 'Xray 尚未安装。'
  routing=$(xray_routing_render "$SBM_STATE") || return 1
  dir=$(mktemp -d "$SBM_RUN/route-test.XXXXXX") || return 1
  trap '[[ -z "$pid" ]] || kill "$pid" 2>/dev/null || true; rm -rf -- "$dir"' EXIT
  lport=$(node_choose_port tcp) || return 1
  jq --argjson port "$lport" --arg log "$dir/access.log" '{
      log:{loglevel:"warning",access:$log},
      inbounds:[{tag:"route-test",listen:"127.0.0.1",port:$port,protocol:"socks",settings:{udp:false}}],
      outbounds:[.outbounds[] | {tag,protocol:"blackhole"}],
      # Blackholes never pass health checks, so balancers pick at random here.
      routing:(.routing | if .balancers then .balancers |= map(.strategy={type:"random"} | del(.fallbackTag)) else . end)}' <<<"$routing" >"$dir/config.json" || return 1
  XRAY_LOCATION_ASSET="${SBM_XRAY_ASSET_DIR:-$SBM_VAR/xray-assets}" "$SBM_XRAY_BIN" run -config "$dir/config.json" >"$dir/log" 2>&1 & pid=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do ss -H -ltn 2>/dev/null | pipe_has ":$lport " && break; sleep 0.2; done
  curl -s -o /dev/null --max-time 3 -x "socks5h://127.0.0.1:$lport" "http://$(format_hostport "$host" "$port")/" || true
  for _ in 1 2 3 4 5; do [[ -s "$dir/access.log" ]] && break; sleep 0.2; done
  line=$(grep -m1 'accepted' "$dir/access.log" 2>/dev/null || true)
  [[ -n "$line" ]] || { log_error "未能得到路由结果；日志：$(tail -1 "$dir/log" 2>/dev/null)"; return 1; }
  local chosen balancer
  chosen=$(sed -E 's/.*\[route-test (->|>>) ([^]]+)\].*/\2/' <<<"$line")
  balancer=$(jq -r --arg t "$chosen" '[.routing.balancers[]? | select(.selector|index($t)) | .tag] | join(",")' <<<"$routing")
  printf '%s:%s → %s%s\n' "$host" "$port" "${balancer:+负载均衡 $balancer（}${chosen}${balancer:+ 为其成员，实际出口由策略决定）}"
)


xray_dns_cli() {
  local action=${1:-show} servers strategy=UseIP fakedns=false server
  case "$action" in
    show) jq '(.xray_routing.dns // "未设置（使用系统 DNS）"), {domain_strategy:(.xray_routing.domain_strategy // "AsIs")}' "$SBM_STATE";;
    set)
      servers=${2:?用法：xm xray dns set SERVER[,SERVER] [--strategy UseIP|UseIPv4|UseIPv6] [--fakedns]}; shift 2
      while (($#)); do case "$1" in --strategy) strategy=${2:?}; shift 2;; --fakedns) fakedns=true; shift;; *) usage_die "未知参数：$1";; esac; done
      [[ "$strategy" =~ ^(UseIP|UseIPv4|UseIPv6)$ ]] || die '查询策略只能是 UseIP、UseIPv4 或 UseIPv6。'
      for server in ${servers//,/ }; do
        [[ "$server" =~ ^((https|https\+local|tcp|tcp\+local|quic\+local)://[^[:space:]]+|localhost|[0-9a-fA-F.:]+)$ ]] \
          || die "无效 DNS 服务器：$server（示例：1.1.1.1、https://1.1.1.1/dns-query、localhost）"
      done
      require_root
      with_state_transaction xray-dns _xray_routing_commit '.xray_routing.dns={servers:($s|split(",")),query_strategy:$q,fakedns:$f}' '' \
        --arg s "$servers" --arg q "$strategy" --argjson f "$fakedns" || return 1
      log_ok "Xray DNS：$servers（$strategy$([[ "$fakedns" == true ]] && echo '，FakeDNS')）";;
    clear) require_root; with_state_transaction xray-dns _xray_routing_commit 'del(.xray_routing.dns)' '' || return 1; log_ok '已恢复系统 DNS。';;
    *) usage_die '用法：xm xray dns show|set SERVERS [--strategy UseIP|UseIPv4|UseIPv6] [--fakedns]|clear';;
  esac
}

xray_route_strategy() {
  local value=${1:?用法：xm xray route strategy AsIs|IPIfNonMatch|IPOnDemand}
  [[ "$value" =~ ^(AsIs|IPIfNonMatch|IPOnDemand)$ ]] || die '域名策略只能是 AsIs、IPIfNonMatch 或 IPOnDemand。'
  require_root
  with_state_transaction xray-route _xray_routing_commit '.xray_routing.domain_strategy=$v' '' --arg v "$value" || return 1
  log_ok "路由域名策略：$value"
}

# Access log is off by default: without it Xray prints every connection to
# stdout (the journal), which costs disk and keeps users' destinations.
xray_access_log_cli() {
  local value=${1:-status} candidate
  case "$value" in
    status) jq -r 'if .settings.xray_access_log==true then "访问日志：开启（xm logs access 查看）" else "访问日志：关闭" end' "$SBM_STATE";;
    on|off)
      require_root
      _xray_access_log_set() {
        candidate=$(state_candidate) || return 1
        jq --argjson v "$([[ "$1" == on ]] && echo true || echo false)" '.settings.xray_access_log=$v' "$SBM_STATE" >"$candidate" || { rm -f "$candidate"; return 1; }
        apply_candidate_state "$candidate" xray-access-log || { rm -f "$candidate"; return 1; }
        rm -f "$candidate"
      }
      with_state_transaction xray-access-log _xray_access_log_set "$value" || return 1
      log_ok "访问日志已$([[ "$value" == on ]] && echo 开启 || echo 关闭)。";;
    *) usage_die '用法：xm xray log access on|off|status';;
  esac
}
