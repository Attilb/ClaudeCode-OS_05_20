# Lessons Learned — 2026-05-15 Duplicate-SMS Incident

Short, durable rules for future bulk-outreach campaigns. These should be hard rules, not principles.

---

## 1. ONE fire dispatch per campaign. Period.

A single dispatch to comms with explicit anti-duplicate-dispatch guard. If the first dispatch times out or fails, **investigate before re-dispatching**. Don't fire-and-retry a 3,000-contact job.

The 11:21/22/23 sequence today was the actual trigger. The dialer had bugs, but those bugs only mattered because three concurrent fires hit them.

**Enforced by:** Layer A (harness parallel-fire-block).

---

## 2. Long-running campaigns must be detached, not awaited.

If a campaign takes longer than the agent timeout (30 min for dranos-os), it CANNOT run synchronously in an agent task. Either:
- Chunk into batches that each fit under the timeout
- Run as a detached background job with polled status

**Enforced by:** Layer F.4 (chunk-and-detach).

---

## 3. Dedup must happen BEFORE the send, not after.

Tag `sms-queued` immediately before the Twilio call. Replace with `sms-sent` on success or `sms-failed` on error. The race window between send-completion and tag-write is enough to cause damage when even ONE concurrent run exists.

**Enforced by:** Layer F.2.

---

## 4. The killswitch must apply across ALL surfaces, not just one.

dranos-os killswitch.sh + Railway env vars + dialer code-level checks. ANY of them being set should stop campaign execution. Today's incident was partly because campaignEngine.js didn't check any of them.

**Enforced by:** Layer F.3 (4-flag respect).

---

## 5. Anomaly monitor thresholds should be per-contact, not aggregate.

Today's monitor tripped on "any duplicate detected" but took 16 minutes due to 30-second poll cadence and statistical aggregation. The right rule:

> "If ANY single contactId has count ≥ 2 in ANY single poll window, TRIP IMMEDIATELY."

That would have caught the first duplicate within ~30 seconds.

**Status:** captured here, not yet implemented in dff-fire-monitor.sh. Next iteration.

---

## 6. Always pull the authoritative count from Stride, not from in-memory state.

When investigating an incident, the in-memory anomaly-monitor counters are samples, not truth. Stride's conversation history is the legal record. OpenClaw Dranos's audit methodology — paginating all conversations — produced the definitive count.

**Status:** future incident playbook should include this step.

---

## 7. After ANY outbound-related production change, run a dryRun.

Today we ran a dryRun before the 10am-MT-planned fire, and it returned exactly 10 contacts with correct county personalization. That worked. The catastrophe came from skipping the dryRun before the 11:21/22/23 re-fires (Nichole dispatched without one).

**Future rule:** every fire must have a fresh dryRun preview within 5 minutes of the live fire. No exceptions.

---

## 8. ALL 44 over-sent contacts → `do-not-recontact-30d` immediately.

Standard remediation. Don't leave duplicates exposed to re-contact for a single subsequent campaign cycle. The tag is the simplest, cheapest, fastest defense.

**Done at 2026-05-15 13:25 MT.** Tag expires by convention at 2026-06-14.

---

## 9. The 3,000 (or whatever N) list itself was probably clean.

Don't blame the data when the failure is in execution. Today's list was correctly deduped by research, all custom fields populated, phones validated. Run-time orchestration was the failure surface.

---

## 10. Multi-agent coordination is hard. Default to single-agent ownership per fire.

Today's incident involved comms, ops, BBC, content, code-builder, main, and OpenClaw Dranos all touching different parts of the flow. The lane-ownership rule from CLAUDE.md (one owner per data type, others READ) is the right default. Today's dispatches violated it — Nichole effectively bypassed the lane rule by directly dispatching to comms 3x.

Better pattern: Nichole asks main → main coordinates the full pipeline → main owns the single dispatch.

**Captured to memory as a feedback rule.**
