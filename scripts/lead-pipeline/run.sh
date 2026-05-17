#!/usr/bin/env bash
# run.sh — orchestrate the Land Insights → Stride lead pipeline.
#
# Usage:
#   run.sh <land-insights-export.csv> [--batch-tag NAME] [--dry-run]
#
# Steps:
#   1. Dedupe vs Stride (by APN)
#   2. Format deduped rows for Stride API (JSONL)
#   3. Bulk-create in Stride (rate-limited, idempotent)
#   4. Log run summary to hive_mind so /standup picks it up

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
INPUT="${1:?usage: run.sh <land-insights-export.csv> [--batch-tag NAME] [--dry-run]}"
BATCH_TAG=""
DRY_RUN_FLAG=""
shift
while [ $# -gt 0 ]; do
  case "$1" in
    --batch-tag) BATCH_TAG="$2"; shift 2 ;;
    --dry-run)   DRY_RUN_FLAG="--dry-run"; shift ;;
    *)           echo "Unknown flag: $1" >&2; exit 2 ;;
  esac
done

[ -f "$INPUT" ] || { echo "ERROR: input file not found: $INPUT" >&2; exit 1; }

if [ -z "$BATCH_TAG" ]; then BATCH_TAG="dff-batch-$(date +%Y-%m-%d)"; fi

WORK_DIR="$PROJECT_ROOT/store/lead-pipeline-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$WORK_DIR"

DEDUPED="$WORK_DIR/01-deduped.csv"
JSONL="$WORK_DIR/02-formatted.jsonl"
SUMMARY="$WORK_DIR/03-summary.json"

echo "[run.sh] Pipeline starting. work_dir=$WORK_DIR" >&2
echo "[run.sh] Input: $INPUT (batch=$BATCH_TAG, dry_run=${DRY_RUN_FLAG:-false})" >&2

# ── Step 1: dedupe ─────────────────────────────────────────────────────────
echo "[run.sh] Step 1/3: dedupe vs Stride..." >&2
"$PROJECT_ROOT/scripts/lead-pipeline/dedupe-vs-stride.sh" "$INPUT" > "$DEDUPED"
INPUT_LINES=$(($(wc -l < "$INPUT" | tr -d ' ') - 1))   # minus header
DEDUPED_LINES=$(($(wc -l < "$DEDUPED" | tr -d ' ') - 1))
DROPPED=$((INPUT_LINES - DEDUPED_LINES))
echo "[run.sh] Step 1: kept $DEDUPED_LINES of $INPUT_LINES rows (dropped $DROPPED dupes)" >&2

if [ "$DEDUPED_LINES" -le 0 ]; then
  echo "[run.sh] No new leads after dedupe. Nothing to upload." >&2
  echo '{"created": 0, "skipped": 0, "failed": 0, "note": "no new leads"}'
  exit 0
fi

# ── Step 2: format ─────────────────────────────────────────────────────────
echo "[run.sh] Step 2/3: format for Stride API..." >&2
"$PROJECT_ROOT/scripts/lead-pipeline/format-for-stride.sh" "$DEDUPED" --batch-tag "$BATCH_TAG" > "$JSONL"
FORMATTED=$(wc -l < "$JSONL" | tr -d ' ')
echo "[run.sh] Step 2: formatted $FORMATTED Stride payloads" >&2

# ── Step 3: bulk-create ────────────────────────────────────────────────────
echo "[run.sh] Step 3/3: bulk-create in Stride..." >&2
RESULT=$("$PROJECT_ROOT/scripts/lead-pipeline/bulk-create-stride.sh" "$JSONL" $DRY_RUN_FLAG)
echo "$RESULT" > "$SUMMARY"
echo "$RESULT" | jq .

# ── Log to hive_mind ───────────────────────────────────────────────────────
CREATED=$(echo "$RESULT" | jq -r '.created // 0')
SKIPPED=$(echo "$RESULT" | jq -r '.skipped // 0')
FAILED=$(echo "$RESULT" | jq -r '.failed // 0')

CHAT_ID=$(grep "^ALLOWED_CHAT_ID=" "$PROJECT_ROOT/.env" | cut -d= -f2 | tr -d ' "')
sqlite3 "$PROJECT_ROOT/store/claudeclaw.db" <<SQL
.timeout 5000
INSERT INTO hive_mind (agent_id, chat_id, action, summary, artifacts, created_at)
VALUES (
  'research',
  '$CHAT_ID',
  'lead_pipeline_run',
  'DFF lead pipeline batch=$BATCH_TAG: input=$INPUT_LINES → deduped=$DEDUPED_LINES (dropped $DROPPED) → created=$CREATED, skipped=$SKIPPED, failed=$FAILED.',
  '$WORK_DIR',
  strftime('%s','now')
);
SQL

echo "[run.sh] Pipeline complete. work_dir=$WORK_DIR" >&2
