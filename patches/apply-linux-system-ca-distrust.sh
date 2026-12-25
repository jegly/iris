#!/usr/bin/env bash
# Iris — Linux: locally installed CA certificates are not trusted by default (jegly 2026-12-25: "Yes, write it"; verified
# against 159.0.8154.107). The Linux counterpart of apply-android-user-ca-distrust.sh.
# Before: Linux verified sites with the Chrome Root Store PLUS the user's NSS database (net/cert/internal/
# system_trust_store.cc, USE_NSS_SERVER_CERTS = is_linux). Any program running as the user can add a CA there and then
# intercept TLS; certificates from such a CA are also exempt from Certificate Transparency.
# After: only the Chrome Root Store, unless the user turns on the existing switch in the certificate manager
# (chrome://certificate-manager -> Local certificates, pref kCAPlatformIntegrationEnabled). Two defaults change, Linux only:
#  1. profile_network_context_service.cc  the pref's default: true -> false. A value the user already set is kept.
#  2. cert_verify_proc.h                  InstanceParams default: true -> false, for connections without a profile (system
#                                         network context), which never read the pref.
# Unchanged: CAs added by hand in Iris's certificate manager (own database), CA policies, client certificates from NSS.
# Cost: sites behind a company, antivirus or self-made (mkcert) CA in NSS fail with ERR_CERT_AUTHORITY_INVALID until the
# switch is on. While it is off, a DISTRUST entry in NSS is not read either: distrust certificates in Iris instead.
# STATUS 2026-12-25: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; all files are checked before the first one is written; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
MARK = "// Iris: locally installed CAs are off by default on Linux"
EDITS = (
  ("chrome/browser/net/profile_network_context_service.cc",
   "  // Include user added platform certs by default.\n"
   "  registry->RegisterBooleanPref(prefs::kCAPlatformIntegrationEnabled, true);\n",
   "  " + MARK + ".\n"
   "  registry->RegisterBooleanPref(prefs::kCAPlatformIntegrationEnabled,\n"
   "                                !BUILDFLAG(IS_LINUX));\n"),
  ("net/cert/cert_verify_proc.h",
   "    bool include_system_trust_store = true;\n",
   "    " + MARK + ".\n"
   "    bool include_system_trust_store = !BUILDFLAG(IS_LINUX);\n"),
)
# The two defaults only matter while these still decide.
GUARDS = (
  ("services/cert_verifier/cert_verifier_creation.cc", "    if (instance_params.include_system_trust_store) {\n"),
  ("services/cert_verifier/cert_verifier_creation.cc", "      additional_certificates->include_system_trust_store;\n"),
  ("chrome/browser/net/profile_network_context_service.cc",
   "  additional_certificates->include_system_trust_store =\n"
   "      prefs->GetBoolean(prefs::kCAPlatformIntegrationEnabled);\n"),
)
for p, g in GUARDS:
    if open(p).read().count(g) != 1: die("%s: '%s' not found exactly once (drift?)" % (p, g.strip()))
out = []
for p, old, new in EDITS:
    s = open(p).read()
    if MARK in s: out.append((p, None)); continue
    if s.count(old) != 1: die("%s: default not found exactly once (drift?)" % p)
    if '#include "build/build_config.h"' not in s: die("%s: build_config.h not included (drift?)" % p)
    out.append((p, s.replace(old, new, 1)))
for p, s in out:
    if s is None: print("SKIP already applied: " + p)
    else: open(p, "w").write(s); print("OK   " + p)
PY
echo "=== Linux local-CA distrust complete ==="
