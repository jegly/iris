#!/usr/bin/env bash
# Iris — built-in pages' side menu and title follow the theme colours in light mode too (jegly 2026-12-15 screenshots:
# Settings sidebar with a pale-blue selected pill and blue text on every palette, near-invisible dark labels and an
# invisible "Settings" title).
# Why: Iris runs in light mode by default (apply-catppuccin-default.sh, decision 2026-10-08) while its palettes are
# mostly dark. apply-catppuccin-default.sh themed the side menu only inside @media (prefers-color-scheme: dark), and
# apply-theme-editor.sh did the light-mode page/card backgrounds, but the side menu items, the toolbar title and the
# Settings menu text kept Chromium's hardcoded light colours (google-grey-900 text, google-blue-50 selected pill,
# google-blue-700 selected text, google-grey-200 hover).
# How: the light (default) values use the same theme tokens as Iris's dark-mode block, with Chromium's light values as
# the fallback for pages that don't load chrome://theme/colors.css. Dark mode is unchanged (its block comes later and
# wins there).
#  - ui/webui/resources/cr_elements/cr_nav_menu_item_style_lit.css: every side menu (Settings, History, Downloads,
#    Extensions...): text on-surface, selected pill primary + on-primary, hover base-container, icons on-surface-subtle.
#  - ui/webui/resources/cr_elements/cr_toolbar/cr_toolbar.css: toolbar text (the "Settings" title) on-surface.
#  - chrome/browser/resources/settings/settings_menu/settings_menu.css: menu text on-surface, separator divider.
#  - ui/webui/resources/cr_elements/cr_shared_vars.css: subpage titles on-surface, separators divider (added to
#    apply-theme-editor.sh's light-mode block).
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
M = "Iris: theme colours in light mode too (apply-webui-light-theme-colours.sh)"
def edit(p, pairs, label):
    s = open(p).read()
    if M in s: print("SKIP already applied: %s (%s)" % (p, label)); return
    for old, new in pairs:
        if s.count(old) != 1: die("%s: anchor not found exactly once for %s (drift?):\n%s" % (p, label, old))
        s = s.replace(old, new, 1)
    open(p, "w").write(s); print("OK   %s : %s" % (p, label))

edit("ui/webui/resources/cr_elements/cr_nav_menu_item_style_lit.css", [(
    ".cr-nav-menu-item {\n"
    "  /* cr-nav-menu-item CSS inputs */\n"
    "  --cr-nav-menu-item-color: var(--google-grey-900);\n"
    "  --cr-nav-menu-item-color-selected: var(--google-blue-700);\n"
    "  --cr-nav-menu-item-background-color-hover: var(--google-grey-200);\n"
    "  --cr-nav-menu-item-background-color-selected: var(--google-blue-50);\n"
    "  --cr-nav-menu-item-icon-color: var(--google-grey-700);\n"
    "  --cr-nav-menu-item-icon-color-hover: var(--google-grey-700);\n"
    "  --cr-nav-menu-item-icon-color-selected: var(--google-blue-600);\n",
    ".cr-nav-menu-item {\n"
    "  /* cr-nav-menu-item CSS inputs */\n"
    "  /* " + M + ", same tokens as the dark-mode block below, Chromium's light values\n"
    "   * as fallbacks. */\n"
    "  --cr-nav-menu-item-color: var(--color-sys-on-surface, var(--google-grey-900));\n"
    "  --cr-nav-menu-item-color-selected: var(--color-sys-on-primary,\n"
    "      var(--google-blue-700));\n"
    "  --cr-nav-menu-item-background-color-hover: var(--color-sys-base-container,\n"
    "      var(--google-grey-200));\n"
    "  --cr-nav-menu-item-background-color-selected: var(--color-sys-primary,\n"
    "      var(--google-blue-50));\n"
    "  --cr-nav-menu-item-icon-color: var(--color-sys-on-surface-subtle,\n"
    "      var(--google-grey-700));\n"
    "  --cr-nav-menu-item-icon-color-hover: var(--color-sys-on-surface,\n"
    "      var(--google-grey-700));\n"
    "  --cr-nav-menu-item-icon-color-selected: var(--color-sys-on-primary,\n"
    "      var(--google-blue-600));\n")], "side menu items")

edit("ui/webui/resources/cr_elements/cr_toolbar/cr_toolbar.css", [(
    ":host {\n"
    "  align-items: center;\n"
    "  box-sizing: border-box;\n"
    "  color: var(--google-grey-900);\n",
    ":host {\n"
    "  align-items: center;\n"
    "  box-sizing: border-box;\n"
    "  /* " + M + ". */\n"
    "  color: var(--color-sys-on-surface, var(--google-grey-900));\n")], "toolbar title")

edit("chrome/browser/resources/settings/settings_menu/settings_menu.css", [
    ("#menu {\n"
     "  color: var(--google-grey-700);\n",
     "#menu {\n"
     "  /* " + M + ". */\n"
     "  color: var(--color-sys-on-surface, var(--google-grey-700));\n"),
    ("  border-bottom: 1px solid rgba(0, 0, 0, 0.08);\n",
     "  border-bottom: 1px solid var(--color-sys-divider, rgba(0, 0, 0, 0.08));\n"),
], "Settings menu text + separator")

# Subpage titles ("Theme editor", "Cookies"...) use --cr-title-text-color, a fixed grey in light mode (jegly 2026-12-15
# Tokyo Night screenshot: dim title on a dark page); separators were black at 6%. Anchor = apply-theme-editor.sh's
# light-mode block (that script runs first).
edit("ui/webui/resources/cr_elements/cr_shared_vars.css", [(
    "  --cr-menu-background-color: var(--color-sys-base, white);\n"
    "}\n",
    "  --cr-menu-background-color: var(--color-sys-base, white);\n"
    "  /* " + M + ". */\n"
    "  --cr-title-text-color: var(--color-sys-on-surface, rgb(90, 90, 90));\n"
    "  --cr-separator-color: var(--color-sys-divider, rgba(0, 0, 0, .06));\n"
    "}\n")], "subpage titles + separators")
PY
echo "=== WebUI light-mode theme colours complete ==="
