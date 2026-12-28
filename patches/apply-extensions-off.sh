#!/usr/bin/env bash
# Iris — extensions off by default on Linux (jegly 2026-12-28: "extentions shouldnt work on linux"; verified against 159.0.8154.112).
# WHY: an extension can read and change every page it is allowed on. Until now the switch "Turn off extensions"
#   (apply-privacy-toggles-2.sh) existed but was off, so extensions could be installed and used.
# AFTER: the pref behind that switch, extensions.disabled (prefs::kDisableExtensions), is true by default. Chromium reads it when a
#   profile starts (extensions::util::AreExtensionsDisabled): no extension is loaded and CrxInstaller refuses new ones.
#   The switch in Settings shows on; turning it off + restarting Iris brings extensions back. A choice someone already made
#   with the switch stays. Extensions installed before the update stay on disk but do not run.
# Desktop only in effect (Android has no extensions; the pref is registered there too and does nothing).
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
p = "chrome/browser/profiles/profile.cc"
old = "  registry->RegisterBooleanPref(prefs::kDisableExtensions, false);\n"
new = "  registry->RegisterBooleanPref(prefs::kDisableExtensions, true);  // Iris\n"
s = open(p).read()
if s.count(new) == 1 and s.count(old) == 0:
    print("SKIP already applied: %s (extensions off by default)" % p); sys.exit(0)
if s.count(old) != 1 or s.count(new) != 0:
    sys.stderr.write("ERROR: %s: kDisableExtensions default changed (drift?)\n" % p); sys.exit(1)
open(p, "w").write(s.replace(old, new)); print("OK   %s : extensions off by default" % p)
PY
echo "=== extensions off complete ==="
