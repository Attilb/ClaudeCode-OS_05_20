#!/usr/bin/env bash
# dff-comp.sh — Phase 3 Enforcement Layer 3 (Workflow-as-TOOL).
#
# Wraps DFF Master Method v1.4 math as a structured tool so Buyer-Builder-Comping
# cannot "improvise" the offer math. Inputs go in raw, structured offer
# recommendations come out.
#
# This implements:
#   - Phase 4 utility 4-tier classification (HIGH/MID/LOW/PASS)
#   - Phase 4 dollar adjustments (slope, well, septic, double-lot, seawall)
#   - Phase 5 offer math (sell_to_price, spread, offer_price)
#   - Margin-floor compliance check (Phase 6c — walk if can't clear floor)
#
# Does NOT implement Phase 1-3 (lead source/comp scrape/pass gates) — those
# stay as bh.sh browser-harness tasks the agent runs first. The agent feeds
# the resulting comp_avg back into this tool.

set -euo pipefail

cmd="${1:-help}"
shift || true

# ── Helpers ─────────────────────────────────────────────────────────────────

require_num() {
  local val="$1"
  local name="$2"
  if ! [[ "$val" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
    echo "{\"error\": \"$name must be a number, got: $val\"}" >&2
    exit 2
  fi
}

# DFF Master Method v1.4 — utility 4-tier baseline values (Palm Bay reference, Ch 5e).
# Returns a per-tier baseline OR "pass" if the tier is unbuildable.
utility_tier_baseline() {
  case "$1" in
    HIGH)   echo 62500 ;;   # midpoint of $60-65K (city water + city sewer)
    MID)    echo 50000 ;;   # city water + septic only
    LOW)    echo 35000 ;;   # well + septic raw
    PASS)   echo 0 ;;       # no service / >120ft from line — abandon lead
    *) echo "{\"error\": \"unknown utility tier '$1' — must be HIGH, MID, LOW, or PASS\"}" >&2; exit 2 ;;
  esac
}

# DFF Master Method v1.4 — margin floor by deal value (locked 2026-05-07 per LIA runbook).
margin_floor() {
  local deal_value="$1"
  if (( $(echo "$deal_value < 30000" | bc -l) )); then
    echo 5000
  elif (( $(echo "$deal_value < 100000" | bc -l) )); then
    echo 10000
  elif (( $(echo "$deal_value < 500000" | bc -l) )); then
    echo 15000
  else
    echo 30000
  fi
}

# ── Subcommands ─────────────────────────────────────────────────────────────

case "$cmd" in

  math)
    # dff-comp.sh math <comp_avg_per_acre> <acreage> <utility_tier> [adjustments_total]
    #
    # comp_avg_per_acre — average of comparable sold prices per acre, after outlier rejection
    # acreage           — subject parcel size
    # utility_tier      — HIGH | MID | LOW | PASS
    # adjustments_total — optional negative dollar adjustments sum (default 0)
    #                     e.g. -30000 if both well and septic are missing
    #
    # Implements DFF Master Method v1.4 Phase 5:
    #   sell_to_price = comp_avg * acreage - 1500           (between -$1-2K)
    #   target_spread = 5000 (min 1000)
    #   offer_price   = sell_to_price - target_spread - adjustments
    # Plus margin floor check.
    comp_avg="${1:?usage: dff-comp.sh math <comp_avg_per_acre> <acreage> <utility_tier> [adjustments_total]}"
    acreage="${2:?usage: ...<acreage>...}"
    tier="${3:?usage: ...<utility_tier (HIGH|MID|LOW|PASS)>...}"
    adjustments="${4:-0}"
    require_num "$comp_avg" "comp_avg_per_acre"
    require_num "$acreage" "acreage"
    require_num "$adjustments" "adjustments_total"

    if [ "$tier" = "PASS" ]; then
      jq -n --arg apn_or_n "n/a" '{
        recommendation: "PASS",
        reason: "Utility tier PASS — no service or >120ft from line. DFF Master Method Phase 4 abandons this lead.",
        utility_tier: "PASS"
      }'
      exit 0
    fi

    tier_baseline=$(utility_tier_baseline "$tier")
    comp_value=$(echo "scale=2; $comp_avg * $acreage" | bc)
    sell_to_price=$(echo "scale=2; $comp_value - 1500" | bc)
    target_spread=5000
    # Adjustments are negative (e.g. -30000). Apply them BEFORE the spread cut
    # because they reduce the parcel's intrinsic value, not Dwight's margin.
    adjusted_value=$(echo "scale=2; $sell_to_price + ($adjustments)" | bc)
    offer_price=$(echo "scale=2; $adjusted_value - $target_spread" | bc)

    floor=$(margin_floor "$comp_value")
    actual_margin=$(echo "scale=2; $sell_to_price - $offer_price" | bc)

    # Three sanity gates BEFORE recommending OFFER:
    # 1. comp_value must clear margin_floor — a tiny parcel can't possibly clear the floor.
    # 2. offer_price must be > 0 — negative means the math says we'd need the seller to pay us.
    # 3. actual_margin must be >= floor.
    walk_reason=""
    if (( $(echo "$comp_value < $floor" | bc -l) )); then
      walk_reason="comp_value (\$$comp_value) below margin floor (\$$floor) — deal too small"
    elif (( $(echo "$offer_price <= 0" | bc -l) )); then
      walk_reason="offer_price computed as \$$offer_price (<=0) — adjustments wiped out the value"
    elif (( $(echo "$actual_margin < $floor" | bc -l) )); then
      walk_reason="margin (\$$actual_margin) below required floor (\$$floor)"
    fi

    if [ -n "$walk_reason" ]; then
      recommendation="WALK"
      margin_passes=false
    else
      recommendation="OFFER"
      margin_passes=true
    fi

    jq -n \
      --arg tier "$tier" \
      --argjson tier_baseline "$tier_baseline" \
      --argjson comp_avg "$comp_avg" \
      --argjson acreage "$acreage" \
      --argjson comp_value "$comp_value" \
      --argjson sell_to_price "$sell_to_price" \
      --argjson target_spread "$target_spread" \
      --argjson adjustments "$adjustments" \
      --argjson adjusted_value "$adjusted_value" \
      --argjson offer_price "$offer_price" \
      --argjson actual_margin "$actual_margin" \
      --argjson floor "$floor" \
      --argjson margin_passes "$margin_passes" \
      --arg recommendation "$recommendation" \
      --arg walk_reason "$walk_reason" \
      '{
        inputs: {
          comp_avg_per_acre: $comp_avg,
          acreage: $acreage,
          utility_tier: $tier,
          adjustments_total: $adjustments
        },
        utility: {
          tier: $tier,
          tier_baseline_palm_bay: $tier_baseline
        },
        offer_math: {
          comp_value: $comp_value,
          sell_to_price: $sell_to_price,
          adjusted_value: $adjusted_value,
          target_spread: $target_spread,
          offer_price: $offer_price
        },
        margin_check: {
          deal_value: $comp_value,
          required_floor: $floor,
          actual_margin: $actual_margin,
          passes: $margin_passes
        },
        recommendation: $recommendation,
        walk_reason: (if $walk_reason == "" then null else $walk_reason end),
        method: "DFF Master Triple Comp v1.4 (Mineo/Loader)",
        rule_reference: "Phase 4 (Utility) + Phase 5 (Offer Math) + Phase 6c (Margin Floor)"
      }'
    ;;

  utility-tier)
    # dff-comp.sh utility-tier <city_water:y/n> <city_sewer:y/n> <well:y/n> <septic:y/n>
    # Returns the DFF utility tier classification.
    cw="${1:?usage: dff-comp.sh utility-tier <city_water:y/n> <city_sewer:y/n> <well:y/n> <septic:y/n>}"
    cs="${2:?...}"
    well="${3:?...}"
    septic="${4:?...}"

    tier="PASS"
    if [ "$cw" = "y" ] && [ "$cs" = "y" ]; then
      tier="HIGH"
    elif [ "$cw" = "y" ] && [ "$septic" = "y" ]; then
      tier="MID"
    elif [ "$well" = "y" ] && [ "$septic" = "y" ]; then
      tier="LOW"
    fi

    jq -n --arg tier "$tier" \
      --arg cw "$cw" --arg cs "$cs" --arg well "$well" --arg septic "$septic" \
      '{
        tier: $tier,
        utilities: {city_water: $cw, city_sewer: $cs, well: $well, septic: $septic},
        baseline_palm_bay_ref: (
          if   $tier == "HIGH" then 62500
          elif $tier == "MID"  then 50000
          elif $tier == "LOW"  then 35000
          else 0 end
        ),
        action: (if $tier == "PASS" then "ABANDON_LEAD" else "PROCEED_TO_OFFER_MATH" end)
      }'
    ;;

  adjustments)
    # dff-comp.sh adjustments <slope_6ft:y/n> <missing_well:y/n> <missing_septic:y/n> [seawall:y/n] [double_lot:y/n]
    # Returns the structured adjustment dictionary + total (negative).
    slope="${1:?usage: dff-comp.sh adjustments <slope_6ft:y/n> <missing_well:y/n> <missing_septic:y/n> [seawall:y/n] [double_lot:y/n]}"
    miss_well="${2:?...}"
    miss_septic="${3:?...}"
    seawall="${4:-n}"
    double_lot="${5:-n}"

    total=0
    items='[]'
    if [ "$slope" = "y" ]; then total=$((total - 15000)); items=$(echo "$items" | jq '. + ["slope_6ft: -$15K (dirt fill)"]'); fi
    if [ "$miss_well" = "y" ] && [ "$miss_septic" = "y" ]; then
      total=$((total - 30000)); items=$(echo "$items" | jq '. + ["both_missing_well_and_septic: -$30K"]')
    elif [ "$miss_well" = "y" ]; then
      total=$((total - 15000)); items=$(echo "$items" | jq '. + ["missing_well: -$15K"]')
    elif [ "$miss_septic" = "y" ]; then
      total=$((total - 15000)); items=$(echo "$items" | jq '. + ["missing_septic: -$15K"]')
    fi
    if [ "$seawall" = "y" ]; then total=$((total - 17500)); items=$(echo "$items" | jq '. + ["seawall_canal: -$17.5K (midpoint of $15-20K)"]'); fi

    if [ "$double_lot" = "y" ]; then
      jq -n --argjson items "$items" --argjson total "$total" \
        '{adjustments: $items, total_adjustments_dollars: $total, double_lot_multiplier: 2.0, note: "Double lot — multiply the FINAL value by 2 per DFF Master Method Phase 4"}'
    else
      jq -n --argjson items "$items" --argjson total "$total" \
        '{adjustments: $items, total_adjustments_dollars: $total}'
    fi
    ;;

  match-builder)
    # dff-comp.sh match-builder <contract_price> <builder_offer> [min_spread]
    #
    # DISPOSITION-side math (different from sourcing-side `math`).
    # Per DFF v1.5 BUILDER-FLIP path: we already have the parcel under contract
    # at contract_price. A builder is willing to pay builder_offer. As long as
    # the spread (builder_offer - contract_price) >= min_spread, we accept.
    #
    # Default min_spread = $1000 per DFF Offer Math footnote ("spread = $5K (min $1K)").
    # The $5K/$10K/$15K/$30K margin floors do NOT apply here — those are sourcing-side
    # rules that account for capital risk and acquisition spread. Once we're under
    # contract, we've already cleared those gates; any spread >= $1K is profit on
    # an assignment fee.
    #
    # When to use sourcing math (`dff-comp.sh math`): deciding what to offer the seller.
    # When to use this (`match-builder`): we have the parcel under contract and are
    # evaluating builder offers / picking which builder to assign to.
    contract_price="${1:?usage: dff-comp.sh match-builder <contract_price> <builder_offer> [min_spread=1000]}"
    builder_offer="${2:?usage: dff-comp.sh match-builder <contract_price> <builder_offer> [min_spread=1000]}"
    min_spread="${3:-1000}"
    require_num "$contract_price" "contract_price"
    require_num "$builder_offer" "builder_offer"
    require_num "$min_spread" "min_spread"

    spread=$(echo "scale=2; $builder_offer - $contract_price" | bc)
    accept=$(if (( $(echo "$spread >= $min_spread" | bc -l) )); then echo true; else echo false; fi)
    decision=$(if [ "$accept" = "true" ]; then echo "ACCEPT"; else echo "REJECT"; fi)

    jq -n \
      --argjson contract "$contract_price" \
      --argjson offer "$builder_offer" \
      --argjson min_spread "$min_spread" \
      --argjson spread "$spread" \
      --argjson accept "$accept" \
      --arg decision "$decision" \
      '{
        scenario: "DFF v1.5 BUILDER-FLIP path (disposition-side)",
        inputs: {
          contract_price: $contract,
          builder_offer: $offer,
          min_spread: $min_spread
        },
        spread_dollars: $spread,
        passes_min_spread: $accept,
        decision: $decision,
        rule: "Builder offer must be >= contract_price + min_spread ($1K default per DFF Offer Math). Sourcing-side margin floors ($5K-$30K) do NOT apply here — capital risk already cleared at contract.",
        note: (if $decision == "ACCEPT" then "Assignment fee = $\($spread). Move to LOI + assignment." else "Builder offer too thin. Look for higher offer or BLIND-FLIP path." end)
      }'
    ;;

  margin-floor)
    # dff-comp.sh margin-floor <deal_value>
    deal="${1:?usage: dff-comp.sh margin-floor <deal_value>}"
    require_num "$deal" "deal_value"
    floor=$(margin_floor "$deal")
    jq -n --argjson deal "$deal" --argjson floor "$floor" \
      '{deal_value: $deal, required_floor_dollars: $floor, source: "DFF Master Method Phase 6c (locked 2026-05-07)"}'
    ;;

  escalation)
    # dff-comp.sh escalation <dff_value> <li_market_value> [builder_spread=1500] [min_spread=1000]
    #
    # 80/20 ADAPTIVE WEIGHTED MAO — DISPOSITION (locked 2026-05-12 by Dwight).
    # Use when a seller has pushed back on the initial offer and we're escalating
    # to our absolute ceiling. The $5K-$30K sourcing margin floors do NOT apply
    # here — for DFF leads already in conversation, the $1K floor is the rule.
    #
    # dff_value         — value derived from active builder buy-prices in the
    #                     subject's micro-market (Zillow scrape avg OR build-out
    #                     ÷ correct multiplier per `agents/buyer-builder-comping/CLAUDE.md`).
    # li_market_value   — vendor-verified value stored in Stride from prior LI pull.
    # builder_spread    — what we leave on the table for the buyer-side builder
    #                     (default $1,500 — Mineo).
    # min_spread        — our minimum profit (default $1,000 — Dwight rule).
    #
    # Returns: weighted_value, initial_mao ($5K floor), escalation_mao ($1K floor),
    # divergence percentage between dff_value and li_market_value.
    dff_value="${1:?usage: dff-comp.sh escalation <dff_value> <li_market_value> [builder_spread=1500] [min_spread=1000]}"
    li_value="${2:?usage: dff-comp.sh escalation <dff_value> <li_market_value> [builder_spread=1500] [min_spread=1000]}"
    bldr_spread="${3:-1500}"
    min_spread="${4:-1000}"
    require_num "$dff_value" "dff_value"
    require_num "$li_value" "li_market_value"
    require_num "$bldr_spread" "builder_spread"
    require_num "$min_spread" "min_spread"

    weighted_value=$(echo "scale=2; 0.80 * $dff_value + 0.20 * $li_value" | bc)
    initial_mao=$(echo "scale=2; $weighted_value - $bldr_spread - 5000" | bc)
    escalation_mao=$(echo "scale=2; $weighted_value - $bldr_spread - $min_spread" | bc)
    # Divergence between DFF and LI as a sanity gauge — >15% = methods don't agree, flag.
    abs_diff=$(echo "scale=2; if ($dff_value > $li_value) $dff_value - $li_value else $li_value - $dff_value" | bc)
    larger=$(echo "scale=2; if ($dff_value > $li_value) $dff_value else $li_value" | bc)
    divergence_pct=$(echo "scale=2; $abs_diff / $larger * 100" | bc)
    divergence_flag="false"
    if (( $(echo "$divergence_pct > 15" | bc -l) )); then divergence_flag="true"; fi

    jq -n \
      --argjson dff "$dff_value" \
      --argjson li "$li_value" \
      --argjson weighted "$weighted_value" \
      --argjson initial "$initial_mao" \
      --argjson ceiling "$escalation_mao" \
      --argjson bldr_spread "$bldr_spread" \
      --argjson min_spread "$min_spread" \
      --argjson divergence_pct "$divergence_pct" \
      --argjson divergence_flag "$divergence_flag" \
      '{
        scenario: "DFF 80/20 adaptive weighted MAO — DISPOSITION (locked 2026-05-12)",
        inputs: {
          dff_value: $dff,
          li_market_value: $li,
          builder_spread: $bldr_spread,
          min_spread: $min_spread
        },
        math: {
          weighted_value: $weighted,
          initial_mao_5k_floor: $initial,
          escalation_mao_1k_floor: $ceiling
        },
        cross_validation: {
          divergence_pct: $divergence_pct,
          divergence_flag: $divergence_flag,
          rule: (if $divergence_flag then "Methods diverge >15%. STOP, post divergence report, reconcile per agents/buyer-builder-comping/CLAUDE.md Step 4 before using these numbers." else "Methods agree within 15%. Numbers safe to use." end)
        },
        rule_reference: "agents/METHODOLOGIES.md → 80/20 ADAPTIVE WEIGHTED MODEL + DFF Batch Follow-up Framework"
      }'
    ;;

  buyer-side)
    # dff-comp.sh buyer-side <purchase_price> <buyer_ceiling> [steps=4] [min_spread=1000]
    #
    # BUYER-SIDE STAGED ESCALATION — generate the price-step schedule for builder
    # outreach AFTER seller signs. Start at ceiling (top of buy-box), step down
    # in equal increments toward floor (purchase_price + min_spread).
    # Locked 2026-05-14 per agents/METHODOLOGIES.md "Buyer-Side Staged Escalation".
    #
    # purchase_price — what we owe the seller (the absolute floor we won't go below)
    # buyer_ceiling  — top of builder buy-box (Day-0 ask)
    # steps          — number of escalation steps (default 4)
    # min_spread     — minimum profit above purchase_price (default $1,000)
    #
    # Returns: step-by-step price schedule + walk threshold.
    purchase_price="${1:?usage: dff-comp.sh buyer-side <purchase_price> <buyer_ceiling> [steps=4] [min_spread=1000]}"
    buyer_ceiling="${2:?usage: dff-comp.sh buyer-side <purchase_price> <buyer_ceiling> [steps=4] [min_spread=1000]}"
    steps="${3:-4}"
    min_spread="${4:-1000}"
    require_num "$purchase_price" "purchase_price"
    require_num "$buyer_ceiling" "buyer_ceiling"
    require_num "$steps" "steps"
    require_num "$min_spread" "min_spread"

    floor=$(echo "scale=2; $purchase_price + $min_spread" | bc)

    if (( $(echo "$buyer_ceiling <= $floor" | bc -l) )); then
      jq -n \
        --argjson purchase "$purchase_price" --argjson ceiling "$buyer_ceiling" \
        --argjson floor "$floor" --argjson min_spread "$min_spread" \
        '{
          scenario: "DFF buyer-side staged escalation",
          recommendation: "DO NOT QUEUE",
          reason: "buyer_ceiling (\($ceiling)) <= floor (purchase + min_spread = \($floor)). No assignable spread available. Walk the contract or hold for non-builder buyer.",
          inputs: { purchase_price: $purchase, buyer_ceiling: $ceiling, min_spread: $min_spread, floor: $floor }
        }'
      exit 0
    fi

    # Build the step schedule: equal-interval decrements from ceiling toward floor
    # Step 0 = ceiling (day-0 fire); last step lands at floor.
    schedule=$(python3 - "$purchase_price" "$buyer_ceiling" "$steps" "$min_spread" <<'PY'
import sys, json
purchase = float(sys.argv[1]); ceiling = float(sys.argv[2])
steps = int(sys.argv[3]); min_spread = float(sys.argv[4])
floor = purchase + min_spread
schedule = []
if steps < 1: steps = 1
# Step 0 is ceiling; final step is floor; equal intervals between
for i in range(steps + 1):
    if steps == 0:
        ask = ceiling
    else:
        frac = i / steps
        ask = ceiling - (ceiling - floor) * frac
    schedule.append({
        "step": i,
        "day_offset": i * 2,  # default 2-day interval; tunable
        "ask_price": int(round(ask)),
        "spread_at_this_price": int(round(ask - purchase)),
        "label": "ceiling (top of buy-box)" if i == 0 else ("floor (purchase + min_spread)" if i == steps else f"step {i}"),
    })
print(json.dumps(schedule))
PY
)

    jq -n \
      --argjson purchase "$purchase_price" \
      --argjson ceiling "$buyer_ceiling" \
      --argjson floor "$floor" \
      --argjson min_spread "$min_spread" \
      --argjson steps "$steps" \
      --argjson schedule "$schedule" \
      '{
        scenario: "DFF buyer-side staged escalation (locked 2026-05-14)",
        recommendation: "QUEUE BUYER OUTREACH",
        inputs: {
          purchase_price: $purchase,
          buyer_ceiling: $ceiling,
          min_spread: $min_spread,
          floor: $floor,
          step_count: $steps
        },
        schedule: $schedule,
        cadence_note: "day_offset is a default 2-day interval per step. main agent adjusts based on builder responsiveness and assignment contingency window.",
        next_action: "Hand the schedule to comms agent. Comms fires step 0 (ceiling ask) to the #1-ranked builder by historical buy price for this area. BBC re-ranks builders if step 0 gets no commit within day_offset window. main agent makes hold-or-walk call at step \($steps) (floor) if nobody bites."
      }'
    ;;

  help|--help|-h|*)
    cat <<'EOF'
dff-comp.sh — Phase 3 Enforcement Layer 3 (workflow-as-TOOL) for DFF Master Method v1.4.
All output is JSON.

Subcommands:

  math <comp_avg_per_acre> <acreage> <utility_tier> [adjustments_total]
    Run the full DFF offer math. Returns structured object with
    {comp_value, sell_to_price, offer_price, margin_check, recommendation}.
    Recommendation is OFFER or WALK based on margin floor.

  utility-tier <city_water:y/n> <city_sewer:y/n> <well:y/n> <septic:y/n>
    Classify the parcel's utility tier (HIGH/MID/LOW/PASS) per Phase 4.

  adjustments <slope_6ft:y/n> <missing_well:y/n> <missing_septic:y/n> [seawall:y/n] [double_lot:y/n]
    Compute the structured adjustment dictionary and total dollar adjustment
    (negative). Use this BEFORE math to ensure adjustments are applied uniformly.

  margin-floor <deal_value>
    Look up the required minimum margin for a deal of this size.

  match-builder <contract_price> <builder_offer> [min_spread=1000]
    DISPOSITION-side check (DFF v1.5 BUILDER-FLIP path). We already have
    the parcel under contract; this asks "is this builder offer worth the
    assignment?" The $5-30K sourcing margin floors do NOT apply because
    capital risk was cleared at contract. Default min spread = $1K.

  buyer-side <purchase_price> <buyer_ceiling> [steps=4] [min_spread=1000]
    BUYER-SIDE STAGED ESCALATION — generate the price-step schedule for builder
    outreach AFTER seller signs. Start at ceiling (top of buy-box), step down
    in equal increments toward floor (purchase_price + min_spread). Returns the
    schedule for comms to fire builder SMS at each step. Locked 2026-05-14 per
    agents/METHODOLOGIES.md "Buyer-Side Staged Escalation".

  escalation <dff_value> <li_market_value> [builder_spread=1500] [min_spread=1000]
    80/20 ADAPTIVE WEIGHTED MAO — SELLER-SIDE DISPOSITION. Use when a seller
    has pushed back on the initial offer and we're escalating to our absolute
    ceiling. Returns both the initial-floor MAO ($5K floor, what we sent in
    Round 1) and the escalation-floor MAO ($1K floor, our ABSOLUTE ceiling).
    Also returns cross-validation divergence between the two input methods —
    if DFF and LI differ by >15%, the rule says STOP and reconcile before
    using the numbers (this is the rule that prevents today's $262K-vs-$117K
    Kevin McDonough conflict). The $5-30K sourcing margin floors do NOT
    apply to escalation — Dwight rule 2026-05-12.

Flow for a comp:
  1. Run bh.sh -c "..." to pull comp_avg from Land Insights LIA tool (manual today)
  2. Run dff-comp.sh utility-tier ... to get the tier
  3. Run dff-comp.sh adjustments ... to get the adjustments_total
  4. Run dff-comp.sh math <comp_avg> <acreage> <tier> <adjustments_total>
  5. Read recommendation: OFFER → proceed; WALK → abandon (margin floor not cleared)

Examples:
  dff-comp.sh math 3200 0.30 LOW 0
  dff-comp.sh utility-tier y y n n
  dff-comp.sh adjustments n y y n n
  dff-comp.sh margin-floor 25000
EOF
    ;;
esac
