#!/usr/bin/env bash
# Iris — Android switch "Strict memory tagging (MTE)", OFF by default (jegly 2026-12-15: "can u enable it so its a
# toggle off by default in iris hardening settings in android"; Pixel 11 Pro Fold with Advanced Protection on).
# Chromium's Android default (verified against 159.0.8154.80, base/allocator/partition_alloc_features.cc +
# partition_alloc_support.cc): PartitionAllocMemoryTagging ON with enabled-processes=non-renderer, memtag-mode=async,
# PartitionAllocPermissiveMte ON (a tag fault is reported, not fatal). The APK manifest already asks for
# android:memtagMode="async", so the process starts with MTE available.
# With the switch ON (= what the gn arg use_full_mte=true would do for everyone, which is why it is not a gn arg):
#   --enable-features=PartitionAllocMemoryTagging:enabled-processes/all-processes/memtag-mode/sync
#   --disable-features=PartitionAllocPermissiveMte
# -> tagging in every process INCLUDING renderers, sync mode (stops at the faulting access), and a tag mismatch crashes
# the process. Feature params reach the child processes through Chromium's normal field-trial state (same path as the
# chrome://flags entry "partition-alloc-memory-tagging").
# Phones without MTE switched on (Developer options > Memory Tagging Extension, or Advanced Protection): Chromium logs
# "Failed to enable memory tagging due to MTE disabled at startup" and runs untagged (partition_alloc_support.cc).
# Plumbing like apply-p256-toggle.sh:
#  1) Local State pref "iris.security.full_mte" (default false), registered next to the P-256 pref.
#  2) Startup: ChromeFeatureListCreator::ConvertFlagsToSwitches() (after Local State is loaded, before the FeatureList
#     is built), Android only, appends the two values above. Restart Iris to apply.
#  3) Android: Settings -> Privacy and security -> Iris, own group "Memory safety". No desktop switch.
# English-only labels like the other Iris switches (a new grit string rebuilds thousands of files). TODO localize.
# Needs (anchors): apply-p256-toggle.sh, apply-iris-hardening-page.sh. Run after them.
# STATUS 2026-12-15: copy-tested only, NOT compile-proven, not seen on a phone.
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

PREF = "iris.security.full_mte"
ENABLE = "PartitionAllocMemoryTagging:enabled-processes/all-processes/memtag-mode/sync"
DISABLE = "PartitionAllocPermissiveMte"
LABEL = "Strict memory tagging (MTE)"
SUB = ("Checks memory in every Iris process, including websites, and closes the tab at the first memory error. "
       "Needs a phone with MTE turned on, for example with Advanced Protection. Can use more battery. "
       "Restart Iris to apply.")

# guard: the Chromium names this switch relies on still exist with the expected Android defaults
F = open("base/allocator/partition_alloc_features.cc").read()
for need in ('BASE_FEATURE(kPartitionAllocMemoryTagging,', 'BASE_FEATURE(kPartitionAllocPermissiveMte,',
             'kPAFeatureEnabledProcessesStr[] = "enabled-processes"', 'kAllProcessesStr[] = "all-processes"',
             '&kPartitionAllocMemoryTagging, "memtag-mode"', '{MemtagMode::kSync, "sync"}'):
    if need not in F: die("base/allocator/partition_alloc_features.cc: '%s' missing (drift)" % need)
if 'android:memtagMode="async"' not in open("chrome/android/java/AndroidManifest.xml").read():
    die('chrome/android/java/AndroidManifest.xml: android:memtagMode="async" missing (drift)')

# 1) pref registration (Local State)
M = "chrome/browser/ssl/ssl_config_service_manager.cc"
edit(M, 'const char kIrisP256DistrustNowPref[] = "iris.tls.p256_distrust_now";\n',
     'const char kIrisP256DistrustNowPref[] = "iris.tls.p256_distrust_now";\n'
     '// Iris: Local State pref behind the Android switch "%s"\n'
     '// (apply-mte-toggle.sh); read at startup by ChromeFeatureListCreator.\n'
     'const char kIrisFullMtePref[] = "%s";\n' % (LABEL, PREF),
     "kIrisFullMtePref[]", "pref name constant")
edit(M, "  registry->RegisterBooleanPref(kIrisP256DistrustNowPref, false);\n",
     "  registry->RegisterBooleanPref(kIrisP256DistrustNowPref, false);\n"
     "  registry->RegisterBooleanPref(kIrisFullMtePref, false);\n",
     "RegisterBooleanPref(kIrisFullMtePref", "register pref (Local State, default false)")

# 2) startup: pref -> feature switches (Android only)
C = "chrome/browser/metrics/chrome_feature_list_creator.cc"
P256_END = ('    iris_features += "IrisRejectNonLeafEcdsaP256Now";\n'
            "    iris_command_line->AppendSwitchASCII(switches::kEnableFeatures,\n"
            "                                         iris_features);\n"
            "  }\n")
edit(C, P256_END,
     P256_END +
     "\n"
     "#if BUILDFLAG(IS_ANDROID)\n"
     "  // Iris: Android switch \"%s\" (Local State pref %s,\n"
     "  // apply-mte-toggle.sh): memory tagging in every process including renderers,\n"
     "  // sync mode, and a tag mismatch is fatal (Chromium's default: non-renderer,\n"
     "  // async, permissive). Merged into any existing feature switches.\n"
     "  if (local_state_ && local_state_->GetBoolean(\"%s\")) {\n"
     "    base::CommandLine* iris_mte_command_line =\n"
     "        base::CommandLine::ForCurrentProcess();\n"
     "    auto iris_append = [iris_mte_command_line](const char* name,\n"
     "                                               const char* value) {\n"
     "      std::string list = iris_mte_command_line->GetSwitchValueASCII(name);\n"
     "      if (!list.empty()) {\n"
     "        list += \",\";\n"
     "      }\n"
     "      list += value;\n"
     "      iris_mte_command_line->AppendSwitchASCII(name, list);\n"
     "    };\n"
     "    iris_append(switches::kEnableFeatures,\n"
     "                \"%s\");\n"
     "    iris_append(switches::kDisableFeatures, \"%s\");\n"
     "  }\n"
     "#endif  // BUILDFLAG(IS_ANDROID)\n" % (LABEL, PREF, PREF, ENABLE, DISABLE),
     'GetBoolean("%s")' % PREF, "pref -> MTE feature switches at startup")

# 3) Android: switch + own group
J = "chrome/android/java/src/org/chromium/chrome/browser/privacy/settings/PrivacySettings.java"
edit(J, "        irisCategory.addPreference(irisP256DistrustNow);\n",
     "        irisCategory.addPreference(irisP256DistrustNow);\n"
     "        // Iris: \"%s\" (browser-wide Local State pref, apply-mte-toggle.sh).\n"
     "        ChromeSwitchPreference irisFullMte =\n"
     "                new ChromeSwitchPreference(getPreferenceManager().getContext());\n"
     "        irisFullMte.setKey(\"iris_full_mte\");\n"
     "        irisFullMte.setPersistent(false);\n"
     "        irisFullMte.setTitle(\"%s\");\n"
     "        irisFullMte.setSummary(\n"
     "                \"%s\");\n"
     "        org.chromium.components.prefs.PrefService irisMteLocalState =\n"
     "                org.chromium.chrome.browser.prefs.LocalStatePrefs.get();\n"
     "        irisFullMte.setEnabled(irisMteLocalState != null);\n"
     "        irisFullMte.setChecked(\n"
     "                irisMteLocalState != null && irisMteLocalState.getBoolean(\"%s\"));\n"
     "        irisFullMte.setOnPreferenceChangeListener(\n"
     "                (preference, newValue) -> {\n"
     "                    org.chromium.components.prefs.PrefService localState =\n"
     "                            org.chromium.chrome.browser.prefs.LocalStatePrefs.get();\n"
     "                    if (localState == null) return false;\n"
     "                    localState.setBoolean(\"%s\", (Boolean) newValue);\n"
     "                    return true;\n"
     "                });\n"
     "        irisCategory.addPreference(irisFullMte);\n" % (LABEL, LABEL, SUB, PREF, PREF),
     "irisFullMte", "Android Iris switch")
edit(J, '            {"Network", "iris_quic_off", "iris_strict_pq_tls", "iris_p256_distrust_now"},\n',
     '            {"Network", "iris_quic_off", "iris_strict_pq_tls", "iris_p256_distrust_now"},\n'
     '            {"Memory safety", "iris_full_mte"},\n',
     '{"Memory safety", "iris_full_mte"}', "Android Memory safety group")
PY
echo "=== MTE toggle complete ==="
