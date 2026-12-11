#!/bin/sh
# Exercise discovery, build failures, options, and parallel output.
set -eu
ROOT=$(cd "$(dirname "$0")/../../.." && pwd -P)
X2C="$ROOT/builds/0/x2c"
TOOL="$ROOT/builds/0/libexec/x2c-test"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/x2c-test-command.XXXXXX")
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
mkdir -p "$WORK/project/tests/deep" "$WORK/project/.x2c-build/tests" \
  "$WORK/project/include" "$WORK/project/packages" "$WORK/project/src" \
  "$WORK/empty"
cat >"$WORK/project/x2c.toml" <<'MANIFEST'
[target.app]
sources = ["src/main.x"]
include-dirs = ["include"]
package-dirs = ["packages"]
link-flags = ["-Wl,-rpath,/tmp", "-pthread"]
MANIFEST
printf 'int main(void) => 0;\n' >"$WORK/project/src/main.x"
printf 'int test_value(void) => 42;\n' >"$WORK/project/include/value.x"
cat >"$WORK/project/a_test.x" <<'PASS'
#include "test.x"
#include "value.x"
$test()
static void passing(void) { $expect_eq(test_value(), 42); }
int main(int argc, char **argv) {
  defer puts("cleanup complete");
  return Test.main(argc, argv);
}
PASS
cat >"$WORK/project/tests/deep/b.x" <<'FAIL'
#include "test.x"
$test()
static void failing(void) { $expect_eq(1, 2); }
int main(int argc, char **argv) {
  defer puts("cleanup complete");
  return Test.main(argc, argv);
}
FAIL
# Generated build sources and ordinary non-test files are not discovered.
printf 'this is not source\n' >"$WORK/project/.x2c-build/tests/ignored_test.x"
printf 'this is not source\n' >"$WORK/project/ordinary.x"
run() {
  status=0
  (cd "$WORK/project" && "$TOOL" "$@") >"$WORK/out" 2>&1 || status=$?
}
run -j 2
[ "$status" = 1 ]
grep -Fxq 'files: 1 passed, 1 failed; tests: 1 passed, 1 failed' "$WORK/out"
# Each file's results follow its name; locations are relative to the
# working directory.
[ "$(sed -n '1,2p' "$WORK/out")" = "$(printf 'Testing a_test.x\nok passing')" ]
grep -Fxq 'Testing tests/deep/b.x' "$WORK/out"
grep -q '^FAIL failing (tests/deep/b.x:' "$WORK/out"
# Filters ignore unmatched files and select across the complete run.
run -j 2 --filter pass
[ "$status" = 0 ]
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' "$WORK/out"
! grep -q '^0 passed' "$WORK/out"
run -j 2 --filter absent
[ "$status" = 2 ]
grep -Fxq 'files: 0 passed, 0 failed; tests: 0 passed, 0 failed' "$WORK/out"
run -j 2 --filter pass --list
[ "$status" = 0 ]
grep -Fxq passing "$WORK/out"
! grep -Fxq failing "$WORK/out"
run -j 2 --filter absent --list
[ "$status" = 2 ]
run -j 2 --filter pass --quiet
[ "$status" = 0 ]
! grep -q '^ok ' "$WORK/out"
run -j 2 --filter fail
[ "$status" = 1 ]
grep -Fxq 'files: 0 passed, 1 failed; tests: 0 passed, 1 failed' "$WORK/out"
run tests/deep --list
[ "$status" = 0 ]
grep -Fxq failing "$WORK/out"
# A fast completion replenishes its slot while reports stay in discovery order.
mkdir -p "$WORK/scheduling"
cat >"$WORK/scheduling/a_schedule_test.x" <<FIRST
#include "path.x"
int main(void) {
  Path marker = "$WORK/scheduling/marker";
  for (int i = 0; i < 3000; i++) {
    if (marker.read_text() == "third") {
      puts("first reported");
      return 0;
    }
    usleep(1000);
  }
  puts("first blocked third");
  return 1;
}
FIRST
printf '#include "x2c.x"\nint main(void) { puts("second reported"); return 0; }\n' \
  >"$WORK/scheduling/b_schedule_test.x"
cat >"$WORK/scheduling/c_schedule_test.x" <<THIRD
#include "path.x"
int main(void) {
  Path marker = "$WORK/scheduling/marker";
  marker.write_text("third");
  puts("third reported");
  return 0;
}
THIRD
printf third >"$WORK/scheduling/marker"
run "$WORK/scheduling"
[ "$status" = 0 ]
printf waiting >"$WORK/scheduling/marker"
run -j 2 "$WORK/scheduling"
[ "$status" = 0 ]
printf 'first reported\nsecond reported\nthird reported\nfiles: 3 passed, 0 failed; tests: 0 passed, 0 failed\n' \
  >"$WORK/scheduling/expected"
grep -v '^Testing ' "$WORK/out" | cmp "$WORK/scheduling/expected" -
# The command recognizes both filename patterns and deduplicates operands.
cp "$WORK/project/a_test.x" "$WORK/project/test_copy.x"
run a_test.x test_copy.x a_test.x --quiet
[ "$status" = 0 ]
grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/out"
! grep -q '^ok ' "$WORK/out"
mkdir -p "$WORK/project/tests/same"
cp "$WORK/project/a_test.x" "$WORK/project/tests/same/a_test.x"
run -j 2 a_test.x tests/same/a_test.x
[ "$status" = 0 ]
grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/out"
[ "$(find "$WORK/project/.x2c-build/tests/scripts" -maxdepth 1 -type d -name 'a_test-*' | wc -l | tr -d ' ')" = 2 ]
run a_test.x --filter absent --filter pass --list
[ "$status" = 0 ]
grep -Fxq passing "$WORK/out"
! grep -q '^ok ' "$WORK/out"
run a_test.x --filter absent
[ "$status" = 2 ]
run a_test.x --filter --list
[ "$status" = 2 ]
# A skipped test still matches; unrelated child exit 2 remains a failure.
cat >"$WORK/project/skip_test.x" <<'SKIP'
#include "test.x"
$test()
static void optional(void) { Test.skip("not available"); }
$test.main();
SKIP
run a_test.x skip_test.x --filter optional
[ "$status" = 0 ]
grep -Fxq 'files: 1 passed, 0 failed; tests: 0 passed, 0 failed' "$WORK/out"
grep -Fq 'skip optional:' "$WORK/out"
cat >"$WORK/project/invalid_test.x" <<'INVALID'
#include "x2c.x"
int main(void) { fputs("invalid option\n", stderr); return 2; }
INVALID
run a_test.x invalid_test.x --filter absent
[ "$status" = 1 ]
grep -Fxq 'invalid option' "$WORK/out"
grep -Fxq 'files: 0 passed, 1 failed; tests: 0 passed, 0 failed' "$WORK/out"
run a_test.x invalid_test.x --filter absent --list
[ "$status" = 1 ]
grep -Fxq 'invalid option' "$WORK/out"
# Startup output must not turn an unmatched --list result into a failed file.
cat >"$WORK/project/notice_test.x" <<'NOTICE'
#include "test.x"
$test()
static void notice(void) { $expect(1); }
int main(int argc, char **argv) {
  puts("startup notice");
  return Test.main(argc, argv);
}
NOTICE
run a_test.x notice_test.x --filter pass --list
[ "$status" = 0 ]
grep -Fxq passing "$WORK/out"
! grep -q 'startup notice' "$WORK/out"
run a_test.x notice_test.x --filter absent --list
[ "$status" = 2 ]
grep -Fxq 'files: 0 passed, 0 failed; tests: 0 passed, 0 failed' "$WORK/out"
! grep -q 'startup notice' "$WORK/out"
# Build errors count as failed files and do not stop other files.
printf 'this is not source\n' >"$WORK/project/broken_test.x"
run -j 2 a_test.x broken_test.x
[ "$status" = 1 ]
grep -Fxq 'files: 1 passed, 1 failed; tests: 1 passed, 0 failed' "$WORK/out"
run -j 2 a_test.x broken_test.x --filter absent
[ "$status" = 1 ]
grep -Fxq 'files: 0 passed, 1 failed; tests: 0 passed, 0 failed' "$WORK/out"
# Native build failures retain their diagnostics after the failed Job is read.
printf '#error "native-build-diagnostic %s"\n' \
  'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' \
  >"$WORK/project/include/failing.h"
cat >"$WORK/project/native_test.x" <<NATIVE
#include "$WORK/project/include/failing.h"
int main(void) => 0;
NATIVE
run native_test.x
[ "$status" = 1 ]
grep -Fq 'native-build-diagnostic' "$WORK/out"
grep -Fxq 'files: 0 passed, 1 failed; tests: 0 passed, 0 failed' "$WORK/out"
# A target's include directories reach the C compiler as well as x2c.
printf 'static inline int native_value(void) { return 42; }\n' \
  >"$WORK/project/include/native-value.h"
cat >"$WORK/project/native_header_check.x" <<'HEADER'
#include "test.x"
#include "native-value.h"
$test()
static void native_header(void) { $expect_eq(native_value(), 42); }
$test.main();
HEADER
run native_header_check.x
[ "$status" = 0 ]
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' "$WORK/out"
run "$WORK/empty"
[ "$status" = 2 ]
grep -Fq 'test: no test files found in ' "$WORK/out"
for jobs in 0 -1 nope ''; do
  run -j "$jobs"
  [ "$status" = 2 ]
done
(cd "$WORK/empty" && "$TOOL" --manifest-path "$WORK/project/x2c.toml" \
  --target app "$WORK/project/a_test.x") >"$WORK/explicit-manifest"
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' \
  "$WORK/explicit-manifest"
# Profile defines reach both translation and native compilation.
cat >>"$WORK/project/x2c.toml" <<'PROFILE'
[target.app.profile.checked]
defines = ["PROFILE_VALUE=42"]
c-flags = ["-Wall"]
PROFILE
cat >"$WORK/project/profile_check.x" <<'PROFILE_SOURCE'
#include "x2c.x"
int main(void) { return PROFILE_VALUE != 42; }
PROFILE_SOURCE
run --profile checked profile_check.x
if [ "$status" != 0 ]; then cat "$WORK/out"; exit 1; fi
grep -Fxq 'files: 1 passed, 0 failed; tests: 0 passed, 0 failed' "$WORK/out"
run --unknown
[ "$status" = 2 ]
grep -Fq "unknown option '--unknown'" "$WORK/out"
run --manifest "$WORK/project/x2c.toml"
[ "$status" = 2 ]
# Tests also belong to library projects; selecting settings does not run a target.
cat >"$WORK/project/x2c.toml" <<'LIBRARY'
[target.app]
kind = "static-library"
sources = ["src/main.x"]
include-dirs = ["include"]
LIBRARY
run a_test.x
[ "$status" = 0 ]
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' "$WORK/out"
# Discovery ignores ancestor/root names; explicit tests directories still work.
mkdir -p "$WORK/ordinary-project/src" "$WORK/ordinary-project/tests/deep"
printf '[target.app]\nsources = ["src/main.x"]\n' \
  >"$WORK/ordinary-project/x2c.toml"
printf '#include "x2c.x"\nint main(void) { puts("APP RAN"); return 0; }\n' \
  >"$WORK/ordinary-project/src/main.x"
cat >"$WORK/ordinary-project/basic_test.x" <<'BASIC'
#include "test.x"
$test()
static void basic(void) { $expect(1); }
$test.main();
BASIC
cp "$WORK/ordinary-project/basic_test.x" "$WORK/ordinary-project/tests/deep/plain.x"
mkdir -p "$WORK/ancestor/tests" "$WORK/root-name" "$WORK/cache/.x2c-build"
cp -R "$WORK/ordinary-project" "$WORK/ancestor/tests/nested-project"
cp -R "$WORK/ordinary-project" "$WORK/root-name/tests"
cp -R "$WORK/ordinary-project" "$WORK/cache/.x2c-build/nested-project"
for project in ordinary-project ancestor/tests/nested-project root-name/tests \
    cache/.x2c-build/nested-project; do
  "$TOOL" --manifest-path "$WORK/$project/x2c.toml" >"$WORK/discovery"
  grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/discovery"
  ! grep -q 'APP RAN' "$WORK/discovery"
  "$TOOL" --manifest-path "$WORK/$project/x2c.toml" "$WORK/$project" >"$WORK/discovery"
  grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/discovery"
  ! grep -q 'APP RAN' "$WORK/discovery"
  (cd "$WORK/$project" && "$TOOL" .) >"$WORK/discovery"
  grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/discovery"
  ! grep -q 'APP RAN' "$WORK/discovery"
done
run "$WORK/ordinary-project/tests"
[ "$status" = 0 ]
grep -Fxq 'files: 1 passed, 0 failed; tests: 1 passed, 0 failed' "$WORK/out"
run "$WORK/ancestor/tests/nested-project"
[ "$status" = 0 ]
grep -Fxq 'files: 2 passed, 0 failed; tests: 2 passed, 0 failed' "$WORK/out"
# A discovered layout test loads the native module its target builds.
mkdir -p "$WORK/modules"
cat >"$WORK/modules/x2c.toml" <<'MANIFEST'
[project]
default-target = "app"
[target.app]
sources = ["main.x"]
native-modules = ["helpers"]
[target.helpers]
kind = "meta-module"
sources = ["helpers.x"]
MANIFEST
printf 'int main(void) => 0;\n' >"$WORK/modules/main.x"
printf 'meta int triple(int);\nint triple(int n) => 3 * n;\n' >"$WORK/modules/helpers.x"
cat >"$WORK/modules/native_test.xp" <<'LAYOUT'
#include "test.x"
meta int triple(int)
meta static int twelve(void) => triple(4)
$test() static void native_result(void):
  $expect_eq($twelve(), 12)
$test.main()
LAYOUT
(cd "$WORK/modules" && "$TOOL") >"$WORK/native-module"
grep -Fxq 'ok native_result' "$WORK/native-module"
"$TOOL" --help >"$WORK/help"
grep -q 'x2c test' "$WORK/help"
# The normal dispatcher routes to the same command and help.
"$X2C" test --help >"$WORK/dispatched-help"
cmp "$WORK/help" "$WORK/dispatched-help"
echo 'test command smoke tests passed'
