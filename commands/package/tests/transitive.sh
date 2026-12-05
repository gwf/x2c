#!/bin/sh
# Resolve a parent's import before building its archive. Replay the child's
# six-field pin offline and refuse a cycle even on a previously satisfied lock.
set -eu
x2c=$1
scratch=$2
mkdir -p "$scratch/middle/src" "$scratch/leaf/src" "$scratch/client"
cd "$scratch"
echo 'int answer(void) { return 41; }' >leaf/src/leaf.x
cat >middle/src/middle.x <<'SOURCE'
import "leaf" as l;
int answer(void) { return l.answer() + 1; }
SOURCE
printf '[dependencies]\nleaf = "1"\n' >middle/x2c.toml
for name in middle leaf; do
  tar czf "$name.tar.gz" "$name"
  sha=$(shasum -a 256 "$name.tar.gz" | cut -d' ' -f1)
  echo "$name 1 source - file://$scratch/$name.tar.gz $sha" >>index
done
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
test "$("$x2c" run -q --index "$scratch/index")" = 42
"$x2c" build -v 2>link.log
grep -Eq 'cc .*libmiddle\.a .*libleaf\.a ' link.log
grep -v '^#' x2c.lock | sort >rows
sort "$scratch/index" | diff - rows
cp x2c.lock good.lock
mv "$scratch/index" "$scratch/offline"
"$x2c" remove -q leaf
test "$("$x2c" run -q --index "$scratch/index")" = 42
cmp good.lock x2c.lock
home=$("$x2c" env home)
printf '[dependencies]\nmiddle = "1"\n' >"$home/packages/leaf/x2c.toml"
if "$x2c" build -q 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq "package dependency cycle reaches 'middle'" failure
cmp good.lock x2c.lock
"$x2c" remove -q leaf
awk '$1=="leaf" {$6="0000000000000000000000000000000000000000000000000000000000000000"} {print}' good.lock >bad.lock
cp bad.lock x2c.lock
if "$x2c" build -q --index "$scratch/index" 2>failure; then exit 1; else test "$?" = 2; fi
grep -Fq 'sha256 mismatch' failure
cmp bad.lock x2c.lock
test ! -e "$home/packages/leaf"
"$x2c" remove -q middle
echo 'transitive install, offline replay, cycle, digest refusal: passed'
