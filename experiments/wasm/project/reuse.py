"""Build four package consumers with the original flags and one fewer -I."""
import argparse
from collections import Counter
import os
from pathlib import Path
import re
import shlex
import shutil
from statistics import median
import subprocess as sp
from tempfile import TemporaryDirectory
from time import perf_counter

from client import ROOT, STAGE
from run import HELPER

EXAMPLES = ("counter", "todo", "mail", "orders")


def run(home, prefix, pairs):
    for name in ("lib", "include", "src", "etc", "packages/tools", "packages/x2cui"):
        shutil.copytree(ROOT / name, home / name, symlinks=True,
                        ignore=shutil.ignore_patterns("builds", "deps"))
    for name in ("dependency.mk", "package.mk"):
        shutil.copy(ROOT / "packages" / name, home / "packages")
    stage = home / "builds/0"
    shutil.copytree(STAGE, stage, symlinks=True)
    driver = stage / "x2c"
    package = home / "packages/x2cui"
    helper = home / "etc/meta-helper.x"
    original = sp.check_output(["git", "cat-file", "blob", HELPER], cwd=ROOT).decode()
    helper.write_text(original)
    env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(home / "cache"))
    make = ["make", f"X2C={driver}", f"CUI_PREFIX={prefix}"]
    sp.run([*make, "-j", "3", "build"], cwd=package, env=env, check=True)

    # Use the package's own build recipe. Keep the same output paths for
    # #line directives. Each sample rebuilds only the consumer.
    commands = {}
    for name in EXAMPLES:
        text = sp.check_output([*make, "-n", f"builds/{name}"], cwd=package, env=env, text=True)
        line, = [s for s in text.replace("\\\n", " ").splitlines()
                 if f"build --output builds/{name} " in s]
        command = shlex.split(line)
        idx = [i for i, token in enumerate(command) if token == "-I"]
        if len(idx) != 2 or any(command[i+1] != str(prefix / "include") for i in idx):
            raise RuntimeError(f"expected two CUI include options in {line}")
        i = idx[-1]
        commands[name] = [command, command[:i] + command[i+2:]]

    expected = {}

    def sample(name, mode, trace=False):
        builds = package / "builds"
        product = builds / name
        intermediate = builds / f"{name}-build"
        if intermediate.exists():
            shutil.rmtree(intermediate)
        product.unlink(missing_ok=True)
        start = perf_counter()
        p = sp.run(commands[name][mode], cwd=package, env=env, capture_output=True)
        elapsed = 1000 * (perf_counter() - start)
        log = (p.stdout + p.stderr).decode()
        if p.returncode:
            raise RuntimeError(log[-2000:])
        files = []
        for ext in ("c", "h"):
            path, = (intermediate / "gen").glob(f"*/{name}.{ext}")
            files.append(path.read_bytes())
        if trace:
            calls = Counter(re.findall(r"^probe (\S+)$", log, re.M))
            print(name, mode, sum(calls.values()), "calls", dict(calls))
            if name != "counter":
                shot = home / "render.png"
                if shot.exists():
                    shot.unlink()
                sp.run([product, "--shot", shot], cwd=package, check=True)
                files.append(shot.read_bytes())
        for i, data in enumerate(files):
            if expected.setdefault((name, i), data) != data:
                raise RuntimeError(f"{name} output {i} changed")
        return elapsed

    marker = "  Var target;\n  auto Array notices"
    assert original.count(marker) == 1
    helper.write_text(original.replace(marker, '  fprintf(stderr, "probe %s\\n", name.str());\n' + marker))
    for name in EXAMPLES:
        for mode in (0, 1):
            sample(name, mode, True)
    helper.write_text(original)
    for mode in (0, 1):
        sample("counter", mode)  # Warm both project helpers without tracing.
    totals = [[], []]
    for i in range(pairs):
        for mode in ((1, 0) if i % 2 else (0, 1)):
            times = [sample(name, mode) for name in EXAMPLES]
            totals[mode].append(sum(times))
            print("ms", i, mode, *(round(t, 2) for t in times), "sum", round(sum(times), 2))
    print("four executable builds, median ms", *(round(median(t), 2) for t in totals))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prefix", type=Path, help="installed CUI prefix")
    parser.add_argument("--pairs", type=int, default=4)
    args = parser.parse_args()
    with TemporaryDirectory(dir="/tmp") as tmp:
        run(Path(tmp), args.prefix.absolute(), args.pairs)
