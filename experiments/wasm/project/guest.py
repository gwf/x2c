"""Build a Memory64 reactor from one native project helper cache."""
import os
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
LIB = ROOT / "builds/0/lib"


def compiler(stage_root=ROOT):
    flags = [os.environ.get("WASM_CC", "emcc"), "-m64",
             os.environ.get("GUEST_OPT", "-Os"), "-fsigned-char",
             "-sSUPPORT_LONGJMP=wasm", "-sWASM_LEGACY_EXCEPTIONS=0",
             "-iquote", stage_root / "builds/0/lib", "-iquote", stage_root / "include/x2c"]
    if stage_root != ROOT:
        # Match stage.mk's stable spelling of __FILE__ across private builds.
        flags.append(f"-fmacro-prefix-map={stage_root}/builds/0/=")
    return flags


def build_runtime(work: Path, stage_root=ROOT):
    """Build once for all projects in this work directory."""
    work.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=work) as tmp:
        objects = Path(tmp)
        sources = sorted((stage_root / "builds/0/lib").glob("*.c"))
        sp.run([*compiler(stage_root), "-c", *sources], cwd=tmp, check=True)
        archive = objects / "runtime.a"
        sp.run([os.environ.get("WASM_AR", "emar"), "rcs", archive,
                *sorted(objects.glob("*.o"))], check=True)
        archive.replace(work / archive.name)


def guest_loop(source):
    """Replace pipe I/O and process startup in a private x2c source copy."""
    source = source.replace("read(in, bytes, sizeof bytes)", "pull(bytes, sizeof bytes)")
    start = source.index("  fprintf(helper_out,")
    end = source.index("  return 1;", start)
    source = (source[:start] +
              "  reply_frame(helper_body.content.bytes, helper_body.len());\n" +
              source[end:])
    start = source.index("/* Ends the helper and every process")
    init = source.index("  helper_modules = {};", start)
    loop = source.index("  for (;;) _serve(_request", init)
    end = source.index("}", loop)
    return (source[:start] + """
extern size_t pull(void *dest, size_t capacity);
extern void reply_frame(const void *body, size_t length);

static void setup_helper(void) {
  x2c_initialize();
""" + source[init:loop] + """}

void run(void) {
  if (helper_input == NULL) setup_helper();
  _serve(_request(3, helper_input, helper_input_pos));
""" + source[end:])


def build_guest(work: Path, cache: Path, output: Path):
    """Compile exactly the groups that made it into the native helper."""
    project, = (cache / "meta").glob("project-*")
    helper, = (cache / "meta").glob("support-*/meta-helper.x")
    groups = [obj.with_suffix(".c") for obj in sorted(project.glob("group-*.o"))]
    with TemporaryDirectory(dir=work) as tmp:
        source = Path(tmp) / "loop.x"
        source.write_text(guest_loop(helper.read_text()))
        sp.run([ROOT / "builds/0/x2c", "translate", "-q", "--out-dir", tmp, source],
               env=dict(os.environ, X2C_CACHE_DIR=str(work / "support")), check=True)
        sp.run([*compiler(), "-iquote", project, HERE / "guest.c",
                source.with_suffix(".c"), *groups, project / "tables.c",
                HERE.parent / "empty-environment.c", work / "runtime.a",
                "-sINITIAL_MEMORY=64MB", "-sSTACK_SIZE=8MB", "--no-entry",
                "-sEXPORTED_FUNCTIONS=_run", "-o", output], check=True)
