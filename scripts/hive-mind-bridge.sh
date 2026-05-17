#!/usr/bin/env bash
# hive-mind-bridge.sh — read-only sync from Dranos OS hive_mind → OpenClaw spine.db spine_events.
# Per the v1.3 flowchart: OpenClaw is a read-only observer of Dranos OS.
#
# Watermark is stored in claudeclaw.db (table: bridge_state). Idempotent: re-running
# without new rows is a no-op.
#
# Usage:
#   hive-mind-bridge.sh           Run a sync pass.
#   hive-mind-bridge.sh status    Print watermark + counts.
#   hive-mind-bridge.sh reset     Reset watermark to 0 (re-syncs everything).

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
CLAUDECLAW_DB="${CLAUDECLAW_DB:-$PROJECT_ROOT/store/claudeclaw.db}"
SPINE_DB="${SPINE_DB:-$HOME/.openclaw/workspace/brain/db/spine.db}"

# Sanity checks.
[ -f "$CLAUDECLAW_DB" ] || { echo "claudeclaw.db not found at $CLAUDECLAW_DB" >&2; exit 1; }
[ -f "$SPINE_DB"      ] || { echo "spine.db not found at $SPINE_DB"          >&2; exit 1; }

# Bootstrap the watermark table (idempotent — no-op if it already exists).
sqlite3 "$CLAUDECLAW_DB" <<'SQL'
.timeout 5000
CREATE TABLE IF NOT EXISTS bridge_state (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
);
INSERT OR IGNORE INTO bridge_state (key, value)
VALUES ('spine_db_last_synced_hive_mind_id', '0');
SQL

cmd="${1:-sync}"

case "$cmd" in
  status)
    last_id=$(sqlite3 "$CLAUDECLAW_DB" "SELECT value FROM bridge_state WHERE key='spine_db_last_synced_hive_mind_id';")
    hm_total=$(sqlite3 "$CLAUDECLAW_DB" "SELECT COUNT(*) FROM hive_mind;")
    hm_pending=$(sqlite3 "$CLAUDECLAW_DB" "SELECT COUNT(*) FROM hive_mind WHERE id > $last_id;")
    spine_total=$(sqlite3 "$SPINE_DB" "SELECT COUNT(*) FROM spine_events;")
    spine_from_dranos=$(sqlite3 "$SPINE_DB" "SELECT COUNT(*) FROM spine_events WHERE source LIKE 'dranos-os:%';")
    jq -n \
      --argjson last "$last_id" \
      --argjson hm_total "$hm_total" \
      --argjson hm_pending "$hm_pending" \
      --argjson spine_total "$spine_total" \
      --argjson spine_from_dranos "$spine_from_dranos" \
      '{
        watermark: $last,
        claudeclaw_hive_mind: {total: $hm_total, pending: $hm_pending},
        openclaw_spine_events: {total: $spine_total, from_dranos_os: $spine_from_dranos}
      }'
    exit 0
    ;;

  reset)
    sqlite3 "$CLAUDECLAW_DB" "UPDATE bridge_state SET value='0', updated_at=strftime('%s','now') WHERE key='spine_db_last_synced_hive_mind_id';"
    echo '{"reset": true, "watermark": 0}'
    exit 0
    ;;

  sync) ;;
  *) echo "usage: hive-mind-bridge.sh [sync|status|reset]" >&2; exit 1 ;;
esac

# Map hive_mind.action → spine_events.event_type (CHECK-constrained list).
map_event_type() {
  case "$1" in
    sms_*|*_sms*)                      echo "sms" ;;
    vapi_*|*_dispatched|*_dial*|call_*) echo "call" ;;
    email_*)                           echo "email" ;;
    cron_*|*_cron*)                    echo "cron_run" ;;
    refused_*|dnc_*|*_decision|*_authorized) echo "decision" ;;
    health_*|backup_*|migration_*|consolidation_*|*_state) echo "self_state" ;;
    monday_pull|comp_*|stride_logged|*_run|*_drafted|*_logged) echo "tool_call" ;;
    *)                                 echo "other" ;;
  esac
}

# Pull pending rows. Order by id so watermark advances monotonically.
last_id=$(sqlite3 "$CLAUDECLAW_DB" "SELECT value FROM bridge_state WHERE key='spine_db_last_synced_hive_mind_id';")

# Use \x1f (unit separator) as field delim so summary text with tabs/pipes survives.
rows=$(sqlite3 -separator $'\x1f' "$CLAUDECLAW_DB" \
  "SELECT id, agent_id, chat_id, action, summary, COALESCE(artifacts,''), created_at
   FROM hive_mind WHERE id > $last_id ORDER BY id ASC LIMIT 500;")

if [ -z "$rows" ]; then
  jq -n --argjson last "$last_id" '{synced: 0, watermark: $last, note: "no new hive_mind rows"}'
  exit 0
fi

inserted=0
new_watermark=$last_id

# Process line-by-line; each line is one hive_mind row.
while IFS= read -r line; do
  # Split on \x1f.
  IFS=$'\x1f' read -r hm_id agent_id chat_id action summary artifacts created_at_epoch <<< "$line"

  event_type=$(map_event_type "$action")
  spine_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
  # Convert epoch → ISO 8601 UTC.
  created_at_iso=$(date -u -r "$created_at_epoch" +"%Y-%m-%dT%H:%M:%SZ")

  # Build JSON fields safely with jq.
  tags=$(jq -n \
    --arg agent "$agent_id" \
    --arg action "$action" \
    '["dranos-os", ("agent:" + $agent), ("action:" + $action)]')

  entity_refs=$(jq -n \
    --arg chat "$chat_id" \
    --arg artifacts "$artifacts" \
    '[{type: "telegram_chat", id: $chat}] + (if $artifacts == "" then [] else [{type: "artifact", value: $artifacts}] end)')

  body=$(printf '%s' "$summary")

  # Insert into spine_events with busy_timeout. If OpenClaw is mid-write we wait up to 5s.
  sqlite3 "$SPINE_DB" <<SQL
.timeout 5000
INSERT INTO spine_events (id, created_at, event_type, source, entity_refs, tags, body, verify_state, provenance)
VALUES (
  '$spine_id',
  '$created_at_iso',
  '$event_type',
  'dranos-os:$agent_id',
  '$(printf '%s' "$entity_refs" | sed "s/'/''/g")',
  '$(printf '%s' "$tags"        | sed "s/'/''/g")',
  '$(printf '%s' "$body"        | sed "s/'/''/g")',
  'n/a',
  '$(jq -n --arg src "dranos-os" --arg hm "$hm_id" '{source: $src, dranos_hive_mind_id: ($hm | tonumber)}' | sed "s/'/''/g")'
);
SQL

  inserted=$((inserted + 1))
  new_watermark=$hm_id
done <<< "$rows"

# Advance the watermark only after all inserts succeed.
sqlite3 "$CLAUDECLAW_DB" "UPDATE bridge_state SET value='$new_watermark', updated_at=strftime('%s','now') WHERE key='spine_db_last_synced_hive_mind_id';"

jq -n \
  --argjson inserted "$inserted" \
  --argjson watermark "$new_watermark" \
  '{synced: $inserted, watermark: $watermark}'
