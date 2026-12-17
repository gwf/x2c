"""Compare live Type.is_text calls through two native helpers and Wasmtime."""
import argparse
from itertools import permutations
import os
from pathlib import Path
import re
import shutil
from statistics import median
import subprocess as sp
import sys
from tempfile import TemporaryDirectory
from time import perf_counter_ns

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
STAGE = ROOT / "builds/0"
sys.path.insert(0, str(HERE.parent / "native"))
from view import helper_source


def build(work, wt):
    src, lib = STAGE / "src", STAGE / "lib"
    objects = sorted(src.glob("*.o")) + sorted(lib.glob("*.o"))
    objects = [p for p in objects if p.name not in ("lisp.o", "lisp-targets.o")]
    obj = work / "meta-native.o"
    objects[objects.index(src / obj.name)] = obj
    cc = ["cc", "-O2", "-pthread", "-fsigned-char", "-iquote", src, "-iquote", lib]
    sp.run(cc + ["-DCompiler_meta_helper_call=measured_call", "-c",
                 src / "meta-native.c", "-o", obj], check=True)
    flags = ["-rdynamic"] if sys.platform == "linux" else []
    sp.run(cc + flags + ["-I", wt / "include", HERE / "host.c", *objects,
                         "-L", wt / "lib", f"-Wl,-rpath,{wt}/lib", "-lwasmtime",
                         "-lm", "-ldl", "-o", work / "x2c"], check=True)


def loop_source(mode, trace, cached):
    source = cached if mode == "cached" else helper_source("original", False)
    if trace:
        # Copy actual requests and replies, including decimal length headers.
        source = source.replace("    input.write_len(bytes, (size_t) n);",
                                "    fwrite(bytes, 1, n, stderr);\n"
                                "    input.write_len(bytes, (size_t) n);")
        source = source.replace("  fflush(helper_out);",
                                '  fprintf(stderr, "%zu\\n", helper_body.len());\n'
                                "  fwrite(helper_body.content.bytes, 1, helper_body.len(), stderr);\n"
                                "  fflush(helper_out);")
    return source


def check_wire(mode, log, calls):
    pair = (b'33\n(query "Type_is_text" (("Name")))10\n(answer 1)'
            b'33\n(query "Type_is_text" (("Size")))10\n(answer 0)')
    count = len(calls) if mode == "cached" else sum(calls)
    if log.count(pair) != count or log.count(b"(query ") != count * 2 or \
            log.count(b"(answer ") != count * 2:
        sys.stderr.buffer.write(log)
        raise ValueError("unexpected wire trace")
    print(mode, count * 2, "queries", len(pair) * count, "framed bytes", flush=True)


def run(work, options):
    build(work, options.prefix.resolve())
    home = work / "home"
    for name in ("lib", "src", "include", "etc"):
        shutil.copytree(ROOT / name, home / name, symlinks=True)
    (home / "builds").symlink_to(ROOT / "builds")
    # The private binary has its own identity. Give it matching interfaces.
    env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(work / "prep"))
    units = sp.check_output([ROOT / "tools/sources.sh", "--root", home,
                             "--area", "lib"], text=True).splitlines()
    prep = work / "interfaces"
    sp.run([work / "x2c", "translate", "-q", "-j", "4", "--out-dir", prep, *units],
           env=env, cwd=work, check=True)
    for xi in prep.glob("*.xi"):
        xi.replace(home / "lib" / xi.name)

    def info(key):
        return sp.check_output([work / "x2c", "env", key], env=env, cwd=work).strip()

    if not info("prelude") or info("prelude_missing"):
        raise RuntimeError("private prelude incomplete")
    source = work / "score.x"
    pairs = options.pairs
    calls = [1, pairs, pairs, pairs]
    expected = (" ".join(map(str, calls)) + "\n").encode()
    source.write_text((HERE / source.name).read_text().replace("$score(128)", f"$score({pairs})"))
    cached = options.helper.read_text() if options.helper else helper_source("nonnull", False)
    modes = ("original", "cached", "guest")
    samples = {m: [] for m in modes}
    helpers = {}
    reference = None
    print("mode run wall_ms first_ms init_ms subsequent_ms (three calls)")
    for i, order in enumerate([modes, modes, *permutations(modes)]):
        for mode in order:
            trace = i == 0
            cache = work / (mode + ("-trace" if trace else ""))
            (home / "etc/meta-helper.x").write_text(loop_source(mode, trace, cached))
            env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(cache))
            env.pop("SCORE_WAT", None)
            env.pop("TRACE_SCORE", None)
            if mode == "guest":
                env["SCORE_WAT"] = str(HERE / "score.wat")
                if trace:
                    env["TRACE_SCORE"] = "1"
            out = work / f"{mode}-{i}"
            out.mkdir()
            cmd = [work / "x2c", "translate", "-q", "--out-dir", out, source]
            start = perf_counter_ns()
            proc = sp.run(cmd, cwd=work, env=env, stderr=sp.PIPE)
            wall = (perf_counter_ns() - start) / 1e6
            log = proc.stderr
            rows = re.findall(rb"score (\d+) ([\d.]+) ([\d.]+)\n", log)
            if proc.returncode or [int(r[0]) for r in rows] != calls:
                sys.stderr.buffer.write(log)
                raise RuntimeError(f"{mode} status {proc.returncode}, calls {rows}")
            files = [(out / f"score.{ext}").read_bytes() for ext in ("c", "h")]
            if reference is None:
                reference = files
            if files != reference:
                raise ValueError("emitted C or header changed")
            exe = out / "check"
            sp.run(["cc", "-pthread", "-iquote", STAGE / "lib", out / "score.c",
                    STAGE / "libx2c.a", "-lm", "-ldl", "-o", exe], check=True)
            if sp.check_output([exe]) != expected:
                raise ValueError("incorrect score")
            if trace:
                check_wire(mode, log, calls)
                continue
            helper, = cache.glob("meta/project-*/helper")
            stat = helper.stat()
            key = helper, stat.st_ino, stat.st_mtime_ns
            if helpers.setdefault(mode, key) != key:
                raise ValueError("warm helper rebuilt")
            times = [wall, float(rows[0][1]), float(rows[0][2]),
                     *(float(r[1]) for r in rows[1:])]
            print(mode, i - 1 if i > 1 else "cold", *(f"{v:.6f}" for v in times), flush=True)
            if i > 1:
                samples[mode].append(times[:3] + [sum(times[3:])])
    for mode in modes:
        print(mode, "medians (last column summed per translation)",
              *map(median, zip(*samples[mode])))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prefix", type=Path, help="Wasmtime C API prefix")
    parser.add_argument("--helper", type=Path, help="alternate cached meta-helper.x")
    parser.add_argument("--pairs", type=int, choices=(1, 128), default=128,
                        help="query pairs per call after the first one")
    options = parser.parse_args()
    with TemporaryDirectory(dir="/tmp") as tmp:
        run(Path(tmp), options)
