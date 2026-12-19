"""Rebuild the browser compiler from its own C/H and repeat self-translation."""
from hashlib import sha256
from pathlib import Path
import subprocess as sp
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "compiler"))
from build import build_compiler


def stage_home(home):
    # Keep each stage's include symlinks private. No native build is needed.
    (home / "builds/0").mkdir(parents=True)
    for name in ("lib", "src", "etc", "tools"):
        (home / name).symlink_to(ROOT / name)
    (home / "include").mkdir()
    sp.run(["make", "-s", "-f", ROOT / "include/Makefile", "all"],
           cwd=home / "include", check=True)
    return home


def translate(compiler, home):
    stage = home / "builds/0"
    sp.run(["node", HERE / "translate.mjs", compiler, stage], cwd=home, check=True)
    # Use the stage's forwarding headers and native files without rerunning x2c.
    sp.run(["make", "-s", "-f", ROOT / "builds/stage.mk",
            "-o", "lib/.translated", "-o", "src/.translated",
            "lib/.module-headers", "src/.module-headers", "lib/group-match.h",
            "lib/minicoro.h", "lib/task-native.c", "lib/digest-native.c"],
           cwd=stage, check=True)
    sp.run([ROOT / "tools/check-generated-stages.sh", ROOT / "bootstrap", stage], check=True)


def prove(work):
    stage_root = stage_home(work / "stage0")
    for area in ("lib", "src"):
        (stage_root / "builds/0" / area).symlink_to(ROOT / "bootstrap" / area)
    for generation in (0, 1):
        compiler = work / f"compiler{generation}"
        build_compiler(compiler, meta=False, stage_root=stage_root)
        wasm = (compiler / "compiler.wasm").read_bytes()
        print(compiler.name, len(wasm), "bytes", sha256(wasm).hexdigest(), flush=True)
        if generation == 0:
            seed = wasm
        stage_root = stage_home(work / f"stage{generation + 1}")
        translate(compiler, stage_root)
    if wasm != seed:
        raise SystemExit("C/H match, but the rebuilt compiler.wasm differs from the seed")
    print("Two complete translations match checked-in bootstrap C/H. The compiler.wasm bytes match.")


if __name__ == "__main__":
    with TemporaryDirectory(dir="/tmp") as tmp:
        prove(Path(tmp))
