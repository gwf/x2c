#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
x2c=builds/0/x2c
tmp=$(mktemp -d "${TMPDIR:-/tmp}/x2c-web-tests.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
$x2c help web | grep -F 'x2c web preview PUBLIC'

# Requested usage is output; usage after invalid arguments is an error.
$x2c web host --help >"$tmp/help" 2>"$tmp/err"
grep -Fq 'x2c web host RELEASE' "$tmp/help"
[ ! -s "$tmp/err" ]
status=0
$x2c web pack one >"$tmp/out" 2>"$tmp/err" || status=$?
[ "$status" = 2 ]
[ ! -s "$tmp/out" ]
cmp "$tmp/help" "$tmp/err"

# A failure in the Node tools is one driver error line.
if command -v node >/dev/null 2>&1; then
  status=0
  $x2c web pack "$tmp/missing" "$tmp/release" 2>"$tmp/err" || status=$?
  [ "$status" = 1 ]
  grep -q '^x2c: error: web: .*no such file or directory' "$tmp/err"
  [ "$(wc -l <"$tmp/err" | tr -d ' ')" = 1 ]
fi
