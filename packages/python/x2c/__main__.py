"""python -m x2c: build x2c modules ahead of import, or write their stubs.

    python -m x2c build FILE.x ...   compile into the cache
    python -m x2c stubs FILE.x ...   write FILE.pyi beside each source
    python -m x2c where              print the compiler, bridge, and cache
"""
import os
import sys

from . import _build, _stubs


def main(argv):
    if argv[:1] == ["where"] and len(argv) == 1:
        print("compiler", _build.compiler())
        print("bridge  ", _build.core_path())
        print("cache   ", _build.cache_dir())
        return 0
    if argv[:1] not in (["build"], ["stubs"]) or len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    for source in argv[1:]:
        name = os.path.splitext(os.path.basename(source))[0]
        try:
            manifest, image = _build.build(source, name)
        except _build.BuildError as problem:
            print(problem, file=sys.stderr)
            return 1
        if argv[0] == "build":
            print(image)
            continue
        target = os.path.splitext(source)[0] + ".pyi"
        with open(target, "w") as out:
            out.write(_stubs.stub(manifest))
        print(target)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
