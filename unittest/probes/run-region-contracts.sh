#!/bin/sh
# Optional: exercise contract transport and publication of strict batches.
set -eu

root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${X2C:-"$root/builds/0/x2c"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
cd "$tmp"
cat >provider.x <<'EOF'
#pragma once
static Array kept;
void keep(Array values) { kept = values; }
$region.effect(keep, %(summary 0 ((0 static))));
EOF
cat >consumer.x <<'EOF'
#include "provider.x"
void hold(void) { auto { Array values = []; ((keep))(values); } }
EOF
mkdir cold warm serial parallel
"$compiler" translate -q --no-interfaces --out-dir cold provider.x consumer.x 2>cold.log
"$compiler" translate -q --out-dir warm provider.x
"$compiler" translate -q --out-dir warm consumer.x 2>warm.log
"$compiler" translate -q -j1 --out-dir serial consumer.x provider.x 2>serial.log
"$compiler" translate -q -j2 --out-dir parallel provider.x consumer.x 2>parallel.log
grep -q 'when stored into a static' cold.log
for mode in warm serial parallel; do
  cmp cold.log "$mode.log"
  for unit in provider consumer; do
    for ext in c h xi; do cmp "cold/$unit.$ext" "$mode/$unit.$ext"; done
  done
done

for jobs in 1 2; do
  mkdir "strict-$jobs"
  if "$compiler" translate -q --strict-regions -j "$jobs" --out-dir "strict-$jobs" \
      provider.x consumer.x 2>"strict-$jobs.log"; then exit 1; fi
  grep -q 'when stored into a static' "strict-$jobs.log"
  test -z "$(ls -A "strict-$jobs")"
  cp -R cold/. "strict-$jobs/"
  if "$compiler" translate -q --strict-regions -j "$jobs" --out-dir "strict-$jobs" \
      consumer.x provider.x 2>"strict-$jobs.log"; then exit 1; fi
  diff -r cold "strict-$jobs"
done

# Generated source-map records name the final published files.
echo 'int first(void) { return 1; }' >first.x
echo 'int second(void) { return 2; }' >second.x
mkdir mapped
"$compiler" translate -q --source-map --out-dir mapped first.x second.x
cp -R mapped expected
"$compiler" translate -q --source-map --strict-regions --out-dir mapped first.x second.x
diff -r expected mapped

sed 's/((0 static))/()/' provider.x >mismatch.x
mkdir mismatch
if "$compiler" translate -q --strict-regions --out-dir mismatch mismatch.x 2>mismatch.log; then exit 1; fi
grep -q "'keep' exceeds its declared region effect" mismatch.log
test -z "$(ls -A mismatch)"
# A pragma applies only to its own unit. An inactive arm cannot enable it.
cat >pragma.x <<'EOF'
void observe(int *);
void test(void) {
#pragma x2c strict-regions
  int *value = (xmalloc)(sizeof(int));
  (xfree)(value);
  observe(value);
}
EOF
mkdir pragma
if "$compiler" translate -q -j1 --out-dir pragma first.x pragma.x 2>pragma.log; then exit 1; fi
grep -q 'after-free' pragma.log
for ext in c h xi; do
  test -e "pragma/first.$ext"
  test ! -e "pragma/pragma.$ext"
done
sed '/^#pragma/i\
#if 0
/^#pragma/a\
#endif
' pragma.x >inactive.x
for mode in ordinary cpp; do
  flag=
  if [ "$mode" = cpp ]; then flag=--cpp; fi
  "$compiler" translate -q $flag --out-dir pragma inactive.x 2>inactive.log
  grep -q 'warning: after-free' inactive.log
  if grep -q 'strict-regions' pragma/inactive.[ch]; then exit 1; fi
done

# A return sink permits an alias. It does not prove that freeing a call
# result ends the supplied argument. A callback can shadow a declared name.
cat >aliases.x <<'EOF'
int *maybe(int *value) { return NULL; }
$region.effect(maybe, %(summary 0 ((0 return))));
void observe(int *);
void receive(Array);
$region.effect(receive, %(summary 0 ((0 static))));
void use(void (*receive)(Array)) {
  auto { Array values = []; (receive)(values); }
  int *value = xmalloc(sizeof(int));
  xfree(maybe(value));
  observe(value);
  xfree(value);
}
EOF
"$compiler" translate -q --strict-regions --out-dir pragma aliases.x

# Standard packed array converters share the handle. Freeing a converted
# value ends the original handle even if implicit unboxing completes the call.
cat >typed.x <<'EOF'
#include "typed-array.x"
void observe(ArrayInt);
void release_values(void) {
  ArrayInt values = %[1, 2];
  ArrayInt.free(values.var());
  observe(values);
}
EOF
if "$compiler" translate -q --strict-regions --out-dir pragma typed.x 2>typed.log; then exit 1; fi
grep -q "'values' is used after it was freed" typed.log

# Malformed primitive and summary rows fail even during ordinary translation.
for effect in '(free extra)' '(summary 4 ())' '(summary 0 ((0 nowhere)))' \
    '(summary 0 (((element -1) return)))'; do
  printf 'void target(void);\n$region.effect(target, %%%s);\n' "$effect" >invalid.x
  if "$compiler" translate -q --out-dir pragma invalid.x 2>invalid.log; then exit 1; fi
  grep -q 'invalid region effect contract' invalid.log
done
echo 'Region contract transport, provider checks and strict batch outputs passed.'
