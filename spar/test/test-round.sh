#!/usr/bin/env bash
# Tests for bin/spar-round.sh: a whole round, end to end, against a stub codex
# that records its argv and stdin and replies with a JSON stream. Real git repos,
# fake HOME, no network.
set -euo pipefail
SKILL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROUND="$SKILL_DIR/bin/spar-round.sh"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/spar-round-test-XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home/.codex" "$WORK/bin"
: > "$WORK/home/.codex/auth.json"
export HOME="$WORK/home" SPAR_LOCK_WAIT=2
unset SPAR_SLUG SPAR_HOME SPAR_MODEL SPAR_EFFORT CODEX_HOME CODEX_API_KEY OPENAI_API_KEY GIT_DIR GIT_WORK_TREE

# Stub codex: argv to calls.log (one JSON list per call), stdin to the last
# prompt, then a JSON stream. STUB_FAIL=<code> makes it fail like a real error.
cat > "$WORK/bin/codex" <<'STUB'
#!/usr/bin/env python3
import json, os, sys
log = os.environ["STUB_LOG"]
with open(log, "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")
with open(log + ".stdin", "w") as f:
    f.write(sys.stdin.read())
code = int(os.environ.get("STUB_FAIL", "0"))
if code:
    print("ERROR: session not found", file=sys.stderr)
    sys.exit(code)
print(json.dumps({"type": "thread.started", "thread_id": "thread-abc"}))
print(json.dumps({"type": "item.completed",
                  "item": {"type": "agent_message", "text": "FINDING: the lock is racy."}}))
print(json.dumps({"type": "turn.completed", "usage": {"input_tokens": 5, "output_tokens": 5}}))
STUB
chmod +x "$WORK/bin/codex"
export PATH="$WORK/bin:$PATH" STUB_LOG="$WORK/calls.log"

pass() { printf 'PASS: round %s\n' "$1"; }
fail() { printf 'FAIL: round %s\n' "$1"; [ -n "${2:-}" ] && printf '  %s\n' "$2"; exit 1; }

repo="$WORK/my-project"
mkdir -p "$repo"; git -C "$repo" init -q
git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$repo" worktree add -q "$WORK/my-project-feature" -b feature
printf 'Is the cache invalidation in cache.py safe?\n' > "$WORK/q1.md"
printf 'Second question.\n' > "$WORK/q2.md"

# --- first round: fresh session -------------------------------------------
out=$(cd "$repo" && "$ROUND" ask "$WORK/q1.md")
store="$HOME/.claude/spar/my-project"
[ "$(cd "$repo" && "$ROUND" where)" = "$store" ] || fail "where" "$(cd "$repo" && "$ROUND" where)"
pass "store is named after the repository"
grep -qx 'ROUND=1' <<<"$out" || fail "1 number" "$out"
answer=$(sed -n 's/^ANSWER=//p' <<<"$out")
[ -f "$answer" ] && grep -q 'FINDING: the lock is racy.' "$answer" || fail "1 answer file" "$answer"
! grep -q '^SESSION_ID:' "$answer" || fail "1 answer keeps the session id line"
pass "1 writes the answer file without the session line"
[ "$(cat "$store/.session-id")" = thread-abc ] || fail "1 session id"
pass "1 records the Codex session id"
ls "$store"/*round-1-question.md >/dev/null || fail "1 question file"
pass "1 keeps the question file"
[ ! -d "$store/.lock" ] || fail "1 left its lock behind"
pass "1 releases its lock"
first=$(sed -n 1p "$WORK/calls.log")
python3 - "$first" "$repo" <<'PY' || fail "1 argv"
import json, sys
argv, repo = json.loads(sys.argv[1]), sys.argv[2]
assert argv[0] == "exec" and argv[1] != "resume", argv
assert "-" in argv and "--json" in argv, argv
assert argv[argv.index("-C") + 1] == repo, argv
assert argv[argv.index("-s") + 1] == "read-only", argv
PY
pass "1 starts a fresh read-only Codex session in the repository"
prompt="$WORK/calls.log.stdin"
grep -q 'Do NOT read or execute any files under ~/.claude/' "$prompt" || fail "boundary missing"
grep -q 'Find every way this fails' "$prompt" || fail "attack instruction missing"
grep -q 'Is the cache invalidation in cache.py safe?' "$prompt" || fail "question missing"
grep -q "HEAD: $(git -C "$repo" rev-parse HEAD)" "$prompt" || fail "HEAD missing"
pass "1 prompt carries boundary, attack instruction, HEAD and the question"

# --- second round, from a feature worktree: resumes the same session -------
out=$(cd "$WORK/my-project-feature" && "$ROUND" ask "$WORK/q2.md")
grep -qx 'ROUND=2' <<<"$out" || fail "2 number" "$out"
second=$(sed -n 2p "$WORK/calls.log")
python3 - "$second" <<'PY' || fail "2 argv"
import json, sys
argv = json.loads(sys.argv[1])
assert argv[:2] == ["exec", "resume"], argv
assert argv[argv.index("thread-abc") + 1] == "-", argv
assert 'sandbox_mode="read-only"' in argv, argv
PY
pass "2 from a worktree resumes the same session, read-only"

# --- log ---------------------------------------------------------------------
(cd "$repo" && "$ROUND" log 2 "cache safety" "one real race found")
grep -q '| round-2 | cache safety | one real race found | Q: .*round-2-question.md | A: .*round-2-answer.md$' \
  "$store/sparring-log.md" || fail "log line" "$(cat "$store/sparring-log.md")"
pass "log appends one line naming both files"
if (cd "$repo" && "$ROUND" log 9 t v 2>/dev/null); then fail "log of a missing round succeeded"; fi
pass "log refuses a round with no answer"

# --- a failed Codex call records nothing --------------------------------------
before=$(ls "$store" | sort)
rc=0; (cd "$repo" && STUB_FAIL=3 "$ROUND" ask "$WORK/q2.md" >/dev/null 2>"$WORK/fail.err") || rc=$?
[ "$rc" = 3 ] || fail "failure exit" "rc=$rc"
grep -q 'session not found' "$WORK/fail.err" || fail "failure stderr not shown"
[ "$(ls "$store" | sort)" = "$before" ] || fail "failed round left files" "$(ls -A "$store")"
[ "$(cat "$store/.session-id")" = thread-abc ] || fail "failed round touched the session id"
pass "a failed Codex call keeps the store as it was and shows Codex's error"

# --- reset -------------------------------------------------------------------
(cd "$repo" && "$ROUND" reset) | grep -q archived || fail "reset"
[ ! -f "$store/.session-id" ] && ls "$store"/.session-id.*.archived >/dev/null || fail "reset archive"
pass "reset archives the session id"
out=$(cd "$repo" && "$ROUND" ask "$WORK/q1.md")
python3 - "$(tail -n 1 "$WORK/calls.log")" <<'PY' || fail "after reset"
import json, sys
assert json.loads(sys.argv[1])[1] != "resume"
PY
grep -qx 'ROUND=3' <<<"$out" || fail "3 number" "$out"
pass "after reset the next round starts fresh and keeps counting"

# --- another repository with the same folder name is refused -----------------
other="$WORK/elsewhere/my-project"
mkdir -p "$other"; git -C "$other" init -q
git -C "$other" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
calls=$(wc -l < "$WORK/calls.log")
rc=0; (cd "$other" && "$ROUND" ask "$WORK/q1.md" >/dev/null 2>"$WORK/other.err") || rc=$?
[ "$rc" = 6 ] || fail "same-name repo exit" "rc=$rc"
grep -q 'bound to a different repository' "$WORK/other.err" || fail "same-name repo message"
[ "$(wc -l < "$WORK/calls.log")" = "$calls" ] || fail "Codex was called for a refused store"
pass "a different repository with the same name is refused before Codex runs"
out=$(cd "$other" && SPAR_SLUG=my-project-2 "$ROUND" ask "$WORK/q1.md")
grep -qx 'ROUND=1' <<<"$out" || fail "SPAR_SLUG" "$out"
pass "SPAR_SLUG gives it a store of its own"

# --- a held lock: wait, then give up without touching anything ----------------
mkdir "$store/.lock"
calls=$(wc -l < "$WORK/calls.log")
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/q1.md" >/dev/null 2>"$WORK/lock.err") || rc=$?
[ "$rc" = 5 ] || fail "busy lock exit" "rc=$rc"
grep -q 'another round holds' "$WORK/lock.err" || fail "busy lock message"
[ "$(wc -l < "$WORK/calls.log")" = "$calls" ] || fail "Codex ran without the lock"
[ -d "$store/.lock" ] || fail "a waiting round removed someone else's lock"
pass "a held lock makes the round wait, then stop without running Codex"
# The holder finishes round 4 while we wait. The waiting round must count
# rounds AFTER it gets the lock, so it numbers itself 5, not 4.
( sleep 1; : > "$store/2000.01.01 00.00.00 round-4-question.md"; rmdir "$store/.lock" ) &
out=$(cd "$repo" && SPAR_LOCK_WAIT=10 "$ROUND" ask "$WORK/q1.md")
wait
grep -qx 'ROUND=5' <<<"$out" || fail "after lock release" "$out"
pass "a round that waited for the lock numbers itself after the holder's round"

# --- preflight failures stop before any store is touched ----------------------
rm "$HOME/.codex/auth.json"
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/q1.md" >/dev/null 2>"$WORK/auth.err") || rc=$?
[ "$rc" = 2 ] && grep -q 'codex login' "$WORK/auth.err" || fail "no auth" "rc=$rc"
pass "no sign-in stops the round and names the fix"
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/missing.md" >/dev/null 2>&1) || rc=$?
[ "$rc" = 4 ] || fail "missing question file exit" "rc=$rc"
pass "a missing question file is a usage error"
