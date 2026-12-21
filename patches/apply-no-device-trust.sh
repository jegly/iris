#!/usr/bin/env bash
# Iris — no device trust (jegly 2026-12-20: "i dont want that in iris"). Verified against 159.0.8154.107.
# WHAT IT IS: Chromium's enterprise "device trust connector". On a managed browser it creates a signing key for the
#   device and answers challenges from a company's login site during page loads. It is Google's code, gated on a managed
#   profile, so it was dormant in Iris - but it shipped in full:
#   - the .deb/snap contained a separate 10 MB helper program, chrome-management-service;
#   - the .deb's postinst had a step that (only when /etc/default/<package> asks for it) creates the group chromemgmt,
#     makes the helper setgid and creates /etc/chromium/policies/enrollment/DeviceTrustSigningKey.
# CHANGE:
#   1. The helper is no longer stripped, packaged or a dependency of the installer.
#   2. The postinst step is gone.
#   3. The device trust key manager is never created (desktop + Android). Callers already handle "no key manager",
#      except SigningKeyPolicyObserver (CHECKs non-null), so that observer is never created either.
#   4. The device trust navigation throttle is never registered.
#   5. The key file path is empty: the last use of /etc/chromium/policies in the browser.
# ORDER: after apply-no-cloud-management.sh (needs cloud management off: the remote command that uses the key manager
#   can't arrive). Guarded; idempotent; nothing is written if any anchor moved.
# STATUS: built into 159.0.8154.107-1 (release 0.0.0.17), desktop + Android.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

GN = "chrome/installer/linux/BUILD.gn"
INSTALLER = "chrome/installer/linux/common/installer.py"
POSTINST = "chrome/installer/linux/common/postinst.include"
DESKTOP = "chrome/browser/policy/chrome_browser_cloud_management_controller_desktop.cc"
ANDROID = "chrome/browser/policy/chrome_browser_cloud_management_controller_android.cc"
CONNECTOR = "chrome/browser/enterprise/connectors/device_trust/device_trust_connector_service_factory.cc"
THROTTLES = "chrome/browser/chrome_content_browser_client_navigation_throttles.cc"
KEYFILE = ("chrome/browser/enterprise/connectors/device_trust/key_management/core/persistence/"
           "linux_key_persistence_delegate.cc")
HELPER = ("//chrome/browser/enterprise/connectors/device_trust/key_management/installer/management_service:"
          "chrome_management_service")

EDITS = [
(GN, "helper not in the packaging list",
'''  "$root_out_dir/chrome_management_service",
''',
'''  # Iris (apply-no-device-trust.sh): no chrome_management_service.
''',
"# Iris (apply-no-device-trust.sh): no chrome_management_service."),

(GN, "helper not stripped",
'''strip_binary("strip_chrome_management_service") {
  binary_input = "$root_out_dir/chrome_management_service"
  deps = [ "''' + HELPER + '''" ]
}
''',
'''# Iris (apply-no-device-trust.sh): strip target for the helper removed.
''',
"# Iris (apply-no-device-trust.sh): strip target for the helper removed."),

(GN, "installer doesn't depend on the stripped helper",
'''    ":strip_chrome_management_service",
''',
'''    # Iris (apply-no-device-trust.sh): no stripped helper.
''',
"# Iris (apply-no-device-trust.sh): no stripped helper."),

(GN, "installer doesn't depend on the helper",
'''    "''' + HELPER + '''",
''',
'''    # Iris (apply-no-device-trust.sh): helper not built.
''',
"# Iris (apply-no-device-trust.sh): helper not built."),

(INSTALLER, "helper not installed",
'''            Artifact(
                "chrome_management_service.stripped",
                "chrome-management-service",
                ArtifactType.BINARY,
                StandardPermissions.EXECUTABLE,
            ),
''',
'''            # Iris (apply-no-device-trust.sh): no chrome-management-service.
''',
"# Iris (apply-no-device-trust.sh): no chrome-management-service."),

(POSTINST, "no helper set-up at install",
'''# This function performs the setup for the chrome management service process.
# It creates a new chromemgmt group, creates the signing key file, and updates
# permissions for both the signing key file and the binary.
chrome_management_service_setup() {
  if [ ! -f "$DEFAULTS_FILE" ]; then
    return
  fi

  if ! grep -q "install_device_trust_key_management_command=true" \\
    "$DEFAULTS_FILE"; then
    return
  fi

  getent group chromemgmt > /dev/null || groupadd chromemgmt

  chgrp chromemgmt "@@INSTALLDIR/chrome-management-service"
  chmod 2755 "@@INSTALLDIR/chrome-management-service"

  mkdir -p "@@ENROLLMENTDIR"
  SIGNING_KEY_FILE="@@ENROLLMENTDIR/DeviceTrustSigningKey"
  if [ ! -e "$SIGNING_KEY_FILE" ]; then
    touch "$SIGNING_KEY_FILE"
  fi

  chgrp chromemgmt "$SIGNING_KEY_FILE"
  chmod 664 "$SIGNING_KEY_FILE"
}

chrome_management_service_setup
''',
'''# Iris (apply-no-device-trust.sh): device trust set-up removed.
''',
"# Iris (apply-no-device-trust.sh): device trust set-up removed."),

(DESKTOP, "no device trust key manager (desktop)",
'''#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_MAC)
  auto* browser_dm_token_storage = BrowserDMTokenStorage::Get();
  auto* device_management_service = GetDeviceManagementService();
  auto shared_url_loader_factory = GetSharedURLLoaderFactory();

  auto key_rotation_launcher =
      enterprise_connectors::KeyRotationLauncher::Create(
          browser_dm_token_storage, device_management_service,
          shared_url_loader_factory);
  auto key_loader = enterprise_connectors::KeyLoader::Create(
      device_management_service, shared_url_loader_factory);

  return std::make_unique<enterprise_connectors::DeviceTrustKeyManagerImpl>(
      std::move(key_rotation_launcher), std::move(key_loader));
#else
  return nullptr;
#endif  // BUILDFLAG(IS_WIN) || BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_MAC)
''',
'''  // Iris (apply-no-device-trust.sh): no device trust.
  return nullptr;
''',
"// Iris (apply-no-device-trust.sh): no device trust."),

(ANDROID, "no device trust key manager (Android)",
'''  return std::make_unique<enterprise_connectors::DeviceTrustKeyManagerAndroid>(
      std::make_unique<enterprise_connectors::AndroidAttestationTokenClient>(),
      g_browser_process->local_state());
''',
'''  // Iris (apply-no-device-trust.sh): no device trust.
  return nullptr;
''',
"// Iris (apply-no-device-trust.sh): no device trust."),

(CONNECTOR, "no signing key observer",
'''bool ShouldObserveSigningKeyPolicy() {
#if BUILDFLAG(IS_ANDROID)
  // Unlike on desktop, the Android key manager doesn't depend on the network
  // service.
  return IsDeviceTrustConnectorAndroidEnabled();
#else
  // `system_network_context_manager` can be null in unit test environments
  // (e.g. `TestingBrowserProcess`) where the network service and Chrome Browser
  // Cloud Management (CBCM) are not initialized. In that case, avoid
  // initializing the device trust key manager and observer.
  return g_browser_process->system_network_context_manager();
#endif  // BUILDFLAG(IS_ANDROID)
}
''',
'''bool ShouldObserveSigningKeyPolicy() {
  // Iris (apply-no-device-trust.sh): there is no key manager to observe for.
  return false;
}
''',
"// Iris (apply-no-device-trust.sh): there is no key manager to observe for."),

(THROTTLES, "no device trust check on page loads",
'''  enterprise_connectors::DeviceTrustNavigationThrottle::MaybeCreateAndAdd(
      registry);
''',
'''  // Iris (apply-no-device-trust.sh): no device trust check on page loads.
''',
"// Iris (apply-no-device-trust.sh): no device trust check on page loads."),

(KEYFILE, "no key file path",
'''  base::FilePath path(policy::kPolicyPath);
  return path.Append(constants::kSigningKeyFilePath);
''',
'''  // Iris (apply-no-device-trust.sh): no key file anywhere.
  return base::FilePath();
''',
"// Iris (apply-no-device-trust.sh): no key file anywhere."),
]

def read(p):
    with open(p) as f: return f.read()

# Check everything first, so nothing is written when any anchor moved.
for p, label, old, new, marker in EDITS:
    s = read(p)
    if marker not in s and s.count(old) != 1:
        die("%s: anchor for '%s' found %d times, expected 1 (drift?)" % (p, label, s.count(old)))
def need(p, text, why):
    if text not in read(p): die("%s: %s (drift?)" % (p, why))
need("chrome/browser/enterprise/connectors/device_trust/device_trust_service_factory.cc",
     "  if (!key_manager) {\n    return nullptr;\n  }\n", "DeviceTrustServiceFactory no longer tolerates a null key manager")
need("chrome/browser/ui/webui/connectors_internals/device_trust_utils.cc",
     "  if (key_manager) {\n", "chrome://connectors-internals no longer tolerates a null key manager")
need("components/enterprise/browser/controller/chrome_browser_cloud_management_controller.cc",
     "// Iris (apply-no-cloud-management.sh): never, whatever the switches say.", "run apply-no-cloud-management.sh first")

for p, label, old, new, marker in EDITS:
    s = read(p)
    if marker in s: print("SKIP already applied: %s (%s)" % (p, label)); continue
    with open(p, "w") as f: f.write(s.replace(old, new))
    print("OK   %s : %s" % (p, label))

for p in (GN, INSTALLER, POSTINST):
    for line in read(p).splitlines():
        if "management_service" in line and "Iris (apply-no-device-trust.sh)" not in line:
            die("%s: still mentions the helper: %s" % (p, line.strip()))
print("GUARD ok: null key manager handled, installer has no helper")
PY
echo "=== no device trust complete ==="
