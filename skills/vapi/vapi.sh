#!/usr/bin/env bash
# vapi.sh — VAPI (https://api.vapi.ai) wrapper for Dranos OS
# Reads VAPI_API_KEY from project .env. All output is JSON.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$PROJECT_ROOT/.env"
  set +a
fi

: "${VAPI_API_KEY:?VAPI_API_KEY not set in $PROJECT_ROOT/.env}"
: "${VAPI_BASE_URL:=https://api.vapi.ai}"

vapi_get() {
  curl -sS \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    -H "Accept: application/json" \
    "$VAPI_BASE_URL$1"
}

vapi_post() {
  curl -sS -X POST \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -d "$2" \
    "$VAPI_BASE_URL$1"
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  ping)
    # Returns count of assistants — useful as health check + matches invariant #1.
    vapi_get "/assistant?limit=100" \
      | jq '{assistantCount: length, sampleAssistant: .[0] | {id, name, model: .model.model}}'
    ;;

  list-assistants)
    limit="${1:-100}"
    vapi_get "/assistant?limit=$limit" \
      | jq 'map({id, name, model: .model.model, firstMessage: (.firstMessage // "" | .[0:80])})'
    ;;

  list-phone-numbers)
    vapi_get "/phone-number?limit=100" \
      | jq 'map({id, number, name, provider})'
    ;;

  get-assistant)
    assistant_id="${1:?usage: vapi.sh get-assistant <assistantId>}"
    vapi_get "/assistant/$assistant_id" \
      | jq '{id, name, model: .model, firstMessage, voice: .voice, server: .server.url, createdAt, updatedAt}'
    ;;

  get-phone-number)
    phone_id="${1:?usage: vapi.sh get-phone-number <phoneNumberId>}"
    vapi_get "/phone-number/$phone_id" | jq '.'
    ;;

  list-calls)
    limit="${1:-20}"
    vapi_get "/call?limit=$limit" \
      | jq 'map({id, status, type, startedAt, endedAt, durationSec: ((.endedAt // "0" | fromdateiso8601? // 0) - (.startedAt // "0" | fromdateiso8601? // 0)), assistantId, phoneNumberId, customer: .customer.number, endedReason})'
    ;;

  get-call)
    call_id="${1:?usage: vapi.sh get-call <callId>}"
    vapi_get "/call/$call_id" \
      | jq '{id, status, startedAt, endedAt, endedReason, cost, assistantId, phoneNumberId, customer, transcript: (.transcript // "<no transcript>" | .[0:1000])}'
    ;;

  count)
    # Assistant + phone count for invariant #1 (backups query VAPI live).
    ASSISTANTS=$(vapi_get "/assistant?limit=100" | jq 'length')
    PHONES=$(vapi_get "/phone-number?limit=100" | jq 'length')
    jq -n --argjson a "$ASSISTANTS" --argjson p "$PHONES" '{assistants: $a, phoneNumbers: $p}'
    ;;

  dial)
    # GATED — refuses unless --confirm-i-checked-dnc is passed AS THE FIRST ARG.
    # The agent calling this MUST have already run stride.sh dnc-check on the customer.
    if [ "${1:-}" != "--confirm-i-checked-dnc" ]; then
      cat >&2 <<'EOF'
REFUSED: vapi.sh dial requires explicit DNC confirmation.

Required flow:
  1. Run stride.sh dnc-check <contactId> first.
  2. If dnc: false, then call:
       vapi.sh dial --confirm-i-checked-dnc <assistantId> <phoneNumberId> <customerNumber> [customerName] [contactId]
  3. The contactId arg is optional but strongly recommended — it gets logged on the call for traceability.

This guard exists because outbound dials without DNC checks are a Lucia-drift class
incident (ref: ~/.claudeclaw/INVARIANTS.md #5, #6, #7). Bypassing it requires a
signed Dwight Telegram message quoted in the commit that removes this check.
EOF
      exit 2
    fi
    shift
    # GLOBAL KILL SWITCH check — refuses if outbound is killed.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON. No outbound dials. Run scripts/killswitch.sh status for context."}' >&2
      exit 7
    fi
    assistant_id="${1:?usage: vapi.sh dial --confirm-i-checked-dnc <assistantId> <phoneNumberId> <customerNumber> [customerName] [contactId]}"
    phone_id="${2:?usage: ...<phoneNumberId>...}"
    customer_number="${3:?usage: ...<customerNumber>...}"
    customer_name="${4:-Unknown}"
    contact_id="${5:-}"
    payload=$(jq -n \
      --arg aid "$assistant_id" \
      --arg pid "$phone_id" \
      --arg num "$customer_number" \
      --arg name "$customer_name" \
      --arg cid "$contact_id" \
      '{
        assistantId: $aid,
        phoneNumberId: $pid,
        customer: {number: $num, name: $name},
        assistantOverrides: {
          variableValues: (
            if $cid == "" then {} else {contactId: $cid} end
          )
        }
      }')
    vapi_post "/call" "$payload" | jq '.'
    ;;

  help|--help|-h|*)
    cat <<'EOF'
vapi.sh — VAPI wrapper. All output is JSON.

Read-only:
  ping                                  Health check + assistant count
  list-assistants [limit=100]           List all assistants (id, name, model)
  list-phone-numbers                    List all phone numbers (id, number, name)
  get-assistant <id>                    Full assistant config
  get-phone-number <id>                 Full phone number config
  list-calls [limit=20]                 Recent calls
  get-call <id>                         Call details + transcript
  count                                 Assistant + phone counts (for invariant #1)

Write (heavily gated):
  dial --confirm-i-checked-dnc <assistantId> <phoneNumberId> <customer#> [customerName] [contactId]
                                        Initiate outbound dial. REFUSES without --confirm flag.

Examples:
  vapi.sh ping
  vapi.sh list-phone-numbers
  vapi.sh get-call abc123
  # Anna #1 outbound to Bob:
  vapi.sh dial --confirm-i-checked-dnc 6b391069-d62f-4332-9c2c-27d7de3b5dc0 c0578f74-e584-408e-9b46-f58a53d669fa "+13105551234" "Bob Smith" stride_contact_xyz

Invariants:
  #1 Backup count must match live `vapi.sh count` — currently 24 assistants, 14 phones.
  #10 VAPI is API-only — never browser-use (Google SSO blocks).
  #11 Gold-standard 18 (or 24 total) assistants are LOCKED. No PATCH without
       Dwight's Telegram-quoted commit message.
EOF
    ;;
esac
