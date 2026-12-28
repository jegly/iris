#!/usr/bin/env python3
# Iris - source manifest and source zip: which source a release was built from, in a form anyone can check.
#
#   make     iris-source-manifest.py make <chromium-src> <iris-repo> > SOURCE-MANIFEST.txt
#   compare  iris-source-manifest.py compare <manifest-a> <manifest-b>
#   zip      iris-source-manifest.py zip <chromium-src> <iris-repo> <release-version> <output-folder>
#
# The manifest records: the Chromium commit and its tree, the Iris commit, the SHA-256 of the build settings, the commit of
# every component repository inside the Chromium checkout, and the SHA-256 of every file that differs from those commits.
# Every tracked file is read and hashed again; git's own "unchanged" cache is not used, so an edited file can't hide.
#
# The zip (iris-<version>-source.zip) holds this repository at the release commit, SOURCE-MANIFEST.txt and
# iris-changes.diff: everything the patches change in Chromium as one readable diff (images and other binary files are
# only named there; the manifest has their hashes). Same input, same zip, byte for byte.
#
# WHAT IT PROVES: two people with the same manifest had the same git-tracked source, plus the same added files.
# WHAT IT DOES NOT PROVE: that a .deb was built from that source. For that, build it yourself and compare the files.
# NOT COVERED: files that git ignores, which includes the downloaded compilers and tools (Chromium's DEPS pins those by hash).
#
# Never writes to the Chromium checkout or to its git data.
# SPDX-License-Identifier: GPL-2.0-or-later
import hashlib, io, os, subprocess, sys, tarfile, tempfile, zipfile
from concurrent.futures import ProcessPoolExecutor

ARGS = ("build/args-linux.gn", "build/args-android.gn")

def die(m):
    sys.stderr.write("ERROR: " + m + "\n"); sys.exit(1)

def git(d, *args, index=None, inp=None, env=None):
    e = dict(os.environ, GIT_OPTIONAL_LOCKS="0", GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null", **(env or {}))
    if index: e["GIT_INDEX_FILE"] = index
    r = subprocess.run(["git", "-C", d, "-c", "core.fsmonitor=false", "-c", "core.untrackedCache=false", "-c", "core.quotePath=false",
                        "-c", "safe.directory=*", *args], env=e, input=inp, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode: die("git %s in %s: %s" % (args[0], d, r.stderr.decode(errors="replace").strip()[:500]))
    return r.stdout

def text(b): return b.decode("utf-8", "surrogateescape")

def blob(p):
    """'<mode> <git blob hash>' of a file on disk, read from its contents."""
    try:
        if os.path.islink(p): return "120000 " + hashlib.sha1(b"blob %d\0" % len(os.fsencode(os.readlink(p))) + os.fsencode(os.readlink(p))).hexdigest()
        with open(p, "rb") as f: b = f.read()
        return ("100755 " if os.stat(p).st_mode & 0o100 else "100644 ") + hashlib.sha1(b"blob %d\0" % len(b) + b).hexdigest()
    except (FileNotFoundError, NotADirectoryError, IsADirectoryError):
        return "missing"

def entry(p):
    if os.path.islink(p): return "link:" + os.readlink(p), "120000"
    if not os.path.isfile(p): return "deleted", "000000"
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    return h.hexdigest(), "100755" if os.stat(p).st_mode & 0o100 else "100644"

def repos(src):
    for d, dirs, names in os.walk(src):
        if d == src: dirs[:] = [x for x in dirs if x != "out"]
        elif ".git" in dirs or ".git" in names: yield os.path.relpath(d, src)
        dirs[:] = [x for x in dirs if x != ".git" and not os.path.islink(os.path.join(d, x))]

def tracked(gitdir_owner):
    """{path: '<mode> <blob>'} of the checked-out commit."""
    out = {}
    for rec in text(git(gitdir_owner, "ls-tree", "-r", "-z", "HEAD")).split("\0"):
        if rec:
            a, p = rec.split("\t", 1); mode, kind, h = a.split()
            if kind == "blob": out[p] = mode + " " + h
    return out

def changed(src, names):
    """{path below src: '' for a changed or deleted file, '+' for an added one}; hashes every tracked file."""
    work, res = [], {}
    with tempfile.TemporaryDirectory(prefix="iris-manifest.") as t:
        for i, r in enumerate(["."] + names):
            d = os.path.normpath(os.path.join(src, r)); pre = "" if r == "." else r + "/"
            work += [(pre, p, w) for p, w in tracked(d).items()]
            idx = os.path.join(t, "index")
            git(d, "read-tree", "HEAD", index=idx)            # fresh index: files staged by hand still count as added
            # Only the project's own .gitignore files count, not this machine's private git ignore settings.
            for p in text(git(d, "ls-files", "--others", "--exclude-per-directory=.gitignore", "-z", index=idx)).split("\0"):
                if p and not p.endswith("/"): res[pre + p] = "+"
            os.unlink(idx)
    with ProcessPoolExecutor(min(4, os.cpu_count() or 1)) as ex:
        disk = ex.map(blob, [os.path.join(src, pre + p) for pre, p, _ in work], chunksize=500)
        for (pre, p, want), have in zip(work, disk):
            if have == want: continue
            if have[:6] == want[:6] and have != "missing":    # line endings: git may convert them on checkout
                if text(git(os.path.join(src, pre), "hash-object", "--", p)).strip() == want[7:]: continue
            res[pre + p] = ""
    return res

def iris_commit(iris):
    if git(iris, "status", "--porcelain"): die("the Iris repository has uncommitted changes: commit them first")
    return text(git(iris, "rev-parse", "HEAD")).strip()

def manifest(src, iris):
    src = os.path.abspath(src); names = sorted(repos(src)); files = changed(src, names)
    with open(os.path.join(src, "chrome/VERSION")) as f: ver = dict(l.strip().split("=") for l in f if "=" in l)
    commit, tree = text(git(src, "rev-parse", "HEAD", "HEAD^{tree}")).split()
    out = ["# Iris source manifest, format 1", "chromium-version " + ".".join(ver[k] for k in ("MAJOR", "MINOR", "BUILD", "PATCH")),
           "chromium-commit " + commit, "chromium-tree " + tree, "iris-commit " + iris_commit(iris)]
    out += ["settings %s %s" % (hashlib.sha256(git(iris, "show", "HEAD:" + a)).hexdigest(), a) for a in ARGS]
    out += ["repo %s %s" % (text(git(os.path.join(src, r), "rev-parse", "HEAD")).strip(), r) for r in names]
    out += ["file %s %s %s" % (*entry(os.path.join(src, p)), p) for p in sorted(files)]
    out.append("# %d repositories, %d changed or added files" % (len(names) + 1, len(files)))
    return "\n".join(out) + "\n", files, names

def diff(src, files, names):
    """One diff of all changes, made in a throwaway repository so the checkout is not touched."""
    with tempfile.TemporaryDirectory(prefix="iris-diff.") as t:
        git(t, "init", "-q")
        with open(t + "/.git/info/attributes", "w") as f: f.write("*.pb binary\n")          # packed ad-block lists
        with open(t + "/.git/order", "w") as f:                                             # code first, translations last
            f.write("".join("*.%s\n" % x for x in ("cc", "h", "mm", "java", "kt", "rs", "ts", "js", "json5", "gn", "gni", "py", "mojom", "idl", "xml", "html", "css")))
        def put(p, data, mode):
            q = os.path.join(t, p); os.makedirs(os.path.dirname(q), exist_ok=True)
            if os.path.lexists(q): os.unlink(q)
            if mode == "120000": os.symlink(os.fsdecode(data), q); return
            with open(q, "wb") as f: f.write(data)
            os.chmod(q, 0o755 if mode == "100755" else 0o644)
        def add(): git(t, "-c", "core.autocrlf=false", "add", "-f", "-A", ".")
        for p in files:
            if files[p] == "+": continue
            r = max((n for n in names if p.startswith(n + "/")), key=len, default="")
            d = os.path.join(src, r); q = p[len(r) + 1:] if r else p
            put(p, git(d, "cat-file", "blob", "HEAD:" + q), text(git(d, "ls-tree", "HEAD", "--", q)).split()[0])
        add(); ident = {k: "iris" for k in ("GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL")}
        git(t, "commit", "-q", "--allow-empty", "-m", "official", env=ident)
        for p in files:
            s = os.path.join(src, p); q = os.path.join(t, p)
            if os.path.islink(s): put(p, os.fsencode(os.readlink(s)), "120000")
            elif os.path.isfile(s):
                with open(s, "rb") as f: put(p, f.read(), entry(s)[1])
            elif os.path.lexists(q): os.unlink(q)
        add()
        return git(t, "diff", "--cached", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color", "--full-index", "-O.git/order", "HEAD")

def make_zip(src, iris, version, folder):
    src = os.path.abspath(src); m, files, names = manifest(src, iris)
    for a, o in zip(ARGS, ("out/Linux/args.gn", "out/Android/args.gn")):
        p = os.path.join(src, o)
        if os.path.exists(p) and open(p, "rb").read() != git(iris, "show", "HEAD:" + a): die(o + " is not the same as " + a + " in the Iris commit")
    top = "iris-%s-source" % version; out = os.path.join(folder, top + ".zip")
    if os.path.exists(out): die(out + " exists already")
    items = []
    with tarfile.open(fileobj=io.BytesIO(git(iris, "archive", "--format=tar", "HEAD"))) as t:
        for x in t.getmembers():
            if x.isfile(): items.append((x.name, t.extractfile(x).read(), 0o100755 if x.mode & 0o100 else 0o100644))
            elif x.issym(): items.append((x.name, os.fsencode(x.linkname), 0o120777))
    items += [("SOURCE-MANIFEST.txt", m.encode("utf-8", "surrogateescape"), 0o100644), ("iris-changes.diff", diff(src, files, names), 0o100644)]
    if len({n for n, _, _ in items}) != len(items): die("a file name appears twice in the zip")
    with zipfile.ZipFile(out + ".part", "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for n, data, mode in sorted(items):
            i = zipfile.ZipInfo(top + "/" + n, (2026, 1, 1, 0, 0, 0)); i.external_attr = mode << 16; i.create_system = 3; i.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(i, data, compresslevel=9)
    os.replace(out + ".part", out)
    print("%s  %s  (%d files, %.1f MB)" % (entry(out)[0], out, len(items), os.path.getsize(out) / 1e6))

def load(p):
    d = {}
    with open(p, encoding="utf-8", errors="surrogateescape") as f:
        for l in f:
            l = l.rstrip("\n")
            if not l or l.startswith("#"): continue
            kind, rest = l.split(" ", 1)
            if kind == "file": h, mode, path = rest.split(" ", 2); d["file " + path] = h + " " + mode
            elif kind in ("repo", "settings"): h, path = rest.split(" ", 1); d[kind + " " + path] = h
            else: d[kind] = rest
    return d

def compare(a, b):
    x, y = load(a), load(b)
    if "chromium-commit" not in x or "chromium-commit" not in y: die("not a source manifest")
    keys = sorted(set(x) | set(y)); bad = [k for k in keys if x.get(k) != y.get(k)]
    for k in bad: print("DIFFERENT %s\n   %s: %s\n   %s: %s" % (k, a, x.get(k, "(not listed)"), b, y.get(k, "(not listed)")))
    print("RESULT: %s (%d entries compared, %d different)" % ("DIFFERENT" if bad else "SAME SOURCE", len(keys), len(bad)))
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "make": sys.stdout.buffer.write(manifest(a[1], a[2])[0].encode("utf-8", "surrogateescape"))
    elif len(a) == 3 and a[0] == "compare": compare(*a[1:])
    elif len(a) == 5 and a[0] == "zip": make_zip(*a[1:])
    else: die("usage: make <chromium-src> <iris-repo> | compare <manifest-a> <manifest-b> | zip <chromium-src> <iris-repo> <release-version> <output-folder>")
