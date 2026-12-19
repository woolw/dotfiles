"""Turn Breeze's task graphics into the Srcery OLED look.

Reads Breeze's tasks SVG on stdin and writes it back with element
opacities changed, so the colours still come from the colour scheme: the
active task keeps its accent line but loses most of its accent fill (a
faint tint instead of a solid orange block).

Usage: patch.py tasks < in.svg > out.svg
"""

import re
import sys

# (element id pattern, opacity to replace or None for any, new opacity);
# the first matching pattern wins
RULES = {
    "tasks": [
        (r"(?:[a-z]+-)?focus-\w+", ".45", ".08"),
    ],
}

# opacity in a style ("opacity:0.1") or as an attribute (opacity=".45"),
# but not fill-opacity or stroke-opacity
OPACITY = re.compile(r'((?<![\w-])opacity(?::|="))([.\d]+)')
TAG = re.compile(r"<(?:rect|path|g)\b[^>]*>", re.S)
ID = re.compile(r'\bid="([^"]+)"')


def main():
    which = sys.argv[1]
    svg = sys.stdin.read()
    changed = 0

    def patch_tag(match):
        nonlocal changed
        tag = match.group(0)
        found = ID.search(tag)
        if not found:
            return tag
        for pattern, old, new in RULES[which]:
            if re.fullmatch(pattern, found.group(1)):

                def replace(o):
                    nonlocal changed
                    if old is not None and float(o.group(2)) != float(old):
                        return o.group(0)
                    changed += 1
                    return o.group(1) + new

                return OPACITY.sub(replace, tag)
        return tag

    svg = TAG.sub(patch_tag, svg)
    if changed == 0:
        sys.exit(f"patch.py: nothing changed in {which}; did Breeze's SVG change?")
    sys.stdout.write(svg)


main()
