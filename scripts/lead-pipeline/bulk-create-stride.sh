#!/usr/bin/env bash
# bulk-create-stride.sh — read JSONL of Stride contact payloads and POST each
# to /contacts/. Rate-limited to stay under Stride's 100req/10s burst.
# Idempotent: each payload includes APN, and if Stride returns "duplicate" we
# count it as skipped rather than failed.
#
# Usage:
#   bulk-create-stride.sh <payloads.jsonl> [--dry-run]
#
# Output (stdout): JSON summary {created, skipped, failed, ...}.
# Per-row results are streamed to stderr for live progress.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a; . "$PROJECT_ROOT/.env"; set +a
fi

: "${STRIDE_API_KEY:?STRIDE_API_KEY not set}"
: "${STRIDE_BASE_URL:=https://services.leadconnectorhq.com}"
: "${STRIDE_API_VERSION:=2021-07-28}"

INPUT="${1:?usage: bulk-create-stride.sh <payloads.jsonl> [--dry-run]}"
DRY_RUN=false
if [ "${2:-}" = "--dry-run" ]; then DRY_RUN=true; fi

[ -f "$INPUT" ] || { echo "ERROR: input not found: $INPUT" >&2; exit 1; }

# Kill switch check — bulk creates are write operations.
# Skip the check when --dry-run since dry-runs don't actually write.
if [ "$DRY_RUN" = "false" ]; then
  if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
    echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON. Disable before bulk-creating leads."}' >&2
    exit 7
  fi
fi

CREATED=0
SKIPPED=0
FAILED=0
ERRORS=()
START_TIME=$(date +%s)
FAILED_LOG="$PROJECT_ROOT/store/lead-pipeline-failed-$(date +%Y%m%d-%H%M%S).jsonl"
: > "$FAILED_LOG"

LINE_NUM=0
TOTAL_LINES=$(wc -l < "$INPUT" | tr -d ' ')

while IFS= read -r payload; do
  LINE_NUM=$((LINE_NUM + 1))
  [ -z "$payload" ] && continue

  if [ "$DRY_RUN" = "true" ]; then
    CREATED=$((CREATED + 1))
    if (( LINE_NUM % 50 == 0 )); then
      echo "[$(date +%H:%M:%S)] [DRY] processed $LINE_NUM/$TOTAL_LINES" >&2
    fi
    continue
  fi

  RESP=$(curl -sS -w "\n%{http_code}" -X POST \
    -H "Authorization: Bearer $STRIDE_API_KEY" \
    -H "Version: $STRIDE_API_VERSION" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -d "$payload" \
    "$STRIDE_BASE_URL/contacts/" 2>&1)
  HTTP_CODE=$(echo "$RESP" | tail -n1)
  BODY=$(echo "$RESP" | sed '$d')

  case "$HTTP_CODE" in
    200|201)
      CREATED=$((CREATED + 1))
      ;;
    400|409|422)
      # Stride returns duplicate-detected here. Treat as skip.
      MSG=$(echo "$BODY" | jq -r '.message // .error // "unknown"' 2>/dev/null || echo "unknown")
      if echo "$MSG" | grep -iqE "duplicate|already exists|exists with"; then
        SKIPPED=$((SKIPPED + 1))
      else
        FAILED=$((FAILED + 1))
        echo "$payload" >> "$FAILED_LOG"
        ERRORS+=("line $LINE_NUM ($HTTP_CODE): $MSG")
      fi
      ;;
    429)
      # Rate-limited: back off 30s and retry once.
      echo "[$(date +%H:%M:%S)] HTTP 429 at line $LINE_NUM, backing off 30s" >&2
      sleep 30
      RESP=$(curl -sS -w "\n%{http_code}" -X POST \
        -H "Authorization: Bearer $STRIDE_API_KEY" \
        -H "Version: $STRIDE_API_VERSION" \
        -H "Accept: application/json" \
        -H "Content-Type: application/json" \
        -d "$payload" \
        "$STRIDE_BASE_URL/contacts/" 2>&1)
      HTTP_CODE=$(echo "$RESP" | tail -n1)
      if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "201" ]; then
        CREATED=$((CREATED + 1))
      else
        FAILED=$((FAILED + 1))
        echo "$payload" >> "$FAILED_LOG"
        ERRORS+=("line $LINE_NUM (retried, $HTTP_CODE)")
      fi
      ;;
    *)
      FAILED=$((FAILED + 1))
      echo "$payload" >> "$FAILED_LOG"
      MSG=$(echo "$BODY" | jq -r '.message // .error // "unknown"' 2>/dev/null || echo "unknown")
      ERRORS+=("line $LINE_NUM ($HTTP_CODE): $MSG")
      ;;
  esac

  # Progress every 25
  if (( LINE_NUM % 25 == 0 )); then
    echo "[$(date +%H:%M:%S)] $LINE_NUM/$TOTAL_LINES (created:$CREATED skipped:$SKIPPED failed:$FAILED)" >&2
  fi

  # Rate limiting: gentle pace under Stride's 100req/10s burst.
  # Sleep 0.12s between calls = ~8 req/s, well clear of limit.
  sleep 0.12

  # Every 100 requests, slightly longer pause to be safe.
  if (( LINE_NUM % 100 == 0 )); then sleep 2; fi
done < "$INPUT"

ELAPSED=$(( $(date +%s) - START_TIME ))

# Build summary JSON
jq -n \
  --argjson created "$CREATED" \
  --argjson skipped "$SKIPPED" \
  --argjson failed "$FAILED" \
  --argjson elapsed "$ELAPSED" \
  --argjson total "$TOTAL_LINES" \
  --arg dry_run "$DRY_RUN" \
  --arg failed_log "$FAILED_LOG" \
  --argjson errors "$(printf '%s\n' "${ERRORS[@]:-}" | jq -R . | jq -s .)" \
  '{
    total_input: $total,
    created: $created,
    skipped: $skipped,
    failed: $failed,
    dry_run: ($dry_run == "true"),
    elapsed_seconds: $elapsed,
    failed_payloads_log: (if $failed > 0 then $failed_log else null end),
    sample_errors: ($errors | .[0:5])
  }'
