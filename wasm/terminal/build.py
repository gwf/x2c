"""Stage a static terminal component, optionally with a locally compiled program or demos."""
import argparse
import os
from pathlib import Path
from shutil import copy
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
INSTALLED = HERE.parent.name == "web"
ROOT = HERE.parents[2] if INSTALLED else HERE.parents[1]
BOX = ROOT / "packages/termbox2"
if not INSTALLED:
    sys.path.insert(0, str(HERE.parent / "runtime"))
from wasm_runtime import build_runtime, compiler


def installed_runtime(work, driver):
    # The installer writes one interface beside each runtime entry unit.
    runtime = work / "runtime"
    runtime.mkdir()
    units = sorted(path.with_suffix(".x").relative_to(ROOT)
                   for path in (ROOT / "lib").rglob("*.xi"))
    subprocess.run([driver, "translate", "-q", "--out-dir", runtime, *units],
                   cwd=ROOT, check=True)
    for name in ("digest-native.c", "task-native.c", "minicoro.h"):
        copy(HERE / name, runtime)
    return runtime


def build(out, args, npm):
    stage = args.stage.resolve()
    driver = os.environ["X2C"] if args.web else stage / "builds/0/x2c"
    headers = args.headers.resolve()
    builder = ROOT / "libexec/x2c/x2c-build" if INSTALLED else Path(driver).parent / "libexec/x2c-build"
    programs = {"program": (args.source, args.embed_file)}
    if args.demo:
        examples = BOX / "examples"
        programs = {
            "hello": ([HERE / "hello.x"], []),
            "raw": ([HERE / "raw.x"], []),
            "game-of-life": ([examples / "game-of-life.x"], []),
            "incident-filter": ([examples / "incident-filter.x"],
                                [str(examples / "incidents.log") + "@/incidents.log"]),
        }
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        sources = [source for units, _ in programs.values() for source in units]
        if len({source.stem for source in sources}) != len(sources):
            raise SystemExit("Each source unit must have a distinct basename.")
        roots = ["--package-dir", ROOT / "packages"]
        translate = [driver, "translate", "--out-dir", work, *roots]
        subprocess.run([*translate, *sources], check=True)

        # Ask the native builder about each target's resolved dependencies.
        # The demos share a translation directory but link independently.
        uses_box = set()
        for name, (units, _) in programs.items():
            packages = subprocess.check_output(
                [builder, "--driver-arguments", "translated-packages", "--build-dir", work,
                 *roots, *units], text=True)
            if "termbox2" in packages.splitlines():
                uses_box.add(name)
        if uses_box:
            if not (headers / "termbox2.h").is_file():
                action = "x2c install termbox2" if INSTALLED else "make -C packages/termbox2 prepare"
                raise SystemExit(f"Missing termbox2.h. Run {action}.")
            box_units = [BOX / "src/termbox2.x", BOX / "src/termbox2-errors.x"]
            if {s.stem for s in sources} & {s.stem for s in box_units}:
                raise SystemExit("Each source unit must have a distinct basename.")
            subprocess.run([*translate, "-I", headers, *box_units], check=True)
        build_runtime(work, stage, installed_runtime(work, driver) if INSTALLED else None)
        for name, (units, files) in programs.items():
            inputs = [work / (unit.stem + ".c") for unit in units]
            for unit in units:
                inputs += ["-iquote", unit.parent]
            if name in uses_box:
                inputs += ["-I", headers, "-iquote", BOX / "src", work / "termbox2.c",
                           work / "termbox2-errors.c", BOX / "src/termbox2.c"]
            for file in files:
                inputs += ["--embed-file", file]
            subprocess.run([*compiler(stage), *inputs, work / "runtime.a",
                            "-sINITIAL_MEMORY=64MB", "-sSTACK_SIZE=8MB", "-sFORCE_FILESYSTEM",
                            "-sEXPORTED_RUNTIME_METHODS=ENV", "-sEXIT_RUNTIME", "-sJSPI",
                            "--js-library", npm / "xterm-pty/emscripten-pty.js",
                            "-o", out / (name + ".mjs")], check=True)
    copy(HERE / ("index.html" if args.demo else "program.html"), out / "index.html")
    copy(HERE / "app.webmanifest", out)
    copy(HERE / "apple-touch-icon.png" if INSTALLED else ROOT / "site/public/apple-touch-icon.png", out / "app-icon.png")
    copy(ROOT / ("licenses/LICENSE" if INSTALLED else "LICENSE"), out / "x2c-LICENSE.txt")
    if uses_box:
        for path in (BOX / "LICENSES").glob("*.txt"):
            copy(path, out)


def stage_files(out, args, npm):
    for name in ("terminal.mjs", "terminal-worker.mjs"):
        copy(HERE / name, out)
    for name in ("@xterm/xterm/lib/xterm.mjs", "@xterm/xterm/css/xterm.css",
                 "@xterm/addon-fit/lib/addon-fit.mjs"):
        copy(npm / name, out)
    copy(npm / "xterm-pty/index.mjs", out / "xterm-pty.mjs")
    for name in ("@xterm/xterm", "@xterm/addon-fit", "xterm-pty"):
        license = "LICENSE.txt" if name == "xterm-pty" else "LICENSE"
        copy(npm / name / license, out / (Path(name).name + "-LICENSE.txt"))
    if args.demo or args.source:
        build(out, args, npm)


def main():
    web = sys.argv[1:2] == ["--web"]
    if web:
        parser = argparse.ArgumentParser(prog="x2c web build",
            description="Build an x2c terminal program in a new public directory.")
        parser.add_argument("source", nargs="+", type=Path, metavar="SOURCE")
        parser.add_argument("out", type=Path, metavar="PUBLIC")
        headers = BOX / ("native/include" if INSTALLED else "deps/include")
        parser.set_defaults(stage=ROOT, headers=headers, demo=False)
    else:
        parser = argparse.ArgumentParser(description=__doc__)
        parser.add_argument("out", type=Path)
        mode = parser.add_mutually_exclusive_group()
        mode.add_argument("--demo", action="store_true")
        mode.add_argument("--source", nargs="+", type=Path, help="x2c units for one program")
        parser.add_argument("--stage", type=Path, default=ROOT)
        parser.add_argument("--headers", type=Path, default=BOX / "deps/include")
    parser.add_argument("--embed-file", action="append", default=[], metavar="FILE@/PATH",
                        help="include a public file in the virtual filesystem (repeatable)")
    args = parser.parse_args(sys.argv[2:] if web else sys.argv[1:])
    args.web = web
    if args.source:
        args.source = [path.resolve() for path in args.source]
    out = args.out.absolute()
    if not web:
        out.mkdir(parents=True, exist_ok=True)
        stage_files(out, args, HERE / "node_modules")
        return
    if out.exists() or out.is_symlink():
        parser.error(f"output already exists: {out}")
    for path in args.source:
        if not path.is_file():
            parser.error(f"missing source: {path}")
    with TemporaryDirectory(dir=out.parent) as tmp:
        work = Path(tmp)
        for name in ("package.json", "package-lock.json"):
            copy(HERE / name, work)
        subprocess.run(["npm", "ci", "--ignore-scripts", "--prefer-offline",
                        "--no-fund", "--no-audit"], cwd=work, check=True)
        public = work / "public"
        public.mkdir()
        stage_files(public, args, work / "node_modules")
        public.rename(out)
    print(f"Built terminal app in {out}")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(f"x2c web build: {error}")
