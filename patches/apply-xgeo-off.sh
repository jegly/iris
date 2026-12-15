#!/usr/bin/env bash
# Iris — never send the X-Geo location header to the search engine (jegly 2026-12-12).
# X-Geo puts the device location (precise if the site has precise permission) into every search request to the
# default engine when that engine accepts it (only Google in prepopulated_engines.json) and location is allowed for it.
# Two senders exist in 159:
#  1) Native, all platforms: omnibox::kPlatformAgnosticXGeo, which 159 turned ON (DISABLED -> ENABLED). Read by
#     GeolocationHeaderService (PrimeLocation / GetLocationHeader), GeolocationNavigationThrottle and
#     SearchPrefetchRequest. Flipped OFF here.
#  2) Android legacy Java path, GeolocationHeader.java. It is skipped ONLY while kPlatformAgnosticXGeo is ON, so the
#     flip in (1) alone would bring it back. geoHeaderStateForUrl() is the single check behind getGeoHeader() (search
#     navigations, WebSearchDelegate, the JNI getter) and primeLocationForGeoHeaderIfEnabled(); it now always returns
#     HEADER_DISABLED, so no header is built and no location refresh is requested.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def edit(p, old, new, what):
    s = open(p).read()
    if new in s: print("SKIP already applied: %s (%s)" % (p, what)); return
    if s.count(old) != 1:
        sys.stderr.write("ERROR: %s: anchor for %s not found exactly once (drift?)\n" % (p, what)); sys.exit(1)
    open(p, "w").write(s.replace(old, new)); print("OK   %s : %s" % (p, what))

edit("components/omnibox/common/omnibox_features.cc",
     "BASE_FEATURE(kPlatformAgnosticXGeo, ENABLED);\n",
     "BASE_FEATURE(kPlatformAgnosticXGeo, DISABLED);  // Iris: no X-Geo location header\n",
     "kPlatformAgnosticXGeo off")

edit("chrome/browser/ui/android/omnibox/java/src/org/chromium/chrome/browser/omnibox/geo/GeolocationHeader.java",
     "        try (TraceEvent e = TraceEvent.scoped(\"GeolocationHeader.geoHeaderStateForUrl\")) {\n"
     "            if (OmniboxFeatures.sPlatformAgnosticXGeo.isEnabled()) {\n"
     "                return HeaderState.HEADER_DISABLED;\n"
     "            }\n",
     "        try (TraceEvent e = TraceEvent.scoped(\"GeolocationHeader.geoHeaderStateForUrl\")) {\n"
     "            if (IRIS_NO_XGEO) { // Iris: never send X-Geo (legacy Android path)\n"
     "                return HeaderState.HEADER_DISABLED;\n"
     "            }\n",
     "Android legacy X-Geo always disabled")

edit("chrome/browser/ui/android/omnibox/java/src/org/chromium/chrome/browser/omnibox/geo/GeolocationHeader.java",
     "    /** The maximum age in milliseconds of a location that we'll send in an X-Geo header. */\n",
     "    /** Iris: X-Geo is never sent. */\n"
     "    private static final boolean IRIS_NO_XGEO = true;\n\n"
     "    /** The maximum age in milliseconds of a location that we'll send in an X-Geo header. */\n",
     "IRIS_NO_XGEO constant")
PY
