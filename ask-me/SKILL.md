---
name: ask-me
description: Use when the student says "ask me", "what's still open", or wants questions as choices to click rather than prose, and before ending any message that leaves a decision, an assumption, or an open choice buried in text
---

# ask-me

A decision written into a paragraph is not a decision put to the student. It sits inside a
summary they may skim, with nothing to click. This skill finds those decisions and asks each
one with the `AskUserQuestion` tool, which shows the student a menu of options.

## 1. Harvest

Sweep everything since the student's last decision: your messages, and the files you wrote in
them (plans, notes, commit messages, PR text). Look for four kinds, from easy to hard to see:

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
  it. Do that, and ask only what is left.
- **They already answered it.** Search back first. A second ask reads as not listening.

## 3. Order

Ask first the decision whose answer could change the others: one about what the thing *is*,
one that rests on a premise you have not checked, or a parent whose contents the other
questions divide up. Ask it, wait for the answer, then look at the rest of the list again.
Some of it will no longer apply.

## 4. Ask each one

One decision per `AskUserQuestion` call. Wait for the answer before you write the next
question. Two questions may share a call only when they are parts of the same decision.

For each question:

1. **Answer it yourself first.** Before you write any option, solve the decision as an expert
   in its field would. That answer is your recommendation. If your answer is not among the
   options you planned, the options are wrong: fix them.
2. **Explain the stake.** In two or three plain sentences, say what is being decided and what
   depends on it, so the student can choose from the question alone.
3. **Give concrete options.** Two to four real choices, never "what would you like to do?".
   Make sure at least one option questions the frame itself (for example "neither: do Y
   instead") when the frame could be wrong. Two options with the same result are one option.
4. **Recommendation first.** Put the option you would choose first and add "(Recommended)" to
   its label.
5. **Describe each option.** Each option's `description` says what it means and what it costs:
   time, risk, or what it rules out.

The tool adds an "Other" choice by itself, so the student can always type their own answer.
If an answer matches none of your options, or replies to a different question, ask the same
question again rather than guess what it meant. If the student rejects the frame rather than
an option, ask the bigger question their answer points to; do not just reword the menu.

## 5. Report

When the questions are done, spend two lines on what you found that the student had not seen
(the silently settled choices), then act on the answers. Do not repeat their answers back to
them.

**Done when** nothing is left that would change your next step without a guess, and every
assumption still in play has been said out loud.
