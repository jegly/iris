#!/usr/bin/env python3
# Iris - source manifest: which source a release was built from, in a form anyone can check.
#
#   make     iris-source-manifest.py make <chromium-src> <iris-repo> <gn-args-file> > SOURCE-MANIFEST.txt
#   compare  iris-source-manifest.py compare <manifest-a> <manifest-b>
#
# The manifest records: the Chromium commit and its tree, the Iris commit, the SHA-256 of the build settings, the commit of
# every component repository inside the Chromium checkout, and the SHA-256 of every file that differs from those commits.
# Every tracked file is hashed again (git's own "unchanged" cache is not used), so an edited file can't hide.
#
# WHAT IT PROVES: two people with the same manifest had the same git-tracked source, plus the same added files.
# WHAT IT DOES NOT PROVE: that a .deb was built from that source. For that, build it yourself and compare the files.
# NOT COVERED: files git ignores, which includes the downloaded compilers and tools (Chromium's DEPS file pins those by hash).
#
# Read-only: never writes to the checkout or to its git index.
# SPDX-License-Identifier: GPL-2.0-or-later
import concurrent.futures, hashlib, os, subprocess, sys, tempfile

def die(m):
    sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

def git(gitdir, worktree, index, *args):
    env = dict(os.environ, GIT_OPTIONAL_LOCKS="0", GIT_INDEX_FILE=index, GIT_CONFIG_NOSYSTEM="1")
    r = subprocess.run(["git", "--git-dir", gitdir, "--work-tree", worktree, "-c", "core.fsmonitor=false",
                        "-c", "core.untrackedCache=false", "-c", "core.fileMode=true", "-c", "core.quotePath=false",
                        *args], cwd=worktree, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode:
        die("git %s in %s: %s" % (args[0], worktree, r.stderr.decode(errors="replace").strip()))
    return r.stdout

def entry(root, path):
    p = os.path.join(root, path)
    if os.path.islink(p):
        return "link:" + os.readlink(p), "120000"
    if not os.path.exists(p):
        return "deleted", "000000"
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest(), "100755" if os.stat(p).st_mode & 0o100 else "100644"

def collect(gitdir, worktree):
    """(commit, tree, [(path, hash, mode)]) of one repository; hashes every tracked file."""
    with tempfile.TemporaryDirectory(prefix="iris-manifest.") as t:
        idx = os.path.join(t, "index")
        git(gitdir, worktree, idx, "read-tree", "HEAD")       # fresh index: nothing is assumed unchanged
        out = git(gitdir, worktree, idx, "status", "--porcelain=v1", "-z", "-uall", "--no-renames", "--ignore-submodules=all")
        commit, tree = git(gitdir, worktree, idx, "rev-parse", "HEAD", "HEAD^{tree}").decode().split()
    files = []
    for rec in out.decode("utf-8", "surrogateescape").split("\0"):
        if rec:
            path = rec[3:]
            if path.endswith("/"):                            # a nested repository, listed on its own
                continue
            files.append((path,) + entry(worktree, path))
    return commit, tree, sorted(files)

def repos(src):
    for d, dirs, names in os.walk(src):
        if d == src:
            dirs[:] = [x for x in dirs if x not in ("out", ".git")]
        elif ".git" in dirs or ".git" in names:
            yield os.path.relpath(d, src)
        dirs[:] = [x for x in dirs if x != ".git" and not os.path.islink(os.path.join(d, x))]

def gitdir_of(path):
    return subprocess.run(["git", "-C", path, "rev-parse", "--absolute-git-dir"], check=True,
                          stdout=subprocess.PIPE, text=True).stdout.strip()

def make(src, iris, args_file):
    src, iris = os.path.abspath(src), os.path.abspath(iris)
    names = sorted(repos(src))
    with concurrent.futures.ThreadPoolExecutor(3) as ex:
        main = ex.submit(collect, gitdir_of(src), src)
        parts = list(ex.map(lambda r: collect(gitdir_of(os.path.join(src, r)), os.path.join(src, r)), names))
        commit, tree, files = main.result()
    if subprocess.run(["git", "-C", iris, "status", "--porcelain"], stdout=subprocess.PIPE).stdout:
        die("the Iris repository has uncommitted changes: commit them first")
    iris_commit = subprocess.run(["git", "-C", iris, "rev-parse", "HEAD"], check=True, stdout=subprocess.PIPE, text=True).stdout.strip()
    ver = dict(l.strip().split("=") for l in open(os.path.join(src, "chrome/VERSION")) if "=" in l)
    print("# Iris source manifest, format 1")
    print("chromium-version " + ".".join(ver[k] for k in ("MAJOR", "MINOR", "BUILD", "PATCH")))
    print("chromium-commit " + commit)
    print("chromium-tree " + tree)
    print("iris-commit " + iris_commit)
    print("gn-args-sha256 " + hashlib.sha256(open(args_file, "rb").read()).hexdigest())
    for r, (c, _, _) in zip(names, parts):
        print("repo %s %s" % (c, r))
    n = 0
    for prefix, fs in [("", files)] + [(r + "/", p[2]) for r, p in zip(names, parts)]:
        for path, h, mode in fs:
            print("file %s %s %s" % (h, mode, prefix + path)); n += 1
    print("# %d repositories, %d changed or added files" % (len(names) + 1, n))

def load(p):
    d = {}
    for l in open(p, errors="surrogateescape"):
        l = l.rstrip("\n")
        if not l or l.startswith("#"): continue
        kind, rest = l.split(" ", 1)
        if kind == "file":
            h, mode, path = rest.split(" ", 2); d["file " + path] = h + " " + mode
        elif kind == "repo":
            c, path = rest.split(" ", 1); d["repo " + path] = c
        else: d[kind] = rest
    return d

def compare(a, b):
    x, y = load(a), load(b)
    bad = [k for k in sorted(set(x) | set(y)) if x.get(k) != y.get(k)]
    for k in bad:
        print("DIFFERENT %s\n   %s: %s\n   %s: %s" % (k, a, x.get(k, "(not listed)"), b, y.get(k, "(not listed)")))
    print("RESULT: %s (%d entries compared, %d different)" % ("DIFFERENT" if bad else "SAME SOURCE", len(set(x) | set(y)), len(bad)))
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 4 and a[0] == "make": make(*a[1:])
    elif len(a) == 3 and a[0] == "compare": compare(*a[1:])
    else: die("usage: make <chromium-src> <iris-repo> <gn-args-file> | compare <manifest-a> <manifest-b>")
