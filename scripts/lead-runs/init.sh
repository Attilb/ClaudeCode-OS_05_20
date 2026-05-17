#!/usr/bin/env bash
# init.sh — bootstrap a lead-campaign run directory.
# Called by Research at the start of a new campaign. Mints the run ID
# from the current timestamp, creates the directory + empty checkpoint
# + approvals.json with both gates pending, and prints the run ID to
# stdout so Research can use it in subsequent steps.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_ID="run-$(date '+%Y-%m-%d-%H%M')"
RUN_DIR="$PROJECT_ROOT/store/lead-runs/$RUN_ID"

if [ -d "$RUN_DIR" ]; then
  echo "ERROR: run dir already exists: $RUN_DIR" >&2
  exit 1
fi

mkdir -p "$RUN_DIR/raw"

# Empty approvals file with both gates pending. Research polls this file
# every 30s during Phases C and E; the Telegram /approve-* commands flip
# the gate from pending → approved (or denied).
cat > "$RUN_DIR/approvals.json" <<EOF
{
  "skiptrace": { "status": "not-yet-requested" },
  "upload":    { "status": "not-yet-requested" }
}
EOF

# Empty checkpoint with the canonical structure. Research updates this
# after every county so a context-compaction crash doesn't lose state.
cat > "$RUN_DIR/checkpoint.md" <<EOF
# Lead Campaign Checkpoint — $RUN_ID
*Last updated: $(date '+%Y-%m-%d %H:%M:%S')*

## Progress
- Phase: A (pull-plan)
- Counties completed: 0
- Parcels exported (raw): 0
- Parcels deduped: 0
- Target: 5,500

## Last County Completed
(none yet)

## Next County
(per pull-plan.md, once written)

## Issues / Skipped Counties
(none yet)
EOF

cat > "$RUN_DIR/manifest.json" <<EOF
{
  "runId": "$RUN_ID",
  "startedAt": $(date '+%s'),
  "target": 5500,
  "phase": "A",
  "endedAt": null
}
EOF

echo "$RUN_ID"
