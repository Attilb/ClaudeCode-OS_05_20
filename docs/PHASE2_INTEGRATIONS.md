# Phase 2 Integration Credentials & Details

Each shipped system listed in the v1.3 flowchart needs API access wired into Dranos OS as either an MCP server, a Claude skill, or a thin shell wrapper. Below is what I (Claude / Dranos OS) need from Dwight per system. Fill in inline. Once a section is complete, I can wire that integration in roughly 30-90 min of focused work.

Priority order (recommend wiring top-to-bottom — each builds on the prior):

---

## 1. Stride CRM ⭐ (HIGHEST — central nervous system)

The 5,949 contacts + buy boxes + match logging makes this the highest-value first integration. Every other agent will eventually call Stride.

- [ ] **Base URL** of the Stride API: `_______________`
- [ ] **PIT token** location: paste here OR confirm it lives in a file path (e.g. `~/.config/stride/token`): `_______________`
- [ ] **Auth header format**: e.g. `Authorization: Bearer <token>` or `X-PIT-Token: <token>`: `_______________`
- [ ] **Sample working request** (any read-only endpoint — list contacts, get one contact, list buy-boxes). Paste a curl command that you know works:
  ```
  curl ...
  ```
- [ ] **Critical endpoints** I need to know about, in priority order:
  - List buy boxes: `_______________`
  - Get contact by ID: `_______________`
  - Create activity / log entry on a contact: `_______________`
  - Search contacts by criteria: `_______________`
- [ ] **Rate limits** (requests/min, requests/day): `_______________`
- [ ] **Webhook capability** — does Stride push events to us, or do we always pull?: `_______________`

---

## 2. Land Insights ⭐ (HIGHEST — drives Monday AM pull cron)

Research agent's flagship cron + Buyer-Builder-Comping inputs depend on this.

- [ ] **Base URL**: `_______________`
- [ ] **API key / auth**: `_______________`
- [ ] **Sample working request** (query a known APN):
  ```
  curl ...
  ```
- [ ] **Critical endpoints**:
  - Parcel lookup by APN: `_______________`
  - Comps for a parcel: `_______________`
  - Skip trace for an owner: `_______________`
  - Buy-box matching parcels in last N days: `_______________`
- [ ] **Cost per call** (skip trace etc. usually charged): `_______________`

---

## 3. Browser-Harness (chrome-debug, vault, OTP)

Where does this live (process name, port, repo path)? Comping work and Land Insights fallbacks need it.

- [ ] **How to invoke** (CLI command, MCP server, HTTP endpoint?): `_______________`
- [ ] **Vault format** — where credentials/cookies are stored: `_______________`
- [ ] **OTP capture** — how does the harness deliver an OTP code (file, stdin, push)?: `_______________`
- [ ] **Sample task**: a working command/script that scrapes one Zillow comp end-to-end:
  ```
  ...
  ```

---

## 4. VAPI (24 voice agents)

Comms agent dispatches calls; Content agent owns the prompts.

- [ ] **VAPI API key**: `_______________`
- [ ] **Assistant IDs** for the 4 gold-standard agents: `_______________`
- [ ] **Default phone number ID** for outbound dials: `_______________`
- [ ] **Webhook URL** Dranos should expose for call-end events (optional — needs a Cloudflare tunnel): `_______________`
- [ ] **Sample successful dial** (curl):
  ```
  curl ...
  ```

---

## 5. Railway / SMS Dialer (Maya classifier)

- [ ] **Railway service URL** (e.g. `https://landmule-sms.up.railway.app`): `_______________`
- [ ] **Auth** for the dialer API: `_______________`
- [ ] **Maya classifier endpoint** — does Dranos hit Maya directly, or does the dialer always run Maya internally?: `_______________`
- [ ] **2-gate idempotency check** — is this enforced server-side already, or does Dranos need to enforce it client-side?: `_______________`
- [ ] **Sample SMS dispatch** (curl):
  ```
  curl ...
  ```

---

## 6. Lovable (apps, websites, marketing)

Phase 2 includes Mission Control v2 which is a Lovable surface.

- [ ] **Existing Lovable projects** for Land Mule (URLs / project IDs): `_______________`
- [ ] **Mission Control v2** — does the Lovable project for it exist yet, or do we build it fresh?: `_______________`
- [ ] **Cloudflare tunnel** — is `~/.cloudflared/config.yml` already set up?: `_______________`
- [ ] **API access** — does Lovable expose a programmatic deploy/edit API, or is everything via the Lovable UI?: `_______________`

---

## 7. ElevenLabs (Scottish voice)

Quick to wire once we have the IDs.

- [ ] **API key**: `_______________`
- [ ] **Voice ID** for the Scottish Dranos voice (looks like `21m00Tcm4TlvDq8ikWAM`): `_______________`
- [ ] **Voice name** (so we know what to call it in logs): `_______________`

---

## Once filled in

Hand this back to me. For each section that's complete, I'll:

1. Build a Claude skill (in `~/.claude/skills/<system-name>/`) OR a thin MCP server wrapper (in `dranos-os/skills/<system-name>/`) — whichever fits the system
2. Wire it into the relevant sub-agent's CLAUDE.md (e.g. Stride lookup tool added to Comms + Buyer-Builder-Comping)
3. Add a smoke-test command (e.g. `npm run test:stride`) that hits one safe read-only endpoint
4. Log the integration as `live` in `docs/INTEGRATIONS_STATUS.md`

We will not wire integrations whose credentials are still blank. They stay stubbed and Dranos will say "that integration isn't live yet, queueing as a Phase 2 TODO."
