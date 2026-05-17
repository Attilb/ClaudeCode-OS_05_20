#!/usr/bin/env bash
set -uo pipefail

RUN_ID="${1:?usage: reprocess-skipped.sh <runId>}"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
export RUN_ID PROJECT_ROOT

python3 <<'PY'
import json, os, subprocess

PROJECT_ROOT = os.environ['PROJECT_ROOT']
RUN_ID = os.environ['RUN_ID']
RUN_DIR = f"{PROJECT_ROOT}/store/lead-runs/{RUN_ID}"
DEDUP_FILE = f"{RUN_DIR}/dedup-running.csv"
STATE_FILE = f"{RUN_DIR}/phase-b-state.json"

with open(STATE_FILE) as f:
    state_data = json.load(f)
completed_keys = {(r['state'], r['county'], r['bracket']) for r in state_data.get('completed', [])}

plan_out = subprocess.check_output(
    ['python3', f'{PROJECT_ROOT}/scripts/lead-runs/parse-pull-plan.py',
     f'{RUN_DIR}/pull-plan.md'], text=True)
plan = [json.loads(l) for l in plan_out.splitlines()]

def slug_for(st, county, bracket):
    state_lc = st.lower()
    county_slug = ''.join(c.lower() if c.isalnum() else '-' for c in county).strip('-')
    return f"{state_lc}-{county_slug}-{bracket}ac.csv"

processed = 0
added_total = 0

for entry in plan:
    st = entry['state']
    county = entry['county']
    bracket = entry['bracket']
    key = (st, county, bracket)
    if key in completed_keys:
        continue
    fname = slug_for(st, county, bracket)
    raw_path = os.path.join(RUN_DIR, 'raw', fname)
    if not os.path.exists(raw_path):
        continue

    with open(raw_path) as f:
        raw_count = sum(1 for _ in f) - 1
    if raw_count <= 0:
        print(f"  {st} {county} {bracket}: empty CSV, skipping")
        continue

    deduped_tmp = f"/tmp/reprocess-{fname[:-4]}-deduped.csv"
    r = subprocess.run(
        ['bash', f'{PROJECT_ROOT}/scripts/lead-pipeline/dedupe-vs-stride.sh', raw_path],
        capture_output=True, text=True
    )
    with open(deduped_tmp, 'w') as f: f.write(r.stdout)
    with open(deduped_tmp) as f:
        dedup_count = max(0, sum(1 for _ in f) - 1)

    if not os.path.exists(DEDUP_FILE):
        subprocess.run(['cp', deduped_tmp, DEDUP_FILE])
    else:
        with open(DEDUP_FILE, 'a') as out:
            with open(deduped_tmp) as src:
                next(src, None)
                for line in src: out.write(line)

    with open(DEDUP_FILE) as f:
        running = sum(1 for _ in f) - 1

    state_data.setdefault('completed', []).append({
        'state': st, 'county': county, 'bracket': bracket,
        'raw': raw_count, 'deduped': dedup_count, 'running_after': running,
        'source': 'reprocessed_from_raw'
    })
    state_data['skipped'] = [s for s in state_data.get('skipped', [])
                             if not (s.get('state')==st and s.get('county')==county and s.get('bracket')==bracket)]

    print(f"  {st} {county} {bracket}: raw={raw_count} dedup={dedup_count} running={running}")
    processed += 1
    added_total += dedup_count

with open(STATE_FILE, 'w') as f:
    json.dump(state_data, f, indent=2)

with open(DEDUP_FILE) as f:
    final = sum(1 for _ in f) - 1
print(f"\nReprocessed {processed} counties, added {added_total} dedup'd APNs.")
print(f"Final running_total: {final}")
PY
