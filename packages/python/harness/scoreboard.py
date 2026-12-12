#!/usr/bin/env python3
"""Print the Python front door scoreboard, or run rows that fill it.

    scoreboard.py                 print every row from the recorded results
    scoreboard.py run [ROW ...]   run rows on this machine, then print
    scoreboard.py linux [ROW ...] run rows in a Linux x86-64 container

A row with no recorded result prints "not run". Each row records one JSON
file per platform under packages/python/builds/scoreboard/.
"""
import json
import os
import platform
import subprocess
import sys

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


def record(name, status, summary, details=None):
    """Called by a row to store its result for this platform."""
    where = host_platform()
    os.makedirs(os.path.join(RESULTS, where), exist_ok=True)
    result = {"row": name, "platform": where, "status": status,
              "summary": summary, "details": details or {},
              "python": platform.python_version()}
    with open(result_path(name, where), "w") as out:
        json.dump(result, out, indent=1, sort_keys=True)
        out.write("\n")
    return result


def cell(result):
    if not result:
        return "not run"
    return f"{result['status'].upper()}: {result['summary']}"


def show(out=sys.stdout):
    print("Python front door scoreboard", file=out)
    print(f"results: {os.path.relpath(RESULTS, ROOT)}", file=out)
    for name, title, done in ROWS:
        print(f"\n{title}  (done: {done})", file=out)
        for where in PLATFORMS:
            result = load(name, where)
            print(f"  {where:13} {cell(result)}", file=out)
            for line in (result or {}).get("details", {}).get("lines", ()):
                print(f"      {line}", file=out)


def run(names):
    wanted = names or [name for name, _, _ in ROWS]
    known = {name for name, _, _ in ROWS}
    for name in wanted:
        if name not in known:
            sys.exit(f"unknown row: {name}")
    for name in wanted:
        script = os.path.join(HERE, "rows", name + ".py")
        if not os.path.exists(script):
            print(f"{name}: no runner yet", file=sys.stderr)
            continue
        subprocess.run([sys.executable, script], check=False)


def main(argv):
    if argv[:1] == ["run"]:
        run(argv[1:])
    elif argv[:1] == ["linux"]:
        script = os.path.join(HERE, "linux.sh")
        subprocess.run([script, *argv[1:]], check=False)
    elif argv:
        sys.exit(__doc__)
    show()


if __name__ == "__main__":
    main(sys.argv[1:])
