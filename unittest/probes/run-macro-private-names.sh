#!/bin/sh
# Optional. Run after make commands to compare interface, graph, and REPL names.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
x2c=${X2C:-"$root/builds/0/x2c"}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
cat > helpers.x <<'SOURCE'
#include "x2c.x"
static int authored(int n) => n;
macro Unit $define(Name $name) {
  using $helper;
  int support(int x) => authored(x) + 1;
  static int $helper(int x) => support(x);
  int $name(int x) => $helper(x);
}
$define(my_pub);
SOURCE

"$x2c" translate --out-dir out helpers.x
grep -Fq '("unit-static" "authored")' out/helpers.xi
if grep -Eq '\("unit-static" "_{1,2}[0-9]+"\)' out/helpers.xi; then
  echo 'interface contains a numeric private static' >&2
  exit 1
fi

helper=$(sed -nE 's/^static int (__[0-9]+)\(.*\)\{/\1/p' out/helpers.c)
test -n "$helper"
source="$(pwd -P)/helpers.x"
"$x2c" graph graph "$source" > graph.raw
tr '\n' ' ' <graph.raw | tr -s ' ' >graph
grep -Fq "(function \"$helper\" static" graph
grep -Fq "(call direct \"$source\" \"$helper\" 1)" graph
"$x2c" graph datasets dataset helpers.x -- "$root/commands/graph/tests/fixtures/dataset-lib.x"
awk -F '\t' -v helper="$helper" '
  $8 == "helper" && $9 == helper && $10 == "static" { found = 1 }
  END { exit !found }
' dataset/functions.tsv
printf ':symbols my_pub\n:symbols __\n:quit\n' | "$x2c" repl helpers.x > symbols
grep -Fq 'int my_pub(int x);' symbols
if grep -Eq 'int __[0-9]+\(' symbols; then
  echo 'REPL symbols contain a numeric private function name' >&2
  exit 1
fi
