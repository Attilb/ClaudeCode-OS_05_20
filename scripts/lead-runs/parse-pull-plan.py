#!/usr/bin/env python3
"""Extract county rows from a pull-plan.md.

Outputs one JSON object per line: {tier, state, county, bracket, est_parcels, notes}.
Tier 1 rows first, then Tier 2, then Tier 3. The driver consumes this as its work queue.
"""

import re
import sys
import json

if len(sys.argv) != 2:
    print(f"Usage: {sys.argv[0]} <pull-plan.md>", file=sys.stderr)
    sys.exit(2)

with open(sys.argv[1], "r", encoding="utf-8") as f:
    text = f.read()

tier_pattern = re.compile(r"^##\s+Tier\s+(\d+)", re.IGNORECASE | re.MULTILINE)
sections = []
last_end = None
for m in tier_pattern.finditer(text):
    if last_end is not None:
        sections.append((last_tier, text[last_end : m.start()]))
    last_tier = int(m.group(1))
    last_end = m.start()
if last_end is not None:
    sections.append((last_tier, text[last_end:]))

row_re = re.compile(r"^\|\s*\d+\s*\|", re.MULTILINE)

out = []
for tier, block in sections:
    for line in block.splitlines():
        if not row_re.match(line):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 4:
            continue
        try:
            state = cells[1]
            county = cells[2]
            bracket = cells[3]
        except IndexError:
            continue
        # Reject header / separator rows that slipped through (e.g., "---").
        if state.startswith("-") or county.startswith("-"):
            continue
        est = ""
        if len(cells) >= 11:
            est = cells[10]
        elif len(cells) >= 9:
            est = cells[8]
        notes = cells[-1] if len(cells) > 4 else ""
        out.append({
            "tier": tier,
            "state": state,
            "county": county.replace(" County", "").strip(),
            "bracket": bracket,
            "est_parcels": est,
            "notes": notes,
        })

for row in out:
    print(json.dumps(row, ensure_ascii=False))
