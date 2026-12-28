#!/usr/bin/env bash
# Iris — the network service never runs without its sandbox (jegly 2026-12-28; verified against 159.0.8154.112).
# WHY: apply-network-sandbox.sh sandboxes the network service on Linux. Upstream has a way out: if the sandboxed process fails to
#   start, or crashes before its first message, the browser writes net.network_service_failed_launch_major_version and starts the
#   service WITHOUT its sandbox until the next major version, without telling anyone (system_network_context_manager.cc).
# AFTER: upstream's own switch for that is off, so the launch watcher is never created and the way out is never taken.
# COST: where the sandbox really cannot start, pages do not load. Undo for a test:
#   --enable-features=RestartNetworkServiceUnsandboxedForFailedLaunch
# Effect on Linux only (Android's network service is not sandboxed by Iris). Idea: Tantalum (own patch there); this is a flip.
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
EDITS = [
    ("chrome/browser/browser_features.cc",
     "BASE_FEATURE(kRestartNetworkServiceUnsandboxedForFailedLaunch,\n             base::FEATURE_ENABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kRestartNetworkServiceUnsandboxedForFailedLaunch,\n             base::FEATURE_DISABLED_BY_DEFAULT);  // Iris\n",
     "no unsandboxed restart of the network service"),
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
echo "=== network sandbox no fallback complete ==="
