# Buyer-Builder-Comping — Local Reference Files

These files were ingested 2026-05-09 from OpenClaw's workspace. The Buyer-Builder-Comping agent reads them in-context when working a comp.

## Available locally

| File | Size | What it is |
|---|---|---|
| `comp-workflow-lia-method-v1.1.txt` | 14.5 KB | **Method 1**. The LIA Method — Rylan Loader's Land Insights comping workflow. Built by OpenClaw 2026-05-07. Core thesis: comp at the LOWER QUARTILE, not the average. |
| `dff-master-method-v1.4.md` | new 2026-05-09 | **Method 2**. Alex Meneo's DFF Master Triple Comp v1.4 — full 9-phase deal-flip playbook. Transcribed from Dwight's flowchart on Desktop. Pairs with LIA. |

## Visual-only references (read via the original PDF)

DFF Master Triple Comp v1.5 is a vector flowchart with no extractable text. To view, agents should:

```bash
open /Users/dranosmoltbot/.openclaw/workspace/brain/docs/flowcharts/dff-master-triple-comp-v1.5-1page.pdf
```

OR convert to PNG for inline reading:

```bash
sips -s format png "/Users/dranosmoltbot/.openclaw/workspace/brain/docs/flowcharts/dff-master-triple-comp-v1.5-1page.pdf" --out /tmp/dff-v1.5.png
```

The DFF v1.5 flowchart is paired WITH the LIA method (per the LIA runbook section 0). They run together on every property — LIA uses the Land Insights native tool; DFF Triple Comp adds a multi-builder area-search overlay.

## Other PDFs worth knowing about (in `~/.openclaw/workspace/`)

- `business/runbooks/DFF-MASTER-TRIPLE-COMP-v1.3.pdf` — older runbook of DFF, may have text
- `business/runbooks/DEAL-FLIP-FORMULA-v1.0.pdf` — full DFF runbook (might also have text)
- `business/runbooks/DFF-DOUBLE-COMP-METHODOLOGY-v1.2.pdf` — predecessor to triple comp

If the LIA file alone isn't enough for a given comp, try `pdftotext -layout <pdf> -` on the others to pull what text exists.

## When to consult what

| Situation | First read |
|---|---|
| New comp from scratch | `comp-workflow-lia-method-v1.1.txt` (start to finish) |
| Triple-comp scoring with multiple comps | DFF v1.5 PDF (visual) + LIA runbook |
| Confidence flag (high/medium/low) | LIA runbook section on confidence (search for "confidence") |
| Lucia drift refresher (why no Perplexity, ever) | `~/.claudeclaw/INVARIANTS.md` |
