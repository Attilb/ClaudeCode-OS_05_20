#!/usr/bin/env bash
# format-for-stride.sh — convert a Land Insights export CSV (post-dedupe)
# into JSONL where each line is a single Stride POST /contacts/ payload.
#
# Usage:
#   format-for-stride.sh <input.csv> [--batch-tag NAME]
#
# Output goes to stdout. One JSON object per line.
#
# Fuzzy-matches column names: "Owner Name" / "OwnerFullName" / "FirstName" all work.
# Uses python csv module so quoted commas (e.g. "May 16, 2026") don't shift columns.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

INPUT="${1:?usage: format-for-stride.sh <input.csv> [--batch-tag NAME]}"
BATCH_TAG=""
if [ "${2:-}" = "--batch-tag" ]; then
  BATCH_TAG="${3:?--batch-tag requires a value}"
fi

[ -f "$INPUT" ] || { echo "ERROR: input file not found: $INPUT" >&2; exit 1; }

if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a; . "$PROJECT_ROOT/.env"; set +a
fi
: "${STRIDE_LOCATION_ID:?STRIDE_LOCATION_ID not set}"

INPUT="$INPUT" BATCH_TAG="$BATCH_TAG" LOC_ID="$STRIDE_LOCATION_ID" PROJECT_ROOT="$PROJECT_ROOT" python3 - <<'PY'
import csv, json, os, re, sys

INPUT = os.environ["INPUT"]
BATCH_TAG = os.environ.get("BATCH_TAG", "")
LOC_ID = os.environ["LOC_ID"]
PROJECT_ROOT = os.environ["PROJECT_ROOT"]

FIELDS = {
    "apn":             "ng1tUFgWAe1dTEHOFoHW",
    "county":          "1qPDsRZsrhdj3BAGlXqz",
    "state":           "8FVh6sqVdhAJjgIffpVa",
    "acreage":         "Jd10weeTn2wQAtsoB7qR",
    "prop_addr":       "3Zp3DQzTuHFeu8fXmCxZ",
    "prop_city":       "raytT5UXuwR9N63QjQmu",
    "prop_zip":        "JBRFKbe7841sDHdjA31v",
    "phone_primary":   "iScavluznvmYmosA2bTx",
    "phone_secondary": "iozP9XVx4CgVo4FNwn5Z",
    "market_value":    "7mvUipu1ehAxzcrSo0DA",
    "market_value_ppa":"FzG0Lync2rDj1z7oW4Tx",
    "offer_price":     "RmRPBJd3vaIG25N7vpzh",
    "offer_pct":       "HZWBA154hHVn3iBjs5Rn",
    "potential_spread":"s1b4s06sUCp4jxTOiIL8",
    "ref_code":        "kdLk3yQbC7fNxG7ZJWau",
}

# Sequential ref-code counter. Persists across runs.
REF_COUNTER_PATH = os.path.join(PROJECT_ROOT, "store", "ref-code-counter.txt")
def next_ref_code():
    os.makedirs(os.path.dirname(REF_COUNTER_PATH), exist_ok=True)
    try:
        n = int(open(REF_COUNTER_PATH).read().strip())
    except Exception:
        n = 5360  # highest existing LM-DFF-NNNN as of 2026-05-12 backfill
    n += 1
    open(REF_COUNTER_PATH, "w").write(str(n))
    return f"LM-DFF-{n:04d}"

def to_num(s):
    s = (s or "").strip().replace(",", "").replace("$","")
    try: return float(s)
    except: return None

def norm(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())

# Resolve a logical column to the first matching real header.
# Land Insights export headers don't use the word "property" — `Parcel Address`,
# `City`, `ZIP` are the property columns; `Mail Address`, `Mail City` etc are
# the owner-mailing columns.
ALIASES = {
    "apn":         ["apn", "parcelnumber"],
    "first":       ["owner1firstname", "ownerfirstname", "ownerfirstnames", "firstname"],
    "last":        ["owner1lastname", "ownerlastname", "ownerlastnames", "lastname"],
    "full":        ["owner1fullname", "ownerfullname", "ownername", "ownernames", "fullname"],
    "mail_addr":   ["mailaddress", "mailingaddress", "mailfulladdress"],
    "mail_city":   ["mailcity", "mailingcity"],
    "mail_state":  ["mailstate", "mailingstate"],
    "mail_zip":    ["mailzip", "mailingzip"],
    "prop_addr":   ["parceladdress", "propertyaddress", "propaddress"],
    "prop_city":   ["city", "propertycity", "propcity"],
    "prop_state":  ["state", "propertystate", "propstate"],
    "prop_zip":    ["zip", "propertyzip", "propzip"],
    "county":      ["county"],
    "acreage":     ["acreage", "acres"],
    "market_val":  ["marketvalueestimate"],
    "market_ppa":  ["marketvalueestimateppa"],
    "phone1":      ["phone1", "phone"],
    "phone2":      ["phone2"],
    "phone3":      ["phone3"],
    "email":       ["email"],
}

emitted = 0
with open(INPUT, newline="", encoding="utf-8-sig") as f:
    reader = csv.reader(f)
    header = next(reader)
    norm_header = [norm(h) for h in header]
    idx = {}
    for key, aliases in ALIASES.items():
        for a in aliases:
            if a in norm_header:
                idx[key] = norm_header.index(a)
                break

    if "apn" not in idx:
        sys.stderr.write("ERROR: no APN column found. Need APN or ParcelNumber.\n")
        sys.exit(2)

    def cell(row, key):
        i = idx.get(key)
        if i is None or i >= len(row):
            return ""
        return (row[i] or "").strip().strip('"').strip()

    for row in reader:
        apn = cell(row, "apn")
        if not apn:
            continue

        fname = cell(row, "first")
        lname = cell(row, "last")
        if not fname or not lname:
            full = cell(row, "full")
            if full:
                parts = full.split()
                if not fname and parts:
                    fname = parts[0]
                if not lname and len(parts) > 1:
                    lname = parts[-1]
        if not fname and not lname:
            fname = "Unknown"
            lname = f"Owner-{apn}"

        phone1 = cell(row, "phone1")
        phone2 = cell(row, "phone2")
        email  = cell(row, "email")

        payload = {
            "firstName": fname,
            "lastName": lname,
            "locationId": LOC_ID,
        }
        if email:  payload["email"] = email
        if phone1: payload["phone"] = phone1

        mail_addr  = cell(row, "mail_addr")
        mail_city  = cell(row, "mail_city")
        mail_state = cell(row, "mail_state")
        mail_zip   = cell(row, "mail_zip")
        if mail_addr:  payload["address1"]   = mail_addr
        if mail_city:  payload["city"]       = mail_city
        if mail_state: payload["state"]      = mail_state
        if mail_zip:   payload["postalCode"] = mail_zip

        tags = ["created-by-dranos-os", "incoming-lead"]
        if BATCH_TAG:
            tags.append(BATCH_TAG)
        payload["tags"] = tags

        cf = []
        def add_cf(logical_key, value):
            if value:
                cf.append({"id": FIELDS[logical_key], "value": value})

        add_cf("apn", apn)
        add_cf("county", cell(row, "county"))
        prop_state = cell(row, "prop_state")
        add_cf("state", prop_state)
        add_cf("acreage", cell(row, "acreage"))
        add_cf("prop_addr", cell(row, "prop_addr"))
        add_cf("prop_city", cell(row, "prop_city"))
        add_cf("prop_zip", cell(row, "prop_zip"))
        add_cf("phone_primary", phone1)
        add_cf("phone_secondary", phone2)

        # Comping math — 40% MAO standard. Only fires when LI exported a
        # Market Value Estimate; rows without it stay unpriced and get
        # flagged on the receiving side.
        mv = to_num(cell(row, "market_val"))
        if mv is not None and mv > 0:
            offer = int(round(0.40 * mv))
            spread = int(round(mv - offer))
            add_cf("market_value", int(round(mv)))
            ppa = to_num(cell(row, "market_ppa"))
            if ppa is not None and ppa > 0:
                add_cf("market_value_ppa", round(ppa, 2))
            add_cf("offer_price", offer)
            add_cf("offer_pct", "40%")
            add_cf("potential_spread", spread)
            add_cf("ref_code", next_ref_code())

        if cf:
            payload["customFields"] = cf

        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        emitted += 1

sys.stderr.write(f"Formatted {emitted} Stride payloads\n")
PY
