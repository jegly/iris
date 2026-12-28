#!/usr/bin/env bash
# Iris — Android: no debugging leftovers of a test build (jegly 2026-12-25: "iris should have debugging turned off", "in android and
# linux"; found 2026-12-29 in the finished APK). Verified against 159.0.8154.112.
# WHY: Iris is built with Chromium's channel "default", which Chromium treats as a developer's own test build. Web debugging over
#   USB was already off (apply-android-no-remote-debugging.sh); these were missed.
# CHANGE:
#   1. AndroidManifest: no <profileable android:shell="true"/>. A computer allowed for USB debugging could profile Iris.
#      Chromium leaves it out of its beta and stable builds.
#   2. CommandLineInitUtil: start-up switches are never read from /data/local/tmp. There, anyone with USB debugging could mark Iris as
#      the phone's "debug app" and start it with switches that weaken it. Stock Chromium stable allows this too. What stays is the
#      folder only root can write to.
#   3. Phone maker settings (home page, incognito off, bookmark editing off) only from an app that is part of the system. A test
#      build also took them from any app Iris can see, which is one that opens https links like a browser.
#   4. InstalledWebappBroadcastReceiver: no DEBUG action (the manifest trigger was removed earlier, other apps could still name it).
# Runs after the other manifest patches. Guarded; idempotent; nothing is written if any anchor moved.
# STATUS 2026-12-29: in the Chromium source; the three Java files compile. Not in a build yet.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

MANIFEST = "chrome/android/java/AndroidManifest.xml"
CMDLINE = "base/android/java/src/org/chromium/base/CommandLineInitUtil.java"
PARTNER = ("chrome/browser/partnercustomizations/java/src/org/chromium/chrome/browser/partnercustomizations/"
           "CustomizationProviderDelegateUpstreamImpl.java")
RECEIVER = ("chrome/android/java/src/org/chromium/chrome/browser/browserservices/"
            "InstalledWebappBroadcastReceiver.java")
TAG = "Iris (apply-android-debug-leftovers.sh): "
VERSION_IMPORT = "import org.chromium.base.version_info.VersionInfo;\n"

# file -> (list of (old, new), mark, label); an old text must occur exactly once, all or nothing per file.
FILES = [
(MANIFEST, [('''        {% if channel in ['canary', 'dev', 'default'] %}
        <profileable android:shell="true"/>
        {% endif %}
''', "        {# " + TAG + "not profileable over USB. #}\n")], "no profiling over USB debugging"),

(CMDLINE, [('''    private static final String COMMAND_LINE_FILE_PATH_DEBUG_APP = "/data/local/tmp";
''', "    // " + TAG + '''never the folder USB debugging can write to.
    private static final String COMMAND_LINE_FILE_PATH_DEBUG_APP = COMMAND_LINE_FILE_PATH;
''')], "no start-up switches over USB debugging"),

(PARTNER, [(VERSION_IMPORT, ""), ('''        if (VersionInfo.isLocalBuild()) {
            Log.w(
                    TAG,
                    "This is a local build of Chrome Android, "
                            + "so keep reading the browser content provider, "
                            + "to make debugging customization easier.");
            return true;
        }
''', "        // " + TAG + "only system apps, also in this build.\n")], "phone maker settings only from system apps"),

(RECEIVER, [(VERSION_IMPORT, ""), (r'''    /**
     * An Action that will trigger clearing data on local builds only, for development. The adb
     * command to trigger is:
     *
     * <pre>{@code
     * adb shell am broadcast \
     *   -n com.google.android.apps.chrome/\
     * org.chromium.chrome.browser.browserservices.InstalledWebappBroadcastReceiver \
     *   -a org.chromium.chrome.browser.browserservices.InstalledWebappBroadcastReceiver.DEBUG \
     *   --ei android.intent.extra.UID 23 \
     *   -d package:org.chromium.chrome.tests.twa_support
     * }</pre>
     *
     * <p>Replace 23 with the uid of the app, and org.chromium.chrome.tests.twa_support with the
     * package name.
     */
    private static final String ACTION_DEBUG =
            "org.chromium.chrome.browser.browserservices.InstalledWebappBroadcastReceiver.DEBUG";

''', ""), ('''        boolean debug = VersionInfo.isLocalBuild() && ACTION_DEBUG.equals(intent.getAction());
        if (!debug && !BROADCASTS.contains(intent.getAction())) return;
''', "        // " + TAG + '''no debug action.
        if (!BROADCASTS.contains(intent.getAction())) return;
''')], "no debug action for other apps"),
]

out = {}
for p, edits, label in FILES:
    s = open(p).read()
    if s.count(TAG) == 1 and all(s.count(n) == 1 for o, n in edits if n):
        print("SKIP already applied: %s (%s)" % (p, label)); continue
    if TAG in s: die("%s: half applied (%s)" % (p, label))
    for o, n in edits:
        if s.count(o) != 1: die("%s: code changed upstream (%s)" % (p, label))
        s = s.replace(o, n)
    if VERSION_IMPORT in [o for o, n in edits] and "VersionInfo" in s: die("%s: VersionInfo is still used (%s)" % (p, label))
    out[p] = s; print("OK   %s : %s" % (p, label))
if 'PATH = "/data/local";' not in open(CMDLINE).read(): die(CMDLINE + ": the root-only folder changed")
for p, s in out.items():
    open(p, "w").write(s)
PY
echo "=== android debug leftovers complete ==="
