#!/usr/bin/env bash
# spar-codex.sh — run `codex exec` (or `codex exec resume`) with spar's model
# settings, passing every other argument through unchanged.
#
#   SPAR_MODEL   Codex model to use (default: Codex's own configured default)
#   SPAR_EFFORT  reasoning effort: none|minimal|low|medium|high|xhigh (default: high)
set -euo pipefail

command_args=(codex exec)
if [ "${1:-}" = resume ]; then
  command_args+=(resume)
  shift
fi

model_args=()
[ -n "${SPAR_MODEL:-}" ] && model_args=(-m "$SPAR_MODEL")

effort=${SPAR_EFFORT:-high}
case "$effort" in
  none|minimal|low|medium|high|xhigh) ;;
  *) echo "spar-codex: SPAR_EFFORT=$effort is not one of none|minimal|low|medium|high|xhigh; using high" >&2
     effort=high ;;
esac

exec "${command_args[@]}" ${model_args+"${model_args[@]}"} -c "model_reasoning_effort=\"$effort\"" "$@"
