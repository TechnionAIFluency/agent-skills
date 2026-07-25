---
name: verify-setup
description: Use when a student needs to confirm their AI-fluency course environment is wired correctly, or when Claude Code is not finding the course skills
---

# verify-setup

Check the student's environment and report what is wired and what is not. Be concrete: for
every failure, give the exact command that fixes it. Do not fix anything without asking —
the point is that the student learns where the pieces are.

Run these checks and report each as PASS or FAIL:

1. **Skills directory is a symlink into a git repo.**
   `ls -ld ~/.claude/skills` and `readlink -f ~/.claude/skills`.
   PASS if it is a symlink resolving to a directory that is a git repo (`git -C <target>
   rev-parse --git-dir` succeeds). If it is a real directory rather than a symlink, say so —
   that is the most common setup mistake, and the fix is
   `mv ~/.claude/skills ~/.claude/skills.bak && ln -s ~/Code/agent-skills ~/.claude/skills`.

2. **This skill was discovered through that path.** If you are running, discovery works.
   Report which directory it resolved from.

3. **The clone is current.** `git -C ~/Code/agent-skills status -sb` and report whether the
   branch is behind its remote. If behind, the fix is `git -C ~/Code/agent-skills pull`.

4. **Git identity is configured.** `git config --get user.name` and `--get user.email`.
   Students will open pull requests for the project deliverable, so an unset identity is a
   problem worth catching now, not the night before submission.

5. **Claude Code version.** `claude --version`, reported for the record.

Close with a one-line verdict — "ready" or "N thing(s) to fix" — followed by the fixes as
copy-pasteable commands, in the order they should be run.
