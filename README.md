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
| `README.md`, `SETUP.md` | Not skills; docs live at the root alongside skill folders |
