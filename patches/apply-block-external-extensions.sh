#!/usr/bin/env bash
# Iris — other programs cannot add extensions (jegly 2026-12-28; verified against 159.0.8154.112).
# WHY: on Linux another program can drop a file in a system folder or in the profile's "External Extensions" folder and Chromium
#   then offers that extension (chrome/browser/extensions/external_provider_impl.cc).
# AFTER: the pref behind the BlockExternalExtensions policy is true by default, so those folders are not read. Installing extensions
#   by hand still works. Desktop only (Android has no extensions). Idea: Trivalent.
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
EDITS = [
    ("extensions/browser/extension_prefs.cc",
     "  registry->RegisterBooleanPref(pref_names::kBlockExternalExtensions, false);\n",
     "  registry->RegisterBooleanPref(pref_names::kBlockExternalExtensions,\n"
     "                                true);  // Iris\n",
     "external extension folders not read"),
]
todo = []
for path, old, new, what in EDITS:
    s = open(path).read()
    if s.count(new) == 1 and s.count(old) == 0:
        print("SKIP already applied: %s (%s)" % (path, what)); continue
    if s.count(old) != 1 or s.count(new) != 0:
        die("%s: %s changed (drift?)" % (path, what))
    todo.append((path, old, new, what))
for path, old, new, what in todo:
    s = open(path).read()
    open(path, "w").write(s.replace(old, new)); print("OK   %s : %s" % (path, what))
PY
echo "=== block external extensions complete ==="
