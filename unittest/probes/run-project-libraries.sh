#!/bin/sh
# Standalone project library probe, run by the CLI boundary suite.
set -eu
x2c=${X2C:-"$(cd "$(dirname "$0")/../.." && pwd)/builds/0/x2c"}
work=$(mktemp -d "${TMPDIR:-/tmp}/x2c-library-plan.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir tests
echo 'int leaf(void) { return 20; }' >leaf.c
echo 'int leaf(void); int left(void) { return leaf() + 1; }' >left.c
echo 'int leaf(void); int right(void) { return leaf() + 2; }' >right.c
cat >main.x <<'SOURCE'
int left(void);
int right(void);
int main(void) { printf("%d\n", left() + right()); return 0; }
SOURCE
cp main.x tests/libraries.x
cat >x2c.toml <<'TOML'
[project]
default-target = "app"
[target.app]
sources = ["main.x"]
dependencies = ["left", "right"]
[target.left]
kind = "static-library"
sources = ["left.c"]
dependencies = ["leaf"]
[target.right]
kind = "static-library"
sources = ["right.c"]
dependencies = ["leaf"]
[target.leaf]
kind = "static-library"
sources = ["leaf.c"]
TOML
"$x2c" test >test.out
grep -Fxq 43 test.out
test ! -e .x2c-build/app
for name in left right leaf; do
  test -f ".x2c-build/lib$name.a"
  if ar t ".x2c-build/lib$name.a" | grep -q '\.a$'; then exit 1; fi
done
"$x2c" build -### 2>plan
python3 - plan <<'PY'
import pathlib, shlex, sys
for line in pathlib.Path(sys.argv[1]).read_text().splitlines():
    names = [pathlib.Path(word).name for word in shlex.split(line)]
    if "libleft.a" in names and "libright.a" in names:
        archives = [n for n in names if n in {"libleft.a", "libright.a", "libleaf.a"}]
        assert archives == ["libleft.a", "libright.a", "libleaf.a"], archives
        break
else:
    raise SystemExit("missing executable link command")
PY
test "$("$x2c" run -q)" = 43
# Touching the common provider must relink the cached standalone test.
echo 'int leaf(void) { return 10; }' >leaf.c
"$x2c" test >test.out
grep -Fxq 23 test.out
echo 'dependencies = ["right"]' >>x2c.toml
if "$x2c" build -q 2>cycle; then exit 1; else test "$?" = 2; fi
grep -Fq 'target dependency cycle' cycle
echo 'static library diamond, archive order, test relink, cycle: passed'
