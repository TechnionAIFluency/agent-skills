---
name: spar
description: Use when the student wants adversarial "try to break this" feedback from Codex on the current code, plan, or decision, wants a second opinion from a different model before committing to an approach, or wants a running sparring record for the project
argument-hint: "What should Codex challenge? (or: review [round-N] | log | reset)"
---

# spar

Get a second, hostile opinion from a different model. This skill asks OpenAI's Codex to find
every way your code, plan, or decision fails, and keeps one Codex session per project so it
remembers earlier rounds. You compose the question; a script runs Codex and saves both sides.

## What it needs

- **The Codex CLI**, installed and signed in: `npm install -g @openai/codex`, then
  `codex login` (or set `OPENAI_API_KEY`). Check with `codex --version`.
- **python3** and **git**.

If one is missing, the round stops before anything is sent and prints the fix
(`NO_CODEX`, `NO_AUTH`, or `NO_PYTHON`). Tell the student the fix in one line and stop. Do not
install anything for them.

What a round sends: your question, and whatever files of the repository Codex chooses to read.
They go to OpenAI under the student's own Codex account. Codex runs read-only: it can read the
repository, not change it.

## Commands

- `/spar <topic>`: run a new round.
- `/spar review [round-N]`: show the latest answer again, or the one for round N.
- `/spar log`: show `sparring-log.md`.
- `/spar reset`: forget the Codex session, so the next round starts fresh. The saved rounds
  stay. Use it when Codex starts repeating itself or losing earlier context.

All of them use [`bin/spar-round.sh`](bin/spar-round.sh), run from inside the repository under
review. The skill folder is `~/.claude/skills/spar`:

```bash
SPAR=~/.claude/skills/spar/bin/spar-round.sh
"$SPAR" where     # the store folder: ~/.claude/spar/<repo name>/
```

`review` and `log` only read files in that folder: `* round-N-answer.md` and
`sparring-log.md`.

## A round

1. **Write the question** to a temporary file, for example
   `Q=$(mktemp "${TMPDIR:-/tmp}/spar-question-XXXXXX.md")`. Put in it:
   - the exact decision, plan, bug, diff, or code Codex should attack;
   - the files Codex should read, by path inside the repository;
   - anything that is NOT in the repository (the plan text, the student's constraints),
     pasted in full, because Codex cannot see this conversation;
   - what Codex should treat as fixed for this round.

2. **Run it**, in one Bash call, with a timeout of at least 11 minutes (Codex may take up to
   10):

   ```bash
   ~/.claude/skills/spar/bin/spar-round.sh ask "$Q"
   ```

   The script checks the setup, takes the store's lock, checks that the store belongs to this
   repository, adds a header that tells Codex to attack and to stay out of skill folders,
   runs Codex, and saves the question and answer. Its last two lines are `ROUND=<n>` and
   `ANSWER=<path>`.

3. **Log it.** Read the answer, then write a one-line verdict from what Codex actually said:

   ```bash
   ~/.claude/skills/spar/bin/spar-round.sh log <n> "<topic>" "<one-line verdict>"
   ```

4. **Present it**:

   ```text
   CODEX SAYS (/spar round-N):
   ------------------------------------------------------------
   <answer file content, verbatim>
   ------------------------------------------------------------
   Recommendation: <one sentence engaging one specific Codex finding>
   ```

Codex is a second opinion, not a judge. Check each finding against the code before you act
on it, and say which ones you found to be wrong.

## When it fails

The script exits non-zero and records nothing for a failed round. Act on the exit code:

| Exit    | Meaning                                                           | What to do                                                                                                               |
| ------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| 1, 2, 3 | Codex missing, not signed in, or no python3                       | Tell the student the printed fix                                                                                         |
| 5       | Another round holds the lock                                      | Wait for it; if none is running, remove the `.lock` folder it names                                                      |
| 6       | The store belongs to another repository with the same folder name | Re-run with `SPAR_SLUG=<other-name>` set. Never use `reset` for this: it throws away the Codex session                   |
| 124     | Codex took more than 10 minutes                                   | Ask a narrower question                                                                                                  |
| other   | Codex's own error, first lines shown                              | If it says the session is not found, run `reset`, re-run, and tell the student Codex's memory of earlier rounds was lost |

## Settings

Environment variables, all optional: `SPAR_MODEL` (a Codex model name; default is Codex's
own), `SPAR_EFFORT` (reasoning effort, default `high`; `xhigh` for a harder review),
`SPAR_SLUG` (store name), `SPAR_HOME` (where stores live, default `~/.claude/spar`),
`SPAR_TIMEOUT` (seconds, default 600).

## Files

| Path                    | What it is                                                                 |
| ----------------------- | -------------------------------------------------------------------------- |
| `bin/spar-round.sh`     | Runs a round, logs it, resets the session                                  |
| `bin/spar-preflight.sh` | Checks Codex, its sign-in, and python3                                     |
| `bin/spar-binding.sh`   | Binds a store to one repository; refuses another with the same name        |
| `bin/spar-codex.sh`     | Calls `codex exec` with the model and effort settings                      |
| `bin/spar-parse.py`     | Turns Codex's JSON output into readable text                               |
| `test/ci.sh`            | All tests, against a stub `codex`: `bash ~/.claude/skills/spar/test/ci.sh` |
