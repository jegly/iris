#!/usr/bin/env bash
# Iris — no policy test page: chrome://policy/test can't set policies (jegly 2026-12-18).
# Verified against 159.0.8154.107.
# WHY: chrome://policy/test lets anyone at the browser type in ANY enterprise policy and apply it (now, or after a
#   restart through the Local State pref local_test_policies_for_next_startup). Chromium only shows it on
#   Canary/Dev/DEFAULT channels, but an unbranded build always reports UNKNOWN (= DEFAULT), so Iris had it open.
#   apply-no-platform-policy.sh only closed /etc/chromium/policies and Android app restrictions.
# CHANGE:
#   1. policy::utils::IsPolicyTestingEnabled() is always false. Everything hangs off it: the page's path and strings
#      (PolicyUI::ShouldLoadTestPage), the set / revert / restart handlers, and LocalTestPolicyProvider::CreateIfAllowed,
#      so the provider that applies test policies is never created.
#   2. Two places use that provider without a null check and would crash the browser once it is gone:
#      - MaybeApplyLocalTestPolicies() at start-up, when the pref is already set (e.g. left by an older Iris, or written
#        into the Local State file): now clears the pref and applies nothing.
#      - PolicyUIHandler::SetUserAffiliatedImpl / GetAppliedTestPoliciesImpl, still callable from chrome://policy:
#        now do nothing / return an empty string.
# KEPT: chrome://policy itself. It is read-only and shows that no policies are set.
# Desktop + Android (shared code). Guarded; idempotent; fails loudly on drift.
# STATUS: built into 159.0.8154.107-1 (release 0.0.0.17), desktop + Android.
# (chrome://policy itself is removed later by apply-no-management-pages.sh.)
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
def edit(p, old, new, marker, label):
    s = open(p).read()
    if marker in s: print("SKIP already applied: %s (%s)" % (p, label)); return
    if s.count(old) != 1: die("%s: anchor for '%s' found %d times, expected 1 (drift?)" % (p, label, s.count(old)))
    open(p, "w").write(s.replace(old, new)); print("OK   %s : %s" % (p, label))

UTILS = "components/policy/core/common/policy_utils.cc"
CONNECTOR = "chrome/browser/policy/chrome_browser_policy_connector.cc"
HANDLER = "chrome/browser/ui/webui/policy/policy_ui_handler.cc"

# Guards first, so nothing is written when upstream moved the gate.
def need(p, text, why):
    if text not in open(p).read(): die("%s: %s (drift?)" % (p, why))
need("components/policy/core/common/local_test_policy_provider.cc",
     "if (utils::IsPolicyTestingEnabled(/*pref_service=*/nullptr, channel)) {",
     "the test policy provider is no longer gated by IsPolicyTestingEnabled")
need("chrome/browser/ui/webui/policy/policy_ui.cc",
     "if (!policy::utils::IsPolicyTestingEnabled(profile->GetPrefs(),",
     "ShouldLoadTestPage is no longer gated by IsPolicyTestingEnabled")
need("chrome/browser/policy/profile_policy_connector.cc",
     "if (local_test_policy_provider_ && local_test_policy_provider_->is_active()) {",
     "ProfilePolicyConnector no longer tolerates a null test provider")

edit(UTILS,
"""                            version_info::Channel channel) {
  if (pref_service &&
      !pref_service->GetBoolean(policy_prefs::kPolicyTestPageEnabled)) {
    return false;
  }

  if (channel == version_info::Channel::CANARY ||
      channel == version_info::Channel::DEV ||
      channel == version_info::Channel::DEFAULT) {
    return true;
  }

// Enable on iOS Beta because Canary and Dev are not easily accessible.
#if BUILDFLAG(IS_IOS)
  if (channel == version_info::Channel::BETA) {
    return true;
  }
#endif

#if !defined(NDEBUG)
  // The page should be available in debug builds.
  return true;
#else
  return false;
#endif
}
""",
"""                            version_info::Channel channel) {
  // Iris (apply-policy-test-page-off.sh): never, on any channel. No
  // chrome://policy/test page and no local test policy provider.
  return false;
}
""",
"// Iris (apply-policy-test-page-off.sh): never, on any channel.", "policy testing always off")

edit(CONNECTOR,
"""                                       : local_test_provider_.get();
  test_provider->set_active(true);
""",
"""                                       : local_test_provider_.get();
  if (!test_provider) {
    // Iris (apply-policy-test-page-off.sh): no test policies. Drop any that
    // were saved for this start-up.
    local_state->ClearPref(policy_prefs::kLocalTestPoliciesForNextStartup);
    return;
  }
  test_provider->set_active(true);
""",
"// Iris (apply-policy-test-page-off.sh): no test policies.", "saved test policies dropped at start-up")

edit(HANDLER,
"""          ->local_test_policy_provider());
  local_test_provider->SetUserAffiliated(affiliated);
""",
"""          ->local_test_policy_provider());
  if (!local_test_provider) {
    // Iris (apply-policy-test-page-off.sh): no test provider to change.
    return;
  }
  local_test_provider->SetUserAffiliated(affiliated);
""",
"// Iris (apply-policy-test-page-off.sh): no test provider to change.", "setUserAffiliation null-safe")

edit(HANDLER,
"""          ->local_test_policy_provider());
  return local_test_provider->GetPolicies();
""",
"""          ->local_test_policy_provider());
  if (!local_test_provider) {
    // Iris (apply-policy-test-page-off.sh): no test provider to read.
    return base::EmptyString();
  }
  return local_test_provider->GetPolicies();
""",
"// Iris (apply-policy-test-page-off.sh): no test provider to read.", "getAppliedTestPolicies null-safe")

edit(HANDLER,
"""#include "base/strings/utf_string_conversions.h"
""",
"""#include "base/strings/string_util.h"  // Iris: base::EmptyString
#include "base/strings/utf_string_conversions.h"
""",
'#include "base/strings/string_util.h"', "include for base::EmptyString")

# Every use of the provider in the handler must be behind a check.
h = open(HANDLER).read()
if h.count("->local_test_policy_provider());") != 3:
    die(HANDLER + ": a new use of the test policy provider appeared; check it for a null dereference")
print("GUARD ok: all 3 uses of the test policy provider in the handler are checked")
PY
echo "=== policy test page off complete ==="
