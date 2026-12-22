#!/usr/bin/env python3
"""Writes game/page_text.odin from plain text on stdin. The plain text is kept in the vault, not in this repo:
it would give away the ending to anyone reading the source."""
import sys
data = sys.stdin.read().rstrip("\n").encode("ascii")
out = [b ^ ((i * 37 + 91) & 255) for i, b in enumerate(data)]
rows = "\n".join("\t" + ", ".join(map(str, out[i:i + 24])) + "," for i in range(0, len(out), 24))
open("game/page_text.odin", "w").write(
    "// Made by tools/scramble.py. Scrambled so that reading the source does not spoil the ending.\npackage game\n\n"
    "PAGE_TEXT := [?]u8 {\n" + rows + "\n}\n")
