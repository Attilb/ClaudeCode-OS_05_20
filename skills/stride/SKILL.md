---
name: stride
description: Read and write to The Land Mule's Stride CRM (GoHighLevel API v2 under the hood). Use for listing pipelines/buy-boxes, fetching and searching contacts, checking DNC status, and logging notes. SMS sending is INTENTIONALLY excluded — route through the Railway dialer instead so Maya/idempotency/DNC checks fire automatically.
allowed-tools: Bash($(git rev-parse --show-toplevel)/skills/stride/stride.sh:*)
---

# Stride CRM Skill

## What this is

A thin wrapper around the Stride CRM API (GoHighLevel under the hood at `services.leadconnectorhq.com`). Reads `STRIDE_API_KEY`, `STRIDE_LOCATION_ID`, `STRIDE_API_VERSION`, `STRIDE_BASE_URL` from `.env` automatically. All output is JSON.

## Who uses it

- **Comms**: `dnc-check` before every outbound, `log-note` to record dispatches
- **Buyer-Builder-Comping**: `search-contacts`, `get-contact`, `list-pipelines` to confirm buy-box context, `log-note` to record comp results
- **Research**: `list-opportunities` for the Monday-AM pipeline sweep
- **Ops**: `count-contacts` and `ping` for health checks
- **Main**: any of the above ad-hoc when Dwight asks

## Commands

All commands live at `$PROJECT_ROOT/skills/stride/stride.sh`. Use `$(git rev-parse --show-toplevel)/skills/stride/stride.sh` from any agent.

### Read-only (safe, free to call)

| Command | Returns |
|---|---|
| `stride.sh ping` | Location summary — name, phone, email, address. Use as a health check. |
| `stride.sh list-pipelines` | All pipelines (buy boxes) with id, name, stage count, stage names. |
| `stride.sh list-opportunities [limit=100]` | Open opportunities with id, name, status, monetaryValue, pipelineId, contactId. |
| `stride.sh get-contact <contactId>` | Full contact record. |
| `stride.sh search-contacts <query> [limit=20]` | Contacts matching query (name, email, phone). Returns id, name, email, phone, tags. |
| `stride.sh count-contacts` | Total contact count for the location. |
| **`stride.sh dnc-check <contactId>`** | **`{dnc: bool, tags: [...], reason: "..."}`. Call before EVERY outbound.** |

### Write (gated — see invariants)

| Command | Notes |
|---|---|
| `stride.sh log-note <contactId> "<body>"` | Append a note to a contact. Low-risk write. |
| `stride.sh add-tag <contactId> <tag>` | Append a tag to the contact (preserves existing tags). Use for builder classification (`builder`, `<county>`, `<buy-box-name>`), pipeline status, or operational flags. |
| `stride.sh remove-tag <contactId> <tag>` | Remove a single tag from the contact. Use carefully — never remove `dnc`, `not-interested`, `stop-replied`, or `opt-out` without explicit Dwight Telegram authorization. |
| `stride.sh create-contact <first> <last> <emailOrPhone> [tag1] [tag2] ...` | Create a new contact. Auto-tags `created-by-dranos-os` for traceability. Phone arg must start with `+` (E.164); otherwise treated as email. Useful for Buyer-Builder-Comping when a builder is identified that doesn't already exist in Stride. |
| `stride.sh delete-contact <contactId> [--confirm-dnc-deletion]` | Delete a contact. **Refuses DNC-tagged contacts** unless `--confirm-dnc-deletion` is passed as second arg (DNC contacts are evidence — preserve unless really sure). |

All write commands check the global kill switch (`scripts/killswitch.sh check`) before executing and refuse with exit 7 if killed.

### NOT in this skill (intentionally)

- **Sending SMS** — use the Railway dialer at `https://dialer-server-production.up.railway.app/webhook/stride`. The dialer enforces Maya, 2-gate idempotency, and webhook routing for free. Hitting Stride's `/conversations/messages` directly bypasses all of that and is a Lucia-drift risk.
- **Creating contacts** — `stride.sh create-contact` doesn't exist yet. Buyer-Builder-Comping queues identified builders to `$PROJECT_ROOT/store/pending-stride-builders.jsonl` for batch import. Adding a `create-contact` subcommand is on the Phase 3 list and needs careful idempotency design (no duplicate by email/phone) before it ships.
- **Bulk operations** — Stride's bulk endpoints exist but require careful 429 handling. Build a separate skill if/when needed.

## DNC: source of truth

**The DNC list is the contact's tags in Stride, not `~/.claudeclaw/DNC.md`.** The DNC.md file is a *reference list of names* Dwight has called out; the actual programmatic check uses `dnc-check`.

DNC tags currently recognized: `dnc`, `DNC`, `not-interested`, `stop-replied`, `opt-out`. If `dnc-check` returns `dnc: true`, the agent **refuses the outbound, logs `refused_dnc` to hive_mind with the contact ID + matched tag in the summary, and tells Dwight which contact and which task triggered**. No override.

## Pipelines (live at time of writing — always verify)

The Land Mule has at least these named pipelines (run `list-pipelines` for the live list):

1. **01. Leads** — Hot lead, Warm lead, Cool lead - Nurturing, Trash, Won
2. **02. Acquisitions** — Comps/Pricing, Offer Presented, Counter-Offer Received, Additional Info Requested, Contract Signed, Couldn't Agree On Number - Drip, Trashed
3. **03. Due Diligence** — Final Due Diligence, Renegotiation, Closing Scheduled, Deal Cancelled
4. **04. Value Add Opportunities** — New Value Add, Opportunity (Underwriting), Gathering Cost Estimates, Improvements in Progress

When agents reference a pipeline or stage, use these exact names.

## Examples

```bash
# Health check
$PROJECT_ROOT/skills/stride/stride.sh ping

# Before sending an outbound to a contact
RESULT=$($PROJECT_ROOT/skills/stride/stride.sh dnc-check abc123)
DNC=$(echo "$RESULT" | jq -r '.dnc')
if [ "$DNC" = "true" ]; then
  REASON=$(echo "$RESULT" | jq -r '.reason')
  echo "REFUSED — DNC: $REASON"
  exit 1
fi

# Search and log
$PROJECT_ROOT/skills/stride/stride.sh search-contacts "Habinowski"
$PROJECT_ROOT/skills/stride/stride.sh log-note abc123 "Comp run 2026-05-09: triple-comp value $42,500. Source: Land Insights LIA v1.1."
```

## Error handling

- **401** → token revoked or wrong header. Verify `STRIDE_API_KEY` matches `pit-...` in `.env`. Confirm with `ping`.
- **404** → contact/pipeline doesn't exist. Don't retry; report to caller.
- **429** → rate limited. Back off 30s with jitter, then retry. Stride publishes 100 req/10s burst, 200,000/day per location.
- **5xx** → Stride upstream issue. Retry once after 5s; if still failing, queue the task and report.

## Invariants this skill respects

- **Inv #6 Comp-Every-Yes** — Buyer-Builder-Comping must run a Land Insights comp via Browser-Harness before logging note that says "comp ran". This skill only logs whatever string you pass.
- **Inv #5 DNC** — `dnc-check` IS the canonical check. DNC.md is a name reference, not the lookup mechanism.
- **Inv #9 credentials** — token is in `.env`, never echoed to logs or chat.

See `~/.claudeclaw/INVARIANTS.md` for the full list.
