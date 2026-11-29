---
name: writing-great-skills
description: Use when authoring, editing, reviewing, or shrinking a skill in this repo — its frontmatter, description, or the model-invoked vs user-invoked choice. Wraps writing-for-agents with this repo's skill conventions.
---

Authoring or editing a skill? The general craft — information hierarchy, progressive disclosure, completion criteria, pruning, leading words, the failure modes, and the model-invoked vs user-invoked mechanics — lives in [`writing-for-agents`](../writing-for-agents/SKILL.md) and its [`SKILL-MECHANICS.md`](../writing-for-agents/SKILL-MECHANICS.md). Read those first: a skill is just one kind of agent-read document, and **predictability** — the agent taking the same process every run — is the root virtue there too.

This skill adds only what is specific to a skill living in *this* repo.

## In this repo

- **Flat layout.** Every skill is a top-level `<name>/` folder holding a `SKILL.md`; reference
  files sit beside it in the same folder. No nesting by category.
- **The `description` is the trigger.** It is the only part of a skill the agent sees when it
  decides whether to load it, so write it as *when to use this* (the cases that should fire it),
  not *what this is*. The `name` in the frontmatter matches the folder name.
- **Invocation default.** Default to model-invoked, so the agent and other skills can reach it;
  set `disable-model-invocation: true` only for a skill fired solely by hand, and route a pile-up
  of those through a user-invoked router.
- **Add your own skill by making a folder.** Create `<name>/SKILL.md` with `name` and
  `description` frontmatter, and it is live in the next session; there is nothing to install.
  Skills copied from Matt Pocock's repo are listed in `THIRD_PARTY_NOTICES.md`; a skill you write
  is yours and stays out of that file.
