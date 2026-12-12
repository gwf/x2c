"""Pack the stage-zero translator and its source files into an offline HTML file."""
import argparse
from base64 import b64encode
from html import escape
from pathlib import Path
import shutil
import subprocess as sp
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent / "project"))
from guest import build_runtime, compiler


def build(work, output):
    # Only include language sources and headers, never a checkout or a cache.
    home = work / "x"
    paths = sp.check_output(["git", "ls-files", "lib", "src", "etc"], cwd=ROOT, text=True)
    for path in paths.splitlines():
        if path.endswith((".x", ".h")):
            (home / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, home / path)
    shutil.copytree(ROOT / "include/x2c", home / "include/x2c")
    build_runtime(work)
    src = ROOT / "builds/0/src"
    sp.run([*compiler(), "-iquote", src, *sorted(src.glob("*.c")), work / "runtime.a",
            "-sMODULARIZE", "-sEXPORT_ES6", "-sENVIRONMENT=worker", "-sINVOKE_RUN=0",
            "-sALLOW_MEMORY_GROWTH", "-sINITIAL_MEMORY=128MB", "-sSTACK_SIZE=16MB",
            "-sFORCE_FILESYSTEM", "-sEXPORTED_RUNTIME_METHODS=FS,ENV,callMain",
            "--embed-file", "x@/x", "-o", "compiler.mjs"], cwd=work, check=True)
    module = (work / "compiler.wasm").read_bytes()
    loader = (work / "compiler.mjs").read_text()
    page = (HERE / "editor.html").read_text()
    sample = (ROOT / "examples/foreach.x").read_text()
    output.write_text(page.replace("EXAMPLE_SOURCE", escape(sample))
                      .replace("COMPILER_BYTES", b64encode(module).decode())
                      .replace("COMPILER_LOADER", loader.replace("</script", "<\\/script")))
    print(len(module), "Wasm bytes,", output.stat().st_size, "HTML bytes", output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(dir="/tmp") as tmp:
        build(Path(tmp), args.output)
