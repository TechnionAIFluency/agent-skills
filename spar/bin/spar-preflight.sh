#!/usr/bin/env bash
# spar-preflight.sh — check what /spar needs before a round runs.
#
# Prints one word and exits with its code:
#   READY      0  codex is installed and signed in, python3 is present
#   NO_CODEX   1  the `codex` command is not on PATH
#   NO_AUTH    2  no Codex sign-in found (no auth file, no API key variable)
#   NO_PYTHON  3  python3 is missing (needed to read Codex's JSON output)
#
# It reads only whether a key variable is set, never its value.
set -uo pipefail

command -v codex >/dev/null 2>&1 || { echo NO_CODEX; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo NO_PYTHON; exit 3; }

codex_home=${CODEX_HOME:-$HOME/.codex}
# A key that is only whitespace counts as absent.
k1=$(printf '%s' "${CODEX_API_KEY:-}" | tr -d '[:space:]')
k2=$(printf '%s' "${OPENAI_API_KEY:-}" | tr -d '[:space:]')
if [ -n "$k1" ] || [ -n "$k2" ] || [ -f "$codex_home/auth.json" ]; then
  echo READY
  exit 0
fi
echo NO_AUTH
exit 2
