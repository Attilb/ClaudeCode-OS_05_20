# Land Insights — Browser-Harness Domain Skill

Captures durable knowledge about navigating `https://app.landinsights.co` for The Land Mule's comping workflow. **Pairs with the LIA Method runbook** at `agents/buyer-builder-comping/comp-workflow-lia-method-v1.1.txt`.

Field-tested 2026-05-09 against the live SPA.

---

## Quick summary

- **Browser-only**, **NO public API.** Internal SPA tokens (`app-api.landinsights.co`) rotate without notice — **never reuse a scraped token**.
- **Login**: Google SSO using `retirewithrano@gmail.com` / `DranosMule$1$`. Cookies pre-warmed in Chrome profile `dranos-main` (UUID `12ab8290-8916-4b57-a207-007c68ec1176`) — if you find yourself on a login screen, the session has lapsed. Stop and ask Dwight; do not type credentials from screenshots.
- **`http_get` will not work.** It's a React SPA — content is client-rendered after auth. You MUST use `bh.sh` (which attaches to the user's running Chrome) and let JS execute.

---

## URL patterns

| Page | URL | Use for |
|---|---|---|
| Dashboard / home | `https://app.landinsights.co/home` | Sanity check. DOM exposes `Pro Plan`, credit balance, recent exports, saved markets. |
| Comping tool (specific parcel) | `https://app.landinsights.co/home/comping?apn=<APN>&state=<ST>&county=<County>` | Direct entry into LIA Method Phase 4 (the comp report). State is 2-letter, County is title-case (`Flagler`, not `flagler` or `FL-Flagler`). |

**Verified working URL example:**
```
https://app.landinsights.co/home/comping?apn=07-11-31-7010-00020-0120&state=FL&county=Flagler
```

When Dwight's browser was sitting on this URL, `page_info()` returned title `"Land Insights"` and the comp tool was loaded.

## Reading account state from the dashboard

The home page (`/home`) is the cheapest sanity check. Useful DOM fragments visible in `document.body.innerText` (no auth challenges, just plain text):

```
23,391 credits                                ← credit balance
Pro Plan: Quick Start Tutorials               ← plan tier
How To Export Data
Recent Exports
<county lists, dates>                         ← last export job summaries
Recent Parcel Filters                          ← saved comp filters Dwight has named
Recent Saved Markets
<county names>                                ← markets being monitored
```

Reliable extraction (run with `bh.sh -c`):

```python
print(js("""(() => {
  const txt = document.body ? document.body.innerText : '';
  const lines = txt.split(/\\n/).filter(l => /credit|plan|export|filter|saved|county/i.test(l));
  return lines.slice(0, 50).join('\\n');
})()"""))
```

## Comping a parcel (LIA Method Phase 4 entry)

```python
APN = "07-11-31-7010-00020-0120"
STATE = "FL"
COUNTY = "Flagler"

new_tab(f"https://app.landinsights.co/home/comping?apn={APN}&state={STATE}&county={COUNTY}")
wait_for_load()
print(page_info())
# At this point the comp tool is loaded. Next step: extract the comp grid.
# That extraction is TBD — needs DOM inspection on a live comp run.
```

**TBD (Phase 3 work):** the canonical comp-grid scrape. The LIA Method describes the 8 steps; this skill needs to capture which CSS selectors / data-attributes the comp grid uses, how the lower-quartile pricing is surfaced, and how to read the comp_avg + offer-range fields. **First agent who runs a real comp end-to-end should contribute back here.**

## Address-less parcel workaround (LIA Method Ch 5f)

When a parcel has no street address (raw lot, ag land), use the county appraiser portal NOT Land Insights:

1. Go to `<county> appraiser` (Google: `<county-name> appraiser`)
2. Look up by owner name from Stride
3. Get the parcel ID
4. Click "View Map" on the appraiser site
5. Find nearest house WITH an address
6. Use THAT address on Zillow for the comp

This is intentional — Land Insights' comping tool needs an address-anchor to draw the search circle.

## DO NOT

- **Don't curl `app-api.landinsights.co` with stored tokens.** Per OpenClaw handoff: tokens scraped from the SPA rotate without notice. You'll get 401s and waste a turn diagnosing.
- **Don't substitute Perplexity / generic web search for Land Insights comps.** Lucia drift root cause. The `Comp-Every-Yes Rule` (Inv #6) requires a real Land Insights pull.
- **Don't navigate while Dwight is actively comping.** If `page_info()` shows a `/home/comping?apn=...` URL different from the one you're working on, OR the title indicates a comp tool open, query Dwight first. Sharing the same Chrome means navigation collides.

## Auth wall recovery

If you land on `/login` or see Google SSO challenge:

1. Stop. Don't type credentials from screenshots.
2. Tell Dwight: "Land Insights session lapsed, need a manual re-login." Phone path: he opens Chrome on his Mac, navigates to `app.landinsights.co`, goes through Google SSO once. Cookies refresh.
3. After he confirms, try again from `/home` and verify with `page_info()`.

## Cost model

- LandInsights subscription is monthly flat (Dwight's Pro Plan). Verify exact tier from `/account/billing` if needed for budget modeling.
- Credit balance (visible on `/home`) drains on certain operations — likely skip-trace and bulk exports. Don't burn credits on speculative runs; only run when delegated by Buyer-Builder-Comping for a real lead.
- Browser-Use Cloud charges per browser-session-minute on top of the LandInsights cost — keep sessions short.

## Cross-reference

- LIA Method 8-step runbook: `agents/buyer-builder-comping/comp-workflow-lia-method-v1.1.txt`
- DFF Master Method (uses Land Insights as the comp source for Phase 2 + 4): `agents/buyer-builder-comping/dff-master-method-v1.4.md`
- Lucia drift incident + Comp-Every-Yes Rule: `~/.claudeclaw/INVARIANTS.md` #6

## Market Research Platform (added 2026-05-10)

**URL**: `https://app.landinsights.co/home/market_research`

The Market Research page has an acreage range dropdown (SELECT element), a heatmap dropdown, and a Level toggle (County/ZIP). The county data table is an **AG Grid** instance (`ag-root-wrapper` class).

### Extracting all county data (bypasses virtualization)

The AG Grid row data is accessible via the React fiber at depth ~3 from `.ag-root-wrapper`:

```python
all_data = js("""(() => {
  const gridEl = document.querySelector('.ag-root-wrapper');
  const fiberKey = Object.keys(gridEl).find(k => k.startsWith('__reactFiber'));
  let current = gridEl[fiberKey];
  let depth = 0;
  while (current && depth < 50) {
    if (current.memoizedProps && current.memoizedProps.rowData) {
      return JSON.stringify(current.memoizedProps.rowData);
    }
    current = current.return;
    depth++;
  }
  return '[]';
})()""")
```

Returns 2,997 rows (all US counties) with full market data including: `Active`, `6mo STR`, `1yr STR`, `Gini 6mo`, `Avg DOM 6mo`, `Median Active Price`, `out_of_state`, `Pending STR`, etc.

### Changing bracket and heatmap

```python
# Change acreage bracket to "5 to 10 Acres"
js("""(() => {
  const selects = Array.from(document.querySelectorAll('select'));
  const sel = selects.find(s => Array.from(s.options).some(o => o.text.trim() === '5 to 10 Acres'));
  const opt = Array.from(sel.options).find(o => o.text.trim() === '5 to 10 Acres');
  sel.value = opt.value;  // value = "5 acre-10 acre"
  sel.dispatchEvent(new Event('change', { bubbles: true }));
})()""")
# Allow 3-5 seconds for data to refresh before re-extracting
```

Available bracket values: `"5 acre-10 acre"`, `"10 acre-20 acre"`, `"1 acre-2 acre"`, `"2 acre-5 acre"`, etc.
Heatmap values: `"6mo STR"`, `"Active"`, `"Gini 6mo"`, `"Avg DOM 6mo"`, etc. — match exactly to SELECT options.

### Key data fields in each row

| Field | Description |
|-------|-------------|
| `state` | 2-letter state code |
| `name` | County name |
| `Active` | Active listings in bracket |
| `6mo STR` | 6-month sell-through rate (%) |
| `1yr STR` | 1-year STR |
| `Pending STR` | Pending STR (leading indicator) |
| `Gini 6mo` | Gini index for 6mo (0-100, lower = better for blind offers) |
| `Avg DOM 6mo` | Average days on market (6mo) |
| `Median Active Price` | Median active listing price ($) |
| `out_of_state` | Out-of-state owner count |
| `out_of_county` | Out-of-county owner count |

## Bulk pull (Market Research export)

Field-tested 2026-05-10 against the live SPA. This is the canonical workflow for pulling filtered parcels from Land Insights by county and exporting to CSV. Used by the Monday AM lead campaign and any per-county DFF pull.

### URL

```
https://app.landinsights.co/data#<zoom>/<lat>/<lng>
```

The hash contains map viewport state (`zoom/lat/lng`). The filter sidebar opens automatically on this page, or can be toggled with the **"Filter & Export Parcels"** button (top-left, `lui-button--primary`).

### Page layout

- **Left sidebar**: scrollable filter panel with all filter controls, skip trace options, and the submit button.
- **Right**: Mapbox map. When a county is selected, its boundary renders in magenta.
- **Credits**: displayed as a button near the top of the sidebar (`43,391 credits` style). Read-only.

### Step-by-step click sequence

```
1. Navigate to /data
2. Select county(ies) in the Counties combobox
3. Set acreage range, improvement %, scrubbing toggles, owner filters
4. Choose skip trace type (No Skipping / Standard / Premium)
5. Set Misc Export Options and AI Pricing toggles as needed
6. Click "Filter Parcels" -> triggers server-side filter + export
7. Export appears in Recent Exports on /home with a Download button
```

### County selection (Downshift combobox)

**Type**: `input[role="combobox"]`, placeholder `"Enter county name..."`, Downshift component.
**Behaviour**: type-ahead autocomplete. Matching counties appear in a `role="listbox"` dropdown. Click a result to add it. Multiple counties can be selected.

**Selected counties** render as badge chips (`lui-badge lui-rounded-xl lui-bg-primary-100`) with an X button to remove.

```python
# Select a county by name
js("""(() => {
  const inp = document.querySelector('input[placeholder="Enter county name..."]');
  inp.focus();
  const nativeInputValueSetter = Object.getOwnPropertyDescriptor(
    window.HTMLInputElement.prototype, 'value').set;
  nativeInputValueSetter.call(inp, 'Flagler');
  inp.dispatchEvent(new Event('input', { bubbles: true }));
})()""")
import time; time.sleep(1)
# Then click the matching dropdown item:
js("""(() => {
  const menu = document.querySelector('[role="listbox"]');
  if (!menu) return 'no listbox';
  const items = menu.querySelectorAll('[role="option"]');
  for (const item of items) {
    if (item.innerText.includes('Flagler')) { item.click(); return 'clicked'; }
  }
  return 'not found in list';
})()""")
```

**Remove a county** by clicking the X on the badge chip:
```python
js("""(() => {
  const badges = document.querySelectorAll('.lui-badge');
  for (const b of badges) {
    if (b.innerText.includes('Van Buren')) {
      const xBtn = b.querySelector('button, [role="button"], svg');
      if (xBtn) { xBtn.click(); return 'removed'; }
    }
  }
  return 'badge not found';
})()""")
```

### Filter controls reference

All controls live in collapsible sections in the sidebar. Section headers are buttons (`lui-button--base lui-button--full-width`) that toggle visibility.

#### Location

| Control | Element | ID / Selector | Notes |
|---------|---------|---------------|-------|
| Counties | `input[role="combobox"]` | `placeholder="Enter county name..."` | Downshift, multi-select via chips |
| Subdivision | `input[role="combobox"]` | `placeholder="Enter subdivision name..."` | Downshift |
| Include ZIPs | `input[role="combobox"]` | `placeholder="Search ZIP..."` | Downshift |
| Exclude ZIPs | button | text `"Exclude ZIPs"` | Toggles to show exclude ZIP input |

#### Parcel (collapsible section)

| Control | Element | ID | Default |
|---------|---------|-------|---------|
| Acres From | `input[type=text]` | `#acresFrom` (name `acresFrom`) | empty |
| Acres To | `input[type=text]` | `#acresTo` (name `acresTo`) | empty |
| Max Improvement % | `input[type=text]` | `#improvementPercentage` | empty |
| City Limits | `div[role="combobox"]` | `downshift-:r2p:-toggle-button` | "Include Everything" |
| Zoning Type | `input[role="combobox"]` | `placeholder="Enter zoning type..."` | empty |
| Land Use | `input[role="combobox"]` | `placeholder="Enter land use code..."` | empty |

**Note**: Downshift IDs (`:r2k:`, `:r2p:`, etc.) are React-generated and may change across sessions. Always select by `placeholder` or `role` attributes, not by ID.

#### AI Scrubbing (collapsible section)

| Control | ID | Type | Default |
|---------|-------|------|---------|
| Keep Only Vacant Land (AI) | `#aiVacant` | checkbox | **ON** |
| Remove Bad Slope Land (AI) | `#aiBadSlope` | checkbox | **ON** |
| Remove Land Locked Land (AI) | `#removeLandLockedParcels` | checkbox | **ON** |
| Only Include Land Locked Land (AI) | `#onlyLandLockedParcels` | checkbox | OFF |
| Remove HOA Parcels (AI) | `#excludeHOA` | checkbox | OFF |
| Max Wetland Coverage | `#wetlandsAllowed` | text (%) | empty (no scrub) |
| Max Flood Coverage | `#floodZoneAllowed` | text (%) | empty (no scrub) |
| Road Frontage Min | `#roadFrontageMin` | text (feet) | empty |
| Road Frontage Max | `#roadFrontageMax` | text (feet) | empty |

```python
# Set acreage range for DFF infill (0.10 - 1.0 ac)
js("document.getElementById('acresFrom').value = '0.10'; document.getElementById('acresFrom').dispatchEvent(new Event('input', {bubbles:true}))")
js("document.getElementById('acresTo').value = '1'; document.getElementById('acresTo').dispatchEvent(new Event('input', {bubbles:true}))")

# Toggle a checkbox (e.g., enable Exclude Corporate Owners)
js("""(() => {
  const cb = document.getElementById('excludeCorpOwner');
  if (!cb.checked) cb.click();
})()""")

# Set max wetland coverage to 25%
js("document.getElementById('wetlandsAllowed').value = '25'; document.getElementById('wetlandsAllowed').dispatchEvent(new Event('input', {bubbles:true}))")
```

#### Advanced Scrubbing (collapsible section)

| Control | ID | Notes |
|---------|-------|-------|
| Slope area % threshold | `#slopeAreaPercent` | "Remove properties where X% has slope over 20%" |

#### Owner (collapsible section)

| Control | ID | Type | Default |
|---------|-------|------|---------|
| SellerIQ | `#include_lead_score` | checkbox | OFF (3 credits/record) |
| Deduplicate Owners | `#removeDuplicateParcels` | checkbox | OFF |
| Out of State Owner | `#outOfStateOwner` | checkbox | OFF |
| Out of County Owner | `#outOfCountyOwner` | checkbox | OFF |
| Out of ZIP Owner | `#outOfZipOwner` | checkbox | OFF |
| Exclude Corporate Owners | `#excludeCorpOwner` | checkbox | OFF |
| Only Inter-Family Transfers | `#interFamilyFlag` | checkbox | OFF |
| Owner Is Tax Delinquent | `#isDelinquent` | checkbox | OFF |
| Ownership Length Min (months) | `#minOwnershipLengthInMonths` | text | empty |
| Ownership Length Max (months) | `#maxOwnershipLengthInMonths` | text | empty |
| Include Keywords | `#includeKeywords` | text | empty |
| Exclude Keywords | `#excludeKeywords` | text | empty |

#### County Assessor (collapsible section)

All value filters are From/To pairs: `assessedTotalValue`, `assessedLandValue`, `assessedImprovementValue`, `marketTotalValue`, `marketLandValue`, `marketImprovementValue`. IDs follow pattern `#<name>From` / `#<name>To`.

Also: `#delinquentSinceYearsAgo` (placeholder "5 years").

#### Sale Info (collapsible section)

| Control | ID | Type |
|---------|-------|------|
| Sale Price From/To | `#currentSalePriceMin` / `#currentSalePriceMax` | text |
| Sale Price Type | combobox | `placeholder="Enter sale price type..."` |
| Last Sale Date From/To | `#currentSaleRecordingDateMin` / `#currentSaleRecordingDateMax` | text (year) |
| Seller Name | `#currentSaleSeller1FullNameList` | text |
| Transaction Deed Type | combobox | `placeholder="Enter document type..."` |

#### Open Lien (collapsible section)

| Control | ID | Type |
|---------|-------|------|
| Mortgage Amount From/To | `#concurrentMtg1LoanAmtMin` / `#concurrentMtg1LoanAmtMax` | text |
| Mortgage Recording Date From/To | `#concurrentMtg1RecordingDateMin` / `#concurrentMtg1RecordingDateMax` | text (year) |
| Financing Type | combobox | `placeholder="Enter financing type..."` |
| Mortgage Type | combobox | `placeholder="Enter loan type..."` |
| Interest Rate From/To | `#concurrentMtg1InterestRateMin` / `#concurrentMtg1InterestRateMax` | text |

#### Structure (collapsible section)

| Control | ID | Type |
|---------|-------|------|
| Total Structure Sq Ft Min/Max | `#totalSqFt` (both use same ID, select by placeholder `Min`/`Max`) | text |
| Total Structure Count Min/Max | `#totalStructureCount` (same ID issue) | text |

#### Skip Tracing

Three mutually exclusive buttons (not radio inputs, not checkboxes). Currently selected one has an active-style child element.

| Option | Cost | Default |
|--------|------|---------|
| No Skipping | FREE | **Selected** |
| Standard | 2 Credits / Hit | |
| Premium | 3 Credits / Hit | |

```python
# Select Standard skip tracing
js("""(() => {
  const buttons = Array.from(document.querySelectorAll('button'));
  const btn = buttons.find(b => b.innerText.includes('Standard') && b.innerText.includes('Credit'));
  if (btn) { btn.click(); return 'clicked Standard'; }
  return 'not found';
})()""")
```

#### Misc Export Options (collapsible section)

| Control | ID | Type | Default |
|---------|-------|------|---------|
| Include Parcel KML | `#includeKml` | checkbox | OFF |

#### AI Pricing (collapsible section)

| Control | ID | Type | Default |
|---------|-------|------|---------|
| Include AI Market Value Estimate | `#include_market_value` | checkbox | OFF |

### Saved Filters

The **"Open Saved Filters"** button (`lui-button--inline`) opens a dialog with previously saved filter presets. Known presets (as of 2026-05-10) — **each filter maps to a methodology** (see `agents/METHODOLOGIES.md` for the DFF vs LIA distinction):

| Saved filter | Methodology | Product line | Acreage |
|---|---|---|---|
| `Infill (.15 - 1 Acres)` | **DFF** (Mineo / Deal Flip Formula) | Infill lots → builder buyers | 0.15 – 1 ac |
| `Rural Infill (1 - 5 Acres)` | **DFF** (variant) | Rural infill homesite | 1 – 5 ac |
| `Rural Rec (5+ Acres)` | **LIA** (Sumner / Land Investing Academy) | Rural recreational → individual buyers | 5+ ac |
| `Dranos Bot First Run` | (legacy) | Initial scout filter | n/a |

**Rule:** the methodology determines the filter, not the other way round. If you're running a DFF campaign, you load `Infill (.15 - 1 Acres)`. If you're running an LIA campaign, you load `Rural Rec (5+ Acres)`. Never load the wrong one — the buyer pool and outreach are completely different downstream.

Loading a saved filter populates all sidebar controls with the saved values.

### Triggering the filter + export

Click the **"Filter Parcels"** button at the bottom of the sidebar (`lui-button--primary lui-min-w-40`).

```python
js("""(() => {
  const buttons = Array.from(document.querySelectorAll('button'));
  const btn = buttons.find(b => b.innerText.trim() === 'Filter Parcels' && b.className.includes('lui-button--primary'));
  if (btn) { btn.click(); return 'clicked'; }
  return 'not found';
})()""")
```

**What happens next:** the server filters parcels matching the county + all active filters. The export job runs server-side. Results land in the **Recent Exports** section on `/home`.

### Export results (on /home)

Navigate to `https://app.landinsights.co/home` after the filter completes. Recent exports appear with:

- **Name**: auto-generated from county/state/acreage/date (e.g., `Van Buren AR 10-20ac 2026-03-17`), or a custom name if the user provided one during a multi-county pull.
- **Download button**: `<button>` element (not an `<a>` link). Clicking triggers a client-side download of the CSV.
- **Date**: the export date stamp.

```python
# Check for completed exports on /home
goto_url('https://app.landinsights.co/home')
import time; time.sleep(3); wait_for_load()
exports = js("""(() => {
  const txt = document.body.innerText;
  const idx = txt.indexOf('Recent Exports');
  if (idx < 0) return 'No Recent Exports section';
  return txt.substring(idx, idx + 800);
})()""")
print(exports)
```

### Parcel count preview

**UNKNOWN**: no real-time parcel count indicator was found before clicking "Filter Parcels". The count may appear only AFTER the filter runs, possibly as a toast notification, in-sidebar count, or only in the export filename. Needs verification on next live pull.

### Polygons / Add Zone

The sidebar has a "Polygons" section with an "Add zone" button that allows drawing custom polygon boundaries on the map instead of (or in addition to) selecting by county. Useful for sub-county targeting. Exact DOM selectors TBD (not explored in this scout).

### DFF Infill standard filter recipe (for reference)

Per `dff-research-brain.md`, the standard DFF infill lot pull uses:

```python
# DFF Infill filter settings
js("document.getElementById('acresFrom').value='0.10'; document.getElementById('acresFrom').dispatchEvent(new Event('input',{bubbles:true}))")
js("document.getElementById('acresTo').value='1'; document.getElementById('acresTo').dispatchEvent(new Event('input',{bubbles:true}))")

# AI Scrubbing: aiVacant ON, aiBadSlope ON, removeLandLockedParcels ON (all defaults)
# Owner: outOfStateOwner ON, excludeCorpOwner ON
js("if(!document.getElementById('outOfStateOwner').checked) document.getElementById('outOfStateOwner').click()")
js("if(!document.getElementById('excludeCorpOwner').checked) document.getElementById('excludeCorpOwner').click()")

# Ownership length: 60+ months (5 year hold)
js("document.getElementById('minOwnershipLengthInMonths').value='60'; document.getElementById('minOwnershipLengthInMonths').dispatchEvent(new Event('input',{bubbles:true}))")

# Skip trace: Standard (2 credits/hit)
# AI Market Value: ON
js("if(!document.getElementById('include_market_value').checked) document.getElementById('include_market_value').click()")
```

### DO / DO NOT

- **DO** always set skip trace to "No Skipping" for scout/dry-run pulls. Standard/Premium burns 2-3 credits per hit.
- **DO** check the credit balance before any bulk pull. Credits are visible as a button near the top of the sidebar.
- **DO** verify county selection by checking for the badge chip before clicking "Filter Parcels".
- **DO NOT** click "Filter Parcels" during a scout or documentation run. That triggers a real server-side export.
- **DO NOT** rely on Downshift element IDs (`:r2k:`, `:r2p:`, etc.) across sessions. They are React-generated. Use `placeholder`, `name`, or `role` attributes instead.
- **DO NOT** use `http_get` or `curl` against the LI API. It's a React SPA with rotating internal tokens. Always use `bh.sh`.
