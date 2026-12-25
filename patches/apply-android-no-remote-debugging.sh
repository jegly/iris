#!/usr/bin/env bash
# Iris — Android: no USB web debugging (jegly 2026-12-25: "iris should have debugging turned off, in android and linux";
# verified against 159.0.8154.107).
# Before: ProcessInitializationHandler always opened the DevTools socket (chrome_devtools_remote). With USB debugging on, a
# computer the phone trusts could read and control every open tab. Desktop is covered by apply-remote-debugging-guard.sh.
# After: the socket is never opened. chrome://inspect on a computer no longer lists Iris on the phone.
# STATUS 2026-12-25: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
p = "chrome/android/java/src/org/chromium/chrome/browser/init/ProcessInitializationHandler.java"
s = open(p).read()
MARK = "// Iris: no USB web debugging"
if MARK in s: print("SKIP already applied: " + p); sys.exit(0)
old = ("                    mDevToolsServer.setRemoteDebuggingEnabled(\n"
       "                            true, DevToolsServer.Security.ALLOW_DEBUG_PERMISSION);\n")
new = ("                    " + MARK + " (apply-android-no-remote-debugging.sh).\n"
       "                    mDevToolsServer.setRemoteDebuggingEnabled(\n"
       "                            false, DevToolsServer.Security.DEFAULT);\n")
if s.count(old) != 1 or s.count("setRemoteDebuggingEnabled(") != 1:
    die("%s: remote debugging call not found exactly once (drift?)" % p)
q = "chrome/android/java/src/org/chromium/chrome/browser/DevToolsServer.java"
if "mRemoteDebuggingEnabled\n                        && mPrefService" not in open(q).read():
    die("%s: the enabled flag no longer decides (drift?)" % q)
open(p, "w").write(s.replace(old, new, 1)); print("OK   " + p)
PY
echo "=== Android remote debugging off complete ==="
