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

# A stub codex that prints the argv it was given, as JSON.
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
prefix = ['exec']
if args[0] == 'resume':
    prefix.append(args.pop(0))
if model:
    prefix += ['-m', model]
expected = prefix + ['-c', f'model_reasoning_effort="{effort}"'] + args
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

head -n 2 "$WORK/stream.jsonl" | python3 "$SKILL_DIR/bin/spar-parse.py" > /dev/null 2>"$WORK/cut.err"
grep -q 'No turn.completed' "$WORK/cut.err" || { echo 'FAIL: a cut-off stream is not reported'; exit 1; }
echo 'PASS: parse warns when no turn finished'
