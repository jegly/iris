#!/usr/bin/env bash
# Iris — no enterprise services (jegly 2026-12-20: "remove the rest of the enterprise code, no remote commands").
# Verified against 159.0.8154.107.
# apply-no-cloud-management.sh closes the ways IN (enrolment, policy files, management server). This one cuts the
# services an enrolled company would then USE, so they can't run even if a new way in appears:
#   1. REMOTE COMMANDS (a company clearing browsing data, forcing extension updates, rotating keys): never started for
#      the browser or a profile, and no command type can be turned into a job.
#   2. REPORTING (browser/profile/extension reports, SaaS usage, legacy tech, browser launch): never created.
#   3. COMPANY CLIENT CERTIFICATES (provisioned by the management server): never created. The normal client certificate
#      store (your own certificates) is untouched.
#   4. CONNECTORS (security event uploads, sending files/pastes/prints to a scanner, company URL checks): off by the one
#      gate they all ask, ConnectorsService::ConnectorsEnabled().
#   5. chrome.enterprise.reportingPrivate (a few allowlisted Google extensions read device details): not on Linux.
# NOT REMOVED: the source files stay in the tree and some code stays linked (chrome://policy, the policy engine that
#   Chromium itself needs, the settings these features registered).
# ORDER: after apply-no-cloud-management.sh and apply-no-device-trust.sh. Guarded; idempotent; nothing is written if any
#   anchor moved.
# STATUS: built into 159.0.8154.107-1 (release 0.0.0.17), desktop + Android.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

ENT = "chrome/browser/enterprise/"
CORE = "components/policy/core/common/cloud/cloud_policy_core.cc"
CBCM = "components/enterprise/browser/controller/chrome_browser_cloud_management_controller.cc"
DESKTOP = "chrome/browser/policy/chrome_browser_cloud_management_controller_desktop.cc"
ANDROID = "chrome/browser/policy/chrome_browser_cloud_management_controller_android.cc"
JOBS = ENT + "remote_commands/cbcm_remote_commands_factory.cc"
USERCMD = ENT + "remote_commands/user_remote_commands_service_factory.cc"
PROFREP = ENT + "reporting/cloud_profile_reporting_service_factory.cc"
SAAS = ENT + "reporting/saas_usage/saas_usage_reporting_controller_factory.cc"
LEGACY = ENT + "reporting/legacy_tech/legacy_tech_service.cc"
CERTS = ENT + "client_certificates/certificate_provisioning_service_factory.cc"
CONN = ENT + "connectors/connectors_service.cc"
EXTAPI = "chrome/common/extensions/api/_permission_features.json"
TAG = "Iris (apply-no-enterprise-services.sh): "

# (file, label, start of the part to replace, end of it, replacement, marker). Everything from the start text through
# the end text is replaced. The start must occur once, and the end is the first one after it.
EDITS = [
(CORE, "remote commands service never starts",
'''  DCHECK(client_);
  DCHECK(factory);

  remote_commands_service_ = std::make_unique<RemoteCommandsService>(
''',
'''    observer.OnRemoteCommandsServiceStarted(this);
  }
''',
"  // " + TAG + "no remote commands.\n"),

(JOBS, "no remote command can become a job",
'''  if (type ==
      enterprise_management::RemoteCommand_Type_BROWSER_CLEAR_BROWSING_DATA) {
''',
'''  NOTREACHED() << "Received an unsupported remote command type: " << type;
''',
"  // " + TAG + "no remote commands.\n  return nullptr;\n"),

(USERCMD, "no remote commands for a profile",
'''  if (!base::FeatureList::IsEnabled(kUserRemoteCommands)) {
''',
'''  return std::make_unique<UserRemoteCommandsService>(profile);
''',
"  // " + TAG + "no remote commands.\n  return nullptr;\n"),

(CBCM, "browser reporting never starts",
'''  cloud_policy_client_ = std::make_unique<policy::CloudPolicyClient>(
      delegate_->GetDeviceManagementService(),
''',
'''  NotifyCloudReportingLaunched();
''',
"  // " + TAG + "no reporting.\n"),

(DESKTOP, "no report contents (desktop)",
'''  return std::make_unique<
      enterprise_reporting::ReportingDelegateFactoryDesktop>();
''', None,
"  // " + TAG + "no reporting.\n  return nullptr;\n"),

(DESKTOP, "no SaaS usage reports (desktop)",
'''#if BUILDFLAG(IS_CHROMEOS)
  return nullptr;
#else
  return enterprise_reporting::SaasUsageReportingDelegateFactoryImpl::
''',
'''#endif  // !BUILDFLAG(IS_CHROMEOS)
''',
"  // " + TAG + "no SaaS usage reports.\n  return nullptr;\n"),

(DESKTOP, "no browser launch reports (desktop)",
'''  return enterprise_reporting::BrowserLaunchEventControllerFactoryDesktop::
      CreateForBrowser();
''', None,
"  // " + TAG + "no launch reports.\n  return nullptr;\n"),

(DESKTOP, "no company certificates for the browser (desktop)",
'''#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_MAC)
  if (!certificate_store_) {
''',
'''#else
  return nullptr;
#endif  // BUILDFLAG(IS_WIN) || BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_MAC)
''',
"  // " + TAG + "no company certificates.\n  return nullptr;\n"),

(ANDROID, "no report contents (Android)",
'''  return std::make_unique<
      enterprise_reporting::ReportingDelegateFactoryAndroid>();
''', None,
"  // " + TAG + "no reporting.\n  return nullptr;\n"),

(ANDROID, "no SaaS usage reports (Android)",
'''  return enterprise_reporting::SaasUsageReportingDelegateFactoryImpl::
      CreateForBrowser();
''', None,
"  // " + TAG + "no SaaS usage reports.\n  return nullptr;\n"),

(ANDROID, "no company certificates for the browser (Android)",
'''  if (!certificate_store_) {
''',
'''      GetDeviceManagementService(), GetSharedURLLoaderFactory());
''',
"  // " + TAG + "no company certificates.\n  return nullptr;\n"),

(PROFREP, "no reporting for a profile",
'''  Profile* profile = Profile::FromBrowserContext(context);

  return std::make_unique<CloudProfileReportingService>(profile);
''', None,
"  // " + TAG + "no reporting.\n  return nullptr;\n"),

(SAAS, "SaaS usage not recorded",
'''  Profile* profile = Profile::FromBrowserContext(context);
  return std::make_unique<SaasUsageReportingController>(
''',
'''                                           kSaasUsageDomainUrlsForProfile));
''',
"  // " + TAG + "no SaaS usage recording.\n  return nullptr;\n"),

(LEGACY, "legacy tech not recorded",
'''  Profile* profile = Profile::FromBrowserContext(context);

  // Legacy tech report is always enabled and the callback must be set before
''',
'''                                   base::Unretained(GetInstance())));
''',
"  // " + TAG + "no legacy tech reports.\n  return nullptr;\n"),

# This helper is only used by the service below, and an unused one would stop the build.
(CERTS, "helper for company certificates gone",
'''namespace {

policy::DeviceManagementService* GetDeviceManagementService() {
''',
'''}  // namespace
''',
"// " + TAG + "unused helper removed.\n"),

(CERTS, "no company certificates for a profile",
'''  auto* profile = Profile::FromBrowserContext(context);
  if (!profile) {
    return nullptr;
  }
''',
'''                  device_management_service, std::move(url_loader_factory)))));
''',
"  // " + TAG + "no company certificates.\n  return nullptr;\n"),

(CONN, "connectors off",
'''  Profile* profile = Profile::FromBrowserContext(context_);

#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_MAC) || BUILDFLAG(IS_LINUX)
  // On desktop, the guest profile is actually the primary OTR profile of
''',
'''         profile->IsEnterpriseIsolatedModeProfile();
''',
"  // " + TAG + "no event uploads, file scanning or company URL checks.\n  return false;\n"),

(EXTAPI, "device details extension API not on Linux",
'''    // "desktop_android" is not supported.
    "platforms": ["chromeos", "linux", "mac", "win"],
    "allowlist" : [
      "031E5E4A54C39E4F46E11CE643584E9187915908",  // https://crbug.com/40592958 SecureConnect
''', None,
'''    // ''' + TAG + '''not on Linux.
    "platforms": ["chromeos", "mac", "win"],
    "allowlist" : [
      "031E5E4A54C39E4F46E11CE643584E9187915908",  // https://crbug.com/40592958 SecureConnect
'''),
]

files = {}
def load(p):
    if p not in files:
        with open(p) as f: files[p] = f.read()
    return files[p]

def need(p, text, why):
    if text not in load(p): die("%s: %s (drift?)" % (p, why))
need(CBCM, "// Iris (apply-no-cloud-management.sh): never, whatever the switches say.", "run apply-no-cloud-management.sh first")
need(DESKTOP, "// Iris (apply-no-device-trust.sh): no device trust.", "run apply-no-device-trust.sh first")
# The callers that must cope with "no such service".
need("chrome/browser/net/profile_network_context_service.cc",
     "  if (!browser_provisioning_service && !profile_provisioning_service) {\n    return platform_store;\n",
     "the normal client certificate store no longer falls back")
need(ENT + "reporting/saas_usage/saas_usage_navigation_observer.cc", "  if (controller_) {\n", "null SaaS controller not handled")
need("chrome/browser/chrome_content_browser_client.cc",
     "      enterprise_reporting::LegacyTechServiceFactory::GetForProfile(profile);\n  if (!service) {\n",
     "null legacy tech service not handled")
need("chrome/browser/ui/webui/connectors_internals/connectors_internals_page_handler.cc",
     "  if (!profile_reporting_service) {\n", "null reporting service not handled")
need("components/policy/core/common/remote_commands/remote_commands_service.cc",
     "  if (!job || !job->Init(", "null remote command job not handled")

# Work in memory; write only when every edit is known to fit.
changed, log = set(), []
for p, label, start, end, new in EDITS:
    s = load(p)
    if new in s:
        log.append("SKIP already applied: %s (%s)" % (p, label)); continue
    if s.count(start) != 1:
        die("%s: start of '%s' found %d times, expected 1 (drift?)" % (p, label, s.count(start)))
    i = s.index(start)
    j = i + len(start)
    if end is not None:
        k = s.find(end, j)
        if k < 0: die("%s: end of '%s' not found (drift?)" % (p, label))
        j = k + len(end)
        # The replaced part must stay inside one function (or the one helper namespace).
        inside = s[i:j]
        if "\n}\n" in inside and "GetDeviceManagementService() {" not in inside:
            die("%s: '%s' would cross into another function (drift?)" % (p, label))
    files[p] = s[:i] + new + s[j:]
    changed.add(p); log.append("OK   %s : %s" % (p, label))

for p in sorted(changed):
    with open(p, "w") as f: f.write(files[p])
print("\n".join(log))
print("GUARD ok: %d edits in place, callers handle the missing services" % len(EDITS))
PY
echo "=== no enterprise services complete ==="
