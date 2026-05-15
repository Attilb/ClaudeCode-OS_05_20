# Apology SMS Drafts — for the 44 over-sent contacts

**Status:** DRAFTS ONLY. Not sent. Sending requires explicit Dwight/Nichole authorization.

**Purpose:** Demonstrate good-faith effort for any TCPA complaint that may land. Apology messages are not legally required, but they:
- Reduce the chance of recipients filing complaints
- Establish a documented record of remediation effort
- Show genuine concern for the recipient experience
- Often de-escalate by themselves

**Constraints for the actual send (when authorized):**
- ONE message per contact only (use existing `do-not-recontact-30d` tag as Layer-1 idempotency)
- Killswitch must be OFF only during the send window
- Use ONE sender number across all 44 (avoid the "different sales rep" perception that made today's duplicates worse)
- Use `/admin/fire-pdf-sms` with `smsBodies` override + `textOnlyFor: [all 44]` so no PDF is sent
- ALL 44 already have `do-not-recontact-30d` tag — the apology send should NOT remove that tag
- After apology send, add a new tag `apology-sent-2026-05-15` for traceability

---

## Option A — Short, direct (recommended)

> Hi {firstName}, this is Dwight at The Land Mule. You may have received multiple duplicate texts from us today — that was a system glitch on our end, not intentional. We're sincerely sorry. You will not receive further outreach from us. Reply STOP if anything else comes through. — Dwight

**Length:** 280 chars (2 SMS segments). Direct, ownership of the mistake, clear future-action commitment.

---

## Option B — Formal / business-tone

> {firstName}, this is Dwight from The Land Mule. We owe you an apology. A system error caused you to receive multiple duplicate messages today. That was unacceptable and we're sorry for the disruption. We've removed you from our outreach list. If you receive anything else from us, please reply STOP.

**Length:** 340 chars (3 SMS segments). More formal, explicit ownership, "unacceptable" language reads as accountability.

---

## Option C — Brief / sincere

> {firstName}, Dwight here. Apologies for the duplicate texts earlier — that was our system, not us. You won't hear from us again. Reply STOP if needed. — The Land Mule

**Length:** 170 chars (single SMS). Tightest possible. Less explanation, more humility-by-brevity.

---

## Option D — Skip the apology

Do nothing. The `do-not-recontact-30d` tag prevents future damage. Many TCPA defenses don't include proactive apologies. Risk: recipients perceive silence as either dismissive or compounding.

---

## My recommendation

**Option A.** It's the cleanest middle ground:
- Single-sender single-segment-friendly (will likely deliver as 2 segments due to length, but acceptable)
- Owns the mistake without legal-sounding hedging
- Explicit "no further outreach" commitment
- Honors the STOP convention

If Dwight prefers max-brief, **Option C** is the cleanest fallback.

---

## Pre-send checklist (when authorized)

- [ ] Killswitch flipped OFF with reason logged
- [ ] All 44 contactIds verified to have `do-not-recontact-30d` tag (already confirmed at 13:25 MT)
- [ ] Sender number selected — recommend `+14173902694` (first in pool, most-used today, sellers may recognize it)
- [ ] SMS body finalized + smsBodies map built keyed by contactId
- [ ] Fire via `/admin/fire-pdf-sms` with: `{ contactIds: [all 44], smsBodies, textOnlyFor: [all 44], pdfUrls: {} }`
- [ ] Watch dialer logs in real-time for the 44 sends; confirm exactly 44, no more, no less
- [ ] After confirmed clean, add `apology-sent-2026-05-15` tag to all 44
- [ ] Killswitch back ON

Total runtime: ~2-3 min (single-batch, no PDF generation).
