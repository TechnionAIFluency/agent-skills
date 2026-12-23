#!/usr/bin/env bash
# Tests for bin/spar-round.sh: a whole round, end to end, against a stub codex
# that records its argv and stdin and replies with a JSON stream. Real git repos,
# fake HOME, no network.
set -euo pipefail
SKILL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROUND="$SKILL_DIR/bin/spar-round.sh"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/spar-round-test-XXXXXX")
WORK=$(cd "$WORK" && pwd -P)  # git prints the real path; on macOS $TMPDIR is behind a link
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home/.codex" "$WORK/bin"
: > "$WORK/home/.codex/auth.json"
export HOME="$WORK/home" SPAR_LOCK_WAIT=2
unset SPAR_SLUG SPAR_HOME SPAR_TIMEOUT SPAR_MODEL SPAR_EFFORT CODEX_HOME CODEX_API_KEY OPENAI_API_KEY GIT_DIR GIT_WORK_TREE

# Stub codex: argv to calls.log (one JSON list per call), stdin to the last
# prompt, then a JSON stream. STUB_FAIL=<code> makes it fail like a real error,
# STUB_SLEEP=<seconds> makes it slow, STUB_STREAM=cut|empty leaves out the end or the answer.
cat > "$WORK/bin/codex" <<'STUB'
#!/usr/bin/env python3
import json, os, sys, time
log = os.environ["STUB_LOG"]
with open(log, "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")
with open(log + ".stdin", "w") as f:
    f.write(sys.stdin.read())
code = int(os.environ.get("STUB_FAIL", "0"))
if code:
    print("ERROR: session not found", file=sys.stderr)
    sys.exit(code)
time.sleep(int(os.environ.get("STUB_SLEEP", "0")))
stream = os.environ.get("STUB_STREAM", "")
print(json.dumps({"type": "thread.started", "thread_id": "thread-abc"}))
if stream != "empty":
    print(json.dumps({"type": "item.completed",
                      "item": {"type": "agent_message", "text": "FINDING: the lock is racy."}}))
if stream != "cut":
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

store="$HOME/.claude/spar/my-project"

# --- a round without an answer is a failed round -----------------------------
for stream in cut empty; do
  rc=0; (cd "$repo" && STUB_STREAM=$stream "$ROUND" ask "$WORK/q1.md" >/dev/null 2>"$WORK/none.err") || rc=$?
  [ "$rc" = 7 ] || fail "without an answer ($stream): exit code" "expected 7, got $rc"
  grep -q 'nothing was recorded' "$WORK/none.err" || fail "without an answer ($stream): message"
  [ "$(ls -A "$store")" = .project ] || fail "without an answer ($stream) left files" "$(ls -A "$store")"
  pass "without an answer ($stream) fails and records nothing"
done
: > "$WORK/calls.log"

# --- first round: fresh session, still number 1 ------------------------------
out=$(cd "$repo" && "$ROUND" ask "$WORK/q1.md")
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
assert argv == ["exec", "-s", "read-only", "-c", 'model_reasoning_effort="high"',
                "-c", 'approval_policy="never"', "-", "-C", repo, "--skip-git-repo-check", "--json"], argv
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
assert argv == ["exec", "-s", "read-only", "resume", "-c", 'model_reasoning_effort="high"',
                "-c", 'approval_policy="never"', "thread-abc", "-", "--skip-git-repo-check", "--json"], argv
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
[ "$rc" = 7 ] || fail "failure exit" "rc=$rc"
grep -q 'exit code 3' "$WORK/fail.err" || fail "Codex's own exit code not shown"
grep -q 'session not found' "$WORK/fail.err" || fail "failure stderr not shown"
[ "$(ls "$store" | sort)" = "$before" ] || fail "failed round left files" "$(ls -A "$store")"
[ "$(cat "$store/.session-id")" = thread-abc ] || fail "failed round touched the session id"
pass "a failed Codex call keeps the store as it was and shows Codex's error"

# --- time limits: 540 s for Codex, 30 s for the lock (stubs, so no real wait) --
mkdir "$WORK/clock"
printf '#!/bin/sh\necho "$1" > "%s"; shift; exec "$@"\n' "$WORK/limit" > "$WORK/clock/timeout"
printf '#!/bin/sh\nexit 0\n' > "$WORK/clock/sleep"
chmod +x "$WORK/clock/timeout" "$WORK/clock/sleep"
(cd "$repo" && STUB_FAIL=1 PATH="$WORK/clock:$PATH" "$ROUND" ask "$WORK/q2.md" >/dev/null 2>&1) || true
[ "$(cat "$WORK/limit")" = 540 ] || fail "default SPAR_TIMEOUT" "$(cat "$WORK/limit")"
mkdir "$store/.lock"
(cd "$repo" && unset SPAR_LOCK_WAIT && PATH="$WORK/clock:$PATH" "$ROUND" ask "$WORK/q2.md" >/dev/null 2>"$WORK/wait.err") || true
rmdir "$store/.lock"
grep -q 'waited 30s' "$WORK/wait.err" || fail "default SPAR_LOCK_WAIT" "$(cat "$WORK/wait.err")"
pass "defaults are 540 s for Codex and 30 s for the lock"
if command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; then
  rc=0; (cd "$repo" && STUB_SLEEP=5 SPAR_TIMEOUT=1 "$ROUND" ask "$WORK/q2.md" >/dev/null 2>&1) || rc=$?
  [ "$rc" = 124 ] || fail "timeout exit" "rc=$rc"
  [ "$(ls "$store" | sort)" = "$before" ] && [ ! -d "$store/.lock" ] || fail "a timeout left files" "$(ls -A "$store")"
  pass "a timeout is exit 124 and records nothing"
fi

# --- a killed round leaves its lock; the next message says how to clear it -----
calls=$(wc -l < "$WORK/calls.log")
(cd "$repo" && STUB_SLEEP=3 exec "$ROUND" ask "$WORK/q2.md" >/dev/null 2>&1) & victim=$!
for _ in $(seq 100); do [ "$(wc -l < "$WORK/calls.log")" -gt "$calls" ] && break; sleep 0.1; done
[ "$(wc -l < "$WORK/calls.log")" -gt "$calls" ] || fail "the round to kill never started"
kill -KILL "$victim"; wait "$victim" 2>/dev/null || true
[ -d "$store/.lock" ] || fail "the killed round left no lock, so this test proves nothing"
[ "$(ls "$store" | sort)" = "$before" ] || fail "a killed round recorded something" "$(ls -A "$store")"
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/q2.md" >/dev/null 2>"$WORK/killed.err") || rc=$?
[ "$rc" = 5 ] || fail "after a killed round" "rc=$rc"
clear=$(sed -n 's/^ *\(rmdir .*\)/\1/p' "$WORK/killed.err")
[ "$clear" = "rmdir \"$store/.lock\"" ] || fail "no command to clear the lock" "$(cat "$WORK/killed.err")"
eval "$clear"
(cd "$repo" && "$ROUND" reset >/dev/null)
[ -z "$(find "$store" -name '.prompt.*' -o -name '.question.*' -o -name '.run.*' -o -name '.err.*')" ] ||
  fail "leftovers of the killed round stay" "$(ls -A "$store")"
printf 'thread-abc\n' > "$store/.session-id"
pass "after a killed round the printed command clears the lock"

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
# The holder finishes round 4 in a new session while we wait. The waiting round must look
# AFTER it gets the lock, so it numbers itself 5, not 4, and resumes the new session.
( sleep 1; : > "$store/2000.01.01 00.00.00 round-4-question.md"
  printf 'thread-new\n' > "$store/.session-id"; rmdir "$store/.lock" ) &
out=$(cd "$repo" && SPAR_LOCK_WAIT=10 "$ROUND" ask "$WORK/q1.md")
wait
grep -qx 'ROUND=5' <<<"$out" || fail "after lock release" "$out"
tail -n 1 "$WORK/calls.log" | grep -q '"resume".*"thread-new"' || fail "after lock release: session"
pass "a round that waited for the lock sees the holder's round and session"
# The question is emptied while we wait: Codex must not be asked nothing.
mkdir "$store/.lock"; cp "$WORK/q1.md" "$WORK/q3.md"; calls=$(wc -l < "$WORK/calls.log")
( sleep 1; : > "$WORK/q3.md"; rmdir "$store/.lock" ) &
rc=0; (cd "$repo" && SPAR_LOCK_WAIT=10 "$ROUND" ask "$WORK/q3.md" >/dev/null 2>&1) || rc=$?
wait
[ "$rc" = 4 ] && [ "$(wc -l < "$WORK/calls.log")" = "$calls" ] || fail "question emptied during the wait" "rc=$rc"
pass "a question emptied during the wait is refused before Codex runs"

# --- preflight failures stop before any store is touched ----------------------
rm "$HOME/.codex/auth.json"
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/q1.md" >/dev/null 2>"$WORK/auth.err") || rc=$?
[ "$rc" = 2 ] && grep -q 'codex login' "$WORK/auth.err" || fail "no auth" "rc=$rc"
pass "no sign-in stops the round and names the fix"
rc=0; (cd "$repo" && "$ROUND" ask "$WORK/missing.md" >/dev/null 2>&1) || rc=$?
[ "$rc" = 4 ] || fail "missing question file exit" "rc=$rc"
pass "a missing question file is a usage error"
