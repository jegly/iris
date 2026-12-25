#!/usr/bin/env bash
# Iris — Linux package identity (jegly 2026-09-26: maintainer jjjegly@gmail.com, project github.com/jegly/iris).
# Verified against checkout 2026-09-26. Chromium's own installer (chrome/installer/linux) builds the .deb; unbranded
# builds read chrome/installer/linux/common/chromium-browser.info (installer.py) and name the output from BUILD.gn's
# `package` — the two MUST match (debian/build.py writes ${info PACKAGE}-${channel}_..., the gn action declares
# ${package}-${channel}_...).
# PACKAGE = iris-browser (not bare "iris": avoids clashing with other packages; not chromium-browser: Ubuntu's own).
# The browser binary must agree with the package, so 3 C++ strings change too (only unbranded #else branches):
#   chrome/common/channel_info_posix.cc      GetDesktopName() "chromium-browser.desktop" -> "iris-browser.desktop"
#       (drives WM_CLASS via shell_integration_linux GetProgramClassClass -> taskbar icon match, default-browser
#        checks; the installer writes StartupWMClass=PACKAGE and ${PACKAGE}.desktop)
#   chrome/browser/shell_integration_linux.cc GetIconName() "chromium-browser" -> "iris-browser" (installer installs the
#       icon as ${PACKAGE}.png, installer.py desktop_icon = PACKAGE)
#   chrome/common/chrome_paths_linux.cc      profile dir ~/.config/chromium -> ~/.config/iris (cache follows:
#       ~/.cache/iris). Keeps Iris from sharing/corrupting a real Chromium profile on the same machine.
# Unchanged on purpose: PROJECT_LICENSE, the Chromium copyright notices, changelog "Build spec" (points at the real
# upstream commit), ENROLLMENTDIR/policy dir (/etc/chromium/policies), flatpak ids (flatpak not built).
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
def edit(path, old, new):
    s = open(path).read()
    if new in s and old not in s: print(f"SKIP already applied: {path} ({new[:50]!r})"); return
    if s.count(old) != 1: die(f"{path}: expected 1 match of {old[:60]!r}, found {s.count(old)} (drift?)")
    open(path, "w").write(s.replace(old, new)); print(f"OK   {path} ({new[:60]!r})")

I = "chrome/installer/linux/common/chromium-browser.info"
for old, new in [
    ('PACKAGE="chromium-browser"', 'PACKAGE="iris-browser"'),
    ("INSTALLDIR=/opt/chromium.org/chromium", "INSTALLDIR=/opt/jegly/iris"),
    ('MENUNAME="Chromium Web Browser"', 'MENUNAME="Iris"'),
    ('SHORTDESC="The web browser from the Chromium projects"',
     'SHORTDESC="Iris, a hardened privacy-focused web browser"'),
    ('FULLDESC="Chromium is a browser that combines a minimal design with sophisticated technology to make the web faster, safer, and easier."',
     'FULLDESC="Iris is a hardened, de-Googled web browser based on Chromium, built for privacy and a minimal attack surface."'),
    ('MAINTNAME="Chromium Linux Team"', 'MAINTNAME="jegly"'),
    ('MAINTMAIL="chromium-packagers@chromium.org"', 'MAINTMAIL="jjjegly@gmail.com"'),
    ('PRODUCTURL="https://www.chromium.org/Home"', 'PRODUCTURL="https://github.com/jegly/iris"'),
    ('DEVELOPER_NAME="The Chromium Authors"', 'DEVELOPER_NAME="jegly"'),
    ('BUGTRACKERURL="https://www.chromium.org/for-testers/bug-reporting-guidelines"',
     'BUGTRACKERURL="https://github.com/jegly/iris/issues"'),
    ('HELPURL="https://chromium.googlesource.com/chromium/src/+/main/docs/linux/debugging.md"',
     'HELPURL="https://github.com/jegly/iris"'),
    ('RDN="org.chromium.Chromium"', 'RDN="io.jegly.iris"'),
]:
    edit(I, old, new)

edit("chrome/installer/linux/BUILD.gn",
     '    package = "google-chrome"\n  } else {\n    package = "chromium-browser"\n  }',
     '    package = "google-chrome"\n  } else {\n    package = "iris-browser"  # Iris: must equal PACKAGE in chromium-browser.info\n  }')

# 159: GetDesktopName() moved to base/version_info/nix/version_extra_utils.cc (channel_info_posix.cc forwards to it).
_DN = "chrome/common/channel_info_posix.cc"
if '  return "chromium-browser.desktop";\n#endif' not in open(_DN).read() and \
        '  return "iris-browser.desktop";' not in open(_DN).read():
    _DN = "base/version_info/nix/version_extra_utils.cc"
edit(_DN,
     '  return "chromium-browser.desktop";\n#endif',
     '  return "iris-browser.desktop";  // Iris: matches the .deb PACKAGE\n#endif')
edit("chrome/browser/shell_integration_linux.cc",
     '#else  // BUILDFLAG(CHROMIUM_BRANDING)\n  return "chromium-browser";\n#endif',
     '#else  // BUILDFLAG(CHROMIUM_BRANDING)\n  return "iris-browser";  // Iris: matches the .deb PACKAGE\n#endif')
edit("chrome/common/chrome_paths_linux.cc",
     '#else\n  std::string data_dir_basename = "chromium";\n#endif',
     '#else\n  std::string data_dir_basename = "iris";  // Iris: ~/.config/iris\n#endif')
# Debian revision: the first upload was 156.0.8073.0-1. Bump IRIS_RELEASE for every re-release of the same Chromium
# version (packaging-only change: no recompile, apt sees -3 > -2). Upgrades any earlier Iris value in place.
# -2: 2026-09-30. -3: 2026-10-01 (AI off on desktop, no Google at startup, no screen capture).
# A NEW Chromium version restarts at "1" (156.0.8078.11-1, 2026-10-07); the build's own rules (BUILD.gn / siso) expect
# -1 as the output name, so a different value makes the build report "missing outputs" although the .deb is written.
import re
IRIS_RELEASE = "1"  # 159.0.8154.112-1 = next release (prepared 2026-12-25: Chromium 159.0.8154.112; new Chromium version -> stays -1). 159.0.8154.107-1 = release 0.0.0.17 (2026-12-21: Chromium 159.0.8154.107; no cloud management, device trust, enterprise services, policy test page or management pages; new Chromium version -> back to -1). 159.0.8154.80-2 = release 0.0.0.16 (2026-12-15: light-mode fixes, MTE switch, post-quantum DNS, scrollbar colours, banner themes; also drives the APK versionCode counter, apply-android-version-code.sh). 159.0.8154.80-1 = release 0.0.0.15. 158.0.8127.43-1 = release 0.0.0.14 (2026-11-20: M158 rebase; new Chromium version -> back to -1). 157.0.8103.38-3 = release 0.0.0.13 (2026-11-08: dark-mode new tab page fix, desktop only; APK unchanged = 0.0.0.12's). 157.0.8103.38-2 = release 0.0.0.12 (2026-11-06: fix the 0.0.0.11 Android start-up crash, Play services stubs returned null). 157.0.8103.38-1 = release 0.0.0.11 (M157; new Chromium version -> back to -1). 156.0.8078.47-2 = 0.0.0.10 (2026-10-23, RUNNER fix). 156.0.8078.47-1 = 0.0.0.9 (2026-10-21; new Chromium version -> back to -1). Earlier: 156.0.8078.11-5 = 0.0.0.8, -4 0.0.0.7, -3 0.0.0.6, -2 0.0.0.5. With -1 the .deb name matches what the build expects (no "missing outputs").
p_ = "chrome/installer/linux/common/installer.py"
s_ = open(p_).read()
want = '        data["package_release"] = "%s"  # Iris: bump per re-release (apply-deb-rebrand.sh)\n' % IRIS_RELEASE
if want in s_: print("SKIP already applied: %s (package_release %s)" % (p_, IRIS_RELEASE))
else:
    m = re.findall(r'        data\["package_release"\] = "\d+"(?:  # Iris: bump per re-release \(apply-deb-rebrand\.sh\))?\n', s_)
    if len(m) != 1: die("%s: package_release line not found exactly once (drift?)" % p_)
    open(p_, "w").write(s_.replace(m[0], want)); print("OK   %s : package_release -> %s" % (p_, IRIS_RELEASE))
PY
echo "=== Linux package identity (iris-browser) complete ==="
