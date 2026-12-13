#!/bin/sh
# Resolve a parent's import before building its archive. Replay the child's
# six-field pin offline and refuse a cycle even on a previously satisfied lock.
set -eu
x2c=$1
scratch=$2
repo=$(cd "$(dirname "$0")/../../.." && pwd -P)
mkdir -p "$scratch/author/middle/src" "$scratch/author/leaf/src" "$scratch/author/unused/src" "$scratch/client"
cd "$scratch"
scratch=$(pwd -P)
cd author
echo 'int unused(void) { return 0; }' >unused/src/unused.x
echo 'int answer(void) { return 41; }' >leaf/src/leaf.x
echo 'int answer(void);' >middle/src/middle.x
cat >middle/src/implementation.x <<'SOURCE'
import "leaf" as l;
int answer(void) { return l.answer() + 1; }
SOURCE
printf '[dependencies]\nleaf = "1"\nunused = "1"\n' >middle/x2c.toml
for name in middle leaf unused; do
  tar czf "$name.tar.gz" "$name"
  sha=$(shasum -a 256 "$name.tar.gz" | cut -d' ' -f1)
  echo "$name 1 source - file://$scratch/author/$name.tar.gz $sha" >>../index
done
cd ..
cat >client/x2c.toml <<'TOML'
[dependencies]
middle = "1"
[target.client]
sources = ["main.x"]
TOML
cat >client/main.x <<'SOURCE'
import "middle" as middle;
int main(void) { printf("%d\n", middle.answer()); return 0; }
SOURCE
cd client
"$x2c" build -q --index "$scratch/index" --output first --build-dir first-build &
first=$!
"$x2c" build -q --index "$scratch/index" --output second --build-dir second-build
wait "$first"
test "$(./first)" = 42
test "$(./second)" = 42
home=$("$x2c" env home)
test -f "$home/packages/unused/builds/libunused.a"
printf 'leaf\n' | cmp - "$home/packages/middle/builds/middle.packages"
consumer() {
  if test "$(uname -s)" = Darwin; then
    sandbox-exec -p "(version 1)(allow default)(deny file-read* (subpath \"$repo\") (subpath \"$scratch/author\"))" "$@"
  else
    "$@"
  fi
}
consumer "$x2c" build --build-dir isolated -v --output isolated-client 2>link.log
grep -Eq 'cc .*libmiddle\.a .*libleaf\.a ' link.log
if grep -Fq 'libunused.a' link.log; then exit 1; fi
consumer ./isolated-client >actual
printf '42\n' | cmp - actual
cat actual
grep -v '^#' x2c.lock | sort >rows
sort "$scratch/index" | diff - rows
cp x2c.lock good.lock
export X2C_CACHE_DIR="$scratch/script-cache"
test "$("$x2c" script main.x)" = 42
record="$home/packages/leaf/builds/leaf.packages"
echo middle >"$record"
if "$x2c" script main.x 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq 'library dependency cycle' failure
echo absent >"$record"
if "$x2c" build -q 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq "package 'absent' is not built" failure
rm "$record"
mv "$scratch/index" "$scratch/offline"
"$x2c" remove -q leaf
test "$("$x2c" run -q --index "$scratch/index")" = 42
cmp good.lock x2c.lock
printf '[dependencies]\nmiddle = "1"\n' >"$home/packages/leaf/x2c.toml"
if "$x2c" build -q 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq "package dependency cycle reaches 'middle'" failure
cmp good.lock x2c.lock
awk '$1=="leaf" {$6="0000000000000000000000000000000000000000000000000000000000000000"} {print}' good.lock >bad.lock
cp bad.lock x2c.lock
# The installed archive has the right version but a different digest.
# Refuse it before visiting its own dependencies. Keep both sides intact.
cp "$home/packages/leaf/SOURCE.json" installed.json
if "$x2c" build -q --index "$scratch/index" 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq "pinned SHA-256. Run 'x2c remove leaf' and rebuild" failure
cmp installed.json "$home/packages/leaf/SOURCE.json"
cmp bad.lock x2c.lock
"$x2c" remove -q leaf
if "$x2c" build -q --index "$scratch/index" 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq 'sha256 mismatch' failure
cmp bad.lock x2c.lock
test ! -e "$home/packages/leaf"
"$x2c" remove -q middle
"$x2c" remove -q unused

# Build the same packages without manifests and move their bundles to a
# new package root. The consumer has no access to either producer.
cd "$scratch/author"
rm middle/x2c.toml
for name in leaf middle; do
  printf 'PACKAGE := %s\ninclude %s/etc/package.mk\n' "$name" "$home" >"$name/Makefile"
  make -s -C "$name" "X2C=$x2c" "PACKAGE_SUPPORT=$repo/packages/" \
    "BUNDLE_DIR=$scratch/bundles" bundle
done
printf 'leaf\n' | cmp - "$scratch/bundles/middle/builds/middle.packages"
cd "$scratch/client"
consumer "$x2c" build -q --package-dir "$scratch/bundles" main.x --output bundled-client
test "$(consumer ./bundled-client)" = 42
printf 'main();\n' | consumer "$x2c" repl --package-dir "$scratch/bundles" main.x >repl.out
printf '42\n=> int 0\n' | cmp - repl.out
echo 'private import, unused pin, relocated bundles, offline replay, cycles, digest refusal: passed'
