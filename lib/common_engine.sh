#!/usr/bin/env bash
# shellcheck shell=bash
# Core-specific part of common.sh (which loads this file); what is shared with
# sb-manager is in common.sh.

SBM_PREFIX="${SBM_PREFIX:-/usr/local}"
SBM_LIB="${SBM_LIB:-${SBM_PREFIX}/lib/xray-manager}"
SBM_BIN_DIR="${SBM_BIN_DIR:-${SBM_PREFIX}/bin}"
if [[ -z ${SBM_VERSION:-} ]]; then
  if [[ -r "$SBM_LIB/VERSION" ]]; then SBM_VERSION=$(tr -d '[:space:]' <"$SBM_LIB/VERSION" 2>/dev/null || true); fi
  SBM_VERSION=${SBM_VERSION:-0.1.0-alpha.105}
fi
SBM_ETC="${SBM_ETC:-/etc/xray-manager}"
SBM_VAR="${SBM_VAR:-/var/lib/xray-manager}"
SBM_RUN="${SBM_RUN:-/run/xray-manager}"
SBM_SYSTEMD_DIR="${SBM_SYSTEMD_DIR:-/etc/systemd/system}"
SBM_OPENRC_DIR="${SBM_OPENRC_DIR:-/etc/init.d}"
SBM_PERIODIC_DIR="${SBM_PERIODIC_DIR:-/etc/periodic}"
SBM_OPENRC_RUNLEVEL="${SBM_OPENRC_RUNLEVEL:-default}"
SBM_LOG_DIR="${SBM_LOG_DIR:-/var/log/xray-manager}"
SBM_STATE="${SBM_STATE:-${SBM_ETC}/state.json}"
SBM_GENERATED_DIR="${SBM_GENERATED_DIR:-${SBM_ETC}/generated}"
SBM_CONFIG="${SBM_CONFIG:-${SBM_GENERATED_DIR}/config.json}"
SBM_SECRETS="${SBM_SECRETS:-${SBM_ETC}/secrets}"
SBM_CERTS="${SBM_CERTS:-${SBM_ETC}/certs}"
SBM_BACKUPS="${SBM_BACKUPS:-${SBM_VAR}/backups}"
SBM_EXPORTS="${SBM_EXPORTS:-${SBM_VAR}/exports}"
SBM_CACHE="${SBM_CACHE:-${SBM_VAR}/cache}"
SBM_DOWNLOAD_TMP="${SBM_DOWNLOAD_TMP:-/tmp}"
SBM_REALM_SECRET="${SBM_REALM_SECRET:-${SBM_SECRETS}/realm.json}"
SBM_CORE_DIR="${SBM_CORE_DIR:-${SBM_LIB}/cores}"
SBM_LOCK="${SBM_LOCK:-${SBM_RUN}/manager.lock}"
# Xray lives in the manager's own tree so an official or panel-installed
# /usr/local/bin/xray is never replaced.
SBM_XRAY_BIN="${SBM_XRAY_BIN:-${SBM_LIB}/bin/xray}"
SBM_CLOUDFLARED_BIN="${SBM_CLOUDFLARED_BIN:-${SBM_BIN_DIR}/cloudflared}"
SBM_SERVICE="${SBM_SERVICE:-xm-xray.service}"
SBM_XRAY_SERVICE="$SBM_SERVICE"
SBM_XRAY_CONFIG="$SBM_CONFIG"
# Xray's API may change inbounds, so it listens on a socket only root and the
# service user can open: a loopback port could be reached through a proxy node.
SBM_CORE_RUNTIME_DIR="${SBM_CORE_RUNTIME_DIR:-/run/xray-manager-api}"
SBM_XRAY_API_SOCKET="$SBM_CORE_RUNTIME_DIR/api.sock"
# The program and configuration the running process has; see xray_hot_apply.
SBM_XRAY_RUNNING="${SBM_XRAY_RUNNING:-$SBM_VAR/xray-running.json}"
SBM_XRAY_LOG="${SBM_XRAY_LOG:-$SBM_LOG_DIR/xray.log}"
SBM_XRAY_ERROR_LOG="${SBM_XRAY_ERROR_LOG:-$SBM_LOG_DIR/xray.err.log}"
# What the modules shared with sb-manager (shared-files.txt there) call the
# proxy core this manager runs, so that they need no product-specific lines.
SBM_CORE_LABEL=Xray
SBM_SIBLING_CLI=sb # the other manager, which may run on the same machine
SBM_CORE_BIN="$SBM_XRAY_BIN"
SBM_CORE_LOG="$SBM_XRAY_LOG"
SBM_CORE_ERROR_LOG="$SBM_XRAY_ERROR_LOG"
SBM_PRODUCT_TITLE='Xray Manager'
SBM_SUBSTORE_DEFAULT_PORT=3002
SBM_MANAGER_UPDATE_UNIT=xm-manager-update
# PROXY protocol version Xray sends to the REALITY fallback listener (0 = none).
SBM_REALITY_ORIGIN_XVER="${SBM_REALITY_ORIGIN_XVER:-2}"
SBM_OPENLIST_BIN="${SBM_OPENLIST_BIN:-${SBM_BIN_DIR}/openlist}"
SBM_OPENLIST_SERVICE="${SBM_OPENLIST_SERVICE:-xm-openlist.service}"
SBM_OPENLIST_DATA="${SBM_OPENLIST_DATA:-/var/lib/xm-openlist}"
SBM_OPENLIST_USER="${SBM_OPENLIST_USER:-xm-openlist}"
SBM_OPENLIST_LOG_DIR="${SBM_OPENLIST_LOG_DIR:-/var/log/xm-openlist}"
SBM_OPENLIST_PORT="${SBM_OPENLIST_PORT:-5244}"
SBM_OPENLIST_LOG="${SBM_OPENLIST_LOG:-$SBM_OPENLIST_LOG_DIR/openlist.log}"
SBM_OPENLIST_ERROR_LOG="${SBM_OPENLIST_ERROR_LOG:-$SBM_OPENLIST_LOG_DIR/openlist.err.log}"
SBM_TUNNEL_SERVICE="${SBM_TUNNEL_SERVICE:-xm-cloudflared.service}"
SBM_SERVICE_USER="${SBM_SERVICE_USER:-xraymanager}"
SBM_INIT_SYSTEM="${SBM_INIT_SYSTEM:-auto}"
SBM_SKIP_INIT="${SBM_SKIP_INIT:-${SBM_SKIP_SYSTEMD:-0}}"
SBM_SKIP_SYSTEMD="${SBM_SKIP_SYSTEMD:-$SBM_SKIP_INIT}" # backward compatibility
SBM_TUNNEL_LOG="${SBM_TUNNEL_LOG:-$SBM_LOG_DIR/cloudflared.log}"
SBM_TUNNEL_ERROR_LOG="${SBM_TUNNEL_ERROR_LOG:-$SBM_LOG_DIR/cloudflared.err.log}"
SBM_NGINX_STREAM_LOG="${SBM_NGINX_STREAM_LOG:-$SBM_LOG_DIR/nginx-stream.log}"
SBM_NGINX_STREAM_ERROR_LOG="${SBM_NGINX_STREAM_ERROR_LOG:-$SBM_LOG_DIR/nginx-stream.err.log}"
SBM_LOGROTATE_FILE="${SBM_LOGROTATE_FILE:-$(dirname "$SBM_ETC")/logrotate.d/xray-manager}"
SBM_SUBSCRIPTIONS="${SBM_SUBSCRIPTIONS:-$SBM_VAR/subscriptions}"
SBM_SUBSCRIPTION_SERVICE="${SBM_SUBSCRIPTION_SERVICE:-xm-subscription.service}"
SBM_SUBSCRIPTION_PORT="${SBM_SUBSCRIPTION_PORT:-9081}"
SBM_NGINX_STREAM_SERVICE="${SBM_NGINX_STREAM_SERVICE:-xm-nginx-stream.service}"
SBM_NGINX_STREAM_CONFIG="${SBM_NGINX_STREAM_CONFIG:-$SBM_ETC/nginx-stream.conf}"
SBM_NGINX_STREAM_RUNTIME_DIR="${SBM_NGINX_STREAM_RUNTIME_DIR:-/run/xray-manager-nginx}"
SBM_NGINX_STREAM_PID="${SBM_NGINX_STREAM_PID:-$SBM_NGINX_STREAM_RUNTIME_DIR/nginx.pid}"
SBM_NGINX_STREAM_BIN="${SBM_NGINX_STREAM_BIN:-/usr/sbin/nginx}"
SBM_NGINX_STREAM_OPENRC_BIN="${SBM_NGINX_STREAM_OPENRC_BIN:-$SBM_VAR/nginx-stream/nginx}"
SBM_TRAFFIC_USAGE="${SBM_TRAFFIC_USAGE:-$SBM_VAR/traffic-usage.json}"
SBM_USER_USAGE="${SBM_USER_USAGE:-$SBM_VAR/user-usage.json}"
# Reality handshake/SNI suggested by wizards; any TLS 1.3 + H2 site works.
SBM_RECOMMENDED_REALITY_SNI="${SBM_RECOMMENDED_REALITY_SNI:-www.apple.com}"
SBM_TRAFFIC_TABLE="${SBM_TRAFFIC_TABLE:-xm_manager_traffic}"
SBM_TRAFFIC_SERVICE="${SBM_TRAFFIC_SERVICE:-xm-traffic.service}"
SBM_FAIL2BAN_SERVICE="${SBM_FAIL2BAN_SERVICE:-fail2ban.service}"
SBM_FAIL2BAN_CONFIG="${SBM_FAIL2BAN_CONFIG:-/etc/fail2ban/jail.d/xray-manager-sshd.local}"
SBM_NOTIFICATION_SECRET="${SBM_NOTIFICATION_SECRET:-$SBM_SECRETS/notifications.json}"
SBM_NOTIFICATION_EVENTS="${SBM_NOTIFICATION_EVENTS:-$SBM_VAR/notification-events.json}"
SBM_HEALTH_REPORT="${SBM_HEALTH_REPORT:-$SBM_VAR/health-report.json}"
SBM_HEALTH_EVENTS="${SBM_HEALTH_EVENTS:-$SBM_VAR/health-events.json}"
SBM_HEALTH_SERVICE="${SBM_HEALTH_SERVICE:-xm-health-check.service}"
# Retain only the active programs. Operation-local recovery data is removed
# after success; explicit user-created backup archives remain opt-in.
SBM_CORE_RETENTION="${SBM_CORE_RETENTION:-1}"
SBM_CLOUDFLARED_RETENTION="${SBM_CLOUDFLARED_RETENTION:-1}"
SBM_PROGRAM_BACKUP_RETENTION="${SBM_PROGRAM_BACKUP_RETENTION:-0}"
# Used only when GitHub's Release API cannot be queried.  Normal installs and
# updates still resolve the newest non-draft Release dynamically.
SBM_CORE_FALLBACK_VERSION="${SBM_CORE_FALLBACK_VERSION:-1.14.4}"

random_uuid() {
  if [[ -x "$SBM_XRAY_BIN" ]]; then
    "$SBM_XRAY_BIN" uuid 2>/dev/null && return 0
  fi
  if command_exists uuidgen; then uuidgen | tr 'A-Z' 'a-z'; return 0; fi
  local h
  h=$(openssl rand -hex 16)
  printf '%s-%s-4%s-%x%s-%s\n' "${h:0:8}" "${h:8:4}" "${h:13:3}" "$(( (0x${h:16:1} & 3) | 8 ))" "${h:17:3}" "${h:20:12}"
}

ss2022_key() {
  local method=$1 bytes
  case "$method" in
    2022-blake3-aes-128-gcm) bytes=16 ;;
    2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305) bytes=32 ;;
    # Classic AEAD methods take an arbitrary password.
    aes-128-gcm|aes-256-gcm|chacha20-poly1305|chacha20-ietf-poly1305|xchacha20-poly1305|xchacha20-ietf-poly1305)
      random_password 24; return $? ;;
    *) die "不支持的 Shadowsocks 方法：$method" ;;
  esac
  openssl rand -base64 "$bytes" | tr -d '\n'
}

ensure_program_permissions() {
  local path
  for path in "$(dirname "$SBM_LIB")" "$SBM_LIB" "$SBM_BIN_DIR" "$(dirname "$SBM_XRAY_BIN")" "$(dirname "$SBM_CLOUDFLARED_BIN")" "$SBM_CORE_DIR"; do
    [[ -d "$path" ]] && chmod 0755 "$path"
  done
  if [[ -d "$SBM_CORE_DIR" ]]; then
    find "$SBM_CORE_DIR" -type d -exec chmod 0755 {} +
    find "$SBM_CORE_DIR" -type f \( -name xray -o -name cloudflared \) -exec chmod 0755 {} +
  fi
}
