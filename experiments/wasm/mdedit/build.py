"""Build the Home Screen experiment in a disposable copy of MDEdit v0.2.6."""

import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
revision = "1188ae07c7057956cc22d1640367cce26a3d189a"

if len(sys.argv) != 3 or not os.environ.get("X2C_HOME"):
    sys.exit("Set X2C_HOME to the MDEdit toolchain and run build.py MDEDIT_REPO NEW_DIRECTORY")
repo, output = map(Path, sys.argv[1:])
if output.exists():
    sys.exit(f"Choose a new output directory. {output} already exists.")
sdk = Path(os.environ["X2C_HOME"]).resolve()
with tempfile.TemporaryDirectory(prefix="mdedit-offline.", dir="/tmp") as temp:
    src = Path(temp)
    archive = subprocess.check_output(["git", "-C", repo, "archive", revision])
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=src, check=True)
    subprocess.run(["git", "apply", here / "editor.patch"], cwd=src, check=True)
    shutil.copyfile(here / "Welcome.md", src / "examples/Welcome.md")
    # Emscripten builds system libraries with paths relative to the cache.
    # On macOS /tmp is a symlink, so pass the physical path.
    cache = Path(os.environ.get("EM_CACHE", src / "builds/em-cache")).resolve()
    env = dict(os.environ, X2C_HOME=str(sdk), EM_CACHE=str(cache), EMCC_CFLAGS="-sMEMORY64=2")
    subprocess.run(["make", "web-build"], env=env, cwd=src, check=True)

    # Keep the same icons and combined notices as the regular web release.
    public = src / "builds/public"
    packager = runpy.run_path(str(sdk / "bin/x2c-app-package"))
    packager["public_files"](json.loads((src / "app-release.json").read_text()),
                             src / "builds/dist/mdedit-web.zip", public)
    subprocess.run(["node", here / "package.mjs", public, output], check=True)
