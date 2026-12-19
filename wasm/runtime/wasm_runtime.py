"""Compile the x2c runtime for Memory64 applications and guest helpers."""
import os
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def compiler(stage_root=ROOT):
    flags = [os.environ.get("WASM_CC", "emcc"), "-m64",
             os.environ.get("GUEST_OPT", "-Os"), "-fsigned-char",
             "-sSUPPORT_LONGJMP=wasm", "-sWASM_LEGACY_EXCEPTIONS=0",
             "-iquote", stage_root / "builds/0/lib", "-iquote", stage_root / "include/x2c"]
    # Keep __FILE__ independent of the checkout in every browser build.
    flags.append(f"-fmacro-prefix-map={stage_root}/builds/0/=")
    return flags


def build_runtime(work: Path, stage_root=ROOT, sources_dir=None):
    """Build once for all projects in this work directory."""
    work.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=work) as tmp:
        objects = Path(tmp)
        sources = sorted((sources_dir or stage_root / "builds/0/lib").glob("*.c"))
        sp.run([*compiler(stage_root), "-c", *sources], cwd=tmp, check=True)
        archive = objects / "runtime.a"
        sp.run([os.environ.get("WASM_AR", "emar"), "rcs", archive,
                *sorted(objects.glob("*.o"))], check=True)
        archive.replace(work / archive.name)
