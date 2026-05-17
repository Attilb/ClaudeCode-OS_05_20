# DFF Master Triple Comp v1.4 — Master Method (Alex Meneo)

> Transcribed from the v1.4 1-page flowchart on Dwight's Desktop, 2026-05-09.
> Source chapter refs are Alex Meneo's book — kept verbatim for cross-reference.
> Pairs with the LIA Method (`comp-workflow-lia-method-v1.1.txt`) per the
> Comp-Every-Yes Rule (locked 2026-05-01). **Both methods run on every property.**

---

## Phase 1 — LEAD SOURCES (Ch 3)

- **Zillow FSBO** — for-sale-by-owner
- **Facebook Marketplace** — vacant-land posts
- **Cold-call / SMS** — skip-traced lists via PropStream → SmarterContact
- **Volume rule:** *"100 say no a day — send 2,000 more messages."* (Mineo, Ch 6c)

## Phase 2 — COMP THE SUBJECT (Ch 5a, 5b)

**Source: Zillow ONLY.** No Redfin, no Realtor, no Perplexity. (Lucia drift rule.)

- Filter: **Sold (NOT for sale)**, **Lots/Land**, last **90 days** (or 6mo if thin)
- *"That is the best way and the easiest way to do it."* (Ch 5a)

**Locate subject:**
1. Type address into Zillow, zoom satellite
2. Click **"Remove Boundary"**
3. Draw small circle around subject

**Compute comp_average:**
- Take 5-10 sales in circle → sum / divide → comp_average
- *"Like elementary school — give me the average."*

**OUTLIER REJECTION (apply BEFORE averaging):**
| Pattern | Action |
|---|---|
| Pre-builds ($380K, $595K) | DROP |
| Flukes ($20K when others are $40K) | DROP |
| City-water 2× outliers | KEEP & FLAG |
| Double lots (> 0.48 ac) | DIVIDE BY 2 |

## Phase 3 — PASS GATES (Ch 5c, 5d)

**Kill criteria, NOT adjustments.** A YES on either gate = abandon lead.

```
Land ID → Water layer
       │
       ▼
   WETLANDS present? ──YES──▶ ✗ PASS — abandon lead
       │                        "No buyer wants. It's not a deal." (Ch 5d)
       NO
       │
       ▼
   FLOOD ZONE? ──YES──▶ ✗ PASS — abandon lead
       │
       NO ───▶ proceed
```

## Phase 4 — ADJUSTMENTS + UTILITY CLASSIFICATION (Ch 5c, 5d, 5e)

**Dollar adjustments (subtract from comp_avg):**

| Defect | Adjustment |
|---|---|
| 6 ft slope (dirt fill) | −$15K |
| Seawall (canal) | −$15-20K |
| Missing well | −$15K |
| Missing septic | −$15K |
| Both missing (well + septic) | −$30K |
| Double lot | ×2 value |

**Utility 4-tier classification:**

Search `"<market> utility map"`. Classify the parcel:

| Tier | Service | $ Value (Palm Bay ref, Ch 5e) |
|---|---|---|
| HIGH | City water + city sewer | $60-65K |
| MID | City water + septic only | $50K |
| LOW | Well + septic (raw) | $35K |
| PASS | No service / > 120ft from line | abandon lead |

**Address-less parcel workaround (Ch 5f):**
County appraiser → owner name → parcel ID → click "View Map" → find nearest house with address → look up THAT address on Zillow.

## Phase 5 — OFFER MATH

```
sell_to_price = comp_avg − $1-2K
target_spread = $5K (minimum $1K)
offer_price   = sell_to_price − spread − adjustments
```

**Worked example:** comp_avg = $30K → sell_to_price = $28K → offer_price = $23-25K.

## Phase 6 — THE SELLER CALL (Ch 6, 6a)

### Ethics positioning (Ch 6 intro)
*"I am a land acquisitions company. I bring lots to my builders / investors. My fee is between me and them."*
**NEVER lie about being end buyer.**

### Standard opener (Ch 6a, verbatim)
*"I know you get offered all the time. I do not want to waste your time. I pay well. I pay market value."*

### Builder framing (Ch 6a)
*"I make my money by putting a house on this lot. We have the same end goal — you want to sell, I want to buy."*

### Closing-cost reframe (Ch 6a)
*"$100K market sale = $92-93K walked. I cover ALL closing costs. No realtor. No doc stamps. You walk with the full amount."*

## Phase 7 — PRICE OBJECTION (Ch 6c) — show LOW comps only

⚠️ **CRITICAL pricing rule (Ch 6c):**
*"You need to make $5K per deal. Don't offer too high. Be RIGHT ABOVE the lowballers ($16-17K), not at market. Offering near market RAISES the value in their mind."*

### "Higher offer" rebuttal (Ch 6a)
*"Those are land flippers. No clue what they're doing. I'm pretty sure I've had this lot sent to me a hundred times."*

### Anchor with LOW comps only (when seller says "I had higher offers")
*"There's just no lots selling for $30K. The area's been built out, it's saturated. You honestly missed the high point."*

### "I have no problem paying top dollar"
*"Top dollar here is $23-25K. On-market listings at that price sit 6 months."*

### Off-market reframe
*"No realtor headache. No listing wait. No closing costs. Smooth, fast close."*

## Phase 8 — TERMS DISCUSSION (Ch 6b live, 6d) — when seller agrees

### 30-day due diligence + 45-day close
*"Survey is fast. Env report from third party takes 25-30 days. If it comes back faster, we close faster."*

### Why 45 not 30
*"Most buyers need 30-35 days to close. So you have 7-10 days to sell your contract."*

### Closing terms script (Ch 6d)
*"Buyer pays all title costs. Seller pays prorated taxes only (usually a couple bucks)."*

## Phase 9 — CONTRACT · DUE DILIGENCE · SELL · CLOSE (Ch 4)

```
1. Send PSA + assignment language        ← Stride / DocuSign
       │
       ▼
2. 30-day due diligence
   • Order survey (day 1-2)
   • Order env report (day 1-7)
   • Re-verify Land ID flags
       │
       ▼
3. Day 7-25: market contract to buyer rolodex / builders   ← STRIDE BUILDERS PIPELINE
       │
       ▼
4. Sign assignment of contract at $X assignment fee
       │
       ▼
5. Title closes at day 45
   seller paid · wholesaler paid · buyer gets recorded deed
```

---

## How this method links to the rest of the system

- **Phase 2 (COMP THE SUBJECT)** is where the Browser-Harness skill (`bh.sh`) navigates Zillow.
- **Phase 4 (UTILITY CLASSIFICATION)** is where the agent searches `<market> utility map` via web tools — but ONLY through Browser-Harness, never Perplexity (Lucia drift root cause).
- **Phase 9 step 3 (market contract to buyer rolodex / builders)** is where Stride CRM gets written: each identified builder either has a contact created (with `builder` + `<county>` + `<buy-box>` tags) or, if the contact already exists, gets a new note + tag added pointing at this parcel.
- **All math** lands in `hive_mind` as `comp_run` actions with the comp_avg, adjustments, sell_to_price, and offer_price encoded in the summary so OpenClaw spine.db sees it via the bridge.

## Pairing with the LIA Method

Run **both** on every property. Don't substitute.

- **LIA Method** uses Land Insights' native comping tool (lower-quartile thesis, see `comp-workflow-lia-method-v1.1.txt`). Authoritative for raw $/acre.
- **DFF Master Method** (this doc) is the operating playbook for moving the parcel through to closed deal — comp + offer math + seller call + contract.

When the two methods disagree on offer price: the LOWER of the two wins (more conservative). Log the conflict to `hive_mind` with action `method_conflict` and the two values in the summary.

## Source

- Visual flowchart: `~/Desktop/dff-master-triple-comp-v1.4-1page.pdf` and `~/Desktop/DFF Flowchart.png`
- Book reference: Alex Meneo's Deal Flip Formula chapters 3, 4, 5a-f, 6, 6a-d
