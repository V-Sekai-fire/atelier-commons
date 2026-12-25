#!/usr/bin/env python3
"""Fail when an example payload in the AsyncAPI document does not fit the pattern or the constant of its own message.

The document is read line by line, with no YAML library: a message is a key four spaces in under `messages:`, its
`pattern:` or `const:` is under its `payload:`, and each example is a `- payload:` item. A message with examples and
neither a pattern nor a constant is not checked, and the run says how many there were.

Usage:
  check_asyncapi_examples.py [asyncapi.yaml]
"""

import re
import sys
from pathlib import Path

MESSAGE = re.compile(r"^    ([A-Za-z][A-Za-z0-9]*):\s*$")
RULE = re.compile(r"^        (pattern|const):\s*(.+)$")
EXAMPLE = re.compile(r"^        - payload:\s*(.*)$")


def scalar(text: str) -> str:
    """The value of a YAML scalar on one line: single-quoted, double-quoted or plain."""
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] == "'":
        return text[1:-1].replace("''", "'")
    if len(text) >= 2 and text[0] == text[-1] == '"':
        return bytes(text[1:-1], "utf-8").decode("unicode_escape")
    return text


def messages(lines: list[str]) -> dict[str, dict]:
    found: dict[str, dict] = {}
    inside = False
    name = None
    index = 0
    while index < len(lines):
        line = lines[index]
        index += 1
        if re.match(r"^  messages:\s*$", line):
            inside = True
            continue
        if inside and re.match(r"^  [A-Za-z]", line):
            inside = False
        if not inside:
            continue
        message = MESSAGE.match(line)
        if message:
            name = message.group(1)
            found[name] = {"rules": [], "examples": []}
            continue
        if name is None:
            continue
        rule = RULE.match(line)
        if rule:
            found[name]["rules"].append((rule.group(1), scalar(rule.group(2))))
            continue
        example = EXAMPLE.match(line)
        if example:
            value = example.group(1).strip()
            if value in (">-", ">", "|", "|-"):
                parts = []
                while index < len(lines) and (
                    lines[index].startswith("            ") or not lines[index].strip()
                ):
                    parts.append(lines[index].strip())
                    index += 1
                joiner = "\n" if value.startswith("|") else " "
                found[name]["examples"].append(
                    joiner.join(part for part in parts if part)
                )
            else:
                found[name]["examples"].append(scalar(value))
    return found


def main() -> int:
    document = Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "fdbserver/spatial_fabric/design/asyncapi.yaml"
    )
    found = messages(document.read_text(encoding="utf-8").splitlines())
    failures = []
    checked = 0
    unruled = 0
    for name, message in found.items():
        if message["examples"] and not message["rules"]:
            unruled += 1
        for example in message["examples"]:
            for kind, rule in message["rules"]:
                checked += 1
                fits = (
                    re.search(rule, example) is not None
                    if kind == "pattern"
                    else example == rule
                )
                if not fits:
                    failures.append(
                        f"{name}: the example {example!r} does not fit its {kind} {rule!r}"
                    )
    for failure in failures:
        print(f"FAIL: {failure}")
    if failures:
        return 1
    if not checked:
        print("FAIL: found no example with a pattern or a constant in the document")
        return 1
    print(f"check_asyncapi_examples: {checked} examples fit their pattern or constant")
    print(f"{unruled} messages have examples and no rule to hold them to")
    return 0


if __name__ == "__main__":
    sys.exit(main())
