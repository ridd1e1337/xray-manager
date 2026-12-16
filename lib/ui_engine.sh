#!/usr/bin/env bash
# shellcheck shell=bash
# Core-specific part of ui.sh (which loads this file); what is shared with
# sb-manager is in ui.sh.

# Worker return codes: back, session exit, uninstalled, reload, cancel, redraw,
# and return to the main menu (200–206).
# A fresh Bash process preserves errexit; wrapping functions in `if` or `||`
# would disable it inside the backend and could let failed actions continue.
ui_worker_allowed() {
  case "$1" in
    ui_issue_certificate|ui_node_finish_menu|node_share|ui_add_node|ui_vless_add|ui_vless_edit|ui_stream_node_add|ui_wireguard_add|ui_tunnel_add|ui_tools_menu|ui_xray_basics_menu|ui_user_menu|ui_xray_routing_menu|ui_manage_nodes|ui_share_export_menu|ui_cert_menu|ui_tunnel_menu|ui_update_menu|ui_xray_menu|ui_manager_auto_menu|ui_uninstall_menu|ui_nginx_stream_menu|ui_settings_menu|ui_tcp_tuning_menu|ui_firewall_menu|ui_vps_menu|ui_site443_menu|ui_vps_upkeep_menu|ui_vps_init_menu|ui_vps_network_menu|ui_caddy_menu|ui_openlist_menu|ui_reality_menu|ui_maintenance_menu|ui_substore_guide|ui_notification_health_menu|ui_traffic_menu|ui_network_benchmark_menu|ui_traffic_group_menu|ui_shaping_menu|ui_tunnel_routes_menu|ui_substore_menu|ui_config_menu|ui_bbr_menu|ui_hy2_buffer_menu|ui_outbound_menu|ui_substore_sources_menu|ui_subscription_menu|status_summary|show_logs|xray_traffic) return 0;;
    *) return 1;;
  esac
}

ui_header() {
  local service_state enabled tunnel_state mux_state traffic_count notify_state health_state
  ui_clear
  # The Xray version only changes through update/rollback, which reset this.
  [[ -n "${SBM_UI_XRAY_VERSION:-}" ]] || SBM_UI_XRAY_VERSION=$(xray_current_version 2>/dev/null || echo 未安装)
  IFS=$'\t' read -r enabled tunnel_state mux_state traffic_count notify_state health_state < <(jq -r '[
    ([.nodes[]? | select(.enabled)] | length),
    (.tunnel.mode | if .=="none" then "未启用" elif .=="quick" then "临时域名" elif .=="fixed" then "固定域名" else "多域名路由" end),
    (if .nginx_stream.enabled then ((.nginx_stream.port|tostring) + "/TCP") else "未启用" end),
    ([.nodes[]? | select(.traffic.enabled==true)] | length),
    (if .notifications.enabled then .notifications.provider else "未启用" end),
    (if .health.enabled then "已启用" else "未启用" end)] | @tsv' "$SBM_STATE")
  if [[ "$SBM_SKIP_INIT" == 1 ]]; then service_state='不接管服务'
  elif (( enabled == 0 )); then service_state='待机'
  elif service_active "$SBM_SERVICE"; then service_state='运行中'
  else service_state='未运行'; fi
  printf '%s╭──────────────────── xray-manager ────────────────────╮%s\n' "$C_CYAN" "$C_RESET"
  printf '  版本 %-18s Xray %-16s\n' "$SBM_VERSION" "$SBM_UI_XRAY_VERSION"
  printf '  Xray 服务 %-13s 启用节点 %-16s\n' "$service_state" "$enabled"
  printf '  服务管理 %-14s CF Tunnel %-18s\n' "$(init_system_label)" "$tunnel_state"
  printf '  TCP 端口共用 %-10s 流量控制 %s 个节点\n' "$mux_state" "$traffic_count"
  printf '  通知 %-18s 健康检查 %-16s\n' "$notify_state" "$health_state"
  printf '%s╰─────────────────────────────────────────────────────╯%s\n\n' "$C_CYAN" "$C_RESET"
}

# Listen address as a plain-language choice; the current value is the default.
ui_choose_listen() {
  local -n __listen=$1
  local current=${2:-::} choice value def
  case "$current" in '::') def=1;; 0.0.0.0) def=2;; 127.0.0.1) def=3;; ::1) def=4;; *) def=5;; esac
  printf '\n监听地址（决定谁能连到这个端口）：\n'
  printf '1. 公网 IPv4 + IPv6（::，推荐，客户端直接连接本机）\n'
  printf '2. 仅公网 IPv4（0.0.0.0，本机 IPv6 不可用或不想开放 IPv6 时）\n'
  printf '3. 仅本机 IPv4（127.0.0.1，外部连不上；前面另有 Nginx/Caddy/CF Tunnel 转发时用）\n'
  printf '4. 仅本机 IPv6（::1，同上，用于 IPv6 回环）\n'
  printf '5. 指定某个网卡 IP（多 IP 机器只在其中一个 IP 上监听）%s\n' "$([[ $def == 5 ]] && printf '，当前 %s' "$current")"
  printf '0. 返回\n'
  ui_menu_choice choice '选择监听地址（回车=推荐/当前）' 5 "$def" || return 1
  case "$choice" in
    1) __listen='::';; 2) __listen=0.0.0.0;; 3) __listen=127.0.0.1;; 4) __listen=::1;;
    5) value=$([[ $def == 5 ]] && printf '%s' "$current")
       prompt_value value '本机 IP 地址' "$value" || return 1
       [[ "$value" =~ ^[0-9a-fA-F:.]+$ ]] || { log_error '请输入 IP 地址。'; return 1; }
       __listen=$value;;
    *) return 1;;
  esac
}

# uTLS client fingerprints supported by Xray clients.
ui_choose_fingerprint() {
  local -n __fp=$1
  local current=${2:-chrome} choice i def=1 custom
  local -a fps=(chrome firefox safari ios android edge 360 qq random randomized randomizednoalpn)
  local -a desc=('Chrome（推荐，最常见）' 'Firefox' 'Safari（macOS）' 'iOS（iPhone/iPad）' 'Android（OkHttp）' 'Edge' '360 浏览器' 'QQ 浏览器'
    'random：每次随机选一种常见浏览器' 'randomized：随机生成指纹' 'randomizednoalpn：随机生成且不带 ALPN')
  printf '\n客户端 TLS 指纹（伪装成哪种浏览器的握手；只写入分享链接/客户端配置）：\n'
  for i in "${!fps[@]}"; do
    printf '%d. %s\n' "$((i + 1))" "${desc[$i]}"
    [[ "${fps[$i]}" != "$current" ]] || def=$((i + 1))
  done
  printf '%d. 手动输入%s\n' "$(( ${#fps[@]} + 1 ))" "$([[ " ${fps[*]} " == *" $current "* ]] || printf '（当前 %s）' "$current")"
  [[ " ${fps[*]} " == *" $current "* ]] || def=$(( ${#fps[@]} + 1 ))
  printf '0. 返回\n'
  ui_menu_choice choice '选择指纹（回车=推荐/当前）' "$(( ${#fps[@]} + 1 ))" "$def" || return 1
  if (( choice >= 1 && choice <= ${#fps[@]} )); then __fp=${fps[$((choice - 1))]}
  elif (( choice == ${#fps[@]} + 1 )); then
    custom=$current; prompt_value custom '指纹名称' "$custom" || return 1
    [[ "$custom" =~ ^[a-z0-9_]+$ ]] || { log_error '指纹名称只能包含小写字母、数字和下划线。'; return 1; }
    __fp=$custom
  else return 1; fi
}

# Collect related transport/security fields before changing a node. Editing
# submits one candidate so switching families never applies a half profile.
ui_vless_collect() {
  local -n __vless_args=$1 __vless_domain=$2 __vless_transport=$3
  local node=${4:-'{}'} transport security flow domain choice host path service_name mode sni fingerprint alpn insecure packet listen
  local handshake_server handshake_port advanced inbound outbound transport_json tls_json encryption_choice pair encryption decryption
  local current_transport current_security auth current_auth
  __vless_args=()
  listen=$(jq -r '.listen // "::"' <<<"$node") || return 1
  ui_choose_listen listen "$listen" || return 1
  __vless_args+=(--listen "$listen")
  current_transport=$(jq -r '.xray.inbound.streamSettings.network // "raw"' <<<"$node") || return 1
  case "$current_transport" in tcp) current_transport=raw;; websocket) current_transport=ws;; splithttp) current_transport=xhttp;; mkcp) current_transport=kcp;; esac
  printf '\n当前传输：%s\n' "$current_transport"
  printf '1. TCP / RAW\n2. WebSocket\n3. gRPC\n4. HTTPUpgrade\n5. XHTTP\n6. mKCP\n7. Hysteria 传输\n0. 返回\n'
  local -A __tidx=([raw]=1 [ws]=2 [grpc]=3 [httpupgrade]=4 [xhttp]=5 [kcp]=6 [hysteria]=7)
  ui_menu_choice choice '选择 VLESS 传输（回车=推荐）' 7 "${__tidx[$current_transport]:-1}" || return 1
  case "$choice" in 1) transport=raw;; 2) transport=ws;; 3) transport=grpc;; 4) transport=httpupgrade;; 5) transport=xhttp;; 6) transport=kcp;; 7) transport=hysteria;; *) return 1;; esac
  current_security=$(jq -r '.xray.inbound.streamSettings.security // .security // "reality"' <<<"$node") || return 1
  printf '当前安全层：%s\n' "$current_security"
  if [[ "$transport" == hysteria ]]; then
    security=tls
    printf 'Hysteria 传输使用 TLS。\n'
  elif [[ "$transport" == raw || "$transport" == xhttp || "$transport" == grpc ]]; then
    printf '1. TLS\n2. Reality\n3. 不使用 TLS / Reality\n0. 返回\n'
    ui_menu_choice choice '选择安全层（回车=推荐）' 3 "$(case "$current_security" in tls) echo 1;; none) echo 3;; *) echo 2;; esac)" || return 1
    case "$choice" in 1) security=tls;; 2) security=reality;; 3) security=none;; *) return 1;; esac
  else
    printf '1. TLS\n2. 不使用 TLS / Reality\n0. 返回\n'
    ui_menu_choice choice '选择安全层（回车=推荐）' 2 "$([[ "$current_security" == none ]] && echo 2 || echo 1)" || return 1
    case "$choice" in 1) security=tls;; 2) security=none;; *) return 1;; esac
  fi
  __vless_args+=(--transport "$transport" --security "$security")
  domain=$(jq -r '.domain // ""' <<<"$node") || return 1
  case "$security" in
    tls)
      prompt_value domain 'TLS 证书域名' "$domain" || return 1
      validate_domain "$domain" || { log_error '请输入有效的 TLS 域名。'; return 1; }
      __vless_args+=(--domain "$domain");;
    reality)
      domain=${domain:-$SBM_RECOMMENDED_REALITY_SNI}
      prompt_value domain 'Reality SNI' "$domain" || return 1
      handshake_server=$(jq -r --arg domain "$domain" '.handshake_server // $domain' <<<"$node") || return 1
      handshake_port=$(jq -r '.handshake_port // 443' <<<"$node") || return 1
      prompt_value handshake_server 'Reality 目标域名或 IP' "$handshake_server" || return 1
      prompt_value handshake_port 'Reality 目标端口' "$handshake_port" || return 1
      # Advisory only: a custom target that fails the check still works for
      # the operator who knows better, but most users want a warning.
      if [[ "$handshake_port" == 443 && "$handshake_server" != "$SBM_RECOMMENDED_REALITY_SNI" ]] && validate_domain "$handshake_server"; then
        tools_reality_check "$handshake_server" || log_warn '该目标不满足 REALITY 推荐条件，客户端可能无法连接；建议换一个网站（如 www.apple.com）。'
      fi
      __vless_args+=(--domain "$domain" --handshake-server "$handshake_server" --handshake-port "$handshake_port");;
    none) domain=''; printf '公网明文入口需启用 VLESS 加密；本机反代可使用回环监听。\n';;
  esac
  case "$transport" in
    ws|httpupgrade|xhttp)
      host=$(jq -r --arg network "$transport" '
        if $network=="ws" then (.xray.inbound.streamSettings.wsSettings.host // .xray.inbound.streamSettings.wsSettings.headers.Host // "")
        elif $network=="httpupgrade" then (.xray.inbound.streamSettings.httpupgradeSettings.host // "")
        else (.xray.inbound.streamSettings.xhttpSettings.host // .xray.inbound.streamSettings.splithttpSettings.host // "") end' <<<"$node") || return 1
      path=$(jq -r --arg network "$transport" '
        if $network=="ws" then (.xray.inbound.streamSettings.wsSettings.path // "/")
        elif $network=="httpupgrade" then (.xray.inbound.streamSettings.httpupgradeSettings.path // "/")
        else (.xray.inbound.streamSettings.xhttpSettings.path // .xray.inbound.streamSettings.splithttpSettings.path // "/") end' <<<"$node") || return 1
      ui_prompt_optional host 'Host' "$host" || return 1
      prompt_value path '请求路径' "$path" || return 1
      __vless_args+=(--host "$host" --path "$path")
      if [[ "$transport" == xhttp ]]; then
        mode=$(jq -r '.xray.inbound.streamSettings.xhttpSettings.mode // .xray.inbound.streamSettings.splithttpSettings.mode // "auto"' <<<"$node") || return 1
        printf 'XHTTP 模式：auto / packet-up / stream-up / stream-one\n'
        prompt_value mode 'XHTTP 模式' "$mode" || return 1
        __vless_args+=(--xhttp-mode "$mode")
      fi;;
    grpc)
      service_name=$(jq -r '.xray.inbound.streamSettings.grpcSettings.serviceName // ""' <<<"$node") || return 1
      ui_prompt_optional service_name 'gRPC serviceName' "$service_name" || return 1
      __vless_args+=(--service-name "$service_name");;
    kcp)
      printf 'mKCP 可设置 mtu、tti、uplinkCapacity 等字段，留空保留默认值。\n'
      prompt_value transport_json 'mKCP JSON 或 @文件' '' || return 1
      [[ -z "$transport_json" ]] || __vless_args+=(--transport-json "$transport_json");;
    hysteria)
      current_auth=$(jq -r '.xray.inbound.streamSettings.hysteriaSettings.auth // ""' <<<"$node") || return 1
      prompt_secret auth 'Hysteria auth，留空保留或自动生成' || return 1
      [[ "$auth" != q ]] || { ui_cancel; return 1; }
      auth=${auth:-$current_auth}
      [[ -n "$auth" ]] || auth=$(random_password 24) || return 1
      transport_json=$(jq --arg auth "$auth" '(.xray.inbound.streamSettings.hysteriaSettings // {}) | .auth=$auth' <<<"$node") || return 1
      __vless_args+=(--transport-json "$transport_json");;
  esac
  if [[ "$security" != none ]]; then
    sni=$(jq -r --arg security "$security" --arg domain "$domain" '
      if $security=="reality" then (.xray.outbound.streamSettings.realitySettings.serverName // $domain)
      else (.xray.outbound.streamSettings.tlsSettings.serverName // $domain) end' <<<"$node") || return 1
    fingerprint=$(jq -r --arg security "$security" '
      if $security=="reality" then (.xray.outbound.streamSettings.realitySettings.fingerprint // "chrome")
      else (.xray.outbound.streamSettings.tlsSettings.fingerprint // "chrome") end' <<<"$node") || return 1
    prompt_value sni '客户端 SNI' "$sni" || return 1
    ui_choose_fingerprint fingerprint "$fingerprint" || return 1
    __vless_args+=(--tls-server-name "$sni" --fingerprint "$fingerprint")
    if [[ "$security" == tls ]]; then
      alpn=$(jq -r '(.xray.outbound.streamSettings.tlsSettings.alpn // []) | join(",")' <<<"$node") || return 1
      ui_prompt_optional alpn 'ALPN，逗号分隔' "$alpn" || return 1
      insecure=$(jq -r '.xray.outbound.streamSettings.tlsSettings.pinnedPeerCertSha256 // "" | if type=="array" then join(",") else . end' <<<"$node") || return 1
      printf '自签或私有 CA 证书请填写证书 SHA-256 指纹（Xray 已移除跳过验证）；输入 auto 读取本机证书。\n'
      ui_prompt_optional insecure '证书 SHA-256 指纹' "$insecure" || return 1
      if [[ "$insecure" == auto ]]; then
        insecure=$(openssl x509 -noout -fingerprint -sha256 -in "$SBM_CERTS/$domain/fullchain.pem" 2>/dev/null | sed 's/^.*=//; s/://g' | tr 'A-F' 'a-f') || insecure=''
        [[ -n "$insecure" ]] || { log_error "无法读取 $domain 的本机证书。"; return 1; }
        printf '证书指纹：%s\n' "$insecure"
      fi
      __vless_args+=(--alpn "$alpn" --allow-insecure false --pinned-cert-sha256 "$insecure")
    fi
  fi
  printf '\n1. 保留 VLESS 加密设置\n2. 不启用 VLESS 加密\n3. 自动生成 X25519 加密参数\n4. 自动生成 ML-KEM-768 加密参数\n5. 手动输入配对加密参数\n0. 返回\n'
  ui_menu_choice encryption_choice 'VLESS 加密（回车=保留）' 5 1 || return 1
  case "$encryption_choice" in
    1) ;;
    2) __vless_args+=(--vless-encryption none --vless-decryption none);;
    3|4)
      [[ -x "$SBM_XRAY_BIN" ]] || xray_install || return 1
      if [[ "$encryption_choice" == 3 ]]; then pair=$(xray_vless_keys x25519) || return 1
      else pair=$(xray_vless_keys mlkem768) || return 1; fi
      decryption=$(jq -er '.decryption' <<<"$pair") || return 1
      encryption=$(jq -er '.encryption' <<<"$pair") || return 1
      __vless_args+=(--vless-decryption "$decryption" --vless-encryption "$encryption");;
    5)
      prompt_secret decryption '服务端 decryption' || return 1
      [[ "$decryption" != q ]] || { ui_cancel; return 1; }
      prompt_secret encryption '客户端 encryption' || return 1
      [[ "$encryption" != q ]] || { ui_cancel; return 1; }
      [[ -n "$decryption" && -n "$encryption" ]] || { log_error '加密参数必须成对填写。'; return 1; }
      __vless_args+=(--vless-decryption "$decryption" --vless-encryption "$encryption");;
    *) return 1;;
  esac
  flow=$(jq -r '.flow // ""' <<<"$node") || return 1
  if [[ "$transport" == raw && "$security" != none ]]; then flow=${flow:-xtls-rprx-vision}
  else flow=''; fi
  printf 'Flow：xtls-rprx-vision，或输入 - 不使用 Flow。\n'
  if [[ "$transport" != raw ]]; then printf '非 RAW 传输默认关闭 Vision；高级组合须与 VLESS 加密及核心能力一致。\n'; fi
  ui_prompt_optional flow 'Flow' "$flow" || return 1
  __vless_args+=(--flow "$flow")
  packet=$(jq -r '.xray.packet_encoding // .xray.outbound.packetEncoding // "xudp"' <<<"$node") || return 1
  prompt_value packet 'UDP 封装 xudp/packetaddr/none' "$packet" || return 1
  __vless_args+=(--packet-encoding "$packet")
  prompt_value advanced '继续填写高级 JSON？y/N' N || return 1
  if [[ "$advanced" =~ ^[Yy]$ ]]; then
    printf 'JSON 可使用 @文件路径；留空保留，{} 清除对应扩展。服务器与客户端参数会一起校验。\n'
    printf '传输 JSON 可设置 headers、early data、gRPC multiMode、XHTTP extra/xmux 等原生字段。\n'
    prompt_value transport_json '传输设置 JSON' '' || return 1
    [[ -z "$transport_json" ]] || __vless_args+=(--transport-json "$transport_json")
    if [[ "$security" != none ]]; then
      prompt_value tls_json '服务端 TLS/Reality 设置 JSON' '' || return 1
      [[ -z "$tls_json" ]] || __vless_args+=(--tls-json "$tls_json")
    fi
    prompt_value inbound 'Xray 完整入站扩展 JSON' '' || return 1
    prompt_value outbound 'Xray 完整客户端出站扩展 JSON' '' || return 1
    [[ -z "$inbound" ]] || __vless_args+=(--xray-inbound-json "$inbound")
    [[ -z "$outbound" ]] || __vless_args+=(--xray-outbound-json "$outbound")
  fi
  if [[ "$security" == tls ]]; then __vless_domain=$domain
  else __vless_domain=''; fi
  __vless_transport=$transport
}

ui_vless_add() {
  local name address port vless_domain vless_transport kind choice sites='' site_server site_domain
  local -a vless_args=()
  # Websites already on this server make the best REALITY camouflage.
  if ! jq -e '.reality_site.enabled==true' "$SBM_STATE" >/dev/null 2>&1; then sites=$(reality_site_local_sites); fi
  if [[ -n "$sites" ]]; then
    printf '检测到本机网站：%s\n' "$(cut -f2 <<<"$sites" | paste -sd ' ' | sed 's/ /、/g')"
    printf '1. 推荐：VLESS + REALITY + Vision，借用本机网站伪装并与它共用 443\n2. VLESS + REALITY + Vision，借用外部网站（如 www.apple.com）\n3. 自定义传输、安全层与加密\n0. 返回\n'
    ui_menu_choice choice '添加方式（回车=推荐）' 3 1 || return 1
    case "$choice" in
      1) ui_reality_pick_site site_server site_domain "$sites" || return 1
         reality_site_setup "$site_domain" "$site_server" '' false; return $?;;
      2) choice=1;; 3) choice=2;; *) return 1;;
    esac
  else
    printf '1. 推荐：VLESS + REALITY + Vision（只需选端口，其余自动）\n2. 自定义传输、安全层与加密\n0. 返回\n'
    ui_menu_choice choice '添加方式（回车=推荐）' 2 1 || return 1
  fi
  case "$choice" in
    1)
      # Public IP is detected automatically; ask only when detection fails.
      address=$(node_auto_address '' 2>/dev/null) || ui_prompt_server_address address '' || return 1
      ui_prompt_port port tcp '监听端口' 443 8443 9443 10443 || return 1
      ui_add_node_and_deliver vless --name 'VLESS Reality' --address "$address" --port "$port" --transport raw --security reality
      return $?;;
    2) ;;
    *) return 1;;
  esac
  prompt_value name '节点名称' VLESS || return 1
  ui_vless_collect vless_args vless_domain vless_transport '{}' || return 1
  ui_prompt_server_address address "$(ui_client_address_default "$vless_domain")" || return 1
  case "$vless_transport" in kcp|hysteria) kind=udp;; *) kind=tcp;; esac
  ui_prompt_port port "$kind" '监听端口' 443 8443 9443 10443 || return 1
  ui_add_node_and_deliver vless --name "$name" --address "$address" --port "$port" "${vless_args[@]}"
}

ui_vless_edit() {
  local id=$1 node choice vless_domain vless_transport inbound outbound
  local -a vless_args=()
  node=$(state_get_node "$id") || return 1
  local protocol; protocol=$(jq -r '.protocol' <<<"$node")
  [[ "$protocol" =~ ^(vless|vmess|trojan|shadowsocks)$ ]] || { log_error '此入口仅用于 VLESS/VMess/Trojan/Shadowsocks 节点。'; return 1; }
  if jq -e --arg id "$id" '.reality_site.enabled==true and .reality_site.node_id==$id' "$SBM_STATE" >/dev/null; then
    log_info '共用 443 的节点采用固定 Vision Reality 参数；请通过 Reality 网站菜单管理。'
    return 0
  fi
  printf '1. 编辑传输、安全层与加密\n2. 更新原生 Xray JSON\n3. 回落（RAW + TLS）\n4. 流量嗅探\n5. Socket 选项\n0. 返回\n'
  ui_menu_choice choice '传输参数' 5 || return 1
  if [[ "$protocol" != vless && "$choice" == 1 ]]; then
    log_info "更换传输或安全层：xm node set $id --transport ws|grpc|httpupgrade|xhttp|kcp|raw --security none|tls|reality …"
    return 0
  fi
  if [[ "$choice" == 3 && ! "$protocol" =~ ^(vless|trojan)$ ]]; then log_error '回落仅支持 VLESS/Trojan。'; return 1; fi
  case "$choice" in
    3)
      printf '当前回落：%s\n' "$(jq -c '.xray.inbound.settings.fallbacks // []' <<<"$node")"
      printf '1. 单一回落目标（端口或 地址:端口）\n2. 原生 fallbacks JSON 数组\n3. 清除回落\n0. 返回\n'
      ui_menu_choice choice '回落' 3 || return 1
      case "$choice" in
        1) prompt_value inbound '回落目标，如 80 或 127.0.0.1:8080' '80' || return 1; vless_args+=(--fallback-dest "$inbound");;
        2) prompt_value inbound 'fallbacks JSON 或 @文件路径' '[]' || return 1; vless_args+=(--fallbacks "$inbound");;
        3) vless_args+=(--fallbacks none);;
        *) return 0;;
      esac;;
    4)
      printf '当前嗅探：%s\n' "$(jq -c '.xray.inbound.sniffing // {enabled:false}' <<<"$node")"
      printf '1. 启用并改写目标\n2. 仅用于路由（routeOnly）\n3. 关闭\n0. 返回\n'
      ui_menu_choice choice '嗅探' 3 || return 1
      case "$choice" in 1) vless_args+=(--sniffing on);; 2) vless_args+=(--sniffing route-only);; 3) vless_args+=(--sniffing off);; *) return 0;; esac
      if ((choice != 3)); then
        prompt_value inbound '嗅探协议 http,tls,quic,fakedns' 'http,tls,quic' || return 1
        vless_args+=(--sniff-dest "$inbound")
      fi;;
    5)
      printf '当前 sockopt：%s\n' "$(jq -c '.xray.inbound.streamSettings.sockopt // {}' <<<"$node")"
      printf '1. TCP Fast Open 开/关\n2. 接收 PROXY protocol 开/关\n3. 原生 sockopt JSON\n0. 返回\n'
      ui_menu_choice choice 'Socket 选项' 3 || return 1
      case "$choice" in
        1) prompt_value inbound 'TCP Fast Open true/false' true || return 1; vless_args+=(--tcp-fast-open "$inbound");;
        2) prompt_value inbound '接收 PROXY protocol true/false' false || return 1; vless_args+=(--accept-proxy-protocol "$inbound");;
        3) prompt_value inbound 'sockopt JSON 或 @文件路径，{} 清除' '{}' || return 1; vless_args+=(--sockopt-json "$inbound");;
        *) return 0;;
      esac;;
    1) ui_vless_collect vless_args vless_domain vless_transport "$node" || return 1;;
    2)
      printf '输入单行 JSON 或 @文件路径；留空保留，{} 清除。XDrive 等特殊传输需完整成对配置。\n'
      prompt_value inbound 'Xray 服务端入站扩展' '' || return 1
      prompt_value outbound 'Xray 客户端出站扩展' '' || return 1
      [[ -z "$inbound" ]] || vless_args+=(--xray-inbound-json "$inbound")
      [[ -z "$outbound" ]] || vless_args+=(--xray-outbound-json "$outbound")
      ((${#vless_args[@]} > 0)) || return 0;;
    *) return 0;;
  esac
  node_vless_configure "$id" "${vless_args[@]}"
}

ui_user_menu() {
  local id=$1 choice user_id name value protocol
  local -a args=()
  protocol=$(state_get_node "$id" | jq -r '.protocol') || return 1
  user_stats "$id" || return 1
  printf '\n1. 添加用户\n2. 启用用户\n3. 停用用户\n4. 删除用户\n5. 轮换用户凭据\n6. 设置到期时间\n'
  local limited=0; [[ "$protocol" =~ ^(socks|http|mixed|tunnel)$ ]] || limited=1
  if (( limited )); then printf '7. 设置流量配额\n8. 设置在线 IP 上限\n9. 清零本周期流量\n'; fi
  printf '10. 清除全部限额\n11. 生成该用户的动态订阅（含用量与到期信息）\n'
  printf '12. 批量添加用户\n13. 在线用户与 IP\n14. 删除流量耗尽或已到期的用户\n15. 首次使用后才开始计时的有效期\n16. 按日/周/月重置流量\n17. 修改本周期已用流量\n18. 导出用户（迁移到同协议节点）\n19. 导入用户\n0. 返回\n'
  ui_menu_choice choice '用户操作' 19 || return 0
  [[ "$choice" != 0 ]] || return 0
  case "$choice" in
    12)
      local count prefix quota days
      prompt_value count '数量（1-1000）' 10 || return 1
      prompt_value prefix '用户 ID 前缀' user || return 1
      args=()
      if (( limited )); then
        ui_prompt_optional quota '每人流量配额（如 50G，留空不限）' '' || return 1; [[ -z "$quota" ]] || args+=(--quota "$quota")
        ui_prompt_optional value '每人在线 IP 上限（留空不限）' '' || return 1; [[ -z "$value" ]] || args+=(--ip-limit "$value")
      fi
      ui_prompt_optional days '有效天数（留空永久）' '' || return 1; [[ -z "$days" ]] || args+=(--days "$days")
      node_user_batch_add "$id" "$prefix" "$count" 1 "${args[@]}"; return $?;;
    13) user_online "$id"; return $?;;
    19)
      prompt_value value '用户导出文件路径' "$SBM_EXPORTS/user.json" || return 1
      user_import "$id" "$value"; return $?;;
    14) node_user_purge_depleted "$id"; return $?;;
  esac
  if [[ "$choice" != 1 ]]; then
    prompt_value user_id '用户 ID' "$(state_get_node "$id" | jq -r '.users[0].id')" || return 1
  fi
  case "$choice" in
    1)
      prompt_value user_id '新用户 ID（小写字母、数字、._-）' '' || return 1
      prompt_value name '显示名称' "$user_id" || return 1
      node_user_add "$id" "$user_id" "$name";;
    17) prompt_value value '已用流量（如 10G、0）' 0 || return 1; user_usage_set "$id" "$user_id" "$value";;
    18) prompt_value value '导出到文件' "$SBM_EXPORTS/$id-$user_id.json" || return 1; user_export "$id" "$user_id" "$value";;
    15)
      prompt_value value '首次产生流量后有效天数' 30 || return 1
      user_limit_cli "$id" "$user_id" --expire-after-first-use "$value";;
    16)
      (( limited )) || { log_error '该协议没有用户级流量统计。'; return 1; }
      printf '1. 每天（UTC 0 点）\n2. 每周\n3. 每月\n'; ui_menu_choice value '重置周期' 3 3 || return 0
      case "$value" in
        1) user_limit_cli "$id" "$user_id" --reset-period day;;
        2) prompt_value value '每周几重置（1=周一 … 7=周日）' 1 || return 1; user_limit_cli "$id" "$user_id" --reset-period week --reset-day "$value";;
        3) prompt_value value '每月几号重置（1-28）' 1 || return 1; user_limit_cli "$id" "$user_id" --reset-period month --reset-day "$value";;
      esac;;
    2) node_user_enable "$id" "$user_id";;
    3) node_user_disable "$id" "$user_id";;
    4) confirm "确认删除用户 $id/$user_id？" N && node_user_delete "$id" "$user_id";;
    5) node_rotate "$id" "$user_id";;
    6)
      prompt_value value '有效天数（从当前到期日或今天起算），none 取消到期' 30 || return 1
      if [[ "$value" == none ]]; then args=(--no-expiry); else args=(--days "$value"); fi
      user_limit_cli "$id" "$user_id" "${args[@]}";;
    7)
      (( limited )) || return 0
      prompt_value value '流量配额，如 100G；unlimited 取消' 100G || return 1
      args=(--quota "$value")
      if [[ "$value" != unlimited ]]; then
        prompt_value name '每月重置日 1-28，none 表示不重置' 1 || return 1
        args+=(--reset-day "$name")
      fi
      user_limit_cli "$id" "$user_id" "${args[@]}";;
    8)
      (( limited )) || return 0
      printf '超出上限会暂停该用户 10 分钟后自动重试；检查随流量周期任务运行。\n'
      prompt_value value '同时在线 IP 数；unlimited 取消' 2 || return 1
      user_limit_cli "$id" "$user_id" --ip-limit "$value";;
    9) (( limited )) && user_usage_reset "$id" "$user_id";;
    10) user_limit_cli "$id" "$user_id" --clear;;
    11)
      printf '1. Xray（v2rayN/v2rayNG 等）\n2. mihomo（Clash Verge/FlClash 等）\n3. sing-box\n'
      ui_menu_choice value '订阅格式' 3 || return 0
      case "$value" in 1) value=xray;; 2) value=mihomo;; 3) value=mixed;; *) return 0;; esac
      subscription_create_cli never "$value" --live --user "$id:$user_id";;
  esac
}

# Transport and security wizard for VMess, Trojan and Shadowsocks (3x-ui
# parity). Advanced fields go through the same native JSON extensions.
ui_stream_node_add() {
  local protocol=$1 name transport security domain address port choice path host service mode hs hp method json
  local -a args=()
  case "$protocol" in vmess) name=VMess;; trojan) name=Trojan;; *) name=Shadowsocks;; esac
  prompt_value name '节点名称' "$name" || return 1
  printf '1. TCP / RAW\n2. WebSocket\n3. gRPC\n4. HTTPUpgrade\n5. XHTTP\n6. mKCP\n0. 返回\n'
  ui_menu_choice choice '选择传输（回车=RAW）' 6 1 || return 1
  case "$choice" in 1) transport=raw;; 2) transport=ws;; 3) transport=grpc;; 4) transport=httpupgrade;; 5) transport=xhttp;; 6) transport=kcp;; *) return 1;; esac
  if [[ "$protocol" == trojan && "$transport" =~ ^(raw|grpc|xhttp)$ ]]; then
    printf '1. TLS\n2. Reality\n0. 返回\n'; ui_menu_choice choice '选择安全层（回车=Reality）' 2 2 || return 1
    case "$choice" in 1) security=tls;; 2) security=reality;; *) return 1;; esac
  elif [[ "$protocol" == trojan ]]; then security=tls
  else
    printf '1. 不使用 TLS\n2. TLS\n0. 返回\n'; ui_menu_choice choice '选择安全层（回车=不使用）' 2 1 || return 1
    case "$choice" in 1) security=none;; 2) security=tls;; *) return 1;; esac
  fi
  args+=(--transport "$transport" --security "$security")
  case "$security" in
    tls) ui_select_certificate_domain domain || { ui_cancel; return 1; }; args+=(--domain "$domain");;
    reality)
      domain=$SBM_RECOMMENDED_REALITY_SNI; hs=$domain; hp=443
      if ! ui_use_recommended; then
        prompt_value domain 'Reality SNI' "$domain" || return 1
        prompt_value hs 'Reality 握手目标' "$domain" || return 1
        prompt_value hp 'Reality 握手端口' 443 || return 1
        if [[ "$hp" == 443 && "$hs" != "$SBM_RECOMMENDED_REALITY_SNI" ]] && validate_domain "$hs"; then
          tools_reality_check "$hs" || log_warn '该目标不满足 REALITY 推荐条件，客户端可能无法连接；建议换一个网站。'
        fi
      fi
      args+=(--domain "$domain" --handshake-server "$hs" --handshake-port "$hp");;
  esac
  case "$transport" in
    ws|httpupgrade|xhttp)
      prompt_value path '请求路径' "/$(random_hex 6)" || return 1; args+=(--path "$path")
      ui_prompt_optional host 'Host（可留空）' '' || return 1; [[ -z "$host" ]] || args+=(--host "$host")
      if [[ "$transport" == xhttp ]]; then prompt_value mode 'XHTTP 模式 auto/packet-up/stream-up/stream-one' auto || return 1; args+=(--xhttp-mode "$mode"); fi;;
    grpc) prompt_value service 'gRPC serviceName' "$(random_hex 6)" || return 1; args+=(--service-name "$service");;
  esac
  if [[ "$protocol" == shadowsocks ]]; then
    printf '加密方式：2022-blake3-aes-128-gcm / 2022-blake3-aes-256-gcm / aes-256-gcm / chacha20-ietf-poly1305\n'
    prompt_value method '加密方式' 2022-blake3-aes-256-gcm || return 1; args+=(--method "$method")
  fi
  ui_prompt_server_address address "$(ui_client_address_default "${domain:-}")" || return 1
  if [[ "$transport" == kcp ]]; then ui_prompt_port port udp 'UDP 端口' 443 8443 9443 10443 || return 1
  else ui_prompt_port port tcp 'TCP 端口' 443 8443 9443 10443 || return 1; fi
  prompt_value json '填写 Xray 原生扩展 JSON（嗅探、sockopt、传输细节等）？y/N' N || return 1
  if [[ "$json" =~ ^[Yy]$ ]]; then
    prompt_value json 'Xray 服务端入站扩展 JSON 或 @文件' '{}' || return 1
    [[ "$json" == '{}' ]] || args+=(--xray-inbound-json "$json")
  fi
  ui_add_node_and_deliver "$protocol" --name "$name" --address "$address" --port "$port" "${args[@]}"
}

ui_wireguard_add() {
  local name address port mtu
  prompt_value name '节点名称' WireGuard || return 1
  ui_prompt_server_address address "$(ui_client_address_default '')" || return 1
  ui_prompt_port port udp 'UDP 端口' 51820 51821 443 8443 || return 1
  prompt_value mtu 'MTU' 1420 || return 1
  ui_add_node_and_deliver wireguard --name "$name" --address "$address" --port "$port" --mtu "$mtu"
}

ui_tunnel_add() {
  local name port target network choice
  prompt_value name '节点名称' Tunnel || return 1
  prompt_value port '本机监听端口' '' || return 1
  prompt_value target '转发目标 HOST:PORT' '' || return 1
  printf '1. TCP\n2. UDP\n3. TCP + UDP\n'; ui_menu_choice choice '转发网络' 3 || return 1
  case "$choice" in 1) network=tcp;; 2) network=udp;; 3) network=tcp,udp;; *) return 1;; esac
  ui_add_node_and_deliver tunnel --name "$name" --port "$port" --target "$target" --network "$network"
}

ui_add_node() {
  [[ ${SBM_DRY_RUN:-0} != 1 ]] || usage_die '添加节点不支持 --dry-run；请退出预览模式后再操作。'
  local choice domain address port name id obfs method security security_choice snell_obfs_choice snell_obfs_host snell_version_choice snell_mode_choice
  local hy2_obfs_choice hy2_min_packet_size hy2_max_packet_size hy2_disable_chrome hy2_bbr_profile hy2_brutal_debug hy2_realm_choice hy2_realm_id hy2_realm_ip hy2_realm_mapping
  local handshake_server handshake_port congestion_control network strict_mode wildcard_sni
  printf '%s\n' \
    '1. VLESS（RAW/WS/gRPC/HTTPUpgrade/XHTTP/mKCP，TLS/Reality/VLESS 加密）' \
    '2. VMess（任意传输，可选 TLS）' \
    '3. VMess + WebSocket + Cloudflare Tunnel' \
    '4. Trojan（任意传输，TLS/Reality）' \
    '5. Shadowsocks 2022 / AEAD（可选传输与 TLS）' \
    '6. Hysteria2' \
    '7. WireGuard' \
    '8. Tunnel 端口转发（dokodemo-door）' \
    '9. SOCKS5 / HTTP / mixed 认证代理' \
    '10. MASQUE（HTTP/3 connect-ip）' \
    '11. VLESS + WebSocket + Cloudflare Tunnel' \
    '12. VLESS + XHTTP + Cloudflare Tunnel' \
    '0. 返回'
  ui_menu_choice choice '选择协议' 12
  case "$choice" in
    11|12)
      local cf_type=vless-ws-cf cf_name='VLESS WS Cloudflare' cf_domain cf_address
      [[ "$choice" == 11 ]] || { cf_type=vless-xhttp-cf; cf_name='VLESS XHTTP Cloudflare'; }
      prompt_value cf_name '节点名称' "$cf_name" || return $?
      prompt_value cf_domain '固定 Tunnel 域名（Quick Tunnel 可留空）' '' || return $?
      prompt_value cf_address '客户端连接地址' "$(ui_client_address_default "$cf_domain")" || return $?
      local cf_args=("$cf_type" --name "$cf_name")
      [[ -z "$cf_domain" ]] || cf_args+=(--domain "$cf_domain")
      [[ -z "$cf_address" ]] || cf_args+=(--address "$cf_address")
      ui_add_node_and_deliver "${cf_args[@]}"
      return $?;;
    2) ui_stream_node_add vmess; return $?;;
    4) ui_stream_node_add trojan; return $?;;
    5) ui_stream_node_add shadowsocks; return $?;;
    7) ui_wireguard_add; return $?;;
    8) ui_tunnel_add; return $?;;
    10)
      local mq_name mq_domain mq_address mq_port
      prompt_value mq_name '节点名称' MASQUE || return $?
      ui_select_certificate_domain mq_domain || { ui_cancel; return $?; }
      ui_prompt_server_address mq_address "$(ui_client_address_default "$mq_domain")" || return $?
      ui_prompt_port mq_port udp 'UDP 端口（HTTP/3）' 443 8443 9443 10443 || return $?
      ui_add_node_and_deliver masque --name "$mq_name" --domain "$mq_domain" --address "$mq_address" --port "$mq_port"
      return $?;;
  esac
  # Map the remaining entries onto the shared wizard branches.
  case "$choice" in 1) choice=7;; 3) choice=1;; 6) choice=4;; 9) choice=11;; esac
  case "$choice" in
    1)
      prompt_value name '节点名称' 'VMess WS Cloudflare'; prompt_value domain '固定 Tunnel 域名（Quick Tunnel 可留空）' ''; prompt_value address '客户端连接地址' "$(ui_client_address_default "$domain")"
      local args=(vmess --name "$name")
      [[ -n "$domain" ]] && args+=(--domain "$domain")
      [[ -n "$address" ]] && args+=(--address "$address")
      ui_add_node_and_deliver "${args[@]}"
      ;;
    4)
      prompt_value name '节点名称' 'Hysteria2'; ui_select_certificate_domain domain || { ui_cancel; return $?; }; prompt_value address '客户端连接地址' "$(ui_client_address_default "$domain")"; ui_prompt_port port udp 'UDP 端口' 443 8443 9443 10443
      local -a hy2_args=(hy2 --name "$name" --domain "$domain" --address "$address" --port "$port")
      if ! ui_use_recommended; then
        printf '1. 不启用混淆\n2. Salamander\n'; ui_menu_choice hy2_obfs_choice '选择 Hysteria2 混淆' 2
        case "$hy2_obfs_choice" in
          1) ;;
          2) hy2_args+=(--obfs salamander) ;;
          *) log_error '选择无效'; return $? ;;
        esac
        ui_prompt_optional hy2_realm_choice '伪装网站 URL（masquerade，可留空）' '' || return $?
        [[ -z "$hy2_realm_choice" ]] || hy2_args+=(--masquerade "$hy2_realm_choice")
      fi
      ui_add_node_and_deliver "${hy2_args[@]}"
      ;;
    7) ui_vless_add;;
    11)
      local proxy_type proxy_listen
      prompt_value proxy_type '代理类型（socks/http/mixed）' 'mixed'
      prompt_value proxy_listen '监听地址（127.0.0.1/::1/0.0.0.0/::）' '127.0.0.1'
      prompt_value address '客户端连接地址' "$(ui_proxy_address_default "$proxy_listen")"
      ui_prompt_port port tcp '监听端口' 1080 1081 8080 8081
      prompt_value name '节点名称' '认证代理'
      ui_add_node_and_deliver "$proxy_type" --listen "$proxy_listen" --address "$address" --port "$port" --name "$name"
      ;;
    0) return $?;; *) log_error '选择无效';;
  esac
}

ui_manage_nodes() {
  local id=${1:-} action value remark region purpose line tags node max_action=13
  if [[ -z "$id" ]]; then
    ui_select_node id || { ui_page_back; return $?; }
    if [[ ${SBM_UI_WORKER:-0} == 1 ]]; then ui_open_submenu ui_manage_nodes "$id"; return $?; fi
  fi
  state_node_exists "$id" || { ui_page_back; return $?; }
  node=$(state_get_node "$id")
  node_show "$id"
  printf '\n1. 显示导入内容\n2. 启用节点\n3. 停用节点\n4. 修改端口\n5. 修改客户端地址\n6. 修改名称\n7. 修改备注、地区与标签\n8. 轮换凭据\n9. 删除节点\n10. 设置/延长节点有效期\n11. 清除节点到期策略\n'
  printf '12. 用户、流量与限额\n'
  if [[ $(jq -r '.protocol' <<<"$node") =~ ^(vless|vmess|trojan|shadowsocks)$ ]]; then printf '13. 传输、回落、嗅探与 Socket 参数\n'; else max_action=12; fi
  printf '0. 返回\n'
  ui_menu_choice action '选择操作' "$max_action"
  case "$action" in
    1) node_share "$id" 1;; 2) node_enable "$id";; 3) node_disable "$id";;
    4) prompt_value value '新端口' "$(jq -r '.port' <<<"$node")"; node_set "$id" --port "$value";;
    5) prompt_value value '新地址' "$(jq -r '.client_address // .server_address // ""' <<<"$node")"; node_set "$id" --address "$value";;
    6) prompt_value value '新名称' "$(jq -r '.name' <<<"$node")"; node_set "$id" --name "$value";;
    7)
      remark=$(jq -r '.metadata.remark' <<<"$(state_get_node "$id")"); region=$(jq -r '.metadata.region' <<<"$(state_get_node "$id")")
      purpose=$(jq -r '.metadata.purpose' <<<"$(state_get_node "$id")"); line=$(jq -r '.metadata.line' <<<"$(state_get_node "$id")")
      tags=$(jq -r '.metadata.tags|join(",")' <<<"$(state_get_node "$id")")
      ui_prompt_optional remark '备注' "$remark"; ui_prompt_optional region '地区' "$region"; ui_prompt_optional purpose '用途' "$purpose"
      ui_prompt_optional line '线路/运营商' "$line"; ui_prompt_optional tags '标签（逗号分隔）' "$tags"
      node_set "$id" --remark "$remark" --region "$region" --purpose "$purpose" --line "$line" --tags "$tags"
      ;;
    8) confirm '轮换后旧链接会立即失效，继续？' N && node_rotate "$id";;
    9) confirm "确认删除 $id？" N && node_delete "$id";;
    10) prompt_value value '续期天数（从当前到期日或今天起算）' '30'; node_expiry_cli "$id" --days "$value";;
    11) node_expiry_cli "$id" --clear;;
    12) ui_open_submenu ui_user_menu "$id";;
    13) [[ ! $(jq -r '.protocol' <<<"$node") =~ ^(vless|vmess|trojan|shadowsocks)$ ]] || ui_open_submenu ui_vless_edit "$id";;
  esac
}

ui_update_menu() {
  local c
  printf '1. 检查 Xray 更新\n2. Xray 管理（更新/指定版本/回滚/策略）\n3. 安装/更新 cloudflared\n4. 更新 acme.sh\n5. 检查脚本与 Caddy 更新\n6. 更新脚本与 Caddy\n7. 每日自动更新\n0. 返回\n'
  ui_menu_choice c '选择操作' 7
  case "$c" in
    1) core_check_update || true;;
    2) ui_open_submenu ui_xray_menu;;
    3) cloudflared_update;; 4) acme_update;;
    5) manager_update --check;;
    6) manager_update; if [[ ${SBM_UI_WORKER:-0} == 1 ]]; then exit 203; else exec "$SBM_BIN_DIR/xm"; fi;;
    7) ui_open_submenu ui_manager_auto_menu;;
  esac
}

ui_xray_menu() {
  local choice policy
  xray_status
  printf '\n1. 更新 Xray 最新版\n2. 指定 Xray 版本\n3. 生成并校验 Xray 配置\n4. 设置 Xray 自动更新策略\n5. 入站/出站流量统计\n6. 出站、WARP、负载均衡与路由\n7. 出站连通性测试\n8. 工具：生成密钥、REALITY 目标检查、证书哈希\n9. DNS、路由域名策略与访问日志\n0. 返回\n'
  ui_menu_choice choice '选择 Xray 操作' 9
  case "$choice" in
    1) core_update latest;;
    2) prompt_value policy 'Xray 版本号，如 26.11.9' '' || return 1; core_update "$policy";;
    3)
      [[ -x "$SBM_XRAY_BIN" ]] || { log_error '请先安装 Xray。'; return 1; }
      with_lock xray_render_validate || return 1
      log_ok "Xray 配置已生成：$SBM_CONFIG";;
    4)
      printf 'manual / notify / patch（同年月）/ stable（任意新版）\n'
      prompt_value policy '更新策略' "$(jq -r '.settings.core_update_policy // "notify"' "$SBM_STATE")"
      core_set_policy "$policy";;
    5) xray_traffic;;
    6) ui_open_submenu ui_xray_routing_menu;;
    7) xray_outbound_test || true;;
    8) ui_open_submenu ui_tools_menu;;
    9) ui_open_submenu ui_xray_basics_menu;;
  esac
}

ui_xray_basics_menu() {
  local choice value strategy
  xray_dns_cli show; xray_access_log_cli status
  printf '\n1. 设置 DNS 服务器\n2. 恢复系统 DNS\n3. 路由域名策略\n4. 开启访问日志\n5. 关闭访问日志\n6. 查看最近访问日志\n0. 返回\n'
  ui_menu_choice choice '选择操作' 6 || return 0
  case "$choice" in
    1)
      prompt_value value 'DNS 服务器（逗号分隔，如 1.1.1.1,https://dns.google/dns-query）' '1.1.1.1,8.8.8.8' || return 1
      prompt_value strategy '查询策略 UseIP/UseIPv4/UseIPv6' UseIP || return 1
      xray_dns_cli set "$value" --strategy "$strategy";;
    2) xray_dns_cli clear;;
    3)
      printf 'AsIs：只按域名匹配（默认）；IPIfNonMatch：域名未命中时解析后再按 IP 规则匹配；IPOnDemand：遇到 IP 规则就解析。\n'
      prompt_value value '域名策略' IPIfNonMatch || return 1; xray_route_strategy "$value";;
    4) xray_access_log_cli on;;
    5) xray_access_log_cli off;;
    6) show_logs access 50;;
  esac
}

ui_tools_menu() {
  local choice value
  printf '1. UUID\n2. X25519 密钥对（REALITY / VLESS 加密）\n3. WireGuard 密钥对\n4. ML-KEM-768 密钥对\n5. ML-DSA-65 密钥对\n6. VLESS 加密参数对\n7. ECH 配置\n8. REALITY 目标网站检查\n9. 证书 SHA-256（文件或 域名[:端口]）\n0. 返回\n'
  ui_menu_choice choice '选择工具' 9 || return 0
  case "$choice" in
    1) tools_cli uuid;; 2) tools_cli x25519;; 3) tools_cli wg;; 4) tools_cli mlkem768;; 5) tools_cli mldsa65;; 6) tools_cli vlessenc;;
    7) prompt_value value 'ECH 服务器名称' '' || return 1; tools_cli ech "$value";;
    8) prompt_value value '目标域名' "$SBM_RECOMMENDED_REALITY_SNI" || return 1; tools_cli reality-check "$value" || true;;
    9) prompt_value value '证书文件或 域名[:端口]' '' || return 1; tools_cli cert-hash "$value";;
  esac
}

ui_xray_routing_menu() {
  local choice tag value via strategy fallback
  local -a args=()
  xray_routing_show
  printf '\n1. 添加原生出站（SOCKS/HTTP/VLESS/Trojan/Shadowsocks 等 JSON）\n2. 添加 WARP（自动注册）\n3. 导入已有 WARP/WireGuard 参数\n4. 删除出站\n'
  printf '5. 设置负载均衡\n6. 删除负载均衡\n7. 添加分流规则\n8. 删除分流规则\n9. 设置默认出口\n10. geoip/geosite 数据（%s）\n11. 路由测试（某个域名/IP 会走哪个出口）\n12. 出站连通性测试\n13. 出站订阅（导入远程节点列表）\n0. 返回\n' \
    "$(xray_geo_installed && echo 已安装 || echo 未安装)"
  ui_menu_choice choice '路由操作' 13 || return 0
  case "$choice" in
    1)
      prompt_value tag '出站标签' '' || return 1
      prompt_value value 'Xray outbound JSON 或 @文件路径' '' || return 1
      ui_prompt_optional via '链式：经由哪个出站（留空直连）' '' || return 1
      xray_routing_cli outbound add "$tag" --json "$value" ${via:+--via "$via"};;
    2) xray_warp_cli --register;;
    3)
      prompt_secret value 'WireGuard 私钥' || return 1
      args=(--private-key "$value")
      prompt_value value 'IPv4 地址（如 172.16.0.2）' '172.16.0.2' || return 1; args+=(--address-v4 "$value")
      ui_prompt_optional value 'IPv6 地址' '' || return 1; [[ -z "$value" ]] || args+=(--address-v6 "$value")
      ui_prompt_optional value 'reserved（如 1,2,3）' '' || return 1; [[ -z "$value" ]] || args+=(--reserved "$value")
      xray_warp_cli "${args[@]}";;
    4) prompt_value tag '出站标签' '' || return 1; xray_routing_cli outbound remove "$tag";;
    5)
      prompt_value tag '负载均衡标签' pool || return 1
      prompt_value value '成员出站（逗号分隔）' '' || return 1
      prompt_value strategy '策略 random/roundRobin/leastPing/leastLoad' leastPing || return 1
      ui_prompt_optional fallback '全部不可用时回退出站' direct || return 1
      xray_routing_cli balancer set "$tag" --selectors "$value" --strategy "$strategy" ${fallback:+--fallback "$fallback"};;
    6) prompt_value tag '负载均衡标签' '' || return 1; xray_routing_cli balancer remove "$tag";;
    7)
      printf '匹配条件可组合：节点、用户、域名（domain:/full:/keyword:/regexp:/geosite:）、IP（CIDR 或 geoip:）。\n'
      xray_geo_installed || printf 'geosite:/geoip: 需先在本菜单 10 下载 geo 数据。\n'
      ui_prompt_optional value '节点 ID' '' || return 1; [[ -z "$value" ]] || args+=(--node "$value")
      ui_prompt_optional value '用户 NODE_ID:USER_ID' '' || return 1; [[ -z "$value" ]] || args+=(--user "$value")
      ui_prompt_optional value '域名' '' || return 1; [[ -z "$value" ]] || args+=(--domain "$value")
      ui_prompt_optional value 'IP（CIDR 或 geoip:cn、geoip:private）' '' || return 1; [[ -z "$value" ]] || args+=(--ip "$value")
      prompt_value value '出口：出站标签、block 或 balancer:标签' direct || return 1
      xray_routing_cli route add "${args[@]}" --to "$value";;
    8) prompt_value value '规则序号' '' || return 1; xray_routing_cli route remove "$value";;
    9) prompt_value value '默认出口 direct/标签/balancer:标签' direct || return 1; xray_routing_cli route default "$value";;
    10)
      xray_geo_status
      printf '\n1. 下载/更新（约 28 MiB，Loyalsoldier/v2ray-rules-dat）\n2. 删除\n0. 返回\n'
      ui_menu_choice value 'geo 数据' 2 || return 0
      case "$value" in 1) xray_geo_cli update;; 2) xray_geo_cli remove;; esac;;
    11) prompt_value value '域名或 IP[:端口]' www.google.com || return 1; xray_route_test "$value" || true;;
    12) xray_outbound_test || true;;
    13)
      xray_outsub_cli list
      printf '\n1. 添加订阅\n2. 立即刷新全部\n3. 删除订阅\n0. 返回\n'
      ui_menu_choice value '出站订阅' 3 || return 0
      case "$value" in
        1)
          prompt_value tag '订阅名称（同时作为负载均衡名与标签前缀）' sub || return 1
          prompt_value via '订阅地址 https://…' '' || return 1
          prompt_value strategy '负载均衡 leastPing/leastLoad/random/roundRobin/none' leastPing || return 1
          xray_outsub_cli add "$tag" "$via" --balancer "$strategy" && printf '把分流规则指向 balancer:%s 即可使用这些节点。\n' "$tag";;
        2) xray_outsub_cli refresh;;
        3) prompt_value tag '订阅名称' '' || return 1; xray_outsub_cli remove "$tag";;
      esac;;
  esac
}

ui_nginx_stream_menu() {
  local c id sni backend port node engine_choice
  nginx_stream_status
  printf '多个 TCP/TLS 节点按域名（SNI）共用一个公网端口；不同节点需使用不同域名。\n'
  printf '443 已有 Nginx/Caddy 网站：选择 8 自动接入；没有网站：选择 1 配置节点共用端口。\n'
  printf 'UDP/QUIC 不使用这套 TCP 分流；网站的 HTTP/3 也可能占用 UDP/443。\n'
  printf '\n1. 一键配置多个节点并启用 TCP/443 复用\n2. 添加单条 SNI 路由\n3. 删除 SNI 路由\n4. 启用 TCP 端口复用\n5. 停用复用，恢复独立端口\n6. 查看路由\n7. 切换复用方式\n8. 一键接入现有 Nginx/Caddy 网站并自动同步\n9. 恢复接入前的网站配置\n0. 返回\n'
  ui_menu_choice c '选择操作' 9
  case "$c" in
    1) ui_mux_auto_menu;;
    2)
      ui_select_node id || { ui_cancel; return $?; }
      node=$(state_get_node "$id")
      sni=$(nginx_stream_node_sni "$node" 2>/dev/null || true)
      prompt_value sni 'SNI 域名（必须与客户端 server_name 一致）' "$sni"
      prompt_value backend '后端端口（留空自动分配）' ''
      nginx_stream_route_add "$id" "$sni" "$backend"
      ;;
    3)
      prompt_value id '节点 ID' ''
      nginx_stream_route_remove "$id"
      ;;
    4)
      port=$(jq -r '.nginx_stream.port // 443' "$SBM_STATE")
      prompt_value port '公网端口' "$port"
      nginx_stream_enable "$port"
      ;;
    5) nginx_stream_disable;;
    6) nginx_stream_route_list;;
    8) website_mux_setup;;
    9) website_mux_detach;;
    7)
      printf '1. Nginx Stream\n2. 现有 Caddy L4\n0. 返回\n'
      ui_menu_choice engine_choice '选择复用方式' 2
      case "$engine_choice" in 1) mux_set_backend nginx;; 2) mux_set_backend caddy;; esac;;
  esac
}

ui_settings_menu() {
  local c v
  printf '设置 Xray 的地址、日志与出站。服务器防火墙、网站与网络调优在主菜单 12。\n'
  printf '1. 默认客户端连接地址\n2. 日志详细程度\n3. 出站 IPv4/IPv6 优先级\n4. 配置校验与修改差异\n5. 服务器换了 IP：更新公网地址、DNS 记录和分享链接\n0. 返回\n'
  ui_menu_choice c '选择设置' 5
  case "$c" in
    5) public_ip_refresh;;
    1) prompt_value v '域名或 IP' "$(jq -r '.settings.default_server_address // ""' "$SBM_STATE")"; settings_set_default_address "$v";;
    2) prompt_value v '日志级别 (trace/debug/info/warn/error/fatal/panic)' "$(jq -r '.settings.log_level' "$SBM_STATE")"; settings_set_log_level "$v";;
    3) ui_open_submenu ui_outbound_menu;;
    4) ui_open_submenu ui_config_menu;;
  esac
}

# Pick a local website ("server<TAB>domain" lines) or enter a new domain,
# for which an OpenList site is created.
ui_reality_pick_site() {
  local -n __server=$1 __domain=$2
  local sites=${3:-} choice i=0 line server_choice
  local -a rows=()
  [[ -n "$sites" ]] && mapfile -t rows <<<"$sites"
  printf '\n选择伪装用的网站（Xray 接管 443，普通访问照常进入该网站）：\n'
  for line in "${rows[@]}"; do i=$((i + 1)); printf '%d. %s（本机 %s 网站）\n' "$i" "${line#*$'\t'}" "${line%%$'\t'*}"; done
  printf '%d. 新域名：自动建一个 OpenList 网盘站\n0. 返回\n' "$((i + 1))"
  ui_menu_choice choice '选择网站（回车=推荐）' "$((i + 1))" 1 || return 1
  if (( choice >= 1 && choice <= i )); then
    line=${rows[$((choice - 1))]}; __server=${line%%$'\t'*}; __domain=${line#*$'\t'}; return 0
  fi
  (( choice == i + 1 )) || return 1
  prompt_value __domain '新网站域名（A 记录指向本机，Cloudflare 请用灰色云）' '' || return 1
  printf '1. Nginx（推荐，省内存）\n2. Caddy\n0. 返回\n'
  ui_menu_choice server_choice '选择网站程序' 2 1 || return 1
  case "$server_choice" in 1) __server=nginx;; 2) __server=caddy;; *) return 1;; esac
}

ui_reality_menu() {
  local choice domain server_choice server target
  if reality_origin_enabled; then reality_origin_status; else reality_site_status; fi
  printf '\n1. 一键建站与基础防护\n2. 接入网站与 Reality\n3. 恢复网站直接使用 443\n4. 再添加一个网站（OpenList 或反代本机端口）\n5. 接入手动添加的 Nginx 网站\n6. 移除添加的网站\n7. 与本机已有 Caddy/Nginx 网站共用 443（网站不动）\n0. 返回\n'
  ui_menu_choice choice '选择 Reality 操作' 7
  case "$choice" in
    7)
      reality_origin_scan_cli || return 1
      prompt_value domain '伪装域名（直连本机的网站，或新的灰云子域名）' '' || return 1
      prompt_value target '新子域名被探测时跳转到的网址（可留空）' '' || true
      reality_origin_setup "$domain" '' "$target";;
    3) if reality_origin_enabled; then confirm '移除 443 重定向和网站回落入口，并停用对应 Reality 节点？' N && reality_origin_detach; return; fi
      confirm '恢复网站直接使用 443，并停用对应 Reality 节点？' N && reality_site_detach;;
    1|2)
      ui_reality_pick_site server domain "$(reality_site_local_sites)" || return 1
      if [[ "$choice" == 1 ]]; then
        printf '安装并启用 UFW、Fail2ban，放行 SSH、80、443，保留已有规则。\n'
        reality_site_setup "$domain" "$server" '' true
      else reality_site_setup "$domain" "$server" '' false; fi;;
    4)
      prompt_value domain '新网站域名' '' || return 1
      printf '1. OpenList 网盘\n2. 反向代理到本机端口（例如已有的 Web 应用）\n0. 返回\n'
      ui_menu_choice server_choice '网站内容' 2 1 || return 1
      case "$server_choice" in
        1) reality_site_add "$domain" openlist;;
        2) prompt_value target '本机端口' '' || return 1; reality_site_add "$domain" "$target";;
      esac;;
    5)
      printf '在 Nginx 里照常写 listen 443 ssl 的网站后执行此项，它会被移到 Reality 后面。\n'
      reality_site_sync;;
    6) prompt_value domain '要移除的网站域名' '' || return 1; confirm "移除 $domain？" N && reality_site_remove "$domain";;
  esac
}

ui_substore_guide() {
  cat <<'EOF_GUIDE'
Sub-Store 是订阅整理工具：把本机、其他 VPS 或已有订阅里的节点合并成一份，
再按 Surge、mihomo/Clash 或 sing-box 等客户端格式导出。还可以在网页里改名、
筛选和分组。它不会创建代理线路，也不会让客户端支持原本不支持的协议。
只想用一个节点时，直接用主菜单 4 的分享内容即可；管理多份订阅时再用这里。

第一次使用（菜单 11 可自动完成前两步）：
  1. 安装并启用 Sub-Store。它默认只监听本机，通常使用 3002 端口。
  2. 接入本机节点。会创建 xray-manager 来源，并加入 xray-manager-all 组合。
  3. 选择“打开网页”，在自己的电脑上建立 SSH 转发，再打开浏览器地址。
     服务器只需要现有 SSH 端口，无需为 3002 开放 UFW。
  4. 在网页中打开 xray-manager-all 组合，选择你的客户端格式并导出/复制内容，
     然后导入客户端。Snell 单用户选择 Surge；多用户 Snell 请在主菜单 4 按用户导出。
  5. 要合并其他 VPS，选择“其他服务器来源”，填入那台服务器的动态订阅地址。
     来源机不必安装 Sub-Store，只需提供中心机可访问的订阅 URL。

“来源”是一份输入订阅；“组合”把多份来源放在一起；“动态订阅”在客户端刷新
时获取最新节点。节点修改不会主动推送到客户端，仍需刷新订阅。
SSH 转发只在连接保持期间可用。手机长期刷新订阅时，需要已有的 HTTPS 或
CF Tunnel 入口；localhost 地址不能直接当作公网订阅使用。
访问地址和订阅 URL 含凭据，请妥善保存，分享前不要泄露后端访问路径。
EOF_GUIDE
}

ui_subscription_menu() {
  local c base duration id items
  printf '1. 生成动态订阅地址\n2. 查看有效期与状态\n3. 撤销订阅地址\n4. 用户订阅节点名模板（当前：%s）\n0. 返回\n' "$(subscription_remark_cli show)"
  printf '提示：订阅地址不带 ?format 时会按客户端自动选择格式（Clash/mihomo、sing-box、v2rayN/Shadowrocket）。\n'
  ui_menu_choice c '选择操作' 4
  case "$c" in
    4)
      printf '变量：{name} 节点名 {user} 用户 {used} 已用 {total} 总量 {remaining} 剩余 {days} 剩余天数 {expire} 到期日\n'
      ui_prompt_optional items '模板（留空清除）' '{name} | 剩余 {remaining} | {days}天' || return 1
      if [[ -n "$items" ]]; then subscription_remark_cli set "$items"; else subscription_remark_cli clear; fi
      return $?;;
    1)
      base=$(jq -r --arg service "http://127.0.0.1:$SBM_SUBSCRIPTION_PORT" 'first(.tunnel.routes[]?|select(.service==$service and .path=="")|"https://"+.hostname) // ""' "$SBM_STATE")
      printf '公网入口需已通过 HTTPS/Tunnel 转发到本机订阅服务；SSH 转发可留空。\n'
      ui_prompt_optional base '已有 HTTPS 订阅入口（如 https://sub.example.com）' "$base"
      prompt_value duration '有效期（如 30d；never 持续有效，直至撤销）' 'never'
      local -a args=("$duration" mixed --live)
      [[ -z "$base" ]] || args+=(--base-url "$base")
      subscription_create_cli "${args[@]}";;
    2) subscription_list;;
    3)
      items=$(subscription_list 1 | jq '[.[]|{id,label:(.id+"（"+.status+", "+(if .live then "动态" else "快照" end)+"）")}]')
      ui_select_json id '订阅地址' "$items" || { ui_cancel; return $?; }
      confirm "确认撤销订阅 $id？使用此地址的客户端将无法再拉取。" N && subscription_revoke "$id";;
  esac
}

ui_main_options() {
  cat <<'EOF_MENU'
 1. 运行状态
 2. 添加代理节点
 3. 管理节点
 4. 节点分享与导出
 5. TLS 域名证书
 6. CF Tunnel
 7. 更新管理器与核心
 8. Xray 出站、WARP 与分流
 9. Xray 流量统计
10. 运行日志
11. 核心通用设置
12. VPS 与网站运维
13. 节点流量与限速
14. 通知与健康监控
15. 卸载管理器
16. Sub-Store 订阅管理
 0. 退出面板
EOF_MENU
}

ui_main() {
  [[ -t 0 ]] || { sb_help; return $?; }
  local choice page
  local -a page_args=()
  SBM_UI_RESULT=0
  while true; do
    ui_header
    printf 'Enter 返回；输入 r 留在当前页。\n'
    printf '填写时 Enter 保留当前值；q 取消；主菜单 0 / q 退出。\n'
    if ! jq -e '.nodes|length>0' "$SBM_STATE" >/dev/null; then
      printf '还没有节点：输入 2 添加节点（新手直接选 1 VLESS Reality，全部回车即可）。\n'
    fi
    ui_main_options
    # Stay at the root on empty input without reopening a page or redrawing
    # the entire menu for every buffered Enter key.
    while true; do
      prompt_value choice '选功能' '' || return 0
      [[ -z "$choice" ]] || break
    done
    page=''
    page_args=()
    SBM_UI_RESULT=0
    case "$choice" in
      1) page=status_summary;;
      2) page=ui_add_node;; 3) page=ui_manage_nodes;; 4) page=ui_share_export_menu;;
      5) page=ui_cert_menu;; 6) page=ui_tunnel_menu;;
      7) page=ui_update_menu;; 8) page=ui_xray_routing_menu;; 9) page=xray_traffic;;
      10) page=show_logs; page_args=(all 100);;
      11) page=ui_settings_menu;; 12) page=ui_vps_menu;; 13) page=ui_traffic_menu;;
      14) page=ui_notification_health_menu;;
      15) page=ui_uninstall_menu;; 16) page=ui_substore_menu;;
      0|q) return 0;; *) log_error '选择无效'; continue;;
    esac
    ui_menu_loop "$page" "${page_args[@]}"
    [[ "$choice" != 7 ]] || SBM_UI_XRAY_VERSION=''  # core may have changed
    case "$SBM_UI_RESULT" in
      201|202) return 0;;
      203) ui_reload;;
    esac
  done
}
