#!/usr/bin/env bash
# stride.sh — Stride CRM (GoHighLevel API v2) wrapper for Dranos OS
# Reads credentials from project .env. All output is JSON.

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

if [ -f "$PROJECT_ROOT/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$PROJECT_ROOT/.env"
  set +a
fi

: "${STRIDE_API_KEY:?STRIDE_API_KEY not set in $PROJECT_ROOT/.env}"
: "${STRIDE_BASE_URL:=https://services.leadconnectorhq.com}"
: "${STRIDE_LOCATION_ID:?STRIDE_LOCATION_ID not set in $PROJECT_ROOT/.env}"
: "${STRIDE_API_VERSION:=2021-07-28}"

stride_get() {
  curl -sS \
    -H "Authorization: Bearer $STRIDE_API_KEY" \
    -H "Version: $STRIDE_API_VERSION" \
    -H "Accept: application/json" \
    "$STRIDE_BASE_URL$1"
}

stride_post() {
  curl -sS -X POST \
    -H "Authorization: Bearer $STRIDE_API_KEY" \
    -H "Version: $STRIDE_API_VERSION" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -d "$2" \
    "$STRIDE_BASE_URL$1"
}

urlencode() {
  jq -rn --arg q "$1" '$q | @uri'
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  ping|verify)
    stride_get "/locations/$STRIDE_LOCATION_ID" \
      | jq '.location | {name, phone, email, business: .business.name, address: .business.address, city: .business.city, state: .business.state}'
    ;;

  list-pipelines)
    stride_get "/opportunities/pipelines?locationId=$STRIDE_LOCATION_ID" \
      | jq '.pipelines | map({id, name, stages: (.stages | length), stageNames: [.stages[].name]})'
    ;;

  list-opportunities)
    limit="${1:-100}"
    stride_get "/opportunities/search?location_id=$STRIDE_LOCATION_ID&limit=$limit" \
      | jq '.opportunities | map({id, name, status, monetaryValue, pipelineId, pipelineStageId, contactName: .contact.name, contactId: .contact.id})'
    ;;

  get-contact)
    contact_id="${1:?usage: stride.sh get-contact <contactId>}"
    stride_get "/contacts/$contact_id" \
      | jq '.contact // .'
    ;;

  search-contacts)
    query="${1:?usage: stride.sh search-contacts <query> [limit=20]}"
    limit="${2:-20}"
    encoded=$(urlencode "$query")
    stride_get "/contacts/?locationId=$STRIDE_LOCATION_ID&query=$encoded&limit=$limit" \
      | jq '.contacts | map({id, firstName, lastName, email, phone, tags})'
    ;;

  count-contacts)
    # Cheap way to confirm the ~5,949 figure. Uses meta.total from the contacts list.
    stride_get "/contacts/?locationId=$STRIDE_LOCATION_ID&limit=1" \
      | jq '{total: .meta.total, locationId: .meta.locationId}'
    ;;

  log-note)
    # GLOBAL KILL SWITCH check — refuses if outbound is killed.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON. Run scripts/killswitch.sh status for details, or scripts/killswitch.sh off to clear (with Dwight authorization)."}' >&2
      exit 7
    fi
    contact_id="${1:?usage: stride.sh log-note <contactId> <body>}"
    body="${2:?usage: stride.sh log-note <contactId> <body>}"
    payload=$(jq -n --arg b "$body" '{body: $b}')
    stride_post "/contacts/$contact_id/notes" "$payload" | jq '.'
    ;;

  dnc-check)
    # The load-bearing safety check Comms calls before any outbound.
    # Returns {dnc: bool, tags: [...], reason}. Source of truth = Stride tags.
    contact_id="${1:?usage: stride.sh dnc-check <contactId>}"
    stride_get "/contacts/$contact_id" \
      | jq '
        .contact // . | {
          tags: (.tags // []),
          dnc: (
            (.tags // []) as $t |
            ($t | index("dnc")) != null
            or ($t | index("DNC")) != null
            or ($t | index("not-interested")) != null
            or ($t | index("stop-replied")) != null
            or ($t | index("opt-out")) != null
          ),
          reason: (
            (.tags // []) as $t |
            if ($t | index("dnc")) != null then "tag:dnc"
            elif ($t | index("DNC")) != null then "tag:DNC"
            elif ($t | index("not-interested")) != null then "tag:not-interested"
            elif ($t | index("stop-replied")) != null then "tag:stop-replied"
            elif ($t | index("opt-out")) != null then "tag:opt-out"
            else null end
          )
        }
      '
    ;;

  create-contact)
    # GLOBAL KILL SWITCH check.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON."}' >&2
      exit 7
    fi
    first="${1:?usage: stride.sh create-contact <firstName> <lastName> <emailOrPhone> [tag1] [tag2] ...}"
    last="${2:?usage: stride.sh create-contact <firstName> <lastName> <emailOrPhone> [tag1] [tag2] ...}"
    contact="${3:?usage: stride.sh create-contact <firstName> <lastName> <emailOrPhone> [tag1] [tag2] ...}"
    shift 3
    # Auto-tag every Dranos-OS-created contact for traceability.
    tags_array=$(jq -c -n --args '$ARGS.positional + ["created-by-dranos-os"]' -- "$@")
    # Detect whether the contact-handle is phone or email.
    if [[ "$contact" =~ ^\+ ]]; then
      payload=$(jq -n \
        --arg first "$first" --arg last "$last" --arg phone "$contact" \
        --argjson tags "$tags_array" \
        --arg loc "$STRIDE_LOCATION_ID" \
        '{firstName: $first, lastName: $last, phone: $phone, tags: $tags, locationId: $loc}')
    else
      payload=$(jq -n \
        --arg first "$first" --arg last "$last" --arg email "$contact" \
        --argjson tags "$tags_array" \
        --arg loc "$STRIDE_LOCATION_ID" \
        '{firstName: $first, lastName: $last, email: $email, tags: $tags, locationId: $loc}')
    fi
    stride_post "/contacts/" "$payload" \
      | jq '{contact_id: .contact.id, name: (.contact.firstName + " " + .contact.lastName), tags: .contact.tags, error: (.message // .error // null)}'
    ;;

  delete-contact)
    # GLOBAL KILL SWITCH check.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON."}' >&2
      exit 7
    fi
    contact_id="${1:?usage: stride.sh delete-contact <contactId>}"
    # Sanity guard: refuse to delete contacts without an explicit confirm flag if
    # they have ANY DNC tag — DNC contacts are evidence we need preserved.
    dnc_state=$(stride_get "/contacts/$contact_id" | jq -r '.contact.tags // [] | (any(. == "dnc" or . == "DNC" or . == "stop-replied" or . == "opt-out"))')
    if [ "$dnc_state" = "true" ] && [ "${2:-}" != "--confirm-dnc-deletion" ]; then
      echo '{"refused": true, "reason": "dnc-contact-protected", "detail": "Contact has a DNC tag. Pass --confirm-dnc-deletion as second arg if you really mean to delete it (and tell Dwight first)."}' >&2
      exit 7
    fi
    curl -sS -X DELETE \
      -H "Authorization: Bearer $STRIDE_API_KEY" \
      -H "Version: $STRIDE_API_VERSION" \
      -H "Accept: application/json" \
      "$STRIDE_BASE_URL/contacts/$contact_id" | jq '.'
    ;;

  add-tag)
    # GLOBAL KILL SWITCH check.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON."}' >&2
      exit 7
    fi
    contact_id="${1:?usage: stride.sh add-tag <contactId> <tag>}"
    tag="${2:?usage: stride.sh add-tag <contactId> <tag>}"
    payload=$(jq -n --arg t "$tag" '{tags: [$t]}')
    # GoHighLevel: POST /contacts/{id}/tags appends to existing tags.
    stride_post "/contacts/$contact_id/tags" "$payload" | jq '.'
    ;;

  remove-tag)
    # GLOBAL KILL SWITCH check.
    if ! "$PROJECT_ROOT/scripts/killswitch.sh" check 2>&1 >/dev/null; then
      echo '{"refused": true, "reason": "killswitch", "detail": "Global kill switch is ON."}' >&2
      exit 7
    fi
    contact_id="${1:?usage: stride.sh remove-tag <contactId> <tag>}"
    tag="${2:?usage: stride.sh remove-tag <contactId> <tag>}"
    payload=$(jq -n --arg t "$tag" '{tags: [$t]}')
    # GoHighLevel: DELETE /contacts/{id}/tags with tags-to-remove in body.
    curl -sS -X DELETE \
      -H "Authorization: Bearer $STRIDE_API_KEY" \
      -H "Version: $STRIDE_API_VERSION" \
      -H "Accept: application/json" \
      -H "Content-Type: application/json" \
      -d "$payload" \
      "$STRIDE_BASE_URL/contacts/$contact_id/tags" | jq '.'
    ;;

  help|--help|-h|*)
    cat <<'EOF'
stride.sh — Stride CRM wrapper. All output is JSON.

Read-only commands (safe, no rate-limit concerns at our usage):
  ping                                  Verify auth + return location summary.
  list-pipelines                        List all pipelines (buy boxes) with stage names.
  list-opportunities [limit=100]        List opportunities. Returns id, name, status, value, contact.
  get-contact <contactId>               Fetch one contact's full record.
  search-contacts <query> [limit=20]    Search contacts by name/email/phone.
  count-contacts                        Return total contact count for the location.

Write commands (gated — see invariants in ~/.claudeclaw/INVARIANTS.md):
  log-note <contactId> "<body>"         Append a note to a contact. Low-risk write.
  add-tag <contactId> <tag>             Append a tag (preserves existing). For builder classification.
  remove-tag <contactId> <tag>          Remove a single tag. Never remove DNC tags without auth.
  create-contact <first> <last> <emailOrPhone> [tag1] [tag2] ...
                                        Create a new contact. Auto-tags 'created-by-dranos-os'.
                                        Phone must start with + (E.164). Otherwise treated as email.
  delete-contact <contactId> [--confirm-dnc-deletion]
                                        Delete a contact. Refuses DNC contacts unless
                                        --confirm-dnc-deletion is passed (DNC = evidence).

INTENTIONALLY NOT IN THIS SKILL:
  send-sms                              Use the Railway dialer at
                                        https://dialer-server-production.up.railway.app
                                        instead. The dialer enforces Maya classifier,
                                        2-gate idempotency, and webhook hooks for free.
                                        Hitting Stride's /conversations/messages directly
                                        bypasses all of that and is a Lucia-drift risk.

Examples:
  stride.sh ping
  stride.sh search-contacts "Habinowski"
  stride.sh get-contact abc123
  stride.sh log-note abc123 "Comp run 2026-05-09: triple-comp value $42,500."
EOF
    ;;
esac
