#!/usr/bin/env python3
"""Turn `codex exec --json` output (stdin) into readable text (stdout).

Prints `SESSION_ID:<id>` for the thread, Codex's messages verbatim, its
reasoning as `[codex thinking] ...`, the commands it ran as `[codex ran] ...`,
and the token count of each finished turn. Exits 1, with the reason on stderr,
when no turn finished (the stream was cut off) or Codex sent no message.
"""
import json
import sys


def main(stream=sys.stdin, out=sys.stdout, err=sys.stderr):
    turns = 0
    answered = False
    for line in stream:
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except ValueError:
            continue
        if not isinstance(obj, dict):
            continue
        kind = obj.get("type", "")
        if kind == "thread.started":
            tid = obj.get("thread_id", "")
            if tid:
                print(f"SESSION_ID:{tid}", file=out, flush=True)
        elif kind == "item.completed" and isinstance(obj.get("item"), dict):
            item = obj["item"]
            itype = item.get("type", "")
            text = item.get("text", "")
            if itype == "reasoning" and text:
                print(f"[codex thinking] {text}\n", file=out, flush=True)
            elif itype == "agent_message" and text.strip():
                answered = True
                print(text, file=out, flush=True)
            elif itype == "command_execution" and item.get("command"):
                print(f"[codex ran] {item['command']}", file=out, flush=True)
        elif kind == "turn.completed":
            turns += 1
            usage = obj.get("usage") or {}
            tokens = usage.get("input_tokens", 0) + usage.get("output_tokens", 0)
            if tokens:
                print(f"\ntokens used: {tokens}", file=out, flush=True)
    if turns == 0:
        print("spar: Codex stopped before it finished its turn (no turn.completed event).",
              file=err, flush=True)
    elif not answered:
        print("spar: Codex finished its turn without an answer.", file=err, flush=True)
    return 0 if turns and answered else 1


if __name__ == "__main__":
    sys.exit(main())
