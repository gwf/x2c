"""Package the bootstrap inputs and Emscripten bindings for a browser rebuild."""
from base64 import b64encode
import gzip
import json
from pathlib import Path
import shutil
import subprocess as sp
import sys
from tempfile import TemporaryDirectory

from prove import HERE, ROOT, stage_home
from runtime.wasm_runtime import compiler


def package(work, output):
    output.mkdir(parents=True, exist_ok=True)
    home = stage_home(work / "seed")
    stage = home / "builds/0"
    areas = ("lib", "src")
    for area in areas:
        (stage / area).symlink_to(ROOT / "bootstrap" / area)

    # Generate a reusable, unminified Emscripten host for this compiler ABI.
    cc = compiler(home)
    objects = []
    for area in areas:
        dest = work / area
        dest.mkdir()
        sp.run([*cc, "-iquote", stage / "src", "-c", *sorted((stage / area).glob("*.c"))],
               check=True, cwd=dest)
        objects.extend(sorted(dest.glob("*.o")))
    sp.run([*cc, "-O0", "-g2", "-sASSERTIONS=0", "-sMODULARIZE", "-sEXPORT_ES6",
            "-sENVIRONMENT=worker", "-sINVOKE_RUN=0", "-sALLOW_MEMORY_GROWTH",
            "-sINITIAL_MEMORY=128MB", "-sSTACK_SIZE=16MB", "-sFORCE_FILESYSTEM",
            "-sEXPORTED_RUNTIME_METHODS=FS,ENV,callMain", *objects, "-o", output / "compiler.mjs"],
           check=True)
    system = Path(sp.check_output([*cc[:2], "--print-file-name=libc.a"], text=True).strip()).parent
    libs = ["stubs", "noexit", "c", "dlmalloc", "clang_rt.builtins-wasmsjlj", "sockets"]
    archives = {f"lib{name}.a": b64encode((system / f"lib{name}.a").read_bytes()).decode()
                for name in libs}
    paths = sp.check_output(["git", "ls-files", "lib", "src", "etc"], cwd=ROOT, text=True)
    sources = {name: (ROOT / name).read_text() for name in paths.splitlines()
               if name.endswith((".x", ".h")) or name == "etc/init.xlisp"}
    links = {str(path.relative_to(home)): str(path.readlink())
             for path in (home / "include/x2c").rglob("*") if path.is_symlink()}
    batches = {area: sp.check_output([ROOT / "tools/sources.sh", "--root", "../..", "--area", area],
                                      text=True, cwd=stage).splitlines() for area in areas}
    reference = {str(p.relative_to(stage)): p.read_text() for area in areas
                 for p in sorted((stage / area).rglob("*")) if p.suffix in (".h", ".c")}
    with gzip.open(output / "bootstrap.gz", "wt") as f:
        json.dump(dict(sources=sources, links=links, batches=batches, reference=reference,
                       archives=archives), f)
    for name in ("index.html", "cycle.mjs"):
        shutil.copyfile(HERE / name, output / name)


if __name__ == "__main__":
    with TemporaryDirectory(dir="/tmp") as tmp:
        package(Path(tmp), Path(sys.argv[1]).absolute())
