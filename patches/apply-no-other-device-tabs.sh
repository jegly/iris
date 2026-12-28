#!/usr/bin/env bash
# Iris — no "Tabs from other devices" (jegly 2026-12-28: "iris needs to completely remove this feature to be able to
# browser across different devices"). Verified against 159.0.8154.112.
# WHY: the feature needs Chrome sync, and Iris has no Google sign-in (apply-degoogle-prefs.sh), so its page could only show
#   an advert for sync. Android's Handoff is different: it is on by default and needs no Google sign-in in the browser.
# CHANGE:
#   1. Desktop + Android: the one function every page, menu and panel asks for other devices' tabs always answers "none".
#      Callers already handle that: it is Chromium's own answer when tab sync is off.
#   2. Desktop, History page: no "Tabs from other devices" in the side menu, no page behind it; chrome://history/syncedTabs
#      opens the normal History page. The page's two adverts (sync your history; sign in on your phone) are gone too.
#   3. Desktop, History menu: no "Your devices" part.
#   4. Android 17+: Handoff off (feature CrossDeviceTaskHandoff). Chromium offers the address of the open page (not in
#      incognito) to Android, which can show it on the user's other devices. ChromeActivity answers "nothing" if Android asks.
#      Not on chrome://flags either. Android's own Handoff setting for the app can't be hidden: the SDK (37.2) has no manifest
#      setting for it. An app only takes part if it calls Activity.setHandoffEnabled(true); HandoffController was the only caller.
# NOT REMOVED: the sync code and the unused page files stay in the tree. "Send to your devices" needs a signed-in browser,
#   so it never shows (GetEntryPointDisplayReason).
# Runs after apply-degoogle-prefs.sh. Guarded; idempotent; nothing is written if any anchor moved.
# STATUS 2026-12-28: copy-tested; the changed C++ (Linux, Android), Java and TypeScript files compile. Not linked, not run, not in a release.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

SYNC = "components/sync_sessions/session_sync_service_impl.cc"
MENU = "chrome/browser/ui/tabs/remote_tabs_menu_util.cc"
SIDE = "chrome/browser/resources/history/side_bar.html.ts"
SIDE_TS = "chrome/browser/resources/history/side_bar.ts"
APP = "chrome/browser/resources/history/app.html.ts"
ROUTER = "chrome/browser/resources/history/router.ts"
FLAGS = "chrome/browser/flags/android/chrome_feature_list.cc"
ABOUT = "chrome/browser/about_flags.cc"
ACTIVITY = "chrome/android/java/src/org/chromium/chrome/browser/app/ChromeActivity.java"
TAG = "Iris (apply-no-other-device-tabs.sh): "
PROMO = "Iris (apply-no-other-device-tabs.sh, adverts): "

def between(p, start, end):
    """The text from start up to and including the first end after it; start must occur exactly once."""
    s = open(p).read()
    if s.count(start) != 1: return None
    a = s.index(start); b = s.find(end, a)
    return None if b < 0 else s[a:b + len(end)]

# (file, label, old, new, mark). mark is unique in its file once the edit is applied.
EDITS = [
(SYNC, "no tabs from other devices, whoever asks",
'''OpenTabsUIDelegate* SessionSyncServiceImpl::GetOpenTabsUIDelegate() {
  return bridge_->GetOpenTabsUIDelegate();
}
''',
'''OpenTabsUIDelegate* SessionSyncServiceImpl::GetOpenTabsUIDelegate() {
  // ''' + TAG + '''tabs of other devices are never shown.
  return nullptr;
}
''', TAG),

(MENU, "History menu: no 'Your devices'",
 lambda: between(MENU, "bool ShouldShowTabsFromOtherDevices(Profile* profile) {\n", "\n}\n"),
'''bool ShouldShowTabsFromOtherDevices(Profile* profile) {
  // ''' + TAG + '''never offered.
  return false;
}
''', TAG),

(SIDE, "History page: no side menu entry",
'''  <a id="syncedTabs" role="menuitem" href="/syncedTabs"
      class="page-item cr-nav-menu-item" path="syncedTabs"
      @click="${this.onItemClick_}">
    <cr-icon icon="cr:devices"></cr-icon>
    $i18n{openTabsMenuItem}
    <cr-ripple></cr-ripple>
  </a>
''',
"  <!-- " + TAG + "no tabs from other devices. -->\n", TAG),

(SIDE_TS, "History page: side menu entry type",
'''    menu: CrMenuSelectorElement,
    syncedTabs: HTMLElement,
''',
'''    menu: CrMenuSelectorElement,
    // ''' + TAG + '''no syncedTabs.
''', TAG),

(APP, "History page: no adverts for syncing history",
'''<if expr="not is_chromeos">
        ${this.shouldShowHistoryPageHistorySyncPromo_() ? html`
          <div class="history-cards">
            <history-sync-promo></history-sync-promo>
          </div>
        ` : ''}
        <div class="history-cards"
            ?hidden="${!this.shouldShowHistoryCrossDeviceSigninPromo_}">
          <history-cross-device-signin-promo id="historyCrossDeviceSigninPromo"
              @should-show-history-cross-device-signin-promo="${
                  this.onShouldShowHistoryCrossDeviceSigninPromo_}">
          </history-cross-device-signin-promo>
        </div>
</if>
''',
"        <!-- " + PROMO + "no sync or phone sign-in adverts. -->\n", PROMO),

(APP, "History page: the page itself",
'''    ${this.syncedTabsSelected_() ? html`
      <div id="syncedDevicesScroll" class="cr-scrollable" path="syncedTabs">
        <div class="cr-scrollable-top-shadow"></div>
        <history-synced-device-manager id="synced-devices"
            .sessionList="${this.sessionList_}"
            .searchTerm="${this.queryState_.searchTerm}">
        </history-synced-device-manager>
      </div>
    ` : ''}
''',
"    <!-- " + TAG + "no synced tabs page. -->\n", TAG),

(ROUTER, "chrome://history/syncedTabs opens History",
'''    this.selectedPage = page!;
''',
'''    // ''' + TAG + '''the synced tabs address opens History.
    this.selectedPage = page === Page.SYNCED_TABS ? Page.HISTORY : page!;
''', TAG),

(FLAGS, "Android Handoff off",
'''BASE_FEATURE(kCrossDeviceTaskHandoff, base::FEATURE_ENABLED_BY_DEFAULT);
''',
'''// ''' + TAG + '''pages are not offered to other devices.
BASE_FEATURE(kCrossDeviceTaskHandoff, base::FEATURE_DISABLED_BY_DEFAULT);
''', TAG),

(ABOUT, "Android Handoff not on chrome://flags",
'''    {"cross-device-task-handoff",
     flag_descriptions::kCrossDeviceTaskHandoffName,
     flag_descriptions::kCrossDeviceTaskHandoffDescription, kOsAndroid,
     FEATURE_VALUE_TYPE(chrome::android::kCrossDeviceTaskHandoff)},
''',
"    // " + TAG + "no Handoff flag.\n", TAG),

(ACTIVITY, "Android Handoff: nothing to hand over",
'''        var controller = mRootUiCoordinator.getHandoffController();
        assumeNonNull(controller);
''',
'''        var controller = mRootUiCoordinator.getHandoffController();
        // ''' + TAG + '''Handoff is off, so there is no controller.
        if (controller == null) return null;
''', TAG),
]

out = {}
for p, label, old, new, mark in EDITS:
    s = out.get(p) or open(p).read()
    if s.count(mark) == 1 and s.count(new) == 1:
        print("SKIP already applied: %s (%s)" % (p, label)); continue
    if mark in s: die("%s: half applied (%s)" % (p, label))
    if callable(old): old = old()
    if not old or s.count(old) != 1: die("%s: code changed upstream (%s)" % (p, label))
    out[p] = s.replace(old, new); print("OK   %s : %s" % (p, label))
for p, s in out.items():
    open(p, "w").write(s)
PY
echo "=== no other device tabs complete ==="
