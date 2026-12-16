#!/usr/bin/env bash
# shellcheck shell=bash

# VLESS over WebSocket or XHTTP behind Cloudflare (Tunnel or CDN): the inbound
# listens on loopback without TLS, Cloudflare terminates TLS on 443.

protocol_vless_cf_share() {
  local node=$1 secret=$2 domain address transport
  domain=$(jq -r '.domain // ""' <<<"$node")
  address=$(jq -r '.client_address // ""' <<<"$node")
  [[ -n "$address" ]] || address=$domain
  [[ -n "$domain" && -n "$address" ]] || { log_warn "节点 $(jq -r '.id' <<<"$node") 尚未配置 Tunnel 域名/客户端地址。"; return 1; }
  # packet-up is the XHTTP mode that survives a CDN that buffers uploads.
  if [[ $(jq -r '.protocol' <<<"$node") == vless-xhttp-cf ]]; then transport='type=xhttp&mode=packet-up'; else transport='alpn=http%2F1.1&type=ws'; fi
  printf 'vless://%s@%s?encryption=none&security=tls&sni=%s&fp=chrome&%s&host=%s&path=%s#%s\n' \
    "$(jq -r '.uuid' <<<"$secret")" "$(format_hostport "$address" 443)" "$(urlencode "$domain")" "$transport" "$(urlencode "$domain")" \
    "$(urlencode "$(jq -r '.ws_path' <<<"$node")")" "$(urlencode "$(jq -r '.name' <<<"$node")")"
}

protocol_vless_cf_client_outbound() {
  local node=$1 secret=$2 domain address
  # sing-box has no XHTTP transport.
  [[ $(jq -r '.protocol' <<<"$node") != vless-xhttp-cf ]] || return 1
  domain=$(jq -r '.domain // ""' <<<"$node")
  address=$(jq -r '.client_address // ""' <<<"$node")
  [[ -n "$address" ]] || address=$domain
  jq -n \
    --arg tag "proxy-$(jq -r '.id' <<<"$node")" \
    --arg server "$address" --arg uuid "$(jq -r '.uuid' <<<"$secret")" \
    --arg host "$domain" --arg path "$(jq -r '.ws_path' <<<"$node")" \
    '{
      type:"vless", tag:$tag, server:$server, server_port:443, uuid:$uuid,
      tls:{enabled:true, server_name:$host, utls:{enabled:true, fingerprint:"chrome"}},
      transport:{type:"ws", path:$path, headers:{Host:$host}}
    }'
}
