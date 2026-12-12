"""Relink the stage zero client in a temporary x2c home for one project."""
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
STAGE = ROOT / "builds/0"


def adapt(client):
    # Keep the native client and the reply loop, including its diagnostics.
    # A guest runs synchronously. It pulls the call, then each answer.
    source = client.read_text()
    for marker, replacement in [
        ("    if (!_start())", """    double start = _now();
    defer elapsed_call(start);
    if (!in_process() && !_start())"""),
        ("  if (!status) _stopped(call, _exit_reason());\n}",
         """  if (!status) _stopped(call, _exit_reason());
  if (in_process() && message.car() != <answer>) _run_guest(call);
}"""),
        ("  active.input.write_len(bytes, (size_t) n);",
         """  record_bytes(1, bytes, (size_t) n);
  active.input.write_len(bytes, (size_t) n);"""),
        ("  size_t done = 0, size = active.output.len();",
         """  size_t done = 0, size = active.output.len();
  record_bytes(0, bytes, size);
  if (in_process()) return 1;"""),
    ]:
        if source.count(marker) != 1:
            raise RuntimeError(f"unexpected client source at {marker}")
        source = source.replace(marker, replacement)
    client.write_text(source + "\n" + (HERE / "bridge.x").read_text())


def build(work, prefix, helper):
    home = work / "home"
    for name in ("lib", "src", "include", "etc"):
        shutil.copytree(ROOT / name, home / name, symlinks=True)
    (home / "builds").symlink_to(ROOT / "builds")
    (home / "etc/meta-helper.x").write_bytes(helper)
    client = home / "src/meta-helper-client.x"
    adapt(client)
    env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(work / "prep"))
    for key in ("PROJECT_GUEST", "PROJECT_CACHE", "TRACE_REQUESTS", "TRACE_REPLIES"):
        env.pop(key, None)
    sp.run([STAGE / "x2c", "translate", "-q", "-I", home / "src", "--out-dir",
            work, client], cwd=work, env=env, check=True)

    src, lib = STAGE / "src", STAGE / "lib"
    objects = sorted(src.glob("*.o")) + sorted(lib.glob("*.o"))
    objects = [p for p in objects if p.name not in ("lisp.o", "lisp-targets.o",
                                                    "meta-helper-client.o")]
    flags = ["-rdynamic"] if sys.platform == "linux" else []
    sp.run(["cc", "-O2", "-pthread", "-fsigned-char", "-iquote", src, "-iquote", lib,
            "-I", prefix / "include", *flags, HERE / "host.c", work / "meta-helper-client.c",
            *objects, "-L", prefix / "lib", f"-Wl,-rpath,{prefix}/lib", "-lwasmtime",
            "-lm", "-ldl", "-o", work / "x2c"], check=True)
    # Match the private compiler's identity before measuring translations.
    units = sp.check_output([ROOT / "tools/sources.sh", "--root", home,
                             "--area", "lib"], text=True).splitlines()
    prep = work / "interfaces"
    sp.run([work / "x2c", "translate", "-q", "-j", "4", "--out-dir", prep, *units],
           env=env, cwd=work, check=True)
    for xi in prep.glob("*.xi"):
        xi.replace(home / "lib" / xi.name)
    for key, expected in (("prelude", True), ("prelude_missing", False)):
        value = sp.check_output([work / "x2c", "env", key], env=env, cwd=work)
        if bool(value.strip()) != expected:
            raise RuntimeError("private prelude incomplete")
    return env
