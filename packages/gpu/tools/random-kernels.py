#!/usr/bin/env python3
"""Generate ordinary x2c scalar kernels and build CPU/GPU comparisons.

Run after the optional native and Wasm GPU stages have been built. Browser
pages are written under builds/web/random for a separate headless Chrome run.
"""

import argparse
import json
import random
import subprocess
from pathlib import Path


GPU = Path(__file__).resolve().parents[1]
ROOT = GPU.parents[1]
X2C = ROOT / "builds/0/x2c"
WASM_CC = GPU / "tools/wasm-cc"
TEMPLATE = (GPU / "tests/kernel-generated.x").read_text()
HTML = (GPU / "tests/kernel-oracle.html").read_text()
ORIGINAL_BODY = (
    "static void generated(unsigned i, Params p, float *values) {\n"
    "  values[i] = values[i] * p.scale + p.bias;\n"
    "}"
)


def run(command, label, *, cwd=ROOT, env=None):
    result = subprocess.run(
        [str(part) for part in command], cwd=cwd, env=env,
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if result.returncode:
        log = ROOT / "debug" / f"gpu-random-{label}.log"
        log.parent.mkdir(exist_ok=True)
        log.write_text(result.stdout)
        raise SystemExit(f"{label} failed; see {log}")
    return result.stdout


def kernel_body(kind, rng):
    if kind == "arithmetic":
        expression = rng.choice([
            "values[i] * p.scale + p.bias",
            "values[i] - p.bias * p.scale",
            "values[i] + p.bias / p.scale",
        ])
        return f"  values[i] = {expression};"
    if kind == "branch":
        comparison = rng.choice(["<", ">"])
        return (
            "  float value = values[i];\n"
            f"  if (value {comparison} p.limit) value = value * p.scale + p.bias;\n"
            "  else value = value - p.bias;\n"
            "  values[i] = value;"
        )
    iterations = rng.randint(1, 4)
    return (
        "  float value = values[i];\n"
        f"  for (unsigned j = 0; j < {iterations}; j++) value += p.bias;\n"
        "  values[i] = value * p.scale;"
    )


def source_for(index, kind, rng):
    scale = rng.choice(["0.25f", "0.5f", "0.75f", "1.25f", "1.5f"])
    bias = rng.choice(["-0.25f", "-0.125f", "0.125f", "0.25f"])
    limit = rng.choice(["-0.5f", "0.0f", "0.5f"])
    multiplier = rng.choice([29, 31, 37, 41, 43])
    body = kernel_body(kind, rng)
    source = TEMPLATE.replace(ORIGINAL_BODY, (
        "static void generated(unsigned i, Params p, float *values) {\n"
        f"{body}\n}}"
    ))
    if ORIGINAL_BODY not in TEMPLATE:
        raise SystemExit("kernel template changed")
    source = source.replace(
        "static Params params = { 1.3f, -0.125f, 0.25f, COUNT };",
        f"static Params params = {{ {scale}, {bias}, {limit}, COUNT }};",
    )
    source = source.replace("((i * 37) % 97 - 48)",
                            f"((i * {multiplier}) % 97 - 48)")
    source = source.replace("0.0000005f", "0.000003f")
    source = source.replace("tolerance 5e-7", "tolerance 3e-6")
    source = source.replace("GENERATED ", f"RANDOM{index:02d} ")
    return source, {"kind": kind, "scale": scale, "bias": bias,
                    "limit": limit, "input_multiplier": multiplier}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, default=12)
    parser.add_argument("--seed", type=int, default=20261211)
    args = parser.parse_args()
    if args.count < 1:
        parser.error("count must be positive")
    native_package = GPU / "builds/bundle"
    wasm_package = GPU / "builds/stage/wasm"
    for required in [X2C, GPU / "builds/offscreen-mac.o",
                     native_package / "gpu/builds/gpu.module",
                     wasm_package / "gpu/builds/gpu.module",
                     ROOT / "builds/wasm/libx2c.a"]:
        if not required.exists():
            raise SystemExit(f"missing prerequisite: {required}")
    import os
    environment = os.environ.copy()
    environment["CC"] = "emcc"
    environment["AR"] = "emar"
    port = run(["python3", ROOT / "packages/tools/deps.py", "path",
                "dependency-wasm.json", "source", "emdawn"],
               "emdawn-path", cwd=GPU, env=environment).strip()
    environment["GPU_EMDAWN_PORT"] = port + "/emdawnwebgpu.port.py"
    output = GPU / "builds/random"
    output.mkdir(parents=True, exist_ok=True)
    web = GPU / "builds/web/random"
    web.mkdir(parents=True, exist_ok=True)
    rng = random.Random(args.seed)
    manifest = []
    kinds = ["arithmetic", "branch", "loop"]
    for index in range(args.count):
        name = f"k{index:02d}"
        kind = kinds[index % len(kinds)]
        source, parameters = source_for(index, kind, rng)
        path = output / f"{name}.x"
        path.write_text(source)
        native = output / name
        run([X2C, "build", "-O2", "--package-dir", native_package,
             "--build-dir", output / f"native-{name}", "--output", native,
             path, GPU / "builds/offscreen-mac.o"], f"native-build-{name}")
        result = run([native], f"native-run-{name}")
        if f"RANDOM{index:02d} PASS: 128 values, 0 mismatches" not in result:
            raise SystemExit(f"native comparison failed for {name}: {result}")
        archive = output / f"lib{name}.a"
        run([X2C, "build", "--kind", "static-library", "--cc", WASM_CC,
             "--ar", "emar", "--meta-cc", "cc", "-O2", "--package-dir",
             wasm_package, "--build-dir", output / f"wasm-{name}",
             "--output", archive, path], f"wasm-build-{name}", env=environment)
        script = web / f"{name}.js"
        run([WASM_CC, "-sDEFAULT_TO_CXX", "-O2", archive,
             wasm_package / "gpu/builds/libgpu.a", "-Wl,--whole-archive",
             ROOT / "builds/wasm/libx2c.a", "-Wl,--no-whole-archive",
             "-sMODULARIZE=1", "-sEXPORT_ES6=1", "-sENVIRONMENT=web",
             "-sALLOW_MEMORY_GROWTH=1", "-o", script],
            f"wasm-link-{name}", env=environment)
        (web / f"{name}.html").write_text(
            HTML.replace("kernel-oracle.js", f"{name}.js")
                .replace("ORACLE ", f"RANDOM{index:02d} ")
        )
        manifest.append({"name": name, **parameters,
                         "native": str(native), "browser": f"random/{name}.html"})
        print(result.strip().splitlines()[0], flush=True)
    (output / "manifest.json").write_text(json.dumps(
        {"seed": args.seed, "count": args.count, "kernels": manifest}, indent=2) + "\n")
    print(f"Built {args.count} browser pages; manifest: {output / 'manifest.json'}")


if __name__ == "__main__":
    main()
