#!/bin/sh
set -eu

root=$(cd "$(dirname "$0")/../../.." && pwd)
x2c=${X2C:-"$root/builds/0/x2c"}
scratch=$(mktemp -d "${TMPDIR:-/tmp}/x2c-cache-test.XXXXXX")
trap 'rm -rf "$scratch"' EXIT HUP INT TERM
export X2C_CACHE_DIR="$scratch/cache"

"$x2c" help cache | grep -F 'x2c cache status'
"$x2c" cache status >"$scratch/empty"
test ! -e "$X2C_CACHE_DIR"
grep -Eq '^Total[[:space:]]+0[[:space:]]+0 ' "$scratch/empty"

meta="$X2C_CACHE_DIR/meta"
hash=$(printf '%064d' 1)
old="project-$hash"
support="support-$hash"
recent="project-$(printf '%064d' 2)"
linked="project-$(printf '%064d' 3)"
mkdir -p "$meta/$old" "$meta/$support" "$meta/$recent/nested" \
  "$meta/project-unknown" "$X2C_CACHE_DIR/scripts/entry" "$scratch/target"
printf 'helper\n' >"$meta/$old/helper"
printf 'keep\n' >"$scratch/target/keep"
ln -s "$scratch/target" "$meta/$old/link"
ln -s "$scratch/target" "$meta/$linked"
touch -t 200001010000 "$meta/$old/helper" "$meta/$support" "$meta/$recent" \
  "$meta/project-unknown" "$X2C_CACHE_DIR/scripts/entry"
touch -h -t 200001010000 "$meta/$old/link"
touch -t 200001010000 "$meta/$old"

"$x2c" cache status >"$scratch/status"
grep -Eq '^meta/project[[:space:]]+2 ' "$scratch/status"
grep -Eq '^meta/support[[:space:]]+1 ' "$scratch/status"
grep -Eq '^scripts[[:space:]]+1 ' "$scratch/status"

if "$x2c" cache prune --apply >"$scratch/invalid" 2>&1; then exit 1; fi
if "$x2c" cache prune --older-than 0d >"$scratch/invalid" 2>&1; then exit 1; fi
"$x2c" cache prune --older-than 30d --list >"$scratch/preview"
grep -Fx "meta/$old" "$scratch/preview"
grep -Fx "meta/$support" "$scratch/preview"
grep -Eq '^Total[[:space:]]+2 ' "$scratch/preview"
test -f "$meta/$old/helper"
test -d "$meta/$support"

mkdir "$scratch/redirected"
ln -s "$meta" "$scratch/redirected/meta"
if X2C_CACHE_DIR="$scratch/redirected" "$x2c" cache prune \
  --older-than 30d --apply >"$scratch/redirected.out" 2>&1; then exit 1; fi
test -f "$meta/$old/helper"
test -d "$meta/$support"

"$x2c" cache prune --older-than 30d --kind support --apply >"$scratch/apply"
grep -Eq '^Total[[:space:]]+1 ' "$scratch/apply"
test ! -e "$meta/$support"
test -f "$meta/$old/helper"
"$x2c" cache prune --older-than 30d --kind project --apply >>"$scratch/apply"
test ! -e "$meta/$old"
test -d "$meta/$recent/nested"
test -d "$meta/project-unknown"
test -L "$meta/$linked"
test -f "$scratch/target/keep"
test -d "$X2C_CACHE_DIR/scripts/entry"

if [ "$(id -u)" -ne 0 ]; then
  mkdir -p "$meta/$old/protected"
  printf 'keep\n' >"$meta/$old/protected/keep"
  chmod a-w "$meta/$old/protected"
  touch -t 200001010000 "$meta/$old/protected/keep" "$meta/$old/protected" \
    "$meta/$old"
  applied=0
  "$x2c" cache prune --older-than 30d --apply >"$scratch/failure" 2>&1 || \
    applied=$?
  find "$meta" -type d -name protected -exec chmod u+w '{}' ';'
  test "$applied" -ne 0
  test ! -e "$meta/$old"
  set -- "$meta"/.prune-*/"$old"/protected/keep
  test "$#" -eq 1
  test -f "$1"
fi
