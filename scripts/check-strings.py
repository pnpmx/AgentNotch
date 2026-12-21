#!/usr/bin/env python3
"""Every string passed to tr("…") needs an entry in the translation table, and
every entry needs a use. The regression suite checks the translations themselves."""
import pathlib
import re
import sys

sources = pathlib.Path(__file__).resolve().parent.parent / "Sources" / "AgentNotch"
literal = r'"((?:[^"\\]|\\.)*)"'
table = (sources / "L10n.swift").read_text()
rows = [line.strip().split(" | ") for line in table.split('#"""')[1].split('"""#')[0].strip().splitlines()]
for row in rows:
    if len(row) != 6:
        sys.exit(f"expected six languages: {row[0]}")
keys = {row[0].replace('"', '\\"') for row in rows}
code = "\n".join(p.read_text() for p in sources.glob("*.swift"))
used = set(re.findall(r'\btr\(\s*' + literal, code))
# A choice inside the call: tr(flag ? "A" : "B")
used |= {s for call in re.findall(r'\btr\([^"\n]*\?\s*' + literal + r'\s*:\s*' + literal, code) for s in call}
# Labels returned as keys and translated by the caller.
used |= set(re.findall(r'return ' + literal, code[code.index("enum AgentEffort"):code.index("enum UsageParseError")])) if "enum AgentEffort" in code else set()
missing, unused = sorted(used - keys), sorted(keys - used)
for text in missing:
    print("not translated:", text)
for text in unused:
    print("not used:", text)
sys.exit(1 if missing or unused else 0)
