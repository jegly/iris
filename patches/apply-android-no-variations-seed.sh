#!/usr/bin/env bash
# Iris — Android never fetches Google's variations (Finch) seed (159 endpoint audit, jegly 2026-12-12: "Yes, fix both").
# A fetched seed is imported at the next start (ChromeFeatureListCreator::TakeInitialSeed ->
# VariationsSeedStore::ImportInitialSeed) and lets Google turn features on or off remotely, overriding Iris defaults.
# Upstream fetches it on first run from clientservices.googleapis.com when VersionInfo.isOfficialBuild() (TRUE for Iris
# release builds). Until now this was blocked only indirectly: Iris marks the first run as done
# (apply-vanadium-parity.sh, FirstRunStatus.getFirstRunFlowComplete() -> true) and has allowBackup=false (backup
# restore path). Now blocked directly, twice:
#  1. AsyncInitTaskRunner.shouldFetchVariationsSeedDuringFirstRun() -> false (the task never starts).
#  2. VariationsSeedFetcher.fetchSeed() returns at once (covers every caller, incl. ChromeBackupAgentImpl).
# Desktop needs nothing: VariationsService::IsFetchingEnabled() is false in unbranded builds without
# --variations-server-url. STATUS 2026-12-12: copy-tested only, NOT compile-proven.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
def edit(p, old, new, marker, label):
    s = open(p).read()
    if marker in s: print("SKIP already applied: %s (%s)" % (p, label)); return
    if s.count(old) != 1: die("%s: anchor for %s not found exactly once (drift?)" % (p, label))
    open(p, "w").write(s.replace(old, new, 1)); print("OK   %s : %s" % (p, label))

A = "chrome/android/java/src/org/chromium/chrome/browser/init/AsyncInitTaskRunner.java"
edit(A, "public abstract class AsyncInitTaskRunner {\n",
     "public abstract class AsyncInitTaskRunner {\n"
     "    private static final boolean IRIS_NO_VARIATIONS_SEED = true; // Iris: apply-android-no-variations-seed.sh\n",
     "IRIS_NO_VARIATIONS_SEED = true", "constant")
edit(A, "    boolean shouldFetchVariationsSeedDuringFirstRun() {\n        return VersionInfo.isOfficialBuild();\n",
     "    boolean shouldFetchVariationsSeedDuringFirstRun() {\n"
     "        if (IRIS_NO_VARIATIONS_SEED) return false; // Iris: no Google variations seed\n"
     "        return VersionInfo.isOfficialBuild();\n",
     "if (IRIS_NO_VARIATIONS_SEED) return false;", "first-run fetch off")

F = "components/variations/android/java/src/org/chromium/components/variations/firstrun/VariationsSeedFetcher.java"
edit(F, "public class VariationsSeedFetcher {\n",
     "public class VariationsSeedFetcher {\n"
     "    private static final boolean IRIS_NO_VARIATIONS_SEED = true; // Iris: apply-android-no-variations-seed.sh\n",
     "IRIS_NO_VARIATIONS_SEED = true", "constant")
edit(F, "        synchronized (sLock) {\n            if (!shouldFetchSeed()) {\n                return;\n            }\n",
     "        synchronized (sLock) {\n"
     "            if (IRIS_NO_VARIATIONS_SEED) return; // Iris: never fetch Google's variations seed\n"
     "            if (!shouldFetchSeed()) {\n                return;\n            }\n",
     "if (IRIS_NO_VARIATIONS_SEED) return;", "fetchSeed() off")
PY
echo "=== Android variations seed fetch off complete ==="
