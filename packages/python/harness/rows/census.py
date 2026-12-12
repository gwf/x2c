"""Signature census: can Python call each public function x2c ships?

For every unit under lib/ and packages/*/src, the compiler's
`--dump-definitions` names the public functions and its function report
says how each value of each function crosses a `Func`. The bridge then
says whether it has a Python form for those crossings. A function is
bound, or refused with a named reason, or unexplained.
"""
import collections
import glob
import os
import re
import shutil
import subprocess
import sysconfig
import tempfile

import x2c
from x2c import _build, _forms, _loader

import _common

MEMBERS = re.compile(r'^module\s*\{([^}]*)\}', re.M)


def units(root):
    """Every source file that is a unit, not a member of a module block."""
    files = sorted(
        glob.glob(os.path.join(root, "lib", "**", "*.x"), recursive=True)
        + glob.glob(os.path.join(root, "packages", "*", "src", "**", "*.x"),
                    recursive=True))
    members = set()
    for path in files:
        with open(path, errors="replace") as source:
            for block in MEMBERS.findall(source.read()):
                for name in re.findall(r'"([^"]+)"', block):
                    members.add(os.path.normpath(
                        os.path.join(os.path.dirname(path), name)))
    return [path for path in files if path not in members]


def flags(root, unit):
    """The include directories a package's own Makefile passes."""
    out = []
    if os.sep + "packages" + os.sep in unit:
        package = unit.split(os.sep + "packages" + os.sep)[1].split(os.sep)[0]
        source = os.path.join(root, "packages", package, "src")
        out += ["-I", source, "--package-dir", os.path.join(root, "packages")]
        out += dependency_includes(os.path.join(root, "packages", package))
    return out


def dependency_includes(package, known={}):
    """The `-I` directories in the package Makefile's translation flags:
    the native headers its x2c sources read."""
    if package not in known:
        done = subprocess.run(["make", "-C", package, "-pn"],
                              capture_output=True, text=True)
        values = dict(re.findall(r"^([A-Za-z0-9_]+) :?\??= (.*)$",
                                 done.stdout, re.M))

        def expand(text, depth=0):
            if depth > 8:
                return text
            return re.sub(r"\$\((\w+)\)", lambda match: expand(
                values.get(match.group(1), ""), depth + 1), text)

        words = expand(values.get("PACKAGE_X_FLAGS", "")).split()
        known[package] = [
            item for flag, path in zip(words, words[1:])
            if flag == "-I" for item in ("-I", path)]
    return known[package]


def headers_missing(extra):
    """Whether a native header directory the unit reads is not installed."""
    return any(flag == "-I" and not os.path.isdir(path)
               for flag, path in zip(extra, extra[1:]))


def report(compiler, unit, extra, work):
    """The unit's function report rows, or None with the first error."""
    target = os.path.join(work, "functions.txt")
    if os.path.exists(target):
        os.unlink(target)
    # The report is written before any C is compiled, so the C compiler
    # is replaced by a program that does nothing.
    done = subprocess.run(
        [compiler, "build", "-q", "-j", "1", "--kind", "module",
         "--function-report", target, "--cc", shutil.which("true"),
         "--build-dir",
         os.path.join(work, "build"), "-o", os.path.join(work, "out.so"),
         "--c-system-dir", sysconfig.get_paths()["include"], *extra, unit],
        capture_output=True, text=True)
    if not os.path.exists(target):
        errors = [line for line in done.stderr.splitlines() if line.strip()]
        return None, (errors[0] if errors else "no report")
    with open(target) as rows:
        return _forms.read_forms(rows.read()), None


def derivable(compiler, unit, extra, work, rows):
    """Record types the import hook can give map conversions."""
    wanted = _build._records_missing(rows)
    found = []
    for record in wanted:
        companion = _build._companion(unit, [record], work)
        derived, _ = report(compiler, companion, extra, work)
        if derived and {f"{record}_to_map", f"{record}_from_map"} <= {
                row[0] for row in derived}:
            found.append(record)
    return found


def nested(form):
    """A report form as the tuples of str and Symbol the bridge reads."""
    if isinstance(form, list):
        return tuple(nested(item) for item in form)
    return x2c.Symbol(form) if isinstance(form, _forms.Word) else str(form)


def reason_class(reason):
    """A refusal reason without the type it names."""
    reason = re.sub(r"type .* has no Var representation",
                    "type has no Var representation", reason)
    return re.sub(r"record type .* has no map conversion",
                  "record type has no map conversion", reason)


def main():
    options = _common.arguments()
    root = os.path.realpath(options.root)
    compiler = os.path.join(root, "x2c")
    core = _loader.core()
    work = tempfile.mkdtemp(prefix="census-")
    bound = 0
    refused = collections.Counter()
    types = collections.Counter()
    unexplained, untranslated, skipped = [], [], []
    functions = 0
    listed = units(root)
    for unit in listed:
        name = os.path.relpath(unit, root)
        _common.note(f"unit {name}")
        extra = flags(root, unit)
        if headers_missing(extra):
            skipped.append(name)
            continue
        try:
            public = [record for _, record in _forms.functions(
                _forms.dump(compiler, [unit], extra))]
        except RuntimeError as problem:
            untranslated.append(f"{name}: {str(problem).splitlines()[0]}")
            continue
        if not public:
            continue
        functions += len(public)
        rows, problem = report(compiler, unit, extra, work)
        if rows is None:
            untranslated.append(f"{name}: {problem}")
            unexplained += [f"{name}: {item['name']}" for item in public]
            continue
        by_name = {row[0]: row for row in rows}
        names = set(by_name)
        records = {record for record in _build._record_types(rows)
                   if {f"{record}_to_map", f"{record}_from_map"} <= names}
        records |= set(derivable(compiler, unit, extra, work, rows))
        for item in public:
            row = by_name.get(item["name"])
            if row is None:
                unexplained.append(f"{name}: {item['name']}")
                continue
            reason = row[2] if isinstance(row[2], str) else core.classify(
                nested(row[1]), tuple(_build.plan(row)), records)
            if reason is None:
                bound += 1
            else:
                refused[reason_class(reason)] += 1
                types[reason] += 1
    shutil.rmtree(work, ignore_errors=True)
    lines = [f"{len(listed)} units, {functions:,} public functions: "
             f"{bound:,} bound, {sum(refused.values()):,} refused, "
             f"{len(unexplained)} unexplained"]
    lines += [f"refused {count:5,}  {reason}"
              for reason, count in refused.most_common()]
    lines += [f"skipped {item}: its native headers are not installed here"
              for item in skipped]
    lines += [f"NOT TRANSLATED {item}" for item in untranslated]
    lines += [f"UNEXPLAINED {item}" for item in unexplained[:20]]
    _common.finish(
        options.out, not unexplained and not untranslated,
        f"{functions:,} functions: {bound:,} bound, "
        f"{sum(refused.values()):,} refused with a reason, "
        f"{len(unexplained)} unexplained"
        + (f"; {len(skipped)} units skipped" if skipped else ""),
        lines, {"bound": bound, "refused": dict(refused),
                "refused_types": dict(types.most_common(60)),
                "unexplained": unexplained, "untranslated": untranslated,
                "skipped": skipped})


if __name__ == "__main__":
    main()
