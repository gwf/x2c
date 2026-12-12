#!/usr/bin/env python3
"""Stage the Python package and pack it into a wheel for this platform.

    wheel.py stage    write builds/stage, a directory to put on sys.path
    wheel.py wheel    stage, then write builds/dist/x2c-...whl

Run `make install PREFIX=packages/python/builds/home` at the repository
root first; the wheel ships that installation's compiler and runtime. On
Linux, run `make runtime-pic` as well. Nothing here uploads anything.
"""
import base64
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import sysconfig
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BUILDS = os.path.join(HERE, "builds")
HOME = os.path.join(BUILDS, "home")
STAGE = os.path.join(BUILDS, "stage")
# The parts of an x2c installation that building a module needs.
SHIPPED = ("bin/x2c", "etc", "include", "lib", "licenses", "src",
           "libexec/x2c/x2c-build", "libexec/x2c/commands.txt")


def run(*command):
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"{' '.join(command)}\n{done.stdout}{done.stderr}")
    return done.stdout


def copy(source, target):
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if os.path.isdir(source):
        shutil.copytree(source, target, symlinks=True)
    else:
        shutil.copy2(source, target)


def digest(paths):
    total = hashlib.sha256()
    for path in sorted(paths):
        with open(path, "rb") as source:
            total.update(source.read())
    return total.hexdigest()[:16]


def stage():
    if sys.version_info < (3, 12):
        sys.exit("the bridge needs CPython 3.12 or later headers")
    checkout = os.path.join(ROOT, "x2c")
    shipped = os.path.join(HOME, "bin", "x2c")
    if not os.path.exists(shipped):
        sys.exit(__doc__)
    # The bridge is stamped by the checkout's compiler, and the driver
    # that builds modules is a separate program; both must be the shipped
    # ones.
    built = os.path.join(ROOT, "builds", "0")
    driver = os.path.join(HOME, "libexec", "x2c", "x2c-build")
    for ours, theirs in ((os.path.join(built, "x2c"), shipped),
                         (os.path.join(built, "libexec", "x2c-build"),
                          driver)):
        if digest([ours]) != digest([theirs]):
            sys.exit(f"{theirs} is not this checkout's build; "
                     "run make install again")
    shutil.rmtree(STAGE, ignore_errors=True)
    package = os.path.join(STAGE, "x2c")
    for part in SHIPPED:
        copy(os.path.join(HOME, part), os.path.join(package, "home", part))
    sources = []
    for file in sorted(os.listdir(os.path.join(HERE, "x2c"))):
        if file.endswith((".py", ".pyi", ".typed")):
            copy(os.path.join(HERE, "x2c", file), os.path.join(package, file))
            sources.append(os.path.join(package, file))
    for file in ("_x2c_hook.py", "x2c.pth"):
        copy(os.path.join(HERE, file), os.path.join(STAGE, file))
    core = os.path.join(package, "_core.abi3.so")
    # The checkout's compiler builds the bridge: it has the same identity
    # as the shipped one, and on Linux it has the runtime built as
    # position-independent code.
    run(checkout, "build", "-q", "-O2", "--kind", "module",
        "--export-runtime", "--c-include-dir", os.path.join(HERE, "src"),
        "--c-system-dir", sysconfig.get_paths()["include"],
        "-o", core, os.path.join(HERE, "src", "python.x"))
    with open(os.path.join(package, "_identity.txt"), "w") as out:
        out.write(digest([shipped, driver, core, *sources]) + "\n")
    return package


def platform_tag():
    if sys.platform == "darwin":
        major = platform.mac_ver()[0].split(".")[0]
        return f"macosx_{major}_0_{platform.machine()}"
    return f"linux_{platform.machine()}"


def wheel():
    stage()
    version = run(os.path.join(ROOT, "x2c"), "--version").split()[-1]
    tag = f"cp312-abi3-{platform_tag()}"
    info = f"x2c-{version}.dist-info"
    meta = {
        "METADATA": "Metadata-Version: 2.1\nName: x2c\n"
                    f"Version: {version}\n"
                    "Summary: Import x2c source files as Python modules\n"
                    "Requires-Python: >=3.12\n",
        "WHEEL": "Wheel-Version: 1.0\nGenerator: x2c wheel.py\n"
                 f"Root-Is-Purelib: false\nTag: {tag}\n",
    }
    os.makedirs(os.path.join(BUILDS, "dist"), exist_ok=True)
    target = os.path.join(BUILDS, "dist", f"x2c-{version}-{tag}.whl")
    records = []

    def add(archive, name, data, mode):
        entry = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
        entry.external_attr = (0o100000 | mode) << 16
        entry.compress_type = zipfile.ZIP_DEFLATED
        archive.writestr(entry, data)
        check = base64.urlsafe_b64encode(
            hashlib.sha256(data).digest()).rstrip(b"=").decode()
        records.append(f"{name},sha256={check},{len(data)}")

    with zipfile.ZipFile(target, "w") as archive:
        for folder, _, files in sorted(os.walk(STAGE)):
            for file in sorted(files):
                path = os.path.join(folder, file)
                with open(path, "rb") as source:
                    add(archive, os.path.relpath(path, STAGE), source.read(),
                        0o755 if os.access(path, os.X_OK) else 0o644)
        for name, text in meta.items():
            add(archive, f"{info}/{name}", text.encode(), 0o644)
        records.append(f"{info}/RECORD,,")
        archive.writestr(f"{info}/RECORD", "\n".join(records) + "\n")
    return target


if __name__ == "__main__":
    if sys.argv[1:] == ["stage"]:
        print(stage())
    elif sys.argv[1:] == ["wheel"]:
        print(wheel())
    else:
        sys.exit(__doc__)
