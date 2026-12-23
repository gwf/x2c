#!/usr/bin/env bash
set -euo pipefail

# Native modules: a project function built with `--kind meta-module` runs in
# compile-time code when a translation, build, manifest target, or REPL
# loads it. A module from another compiler is rejected before its code runs,
# a prototype whose signature differs is rejected, and a translation binds
# only the modules its own request names.

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
BUILD="$ROOT/unittest/build/native-modules"
X2C=${X2C:-"$ROOT/builds/0/x2c"}

rm -rf "$BUILD"
mkdir -p "$BUILD/src" "$BUILD/out" "$BUILD/a" "$BUILD/b" "$BUILD/c"
cd "$BUILD"

fail() {
  echo "native module probe failure: $1" >&2
  exit 1
}

expect_error() {
  local message=$1
  shift
  if "$@" >error.out 2>&1; then fail "accepted: $*"; fi
  grep -Fq "$message" error.out || {
    cat error.out >&2
    fail "expected '$message'"
  }
}

bundle() {
  if [[ $(uname -s) == Darwin ]]; then
    cc -bundle -undefined dynamic_lookup "$1" -o "$2"
  else
    cc -fPIC -shared "$1" -o "$2"
  fi
}

cat >src/helpers.x <<'EOF'
#include "x2c.x"
meta int triple(int);
meta int rest_total(int, List @);

int triple(int x) { return 3 * x; }
int rest_total(int prefix, List @items) {
  foreach (int item in items) prefix += item;
  return prefix;
}
EOF
cat >src/main.x <<'EOF'
#include <stdio.h>
#include "helpers.x"

meta static int nine(void) => triple(3);
meta static int six(void) => rest_total(1, 2, 3);

int main(void) {
  printf("%d %d\n", $nine(), triple(5));
  printf("rest %d %d\n", $rest_total(1, 2, 3), $six());
  return 0;
}
EOF

case $(uname -s) in
  MSYS* | MINGW* | CYGWIN*)
    expect_error "native modules are not supported on this platform" \
      "$X2C" translate -q --native-module helpers.so --out-dir out \
      src/main.x
    echo "native module probes passed (unsupported platform)"
    exit 0
    ;;
esac

expect_error "x2c: error: cannot read native module 'nope.so': No such file" \
  "$X2C" translate -q --native-module nope.so --out-dir out src/main.x

"$X2C" build -q --kind meta-module src/helpers.x --output helpers.so
"$X2C" translate -q --native-module helpers.so --out-dir out -I src \
  src/main.x
grep -Fq '9, triple(5)' out/main.c || fail "module result"
grep -Fq '"rest %d %d\n", 6, 6' out/main.c || fail "module rest result"

expect_error "no binding for triple" \
  "$X2C" translate -q --out-dir out -I src src/main.x

cat >wrong.x <<'EOF'
meta long triple(int);
meta static long nine(void) => triple(3);
int main(void) { return $nine(); }
EOF
expect_error "native meta function declaration does not match its target" \
  "$X2C" translate -q --native-module helpers.so --out-dir out wrong.x

# The stamp is read from the file, so a stale module's code never runs.
cat >stale.c <<'EOF'
#include <stdlib.h>
const char x2c_module_stamp[] = "x2c-module-stamp:0000000000000000";
void *x2c_module_targets(void) { return 0; }
__attribute__((constructor)) static void ran(void) { abort(); }
EOF
bundle stale.c stale.so
expect_error "native module 'stale.so' was built by another compiler" \
  "$X2C" translate -q --native-module stale.so --out-dir out src/main.x
expect_error "not an x2c native module" \
  "$X2C" translate -q --native-module wrong.x --out-dir out src/main.x

# Sources with one name stay distinct, however they are spelled.
cat >a/util.x <<'EOF'
meta int fa(int);
int fa(int x) { return x + 1; }
EOF
cat >b/util.x <<'EOF'
meta int fb(int);
int fb(int x) { return x + 2; }
EOF
cat >c/fa.x <<'EOF'
meta int fa(int);
int fa(int x) { return 100; }
EOF
cat >sets.x <<'EOF'
#include "lib.x"
meta int components(int);
int components(int n) { return DisjointSet.new(n).num_components(); }
EOF
cat >both.x <<'EOF'
meta int fa(int);
meta int fb(int);
meta int components(int);
meta static int v(void) => fa(1) * 100 + fb(1) * 10 + components(4);
int main(void) { return $v(); }
EOF
"$X2C" build -q --kind meta-module a/util.x b/util.x sets.x --output ab.so
(cd a && "$X2C" build -q --kind meta-module ../c/fa.x --output ../fa.so)
"$X2C" translate -q --native-module ab.so --native-module fa.so \
  --out-dir out both.x 2>warn.out
grep -Fq "return 234;" out/both.c || fail "module with same-named sources"
[[ ! -e a/util.h && ! -e b/util.h && ! -e c/fa.h ]] ||
  fail "header written beside a source"
grep -Fq "native: more than one native module defines" warn.out ||
  fail "duplicate module warning"

# The compiler links the whole runtime, including modules whose classes
# box as a Var, such as Regex.
cat >rx.x <<'EOF'
#include "regex.x"
meta int groups(int);
int groups(int n) { return Regex.compile("(a)").capture_count() + n; }
EOF
cat >rx-main.x <<'EOF'
meta int groups(int);
meta static int g(void) => groups(40);
int main(void) { return $g(); }
EOF
"$X2C" build -q --kind meta-module rx.x --output rx.so
"$X2C" translate -q --native-module rx.so --out-dir out rx-main.x
grep -Fq "return 41;" out/rx-main.c || fail "module calling Regex"

# A native symbol already supplied by the compiler hides a module target.
cat >shadow-native.x <<'EOF'
meta native int abs(int n) => 99;
EOF
cat >shadow-native-main.x <<'EOF'
meta int abs(int);
meta static int value(void) => abs(-4);
int main(void) { return $value(); }
EOF
"$X2C" build -q --kind meta-module shadow-native.x --output shadow-native.so
"$X2C" translate -q --native-module shadow-native.so --out-dir out \
  shadow-native-main.x 2>shadow-native.out
grep -Fq "return 4;" out/shadow-native-main.c || fail "compiler precedence"
grep -Fq "the compiler's own function hides a native module's" \
  shadow-native.out || fail "compiler precedence warning"

# Module exports include direct Func parameters, without Lisp adapters.
cat >callback.x <<'EOF'
meta native int invoke_callback(Func callback) { return callback(41); }
EOF
cat >callback-main.x <<'EOF'
meta int invoke_callback(Func);
meta static int callback_result(void) =>
  invoke_callback(%!(int value) => value + 1);
int main(void) { return $callback_result(); }
EOF
"$X2C" build -q --kind meta-module callback.x --output callback.so
"$X2C" translate -q --native-module callback.so --out-dir out callback-main.x
grep -Fq "return 42;" out/callback-main.c || fail "module Func callback"

# `meta native` exports the C target. References and native handles keep
# that target's ABI; a declared Func accepted by a Var target is boxed.
cat >abi.x <<'EOF'
#include "scope/scope.x"
struct NativePair { int value; };
meta native int pair_value(struct NativePair *pair, int &extra) {
  extra += pair->value;
  return extra;
}
typedef Var NativeValue;
meta native int invoke(NativeValue callback) { return ((Func) callback)(41); }
EOF
cat >abi-main.x <<'EOF'
struct NativePair { int value; };
typedef Var NativeValue;
meta int pair_value(struct NativePair *, int &);
meta int invoke(Func);
meta static int abi_result(void) {
  int n = 1;
  struct NativePair pair = { 10 };
  return pair_value(&pair, n) + invoke(%!(int x) => x + 1);
}
int main(void) { return $abi_result(); }
EOF
"$X2C" build -q --kind meta-module abi.x --output abi.so
"$X2C" translate -q --native-module abi.so --out-dir out abi-main.x
grep -Fq "return 53;" out/abi-main.c || fail "module native ABI"

cat >private.x <<'EOF'
meta native static int hidden(int n) => n + 1;
EOF
expect_error "native module sources declare no meta function" \
  "$X2C" build -q --kind meta-module private.x --output private.so

printf 'int unrelated;\n' >empty.x
expect_error "native module sources declare no meta function" \
  "$X2C" build -q --kind meta-module empty.x --output empty.so

cat >x2c.toml <<'EOF'
[project]
default-target = "app"

[target.helpers]
kind = "meta-module"
sources = ["src/helpers.x"]

[target.lib]
kind = "static-library"
sources = ["lib.x"]
native-modules = ["helpers"]

[target.app]
sources = ["src/*.x"]
native-modules = ["helpers"]

[target.other]
sources = ["other.x"]
dependencies = ["lib"]
EOF
cat >lib.x <<'EOF'
meta int triple(int);
meta static int twelve(void) => triple(4);
int twelve_value(void) { return $twelve(); }
EOF
cat >other.x <<'EOF'
meta int triple(int);
int twelve_value(void);
meta static int nine(void) => triple(3);
int main(void) { return $nine() + twelve_value(); }
EOF
[[ $("$X2C" run -q) == $'9 15\nrest 6 6' ]] || fail "manifest module result"
"$X2C" build -v >rebuild.out 2>&1
grep -Fq "unchanged link $BUILD/.x2c-build/helpers.so" rebuild.out ||
  fail "unchanged module output replaced"
grep -Fq "up-to-date translate $BUILD/src/main.x" rebuild.out ||
  fail "consumer retranslated after an unchanged module"
sed -i.bak 's/3 \* x/4 * x/' src/helpers.x
[[ $("$X2C" run -q) == $'12 20\nrest 6 6' ]] || fail "consumer after a module edit"
# `other` names no module, so the one `lib` loaded does not reach it.
expect_error "no binding for triple" "$X2C" build -q --target other

# A library selected by -L/-l is not part of the explicit operand list.
# Rebuild it without touching the module source, then confirm the consumer
# observes the new value. An identical relink preserves the module file.
mkdir -p link
cat >link/external.c <<'EOF'
int external_value(void) { return 2; }
EOF
cat >link/helpers.x <<'EOF'
meta int value(void);
int external_value(void);
int value(void) { return external_value(); }
EOF
cat >link/main.x <<'EOF'
#include <stdio.h>
meta int value(void);
meta static int computed(void) => value();
int main(void) { printf("%d\n", $computed()); return 0; }
EOF
cat >link/x2c.toml <<'EOF'
[project]
default-target = "app"
[target.helpers]
kind = "meta-module"
sources = ["helpers.x"]
library-dirs = ["."]
libraries = ["external"]
[target.app]
sources = ["main.x"]
native-modules = ["helpers"]
EOF
(
  cd link
  cc -c external.c -o external.o
  ar rcs libexternal.a external.o
  [[ $("$X2C" run -q) == 2 ]] || fail "initial linked archive result"
  sed -i.bak 's/return 2/return 3/' external.c
  cc -c external.c -o external.o
  ar rcs libexternal.a external.o
  [[ $("$X2C" run -q) == 3 ]] || fail "changed linked archive result"
  cp .x2c-build/helpers.so old.so
  "$X2C" build -v >relink.out 2>&1
  grep -Fq "unchanged link $BUILD/link/.x2c-build/helpers.so" relink.out ||
    fail "identical module output replaced"
  cmp -s old.so .x2c-build/helpers.so || fail "identical module bytes changed"
  grep -Fq "up-to-date translate $BUILD/link/main.x" relink.out ||
    fail "identical module caused consumer translation"
  sed -i.bak 's/libraries = \["external"\]/libraries = ["missing"]/' x2c.toml
  if "$X2C" build -q >failed-link.out 2>&1; then
    fail "missing library linked"
  fi
  cmp -s old.so .x2c-build/helpers.so || fail "failed link replaced module"
)

# A cold package consumer waits for its module; link-only changes reach it.
python3 - "$ROOT" "$BUILD/package-consumers" "$X2C" <<'PY_PACKAGE_CONSUMERS'
from pathlib import Path
import shutil
import subprocess
import sys

root, work, compiler = map(Path, sys.argv[1:])
package = work / 'tally'
work.mkdir(parents=True, exist_ok=True)
shutil.copytree(root / 'unittest/probes/packages/tally', package)
(package / 'examples').mkdir()
source = package / 'src/tally.x'
source.write_text('#include "dependency.h"\n' + source.read_text().replace(
    'return boxed.tally().total;', 'return boxed.tally().total + increment();'))
(package / 'src/dependency.h').write_text('int increment(void);\n')
for name in ['first', 'second']:
    (package / f'examples/{name}.x').write_text(
        'import "tally";\nmeta static int ten(void) => tally.tally_sum(4);\n'
        'int main(void) { printf("%d\\n", $ten()); return 0; }\n')
for value in [0, 5]:
    source = work / f'increment-{value}.c'
    source.write_text(f'int increment(void) {{ return {value}; }}\n')
    subprocess.run(['cc', '-fPIC', '-c', str(source), '-o',
                    str(source.with_suffix('.o'))], check=True)
    subprocess.run(['ar', 'rcs', str(source.with_suffix('.a')),
                    str(source.with_suffix('.o'))], check=True)

def make(label, *targets, jobs=1, value=0):
    result = subprocess.run(
        ['make', '-s', f'-j{jobs}', '-C', str(package), *targets,
         f'ROOT={root}', f'X2C={compiler}',
         'PACKAGE_C_FLAGS=--c-include-dir src',
         f'PACKAGE_LINK={work}/increment-{value}.a'],
        text=True, capture_output=True)
    (work / f'{label}.log').write_text(result.stdout + result.stderr)
    assert result.returncode == 0, (label, result.stdout, result.stderr)

def output(name):
    return subprocess.check_output([str(package / f'builds/{name}')],
                                   text=True).strip()

for jobs in [1, 2]:
    make(f'clean-{jobs}', 'clean')
    make(f'cold-{jobs}', 'builds/first', 'builds/second', jobs=jobs)
    assert (package / 'builds/tally.module').exists()
    assert output('first') == output('second') == '10'
archive = package / 'builds/libtally.a'
archive_bytes, archive_stamp = archive.read_bytes(), archive.stat().st_mtime_ns
make('changed-module-link', 'builds/first', 'builds/second', jobs=2, value=5)
assert output('first') == output('second') == '15'
assert archive.read_bytes() == archive_bytes
assert archive.stat().st_mtime_ns == archive_stamp
print('cold serial/parallel package consumers and module-link freshness passed')
PY_PACKAGE_CONSUMERS

printf 'println(%%"$(triple(4))");\n' |
  "$X2C" repl --native-module .x2c-build/helpers.so src/helpers.x >repl.out 2>&1
grep -qx "16" repl.out || {
  cat repl.out >&2
  fail "REPL module call"
}

# A package whose sources declare a bodyless `meta` prototype builds a
# module beside its archive, and `import` alone loads it.
mkdir -p packages app
cp -R "$ROOT/unittest/probes/packages/tally" packages/
build_package() {
  make -s -C packages/tally build ROOT="$ROOT" X2C="$X2C" >make.out 2>&1 || {
    cat make.out >&2
    fail "package build"
  }
}
build_package
[[ -f packages/tally/builds/tally.module ]] || fail "package module built"
cat >app/main.x <<'EOF'
#include <stdio.h>
import "tally";
meta static int ten(void) => $tally.sum4();
int main(void) { printf("%d\n", $ten()); return 0; }
EOF
[[ $("$X2C" run -q --package-dir packages --build-dir app/build \
  app/main.x) == 10 ]] || fail "package module through import"
grep -Fq "packages/tally/builds/tally.module" app/build/gen/*/main.d ||
  fail "package module in the depfile"

# The first unit loads the module in its own Context. Its constructor's
# cached Func must survive that Context and work in the second unit.
cp app/main.x app/second.x
"$X2C" translate -q --dump-code --package-dir packages \
  app/main.x app/second.x >reuse.out
[[ $(grep -Fc 'printf("%d\n", 10)' reuse.out) == 2 ]] ||
  fail "module constructor values across units"

# A rebuilt module retranslates its consumers.
sed -i.bak 's|value \* (value + 1) / 2|value * (value + 1)|' \
  packages/tally/src/tally.x
build_package
"$X2C" build -v --package-dir packages --build-dir app/build \
  --output app/main app/main.x >rebuilt.out 2>&1
grep -Fq "up-to-date translate" rebuilt.out &&
  fail "consumer reused after a module rebuild"
[[ $(app/main) == 20 ]] || fail "consumer after a module rebuild"

# --native-module is selected before a package's module.
cat >first.x <<'EOF'
meta int tally__tally_sum(int);
int tally__tally_sum(int n) { return -n; }
EOF
"$X2C" build -q --kind meta-module first.x --output first.so
"$X2C" translate -q --package-dir packages --native-module first.so \
  --out-dir out app/main.x 2>warn.out
grep -Fq 'printf("%d\n", (-4))' out/main.c || fail "option module precedence"
grep -Fq "supplied by: $BUILD/first.so" warn.out ||
  fail "option module precedence warning"

# An import in an included file reaches a unit that the parent's scan does
# not see on a first translation, so the worker loads the module itself;
# the next one finds the package in the depfile. In a build the included
# file is a unit, and its interface replays the import.
mkdir -p viaheader/out
printf 'import "tally";\n' >viaheader/hdr.x
printf 'int extra(void) { return 1; }\n' >viaheader/extra.x
cat >viaheader/app.x <<'EOF'
#include <stdio.h>
#include "hdr.x"
meta static int ten(void) => tally.tally_sum(4);
int main(void) { printf("%d\n", $ten()); return 0; }
EOF
for pass in first depfile; do
  "$X2C" translate -q -j 2 --package-dir packages --out-dir viaheader/out \
    viaheader/app.x viaheader/extra.x
  grep -Fq 'printf("%d\n", 20)' viaheader/out/app.c ||
    fail "package module through an included file ($pass)"
  rm viaheader/out/app.c
done
for pass in first replay; do
  [[ $("$X2C" run -q -j 2 --package-dir packages \
    --build-dir viaheader/build viaheader/app.x viaheader/hdr.x) == 20 ]] ||
    fail "package module through an included unit ($pass)"
  printf '/* edited */\n' >>viaheader/app.x
done

# The first root with an entry owns the package. A module in a later root
# must not run in the parent before parallel workers fork.
mkdir -p shadow/first/tally/src shadow/second/tally/src \
  shadow/second/tally/builds shadow/out
cat >shadow/first/tally/src/tally.x <<'EOF'
int value(void) => 1;
EOF
cat >shadow/second/tally/src/tally.x <<'EOF'
meta int value(void);
int value(void) => 2;
EOF
cat >shadow/second/tally/src/trace.c <<'EOF'
#include <stdio.h>
#include <stdlib.h>
__attribute__((constructor)) static void track(void) {
  const char *path = getenv("X2C_SHADOW_TRACE");
  if (!path) return;
  FILE *file = fopen(path, "w");
  if (file) { fputs("loaded\n", file); fclose(file); }
}
EOF
"$X2C" build -q --kind meta-module \
  --output shadow/second/tally/builds/tally.module \
  shadow/second/tally/src/tally.x shadow/second/tally/src/trace.c
printf 'import "tally";\nint main(void) { return tally.value(); }\n' \
  >shadow/app.x
printf 'int other(void) { return 0; }\n' >shadow/other.x
X2C_SHADOW_TRACE="$BUILD/shadow/loaded" \
  "$X2C" translate -q -j 2 --package-dir shadow/first \
    --package-dir shadow/second --out-dir shadow/out \
    shadow/app.x shadow/other.x
[[ ! -e shadow/loaded ]] || fail "loaded a shadowed package module"
grep -Fq 'shadow/first/tally/src/tally.x' shadow/out/app.d ||
  fail "shadowed package did not use the first root"

# A module another compiler built is an error at the import.
cp stale.so packages/tally/builds/tally.module
expect_error "package 'tally' was built by another compiler; rebuild it" \
  "$X2C" translate -q --package-dir packages --out-dir out app/main.x

# A compiler that links the package's compile-time part in selects it
# without a module: it never reads the stale one, nor needs one at all.
mkdir -p packages/sibling/src
cat >packages/sibling/src/sibling.x <<'EOF'
meta int increment(int);
int increment(int n) => n + 1;
EOF
mkdir -p packages/empty/src
expect_error "extension directory 'packages/empty' has no src/*.x files" \
  "$X2C" build -q --extension packages/empty --output linked/x2c src/main.x
compiler_sources=()
while IFS= read -r source; do compiler_sources+=("$source"); done < <(
  "$ROOT/tools/sources.sh" --root "$ROOT")
"$X2C" build -q -j 2 --extension packages/tally \
  --extension packages/sibling --build-dir linked \
  --x-include-dir "$ROOT/src" --c-include-dir "$ROOT/builds/0/src" \
  --output linked/x2c \
  "${compiler_sources[@]}"
"$X2C" translate -q --package-dir packages --out-dir out app/main.x \
  2>/dev/null && fail "stale module accepted"
# The helper links the implementation the compiler was built with, not the
# package's current source.
sed -i.bak 's|value \* (value + 1)|value|' packages/tally/src/tally.x
for pass in stale absent; do
  linked/x2c translate -q --package-dir packages --out-dir out app/main.x
  grep -Fq 'printf("%d\n", 20)' out/main.c ||
    fail "linked extension through import ($pass)"
  rm -f out/main.c packages/tally/builds/tally.module
done

cat >app/sibling.x <<'EOF'
import "sibling";
meta static int answer(void) => sibling.increment(41);
int main(void) { return $answer(); }
EOF
linked/x2c translate -q --package-dir packages --out-dir out app/sibling.x
grep -Fq 'return 42;' out/sibling.c || fail "second linked extension"

echo "native module probes passed"
