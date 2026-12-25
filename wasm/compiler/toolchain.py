"""Assemble a local browser toolchain. No package install in the checkout."""
from base64 import b64encode
import gzip
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess as sp

from runtime.wasm_runtime import ROOT, compiler

LIB = ROOT / "builds/0/lib"
EDITOR = ROOT / "wasm/editor"
PROJECT = ROOT / "wasm/helpers/project.mjs"
CLANG = "https://registry.npmjs.org/@yowasp/clang/-/clang-22.0.0-git20695-13.tgz"


def headers(root, paths):
    tree = {}
    for src in paths:
        parts = src.relative_to(root).parts
        folder = tree
        for name in parts[:-1]:
            folder = folder.setdefault(name, {})
        body = src.read_text()
        # The virtual filesystem treats the parent in x2c's one-line
        # forwarding headers differently. Supply the target at both paths.
        if root == LIB:
            forward = re.fullmatch(r'#include "(\.\./[^/]+\.h)"\s*', body)
            if forward:
                body = (src.parent / forward[1]).read_text()
        folder[src.name] = body
    return tree


def stage(work, site, meta):
    archive = sp.check_output(["npm", "pack", "--ignore-scripts", "--silent", CLANG],
                              cwd=work, text=True).strip()
    sp.run(["tar", "-xf", archive, "package/gen"], cwd=work, check=True)
    tools = work / "package/gen"
    (site / "clang").mkdir(exist_ok=True)
    assets = sorted(site / "clang" / p.name for p in tools.iterdir()
                    if p.suffix in (".wasm", ".tar", ".js"))
    for asset in assets:
        if asset.name == "llvm-resources.tar":
            # YoWASP always opens this archive. Supply an empty tar because
            # we provide the wasm64 headers and libraries in sysroot.gz.
            asset.write_bytes(bytes(1024))
        elif asset.name == "bundle.js":
            # Adapt the pinned YoWASP resource loader once. Keep its Node
            # file reader and progress reporting, including for local SDKs.
            source = (tools / asset.name).read_text()
            hook = "var fetch_default = fetch2;"
            if source.count(hook) != 1:
                raise ValueError("Check the resource loader in the new YoWASP bundle")
            asset.write_text(source.replace(hook, """import {loadAsset} from '../assets.mjs';
var fetch_default = url => loadAsset('clang/' + url.pathname.split('/').pop(), fetch2);"""))
        else:
            shutil.copyfile(tools / asset.name, asset)
    for name in ("assets.mjs", "engine.mjs", "execute.mjs"):
        shutil.copyfile(EDITOR / name, site / name)

    # The generated C uses the same ABI as the runtime. YoWASP's bundled
    # wasm32 WASI headers and startup objects do not have that ABI.
    def locate(flag):
        return Path(sp.check_output([*compiler()[:2], flag], text=True).strip())

    lib = locate("--print-file-name=libc.a").parent
    system = lib.parents[1] / "include"
    builtin = locate("-print-resource-dir") / "include"
    allowed = {"bits", "sys", "wasi", "emscripten", "compat", "netinet", "arpa", "net"}
    includes = {
        "runtime": headers(LIB, LIB.rglob("*.h")),
        "sys": headers(system, (p for p in system.rglob("*.h")
                                if p.parent == system or p.relative_to(system).parts[0] in allowed)),
        "builtin": headers(builtin, (p for p in builtin.glob("*.h")
                                     if p.name.startswith(("std", "__std", "float", "__float"))
                                     or p.name in ("limits.h", "inttypes.h"))),
    }
    # Emscripten caches different startup objects for programs and reactors.
    (work / "probe.c").write_text("int main(void) { return 0; }\n")
    sp.run([*compiler(), "probe.c", "-o", "probe.wasm"], cwd=work, check=True)
    archives = [work / "runtime.a", lib / "crt1.o", lib / "libstandalonewasm-nocatch.a",
                lib / "libstubs.a", lib / "libc.a", lib / "libdlmalloc.a",
                lib / "libclang_rt.builtins-wasmsjlj.a", lib / "libsockets.a"]
    if meta:
        sp.run([*compiler(), "--no-entry", "probe.c", "-o", "reactor.wasm"], cwd=work, check=True)
        archives.extend([work / "loop.o", work / "guest.o", lib / "crt1_reactor.o"])
    objects = {p.name: b64encode(p.read_bytes()).decode() for p in archives}
    sdk = dict(includes=includes, objects=objects)
    if meta:
        # The native manifest covers the compiler and project sources.
        # Identify the browser-only build inputs once, at packaging time.
        stamp = sha256(json.dumps(sdk).encode())
        for path in [EDITOR / "engine.mjs", PROJECT, EDITOR / "translate.mjs", *assets]:
            stamp.update(path.name.encode())
            stamp.update(sha256(path.read_bytes()).digest())
        # A worker can identify a saved helper without loading the C SDK.
        (site / "project.mjs").write_text(
            f"const toolchainStamp = '{stamp.hexdigest()}';\n" + PROJECT.read_text())
    (site / "sysroot.gz").write_bytes(gzip.compress(json.dumps(sdk).encode(), mtime=0))
