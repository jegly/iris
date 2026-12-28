#!/usr/bin/env bash
# Iris — compiled-code cache split per site (jegly 2026-12-28; verified against 159.0.8154.112).
# WHY: the HTTP cache is already split by top-level site, the cache of prepared scripts is not: something embedded on many sites could
#   use load times to tell whether it was loaded elsewhere.
# AFTER: GeneratedCodeCache adds the network isolation key to its key (generated_code_cache.cc).
# LIMIT: pages with a temporary (transient) key are not split; upstream has a TODO there (crbug.com/40232395).
# COST: a script used on two sites is prepared twice. Linux + Android. Idea: Vanadium 0130.
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
EDITS = [
    ("net/base/features.cc",
     "BASE_FEATURE(kSplitCodeCacheByNetworkIsolationKey,\n             base::FEATURE_DISABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kSplitCodeCacheByNetworkIsolationKey,\n             base::FEATURE_ENABLED_BY_DEFAULT);  // Iris\n",
     "code cache split per site"),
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
echo "=== code cache split complete ==="
