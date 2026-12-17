#!/usr/bin/env python3
"""Compare the two cache guards in disposable x2c homes on the real UI unit."""

from collections import Counter
import os
from pathlib import Path
import shutil
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter_ns

ROOT = Path(__file__).resolve().parents[3]
VIEW = ROOT / "packages/x2cui/src/x2cui-view.x"
HELPER = ROOT / "etc/meta-helper.x"


def helper_source(variant, trace):
    source = HELPER.read_text()
    guard = "if (helper_query_cache) {"
    if source.count(guard) != 2:
        raise RuntimeError("The helper cache guards changed. Revisit this comparison.")
    if variant == "nonnull":
        source = source.replace(guard, "if (helper_query_cache != NULL) {")
    if trace:
        # Count after cache lookup, immediately before sending each request.
        for marker, label, name in [
            ("  if (!_reply(%(query", "query", "operation"),
            ("  Var target;\n  auto Array notices", "call", "name"),
        ]:
            if source.count(marker) != 1:
                raise RuntimeError(f"Missing or ambiguous probe location: {marker}")
            line = f'  fprintf(stderr, "{label} %s\\n", {name});\n'
            source = source.replace(marker, line + marker)
    return source


def compare(work, include):
    home = work / "home"
    for directory in ("lib", "src", "include", "etc"):
        shutil.copytree(ROOT / directory, home / directory, symlinks=True)
    (home / "builds").symlink_to(ROOT / "builds")
    variants = ("original", "nonnull")
    warm = {name: [] for name in variants}
    reference = None
    for run in range(12):
        trace = run == 0
        for variant in variants if run % 2 else variants[::-1]:
            (home / "etc/meta-helper.x").write_text(helper_source(variant, trace))
            cache = work / (variant + ("-trace" if trace else ""))
            env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(cache))
            out = work / f"{variant}-{run}"
            cmd = [ROOT / "builds/0/x2c", "translate", "-q", "--out-dir", out,
                   "-I", include, VIEW]
            start = perf_counter_ns()
            result = subprocess.run(cmd, cwd=ROOT, env=env, stderr=subprocess.PIPE)
            ms = (perf_counter_ns() - start) / 1e6
            if result.returncode:
                sys.stderr.buffer.write(result.stderr)
                result.check_returncode()
            emitted = [(out / VIEW.with_suffix(ext).name).read_bytes() for ext in (".c", ".h")]
            if reference is None:
                reference = emitted
            elif reference != emitted:
                raise RuntimeError(f"Generated output changed for {variant} run {run}")
            if trace:
                calls = 0
                counts = Counter()
                for line in result.stderr.decode().splitlines():
                    if line.startswith("call "):
                        calls += 1
                        caller = line[5:]
                    elif line.startswith("query "):
                        counts[caller] += 1
                print(variant, calls, "calls", sum(counts.values()), "queries",
                      dict(counts), flush=True)
            elif run == 1:
                print(variant, f"cold {ms:.3f} ms", flush=True)
            else:
                warm[variant].append(ms)
                print(variant, f"warm {run-1} {ms:.3f} ms", flush=True)
    for variant, times in warm.items():
        print(variant, f"warm median {median(times):.3f} ms")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: view.py PATH_TO_CUI_INCLUDE")
    with TemporaryDirectory(dir="/tmp") as directory:
        compare(Path(directory), Path(sys.argv[1]).resolve())
