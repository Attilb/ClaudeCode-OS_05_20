#!/usr/bin/env bash
set -euo pipefail

repo_path="${1:-$(pwd)}"

if [[ ! -d "$repo_path" ]]; then
  echo "Repo path does not exist: $repo_path" >&2
  exit 1
fi

if ! command -v codex >/dev/null 2>&1; then
  echo "codex CLI is not installed or not on PATH" >&2
  exit 2
fi

if ! command -v claude >/dev/null 2>&1; then
  echo "claude CLI is not installed or not on PATH" >&2
  exit 3
fi

cd "$repo_path"

echo "Codex CLI: $(codex --version 2>/dev/null || echo installed)"
echo "Claude CLI: $(claude --version 2>/dev/null || echo installed)"
echo "Repo: $(pwd)"

if [[ -f CLAUDE.md ]]; then
  echo "Repo instructions: CLAUDE.md present"
else
  echo "Repo instructions: CLAUDE.md not found — check project docs before launching Codex"
fi

cat <<MSG

Recommended interactive command:
  cd $(pwd) && codex

Run that inside an SSH session to agency-vps. Keep Linear branch/PR rules active.
MSG
