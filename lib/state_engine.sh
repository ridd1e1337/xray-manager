#!/usr/bin/env bash
# shellcheck shell=bash
# Core-specific part of state.sh (which loads this file); what is shared with
# sb-manager is in state.sh.

state_default_json() {
  jq -n \
    --arg version "$SBM_VERSION" \
    --arg now "$(now_iso)" \
    --argjson manager_update_minute "$((RANDOM % 180))" \
    '{
      schema_version: 2,
      manager_version: $version,
      created_at: $now,
      updated_at: $now,
      settings: {
        log_level: "warn",
        default_server_address: "",
        default_server_address_source: "auto",
        public_ipv4: "",
        public_ipv6: "",
        public_ip_detected_at: null,
        outbound_ip_strategy: "prefer_ipv4",
        core_update_policy: "notify",
        manager_auto_update: true,
        manager_update_minute: $manager_update_minute,
        cloudflared_update_policy: "notify"
      },
      tunnel: {
        mode: "none",
        node_id: null,
        domain: null,
        client_address: null,
        protocol: "http2"
      },
      api: {
        enabled: false,
        listen: "127.0.0.1",
        port: 9090,
        dashboard: false
      },
      realm: {
        enabled: false,
        listen: "::",
        port: 9443,
        public_url: "",
        tls_domain: "",
        user_name: "default",
        max_realms: 0
      },
      nginx_stream: {
        enabled: false,
        backend: "nginx",
        listen: "::",
        port: 443,
        routes: []
      },
      notifications: {
        enabled: false,
        provider: "none",
        traffic_thresholds: [80, 90, 100]
      },
      health: {
        enabled: false,
        certificate_warn_days: 21,
        resources: {
          disk_min_free_percent: 10,
          inode_max_percent: 90,
          memory_max_percent: 90,
          cpu_load_per_core_max: 2,
          file_descriptors_max_percent: 80,
          fail2ban_banned_warn: 10,
          service_restart_warn: 3
        }
      },
      certificates: [],
      nodes: []
    }'
}

state_normalize_v2_file() {
  local file=$1 tmp
  tmp=$(mktemp "$(dirname "$file")/.state-normalize.XXXXXX")
  jq --argjson manager_update_minute "$((RANDOM % 180))" '
    .settings.default_server_address_source //= (if .settings.default_server_address=="" then "auto" else "manual" end)
    | if .settings.manager_auto_update==null then .settings.manager_auto_update=true else . end
    | .settings.manager_update_minute //= $manager_update_minute
    | .settings.public_ipv4 //= ""
    | .settings.public_ipv6 //= ""
    | .settings.public_ip_detected_at //= null
    | .settings.outbound_ip_strategy //= "prefer_ipv4"
    # Settings and services that are not part of the Xray state.
    | .settings |= del(.xray_update_policy, .vless_engine, .dns_optimistic, .dns_optimistic_timeout, .dns_timeout, .core_channel)
    | del(.api, .realm)
    | if (.nginx_stream.backend // "")=="sing-box" then .nginx_stream.backend="nginx" else . end
    # The Telegram /backup command was removed.
    | if (.notifications.bot|type)=="object" then .notifications.bot|=del(.backup) else . end
    | .nginx_stream //= {enabled:false,listen:"::",port:443,routes:[]}
    | if .nginx_stream.backend==null then
        .nginx_stream.backend=(if .nginx_stream.enabled==true or ((.nginx_stream.routes // [])|length)>0 then "nginx" else "nginx" end)
      else . end
    | .notifications //= {enabled:false,provider:"none",traffic_thresholds:[80,90,100]}
    | .notifications.enabled //= false
    | .notifications.provider //= "none"
    | .notifications.traffic_thresholds //= [80,90,100]
    | .health //= {enabled:false,certificate_warn_days:21,resources:{}}
    | .health.enabled //= false
    | .health.certificate_warn_days //= 21
    | .health.resources //= {}
    | .health.resources.disk_min_free_percent //= 10
    | .health.resources.inode_max_percent //= 90
    | .health.resources.memory_max_percent //= 90
    | .health.resources.cpu_load_per_core_max //= 2
    | .health.resources.file_descriptors_max_percent //= 80
    | .health.resources.fail2ban_banned_warn //= 10
    | .health.resources.service_restart_warn //= 3
    | del(.node_templates)
    | .nodes |= map(
        .metadata //= {remark:"",region:"",purpose:"",line:"",tags:[]}
        | .metadata.remark //= ""
        | .metadata.region //= ""
        | .metadata.purpose //= ""
        | .metadata.line //= ""
        | .metadata.tags //= []
        | .singbox //= {inbound:{},outbound:{}}
        | .singbox.inbound //= {}
        | .singbox.outbound //= {}
        | .xray //= {inbound:{},outbound:{}}
        | .xray.inbound //= {}
        | .xray.outbound //= {}
        | .traffic //= {}
        | .traffic.configured //= false
        | .traffic.enabled //= false
        | .traffic.quota_bytes //= null
        | .traffic.quota_mode //= "total"
        | .traffic.reset_day //= 1
        | .traffic.upload_rate_bps //= null
        | .traffic.download_rate_bps //= null
        | if .protocol == "hysteria2" then
            .obfs //= {}
            | .obfs.type //= ""
            # Hysteria2 options that Xray does not implement.
            | del(.disable_chrome_parrot, .bbr_profile, .brutal_debug,
                  .realm_enabled, .realm_id, .realm_ip_version, .realm_port_mapping, .obfs.min_packet_size, .obfs.max_packet_size)
            | if .obfs.type == "gecko" then .obfs = {} else . end
          else . end
      )
  ' "$file" >"$tmp" || { rm -f "$tmp"; return 1; }
  chmod 0600 "$tmp"
  if cmp -s "$tmp" "$file"; then rm -f "$tmp"; else mv -f "$tmp" "$file"; fi
}

state_migrate_v1_to_v2() {
  local staged candidate node id protocol old_secret user_dir user_secret node_secret
  staged="$SBM_SECRETS.migrate.$$"
  candidate=$(mktemp "$SBM_ETC/.state-v2.XXXXXX")
  rm -rf -- "$staged"
  cp -a "$SBM_SECRETS" "$staged"
  mkdir -p "$staged/users" "$staged/nodes"
  while IFS= read -r node; do
    id=$(jq -r '.id' <<<"$node")
    protocol=$(jq -r '.protocol' <<<"$node")
    old_secret="$SBM_SECRETS/nodes/$id.json"
    [[ -s "$old_secret" ]] || { rm -rf "$staged"; rm -f "$candidate"; return 1; }
    user_dir="$staged/users/$id"; user_secret="$user_dir/default.json"; node_secret="$staged/nodes/$id.json"
    mkdir -p "$user_dir"
    case "$protocol" in
      hysteria2)
        jq '{password}' "$old_secret" >"$user_secret"
        jq '{obfs_password:(.obfs_password // "")}' "$old_secret" >"$node_secret"
        ;;
      shadowsocks)
        jq '{password}' "$old_secret" >"$user_secret"
        rm -f "$node_secret"
        ;;
      *) cp -a "$old_secret" "$user_secret"; rm -f "$node_secret" ;;
    esac
    chmod 0600 "$user_secret"
    [[ ! -f "$node_secret" ]] || chmod 0600 "$node_secret"
  done < <(jq -c '.nodes[]?' "$SBM_STATE")
  jq '
    .schema_version=2
    | .settings.default_server_address_source=(if .settings.default_server_address=="" then "auto" else "manual" end)
    | .settings.public_ipv4=""
    | .settings.public_ipv6=""
    | .settings.public_ip_detected_at=null
    | .settings.outbound_ip_strategy="prefer_ipv4"
    | .nginx_stream={enabled:false,listen:"::",port:443,routes:[]}
    | .notifications={enabled:false,provider:"none",traffic_thresholds:[80,90,100]}
    | .health={enabled:false,certificate_warn_days:21,resources:{disk_min_free_percent:10,inode_max_percent:90,memory_max_percent:90,cpu_load_per_core_max:2,file_descriptors_max_percent:80,fail2ban_banned_warn:10,service_restart_warn:3}}
    | .nodes |= map(
        . as $node
        | .users=[{id:"default",name:$node.name,enabled:true,created_at:$node.created_at}]
        | .traffic={configured:false,enabled:false,quota_bytes:null,quota_mode:"total",reset_day:1,upload_rate_bps:null,download_rate_bps:null}
        | .metadata={remark:"",region:"",purpose:"",line:"",tags:[]}
        | if .protocol=="shadowsocks" then .credential_mode="legacy" else . end
      )
  ' "$SBM_STATE" >"$candidate"
  state_normalize_v2_file "$candidate" || return 1
  state_validate "$candidate"
  rm -rf -- "$SBM_SECRETS"
  mv -f "$staged" "$SBM_SECRETS"
  chmod 0700 "$SBM_SECRETS/users" "$SBM_SECRETS/nodes" 2>/dev/null || true
  mv -f "$candidate" "$SBM_STATE"
}

# Structural schema of state v2 (kept separate so it can run in parallel).
state_validate_schema() {
  jq -e '
    def string: type == "string";
    def nonempty: string and length > 0;
    def timestamp: nonempty and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$");
    def port: type == "number" and floor == . and . >= 1 and . <= 65535;
    def web_path: type=="string" and test("^/[A-Za-z0-9_./+-]+$") and (split("/") | all(.[]; .!=".."));
    def traffic_value:
      (type == "number" and floor == . and . >= 1 and . <= 9000000000000000) or type == "null";
    def node_traffic:
      type == "object"
      and (.configured | type == "boolean")
      and (.enabled | type == "boolean")
      and (if .enabled then .configured else true end)
      and (.quota_bytes | traffic_value)
      and (.quota_mode | IN("total", "download"))
      and (.reset_day | type == "number" and floor == . and . >= 1 and . <= 28)
      and (.upload_rate_bps | traffic_value)
      and (.download_rate_bps | traffic_value);
    def node_extension:
      type == "object"
      and ((.by_tag // {}) | type == "object")
      and all((.by_tag // {})[]; type == "object");
    def node_common:
      type == "object"
      and (.id | string and test("^[a-z0-9][a-z0-9._-]{0,47}$"))
      and (.name | nonempty and (explode | all(.[]; . >= 32 and . != 127)))
      and (.protocol | IN("vmess-ws-cf", "vless-ws-cf", "vless-xhttp-cf", "vmess", "shadowsocks", "hysteria2", "trojan", "vless", "socks", "http", "mixed", "tunnel", "wireguard", "masque"))
      and (.enabled | type == "boolean")
      and (.listen | nonempty)
      and (.port | port)
      and ((.public_port // null) | . == null or port)
      and (.created_at | timestamp)
      and ((.singbox // {}) | type == "object")
      and (((.singbox // {}).inbound // {}) | node_extension)
      and (((.singbox // {}).outbound // {}) | node_extension)
      and (((.xray // {}).inbound // {}) | node_extension)
      and (((.xray // {}).outbound // {}) | node_extension);
    def node_metadata:
      type == "object"
      and (.remark | string and length <= 512 and (explode | all(.[]; . >= 32 and . != 127)))
      and (.region | string and length <= 128 and (explode | all(.[]; . >= 32 and . != 127)))
      and (.purpose | string and length <= 128 and (explode | all(.[]; . >= 32 and . != 127)))
      and (.line | string and length <= 128 and (explode | all(.[]; . >= 32 and . != 127)))
      and (.tags | type == "array" and length <= 32)
      and all(.tags[]; type == "string" and length > 0 and length <= 48 and test("^[^,[:cntrl:]]+$"));
    def node_protocol:
      if .protocol == "masque" then
        (.domain | nonempty) and (.server_address | string) and (.subnet | test("^10\\.[0-9]{1,3}\\.[0-9]{1,3}\\.0/24$"))
        and (.mtu | type == "number" and . >= 1280 and . <= 65535)
      elif .protocol == "wireguard" then
        (.server_address | string) and (.subnet | test("^10\\.[0-9]{1,3}\\.[0-9]{1,3}\\.0/24$"))
        and (.mtu | type == "number" and . >= 1280 and . <= 1500)
      elif .protocol == "tunnel" then
        (.target_address | nonempty) and (.target_port | port) and (.network | IN("tcp", "udp", "tcp,udp"))
        and ((.follow_redirect // false) | type == "boolean")
      elif .protocol == "vmess" then
        (.server_address | string) and ((.security // "none") | IN("none", "tls"))
        and (if (.security // "none")=="tls" then (.domain|nonempty) else true end)
      elif (.protocol | endswith("-cf")) then
        (.listen == "127.0.0.1")
        and (.ws_path | nonempty and startswith("/"))
        and (.domain | string)
        and (.client_address | string)
      elif .protocol == "shadowsocks" then
        (.network | IN("tcp", "udp"))
        and (.method | IN("2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305",
          "aes-128-gcm", "aes-256-gcm", "chacha20-poly1305", "chacha20-ietf-poly1305", "xchacha20-poly1305", "xchacha20-ietf-poly1305"))
        and (.multiplex | type == "boolean")
        and (.server_address | string)
      elif .protocol == "anytls" then
        (.domain | nonempty) and (.server_address | string)
      elif .protocol == "hysteria2" then
        (.domain | nonempty)
        and (.server_address | string)
        and (.obfs | type == "object")
        and ((.obfs.type // "") | IN("", "salamander"))
        and (.masquerade | string)
      elif .protocol == "trojan" then
        (.domain | nonempty) and (.server_address | string)
      elif .protocol == "tuic" then
        (.domain | nonempty) and (.server_address | string)
        and (.congestion_control | IN("cubic", "new_reno", "bbr"))
      elif .protocol == "vless" then
        (.domain | string) and (.server_address | string)
        and (.security | IN("none", "tls", "reality"))
        and (if .security=="none" then true else (.domain|nonempty) end)
        and ((.xray.packet_encoding // "xudp") | IN("xudp","packetaddr","none"))
        and ((.flow | type) == "string" or (.flow | type) == "null")
        and (if .security=="reality" then (.handshake_server | nonempty) and (.handshake_port | port) else true end)
      elif .protocol == "naive" then
        (.domain | nonempty) and (.server_address | string)
        and (.network | IN("tcp", "udp"))
        and (.quic_congestion_control | IN("cubic", "new_reno", "bbr"))
      elif .protocol == "shadowtls" then
        (.server_address | string) and (.handshake_server | nonempty)
        and ((.credential_revision // 0) | IN(0,1))
        and (.handshake_port | port)
        and (.strict_mode | type == "boolean")
        and (.wildcard_sni | IN("off", "authed", "all"))
      elif (.protocol | IN("socks", "http", "mixed")) then
        (.server_address | nonempty) and (.listen | IN("127.0.0.1", "::1", "0.0.0.0", "::"))
      elif .protocol == "snell" then
        (.server_address | string)
        and ((.credential_revision // 0) | IN(0,1))
        and ((.credential_mode // "single") | IN("single","multi"))
        and (if .credential_mode=="single" then (.users|length)==1 else true end)
        and (.snell_version | IN(5, 6))
        and (.snell_mode | IN("default", "unshaped", "unsafe-raw"))
        and (.obfs_mode | IN("none", "http"))
        and (.obfs_host | nonempty)
        and (if .snell_version == 6 then .obfs_mode == "none" else true end)
      else false end;
    type == "object"
    and .schema_version == 2
    and (.manager_version | nonempty)
    and (.created_at | timestamp)
    and (.updated_at | timestamp)
    and (.settings | type == "object"
      and (.log_level | IN("trace", "debug", "info", "warn", "error", "fatal", "panic"))
      and (.default_server_address | string)
      and (.default_server_address_source | IN("auto", "manual"))
      and (.public_ipv4 | string)
      and (.public_ipv6 | string)
      and ((.public_ip_detected_at | type) == "string" or (.public_ip_detected_at | type) == "null")
      and (.outbound_ip_strategy | IN("prefer_ipv4", "prefer_ipv6", "ipv4_only"))
      and (.core_update_policy | IN("manual", "notify", "patch", "stable"))
      and (.manager_auto_update | type == "boolean")
      and (.manager_update_minute | type == "number" and floor==. and .>=0 and .<180)
      and (.cloudflared_update_policy | IN("manual", "notify", "patch", "stable"))
      and true)
    and (.tunnel | type == "object"
      and (.mode | IN("none", "fixed", "quick", "managed"))
      and ((.node_id | type) == "string" or (.node_id | type) == "null")
      and ((.domain | type) == "string" or (.domain | type) == "null")
      and ((.client_address | type) == "string" or (.client_address | type) == "null")
      and (.protocol | nonempty))
    and (if .caddy_apt==null then true else
      .caddy==null and (.caddy_apt | type=="object" and (.enabled|type=="boolean")
        and (.config|web_path))
      and (.nginx_stream.website.managed != true) end)
    and (if .caddy==null then true else
      (.caddy | type=="object" and .managed==true and (.binary|web_path) and (.target|web_path)
        and (.config|web_path) and (.service_file|web_path) and (.init|IN("systemd","openrc"))
        and (.method|IN("debian-alternatives","standalone"))
        and (.version|type=="string" and test("^2\\.[0-9]+\\.[0-9]+$"))
        and (.sha256|type=="string" and test("^[0-9a-f]{64}$"))
        and (if .previous==null then true else
          (.previous | type=="object" and (.target|web_path)
            and (.version|type=="string" and test("^2\\.[0-9]+\\.[0-9]+$"))
            and (.sha256|type=="string" and test("^[0-9a-f]{64}$"))) end)) end)
    and (.nginx_stream | type == "object"
      and (.enabled | type == "boolean")
      and (.backend | IN("nginx", "caddy", "nginx-site"))
      and (if .website==null then true else
        (.website | type=="object" and (.managed|type=="boolean")
          and (.server|IN("nginx","caddy")) and (.binary|web_path) and (.original_binary|web_path)
          and (.config|web_path) and (.init|IN("systemd","openrc"))
          and (.service_override=="" or (.service_override|web_path))
          and (.stream_module=="" or (.stream_module|web_path))
          and (.website_port|port) and (.relay_port|port) and .website_port!=.relay_port)
        and (if .website.managed then .enabled and .port==443 and
          ((.website.server=="nginx" and .backend=="nginx-site") or (.website.server=="caddy" and .backend=="caddy"))
          else true end) end)
      and (.listen | nonempty)
      and (.port | port)
      and (.routes | type == "array")
      and all(.routes[];
        type == "object"
        and (.node_id | string and test("^[a-z0-9][a-z0-9._-]{0,47}$"))
        and (.sni | nonempty)
        and (.backend_port | port)))
    and (.notifications | type == "object"
      and (.enabled | type == "boolean")
      and (.provider | IN("none", "telegram", "wecom", "webhook"))
      and (.traffic_thresholds | type == "array" and length > 0 and length <= 10)
      and all(.traffic_thresholds[]; type == "number" and floor == . and . >= 1 and . <= 100)
      and ((.traffic_thresholds | unique | length) == (.traffic_thresholds | length))
      and (if .enabled then .provider != "none" else true end))
    and (.health | type == "object"
      and (.enabled | type == "boolean")
      and (.certificate_warn_days | type == "number" and floor == . and . >= 1 and . <= 365)
      and (.resources | type == "object")
      and (.resources.disk_min_free_percent | type == "number" and floor == . and . >= 1 and . <= 99)
      and (.resources.inode_max_percent | type == "number" and floor == . and . >= 1 and . <= 100)
      and (.resources.memory_max_percent | type == "number" and floor == . and . >= 1 and . <= 100)
      and (.resources.cpu_load_per_core_max | type == "number" and . >= 0.1 and . <= 100)
      and (.resources.file_descriptors_max_percent | type == "number" and floor == . and . >= 1 and . <= 100)
      and (.resources.fail2ban_banned_warn | type == "number" and floor == . and . >= 1 and . <= 1000000)
      and (.resources.service_restart_warn | type == "number" and floor == . and . >= 1 and . <= 1000000))
    and (.certificates | type == "array")
    and (if .openlist==null then true else
      (.openlist | type=="object" and (.sites|type=="array") and
        ((.sites|map(.domain)|unique|length)==(.sites|length)) and all(.sites[];
          (.domain|nonempty) and (.server|IN("nginx","caddy")) and
          (.binary|web_path) and (.config|web_path) and (.port|port))) end)
    and all(.certificates[];
      type == "object"
      and (.domain | nonempty)
      and (.provider | nonempty)
      and (.key_type | nonempty)
      and (.certificate_path | nonempty)
      and (.key_path | nonempty))
    and (.nodes | type == "array")
    and all(.nodes[];
      node_common and node_protocol
      and (.traffic | node_traffic)
      and (.metadata | node_metadata)
      and (.users | type == "array" and length > 0)
      and all(.users[];
        type == "object"
        and (.id | string and test("^[a-z0-9][a-z0-9._-]{0,47}$"))
        and (.name | nonempty and (explode | all(.[]; . >= 32 and . != 127)))
        and (.enabled | type == "boolean")
        and (.created_at | timestamp)))
  ' "$1" >/dev/null
}

# Every node runs in the single Xray service.
state_xray_nodes() {
  jq -c '.nodes[]? | select(.enabled==true and any(.users[]?; .enabled==true))' "${1:-$SBM_STATE}"
}

state_node_engine() { printf 'xray\n'; }

xray_runtime_required() {
  jq -e 'any(.nodes[]?; .enabled==true and any(.users[]?; .enabled==true))' "${1:-$SBM_STATE}" >/dev/null
}

state_runtime_required() { xray_runtime_required "$@"; }

runtime_services_reconcile() {
  local changed=${1:-1}
  [[ "$SBM_SKIP_INIT" != 1 ]] || return 0
  xray_service_reconcile "$changed"
}
