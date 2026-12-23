# agent-skills — starter kit for *AI Fluency and Agentic Methods for Engineers*

A **skill** is a folder with a `SKILL.md` in it: a named, reusable set of instructions your
agent loads on demand. This repo is the course's starter kit. You clone it once and symlink
it as your Claude Code skills directory, so every skill here — and every skill you add
yourself during the course — is available in every session.

## Quick start

```bash
# 1. Clone it (clone, don't fork — you'll pull updates during the semester)
git clone https://github.com/TechnionAIFluency/agent-skills ~/Code/agent-skills

# 2. Make it your Claude Code skills directory
ln -s ~/Code/agent-skills ~/.claude/skills

# 3. Verify — start Claude Code anywhere and type:
#      /verify-setup
```

If `/verify-setup` reports everything green, you are set up correctly. If you already have a
`~/.claude/skills` directory, move it aside first (`mv ~/.claude/skills ~/.claude/skills.bak`)
— the symlink needs that path free.

## Skills by lecture

Call any skill by typing `/name` in Claude Code. Skills marked *auto* also load on their own when
the agent sees a matching task; the others run only when you type them.

| Lecture | Skill | What it is for | How to call it |
|---|---|---|---|
| 5 | `writing-for-agents` | The craft of any document an agent reads: `AGENTS.md`/`CLAUDE.md`, skills, pointers, pruning | `/writing-for-agents` (auto) |
| 5 | `writing-great-skills` | Writing or editing a skill in this repo: frontmatter, the description as trigger, invocation | `/writing-great-skills` (auto) |
| 5 | `writing-git-commits` | Short commit messages and one logical change per commit | `/writing-git-commits` (auto) |
| 5 | `domain-modeling` | Build the project's glossary (`GLOSSARY.md`) and record decisions as ADRs | `/domain-modeling` (auto) |
| 5 | `show-me` | Make the agent show you something as one readable HTML page | `/show-me` |
| 6 | `grill-me` | Shortcut: start a grilling session on your plan or design | `/grill-me` |
| 6 | `grilling` | A relentless interview, in rounds, until the plan has no open branch | `/grilling` (auto) |
| 6 | `grill-with-docs` | Grilling that also writes the glossary and ADRs as decisions settle | `/grill-with-docs` (auto) |
| 6 | `to-spec` | Turn the conversation so far into a written spec, with no further interview | `/to-spec` |
| 6 | `probe` | Check a load-bearing premise with a cheap test before you build on it | `/probe` (auto) |
| 6 | `ask-me` | Find decisions the agent left buried in prose and ask you each one as a menu | `/ask-me` (auto) |
| 6 | `framing-decisions` | Build one good question: the expert answer first, then a menu that can hold it | `/framing-decisions` (auto) |
| 6 | `handoff` | Write a handoff note into `docs/handoffs/` so a fresh session can continue the work | `/handoff` (auto) |
| 6 | `spar` | Ask Codex, a second model, to attack your code, plan, or decision; keeps a per-project record (needs the Codex CLI; sends your question and the files Codex reads to OpenAI) | `/spar` (auto) |
| 6 | `meta-analysis` | Post-mortem of a long agent session or project: what changed its course and why, with a trajectory chart | `/meta-analysis` |

Some skills here come from Matt Pocock's `mattpocock/skills` under the MIT license; see
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## Pulling updates

```bash
git -C ~/Code/agent-skills pull
```

New skills appear immediately; there is nothing to reinstall.

## Adding your own skill

Make a directory with a `SKILL.md` that opens with YAML frontmatter:

```markdown
---
name: my-skill
description: Use when ... (this line is how the agent decides to load it)
---

Instructions the agent should follow when this skill is invoked.
```

The `description` is doing real work — it is the only part the agent sees when deciding
whether a skill applies, so write it as *when to use this*, not *what this is*.

## Layout

| Path | What it is |
|---|---|
| `verify-setup/` | Checks your environment is wired correctly — run this first |
| `<skill>/` | One folder per skill in the lecture table above, each with its `SKILL.md` |
| `<skill>/bin/`, `<skill>/test/` | Scripts a skill runs, and their tests (`bash <skill>/test/ci.sh`) — `spar`, `meta-analysis` |
| `THIRD_PARTY_NOTICES.md` | License notice for the skills copied from Matt Pocock's repo |
| `README.md`, `SETUP.md` | Not skills; docs live at the root alongside skill folders |
