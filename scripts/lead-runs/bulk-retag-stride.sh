#!/usr/bin/env bash
# bulk-retag-stride.sh — find all Stride contacts with a source tag and add
# a clean methodology tag (preserves existing tags). Idempotent: re-running
# is safe; HighLevel's POST /contacts/{id}/tags appends without duplicating.

set -uo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a; . "$PROJECT_ROOT/.env"; set +a
fi
: "${STRIDE_API_KEY:?STRIDE_API_KEY not set}"
: "${STRIDE_LOCATION_ID:?STRIDE_LOCATION_ID not set}"
: "${STRIDE_BASE_URL:=https://services.leadconnectorhq.com}"
: "${STRIDE_API_VERSION:=2021-07-28}"

# Mappings: source_tag → new_tag
# (LIA cohort was retagged in the prior run; skipping to avoid wasted API calls)
MAPPINGS=(
  "dff-infill-2026-05|DFF"
  "dff-infill-2026-05-pt2|DFF"
)

PAGE_LIMIT=100
TAGGED=0
SKIPPED=0
FAILED=0

for MAPPING in "${MAPPINGS[@]}"; do
  SRC_TAG="${MAPPING%|*}"
  NEW_TAG="${MAPPING#*|}"

  echo "[$(date +%H:%M:%S)] Source tag: $SRC_TAG → New tag: $NEW_TAG" >&2

  PAGE=1
  COHORT_DONE=0
  COHORT_TOTAL=""
  while true; do
    RESP=$(curl -sS -X POST "$STRIDE_BASE_URL/contacts/search" \
      -H "Authorization: Bearer $STRIDE_API_KEY" \
      -H "Version: $STRIDE_API_VERSION" \
      -H "Content-Type: application/json" \
      -d "{\"locationId\":\"$STRIDE_LOCATION_ID\",\"filters\":[{\"field\":\"tags\",\"operator\":\"contains\",\"value\":\"$SRC_TAG\"}],\"pageLimit\":$PAGE_LIMIT,\"page\":$PAGE}")

    # Capture total on first page
    if [ -z "$COHORT_TOTAL" ]; then
      COHORT_TOTAL=$(echo "$RESP" | python3 -c "import json,sys;print(json.load(sys.stdin).get('total',0))" 2>/dev/null)
      echo "[$(date +%H:%M:%S)] $SRC_TAG: total $COHORT_TOTAL contacts in Stride" >&2
    fi

    # Extract contact IDs
    IDS=$(echo "$RESP" | python3 -c "
import json,sys
d=json.loads(sys.stdin.read())
for c in d.get('contacts',[]):
    print(c.get('id',''))" 2>/dev/null)

    if [ -z "$IDS" ]; then
      echo "[$(date +%H:%M:%S)] page $PAGE empty — done with $SRC_TAG ($COHORT_DONE tagged)" >&2
      break
    fi

    # Add tag to each contact
    while IFS= read -r CID; do
      [ -z "$CID" ] && continue
      RC=$(curl -sS -o /dev/null -w "%{http_code}" -X POST \
        "$STRIDE_BASE_URL/contacts/$CID/tags" \
        -H "Authorization: Bearer $STRIDE_API_KEY" \
        -H "Version: $STRIDE_API_VERSION" \
        -H "Content-Type: application/json" \
        -d "{\"tags\":[\"$NEW_TAG\"]}")
      case "$RC" in
        200|201) TAGGED=$((TAGGED+1)); COHORT_DONE=$((COHORT_DONE+1)) ;;
        409|422) SKIPPED=$((SKIPPED+1)) ;;
        429)
          echo "[$(date +%H:%M:%S)] 429 rate-limit on $CID, backing off 30s" >&2
          sleep 30
          curl -sS -o /dev/null -w "" -X POST \
            "$STRIDE_BASE_URL/contacts/$CID/tags" \
            -H "Authorization: Bearer $STRIDE_API_KEY" \
            -H "Version: $STRIDE_API_VERSION" \
            -H "Content-Type: application/json" \
            -d "{\"tags\":[\"$NEW_TAG\"]}"
          TAGGED=$((TAGGED+1)); COHORT_DONE=$((COHORT_DONE+1))
          ;;
        *) FAILED=$((FAILED+1)); echo "[$(date +%H:%M:%S)] ⚠ HTTP $RC on $CID" >&2 ;;
      esac
      sleep 0.12
    done <<< "$IDS"

    if (( COHORT_DONE % 100 == 0 )) || (( COHORT_DONE % 250 < 100 )); then
      echo "[$(date +%H:%M:%S)] $SRC_TAG: $COHORT_DONE tagged so far" >&2
    fi

    PAGE=$((PAGE+1))
    sleep 1  # pause between pages

    # Stop when we've covered the cohort total
    if [ -n "$COHORT_TOTAL" ] && [ "$COHORT_DONE" -ge "$COHORT_TOTAL" ]; then
      echo "[$(date +%H:%M:%S)] $SRC_TAG: covered total $COHORT_TOTAL — done" >&2
      break
    fi
    # Safety cap to avoid runaway
    if [ "$PAGE" -gt 200 ]; then
      echo "[$(date +%H:%M:%S)] page cap reached, stopping" >&2
      break
    fi
  done
done

echo ""
echo "DONE. tagged=$TAGGED skipped=$SKIPPED failed=$FAILED"
