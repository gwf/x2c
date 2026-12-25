#!/usr/bin/env bash
set -euo pipefail

# The project meta helper: a body that crashes, exits, overflows the stack,
# or passes the deadline is reported at its call, the next call runs in a
# new helper, and no helper outlives the translation that started it, with
# one translation worker or eight. No process that compile-time code starts
# outlives the helper either.

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
BUILD="$ROOT/unittest/build/meta-helper"
X2C=${X2C:-"$ROOT/builds/0/x2c"}
export X2C_CACHE_DIR="$BUILD/cache"

rm -rf "$BUILD"
mkdir -p "$BUILD/out" "$BUILD/jobs"
cd "$BUILD"

fail() {
  echo "meta helper probe failure: $1" >&2
  exit 1
}

helpers() {
  pgrep -f "$X2C_CACHE_DIR/meta/project-" || true
}

# A package's runtime definitions can be reached by project meta code too.
# Its native response supplies the same foreign libraries to the host helper.
mkdir -p packages/nativefixture/src packages/nativefixture/builds native
cat >native/value.c <<'EOF'
int fixture_link_value(void) { return 37; }
EOF
cc -c native/value.c -o native/value.o
ar rcs native/libvalue.a native/value.o
printf '%s\n' 'int fixture_native_value(void);' \
  >packages/nativefixture/src/native-value.h
cat >packages/nativefixture/src/nativefixture.x <<'EOF'
typedef Symbol NativeFixture;
#include "native-value.h"
meta int NativeFixture.value(void) => fixture_native_value();
EOF
native_response="$BUILD/packages/nativefixture/builds/nativefixture.native.rsp"
printf '%s\n' '-Dfixture_native_value=fixture_link_value' \
  "$BUILD/native/libvalue.a" >"$native_response"
cat >package-meta.x <<'EOF'
import "nativefixture" with NativeFixture;
int answer(void) => $NativeFixture.value();
EOF
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "package native helper link failed: $(cat package-meta.log)"
grep -q 'return 37;' out/package-meta.c || fail "package native meta result"

# The consumer's ordinary include does not change the package helper.
# When the provider also includes it, the same file becomes a dependency,
# even if the consumer reached it first.
before=$(ls -i "$X2C_CACHE_DIR"/meta/project-*/helper)
echo 'enum { Extra = 5 };' >extra.x
cat >consumer.x <<'EOF'
#include "extra.x"
import "nativefixture" with NativeFixture;
int answer(void) => $NativeFixture.value();
EOF
check_consumer() {
  "$X2C" translate --package-dir packages --out-dir out consumer.x >consumer.log 2>&1 ||
    fail "consumer translation failed: $(cat consumer.log)"
  grep -q "return $1;" out/consumer.c || fail "consumer expected $1"
}
check_consumer 37
[ "$before" = "$(ls -i "$X2C_CACHE_DIR"/meta/project-*/helper)" ] ||
  fail "runtime sibling changed the package helper"
cat >provider.x <<'EOF'
#include "extra.x"
meta int extra(void) => Extra;
EOF
cat >consumer.x <<'EOF'
#include "extra.x"
#include "provider.x"
int answer(void) => $extra();
EOF
check_consumer 5
echo 'enum { Extra = 7 };' >extra.x
check_consumer 7

cat >native/other.c <<'EOF'
int fixture_link_value(void) { return 73; }
EOF
cc -c native/other.c -o native/other.o
ar rcs native/libother.a native/other.o
printf '%s\n' '-Dfixture_native_value=fixture_link_value' \
  "$BUILD/native/libother.a" >"$native_response"
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "changed package response failed: $(cat package-meta.log)"
grep -q 'return 73;' out/package-meta.c || fail "package response kept stale helper"
cat >native/other.c <<'EOF'
int fixture_link_value(void) { return 91; }
EOF
cc -c native/other.c -o native/other.o
ar rcs native/libother.a native/other.o
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "changed native archive failed: $(cat package-meta.log)"
grep -q 'return 91;' out/package-meta.c || fail "native archive kept stale helper"

# Search-name libraries resolve against explicit `-L` directories and
# `LIBRARY_PATH`: warm runs keep the helper binary inode unchanged (even with
# unresolved system `-lm`), while rebuilding `libother.a` or adding an earlier
# `-L` candidate invalidates and relinks it.
mkdir -p native-override
printf '%s\n' '-Dfixture_native_value=fixture_link_value' \
  "-L$BUILD/native-override" "-L$BUILD/native" '-lother' '-lm' \
  >"$native_response"
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "search-name native link failed: $(cat package-meta.log)"
grep -q 'return 91;' out/package-meta.c || fail "search-name native meta result"
before_search=$(ls -i "$X2C_CACHE_DIR"/meta/project-*/helper | sort | tr '\n' ' ')
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "warm search-name native link failed: $(cat package-meta.log)"
after_warm=$(ls -i "$X2C_CACHE_DIR"/meta/project-*/helper | sort | tr '\n' ' ')
[ "$after_warm" = "$before_search" ] ||
  fail "warm -L/-l helper relinked unnecessarily: $before_search -> $after_warm"
cat >native/other.c <<'EOF'
int fixture_link_value(void) { return 113; }
EOF
cc -c native/other.c -o native/other.o
ar rcs native/libother.a native/other.o
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "changed search-name archive failed: $(cat package-meta.log)"
grep -q 'return 113;' out/package-meta.c || fail "search-name archive kept stale helper"
after_rebuild=$(ls -i "$X2C_CACHE_DIR"/meta/project-*/helper | sort | tr '\n' ' ')
[ "$after_rebuild" != "$before_search" ] ||
  fail "rebuilt libother.a did not invalidate helper"
cat >native-override/override.c <<'EOF'
int fixture_link_value(void) { return 131; }
EOF
cc -c native-override/override.c -o native-override/override.o
ar rcs native-override/libother.a native-override/override.o
"$X2C" translate --package-dir packages --out-dir out package-meta.x >package-meta.log 2>&1 ||
  fail "override search-name archive failed: $(cat package-meta.log)"
grep -q 'return 131;' out/package-meta.c ||
  fail "earlier -L candidate did not invalidate absent search fact"

cat > calls.x <<'EOF'
#include <stdlib.h>

meta int boom(int x) {
  volatile int *p = (volatile int *) (long) (x - 1);
  *p = x;
  return x;
}

meta int bye(int x) {
  exit(x);
  return x;
}

meta int deep(int x) {
  volatile char buf[4096];
  buf[0] = (char) x;
  return deep(x + 1) + buf[0];
}

meta int spin(int x) {
  if (getenv("META_HELPER_SPIN")) for (;;) x++;
  return x;
}

meta int twice(int x) => x * 2;
EOF

cat > crash.x <<'EOF'
#include <stdlib.h>
#include "calls.x"

int a = $boom(1);
int b = $twice(1);
int c = $bye(3);
int d = $twice(2);
int e = $deep(0);
int f = $twice(3);
EOF

status=0
"$X2C" translate --out-dir out crash.x >crash.out 2>&1 || status=$?
[ "$status" -ne 0 ] || fail "crashing calls translated"
grep -q "crash.x:4:9: macro: this meta call stopped" crash.out ||
  fail "crash not reported"
grep -q "reason: the body exited with status 3" crash.out ||
  fail "exit not reported"
grep -q "crash.x:8:9: macro: this meta call stopped" crash.out ||
  fail "stack overflow not reported"
for line in 5 7 9; do
  if grep -q "crash.x:$line:" crash.out; then
    fail "call after a helper ended failed on line $line"
  fi
done
[ -z "$(helpers)" ] || fail "helper left running after a failed translation"

# A deadline also covers starting the helper, and a new helper's first
# start can take seconds on a loaded host. So the unit is translated first
# with the default limit, where spin returns at once, and then with a short
# limit, where it loops and the helper has already run.
cat > slow.x <<'EOF'
#include <stdlib.h>
#include "calls.x"

int g = $spin(0);
int h = $twice(4);
EOF
"$X2C" translate --out-dir out slow.x >slow.out 2>&1 ||
  fail "helper build for the timeout probe failed: $(cat slow.out)"
META_HELPER_SPIN=1 X2C_META_TIMEOUT=2 "$X2C" translate --out-dir out slow.x \
  >slow.out 2>&1 || true
grep -q "slow.x:4:9: macro: this meta call ran longer than 2 s" slow.out ||
  fail "timeout not reported"
if grep -q "slow.x:5:" slow.out; then
  fail "call after a timeout failed"
fi
[ -z "$(helpers)" ] || fail "helper left running after a timeout"

# A job that a call starts ends with the call, and one that a unit's
# `meta static` initializer starts ends by the next unit's reset. Whatever
# compile-time code leaves running ends with the helper, whether it quits,
# crashes, passes the deadline, or loses the translation that started it.
# Each job records its pid in jobs.pids.
export META_HELPER_JOBS="$BUILD/jobs.pids" META_HELPER_UNIT="$BUILD/unit.pid"
mkdir -p units
for unit in a b; do
  cat > "units/$unit.x" <<'EOF'
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include "process.x"

meta static long started(void) {
  Job job = List.job(%(sleep 30));
  job.start();
  FILE *out = fopen(getenv("META_HELPER_JOBS"), "a");
  fprintf(out, "%ld\n", job.pids[0]);
  fclose(out);
  return job.pids[0];
}

meta static long unit_job = started();

/* Whether the job that the last unit's initializer started has ended;
   this unit's takes its place. */
meta static int last_ended(void) {
  long last = 0;
  FILE *in = fopen(getenv("META_HELPER_UNIT"), "r");
  if (in) {
    if (fscanf(in, "%ld", &last) != 1) last = 0;
    fclose(in);
  }
  FILE *out = fopen(getenv("META_HELPER_UNIT"), "w");
  fprintf(out, "%ld\n", unit_job);
  fclose(out);
  return last > 0 && kill((pid_t) last, 0) == -1 && errno == ESRCH;
}

meta static int run(int x) {
  started();
  if (getenv("META_HELPER_CRASH")) {
    volatile int *p = (volatile int *) (long) (x - 1);
    *p = x;
  }
  if (getenv("META_HELPER_SPIN")) for (;;) x++;
  return x;
}

int ended = $last_ended();
int ran = $run(1);
EOF
done

# Whether every job in jobs.pids has ended, allowing three seconds for a
# killed one to be reaped. Jobs still running are killed.
jobs_ended() {
  local pid alive
  [ -s jobs.pids ] || return 1
  for _ in $(seq 30); do
    alive=
    while read -r pid; do
      if kill -0 "$pid" 2>/dev/null; then alive=$pid; fi
    done <jobs.pids
    [ -z "$alive" ] && return 0
    sleep 0.1
  done
  xargs kill -KILL <jobs.pids 2>/dev/null || true
  return 1
}

: >jobs.pids
rm -f unit.pid
"$X2C" translate -j 1 --out-dir out units/a.x units/b.x >units.out 2>&1 ||
  fail "job units did not translate: $(cat units.out)"
grep -q "int ended = 1;" out/b.c ||
  fail "an initializer's job outlived the next unit's reset"
jobs_ended || fail "a job outlived its translation"

: >jobs.pids
META_HELPER_CRASH=1 X2C_META_TIMEOUT=20 "$X2C" translate --out-dir out \
  units/a.x >units.out 2>&1 || true
grep -q "units/a.x:.*: macro: this meta call stopped" units.out ||
  fail "crash with a job running not reported: $(cat units.out)"
jobs_ended || fail "a job outlived a crashed helper"

: >jobs.pids
META_HELPER_SPIN=1 X2C_META_TIMEOUT=2 "$X2C" translate --out-dir out \
  units/a.x >units.out 2>&1 || true
grep -q "units/a.x:.*: macro: this meta call ran longer than 2 s" \
  units.out || fail "timeout with a job running not reported"
jobs_ended || fail "a job outlived a helper past its deadline"

# The helper leads its own process group, which a signal to the
# translation's group does not reach, so it ends itself and its jobs when
# the translation that started it is killed.
: >jobs.pids
META_HELPER_SPIN=1 X2C_META_TIMEOUT=0 "$X2C" translate --out-dir out \
  units/a.x >units.out 2>&1 &
translation=$!
for _ in $(seq 100); do
  (($(wc -l <jobs.pids) >= 3)) && break
  sleep 0.1
done
kill -KILL "$translation"
wait "$translation" 2>/dev/null || true
jobs_ended || fail "a job outlived a killed translation"
for _ in $(seq 30); do
  [ -z "$(helpers)" ] && break
  sleep 0.1
done
[ -z "$(helpers)" ] || fail "helper left running after a killed translation"

for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  printf '#include <stdio.h>\n#include "../calls.x"\n' >"jobs/u$i.x"
  printf 'int v%d(void) { return $twice(%d); }\n' "$i" "$i" >>"jobs/u$i.x"
done
"$X2C" translate -j 8 --out-dir out jobs/u*.x >jobs.out 2>&1 ||
  fail "parallel translation failed: $(cat jobs.out)"
grep -q "return 24;" out/u12.c || fail "parallel result missing"
[ -z "$(helpers)" ] || fail "helper left running after -j 8"

# An input whose own group does not compile falls back to the group of its
# included providers alone.
cat > clash.x <<'EOF'
#include <stdio.h>
#include "calls.x"
static int List_len(int a) { return a; }
int v = $twice(3) + List_len(0);
EOF
"$X2C" translate --out-dir out clash.x >clash.out 2>&1 ||
  fail "an input's failing group did not fall back: $(cat clash.out)"
grep -q "v = 6 + List_len(0)" out/clash.c || fail "fallback result missing"

# A helper that cannot start is reported at the call. The first
# translation builds the helper, so the second, limited to one process,
# forks only to start it. The limit does not apply to root.
if [ "$(id -u)" != 0 ]; then
  cat > nofork.x <<'EOF'
#include <stdlib.h>
#include "calls.x"
int b = $twice(1);
EOF
  "$X2C" translate --out-dir out nofork.x >nofork.out 2>&1 ||
    fail "helper build for the fork probe failed: $(cat nofork.out)"
  (ulimit -u 1; exec "$X2C" translate --out-dir out nofork.x) \
    >nofork.out 2>&1 || true
  grep -q "reason: the compile-time helper did not start" nofork.out ||
    fail "helper that did not start not reported: $(cat nofork.out)"
fi

# A group that does not compile leaves the symbols another group calls
# undefined; the call reports that group's C failure, not only the link.
cat >failing-meta.x <<'EOF'
#pragma once
#include "x2c.x"
#include "meta.x"
meta int failing_twice(int n) {
  _Static_assert(0, "the failing group");
  return n * 2;
}
EOF
cat >failing-caller.x <<'EOF'
#include "failing-meta.x"
meta int quadruple(int n) => failing_twice(n) * 2;
int value = $quadruple(3);
EOF
if "$X2C" translate --out-dir out failing-caller.x >failing.out 2>&1; then
  fail "a group that does not compile translated"
fi
grep -q "static assertion failed: the failing group" failing.out ||
  fail "group compile failure hidden behind the link: $(cat failing.out)"

echo "meta helper probes passed"
