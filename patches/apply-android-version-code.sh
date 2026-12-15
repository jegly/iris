#!/usr/bin/env bash
# Iris — the APK versionCode rises with every Iris re-release on the same Chromium version (jegly 2026-12-15, for
# 0.0.0.16: "Patch to raise it").
# Why: Chromium 159 removed the gn arg android_override_version_code, so the APK uses Chromium's own code, which is the
# same for every Iris release on one Chromium version (0.0.0.15 = 159.0.8154.80 = 815408004 as shipped). Android and app updaters
# then don't see a re-release as an update.
# How (build/util/android_chrome_version.py, verified against 159.0.8154.80): versionCode =
# {BUILD}{3-digit PATCH}{package digit}{ABI digit}. Iris ships one APK (package CHROME = 0), so the package digit is
# free: it becomes the Iris re-release counter = Debian revision - 1 (IRIS_RELEASE in apply-deb-rebrand.sh; -1 -> 0,
# -2 -> 1 ...). 159.0.8154.80-2 -> 815408014 (built APK, checked with aapt2). Any newer Chromium patch or build still sorts higher (a patch step is
# +100, the counter adds at most 90). More than 10 releases on one Chromium version stops the script.
# Re-running after an IRIS_RELEASE bump updates the counter in place.
# Needs apply-deb-rebrand.sh's IRIS_RELEASE. Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REL=$(sed -n 's/^IRIS_RELEASE = "\([0-9]*\)".*/\1/p' "$DIR/apply-deb-rebrand.sh")
[ -n "$REL" ] || { echo "ERROR: IRIS_RELEASE not found in apply-deb-rebrand.sh" >&2; exit 1; }
cd "$SRC"
IRIS_REL="$REL" python3 - <<'PY'
import os, re, sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
counter = int(os.environ["IRIS_REL"]) - 1
if not 0 <= counter <= 9: die("Iris re-release counter %d out of range 0..9 (IRIS_RELEASE=%s)" % (counter, os.environ["IRIS_REL"]))
p = "build/util/android_chrome_version.py"
s = o = open(p).read()
for need in ("    'CHROME': 0,\n", "{full BUILD int}{3 digits: PATCH}{1 digit: package}{1 digit: ABIs}",
             "    base_version_code = (build_number * 1000 + patch_number) * 100\n"):
    if need not in s: die(p + ": expected text missing (drift): " + need.strip())
CONST = "_IRIS_RERELEASE = %d  # Iris (apply-android-version-code.sh): Debian revision - 1\n" % counter
if "_IRIS_RERELEASE = " in s:
    s = re.sub(r"_IRIS_RERELEASE = \d+  # Iris \(apply-android-version-code\.sh\): Debian revision - 1\n", CONST, s, count=1)
else:
    anchor = "_NEXT_BUILD_VERSION_CODE_DIFF = 50000\n"
    if s.count(anchor) != 1: die(p + ": anchor _NEXT_BUILD_VERSION_CODE_DIFF not found exactly once")
    s = s.replace(anchor, anchor + "\n# Iris: re-release counter in the package digit (Iris ships one APK, package CHROME = 0).\n" + CONST, 1)
    old = "        version_code_val = base_version_code + package_part + abi_part\n"
    if s.count(old) != 1: die(p + ": version_code_val line not found exactly once")
    s = s.replace(old, "        version_code_val = (base_version_code + package_part + abi_part +\n"
                       "                            _IRIS_RERELEASE * 10)  # Iris\n", 1)
if s != o: open(p, "w").write(s); print("OK   %s : Iris re-release counter %d" % (p, counter))
else: print("SKIP already applied: %s (counter %d)" % (p, counter))
PY
echo "=== Android versionCode counter complete ==="
