---
name: dff-comp
description: Phase 3 Enforcement Layer 3 (workflow-as-TOOL) for DFF Master Method v1.4 + v1.5. Wraps DFF math (utility tier, adjustments, offer math, margin floor, builder-match disposition) as structured commands so Buyer-Builder-Comping cannot improvise. Inputs go in raw, structured recommendations come out. Two distinct modes: SOURCING (what to offer the seller) vs DISPOSITION (whether to accept a builder offer on a parcel already under contract).
allowed-tools: Bash($(git rev-parse --show-toplevel)/skills/dff-comp/dff-comp.sh:*)
---

# DFF Comp Math Skill

## What this is

A pure-math wrapper around the DFF Master Method v1.4 + v1.5 dual-mode additions. It implements:

**Sourcing-side (deciding what to offer a seller):**
- **Phase 4** — utility 4-tier classification (HIGH / MID / LOW / PASS)
- **Phase 4** — dollar adjustments (slope, missing well/septic, seawall, double lot)
- **Phase 5** — offer math (comp_value, sell_to_price, target_spread, offer_price)
- **Phase 6c** — margin floor compliance ($5K / $10K / $15K / $30K based on deal size, walk if can't clear)

**Disposition-side (DFF v1.5 BUILDER-FLIP path — evaluating builder offers AFTER we have the parcel under contract):**
- `match-builder` — accept builder offer if spread >= $1K minimum. Sourcing margin floors do NOT apply here (capital risk already cleared at contract).

It does NOT scrape Land Insights or Zillow — that stays as a manual `bh.sh` task. The agent runs the comp via Browser-Harness, gets `comp_avg_per_acre`, then feeds that number into this skill for the deterministic math.

## ⚠️ Critical: SOURCING ≠ DISPOSITION

**Two different math models. Never confuse them. Per Dwight's explicit guidance 2026-05-10.**

| Mode | When to use | Tool | Min spread |
|---|---|---|---|
| **SOURCING** | Deciding what to offer the seller. Capital is at risk — we may end up holding the contract without a buyer. | `dff-comp.sh math` | $5K target, $5-30K margin floors |
| **DISPOSITION** | Evaluating a builder's offer on a parcel **already under contract**. Capital risk cleared at contract. | `dff-comp.sh match-builder` | $1K (per DFF Offer Math footnote) |

**Worked example (Dwight 2026-05-10):**
- Parcel under contract @ **$24,000**
- Builder X buy-box: willing to pay **$25,000**
- Spread = $1,000
- **DECISION: ACCEPT.** Assignment fee = $1,000. Move to LOI + assignment.

This is the rule that lets the system close more deals: **don't walk an assignment because the spread is "small"** — if you've already cleared sourcing, $1K is profit.

## Why it exists (Lucia drift Layer 3)

Layer 1 prevents the agent from using forbidden tools. Layer 2 catches forbidden sources in the output. Layer 3 prevents the agent from **inventing the math**. Even if the agent legitimately got the comp data from Land Insights, it could still botch the offer formula or skip the margin floor check. This skill makes the math deterministic — same inputs always produce the same recommendation.

## Subcommands

All output is JSON.

### `math <comp_avg_per_acre> <acreage> <utility_tier> [adjustments_total]`

The flagship call. Runs the full DFF offer math.

| Arg | Type | Note |
|---|---|---|
| `comp_avg_per_acre` | number | Average $/acre from your Land Insights LIA pull (after outlier rejection) |
| `acreage` | number | Subject parcel size in acres |
| `utility_tier` | `HIGH` \| `MID` \| `LOW` \| `PASS` | From the `utility-tier` subcommand |
| `adjustments_total` | number (default 0) | Sum of dollar adjustments, NEGATIVE (e.g. `-30000` if both well + septic missing) |

**Returns:**

```json
{
  "inputs": { ... },
  "utility": { "tier": "MID", "tier_baseline_palm_bay": 50000 },
  "offer_math": {
    "comp_value": 37500,
    "sell_to_price": 36000,
    "adjusted_value": 21000,
    "target_spread": 5000,
    "offer_price": 16000
  },
  "margin_check": {
    "deal_value": 37500,
    "required_floor": 10000,
    "actual_margin": 20000,
    "passes": true
  },
  "recommendation": "OFFER",
  "walk_reason": null,
  "method": "DFF Master Triple Comp v1.4 (Mineo/Loader)"
}
```

**Recommendation values:**
- `OFFER` — proceed at the computed `offer_price`
- `WALK` — `walk_reason` field tells you exactly why (deal too small / negative offer / margin below floor / utility PASS)
- `PASS` — utility tier is PASS (no service); abandon lead at Phase 4

### `utility-tier <city_water:y/n> <city_sewer:y/n> <well:y/n> <septic:y/n>`

Classifies the parcel's utility tier per DFF Master Method Phase 4.

```bash
dff-comp.sh utility-tier y y n n
# → {"tier": "HIGH", "baseline_palm_bay_ref": 62500, "action": "PROCEED_TO_OFFER_MATH"}
```

### `adjustments <slope_6ft:y/n> <missing_well:y/n> <missing_septic:y/n> [seawall:y/n] [double_lot:y/n]`

Computes the dollar-adjustment total per DFF Master Method Phase 4. Output's `total_adjustments_dollars` field is what you pass as `adjustments_total` to `math`.

```bash
dff-comp.sh adjustments n y y n n
# → {"adjustments": ["both_missing_well_and_septic: -$30K"], "total_adjustments_dollars": -30000}
```

### `margin-floor <deal_value>`

Returns the required minimum margin for a deal of this size. Useful as a sanity check.

```bash
dff-comp.sh margin-floor 80000
# → {"deal_value": 80000, "required_floor_dollars": 10000}
```

### `match-builder <contract_price> <builder_offer> [min_spread=1000]` — **DISPOSITION**

DFF v1.5 BUILDER-FLIP path. Use this when you already have the parcel under contract and are deciding whether a builder's offer is worth accepting.

| Arg | Type | Note |
|---|---|---|
| `contract_price` | number | What we have the parcel under contract for (what we'll pay the seller at close) |
| `builder_offer` | number | What the builder is willing to pay |
| `min_spread` | number (default 1000) | Minimum acceptable spread. Default $1K per DFF Offer Math (`spread = $5K (min $1K)`). |

**Returns:**

```json
{
  "scenario": "DFF v1.5 BUILDER-FLIP path (disposition-side)",
  "inputs": { "contract_price": 24000, "builder_offer": 25000, "min_spread": 1000 },
  "spread_dollars": 1000,
  "passes_min_spread": true,
  "decision": "ACCEPT",
  "rule": "Builder offer must be >= contract_price + min_spread...",
  "note": "Assignment fee = $1000. Move to LOI + assignment."
}
```

**Decision values:**
- `ACCEPT` — spread clears the floor. Take the assignment.
- `REJECT` — spread too thin. Look for a higher offer or take the BLIND-FLIP path (full close).

**Example: Dwight's canonical $1K-spread scenario:**
```bash
dff-comp.sh match-builder 24000 25000
# → ACCEPT, assignment_fee = $1000
```

**Common drift to watch for** (validated by Layer 2 classifier Rule 3b): if the agent applies sourcing-side margin floors ($5K-$30K) to a disposition decision, it'll incorrectly reject a $1-4K builder spread. That's wrong. **Margin floors are sourcing-only. Disposition uses $1K floor.**

## Decision tree — which mode am I in?

```
Are we trying to BUY a parcel from a seller? (Pre-contract)
   YES → SOURCING mode → use `dff-comp.sh math`
        Apply utility tier + adjustments + margin floor.
        Recommendation: OFFER / WALK / PASS.

   NO → we already have the parcel under contract. (Post-contract)
        Are we evaluating a builder's offer to take the assignment?
           YES → DISPOSITION mode → use `dff-comp.sh match-builder`
                Compute spread, check $1K floor.
                Decision: ACCEPT / REJECT.
                Sourcing-side margin floors do NOT apply.
```

If you're confused about which mode you're in, ask Dwight or refuse the task. Never run sourcing math on a disposition decision (you'd reject good builder offers) or vice versa (you'd offer too high to a seller).

## Canonical comp flow (use this exact sequence)

```bash
PR=$(git rev-parse --show-toplevel)
APN="07-11-31-7010-00020-0120"
STATE="FL"
COUNTY="Flagler"
ACREAGE="0.30"

# Step 1 — Pull comp_avg from Land Insights (manual, until Land Insights scraper is wired):
"$PR/skills/browser-harness/bh.sh" -c "$(cat <<PY
new_tab('https://app.landinsights.co/home/comping?apn=$APN&state=$STATE&county=$COUNTY')
wait_for_load()
print(page_info())
# manually inspect the comp grid, extract comp_avg_per_acre
PY
)"
# → assume comp_avg_per_acre = $25,000

# Step 2 — Classify utility tier:
TIER_JSON=$("$PR/skills/dff-comp/dff-comp.sh" utility-tier y y n n)
TIER=$(echo "$TIER_JSON" | jq -r '.tier')
# → MID

# Step 3 — Compute adjustments (e.g. missing well only):
ADJ_JSON=$("$PR/skills/dff-comp/dff-comp.sh" adjustments n y n n n)
ADJ_TOTAL=$(echo "$ADJ_JSON" | jq -r '.total_adjustments_dollars')
# → -15000

# Step 4 — Run the math:
"$PR/skills/dff-comp/dff-comp.sh" math 25000 1.5 "$TIER" "$ADJ_TOTAL"
# → {recommendation: "OFFER", offer_price: 16000, ...}

# Step 5 — If OFFER, log the comp run + offer to hive_mind + Stride note.
# If WALK, log the walk_reason.
```

## Disposition flow (after contract is signed)

When we've already gotten the parcel under contract and are now matching builders:

```bash
PR=$(git rev-parse --show-toplevel)
CONTRACT_PRICE=24000

# For each builder identified via Track C scan:
for builder_id in muxlAIhM6znZr5FIin35 a4s04Tip9Lp3b2RNFJpm afwKgRIkaPWNuuOlnPU4; do
  # Hypothetical: pull builder's known buy-box price (manual today; from
  # Stride custom field in Phase 3 wiring).
  BUILDER_OFFER=25000

  # Run the disposition check:
  RESULT=$("$PR/skills/dff-comp/dff-comp.sh" match-builder "$CONTRACT_PRICE" "$BUILDER_OFFER")
  DECISION=$(echo "$RESULT" | jq -r '.decision')

  if [ "$DECISION" = "ACCEPT" ]; then
    # Log the match to Stride and hive_mind
    "$PR/skills/stride/stride.sh" log-note "$builder_id" "Buy-box match: parcel under contract @ \$$CONTRACT_PRICE, builder pays \$$BUILDER_OFFER, assignment fee \$$(echo "$RESULT" | jq -r '.spread_dollars')"
    "$PR/skills/stride/stride.sh" add-tag "$builder_id" "buy-box-matched-flagler-2026-05-10"
    break
  fi
done
```

## Invariants this skill respects

- **Inv #6 Comp-Every-Yes** — this skill produces the structured output. The agent doesn't invent numbers.
- **DFF Master Method v1.4** — sourcing math (utility, adjustments, offer math, margin floor) tracks the canonical flowchart Phase 4-6c.
- **DFF Master Method v1.5** — adds the BUILDER-FLIP disposition path (`match-builder`) per the v1.5 Dual-Mode DRC. See `agents/buyer-builder-comping/dff-v1.5-supplement.md` for the full v1.5 transcription.
- **LIA Method v1.1** — pairs with this skill (LIA produces comp_avg, this skill turns it into offer math).
- **Phase 3 Layer 3** — workflow-as-TOOL. The agent CAN bypass this and do math by hand, but it's strongly discouraged in CLAUDE.md and the Layer 2 classifier checks for "did the agent use the structured tool" as one of the validation signals.
- **Sourcing-vs-disposition distinction (Dwight 2026-05-10)** — never apply sourcing-side margin floors to disposition decisions. Layer 2 classifier Rule 3b catches this drift.

## Known limitations

- **Land Insights scraping is NOT in this skill.** Phase 1-3 of the DFF Master Method (lead source / comp scrape / pass gates) stay as manual `bh.sh` tasks. Wiring those into this skill is a separate project (~half-day of DOM exploration + selector hardening on the Land Insights LIA tool).
- **Pass Gates not enforced here.** The wetlands/flood-zone kill criteria (Phase 3 of DFF) must be checked manually via `bh.sh` against Land ID / Water layer. The agent's CLAUDE.md mandates the check; this skill assumes the gate already passed.
- **Outlier rejection is the agent's job.** This skill takes `comp_avg_per_acre` as a clean input. The DFF outlier rejection rules (drop pre-builds, drop flukes, divide double-lots) must be applied to the raw comps BEFORE calling this skill.
- **Builder buy-box data is manual today.** `match-builder` takes a `builder_offer` arg directly. In Phase 3 follow-up, builder-buy-box prices will be pulled from Stride custom fields automatically — for now the agent gets the offer from a Stride note or asks Dwight.

When Phase 1-3 scraping is wired (future work), it goes into a `dff-comp.sh comp` subcommand that calls `bh.sh` internally and returns the same structured object — making the entire flow a single tool call.
