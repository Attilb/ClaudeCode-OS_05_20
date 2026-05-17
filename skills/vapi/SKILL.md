---
name: vapi
description: Read and operate The Land Mule's VAPI voice-agent fleet (24 assistants, 14 phone numbers). List/inspect assistants, phone numbers, and recent calls. Outbound dialing is gated behind explicit DNC confirmation per Lucia-drift invariants.
allowed-tools: Bash($(git rev-parse --show-toplevel)/skills/vapi/vapi.sh:*)
---

# VAPI Skill

## What this is

A wrapper around the VAPI API at `https://api.vapi.ai`. Reads `VAPI_API_KEY` and `VAPI_BASE_URL` from `.env`. All output is JSON.

VAPI is **API-only** — invariant #10 forbids browser-use (Google SSO blocks).

## Who uses it

- **Comms**: `dial` for outbound calls (after Stride DNC check passes).
- **Content**: `get-assistant` to read system prompts when iterating on copy.
- **Ops**: `count` for invariant #1 health checks (backup must match live count).
- **Main**: `list-assistants` / `list-phone-numbers` when Dwight asks "what voice agents do we have?"

## Commands

All commands at `$(git rev-parse --show-toplevel)/skills/vapi/vapi.sh`.

### Read-only

| Command | Returns |
|---|---|
| `vapi.sh ping` | `{assistantCount, sampleAssistant}` |
| `vapi.sh list-assistants [limit]` | Array of `{id, name, model, firstMessage}` |
| `vapi.sh list-phone-numbers` | Array of `{id, number, name, provider}` |
| `vapi.sh get-assistant <id>` | Full assistant config (model, voice, firstMessage, server URL) |
| `vapi.sh get-phone-number <id>` | Full phone-number config |
| `vapi.sh list-calls [limit]` | Recent calls with status, durations, assistant + phone IDs |
| `vapi.sh get-call <id>` | Call details + first 1000 chars of transcript |
| `vapi.sh count` | `{assistants, phoneNumbers}` — for invariant #1 backup parity |

### Write (heavily gated)

| Command | Notes |
|---|---|
| `vapi.sh dial --confirm-i-checked-dnc <assistantId> <phoneNumberId> <customer#> [customerName] [contactId]` | **REFUSES without `--confirm-i-checked-dnc` first arg.** Caller must run `stride.sh dnc-check` on the customer's contact ID before this. |

## The DNC guard

`vapi.sh dial` will hard-refuse without `--confirm-i-checked-dnc`. This guard exists because outbound dials without DNC checks are a Lucia-drift class incident (ref invariants #5, #6, #7). Bypassing requires a signed Dwight Telegram message quoted in the commit that removes the check.

The right pattern is always:

```bash
PR=$(git rev-parse --show-toplevel)
DNC=$("$PR/skills/stride/stride.sh" dnc-check "$CONTACT_ID")
if [ "$(echo "$DNC" | jq -r '.dnc')" = "true" ]; then
  REASON=$(echo "$DNC" | jq -r '.reason')
  echo "REFUSED — DNC: $REASON"
  exit 1
fi
"$PR/skills/vapi/vapi.sh" dial --confirm-i-checked-dnc \
  "$ASSISTANT_ID" "$PHONE_NUMBER_ID" "$CUSTOMER_NUMBER" "$CUSTOMER_NAME" "$CONTACT_ID"
```

## The agent roster (live as of build)

24 assistants total, organized into 6 categories. See `handoff/openclaw_handoff.md` for the full roster with IDs. Headline:

- **Inbound (5, gold)** — Anna, Chris, Connor, Riley, Tiffany
- **Outbound After-SMS (5, gold)** — same personas
- **Outbound Cold-Call (5, gold)** — same personas
- **Outbound Offer-Letter (5, status TBD)** — same personas
- **Outbound Builder (3, gold)** — Anna Builder, Chris Builder, Riley Builder
- **SMS Follow-Up Campaign (1, status TBD)** — Anna

14 phone numbers — each persona has 1-2 numbers. Builder personas have dedicated lines. Dranos Direct Line is `+13213927803` / id `cc205251-b7e3-4c57-87d0-356a98ed07d4`.

## Error handling

- **401** → token revoked. Verify `VAPI_API_KEY` matches the one in `.env`.
- **404** → assistant/phone/call ID doesn't exist. Don't retry; report.
- **429** → rate limited (rare on read endpoints; common on dial bursts). Back off 30s with jitter.
- **5xx** → upstream issue. Retry once after 5s, otherwise queue.

## Invariants this skill respects

- **Inv #1 backup count** — `count` returns the source of truth for the daily backup parity check.
- **Inv #10 API-only** — no browser-use code path exists in this skill.
- **Inv #11 gold-standard lock** — no PATCH /assistant/{id} support. Modifying assistants requires the upstream VAPI dashboard plus a Dwight-quoted commit.
- **Inv #5/6/7** — `dial` enforces the DNC + Comp-Every-Yes + outbound-auth chain via the `--confirm-i-checked-dnc` guard.

See `~/.claudeclaw/INVARIANTS.md` for the full list.
