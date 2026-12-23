---
name: spar
description: Use when the student wants adversarial "try to break this" feedback from Codex on the current code, plan, or decision, wants a second opinion from a different model before committing to an approach, or wants a running sparring record for the project
argument-hint: "What should Codex challenge? (or: review [round-N] | log | reset)"
---

# spar

Get a second, hostile opinion from a different model. This skill asks OpenAI's Codex to find
every way your code, plan, or decision fails. A script runs Codex and saves both sides; you
compose the question. All worktrees of a repository share one store of rounds and one log. Codex
remembers earlier rounds only while you stay in the same checkout: from another worktree it
starts a new session, and the script says so.

## What it needs

- **The Codex CLI**, installed and signed in: `npm install -g @openai/codex`, then
  `codex login` (or set `OPENAI_API_KEY`). Check with `codex --version`.
- **python3** and **git**.

If one is missing, the round stops before anything is sent and prints the fix
(`NO_CODEX`, `NO_AUTH`, or `NO_PYTHON`). Tell the student the fix in one line and stop. Do not
install anything for them.

Every call asks Codex for its read-only mode, which is there to stop changes to files. We have not
shown that it limits what Codex reads: see step 0.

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

0. **Before the first round in a repository, tell the student what leaves the machine, and wait for
   a yes.** Ask once per repository: skip this step if the student already said yes here, or if the
   `where` folder already holds a `round-N-answer.md`. (A different repository that later stands at
   the same path counts as the same one, so set another `SPAR_SLUG` there.) Say this:

   > A spar round sends these to OpenAI, under your own Codex account: the question, the path of
   > this repository, the branch, the HEAD commit, and any file that Codex reads. We ask Codex to
   > run in read-only mode, which is meant to stop it from writing. We have not shown that it stops
   > Codex from reading files outside this repository. So do not run it on a machine folder with
   > secrets or other people's data. Shall I run it?

   Without a clear yes, do not run a round.

1. **Write the question** to a temporary file, for example
   `Q=$(mktemp "${TMPDIR:-/tmp}/spar-question-XXXXXX")`. Put in it:
   - the exact decision, plan, bug, diff, or code Codex should attack;
   - the files Codex should read, by path inside the repository;
   - anything that is NOT in the repository (the plan text, the student's constraints),
     pasted in full, because Codex cannot see this conversation;
   - what Codex should treat as fixed for this round.

2. **Run it**, in one Bash call, with a timeout of 10 minutes (Codex may take up to 9):

   ```bash
   ~/.claude/skills/spar/bin/spar-round.sh ask "$Q"
   ```

   The script checks the setup, takes the store's lock, checks that the store belongs to this
   repository, adds a header that asks Codex to attack and to stay out of skill folders,
   runs Codex, and saves the question and answer. After a good round its last two lines are
   `ROUND=<n>` and `ANSWER=<path>`. If it prints that Codex starts without its memory of earlier
   rounds, tell the student.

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

| Exit    | Meaning                                                           | What to do                                                                                                                                             |
| ------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 1, 2, 3 | Codex missing, not signed in, or no python3                       | Tell the student the printed fix                                                                                                                       |
| 4       | Wrong arguments, or a file could not be read or written           | Fix what the message names                                                                                                                             |
| 5       | Another round holds the lock                                      | Wait for it. If none is running (the last one was killed), run the `rmdir` command it prints                                                           |
| 6       | The store belongs to another repository with the same folder name | Set `SPAR_SLUG=<other-name>` and start again at step 0. Never use `reset` for this: it throws away the Codex session                                   |
| 7       | Codex failed, or stopped without an answer                        | Read the printed lines. If they say the session is not found, run `reset`, re-run, and tell the student that Codex's memory of earlier rounds was lost |
| 124     | Codex took more than 9 minutes                                    | Ask a narrower question                                                                                                                                |

## Settings

Environment variables, all optional: `SPAR_MODEL` (a Codex model name; default is Codex's
own), `SPAR_EFFORT` (reasoning effort, default `high`; `xhigh` for a harder review),
`SPAR_SLUG` (store name), `SPAR_HOME` (where stores live, default `~/.claude/spar`),
`SPAR_TIMEOUT` (seconds for Codex, default 540; needs the `timeout` or `gtimeout` command),
`SPAR_LOCK_WAIT` (seconds to wait for another round, default 30).

## Files

| Path                    | What it is                                                                 |
| ----------------------- | -------------------------------------------------------------------------- |
| `bin/spar-round.sh`     | Runs a round, logs it, resets the session                                  |
| `bin/spar-preflight.sh` | Checks Codex, its sign-in, and python3                                     |
| `bin/spar-binding.sh`   | Binds a store to one repository; refuses another with the same name        |
| `bin/spar-codex.sh`     | Calls `codex exec`, always asking for read-only; refuses unlisted options  |
| `bin/spar-parse.py`     | Turns Codex's JSON output into text; fails if there is no answer           |
| `test/ci.sh`            | All tests, against a stub `codex`: `bash ~/.claude/skills/spar/test/ci.sh` |
