#!/usr/bin/env python3
"""Run after make build-safe. Times include fresh compiler and helper processes."""

from itertools import permutations
import os
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter_ns

ROOT = Path(__file__).resolve().parents[3]
STAGE = ROOT / "builds/0"
FIXTURE = ROOT / "unittest/compiler-fixtures/meta-helper-compiler-query.x"


def workload(source, direct):
    # Six signatures across 33 names. Skip the context as in x2cui_view_table.
    names, declarations = [], []
    checksum = 0
    for i in range(33):
        fn = f"view_{i}"
        names.append(f'"{fn}"')
        arg = ("int", "double", "char")[i % 3]
        result = ("int", "void")[i % 2]
        declarations.append(f"{result} {fn}(int ctx, {arg} value, int flag);")
        for c in f"{fn}value({arg})flag(int)({result})":
            checksum = (checksum * 31 + ord(c)) % 1000003

    prototypes = "\n".join(declarations)
    lookup = "" if direct else "List types = Type.parameters(Code.type(x2c_ident(fn)));"
    count = "params" if direct else "types"
    param = "row[1]" if direct else "types[i]"
    source.write_text(f'''#include "x2c.x"
#include "meta.x"
#include <stdio.h>

{prototypes}

meta static int add_text(int sum, String text) {{
  for (int i = 0; i < text.len(); i++) sum = (sum * 31 + text[i]) % 1000003;
  return sum;
}}

meta static int reflect(void) {{
  int sum = 0;
  foreach (String fn in %({" ".join(names)})) {{
    sum = add_text(sum, fn);
    List params = Code.named_parameters(fn);
    {lookup}
    int count = {count}.len();
    for (int i = 1; i < count; i++) {{
      List row = params[i];
      String name = row[0];
      Type type = {param};
      sum = add_text(add_text(sum, name), type.repr());
    }}
    Type result = Type.return_type(Code.type(x2c_ident(fn)));
    sum = add_text(sum, result.repr());
  }}
  return sum;
}}

int main(void) {{
  printf("%d %d %d\\n", $reflect(), $reflect(), $reflect());
  return 0;
}}
''', encoding="ascii")
    return (f"{checksum} {checksum} {checksum}\n").encode()


def benchmark(work):
    cases = {"fixture": (FIXTURE, FIXTURE.with_suffix(".stdout").read_bytes())}
    for label in ("split", "direct"):
        source = work / f"{label}.x"
        cases[label] = source, workload(source, label == "direct")

    helpers, warm = {}, {label: [] for label in cases}
    # Prepare each cache once, then measure every ordering once.
    for sample, order in enumerate([tuple(cases), *permutations(cases)]):
        for label in order:
            source, expected = cases[label]
            cache = work / label
            env = dict(os.environ, X2C_CACHE_DIR=str(cache))
            # A new output directory forces translation even on a cache hit.
            out = work / f"{label}-{sample}"
            out.mkdir()
            cmd = [STAGE / "x2c", "translate", "-q", "--out-dir", out, source]
            start = perf_counter_ns()
            subprocess.run(cmd, cwd=work, env=env, check=True)
            ms = (perf_counter_ns() - start) / 1e6

            helper, = cache.glob("meta/project-*/helper")
            stat = helper.stat()
            identity = helper, stat.st_ino, stat.st_mtime_ns
            if sample == 0:
                helpers[label] = identity
            elif helpers[label] != identity:
                raise RuntimeError(f"{label} helper changed on warm run")
            else:
                warm[label].append(ms)

            # Run the actual emitted C outside the timer.
            exe = out / "check"
            subprocess.run(["cc", "-pthread", "-iquote", STAGE / "lib",
                            out / source.with_suffix(".c").name, STAGE / "libx2c.a",
                            "-lm", "-ldl", "-o", exe], cwd=work, check=True)
            actual = subprocess.check_output([exe], cwd=work)
            if actual != expected:
                raise ValueError(f"{label}: {actual!r} != {expected!r}")
            print(label, f"warm{sample}" if sample else "cold", f"{ms:.3f} ms",
                  "inode", stat.st_ino, actual.decode().strip(), flush=True)
    for label, times in warm.items():
        print(label, f"warm median {median(times):.3f} ms")


if __name__ == "__main__":
    with TemporaryDirectory(dir="/tmp") as directory:
        benchmark(Path(directory))
