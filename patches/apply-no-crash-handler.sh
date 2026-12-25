#!/usr/bin/env bash
# Iris — crash handler off on Linux and Android (jegly 2026-12-25: "iris should have debugging turned off, in android and
# linux"; verified against 159.0.8154.107).
# Before: Chromium's crash handler (Crashpad) debugs every crashed process with ptrace to build a report. Iris never uploads
# or writes that report (apply-no-crash-dumps.sh), but the debugging still happened: on GrapheneOS each page crash showed
# "Iris tried to use native code debugging"; on Linux chrome_crashpad_handler ran next to the browser the whole time and
# every process named it as its allowed debugger (PR_SET_PTRACER).
# After: no handler program is started and no process is debugged. (A crashing Android child still marks itself dumpable for
# the moment it takes the browser to close its socket; nothing attaches to it.)
# KEPT on purpose: Crashpad's signal hook inside each process. Linux needs it for WebAssembly bounds checks
# (v8::TryHandleWebAssemblyTrapPosix is its first-chance handler), Android for permissive memory tagging (last-chance
# handler). Without a hook, SetFirst/LastChanceExceptionHandler() write through a null pointer at startup.
#  1. crashpad_client_linux.cc  SignalHandler::HandleCrash(): does nothing (Linux: all processes; Android: browser process,
#                               also DumpWithoutCrashing()); the signal then goes to the previous handler as before.
#  2. crashpad_linux.cc         Linux browser: no StartHandler(); children: no handler socket, no handler pid. With no socket
#                               GetHandlerSocket() is false and upstream already shares nothing with the children.
#  3. crashpad_android.cc       StartHandlerForClient(): starts nothing. The browser closes the socket, so the crashed child
#                               goes on at once; the browser still learns that the child crashed.
# Not covered: Android's own system crash log (tombstones), which is not part of Iris.
# STATUS 2026-12-25: copy-tested only, NOT compile-proven, not run.
# Guarded; idempotent; all files are checked before the first one is written; fails loudly on drift.
set -euo pipefail
SRC="${1:-$HOME/Documents/chromium/src}"
cd "$SRC"
python3 - <<'PY'
import sys
def die(m): sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)
MARK = "// Iris: crash handler off"
CLIENT = "third_party/crashpad/crashpad/client/crashpad_client_linux.cc"
LINUX = "components/crash/core/app/crashpad_linux.cc"
ANDROID = "components/crash/core/app/crashpad_android.cc"

def once(p, s, old, what):
    if s.count(old) != 1: die("%s: %s not found exactly once (drift?)" % (p, what))

def client(p, s):
    old = ("  void HandleCrash(int signo, siginfo_t* siginfo, void* context) {\n"
           "    exception_information_.siginfo_address =\n"
           "        FromPointerCast<decltype(exception_information_.siginfo_address)>(\n"
           "            siginfo);\n"
           "    exception_information_.context_address =\n"
           "        FromPointerCast<decltype(exception_information_.context_address)>(\n"
           "            context);\n"
           "    exception_information_.thread_id = sys_gettid();\n"
           "\n"
           "    ScopedPrSetDumpable set_dumpable(false);\n"
           "    HandleCrashImpl();\n"
           "  }\n")
    new = ("  void HandleCrash(int signo, siginfo_t* siginfo, void* context) {\n"
           "    " + MARK + " (apply-no-crash-handler.sh). No handler is\n"
           "    // started or contacted and the process is not made dumpable. The first-\n"
           "    // and last-chance handlers in HandleOrReraiseSignal() still run.\n"
           "  }\n")
    once(p, s, old, "SignalHandler::HandleCrash()")
    # The hook must survive an invalid socket, or step 2 breaks WebAssembly traps.
    for g in ("handler_->first_chance_handler_(", "handler_->last_chance_handler_(",
              "    if (pid > 0) {\n      pthread_atfork(nullptr, nullptr, SetPtracerAtFork);",
              "    sock_to_handler_.reset(sock.release());\n    handler_pid_ = pid;\n    return Install(unhandled_signals);",
              "    if (!sock_to_handler_.is_valid()) {\n      return false;"):
        once(p, s, g, "expected code '%s'" % g.strip().split("\n")[0])
    return s.replace(old, new, 1)

def linux(p, s):
    a = "    base::FilePath handler_path;\n    if (!base::PathService::Get(base::DIR_EXE, &handler_path)) {\n"
    b = ("    CHECK(client.StartHandler(handler_path, *database_path, metrics_path, url,\n"
         "                              annotations, arguments, false, false, attachments,\n"
         "                              preserve_handles));\n")
    c = ("    int fd = base::GlobalDescriptors::GetInstance()->Get(kCrashDumpSignal);\n"
         "\n"
         "    pid_t pid = 0;\n"
         "    if (!sandbox::NamespaceSandbox::InNewUserNamespace()) {\n"
         "      std::string pid_string =\n"
         "          base::CommandLine::ForCurrentProcess()->GetSwitchValueASCII(\n"
         "              switches::kCrashpadHandlerPid);\n"
         "      bool parsed = base::StringToInt(pid_string, &pid);\n"
         "      DCHECK(parsed);\n"
         "    }\n\n")
    d = "    client.SetHandlerSocket(crashpad::ScopedFileHandle(fd), pid);\n"
    once(p, s, a, "start of the handler setup"); once(p, s, b, "StartHandler() call")
    once(p, s, c, "child handler socket"); once(p, s, d, "SetHandlerSocket() call")
    i, j = s.index(a), s.index(b)
    if not (i < j < s.index(c) < s.index(d)): die("%s: handler setup is in a different order (drift?)" % p)
    if "\n  } else {\n" in s[i:j]: die("%s: handler setup spans another branch (drift?)" % p)
    s = (s[:i] +
         "    " + MARK + " (apply-no-crash-handler.sh): no\n"
         "    // chrome_crashpad_handler process. An empty socket still installs the signal\n"
         "    // hook that WebAssembly traps need.\n"
         "    CHECK(client.SetHandlerSocket(crashpad::ScopedFileHandle(), 0));\n" + s[j + len(b):])
    s = s.replace(c, "", 1)
    return s.replace(d, "    // Iris: no handler to talk to, no process allowed to debug this one.\n"
                        "    client.SetHandlerSocket(crashpad::ScopedFileHandle(), 0);\n", 1)

def android(p, s):
    old = ("bool StartHandlerForClient(int fd, bool write_minidump_to_database) {\n"
           "  return HandlerStarter::Get()->StartHandlerForClient(\n"
           "      GetCrashReporterClient(), fd, write_minidump_to_database);\n"
           "}\n")
    new = ("bool StartHandlerForClient(int fd, bool write_minidump_to_database) {\n"
           "  " + MARK + " (apply-no-crash-handler.sh). The caller closes\n"
           "  // `fd`, which tells the crashed child to go on without a dump.\n"
           "  return true;\n"
           "}\n")
    once(p, s, old, "StartHandlerForClient()")
    return s.replace(old, new, 1)

out = []
for p, f in ((CLIENT, client), (LINUX, linux), (ANDROID, android)):
    s = open(p).read()
    out.append((p, None if MARK in s else f(p, s)))
for p, s in out:
    if s is None: print("SKIP already applied: " + p)
    else: open(p, "w").write(s); print("OK   " + p)
PY
echo "=== crash handler off complete ==="
