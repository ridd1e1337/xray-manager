#!/bin/sh
# OpenRC start command: supervise-daemon respawns a crashed Xray without running
# start_pre, and Xray does not start while its old API socket exists.
# Usage: xray_run.sh API_SOCKET ASSET_DIR XRAY CONFIG
rm -f "$1" "$1.lock"
export XRAY_LOCATION_ASSET="$2"
exec "$3" run -config "$4"
