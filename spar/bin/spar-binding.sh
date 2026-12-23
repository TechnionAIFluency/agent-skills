#!/usr/bin/env bash
# spar-binding.sh — bind a sparring store to one repository, and refuse others.
#
# Usage:  spar-binding.sh <store-dir> [repo-dir]
# Stdout: repo_id=<canonical repository identity>
# Stderr: a notice when the binding was adopted, or why it was refused
# Exit:   0 bound, 1 refused (the store belongs to a different repository),
#         2 usage error, 3 repo-dir is a git checkout git cannot resolve
#
# WHY THIS EXISTS
#
# The store is keyed by a short name (the repository's folder name). Two
# different repositories can share that name, and resuming the other one's Codex
# session would review the wrong code with the wrong memory. So the store records
# which repository it belongs to, and every round checks it.
#
# The identity is the REPOSITORY, not the folder a branch is checked out in:
# `git rev-parse --git-common-dir` is the same from every worktree of one repo,
# so a feature worktree uses the same store as the main checkout. (The Codex session
# is narrower: it belongs to one checkout, see spar-round.sh.) Git prints the path as
# a RELATIVE `.git` in the main checkout and as an absolute path in a linked worktree,
# so it only becomes comparable after cd + `pwd -P`.
#
# Run this while holding the store's lock (see SKILL.md): it reads and then
# writes `.project`, and two rounds binding at once could both write.
set -euo pipefail

STORE=${1:-}
REPO=${2:-$PWD}
[ -n "$STORE" ] || { echo "usage: spar-binding.sh <store-dir> [repo-dir]" >&2; exit 2; }
[ -d "$REPO" ] || { echo "spar-binding: no such repo dir: $REPO" >&2; exit 2; }

# repo_identity <dir> -- canonical identity of the repository containing <dir>,
# or the canonical directory itself when it is not a git repository (spar works
# on plain folders too).
#
# The ambient git environment is cleared first: GIT_DIR, GIT_COMMON_DIR and
# GIT_WORK_TREE each make `git rev-parse` describe a different repository than
# the one at <dir>, and GIT_CEILING_DIRECTORIES can make discovery fail inside a
# real repository.
repo_identity() {
  local d=$1 common
  common=$(cd "$d" 2>/dev/null && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
    -u GIT_CEILING_DIRECTORIES -u GIT_DISCOVERY_ACROSS_FILESYSTEM \
    -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY \
    git rev-parse --git-common-dir 2>/dev/null) || common=""
  if [ -n "$common" ]; then
    (cd "$d" && cd "$common" && pwd -P)
    return 0
  fi
  # A linked worktree whose gitdir was deleted resolves to nothing. Calling it a
  # plain directory would make the worktree path the identity, so refuse.
  if [ -e "$d/.git" ]; then
    printf 'spar: %s looks like a git checkout (%s exists) but git cannot resolve it.\n' "$d" "$d/.git" >&2
    printf '  Refusing to guess an identity for it. Repair the checkout first.\n' >&2
    return 3
  fi
  (cd "$d" && pwd -P)
}

REPO_ID=$(repo_identity "$REPO") || exit 3
META_FILE="$STORE/.project"
NOW=$(date +"%Y.%m.%d %H.%M.%S")

# append_lines <file> <line>... -- append atomically, tolerating a file that
# ends without a newline (a hand-edited .project often does).
append_lines() {
  local f=$1; shift
  local tmp="$f.tmp.$$"
  cp "$f" "$tmp"
  [ -s "$tmp" ] && [ -n "$(tail -c1 "$tmp")" ] && printf '\n' >> "$tmp"
  printf '%s\n' "$@" >> "$tmp"
  mv "$tmp" "$f"
}

# ---- no binding yet: create one -------------------------------------------
if [ ! -f "$META_FILE" ]; then
  mkdir -p "$STORE"
  tmp="$META_FILE.tmp.$$"
  {
    printf 'repo_id=%s\n' "$REPO_ID"
    printf 'created_at=%s\n' "$NOW"
  } > "$tmp" && mv "$tmp" "$META_FILE"
  printf 'repo_id=%s\n' "$REPO_ID"
  exit 0
fi

# ---- read the identities the file vouches for ------------------------------
# Whole lines only: a `note=` line that quotes "repo_id=..." does not bind.
# Several repo_id lines are allowed: one arc may span two repositories.
bound_ids=()
while IFS= read -r id; do
  [ -n "$id" ] && bound_ids+=("$id")
done < <(sed -n 's/^repo_id=//p' "$META_FILE")

for id in ${bound_ids+"${bound_ids[@]}"}; do
  if [ "$id" = "$REPO_ID" ]; then
    printf 'repo_id=%s\n' "$REPO_ID"
    exit 0
  fi
done

if [ ${#bound_ids[@]} -gt 0 ]; then
  {
    printf 'spar: %s is bound to a different repository.\n' "$STORE"
    printf '  this repository: %s\n' "$REPO_ID"
    printf '  bound to:\n'
    for id in "${bound_ids[@]}"; do printf '    %s\n' "$id"; done
    printf '  Use a different slug (SPAR_SLUG=<name>), or add the line "repo_id=%s"\n' "$REPO_ID"
    printf '  to %s if this arc really does span both repositories.\n' "$META_FILE"
    printf '  Do NOT use /spar reset to clear this: it discards the Codex session\n'
    printf '  and the whole sparring arc with it.\n'
  } >&2
  exit 1
fi

# The file exists but names no repository (hand-edited or truncated). Nothing
# says which repository it belonged to: adopt this one, record that, and say so
# loudly so a wrong adoption is visible in the round's output.
append_lines "$META_FILE" \
  "repo_id=$REPO_ID" \
  "rebound_at=$NOW reason=the file named no repository; adopted the one sparring from"
{
  printf 'spar: NOTICE — %s named no repository, so this one was adopted:\n' "$META_FILE"
  printf '    repo_id=%s\n' "$REPO_ID"
  printf '  If this arc is not yours, stop and use a different slug: you are about to\n'
  printf '  add a round to another project'"'"'s record.\n'
} >&2
printf 'repo_id=%s\n' "$REPO_ID"
exit 0
