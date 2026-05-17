#!/usr/bin/env bash
# pull-one-county-dff.sh — DFF Infill version (0.15-1 ac, no HOA exclusion).
# Same architecture as pull-one-county.sh (LIA); body params adjusted for
# DFF methodology per agents/research/dff-research-brain.md and Dwight's
# saved `Infill (.15 - 1 Acres)` filter.
#
# Reads the county FIPS from store/lead-runs/county-fips-cache.json
# (built from public Census Bureau data), reads the JWT from $LI_JWT
# env (set by phase-b-driver.sh at start of run), then runs the full
# export flow with curl + jq:
#   1. POST /api/property/exports/purchase/ with filter body
#   2. Poll GET /api/property/exports/<uuid>/ until status == success
#   3. curl signed S3 URL → CSV
#   4. dedupe-vs-stride, append to dedup-running.csv
#   5. emit PHASEB_RESULT JSON for the driver to parse
#
# This bypasses every flaky browser interaction. Runtime per county is
# typically 5-10 seconds (vs 20-60s with the SPA combobox + retry path).
#
# Usage:
#   LI_JWT=<token> pull-one-county.sh <runId> <state> <county> <bracket>

set -uo pipefail

RUN_ID="${1:?usage: pull-one-county.sh <runId> <state> <county> <bracket>}"
STATE="${2:?missing state}"
COUNTY="${3:?missing county}"
BRACKET="${4:?missing bracket}"

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_DIR="$PROJECT_ROOT/store/lead-runs/$RUN_ID"
FIPS_CACHE="$PROJECT_ROOT/store/lead-runs/county-fips-cache.json"

[[ -d "$RUN_DIR" ]] || { echo "PHASEB_RESULT: {\"ok\":false,\"reason\":\"run_dir_not_found\"}"; exit 1; }
[[ -f "$FIPS_CACHE" ]] || { echo "PHASEB_RESULT: {\"ok\":false,\"reason\":\"fips_cache_missing\"}"; exit 1; }

JWT="${LI_JWT:-}"
if [[ -z "$JWT" ]]; then
  echo "PHASEB_RESULT: {\"ok\":false,\"reason\":\"no_li_jwt_in_env\"}"
  exit 1
fi

COUNTY_SLUG=$(echo "$COUNTY" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | sed 's/-*$//' | sed 's/^-*//')
STATE_LC=$(echo "$STATE" | tr '[:upper:]' '[:lower:]')
RAW_FILENAME="${STATE_LC}-${COUNTY_SLUG}-${BRACKET}ac.csv"
RAW_PATH="$RUN_DIR/raw/$RAW_FILENAME"
DEDUP_FILE="$RUN_DIR/dedup-running.csv"

ACRES_FROM="${BRACKET%-*}"
ACRES_TO="${BRACKET#*-}"

mkdir -p "$RUN_DIR/raw"

# Look up FIPS in cache.
FIPS=$(python3 -c "
import json
d = json.load(open('$FIPS_CACHE'))
print(d.get('${STATE}::${COUNTY}', ''))
")

if [[ -z "$FIPS" ]]; then
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"fips_not_in_cache\"}"
  exit 0
fi

EXPORT_NAME="${COUNTY}_${STATE}_${BRACKET}ac_$(date +%Y-%m-%d)"
API="https://app-api.landinsights.co"

# Build the filter body. Same shape as the captured POST from the live SPA.
read -r -d '' BODY <<EOF || true
{
  "name": "$EXPORT_NAME",
  "scrub_duplicates": false,
  "size_preference": "larger",
  "skip_trace": {"report_type": null, "created_at": null, "updated_at": null},
  "land_scrub": null,
  "search_filters": {
    "counties": ["$FIPS"],
    "polygons": [], "subdivision": [], "zips_include": [], "zips_exclude": [],
    "zoning": [], "land_use": [],
    "acres_min": $ACRES_FROM, "acres_max": $ACRES_TO,
    "improvement_percentage_max": 25,
    "in_city_limits": null,
    "exclude_corp_owner": true, "exclude_hoa": false,
    "exclude_keywords": [], "include_keywords": [],
    "inter_family_flag": null, "is_delinquent": null,
    "out_of_county_owner": null, "out_of_state_owner": true, "out_of_zip_owner": null,
    "ownership_length_max": null, "ownership_length_min": 60,
    "ai_vacant": true, "ai_bad_slope": true, "remove_land_locked": true,
    "only_land_locked": null,
    "wetlands_allowed": 25, "flood_zone_allowed": 25,
    "slope_area_index": 6, "slope_area_percent": null,
    "include_highways": true, "include_local_roads": true, "include_normal_roads": true,
    "remove_duplicate_parcels": null, "deduplicating_type": "larger",
    "include_kml": false, "include_market_value": true, "include_lead_score": false
  }
}
EOF

# 0. Pre-count check — hit /api/property/parcels/?page_size=10 first to
# get the matching parcel count without burning credits. If count < 50,
# skip the county before the purchase step.
PRECOUNT_BODY=$(echo "$BODY" | python3 -c "import json,sys; d=json.load(sys.stdin); print(json.dumps(d['search_filters']))")
PRECOUNT_RESP=$(curl -sS -X POST "${API}/api/property/parcels/?page_size=1" \
  -H "Authorization: Bearer $JWT" \
  -H "Content-Type: application/json" \
  -w "\n__HTTP_CODE__:%{http_code}" \
  --data "$PRECOUNT_BODY" 2>&1)
PC_CODE=$(echo "$PRECOUNT_RESP" | grep -oE '__HTTP_CODE__:[0-9]+' | tail -1 | cut -d: -f2)
if [[ "$PC_CODE" == "200" ]]; then
  PC_COUNT=$(echo "$PRECOUNT_RESP" | sed '/^__HTTP_CODE__:/d' | python3 -c "import json,sys;print(json.load(sys.stdin).get('count', 0))" 2>/dev/null)
  # No minimum count — proceed even if low. Every DFF-scrubbed parcel
  # is a quality lead.
  :
elif [[ "$PC_CODE" == "401" ]]; then
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"purchase_http_401\",\"phase\":\"precount\"}"
  exit 0
fi
# If precount endpoint requires Turnstile or otherwise fails, fall through
# to purchase and pay credits on the post-download count check.

# 1. POST purchase. Retry on 429 with backoff.
PURCHASE_RESP=""
for BACKOFF in 0 30 60 120; do
  if [[ "$BACKOFF" -gt 0 ]]; then sleep "$BACKOFF"; fi
  PURCHASE_RESP=$(curl -sS -X POST "${API}/api/property/exports/purchase/" \
    -H "Authorization: Bearer $JWT" \
    -H "Content-Type: application/json" \
    -w "\n__HTTP_CODE__:%{http_code}" \
    --data "$BODY" 2>&1)
  HTTP_CODE=$(echo "$PURCHASE_RESP" | grep -oE '__HTTP_CODE__:[0-9]+' | tail -1 | cut -d: -f2)
  if [[ "$HTTP_CODE" == "200" || "$HTTP_CODE" == "201" ]]; then break; fi
  if [[ "$HTTP_CODE" != "429" ]]; then break; fi
done

if [[ "$HTTP_CODE" != "200" && "$HTTP_CODE" != "201" ]]; then
  BODY_RESP=$(echo "$PURCHASE_RESP" | sed '/^__HTTP_CODE__:/d' | head -c 400)
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"purchase_http_${HTTP_CODE}\",\"body\":$(echo "$BODY_RESP" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))')}"
  exit 0
fi

EXPORT_UUID=$(echo "$PURCHASE_RESP" | sed '/^__HTTP_CODE__:/d' | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))")
if [[ -z "$EXPORT_UUID" ]]; then
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"no_export_uuid_in_response\"}"
  exit 0
fi

# 2. Poll status (5min cap)
SIGNED_URL=""
PARCEL_COUNT=0
for _ in $(seq 1 60); do
  sleep 3
  STATUS_RESP=$(curl -sS "${API}/api/property/exports/${EXPORT_UUID}/" \
    -H "Authorization: Bearer $JWT" 2>&1)
  STATUS=$(echo "$STATUS_RESP" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('status','?'))" 2>/dev/null)
  if [[ "$STATUS" == "success" ]]; then
    SIGNED_URL=$(echo "$STATUS_RESP" | python3 -c "import json,sys;print(json.load(sys.stdin).get('file',''))")
    PARCEL_COUNT=$(echo "$STATUS_RESP" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('total_rows',0) or 0)")
    break
  fi
  if [[ "$STATUS" == "failed" ]]; then
    echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"export_failed\"}"
    exit 0
  fi
done

if [[ -z "$SIGNED_URL" ]]; then
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"export_did_not_complete_5min\"}"
  exit 0
fi

# 3. Download CSV
curl -sS -o "$RAW_PATH" "$SIGNED_URL" || {
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"s3_download_failed\"}"
  exit 1
}

RAW_LINES=$(wc -l < "$RAW_PATH" | tr -d ' ')
RAW_COUNT=$((RAW_LINES - 1))
# No parcel-count threshold. Every AI-scrubbed parcel that survives our
# filter set is a real DFF-quality lead per the LIA/DFF methodology
# (vacant + good slope + accessible + non-HOA + low wetland/flood + OOS
# owner + non-corporate + 5yr+ hold). Even 10-20 leads from a county
# matters; we'd rather have them than discard for an arbitrary minimum.

# 4. Dedup
DEDUPED_TMP="/tmp/${RAW_FILENAME%.csv}-deduped.csv"
bash "$PROJECT_ROOT/scripts/lead-pipeline/dedupe-vs-stride.sh" "$RAW_PATH" > "$DEDUPED_TMP" 2>/dev/null || {
  echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"raw\":$RAW_COUNT,\"deduped\":0,\"ok\":false,\"reason\":\"dedup_failed\"}"
  exit 0
}

DEDUP_LINES=$(wc -l < "$DEDUPED_TMP" | tr -d ' ')
DEDUP_COUNT=$((DEDUP_LINES - 1))

# Append to running file
if [[ ! -f "$DEDUP_FILE" ]]; then
  cp "$DEDUPED_TMP" "$DEDUP_FILE"
else
  tail -n +2 "$DEDUPED_TMP" >> "$DEDUP_FILE"
fi

RUNNING_TOTAL=$(($(wc -l < "$DEDUP_FILE" | tr -d ' ') - 1))

echo "PHASEB_RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"raw\":$RAW_COUNT,\"deduped\":$DEDUP_COUNT,\"running_total\":$RUNNING_TOTAL,\"ok\":true}"
