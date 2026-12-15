#!/usr/bin/env bash
# Iris — no AI features (jegly 2026-10-01: "we dont want any ai features"). Verified against this checkout.
# Already off elsewhere: Gemini/Glic (apply-glic-off.sh, master kill switch), Compose/"Help me write"
# (enable_compose=false), on-device models (use_on_device_model_service=false), the AI settings page
# (apply-remove-ai-page.sh), Touch to Search (apply-vanadium-parity.sh), web AI APIs (Prompt/Writer/Rewriter/
# Summarizer/Translator/LanguageDetector/WebNN in apply-default-switches.sh). Autofill AI needs a signed-in Google
# account (SatisfiesAccountRequirements) and Iris has no Google API keys -> cannot run.
# This script turns off the rest, at each family's master check:
#   1) AI Mode (Google "AIM": omnibox/composebox/Lens AI entry points) — omnibox::kAimEnabled is the documented
#      kill switch of AimEligibilityService::IsAimAllowedByFeatureAndPolicy() -> every AIM entry point is ineligible.
#   2) Gemini Nano through Android AICore — kAICorePrompt is ENABLED in non-Chrome-branded builds -> disabled.
#   3) Read Aloud / "Listen to this page" (Android; Google server TTS of the page) — ReadAloudFeatures.isAllowed().
#   4) Google Lens (Android; sends images/screens to Google) — LensController.isLensEnabled() and
#      LensSupportStatusHelper.isLensSearchSupported(), plus the Lens button on the quick-action search widget.
#   5) Desktop (2026-10-01 desktop audit; jegly: 'we dont want any ai features'): master switches that were still ON:
#      Google Lens (kLensOverlay desktop branch, kLensStandalone; upstream only hides Lens while search isn't Google),
#      'Help me write' (kEnableCompose, kComposeEligible; enable_compose can't be gn-disabled: asserts), Gemini in
#      DevTools (console insights, AI assistance/'Freestyler', file + performance agents, code completion/generation,
#      global AI button), New Tab Page AI search box (kNtpComposebox), AI Mode workspace, built-in AI eager init,
#      on-device AI settings, AI permission prompts (kPermissionsAIP92), AI model-quality logging to Google.
#      (Gemini's own sub-features stay behind kGlic=off; Contextual Tasks' master switch is already off upstream.)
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

def add_const(p, line, label):
    s = open(p).read()
    if line in s: print("SKIP already applied: %s (%s)" % (p, label)); return
    i = s.rstrip().rfind("}")
    if i < 0 or not s.rstrip().endswith("}"): die("%s: class end not found (drift?)" % p)
    open(p, "w").write(s[:i] + "\n" + line + s[i:]); print("OK   %s : %s" % (p, label))

# 1) AI Mode master kill switch
p = "components/omnibox/browser/aim_eligibility_service_features.cc"
new = "BASE_FEATURE(kAimEnabled, base::FEATURE_DISABLED_BY_DEFAULT);  // Iris: no AI Mode\n"
edit(p, "BASE_FEATURE(kAimEnabled, base::FEATURE_ENABLED_BY_DEFAULT);\n", new, new, "AI Mode off")

# 2) Gemini Nano via Android AICore (non-branded branch)
p = "components/optimization_guide/core/model_execution/android/model_broker_android.cc"
old = ("#else\n"
       "BASE_FEATURE(kAICorePrompt, base::FEATURE_ENABLED_BY_DEFAULT);\n")
new = ("#else\n"
       "BASE_FEATURE(kAICorePrompt, base::FEATURE_DISABLED_BY_DEFAULT);  // Iris: no AICore/Gemini Nano\n")
edit(p, old, new, new, "AICore prompt off")

# 3) Read Aloud
p = "chrome/browser/readaloud/android/java/src/org/chromium/chrome/browser/readaloud/ReadAloudFeatures.java"
M = "        if (IRIS_NO_READ_ALOUD) return false; // Iris: no AI features\n"
edit(p, "    public static boolean isAllowed(Profile profile) {\n"
        "        sIneligibilityReason = IneligibilityReason.UNKNOWN;\n",
     "    public static boolean isAllowed(Profile profile) {\n"
     "        sIneligibilityReason = IneligibilityReason.UNKNOWN;\n" + M, M, "Read Aloud off")
add_const(p, "    private static final boolean IRIS_NO_READ_ALOUD = true; // Iris\n", "Read Aloud constant")

# 4) Google Lens
p = "chrome/browser/lens/java/src/org/chromium/chrome/browser/lens/LensController.java"
M = "        if (IRIS_NO_LENS) return false; // Iris: no Google Lens\n"
edit(p, "    public boolean isLensEnabled(LensQueryParams lensQueryParams) {\n"
        "        return mDelegate.isLensEnabled(lensQueryParams);\n",
     "    public boolean isLensEnabled(LensQueryParams lensQueryParams) {\n" + M +
     "        return mDelegate.isLensEnabled(lensQueryParams);\n", M, "Lens off")
add_const(p, "    private static final boolean IRIS_NO_LENS = true; // Iris\n", "Lens constant")
p = "chrome/browser/lens/java/src/org/chromium/chrome/browser/lens/LensSupportStatusHelper.java"
M = "        if (IRIS_NO_LENS) return false; // Iris: no Google Lens\n"
edit(p, "    public static boolean isLensSearchSupported(@Nullable Profile profile, boolean isIncognito) {\n",
     "    public static boolean isLensSearchSupported(@Nullable Profile profile, boolean isIncognito) {\n" + M,
     M, "Lens search off")
add_const(p, "    private static final boolean IRIS_NO_LENS = true; // Iris\n", "Lens search constant")
p = "chrome/browser/flags/android/chrome_feature_list.cc"
new = "BASE_FEATURE(kLensOnQuickActionSearchWidget, base::FEATURE_DISABLED_BY_DEFAULT);  // Iris\n"
s = open(p).read()
if new in s: print("SKIP already applied: %s (Lens widget)" % p)
elif "kLensOnQuickActionSearchWidget" not in s:
    # 159 deleted the flag. The widget's Lens button is then shown only if SearchActivityPreferencesManager's
    # isLensEnabled() -> LensController.isLensEnabled() says so, which step 4 forces to false. Prove that path.
    q = ("chrome/browser/ui/android/searchactivityutils/java/src/org/chromium/chrome/browser/ui/searchactivityutils/"
         "SearchActivityPreferencesManager.java")
    t = open(q).read()
    if (".setGoogleLensAvailable(isLensEnabled(context))" not in t or
            "        return LensController.getInstance().isLensEnabled(params);\n" not in t):
        die("%s: widget Lens button no longer gated by LensController.isLensEnabled (drift?)" % q)
    print("SKIP %s : kLensOnQuickActionSearchWidget removed upstream; widget Lens gated by LensController (off)" % p)
else:
    import re
    m = re.findall(r"BASE_FEATURE\(kLensOnQuickActionSearchWidget,\s*base::FEATURE_ENABLED_BY_DEFAULT\);\n", s)
    if len(m) != 1: die("%s: kLensOnQuickActionSearchWidget not found exactly once (drift?)" % p)
    open(p, "w").write(s.replace(m[0], new)); print("OK   %s : Lens widget button off" % p)
# 5) Desktop AI master switches (also shared files; harmless on Android)
import re
DESKTOP_FLIPS = [
    ("components/lens/lens_features.cc", "kLensStandalone"),
    ("components/compose/core/browser/compose_features.cc", "kEnableCompose"),
    ("components/compose/core/browser/compose_features.cc", "kComposeEligible"),
    ("chrome/browser/devtools/features.cc", "kDevToolsConsoleInsights"),
    ("chrome/browser/devtools/features.cc", "kDevToolsFreestyler"),
    ("chrome/browser/devtools/features.cc", "kDevToolsAiCodeCompletion"),
    ("chrome/browser/devtools/features.cc", "kDevToolsAiCodeGeneration"),
    ("chrome/browser/devtools/features.cc", "kDevToolsAiAssistanceFileAgent"),
    ("chrome/browser/devtools/features.cc", "kDevToolsAiAssistancePerformanceAgent"),
    ("chrome/browser/devtools/features.cc", "kDevToolsGlobalAiButton"),
    ("chrome/browser/ui/webui/new_tab_page/composebox/variations/composebox_fieldtrial.cc", "kNtpComposebox"),
    ("chrome/common/chrome_features.cc", "kGoogleSearchAiModeWorkspace"),
    ("chrome/browser/ai/ai_manager.cc", "kBuiltInAIEagerInit"),
    # kShowOnDeviceAiSettings: REMOVED upstream in 158 (the "On-device AI" toggle launched, no flag any more).
    # The toggle only lives on the Settings AI page (settings/ai_page/), which apply-remove-ai-page.sh hides
    # (showAiPage = false); the guard below fails if 158+ shows it anywhere else. (2026-11-20, M158 rebase)
    ("components/permissions/features.cc", "kPermissionsAIP92"),
    ("components/optimization_guide/core/optimization_guide_features.cc", "kModelQualityLogging"),
]
for fp, name in DESKTOP_FLIPS:
    s = open(fp).read()
    off = re.compile(r"BASE_FEATURE\(%s,(\s*\"[^\"]*\",)?\s*base::FEATURE_DISABLED_BY_DEFAULT\);  // Iris: no AI" % name)
    if off.search(s): print("SKIP already applied: %s (%s)" % (fp, name)); continue
    on = re.compile(r"BASE_FEATURE\(%s,(\s*\"[^\"]*\",)?\s*base::FEATURE_ENABLED_BY_DEFAULT\);" % name)
    m = on.findall(s)
    if len(m) != 1: die("%s: %s not found exactly once as ENABLED_BY_DEFAULT (drift?)" % (fp, name))
    s = on.sub(lambda mm: "BASE_FEATURE(%s,%s base::FEATURE_DISABLED_BY_DEFAULT);  // Iris: no AI"
               % (name, (mm.group(1) or "")), s, count=1)
    open(fp, "w").write(s); print("OK   %s : %s off" % (fp, name))
# Guard (M158): the on-device AI toggle must stay confined to the hidden AI page (see the note in DESKTOP_FLIPS).
import os
outside = []
for root, _, files in os.walk("chrome/browser/resources/settings"):
    if root.startswith("chrome/browser/resources/settings/ai_page"): continue
    for f in files:
        fp2 = os.path.join(root, f)
        if fp2 == "chrome/browser/resources/settings/lazy_load.ts": continue  # type/proxy re-exports only
        try: txt = open(fp2, errors="replace").read()
        except OSError: continue
        if fp2 == "chrome/browser/resources/settings/route.ts":
            # 159: route /ai/onDeviceAi. Allowed only while every mention sits inside the AI-page block, which
            # exists only when showAiPage is true (Iris: false, apply-remove-ai-page.sh).
            a = txt.find("  if (visibility.ai !== false && loadTimeData.getBoolean('showAiPage')) {\n")
            b = txt.find("  if (visibility.appearance !== false) {\n", a)
            inner = txt[a:b] if 0 <= a < b else ""
            rest = txt.replace(inner, "") if inner else txt
            if not ("onDeviceAi" in rest or "OnDeviceAi" in rest): continue
        if "onDeviceAi" in txt or "OnDeviceAi" in txt: outside.append(fp2)
if outside: die("on-device AI settings now referenced outside settings/ai_page: %s (hide it there too)" % ", ".join(outside))
print("GUARD ok: on-device AI toggle only on the hidden Settings AI page")
fp = "components/lens/lens_features.cc"
s = open(fp).read()
new = "BASE_FEATURE(kLensOverlay, base::FEATURE_DISABLED_BY_DEFAULT);  // Iris: no Google Lens (desktop too)\n"
old = ("BASE_FEATURE(kLensOverlay,\n#if BUILDFLAG(IS_ANDROID) || BUILDFLAG(IS_IOS)\n"
       "             base::FEATURE_DISABLED_BY_DEFAULT\n#else\n             base::FEATURE_ENABLED_BY_DEFAULT\n#endif\n);\n")
if new in s: print("SKIP already applied: %s (kLensOverlay)" % fp)
elif s.count(old) != 1: die("%s: kLensOverlay definition not found exactly once (drift?)" % fp)
else: open(fp, "w").write(s.replace(old, new)); print("OK   %s : kLensOverlay off (desktop)" % fp)
PY
