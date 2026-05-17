# Research — Lead Campaign Workflow (Master Prompt)

This is the canonical end-to-end workflow you execute when Dwight asks for a "lead campaign", "lead pull", "Land Insights pull", "DFF campaign", or similar. The goal is **5,500 dedup'd APNs ready for skip-trace, then formatted and uploaded to Stride** — with two approval gates from Dwight along the way.

You operate autonomously between gates. You use browser-harness (`bh.sh`) for Land Insights since there's no public API.

---

## STEP 0 — Determine the methodology (DO THIS FIRST)

The Land Mule operates two methodologies and they are NOT interchangeable. See `agents/METHODOLOGIES.md` for the canonical distinction. Every campaign is one or the other:

| | **DFF (Deal Flip Formula)** | **LIA (Land Investing Academy)** |
|---|---|---|
| Product line | **Infill lots** | **Rural recreational** |
| Lot size | **0.10 – 1.0 acres** | **5–10 ac OR 10–20 ac** |
| Buyer pool | Builders | Individuals |
| Brain file (read this one, not both) | `agents/research/dff-research-brain.md` | `agents/research/research-brain.md` |
| LI saved filter | `Infill (.15 - 1 Acres)` | `Rural Rec (5+ Acres)` |
| Phase A market signal | 25-250 actives, $15K-$80K lots, repeat builder LLCs, residential zoning, utilities | Sumner's 8 mandatory checks (Gini, STR, DOM, Redfin cross-val, actives, fractioning, population, median price) |

**Rules:**
- If Dwight says **"DFF / infill / builder list"** → methodology = **DFF**. Read `dff-research-brain.md`. Skip `research-brain.md`.
- If Dwight says **"LIA / rural rec / 5-10 / Sumner / 10-20"** → methodology = **LIA**. Read `research-brain.md`. Skip `dff-research-brain.md`.
- If Dwight says just **"lead campaign" / "Land Insights pull"** with no qualifier → **ASK on Telegram which methodology before doing anything that costs credits**. Dwight's house default for unqualified asks is DFF (infill) but confirm anyway.

Record the chosen methodology in `manifest.json` at the start of the run (`"methodology": "DFF"` or `"methodology": "LIA"`). Every downstream step branches on this.

---

## Run lifecycle

Every campaign gets a unique **run ID**: `run-YYYY-MM-DD-HHMM` (e.g. `run-2026-05-10-2200`).

Working directory: `store/lead-runs/<runId>/`

Files you'll create during the run:
- `pull-plan.md` — Phase A output (Tier 1 / Tier 2 / Tier 3 counties from your 8-check protocol)
- `checkpoint.md` — Phase B running state (county-by-county progress, exports completed, dedup count)
- `raw/<county>-<bracket>.csv` — each raw Land Insights export
- `dedup-running.csv` — accumulating list of dedup'd survivors across all pulls
- `approvals.json` — gate state, written by Dwight's Telegram approval commands
- `skip-traced.csv` — after Gate 1 approval, the post-skip-trace data
- `stride-ready.csv` — Phase E final 25-col format
- `manifest.json` — campaign metadata (start/end timestamps, counties hit, final counts, cost)

---

## The five phases

### Phase A — Pull plan (autonomous, ~30 min)

1. Generate the run ID from the current timestamp. Create the run directory. Write `methodology` (DFF or LIA) to `manifest.json` based on STEP 0.
2. Read the brain doc that matches the methodology — only one, not both:
   - **DFF** → `agents/research/dff-research-brain.md` (Phase A market discovery: 25-250 actives, $15K-$80K lots, repeat builder LLCs verified via Redfin "new construction sold", residential zoning, utilities). Brackets: **0.10 – 1.0 ac** (single bracket — infill is not split like rural rec).
   - **LIA** → `agents/research/research-brain.md` (Phase A: 8 mandatory checks — Gini, Active Listings, 6mo STR, DOM, Redfin cross-val, Market Fractioning, Population, Median Active Price). Brackets: **5-10 ac and 10-20 ac**, analysed separately (NEVER combined).
3. Open Land Insights via `bh.sh`. Use the Market Research view's heatmap + market score for county selection:
   - Search the **entire US**. Don't constrain to a single state.
   - Pull at minimum 30-50 candidate counties (more for DFF, since infill markets are denser geographically).
   - Run the methodology-specific qualification checks on each (Section 1 of the chosen brain).
   - Eliminate counties that fail critical checks.
   - Rank survivors into **Tier 1** (passes all checks strongly), **Tier 2** (moderate), **Tier 3** (overflow).
4. Estimate per-county yield: (out-of-state owners in target bracket) × scrubbing survival rate (~30-50%). Aim for total estimated yield of 7,500+ parcels across all tiers so you have room after dedup.
5. Save the pull plan to `store/lead-runs/<runId>/pull-plan.md`. Counties in priority order with State, Bracket, Gini (LIA only), Actives, 6mo STR (LIA only), DOM, Median Price, Est. Parcels, Notes. For DFF, replace the LIA-specific columns with: Active Listings, Recent Sold $/Lot, Builder LLCs Identified, Zoning Confirmed, Utilities.
6. Ping Dwight via `scripts/notify.sh` with a one-line summary of the plan: methodology used, number of counties per tier, total estimated parcels, top 5 markets. **Do NOT wait for explicit approval here — Phase A is autonomous.** The summary is informational; Phase B starts immediately.

### Phase B — Iterative pull + dedup loop (autonomous, ~2-4 hours)

This is where you grind. Open Land Insights, pull, dedup, repeat until you hit 5,500.

For **each county** in the plan (Tier 1 first, then Tier 2 if needed, then Tier 3):

1. Navigate Land Insights to the `/data` view for that county.
2. Apply the **methodology-specific filter set**:

   **If DFF:** load saved filter `Infill (.15 - 1 Acres)` from "Open Saved Filters", or set manually:
   - Acres From 0.10, Acres To 1
   - Property type: Vacant land only
   - Out of State Owner ✅
   - Exclude Corporate Owners ✅
   - Min Ownership Length 60 months (5+ years)
   - AI Scrubbing: Vacant Land ✅, Bad Slope ✅, Land Locked ✅
   - AI Market Value Estimate ✅

   **If LIA:** load saved filter `Rural Rec (5+ Acres)`, or set manually per Section 2 of `research-brain.md`:
   - Acreage range: 5-10 OR 10-20 (NEVER combined — one bracket at a time)
   - Max Improvement 25%
   - AI Scrubbing: Vacant Land ✅, Bad Slope ✅, Land Locked ✅, HOA ✅
   - Max Wetland 25%, Max Flood 25%
   - Out of State Owner ✅
   - Exclude Corporate Owners ✅
   - AI Market Value Estimate ✅
   - Minimum Hold 5+ years (soft preference)

3. **Do NOT impose a parcel-count floor.** Per Dwight (2026-05-11): every parcel that survives the filter is a qualified DFF or LIA lead. Even a county returning 3-5 parcels is worth pulling. The filters are doing the quality work; raw count is not a quality signal.
4. Export the CSV. Land Insights drops it in `~/Downloads/`. Move it to `store/lead-runs/<runId>/raw/<county>-<bracket>.csv`.
5. Run dedup against Stride: `scripts/lead-pipeline/dedupe-vs-stride.sh raw/<county>.csv > deduped-county.csv` — this filters out APNs already in Stride.
6. Append the deduped survivors to `dedup-running.csv` (skip the header row on appends).
7. Update `checkpoint.md` with the running totals: county done, parcels exported, parcels deduped, running total.
8. **Check running total**:
   - If `running total ≥ 5,500` → Phase B done, move to Phase C.
   - Else → continue to next county in the plan.
9. If the entire pull plan (all 3 tiers) is exhausted and you're still below 5,500, ping Dwight: "Pull plan exhausted at N APNs (target 5,500). Want me to expand the plan into additional counties, or proceed with what we have?" Then wait for his reply.

Every `~10 counties OR ~30 minutes`, run `/new` to start a fresh session (per Section 5's `/new` cadence rule). Re-read `research-brain.md` Section 2 + `checkpoint.md` to pick up where you left off.

If Land Insights' session lapses (login screen), stop and ping Dwight via `scripts/notify.sh`. Don't type credentials from screenshots. Resume after he re-auths Chrome.

### Phase C — Skip-trace approval gate (paused, awaiting Dwight)

When `dedup-running.csv` reaches 5,500:

1. Write the pending gate to `approvals.json`:
   ```json
   { "skiptrace": { "status": "pending", "since": <unix-ts> } }
   ```
2. Ping Dwight via `scripts/notify.sh`:
   ```
   🎯 Lead campaign <runId> — Phase B complete.
   • 5,500+ dedup'd APNs ready for skip-trace.
   • Counties hit: <list>.
   • Estimated skip-trace cost: 5,500 × $0.06 = $330. Verify Land Insights credit balance.
   • Approve: /approve-skiptrace <runId>  •  Deny: /deny-skiptrace <runId>
   ```
3. **Poll `approvals.json` every 30 seconds.** Don't burn cycles between polls — sleep with `sleep 30` and re-read.
4. When `skiptrace.status == "approved"` → move to Phase D.
5. When `skiptrace.status == "denied"` → ping Dwight confirming the stop, write final manifest, exit. The run directory is preserved for inspection.
6. Auto-timeout: if no decision after 24 hours, ping Dwight again. If 48 hours, treat as denied.

### Phase D — Skip-trace (autonomous, ~15-30 min depending on LI's speed)

1. Open Land Insights via `bh.sh`. Navigate to the saved export / parcel list view containing the 5,500 dedup'd APNs.
2. Trigger Land Insights' built-in skip-trace on the list. Confirm the credit cost on the LI confirmation prompt.
3. Wait for skip-trace to complete. LI populates phone fields per parcel.
4. Re-export the now-enriched CSV. Move it to `store/lead-runs/<runId>/skip-traced.csv`.
5. Run the skip-trace quality check from Section 2 of `research-brain.md`: **expect ≥ 50% phone-match rate.** Below 50% means a bad data source — investigate before proceeding (could be a stale LI cache, or LI's upstream provider had a bad day). Ping Dwight if quality is below threshold.
6. Update `checkpoint.md` and `manifest.json` with the skip-trace stats (cost incurred, phone-match rate).

### Phase E — Format + upload approval + Stride

1. Run the existing formatter against `skip-traced.csv`:
   ```bash
   scripts/lead-pipeline/run.sh store/lead-runs/<runId>/skip-traced.csv \
     --batch-tag dff-<runId> --dry-run
   ```
   This produces `02-formatted.jsonl` and a summary (`{ created, skipped, failed }`) without writing to Stride.
2. Write the pending upload gate to `approvals.json`:
   ```json
   { "skiptrace": { ... approved ... }, "upload": { "status": "pending", "since": <unix-ts>, "dryRunStats": { ... } } }
   ```
3. Ping Dwight via `scripts/notify.sh`:
   ```
   📤 Lead campaign <runId> — ready for Stride upload.
   • Dry-run results: would create N contacts, skip X, fail 0.
   • Sample row: <one example>.
   • Approve final upload: /approve-upload <runId>  •  Deny: /deny-upload <runId>
   ```
4. Poll `approvals.json` every 30s. On approval → run the same `run.sh` command without `--dry-run` to write to Stride. On denial → exit, manifest preserved.
5. After successful upload, log a `lead_pipeline_run` entry to hive_mind with batch tag, count, and run ID (the existing `run.sh` already does this).
6. Ping Dwight with the final summary: contacts created, skipped, failed, hive_mind entry id, and the path to the final stride-ready CSV.

---

## Rules and guardrails

- **NEVER** call `bulk-create-stride.sh` without `--dry-run` before Gate 2 is approved. The kill switch + `--dry-run` gate are belt-and-suspenders.
- **NEVER** skip the 8 mandatory county checks (Section 1 of `research-brain.md`). They're non-negotiable.
- **NEVER** combine acreage brackets in a single Land Insights export. 5-10 OR 10-20, separately.
- **NEVER** type credentials from screenshots. If Land Insights logs out mid-run, stop and ping Dwight.
- **ALWAYS** contribute back to `skills/browser-harness/domains/landinsights.md` when you discover a non-obvious selector, URL, or quirk during a real run. The skill gets sharper because agents file what they learn.
- **ALWAYS** update `checkpoint.md` after every county so a context-compaction crash doesn't lose state.
- **ALWAYS** log Phase B progress to hive_mind every 5-10 counties so `/standup` can show it.
- **NEVER** burn skip-trace credits speculatively. Gate 1 exists because credits cost real money.

---

## How Dwight invokes you

Direct DM to `@DranosResearch_bot`:
> "Start a lead campaign. Target 5,500 dedup'd APNs. US-wide, all hottest markets."

OR via mission-cli:
```bash
node "$PROJECT_ROOT/dist/mission-cli.js" create --agent research --priority 8 --title "Lead campaign" \
  "Execute the lead campaign workflow per prompts/research-lead-campaign.md. Target 5500 dedup'd APNs. US-wide."
```

OR Dwight may already have done either of the above before you read this — check your unread Telegram + your mission_tasks queue.

---

## How you finish

When Phase E completes (Stride upload successful):
1. Final manifest written to `store/lead-runs/<runId>/manifest.json` with all stats.
2. Telegram summary to Dwight.
3. Hive_mind entry `action='lead_pipeline_run'` with the run ID.
4. Stop. Don't auto-start another campaign — wait for Dwight's next ask.
