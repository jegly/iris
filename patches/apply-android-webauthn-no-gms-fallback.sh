#!/usr/bin/env bash
# Iris — Android: WebAuthn never falls back to Google Play services (fixes the Gmail + YubiKey crash, 2026-12-12).
# Crash (0.0.0.14 and earlier): Gmail's security-key sign-in sends getAssertion with an allowCredentials list. With
# Credential Manager only (apply-android-webauthn-credman.sh) and no provider app holding the key, Credential Manager
# reports "no credentials" and Chromium runs its no-credentials fallback = maybeDispatchGetAssertionRequest ->
# Fido2ApiCallHelper.invokeFido2GetAssertion -> Fido2ApiCall.run -> TaskApiCall.builder() -> null in the Iris stubs ->
# NullPointerException on the UI thread. (Stubs fixed too: patches/gms-stubs/gen.py IRIS_BUILDER_FIX.)
# Two guards here, so Iris never reaches Play services code at all:
#   1) Fido2CredentialRequest.maybeDispatchGetAssertionRequest: without Play services -> NotAllowedError (the same
#      error the site gets when Credential Manager finds no credential), no Play services call.
#      Registrations already check mPlayServicesAvailable upstream; the Play services credential list is only
#      reached after the !mPlayServicesAvailable return.
#   2) Fido2ApiCallHelper: every invoke* entry point fails at once through its failure callback (backstop for any
#      other or future caller, e.g. hybrid sign-in).
# Result for the user: "no passkey / security key" instead of a crash. YubiKey login on Android stays unsupported
# (jegly 2026-12-12); a Credential Manager provider app still works. Guarded; idempotent; fails loudly on drift.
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

D = "components/webauthn/android/java/src/org/chromium/components/webauthn/"

# 1) the getAssertion dispatcher (the no-credentials fallback lands here)
p = D + "Fido2CredentialRequest.java"
M = "        if (!mPlayServicesAvailable) { // Iris: never call Play services\n"
edit(p, '        log(TAG, "maybeDispatchGetAssertionRequest for request type: %d", requestType);\n',
     '        log(TAG, "maybeDispatchGetAssertionRequest for request type: %d", requestType);\n'
     + M +
     '            logError(TAG, "Iris: no Google Play services; not dispatching to the FIDO2 API.");\n'
     '            returnErrorAndResetCallback(\n'
     '                    AuthenticatorStatus.NOT_ALLOWED_ERROR,\n'
     '                    /* response= */ null,\n'
     '                    /* credentialRequestResult= */ null);\n'
     '            return;\n'
     '        }\n',
     M, "getAssertion: no Play services dispatch")

# 2) every Play services FIDO2 entry point fails at once
p = D + "Fido2ApiCallHelper.java"
C = "    private static final boolean IRIS_GMS_OFF = true; // Iris: Play services is never used\n"
edit(p, "    public boolean arePlayServicesAvailable() {\n",
     C + "\n    public boolean arePlayServicesAvailable() {\n", C, "IRIS_GMS_OFF constant")
for name, cb in (("invokeFido2GetCredentials", "failureCallback"),
                 ("invokePasskeyCacheGetCredentials", "failureListener"),
                 ("invokeFido2MakeCredential", "failureCallback"),
                 ("invokeFido2GetAssertion", "failureCallback"),
                 ("invokeFido2HybridGetAssertion", "failureCallback")):
    L = '        log(TAG, "%s");\n' % name
    G = ('        if (IRIS_GMS_OFF) { // Iris: %s\n'
         '            %s.onFailure(new IllegalStateException("Iris: no Google Play services"));\n'
         '            return;\n'
         '        }\n') % (name, cb)
    edit(p, L, L + G, G, name + " fails at once")
PY
