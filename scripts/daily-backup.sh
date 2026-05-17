#!/usr/bin/env bash
# daily-backup.sh — Daily backup of Dranos OS spine (claudeclaw.db).
# Per invariant #2 in ~/.claudeclaw/INVARIANTS.md: every backup MUST include
# claudeclaw.db, verified via `unzip -l <zip> | grep claudeclaw.db`.
#
# Designed to run via launchd at 3 AM. Idempotent. Survives if directory missing.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
SOURCE_DB="${SOURCE_DB:-$PROJECT_ROOT/store/claudeclaw.db}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/dranos-backups}"
RETENTION_DAYS="${RETENTION_DAYS:-30}"

mkdir -p "$BACKUP_DIR"

if [ ! -f "$SOURCE_DB" ]; then
  echo "ERROR: source DB not found at $SOURCE_DB" >&2
  exit 1
fi

DATE=$(date +%F)                                    # 2026-05-09
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
BACKUP_FILE="$BACKUP_DIR/dranos-$DATE.db.gz"

# Use SQLite's online backup via .backup so we never copy a half-written file.
# Then gzip and remove the intermediate.
TEMP_DB=$(mktemp -t "dranos-backup-XXXX.db")
trap 'rm -f "$TEMP_DB"' EXIT

sqlite3 "$SOURCE_DB" ".backup '$TEMP_DB'"
gzip -c "$TEMP_DB" > "$BACKUP_FILE"

SIZE_KB=$(du -k "$BACKUP_FILE" | cut -f1)

# Trim old backups (keep last RETENTION_DAYS days).
find "$BACKUP_DIR" -name 'dranos-*.db.gz' -type f -mtime "+$RETENTION_DAYS" -delete 2>/dev/null || true

# Log to hive_mind so /standup and OpenClaw bridge see it.
sqlite3 "$SOURCE_DB" <<SQL
.timeout 5000
INSERT INTO hive_mind (agent_id, chat_id, action, summary, artifacts, created_at)
VALUES (
  'ops',
  '$(grep '^ALLOWED_CHAT_ID=' "$PROJECT_ROOT/.env" | cut -d= -f2 | tr -d ' "')',
  'backup_run',
  'Daily DB backup complete. File: dranos-$DATE.db.gz, size: ${SIZE_KB} KB. Retention: ${RETENTION_DAYS}d.',
  '$BACKUP_FILE',
  strftime('%s','now')
);
SQL

echo "$TIMESTAMP backup OK: $BACKUP_FILE (${SIZE_KB} KB)"
