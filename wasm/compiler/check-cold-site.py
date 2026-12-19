"""Check site packaging with an empty Emscripten cache after make build-safe."""
import base64
import gzip
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

with TemporaryDirectory() as tmp:
    site = Path(tmp) / "site"
    subprocess.run([sys.executable, "-B", Path(__file__).with_name("build.py"), "--site", site],
                   env=dict(os.environ, EM_CACHE=str(Path(tmp) / "cache")), check=True)
    with gzip.open(site / "sysroot.gz") as stream:
        objects = json.load(stream)["objects"]
    for name in ("crt1.o", "crt1_reactor.o"):
        if not base64.b64decode(objects[name]).startswith(b"\0asm"):
            raise SystemExit(f"Invalid startup object: {name}")
