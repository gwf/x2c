"""Translate identical project inputs using native pipes and Memory64 callbacks."""
import argparse
from hashlib import sha256
from itertools import permutations
from pathlib import Path
import re
from statistics import median
import subprocess as sp
from tempfile import TemporaryDirectory
from time import perf_counter

from client import HERE, ROOT, STAGE, build
from guest import build_guest, build_runtime

# The helper from the merged cache correction. Keep the rest of the tree fixed.
HELPER = "479169a2e768d2db69c3b6ee016996ad0ee1079b"
CASES = HERE / "cases"
FIXTURES = ROOT / "unittest/compiler-fixtures"
FAILURES = {
    "diagnostics": [b"obsolete option", b"empty option", b'(private (name "_id"))'],
    "meta-helper-query-failure": [b"Type.fields requires a struct or union Type"],
    "timeout": [b"this meta call ran longer than 0.5 s"],
}
MODES = ("pipes", "jit", "cached")


def frames(data):
    pos = 0
    while pos < len(data):
        start = data.index(b"\n", pos) + 1
        end = start + int(data[pos:start-1])
        if end > len(data):
            raise ValueError("short frame")
        yield data[start:end]
        pos = end


def check_program(out, source):
    if source.stem == "x2cui-view":
        return  # Library translation unit. Compare C and header only.
    exe = out / "check"
    sp.run(["cc", "-pthread", "-iquote", STAGE / "lib", out / source.with_suffix(".c").name,
            STAGE / "libx2c.a", "-lm", "-ldl", "-o", exe], check=True)
    actual = sp.check_output([exe])
    if source.stem == "view":
        row = b'("row_begin" (("columns" "number")) (("gap" "number")))'
        slider = (b'("slider_ex" (("label" "text") ("value" "number")) '
                  b'(("hint" "text") ("width" "number") ("step" "number")))')
        expected = b'("ui" (%s)) ("settings" (%s %s %s %s))' % (row, row, slider, slider, row)
        if actual.split() != expected.split():
            raise ValueError(actual)
    elif actual != b"1 128 128 128\n":
        raise ValueError(actual)


def compare(work, env, source, flags=()):
    name = source.stem
    folder = work / name
    folder.mkdir()
    cache = folder / "cache"
    module = folder / "helper.wasm"
    failures = FAILURES.get(name)
    reference = wire = None

    def translate(mode, label):
        nonlocal reference, wire
        out = folder / f"{mode}-{label}"
        out.mkdir()
        control = mode == "control"
        compiler = STAGE / "x2c" if control else work / "x2c"
        run_env = dict(env, X2C_CACHE_DIR=str(folder / "original" if control else cache),
                       X2C_META_TIMEOUT="0.5" if name == "timeout" else "60")
        guest = mode in ("jit", "cached")
        if guest:
            run_env["PROJECT_GUEST"] = str(module)
        if mode == "cached":
            run_env["PROJECT_CACHE"] = str(work / "cache.toml")
        if label == "trace":
            run_env.update(TRACE_REQUESTS=str(out / "requests"), TRACE_REPLIES=str(out / "replies"))
        cmd = [compiler, "translate", "-q", "--out-dir", out, *flags, source]
        start = perf_counter()
        proc = sp.run(cmd, env=run_env, cwd=ROOT, capture_output=True, timeout=30)
        wall = (perf_counter() - start) * 1000
        log = proc.stderr
        calls = [float(x) for x in re.findall(rb"^meta-ms ([\d.]+)$", log, re.M)]
        setup = re.findall(rb"^module-ms ([\d.]+) init-ms ([\d.]+)$", log, re.M)
        diagnostics = re.sub(rb"^(meta-ms|module-ms) .*\n", b"", log, flags=re.M)
        if (proc.returncode != int(bool(failures)) or (not control and not calls) or
                bool(setup) != guest or
                any(part not in diagnostics for part in failures or [])):
            raise RuntimeError(f"{name} {mode} status {proc.returncode}: {log[-1600:]!r}")
        outputs = []
        for ext in (".c", ".h"):
            path = out / source.with_suffix(ext).name
            if path.is_file():
                outputs.append(path.read_bytes())
        result = (proc.stdout, diagnostics, outputs)
        if reference is None:
            reference = result
        if result != reference or len(outputs) != (0 if failures else 2):
            raise ValueError(f"{name} {mode}: generated files or diagnostics differ")
        if control:
            return
        if label == "trace":
            # Guest teardown is store deletion. The process gets one final quit.
            requests = (out / "requests").read_bytes().removesuffix(b"6\n(quit)")
            replies = (out / "replies").read_bytes()
            if wire is None:
                wire = requests, replies
            if wire != (requests, replies):
                raise ValueError(f"{name} {mode}: protocol mismatch")
            messages = list(frames(replies))
            queries = sum(m.startswith(b"(query ") for m in messages)
            if name == "timeout" and b"(value 41)" not in messages:
                raise ValueError("call after deadline failed")
            if name == "diagnostics" and b'(value "width")' not in messages:
                raise ValueError("call after raise failed")
            print(name, mode, len(calls), "calls", queries, "queries",
                  len(requests) + len(replies), "bytes, largest reply", max(map(len, messages)))
            if not failures:
                check_program(out, source)
        load = sum(float(a) + float(b) for a, b in setup)
        return wall, load, calls[0], sum(calls[1:]), sum(calls)

    translate("control", "stage0")
    translate("pipes", "trace")
    start = perf_counter()
    build_guest(work, cache, module)
    print(name, module.stat().st_size, "bytes, guest build ms", round((perf_counter() - start) * 1000, 2))
    translate("cached", "trace")
    if failures:
        return
    helper, = cache.glob("meta/project-*/helper")
    stamp = helper.stat().st_mtime_ns
    samples = {mode: [] for mode in MODES}
    print(name, "run mode wall-ms load-ms first-ms rest-ms all-calls-ms")
    for i, order in enumerate(permutations(MODES)):
        for mode in order:
            times = translate(mode, i)
            samples[mode].append(times)
            print(name, i, mode, *(round(t, 4) for t in times), flush=True)
    if stamp != helper.stat().st_mtime_ns:
        raise ValueError("native helper rebuilt during warm runs")
    for mode, values in samples.items():
        print(name, "median", mode, *(round(median(t), 4) for t in zip(*values)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prefix", type=Path, help="Wasmtime C API prefix")
    parser.add_argument("--cui-include", type=Path, help="also translate the complete x2cui view unit")
    args = parser.parse_args()
    helper = sp.check_output(["git", "cat-file", "blob", HELPER], cwd=ROOT)
    with TemporaryDirectory(dir="/tmp") as tmp:
        work = Path(tmp)
        env = build(work, args.prefix.resolve(), helper)
        (work / "cache.toml").write_text(f'[cache]\ndirectory = "{work}/compiled"\n')
        start = perf_counter()
        build_runtime(work)
        print("Wasm runtime build seconds", round(perf_counter() - start, 3), flush=True)
        for path in (CASES / "diagnostics.x", FIXTURES / "meta-helper-query-failure.x",
                     CASES / "timeout.x", HERE.parent / "callbacks/score.x", CASES / "view.x"):
            compare(work, env, path)
        if args.cui_include:
            include = args.cui_include.resolve()
            ui = ROOT / "packages/x2cui"
            for row in (ui / "headers.sha256").read_text().splitlines():
                digest, path = row.split()
                if sha256((include / path).read_bytes()).hexdigest() != digest:
                    raise ValueError(f"unexpected CUI header: {path}")
            compare(work, env, ui / "src/x2cui-view.x", ["-I", include])


if __name__ == "__main__":
    main()
