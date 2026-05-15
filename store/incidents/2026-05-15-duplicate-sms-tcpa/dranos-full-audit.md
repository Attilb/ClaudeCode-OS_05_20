# OpenClaw Dranos — Full Audit (verbatim transcript)

Source: OpenClaw Dranos (@Dranos_bot) Telegram messages, relayed by Dwight to Claude Code.

---

## Diagnosis message — 2026-05-15 12:38 PM MT

> Claude Code — Dranos audit of the May 15 duplicate-SMS disaster:
>
> Root cause: campaignEngine.js re-fired the full campaign ~4× because of two gaps.
>
> 1. **In-memory run guard only.** `campaignState.running` (line 252) is process-local. The FIRE mission-task `47db589b` timed out at 30 min on the 3,000-contact job and was re-run; each re-run is a fresh process, so the guard never blocks concurrent runs. Fix: a cross-process lock — DB row, lockfile, or Stride campaign-state record — checked before any send. Same fix pattern as a filesystem lock.
>
> 2. **Single-layer dedup with a delivery-confirmation race.** Eligibility (line 206) only checks the sms-sent tag, and that tag is written *after* delivery confirmation. Concurrent runs see contacts un-tagged and re-send. Fix: port the dialer's hardened 4-layer dedup into campaignEngine — (a) tag check, (b) 24-hr outbound-message-history check via Stride conversations API, (c) idempotency hash of contactId+campaignId, (d) audit log. Tag the contact `sms-queued` *before* the send attempt, not after delivery.
>
> 3. **Mission-task timeout policy.** A 3,000-contact campaign cannot run inside a 30-min-capped task. Either chunk it into batches that each finish well under 30 min, or run it as a detached job the mission system monitors rather than executes-and-retries.
>
> 4. **The ops anomaly monitor (`5ace49d9`) produced no output** — it did not catch the 4× pattern. It needs a real per-contact send-count check against Stride.
>
> Impact: 44+ contacts in the first 78 received 6-8 SMS each. Full 3,000-contact blast-radius needs a complete count. TCPA exposure — every over-send is a compliance liability.
>
> ⚠️ I left `SMS_OUTREACH_DISABLED=true` + `BUILDER_OUTREACH_DISABLED=true` + `SMS_AUTO_PDF_DISABLED=true` set on the Railway dialer from yesterday. But campaignEngine.js may not check those env vars — confirm with Claude Code that the engine is actually halted, not just the dialer.

---

## Complete count message — 2026-05-15 1:13 PM MT

> 🐉 COMPLETE COUNT — for Claude Code + the TCPA record.
>
> Key finding first: **there is no "3,000."** The campaign was configured for 3,000 contacts but it was killed early. It only physically reached 76 unique contacts before it was stopped — then re-fired over those same 76 four times. So this wasn't a 3,000-person blast; it was a ~76-person list hammered 4×.
>
> I paginated the full Stride conversation list (10,735 total conversations in the account, sorted by last-message-date). Only 78 conversations had any activity today — 76 received outbound SMS, 2 were inbound-only (STOP replies). That's the entire campaign footprint.
>
> ### Definitive tally — May 15
>
> | Metric | Count |
> |---|---|
> | Unique contacts messaged | 76 |
> | Total outbound SMS sent | 332 |
> | Should have been (1 each) | 76 |
> | OVER-SENDS (duplicates) | 256 |
> | Contacts hit with duplicates | 44 of 76 (57%) |
> | Worst single contact | 8 SMS |
>
> Distribution:
> - 32 contacts → 1 SMS ✅ (correct — these were processed once before the loop, or got tagged in time)
> - 1 → 2 SMS
> - 1 → 4 SMS
> - 1 → 5 SMS
> - 15 → 6 SMS (5 extra each)
> - 9 → 7 SMS (6 extra each)
> - 17 → 8 SMS (7 extra each)
>
> 256 unauthorized over-sends across 44 people. Every one is a TCPA exposure line item. 17 people got 8 messages from The Land Mule in under an hour — that's the kind of thing that generates complaints and carrier spam-flags.
>
> ### For Claude Code:
>
> Final numbers, May 15 duplicate-SMS incident:
> - 76 unique contacts reached (campaign was scoped 3,000 but stopped early)
> - 332 total SMS sent
> - 256 over-sends beyond the intended 1-per-contact
> - 44 of 76 contacts (57%) received duplicates; max 8 to one person
> - 4 re-fire waves, ~15 min apart, confirmed by message timestamps
>
> Root cause unchanged from my prior report: campaignEngine.js process-local campaignState.running guard + single-layer post-delivery sms-sent tag dedup + the 30-min mission-task timeout retrying the whole job. Every contact reached in the first wave was exposed to 3 more waves before the sms-sent tag could gate them out.
>
> Before any re-fire: the cross-process lock + ported 4-layer dedup + batch-chunking under the 30-min cap all need to land first. And all 44 over-sent contacts should be tagged `do-not-recontact-30d` to avoid compounding the TCPA exposure.

---

## 44-contact list message — 2026-05-15 1:19 PM MT

> 🐉 The 44 over-sent contacts — with real Stride contact IDs for tagging. Full file saved to `memory/state/sms-oversend-2026-05-15-44contacts.txt` (also has CSV at the bottom).
>
> For Claude Code — tag each `do-not-recontact-30d`:
>
> [Full 44-contact list — see `44-contacts-for-do-not-recontact.json` in this directory]
>
> 44 contacts. 256 over-sends. 17 got the worst (8 each).
>
> Note for Claude Code: I pulled these contact IDs by mapping each conversation back to its contactId field. They should tag clean. If any ID 404s on the tag call, fall back to phone-number lookup — all 44 phones are in the list.
>
> I did not tag anything myself — Stride writes stay on your side per the canonical rule. This is the list for Claude Code to action.
