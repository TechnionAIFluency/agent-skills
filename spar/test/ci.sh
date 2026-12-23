#!/usr/bin/env bash
# All of spar's tests. Run: bash spar/test/ci.sh
#
# First the Codex-facing helpers (test-codex.sh) and a whole round end to end
# (test-round.sh), both against a stub codex; then the repository binding,
# bin/spar-binding.sh. The binding's job is "one
# repository, one identity, from every worktree", so these fixtures build REAL
# git repositories and REAL linked worktrees: a mock would only restate an
# assumption about what `git rev-parse --git-common-dir` prints, which is the
# thing that has to be checked.
set -uo pipefail

SKILL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BINDING="$SKILL_DIR/bin/spar-binding.sh"

bash "$SKILL_DIR/test/test-codex.sh" || exit $?
bash "$SKILL_DIR/test/test-round.sh" || exit $?

PASS=0; FAIL=0
WORK=$(mktemp -d "${TMPDIR:-/tmp}/spar-binding-test-XXXXXX")
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT

section() { printf '\n-- %s\n' "$1"; }
ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL %s\n     %s\n' "$1" "${2:-}"; }

assert_eq() { # <label> <expected> <actual>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2] got [$3]"; fi
}
assert_contains() { # <label> <needle> <haystack>
  case "$3" in *"$2"*) ok "$1" ;; *) bad "$1" "[$2] not found in: $3" ;; esac
}
assert_not_contains() {
  case "$3" in *"$2"*) bad "$1" "[$2] unexpectedly present" ;; *) ok "$1" ;; esac
}

# new_repo <name> -- a real git repo with one commit; echoes its path
new_repo() {
  local p="$WORK/$1"
  mkdir -p "$p"
  git -C "$p" init -q
  git -C "$p" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  printf '%s' "$p"
}

# new_store <name> [line...] -- a store dir, optionally with a .project
new_store() {
  local p="$WORK/store-$1"; shift
  mkdir -p "$p"
  [ $# -gt 0 ] && printf '%s\n' "$@" > "$p/.project"
  printf '%s' "$p"
}

# run_binding <store> <repo> -- sets RC, OUT, ERRTXT
run_binding() {
  local errf="$WORK/.err"
  OUT=$("$BINDING" "$1" "$2" 2>"$errf"); RC=$?
  ERRTXT=$(cat "$errf")
  return 0
}

# ---------------------------------------------------------------------------
section "the premise: one repository, one identity from every worktree"

repo_a=$(new_repo repo-a)
git -C "$repo_a" worktree add -q "$WORK/repo-a-feature" -b feature
main_id=$(cd "$repo_a" && cd "$(git rev-parse --git-common-dir)" && pwd -P)
wt_id=$(cd "$WORK/repo-a-feature" && cd "$(git rev-parse --git-common-dir)" && pwd -P)
assert_eq "main checkout and linked worktree resolve to one identity" "$main_id" "$wt_id"

# CANARY, not a behaviour assertion. These pin git's own output shape, the
# asymmetry that makes a naive comparison wrong. If only these two fail, git
# changed its contract; that is news worth failing for, not a broken resolver.
assert_eq "CANARY: git prints a RELATIVE common-dir in the main checkout" \
  ".git" "$(cd "$repo_a" && git rev-parse --git-common-dir)"
case "$(cd "$WORK/repo-a-feature" && git rev-parse --git-common-dir)" in
  /*) ok "CANARY: git prints an ABSOLUTE common-dir in a linked worktree" ;;
  *)  bad "CANARY: git prints an ABSOLUTE common-dir in a linked worktree" "got a relative path" ;;
esac

# ---------------------------------------------------------------------------
section "a fresh store records a repository binding"

s=$(new_store fresh)
run_binding "$s" "$repo_a"
assert_eq "exit 0" 0 "$RC"
assert_eq "stdout carries the identity" "repo_id=$main_id" "$OUT"
assert_contains "repo_id written" "repo_id=$main_id" "$(cat "$s/.project")"
assert_eq "no notice for a fresh binding" "" "$ERRTXT"

s_new="$WORK/store-not-yet-made"
run_binding "$s_new" "$repo_a"
assert_eq "a store dir that does not exist yet is created" 0 "$RC"
assert_contains "and bound" "repo_id=$main_id" "$(cat "$s_new/.project")"

# ---------------------------------------------------------------------------
section "sparring from a feature worktree joins the same arc"

run_binding "$s" "$WORK/repo-a-feature"
assert_eq "a linked worktree of the bound repo is accepted" 0 "$RC"
assert_eq "and resolves to the same identity" "repo_id=$main_id" "$OUT"
assert_eq "no second repo_id line was appended" 1 \
  "$(grep -c '^repo_id=' "$s/.project")"

# ---------------------------------------------------------------------------
section "a different repository is refused"

repo_b=$(new_repo repo-b)
run_binding "$s" "$repo_b"
assert_eq "exit 1" 1 "$RC"
assert_eq "stdout is empty" "" "$OUT"
assert_contains "names the problem" "bound to a different repository" "$ERRTXT"
assert_contains "offers a different slug" "SPAR_SLUG" "$ERRTXT"
assert_contains "warns off /spar reset" "discards the Codex session" "$ERRTXT"

# ---------------------------------------------------------------------------
section "one arc may span two repositories (two repo_id lines)"

b_id=$(cd "$repo_b" && cd "$(git rev-parse --git-common-dir)" && pwd -P)
s2=$(new_store spanning "repo_id=$main_id" "repo_id=$b_id")
run_binding "$s2" "$repo_a"; assert_eq "first repo accepted" 0 "$RC"
run_binding "$s2" "$repo_b"; assert_eq "second repo accepted" 0 "$RC"

# ---------------------------------------------------------------------------
section "only a whole line binds"

s_note=$(new_store note-mentions-id \
  "repo_id=$b_id" \
  "note=this arc used to live at repo_id=$main_id before the split")
run_binding "$s_note" "$repo_a"
assert_eq "a repo_id quoted inside a note does not bind" 1 "$RC"

s_pfx=$(new_store prefix-collision "repo_id=$main_id-old")
run_binding "$s_pfx" "$repo_a"
assert_eq "a longer identity is not matched by its prefix" 1 "$RC"

# ---------------------------------------------------------------------------
section "a .project that names no repository is adopted, loudly"

s_empty=$(new_store no-id "created_at=2026.01.01 00.00.00")
run_binding "$s_empty" "$repo_a"
assert_eq "exit 0" 0 "$RC"
assert_contains "adopts this repository" "repo_id=$main_id" "$(cat "$s_empty/.project")"
assert_contains "records the adoption" "rebound_at=" "$(cat "$s_empty/.project")"
assert_contains "NOTICE is loud on stderr" "NOTICE" "$ERRTXT"
assert_contains "says how to back out" "different slug" "$ERRTXT"

run_binding "$s_empty" "$repo_a"
assert_eq "second round accepted" 0 "$RC"
assert_not_contains "and prints no further notice" "NOTICE" "$ERRTXT"

s_nl=$(new_store no-newline)
printf 'note=hand edited' > "$s_nl/.project"   # deliberately no trailing newline
run_binding "$s_nl" "$repo_a"
assert_eq "exit 0" 0 "$RC"
assert_eq "the appended line stands alone" "repo_id=$main_id" \
  "$(grep '^repo_id=' "$s_nl/.project")"
assert_eq "the original line survives whole" "note=hand edited" \
  "$(grep '^note=' "$s_nl/.project")"

# ---------------------------------------------------------------------------
section "a plain directory that is not a git repo still binds"

plain="$WORK/not-a-repo"; mkdir -p "$plain"
s7=$(new_store plain)
run_binding "$s7" "$plain"
assert_eq "exit 0" 0 "$RC"
assert_eq "identity is the directory itself" "repo_id=$(cd "$plain" && pwd -P)" "$OUT"

spaced="$WORK/dir with spaces"; mkdir -p "$spaced"
s_sp=$(new_store spaced)
run_binding "$s_sp" "$spaced"
assert_eq "a path with spaces binds" 0 "$RC"
assert_eq "and keeps its spaces" "repo_id=$(cd "$spaced" && pwd -P)" "$OUT"
run_binding "$s_sp" "$spaced"
assert_eq "and is accepted on the next round" 0 "$RC"

# ---------------------------------------------------------------------------
section "the ambient git environment cannot redirect the identity"

# With GIT_DIR pointing at repo B, a naive resolver returns B's identity for
# repo A, and the store silently binds to the wrong project.
for var in GIT_DIR GIT_COMMON_DIR; do
  s_env=$(new_store "env-$var")
  ( export "$var=$repo_b/.git"; "$BINDING" "$s_env" "$repo_a" >"$WORK/.envout" 2>/dev/null )
  assert_eq "$var does not redirect the identity" "repo_id=$main_id" "$(cat "$WORK/.envout")"
done
s_env=$(new_store env-worktree)
( export GIT_WORK_TREE="$repo_b" GIT_DIR="$repo_b/.git"
  "$BINDING" "$s_env" "$repo_a" >"$WORK/.envout" 2>/dev/null )
assert_eq "GIT_WORK_TREE does not redirect the identity" "repo_id=$main_id" "$(cat "$WORK/.envout")"

# ---------------------------------------------------------------------------
section "a checkout git cannot resolve is refused, not guessed"

# A linked worktree whose gitdir is gone. Calling it a plain directory would
# make the WORKTREE path the identity.
repo_c=$(new_repo repo-c)
git -C "$repo_c" worktree add -q "$WORK/repo-c-broken" -b broken
mv "$repo_c/.git/worktrees" "$WORK/hidden-worktrees"
s_broken=$(new_store broken-worktree)
run_binding "$s_broken" "$WORK/repo-c-broken"
assert_eq "exit 3" 3 "$RC"
assert_contains "says git cannot resolve it" "cannot resolve" "$ERRTXT"
assert_eq "stdout is empty" "" "$OUT"
if [ -e "$s_broken/.project" ]; then bad "wrote no .project" "a .project was created"; else ok "wrote no .project"; fi
mv "$WORK/hidden-worktrees" "$repo_c/.git/worktrees"

# ---------------------------------------------------------------------------
section "usage errors"

"$BINDING" >/dev/null 2>&1; assert_eq "no arguments is exit 2" 2 "$?"
"$BINDING" "$WORK/store-x" "$WORK/no-such-dir" >/dev/null 2>&1
assert_eq "a missing repo dir is exit 2" 2 "$?"

# ---------------------------------------------------------------------------
section "a refusal or an accept writes nothing"

s_ref=$(new_store refusal "repo_id=$b_id")
before=$(cat "$s_ref/.project")
run_binding "$s_ref" "$repo_a"
assert_eq "refused" 1 "$RC"
assert_eq ".project is untouched by a refusal" "$before" "$(cat "$s_ref/.project")"

s_idem=$(new_store idempotent "repo_id=$main_id" "repo_id=$b_id")
before=$(cat "$s_idem/.project")
run_binding "$s_idem" "$repo_a"
assert_eq "stdout names this repository" "repo_id=$main_id" "$OUT"
assert_eq ".project is untouched by an accept" "$before" "$(cat "$s_idem/.project")"

# ---------------------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
