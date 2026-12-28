#!/usr/bin/env bash
# Tests for the Codex-facing helpers, with a stub `codex` on PATH and a fake
# HOME, so nothing here needs a real Codex install or sign-in:
#   bin/spar-codex.sh      the argv it builds
#   bin/spar-preflight.sh  each of its four answers
#   bin/spar-parse.py      what it keeps from a JSON stream
set -euo pipefail
SKILL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/spar-codex-test-XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home" "$WORK/bin"
export HOME="$WORK/home"
unset SPAR_MODEL SPAR_EFFORT CODEX_HOME CODEX_API_KEY OPENAI_API_KEY

# A stub codex that prints the argv it was given, as JSON. It proves which arguments
# Codex gets, not that Codex obeys them.
cat > "$WORK/bin/codex" <<'STUB'
#!/usr/bin/env python3
import json, sys
print(json.dumps(sys.argv[1:]))
STUB
chmod +x "$WORK/bin/codex"
PATH="$WORK/bin:$PATH"

# --- spar-codex.sh -----------------------------------------------------------
check_argv() { # <label> <model or ''> <effort>
  local label=$1 model=$2 effort=$3 mode
  for mode in fresh resume; do
    local args=()
    [ "$mode" = fresh ] || args+=(resume 'session id')
    args+=($'prompt with spaces\nand a newline' --skip-git-repo-check --json)
    bash "$SKILL_DIR/bin/spar-codex.sh" "${args[@]}" > "$WORK/argv.json" 2>"$WORK/argv.err"
    python3 - "$WORK/argv.json" "$model" "$effort" "${args[@]}" <<'PY'
import json, sys
path, model, effort, *args = sys.argv[1:]
prefix = ['exec', '-s', 'read-only']
if args[0] == 'resume':
    prefix.append(args.pop(0))
if model:
    prefix += ['-m', model]
expected = prefix + ['-c', f'model_reasoning_effort="{effort}"', '-c', 'approval_policy="never"'] + args
actual = json.load(open(path))
assert actual == expected, f'expected {expected!r}, got {actual!r}'
PY
    printf 'PASS: launcher %s (%s)\n' "$label" "$mode"
  done
}
check_argv 'defaults' '' high
SPAR_MODEL=some-model SPAR_EFFORT=xhigh check_argv 'model and effort set' some-model xhigh
SPAR_EFFORT=bogus check_argv 'bad effort falls back to high' '' high
grep -q 'not one of' "$WORK/argv.err" || { echo 'FAIL: bad effort is not reported'; exit 1; }
echo 'PASS: launcher reports a bad effort on stderr'

# launch <args...> -- run the launcher; sets RC; argv.json is empty if codex did not start
launch() {
  RC=0
  bash "$SKILL_DIR/bin/spar-codex.sh" "$@" > "$WORK/argv.json" 2> "$WORK/argv.err" || RC=$?
}

# passes <expected caller args as JSON> <args...> -- codex gets the pins, then these args
passes() {
  local expected=$1
  shift
  launch "$@"
  [ "$RC" = 0 ] || { printf 'FAIL: not passed: %q; %s\n' "$*" "$(cat "$WORK/argv.err")"; exit 1; }
  python3 - "$WORK/argv.json" "$expected" <<'PY' || { printf 'FAIL: argv for: %q\n' "$*"; exit 1; }
import json, sys
actual, expected = json.load(open(sys.argv[1])), json.loads(sys.argv[2])
prefix = ['exec', '-s', 'read-only']
if expected[:1] == ['resume']:
    prefix.append(expected.pop(0))
prefix += ['-c', 'model_reasoning_effort="high"', '-c', 'approval_policy="never"']
assert actual == prefix + expected, f'expected {prefix + expected!r}, got {actual!r}'
PY
}
as_json() { python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$@"; }
# unchanged <args...> -- codex gets the caller's args as typed, in a first and a later round
unchanged() {
  passes "$(as_json "$@")" "$@"
  passes "$(as_json resume id "$@")" resume id "$@"
}

# refused_as_is <args...> -- exit 2 with the launcher's own single line; codex never starts
REFUSED=0
refused_as_is() {
  launch "$@"
  if [ "$RC" != 2 ] || [ "$(wc -l < "$WORK/argv.err")" -ne 1 ] || [ -s "$WORK/argv.json" ] ||
     ! grep -q '^spar-codex.sh: refused ' "$WORK/argv.err"; then
    printf 'FAIL: not refused: %q; exit %s: %s\n' "$*" "$RC" "$(cat "$WORK/argv.err")"
    exit 1
  fi
  REFUSED=$((REFUSED + 1))
}
refused() { # the same, for a first and for a later round
  refused_as_is "$@"
  refused_as_is resume 'session id' "$@"
}
group() { # <label> -- close a group of refusals; an empty group is a broken test
  [ "$REFUSED" -gt 0 ] || { echo "FAIL: launcher $1: nothing was tried"; exit 1; }
  printf 'PASS: launcher refuses %s (%s calls)\n' "$1" "$REFUSED"
  REFUSED=0
}

for option in --dangerously-bypass-approvals-and-sandbox --yolo --full-auto --approve-for-me \
  --trust --dangerously-bypass-hook-trust --cloud --oss --worktree --last --ignore-rules \
  --not-yet-known -h; do
  refused prompt "$option"
  refused "$option" prompt
done
for option in --remote --enable --disable --add-dir --config-file --profile --model --image \
  --output-last-message -m -i -o -p; do
  refused prompt "$option" x
  refused prompt "$option=x"
done
refused prompt -px
refused prompt -mx
group 'every option that is not listed'

for args in '-C' '-C --trust' '-Cx' '-C=x' '--cd x' '--json=true' '--skip-git' '-c' '-s' '-a'; do
  read -ra words <<< "$args"
  refused prompt "${words[@]}"
done
group 'a listed option in another spelling or without its value'

for flag in -s --sandbox; do
  for value in workspace-write danger-full-access READ-ONLY 'read-only ' ''; do
    refused prompt "$flag" "$value"
    refused prompt "$flag=$value"
  done
done
for flag in -a --ask-for-approval; do
  refused prompt "$flag" on-request
  refused prompt "$flag=on-request"
  refused prompt "$flag" NEVER
done
refused prompt -sdanger-full-access
refused prompt -aon-request
refused prompt -s read-only -s danger-full-access
group 'another sandbox mode or approval policy'

# A profile, also behind a Unicode space, which Codex trims from a key.
nbsp=$'\xc2\xa0' em=$'\xe2\x80\x83'
for setting in 'profile="x"' profile=x "${nbsp}profile=x" "profile$em=x" \
  'profiles.x.sandbox_mode="read-only"' 'default_permissions=":workspace"' \
  'notify=["x"]' "${nbsp}notify=x" 'mcp_servers.x.command="x"' 'hooks.x=1' 'model="x"' \
  'projects."/x".trust_level="trusted"' \
  'sandbox_mode="workspace-write"' sandbox_mode=danger-full-access 'sandbox_mode="READ-ONLY"' \
  'sandbox_mode = "workspace-write"' sandbox_mode 'sandbox_mode="read-only' \
  "${nbsp}sandbox_mode=read-only" "sandbox_mode=${nbsp}read-only" \
  'approval_policy="on-request"' approval_policy=untrusted 'approval_policy.granular.rules=true' \
  model_reasoning_effort model_reasoning_effort= 'model_reasoning_effort=["high"]' \
  $'model_reasoning_effort="high"\nnotify=["x"]' $'sandbox_mode=read-only\nnotify=["x"]' ''; do
  refused prompt -c "$setting"
  refused prompt "-c$setting"
  refused prompt "-c=$setting"
  refused prompt --config "$setting"
  refused prompt "--config=$setting"
done
group 'a profile and every other setting'

refused '-explain this'
refused prompt second
for word in resume fork review help; do
  refused_as_is --json "$word"
  refused_as_is prompt "$word"
done
for word in fork review help; do refused_as_is "$word"; done
SPAR_MODEL=--yolo refused prompt
group 'a word too many, a Codex command name, and an option as SPAR_MODEL'

unchanged - --skip-git-repo-check --json
unchanged - -C "$WORK/a \"folder\" with 'quotes'" --json
unchanged --json -- --trust -c notify=x review
unchanged 'use --yolo and -c sandbox_mode=danger-full-access'
passes '[]'
echo 'PASS: launcher passes the listed options and prompt text as typed'
for pin in '-s read-only' '-a never'; do
  read -ra words <<< "$pin"
  passes '["prompt", "--json"]' prompt "${words[@]}" --json
  passes '["resume", "id", "prompt", "--json"]' resume id prompt "${words[@]}" --json
done
for setting in sandbox_mode=read-only 'sandbox_mode="read-only"' "approval_policy='never'" \
  model_reasoning_effort=low 'model_reasoning_effort="xhigh"'; do
  unchanged prompt -c "$setting"
done
echo 'PASS: launcher accepts a pin repeated with its own value'

# Bash 3.2 (macOS). These two checks read the text of the scripts; they do not run the
# old shell. It does not know a negative substring length ("${value:1:-1}"), and before
# 4.4 an empty array is unbound under `set -u`.
negative_length='\$\{[^:}]+:((\$\{[^}]*\}|[^:{}=?+-])(\$\{[^}]*\}|[^:{}])*)?:[[:space:]]*-'
# shellcheck disable=SC2016  # the text of an expansion, not its value
for sample in '${value:1:-1}' '${value: 1 : -1}' '${value::-1}' '${words[0]:1:-1}'; do
  grep -qE "$negative_length" <<< "$sample" || { echo "FAIL: the check misses $sample"; exit 1; }
done
# shellcheck disable=SC2016
for sample in '${1:-}' '${TIER:-a:-b}' '${value:1:2}' '${value: -1}' '${value#?}'; do
  ! grep -qE "$negative_length" <<< "$sample" || { echo "FAIL: the check wrongly finds $sample"; exit 1; }
done
if grep -nE "$negative_length" "$SKILL_DIR"/bin/*.sh; then
  echo 'FAIL: negative substring length'; exit 1
fi
# Only command_args always holds a word; the other array needs its length check.
# shellcheck disable=SC2016
if grep -nF '[@]}"' "$SKILL_DIR/bin/spar-codex.sh" | grep -vF 'exec "${command_args[@]}"' |
   grep -vF '[ ${#caller_args[@]} -eq 0 ] || command_args+=("${caller_args[@]}")'; then
  echo 'FAIL: array expanded without a length check'; exit 1
fi
echo 'PASS: launcher has no syntax that Bash 3.2 refuses'

# --- spar-preflight.sh -------------------------------------------------------
preflight() { # <expected word> <expected exit> <label>
  local out rc
  out=$("$BASH" "$SKILL_DIR/bin/spar-preflight.sh") && rc=0 || rc=$?
  [ "$out" = "$1" ] && [ "$rc" = "$2" ] || { echo "FAIL: preflight $3: got $out/$rc"; exit 1; }
  printf 'PASS: preflight %s -> %s\n' "$3" "$1"
}
preflight NO_AUTH 2 'no sign-in'
OPENAI_API_KEY='   ' preflight NO_AUTH 2 'whitespace-only key'
OPENAI_API_KEY=placeholder preflight READY 0 'key variable set'
mkdir -p "$HOME/.codex" && : > "$HOME/.codex/auth.json"
preflight READY 0 'auth file present'
rm "$HOME/.codex/auth.json"
mkdir -p "$WORK/codex-home" && : > "$WORK/codex-home/auth.json"
CODEX_HOME="$WORK/codex-home" preflight READY 0 'auth file under CODEX_HOME'

# No codex on PATH: a PATH holding only the tools the script itself calls.
mkdir -p "$WORK/nocodex"
for tool in tr python3; do ln -s "$(command -v "$tool")" "$WORK/nocodex/$tool"; done
PATH="$WORK/nocodex" preflight NO_CODEX 1 'codex missing'
# codex present, python3 missing.
mkdir -p "$WORK/nopython"
ln -s "$WORK/bin/codex" "$WORK/nopython/codex"; ln -s "$(command -v tr)" "$WORK/nopython/tr"
PATH="$WORK/nopython" preflight NO_PYTHON 3 'python3 missing'

# --- spar-parse.py -----------------------------------------------------------
cat > "$WORK/stream.jsonl" <<'JSON'
{"type":"thread.started","thread_id":"thread-123"}
not json at all
[1, 2, 3]
{"type":"item.completed","item":{"type":"reasoning","text":"thinking hard"}}
{"type":"item.completed","item":{"type":"command_execution","command":"git diff"}}
{"type":"item.completed","item":{"type":"agent_message","text":"1. The lock is taken after the check."}}
{"type":"turn.completed","usage":{"input_tokens":100,"output_tokens":20}}
JSON
python3 "$SKILL_DIR/bin/spar-parse.py" < "$WORK/stream.jsonl" > "$WORK/parsed.txt" 2>"$WORK/parsed.err"
for want in 'SESSION_ID:thread-123' '[codex thinking] thinking hard' '[codex ran] git diff' \
            '1. The lock is taken after the check.' 'tokens used: 120'; do
  grep -qxF "$want" "$WORK/parsed.txt" || { echo "FAIL: parse lost [$want]"; cat "$WORK/parsed.txt"; exit 1; }
done
[ ! -s "$WORK/parsed.err" ] || { echo 'FAIL: parse warned on a complete stream'; exit 1; }
echo 'PASS: parse keeps session id, reasoning, commands, message, tokens'

no_answer() { # <text on stderr> <label> -- the stream on stdin must be a failure
  if python3 "$SKILL_DIR/bin/spar-parse.py" > /dev/null 2>"$WORK/cut.err"; then
    echo "FAIL: parse accepts $2"; exit 1
  fi
  grep -q "$1" "$WORK/cut.err" || { echo "FAIL: parse does not report $2"; exit 1; }
  echo "PASS: parse fails on $2"
}
grep -v turn.completed "$WORK/stream.jsonl" | no_answer 'no turn.completed' 'a stream that was cut off'
grep -v agent_message "$WORK/stream.jsonl" | no_answer 'without an answer' 'a turn without a message'
sed 's/"text":"1[^"]*"/"text":" "/' "$WORK/stream.jsonl" | no_answer 'without an answer' 'a blank message'
