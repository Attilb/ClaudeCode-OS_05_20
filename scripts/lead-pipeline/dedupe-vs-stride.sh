#!/usr/bin/env bash
# dedupe-vs-stride.sh — strip leads from a Land Insights export CSV that already
# exist in Stride (matched by APN custom field). Outputs the deduped CSV to stdout.
#
# Usage:
#   dedupe-vs-stride.sh <input.csv> [--apn-column NAME]
#
# Strategy: pull ALL Stride APNs into memory once (~13K contacts → ~130 page
# fetches at limit=100). For each input row, check APN membership. Output
# rows whose APN is NOT in Stride.
#
# Performance: O(N + M) where N=existing Stride contacts, M=incoming leads.
# Pulling 13K contacts with full custom fields takes ~30-60s. Worth it for
# a clean dedup.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a; . "$PROJECT_ROOT/.env"; set +a
fi

: "${STRIDE_API_KEY:?STRIDE_API_KEY not set}"
: "${STRIDE_BASE_URL:=https://services.leadconnectorhq.com}"
: "${STRIDE_LOCATION_ID:?STRIDE_LOCATION_ID not set}"
: "${STRIDE_API_VERSION:=2021-07-28}"

INPUT="${1:?usage: dedupe-vs-stride.sh <input.csv> [--apn-column COLUMN_NAME]}"
APN_COLUMN="APN"
if [ "${2:-}" = "--apn-column" ]; then
  APN_COLUMN="${3:?--apn-column requires a value}"
fi

[ -f "$INPUT" ] || { echo "ERROR: input file not found: $INPUT" >&2; exit 1; }

APN_FIELD_ID="ng1tUFgWAe1dTEHOFoHW"
APN_CACHE="${APN_CACHE:-$PROJECT_ROOT/store/stride-apns.cache}"
CACHE_TTL_SECONDS="${CACHE_TTL_SECONDS:-3600}"   # 1 hour

# ── Step 1: pull all Stride APNs (cached for 1h) ───────────────────────────
# Reading 13K contacts is expensive; cache the APN list and reuse if fresh.
need_refresh=true
if [ -f "$APN_CACHE" ]; then
  age=$(( $(date +%s) - $(stat -f %m "$APN_CACHE" 2>/dev/null || echo 0) ))
  if [ "$age" -lt "$CACHE_TTL_SECONDS" ]; then
    need_refresh=false
    echo "[$(date +%H:%M:%S)] Using cached Stride APN list ($(wc -l < "$APN_CACHE" | tr -d ' ') APNs, age ${age}s)" >&2
  fi
fi

if [ "$need_refresh" = "true" ]; then
  echo "[$(date +%H:%M:%S)] Refreshing Stride APN cache (paging contacts via /contacts/search)..." >&2
  : > "$APN_CACHE.tmp"
  total_seen=0
  # Use /contacts/search with searchAfter cursor — supports >10K results
  # (the page=N path on /contacts/ caps at ~10K which we hit during dev).
  searchAfter="null"
  while :; do
    if [ "$searchAfter" = "null" ]; then
      BODY="{\"locationId\":\"$STRIDE_LOCATION_ID\",\"pageLimit\":100}"
    else
      BODY="{\"locationId\":\"$STRIDE_LOCATION_ID\",\"pageLimit\":100,\"searchAfter\":$searchAfter}"
    fi
    RESP=$(curl -sS -X POST -H "Authorization: Bearer $STRIDE_API_KEY" \
      -H "Version: $STRIDE_API_VERSION" -H "Accept: application/json" \
      -H "Content-Type: application/json" \
      -d "$BODY" \
      "$STRIDE_BASE_URL/contacts/search")
    BATCH_COUNT=$(echo "$RESP" | jq '.contacts // [] | length')
    if [ "$BATCH_COUNT" = "0" ] || [ -z "$BATCH_COUNT" ]; then
      break
    fi
    BATCH_APNS=$(echo "$RESP" | jq -r --arg fid "$APN_FIELD_ID" \
      '.contacts // [] | .[] | (.customFields // []) | map(select(.id == $fid)) | .[] | .value // empty' 2>/dev/null || true)
    if [ -n "$BATCH_APNS" ]; then
      echo "$BATCH_APNS" >> "$APN_CACHE.tmp"
    fi
    total_seen=$((total_seen + BATCH_COUNT))
    # Last contact's searchAfter cursor for the next page.
    searchAfter=$(echo "$RESP" | jq -c '.contacts[-1].searchAfter // null')
    if [ "$searchAfter" = "null" ] || [ -z "$searchAfter" ]; then
      break
    fi
    if (( total_seen % 1000 == 0 )); then
      echo "[$(date +%H:%M:%S)] paged $total_seen contacts so far..." >&2
    fi
    # Rate-limit gently
    sleep 0.1
  done
  # Sort + dedupe the APN cache.
  sort -u "$APN_CACHE.tmp" > "$APN_CACHE"
  rm -f "$APN_CACHE.tmp"
  CACHED=$(wc -l < "$APN_CACHE" | tr -d ' ')
  echo "[$(date +%H:%M:%S)] Cached $CACHED unique APNs from $total_seen Stride contacts" >&2
fi

# ── Step 2: filter the input CSV ───────────────────────────────────────────
# Use awk to find the APN column index from the header, then filter rows.
KEPT=0
DROPPED=0

awk -v apn_col="$APN_COLUMN" -v cache="$APN_CACHE" '
BEGIN {
  FS = ","; OFS = ","
  while ((getline line < cache) > 0) { existing[line] = 1 }
  close(cache)
}
NR == 1 {
  print
  for (i = 1; i <= NF; i++) {
    h = $i; gsub(/^[" ]+|[" ]+$/, "", h)
    if (h == apn_col) apn_idx = i
  }
  if (apn_idx == 0) {
    print "ERROR: no column named \"" apn_col "\" in header" > "/dev/stderr"
    exit 2
  }
  next
}
{
  apn = $apn_idx
  gsub(/^[" ]+|[" ]+$/, "", apn)
  if (apn == "") {
    # No APN — keep it (caller should still review)
    print
    kept++
    next
  }
  if (apn in existing) {
    dropped++
  } else {
    print
    kept++
  }
}
END {
  printf "Dedupe complete: kept %d, dropped %d (already in Stride)\n",
    kept, dropped > "/dev/stderr"
}' "$INPUT"
