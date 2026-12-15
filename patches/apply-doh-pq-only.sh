#!/usr/bin/env bash
# Iris — only post-quantum encrypted-DNS resolvers (jegly 2026-12-15: "i dont want dns resolvers in iris that cant do
# post quantum"). Probe of every resolver on 2026-12-15 (research/doh-pq-2026-12-15.md): OpenSSL 3.5.5
# `s_client -tls1_3 -groups X25519MLKEM768` (PQ = the server negotiates it when it is the only group offered), the
# kept/added ones also with Iris strict mode (`-groups MLKEM1024:X25519MLKEM768 -ciphersuites TLS_AES_256_GCM_SHA384`),
# and the added ones with a real DoH POST lookup of example.com (HTTP 200, application/dns-message, NOERROR, answers).
#  1) Every resolver that refused ML-KEM, or could not be reached from jegly's machine to check (fail closed), has its
#     feature switched OFF. Chromium then drops it from the Secure DNS picker (desktop + Android,
#     secure_dns::SelectEnabledProviders) and from automatic-mode upgrades (net/dns/dns_util.cc checks the feature).
#  2) New post-quantum resolvers (jegly's picks): Njalla, Tiarap, Brahma. Picker-only like the other Iris entries.
#  3) Guard: every provider in the file must be in KEEP or OFF below, so a resolver added by a future Chromium (not
#     checked for post-quantum) stops the script instead of appearing in the picker.
# The default resolver (Digitale Gesellschaft) is set in apply-doh-secure.sh and checked here. The Quad9 entry is left
# OFF by apply-doh-secure.sh since 2026-12-15.
# A resolver typed into the "Custom" field is the user's choice and is not checked.
# Needs apply-doh-secure.sh, apply-doh-more.sh, apply-doh-more-2.sh first (anchor = the Bortzmeyer entry).
# STATUS 2026-12-15: copy-tested only, NOT compile-proven (net doh_provider_entry.o).
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import re, sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

# post-quantum on 2026-12-15 (kept as they are; Google shown since 2026-12-15, apply-doh-secure.sh)
KEEP = ["Cloudflare", "CloudflareFamily", "CloudflareSecurity", "Google", "Iij", "IrisAdGuard", "IrisAdGuardFamily",
        "IrisAdGuardUnfiltered", "IrisAndrewsArnold", "IrisAppliedPrivacy", "IrisBortzmeyer", "IrisDigitaleGesellschaft",
        "IrisDns4All", "IrisDnsforgeAds", "IrisDnsHome", "IrisDremaxx", "IrisFreifunkMunich", "IrisRestena",
        "IrisRethinkDns", "IrisUncensoredDns", "NextDns",
        "IrisNjalla", "IrisTiarap", "IrisBrahma"]
# refused ML-KEM on 2026-12-15
OFF_NOT_PQ = ["Comcast", "Cznic", "Dns4eu", "Dnssb", "Levonet", "OpenDNS", "OpenDNSFamily", "Quad9Cdn",
              "Quad9Insecure", "Quad9Secure", "Spectrum1", "Spectrum2", "IrisArtikel10", "IrisCiraShield",
              "IrisControlD", "IrisControlDAds", "IrisControlDMalware", "IrisDns4euChild", "IrisDns4euNoAds",
              "IrisDns4euUnfiltered", "IrisDnscryptCa", "IrisDnsforge", "IrisFdn", "IrisHurricaneElectric",
              "IrisLibreDns", "IrisLibreDnsAds", "IrisSwitch", "IrisWikimedia"]
# no connection from jegly's machine on 2026-12-15, so not verified -> off (fail closed)
OFF_UNVERIFIED = ["CleanBrowsingAdult", "CleanBrowsingFamily", "CleanBrowsingSecure", "Cox", "GoogleDns64", "Quickline"]
OFF = OFF_NOT_PQ + OFF_UNVERIFIED

ADD = [  # id, POST template, ui name, info/privacy page (all checked 2026-12-15)
    ("IrisNjalla", "https://dns.njal.la/dns-query", "Njalla", "https://dns.njal.la/"),
    ("IrisTiarap", "https://doh.tiar.app/dns-query", "Tiarap", "https://tiarap.org/"),
    ("IrisBrahma", "https://dns.brahma.world/dns-query", "Brahma", "https://dns.brahma.world/"),
]
MARK = "Iris (apply-doh-pq-only.sh): post-quantum resolvers"

d = "chrome/browser/net/default_dns_over_https_config_source.cc"
if '"https://dns.digitale-gesellschaft.ch/dns-query");  // Iris: post-quantum default' not in open(d).read():
    die(d + ": Digitale Gesellschaft default missing (run apply-doh-secure.sh first)")

p = "net/dns/public/doh_provider_entry.cc"
s = o = open(p).read()

# 2) additions, after the Bortzmeyer entry (last entry of apply-doh-more-2.sh)
if MARK not in s:
    anchor = ('           "https://doh.bortzmeyer.fr/",\n'
              '           /*ui_name=*/"Stéphane Bortzmeyer (France)",\n'
              '           /*privacy_policy=*/"https://www.bortzmeyer.org/doh-bortzmeyer-fr-policy.html",\n'
              '           /*display_globally=*/true,\n'
              '           /*display_countries=*/{},\n'
              '       },\n')
    if s.count(anchor) != 1: die(p + ": Bortzmeyer entry not found exactly once (run apply-doh-more-2.sh first?)")
    add = "       // " + MARK + " (jegly 2026-12-15).\n"
    for name, tmpl, ui, pol in ADD:
        if '"%s"' % name in s: die("provider id %s already exists" % name)
        if '"%s"' % tmpl in s: die("template %s already in the list" % tmpl)
        add += ('       {\n'
                '           "%s",\n'
                '           MAKE_STATIC_STORAGE_BASE_FEATURE(kDohProvider%s,\n'
                '                                            base::FEATURE_ENABLED_BY_DEFAULT),\n'
                '           /*dns_over_53_server_ip_strs=*/{},\n'
                '           /*dns_over_tls_hostnames=*/{},\n'
                '           "%s",\n'
                '           /*ui_name=*/"%s",\n'
                '           /*privacy_policy=*/"%s",\n'
                '           /*display_globally=*/true,\n'
                '           /*display_countries=*/{},\n'
                '       },\n') % (name, name, tmpl, ui, pol)
    s = s.replace(anchor, anchor + add, 1)

# 3) every provider must be known
ids = re.findall(r"kDohProvider([A-Za-z0-9]+),", s)
unknown = sorted(set(ids) - set(KEEP) - set(OFF))
if unknown: die(p + ": providers not checked for post-quantum: " + ", ".join(unknown) + " (probe, then add to KEEP or OFF)")
missing = sorted(set(KEEP + OFF) - set(ids))
if missing: die(p + ": providers gone (drift?): " + ", ".join(missing))

# 1) switch the non-post-quantum ones off; the kept ones must be on
def state(name):
    m = re.findall(r"kDohProvider%s,\s*base::FEATURE_(ENABLED|DISABLED)_BY_DEFAULT" % name, s)
    if len(m) != 1: die(p + ": feature state of %s not found exactly once (drift?)" % name)
    return m[0]
for name in OFF:
    if state(name) == "ENABLED":
        s = re.sub(r"(kDohProvider%s,\s*base::)FEATURE_ENABLED_BY_DEFAULT" % name, r"\1FEATURE_DISABLED_BY_DEFAULT", s, count=1)
for name in KEEP:
    if state(name) != "ENABLED": die(p + ": %s should be on (drift?)" % name)

if s != o:
    open(p, "w").write(s); print("OK   %s : %d non-post-quantum resolvers off, %d added" % (p, len(OFF), len(ADD)))
else:
    print("SKIP already applied: " + p)
PY
echo "=== post-quantum DNS resolvers only: complete ==="
