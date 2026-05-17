#!/usr/bin/env bash
# bh.sh — Browser-Harness wrapper for Dranos OS.
# Resolves PATH + auto-attaches to chrome-debug on 9222.
# Passes everything else straight through to the upstream browser-harness CLI.
#
# Usage:
#   bh.sh -c "print(page_info())"
#   bh.sh -c "new_tab('https://app.landinsights.co'); wait_for_load(); print(page_info())"
#
# Env vars (override if needed):
#   BU_NAME       default "dranos-os" (separate daemon from OpenClaw's "dranos-default")
#   BU_CDP_WS     auto-resolved from chrome-debug if not set

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

if ! command -v browser-harness >/dev/null 2>&1; then
  echo "ERROR: browser-harness not found. Install via uv tool first." >&2
  exit 1
fi

# Auto-resolve the chrome-debug WebSocket URL if BU_CDP_WS isn't already set.
if [ -z "${BU_CDP_WS:-}" ]; then
  WS_URL=$(curl -s -m 3 http://127.0.0.1:9222/json/version 2>/dev/null \
    | jq -r '.webSocketDebuggerUrl' 2>/dev/null || echo "")
  if [ -z "$WS_URL" ] || [ "$WS_URL" = "null" ]; then
    cat >&2 <<'EOF'
ERROR: chrome-debug not running on 127.0.0.1:9222.

Start chrome-debug first. The flowchart's Browser-Harness node depends on it.
If it should already be running, check the OpenClaw setup or run:
  /Applications/Google\ Chrome.app/Contents/MacOS/Google\ Chrome --remote-debugging-port=9222 --user-data-dir=$HOME/.dranos-chrome-profile
EOF
    exit 1
  fi
  export BU_CDP_WS="$WS_URL"
fi

# Default to a Dranos-OS-specific daemon session (isolated from OpenClaw's session).
export BU_NAME="${BU_NAME:-dranos-os}"

exec browser-harness "$@"
