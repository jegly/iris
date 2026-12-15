#!/usr/bin/env bash
# Iris — no Safety Hub (jegly 2026-12-12: "iris should drop the safety hub its not relevant to iris at all").
# Already hidden before this script: the desktop Settings page/route (apply-settings-cleanup.sh, safetyHub: false) and
# Android Settings -> Safety check (apply-android-settings-trim.sh). This removes what was still left (159 sources):
#  1. Desktop app menu: SafetyHubMenuNotificationService::GetNotificationToShow() never returns an item (it fed the
#     three-dot menu's "Safety Hub" alerts in app_menu_model.cc and action_app_menu_manager.cc; those pointed at the
#     hidden settings page). The service object stays: several callers (settings handler, developerPrivate, Android
#     bridge) call it without a null check.
#  2. Android new tab page: the Safety Hub card is no longer registered in the Magic Stack (ChromeTabbedActivity).
#  3. Android background job: SafetyHubFetchService never schedules the account-passwords check (it needed a signed-in
#     Google account anyway; Iris has none) and cancels any job left from before.
#  4. Revoked-permission OS notification (Android only upstream: "Iris removed permissions from N sites", opening the
#     hidden Safety Hub page): not shown. The revocation itself stays (jegly 2026-12-12: keep it, silently) - see
#     apply-fieldtrial-wins.sh (kSafetyHubUnusedPermissionRevocationForAllSurfaces, kSafetyCheckUnusedSitePermissions).
#  5. Extension check (CWSInfoService, extensions/browser/cws_info_service.cc): would send the IDs of installed
#     extensions to chromewebstore.googleapis.com. Already inert in Iris (no Google API key -> IsGoogleChromeAPIKeyUsed()
#     is false), now also returns before any request regardless of keys (fail closed).
# C++ guards use a function returning true (not a literal) so -Wunreachable-code-aggressive stays quiet.
# STATUS 2026-12-12: copy-tested only, NOT compile-proven.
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

# 1. desktop app-menu alerts
edit("chrome/browser/ui/safety_hub/menu_notification_service.cc",
     "std::optional<MenuNotificationEntry>\n"
     "SafetyHubMenuNotificationService::GetNotificationToShow() {\n"
     "  std::optional<ResultMap> result_map = GetResultsFromAllModules();\n",
     "namespace {\n"
     "// Iris: no Safety Hub (apply-safety-hub-off.sh).\n"
     "bool IrisNoSafetyHubMenu() {\n"
     "  return true;\n"
     "}\n"
     "}  // namespace\n\n"
     "std::optional<MenuNotificationEntry>\n"
     "SafetyHubMenuNotificationService::GetNotificationToShow() {\n"
     "  if (IrisNoSafetyHubMenu()) {\n"
     "    return std::nullopt;  // Iris: never a Safety Hub item in the app menu\n"
     "  }\n"
     "  std::optional<ResultMap> result_map = GetResultsFromAllModules();\n",
     "IrisNoSafetyHubMenu()", "no app-menu alerts")

# 2. Android new tab page card
CTA = "chrome/android/java/src/org/chromium/chrome/browser/ChromeTabbedActivity.java"
edit(CTA,
     "public class ChromeTabbedActivity extends ChromeActivity implements PreAttachIntentObserver {\n",
     "public class ChromeTabbedActivity extends ChromeActivity implements PreAttachIntentObserver {\n"
     "    private static final boolean IRIS_NO_SAFETY_HUB = true; // Iris: apply-safety-hub-off.sh\n",
     "IRIS_NO_SAFETY_HUB = true", "constant")
edit(CTA,
     "        SafetyHubMagicStackBuilder safetyHubMagicStackBuilder =\n"
     "                new SafetyHubMagicStackBuilder(\n"
     "                        this,\n"
     "                        mTabModelProfileSupplier,\n"
     "                        mTabModelSelector,\n"
     "                        getModalDialogManagerSupplier().asNonNull());\n"
     "        moduleRegistry.registerModule(ModuleType.SAFETY_HUB, safetyHubMagicStackBuilder);\n",
     "        if (!IRIS_NO_SAFETY_HUB) { // Iris: no Safety Hub card on the new tab page\n"
     "            SafetyHubMagicStackBuilder safetyHubMagicStackBuilder =\n"
     "                    new SafetyHubMagicStackBuilder(\n"
     "                            this,\n"
     "                            mTabModelProfileSupplier,\n"
     "                            mTabModelSelector,\n"
     "                            getModalDialogManagerSupplier().asNonNull());\n"
     "            moduleRegistry.registerModule(ModuleType.SAFETY_HUB, safetyHubMagicStackBuilder);\n"
     "        }\n",
     "if (!IRIS_NO_SAFETY_HUB) {", "no new-tab card")

# 3. Android background passwords job
edit("chrome/browser/safety_hub/android/java/src/org/chromium/chrome/browser/safety_hub/SafetyHubFetchService.java",
     "    private boolean checkConditionsForAccountPasswords() {\n",
     "    private boolean checkConditionsForAccountPasswords() {\n"
     "        if (IRIS_NO_SAFETY_HUB_JOB) return false; // Iris: never scheduled; old jobs get cancelled\n",
     "IRIS_NO_SAFETY_HUB_JOB) return false;", "no background job")
p = "chrome/browser/safety_hub/android/java/src/org/chromium/chrome/browser/safety_hub/SafetyHubFetchService.java"
s = open(p).read()
C = "    private static final boolean IRIS_NO_SAFETY_HUB_JOB = true; // Iris: apply-safety-hub-off.sh\n"
if C in s:
    print("SKIP already applied: %s (constant)" % p)
else:
    i = s.find("public class SafetyHubFetchService")
    j = s.find("{\n", i)
    if i < 0 or j < 0: die("%s: class declaration not found (drift?)" % p)
    open(p, "w").write(s[:j + 2] + C + s[j + 2:]); print("OK   %s : constant" % p)

# 4. no OS notification for revocations (revocation itself stays)
edit("chrome/browser/ui/safety_hub/revoked_permissions_os_notification_display_manager_factory.cc",
     "#if BUILDFLAG(IS_ANDROID)\n      std::make_unique<NotificationWrapperAndroid>()\n#else\n      nullptr\n#endif",
     "      // Iris: revocations stay silent; the notification opened the removed Safety Hub page\n"
     "      // (apply-safety-hub-off.sh).\n      nullptr",
     "revocations stay silent", "no revocation notification")

# 5. extension check never contacts the Chrome Web Store
edit("extensions/browser/cws_info_service.cc",
     "void CWSInfoService::CheckAndMaybeFetchInfo() {\n"
     "  CHECK(content::BrowserThread::CurrentlyOn(content::BrowserThread::UI));\n",
     "namespace {\n"
     "// Iris: no Safety Hub extension check (apply-safety-hub-off.sh).\n"
     "bool IrisNoCwsInfo() {\n"
     "  return true;\n"
     "}\n"
     "}  // namespace\n\n"
     "void CWSInfoService::CheckAndMaybeFetchInfo() {\n"
     "  CHECK(content::BrowserThread::CurrentlyOn(content::BrowserThread::UI));\n"
     "  if (IrisNoCwsInfo()) {\n"
     "    return;  // Iris: installed extension IDs are never sent to the Chrome Web Store\n"
     "  }\n",
     "IrisNoCwsInfo()", "no Chrome Web Store extension check")
PY
echo "=== Safety Hub off complete ==="
