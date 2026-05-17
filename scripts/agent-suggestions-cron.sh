#!/usr/bin/env bash
# agent-suggestions-cron.sh — fire the dashboard's split-suggestion analyzer
# and ping Dwight on Telegram if Haiku spotted something worth surfacing.
#
# Cadence: weekday mornings 8:30 AM via launchd (com.dranos.agent-suggestions).
# Safe to run more often; the dashboard de-dupes against the last 30 days
# of (from_agent, suggested_id) pairs, so back-to-back runs won't spam.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
ENV_FILE="$PROJECT_ROOT/.env"
[ -f "$ENV_FILE" ] || { echo "agent-suggestions-cron: .env not found at $ENV_FILE" >&2; exit 1; }

DASHBOARD_TOKEN=$(grep -E '^DASHBOARD_TOKEN=' "$ENV_FILE" 2>/dev/null | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)
DASHBOARD_PORT=$(grep -E '^DASHBOARD_PORT=' "$ENV_FILE" 2>/dev/null | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)
DASHBOARD_PORT="${DASHBOARD_PORT:-3141}"

if [ -z "$DASHBOARD_TOKEN" ]; then
  echo "agent-suggestions-cron: DASHBOARD_TOKEN missing from .env" >&2
  exit 1
fi

URL="http://127.0.0.1:${DASHBOARD_PORT}/api/agents/suggestions/refresh?token=${DASHBOARD_TOKEN}"

echo "[$(date '+%Y-%m-%d %H:%M:%S')] agent-suggestions: hitting refresh endpoint"
RAW=$(curl -sS -X POST -H 'Content-Type: application/json' "$URL" || true)
if [ -z "$RAW" ]; then
  echo "agent-suggestions: empty response (dashboard down?)" >&2
  exit 0
fi

# Parse with jq if available, else python3 fallback.
parse() {
  local field="$1"
  if command -v jq >/dev/null 2>&1; then
    echo "$RAW" | jq -r "$field // empty" 2>/dev/null
  else
    echo "$RAW" | python3 -c "import sys,json
d=json.load(sys.stdin)
keys='${field}'.lstrip('.').split('.')
v=d
for k in keys:
  v=v.get(k) if isinstance(v,dict) else None
  if v is None: break
print(v if v is not None else '')" 2>/dev/null
  fi
}

INSERTED=$(parse '.inserted')
SKIPPED=$(parse '.skipped')
REASON=$(parse '.reason')

if [ -z "$INSERTED" ] && [ -n "$REASON" ]; then
  echo "agent-suggestions: skipped — $REASON"
  exit 0
fi

INSERTED="${INSERTED:-0}"
SKIPPED="${SKIPPED:-0}"
echo "agent-suggestions: inserted=$INSERTED skipped=$SKIPPED"

if [ "$INSERTED" = "0" ]; then
  exit 0
fi

# Build a compact Telegram message naming each new suggestion.
LIST_URL="http://127.0.0.1:${DASHBOARD_PORT}/api/agents/suggestions?token=${DASHBOARD_TOKEN}"
LIST_RAW=$(curl -sS "$LIST_URL" || echo '{}')
SUMMARY=$(echo "$LIST_RAW" | python3 -c "
import sys, json
try:
  d = json.load(sys.stdin)
  rows = d.get('suggestions', [])[:5]
  lines = []
  for r in rows:
    name = r.get('suggested_name','')
    parent = r.get('from_agent','')
    pct = r.get('activity_share_pct',0)
    reason = (r.get('reasoning','') or '').strip()[:140]
    lines.append(f'• {name} (split from {parent}, {pct}% of activity) — {reason}')
  print('\n'.join(lines) if lines else '(no details)')
except Exception as e:
  print(f'(parse error: {e})')
")

MSG="💡 Agent split suggestions ($INSERTED new):
$SUMMARY

Open the dashboard → AgentCard with the lightbulb badge to review."

"$PROJECT_ROOT/scripts/notify.sh" "$MSG" || true
