#!/usr/bin/env bash
# lia-skiptrace-driver.sh — re-export each LIA county from the existing
# completed list with Standard skip-trace enabled, so we get phones back.
# Then merge + filter to the original 1,651 dedup'd APNs.

set -uo pipefail

RUN_ID="${1:?usage: lia-skiptrace-driver.sh <runId>}"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_DIR="$PROJECT_ROOT/store/lead-runs/$RUN_ID"
STATE_FILE="$RUN_DIR/phase-b-state.json"
SKIPTRACE_STATE="$RUN_DIR/skiptrace-state.json"
LOG="$RUN_DIR/skiptrace-driver.log"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"
}

[[ -d "$RUN_DIR" ]] || { echo "Run dir not found: $RUN_DIR"; exit 1; }
[[ -f "$STATE_FILE" ]] || { echo "State file missing: $STATE_FILE"; exit 1; }

get_jwt() {
  BU_NAME=dranos-os "$HOME/.local/bin/browser-harness" -c '
import time
goto_url("https://app.landinsights.co/home")
time.sleep(4)
print(js("localStorage.getItem(\"token\")"))
' 2>/dev/null | tail -1
}

log "LIA skip-trace driver starting. runId=$RUN_ID"

LI_JWT=$(get_jwt)
if [[ -z "$LI_JWT" || "$LI_JWT" == "None" ]]; then
  log "Failed to extract JWT. Aborting."
  exit 1
fi
log "JWT extracted (${LI_JWT:0:15}...)"
export LI_JWT

# Build the work list from completed counties in state file
WORK_LIST=$(python3 <<PY
import json
with open("$STATE_FILE") as f:
    d = json.load(f)
for c in d.get('completed', []):
    print(f"{c['state']}|{c['county']}|{c['bracket']}")
PY
)

TOTAL=$(echo "$WORK_LIST" | wc -l | tr -d ' ')
log "Loaded $TOTAL completed LIA counties for skip-trace re-export."

# Init state for tracking
if [[ ! -f "$SKIPTRACE_STATE" ]]; then
  echo '{"completed":[],"failed":[]}' > "$SKIPTRACE_STATE"
fi

COMPLETED_KEYS=$(python3 -c "
import json
d = json.load(open('$SKIPTRACE_STATE'))
keys = set((r['state'], r['county'], r['bracket']) for r in d.get('completed', []))
print('\n'.join(f'{s}::{c}::{b}' for s,c,b in keys))
")

state_append() {
  local field="$1" rec="$2"
  python3 - <<PY
import json
with open("$SKIPTRACE_STATE") as f: d = json.load(f)
d.setdefault("$field", []).append($rec)
with open("$SKIPTRACE_STATE", "w") as f: json.dump(d, f, indent=2)
PY
}

i=0
SUCCESS=0
FAILED=0
while IFS='|' read -r STATE COUNTY BRACKET; do
  [[ -z "$STATE" ]] && continue
  i=$((i+1))
  KEY="${STATE}::${COUNTY}::${BRACKET}"

  if echo "$COMPLETED_KEYS" | grep -qx "$KEY"; then
    log "[$i/$TOTAL] $STATE $COUNTY $BRACKET — already done, skipping."
    continue
  fi

  log "[$i/$TOTAL] $STATE $COUNTY $BRACKET — skip-tracing..."

  OUT=$(LI_JWT="$LI_JWT" "$PROJECT_ROOT/scripts/lead-runs/skip-trace-county.sh" \
    "$RUN_ID" "$STATE" "$COUNTY" "$BRACKET" standard 2>&1)

  # Retry once if JWT expired
  if echo "$OUT" | grep -q 'purchase_http_401'; then
    log "  JWT expired, refreshing..."
    LI_JWT=$(get_jwt)
    export LI_JWT
    OUT=$(LI_JWT="$LI_JWT" "$PROJECT_ROOT/scripts/lead-runs/skip-trace-county.sh" \
      "$RUN_ID" "$STATE" "$COUNTY" "$BRACKET" standard 2>&1)
  fi

  RESULT_LINE=$(echo "$OUT" | grep '^RESULT:' | tail -1 | sed 's/^RESULT: //')

  OK=$(echo "$RESULT_LINE" | python3 -c "import json,sys;d=json.loads(sys.stdin.read() or '{}');print(d.get('ok',False))" 2>/dev/null)
  ROWS=$(echo "$RESULT_LINE" | python3 -c "import json,sys;d=json.loads(sys.stdin.read() or '{}');print(d.get('rows',0))" 2>/dev/null)
  REASON=$(echo "$RESULT_LINE" | python3 -c "import json,sys;d=json.loads(sys.stdin.read() or '{}');print(d.get('reason','?'))" 2>/dev/null)

  if [[ "$OK" == "True" ]]; then
    log "  ✅ rows=$ROWS with phones"
    state_append completed "{\"state\":\"$STATE\",\"county\":\"$COUNTY\",\"bracket\":\"$BRACKET\",\"rows\":$ROWS}"
    SUCCESS=$((SUCCESS+1))
  else
    log "  ⚠ failed: $REASON"
    state_append failed "{\"state\":\"$STATE\",\"county\":\"$COUNTY\",\"bracket\":\"$BRACKET\",\"reason\":\"$REASON\"}"
    FAILED=$((FAILED+1))
  fi
done <<< "$WORK_LIST"

log ""
log "Driver done. Success=$SUCCESS Failed=$FAILED"
