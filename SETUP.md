# Setup

The full path, for a machine that has never run Claude Code.

## 1. Install Claude Code

Follow the current instructions at <https://docs.claude.com/en/docs/claude-code>. Confirm it
works before going further:

```bash
claude --version
```

## 2. Clone this repo

Clone into `~/Code/agent-skills`. The path is a convention, not a requirement — but if you
put it elsewhere, use your path consistently in step 3.

```bash
mkdir -p ~/Code
git clone https://github.com/TechnionAIFluency/agent-skills ~/Code/agent-skills
```

**Clone, do not fork.** You will pull updates throughout the semester; a fork adds a sync
step you do not need. You will still commit your own skills locally, and push them to your
own branch if you want them reviewed.

## 3. Symlink it as your skills directory

```bash
# If ~/.claude/skills already exists, move it aside first:
[ -e ~/.claude/skills ] && mv ~/.claude/skills ~/.claude/skills.bak

ln -s ~/Code/agent-skills ~/.claude/skills
```

Why a symlink rather than a copy: your skills stay under version control, and `git pull`
updates them in place with nothing to reinstall.

## 4. Verify

Start Claude Code in any directory and run:

```
/verify-setup
```

It checks that the symlink resolves, that skills are being discovered, and that git is
configured — and tells you exactly what to fix if not.

## Windows

Use WSL2 and follow the Linux path above from inside your WSL home directory. Symlinks
created on the Windows side do not reliably work from WSL, so keep the clone inside WSL.
