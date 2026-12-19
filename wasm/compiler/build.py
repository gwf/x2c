"""Build a single-file translator or a local playground with Clang and LLD."""
import argparse
from base64 import b64encode
import json
from pathlib import Path
import shutil
import subprocess as sp
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
EDITOR = HERE.parent / "editor"
sys.path.insert(0, str(HERE.parent))
from runtime.wasm_runtime import build_runtime, compiler


def build_compiler(work, meta, stage_root=ROOT):
    # Only include language sources and headers, never a checkout or a cache.
    home = work / "x"
    paths = sp.check_output(["git", "ls-files", "lib", "src", "etc"], cwd=ROOT, text=True)
    for path in paths.splitlines():
        if path.endswith((".x", ".h")):
            (home / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, home / path)
    shutil.copytree(stage_root / "include/x2c", home / "include/x2c")
    build_runtime(work, stage_root)
    src = stage_root / "builds/0/src"
    units = {p.name: p for p in sorted(src.glob("*.c"))}
    if meta:
        from meta import prepare
        for p in prepare(work):
            units[p.name] = p
    sp.run([*compiler(stage_root), "-iquote", src,
            *units.values(), work / "runtime.a",
            "-sMODULARIZE", "-sEXPORT_ES6", "-sENVIRONMENT=worker", "-sINVOKE_RUN=0",
            "-sALLOW_MEMORY_GROWTH", "-sINITIAL_MEMORY=48MB", "-sMEMORY_GROWTH_LINEAR_STEP=8MB",
            "-sSTACK_SIZE=16MB",
            "-sFORCE_FILESYSTEM", "-sEXPORTED_RUNTIME_METHODS=FS,ENV,callMain",
            "--embed-file", "x@/x", "-o", "compiler.mjs"], cwd=work, check=True)


def build(work, output, playground, meta, *, site=False):
    build_compiler(work, meta)
    module = (work / "compiler.wasm").read_bytes()
    loader = (work / "compiler.mjs").read_text()
    worker = (EDITOR / "translate.mjs").read_text()
    editor = (EDITOR / "editor.js").read_text()
    examples = ["foreach.x"]
    if playground:
        from toolchain import stage
        output.mkdir(parents=True, exist_ok=True)
        stage(work, output, meta)
        if site:
            (output / "compiler.wasm").write_bytes(module)
            (output / "translate.mjs").write_text(loader + "\n" + worker)
            (output / "editor.js").write_text(editor)
            sp.run(["node", HERE / "interfaces.mjs", output], check=True)
            return
        output = output / "index.html"
        examples.extend(["magic/runtime.x", "magic/macros.x", "magic/templates.x",
                         "power/iterators.x", "power/match.x"])
    if meta:
        examples = ["magic/compile-time.x", "magic/ways-to-agree.x",
                    "magic/meta-functions.x", "magic/fields.x", *examples]
    page = (EDITOR / "editor.html").read_text()
    sources = {"examples/" + name: (ROOT / "examples" / name).read_text() for name in examples}
    if meta:
        for name in ("score.x", "view.x"):
            sources["wasm/examples/" + name] = (HERE.parent / "examples" / name).read_text()
    output.write_text(page.replace("EXAMPLE_SOURCES", json.dumps(sources).replace("<", "\\u003c"))
                      .replace("WITH_META", "true" if meta else "false")
                      .replace("CAN_EXECUTE", "true" if playground else "false")
                      .replace("WORKER_CODE", worker)
                      .replace("EDITOR_CODE", editor)
                      .replace("COMPILER_BYTES", b64encode(module).decode())
                      .replace("COMPILER_LOADER", loader.replace("</script", "<\\/script")))
    print(len(module), "Wasm bytes,", output.stat().st_size, "HTML bytes", output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="HTML file or playground directory")
    parser.add_argument("--playground", action="store_true",
                        help="include the WebAssembly Clang toolchain from npm")
    parser.add_argument("--meta", action="store_true",
                        help="build the playground with browser project helpers")
    parser.add_argument("--site", action="store_true",
                        help="write the meta playground as separate, on-demand site assets")
    args = parser.parse_args()
    with TemporaryDirectory(dir="/tmp") as tmp:
        meta = args.meta or args.site
        build(Path(tmp), args.output.absolute(), args.playground or meta, meta, site=args.site)
