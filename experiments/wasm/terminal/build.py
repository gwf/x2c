"""Stage a static terminal component, optionally with a locally compiled program or demos."""
import argparse
from pathlib import Path
from shutil import copy
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BOX = ROOT / "packages/termbox2"
NPM = HERE / "node_modules"
sys.path.insert(0, str(HERE.parent / "project"))
from guest import build_runtime, compiler


def build(out, args):
    stage = args.stage.resolve()
    headers = args.headers.resolve()
    # Each program consists of source units, optional termbox2 and data files.
    programs = {"program": (args.source, args.termbox2, args.embed_file)}
    if args.demo:
        examples = BOX / "examples"
        programs = {
            "hello": ([HERE / "hello.x"], False, []),
            "raw": ([HERE / "raw.x"], False, []),
            "game-of-life": ([examples / "game-of-life.x"], True, []),
            "incident-filter": ([examples / "incident-filter.x"], True,
                                [str(examples / "incidents.log") + "@/incidents.log"]),
        }
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        sources = [source.resolve() for units, _, _ in programs.values() for source in units]
        use_box = any(box for _, box, _ in programs.values())
        translate = [stage / "builds/0/x2c", "translate", "--out-dir", work]
        if use_box:
            sources += [BOX / "src/termbox2.x", BOX / "src/termbox2-errors.x"]
            translate += ["--package-dir", ROOT / "packages", "-I", headers]
        if len({source.stem for source in sources}) != len(sources):
            raise SystemExit("Each source unit must have a distinct basename.")
        subprocess.run([*translate, *sources], check=True)
        build_runtime(work, stage)
        for name, (units, box, files) in programs.items():
            inputs = [work / (unit.stem + ".c") for unit in units]
            for unit in units:
                inputs += ["-iquote", unit.resolve().parent]
            if box:
                inputs += ["-I", headers, "-iquote", BOX / "src", work / "termbox2.c",
                           work / "termbox2-errors.c", BOX / "src/termbox2.c"]
            for file in files:
                inputs += ["--embed-file", file]
            subprocess.run([*compiler(stage), *inputs, work / "runtime.a",
                            "-sINITIAL_MEMORY=64MB", "-sSTACK_SIZE=8MB", "-sFORCE_FILESYSTEM",
                            "-sEXPORTED_RUNTIME_METHODS=ENV", "-sEXIT_RUNTIME", "-sJSPI",
                            "--js-library", NPM / "xterm-pty/emscripten-pty.js",
                            "-o", out / (name + ".mjs")], check=True)
    copy(HERE / ("index.html" if args.demo else "program.html"), out / "index.html")
    copy(HERE / "app.webmanifest", out)
    copy(ROOT / "site/public/apple-touch-icon.png", out / "app-icon.png")
    copy(ROOT / "LICENSE", out / "x2c-LICENSE.txt")
    if use_box:
        for path in (BOX / "LICENSES").glob("*.txt"):
            copy(path, out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--demo", action="store_true")
    mode.add_argument("--source", nargs="+", type=Path, help="x2c units for one program")
    parser.add_argument("--termbox2", action="store_true")
    parser.add_argument("--embed-file", action="append", default=[], metavar="LOCAL@/PATH")
    parser.add_argument("--stage", type=Path, default=ROOT)
    parser.add_argument("--headers", type=Path, default=BOX / "deps/include")
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    for name in ("terminal.mjs", "terminal-worker.mjs"):
        copy(HERE / name, out)
    for name in ("@xterm/xterm/lib/xterm.mjs", "@xterm/xterm/css/xterm.css",
                 "@xterm/addon-fit/lib/addon-fit.mjs"):
        copy(NPM / name, out)
    copy(NPM / "xterm-pty/index.mjs", out / "xterm-pty.mjs")
    for name in ("@xterm/xterm", "@xterm/addon-fit", "xterm-pty"):
        license = "LICENSE.txt" if name == "xterm-pty" else "LICENSE"
        copy(NPM / name / license, out / (Path(name).name + "-LICENSE.txt"))
    if args.demo or args.source:
        build(out, args)
