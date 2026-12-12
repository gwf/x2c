"""Compile an x2c source file into a module image and remember the result.

A built image is kept under the cache directory with a manifest that
names every file the build read. A later import reuses the image while
those files are unchanged.
"""
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import time

from . import _forms

FORMAT = 4
HERE = os.path.dirname(os.path.abspath(__file__))
CORE = "_core.abi3.so"
# Record types the bridge maps itself, so they need no map conversion.
VIEWS = ("Substr", "Substring")


class BuildError(ImportError):
    """An x2c source file did not compile, or no build could be run."""


def home():
    """The x2c installation shipped inside this package."""
    return os.path.join(HERE, "home")


def compiler():
    return os.path.join(home(), "bin", "x2c")


def core_path():
    return os.path.join(HERE, CORE)


def identity():
    """Names the compiler and bridge a cached image was built for."""
    try:
        with open(os.path.join(HERE, "_identity.txt")) as source:
            return source.read().strip()
    except OSError:
        raise BuildError(
            "this x2c package has no compiler; install it from a wheel") \
            from None


def cache_dir():
    root = os.environ.get("X2C_PYTHON_CACHE")
    if not root:
        base = os.environ.get("XDG_CACHE_HOME") or os.path.join(
            os.path.expanduser("~"), ".cache")
        root = os.path.join(base, "x2c", "python")
    return os.path.join(root, identity())


def build(source, name, flags=()):
    """Returns `(manifest, image path)` for `source`, building if needed."""
    source = os.path.realpath(source)
    where = hashlib.sha256(source.encode()).hexdigest()[:16]
    entry = os.path.join(cache_dir(), f"{name}-{where}")
    manifest = _read(os.path.join(entry, "manifest.json"))
    if manifest and _fresh(manifest, entry, flags):
        return manifest, os.path.join(entry, manifest["image"])
    return _rebuild(source, name, list(flags), entry)


def _read(path):
    try:
        with open(path) as source:
            return json.load(source)
    except (OSError, ValueError):
        return None


def _fresh(manifest, entry, flags):
    if manifest.get("format") != FORMAT or manifest["flags"] != list(flags):
        return False
    if not os.path.exists(os.path.join(entry, manifest["image"])):
        return False
    for path, (size, changed, digest) in manifest["deps"].items():
        try:
            status = os.stat(path)
        except OSError:
            return False
        if (status.st_size, status.st_mtime_ns) != (size, changed) \
                and _digest(path) != digest:
            return False
    return True


def _digest(path):
    try:
        with open(path, "rb") as source:
            return hashlib.sha256(source.read()).hexdigest()
    except OSError:
        return ""


def _rebuild(source, name, flags, entry):
    _need_c_compiler(source, flags)
    try:
        os.makedirs(entry, exist_ok=True)
        work = tempfile.mkdtemp(prefix="build-", dir=entry)
    except OSError as problem:
        raise BuildError(
            f"x2c cannot write its cache at {entry}: {problem}; "
            "set X2C_PYTHON_CACHE to a writable directory") from None
    try:
        rows = _compile(source, source, name, flags, work)
        derived = _derive(source, name, flags, work, _records_missing(rows))
        if derived:
            rows = _compile(_companion(source, derived, work), source, name,
                            flags, work)
        deps = _deps(source, work)
        # A loaded image stays in the process; each build needs its own path.
        stamp = hashlib.sha256(json.dumps(
            [sorted((path, item[2]) for path, item in deps.items()), flags],
            separators=(",", ":")).encode())
        image = f"{name}-{stamp.hexdigest()[:16]}.so"
        manifest = {
            "format": FORMAT, "source": source, "flags": flags,
            "deps": deps, "image": image,
            "hidden": [f"{record}_{part}" for record in derived
                       for part in ("to_map", "from_map")],
            "functions": [], "refused": {},
        }
        notes = _notes(source, flags)
        for row in rows:
            function, signature, crossing = row[0], row[1], row[2]
            if isinstance(crossing, str):
                manifest["refused"][function] = crossing
                continue
            note = notes.get(function, {})
            manifest["functions"].append({
                "name": function, "signature": _forms.show(signature),
                "crossings": [_crossing(item) for item in crossing],
                "plan": plan(row),
                "display": note.get("display") or function,
                "doc": note.get("doc") or "",
                "params": [str(item) for item in note.get("params") or ()],
            })
        os.replace(os.path.join(work, "image.so"),
                   os.path.join(entry, image))
        _write(os.path.join(entry, "manifest.json"), manifest, work)
        _prune(entry, image)
        return manifest, os.path.join(entry, image)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def _need_c_compiler(source, flags):
    if "--cc" in flags:
        return
    cc = os.environ.get("X2C_CC") or os.environ.get("CC") or "cc"
    if not shutil.which(cc):
        raise BuildError(
            f"x2c needs a C compiler to build {source}, and this machine "
            f"has no '{cc}' on PATH. Install a C compiler (Xcode Command "
            "Line Tools on macOS, gcc or clang on Linux) or name one in "
            "the CC environment variable.")


def _compile(unit, source, name, flags, work):
    """Builds `unit` into the work directory; returns its report rows."""
    report = os.path.join(work, "functions.txt")
    command = [
        compiler(), "build", "-q", "-O2", "--kind", "module",
        "--function-report", report,
        "--build-dir", os.path.join(work, "build"),
        "-o", os.path.join(work, "image.so"), *flags, unit,
        "-Xlinker", core_path()]
    try:
        done = subprocess.run(command, capture_output=True, text=True)
    except OSError as problem:
        raise BuildError(f"x2c cannot run its compiler: {problem}") from None
    if done.returncode:
        raise BuildError(
            f"x2c could not build {source}:\n{done.stderr.strip()}")
    with open(report) as rows:
        return _forms.read_forms(rows.read())


def _crossing(item):
    return "(struct)" if isinstance(item, list) else str(item)


def plan(row):
    """What the bridge is told of a bound function: for each value, result
    first, its crossing, then for a pointer with no Var tag its type."""
    signature = row[1]
    kinds = [signature[1:], *signature[0][1]]
    out = []
    for crossing, kind in zip(row[2], kinds):
        text = _crossing(crossing)
        if kind in (["bool"], ["_Bool"]):
            text = "bool"
        elif text == "p48":
            text += " " + pointer_name(kind)
        out.append(text)
    return out


def pointer_name(kind):
    """Spells a pointer type as C does, without `const`: `Stack`,
    `Point *`, `void *`."""
    kind = [item for item in kind if item != "const"]
    if kind[:1] == ["*"]:
        return pointer_name(kind[1:]) + " *"
    return " ".join(
        pointer_name(item) if isinstance(item, list) else str(item)
        for item in kind)


def _record_types(rows):
    """Yields each by-value record type the bound functions pass."""
    for row in rows:
        if isinstance(row[2], str):
            continue
        signature = row[1]
        types = [signature[1:], *signature[0][1]]
        for crossing, kind in zip(row[2], types):
            if isinstance(crossing, list) and len(kind) == 1 \
                    and not isinstance(kind[0], _forms.Word):
                yield kind[0]


def _records_missing(rows):
    """Record types that lack a `to_map` or `from_map` function."""
    names = {row[0] for row in rows}
    missing = []
    for record in _record_types(rows):
        if record in VIEWS or record in missing:
            continue
        if not {f"{record}_to_map", f"{record}_from_map"} <= names:
            missing.append(record)
    return missing


def _companion(source, records, work):
    """Writes a unit that adds map conversions to the source's records."""
    path = os.path.join(work, "records.x")
    quoted = source.replace("\\", "\\\\").replace('"', '\\"')
    lines = ['#include "derive.x"', f'module {{ "{quoted}", }}']
    lines += [f"$derive({record}, <map>);" for record in records]
    with open(path, "w") as out:
        out.write("\n".join(lines) + "\n")
    return path


def _derive(source, name, flags, work, records):
    """Returns the records of `records` that accept map conversions."""
    if not records:
        return []

    def accepted(group):
        try:
            _compile(_companion(source, group, work), source, name, flags,
                     work)
            return True
        except BuildError:
            return False

    if accepted(records):
        return records
    if len(records) == 1:
        return []
    return [record for record in records if accepted([record])]


def _deps(source, work):
    """Every file the build read outside the toolchain, with its digest."""
    paths = {source}
    skip = tuple(os.path.realpath(folder) + os.sep
                 for folder in (home(), work))
    for folder, _, files in os.walk(os.path.join(work, "build")):
        for file in files:
            if file.endswith(".d"):
                paths.update(_rule_deps(os.path.join(folder, file)))
    deps = {}
    for path in sorted(paths):
        path = os.path.realpath(path)
        if path.startswith(skip) or not os.path.isfile(path):
            continue
        status = os.stat(path)
        deps[path] = [status.st_size, status.st_mtime_ns, _digest(path)]
    return deps


def _rule_deps(path):
    """The prerequisites of the first rule in a make dependency file."""
    with open(path, errors="replace") as source:
        text = source.read().replace("\\\n", " ")
    rule = text.split("\n", 1)[0].partition(": ")[2]
    out, word, at = [], [], 0
    while at < len(rule):
        ch = rule[at]
        if ch == "\\" and at + 1 < len(rule):
            word.append(rule[at + 1])
            at += 1
        elif ch.isspace():
            if word:
                out.append("".join(word))
                word = []
        else:
            word.append(ch)
        at += 1
    if word:
        out.append("".join(word))
    return out


def _notes(source, flags):
    """Display names, doc comments, and parameter names by function."""
    try:
        forms = _forms.dump(compiler(), [source], flags)
    except (OSError, RuntimeError):
        return {}
    return {record["name"]: record for _, record in _forms.functions(forms)}


def _write(path, manifest, work):
    scratch = os.path.join(work, "manifest.json")
    with open(scratch, "w") as out:
        json.dump(manifest, out)
    os.replace(scratch, path)


def _prune(entry, image):
    """Removes images that an earlier version of the source left."""
    limit = time.time() - 60
    for file in os.listdir(entry):
        path = os.path.join(entry, file)
        try:
            if file.endswith(".so") and file != image \
                    and os.stat(path).st_mtime < limit:
                os.unlink(path)
            elif file.startswith("build-") \
                    and os.stat(path).st_mtime < limit - 3600:
                shutil.rmtree(path, ignore_errors=True)
        except OSError:
            pass
