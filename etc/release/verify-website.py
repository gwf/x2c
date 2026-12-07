#!/usr/bin/env python3
"""Verify a live website-only deployment and every retained release file."""
import argparse
import hashlib
import json
from pathlib import Path
import time
from urllib.request import Request, urlopen

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--site", type=Path, required=True)
args = parser.parse_args()
expected = json.loads((args.site / "website-deployment.json").read_text())
staging = expected["destination"] == "staging"
base = "https://staging.x2c-lang.dev/" if staging else "https://x2c-lang.dev/"

for attempt in range(12):
    try:
        def read(path):
            url = base + path + "?website=" + expected["source_sha"]
            request = Request(url, headers={"User-Agent": "x2c-website-verifier/1.0"})
            with urlopen(request, timeout=30) as response:
                return response.read()
        actual = json.loads(read("website-deployment.json"))
        if actual != expected:
            raise ValueError("live website deployment differs")
        for path in ("index.html", "demos/", "demos/gallery/", "demos/stress/",
                     "demos/gallery.png", "demos/stress.png"):
            local = args.site / path
            if path.endswith("/"):
                local /= "index.html"
            if read(path) != local.read_bytes():
                raise ValueError(f"live website differs: {path}")
        files = expected["preserved_sha256"] | expected.get("updated_sha256", {})
        for path, digest in files.items():
            if hashlib.sha256(read(path)).hexdigest() != digest:
                raise ValueError(f"website file differs: {path}")
        programs = json.loads((args.site / "playground/programs/programs.json").read_text())
        if not programs:
            raise ValueError("website has no precompiled programs")
        for program in programs:
            for suffix in (".js", ".wasm"):
                path = "playground/programs/" + program + suffix
                if hashlib.sha256(read(path)).digest() != hashlib.sha256(
                        (args.site / path).read_bytes()).digest():
                    raise ValueError(f"live browser program differs: {path}")
        print(f"Live {expected['destination']} website verified with "
              f"{len(programs)} browser programs; retained release files are "
              "unchanged.")
        break
    except Exception:
        if attempt == 11:
            raise
        time.sleep(10)
