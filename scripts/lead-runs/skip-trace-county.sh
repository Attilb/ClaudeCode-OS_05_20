#!/usr/bin/env bash
# skip-trace-county.sh — Re-export ONE county with Standard skip-trace
# enabled, so the CSV comes back with phone fields populated. Same filter
# body as pull-one-county.sh; only the skip_trace field changes.
#
# Writes the enriched CSV to <runDir>/skip-traced/<state>-<county-slug>-<bracket>ac.csv
# Does NOT touch dedup-running.csv or phase-b-state.json — this is a
# post-pull enrichment pass, not a fresh pull.
#
# Usage:
#   LI_JWT=<token> skip-trace-county.sh <runId> <state> <county> <bracket> [report_type]
#   report_type defaults to "standard" (2 credits/hit); "premium" = 3 credits/hit.

set -uo pipefail

RUN_ID="${1:?usage: skip-trace-county.sh <runId> <state> <county> <bracket> [report_type]}"
STATE="${2:?missing state}"
COUNTY="${3:?missing county}"
BRACKET="${4:?missing bracket}"
REPORT_TYPE="${5:-standard}"

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_DIR="$PROJECT_ROOT/store/lead-runs/$RUN_ID"
FIPS_CACHE="$PROJECT_ROOT/store/lead-runs/county-fips-cache.json"

[[ -d "$RUN_DIR" ]] || { echo "RESULT: {\"ok\":false,\"reason\":\"run_dir_not_found\"}"; exit 1; }
[[ -f "$FIPS_CACHE" ]] || { echo "RESULT: {\"ok\":false,\"reason\":\"fips_cache_missing\"}"; exit 1; }

JWT="${LI_JWT:-}"
if [[ -z "$JWT" ]]; then
  echo "RESULT: {\"ok\":false,\"reason\":\"no_li_jwt_in_env\"}"
  exit 1
fi

COUNTY_SLUG=$(echo "$COUNTY" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | sed 's/-*$//' | sed 's/^-*//')
STATE_LC=$(echo "$STATE" | tr '[:upper:]' '[:lower:]')
OUT_FILENAME="${STATE_LC}-${COUNTY_SLUG}-${BRACKET}ac.csv"
OUT_DIR="$RUN_DIR/skip-traced"
OUT_PATH="$OUT_DIR/$OUT_FILENAME"

ACRES_FROM="${BRACKET%-*}"
ACRES_TO="${BRACKET#*-}"

mkdir -p "$OUT_DIR"

FIPS=$(python3 -c "
import json
d = json.load(open('$FIPS_CACHE'))
print(d.get('${STATE}::${COUNTY}', ''))
")

if [[ -z "$FIPS" ]]; then
  echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"fips_not_in_cache\"}"
  exit 0
fi

EXPORT_NAME="${COUNTY}_${STATE}_${BRACKET}ac_SKIPTRACE_$(date +%Y-%m-%d)"
API="https://app-api.landinsights.co"

# Filter body — identical to pull-one-county.sh EXCEPT skip_trace.report_type
read -r -d '' BODY <<EOF || true
{
  "name": "$EXPORT_NAME",
  "scrub_duplicates": false,
  "size_preference": "larger",
  "skip_trace": {"report_type": "$REPORT_TYPE", "created_at": null, "updated_at": null},
  "land_scrub": null,
  "search_filters": {
    "counties": ["$FIPS"],
    "polygons": [], "subdivision": [], "zips_include": [], "zips_exclude": [],
    "zoning": [], "land_use": [],
    "acres_min": $ACRES_FROM, "acres_max": $ACRES_TO,
    "improvement_percentage_max": 25,
    "in_city_limits": null,
    "exclude_corp_owner": true, "exclude_hoa": true,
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

# Purchase with retry on 429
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
  echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"purchase_http_${HTTP_CODE}\",\"body\":$(echo "$BODY_RESP" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))')}"
  exit 0
fi

EXPORT_UUID=$(echo "$PURCHASE_RESP" | sed '/^__HTTP_CODE__:/d' | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))")
if [[ -z "$EXPORT_UUID" ]]; then
  echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"no_export_uuid_in_response\"}"
  exit 0
fi

# Poll status (5min cap — skip-trace can take longer than plain export)
SIGNED_URL=""
PARCEL_COUNT=0
for _ in $(seq 1 100); do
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
    echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"export_failed\"}"
    exit 0
  fi
done

if [[ -z "$SIGNED_URL" ]]; then
  echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"export_did_not_complete_5min\"}"
  exit 0
fi

curl -sS -o "$OUT_PATH" "$SIGNED_URL" || {
  echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"ok\":false,\"reason\":\"s3_download_failed\"}"
  exit 1
}

OUT_LINES=$(wc -l < "$OUT_PATH" | tr -d ' ')
OUT_COUNT=$((OUT_LINES - 1))

echo "RESULT: {\"county\":\"$COUNTY\",\"state\":\"$STATE\",\"bracket\":\"$BRACKET\",\"rows\":$OUT_COUNT,\"file\":\"$OUT_PATH\",\"ok\":true}"
