---
name: ask-me
description: Use when the student says "ask me", "use AskUserQuestion", "what's still open", or wants questions as choices to click rather than prose, and before ending any message that leaves a decision, an assumption, or an open choice buried in text
---

# ask-me

A decision written into a paragraph is not a decision put to the student. It sits inside a
summary they may skim, with nothing to click. This skill finds those decisions and asks each
one with the `AskUserQuestion` tool, which shows the student a menu of options.

Division of labour: [`framing-decisions`](../framing-decisions/SKILL.md) builds one question
well. **This skill decides what to ask and in what order.** Use `framing-decisions` for every
question you ask; how to write a single question is not repeated here.

## 1. Harvest

Sweep everything since the student's last decision: your messages, and the files you wrote in
them (plans, specs, handoff notes, commit messages, PR text). Look for four kinds, from easy to
hard to see:

- **Asked in prose.** A question mark inside a paragraph: "Should I…", "do you want…", "one
  open question is…".
- **Softened.** "Let me know if you'd rather…", "happy to change this", "I went with X for
  now". A decision handed over with nothing to click.
- **Deferred.** "We can decide that later", a TODO, an open row in a plan, a `?` in a table.
- **Settled silently.** A choice you made without saying so, where the other way was also
  sensible on what you knew. The student never saw it, so they cannot ask about it. These are
  the most valuable catch. To find them, ask of each non-trivial thing you built: what else
  could this have been, and did I have a stated reason to rule that out?

If the student invoked this skill by name, the last message buried something. Sweep all of
it, not only the sentence with the question mark.

## 2. Cut

Drop a candidate if any of these is true. Asking it wastes the student's attention.

- **It changes nothing.** Both answers lead to the same next action. State the assumption in
  one line and move on.
- **You can settle it yourself.** Reading a file, the code, or running a quick command answers
  it. Do that (see [`probe`](../probe/SKILL.md)), and ask only what is left.
- **They already answered it.** Search back first. A second ask reads as not listening.

## 3. Order

Ask first the decision whose answer could change the others: one about what the thing *is*,
one that rests on a premise you have not checked, or a parent whose contents the other
questions divide up. Ask it, wait for the answer, then look at the rest of the list again.
Some of it will no longer apply.

## 4. Ask

One `AskUserQuestion` call per decision, written by the steps in `framing-decisions`. Wait for
each answer before you write the next question.

## 5. Report

When the questions are done, spend two lines on what you found that the student had not seen
(the silently settled choices), then act on the answers. Do not repeat their answers back to
them.

An answer that overrode your recommendation shows a default you held without knowing it. Name
each such override in one line, so the student can add it to their `CLAUDE.md` if it should
hold next time.

**Done when** nothing is left that would change your next step without a guess, and every
assumption still in play has been said out loud.
