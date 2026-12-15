#!/usr/bin/env bash
# Iris — blink runtime-feature disables (runtime_enabled_features.json5).
# Verified against checkout 2026-09-25; DocumentPatching part re-done for 159.0.8154.80 on 2026-12-12.
# Idempotent; fails loudly on drift.
# Disabling = set a feature's status "stable" -> "test" (off by default; only in web tests).
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
J=third_party/blink/renderer/platform/runtime_enabled_features.json5

# disable a simple `name: "X", status: "stable",` feature by anchoring on the unique name line
# and flipping the status on the following line. Tight anchor (no bleed). Idempotent.
disable_stable() {
  local name="$1" nfrom nto
  nfrom=$(NAME="$name" perl -0777 -ne 'my $n=$ENV{NAME}; my $c=()=/name:\s*"\Q$n\E",\s*status:\s*"stable",/gs; print $c' "$J")
  nto=$(NAME="$name" perl -0777 -ne 'my $n=$ENV{NAME}; my $c=()=/name:\s*"\Q$n\E",\s*status:\s*"test",/gs; print $c' "$J")
  if [ "$nfrom" -eq 1 ]; then
    NAME="$name" perl -0777 -pi -e 'my $n=$ENV{NAME}; s/(name:\s*"\Q$n\E",\s*status:\s*")stable(",)/${1}test${2}/s;' "$J"
    echo "OK   disabled blink feature: $name"
  elif [ "$nto" -ge 1 ]; then echo "SKIP already disabled: $name"
  else echo "ERROR: $name not found as a simple stable feature (drift/format change?)" >&2; exit 1; fi
}

# Document patching: <template for="name"> replaces the content between <?start name="..."> / <?end> (or at a
# <?marker>) processing instructions anywhere in the document, from markup further down the page.
# Up to 158 this was the Blink feature DocumentPatching (Iris: off). 159 DELETED that feature and made it
# unconditional (parser reads `for` with no flag, Patch::Prepare has no flag, IDL htmlFor has no RuntimeEnabled).
# 159+: Iris restores the same three gates on its own feature IrisDocumentPatching, status "test" = OFF.
# Re-enable for testing only: --enable-blink-features=IrisDocumentPatching
# The streaming methods (streamHTML*, streamAppendHTML* ...) are a separate feature, NewHTMLSettingMethods.
if grep -q 'name: "DocumentPatching",' "$J"; then
  disable_stable "DocumentPatching"   # <= 158 trees
else
python3 - <<'PY'
import re, sys
def edit(p, old, new, what):
    s = open(p).read()
    if new in s: print("SKIP already applied: %s (%s)" % (p, what)); return
    if s.count(old) != 1:
        sys.stderr.write("ERROR: %s: anchor for %s not found exactly once (drift?)\n" % (p, what)); sys.exit(1)
    open(p, "w").write(s.replace(old, new)); print("OK   %s : %s" % (p, what))

J = "third_party/blink/renderer/platform/runtime_enabled_features.json5"
# Remote/declarative fragments build on patching. They must stay off; if upstream ships them, stop and re-audit.
m = re.search(r'name:\s*"DeclarativeFragment",.*?\n    \}', open(J).read(), re.S)
if not m: sys.stderr.write("ERROR: DeclarativeFragment entry not found (drift?)\n"); sys.exit(1)
if re.search(r'status:\s*"stable"', m.group(0)) or "base_feature_status" in m.group(0):
    sys.stderr.write("ERROR: DeclarativeFragment is no longer off by default upstream - re-audit before shipping\n")
    sys.exit(1)

anchor = ('      name: "InvisibleSVGAnimationThrottling",\n'
          '      status: "stable",\n'
          '    },\n')
edit(J, anchor, anchor +
     '    {\n'
     '      // Iris: gates <template for> document patching (159 deleted upstream\n'
     '      // DocumentPatching and shipped it). "test" = OFF in release builds.\n'
     '      name: "IrisDocumentPatching",\n'
     '      status: "test",\n'
     '      base_feature: "none",\n'
     '    },\n',
     "IrisDocumentPatching runtime feature (status test)")

H = "third_party/blink/renderer/core/html/parser/"
edit(H + "html_construction_site.cc",
     "  AtomicString patch_target =\n"
     "      template_element->FastGetAttribute(html_names::kForAttr);\n",
     "  // Iris: <template for> patching only with IrisDocumentPatching (off).\n"
     "  AtomicString patch_target =\n"
     "      RuntimeEnabledFeatures::IrisDocumentPatchingEnabled()\n"
     "          ? template_element->FastGetAttribute(html_names::kForAttr)\n"
     "          : g_null_atom;\n",
     "parser ignores template `for` unless IrisDocumentPatching")

edit(H + "patch.cc",
     "                      HTMLTemplateElement* template_element) {\n"
     "  if (marker_name.IsNull()) {\n"
     "    return nullptr;\n"
     "  }\n",
     "                      HTMLTemplateElement* template_element) {\n"
     "  if (!RuntimeEnabledFeatures::IrisDocumentPatchingEnabled() ||  // Iris\n"
     "      marker_name.IsNull()) {\n"
     "    return nullptr;\n"
     "  }\n",
     "Patch::Prepare gated on IrisDocumentPatching")

edit("third_party/blink/renderer/core/html/html_template_element.idl",
     "    [CEReactions, Reflect=for] attribute DOMString htmlFor;\n",
     "    [CEReactions, Reflect=for, RuntimeEnabled=IrisDocumentPatching] attribute DOMString htmlFor;\n",
     "HTMLTemplateElement.htmlFor gated on IrisDocumentPatching")
PY
fi

echo "=== blink feature disables complete ==="
