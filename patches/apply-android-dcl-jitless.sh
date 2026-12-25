#!/usr/bin/env bash
# Iris — Android: when the OS forbids this app to create code in memory, start every sandboxed child process
# (renderers) with V8's --jitless (jegly 2026-12-25: "we need the vanadium patches, but iris on android should still
# work on stock").
# Why: websites already run --jitless (apply-jitless-runtime.sh), but Chromium's spare renderer (always), chrome:// pages,
# sites with a JIT exception and "JIT on every site" do not. On GrapheneOS with "Dynamic code loading via memory"
# restricted, V8 cannot get executable memory in those renderers, so they die at start: "V8 process OOM (Failed to reserve
# virtual memory for CodeRange)", seen on a Pixel 11 Pro Fold 2026-12-25. With this patch they run without JIT instead.
# How: GrapheneOS adds the static method android.os.Environment.isMemoryDclRestricted(), open to normal apps
# (@UnsupportedAppUsage without a maxTargetSdk; platform_frameworks_base branch 17, checked 2026-12-25). It is looked up
# by reflection. STOCK ANDROID has no such method -> "not restricted" -> the command line is left exactly as it was.
# Any error in the lookup counts as "not restricted" too.
# Same idea as GrapheneOS Vanadium patches 0180 + 0212 (GPL-2.0-only); this is Iris's own code, not a copy.
# --wasm_jitless (Vanadium) is left out on purpose: it needs DrumBrake, which Iris does not build.
# STATUS 2026-12-25: copy-tested on 159.0.8154.107 only. NOT compile-proven, not seen on a phone.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
# The switch and its separator must still be what the browser process itself uses for --jitless.
python3 - <<'PY'
import re, sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

R = "content/browser/renderer_host/render_process_host_impl.cc"
if not re.search(r'AppendToCommaSeparatedSwitch\(\s*command_line, blink::switches::kJavaScriptFlags, "--jitless"\)',
                 open(R).read()):
    die(R + ": --jitless is no longer passed in the comma-separated js-flags switch (drift?)")

P = "content/public/android/java/src/org/chromium/content/browser/ChildProcessLauncherHelperImpl.java"
s = open(P).read()
CALL = ("        if (sandboxed && irisIsMemoryDclRestricted()) {\n"
        "            commandLine = irisWithJitless(commandLine);\n"
        "        }\n\n")
METHODS = '''    // Iris (apply-android-dcl-jitless.sh): whether the OS forbids this app to create code in
    // memory. Null until first asked. Launcher thread only.
    private static @Nullable Boolean sIrisMemoryDclRestricted;

    /**
     * Iris: GrapheneOS adds Environment.isMemoryDclRestricted(). Stock Android does not have it,
     * which counts as not restricted.
     */
    private static boolean irisIsMemoryDclRestricted() {
        if (sIrisMemoryDclRestricted == null) {
            boolean restricted = false;
            try {
                restricted =
                        Boolean.TRUE.equals(
                                android.os.Environment.class
                                        .getMethod("isMemoryDclRestricted")
                                        .invoke(null));
            } catch (ReflectiveOperationException | RuntimeException e) {
                // Not GrapheneOS: keep the normal behaviour.
            }
            sIrisMemoryDclRestricted = restricted;
        }
        return sIrisMemoryDclRestricted;
    }

    /** Iris: returns a copy of the command line whose V8 flags end with --jitless. */
    private static String[] irisWithJitless(String[] commandLine) {
        final String prefix = "--js-flags=";
        String[] result = Arrays.copyOf(commandLine, commandLine.length);
        for (int i = result.length - 1; i >= 0; i--) {
            if (result[i] == null || !result[i].startsWith(prefix)) continue;
            List<String> flags = new ArrayList<>();
            for (String flag : result[i].substring(prefix.length()).split(",")) {
                if (!flag.isEmpty() && !flag.endsWith("jitless")) flags.add(flag);
            }
            flags.add("--jitless");
            result[i] = prefix + TextUtils.join(",", flags);
            return result;
        }
        result = Arrays.copyOf(result, result.length + 1);
        result[result.length - 1] = prefix + "--jitless";
        return result;
    }

'''
if CALL in s and METHODS in s:
    print("SKIP already applied: " + P); sys.exit(0)
if "irisIsMemoryDclRestricted" in s:
    die(P + ": only part of this patch is present")
for imp in ("android.text.TextUtils", "java.util.ArrayList", "java.util.Arrays", "java.util.List",
            "org.chromium.build.annotations.Nullable"):
    if "import %s;\n" % imp not in s: die(P + ": import %s is gone (drift?)" % imp)
A_CALL = ("        IBinder binderCallback =\n"
          "                ContentSwitches.SWITCH_GPU_PROCESS.equals(processType)\n")
A_METHODS = "    @CalledByNative\n    private static ChildProcessLauncherHelperImpl createAndStart(\n"
for a in (A_CALL, A_METHODS):
    if s.count(a) != 1: die(P + ": anchor not found exactly once (drift?): " + a.strip().splitlines()[0])
if s.index(A_METHODS) > s.index(A_CALL): die(P + ": anchors in the wrong order (drift?)")
s = s.replace(A_CALL, CALL + A_CALL, 1).replace(A_METHODS, METHODS + A_METHODS, 1)
open(P, "w").write(s)
print("OK   " + P + " : --jitless in sandboxed processes when the OS blocks memory code loading")
PY
echo "=== Android: jitless when the OS restricts memory code loading complete ==="
