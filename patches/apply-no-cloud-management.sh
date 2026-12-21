#!/usr/bin/env bash
# Iris — no cloud management and no MDM, by any route (jegly 2026-12-20: "i dont want anything to be able to do cloud
# management or mdm"). Verified against 159.0.8154.107.
# WHY: apply-no-platform-policy.sh closed the admin policy files (Linux) and app restrictions (Android), and
#   apply-policy-test-page-off.sh closed chrome://policy/test. These routes were still open:
#   1. OIDC profile enrolment: a work/school login page whose response carries an enrolment header could start setting
#      up a managed profile. Upstream default ON (kOidcAuthProfileManagement), navigation throttle active on Linux.
#   2. Browser cloud management (CBCM) with --enable-chrome-browser-cloud-management or --use-fake-dmserver.
#   3. The enrolment token file under /etc/chromium/policies/enrollment/ (only read for route 2).
#   4. Cloud policies cached in a profile's Policy folder (for example by an older version) were loaded at start-up.
#   5. Android: --policy on debuggable Android system builds; the manifest advertised Iris's policies to MDM consoles.
# CHANGE:
#   1. The 3 OIDC features are off AND the two enrolment throttles are never registered (so --enable-features can't
#      bring the page-load watcher back).
#   2. ChromeBrowserCloudManagementController::IsEnabled() is always false.
#   3. chrome::DIR_POLICY_FILES doesn't resolve on Linux/Android. Both callers (browser_dm_token_storage_linux.cc)
#      already handle that.
#   4. DesktopCloudPolicyStore never reads a cached policy: it always reports "no policy file".
#   5. CommandLinePolicyProvider is never created; APP_RESTRICTIONS meta-data removed from the manifest.
#   Backstop: DeviceManagementService never starts, so no request can reach the management server (m.google.com
#   /devicemanagement or --device-management-url). Jobs stay queued and never run.
# KEPT: chrome://policy (read-only). Windows/Mac/ChromeOS code paths are not Iris targets.
# ORDER: last in apply-all.sh (edits files that earlier patches edit too). Guarded; idempotent; fails loudly on drift.
# STATUS: built into 159.0.8154.107-1 (release 0.0.0.17), desktop + Android.
# (chrome://policy is removed later by apply-no-management-pages.sh.)
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

CBCM = "components/enterprise/browser/controller/chrome_browser_cloud_management_controller.cc"
PATHS = "chrome/common/chrome_paths.cc"
DMS = "components/policy/core/common/cloud/device_management_service.cc"
STORE = "components/policy/core/common/cloud/user_cloud_policy_store.cc"
CMDLINE = "components/policy/core/common/command_line_policy_provider.cc"
FEATURES = "chrome/browser/enterprise/profile_management/profile_management_features.cc"
THROTTLES = "chrome/browser/chrome_content_browser_client_navigation_throttles.cc"
MANIFEST = "chrome/android/java/AndroidManifest.xml"

EDITS = [
(CBCM, "browser cloud management always off",
"""bool ChromeBrowserCloudManagementController::IsEnabled() {
#if BUILDFLAG(GOOGLE_CHROME_BRANDING)
  return true;
#else
  base::CommandLine* command_line = base::CommandLine::ForCurrentProcess();
  return command_line->HasSwitch(
             ::switches::kEnableChromeBrowserCloudManagement) ||
         command_line->HasSwitch(policy::switches::kUseFakeDmserver);
#endif
}
""",
"""bool ChromeBrowserCloudManagementController::IsEnabled() {
  // Iris (apply-no-cloud-management.sh): never, whatever the switches say.
  return false;
}
""",
"// Iris (apply-no-cloud-management.sh): never, whatever the switches say."),

(PATHS, "no policy / enrolment token folder",
"""    case chrome::DIR_POLICY_FILES: {
      cur = base::FilePath(policy::kPolicyPath);
      break;
    }
""",
"""    case chrome::DIR_POLICY_FILES: {
      // Iris (apply-no-cloud-management.sh): no policy or enrolment folder.
      return false;
    }
""",
"// Iris (apply-no-cloud-management.sh): no policy or enrolment folder."),

(DMS, "management server requests never start",
"""void DeviceManagementService::Initialize() {
  DCHECK_CALLED_ON_VALID_SEQUENCE(sequence_checker_);
  if (initialized_) {
    return;
  }
  initialized_ = true;

  StartQueuedJobs();
}
""",
"""void DeviceManagementService::Initialize() {
  DCHECK_CALLED_ON_VALID_SEQUENCE(sequence_checker_);
  // Iris (apply-no-cloud-management.sh): the service never starts, so queued
  // jobs never run and nothing is sent to a management server.
}
""",
"// Iris (apply-no-cloud-management.sh): the service never starts, so queued"),

(STORE, "cached cloud policies never loaded",
"""  policy::PolicyLoadResult result = DesktopCloudPolicyStore::LoadPolicyFromDisk(
      policy_path, key_path, policy_scope);
  return policy_load_filter ? policy_load_filter.Run(std::move(result))
                            : result;
}
""",
"""  // Iris (apply-no-cloud-management.sh): cached cloud policies are never read.
  // The default result is LOAD_RESULT_NO_POLICY_FILE.
  return policy::PolicyLoadResult();
}
""",
"// Iris (apply-no-cloud-management.sh): cached cloud policies are never read."),

(CMDLINE, "no command-line policies (Android debug builds)",
"""#if BUILDFLAG(IS_ANDROID)
  if (channel == version_info::Channel::STABLE ||
      channel == version_info::Channel::BETA) {
    return nullptr;
  }

  if (!base::android::android_info::is_debug_android()) {
    return nullptr;
  }

  return base::WrapUnique(new CommandLinePolicyProvider(command_line));
#else
  return nullptr;
#endif  // BUILDFLAG(IS_ANDROID)
}
""",
"""  // Iris (apply-no-cloud-management.sh): no policies from --policy.
  return nullptr;
}
""",
"// Iris (apply-no-cloud-management.sh): no policies from --policy."),

(FEATURES, "kOidcAuthProfileManagement off",
"BASE_FEATURE(kOidcAuthProfileManagement, base::FEATURE_ENABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthProfileManagement, base::FEATURE_DISABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthProfileManagement, base::FEATURE_DISABLED_BY_DEFAULT);"),

(FEATURES, "kOidcAuthResponseInterception off",
"BASE_FEATURE(kOidcAuthResponseInterception, base::FEATURE_ENABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthResponseInterception, base::FEATURE_DISABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthResponseInterception, base::FEATURE_DISABLED_BY_DEFAULT);"),

(FEATURES, "kOidcAuthHeaderInterception off",
"BASE_FEATURE(kOidcAuthHeaderInterception, base::FEATURE_ENABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthHeaderInterception, base::FEATURE_DISABLED_BY_DEFAULT);\n",
"BASE_FEATURE(kOidcAuthHeaderInterception, base::FEATURE_DISABLED_BY_DEFAULT);"),

(THROTTLES, "login pages can't enrol a profile",
"""  profile_management::ProfileManagementNavigationThrottle::MaybeCreateAndAdd(
      registry);
  profile_management::OidcAuthResponseCaptureNavigationThrottle::
      MaybeCreateAndAdd(registry);
""",
"""  // Iris (apply-no-cloud-management.sh): no profile enrolment from web pages.
""",
"// Iris (apply-no-cloud-management.sh): no profile enrolment from web pages."),

(MANIFEST, "policies not advertised to MDM",
"""      <meta-data android:name="android.content.APP_RESTRICTIONS"
          android:resource="@xml/app_restrictions"/>
""",
"""      {# Iris (apply-no-cloud-management.sh): no MDM restrictions advertised. #}
""",
"{# Iris (apply-no-cloud-management.sh): no MDM restrictions advertised. #}"),
]

def read(p):
    with open(p) as f: return f.read()

# Check everything first, so nothing is written when any anchor moved.
for p, label, old, new, marker in EDITS:
    s = read(p)
    if marker not in s and s.count(old) != 1:
        die("%s: anchor for '%s' found %d times, expected 1 (drift?)" % (p, label, s.count(old)))
def need(p, text, n, why):
    c = read(p).count(text)
    if c != n: die("%s: %s (found %d, expected %d; drift?)" % (p, why, c, n))
need("chrome/browser/policy/chrome_browser_policy_connector.cc",
     "  if (!chrome_browser_cloud_management_controller_->IsEnabled()) {\n    return;\n  }\n", 1,
     "MaybeCreateCloudPolicyManager is no longer gated by IsEnabled()")
need("chrome/browser/policy/browser_dm_token_storage_linux.cc", "if (!base::PathService::Get(chrome::DIR_POLICY_FILES,", 2,
     "the enrolment token readers no longer tolerate a missing folder")
need("components/policy/core/common/cloud/user_cloud_policy_store.h",
     "PolicyLoadStatusForUma status = LOAD_RESULT_NO_POLICY_FILE;", 1, "the default load result is no longer 'no policy file'")
need(STORE, "LoadAndFilterPolicyFromDisk", 3, "cached policies are loaded somewhere new")
need(DMS, "initialized_ = true;", 0 if "the service never starts" in read(DMS) else 1,
     "the management service is started somewhere new")

for p, label, old, new, marker in EDITS:
    s = read(p)
    if marker in s: print("SKIP already applied: %s (%s)" % (p, label)); continue
    with open(p, "w") as f: f.write(s.replace(old, new))
    print("OK   %s : %s" % (p, label))

if "OidcAuthResponseCaptureNavigationThrottle::" in read(THROTTLES): die(THROTTLES + ": enrolment throttle still registered")
print("GUARD ok: cloud policy manager gated, token readers null-safe, no enrolment throttle")
PY
echo "=== no cloud management / MDM complete ==="
