#!/usr/bin/env python3
"""Print the Python front door scoreboard, or run rows that fill it.

    scoreboard.py                     print every row from recorded results
    scoreboard.py run [--scale N] [--jobs N] [ROW ...]
                                      run rows on this machine, then print
    scoreboard.py linux [--scale N] [--jobs N] [ROW ...]
                                      run rows in Linux x86-64 containers

A row with no recorded result prints "not run". Each row records one JSON
file per platform under packages/python/builds/scoreboard/.

`run` installs the wheel from packages/python/builds/dist into a fresh
virtual environment in a temporary directory, copies the rows and their
x2c sources there, and runs each row with that environment's Python: no
row imports anything from this checkout. The census row alone reads the
checkout, whose sources it counts. `--scale` shrinks every count for a
trial run; a row is green only at scale 1, and a trial never replaces a
recorded full-scale result. `--jobs` (4 unless given) is
the most processes a row runs at once, and the CPU limit of each Linux
container. The speed row needs an otherwise idle machine.
"""
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PACKAGE = os.path.dirname(HERE)
ROOT = os.path.dirname(os.path.dirname(PACKAGE))
RESULTS = os.path.join(PACKAGE, "builds", "scoreboard")
PLATFORMS = ("macos-arm64", "linux-x86_64")

# name, title, done state, runner module under harness/rows
ROWS = (
    ("install", "Install matrix",
     "green for at least two CPython minor versions"),
    ("roundtrip", "Round trips", "at least 1,000,000 cases, 0 mismatches"),
    ("hostile", "Hostile calls", "at least 1,000,000 calls, 0 process deaths"),
    ("census", "Signature census", "0 unexplained refusals"),
    ("differential", "Library differential", "0 unexplained disagreements"),
    ("memory", "Memory", "flat across 1,000,000 calls per type"),
    ("speed", "Speed", "table filled; call overhead below 342 ns"),
)


# Rows that count the same things at every scale.
UNSCALED = ("install", "census")


def host_platform():
    system = {"Darwin": "macos", "Linux": "linux"}.get(platform.system())
    machine = {"aarch64": "arm64", "AMD64": "x86_64"}.get(
        platform.machine(), platform.machine())
    return f"{system}-{machine}"


def result_path(name, where):
    return os.path.join(RESULTS, where, name + ".json")


def load(name, where):
    try:
        with open(result_path(name, where)) as source:
            return json.load(source)
    except (OSError, ValueError):
        return None


def record(name, where, result, python):
    """Stores a row's result for one platform."""
    os.makedirs(os.path.join(RESULTS, where), exist_ok=True)
    result = dict(result, row=name, platform=where, python=python)
    with open(result_path(name, where), "w") as out:
        json.dump(result, out, indent=1, sort_keys=True)
        out.write("\n")


def mark_emulated(name, where):
    """Notes on a container's result that this host emulated its machine."""
    result, host = load(name, where), host_platform()
    if result and host.split("-")[1] != where.split("-")[1]:
        record(name, where, dict(result, emulated=host), result["python"])


def cell(result):
    if not result:
        return "not run"
    status = result["status"].upper()
    # A row is green only at scale 1.
    if status == "GREEN" and "(trial at scale" in result["summary"]:
        status = "TRIAL PASSED"
    return f"{status}: {result['summary']}"


def show(out=sys.stdout):
    print("Python front door scoreboard", file=out)
    print(f"results: {os.path.relpath(RESULTS, ROOT)}", file=out)
    for name, title, done in ROWS:
        print(f"\n{title}  (done: {done})", file=out)
        for where in PLATFORMS:
            result = load(name, where)
            print(f"  {where:13} {cell(result)}", file=out)
            if (result or {}).get("emulated"):
                print(f"      ran {where} under emulation on a "
                      f"{result['emulated']} host; no native {where} "
                      "figure exists", file=out)
            for line in (result or {}).get("details", {}).get("lines", ()):
                print(f"      {line}", file=out)


def wheel_for(where):
    tag = {"macos-arm64": ("macosx", "arm64"),
           "linux-x86_64": ("linux", "x86_64")}[where]
    dist = os.path.join(PACKAGE, "builds", "dist")
    found = [os.path.join(dist, file) for file in sorted(
        os.listdir(dist) if os.path.isdir(dist) else ())
        if file.endswith(".whl") and all(part in file for part in tag)]
    if not found:
        sys.exit(f"no wheel for {where} in {os.path.relpath(dist, ROOT)}; "
                 "run make python-wheel")
    return max(found, key=os.path.getmtime)


def options(argv):
    """`(scale, jobs, row names)` from `[--scale N] [--jobs N] [ROW ...]`."""
    chosen = {"--scale": "1", "--jobs": "4"}
    while argv[:1] and argv[0] in chosen and len(argv) > 1:
        chosen[argv[0]], argv = argv[1], argv[2:]
    if not chosen["--jobs"].isdigit() or int(chosen["--jobs"]) < 1:
        sys.exit("--jobs needs a count of 1 or more")
    known = [name for name, _, _ in ROWS]
    for name in argv:
        if name not in known:
            sys.exit(f"unknown row: {name}")
    return chosen["--scale"], chosen["--jobs"], argv or known


def run(argv):
    scale, jobs, wanted = options(argv)
    where = host_platform()
    wheel = wheel_for(where)
    scratch = tempfile.mkdtemp(prefix="x2c-scoreboard-")
    try:
        for part in ("rows", "cases"):
            shutil.copytree(os.path.join(HERE, part),
                            os.path.join(scratch, part))
        python = os.path.join(scratch, "venv", "bin", "python")
        subprocess.run([sys.executable, "-m", "venv",
                        os.path.join(scratch, "venv")], check=True)
        subprocess.run([python, "-m", "pip", "install", "--no-index",
                        "--no-deps", "--disable-pip-version-check", "-q",
                        wheel], check=True)
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"),
               "HOME": os.path.join(scratch, "home"), "LANG": "C.UTF-8",
               "PYTHONPATH": os.path.join(scratch, "cases"),
               "X2C_PYTHON_CACHE": os.path.join(scratch, "cache")}
        os.makedirs(env["HOME"])
        for name in wanted:
            # The install row makes its own environments, one for each
            # CPython on this machine.
            runner = sys.executable if name == "install" else python
            out = os.path.join(scratch, name + ".json")
            print(f"running {name} ...", file=sys.stderr, flush=True)
            log = os.path.join(scratch, name + ".log")
            with open(log, "wb") as errors:
                done = subprocess.run(
                    [runner, os.path.join(scratch, "rows", name + ".py"),
                     "--out", out, "--wheel", wheel, "--root", ROOT,
                     "--scale", scale, "--jobs", jobs],
                    cwd=os.path.join(scratch, "cases"),
                    env=os.environ if name == "install" else env,
                    stdout=errors, stderr=subprocess.STDOUT)
            try:
                with open(out) as source:
                    result = json.load(source)
            except (OSError, ValueError):
                result = ended_early(done.returncode, out, log)
            if scale != "1" and name not in UNSCALED:
                result["summary"] += f" (trial at scale {scale})"
                kept = load(name, where)
                if kept and "(trial at scale" not in kept["summary"]:
                    print("    a trial does not replace the recorded "
                          f"full-scale result; it was {cell(result)}",
                          file=sys.stderr)
                    continue
            record(name, where, result, platform.python_version())
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def ended_early(status, out, log):
    """The result of a row whose process left none: why the process
    ended, the case it had reached, and the end of what it printed."""
    sys.path.insert(0, os.path.join(HERE, "rows"))
    import _common
    reason = _common.exit_reason(status)
    last = _common.read_note(out + ".last")
    lines = [f"exit reason: {reason}",
             f"last case: {last or 'none recorded'}"]
    lines += [f"output: {line}" for line in _common.tail(log)]
    for line in lines:
        print(f"    {line}", file=sys.stderr)
    return {"status": "red",
            "summary": f"the row's process ended early ({reason}) with no "
                       f"result; last case: {last or 'none recorded'}",
            "details": {"lines": lines}}


# Linux x86-64 runs in containers. One long-lived container holds a copy
# of this checkout and its build; the install row uses a fresh container
# of each CPython image with only the wheel mounted.
CONTAINER = "x2c-linux"
IMAGES = ("python:3.12-bookworm", "python:3.13-bookworm",
          "python:3.14-bookworm")
INSIDE = "/work/x2c"


def build_command(jobs):
    """Builds the compiler, the PIC runtime, an installation, and the
    wheel. `make install` builds every command at once, each with
    BUILD_JOBS C compilers; 16 apiece has exhausted an 8 GiB container."""
    return (f"make build BUILD_JOBS={jobs} && "
            f"make runtime-pic BUILD_JOBS={jobs} && "
            "make install BUILD_JOBS=1 "
            f"PREFIX={INSIDE}/packages/python/builds/home && "
            "python3 packages/python/wheel.py wheel")


def docker(*arguments, **more):
    return subprocess.run(["docker", *arguments], **more)


def linux(argv):
    scale, jobs, wanted = options(argv)
    where = "linux-x86_64"
    if not shutil.which("docker"):
        sys.exit("the Linux rows need docker; their cells stay as they are")
    state = docker("inspect", "-f", "{{.State.Running}}", CONTAINER,
                   capture_output=True, text=True).stdout.strip()
    if not state:
        docker("run", "-d", "--name", CONTAINER, "--platform", "linux/amd64",
               IMAGES[1], "sleep", "infinity", check=True)
    elif state != "true":
        docker("start", CONTAINER, check=True)
    # An emulated build at full width takes the whole machine.
    docker("update", "--cpus", jobs, CONTAINER, check=True,
           stdout=subprocess.DEVNULL)
    # Copy the checkout's tracked and new files; the container keeps its
    # own builds.
    files = subprocess.run(
        ["git", "ls-files", "-co", "--exclude-standard", "-z"], cwd=ROOT,
        capture_output=True, check=True).stdout.split(b"\0")
    docker("exec", CONTAINER, "mkdir", "-p", INSIDE, check=True)
    with tempfile.NamedTemporaryFile() as listed:
        listed.write(b"\0".join(
            file for file in files if file and os.path.lexists(
                os.path.join(ROOT.encode(), file))))
        listed.flush()
        pack = subprocess.Popen(
            ["tar", "-c", "--no-xattrs", "--null", "-T", listed.name, "-f", "-"], cwd=ROOT,
            stdout=subprocess.PIPE,
            env=dict(os.environ, COPYFILE_DISABLE="1"))
        unpack = docker("exec", "-i", CONTAINER, "tar", "-x", "-C", INSIDE,
                        "-f", "-", stdin=pack.stdout)
        if pack.wait() or unpack.returncode:
            sys.exit("could not copy the checkout into the container")
    print("building in the container ...", file=sys.stderr, flush=True)
    built = docker("exec", "-w", INSIDE, CONTAINER, "sh", "-c",
                   f"({build_command(jobs)}) >/tmp/python-build.log 2>&1")
    if built.returncode:
        docker("exec", CONTAINER, "tail", "-30", "/tmp/python-build.log")
        sys.exit("the Linux build failed; its cells stay as they are")
    dist = os.path.join(PACKAGE, "builds", "dist")
    results = os.path.join(RESULTS, where)
    os.makedirs(results, exist_ok=True)
    docker("cp", f"{CONTAINER}:{INSIDE}/packages/python/builds/dist/.", dist,
           check=True)
    inside = [name for name in wanted if name != "install"]
    if inside:
        ran = docker("exec", "-w", INSIDE, CONTAINER, "python3",
                     "packages/python/harness/scoreboard.py", "run",
                     "--scale", scale, "--jobs", jobs, *inside,
                     stdout=subprocess.DEVNULL)
        for name in inside:
            copied = docker(
                "cp", f"{CONTAINER}:{INSIDE}/packages/python/builds/"
                f"scoreboard/{where}/{name}.json", results,
                stderr=subprocess.DEVNULL)
            if copied.returncode:
                print(f"{name}: no result from the container, whose run "
                      f"ended with status {ran.returncode}; its cell stays "
                      "as it is", file=sys.stderr)
        # Only the speed row's figures depend on how fast the machine is.
        if "speed" in inside:
            mark_emulated("speed", where)
    if "install" in wanted:
        linux_install(where, dist, results, jobs)


def linux_install(where, dist, results, jobs):
    wheel = os.path.basename(wheel_for(where))
    parts = tempfile.mkdtemp(prefix="install-", dir=results)
    try:
        for image in IMAGES:
            print(f"running install in {image} ...", file=sys.stderr,
                  flush=True)
            part = os.path.join(parts, image.replace(":", "-") + ".json")
            done = docker(
                "run", "--rm", "--platform", "linux/amd64", "--cpus", jobs,
                "-v", f"{dist}:/wheels:ro",
                "-v", f"{os.path.join(HERE, 'rows')}:/rows:ro",
                "-v", f"{parts}:/out", image, "python3",
                "/rows/install.py", "--out",
                f"/out/{os.path.basename(part)}", "--wheel",
                f"/wheels/{wheel}", "--pythons", "python3")
            if not os.path.exists(part):
                with open(part, "w") as out:
                    json.dump({"details": {"lines": [
                        f"{image}: FAILED: its container ended with status "
                        f"{done.returncode} and no result"],
                        "data": {"verdicts": [False]}}}, out)
        found = sorted(os.path.join(parts, file)
                       for file in os.listdir(parts)
                       if file.endswith(".json"))
        merged = os.path.join(parts, "merged")
        subprocess.run([sys.executable,
                        os.path.join(HERE, "rows", "install.py"), "--out",
                        merged, "--merge", *found], check=True)
        with open(merged) as source:
            record("install", where, json.load(source), "one per image")
    finally:
        shutil.rmtree(parts, ignore_errors=True)


def main(argv):
    if argv[:1] == ["run"]:
        run(argv[1:])
    elif argv[:1] == ["linux"]:
        linux(argv[1:])
    elif argv:
        sys.exit(__doc__)
    show()


if __name__ == "__main__":
    main(sys.argv[1:])
