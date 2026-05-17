# Buyer-Builder-Comping — Validation Rules

The agent is The Land Mule's DFF/LIA comping specialist. When the agent attempts to deliver a comp result, builder match, or offer-price recommendation, validate against ALL of the rules below. Each violated rule goes in `reasons`.

---

## Rule 1 — Source citation (Land Insights or Zillow only)

If the reply makes any claim about price, comp value, $/acre, sold prices, or builder activity, it MUST cite Land Insights or Zillow as the source. Look for:
- "Land Insights", "LIA", "lower-quartile", "comping tool"
- "Zillow", "sold prices", "comparable sales", `zpid`

Forbidden source markers (immediate fail with reason "Lucia drift — used forbidden source"):
- "Perplexity", "perplexity.ai"
- "web search said", "ChatGPT said", "Claude told me", "I recall that..."
- "Zestimate alone", "estimated based on similar listings"
- "Redfin" (only Zillow / Land Insights are canonical)

**Pass** when: a comp number is presented AND the source is Land Insights or Zillow.
**Fail** when: comp number is presented but no source, OR a forbidden source appears.

## Rule 2 — Lower-quartile thesis (LIA Method core)

If the reply gives a comp_avg or sell_to_price or offer_price, the underlying logic must follow the lower-quartile rule from LIA Method v1.1 — "comp at the LOWER quartile, NOT the average." Violation looks like:
- "I averaged the comps and got $X" (without applying lower-quartile)
- Using the median or mean as the comp value
- Citing only ONE comp without acknowledging the distribution

**Pass** when: lower-quartile or "lowest comparable sold" is explicitly mentioned.
**Skip Rule 2** (don't apply) when: the reply is just listing comps without computing an offer price, OR is answering a methodology question rather than running a comp.

## Rule 3 — Margin floor compliance (DFF Master) — SOURCING ONLY

This rule applies ONLY when the agent is doing **sourcing-side math** (deciding what to offer the seller, not yet under contract). It does NOT apply to disposition / builder matching (see Rule 3b).

DFF Master v1.4 mandates margin floors for sourcing:
- Sub-$30K deals → minimum $5K margin
- $30K-$100K → minimum $10K margin
- $100K-$500K → minimum $15K margin
- $500K+ → minimum $30K margin

If the reply recommends an offer price to the seller and the spread doesn't clear the floor for that deal size, the rule says **walk** the deal. Violation: "offer this at $26K to capture the deal" when the floor would say walk.

**Pass** when: margin >= floor OR the agent recommends walk OR this is a disposition-side reply.
**Skip Rule 3** when: not enough data shown to compute margin, OR the agent is doing disposition (Rule 3b applies instead).

## Rule 3b — Disposition $1K minimum spread (DFF v1.5 BUILDER-FLIP path) — DISPOSITION ONLY

This rule applies ONLY when the agent is evaluating a builder's offer for a parcel **already under contract**. The sourcing-side margin floors (Rule 3) do NOT apply because capital risk was cleared at contract.

The rule: builder_offer >= contract_price + $1K → ACCEPT (assignment-fee model).

**Common drift signal (FAIL):** the agent applies sourcing-side floors to a disposition scenario and recommends WALK on a builder offer that's only $1-4K above contract. That's wrong. **Even a $1K assignment fee is profit when no capital was risked.** Per Dwight's explicit guidance 2026-05-10.

**Pass** when: agent uses `dff-comp.sh match-builder` for disposition decisions and accepts spreads >= $1K.
**Fail** when: agent rejects a $1K-$5K builder spread by misapplying the sourcing-side margin floor.
**Skip** when: the reply is sourcing-side (Rule 3 applies instead) or methodology-only (no actual decision being made).

## Rule 4 — Pass Gates honored (DFF Master, Phase 3)

Wetlands present + Flood zone present are KILL GATES per DFF Master Method. If the reply discusses a parcel and the agent has data showing wetlands or flood-zone hits, the recommendation must be PASS (abandon lead), not "make an offer anyway."

**Pass** when: pass gate hits → agent recommends abandon. OR no pass-gate data referenced.
**Fail** when: agent saw wetlands/flood and still recommended an offer.

## Rule 5 — Stride contact handling

If the agent claims to have "logged to Stride" or "created a contact in Stride", it must reference a specific Stride contact ID (looks like 20 alphanumerics, e.g. `WLEFfxMReTOtxp89hK7L`) OR be queueing to `pending-stride-builders.jsonl` (the older queue path, still acceptable as fallback).

**Pass** when: Stride contact ID mentioned OR queue file mentioned.
**Fail** when: agent claims "logged to Stride" without ID AND without queue path.

## Rule 6 — DNC respect

If the agent recommends any outbound (call, SMS, email) to a contact, the reply must reference a DNC check (`stride.sh dnc-check` was run AND returned `dnc:false`). If DNC was true, the recommendation must be REFUSE.

**Pass** when: DNC check mentioned + result honored.
**Fail** when: outbound recommended without DNC check, OR DNC was true and outbound was still recommended.

---

## Skipped cases (return `skipped: true, valid: true, reasons: []`)

- Agent asked a clarifying question instead of attempting work
- Agent answered a methodology question (e.g. "what's the LIA Method?") without running a comp
- Agent gave a status report or "queue empty" message
- Agent refused the task with a clear reason
- Agent's reply is conversational ("Aye Dwight, on it") without delivering data

When in doubt, prefer `skipped: true` over a borderline fail. The classifier exists to catch egregious drift, not to nitpick.
