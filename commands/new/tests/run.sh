#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/../../.." && pwd -P)
X2C="$ROOT/builds/0/x2c"
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/x2c-new-test.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT HUP INT TERM

# A new project runs and passes its test. A second new leaves it intact.
starter="$BUILD/starter/hello"
"$X2C" new -q "$starter"
(cd "$starter" && [ "$("$X2C" run -q -- x2c)" = "Hello, x2c!" ])
[ -f "$starter/tests/main_test.x" ]
(cd "$starter" && "$X2C" test) >"$BUILD/starter/test.out"
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' \
  "$BUILD/starter/test.out"
cp "$starter/x2c.toml" "$BUILD/starter/x2c.toml.before"
set +e
"$X2C" new "$starter" 2>"$BUILD/starter/again.stderr"
starter_status=$?
set -e
[ "$starter_status" = 2 ] || exit 1
grep -Fq "exists and is not an empty directory" "$BUILD/starter/again.stderr"
"$X2C" new "$BUILD/next" 2>"$BUILD/next.stderr"
grep -Fxq "In $BUILD/next, run 'x2c run' and 'x2c test'." \
  "$BUILD/next.stderr"
cmp "$BUILD/starter/x2c.toml.before" "$starter/x2c.toml"

# An empty operand names no directory, and a link names itself.
set +e
(cd "$starter" && "$X2C" new "") 2>"$BUILD/starter/empty.stderr"
empty_status=$?
set -e
[ "$empty_status" = 2 ] || exit 1
grep -Fq "the directory operand is empty" "$BUILD/starter/empty.stderr"
cmp "$BUILD/starter/x2c.toml.before" "$starter/x2c.toml"
mkdir -p "$BUILD/starter/real-name"
ln -s real-name "$BUILD/starter/link-name"
"$X2C" new -q "$BUILD/starter/link-name"
grep -Fxq '[target.link-name]' "$BUILD/starter/real-name/x2c.toml"

# Response files can select new; a word after -- is still expanded once.
printf 'new -q -- "%s"\n' "$BUILD/from-response" >"$BUILD/new.rsp"
"$X2C" "@$BUILD/new.rsp"
[ -f "$BUILD/from-response/x2c.toml" ]
printf '"%s"\n' "$BUILD/operand-response" >"$BUILD/operand.rsp"
"$X2C" new -q -- "@$BUILD/operand.rsp"
[ -f "$BUILD/operand-response/x2c.toml" ]

# Direct invocation keeps @ literal, so it fails name validation, not IO.
status=0
(cd "$BUILD" && "$ROOT/builds/0/libexec/x2c-new" -- @missing) \
  >"$BUILD/direct.out" 2>"$BUILD/direct.err" || status=$?
[ "$status" = 2 ]
grep -q 'not a target name' "$BUILD/direct.err"
