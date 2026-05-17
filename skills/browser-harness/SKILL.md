---
name: browser-harness
description: Direct browser control via the upstream browser-harness CLI, attached to the user's running Chrome on port 9222. Use for any task that needs a real browser — Land Insights comps, Zillow scraping, Lovable dashboard, anything behind Google SSO. Wraps env-var setup and PATH resolution so agents only have to write the Python task body.
allowed-tools: Bash($(git rev-parse --show-toplevel)/skills/browser-harness/bh.sh:*)
---

# Browser-Harness Skill

## What this is

A thin wrapper around the upstream `browser-harness` CLI (installed at `~/.local/bin/browser-harness` by `uv tool install`). The wrapper at `skills/browser-harness/bh.sh`:

1. Adds `~/.local/bin` to PATH so `browser-harness` resolves
2. Auto-discovers the chrome-debug WebSocket URL from `127.0.0.1:9222`
3. Sets `BU_NAME=dranos-os` so we have a daemon session distinct from OpenClaw's `dranos-default` (both see the same Chrome — different daemon processes, shared browser)
4. Passes args through unchanged

The actual upstream skill — with full helper docs, domain-skills, interaction-skills — lives at `~/.openclaw/workspace/experiments/browser-harness/SKILL.md`. **Read it before writing complex tasks.** The list of pre-imported helpers (`new_tab`, `goto_url`, `wait_for_load`, `page_info`, `capture_screenshot`, `click_at_xy`, `js`, `http_get`, `cdp`, etc.) is all there.

## Who uses it

- **Buyer-Builder-Comping** (canonical user) — every comp goes through here per the LIA Method runbook (`~/.openclaw/workspace/business/runbooks/COMP-WORKFLOW-LIA-METHOD-v1.1.pdf`). Land Insights has no public API; this is the only path.
- **Research** — Land Insights parcel lookups, web research with source verification.
- **Comms** — only when an SMS/email needs to scrape a portal Stride doesn't expose.

## Invocation pattern

```bash
PR=$(git rev-parse --show-toplevel)
"$PR/skills/browser-harness/bh.sh" -c "print(page_info())"
```

For multi-line tasks, use a temp file or a heredoc into `-c`:

```bash
"$PR/skills/browser-harness/bh.sh" -c "$(cat <<'PY'
new_tab("https://app.landinsights.co/home/comping?apn=12345&state=FL&county=Flagler")
wait_for_load()
print(page_info())
print(js("document.title"))
PY
)"
```

## Pre-existing domain skills

Browser-harness ships with site-specific knowledge in two locations:

**Upstream (read-only reference):** `~/.openclaw/workspace/experiments/browser-harness/domain-skills/`
- **`zillow/`** — Zillow scraping patterns. Use this when the LIA Method falls back to Zillow comps for the secondary comp track.

**Land Mule local (`./domains/`):** Dranos-OS-specific site knowledge.
- **`landinsights.md`** — Land Insights navigation, URL patterns, dashboard scrape, comping tool entry, auth wall recovery, address-less parcel workaround. Pairs with `agents/buyer-builder-comping/comp-workflow-lia-method-v1.1.txt`. Read this BEFORE the first comp run on any new property.

When you figure out non-obvious things during a real comp run, contribute back to `./domains/landinsights.md` per the upstream "Always contribute back" rule. The skill gets sharper only because agents file what they learn.

## Sessions and Chrome state

- All `bh.sh` calls connect to the SAME Chrome instance (the one with chrome-debug on 9222). Cookies, login state, and open tabs are shared.
- `BU_NAME` selects which daemon Python process you talk to — daemons are isolated from each other but share the underlying browser.
- Default `BU_NAME=dranos-os`. Override with `BU_NAME=foo bh.sh -c "..."` if you need a separate daemon (e.g. parallel comp tasks).

## Auth state Dwight has pre-warmed

Per the handoff:
- Google SSO via `retirewithrano@gmail.com` is already authenticated for Land Insights, Lovable, and most Google-tier services.
- Browser-Use Cloud profile UUID: `12ab8290-8916-4b57-a207-007c68ec1176` (`dranos-main`) — for headless / parallel runs.
- Local profile cookies live in the Chrome user-data-dir at `~/.dranos-chrome-profile` (or wherever chrome-debug is running from — check the running Chrome's `--user-data-dir` flag).

If a task hits an auth wall: stop and ask Dwight. Never type credentials from screenshots (per upstream skill rule).

## Land Insights workflow stub (Phase 3 build)

Until the full LIA Method tool is wired, comp tasks look like:

```bash
APN="07-11-31-7010-00020-0120"
STATE="FL"
COUNTY="Flagler"

PR=$(git rev-parse --show-toplevel)
"$PR/skills/browser-harness/bh.sh" -c "$(cat <<PY
new_tab("https://app.landinsights.co/home/comping?apn=$APN&state=$STATE&county=$COUNTY")
wait_for_load()
print(page_info())
# TODO Phase 3: extract comp grid via js() or capture_screenshot + read
PY
)"
```

Phase 3's "workflow as TOOL" enforcement layer (per `~/.claudeclaw/INVARIANTS.md`) will turn this into a structured comp tool that:
1. Scrapes the comp grid JSON
2. Validates against DFF v1.5 rules
3. Returns a normalized `{apn, comps[], triple_comp_value, confidence}` object
4. Refuses to return until Land Insights actually responded

For now, agents can read the current page for sanity checks and one-off tasks, but should NOT pretend they ran a real comp without Phase 3 enforcement in place.

## Invariants this skill respects

- **Inv #6 Comp-Every-Yes** — this skill is the *only* path for comps. No Perplexity, no Zestimate-only.
- **Inv #8 permanent-fix** — wrapper handles PATH + WS_URL properly; no session-hijack hacks.

See `~/.claudeclaw/INVARIANTS.md`.
