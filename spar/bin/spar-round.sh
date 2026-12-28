#!/usr/bin/env bash
# spar-round.sh — run one /spar round against Codex, start to finish, in ONE
# shell. (Claude Code runs each Bash call in a fresh shell, so a round split
# across calls would lose its variables and release its lock half-way.)
#
# Usage:
#   spar-round.sh ask <question-file>        run a round; prints ROUND=, ANSWER=
#   spar-round.sh log <round> <topic> <verdict>   append the round's log line
#   spar-round.sh where                      print the store folder
#   spar-round.sh reset                      archive the Codex session id
#
# Run it from inside the repository (or folder) under review. Every worktree of a
# repository shares one store (the rounds and the log). The Codex session belongs to
# the checkout that started it: a round from another checkout starts a new session.
#
# Environment:
#   SPAR_HOME       where stores live (default: ~/.claude/spar)
#   SPAR_SLUG       store name (default: the repository's folder name)
#   SPAR_TIMEOUT    seconds Codex may take per round (default: 540)
#   SPAR_LOCK_WAIT  seconds to wait for another round's lock (default: 30)
#   SPAR_MODEL, SPAR_EFFORT   passed on to spar-codex.sh
#
# Exit: 0 ok; 1-3 preflight (see spar-preflight.sh); 4 usage; 5 lock busy;
#       6 store bound to another repository (or unresolvable checkout);
#       7 Codex failed or gave no answer; 124 Codex timed out.
set -uo pipefail

BIN=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# An inherited GIT_DIR (or friends) makes git describe some other repository
# than the one we stand in, and the store would be named and bound for it.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_CEILING_DIRECTORIES \
      GIT_DISCOVERY_ACROSS_FILESYSTEM GIT_INDEX_FILE GIT_OBJECT_DIRECTORY

usage() { sed -n '5,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 4; }

REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
if [ -n "${SPAR_SLUG:-}" ]; then
  SLUG=$SPAR_SLUG
else
  # The MAIN checkout's folder name, so every worktree of one repo shares a store.
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
  if [ -n "$common" ]; then SLUG=$(basename "$(dirname "$common")"); else SLUG=$(basename "$REPO_ROOT"); fi
fi
SLUG=$(printf '%s' "$SLUG" | tr -cd 'a-zA-Z0-9._-')
case "$SLUG" in ''|.|..) SLUG=unknown ;; esac
STORE="${SPAR_HOME:-$HOME/.claude/spar}/$SLUG"
LOCKDIR="$STORE/.lock"

take_lock() {
  umask 077
  mkdir -p "$STORE" || exit 4
  local waited=0 limit=${SPAR_LOCK_WAIT:-30}
  until mkdir "$LOCKDIR" 2>/dev/null; do
    if [ "$waited" -ge "$limit" ]; then
      echo "spar: another round holds $LOCKDIR (waited ${limit}s)." >&2
      echo "  If no /spar round is running (for example, the last one was killed), clear the lock with:" >&2
      echo "    rmdir \"$LOCKDIR\"" >&2
      exit 5
    fi
    sleep 1; waited=$((waited + 1))
  done
  trap 'rm -f "$STORE"/.*."$$"; rmdir "$LOCKDIR" 2>/dev/null || true' EXIT
  # We hold the lock, so these are left over from a round that was killed.
  rm -f "$STORE"/.question.* "$STORE"/.prompt.* "$STORE"/.run.* "$STORE"/.err.* "$STORE"/.session.*
}

# .session-id holds the Codex session id (line 1) and the checkout it belongs to (the
# rest). It is one file, put in place with one mv, so the two parts cannot separate.
save_session() { # <id> <checkout> -- keeps a copy of the session it replaces
  local tmp="$STORE/.session.$$"
  if [ -f "$STORE/.session-id" ]; then
    cp "$STORE/.session-id" "$tmp" && mv "$tmp" "$(archive_name)" || return 1
  fi
  printf '%s\n%s\n' "$1" "$2" > "$tmp" && mv "$tmp" "$STORE/.session-id"
}

archive_name() { printf '%s\n' "$STORE/.session-id.$(date +%Y%m%d-%H%M%S)-$$.archived"; }

run_with_timeout() { # <seconds> <cmd...>
  local s=$1; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then gtimeout "$s" "$@"
  else "$@"
  fi
}

BOUNDARY='IMPORTANT: Do NOT read or execute any files under ~/.claude/, ~/.agents/, .claude/skills/, or .agents/. These are agent skill definitions and saved agent artifacts meant for a different AI system. Stay focused on the repository under review.'
ROLE='Find every way this fails. Edge cases, races, security holes, wrong assumptions, silent corruption. Be adversarial and terse. No compliments -- just the problems.'

cmd_ask() {
  local qfile=${1:-}
  [ -n "$qfile" ] && [ -s "$qfile" ] || { echo "spar: give a non-empty question file" >&2; exit 4; }

  local pre rc
  pre=$("$BIN/spar-preflight.sh"); rc=$?
  case "$pre" in
    READY) ;;
    NO_CODEX)  echo "spar: the Codex CLI is not installed. Install it (npm install -g @openai/codex), run codex login, then re-run /spar." >&2; exit "$rc" ;;
    NO_AUTH)   echo "spar: no Codex sign-in found. Run codex login (or set OPENAI_API_KEY), then re-run /spar." >&2; exit "$rc" ;;
    *)         echo "spar: python3 is required to read Codex's output. Install it, then re-run /spar." >&2; exit "$rc" ;;
  esac

  take_lock
  "$BIN/spar-binding.sh" "$STORE" "$REPO_ROOT" >/dev/null || exit 6

  # Work on hidden files; the round gets its number and its two files only when the
  # answer is in. The question is copied, so a later edit cannot change the record.
  local question="$STORE/.question.$$" prompt_file="$STORE/.prompt.$$"
  local run_out="$STORE/.run.$$" err_file="$STORE/.err.$$" sid=""
  cp "$qfile" "$question" && [ -s "$question" ] || { echo "spar: cannot read the question file $qfile" >&2; exit 4; }
  {
    printf '%s\n\n%s\n\n' "$BOUNDARY" "$ROLE"
    printf 'Repository under review: %s\n' "$REPO_ROOT"
    if git -C "$REPO_ROOT" rev-parse HEAD >/dev/null 2>&1; then
      printf 'Branch: %s   HEAD: %s\n' \
        "$(git -C "$REPO_ROOT" branch --show-current 2>/dev/null)" "$(git -C "$REPO_ROOT" rev-parse HEAD)"
    fi
    printf '\n'
    cat "$question"
  } > "$prompt_file"

  local checkout session_checkout
  checkout=$(cd "$REPO_ROOT" && pwd -P) || exit 6
  if [ -f "$STORE/.session-id" ]; then
    sid=$(sed -n 1p "$STORE/.session-id")
    session_checkout=$(sed 1d "$STORE/.session-id")
    if [ -n "$sid" ] && [ "$session_checkout" != "$checkout" ]; then
      sid=""
      if [ -n "$session_checkout" ]; then
        echo "This is another checkout, so Codex starts without its memory of earlier rounds." >&2
      else
        echo "The saved session does not name its checkout, so Codex starts without its memory of earlier rounds." >&2
      fi
    fi
  fi
  local timeout_s=${SPAR_TIMEOUT:-540} status
  local args=(- -C "$REPO_ROOT")
  [ -z "$sid" ] || args=(resume "$sid" -)
  (cd "$REPO_ROOT" && run_with_timeout "$timeout_s" "$BIN/spar-codex.sh" "${args[@]}" \
     --skip-git-repo-check --json) < "$prompt_file" 2>"$err_file" \
    | python3 -u "$BIN/spar-parse.py" | tee "$run_out"
  status=("${PIPESTATUS[@]}")

  # Nothing is recorded for a failed round, so the next one reuses its number.
  if [ "${status[0]}" = 124 ]; then
    echo "spar: Codex timed out after ${timeout_s}s; nothing was recorded." >&2
    exit 124
  elif [ "${status[*]}" != "0 0 0" ]; then
    echo "spar: the round failed (Codex exit code ${status[0]}); nothing was recorded." >&2
    head -n 5 "$err_file" >&2
    exit 7
  fi

  local n round ts qdest adest
  n=$(find "$STORE" -maxdepth 1 -name '* round-*-question.md' 2>/dev/null | wc -l | tr -d ' ')
  round=$((n + 1))
  ts=$(date +"%Y.%m.%d %H.%M.%S")
  qdest="$STORE/$ts round-$round-question.md"
  adest="$STORE/$ts round-$round-answer.md"
  if ! { sed '/^SESSION_ID:/d' "$run_out" > "$prompt_file" && mv "$prompt_file" "$adest" &&
         mv "$question" "$qdest"; }; then
    echo "spar: cannot write the round to $STORE" >&2
    exit 4
  fi
  if [ -z "$sid" ]; then
    sid=$(sed -n 's/^SESSION_ID://p' "$run_out" | tail -n 1)
    [ -z "$sid" ] || save_session "$sid" "$checkout" ||
      echo "spar: cannot save the Codex session in $STORE" >&2
  fi
  printf 'ROUND=%s\nANSWER=%s\n' "$round" "$adest"
}

cmd_log() {
  [ $# -eq 3 ] || usage
  take_lock
  local q a
  q=$(find "$STORE" -maxdepth 1 -name "* round-$1-question.md" | sort | tail -n 1)
  a=$(find "$STORE" -maxdepth 1 -name "* round-$1-answer.md" | sort | tail -n 1)
  [ -n "$a" ] || { echo "spar: no answer file for round $1 in $STORE" >&2; exit 4; }
  printf -- '- %s | round-%s | %s | %s | Q: %s | A: %s\n' \
    "$(date +"%Y.%m.%d %H.%M.%S")" "$1" "$2" "$3" "$q" "$a" >> "$STORE/sparring-log.md"
}

cmd_reset() {
  take_lock
  if [ -f "$STORE/.session-id" ]; then
    mv "$STORE/.session-id" "$(archive_name)"
    echo "spar: Codex session archived; the next round starts a fresh session."
  else
    echo "spar: no Codex session to reset."
  fi
}

case "${1:-}" in
  ask)   shift; cmd_ask "$@" ;;
  log)   shift; cmd_log "$@" ;;
  where) printf '%s\n' "$STORE" ;;
  reset) cmd_reset ;;
  *)     usage ;;
esac
