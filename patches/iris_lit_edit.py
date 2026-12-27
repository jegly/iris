# Copyright 2026 jegly. Licensed under the GNU General Public License v2.0 or later.
# Iris patch helper: edits of upstream WebUI templates that moved from X.html (html_to_wrapper input) to a checked-in
# Lit file X.html.ts (159: privacy_page, security_page). Upstream re-wrapped the markup while converting it (attributes
# joined or split across lines, `></cr-link-row>` split, 2 spaces less indent), so 158 anchors no longer match exactly.
# lit_edit() tries the exact anchor first, then the same anchor with whitespace made flexible: same characters in the
# same order, any whitespace run matches any whitespace run, and whitespace may appear between `>` and `<`.
# It must still match EXACTLY ONCE, otherwise the patch fails (drift). Whitespace inside Lit templates is not
# significant for layout here, so the inserted markup keeps its 158 indentation.
import os
import re
import sys


def _die(m):
    sys.stderr.write("ERROR: " + m + "\n")
    sys.exit(1)


def lit_path(p):
    """X.html -> X.html.ts when upstream moved the template (only if X.html is gone)."""
    if p.endswith(".html") and not os.path.exists(p) and os.path.exists(p + ".ts"):
        return p + ".ts"
    return p


def ws_regex(old):
    out = []
    for tok in re.split(r"(\s+)", old):
        if not tok:
            continue
        if tok.isspace():
            out.append(r"\s+")
        else:
            out.append(r"\s*".join(re.escape(x) for x in re.split(r"(?<=>)(?=<)", tok)))
    return "".join(out)


def lit_edit(p, old, new, marker, label):
    q = lit_path(p)
    s = open(q).read()
    if marker in s:
        print("SKIP already applied: %s (%s)" % (q, label))
        return
    if s.count(old) == 1:
        open(q, "w").write(s.replace(old, new, 1))
        print("OK   %s : %s" % (q, label))
        return
    hits = list(re.finditer(ws_regex(old), s))
    if len(hits) != 1:
        _die("%s: anchor for %s matched %d times even ignoring whitespace (drift?)" % (q, label, len(hits)))
    m = hits[0]
    open(q, "w").write(s[:m.start()] + new + s[m.end():])
    print("OK   %s : %s (whitespace-tolerant match)" % (q, label))


def maybe_lit_edit(p, old, new, marker, label):
    """For scripts' own edit(): returns True if the edit was handled here (template moved to .html.ts)."""
    if lit_path(p) != p or p.endswith(".html.ts"):
        lit_edit(p, old, new, marker, label)
        return True
    return False
