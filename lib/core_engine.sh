#!/usr/bin/env bash
# shellcheck shell=bash
# Core-specific part of core.sh (which loads this file); what is shared with
# sb-manager is in core.sh.

# --- Xray core (the only proxy core of xray-manager) ----------------------
# Core helpers (status, doctor,
# backup, panel and CLI share one interface.
core_current_version() { xray_current_version; }

core_latest_version() { xray_latest_version; }

core_download_version() { xray_download_version "${1:-latest}"; }

core_prune_cached_versions() { xray_prune_versions; }

core_update() { require_root; with_lock _xray_install "${1:-latest}"; }

core_check_update() {
  local current latest
  current=$(core_current_version || true); latest=$(core_latest_version) || { log_error '无法查询 Xray 最新官方版本。'; return 1; }
  printf '当前 Xray：%s\n最新 Xray：%s\n' "${current:-未安装}" "$latest"
  if [[ -n "$current" && "$current" != "$latest" ]] && version_ge "$latest" "$current"; then printf '可运行 xm core update 更新。\n'; fi
}

core_capabilities() {
  printf 'Xray-core %s\n' "$(core_current_version || printf '未安装')"
  printf '入站协议：VLESS（RAW/WS/gRPC/HTTPUpgrade/XHTTP/mKCP/Hysteria，TLS/Reality/VLESS 加密）、VMess、Trojan、Shadowsocks 2022、Hysteria2、SOCKS、HTTP\n'
  printf '统计 API：用户/入站/出站流量与在线 IP（仅本机回环监听）\n'
}

_core_set_policy() {
  local policy=$1 candidate
  case "$policy" in manual|notify|patch|stable) ;; *) die '更新策略必须是 manual、notify、patch 或 stable。';; esac
  candidate=$(state_candidate)
  jq --arg p "$policy" '.settings.core_update_policy=$p' "$SBM_STATE" >"$candidate"
  if ! apply_candidate_state "$candidate" core-policy; then rm -f "$candidate"; return 1; fi
  rm -f "$candidate"
  log_ok "Xray 自动更新策略：$policy（patch 只更新同一年月发布，stable 更新任意新版本）"
}

core_auto_update() {
  xray_auto_update || log_warn 'Xray 自动更新检查未完成。'
  cloudflared_auto_update || log_warn 'cloudflared 自动更新检查未完成。'
}
