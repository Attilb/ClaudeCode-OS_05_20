# AI-9170 — Codex CLI inside Claude on the VPS

## Short answer

Yes. Codex CLI is already installed on the agency VPS and can be launched from the same SSH/VPS environment where Claude Code and the fleet skills operate.

Verified on the VPS:

- `codex --version` → `codex-cli 0.130.0`
- `claude --version` → `2.1.143 (Claude Code)`
- Workspace root → `/opt/agency-workspace`

This means Codex Desktop does **not** need to mount or sync every repo locally just to work on VPS-hosted code. The safer workaround is to keep repos on the VPS, SSH into the VPS, and launch Codex CLI from the target repo when Codex is the preferred editing/review model.

## Recommended workflow

1. SSH into the VPS using the existing host alias:

   ```bash
   ssh agency-vps
   ```

2. Move into the target repo:

   ```bash
   cd /opt/agency-workspace/<repo>
   ```

3. Confirm repo-local instructions are present:

   ```bash
   test -f CLAUDE.md && sed -n 1,80p CLAUDE.md
   ```

4. Launch Codex CLI from that repo:

   ```bash
   codex
   ```

5. Keep the usual fleet rules intact:

   - work on a Linear issue branch, never directly on `main`
   - reference the issue ID in branch names and commits
   - use PR/auto-merge flow for shared repos
   - keep secrets on the VPS/1Password path, never in prompts or commits

## Why this is better than local repo mirroring

- Avoids copying large/many repos to the Mac just for Codex Desktop access.
- Preserves VPS-only tools, env vars, node versions, test databases, and deployment credentials.
- Keeps Claude/OpenClaw skills and delegation conventions available through existing repo files (`CLAUDE.md`, `skills/`, `.fleet-config/`, and workspace conventions).
- Reduces risk of local/VPS drift when multiple agents are active.

## Thin wrapper

Use `scripts/codex-vps-workaround.sh` from this repo to validate the environment and print the exact command sequence for a target repo:

```bash
./scripts/codex-vps-workaround.sh /opt/agency-workspace/claudeclaw-os
```

The wrapper intentionally does not start an interactive Codex session automatically; it prints the command so overnight/non-interactive agents do not hang in a TTY.
