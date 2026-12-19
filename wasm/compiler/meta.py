"""Build a private translator with synchronous browser project helpers."""
import os
import shutil
import subprocess as sp

from helpers.client import adapt
from helpers.guest import guest_loop
from runtime.wasm_runtime import ROOT, compiler

STAGE = ROOT / "builds/0"
HELPERS = ROOT / "wasm/helpers"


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
    # Keep group emission and diagnostics. Compile on first call.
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

    # The editor has one mutable leaf. After emission keep the SDK entries
    # but drop the edited unit instead of serializing an unused interface.
    # Packaging uses the same binary and still writes ordinary interfaces.
    collect = home / "src/collect/collect.x"
    interfaces = collect.with_name("interfaces.x")
    source = interfaces.read_text()
    marker = "String Compiler.interface_text(Compiler c) {"
    start = source.index(marker)
    interfaces.write_text(source[:start] + """extern int browser_editor(void);

String Compiler.interface_text(Compiler c) {
  if (browser_editor()) {
    String path = _canonical_path(c.filename);
    (void) _process_cache().del(path);
    (void) source_hashes.del(path);
    return NULL;
  }""" + source[start + len(marker):])

    # Only the invariant protocol loop and queries are precompiled. No
    # project group or table is available until the user translates.
    loop = private / "loop.x"
    helper = (home / "etc/meta-helper.x").read_text()
    loop.write_text(guest_loop(helper + (ROOT / "etc/meta-queries.x").read_text()))
    env = dict(os.environ, X2C_HOME=str(home), X2C_CACHE_DIR=str(work / "prep"))
    for inputs in ([client, project, collect], [loop]):
        sp.run([STAGE / "x2c", "translate", "-q", "-j", "1", "-I", home / "src",
                "--out-dir", private, *inputs], cwd=work, env=env, check=True)
    sp.run([*compiler(), "-c", private / "loop.c", HELPERS / "guest.c"],
           cwd=work, check=True)
    return [private / "meta-helper-client.c", private / "meta-project.c",
            private / "collect.c", HELPERS / "host.c"]
