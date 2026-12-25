#!/usr/bin/env bash
# Iris — page processes without JIT can't make memory executable (jegly 2026-12-25: "include the vanadium patches", 0233 + 0234;
# verified against 159.0.8154.107). Own code; the idea and the Android rule are from Vanadium 0233 + 0234 (GrapheneOS,
# GPL-2.0-only; originally Hexavalent, by qua3k). No Vanadium code is copied.
# Before: --jitless renderers never need executable memory, but on Linux and Android their seccomp sandbox still allowed it
# (Chromium tightens the sandbox for jitless renderers on Windows only). An attacker inside V8 could still turn data into code.
# After, in renderers started with --js-flags=--jitless, asking for it kills the process (SIGSYS, sad tab):
#   mprotect / pkey_mprotect with PROT_EXEC   Linux + Android
#   mmap with PROT_EXEC                       Linux: always. The sandboxed renderer can't open files, so nothing is left to load;
#                                             this also stops mapping shared memory (memfd) as code, which Vanadium allows.
#                                             Android: anonymous or writable mappings only (as Vanadium), because the system
#                                             linker may still load a library.
# Every other check of the existing mmap/mprotect rules still applies. Renderers with JIT (sites with a JIT exception, chrome://
# pages, the spare renderer) are unchanged.
# Different from Vanadium on purpose: only renderers. Vanadium also tightens the shared baseline policy (GPU, network, audio,
# utility processes); on Linux that would hit graphics drivers that generate code (Mesa) in the GPU process.
# TESTED 2026-12-25 on Linux with the shipped 0.0.0.17 binary: the Linux rule preloaded into every --jitless renderer, page with
# regex, Intl, canvas + filters, image decoding, WebCrypto, audio, worker, gzip: 3 of 3 runs passed.
# STATUS 2026-12-25: the patch itself is copy-tested only, NOT compile-proven, not run. Android not tested.
# Guarded; idempotent; all files are checked before the first one is written; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
MARK = "Iris: no executable memory without JIT"
CC = "sandbox/policy/linux/bpf_renderer_policy_linux.cc"
H = "sandbox/policy/linux/bpf_renderer_policy_linux.h"
EDITS = {
  CC: (
    ("#include <errno.h>\n#include <sys/ioctl.h>\n#include <sys/prctl.h>\n\n#include \"build/build_config.h\"\n",
     "#include <errno.h>\n#include <sys/ioctl.h>\n#include <sys/mman.h>\n#include <sys/prctl.h>\n\n"
     "#include <string>\n#include <string_view>\n\n"
     "#include \"base/command_line.h\"\n#include \"base/strings/string_split.h\"\n#include \"build/build_config.h\"\n"),
    ("#endif  // !BUILDFLAG(IS_ANDROID)\n\n}  // namespace\n#if !BUILDFLAG(IS_ANDROID)\n"
     "RendererProcessPolicy::RendererProcessPolicy() = default;\n#else\n",
     "#endif  // !BUILDFLAG(IS_ANDROID)\n\n"
     "// " + MARK + " (apply-jitless-no-exec-memory.sh).\n"
     "// The browser starts such renderers with --js-flags=...,--jitless\n"
     "// (blink::switches::kJavaScriptFlags, which this directory can't include).\n"
     "bool IrisIsJitless() {\n"
     "  const std::string js_flags =\n"
     "      base::CommandLine::ForCurrentProcess()->GetSwitchValueASCII(\"js-flags\");\n"
     "  for (std::string_view flag :\n"
     "       base::SplitStringPiece(js_flags, \", \", base::TRIM_WHITESPACE,\n"
     "                              base::SPLIT_WANT_NONEMPTY)) {\n"
     "    if (flag == \"--jitless\") {\n"
     "      return true;\n"
     "    }\n"
     "  }\n"
     "  return false;\n"
     "}\n\n"
     "}  // namespace\n#if !BUILDFLAG(IS_ANDROID)\n"
     "RendererProcessPolicy::RendererProcessPolicy()\n"
     "    : iris_jitless_(IrisIsJitless()) {}\n#else\n"),
    ("    : BPFBasePolicy(options) {}\n",
     "    : BPFBasePolicy(options), iris_jitless_(IrisIsJitless()) {}\n"),
    ("ResultExpr RendererProcessPolicy::EvaluateSyscall(int sysno) const {\n  switch (sysno) {\n",
     "ResultExpr RendererProcessPolicy::EvaluateSyscall(int sysno) const {\n"
     "  // " + MARK + ". Everything else about these\n"
     "  // calls is still decided by the normal rules.\n"
     "  if (iris_jitless_) {\n"
     "    const Arg<int> prot(2);\n"
     "    if (SyscallSets::IsMmap(sysno)) {\n"
     "#if BUILDFLAG(IS_ANDROID)\n"
     "      // The system linker may still load a library: read-only file mappings.\n"
     "      const Arg<int> flags(3);\n"
     "      return If(bpf_dsl::AnyOf((prot & PROT_EXEC) == 0,\n"
     "                               bpf_dsl::AllOf((prot & PROT_WRITE) == 0,\n"
     "                                              (flags & MAP_ANONYMOUS) == 0)),\n"
     "                RestrictMmapFlags(sysno))\n"
     "          .Else(CrashSIGSYS());\n"
     "#else\n"
     "      return If((prot & PROT_EXEC) == 0, RestrictMmapFlags(sysno))\n"
     "          .Else(CrashSIGSYS());\n"
     "#endif  // BUILDFLAG(IS_ANDROID)\n"
     "    }\n"
     "    if (sysno == __NR_mprotect || sysno == __NR_pkey_mprotect) {\n"
     "      return If((prot & PROT_EXEC) == 0, RestrictMprotectFlags())\n"
     "          .Else(CrashSIGSYS());\n"
     "    }\n"
     "  }\n\n"
     "  switch (sysno) {\n"),
  ),
  H: (
    ("  bpf_dsl::ResultExpr EvaluateSyscall(int system_call_number) const override;\n};\n",
     "  bpf_dsl::ResultExpr EvaluateSyscall(int system_call_number) const override;\n\n"
     " private:\n"
     "  // " + MARK + ".\n"
     "  const bool iris_jitless_;\n};\n"),
  ),
}
# The code this relies on: how --jitless reaches the renderer, who uses this policy, the rules that are reused.
GUARDS = (
  ("content/browser/renderer_host/render_process_host_impl.cc",
   "  if (IsJitDisabled()) {\n    AppendToCommaSeparatedSwitch(\n"
   "        command_line, blink::switches::kJavaScriptFlags, \"--jitless\");\n"),
  ("sandbox/policy/linux/sandbox_seccomp_bpf_linux.cc",
   "    case sandbox::mojom::Sandbox::kRenderer:\n      return std::make_unique<RendererProcessPolicy>();\n"),
  ("content/renderer/renderer_main_platform_delegate_android.cc",
   "std::make_unique<sandbox::policy::RendererProcessPolicy>(options)"),
  ("sandbox/policy/features.cc", "BASE_FEATURE(kUseRendererProcessPolicy, base::FEATURE_ENABLED_BY_DEFAULT);"),
  ("sandbox/linux/seccomp-bpf-helpers/syscall_parameters_restrictions.cc",
   "ResultExpr RestrictMmapFlags(int sysno, uint64_t extra_allowed_mask) {"),
  ("sandbox/linux/seccomp-bpf-helpers/syscall_parameters_restrictions.cc", "ResultExpr RestrictMprotectFlags() {"),
)
for p, g in GUARDS:
    if open(p).read().count(g) != 1: die("%s: '%s' not found exactly once (drift?)" % (p, g.strip().split("\n")[0]))
out = []
for p, edits in EDITS.items():
    s = open(p).read()
    if MARK in s:
        for old, new in edits:
            if new not in s: die("%s: only part of this patch is present" % p)
        out.append((p, None)); continue
    for old, new in edits:
        if s.count(old) != 1: die("%s: anchor not found exactly once (drift?): %s" % (p, old.strip().split("\n")[-1]))
        s = s.replace(old, new, 1)
    out.append((p, s))
for p, s in out:
    if s is None: print("SKIP already applied: " + p)
    else: open(p, "w").write(s); print("OK   " + p)
PY
echo "=== no executable memory without JIT complete ==="
