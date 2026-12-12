"""Use one Mac-built Memory64 project helper on two hosts, without host meta CC."""
import argparse
from hashlib import sha256
from pathlib import Path
import re
import shutil
import subprocess as sp
from tempfile import TemporaryDirectory

from client import ROOT, build
from guest import build_guest, build_runtime
from run import HELPER, frames


def prepare(src):
    # This fixed project has the same eight owners on both hosts. Retain
    # the ordinary scan and bind each file to its ordinal in the guest.
    project = src / "meta-project.x"
    before = "  String include = NULL, cc = Compiler.meta_cc(include);"
    source = project.read_text()
    assert source.count(before) == 1
    project.write_text(source.replace(before, """
  if (Env.get("TRACE_REQUESTS"))
    foreach (String path in h.owners)
      fprintf(stderr, "owner %s\\n", path.str());
  String guest = Env.get("PROJECT_GUEST");
  if (guest) {
    Map units = {};
    int i = 1;
    foreach (String path in h.owners) units[path] = i++;
    return MetaHelper.new(guest, NULL, units);
  }
""" + before))
    return [project]


def compare(work, args):
    helper = sp.check_output(["git", "cat-file", "blob", HELPER], cwd=ROOT)
    env = build(work, args.api.resolve(), helper, prepare)
    package = work / "packages/x2cui"
    shutil.copytree(ROOT / "packages/x2cui", package, ignore=shutil.ignore_patterns("builds", "deps"))
    include = args.include.resolve()
    for row in (package / "headers.sha256").read_text().splitlines():
        digest, path = row.split()
        if sha256((include / path).read_bytes()).hexdigest() != digest:
            raise ValueError(path)
    module = (args.emit or args.use).absolute()
    cache = work / "native"
    trap = work / "unexpected-cc"
    trap.write_text('#!/bin/sh\ntouch "$0.called"\nexit 1\n')
    trap.chmod(0o700)

    def translate(name, wasm):
        folder = work / (name + ("-wasm" if wasm else "-pipes"))
        folder.mkdir()
        local = dict(env, X2C_CACHE_DIR=str(work / "consumer" if wasm else cache),
                     TRACE_REQUESTS=str(folder / "requests"), TRACE_REPLIES=str(folder / "replies"))
        if wasm:
            local.update(PROJECT_GUEST=str(module), X2C_META_CC=str(trap))
        proc = sp.run([work / "x2c", "translate", "-q", "--package-dir", "..",
                       "--x-include-dir", "src", "-I", include, "--x-include-dir", "examples",
                       "--out-dir", folder, f"examples/{name}.x"], env=local, cwd=package, capture_output=True)
        if proc.returncode:
            raise RuntimeError(proc.stderr[-1300:])
        owners = [Path(s.decode()).name for s in re.findall(rb"^owner (.*)$", proc.stderr, re.M)]
        messages = re.sub(rb"^(owner|meta-ms|module-ms) .*\n", b"", proc.stderr, flags=re.M)
        output = [proc.stdout, messages, owners] + [(folder / f"{name}.{e}").read_bytes() for e in "ch"]
        requests = (folder / "requests").read_bytes().removesuffix(b"6\n(quit)")
        return output, requests, list(frames((folder / "replies").read_bytes()))

    for name in ("counter", "todo", "mail", "orders"):
        native, requests, replies = translate(name, False)
        if name == "counter":
            if args.emit:
                build_runtime(work)
                build_guest(work, cache, module)
            print("module", module.stat().st_size, sha256(module.read_bytes()).hexdigest())
            print("owners", native[2])
        guest, sent, received = translate(name, True)
        if (work / "consumer/meta").exists() or (work / "unexpected-cc.called").exists():
            raise RuntimeError("prebuilt path invoked native project preparation")
        if native != guest or requests != sent or len(replies) != len(received):
            raise RuntimeError(f"{name}: output, call or query mismatch")
        # The sender's absolute directory occurs inside quoted syntax. Compare
        # complete message bodies, ignoring ONLY this prefix on file fields.
        def relative(body):
            return re.sub(rb'\(file "[^"]*/packages/x2cui/src/', b'(file "x2cui/src/', body)
        changed = 0
        for a, b in zip(replies, received):
            if a != b:
                if not a.startswith(b"(value ") or relative(a) != relative(b):
                    raise ValueError(f"{name}: different response")
                changed += 1
        print(name, sum(m.startswith(b"(call ") for m in frames(sent)), "calls,",
              sum(m.startswith(b"(query ") for m in received), "queries,",
              changed, "values with changed source paths")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("api", type=Path, help="Wasmtime prefix")
    parser.add_argument("include", type=Path, help="directory of pinned CUI headers")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--emit", type=Path, help="build and check a new module")
    mode.add_argument("--use", type=Path, help="check a previously built module")
    args = parser.parse_args()
    with TemporaryDirectory(dir="/tmp") as tmp:
        compare(Path(tmp), args)
