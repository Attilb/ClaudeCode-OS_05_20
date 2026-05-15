# Incident Report — 2026-05-15 Duplicate-SMS TCPA Event

**Severity:** High (TCPA exposure)
**Status:** Contained — killswitch ON, 44 affected contacts tagged `do-not-recontact-30d`, layered fixes in flight
**Authoritative count source:** OpenClaw Dranos audit (msg 22430, 22433) cross-referenced with anomaly monitor state file

---

## Bottom line

- **76 unique contacts** received outbound SMS (not the 3,000 the campaign was scoped for — it was killed early and re-blasted a small list 4×)
- **332 total SMS sent** to those 76 contacts
- **256 over-sends** (sends beyond the intended 1-per-contact)
- **44 of 76 contacts (57%)** received duplicates
- **Worst case: 17 contacts received 8 SMS each in under an hour**
- The 3,000-contact CSV was clean and correctly deduped; the failure was in execution, not data
- Anomaly monitor (deployed earlier same day) detected the duplicate-send pattern within 16 minutes and autonomously tripped the killswitch — preventing the remaining ~2,924 contacts from being hit

---

## Damage distribution

| SMS received per contact | Count of contacts | Sends in bucket | Over-sends |
|---|---:|---:|---:|
| 1 (correct) | 32 | 32 | 0 |
| 2 | 1 | 2 | 1 |
| 4 | 1 | 4 | 3 |
| 5 | 1 | 5 | 4 |
| 6 | 15 | 90 | 75 |
| 7 | 9 | 63 | 54 |
| 8 | 17 | 136 | 119 |
| **TOTAL** | **76** | **332** | **256** |

44 contacts (rows where SMS received ≥ 2) form the TCPA-exposure cohort. Tagged `do-not-recontact-30d` at 2026-05-15 13:25 MT.

---

## Timeline (Mountain Time)

| Time | Event |
|---|---|
| 11:21 | Nichole dispatched comms task `122ffc9e` (failed at 11:56 — agent timeout) |
| 11:22 | Nichole dispatched comms task `f844c468` |
| 11:23 | Nichole dispatched comms task `c16a0204` + monitor task `1717a3ce` |
| 11:21–11:57 | 3 parallel comms agents ran pre-flight (~35 min) |
| 11:58:58 | First real send to Twilio |
| 11:58 – 12:14 | 332 sends fired across 76 unique contacts |
| 12:14:45 | Anomaly monitor TRIP-1 (duplicate detected) → killswitch auto-flipped ON |
| 13:25 | All 44 duplicated contacts tagged `do-not-recontact-30d` |

---

## Root cause analysis

Three causal mechanisms stacked. Any one fixed in isolation would have prevented the incident.

### 1. 30-min mission-task timeout vs 2.5-hr campaign run

The campaign engine paces at 3 seconds per contact. 3,000 contacts × 3s = 9,000s = 2.5 hours. The dranos-os agent harness times agent tasks out at 30 minutes. Task `47db589b` (the original 10am scheduled fire) timed out at 9:08 AM having barely started. Subsequent dispatches by Nichole at 11:21/22/23 each spawned a NEW agent process — each with its own in-memory state.

**Fix:** chunk-and-detach (Layer F.4) — start the campaign as a detached background process and return immediately. Status check via `GET /sms/campaign/status`.

### 2. In-memory `campaignState.running` guard only — process-local

`campaignEngine.js` line 252 checks `if (campaignState.running)` — but this is in-memory per Node process. Three concurrent comms tasks → three separate dialer HTTP requests → three separate process-local state checks. All three passed the guard simultaneously.

**Fix:** cross-process lockfile (Layer F.1) at `DATA_DIR/campaign-engine.lock` with PID + timestamp. Stale-lock auto-clear at 30 min.

### 3. Single-layer dedup, post-delivery tagging

`fetchEligibleContacts()` (line 199) only checked the `sms-sent` tag. That tag is added AFTER the send delivers and Stride confirms. In the race window between SEND and TAG-WRITE, parallel runs all see the contact as un-tagged and re-send. Multiplied by 4 parallel runs → up to 8 sends per contact.

**Fix:** tag `sms-queued` BEFORE the send call (Layer F.2) — eliminates the race window. Plus port OpenClaw's hardened 4-layer dedup architecture (Layers B+D+E added today).

---

## Cascading factors

- **Anomaly monitor delay:** monitor polled every 30s. Trip threshold was duplicate-detection across the 7-number sender pool. 16 minutes elapsed before TRIP-1 fired — during which 257 sends accumulated.
- **Auto-PDF on YES amplification:** Gate 1 (`SMS_AUTO_PDF_DISABLED=false`) was on. Of 332 sends, 38 were auto-PDF responses triggered by Maya classifying YES replies — adding ~15% more send count per duplicated contact who replied.
- **Sender-pool rotation made duplicates look intentional:** each parallel campaign had its own `pickSenderNumber()` counter state. Duplicate sends to the same contact came from DIFFERENT phone numbers — looks like "3 different sales reps" from a recipient's perspective.
- **The 3,000 list was not the problem:** research's CSV at `store/briefings/dff-uncontacted-3000-2026-05-14.csv` was correctly deduped. Every contact appeared exactly once. The execution path duplicated the work, not the data.

---

## What WORKED

- **Anomaly monitor caught it.** PID 49177's `dff-fire-monitor.sh` script (deployed earlier same morning) detected the duplicate-send pattern and autonomously tripped the killswitch. Without it, the loop would have continued for hours and hit all ~2,924 remaining contacts.
- **Killswitch held.** Once tripped, no further sends fired.
- **Stride contact IDs were stable.** OpenClaw Dranos's audit produced clean per-contact tallies; the 44 over-sent contacts all tagged successfully on first try with zero 404s.
- **OpenClaw Dranos's independent audit gave us authoritative counts.** Anomaly monitor's in-memory state file capped at 70 contacts (its sampling window); Dranos paginated all 10,735 Stride conversations and produced the definitive 76/332/256 figures.

---

## Layered fixes deployed / in flight

| Layer | What | Status |
|---|---|---|
| **P0** | Close `campaignState.running` race window — claim lock immediately after check | ✅ deployed (commit `36744dc`) |
| **P1** | Send-time dedup re-check before each contact's send | ✅ deployed (commit `36744dc`) |
| **A** | Mission-cli harness blocks parallel fire dispatches at the agent-harness boundary | ✅ patched (commit `e4ddd60`, awaiting merge + main restart) |
| **B** | HTTP idempotency key on `POST /sms/campaign/start` | ✅ patched (commit `e787f95`, awaiting deploy) |
| **C** | Singleton + send-time tag check (P0+P1) | ✅ live |
| **D** | 24-hour message-history check per-send | ✅ patched (commit `e787f95`, awaiting deploy) |
| **E** | Persistent append-only audit log `DATA_DIR/campaign-audit-log.jsonl` | ✅ patched (commit `e787f95`, awaiting deploy) |
| **F.1** | Cross-process lockfile | ⏳ code-builder running (task `f18a3fe8`) |
| **F.2** | `sms-queued` tag BEFORE send | ⏳ in F task |
| **F.3** | campaignEngine respects 4 kill env-vars + dranos-os killswitch | ⏳ in F task |
| **F.4** | Chunk-and-detach (no more 30-min timeout retries) | ⏳ in F task |

Once Layer F lands and all are deployed: a single layer failing won't recreate today's incident. Six independent defenses would have to fail simultaneously.

---

## Recovery actions taken

1. ✅ **2026-05-15 12:14 MT** — Anomaly monitor auto-tripped killswitch
2. ✅ **2026-05-15 12:35 MT** — Manually deleted misconfigured scheduled task `0194a40e` (cron `0 16 15 5 *` was 4pm MT not 10am MT)
3. ✅ **2026-05-15 13:25 MT** — Bulk-tagged all 44 duplicate-recipient contacts with `do-not-recontact-30d`
4. ✅ Killswitch returned to ON
5. ✅ Dranos's full audit + 44-contact list archived to this incident dir

---

## Pending recovery actions (operator decisions)

- **Apology SMS to the 44** — drafts in `apology-drafts.md`. Sending requires explicit Dwight/Nichole authorization + careful single-send-per-contact orchestration. Demonstrates good-faith effort for TCPA defense.
- **Carrier spam-flag monitoring** — Twilio may have flagged some of the 7-number pool as spam due to 8× messages from same brand. Check sender pool reputation before next campaign.
- **Refund / Goodwill?** — Not standard for unsolicited cold outreach, but may be appropriate if any of the 44 explicitly complain or threaten legal action. Document any such contact attempts.

---

## Files in this incident directory

- `INCIDENT.md` — this file
- `44-contacts-for-do-not-recontact.json` — Dranos's audit list (also at `/tmp/sms-audit/`)
- `apology-drafts.md` — proposed apology SMS variants (no-send until operator approval)
- `dranos-full-audit.md` — verbatim transcript of OpenClaw Dranos's audit messages
- `forensic-report.md` — Claude Code's parallel analysis (separate methodology from Dranos)
- `lessons-learned.md` — short, durable rules for future campaigns

---

## Related references

- Stride contact-list source: `store/briefings/dff-uncontacted-3000-2026-05-14.csv`
- Anomaly monitor script: `scripts/dff-fire-monitor.sh` (PID 49177 at time of incident)
- Killswitch script: `scripts/killswitch.sh`
- Campaign engine: `~/.openclaw/workspace/stride-vapi-dialer/src/triple-tap/services/campaignEngine.js`
- Original 3,000-contact CSV: clean, deduped, correctly compiled by research agent
