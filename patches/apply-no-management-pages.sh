#!/usr/bin/env bash
# Iris — no chrome://management, chrome://policy or chrome://connectors-internals (jegly 2026-12-20: "Remove both").
# Verified against 159.0.8154.107.
# WHY: cloud management, MDM, device trust and the enterprise services are gone (apply-no-cloud-management.sh,
#   apply-no-device-trust.sh, apply-no-enterprise-services.sh), so these pages have nothing to show or control.
#   connectors-internals is the debug page for the company features those patches cut.
# CHANGE:
#   1. The three pages are not registered, so the addresses don't open (desktop + Android).
#   2. Their page back ends are not bound and the management icon lookup is gone.
#   3. They are off the list that address bar suggestions use, and off Android's list of debug pages.
#   4. Android's separate built-in management page is never chosen.
# LINKS: the menu, settings and new tab links to chrome://management only show on a managed browser, so they never show.
# NOT REMOVED: the pages' source files stay in the tree. The policy engine stays: Chromium itself needs it.
# Guarded; idempotent; nothing is written if any anchor moved.
# STATUS: built into 159.0.8154.107-1 (release 0.0.0.17), desktop + Android.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

CONFIGS = "chrome/browser/ui/webui/chrome_web_ui_configs.cc"
FACTORY = "chrome/browser/ui/webui/chrome_web_ui_controller_factory.cc"
BINDERS = "chrome/browser/chrome_browser_interface_binders_webui.cc"
HOSTS = "chrome/common/webui_url_constants.cc"
DEVUI = "chrome/browser/dev_ui/android/dev_ui_loader_throttle.cc"
NATIVE = ("chrome/browser/ui/android/native_page/java/src/org/chromium/chrome/browser/ui/native_page/"
          "NativePage.java")
TAG = "Iris (apply-no-management-pages.sh): "

# (file, label, old, new). Every "new" holds a comment that is unique in its file; it doubles as the applied mark.
EDITS = [
(CONFIGS, "chrome://connectors-internals not registered",
'''  map.AddWebUIConfig(
      std::make_unique<enterprise_connectors::ConnectorsInternalsUIConfig>());
''',
"  // " + TAG + "no chrome://connectors-internals.\n"),

(CONFIGS, "chrome://management not registered",
'''  map.AddWebUIConfig(std::make_unique<ManagementUIConfig>());
''',
"  // " + TAG + "no chrome://management.\n"),

(CONFIGS, "chrome://policy not registered",
'''  map.AddWebUIConfig(std::make_unique<PolicyUIConfig>());
''',
"  // " + TAG + "no chrome://policy.\n"),

(FACTORY, "no management icon lookup",
'''  if (page_url.host() == chrome::kChromeUIManagementHost) {
    return ManagementUI::GetFaviconResourceBytes(scale_factor);
  }
''',
"  // " + TAG + "no chrome://management icon.\n"),

(BINDERS, "connectors-internals back end not bound",
'''  RegisterWebUIControllerInterfaceBinder<
      connectors_internals::mojom::PageHandler,
      enterprise_connectors::ConnectorsInternalsUI>(map);
''',
"  // " + TAG + "no chrome://connectors-internals.\n"),

(BINDERS, "policy back end not bound",
'''  if (base::FeatureList::IsEnabled(
          policy::features::kPolicyPageMojoMigration)) {
    RegisterWebUIControllerInterfaceBinder<
        policy::mojom::PolicyPageHandlerFactory, PolicyUI>(map);
  }
''',
"  // " + TAG + "no chrome://policy.\n"),

(HOSTS, "connectors-internals not suggested",
'''      kChromeUIConnectorsInternalsHost,
''',
"      // " + TAG + "no connectors-internals.\n"),

(HOSTS, "management not suggested",
'''#if !BUILDFLAG(IS_ANDROID)
      kChromeUIManagementHost,
#endif
''',
"      // " + TAG + "no management.\n"),

(HOSTS, "policy not suggested",
'''      kChromeUIPolicyHost,
''',
"      // " + TAG + "no policy.\n"),

(DEVUI, "connectors-internals not an Android debug page",
'''         host == chrome::kChromeUIConnectorsInternalsHost ||
''',
"         // " + TAG + "no connectors-internals.\n"),

(DEVUI, "policy not an Android debug page",
'''         host == chrome::kChromeUIPolicyHost ||
''',
"         // " + TAG + "no policy.\n"),

# Without this branch the address falls through to "not a built-in page", and nothing else is registered for it.
(NATIVE, "Android's built-in management page never chosen",
'''        } else if (UrlConstants.MANAGEMENT_HOST.equals(host)) {
            // WebUI chrome://management is enabled by default on Desktop Android (which supports
            // extensions core) and gated behind an experiment flag on Mobile Android.
            if (ExtensionsBuildflags.ENABLE_EXTENSIONS_CORE
                    || ChromeFeatureList.sMigrateManagementToWebUIOnMobile.isEnabled()) {
                return NativePageType.NONE;
            }
            return NativePageType.MANAGEMENT;
        } else if ((UrlConstants.BRICKS_HOST.equals(host)
''',
"            // " + TAG + "no chrome://management.\n"
'''        } else if ((UrlConstants.BRICKS_HOST.equals(host)
'''),
]

files = {}
def load(p):
    if p not in files:
        with open(p) as f: files[p] = f.read()
    return files[p]

# The links must still be limited to a managed browser.
if ("  if (enterprise_util::IsBrowserManaged(profile)) {\n    return GURL(chrome::kChromeUIManagementURL);\n"
        not in load("chrome/browser/ui/managed_ui.cc")):
    die("chrome/browser/ui/managed_ui.cc: the management link is no longer limited to a managed browser (drift?)")

changed, log = set(), []
for p, label, old, new in EDITS:
    s = load(p)
    if new in s: log.append("SKIP already applied: %s (%s)" % (p, label)); continue
    if s.count(old) != 1:
        die("%s: anchor for '%s' found %d times, expected 1 (drift?)" % (p, label, s.count(old)))
    files[p] = s.replace(old, new)
    changed.add(p); log.append("OK   %s : %s" % (p, label))

# Drop the Java import only if that branch was its last user.
s = load(NATIVE)
lines = [l for l in s.splitlines(True) if l.startswith("import ") and l.rstrip().endswith(".ExtensionsBuildflags;")]
if lines and s.count("ExtensionsBuildflags") == 1:
    files[NATIVE] = s.replace(lines[0], "")
    changed.add(NATIVE); log.append("OK   %s : unused import removed" % NATIVE)

for p in sorted(changed):
    with open(p, "w") as f: f.write(files[p])
print("\n".join(log))
print("GUARD ok: %d edits in place, management links stay limited to a managed browser" % len(EDITS))
PY
echo "=== no management pages complete ==="
