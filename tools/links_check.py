"""Every internal cross-reference in ARCHITECTURE.md must resolve to a real heading.

The specification is navigated by its links. A dead one is how a document starts lying about
itself: a section gets renamed or moved, and every reference to it silently points nowhere.
Prints "<total> <broken> <comma-separated broken anchors>".
"""

import os
import re
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "ARCHITECTURE.md"
src = open(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), path)).read()


def slug(heading):
    h = heading.strip().lower()
    h = re.sub(r"[`*]", "", h)
    h = re.sub(r"[^\w\s\-]", "", h)
    return re.sub(r"\s", "-", h)


anchors = {slug(m.group(2)) for m in re.finditer(r"^(#{2,5})\s+(.*)$", src, re.M)}
links = set(re.findall(r"\]\(#([^)]+)\)", src))
broken = sorted(x for x in links if x not in anchors)
print(len(links), len(broken), ",".join(broken))
sys.exit(1 if broken else 0)
