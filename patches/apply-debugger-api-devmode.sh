#!/usr/bin/env bash
# Iris — extensions can use the debugger API only in Developer mode (jegly 2026-12-28; verified against 159.0.8154.112).
# WHY: an extension with the "debugger" permission can read and control pages in other tabs. Remote debugging is already blocked
#   (apply-remote-debugging-guard.sh, apply-android-no-remote-debugging.sh); this was the way left open.
# AFTER: SimpleFeature answers kRequiresDeveloperMode for "debugger" unless Developer mode is on at chrome://extensions.
#   DevTools (F12) does not use this API. Desktop only (Android has no extensions). Idea: Trivalent.
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
EDITS = [
    ("extensions/common/extension_features.cc",
     "BASE_FEATURE(kDebuggerAPIRestrictedToDevMode,\n             base::FEATURE_DISABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kDebuggerAPIRestrictedToDevMode,\n             base::FEATURE_ENABLED_BY_DEFAULT);  // Iris\n",
     "debugger API needs Developer mode"),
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
echo "=== debugger API developer mode complete ==="
