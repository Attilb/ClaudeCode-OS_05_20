# Lead Pipeline — Land Insights → Stride

End-to-end pipeline for ingesting bulk Land Insights exports into Stride CRM with deduplication, formatting, and rate-limited upload.

## Files

| File | Role |
|---|---|
| `run.sh` | Orchestrator. Run this. |
| `dedupe-vs-stride.sh` | Step 1. Drop rows whose APN already exists in Stride. |
| `format-for-stride.sh` | Step 2. Convert deduped CSV → JSONL of Stride POST payloads. |
| `bulk-create-stride.sh` | Step 3. Read JSONL, POST each contact, rate-limited. |
| `field-map.json` | Stride custom-field ID reference (which IDs are APN, county, etc.). |

## Quick start

```bash
# Dry-run end-to-end (no writes):
~/dranos-os/scripts/lead-pipeline/run.sh ~/Downloads/dff-leads-2026-05-10.csv --dry-run

# Real run:
~/dranos-os/scripts/lead-pipeline/run.sh ~/Downloads/dff-leads-2026-05-10.csv --batch-tag dff-batch-2026-05-10
```

## Expected input CSV columns

The pipeline does fuzzy column-name matching — these are the canonical names but variants like "Owner Name" / "OwnerFullName" / "ParcelNumber" all work:

| Required | Friendly | Aliases recognized |
|---|---|---|
| ✅ | `APN` | `ParcelNumber` |
| | `Owner First Name` | `FirstName` |
| | `Owner Last Name` | `LastName` |
| | `Owner Full Name` | `OwnerName`, `FullName` |
| | `Mailing Address` | `MailAddress` |
| | `Mailing City/State/Zip` | `Mail{City,State,Zip}` |
| | `Property Address/City/State/Zip` | `Prop{Address,City,State,Zip}` |
| | `County` | — |
| | `Acreage` | `Acres` |
| | `Phone`, `Phone 2`, `Email` | — |

**Only APN is required.** Rows without it are dropped with a stderr warning. Rows missing owner names get a placeholder (`Unknown Owner-<APN>`).

## What each step does

### Step 1 — `dedupe-vs-stride.sh`

Pulls all Stride APNs into a local cache (`store/stride-apns.cache`, refreshes every 1h), then filters input rows whose APN matches.

- Uses `/contacts/search` with cursor-based `searchAfter` pagination → covers ALL contacts (the older `/contacts/?page=N` path caps at 10K).
- Cache invalidates after `CACHE_TTL_SECONDS` (default 3600) or when manually deleted (`rm store/stride-apns.cache`).
- Empty-APN rows are kept (not dropped) since we can't dedup without a key.

**Time:** ~60-90s for full Stride pull (13K contacts), then near-instant per-row lookup.

### Step 2 — `format-for-stride.sh`

Converts each deduped CSV row to a Stride POST `/contacts/` payload (one JSON object per line in JSONL output).

- Auto-tags every contact with `created-by-dranos-os`, `incoming-lead`, and the `--batch-tag` value (e.g. `dff-batch-2026-05-10`).
- Maps property data (APN, county, state, acreage, property address/city/zip) into custom fields per `field-map.json`.
- Mailing address goes on the contact's standard `address1/city/state/postalCode` fields.

**Time:** sub-second for 1000 rows (pure awk, no API calls).

### Step 3 — `bulk-create-stride.sh`

Reads the JSONL, POSTs each contact to `/contacts/`. Tracks `created`, `skipped` (duplicates Stride detected post-hoc), `failed`.

- **Rate-limited:** 0.12s between calls (~8 req/s, safely under Stride's 100 req/10s burst limit) + 2s pause every 100 requests.
- **Idempotent on duplicates:** if Stride detects an existing contact during the POST, marks as `skipped` (not failed).
- **Auto-retry on 429:** backs off 30s, retries once.
- **Failure log:** any row that errors is appended to `store/lead-pipeline-failed-<timestamp>.jsonl` for manual review.
- **Killswitch-gated** (live writes only — `--dry-run` bypasses).

**Time:** ~120s per 1000 leads (~8 req/s).

## Hive Mind logging

Every pipeline run logs an entry as Research's `lead_pipeline_run` action:

```
DFF lead pipeline batch=dff-batch-2026-05-10:
  input=1000 → deduped=847 (dropped 153) → created=842, skipped=3, failed=2.
```

Visible in `/standup` and bridges to OpenClaw spine.db within 60s.

## Skip-tracing

This pipeline does NOT skip-trace. Two paths:

1. **Skip-trace BEFORE the pipeline** — Land Insights has built-in skip-trace ($0.10-0.50/record). Export with phones/emails populated, then run the pipeline.
2. **Skip-trace AFTER the pipeline** — leads land in Stride without phones, run a separate skip-trace pass that updates each contact's phone field. Build a `skip-trace-batch.sh` script when this is the workflow you want.

For tonight's first run: option 1 (Land Insights does the skip-trace before export).

## Production checklist

Before running on real 1000-lead batches:

1. ✅ Dedupe cache fresh (`rm store/stride-apns.cache` if Stride was modified outside this pipeline)
2. ✅ Killswitch OFF (or run with `--dry-run` first)
3. ✅ Land Insights export has APN column populated (without it, the pipeline can't dedup)
4. ✅ Reserve ~5 min runtime for 1000 leads (60s dedup + 120s bulk-create + buffer)
5. ✅ Watch the run live via stderr (`tail -f` the work_dir log)

## Known limitations / TODOs

- **No skip-trace integration yet.** Manual via Land Insights for now.
- **Custom fields below APN/county/state/acreage are not auto-populated.** RefCode, comp value, offer ratio, sell-to-price, etc. — those get populated later in the comping/offer flow, not at lead intake.
- **Owner name parsing is naïve** (splits "John Q Smith" → first="John", last="Smith", drops the middle). Fine for 95% of cases.
- **No rollback on partial failure.** If 50/100 contacts succeed and 50 fail, the 50 successful ones stay created. The failed payloads are logged for retry.
