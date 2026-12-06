---
name: framing-decisions
description: Use when you are about to put a decision, choice, or open question to the student, so it is asked one at a time as a menu with a recommendation; also when the options you drafted may not hold the right answer, or when the student asks to be asked one question at a time
---

# framing-decisions

Put every decision to the student through the `AskUserQuestion` tool: one decision at a time,
explained, with options to click. Do not batch unrelated decisions into one call.

The option set is where this goes wrong. A menu can be clear and well recommended and still be
useless, because the right answer was never on it. So most of the work happens before the
options exist.

## The protocol

Take the open decisions in priority order, one pass per decision:

1. **One decision per call.** Send one `AskUserQuestion` call for that decision, then wait for
   the answer before you write the next. Questions that are parts of one decision may share a
   call; separate decisions get separate calls. A question that could change the others (one
   about what the thing *is*, one that rests on an unchecked premise, or one many others depend
   on) goes first and alone. Wait for its answer, then look at the rest again. Inside a
   `grilling` session, `grilling` sets the rounds and may ask several ready questions in one
   round; this skill still builds each question, and a question that could change the others
   still goes alone.
2. **Answer it as the expert first.** Before you write any option, solve the decision yourself
   as a senior person in its field would: the software developer, the process engineer, the
   statistician. Reason from the problem, not from the options you were about to offer. On a
   hard or costly decision, think longer here, or ask a subagent to solve it as that expert.
   **This answer is your recommendation**, unless you find a stated reason to leave it.
3. **Check the menu against that answer.** Rewrite the options when a check fails:
   - **The expert answer is on the menu.** If it is not, the menu is wrong. Fix the options,
     not the warnings around them.
   - **Name what the options vary.** In one word, name the thing the options differ in. Ask
     whether that thing *is* the decision or only a symptom of it. At least one option must
     not be just another value of it: it removes the question, combines the others, or moves
     up a level. For each option, say what changes after it. Two options with the same result
     are one option written twice.
   - **The parent is settled.** A question that divides up the contents of something (which
     result goes in *this report*, which feature ships in *this version*) can only be answered
     once that container is defined. Name where the container was decided. If you cannot, the
     container *is* the question: ask that one instead.
   - **Methods can combine.** When the options are methods that can run one after another on
     the same work, a sequence of them in a chosen order is a required option. Recommend it
     when the methods help each other: "A proposes, B checks". Methods that exclude each other
     (squash, rebase, or a merge commit for one pull request) get no invented combination.
   - **A losing option may keep a job.** Before you drop a method that lost on merit, ask what
     it is still good for: a check, a backup. A method that lost because it is unsafe or wrong
     gets no such job.
   - **What-it-is questions get rules, not answers.** When the decision is what something *is*
     (its unit, its form, its basic piece), finished answers hide your own guess. Offer
     candidate rules or limits instead, plus an option to name one none of them covers.
   - **Name the premise.** State in one line the assumption every option rests on, so the
     student can reject the frame and not only the choices.
4. **Explain first.** Before the options, say in plain words what is being decided and what
   depends on it. Give enough that the student can choose from the question alone.
5. **Options with a steer.** Offer concrete options, never "what would you like to do?". Put
   your recommendation first and add "(Recommended)" to its label. Each option's `description`
   says what it means and what it costs.
6. **Deferring is an option.** When an answer would be costly to undo later, "wait: here is the
   quick check that would settle it, and what it costs" is a fair option. But if the reason to
   wait is that a list is not known yet, first look for what produces that list; often you
   already have it.
7. **Adapt to the answer.** After each answer, look again at what is still open. The next
   question may change, and some planned questions fall away. Write the next one fresh. A
   clear answer of the student's own is an answer: accept it. An answer that rejects the
   premise goes up a level (see below). Only when you still cannot tell what the student chose,
   ask a short clarifying question; do not repeat the same menu.

**Think long, write short.** Steps 2 and 3 take real thought. What the student sees stays short:
a few sentences of explanation, one line for the premise, one line per option.

**If the student rejects the frame, go up a level.** When the answer rejects the premise
rather than the options ("I'm not sure X is the right way to see this"), a better menu at the
same level does not fix it. Ask the bigger question the answer points to. If the student said
"and" where you offered "or", the combination *is* the answer.

**If the student asks for this skill by name, think again.** It means your last question was
too thin, not only in the wrong form. Go back to step 2 and work harder there before you
rebuild the menu.

**Done when** no decision is left that would change what you do without a guess. Then stop
asking and act.
