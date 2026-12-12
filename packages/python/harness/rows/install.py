"""Install matrix: the wheel in a fresh environment of each CPython.

For each interpreter the row makes an empty virtual environment, installs
the wheel from its file with no index, writes one x2c source file in an
empty directory, and runs `import shop` there. The child process has no
PYTHONPATH, its own HOME, and no checkout directory on sys.path. It then
imports again from the cache, receives an x2c Error as an exception, and
asks for a build with no C compiler on PATH.

    install.py --out FILE --wheel WHEEL [--pythons a,b] [--root CHECKOUT]
    install.py --out FILE --merge PART.json ...
"""
import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile

SOURCE = '''\
/** Returns the sum of the prices. */
double total(List prices) {
  double sum = 0;
  foreach (double price in prices) sum += price;
  return sum;
}

String greet(String name) => "hello, " + name;

long checked(long count) {
  if (count < 0) raise %(bad-arg (operation "checked") (count $count));
  return count;
}
'''

CHILD = '''\
import json, os, sys, time
start = time.perf_counter()
import shop
spent = time.perf_counter() - start
import x2c
out = {"seconds": spent, "version": sys.version.split()[0],
       "package": os.path.dirname(x2c.__file__), "paths": sys.path,
       "total": shop.total([1.5, 2.5]), "greet": shop.greet("you"),
       "doc": shop.total.__doc__}
try:
    shop.checked(-1)
except x2c.Error as problem:
    out["error"] = [problem.cause, dict(problem.fields)]
print(json.dumps(out))
'''

NO_COMPILER = '''\
import sys
try:
    import shop
except ImportError as problem:
    print(problem)
    sys.exit(0)
sys.exit("the import succeeded with no C compiler")
'''


def found(names):
    seen, out = set(), []
    for name in names:
        path = shutil.which(name)
        real = os.path.realpath(path) if path else None
        if real and real not in seen:
            seen.add(real)
            out.append(path)
    return out


def child(python, script, directory, home, extra=None):
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin",
           "HOME": home, "TMPDIR": home, "LANG": "C.UTF-8"}
    env.update(extra or {})
    return subprocess.run([python, "-c", script], cwd=directory, env=env,
                          capture_output=True, text=True, timeout=600)


def tried(python, wheel, root):
    """One interpreter's line and whether it passed."""
    version = subprocess.run(
        [python, "-c", "import sys; print('%d.%d.%d' % sys.version_info[:3])"],
        capture_output=True, text=True).stdout.strip()
    name = f"CPython {version}"
    if tuple(map(int, version.split(".")[:2])) < (3, 12):
        return f"{name}: not tried; the wheel supports 3.12 and later", None
    work = tempfile.mkdtemp(prefix="x2c-install-")
    try:
        return check(name, python, wheel, root, work)
    except subprocess.TimeoutExpired:
        return f"{name}: FAILED: a step ran for 10 minutes", False
    finally:
        shutil.rmtree(work, ignore_errors=True)


def check(name, python, wheel, root, work):
    venv, project, home = (os.path.join(work, part)
                           for part in ("venv", "project", "home"))
    os.makedirs(project)
    os.makedirs(home)
    done = subprocess.run([python, "-m", "venv", venv],
                          capture_output=True, text=True)
    if done.returncode:
        return f"{name}: FAILED: venv: {done.stderr.strip()[-200:]}", False
    inside = os.path.join(venv, "bin", "python")
    done = subprocess.run(
        [inside, "-m", "pip", "install", "--no-index", "--no-deps",
         "--disable-pip-version-check", "-q", wheel],
        capture_output=True, text=True)
    if done.returncode:
        return f"{name}: FAILED: pip: {done.stderr.strip()[-300:]}", False
    with open(os.path.join(project, "shop.x"), "w") as out:
        out.write(SOURCE)
    runs = []
    for _ in range(2):
        done = child(inside, CHILD, project, home)
        if done.returncode:
            return (f"{name}: FAILED: import shop: "
                    f"{done.stderr.strip()[-400:]}"), False
        runs.append(json.loads(done.stdout.splitlines()[-1]))
    first, second = runs
    problems = []
    if first["total"] != 4.0 or first["greet"] != "hello, you":
        problems.append("wrong results")
    if first.get("error") != ["bad-arg", {"operation": "checked",
                                           "count": -1}]:
        problems.append(f"x2c Error arrived as {first.get('error')}")
    if "sum of the prices" not in (first["doc"] or ""):
        problems.append("no docstring")
    outside = [path for path in first["paths"] + [first["package"]]
               if root and path and os.path.realpath(path).startswith(root)]
    if outside:
        problems.append(f"checkout on a path: {outside[0]}")
    if not os.path.realpath(first["package"]).startswith(
            os.path.realpath(venv)):
        problems.append("x2c was not imported from the environment")
    bare = os.path.join(work, "bare")
    os.makedirs(bare)
    done = child(inside, NO_COMPILER, project, bare,
                 {"PATH": os.path.join(work, "nothing"),
                  "X2C_PYTHON_CACHE": os.path.join(bare, "cache")})
    said = done.stdout.strip()
    if done.returncode or "needs a C compiler" not in said:
        problems.append("no plain message without a C compiler: "
                        + (said or done.stderr.strip())[-200:])
    if problems:
        return f"{name}: FAILED: " + "; ".join(problems), False
    return (f"{name}: installed and imported; first import "
            f"{first['seconds']:.2f} s, cached import "
            f"{second['seconds'] * 1e3:.0f} ms; x2c Error crossed; "
            "no C compiler gives an ImportError that says so"), True


def write(out, lines, verdicts):
    passed = sum(1 for verdict in verdicts if verdict)
    failed = sum(1 for verdict in verdicts if verdict is False)
    with open(out, "w") as target:
        json.dump({"status": "green" if passed >= 2 and not failed else "red",
                   "summary": f"{passed} CPython versions pass, "
                              f"{failed} fail",
                   "details": {"lines": lines,
                               "data": {"verdicts": verdicts}}}, target)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--wheel")
    parser.add_argument("--root")
    parser.add_argument("--scale")
    parser.add_argument("--jobs")
    parser.add_argument("--pythons")
    parser.add_argument("--merge", nargs="+")
    options = parser.parse_args()
    lines, verdicts = [], []
    if options.merge:
        for path in options.merge:
            with open(path) as part:
                details = json.load(part)["details"]
            lines += details["lines"]
            verdicts += details["data"]["verdicts"]
    else:
        names = options.pythons.split(",") if options.pythons else [
            f"python3.{minor}" for minor in range(10, 17)]
        root = os.path.realpath(options.root) if options.root else None
        for python in found(names):
            with open(options.out + ".last", "w") as last:
                last.write(f"interpreter {python}")
            line, verdict = tried(python, os.path.abspath(options.wheel),
                                  root)
            lines.append(line)
            verdicts.append(verdict)
    write(options.out, lines, verdicts)


if __name__ == "__main__":
    main()
