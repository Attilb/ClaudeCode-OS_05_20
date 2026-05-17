#!/usr/bin/env bash
# dump-interceptor-log.sh — dump the fetch+XHR interceptor log from the
# browser-harness daemon's Chrome. Filters out Mapbox tile noise so we
# only see Land Insights API calls.

BU_NAME=dranos-os ~/.local/bin/browser-harness -c '
import json
log_raw = js("JSON.stringify(window.__finalLog || [])")
try:
    entries = json.loads(log_raw)
except Exception as e:
    print("parse error:", e); exit(1)

filtered = []
for e in entries:
    u = e.get("u", "")
    if "mapbox" in u.lower(): continue
    if "/tile" in u.lower(): continue
    if "/fonts/" in u.lower(): continue
    if ".pbf" in u.lower(): continue
    filtered.append(e)

print(f"=== {len(filtered)} non-mapbox calls ({len(entries)} total) ===")
print()
for e in filtered:
    print("[" + e.get("type", "?") + "] " + e.get("m", "?") + " " + e.get("u", "")[:200])
    print("  status: " + str(e.get("st", e.get("err", "?"))) + " | ms: " + str(e.get("ms", "?")))
    if e.get("b"):
        print("  req body: " + e.get("b", "")[:500])
    if e.get("r"):
        print("  resp:     " + e.get("r", "")[:500])
    print()
'
