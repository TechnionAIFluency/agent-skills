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
# STUB_SLEEP=<seconds> makes it slow, STUB_STREAM=cut|empty leaves out the end or the answer,
# STUB_THREAD=<id> names the session it starts.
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
print(json.dumps({"type": "thread.started", "thread_id": os.environ.get("STUB_THREAD", "thread-abc")}))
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

# session_is <id> <checkout> -- the store holds this session: both parts, nothing else
session_is() { [ "$(cat "$store/.session-id" 2>/dev/null)" = "$1"$'\n'"$2" ]; }
# last_call fresh <checkout> | resume <id> -- what the last Codex call was given
last_call() {
  python3 - "$(tail -n 1 "$WORK/calls.log")" "$@" <<'PY'
import json, sys
argv, mode, value = json.loads(sys.argv[1]), sys.argv[2], sys.argv[3]
pins = ["-c", 'model_reasoning_effort="high"', "-c", 'approval_policy="never"']
expected = ["exec", "-s", "read-only"] + (
    pins + ["-", "-C", value] if mode == "fresh" else ["resume"] + pins + [value, "-"]
) + ["--skip-git-repo-check", "--json"]
sys.exit(argv != expected)
PY
}

repo="$WORK/my-project"
mkdir -p "$repo"; git -C "$repo" init -q
git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
feature="$WORK/my-project-feature"
git -C "$repo" worktree add -q "$feature" -b feature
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
session_is thread-abc "$repo" || fail "1 session id and checkout" "$(cat "$store/.session-id")"
pass "1 records the Codex session id with its checkout"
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

# --- the session belongs to one checkout; the store is shared ----------------
moved='This is another checkout, so Codex starts without its memory of earlier rounds.'
unnamed='The saved session does not name its checkout, so Codex starts without its memory of earlier rounds.'
out=$(cd "$repo" && "$ROUND" ask "$WORK/q2.md" 2>"$WORK/same.err")
grep -qx 'ROUND=2' <<<"$out" || fail "2 number" "$out"
last_call resume thread-abc || fail "2 argv" "$(tail -n 1 "$WORK/calls.log")"
[ ! -s "$WORK/same.err" ] || fail "2 printed a warning" "$(cat "$WORK/same.err")"
pass "2 from the same checkout resumes the session, read-only"

rc=0; (cd "$feature" && STUB_FAIL=3 "$ROUND" ask "$WORK/q2.md" >/dev/null 2>&1) || rc=$?
[ "$rc" = 7 ] || fail "failed round from a worktree: exit" "rc=$rc"
last_call fresh "$feature" || fail "failed round from a worktree: not a fresh session" "$(tail -n 1 "$WORK/calls.log")"
session_is thread-abc "$repo" || fail "failed round from a worktree: old session lost" "$(cat "$store/.session-id")"
[ -z "$(find "$store" -name '*.archived')" ] || fail "failed round from a worktree: archived the session"
pass "a failed fresh round from a worktree keeps the old session"

out=$(cd "$feature" && STUB_THREAD=thread-feature "$ROUND" ask "$WORK/q2.md" 2>"$WORK/moved.err")
grep -qx 'ROUND=3' <<<"$out" || fail "3 number: the worktree does not share the store" "$out"
last_call fresh "$feature" || fail "3 argv: not a fresh session in the worktree" "$(tail -n 1 "$WORK/calls.log")"
[ "$(cat "$WORK/moved.err")" = "$moved" ] || fail "3 does not print the one line" "$(cat "$WORK/moved.err")"
session_is thread-feature "$feature" || fail "3 session id and checkout" "$(cat "$store/.session-id")"
grep -qx thread-abc "$store"/.session-id.*.archived || fail "3 did not archive the old session"
pass "3 from a worktree starts a fresh session there, says so, and archives the old one"

out=$(cd "$repo" && "$ROUND" ask "$WORK/q2.md" 2>"$WORK/back.err")
last_call fresh "$repo" || fail "4 argv: not a fresh session in the first checkout" "$(tail -n 1 "$WORK/calls.log")"
[ "$(cat "$WORK/back.err")" = "$moved" ] || fail "4 does not print the one line" "$(cat "$WORK/back.err")"
session_is thread-abc "$repo" || fail "4 session id and checkout" "$(cat "$store/.session-id")"
pass "4 back in the first checkout follows the same rule"

printf 'thread-old\n' > "$store/.session-id"  # as an earlier version of this script wrote it
out=$(cd "$repo" && "$ROUND" ask "$WORK/q2.md" 2>"$WORK/old.err")
last_call fresh "$repo" || fail "5 argv: resumed a session that names no checkout" "$(tail -n 1 "$WORK/calls.log")"
[ "$(cat "$WORK/old.err")" = "$unnamed" ] || fail "5 does not print the one line" "$(cat "$WORK/old.err")"
session_is thread-abc "$repo" || fail "5 session id and checkout" "$(cat "$store/.session-id")"
grep -qx thread-old "$store"/.session-id.*.archived || fail "5 did not archive the old session"
pass "5 with an old store that names no checkout starts fresh"

# Kill the round before each command that follows the Codex call (subshells not counted), until
# one round gets to its end.
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "SKIP: round killed at any command: needs bash 4 or later"
else
  cat > "$WORK/kill-env" <<'ENV'
case "$0" in */spar-round.sh)
  step=0; set -T
  trap '[ -z "${status[0]+x}" ] || [ "$BASHPID" != "$$" ] || { step=$((step + 1)); [ "$step" -lt "$KILL_AT" ] || kill -KILL "$$"; }' DEBUG ;;
esac
ENV
  kills=0 kept_old=0 kept_new=0
  while :; do
    rm -rf "$HOME/.claude/spar/kill-test"
    (cd "$repo" && SPAR_SLUG=kill-test "$ROUND" ask "$WORK/q1.md" >/dev/null)
    rc=0; (cd "$feature" && export SPAR_SLUG=kill-test STUB_THREAD=thread-new KILL_AT=$((kills + 1)) &&
           BASH_ENV="$WORK/kill-env" exec "$ROUND" ask "$WORK/q2.md" >/dev/null 2>&1) &
    wait "$!" 2>/dev/null || rc=$?
    got=$(cat "$HOME/.claude/spar/kill-test/.session-id" 2>/dev/null) || true
    case "$got" in
      thread-abc$'\n'"$repo") kept_old=$((kept_old + 1)) ;;
      thread-new$'\n'"$feature") kept_new=$((kept_new + 1)) ;;
      *) fail "killed at command $((kills + 1)): not a whole session" "$got" ;;
    esac
    [ "$rc" != 0 ] || break
    [ "$rc" = 137 ] || fail "kill at command $((kills + 1))" "rc=$rc"
    kills=$((kills + 1))
    [ "$kills" -lt 200 ] || fail "the round to kill never ends"
  done
  [ "$kept_old" -ge 1 ] && [ "$kept_new" -ge 2 ] ||
    fail "the kills missed the save: this test proves nothing" "$kills kills, $kept_old old, $kept_new new"
  pass "a round killed at any command leaves a session with its own checkout"
fi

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
session_is thread-abc "$repo" || fail "failed round touched the session" "$(cat "$store/.session-id")"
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
pass "after a killed round the printed command clears the lock"

# --- reset -------------------------------------------------------------------
(cd "$repo" && STUB_THREAD=thread-reset "$ROUND" ask "$WORK/q2.md" >/dev/null)
(cd "$repo" && "$ROUND" reset) | grep -q archived || fail "reset"
[ ! -f "$store/.session-id" ] || fail "reset left a session" "$(cat "$store/.session-id")"
[ "$(cat "$(grep -lx thread-reset "$store"/.session-id.*.archived)")" = thread-reset$'\n'"$repo" ] ||
  fail "reset did not archive both parts"
pass "reset archives the session id and its checkout"
out=$(cd "$repo" && "$ROUND" ask "$WORK/q1.md" 2>"$WORK/reset.err")
[ ! -s "$WORK/reset.err" ] || fail "after reset: a checkout was still on record" "$(cat "$WORK/reset.err")"
last_call fresh "$repo" || fail "after reset: not a fresh session" "$(tail -n 1 "$WORK/calls.log")"
grep -qx 'ROUND=7' <<<"$out" || fail "7 number" "$out"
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
rmdir "$store/.lock" || fail "a waiting round removed someone else's lock"
pass "a held lock makes the round wait, then stop without running Codex"
# while_waiting <commands> <ask arguments> -- another round holds the lock. The commands run
# when our round waits for it (its `sleep` is ours), then the holder lets go.
mkdir "$WORK/wait"
printf '#!/usr/bin/env bash\neval "$WHILE_WAITING"\nrmdir "$HELD_LOCK"\n' > "$WORK/wait/sleep"
chmod +x "$WORK/wait/sleep"
while_waiting() {
  mkdir "$store/.lock"
  (cd "$repo" && export WHILE_WAITING=$1 HELD_LOCK="$store/.lock" store repo feature WORK &&
   PATH="$WORK/wait:$PATH" "$ROUND" ask "$2")
}
# The holder finishes round 8 in a new session while we wait. The waiting round must look
# AFTER it gets the lock, so it numbers itself 9, not 8, and resumes the new session.
out=$(while_waiting ': > "$store/2000.01.01 00.00.00 round-8-question.md"
  printf "thread-new\n%s\n" "$repo" > "$store/.session-id"' "$WORK/q1.md")
grep -qx 'ROUND=9' <<<"$out" || fail "after lock release" "$out"
last_call resume thread-new || fail "after lock release: session" "$(tail -n 1 "$WORK/calls.log")"
pass "a round that waited for the lock sees the holder's round and session"
# The same, but the holder was in another checkout: its session is not ours to resume.
while_waiting 'printf "thread-feature\n%s\n" "$feature" > "$store/.session-id"' "$WORK/q1.md" >/dev/null 2>"$WORK/held.err"
last_call fresh "$repo" || fail "holder in another checkout: its session was resumed" "$(tail -n 1 "$WORK/calls.log")"
[ "$(cat "$WORK/held.err")" = "$moved" ] || fail "holder in another checkout: message" "$(cat "$WORK/held.err")"
pass "a round that waited for a holder in another checkout starts fresh"
# The question is emptied while we wait: Codex must not be asked nothing.
cp "$WORK/q1.md" "$WORK/q3.md"; calls=$(wc -l < "$WORK/calls.log")
rc=0; while_waiting ': > "$WORK/q3.md"' "$WORK/q3.md" >/dev/null 2>&1 || rc=$?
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
