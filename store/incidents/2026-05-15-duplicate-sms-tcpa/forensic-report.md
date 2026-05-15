# Claude Code Forensic Report — 2026-05-15

Parallel analysis to OpenClaw Dranos's audit. Same incident, separate methodology — Dranos paginated Stride's conversation API directly; this report combined Railway dialer logs with the anomaly monitor state file and the dranos-os mission task history.

---

## Investigation methodology

1. **Killswitch state** — confirmed `enabled: true`, with `since` timestamp matching anomaly monitor TRIP-1
2. **Railway dialer logs** — `railway logs --deployment` (caveat: only recent window retained, older entries aged out)
3. **Anomaly monitor state file** — `/tmp/dff-fire-monitor-state.json`, per-contactId send counts as observed by the 30s-poll monitor
4. **dranos-os mission task history** — `mission-cli list`, tracking who dispatched what when
5. **Cross-correlation** — matching Stride contactIds across all three sources

---

## Mission-cli timeline (the actual trigger)

Per `mission-cli list`, the cascade of fire dispatches:

| Task ID | Title | Created | Status |
|---|---|---|---|
| `47db589b` | FIRE: 3000 DFF outreach campaign at 10:01 AM MT | 8:38 AM | **failed (timed out 9:08 AM after 30 min)** |
| `122ffc9e` | Re-fire the 3,000 DFF SMS campaign NOW. Nichole has authoriz... | 11:21 AM | failed |
| `f844c468` | RE-FIRE: 3000 DFF outreach campaign | 11:22 AM | completed |
| `c16a0204` | FIRE NOW: 3000 DFF SMS cold outreach | 11:23 AM | completed |
| `1717a3ce` | Monitor DFF campaign | 11:23 AM | completed |

Two key observations:

1. **The original 10am-fire task `47db589b` timed out at 30 min.** That's the smoking gun for the multi-fire cascade — comms's task got killed mid-flight, leaving the dialer in an indeterminate state.
2. **Three subsequent fire dispatches in 2 minutes** (11:21, 11:22, 11:23). Each spawned a fresh comms agent process, each independently calling `POST /sms/campaign/start`, each passing the in-memory `campaignState.running` guard before the previous one's flag landed.

---

## Code-level race conditions confirmed

### Race window A: singleton check vs claim

`campaignEngine.js`:
- Line 252: `if (campaignState.running) return { error: ... }`
- Line 311: `campaignState.running = true`
- 59 lines and several `await` operations between them (including the slow `fetchEligibleContacts` Stride call)

Three concurrent HTTP requests all entered the function within milliseconds. All three saw `campaignState.running === false`. All three proceeded into the await chain. Eventually all three set `running = true`. Race confirmed.

**Fixed by P0 (commit `36744dc`):** lock claim moved immediately after check.

### Race window B: send vs tag-write

`campaignEngine.js` send loop:
- Pre-fetched eligible contacts (line ~199) once at campaign start
- Iterated synchronously, sending one at a time
- Tag `sms-sent` added AFTER each successful send

Within a single campaign run, the send loop never re-checks tag state per-iteration. Across parallel runs, all three loops hold their own pre-fetched lists and don't see each other's tag writes.

**Partially fixed by P1 (commit `36744dc`):** send-time tag re-check.
**Fully fixed by Layer F.2 (in flight):** `sms-queued` tag BEFORE send, not after.

### Race window C: appendTags returns `tagsAdded: []`

Observed in logs: for some contacts, `strideWrapper.appendTags` returned `tagsAdded: []` — meaning Stride accepted the call but didn't actually add the tag (either it was already present OR the request had a transient issue). When this happens, the next send to the same contact doesn't see `sms-sent` and proceeds.

This is a separate failure mode beyond the singleton race. The 4-layer dedup port (Layers D + F.2) addresses it by widening the dedup signal beyond just the single tag.

---

## Per-contact send pattern (sample contact — first row of the CSV, identity in gitignored JSON)

From dialer logs (most-recent window only — earlier sends aged out):

| Time | From | To | Tag op |
|---|---|---|---|
| 18:10:39 UTC | +13214501950 | recipient phone | (send #N) |
| 18:10:42 UTC | — | — | appendTags `sms-sent` → `tagsAdded: []` |
| 18:10:53 UTC | +12294083250 | recipient phone | (send #N+1, only 14s later) |
| 18:10:53 UTC | — | — | appendTags `offer-sent-sms` → `tagsAdded: []` |

The two sends within 14 seconds came from DIFFERENT sender pool numbers (`+13214501950` then `+12294083250`) — indicating they came from different concurrent campaign runs (each with its own `_senderPoolIndex` counter advancing independently).

---

## Why the anomaly monitor took 16 minutes to trip

The monitor polled `railway logs --deployment` every 30 seconds, accumulated per-contactId send counts, and tripped on TRIP-1 (any contactId with >1 send in 24h).

The trip threshold itself was correct — but the 30-second poll interval meant ~10 polls elapsed before the duplicate pattern was statistically obvious across multiple contacts. A tighter threshold (e.g., "any single contact with ≥2 sends in any single poll window") would have tripped within 30-60 seconds.

Recommendation captured in `lessons-learned.md`.

---

## Quantitative reconciliation: Claude Code vs Dranos

| Metric | Claude Code (monitor state) | Dranos (Stride paginated) | Authoritative |
|---|---|---|---|
| Unique contacts hit | 70 | 76 | Dranos (Stride is truth) |
| Total sends | 257 | 332 | Dranos |
| Over-sends | 187 | 256 | Dranos |
| Contacts with duplicates | 44 | 44 | Match |
| Worst case | 8 SMS | 8 SMS | Match |

Claude Code's monitor undercounted unique contacts by 6 and total sends by 75 — because the anomaly monitor stopped polling immediately when it tripped the killswitch at 12:14 MT, while the actual final sends fired between 12:14 and 12:15 (last entries Dranos found). Dranos's count is the TCPA record of truth.

---

## What we'd do differently if running it again

1. **Never dispatch more than ONE fire task per agent.** Today's 3-in-2-min was the root cause. Layer A enforces this at the harness boundary.
2. **Never run a 2.5-hr loop inside a 30-min agent timeout.** Layer F.4 (chunk-and-detach) eliminates the timeout class entirely.
3. **Tag BEFORE send.** Layer F.2.
4. **Always have a cross-process lock.** Layer F.1.
5. **Monitor at the per-contact level, not aggregate.** The current monitor needs a tighter threshold + faster poll cadence on next iteration.

All five are either deployed or in flight as of incident close (2026-05-15 ~13:30 MT).
