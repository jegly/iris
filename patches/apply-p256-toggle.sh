#!/usr/bin/env bash
# Iris — settings toggle "Distrust P-256 certificate authorities now" (jegly 2026-12-12; wording approved that day).
# apply-p256-ca-distrust.sh adds the base::Feature IrisRejectNonLeafEcdsaP256Now (default OFF): ON = chains to a Chrome
# Root Store root with an ECDSA P-256 key on any non-leaf certificate are rejected now, instead of from 2027-03-15
# (the backported upstream date, which applies to everyone regardless of this toggle).
# This script wires the switch the user sees to that feature:
#  1) Local State pref "iris.tls.p256_distrust_now" (browser-wide, default false), registered next to the strict
#     post-quantum pref (SSLConfigServiceManager::RegisterPrefs, called from RegisterLocalState).
#  2) Startup: ChromeFeatureListCreator::ConvertFlagsToSwitches() (all platforms; runs after Local State is loaded and
#     before the FeatureList is built) appends IrisRejectNonLeafEcdsaP256Now to --enable-features when the pref is on.
#     The browser's feature state is passed to the network service (where the cert verifier runs), so a restart
#     applies it everywhere -> the label says "Restart Iris to apply."
#  3) Desktop: settings allowlist (prefs_util.cc) + toggle on the Iris hardening page, right under the strict
#     post-quantum toggle (Security group, from apply-iris-hardening-security.sh).
#  4) Android: Settings -> Privacy and security -> Iris switch after the strict post-quantum switch, and in the
#     "Network" topic group (apply-iris-hardening-page.sh).
# English-only labels like the strict post-quantum toggle (a new grit string rebuilds thousands of files).
# Needs (anchors): apply-p256-ca-distrust, apply-strict-pq-tls, apply-iris-hardening-page, apply-iris-hardening-security.
# STATUS 2026-12-12: copy-tested only, NOT compile-proven. Guarded; idempotent; fails loudly on drift.
set -euo pipefail
export IRIS_PATCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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

PREF = "iris.tls.p256_distrust_now"
FEATURE = "IrisRejectNonLeafEcdsaP256Now"
LABEL = "Distrust P-256 certificate authorities now"
SUB = ("Blocks sites whose certificate chain uses a P-256 CA key, ahead of Chrome's 15 March 2027 date. Many sites "
       "break today, including Google, GitHub and sites behind Cloudflare. Restart Iris to apply.")

# guard: the feature this toggle turns on exists (apply-p256-ca-distrust.sh)
if 'BASE_FEATURE(k%s' % FEATURE not in open("net/base/features.cc").read():
    die("net/base/features.cc: k%s missing (run apply-p256-ca-distrust.sh first)" % FEATURE)

# 1) pref registration (Local State)
M = "chrome/browser/ssl/ssl_config_service_manager.cc"
edit(M, "const char kIrisStrictPqTlsPref[] = \"iris.tls.strict_pq\";\n",
     "const char kIrisStrictPqTlsPref[] = \"iris.tls.strict_pq\";\n"
     "// Iris: Local State pref behind Settings -> \"%s\" (apply-p256-toggle.sh);\n"
     "// read at startup by ChromeFeatureListCreator.\n"
     "const char kIrisP256DistrustNowPref[] = \"%s\";\n" % (LABEL, PREF),
     "kIrisP256DistrustNowPref[]", "pref name constant")
edit(M, "  registry->RegisterBooleanPref(kIrisStrictPqTlsPref, true);\n",
     "  registry->RegisterBooleanPref(kIrisStrictPqTlsPref, true);\n"
     "  registry->RegisterBooleanPref(kIrisP256DistrustNowPref, false);\n",
     "RegisterBooleanPref(kIrisP256DistrustNowPref", "register pref (Local State, default false)")

# 2) startup: pref -> --enable-features
C = "chrome/browser/metrics/chrome_feature_list_creator.cc"
edit(C, '#include "base/command_line.h"\n',
     '#include "base/base_switches.h"  // Iris: switches::kEnableFeatures (P-256 toggle)\n'
     '#include "base/command_line.h"\n',
     '#include "base/base_switches.h"  // Iris', "include base_switches.h")
edit(C, "  about_flags::ConvertFlagsToSwitches(&flags_storage,\n"
        "                                      base::CommandLine::ForCurrentProcess(),\n"
        "                                      flags_ui::kAddSentinels);\n}\n",
     "  about_flags::ConvertFlagsToSwitches(&flags_storage,\n"
     "                                      base::CommandLine::ForCurrentProcess(),\n"
     "                                      flags_ui::kAddSentinels);\n"
     "\n"
     "  // Iris: Settings -> \"%s\" (Local State pref\n"
     "  // %s, apply-p256-toggle.sh). Read once per start, before the\n"
     "  // FeatureList is built; merged into any existing --enable-features value.\n"
     "  if (local_state_ && local_state_->GetBoolean(\"%s\")) {\n"
     "    base::CommandLine* iris_command_line =\n"
     "        base::CommandLine::ForCurrentProcess();\n"
     "    std::string iris_features =\n"
     "        iris_command_line->GetSwitchValueASCII(switches::kEnableFeatures);\n"
     "    if (!iris_features.empty()) {\n"
     "      iris_features += \",\";\n"
     "    }\n"
     "    iris_features += \"%s\";\n"
     "    iris_command_line->AppendSwitchASCII(switches::kEnableFeatures,\n"
     "                                         iris_features);\n"
     "  }\n"
     "}\n" % (LABEL, PREF, PREF, FEATURE),
     'GetBoolean("%s")' % PREF, "pref -> %s at startup" % FEATURE)

# 3) desktop: allowlist + toggle on the Iris hardening page
edit("chrome/browser/extensions/api/settings_private/prefs_util.cc",
     "  (*s_allowlist)[\"iris.tls.strict_pq\"] = settings_api::PrefType::kBoolean;\n",
     "  (*s_allowlist)[\"iris.tls.strict_pq\"] = settings_api::PrefType::kBoolean;\n"
     "  // Iris: Iris hardening -> \"%s\".\n"
     "  (*s_allowlist)[\"%s\"] = settings_api::PrefType::kBoolean;\n" % (LABEL, PREF),
     '(*s_allowlist)["%s"]' % PREF, "settings may read/write %s" % PREF)
H = "chrome/browser/resources/settings/privacy_page/iris_hardening_page.html"
PQ_END = ("        sub-label=\"Offers ML-KEM-1024 key exchange first and uses only AES-256 encryption. Some websites may "
          "not load. Restart Iris to apply it to all connections.\">\n"
          "    </settings-toggle-button>\n")
edit(H, PQ_END,
     PQ_END +
     "    <!-- Iris: P-256 CA distrust now (apply-p256-toggle.sh; English-only label, TODO localize) -->\n"
     "    <settings-toggle-button id=\"irisP256DistrustNow\" class=\"hr\"\n"
     "        pref-key=\"%s\"\n"
     "        label=\"%s\"\n"
     "        sub-label=\"%s\">\n"
     "    </settings-toggle-button>\n" % (PREF, LABEL, SUB),
     "irisP256DistrustNow", "Iris hardening page toggle")

# 4) Android: switch + Network group
J = "chrome/android/java/src/org/chromium/chrome/browser/privacy/settings/PrivacySettings.java"
edit(J, "        irisCategory.addPreference(irisStrictPqTls);\n",
     "        irisCategory.addPreference(irisStrictPqTls);\n"
     "        // Iris: \"%s\" (browser-wide Local State pref, apply-p256-toggle.sh).\n"
     "        ChromeSwitchPreference irisP256DistrustNow =\n"
     "                new ChromeSwitchPreference(getPreferenceManager().getContext());\n"
     "        irisP256DistrustNow.setKey(\"iris_p256_distrust_now\");\n"
     "        irisP256DistrustNow.setPersistent(false);\n"
     "        irisP256DistrustNow.setTitle(\"%s\");\n"
     "        irisP256DistrustNow.setSummary(\n"
     "                \"%s\");\n"
     "        org.chromium.components.prefs.PrefService irisP256LocalState =\n"
     "                org.chromium.chrome.browser.prefs.LocalStatePrefs.get();\n"
     "        irisP256DistrustNow.setEnabled(irisP256LocalState != null);\n"
     "        irisP256DistrustNow.setChecked(\n"
     "                irisP256LocalState != null && irisP256LocalState.getBoolean(\"%s\"));\n"
     "        irisP256DistrustNow.setOnPreferenceChangeListener(\n"
     "                (preference, newValue) -> {\n"
     "                    org.chromium.components.prefs.PrefService localState =\n"
     "                            org.chromium.chrome.browser.prefs.LocalStatePrefs.get();\n"
     "                    if (localState == null) return false;\n"
     "                    localState.setBoolean(\"%s\", (Boolean) newValue);\n"
     "                    return true;\n"
     "                });\n"
     "        irisCategory.addPreference(irisP256DistrustNow);\n" % (LABEL, LABEL, SUB, PREF, PREF),
     "irisP256DistrustNow", "Android Iris switch")
edit(J, '            {"Network", "iris_quic_off", "iris_strict_pq_tls"},\n',
     '            {"Network", "iris_quic_off", "iris_strict_pq_tls", "iris_p256_distrust_now"},\n',
     '"iris_strict_pq_tls", "iris_p256_distrust_now"}', "Android Network group")
PY
echo "=== P-256 distrust toggle complete ==="
