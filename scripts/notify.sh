#!/bin/bash
# Send a Telegram message mid-task.
# Usage:
#   notify.sh "message text"                  → posts from main bot to all configured chats
#   notify.sh --agent <name> "message text"   → posts from named agent's bot
#
# Reads from .env in the project root:
#   TELEGRAM_BOT_TOKEN              main bot (always)
#   ALLOWED_CHAT_ID                 Dwight's DM (default destination)
#   ALL_CHAT_ID                     optional shared group with Nichole + all bots (dual-post target)
#   <NAME>_BOT_TOKEN                per-agent bot token (used with --agent flag)
#
# When ALL_CHAT_ID is set, every message is dual-posted (DM + group).
# When --agent <name> is used, the named agent's bot is the sender — falls back to main bot if its token is missing.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/../.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "notify.sh: .env not found at $ENV_FILE" >&2
  exit 1
fi

AGENT=""
if [ "$1" = "--agent" ]; then
  AGENT="$2"
  shift 2
fi
MESSAGE="$1"

if [ -z "$MESSAGE" ]; then
  echo "notify.sh: empty message" >&2
  exit 1
fi

# Resolve token
TOKEN=""
if [ -n "$AGENT" ]; then
  # map agent name -> env var
  case "$AGENT" in
    comms)                 TOKEN_VAR="COMMS_BOT_TOKEN" ;;
    content)               TOKEN_VAR="CONTENT_BOT_TOKEN" ;;
    ops)                   TOKEN_VAR="OPS_BOT_TOKEN" ;;
    research)              TOKEN_VAR="RESEARCH_BOT_TOKEN" ;;
    code-builder|codebuilder) TOKEN_VAR="CODEBUILDER_BOT_TOKEN" ;;
    buyer-builder-comping|comping|bbc) TOKEN_VAR="COMPING_BOT_TOKEN" ;;
    main|*)                TOKEN_VAR="TELEGRAM_BOT_TOKEN" ;;
  esac
  TOKEN=$(grep -E "^${TOKEN_VAR}=" "$ENV_FILE" | cut -d'=' -f2- | tr -d '"' | tr -d "'")
fi

# Fall back to main bot token if agent token missing or no agent
if [ -z "$TOKEN" ]; then
  TOKEN=$(grep -E '^TELEGRAM_BOT_TOKEN=' "$ENV_FILE" | cut -d'=' -f2- | tr -d '"' | tr -d "'")
fi

ALLOWED_CHAT_ID=$(grep -E '^ALLOWED_CHAT_ID=' "$ENV_FILE" | cut -d'=' -f2- | tr -d '"' | tr -d "'")
ALL_CHAT_ID=$(grep -E '^ALL_CHAT_ID=' "$ENV_FILE" | cut -d'=' -f2- | tr -d '"' | tr -d "'")

if [ -z "$TOKEN" ] || [ -z "$ALLOWED_CHAT_ID" ]; then
  echo "notify.sh: missing bot token or ALLOWED_CHAT_ID in .env" >&2
  exit 1
fi

# Optional agent label prefix so the source is visible when many bots share the group
PREFIX=""
if [ -n "$AGENT" ] && [ -n "$ALL_CHAT_ID" ]; then
  PREFIX="[$AGENT] "
fi

send_to() {
  local chat="$1"
  curl -s -X POST "https://api.telegram.org/bot${TOKEN}/sendMessage" \
    -d chat_id="${chat}" \
    --data-urlencode text="${PREFIX}${MESSAGE}" \
    -d parse_mode="HTML" > /dev/null
}

# Always post to ALLOWED_CHAT_ID (Dwight DM)
send_to "$ALLOWED_CHAT_ID"

# Dual-post to ALL_CHAT_ID if configured AND distinct
if [ -n "$ALL_CHAT_ID" ] && [ "$ALL_CHAT_ID" != "$ALLOWED_CHAT_ID" ]; then
  send_to "$ALL_CHAT_ID"
fi

# Mirror into conversation_log so the Mission Control dashboard "All chat" view shows it.
# Best-effort: never block on DB write failure.
DB_PATH="$SCRIPT_DIR/../store/claudeclaw.db"
if [ -f "$DB_PATH" ] && command -v sqlite3 >/dev/null 2>&1; then
  ESCAPED=$(printf "%s" "${PREFIX}${MESSAGE}" | sed "s/'/''/g")
  sqlite3 "$DB_PATH" "INSERT INTO conversation_log (chat_id, session_id, role, content, created_at) VALUES ('${ALLOWED_CHAT_ID}', NULL, 'assistant', '${ESCAPED}', strftime('%s','now'));" 2>/dev/null || true
fi
