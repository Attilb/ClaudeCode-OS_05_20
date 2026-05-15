#!/usr/bin/env bash
# killswitch.sh — GLOBAL KILL SWITCH for Dranos OS outbound
# Per v1.3 flowchart: stops all outbound (SMS/VAPI/cron). Flippable from phone,
# works even if main bot is down (file-based + DB state, downstream skills check both).
#
# Usage:
#   killswitch.sh on [reason]      Enable kill switch.
#   killswitch.sh off              Disable kill switch.
#   killswitch.sh status           Print JSON: {enabled, since, reason, source}.
#   killswitch.sh check            Exit code 0 if outbound allowed, 7 if killed.
#
# Files:
#   ~/.dranos-killswitch    presence = killed; content = JSON {since, reason, source}
#
# Downstream skills MUST call `killswitch.sh check` (or stat the file) before any
# outbound write — POST to Railway dialer, POST /call to VAPI, send_sms via Stride, etc.

set -euo pipefail

KILL_FILE="${KILL_FILE:-$HOME/.dranos-killswitch}"

cmd="${1:-status}"
shift || true

case "$cmd" in
  on|enable|kill)
    reason="${1:-no reason given}"
    source="${KILLSWITCH_SOURCE:-shell}"
    payload=$(jq -n \
      --arg since "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      --arg reason "$reason" \
      --arg source "$source" \
      '{enabled: true, since: $since, reason: $reason, source: $source}')
    printf '%s\n' "$payload" > "$KILL_FILE"
    chmod 600 "$KILL_FILE"
    echo "$payload"
    ;;

  off|disable|clear)
    if [ -f "$KILL_FILE" ]; then
      rm -f "$KILL_FILE"
      echo '{"enabled": false, "cleared": true}'
    else
      echo '{"enabled": false, "cleared": false, "note": "was already off"}'
    fi
    ;;

  status)
    if [ -f "$KILL_FILE" ]; then
      cat "$KILL_FILE"
    else
      echo '{"enabled": false}'
    fi
    ;;

  check)
    # Exit 0 = outbound allowed. Exit 7 = killed (chosen so it's distinct from
    # bash's normal error codes). Print one line of context to stderr on kill.
    if [ -f "$KILL_FILE" ]; then
      reason=$(jq -r '.reason // "no reason"' < "$KILL_FILE" 2>/dev/null || echo "unparseable kill file")
      since=$(jq -r '.since // "unknown"' < "$KILL_FILE" 2>/dev/null || echo "unknown")
      echo "KILLSWITCH ON since $since: $reason" >&2
      exit 7
    fi
    exit 0
    ;;

  *)
    cat <<'EOF'
killswitch.sh — GLOBAL KILL SWITCH for Dranos OS outbound.

Usage:
  killswitch.sh on [reason]    Enable. Reason gets written to the kill file.
  killswitch.sh off            Disable.
  killswitch.sh status         JSON: {enabled, since, reason, source}.
  killswitch.sh check          Exit 0 (allowed) / 7 (killed). Stderr explains.

Examples:
  scripts/killswitch.sh on "Dwight Telegram 2026-05-09 — paused for weekend"
  scripts/killswitch.sh status
  scripts/killswitch.sh check && echo OK || echo BLOCKED

State file: ~/.dranos-killswitch
EOF
    ;;
esac
