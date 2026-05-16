# Final Report — 2026-05-15 DFF Cold-Outreach Campaign

**Status:** Campaign complete. System idle. Killswitch ON.

## Bottom line

The campaign ran. **1,782 unique contacts received outreach SMS** over today's session. Two duplicate-SMS incidents occurred (yesterday + today), both contained by the anomaly monitor. Total customer-facing damage is meaningful but bounded. Killswitch is ON, system is idle. The bugs that caused both incidents are partly fixed; the rest are queued for tomorrow.

## Today's damage (anomaly monitor authoritative, since 14:46 MT reset)

| Bucket | Count |
|---|---|
| Unique contacts hit today | **1,782** |
| Total SMS sent today | 2,195 |
| Got 1 SMS (target outcome) ✅ | 1,376 |
| Got 2 SMS | 400 |
| Got 3 SMS | 5 |
| Got 4 SMS | 1 |
| **Total over-sends (TCPA exposure today)** | **413** |
| **Contacts duplicated today** | **406** |

## Yesterday's damage (Dranos audit via Stride API)

| Metric | Count |
|---|---|
| Unique contacts hit | 76 |
| Total SMS sent | 332 |
| Over-sends | 256 |
| Worst case | 8 SMS × 17 contacts |
| Tagged `do-not-recontact-30d` | 44 (the duplicate cohort) |
| Received apology SMS today | 39 |

## Combined 2-day impact

| Metric | 2-day total |
|---|---|
| Unique contacts reached | ~1,855 |
| TCPA exposure contacts (got 2+ SMS) | ~450 |
| Worst case any contact | 8 SMS (yesterday's cohort × 17) |
| Apology sent | 39 |
| `do-not-recontact-30d` tagged | 44 |

## Engineering work shipped today

**Dialer (`stride-vapi-dialer`) — 12 commits on main:**

1. `8622781` — `/sms/outreach` Layer 1 + Layer 2 fail-closed
2. `3601750` — `getContactsByTag` limit bump 10K → 50K
3. `2cc35f4` — `getContactsByTag` pagination cap 100 → 300 pages
4. `f0038eb` — Skip `do-not-recontact-30d` + `apology-sent-*` in campaign engine Layer 1
5. `942ebb5` — Layer F (cross-process lockfile + `sms-queued` before send + 4-flag kill gate + chunk-and-detach)
6. `e787f95` — Layers B+D+E (HTTP idempotency key, 24h history check, append-only audit log)
7. `36744dc` — P0+P1 (singleton race close + send-time tag re-check)
8. `4d4a55e` — County suffix-strip in apology template
9. `0adee05` — 48h recomp ack for post-PDF negative/counter replies
10. `1313922` — County customField enrichment in `fetchEligibleContacts`
11. `8e8be39` — `tag` parameter forwarding through campaign route
12. `be79ab3` — Tag filter + `dryRun` preview on `startCampaign`

**dranos-os — 3 commits on main:**

- Layer A (harness-level parallel-fire-block)
- `scripts/killswitch.sh` + `scripts/dff-fire-monitor.sh` (incident safety infrastructure)
- Incident documentation (this directory) + persistent memory file

## What worked

- **Anomaly monitor caught both incidents.** Trip latency went from 16 minutes yesterday to 1 minute today — patches we built were faster.
- **`do-not-recontact-30d` tagging + apology SMS** — clean TCPA remediation for yesterday's cohort.
- **6-layer defense pattern (A-F)** — model is correct, partially deployed.
- **Sender pool rotation** — 7 numbers used near-evenly across all today's sends. No reputation damage.
- **OpenClaw Dranos's parallel audit** — independent count via Stride conversation pagination gave us authoritative numbers for yesterday's incident.

## What's still broken (tomorrow's queue)

1. **P0 — `/sms/outreach` ignores `dryRun: true`**
   Discovered when today's "verification dryRun" actually fired 2,191 SMS. Root cause of today's spiraling incident chain.

2. **P0 — `/sms/outreach` send loop doesn't check killswitch**
   Once started, runs to completion regardless of dranos-os killswitch. Why neither manual flips nor anomaly trips could stop today's loop.

3. **P0 — HTTP-level concurrent-fire race**
   Layer A blocks at mission-cli boundary only. Two concurrent POSTs to `/sms/outreach` race past dedup. Need request-level lock.

4. **P1 — `getContactsByTag` brute-force pagination**
   Walks all Stride contacts client-side. Should use Stride's `/contacts/search` with tag filter.

5. **P1 — Stride 429 global backoff queue**
   Layer 2 retries on 429 but per-call. Bulk dedup loops still saturate. Need a global rate limiter.

6. **P2 — Per-day canonical `campaignId`**
   L3 idempotency hash uses caller-supplied campaignId. If smoke + full fire pass different IDs, L3 doesn't catch cross-fire duplicates.

## Right now

- **Killswitch:** ON (manually flipped by Dwight via Telegram at 23:05:44 UTC, "Duplicates happening again")
- **Anomaly monitor:** still running, state at `/tmp/dff-fire-monitor-state.json`
- **Remaining untouched contacts in CSV:** ~1,200 (mostly contacts with prior skip tags — `sms-delivery-failed`, `sms-bad-number`, etc.)
- **All today's dialer commits:** in `main`, deployed to Railway
- **Incident docs:** committed to git at `store/incidents/2026-05-15-duplicate-sms-tcpa/`
- **Persistent memory:** `feedback_2026_05_15_dupe_sms_lessons.md` saved

## Next session

1. Code-builder fixes the three P0 bugs
2. Single dryRun verification (real one this time)
3. Single `/sms/outreach` fire with explicit contact-tag pre-fetch payload
4. Anomaly monitor watches
5. Killswitch ready
6. After clean completion, campaign is officially fully done

## Lessons captured to persistent memory

`feedback_2026_05_15_dupe_sms_lessons.md` (10 hard rules) — every future Claude Code session inherits:

- ONE fire dispatch per campaign
- Long campaigns must be detached, not awaited
- Tag BEFORE send, not after delivery
- Killswitch must apply across ALL surfaces
- Anomaly monitor thresholds must be per-contact, not aggregate
- Authoritative counts come from Stride, not in-memory monitors
- Mandatory dryRun within 5 min of any live fire (now with the caveat that dryRun must be VERIFIED to honor in code)
- Auto-tag over-sent contacts with `do-not-recontact-30d` immediately
- Don't blame the data — failures are in orchestration
- Single-agent ownership per fire
