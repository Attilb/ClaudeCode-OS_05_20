# The Land Mule — Two Methodologies (DFF vs LIA)

**This is the single source of truth for the two methodologies The Land Mule operates under.** Every campaign, every comp, every list pull uses ONE of these two. They are NOT interchangeable. Read this before planning or executing any research or comping work.

Both methodologies use **Land Insights** as the data source. The difference is the product line, the filter set, the buyer pool, and the math.

---

## At a glance

| | **DFF — Deal Flip Formula** | **LIA — Land Investing Academy** |
|---|---|---|
| **Mentor / origin** | Alex Mineo / Deal Flip Formula | Sumner Healey / Land Investing Academy |
| **Product line** | Infill lots | Rural recreational |
| **Lot size** | **0.10 – 1.0 acres** (LI saved filter `Infill (.15 - 1 Acres)`) | **5–10 ac and 10–20 ac** brackets |
| **Buyer pool** | Builders (LLCs buying repeatedly) | Individuals (hunting, glamping, weekenders, homesite) |
| **County selection signal** | 25–250 active listings, $15K–$80K lots, repeat builder LLCs, residential zoning, utilities | Sumner's 8 mandatory checks (Gini, STR, DOM, Redfin cross-val, active listings, market fractioning, population, median price) |
| **Brain doc (canonical)** | `agents/research/dff-research-brain.md` (v1.0) | `agents/research/research-brain.md` (v3.1) |
| **Brain doc (PDF on Desktop)** | `~/Desktop/dff-research-brain copy 2.pdf` | `~/Desktop/research-brain (5) copy 2.pdf` |
| **Pricing model** | Tiered by utility status ($35K / $50K / $65K caps) | Stage 1 blind offer (45% of avg PPA, Michael Bull moderate); Stage 2 tiered % by deal value |
| **Comp method** | Comp_avg + adjustments, utility tier, walk threshold (Mineo) | Lower-quartile of LI sold $/acre comps (Sumner) |
| **CSV refcode prefix** | `LM-DFF-XXXX` | `LM-LIA-XXXX` (or whatever campaign prefix Dwight assigns) |
| **Outreach phrasing** | "Land acquisitions company partnered with builders" — NEVER "wholesale" | Standard Land Mule blind-offer mail / cold call |

---

## How to know which methodology applies

| Dwight says... | Methodology |
|---|---|
| "DFF campaign", "DFF list pull", "infill pull", "builder list" | **DFF** |
| "LIA campaign", "rural rec pull", "5-10 pull", "Sumner pull" | **LIA** |
| Just "lead campaign" / "Land Insights pull" with no qualifier | **ASK first.** Don't guess. Default in Dwight's vocabulary is DFF (infill), but confirm. |

If a pull plan is already on disk (`store/lead-runs/<runId>/pull-plan.md`) and you're resuming, the bracket and filter set in that plan tell you which methodology it is:
- Brackets `0.10–1.0` or saved filter `Infill (.15 - 1 Acres)` → DFF
- Brackets `5–10` or `10–20` → LIA

---

## List-pull side (Research agent / lead campaign)

The list pull is methodology-specific. Different counties, different filter set in the Land Insights `/data` sidebar.

### DFF list pull — filter recipe

Saved filter in LI: **`Infill (.15 - 1 Acres)`**.

If applying manually:
- Acreage: 0.10 – 1.0
- Property type: Vacant land only
- Owner type: Individual (exclude LLC / bank / govt — `excludeCorpOwner` ON)
- Out of State Owner: ON
- Ownership length: 60+ months (5+ years)
- Structures: Vacant / unimproved
- AI Scrubbing defaults (Vacant Land, Bad Slope, Land Locked)
- **Residential zoning** (R1, R1D, R2) — verify per county
- **Utilities available** — drives pricing tier

Phase A market discovery: 25–250 active listings, $15K–$80K sold volume, 5+ active builders verifiable via Redfin "new construction sold" repeat buyers.

### LIA list pull — filter recipe

Saved filter in LI: **`Rural Rec (5+ Acres)`** (or build manually).

If applying manually:
- Acreage: 5–10 OR 10–20 (NEVER combined — one bracket per export)
- Max Improvement 25%
- AI Scrubbing: Vacant Land ✅, Bad Slope ✅, Land Locked ✅, HOA ✅
- Max Wetland 25%, Max Flood 25%
- Out of State Owner ✅
- Exclude Corporate Owners ✅
- AI Market Value Estimate ✅
- Minimum Hold 5+ years (soft preference)

Phase A market discovery: 8 mandatory checks per `research-brain.md` Section 1. Gini < 40 for mail campaigns, STR > 50% 6mo, DOM target < 90, etc.

---

## Comp side (Buyer-Builder-Comping agent)

The comping is also methodology-specific, but BBC's canon is to run **both methods on every property** (Comp-Every-Yes Rule, locked 2026-05-01). See `agents/buyer-builder-comping/CLAUDE.md`.

The "DFF Method" in BBC's prose is the same Mineo method as the DFF brain. The "LIA Method" in BBC's prose is the same Sumner/Land Investing Academy approach as the LIA brain. When the two disagree on price, the **lower number wins** (more conservative).

---

## Why the distinction is load-bearing

Mixing the two has burned us:
- A run-2026-05-10-1938 campaign was kicked off as "DFF" but Research interpreted it as LIA and pulled 5-10 / 10-20 brackets for rural rec across 50 counties. Result: 1,651 dedup'd APNs that are valid LIA leads but wrong for the DFF infill product line. They are not interchangeable.
- The buyer pool, the pricing, the outreach script — all different. An LIA list mailed to builders gets ignored. A DFF list mailed to retirees has the wrong size lots.

**Rule:** if you can't tell which methodology Dwight wants, ASK before doing anything that costs credits.

---

## Buyer-Side Staged Escalation (locked 2026-05-14)

The seller-side framework above ends when a seller signs an assignable purchase agreement. **The moment the seller signs, the buyer-side flow kicks off and is its own playbook.** Encoded here so it doesn't have to be improvised per deal.

### The principle

After contract: we hold an assignable parcel. Our exit is a builder/buyer paying MORE than what we owe the seller. The math:

- **Floor (our purchase price)** = what we owe the seller per the contract.
- **Ceiling (top of buy-box)** = the upper end of what active builders in this market have paid for comparable lots (from the builder skip-trace DB + Zillow improved-sales-÷-multiplier work).
- **Minimum acceptable spread** = $1,000 (Dwight standing rule for DFF disposition).
- **Goal**: get a builder to commit anywhere ≥ purchase_price + $1,000. Higher is better; lower is a walk.

### The staged outreach cadence

Buyer-side outreach is sequential, not parallel. We don't broadcast to all builders simultaneously — we work the list IN BUY-BOX RANKED ORDER, starting with the highest-paying builder for the area:

1. **Step 1 (Day 0, the moment seller signs)**: Comms fires builder SMS at TOP of buy-box (the ceiling number). To the #1-ranked builder by historical buy price in the area.
2. **Step 2 (Day 1-2 if no commit)**: Comms re-tasks Content for a soft counter SMS at TOP minus 10% — same builder, or fan out to #2-3 builders in the buy-box at the slightly lower number.
3. **Step 3 (Day 3-5)**: Drop another 10%. Open to 4-6 builders in the buy-box.
4. **Step 4 (Day 6-7)**: Step toward the floor in $5K decrements, fan out to the full buy-box for that area.
5. **Stop at floor + $1,000 spread**. If nobody bites at floor + $1K, escalate to Dwight + Nichole — either we walk the contract (use the assignment contingency) or we hold and look for a non-builder buyer (marketplace, land flippers).

### Mandatory tracking fields

Every contract under buyer-side escalation MUST track:
- `purchase_price` — what we owe the seller (the FLOOR)
- `buyer_initial_ask` — Day-0 ceiling number Comms fires at
- `buyer_current_ask` — the price at the current step (BBC updates as steps progress)
- `buyer_escalation_step` — 1 / 2 / 3 / 4
- `buyer_target_builders` — Stride contact IDs of builders to fan to at each step
- `min_spread_floor` — $1,000 default, overridable per deal by Dwight
- `assignment_contingency_expires_at` — the date we must walk-or-close by

### Owner per data type (extension of role clarity above)

| Buyer-side data | Owner | Source of truth |
|---|---|---|
| Buy-box top (ceiling) per area | **buyer-builder-comping** | Skip-traced builder DB in Stride filtered by `phone-verified` + area tag, ranked by historical buy price |
| Staged price schedule per contract | **buyer-builder-comping** | Output of `dff-comp.sh buyer-side` subcommand, written to contract record |
| Builder outreach send | **comms** | Railway dialer; same SMS+PDF idempotency-safe path with `escalation:true` flag |
| Cadence decisions (next step, walk, hold) | **main** (with Dwight) | Latest decision message in chat |
| Contract status (active / assigned / walked) | **ops** | Stride opportunity in the "03. Due Diligence" or "04. Value Add" pipelines |

### Anti-patterns

- ❌ Firing to all builders at once at the same price. We lose negotiating leverage AND the highest-paying builder might lowball if they know others are also being offered.
- ❌ Going below floor + $1K without explicit Dwight approval.
- ❌ Letting a contract run past `assignment_contingency_expires_at` without a hold-or-walk decision. That's where capital risk creeps in.
- ❌ Treating buyer-side as a clone of seller-side. Sellers anchor LOW (we counter UP). Builders anchor HIGH (we negotiate DOWN).

### Reference

- Math + staged price schedule generation: `skills/dff-comp/dff-comp.sh buyer-side`
- Builder DB filter: `stride.sh search-contacts "buy-box-FL-flagler"` or whatever area tag applies
- Contract close window: see `business/templates/` for the actual assignment contract (60-90 day with backout contingency, separate from the seller-facing 14-day marketing language in the offer PDFs)

---

## Agent role clarity — single source of truth per data type

The team has six sub-agents plus main. They are SPECIALISTS, not generalists. When Dwight or Nichole asks about a domain, the OWNER answers. Other agents READ the owner's last output and CITE it; they do NOT recompute.

| Data type | Owner | Source of truth | Other agents |
|---|---|---|---|
| Comp + MAO numbers | **buyer-builder-comping** | Stride contact custom fields (offerPrice `RmRPBJd3...`, marketValue `7mvUipu1...`, marketValuePPA `FzG0Lync...`, refCode `kdLk3yQb...`) + the latest BBC comp report in chat | READ. Never recompute. If missing, say "BBC needs to comp this" and stop. |
| Comping methodology decisions | **buyer-builder-comping** | `agents/buyer-builder-comping/CLAUDE.md` (decision tree) + this file | FOLLOW. Never improvise multipliers, floor values, or which comps to include. |
| Batch state reports (where we stand) | **research** | Stride (read-only) + the latest per-batch briefing in `store/briefings/` | Other agents reading-only. Research is the canonical voice for "where do we stand on batch X." |
| PDF / SMS / letter copy | **content** | `store/pdfs/`, `store/messages/` | Only Content drafts seller-facing language. Others propose framing but don't write final copy. |
| Outbound sends | **comms** | Railway dialer endpoints | Only Comms hits the dialer. Others queue; Comms fires. |
| Tier / disposition decisions (which leads in which bucket) | **main** (with Dwight + Nichole) | The latest decision message in the All chat | Other agents propose; main + Dwight + Nichole decide. |
| Skill / dialer / tool code changes | **code-builder** | git worktrees, never prod | Other agents request; code-builder implements. |
| Health / cron / backup state | **ops** | `scripts/health.sh`, launchd, cron output | Other agents query; ops reports. |

**The hard rule — read, don't recompute.** If you are not the owner of a data type, your job is to QUOTE the owner's last output, not run the math yourself. If the owner's output is missing or stale, you say so and stop. This is the rule that prevents six agents from giving six different MAO numbers for the same lead.

**Example — RIGHT:**
> User: "What's Kevin McDonough's MAO?"
> Research: "BBC's latest comp (mission 0a787613, 2026-05-13 17:54) gave $262,252 initial / $266,252 ceiling. Stride's RmRPBJd3 field on his contact reflects this."

**Example — WRONG:**
> User: "What's Kevin McDonough's MAO?"
> Research: "Let me compute that. Pulling LI ... applying 80/20 ... that's $X."  (no — Research is recomputing what BBC owns)

## Comp divergence halt rule

When TWO comps are run for the same lot in the same day (whether intentional re-runs or accidental parallel missions), and the resulting MAOs differ by more than 15%, BBC MUST:

1. Stop and post a divergence report in chat naming both numbers with their methodologies.
2. Reconcile to ONE number based on the decision tree in `agents/buyer-builder-comping/CLAUDE.md`.
3. Write the reconciled number to the Stride contact's custom fields.
4. NOTHING downstream (Content drafts, Comms sends, Research reports) acts on either number until reconciliation is posted.

Today's $262K vs $117K Kevin McDonough divergence is the example failure this rule prevents. (Dwight rule 2026-05-13.)

---

## DFF Batch Follow-up Framework — required tier structure

When Dwight asks "where do we stand on the DFF batch from <date>" or "which contacts still need a new PDF", every agent must produce the same three-tier breakdown. The source of truth is the per-batch briefing at `store/briefings/nichole-<date>-comp-batch.md` — it lists both the **initial offer** ($5K margin floor) and the **escalation ceiling** ($1K margin floor) for each lead. Never derive these numbers fresh; read them from the briefing.

**Hot lead rule (overrides every cadence):** Any seller who has engaged — asked for our number, responded with a counter, said "considering", indicated active interest — is HOT. **Pursue hot leads the quickest.** Do NOT hold them waiting for them to push back or for a "48h cooling window." Hot leads cool off if we wait, especially when a competing buyer or bidding war is in play. (Dwight rule 2026-05-13.)

**Most aggressive pursuit on closest-gap deals (overrides Tier framing):** When a hot lead's stated ask is within ~$10K of our escalation ceiling, escalate IMMEDIATELY with soft-counter PDF + same-day personal outreach (Nichole call/text) + explicit offer of a Dwight phone call. Don't let close-gap conversions sit. (Dwight rule 2026-05-13.)

**Tier 1 (Active pursuit) — Soft-counter PDF + personal touch.**
Hot lead, gap close enough to negotiate. Includes anyone who: counter-offered with a near-our-ceiling number, asked for our number, expressed interest, said "considering". Escalation PDF goes out as a SOFT COUNTER ("Let's close this") — not best-and-final language. Couple with personal outreach within 24h.

**Tier 2 (Walk letter at ceiling) — Best-and-final framing.**
Hot or warm lead but gap too wide ($10K+ in most cases) to seriously negotiate. Escalation PDF at the $1K-floor ceiling, framed as best-and-final / standing offer with no pressure. Door stays open for the seller to circle back months later. No personal pursuit.

**Tier 3 (Hold) — Reserved for COLD no-engagement only.**
Only use this tier when the seller has not engaged at all: no response, no question, no expression of interest. NEVER apply Tier 3 to an engaged seller who happens to be quiet today — that's the "hold a hot lead" mistake. Cold/no-engagement leads can be revisited on a normal cadence.

### $1K margin floor is the rule for escalation

The escalation ceiling is calculated at a **$1,000 margin floor** (not $5K, not $10K). This is Dwight's standing rule for closing DFF deals already in conversation. Initial offers use the $5K floor; escalations relax to $1K.

### Code-Builder caveat — DO NOT quote its WALK/floor output during batch follow-up

`code-builder`'s `dff-comp.sh` tool uses a **$10,000 hard margin floor** for deals in the $30K-$100K band. That floor is appropriate during SOURCING but it CONTRADICTS the $1K escalation rule. When summarising batch state, never quote code-builder's "Recommendation: WALK" or "Margin floor: $10,000" as the answer. Cross-check ceiling numbers against the briefing doc.

### Standard report structure (every agent)

1. Headline: N leads, M tiers, batch-fire date.
2. Tier tables with columns: Lead | Their ask | Escalation ceiling | Gap.
3. Per-tier action ("send escalation PDF as counter" / "walk letter at ceiling" / "hold").
4. Lead-level callouts: highest deal probability, text-only, hostile, has realtor, in bidding war, etc.
5. What's held back from the batch and why (premium comping needed, already walked, etc).

## Cross-references

- `prompts/research-lead-campaign.md` — campaign workflow, parameterized by methodology
- `agents/research/CLAUDE.md` — Research agent brief
- `agents/research/research-brain.md` — LIA operating manual (v3.1, Sumner)
- `agents/research/dff-research-brain.md` — DFF operating manual (v1.0, Mineo)
- `agents/buyer-builder-comping/CLAUDE.md` — comping agent, runs both methods on every property
- `agents/buyer-builder-comping/comp-workflow-lia-method-v1.1.txt` — LIA comping 8-step
- `agents/buyer-builder-comping/dff-master-method-v1.4.md` — DFF comping (Mineo's 9 phases)
- `skills/browser-harness/domains/landinsights.md` — LI SPA navigation, saved filter names
