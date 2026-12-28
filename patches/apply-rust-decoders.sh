#!/usr/bin/env bash
# Iris — Rust decoders for chunked HTTP and CBOR (jegly 2026-12-28; verified against 159.0.8154.112).
# WHY: these read bytes chosen by a website or a security key. Chromium compiles a memory-safe Rust version of each into the
#   browser but leaves it off. JPEG and ICO are already on (apply-flags-group5.sh).
#   kHttpChunkedDecoderInRust: HTTP/1.1 chunked bodies (net/http/http_chunked_decoder.cc)
#   kUseRustCborParser / kUseRustCborWriter: CBOR, used by WebAuthn and security keys (components/cbor)
# RUNTIME TEST: a YubiKey login on Linux and Android. Linux + Android. Idea: Tantalum.
# STATUS 2026-12-28: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
EDITS = [
    ("net/base/features.cc",
     "BASE_FEATURE(kHttpChunkedDecoderInRust, base::FEATURE_DISABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kHttpChunkedDecoderInRust, base::FEATURE_ENABLED_BY_DEFAULT);  // Iris\n",
     "chunked HTTP decoder in Rust"),
    ("components/cbor/reader.cc",
     "BASE_FEATURE(kUseRustCborParser, base::FEATURE_DISABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kUseRustCborParser, base::FEATURE_ENABLED_BY_DEFAULT);  // Iris\n",
     "CBOR parser in Rust"),
    ("components/cbor/writer.cc",
     "BASE_FEATURE(kUseRustCborWriter, base::FEATURE_DISABLED_BY_DEFAULT);\n",
     "BASE_FEATURE(kUseRustCborWriter, base::FEATURE_ENABLED_BY_DEFAULT);  // Iris\n",
     "CBOR writer in Rust"),
]
todo = []
for path, old, new, what in EDITS:
    s = open(path).read()
    if s.count(new) == 1 and s.count(old) == 0:
        print("SKIP already applied: %s (%s)" % (path, what)); continue
    if s.count(old) != 1 or s.count(new) != 0:
        die("%s: %s changed (drift?)" % (path, what))
    todo.append((path, old, new, what))
for path, old, new, what in todo:
    s = open(path).read()
    open(path, "w").write(s.replace(old, new)); print("OK   %s : %s" % (path, what))
PY
echo "=== Rust decoders complete ==="
