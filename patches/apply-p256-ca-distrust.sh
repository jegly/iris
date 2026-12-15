#!/usr/bin/env bash
# Iris — ECDSA P-256 CA keys: distrust (Chrome Root Program, announced 2026-12-03) + eMudhra hard block (jegly 2026-12-12).
# 1) BACKPORT of upstream's kRejectNonLeafEcdsaP256ForKnownRoots (Chromium main, net/base/features.* +
#    net/cert/cert_verify_proc_builtin.cc; not in 159). Same names and logic: for chains that end in a KNOWN root
#    (Chrome Root Store), any non-leaf certificate with an ECDSA P-256 public key -> kUnacceptablePublicKey, from
#    2027-03-15 00:00:00 UTC (param 1805068800, upstream's value; Chrome 164+ enforces the same date). Leaf keys are
#    not affected; user/enterprise roots are not affected (same as upstream).
#    If the tree already has upstream's feature (rebase onto 164+), the backport is skipped and only 2) is added.
# 2) Iris opt-in "now": base::Feature IrisRejectNonLeafEcdsaP256Now (default OFF). ON = the same check before the
#    cutoff. jegly 2026-12-12: opt-in toggle, off by default. Breaks TODAY (checked 2026-12-12): google.com (GTS WE2),
#    every Cloudflare site (GTS WE1), github.com (Sectigo DV E36). The settings toggle that sets this feature at
#    startup is a separate step (needs the Iris-patched settings files; not in this script).
# 3) eMudhra: 100% distrusted, no toggle (jegly 2026-12-12). apply-emudhra-distrust.sh blocks 4 root SPKIs; this adds a
#    name rule for keys we don't know about (cross-signs, new intermediates): any CA certificate in ANY path (any trust
#    source, known root or not) with a subject attribute that contains "eMudhra" or has a word starting with "emSign"
#    (case-insensitive; parsed with bssl::ParseName, raw-bytes "emudhra" if the name does not parse) ->
#    kDistrustedByTrustStore (= CERT_STATUS_AUTHORITY_INVALID). A leaf is caught through its issuer. Checked against
#    every root in Chrome Root Store 159 + Ubuntu's ca-certificates: matches only the emSign roots.
# STATUS 2026-12-12: copy-tested on 159.0.8154.80 + main copies; NOT compile-proven.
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

FH, FC, V = "net/base/features.h", "net/base/features.cc", "net/cert/cert_verify_proc_builtin.cc"
fh = open(FH).read()
upstream = ("BASE_DECLARE_FEATURE(kRejectNonLeafEcdsaP256ForKnownRoots)" in fh
            and "// Iris backport: upstream kRejectNonLeafEcdsaP256ForKnownRoots" not in fh)
print("INFO upstream kRejectNonLeafEcdsaP256ForKnownRoots present: %s" % upstream)

# --- features
END_H = "}  // namespace net::features\n\n#endif  // NET_BASE_FEATURES_H_\n"
IRIS_H = ("// Iris (apply-p256-ca-distrust.sh): enforce kRejectNonLeafEcdsaP256ForKnownRoots\n"
          "// now instead of from its cutoff time. Off by default (opt-in setting).\n"
          "NET_EXPORT BASE_DECLARE_FEATURE(kIrisRejectNonLeafEcdsaP256Now);\n\n")
BACK_H = ("// Iris backport: upstream kRejectNonLeafEcdsaP256ForKnownRoots (Chromium main).\n"
          "// If enabled, CertVerifyProcBuiltin rejects certificate chains issued by a\n"
          "// known root if any non-leaf certificate in the chain has an ECDSA P-256 public\n"
          "// key and the verification time is on or after\n"
          "// `kRejectNonLeafEcdsaP256ForKnownRootsCutoffTime`.\n"
          "NET_EXPORT BASE_DECLARE_FEATURE(kRejectNonLeafEcdsaP256ForKnownRoots);\n"
          "// Cutoff time (in seconds since the Unix epoch) on or after which\n"
          "// `kRejectNonLeafEcdsaP256ForKnownRoots` is enforced. Defaults to\n"
          "// 2027-03-15 00:00:00 UTC.\n"
          "NET_EXPORT BASE_DECLARE_FEATURE_PARAM(\n"
          "    int,\n"
          "    kRejectNonLeafEcdsaP256ForKnownRootsCutoffTime);\n\n")
edit(FH, END_H, ("" if upstream else BACK_H) + IRIS_H + END_H,
     "BASE_DECLARE_FEATURE(kIrisRejectNonLeafEcdsaP256Now)", "feature declarations")
END_C = "\n}  // namespace net::features\n"
IRIS_C = ("\n// Iris (apply-p256-ca-distrust.sh): opt-in, off by default.\n"
          "BASE_FEATURE(kIrisRejectNonLeafEcdsaP256Now, base::FEATURE_DISABLED_BY_DEFAULT);\n")
BACK_C = ("\n// Iris backport: upstream kRejectNonLeafEcdsaP256ForKnownRoots (Chromium main).\n"
          "BASE_FEATURE(kRejectNonLeafEcdsaP256ForKnownRoots,\n"
          "             base::FEATURE_ENABLED_BY_DEFAULT);\n"
          "// 2027-03-15 00:00:00 UTC.\n"
          "BASE_FEATURE_PARAM(int,\n"
          "                   kRejectNonLeafEcdsaP256ForKnownRootsCutoffTime,\n"
          "                   &kRejectNonLeafEcdsaP256ForKnownRoots,\n"
          "                   1805068800);\n")
edit(FC, END_C, ("" if upstream else BACK_C) + IRIS_C + END_C,
     "BASE_FEATURE(kIrisRejectNonLeafEcdsaP256Now", "feature definitions")

# --- verifier: includes
s = open(V).read()
# (inserted in this order after the anchor -> listed reversed so the result is sorted)
for inc, after in (('#include "base/metrics/field_trial_params.h"\n', '#include "base/metrics/histogram_functions.h"\n'),
                   ('#include "third_party/boringssl/src/pki/verify_signed_data.h"\n', '#include "net/cert/time_conversions.h"\n'),
                   ('#include "third_party/boringssl/src/pki/parse_name.h"\n', '#include "net/cert/time_conversions.h"\n'),
                   ('#include "third_party/boringssl/src/include/openssl/nid.h"\n', '#include "net/cert/time_conversions.h"\n'),
                   ('#include "third_party/boringssl/src/include/openssl/evp.h"\n', '#include "net/cert/time_conversions.h"\n')):
    if inc in s: continue
    if s.count(after) != 1: die("%s: include anchor %s not found exactly once" % (V, after.strip()))
    s = s.replace(after, after + inc, 1); print("OK   %s : %s" % (V, inc.strip()))
open(V, "w").write(s)

# --- verifier: error ids
ERR = 'DEFINE_CERT_ERROR_ID(kCertValidityTooLong, "Cert validity too long");\n'
P256_ERR = ("DEFINE_CERT_ERROR_ID(\n"
            "    kNonLeafEcdsaP256PublicKey,\n"
            "    \"ECDSA P-256 public key is not allowed in non-leaf certificate\");\n")
EM_ERR = ("// Iris (apply-p256-ca-distrust.sh): eMudhra / emSign CAs are never trusted.\n"
          "DEFINE_CERT_ERROR_ID(kIrisEmudhraDistrusted, \"Iris: eMudhra CA is distrusted\");\n"
          "\n"
          "// Iris: true if the X.509 name `name_tlv` names eMudhra: an attribute value\n"
          "// contains \"emudhra\", or has a word starting with \"emsign\" (eMudhra's PKI\n"
          "// brand; word start so e.g. \"SystemSigning\" does not match). ASCII,\n"
          "// case-insensitive. A name that does not parse is searched as raw bytes for\n"
          "// \"emudhra\" (fail closed for the vendor name).\n"
          "bool IrisIsEmudhraName(bssl::der::Input name_tlv) {\n"
          "  bssl::RDNSequence rdns;\n"
          "  if (!bssl::ParseName(name_tlv, &rdns)) {\n"
          "    std::string raw;\n"
          "    for (uint8_t b : name_tlv) {\n"
          "      raw.push_back(base::ToLowerASCII(static_cast<char>(b)));\n"
          "    }\n"
          "    return raw.find(\"emudhra\") != std::string::npos;\n"
          "  }\n"
          "  for (const bssl::RelativeDistinguishedName& rdn : rdns) {\n"
          "    for (const bssl::X509NameAttribute& attribute : rdn) {\n"
          "      std::string value;\n"
          "      if (!attribute.ValueAsString(&value)) {\n"
          "        continue;\n"
          "      }\n"
          "      value = base::ToLowerASCII(value);\n"
          "      if (value.find(\"emudhra\") != std::string::npos) {\n"
          "        return true;\n"
          "      }\n"
          "      for (size_t pos = value.find(\"emsign\"); pos != std::string::npos;\n"
          "           pos = value.find(\"emsign\", pos + 1)) {\n"
          "        if (pos == 0 || !base::IsAsciiAlpha(value[pos - 1])) {\n"
          "          return true;\n"
          "        }\n"
          "      }\n"
          "    }\n"
          "  }\n"
          "  return false;\n"
          "}\n")
edit(V, ERR, ERR + ("" if upstream else P256_ERR) + EM_ERR, "kIrisEmudhraDistrusted, \"Iris", "error ids")

# --- verifier: checks (right after the Chrome Root Store constraints, before revocation; upstream's position)
CRS = "    CheckChromeRootConstraints(path);\n#endif\n"
EM = ("    // Iris: eMudhra is distrusted completely (any trust source, no setting).\n"
      "    for (size_t i = 1; i < path->certs.size(); ++i) {\n"
      "      if (IrisIsEmudhraName(path->certs[i]->tbs().subject_tlv)) {\n"
      "        bssl::CertErrors* cert_errors = path->errors.GetErrorsForCert(i);\n"
      "        cert_errors->AddWarning(kIrisEmudhraDistrusted);\n"
      "        cert_errors->AddError(bssl::cert_errors::kDistrustedByTrustStore);\n"
      "      }\n"
      "    }\n")
COND_NOW = ("        (base::FeatureList::IsEnabled(\n"
            "             features::kIrisRejectNonLeafEcdsaP256Now) ||  // Iris: opt-in, now\n")
P256 = ("    if (delegate_data->is_issued_by_known_root &&\n"
        + COND_NOW +
        "         (base::FeatureList::IsEnabled(\n"
        "              features::kRejectNonLeafEcdsaP256ForKnownRoots) &&\n"
        "          current_time_ >=\n"
        "              base::Time::UnixEpoch() +\n"
        "                  base::Seconds(\n"
        "                      features::kRejectNonLeafEcdsaP256ForKnownRootsCutoffTime\n"
        "                          .Get())))) {\n"
        "      for (size_t i = 1; i < path->certs.size(); ++i) {\n"
        "        bssl::UniquePtr<EVP_PKEY> public_key;\n"
        "        if (bssl::ParsePublicKey(path->certs[i]->tbs().spki_tlv, &public_key) &&\n"
        "            EVP_PKEY_id(public_key.get()) == EVP_PKEY_EC &&\n"
        "            EVP_PKEY_get_ec_curve_nid(public_key.get()) ==\n"
        "                NID_X9_62_prime256v1) {\n"
        "          bssl::CertErrors* cert_errors = path->errors.GetErrorsForCert(i);\n"
        "          cert_errors->AddWarning(kNonLeafEcdsaP256PublicKey);\n"
        "          cert_errors->AddError(bssl::cert_errors::kUnacceptablePublicKey);\n"
        "        }\n"
        "      }\n"
        "    }\n")
edit(V, CRS, CRS + EM + ("" if upstream else P256), "// Iris: eMudhra is distrusted completely", "checks")
if upstream:
    UP = ("    if (delegate_data->is_issued_by_known_root &&\n"
          "        base::FeatureList::IsEnabled(\n"
          "            features::kRejectNonLeafEcdsaP256ForKnownRoots) &&\n"
          "        current_time_ >=\n"
          "            base::Time::UnixEpoch() +\n"
          "                base::Seconds(\n"
          "                    features::kRejectNonLeafEcdsaP256ForKnownRootsCutoffTime\n"
          "                        .Get())) {\n")
    edit(V, UP, P256.split("      for (size_t i = 1;")[0], "kIrisRejectNonLeafEcdsaP256Now) ||  // Iris",
         "upstream P-256 condition + Iris now")
PY
echo "=== P-256 CA distrust + eMudhra name block complete ==="
