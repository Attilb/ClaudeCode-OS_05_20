#!/usr/bin/env bash
# phase-b-driver.sh — Drive Phase B of a lead campaign.
#
# Walks the pull plan in tier order (Tier 1 → Tier 2 → Tier 3), calling
# pull-one-county.sh directly for each county. Each call returns a
# PHASEB_RESULT JSON line which we parse for the running dedup'd total.
# Stops when running_total >= TARGET (default 5500) OR plan exhausted.
#
# Hybrid SPA+API path: pull-one-county.sh uses the SPA's combobox to
# resolve county FIPS (~5s) then hits LI's REST API directly to fire the
# export (~3s). Plus S3 download (~1s) and dedup-vs-Stride (~1s with the
# APN cache warm). Total: ~10-15s per county vs the 5-15 minutes the
# previous mission-task-per-county approach would have needed.
#
# Usage:
#   phase-b-driver.sh <runId>
#
# Env:
#   TARGET (default 5500)         — running-total threshold for Gate 1
#   MAX_FAILURES (default 5)      — abort if this many consecutive fail
#   NOTIFY_EVERY (default 5)      — Telegram ping every N completed counties

set -uo pipefail

RUN_ID="${1:-}"
if [[ -z "$RUN_ID" || ! "$RUN_ID" =~ ^run-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}$ ]]; then
  echo "Usage: $0 <runId>   (e.g. run-2026-05-10-1938)" >&2
  exit 2
fi

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_DIR="$PROJECT_ROOT/store/lead-runs/$RUN_ID"
[[ -d "$RUN_DIR" ]] || { echo "ERROR: $RUN_DIR not found" >&2; exit 1; }
PLAN="$RUN_DIR/pull-plan.md"
[[ -f "$PLAN" ]] || { echo "ERROR: pull-plan.md missing" >&2; exit 1; }

DEDUP_FILE="$RUN_DIR/dedup-running.csv"
STATE_FILE="$RUN_DIR/phase-b-state.json"
APPROVALS_FILE="$RUN_DIR/approvals.json"
LOG_FILE="$RUN_DIR/phase-b-driver.log"

TARGET="${TARGET:-5500}"
MAX_FAILURES="${MAX_FAILURES:-5}"
NOTIFY_EVERY="${NOTIFY_EVERY:-5}"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"; }
notify() { "$PROJECT_ROOT/scripts/notify.sh" "$1" >/dev/null 2>&1 || true; }

# Preserve state across restarts so we resume where we left off instead
# of re-pulling counties (which costs credits). Only initialize if the
# file doesn't exist OR has the old failed-county format from before the
# hybrid API rewrite.
if [[ ! -f "$STATE_FILE" ]] || ! python3 -c "import json;d=json.load(open('$STATE_FILE'));exit(0 if d.get('completed') else 1)" 2>/dev/null; then
  echo '{"completed":[],"failed":[],"skipped":[],"current_index":0}' > "$STATE_FILE"
fi

# Build a set of completed (state, county, bracket) tuples for skip-on-resume.
COMPLETED_KEYS=$(python3 -c "
import json
d = json.load(open('$STATE_FILE'))
keys = set((r['state'], r['county'], r['bracket']) for r in d.get('completed', []))
print('\n'.join(f'{s}::{c}::{b}' for s,c,b in keys))
")

state_append() {
  local field="$1" rec="$2"
  python3 - <<PY
import json
with open("$STATE_FILE") as f: d = json.load(f)
d.setdefault("$field", []).append($rec)
with open("$STATE_FILE", "w") as f: json.dump(d, f, indent=2)
PY
}

set_gate1_pending() {
  local total="$1"
  python3 - <<PY
import json, time
with open("$APPROVALS_FILE") as f: d = json.load(f)
d["skiptrace"] = {"status": "pending", "since": int(time.time()), "dedupTotal": $total}
with open("$APPROVALS_FILE", "w") as f: json.dump(d, f, indent=2)
PY
}

count_dedup() {
  if [[ ! -f "$DEDUP_FILE" ]]; then echo 0; return; fi
  local n; n=$(wc -l < "$DEDUP_FILE" | tr -d ' ')
  if [[ "$n" -gt 0 ]]; then echo $((n - 1)); else echo 0; fi
}

log "Phase B driver starting (pure API + cached FIPS). runId=$RUN_ID target=$TARGET"

# Extract the JWT from Chrome's localStorage via the daemon. JWT lasts
# ~15 min; if it expires mid-run, we re-extract on the next county. We
# navigate to /home first to nudge the SPA into refreshing the token.
get_jwt() {
  BU_NAME=dranos-os "$HOME/.local/bin/browser-harness" -c '
import time
goto_url("https://app.landinsights.co/home")
time.sleep(4)
print(js("localStorage.getItem(\"token\")"))
' 2>/dev/null | tail -1
}
LI_JWT=$(get_jwt)
if [[ -z "$LI_JWT" || "$LI_JWT" == "None" ]]; then
  log "ERROR: could not extract JWT from Chrome"
  notify "❌ Phase B aborted on $RUN_ID: could not extract LI JWT from Chrome. Make sure you're logged in."
  exit 1
fi
export LI_JWT
log "JWT extracted (${LI_JWT:0:12}...)"

QUEUE_FILE=$(mktemp)
python3 "$PROJECT_ROOT/scripts/lead-runs/parse-pull-plan.py" "$PLAN" > "$QUEUE_FILE"
TOTAL_QUEUED=$(wc -l < "$QUEUE_FILE" | tr -d ' ')
log "Parsed $TOTAL_QUEUED county-bracket entries."

notify "🚀 Lead campaign $RUN_ID — Phase B starting.
Target: $TARGET dedup'd APNs.
$TOTAL_QUEUED counties queued (Tier 1 → 2 → 3).
Hybrid SPA+API path. ~10-15s per county. ETA ~15 min."

CONSECUTIVE_FAILURES=0
COUNTY_IDX=0
COMPLETED_CT=0
FAILED_CT=0
SKIPPED_CT=0

while IFS= read -r row; do
  COUNTY_IDX=$((COUNTY_IDX + 1))
  STATE=$(echo "$row" | python3 -c "import json,sys;print(json.load(sys.stdin)['state'])")
  COUNTY=$(echo "$row" | python3 -c "import json,sys;print(json.load(sys.stdin)['county'])")
  BRACKET=$(echo "$row" | python3 -c "import json,sys;print(json.load(sys.stdin)['bracket'])")
  TIER=$(echo "$row" | python3 -c "import json,sys;print(json.load(sys.stdin)['tier'])")
  EST=$(echo "$row" | python3 -c "import json,sys;print(json.load(sys.stdin)['est_parcels'])")

  # Check threshold BEFORE starting next county.
  CURRENT_TOTAL=$(count_dedup)
  if [[ "$CURRENT_TOTAL" -ge "$TARGET" ]]; then
    log "Threshold reached ($CURRENT_TOTAL >= $TARGET) before county $COUNTY_IDX. Stopping."
    break
  fi

  # Skip if this county was already completed in a prior run.
  KEY="$STATE::$COUNTY::$BRACKET"
  if echo "$COMPLETED_KEYS" | grep -qx "$KEY"; then
    log "[$COUNTY_IDX/$TOTAL_QUEUED] $STATE $COUNTY $BRACKET — already completed, skipping."
    continue
  fi

  log "[$COUNTY_IDX/$TOTAL_QUEUED] Tier $TIER · $STATE $COUNTY · ${BRACKET}ac · est $EST · running $CURRENT_TOTAL"

  # Small inter-county delay to avoid hitting LI's rate limit.
  # We also rely on per-county exponential backoff inside pull-one-county.sh
  # when a 429 does happen, but this base delay helps avoid hitting it.
  sleep 3

  # Pure-API path now. pull-one-county.sh uses curl + the cached JWT/FIPS,
  # no browser. Typically completes in 5-15s; if a JWT refresh is needed,
  # the driver re-extracts on 401.
  OUT=$(LI_JWT="$LI_JWT" "$PROJECT_ROOT/scripts/lead-runs/pull-one-county-dff.sh" "$RUN_ID" "$STATE" "$COUNTY" "$BRACKET" 2>&1)

  # If JWT expired, refresh and retry once.
  if echo "$OUT" | grep -q 'purchase_http_401'; then
    log "  JWT expired, refreshing..."
    LI_JWT=$(get_jwt)
    export LI_JWT
    OUT=$(LI_JWT="$LI_JWT" "$PROJECT_ROOT/scripts/lead-runs/pull-one-county-dff.sh" "$RUN_ID" "$STATE" "$COUNTY" "$BRACKET" 2>&1)
  fi
  RESULT_LINE=$(echo "$OUT" | grep -E '^PHASEB_RESULT:' | tail -1 | sed -E 's/^PHASEB_RESULT:[[:space:]]*//')
  if [[ -z "$RESULT_LINE" ]]; then
    log "  ❌ No PHASEB_RESULT line. Last 10 lines of output:"
    echo "$OUT" | tail -10 | tee -a "$LOG_FILE" >&2
    state_append failed "{\"state\":\"$STATE\",\"county\":\"$COUNTY\",\"bracket\":\"$BRACKET\",\"reason\":\"no_result_line\"}"
    CONSECUTIVE_FAILURES=$((CONSECUTIVE_FAILURES + 1))
    FAILED_CT=$((FAILED_CT + 1))
    if [[ "$CONSECUTIVE_FAILURES" -ge "$MAX_FAILURES" ]]; then
      log "❌ $MAX_FAILURES consecutive failures. Aborting."
      notify "❌ Phase B aborted on $RUN_ID: $MAX_FAILURES consecutive failures. Check $LOG_FILE."
      exit 1
    fi
    continue
  fi

  OK=$(echo "$RESULT_LINE" | python3 -c "import json,sys;print(json.load(sys.stdin).get('ok'))")
  RAW=$(echo "$RESULT_LINE" | python3 -c "import json,sys;print(json.load(sys.stdin).get('raw', 0))")
  DEDUPED=$(echo "$RESULT_LINE" | python3 -c "import json,sys;print(json.load(sys.stdin).get('deduped', 0))")
  RUNNING=$(count_dedup)

  if [[ "$OK" == "True" || "$OK" == "true" ]]; then
    log "  ✅ raw=$RAW dedup=$DEDUPED running=$RUNNING"
    state_append completed "{\"state\":\"$STATE\",\"county\":\"$COUNTY\",\"bracket\":\"$BRACKET\",\"raw\":$RAW,\"deduped\":$DEDUPED,\"running_after\":$RUNNING}"
    COMPLETED_CT=$((COMPLETED_CT + 1))
    CONSECUTIVE_FAILURES=0
  else
    REASON=$(echo "$RESULT_LINE" | python3 -c "import json,sys;print(json.load(sys.stdin).get('reason','?'))")
    log "  ⚠ skipped: $REASON · running=$RUNNING"
    state_append skipped "{\"state\":\"$STATE\",\"county\":\"$COUNTY\",\"bracket\":\"$BRACKET\",\"reason\":\"$REASON\"}"
    SKIPPED_CT=$((SKIPPED_CT + 1))
  fi

  # Progress ping every N completed.
  if (( COMPLETED_CT > 0 && COMPLETED_CT % NOTIFY_EVERY == 0 )); then
    notify "📊 Phase B progress on $RUN_ID:
  Completed: $COMPLETED_CT · Skipped: $SKIPPED_CT · Failed: $FAILED_CT
  Running dedup total: $RUNNING / $TARGET"
  fi

  # Threshold hit?
  if [[ "$RUNNING" -ge "$TARGET" ]]; then
    log "🎯 Threshold met: $RUNNING >= $TARGET. Setting Gate 1 to pending."
    set_gate1_pending "$RUNNING"
    COST=$(python3 -c "print(f'{$RUNNING * 0.06:.2f}')")
    notify "🎯 Lead campaign $RUN_ID — Phase B complete.
$RUNNING dedup'd APNs ready for skip-trace (target $TARGET).
Counties hit: $COMPLETED_CT.
Estimated skip-trace cost: $RUNNING × \$0.06 = \$$COST
Verify Land Insights credit balance before approving.

Approve: /approve-skiptrace $RUN_ID
Deny:    /deny-skiptrace $RUN_ID"
    log "Driver done (threshold met)."
    exit 0
  fi

done < "$QUEUE_FILE"

# Plan exhausted without hitting target.
FINAL=$(count_dedup)
log "Plan exhausted. Final dedup total: $FINAL (target $TARGET). Completed=$COMPLETED_CT Failed=$FAILED_CT Skipped=$SKIPPED_CT"
notify "⚠️ Lead campaign $RUN_ID — pull plan exhausted at $FINAL dedup'd APNs (target $TARGET).
Completed: $COMPLETED_CT · Skipped: $SKIPPED_CT · Failed: $FAILED_CT

Options:
  • /approve-skiptrace $RUN_ID  (skip-trace what we have)
  • Reply with new counties to add and I'll keep pulling
  • /deny-skiptrace $RUN_ID  (stop here)"
exit 0
