---
name: handoff
description: Use when a session is getting long or the student wants to stop and continue later, to write a handoff document that lets a fresh session pick up the work; use "load" to read the newest one back
argument-hint: "What will the next session work on? (or: load)"
---

# handoff

Write a handoff document so a fresh session can continue the work after `/compact` or in a new
session. Or, with `load`, read the newest handoff back.

The handoff goes into the student's project, in `docs/handoffs/`, so it stays with the work.
Run every command below from the project root: the folder `git rev-parse --show-toplevel`
prints, or the current folder if the project is not a git repo.

## Load

If the student typed `/handoff load`:

1. Find the newest file: `ls -1 docs/handoffs/*.md | sort | tail -n 1`. The file names start
   with the date and time, so the last one in sorted order is the newest.
2. If the folder is missing or empty, say so and stop.
3. Read that file and give the student a short summary: where the work stands and the first
   next step. Then continue from its **Next steps** and **Recommendation**.

## Write

1. Create the folder: `mkdir -p docs/handoffs`.
2. Pick a short topic in kebab-case, for example `parser-tests`.
3. Get the current date and time with `date +"%Y-%m-%d %H.%M.%S"`, and name the file
   `docs/handoffs/<date and time> handoff-<topic>.md`, for example
   `docs/handoffs/2026-12-06 14.05.33 handoff-parser-tests.md`.
4. Write the document with all six sections below, in order.
5. Print the handoff's full (absolute) path to the student. Always do this, even if a tool call already
   showed it.
6. Tell the student to run `/compact` (or start a new session), and to begin the next session
   with: `read the handoff at <path>`.

Do not commit the handoff. The student decides whether it belongs in git.

## Required sections

Every handoff has these six sections, in this order. Keep all six even for a small handoff;
scale each one to the work.

1. **Broad context.** Orient a reader who knows nothing: what this work is, why it matters,
   where it fits in the larger effort, and where it stands now (repo, branch, last commit,
   what is done, what passes, what is pushed). Give the thread of the whole effort, not only
   the last task. Point to files and links for detail rather than copying them.
2. **Standing items.** Every open thread, each with its state stated plainly: DONE, DEFERRED
   (and who or what will close it), BLOCKED on X, or WAITING on the student. Name what waits
   on the student (pushes, approvals, decisions) and what unblocks each blocker.
3. **Next steps.** The work the next session should do, in order. Spell out any order that
   matters: "do X before Y because …".
4. **Recommendation.** Your own call on how to do the next steps: where to start and why, the
   approach you would take, and the traps to avoid. Make the call; do not list neutral
   options.
5. **Insights from this session.** What you learned that the code and commits do not show:
   assumptions that turned out wrong, dead ends not worth trying again, decisions and why they
   were made. These are the easiest to lose and often the most valuable. If the insight will
   stay true long after this work, also put a copy where the project keeps lasting notes (its
   README, a `docs/` page, a decisions file) and give that path here.
6. **Suggested skills.** Skills the next session should use, each with one line on why. Type
   `/` in Claude Code to see the skills you have.

## Rules

- **Do not copy other documents.** Point to plans, issues, commits and diffs by path or link.
  Do write the thread that ties them together, which no single document holds.
- **Redact secrets.** No API keys, passwords, tokens, or personal data.
- **Arguments shape emphasis, not coverage.** If the student wrote something after `/handoff`,
  it describes what the next session will focus on. Weight the document toward it, but keep
  all six sections.
