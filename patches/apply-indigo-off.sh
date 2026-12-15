#!/usr/bin/env bash
# Iris — Indigo stays off (jegly 2026-12-12: "Yes, add it").
# Indigo (159, chrome/browser/indigo) is Google's experimental AI image-replacement feature: a context-menu entry,
# page action, onboarding dialog and an API client that signs in to Google (OAuthConsumerId::kIndigo). Its master
# switch features::kIndigo is DISABLED upstream in 159 and every entry point checks it (many with CHECK), so Iris only
# has to make sure it can never default to ON:
#  1) kIndigo: kept DISABLED_BY_DEFAULT with an Iris marker. If a later Chromium turns it ON (plain ENABLED form), this
#     script flips it back; any other new form (platform #if) -> ERROR, so a version bump cannot slip it through.
#  2) kIndigoContextMenu (ENABLED upstream, the right-click entry): flipped OFF too (second gate in
#     RenderViewContextMenu::CanAppendIndigoItem()).
# Nothing else can turn it on in Iris: no chrome://flags entry, no variations fetch, disable_fieldtrial_testing_config
# = true (the testing config has an "Indigo" study). Only an explicit --enable-features=Indigo would.
# STATUS 2026-12-12: copy-tested only, NOT compile-proven. Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import re, sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
p = "chrome/common/chrome_features.cc"
s = open(p).read()
MARK = "// Iris: Indigo stays off (apply-indigo-off.sh).\n"
OFF = "BASE_FEATURE(kIndigo, base::FEATURE_DISABLED_BY_DEFAULT);\n"
if MARK + OFF in s:
    print("SKIP already applied: %s (kIndigo off)" % p)
else:
    for form in (OFF, "BASE_FEATURE(kIndigo, base::FEATURE_ENABLED_BY_DEFAULT);\n"):
        if s.count(form) == 1:
            s = s.replace(form, MARK + OFF); print("OK   %s : kIndigo off" % p); break
    else:
        die("%s: BASE_FEATURE(kIndigo, ...) not in a known one-line form (drift? check upstream's default)" % p)
CM_OLD = "BASE_FEATURE(kIndigoContextMenu, base::FEATURE_ENABLED_BY_DEFAULT);\n"
CM_NEW = ("BASE_FEATURE(kIndigoContextMenu,\n"
          "             base::FEATURE_DISABLED_BY_DEFAULT);  // Iris: apply-indigo-off.sh\n")
if CM_NEW in s:
    print("SKIP already applied: %s (kIndigoContextMenu off)" % p)
elif s.count(CM_OLD) == 1:
    s = s.replace(CM_OLD, CM_NEW); print("OK   %s : kIndigoContextMenu off" % p)
else:
    die("%s: kIndigoContextMenu anchor not found exactly once (drift?)" % p)
open(p, "w").write(s)
PY
echo "=== Indigo off complete ==="
