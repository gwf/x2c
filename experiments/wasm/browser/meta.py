"""Build a private translator with the Wave 3 client and a browser host."""
import os
from pathlib import Path
import shutil
import subprocess as sp

from client import HERE as PROJECT, ROOT, STAGE, adapt
from guest import compiler, guest_loop
from run import HELPER

HERE = Path(__file__).resolve().parent


def prepare(work):
    """Substitute only the transport and native build steps in scratch."""
    private = work / "private"
    private.mkdir()
    # Keep the compiler-relative source names used by stage zero headers.
    home = work / "home"
    shutil.copytree(work / "x", home)
    (home / "builds").symlink_to(ROOT / "builds")
    client = home / "src/meta-helper-client.x"
    project = home / "src/meta-project.x"
    adapt(client)
    source = project.read_text()
    # One serial translation in a fresh MEMFS. Keep group emission and
    # project diagnostics. Compile the generated files on first call.
    for signature, body in [
        ("static String _compile(Helper &h, int index, String unit)", "  return NULL;"),
        ("static String _link(Helper &h, int count)", r"""
  Array sources = ["tables.c"];
  foreach (int i in h.built) sources.push(%"group-$i.c");
  Path.write_text(%"$(h.directory)/sources", "\n".join(sources));
  Path.write_text(%"$(h.directory)/tables.c", _tables(h.built, count));
  return NULL;"""),
    ]:
        start = source.index(signature + " {") + len(signature) + 2
        end = source.index("\n}", start)
        source = source[:start] + "\n" + body.strip("\n") + source[end:]
    project.write_text(source)

    # Only the invariant protocol loop and queries are precompiled. No
    # project group or table is available until the user translates.
    loop = private / "loop.x"
    helper = sp.check_output(["git", "cat-file", "blob", HELPER], cwd=ROOT, text=True)
    loop.write_text(guest_loop(helper + (ROOT / "etc/meta-queries.x").read_text()))
    env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(work / "prep"))
    for inputs in ([client, project], [loop]):
        sp.run([STAGE / "x2c", "translate", "-q", "-j", "1", "-I", home / "src",
                "--out-dir", private, *inputs], cwd=work, env=env, check=True)
    sp.run([*compiler(), "-c", private / "loop.c", PROJECT / "guest.c"],
           cwd=work, check=True)
    return [private / "meta-helper-client.c", private / "meta-project.c", HERE / "host.c"]
