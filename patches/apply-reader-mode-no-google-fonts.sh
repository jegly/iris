#!/usr/bin/env bash
# Iris — reader mode makes no request to Google (159 endpoint audit, jegly 2026-12-12: "Yes, fix both").
# The distilled page (components/web_distiller, chrome-distiller://; was components/dom_distiller before 159) loaded
#   https://fonts.googleapis.com/icon?family=Material+Icons          (icon font for the desktop settings dialog)
#   https://fonts.googleapis.com/css2?family=Lexend&family=Roboto    (text fonts)
# plus the font files from fonts.gstatic.com, every time a page was shown in reader mode / simplified view.
# - Both <link>s removed from web_distiller_viewer.html. Text: the CSS already falls back ('Roboto', sans-serif /
#   "Lexend", sans-serif) to system fonts.
# - The 6 icon glyphs (Material Icons code points / ligature) become plain characters that need no font:
#   E165 settings toggle -> "Aa", E5C5 drop-down -> U+25BE, E86C check (x3) -> U+2713, "close" -> U+2715.
#   The JS does not read their text (settings_dialog.js only listens to the dialog 'close' event).
# - CSP of the viewer (web_distiller_viewer_source.cc): style-src 'self' (no fonts.googleapis.com) and
#   font-src 'none' (no fonts.gstatic.com), so nothing can bring the requests back.
# Both platforms (shared component). STATUS 2026-12-12: copy-tested only, NOT compile-proven, not seen running.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
def edit(p, old, new, marker, label, count=1):
    s = open(p).read()
    if marker in s: print("SKIP already applied: %s (%s)" % (p, label)); return
    if s.count(old) != count: die("%s: anchor for %s found %d times, expected %d (drift?)" % (p, label, s.count(old), count))
    open(p, "w").write(s.replace(old, new)); print("OK   %s : %s" % (p, label))

H = "components/web_distiller/core/html/web_distiller_viewer.html"
edit(H,
     '  <link href="https://fonts.googleapis.com/icon?family=Material+Icons"\n'
     '      rel="stylesheet">\n',
     '  <!-- Iris: no Google icon font (apply-reader-mode-no-google-fonts.sh) -->\n',
     "Iris: no Google icon font", "icon font link")
edit(H,
     '  <link href="https://fonts.googleapis.com/css2?family=Lexend&family=Roboto&display=block"\n'
     '      rel="stylesheet" type="text/css">\n',
     '  <!-- Iris: no Google web fonts; system fonts are used (apply-reader-mode-no-google-fonts.sh) -->\n',
     "Iris: no Google web fonts", "web font link")
edit(H, '<i class="material-icons">&#xE165</i>', '<i class="material-icons">Aa</i>',
     '<i class="material-icons">Aa</i>', "settings icon")
edit(H, '<i class="material-icons" id="arrow-drop-down">&#xe5c5</i>',
     '<i class="material-icons" id="arrow-drop-down">&#x25BE;</i>',
     'id="arrow-drop-down">&#x25BE;</i>', "drop-down icon")
edit(H, '<i class="material-icons" aria-hidden="true">&#xE86c</i>',
     '<i class="material-icons" aria-hidden="true">&#x2713;</i>',
     'aria-hidden="true">&#x2713;</i>', "check icons", count=3)
edit(H, '<i class="material-icons">close</i>', '<i class="material-icons">&#x2715;</i>',
     '<i class="material-icons">&#x2715;</i>', "close icon")
s = open(H).read()
if "fonts.googleapis.com" in s or "fonts.gstatic.com" in s or "&#xE165" in s or "&#xE86c" in s:
    die("%s: a Google font reference or icon code point is left (drift?)" % H)

C = "components/web_distiller/content/browser/web_distiller_viewer_source.cc"
edit(C, '      return "style-src \'self\' https://fonts.googleapis.com;";\n',
     '      return "style-src \'self\';";  // Iris: no Google fonts\n',
     "style-src 'self';\";  // Iris", "CSP style-src")
edit(C, '      return "font-src https://fonts.gstatic.com;";\n',
     '      return "font-src \'none\';";  // Iris: no Google fonts\n',
     "font-src 'none';\";  // Iris", "CSP font-src")
PY
echo "=== reader mode without Google fonts complete ==="
