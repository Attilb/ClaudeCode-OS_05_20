#!/usr/bin/env bash
# sunday-boot-remaining-agents.sh
# After BotFather rate limit clears (~2026-05-10 12:35 PM):
#   1. /newbot for "Land Mule Code Builder" (e.g. LandMuleCodeBuilder_bot)
#   2. /newbot for "Land Mule Comping" (e.g. LandMuleComping_bot)
#   3. Run this script with both tokens.
#
# Usage:
#   scripts/sunday-boot-remaining-agents.sh <CODEBUILDER_TOKEN> <COMPING_TOKEN>
#
# Does:
#   1. Validates both tokens look like Telegram bot tokens
#   2. Appends them to .env (replacing the commented placeholders)
#   3. Substitutes placeholders in launchd plists, copies to ~/Library/LaunchAgents/
#   4. launchctl load both
#   5. Waits, then tails each agent's log to verify "ClaudeClaw is running"

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
NODE_PATH="${NODE_PATH:-$(command -v node)}"

if [ "$#" -ne 2 ]; then
  cat <<EOF >&2
Usage: $0 <CODEBUILDER_TOKEN> <COMPING_TOKEN>

Both tokens come from BotFather. Look like:
  1234567890:AAH...

Example:
  $0 8666569773:AAFe1sKG6gAIyCxD68_K6Z3TVsXybjcE7Oc 8780608641:AAFNkzC3jO_aW48jFjHTEuS3fdlEhD8gcYM
EOF
  exit 2
fi

CB_TOKEN="$1"
CP_TOKEN="$2"

# Sanity-check token shape: digits, colon, ~35 chars.
for label in "CodeBuilder=$CB_TOKEN" "Comping=$CP_TOKEN"; do
  name="${label%%=*}"
  tok="${label#*=}"
  if ! [[ "$tok" =~ ^[0-9]+:[A-Za-z0-9_-]{30,}$ ]]; then
    echo "ERROR: $name token '$tok' doesn't match Telegram bot-token shape." >&2
    exit 1
  fi
done

ENV_FILE="$PROJECT_ROOT/.env"
[ -f "$ENV_FILE" ] || { echo "ERROR: $ENV_FILE not found." >&2; exit 1; }

echo "[1/5] Appending tokens to .env..."
# Replace the commented placeholder lines if present, otherwise append.
if grep -q "^# CODEBUILDER_BOT_TOKEN=" "$ENV_FILE"; then
  sed -i '' "s|^# CODEBUILDER_BOT_TOKEN=.*$|CODEBUILDER_BOT_TOKEN=$CB_TOKEN|" "$ENV_FILE"
else
  echo "CODEBUILDER_BOT_TOKEN=$CB_TOKEN" >> "$ENV_FILE"
fi

if grep -q "^# COMPING_BOT_TOKEN=" "$ENV_FILE"; then
  sed -i '' "s|^# COMPING_BOT_TOKEN=.*$|COMPING_BOT_TOKEN=$CP_TOKEN|" "$ENV_FILE"
else
  echo "COMPING_BOT_TOKEN=$CP_TOKEN" >> "$ENV_FILE"
fi

echo "[2/5] Substituting + installing launchd plists..."
LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
mkdir -p "$LAUNCH_AGENTS"

for agent in code-builder buyer-builder-comping; do
  src="$PROJECT_ROOT/launchd/com.claudeclaw.${agent}.plist"
  dest="$LAUNCH_AGENTS/com.claudeclaw.${agent}.plist"
  if [ ! -f "$src" ]; then
    echo "ERROR: missing source plist $src" >&2
    exit 1
  fi
  sed -e "s|__PROJECT_DIR__|$PROJECT_ROOT|g" \
      -e "s|__HOME__|$HOME|g" \
      -e "s|__NODE_PATH__|$NODE_PATH|g" \
      "$src" > "$dest"
  echo "  installed $dest"
done

echo "[3/5] Loading launchd services..."
for agent in code-builder buyer-builder-comping; do
  dest="$LAUNCH_AGENTS/com.claudeclaw.${agent}.plist"
  # Unload first if already loaded (safe to fail).
  launchctl unload "$dest" 2>/dev/null || true
  launchctl load "$dest"
  echo "  loaded com.claudeclaw.${agent}"
done

echo "[4/5] Waiting 4s for boot..."
sleep 4

echo "[5/5] Verifying each agent connected..."
for agent in code-builder buyer-builder-comping; do
  log="$PROJECT_ROOT/logs/${agent}.log"
  if [ ! -f "$log" ]; then
    echo "  ⚠ $agent — log file not yet written"
    continue
  fi
  if grep -q "ClaudeClaw is running" "$log"; then
    username=$(grep -oE 'username[^"]*"[^"]+"' "$log" | tail -1 | grep -oE '"[^"]+"$' | tr -d '"')
    echo "  ✓ $agent — online as $username"
  else
    echo "  ⚠ $agent — log exists but no 'running' confirmation. Tail:"
    tail -5 "$log" | sed 's/^/      /'
  fi
done

echo
echo "Done. launchctl list | grep claudeclaw should now show 7 processes (main + 6 sub-agents)."
launchctl list | grep claudeclaw
