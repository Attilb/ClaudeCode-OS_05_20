# DFF Master Triple-Comp Workflow v1.5 — Supplement

> What v1.5 adds on top of v1.4 (which is canonically transcribed in `dff-master-method-v1.4.md`).
> Source: `~/.openclaw/workspace/brain/docs/flowcharts/dff-master-triple-comp-v1.5-COMBINED-1page.pdf`
> Transcribed 2026-05-10 from the visual flowchart.

---

## What's new in v1.5

v1.4 was Mineo's deal-flip formula end-to-end. v1.5 adds:

1. **TRIPLE CROSS-VAL** — three parallel tracks reconcile before negotiation:
   - **Track A** — Rylan Loader's LIA Method (Land Insights native comping tool, lower-quartile thesis)
   - **Track B** — Alex Mineo's DFF Method (Zillow-only, multi-builder area-search, the v1.4 you already know)
   - **Track C** — Builder/Buyer Activity Scan (Zillow LLC scan, Redfin LLC cross-witness, Stride buyer cross-check, build permits verification, auto-file builder DB)

2. **NEGOTIATION PASS** — the script flow on the seller call, anchoring with LOW comps only and applying the critical pricing rule (be RIGHT ABOVE lowballers, not at market).

3. **DUAL-MODE DRC** (Disposition Routing Choice) — after contract is signed, route to ONE of two paths:
   - **🟧 BLIND-FLIP** — no buyer found yet. Take the parcel at full DD/45-close terms. Assume capital risk. **Sourcing-side margin floors apply ($5K-$30K).**
   - **🟩 BUILDER-FLIP** — buyer already lined up at contract time. Assignment-fee model. **Only $1K minimum spread required.** No capital risk because builder takes title.

4. **LOI step** — after DRC, formal Letter of Intent with Mineo opener language + adjusted price.

5. **DISPO step** — actual match-and-list or assignment to the builder rolodex.

---

## CRITICAL RULE: Sourcing math ≠ Disposition math

This is the rule Dwight specifically emphasized 2026-05-10. There are TWO different cost models in this system:

### Sourcing-side (`dff-comp.sh math`)

When deciding what to OFFER the seller. Capital is at risk because we may end up holding the contract without a buyer. Use this:

- Standard target_spread = $5K
- Margin floor enforced based on deal value (sub-$30K → $5K, $30-100K → $10K, $100-500K → $15K, $500K+ → $30K)
- Walk if margin doesn't clear floor

### Disposition-side (`dff-comp.sh match-builder`)

When evaluating builder offers AFTER we already have the parcel under contract. **Capital risk already cleared.** Use this:

- Minimum spread = **$1K** (per DFF Offer Math: `spread = $5K (min $1K)`)
- Sourcing-side margin floors do NOT apply here
- Even a $1K assignment fee is profit if no closing costs (we structured the contract with seller-pays-all-closing per DFF Phase 8)

**Worked example:**
- Parcel under contract @ $24,000
- Builder X buy-box matches; willing to pay $25,000
- Spread = $1,000 ≥ $1,000 floor → **ACCEPT**
- Assignment fee = $1,000 to Dranos
- Move to LOI + sign assignment

This is THE rule that lets the system close more deals: don't walk an assignment because the spread is "too small" — if you've already cleared sourcing, $1K is profitable.

### Decision tree

```
Are we trying to BUY a parcel from a seller?
   YES → use `dff-comp.sh math` (sourcing-side). Apply margin floors.
   NO → we already have the parcel under contract.

Are we evaluating a builder's offer to take the assignment?
   YES → use `dff-comp.sh match-builder <contract> <offer> [min_spread=1000]`.
        Margin floors do NOT apply. $1K minimum spread.
```

If you're confused about which side you're on, ask Dwight or refuse the task. Never run sourcing-side math on a disposition decision (you'd reject good builder offers) or vice versa (you'd offer too high to a seller).

---

## Track C — Builder/Buyer Activity Scan (briefly)

This is the third track of the Triple Cross-Val. Aim: find builders ALREADY active in the buy-box's market.

- **Zillow LLC scan** — search Zillow for recent SOLD lots in the area; for each, look up the buyer entity. LLCs that bought multiple lots = active builders.
- **Redfin LLC cross-witness** — same scan on Redfin. Cross-reference with Zillow finds.
- **Stride buyer cross-check** — `stride.sh search-contacts "<llc_name>"` — check if the LLC is already in our CRM as a `builder` tag.
- **Build permits verification** — confirm the LLC actually pulled building permits in the area (county records). This separates flippers from genuine builders.
- **Auto-file builder DB** — log findings to `pending-stride-builders.jsonl` (or `stride.sh create-contact` once Phase 3 write endpoints are confirmed working).

The output of Track C is a roster of builders who are LIKELY to want this parcel. That roster gets matched against the parcel's buy-box criteria (acreage band, county, utility tier).

When `match-builder` returns ACCEPT for one of them, that's the assignment target.

---

## Cross-references

- DFF v1.4 base methodology: `./dff-master-method-v1.4.md`
- LIA Method (Track A): `./comp-workflow-lia-method-v1.1.txt`
- Sourcing-side math tool: `$PROJECT_ROOT/skills/dff-comp/dff-comp.sh math`
- Disposition-side check: `$PROJECT_ROOT/skills/dff-comp/dff-comp.sh match-builder`
- Visual flowchart (no extractable text — view as PNG): `~/.openclaw/workspace/brain/docs/flowcharts/dff-master-triple-comp-v1.5-COMBINED-1page.pdf`
