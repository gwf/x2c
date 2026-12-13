#!/usr/bin/env bash
set -euo pipefail

# Regression probes for the raw symbol collection cache (src/collect/):
# warm replay -- in-process or through a unit's .xi interface -- must be
# byte-identical to a cold walk, stale interfaces must be rejected, and
# unreadable includes must fail loudly.  Each case pins a bug found and
# fixed in the 2026-07 milestone review.

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BUILD="$ROOT/unittest/build/header-cache"
X2C=${X2C:-"$ROOT/builds/0/x2c"}

rm -rf "$BUILD"
mkdir -p "$BUILD"

fail() {
  echo "header cache probe failure: $1" >&2
  exit 1
}

copy_runtime_sources() {
  local destination=$1 source
  cp "$ROOT"/lib/*.x "$destination"
  for source in "$ROOT"/lib/*; do
    [[ -d "$source" ]] && cp -R "$source" "$destination"
  done
  for source in "$ROOT"/lib/*.xlisp; do
    [[ -e "$source" ]] && cp "$source" "$destination"
  done
  return 0
}

# Scratch headers: hdr.x declares Foo then re-declares it via bar.x, so
# the winning definition pins merge order; anon.x consumes shallow-parse
# gensyms through anonymous aggregates.
mkdir -p "$BUILD/src"
cat >"$BUILD/src/bar.x" <<'EOF'
typedef List Foo;
#define CACHE_SCALE 3
EOF
cat >"$BUILD/src/hdr.x" <<'EOF'
typedef String Foo;
typedef List CacheSelfBase;
typedef CacheSelfBase CacheSelfLeaf;
typedef struct CacheDelegatePart { int value; } CacheDelegatePart;
typedef struct CacheDelegateOwner {
  delegate CacheDelegatePart part;
} CacheDelegateOwner;
Self CacheSelfBase.rest(Self value);
int CacheDelegatePart.read(CacheDelegatePart value);
#include "bar.x"
#define CACHE_SCALED(x) ((x) * CACHE_SCALE)
EOF
cat >"$BUILD/src/anon.x" <<'EOF'
typedef struct { int first; } AnonFirst;
typedef struct { int second; } AnonSecond;
EOF
cat >"$BUILD/src/unit.x" <<'EOF'
#include "hdr.x"
#include "anon.x"
int cache_external(int value);
int cache_call_external(int value) { return cache_external(value); }
macro Stmt $cache_add(Expr $target, Expr $amount) {
  int temporary = $amount;
  $target += temporary;
}
int probe_use(Foo x, AnonFirst a) {
  int result = x.len() + a.first;
  $cache_add(result, 0);
  return result;
}
String CacheSelfLeaf.only(CacheSelfLeaf value) {
  return value.car().str();
}
int CacheDelegatePart.read(CacheDelegatePart value) {
  return value.value;
}
int probe_delegate(CacheDelegateOwner value) {
  return value.read();
}
String probe_self(CacheSelfLeaf value) {
  return value.rest().only();
}
int probe_macro(int value) { return CACHE_SCALED(value); }
EOF
cp "$BUILD/src/unit.x" "$BUILD/src/twin.x"

# Cases 1 and 2: merge order and gensym accounting.  A duplicated
# symbol and a gensym-consuming header must translate identically
# whether the walk is cold (batch-first, solo) or warm in-process
# (batch-second).
mkdir -p "$BUILD/batch" "$BUILD/solo"
"$X2C" translate --out-dir "$BUILD/batch" "$BUILD/src/twin.x" "$BUILD/src/unit.x"
"$X2C" translate --out-dir "$BUILD/solo" "$BUILD/src/unit.x"
"$X2C" translate --out-dir "$BUILD/solo" "$BUILD/src/twin.x"
cmp -s "$BUILD/batch/unit.c" "$BUILD/solo/unit.c" ||
  fail "warm in-process replay diverged from cold compile"
cmp -s "$BUILD/batch/twin.c" "$BUILD/solo/twin.c" ||
  fail "batch-first translation diverged from cold compile"
grep -q "List_len" "$BUILD/solo/unit.c" ||
  fail "cold walk resolved Foo to the wrong declaration"
grep -q '^int cache_external(int value);' "$BUILD/solo/unit.h" ||
  fail "public function declaration is missing from the generated header"
# The source consumes its own declaration independently of the header.
[ "$(grep -c '^int cache_external(int value);' "$BUILD/solo/unit.c")" = 1 ] ||
  fail "source must retain exactly one explicit function declaration"

# Translating an owner replaces its artifact entry with collected source.
# Its generated protocol callables must survive that replacement for later
# consumers, just as they do when loaded directly from the artifact.
cat >"$BUILD/src/array-consumer.x" <<'EOF'
#include "array/array.x"
void release(Array items) { items.free(); }
size_t count(Array items) { return items.len(); }
EOF
mkdir -p "$BUILD/owner-batch" "$BUILD/owner-parallel"
"$X2C" translate --out-dir "$BUILD/solo" "$BUILD/src/array-consumer.x"
"$X2C" translate --out-dir "$BUILD/owner-batch" \
  "$ROOT/lib/array/array.x" "$BUILD/src/array-consumer.x"
"$X2C" translate -j 2 --out-dir "$BUILD/owner-parallel" \
  "$ROOT/lib/array/array.x" "$BUILD/src/array-consumer.x"
for extension in c h; do
  for mode in owner-batch owner-parallel; do
    cmp -s "$BUILD/solo/array-consumer.$extension" \
      "$BUILD/$mode/array-consumer.$extension" ||
      fail "generated callable declarations changed under $mode"
  done
done

# Region warnings do not depend on input order, workers, or interfaces left
# by an earlier translation. Summaries stay inside a unit, so the store
# into region-keep.x's static is silent and the local one always warns.
cat >"$BUILD/src/region-keep.x" <<'EOF'
typedef struct RegionNode { struct RegionNode *next; } *RegionNode;
static RegionNode region_stash;
void region_keep(RegionNode n) { region_stash = n; }
EOF
cat >"$BUILD/src/region-use.x" <<'EOF'
#include "region-keep.x"
static RegionNode local_stash;
static void _local_keep(RegionNode n) { local_stash = n; }
void region_use(void) {
  auto {
    RegionNode n = xcalloc(1, sizeof(struct RegionNode));
    region_keep(n);
    _local_keep(n);
  }
}
EOF
region_warnings() {
  local out="$BUILD/regions-$1"
  shift
  mkdir -p "$out"
  "$X2C" translate --out-dir "$out" "$@" >"$out/diagnostics" 2>&1 ||
    fail "region translation failed: $(cat "$out/diagnostics")"
  grep ': region: ' "$out/diagnostics" || true
}
region_expected=$(region_warnings solo "$BUILD/src/region-use.x")
[[ $(grep -c '' <<<"$region_expected") == 1 &&
  $region_expected == *region-use.x:8:* ]] ||
  fail "unexpected region warnings: $region_expected"
region_warnings solo "$BUILD/src/region-keep.x" >/dev/null
for run in "solo $BUILD/src/region-use.x" \
  "keep-use -j1 $BUILD/src/region-keep.x $BUILD/src/region-use.x" \
  "use-keep -j1 $BUILD/src/region-use.x $BUILD/src/region-keep.x" \
  "parallel-keep-use -j4 $BUILD/src/region-keep.x $BUILD/src/region-use.x" \
  "parallel-use-keep -j4 $BUILD/src/region-use.x $BUILD/src/region-keep.x"
do
  # shellcheck disable=SC2086
  [[ $(region_warnings $run) == "$region_expected" ]] ||
    fail "region warnings changed under: $run"
done

# Fake home: interface paths are home-relative, so the probe gets its own
# home with the real compiler, runtime sources, and syntax prelude copied
# in.  Home discovery climbs from the binary looking for include/ and
# etc/compiler-prelude.x; the stage directory holds no interfaces, so every
# prelude here is walked cold from lib/x2c.x.
FAKE="$BUILD/fake-root"
mkdir -p "$FAKE/src" "$FAKE/include" "$FAKE/lib" "$FAKE/etc" \
  "$FAKE/builds/0"
cp "$X2C" "$FAKE/builds/0/x2c"
cp "$ROOT/etc/"*.xlisp "$ROOT/etc/"*.x "$FAKE/etc/"
# Staging a meta group compiles it against the runtime headers.
cp -RL "$ROOT/include/." "$FAKE/include/"
copy_runtime_sources "$FAKE/lib/"
mkdir -p "$FAKE/src"
mkdir -p "$FAKE/src/components"
cp "$ROOT"/src/components/*.x "$FAKE/src/components"/
cp "$ROOT"/src/grammar.x "$FAKE/src/"
cp "$BUILD/src/bar.x" "$BUILD/src/hdr.x" "$BUILD/src/anon.x" \
  "$BUILD/src/unit.x" "$FAKE/src/"

# Case 3: interface replay and staleness.  Headers translated as units
# leave their .xi in the output directory; a later unit including them must
# reproduce the cold bytes from those interfaces; tampered interfaces must
# change the outcome (proving replay is live) until another compiler build
# rejects them by identity or a header's own edit invalidates them through
# its content hash; an unreadable interface form is ignored.
mkdir -p "$FAKE/cold" "$FAKE/warm" "$FAKE/tampered" "$FAKE/rejected" \
  "$FAKE/v1" "$FAKE/foreign"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir cold src/unit.x)
for out in warm tampered rejected v1; do
  (cd "$FAKE" && ./builds/0/x2c translate --out-dir "$out" \
    src/bar.x src/hdr.x)
done
grep -Eq '^\(interface 8 "[0-9a-f]{16}" "src/hdr.x"' "$FAKE/warm/hdr.xi" ||
  fail "interface is missing the scratch header entry"
grep -q '(self "CacheSelfBase_rest")' "$FAKE/warm/hdr.xi" ||
  fail "interface is missing receiver-relative method metadata"
grep -q 'struct "CacheDelegateOwner" delegate "part"' "$FAKE/warm/hdr.xi" ||
  fail "interface is missing delegate field metadata"
grep -q '"src/bar.x"' "$FAKE/warm/hdr.xi" ||
  fail "interface is missing its include placeholder"
grep -Fq '(cpp "#define CACHE_SCALED(x) ((x) * CACHE_SCALE)"' \
  "$FAKE/warm/hdr.xi" ||
  fail "interface is missing its source-ordered macro definition"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir warm src/unit.x)
cmp -s "$FAKE/cold/unit.c" "$FAKE/warm/unit.c" ||
  fail "interface replay diverged from cold compile"
grep -Eq 'int _[0-9]+ = 0;' "$FAKE/cold/unit.c" ||
  fail "macro name stability probe emitted no generated name"
grep -q "CacheSelfLeaf_only(CacheSelfBase_rest(value))" \
  "$FAKE/cold/unit.c" ||
  fail "interface replay lost the original receiver typedef"
grep -q "CacheDelegatePart_read(value.part)" \
  "$FAKE/cold/unit.c" ||
  fail "interface replay lost delegate field lookup"
grep -Fq 'return CACHE_SCALED(value);' "$FAKE/cold/unit.c" ||
  fail "default translation expanded an included C macro"

# Existing C may request expansion. Mode changes must reject incompatible
# declaration interfaces instead of reusing a previous mode's parsed rows.
mkdir -p "$FAKE/cpp-cold" "$FAKE/cpp-warm" "$FAKE/cpp-disabled"
(cd "$FAKE" && ./builds/0/x2c translate --cpp --out-dir cpp-cold src/unit.x)
(cd "$FAKE" && ./builds/0/x2c translate --cpp --out-dir cpp-warm \
  src/bar.x src/hdr.x)
(cd "$FAKE" && ./builds/0/x2c translate --cpp --out-dir cpp-warm src/unit.x)
cmp -s "$FAKE/cpp-cold/unit.c" "$FAKE/cpp-warm/unit.c" ||
  fail "CPP interface replay diverged from cold expansion"
grep -q 'return((value) \* 3);' "$FAKE/cpp-cold/unit.c" ||
  fail "requested C expansion did not expand an included macro"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir cpp-warm src/unit.x)
cmp -s "$FAKE/cold/unit.c" "$FAKE/cpp-warm/unit.c" ||
  fail "default translation reused a CPP-mode interface"
(cd "$FAKE" && ./builds/0/x2c translate --cpp --out-dir warm src/unit.x)
cmp -s "$FAKE/cpp-cold/unit.c" "$FAKE/warm/unit.c" ||
  fail "CPP translation reused a default-mode interface"
cat >"$FAKE/src/constant.x" <<'EOF'
#define NUMBER 7
int constant(void) { return NUMBER; }
EOF
(cd "$FAKE" && ./builds/0/x2c translate --cpp --no-cpp \
  --out-dir cpp-disabled src/constant.x)
grep -Fq 'return NUMBER;' "$FAKE/cpp-disabled/constant.c" ||
  fail "--no-cpp did not suppress requested expansion"

sed 's/"Foo"/"Fpo"/g' "$FAKE/warm/hdr.xi" >"$FAKE/tampered/hdr.xi"
sed 's/"Foo"/"Fpo"/g' "$FAKE/warm/bar.xi" >"$FAKE/tampered/bar.xi"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir tampered src/unit.x) \
  >/dev/null 2>&1 || true
cmp -s "$FAKE/cold/unit.c" "$FAKE/tampered/unit.c" &&
  fail "tampered interface rows did not reach replay (test is vacuous)"

# Appended bytes make a different compiler build with the same behavior.
cp "$FAKE/builds/0/x2c" "$FAKE/builds/0/x2c-other"
printf 'another compiler build' >>"$FAKE/builds/0/x2c-other"
cp "$FAKE/tampered/hdr.xi" "$FAKE/tampered/bar.xi" "$FAKE/foreign/"
(cd "$FAKE" && ./builds/0/x2c-other translate --out-dir foreign src/unit.x) ||
  fail "another compiler build failed on a foreign interface"
cmp -s "$FAKE/cold/unit.c" "$FAKE/foreign/unit.c" ||
  fail "another compiler build replayed a foreign interface"

cp "$FAKE/tampered/hdr.xi" "$FAKE/rejected/hdr.xi"
printf '// edited after its interface was written\n' >>"$FAKE/src/hdr.x"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir rejected src/unit.x)
cmp -s "$FAKE/cold/unit.c" "$FAKE/rejected/unit.c" ||
  fail "header edit did not invalidate the stale interface"

printf '(header-symbols 1 11 (\n))\n' >"$FAKE/v1/hdr.xi"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir v1 src/unit.x) ||
  fail "foreign interface form was fatal instead of ignored"
cmp -s "$FAKE/cold/unit.c" "$FAKE/v1/unit.c" ||
  fail "foreign interface form was not ignored"

# Case 3b: a stage batch keeps its artifacts flat, so a home unit in a
# subdirectory, like a runtime module unit, leaves its interface beside the
# batch's other units.  A later unit including it must replay from there:
# the warm bytes match the cold ones, and tampered receiver metadata, which
# only the interface supplies, reaches them.
mkdir -p "$FAKE/src/nested" "$FAKE/builds/0/src" "$FAKE/nestedcold" \
  "$FAKE/nestedwarm" "$FAKE/nestedtampered"
cat >"$FAKE/src/nested/deep.x" <<'EOF'
typedef List DeepBase;
typedef DeepBase DeepLeaf;
Self DeepBase.rest(Self value);
EOF
cat >"$FAKE/src/uses-deep.x" <<'EOF'
#include "nested/deep.x"
String DeepLeaf.only(DeepLeaf value) { return value.car().str(); }
String probe_deep(DeepLeaf value) { return value.rest().only(); }
EOF
(cd "$FAKE" && ./builds/0/x2c translate --out-dir nestedcold src/uses-deep.x)
grep -q "DeepLeaf_only(DeepBase_rest(value))" "$FAKE/nestedcold/uses-deep.c" ||
  fail "nested unit's cold compile lost the receiver typedef"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir builds/0/src \
  src/nested/deep.x)
[[ -f "$FAKE/builds/0/src/deep.xi" ]] ||
  fail "flat stage batch wrote no interface for the nested unit"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir nestedwarm src/uses-deep.x)
cmp -s "$FAKE/nestedcold/uses-deep.c" "$FAKE/nestedwarm/uses-deep.c" ||
  fail "flat stage interface replay diverged from cold compile"
sed 's/"DeepBase"/"DeepBose"/g' "$FAKE/builds/0/src/deep.xi" >"$FAKE/deep.xi"
mv "$FAKE/deep.xi" "$FAKE/builds/0/src/deep.xi"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir nestedtampered \
  src/uses-deep.x) >/dev/null 2>&1 || true
cmp -s "$FAKE/nestedcold/uses-deep.c" "$FAKE/nestedtampered/uses-deep.c" &&
  fail "nested unit's flat stage interface was not read"
rm -f "$FAKE/builds/0/src/deep.xi"

# Case 4: an include outside the home is recorded by its absolute path and
# replays from an interface like any other.
mkdir -p "$BUILD/outside" "$FAKE/extout" "$FAKE/extwarm"
cat >"$BUILD/outside/ext.x" <<'EOF'
typedef int ExtValue;
EOF
cat >"$FAKE/src/uses-ext.x" <<'EOF'
#include "ext.x"
int probe_ext(ExtValue v) { return v; }
EOF
cat >"$FAKE/src/uses-ext-twice.x" <<'EOF'
#include "uses-ext.x"
int probe_ext_twice(ExtValue v) { return probe_ext(v) + v; }
EOF
(cd "$FAKE" && ./builds/0/x2c translate -I "$BUILD/outside" \
  --out-dir extout src/uses-ext-twice.x)
(cd "$FAKE" && ./builds/0/x2c translate -I "$BUILD/outside" \
  --out-dir extwarm src/uses-ext.x)
grep -Fq "\"$BUILD/outside/ext.x\"" "$FAKE/extwarm/uses-ext.xi" ||
  fail "out-of-home include was not recorded by its absolute path"
(cd "$FAKE" && ./builds/0/x2c translate -I "$BUILD/outside" \
  --out-dir extwarm src/uses-ext-twice.x)
cmp -s "$FAKE/extout/uses-ext-twice.c" "$FAKE/extwarm/uses-ext-twice.c" ||
  fail "out-of-home interface replay diverged from cold compile"

# Case 4a: collection records the functions an included Unit macro
# generates, so an including unit types their calls from a cold walk and
# from the owner's interface alike. A generated static stays in its unit.
# The owner uses one Unit macro from the implicit runtime prelude.
mkdir -p "$FAKE/gencold" "$FAKE/genwarm"
cat >"$FAKE/src/gen.x" <<'EOF'
macro Unit $gen(Type $type, name $next) {
  static $type step($type value) => value + 1;
  $type $next($type value) => step(value);
}
EOF
cat >"$FAKE/src/gen-owner.x" <<'EOF'
#include "gen.x"
$gen(long, gen_next);
$map.of(CacheScores, String, unsigned);
EOF
cat >"$FAKE/src/gen-use.x" <<'EOF'
#include "gen-owner.x"
Var gen_boxed(void) { return gen_next(1); }
CacheScores scores(void) { return CacheScores.new(); }
EOF
(cd "$FAKE" && ./builds/0/x2c translate --out-dir gencold src/gen-use.x)
(cd "$FAKE" && ./builds/0/x2c translate --out-dir genwarm src/gen-owner.x)
grep -q '(("gen_next") ((func ((long))) long))' \
  "$FAKE/genwarm/gen-owner.xi" ||
  fail "interface is missing a macro-generated function"
if grep -Eq '\(\("unit-static" "__[0-9]+"\)' "$FAKE/genwarm/gen-owner.xi"; then
  fail "interface records a macro-generated static name"
fi
(cd "$FAKE" && ./builds/0/x2c translate --out-dir genwarm src/gen-use.x)
grep -q 'long_var(gen_next(1))' "$FAKE/gencold/gen-use.c" ||
  fail "a macro-generated function call was not typed"
cmp -s "$FAKE/gencold/gen-use.c" "$FAKE/genwarm/gen-use.c" ||
  fail "macro-generated function replay diverged from cold compile"

# Case 4b: a file-scope name a template declares is unique to its unit and
# invocation, so a unit that includes another and expands the same macro
# links, and each expansion's typedef keeps its own interface row.
mkdir -p "$FAKE/cellcold" "$FAKE/cellwarm"
cat >"$FAKE/src/cell.x" <<'EOF'
macro Unit $cell(Type $type, name $get) {
  $type counter = 1;
  typedef $type S;
  typedef struct { S a; } Box;
  S $get(void) { Box box = {counter}; return box.a; }
}
EOF
cat >"$FAKE/src/cell-a.x" <<'EOF'
#include "cell.x"
$cell(int, cell_int);
$cell(long, cell_long);
EOF
cat >"$FAKE/src/cell-b.x" <<'EOF'
#include "cell-a.x"
#include "cell.x"
$cell(short, cell_short);
int main(void) { return cell_int() + cell_long() + cell_short() == 3 ? 0 : 1; }
EOF
"$X2C" build --output "$FAKE/cellcold/cells" "$FAKE/src/cell-b.x" \
  "$FAKE/src/cell-a.x" "$FAKE/src/cell.x" \
  >"$FAKE/cellcold/build.log" 2>&1 ||
  fail "units that expand one template with file-scope names did not link"
"$FAKE/cellcold/cells" || fail "units with file-scope template names ran wrong"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir cellcold src/cell-b.x)
(cd "$FAKE" && ./builds/0/x2c translate --out-dir cellwarm src/cell-a.x)
long_typedef=$(sed -n 's/^typedef long \(__[0-9][0-9]*\);$/\1/p' \
  "$FAKE/cellwarm/cell-a.h")
[[ -n $long_typedef ]] &&
  grep -Fq "((typedef \"$long_typedef\") (long))" "$FAKE/cellwarm/cell-a.xi" ||
  fail "interface records a template typedef with another expansion's type"
(cd "$FAKE" && ./builds/0/x2c translate --out-dir cellwarm src/cell-b.x)
cmp -s "$FAKE/cellcold/cell-b.c" "$FAKE/cellwarm/cell-b.c" ||
  fail "file-scope template names differ between collection and replay"

# Case 5: unresolved targets contribute no cached symbols. An explicit
# host preprocess still rejects directory and unreadable include targets.
mkdir -p "$FAKE/src/dir-target.h" "$FAKE/dirout"
cat >"$FAKE/src/uses-dir.x" <<'EOF'
#include "dir-target.h"
int probe_dir(void) { return 0; }
EOF
if (cd "$FAKE" && ./builds/0/x2c translate --cpp-symbols --out-dir dirout src/uses-dir.x) \
    >/dev/null 2>"$BUILD/dir.err"; then
  fail "directory include target was silently accepted"
fi
grep -q "failed to run C preprocessor" "$BUILD/dir.err" ||
  fail "directory include target died without a diagnostic"

if [ "$(id -u)" != 0 ]; then
  mkdir -p "$FAKE/lockout"
  cat >"$FAKE/src/locked.h" <<'EOF'
typedef int LockedValue;
EOF
  cat >"$FAKE/src/uses-locked.x" <<'EOF'
#include "locked.h"
int probe_locked(LockedValue v) { return v; }
EOF
  chmod 000 "$FAKE/src/locked.h"
  status=0
  (cd "$FAKE" && ./builds/0/x2c translate --cpp-symbols --out-dir lockout src/uses-locked.x) \
    >/dev/null 2>"$BUILD/locked.err" || status=$?
  chmod 644 "$FAKE/src/locked.h"
  [ "$status" != 0 ] ||
    fail "unreadable include target was silently accepted"
  grep -q "failed to run C preprocessor" "$BUILD/locked.err" ||
    fail "unreadable include target died without a diagnostic"
fi

# Case 6: cross-batch gensym aliasing.  The header cache counter used
# to restart at the snapshot base for every unit, so a later unit
# could mint a gensym number a cached row already owned; two distinct
# anonymous aggregates then shared one key and whichever row replayed
# won, boxing a "long" field with a float tag.  h1.x and h2.x each
# introduce one anonymous aggregate; uc.x sees both and boxes a TypeA
# field into a Var.  Every batch ordering must produce byte-identical
# output, and it must actually exercise the i64 boxing path -- the
# pre-fix symptom was Var_new(3356265, ...) (a float-tagged box)
# showing up in some orderings instead of Var_box_long.
mkdir -p "$BUILD/gensym"
cat >"$BUILD/gensym/h1.x" <<'EOF'
typedef struct { long   v; } TypeA;
EOF
cat >"$BUILD/gensym/h2.x" <<'EOF'
typedef struct { double v; } TypeB;
EOF
cat >"$BUILD/gensym/ua.x" <<'EOF'
#include "h1.x"
int probe_use_a(TypeA a) { return (int) a.v; }
EOF
cat >"$BUILD/gensym/ub.x" <<'EOF'
#include "h2.x"
int probe_use_b(TypeB b) { return (int) b.v; }
EOF
cat >"$BUILD/gensym/uc.x" <<'EOF'
#include "h1.x"
#include "h2.x"
int probe_uc(TypeA a) {
  Var boxed = Var.box_long(a.v);
  return (int) boxed.pointer();
}
EOF

mkdir -p "$BUILD/gensym/o-uc" "$BUILD/gensym/o-ub-uc" \
  "$BUILD/gensym/o-ua-ub-uc" "$BUILD/gensym/o-uc-ua-ub" \
  "$BUILD/gensym/o-ua-uc"
(cd "$BUILD/gensym" && "$X2C" translate --out-dir o-uc uc.x)
(cd "$BUILD/gensym" && "$X2C" translate --out-dir o-ub-uc ub.x uc.x)
(cd "$BUILD/gensym" && "$X2C" translate --out-dir o-ua-ub-uc ua.x ub.x uc.x)
(cd "$BUILD/gensym" && "$X2C" translate --out-dir o-uc-ua-ub uc.x ua.x ub.x)
(cd "$BUILD/gensym" && "$X2C" translate --out-dir o-ua-uc ua.x uc.x)

grep -q "Var_box_long" "$BUILD/gensym/o-uc/uc.c" ||
  fail "gensym probe is vacuous: uc.c never boxes with Var_box_long"

for other in o-ub-uc o-ua-ub-uc o-uc-ua-ub o-ua-uc; do
  cmp -s "$BUILD/gensym/o-uc/uc.c" "$BUILD/gensym/$other/uc.c" ||
    fail "cross-batch gensym aliasing: uc.c diverged under $other"
done

# Case 7: no compiler-internal generated name may escape into emitted
# C.  Anonymous aggregates now emit the tagless form the source wrote
# instead of printing the gensym key as a C struct/union/enum tag.
# Generate a small anonymous-struct typedef into its own scratch dir
# so the assertion cannot pass vacuously by missing a stage directory.
mkdir -p "$BUILD/anon-escape"
cat >"$BUILD/anon-escape/anon.x" <<'EOF'
typedef struct { int first; } AnonEscape;
int probe_anon(AnonEscape a) { return a.first; }
EOF
mkdir -p "$BUILD/anon-escape/out"
(cd "$BUILD/anon-escape" && "$X2C" translate --out-dir out anon.x)
grep -q "AnonEscape" "$BUILD/anon-escape/out/anon.h" ||
  fail "anon-escape probe is vacuous: anon.h has no anonymous typedef"
grep -Eq 'struct[[:space:]]*\{' "$BUILD/anon-escape/out/anon.h" ||
  fail "the generated header gave the anonymous struct a tag"

# Case 8: macro-generated names are reproducible across complete compiler
# runs, and an unrelated declaration inserted earlier in the same source
# does not renumber a later expansion.
macro_fixture="$ROOT/unittest/compiler-fixtures/macro-name-stability.x"
mkdir -p "$BUILD/macro-stability/repeat-a" \
  "$BUILD/macro-stability/repeat-b"
"$X2C" translate --out-dir "$BUILD/macro-stability/repeat-a" "$macro_fixture"
"$X2C" translate --out-dir "$BUILD/macro-stability/repeat-b" "$macro_fixture"
cmp -s "$BUILD/macro-stability/repeat-a/macro-name-stability.c" \
  "$BUILD/macro-stability/repeat-b/macro-name-stability.c" ||
  fail "macro-generated names changed across complete compiler runs"

cp "$macro_fixture" "$BUILD/macro-stability/edit.x"
mkdir -p "$BUILD/macro-stability/before" \
  "$BUILD/macro-stability/after"
"$X2C" translate --out-dir "$BUILD/macro-stability/before" \
  "$BUILD/macro-stability/edit.x"
awk 'NR == 2 { print "static int unrelated_name_edit;" } { print }' \
  "$BUILD/macro-stability/edit.x" \
  >"$BUILD/macro-stability/edit.tmp"
mv "$BUILD/macro-stability/edit.tmp" \
  "$BUILD/macro-stability/edit.x"
"$X2C" translate --out-dir "$BUILD/macro-stability/after" \
  "$BUILD/macro-stability/edit.x"
grep -Eo 'int _[0-9]+ = 42;' \
  "$BUILD/macro-stability/before/edit.c" |
  LC_ALL=C sort -u >"$BUILD/macro-stability/before.names"
grep -Eo 'int _[0-9]+ = 42;' \
  "$BUILD/macro-stability/after/edit.c" |
  LC_ALL=C sort -u >"$BUILD/macro-stability/after.names"
test -s "$BUILD/macro-stability/before.names" ||
  fail "macro edit-stability probe emitted no generated name"
cmp -s "$BUILD/macro-stability/before.names" \
  "$BUILD/macro-stability/after.names" ||
  fail "unrelated earlier edit renumbered a later macro name"

# Case 9: the macro files a header reads are prerequisites of every unit
# that includes it, not only of the first unit to parse it.  A batch
# replays the second unit's copy of the header out of the cache and must
# include the header's own imports in the depfile.
mkdir -p "$BUILD/imports/src" "$BUILD/imports/out"
cat >"$BUILD/imports/src/probe.x" <<'EOF'
macro Expression $probe.step() => 3;
EOF
cat >"$BUILD/imports/src/hdr.x" <<'EOF'
#include "probe.x"
int probe_step(int n);
EOF
cat >"$BUILD/imports/src/first.x" <<'EOF'
#include "hdr.x"
int probe_step(int n) { return n + 1; }
EOF
cat >"$BUILD/imports/src/second.x" <<'EOF'
#include "hdr.x"
int probe_twice(int n) { return probe_step(n) + 2; }
EOF
(cd "$BUILD/imports" && "$X2C" translate --out-dir out src/first.x src/second.x)
grep -q "probe.x" "$BUILD/imports/out/first.d" ||
  fail "imports probe is vacuous: even a cold walk omits the macro file"
grep -q "probe.x" "$BUILD/imports/out/second.d" ||
  fail "a replayed header's macro import is missing from the depfile"

# A package's own macro includes belong to every importing unit. The package
# entry is replayed from its collection cache when the consumer's import is
# resolved, so its dependencies must survive that replay.
mkdir -p "$BUILD/package-import/packages/depcache/src" \
  "$BUILD/package-import/src" "$BUILD/package-import/out"
cat >"$BUILD/package-import/packages/depcache/src/helper.x" <<'EOF'
macro Expression $depcache.answer() => 7;
EOF
cat >"$BUILD/package-import/packages/depcache/src/native.h" <<'EOF'
typedef struct CachePoint { int x; } CachePoint;
EOF
cat >"$BUILD/package-import/packages/depcache/src/depcache.x" <<'EOF'
#include "helper.x"
#include "native.h"
typedef int Value;
static int Value.step(Value value) => value + 1;
int package_steps(Value value) => value.step() + Value.step(value);
class CachedValue { int value; };
static class HiddenValue { int value; };
protocol Addition(T) { T T.add(T, T); }
inline CachePoint CachePoint.add(CachePoint a, CachePoint b) {
  return (CachePoint) { a.x + b.x };
}
protocol Addition(CachePoint);
EOF
cat >"$BUILD/package-import/src/consumer.x" <<'EOF'
import "depcache" as dep;
CachePoint package_sum(CachePoint a, CachePoint b) { return a + b; }
int package_dependency(dep.Value value) { return value; }
int package_class(int value) {
  dep.CachedValue original = dep.CachedValue.new(value);
  Var boxed = original;
  return dep.Var_cachedvalue(boxed).value;
}
EOF
(cd "$BUILD/package-import" && "$X2C" translate \
  --package-dir packages --out-dir out src/consumer.x \
  packages/depcache/src/depcache.x)
grep -q "helper.x" "$BUILD/package-import/out/consumer.d" ||
  fail "a package's macro import is missing from the consumer depfile"
grep -q 'depcache__Var_cachedvalue' \
  "$BUILD/package-import/out/depcache.h" ||
  fail "package class lost its canonical reverse converter"
! grep -q 'HiddenValue' "$BUILD/package-import/out/depcache.h" ||
  fail "private package class escaped through generated defaults"
grep -q '^static int Value_step(' "$BUILD/package-import/out/depcache.c" ||
  fail "package static method lost internal linkage"
grep -Fq 'return Value_step(value) + Value_step(value);' \
  "$BUILD/package-import/out/depcache.c" ||
  fail "package static method calls selected different bindings"
! grep -q 'Value_step' "$BUILD/package-import/out/depcache.h" ||
  fail "package static method escaped into the public header"

# Recording a package interface must retain resolved native-type methods.
mkdir -p "$BUILD/package-import/packages/depcache/builds" \
  "$BUILD/package-import/replay"
(cd "$BUILD/package-import" && "$X2C" translate --package-dir packages \
  --out-dir packages/depcache/builds packages/depcache/src/depcache.x && \
  "$X2C" translate --package-dir packages --out-dir replay src/consumer.x)
for directory in out replay; do
  grep -q 'depcache__CachePoint_add(a, b)' \
    "$BUILD/package-import/$directory/consumer.c" ||
    fail "package conformance lost its resolved native-type method ($directory)"
done

# Case 10: public aliases reach includers, and static aliases stay in their
# source module. An including file keeps its aliases across another include.
# Warm cache order must not change the generated result.
mkdir -p "$BUILD/keyword/src" "$BUILD/keyword/alias-first" \
  "$BUILD/keyword/main-first"
cat >"$BUILD/keyword/src/private-keywords.x" <<'EOF'
macro Decorator $cache.identity(Function $target) {
  @Code.body($target)
}
macro Decorator $cache.outer(Function $target) {
  @Code.body($target)
}
keyword identity $cache.identity;
keyword outer $cache.outer;
EOF
cat >"$BUILD/keyword/src/child-keywords.x" <<'EOF'
macro Expression $cache.child(Expr $value) => 99;
static keyword child $cache.child;
#include "nested.x"
int cached_child_alias(void) { return child(1); }
EOF
cat >"$BUILD/keyword/src/nested.x" <<'EOF'
int child(int value) { return value; }
EOF
cat >"$BUILD/keyword/src/alias.x" <<'EOF'
#include "x2c.x"
#include "private-keywords.x"
#include "child-keywords.x"
identity List cached_values(void) { return %[]; }
#include "nested.x"
static int child_local(void) { return child(1); }
EOF
cat >"$BUILD/keyword/src/main.x" <<'EOF'
#include "x2c.x"
#include "private-keywords.x"
#include "alias.x"
outer int cached_keyword_probe(void) {
  return cached_values().len() + child(4);
}
EOF
for order in alias-first main-first; do
  if [ "$order" = alias-first ]; then
    inputs=(src/child-keywords.x src/alias.x src/main.x)
  else
    inputs=(src/main.x src/alias.x src/child-keywords.x)
  fi
  (cd "$BUILD/keyword" && "$X2C" translate --out-dir "$order" \
    "${inputs[@]}")
done
cmp -s "$BUILD/keyword/alias-first/main.c" \
  "$BUILD/keyword/main-first/main.c" ||
  fail "keyword alias collection changed with cache order"
grep -q "child(4)" "$BUILD/keyword/alias-first/main.c" ||
  fail "included keyword alias leaked into its caller"
grep -q "cached_keyword_probe" "$BUILD/keyword/alias-first/main.h" ||
  fail "outer keyword alias was lost across an include"
grep -q "return child(1)" "$BUILD/keyword/alias-first/alias.c" ||
  fail "static keyword alias leaked into its including file"
grep -q "return 99" "$BUILD/keyword/alias-first/child-keywords.c" ||
  fail "source-local keyword alias was lost across an include"
cmp -s "$BUILD/keyword/alias-first/child-keywords.c" \
  "$BUILD/keyword/main-first/child-keywords.c" ||
  fail "source-local keyword alias changed with cache order"
for output in alias-first/main.d main-first/main.d; do
  grep -q "private-keywords.x" "$BUILD/keyword/$output" ||
    fail "included keyword pack is missing from $output"
  grep -q "child-keywords.x" "$BUILD/keyword/$output" ||
    fail "included child keyword pack is missing from $output"
done

# Case 11: embedded text is a canonical dependency, including through nested
# macro imports. Text dependencies participate in persisted header validity,
# so an unchanged artifact replays and a changed payload forces collection.
mkdir -p "$BUILD/embed/out"
(cd "$ROOT" && "$X2C" translate --out-dir \
  "$BUILD/embed/out" \
  @unittest/compiler-fixtures/macro-embed-text.flags \
  unittest/compiler-fixtures/macro-embed-text.x)
embed_dep="$BUILD/embed/out/macro-embed-text.d"
grep -Fq "macro-embed-text-definition/embed.x" "$embed_dep" ||
  fail "outer macro import is missing from the embed depfile"
grep -Fq "macro-embed-text-definition/helper.x" "$embed_dep" ||
  fail "nested macro import is missing from the embed depfile"
grep -Fq "macro-embed-text-definition/macro-embed-text-data.txt" \
  "$embed_dep" || fail "definition-relative text is missing from the depfile"
grep -Fq "macro-embed-text-data.txt" "$embed_dep" ||
  fail "caller-relative text is missing from the depfile"

mkdir -p "$BUILD/embed-invalid/src" "$BUILD/embed-invalid/out"
cat >"$BUILD/embed-invalid/src/embed.x" <<'EOF'
macro Expression $probe.embed(Literal $path) => $x2c_embed_text($path);
EOF
printf 'plain text' >"$BUILD/embed-invalid/src/plain.txt"
printf 'bad\0text' >"$BUILD/embed-invalid/src/nul.txt"
dd if=/dev/null of="$BUILD/embed-invalid/src/huge.txt" \
  bs=1 seek=2147483647 2>/dev/null
cat >"$BUILD/embed-invalid/src/nul.x" <<'EOF'
#include "embed.x"
String value = $probe.embed("nul.txt");
EOF
cat >"$BUILD/embed-invalid/src/huge.x" <<'EOF'
#include "embed.x"
String value = $probe.embed("huge.txt");
EOF
if "$X2C" translate --out-dir "$BUILD/embed-invalid/out" \
    "$BUILD/embed-invalid/src/nul.x" \
    >"$BUILD/embed-invalid/nul.stdout" \
    2>"$BUILD/embed-invalid/nul.stderr"; then
  fail "embedded NUL text was accepted"
fi
grep -Fq "embedded text contains an embedded NUL" \
  "$BUILD/embed-invalid/nul.stderr" ||
  fail "embedded NUL text died without its diagnostic"
if "$X2C" translate --out-dir "$BUILD/embed-invalid/out" \
    "$BUILD/embed-invalid/src/huge.x" \
    >"$BUILD/embed-invalid/huge.stdout" \
    2>"$BUILD/embed-invalid/huge.stderr"; then
  fail "oversized embedded text was accepted"
fi
grep -Fq "embedded text exceeds the String size limit" \
  "$BUILD/embed-invalid/huge.stderr" ||
  fail "oversized embedded text died without its diagnostic"
cat >"$BUILD/embed-invalid/src/absolute.x" <<EOF
#include "embed.x"
String value = \$probe.embed("$BUILD/embed-invalid/src/plain.txt");
EOF
"$X2C" translate --out-dir "$BUILD/embed-invalid/out" \
  "$BUILD/embed-invalid/src/absolute.x"
plain_path=$(cd "$BUILD/embed-invalid/src" && pwd)/plain.txt
plain_count=$(head -n 1 "$BUILD/embed-invalid/out/absolute.d" |
  grep -oF "$plain_path" | wc -l | tr -d ' ')
[ "$plain_count" = 1 ] ||
  fail "canonical embedded dependency was not recorded exactly once"

embed_root="$BUILD/embed-cache-root"
mkdir -p "$embed_root/src" "$embed_root/include" "$embed_root/lib" \
  "$embed_root/etc" "$embed_root/builds/0" "$embed_root/cold" \
  "$embed_root/warm"
cp "$X2C" "$embed_root/builds/0/x2c"
cp "$ROOT/etc/"*.xlisp "$ROOT/etc/"*.x "$embed_root/etc/"
copy_runtime_sources "$embed_root/lib/"
mkdir -p "$embed_root/src"
mkdir -p "$embed_root/src/components"
cp "$ROOT"/src/components/*.x "$embed_root/src/components"/
cp "$ROOT"/src/grammar.x "$embed_root/src/"
cat >"$embed_root/src/embed.x" <<'EOF'
macro Unit $cache.declare() {
  int $x2c_ident($x2c_embed_text("name.txt"))(void);
}
EOF
cat >"$embed_root/src/hdr.x" <<'EOF'
#include "embed.x"
$cache.declare();
EOF
printf 'cold_name' >"$embed_root/src/name.txt"
cat >"$embed_root/src/main.x" <<'EOF'
#include "hdr.x"
int use_name(void) { return cold_name(); }
EOF
(cd "$embed_root" && ./builds/0/x2c translate --out-dir cold src/hdr.x)
grep -Fq '"src/name.txt"' "$embed_root/cold/hdr.xi" ||
  fail "header interface omitted its embedded text row"
(cd "$embed_root" && ./builds/0/x2c translate --out-dir cold src/main.x)
grep -Fq "$embed_root/src/name.txt" "$embed_root/cold/main.d" ||
  fail "replayed header omitted embedded text from its depfile"
printf 'warm_name' >"$embed_root/src/name.txt"
cat >"$embed_root/src/main.x" <<'EOF'
#include "hdr.x"
int use_name(void) { return warm_name(); }
EOF
cp "$embed_root/cold/hdr.xi" "$embed_root/warm/hdr.xi"
(cd "$embed_root" && ./builds/0/x2c translate --out-dir warm src/main.x)
grep -q "warm_name" "$embed_root/warm/main.c" ||
  fail "changed embedded text did not invalidate the header interface"

# Declaration bundles retain one production across source segments and the
# full parse. Nested producers keep their captured values; late ordinary
# methods and late recipes suppress only the matching default candidate.
# Native producers append to an effects file, and meta static counters
# observe how often each unit ran them.
declarations="$BUILD/declaration-bundles"
mkdir -p "$declarations/src"
cat >"$declarations/src/effects.x" <<EOF2
#include "path.x"
meta int projection_effect(String mark) {
  String path = "$declarations/effects";
  Path.write_text(path, %"\$(Path.read_text(path))\$mark");
  return 0;
}
EOF2
cat >"$declarations/src/producer.x" <<'EOF2'
#include "effects.x"
meta static int projection_runs = 0;
meta List projection_name(void) {
  projection_runs += 1;
  projection_effect("x");
  return x2c_ident("projected_answer");
}
meta int projection_count(void) => projection_runs;
meta List projection_field(void) {
  projection_effect("f");
  return x2c_ident("value");
}
meta List projection_defaults(void) => %(
  (default (function (int) (bind ("selected_answer") ((fnmod (params))))
    (block (return () (expr (int) (literal (int) "7"))))))
  (default (function (int) (bind ("default_answer") ((fnmod (params))))
    (block (return () (expr (int) (literal (int) "9")))))));
macro Field $projection.field() { int $projection_field(); }
macro Declaration $projection.inner(Expr $value) {
  int $projection_name()(void) { return $value; }
  @projection_defaults()
}
macro Declaration $projection.outer(Expr $value) {
  $projection.inner($value);
}
EOF2
cat >"$declarations/src/local-meta.x" <<'EOF2'
meta static int projection_local_runs = 0;
meta List projection_local_name(void) {
  projection_local_runs += 1;
  return x2c_ident("local_answer");
}
meta int projection_local_count(void) => projection_local_runs;
meta List projection_late(void) =>
  %(function (int) (bind ("default_answer") ((fnmod (params))))
    (block (return () (expr (int) (literal (int) "29")))));
meta List projection_late_rows(void) =>
  %((declaration-recipe projection_late ()));
EOF2
cat >"$declarations/src/provider.x" <<'EOF2'
#include "producer.x"
#include "local-meta.x"
$projection.outer(42);
class ProjectedField { $projection.field(); };
int field_value(ProjectedField value) { return value.value; }
#include "boundary.x"
macro Declaration $projection.local() {
  int $projection_local_name()(void) { return 23; }
}
$projection.local();
macro Declaration $projection.late() {
  @projection_late_rows()
}
$projection.late();
int selected_answer(void) { return 11; }
int imported_count(void) { return $projection_count(); }
int local_count(void) { return $projection_local_count(); }
EOF2
: >"$declarations/src/boundary.x"
cat >"$declarations/src/consumer.x" <<'EOF2'
#include "provider.x"
int consume(void) {
  return projected_answer() + selected_answer() + default_answer();
}
EOF2
for mode in default live cpp; do
  mkdir -p "$declarations/$mode"
  : >"$declarations/effects"
  options=()
  case "$mode" in
    live) options+=(--live-symbols) ;;
    cpp) options+=(--cpp-symbols) ;;
  esac
  # A provider whose collection ran native code is walked cold by each unit
  # that includes it (src/collect/cache.x), so each unit produces once:
  # its collection and full parse share that one production.
  "$X2C" translate -j 1 ${options[@]+"${options[@]}"} --out-dir "$declarations/$mode" \
    "$declarations/src/provider.x" "$declarations/src/consumer.x"
  [ "$(cat "$declarations/effects")" = xfxf ] ||
    fail "declaration producer or field ran other than once per unit in $mode mode"
  for file in provider.c provider.h consumer.c consumer.h; do
    cmp -s "$declarations/default/$file" "$declarations/$mode/$file" ||
      fail "declaration projection differs in $mode mode: $file"
  done
done
: >"$declarations/effects"
mkdir -p "$declarations/solo"
"$X2C" translate --out-dir "$declarations/solo" "$declarations/src/provider.x"
[ "$(cat "$declarations/effects")" = xf ] ||
  fail "collection and the full parse did not share one declaration production"
grep -q 'return 11;' "$declarations/default/provider.c" ||
  fail "late ordinary method did not replace its default"
! grep -q 'return 7;' "$declarations/default/provider.c" ||
  fail "discarded declaration default was emitted"
grep -q 'return 29;' "$declarations/default/provider.c" ||
  fail "later declaration recipe did not replace its default"
! grep -q 'return 9;' "$declarations/default/provider.c" ||
  fail "default survived a later ordinary declaration recipe"
grep -q 'return 42;' "$declarations/default/provider.c" ||
  fail "deferred body lost its macro arguments"
for counter in imported_count local_count; do
  grep -A2 "^int $counter(void)" "$declarations/default/provider.c" |
    grep -q 'return 1;' ||
    fail "declaration replay reset or repeated compile-time state"
done

# Private default methods retain internal linkage, and arbitrary recipe data
# round-trips even when its List head matches a serialization marker.
cat >"$declarations/src/private-meta.x" <<'EOF2'
meta List projection_data(List data) {
  String value = data.equal(%(declaration-void)) ? "17" : "19";
  return %(return () (expr (int) (literal (int) $value)));
}
meta List projection_data_rows(void) {
  return %((function (int) (bind ("data_answer") ((fnmod (params))))
    (block (syntax-recipe projection_data ((declaration-void))))));
}
EOF2
cat >"$declarations/src/private.x" <<'EOF2'
#include "private-meta.x"
macro Declaration $projection.data() {
  @projection_data_rows()
}
$projection.data();
static class Hidden { int value; };
static class HiddenAlias Hidden;
static int private_answer(void) { return HiddenAlias.new(5).value; }
EOF2
"$X2C" translate --out-dir "$declarations/default" \
  "$declarations/src/private.x"
! grep -q 'Hidden' "$declarations/default/private.h" ||
  fail "private declaration defaults leaked their type into the header"
grep -q 'static Hidden Hidden_new' "$declarations/default/private.c" ||
  fail "private declaration default lost internal linkage"
grep -q 'static HiddenAlias HiddenAlias_new' \
  "$declarations/default/private.c" ||
  fail "private forwarding default lost internal linkage"
grep -q 'return 17;' "$declarations/default/private.c" ||
  fail "retained recipe data collided with a serialization marker"

# Persisted projection retains the mutable signature overlay in the header
# cache owner. A provider whose collection ran native code records that in
# its interface, so a warm consumer walks it cold and produces once more
# (src/collect/cache.x); changing its macro dependency changes that surface.
declaration_root="$BUILD/declaration-artifact"
mkdir -p "$declaration_root/src" "$declaration_root/out"
cat >"$declaration_root/src/producer.x" <<'EOF2'
#include "path.x"
meta List projection_persisted(void) {
  String path = "effects";
  Path.write_text(path, %"$(Path.read_text(path))p");
  return %((default
    (function (int) (bind ("persisted_answer") ((fnmod (params))))
      (block (return () (expr (int) (literal (int) "13")))))));
}
macro Declaration $projection.persist() {
  @projection_persisted()
}
EOF2
cat >"$declaration_root/src/provider.x" <<'EOF2'
#include "producer.x"
$projection.persist();
EOF2
cat >"$declaration_root/src/consumer.x" <<'EOF2'
#include "provider.x"
int consume(void) { return persisted_answer(); }
EOF2
: >"$declaration_root/effects"
(cd "$declaration_root" && "$X2C" translate --out-dir out \
  src/provider.x)
[ "$(cat "$declaration_root/effects")" = p ] ||
  fail "persisted declaration producer did not run exactly once"
grep -q 'collection-native' "$declaration_root/out/provider.xi" ||
  fail "interface did not record its native declaration collection"
: >"$declaration_root/effects"
(cd "$declaration_root" && "$X2C" translate --out-dir out src/consumer.x)
[ "$(cat "$declaration_root/effects")" = p ] ||
  fail "warm consumer did not walk its native producer exactly once"
grep -q 'persisted_answer()' "$declaration_root/out/consumer.c" ||
  fail "warm consumer lost the persisted declaration signature"
sed 's/persisted_answer/changed_answer/g' \
  "$declaration_root/src/producer.x" >"$declaration_root/src/changed"
mv "$declaration_root/src/changed" "$declaration_root/src/producer.x"
sed 's/persisted_answer/changed_answer/g' \
  "$declaration_root/src/consumer.x" >"$declaration_root/src/changed"
mv "$declaration_root/src/changed" "$declaration_root/src/consumer.x"
: >"$declaration_root/effects"
(cd "$declaration_root" && "$X2C" translate --out-dir out src/consumer.x)
[ "$(cat "$declaration_root/effects")" = p ] ||
  fail "changed declaration macro did not produce its declarations once"
grep -q 'changed_answer' "$declaration_root/out/consumer.c" ||
  fail "consumer retained a stale declaration signature"

# Case 12: an interface is the same bytes whichever unit first walked its
# file. The batch walks the cycle hist-a.x <-> hist-b.x inside hist-main.x,
# after path.x has been included and bindings numbered; translating each
# file alone walks it first. Each side's enum uses the macro the other side
# declared before entering the cycle.
mkdir -p "$FAKE/hist-batch" "$FAKE/hist-a" "$FAKE/hist-b"
for name in a b; do
  other=$([[ $name == a ]] && echo b || echo a)
  upper=$(echo "$name" | tr a-z A-Z)
  cat >"$FAKE/src/hist-$name.x" <<EOF
#include "path.x"
macro Expression \$hist_${name}_count() => 4;
#include "hist-$other.x"
enum { Hist${upper}Count = \$hist_${other}_count() };
class Hist$upper struct {
  Path path;
} *;
EOF
done
cat >"$FAKE/src/hist-main.x" <<'EOF'
#include "path.x"
class HistMain struct {
  int size;
} *;
#include "hist-b.x"
#include "hist-a.x"
EOF
(cd "$FAKE" && ./builds/0/x2c translate --out-dir hist-batch \
  src/hist-main.x src/hist-a.x src/hist-b.x)
for name in a b; do
  (cd "$FAKE" && ./builds/0/x2c translate --out-dir "hist-$name" \
    "src/hist-$name.x")
  cmp -s "$FAKE/hist-batch/hist-$name.xi" "$FAKE/hist-$name/hist-$name.xi" ||
    fail "hist-$name.xi depends on which unit first walked it"
done

# Case 13: nonstatic functions reach includers. Static declarations stay
# private in cold collection and interface replay. A static function marker
# retains the diagnostic that identifies its owning source module.
private="$BUILD/private"
mkdir -p "$private/src" "$private/cold" "$private/warm"
cat >"$private/src/hidden.x" <<'EOF'
int hidden_value(void);
int hidden_value(void) => 1;
EOF
cat >"$private/src/owner.x" <<'EOF'
int public_value(void);
#include "hidden.x"
static enum Hidden { H_ONE = 1, H_TWO };
static const int SECRET = 9;
static typedef struct Inner { int a; } Inner;
static int helper(int x) => x + SECRET + hidden_value();
int public_value(void) => helper(H_TWO);
int defined_value(void) => 3;
EOF
cat >"$private/src/public.x" <<'EOF'
#include "owner.x"
Var use_public(void) {
  Var value = public_value() + defined_value() + hidden_value();
  return value;
}
EOF
(cd "$private" && "$X2C" translate --out-dir warm src/owner.x src/hidden.x)
grep -q '"defined_value"' "$private/warm/owner.xi" ||
  fail "public external definition is missing from its interface"
grep -q 'src/hidden.x' "$private/warm/owner.xi" ||
  fail "ordinary include is missing from its interface"
! grep -q 'H_TWO\|("SECRET")\|Inner\|int helper' "$private/warm/owner.xi" ||
  fail "a private declaration was written to its interface"
grep -q '"unit-static" "helper"' "$private/warm/owner.xi" ||
  fail "a static function is missing its interface marker"
(cd "$private" && "$X2C" translate --out-dir cold src/public.x src/owner.x &&
  "$X2C" translate --out-dir warm src/public.x) ||
  fail "an includer lost the public part of a static-declaration file"
cmp -s "$private/cold/public.c" "$private/warm/public.c" ||
  fail "static-declaration replay diverged from its cold walk"
cat >"$private/src/call-helper.x" <<'EOF'
#include "owner.x"
int call_helper(void) { return helper(1); }
EOF
for out in cold-helper warm; do
  mkdir -p "$private/$out"
  log="$private/$out-call-helper.log"
  if (cd "$private" && "$X2C" translate --out-dir "$out" \
      src/call-helper.x) >"$log" 2>&1; then
    fail "a private static function reached an includer ($out)"
  fi
  grep -q "'helper' is a static function private to its unit" "$log" ||
    fail "calling a private static function was not reported ($out)"
done
index=0
for use in H_TWO SECRET; do
  index=$((index + 1))
  leak="$private/src/leak-$index.x"
  printf '#include "owner.x"\nVar leak(void) { return %s; }\n' \
    "$use" >"$leak"
  for out in "cold-$index" warm; do
    mkdir -p "$private/$out"
    if (cd "$private" && "$X2C" translate --out-dir "$out" "$leak") \
        >"$private/$out-leak-$index.log" 2>&1; then
      fail "private '$use' reached an including unit through $out"
    fi
  done
done

# Generated calls keep their signatures whether the runtime prelude replays
# from the stage interfaces, walks cold, or comes from the host preprocessor.
mkdir -p "$FAKE/builds/0/lib"
cat >"$FAKE/src/native-aliases.x" <<'EOF_NATIVE_ALIASES'
#include "string/string.x"
#include "array/array.x"
int main(void) {
  String value = %"hello";
  Array items = %[1, 2, 3];
  Var count = Array_len(items), length = String_c_len(value);
  printf("%s %s\n", count, length);
  printf("%zu %d %s\n", value.c_len(), String.c_compare(value, "hello"),
    String.c_find(value, 'e'));
  return 0;
}
EOF_NATIVE_ALIASES
(cd "$FAKE" && "$ROOT/tools/sources.sh" --area lib |
  xargs ./builds/0/x2c translate --out-dir builds/0/lib) \
  >/dev/null 2>&1 || fail "the fake stage could not write its interfaces"
for mode in cached cold live; do
  output="$FAKE/native-$mode"
  mkdir -p "$output"
  flags=()
  if [[ $mode == cached ]]; then
    [[ -n "$(cd "$FAKE" && ./builds/0/x2c env prelude)" ]] ||
      fail "the stage interfaces did not resolve as the prelude"
  fi
  if [[ $mode == cold ]]; then rm "$FAKE/builds/0/lib/"*.xi; fi
  if [[ $mode == live ]]; then flags=(--live-symbols); fi
  (cd "$FAKE" && ./builds/0/x2c translate ${flags[@]+"${flags[@]}"} --out-dir "$output" \
    src/native-aliases.x)
  "$ROOT/builds/0/x2c" build --quiet -j1 --output "$output/run" \
    -Xcc -iquote -Xcc "$ROOT/include/x2c" "$output/native-aliases.c"
  [[ $("$output/run") == $'3 5\n5 0 ello' ]] ||
    fail "generated call signatures changed under $mode collection"
done

# The shared compile-time parent is built between units, so a unit whose
# first session comes after its declarations abandons its first attempt and
# translates again. Its output and its diagnostics must not say which
# attempt produced them: translating it alone must match translating it
# after a unit that already built the parent.
LATE="$BUILD/late"
mkdir -p "$LATE/src" "$LATE/alone" "$LATE/after"
cat >"$LATE/src/late-primer.x" <<'EOF_LATE_PRIMER'
#include "x2c.x"
List late_primer(void) { return %(1 2 3); }
EOF_LATE_PRIMER
cat >"$LATE/src/late-parent.x" <<'EOF_LATE_PARENT'
#include "x2c.x"
typedef struct LateRow { int key; String name; } LateRow;
int LateRow.key(LateRow row) { return row.key; }
String LateRow.name(LateRow row) { return row.name; }
int late_sum(int a, int b) { return a + b; }
int late_total(List items) {
  int total = 0;
  foreach (Var item, items) total = late_sum(total, item.int());
  return total;
}
EOF_LATE_PARENT
(cd "$LATE" && "$X2C" translate --out-dir alone src/late-parent.x) \
  >"$LATE/alone.log" 2>&1 ||
  fail "a unit whose first compile-time session comes late did not translate"
(cd "$LATE" && "$X2C" translate --out-dir after src/late-primer.x \
  src/late-parent.x) >"$LATE/after.log" 2>&1 ||
  fail "a late-session unit did not translate after a primer"
for artifact in late-parent.c late-parent.h; do
  cmp -s "$LATE/alone/$artifact" "$LATE/after/$artifact" ||
    fail "$artifact changed when the shared parent was built on demand"
done
if grep -q 'late-parent.x:' "$LATE/alone.log"; then
  fail "a restarted unit reported something an eager one does not"
fi

# A runtime operand spelled through a symlinked home is the prelude's copy of
# that file, even where the working directory holds another lib/array/array.x.
ln -s "$FAKE" "$BUILD/fake-link"
mkdir -p "$BUILD/elsewhere/lib" "$BUILD/linked-out"
cp -R "$FAKE/lib/array" "$BUILD/elsewhere/lib/"
(cd "$BUILD/elsewhere" && X2C_HOME="$BUILD/fake-link" \
  "$BUILD/fake-link/builds/0/x2c" translate \
  --out-dir "$BUILD/linked-out" "$BUILD/fake-link/lib/array/array.x" \
  "$BUILD/fake-link/lib/error-macros.x" \
  "$BUILD/fake-link/lib/x2c.x") >"$BUILD/linked.log" 2>&1 ||
  fail "a runtime operand spelled through a symlinked home did not translate"


# Cached headers retain package aliases, renamed members, and exported macros.
# Include order, rather than alphabetical header order, picks the last effect.
root="$BUILD/package-imports"
mkdir -p "$root/packages/first/src" "$root/packages/last/src" \
  "$root/src" "$root/cold" "$root/warm"
cat > "$root/packages/first/src/first.x" <<'SRC'
int sum(int n) => n + 1;
#include "first-defs.x"
SRC
cat > "$root/packages/first/src/first-defs.x" <<'SRC'
macro Expression $package.order() => 1;
SRC
cat > "$root/packages/last/src/last.x" <<'SRC'
#include "last-defs.x"
SRC
cat > "$root/packages/last/src/last-defs.x" <<'SRC'
macro Expression $package.order() => 2;
macro Expression $last.order() => $package.order();
SRC
cat > "$root/src/z-first.x" <<'SRC'
import "first" as f with sum as local_sum;
SRC
cat > "$root/src/a-last.x" <<'SRC'
import "last";
SRC
cat > "$root/src/one.x" <<'SRC'
#include "z-first.x"
#include "a-last.x"
int result(void) => f.sum(4) + local_sum(5) + $last.order();
SRC
cp "$root/src/one.x" "$root/src/two.x"
cd "$root"
"$X2C" translate -q -j1 --package-dir packages --out-dir cold \
  src/one.x src/two.x
"$X2C" translate -q --package-dir packages --out-dir warm \
  src/z-first.x src/a-last.x
"$X2C" translate -q --package-dir packages --out-dir warm src/one.x src/two.x
cmp cold/one.c warm/one.c
cmp cold/two.c warm/two.c
grep -q 'first__sum(4).*first__sum(5).*2' warm/two.c
echo 'cross-header order passed'

# Changing an interface's alias proves this also exercises interface replay.
cp "$root/warm/z-first.xi" "$root/warm/z-first.good"
sed 's/(package-import "first" "f"/(package-import "first" "different"/' \
  "$root/warm/z-first.good" > "$root/warm/z-first.xi"
if (cd "$root" && "$X2C" translate -q --package-dir packages \
    --out-dir warm src/two.x) >"$root/tamper.out" 2>"$root/tamper.err"; then
  fail "tampered package alias did not reach interface replay"
fi
grep -q 'unresolved identifier: f$' "$root/tamper.err" ||
  fail "tampered package alias produced the wrong diagnostic"
mv "$root/warm/z-first.good" "$root/warm/z-first.xi"

# Large literal graphs stay in bounded native functions. Two public inline
# owners also exercise private helper names in one including translation unit.
literal="$BUILD/literal-batches"
mkdir -p "$literal/out"
python3 - "$literal" <<'PY_LITERAL_INPUT'
from pathlib import Path
import sys

directory = Path(sys.argv[1])
for name, start in (("first", 0), ("second", 2000)):
    values = " ".join(str(start + i) for i in range(1200))
    (directory / (name + ".x")).write_text(
        '#include "x2c.x"\ninline List ' + name + '(void) { return %(' +
        values + '); }\n')
values = " ".join(str(4000 + i) for i in range(1200))
(directory / "use.x").write_text('''#include "first.x"
#include "second.x"
static List source_values(void) { return %(''' + values + '''); }
int main(void) {
  List a = first(), b = second(), c = source_values();
  printf("%d %d %d %ld %ld %ld\\n", a.len(), b.len(), c.len(),
    a[1199].integer(), b[1199].integer(), c[1199].integer());
  return 0;
}
''')
PY_LITERAL_INPUT
"$X2C" translate --quiet --out-dir "$literal/out" \
  "$literal/first.x" "$literal/second.x" "$literal/use.x"
python3 - "$literal/out" <<'PY_LITERAL_BOUNDS'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

from pathlib import Path
import re
import sys

directory = Path(sys.argv[1])
for name in ("first.h", "second.h", "use.c"):
    code = (directory / name).read_text()
    bodies = re.findall(r'static void \w+\(void\)\s*\{([^}]*)\}', code)
    counts = [body.count("cons(") for body in bodies]
    assert sum(counts) >= 1200, (name, "missing literal graph")
    assert max(counts) <= 512, (name, "unbounded literal initializer")
PY_LITERAL_BOUNDS
"$X2C" build --quiet --output "$literal/run" \
  -Xcc -Werror -Xcc -iquote -Xcc "$ROOT/include/x2c" "$literal/out/"*.c
[[ $("$literal/run") == '1200 1200 1200 1199 3199 5199' ]] ||
  fail "literal initialization lost dependencies across helper batches"

# Case 14: public macro definitions survive persisted interface replay.
# Changing their source module rejects the stale interface.
exported="$BUILD/public-macros"
mkdir -p "$exported/cold" "$exported/warm"
echo 'macro Expression $exported.value() => 7;' >"$exported/value.x"
printf '#include "value.x"\nint lib_value(void);\n' >"$exported/lib.x"
printf '#include "lib.x"\nint unit_value(void) => $exported.value();\n' \
  >"$exported/unit.x"
(cd "$exported" && "$X2C" translate -q --out-dir cold unit.x)
(cd "$exported" && "$X2C" translate -q --out-dir warm lib.x value.x)
grep -q 'value.x' "$exported/warm/lib.xi" ||
  fail "interface is missing its included source module"
(cd "$exported" && "$X2C" translate -q --out-dir warm unit.x)
cmp -s "$exported/cold/unit.c" "$exported/warm/unit.c" ||
  fail "public macro replay diverged from cold compile"
# Retain the source fingerprint but change the retained macro definition.
sed 's/\"7\"/\"9\"/g' "$exported/warm/value.xi" \
  >"$exported/value.tampered"
mv "$exported/value.tampered" "$exported/warm/value.xi"
(cd "$exported" && "$X2C" translate -q --out-dir warm unit.x)
grep -q 'return 9;' "$exported/warm/unit.c" ||
  fail "a tampered public definition did not reach replay"
echo 'macro Expression $exported.value() => 8;' >"$exported/value.x"
(cd "$exported" && "$X2C" translate -q --out-dir warm unit.x)
grep -q 'return 8;' "$exported/warm/unit.c" ||
  fail "an edited public macro kept its stale interface"

# Case 15: public meta functions have one runtime body in their provider.
# Included declarations support compile-time and runtime calls from all units.
shared="$BUILD/shared-meta"
mkdir -p "$shared"
echo 'meta int shared_twice(int n) => n * 2;' >"$shared/base.x"
printf '%s\n' '#include "base.x"' \
  'meta int shared_sum(int n) => n + shared_twice(n);' >"$shared/pack.x"
printf '%s\n' '#include "x2c.x"' '#include "pack.x"' \
  'int lib_value(void) => shared_sum(4);' >"$shared/lib.x"
printf '%s\n' '#include "x2c.x"' '#include "pack.x"' \
  'int other_value(void) => shared_sum(5);' >"$shared/other.x"
printf '%s\n' '#include "lib.x"' 'int other_value(void);' \
  'int main(void) {' \
  '  printf("%d %d %d %d\n", $shared_sum(1), shared_sum(3), lib_value(),' \
  '         other_value());' '  return 0;' '}' >"$shared/main.x"
(cd "$shared" && "$X2C" build -q --output run \
  main.x lib.x other.x pack.x base.x) ||
  fail "units that share a public meta provider did not link"
[[ $("$shared/run") == '3 9 12 15' ]] ||
  fail "a shared public meta function computed the wrong value"

# Case 16: a public meta definition reaches transitive includers. A static
# meta definition stays private under both cold collection and warm replay.
kept="$BUILD/static-meta"
mkdir -p "$kept/cold" "$kept/warm"
printf '%s\n' 'meta int kept_meta(int n) => n + 1;' \
  'meta static int kept_static(int n) => n * 3;' >"$kept/pack.x"
printf '%s\n' '#include "x2c.x"' '#include "pack.x"' \
  'int lib_value(void) => 3;' >"$kept/lib.x"
printf '%s\n' '#include "lib.x"' \
  'int unit_value(void) => kept_meta(1) + $kept_meta(1);' >"$kept/unit.x"
(cd "$kept" && "$X2C" translate -q --out-dir cold unit.x)
(cd "$kept" && "$X2C" translate -q --out-dir warm lib.x pack.x)
grep -q '"kept_meta"' "$kept/warm/pack.xi" ||
  fail "an interface omitted its public meta definition"
(cd "$kept" && "$X2C" translate -q --out-dir warm unit.x)
cmp -s "$kept/cold/unit.c" "$kept/warm/unit.c" ||
  fail "public meta replay diverged from cold compile"
printf '%s\n' '#include "lib.x"' \
  'int unit_static(void) => $kept_static(1);' >"$kept/private.x"
for out in cold-private warm; do
  mkdir -p "$kept/$out"
  if (cd "$kept" && "$X2C" translate -q --out-dir "$out" private.x) \
      >"$kept/$out-private.log" 2>&1; then
    fail "a static meta definition reached an includer ($out)"
  fi
done

# A declaration written after an include belongs to the file, even when its
# type is identical to the included declaration. Both collection paths
# retain its return type for an including unit's method call.
redeclared="$BUILD/redeclared-import"
mkdir -p "$redeclared/cold" "$redeclared/warm"
echo 'meta String kept_text(String value) => value;' \
  >"$redeclared/pack.x"
printf '%s\n' '#include "x2c.x"' '#include "pack.x"' \
  'String kept_text(String value);' >"$redeclared/lib.x"
printf '%s\n' '#include "lib.x"' \
  'int unit_value(void) => kept_text("hello").len();' >"$redeclared/unit.x"
(cd "$redeclared" && "$X2C" translate -q --out-dir cold unit.x) ||
  fail "an explicit declaration after an include lost its return type"
(cd "$redeclared" && "$X2C" translate -q --out-dir warm lib.x)
(cd "$redeclared" && "$X2C" translate -q --out-dir warm unit.x) ||
  fail "a replayed declaration after an include lost its return type"
cmp -s "$redeclared/cold/unit.c" "$redeclared/warm/unit.c" ||
  fail "a declaration after an include replayed differently"

# Declaration bounds may execute native code with provider-local state.
# Cached parents, repeated includes and serial consumers preserve cold order.
native="$BUILD/native-effects"
mkdir -p "$native/cold" "$native/warm" "$native/serial"
cat >"$native/provider.x" <<'EOF'
#pragma once
meta static int count = 0;
meta int cache_next(void) { return ++count; }
int first[$cache_next()];
int second[$cache_next()];
EOF
cat >"$native/parent.x" <<'EOF'
#pragma once
#include "provider.x"
int third[$cache_next()];
EOF
for unit in a b; do
  cat >"$native/$unit.x" <<'EOF'
#include "parent.x"
#include "provider.x"
int answer(void) => $cache_next();
EOF
done
"$X2C" translate -j1 --out-dir "$native/cold" "$native/a.x" >/dev/null
"$X2C" translate -j1 --out-dir "$native/warm" \
  "$native/provider.x" "$native/parent.x" >/dev/null
for repeat in 1 2; do
  "$X2C" translate -j1 --out-dir "$native/warm" "$native/a.x" >/dev/null
  cmp "$native/cold/a.c" "$native/warm/a.c" ||
    fail "native declaration effects changed with interface replay"
done
"$X2C" translate -j1 --out-dir "$native/serial" \
  "$native/a.x" "$native/b.x" >/dev/null
for unit in a b; do
  grep -q 'return 4;' "$native/serial/$unit.c" ||
    fail "native declaration effects changed between units"
done

# Native arrays use the same per-unit reset as mutable meta scalars.
cat >"$native/arrays.x" <<'EOF'
#pragma once
meta static int seed = 0;
meta static int start(void) => ++seed + 2;
meta static int counts[2][2] = {{0, 1}, [1] = {2, 3}};
meta static struct { int value; } records[2] = {{4}, {5}};
meta static char chars[8] = "abc";
meta static int inferred[] = {1, 2, 3};
meta static char text[] = "abc";
meta static int dynamic[2] = {start(), start() + 1};
meta static int dynamic_inferred[] = {start(), start()};
meta int arrays_next(void) {
  if (seed != 4 || dynamic_inferred[0] != 5 ||
      dynamic_inferred[1] != 6 ||
      (counts[1][1] == 3 && chars[7])) return 999;
  chars[7] = 1;
  return ++counts[1][1] + ++records[1].value + ++chars[0] +
         ++inferred[2] + ++text[0] + ++dynamic[0];
}
EOF
for unit in aa bb; do
  printf '#include "arrays.x"\nint %s[$arrays_next()];\n' "$unit" >"$native/$unit.x"
done
for jobs in 1 2; do
  mkdir -p "$native/arrays-$jobs"
  "$X2C" translate -j"$jobs" --out-dir "$native/arrays-$jobs" \
    "$native/aa.x" "$native/bb.x" >/dev/null
  for unit in aa bb; do
    grep -q "int $unit\[220\];" "$native/arrays-$jobs/$unit.c" ||
      fail "mutable meta arrays did not reset with $jobs workers"
  done
done

# Main-unit full-parse dependencies of non-inline functions must not leak into
# the unit's cached interface entry or any consumer's depfile, even when the
# unit also publishes a public inline function whose body promotes a static
# type. Verify byte-identical consumer depfiles across cold, warm, parallel
# translate, and `x2c build -j4` persistent workers.
inline_dep="$BUILD/inline-dep-parity"
mkdir -p "$inline_dep/src" "$inline_dep/cold" "$inline_dep/batch" \
  "$inline_dep/warm" "$inline_dep/par"
printf 'non-inline payload\n' >"$inline_dep/src/body-only.txt"
cat >"$inline_dep/src/provider.x" <<'EOF'
#pragma once
#include "x2c.x"
static typedef struct ProviderPrivate { int value; } ProviderPrivate;
inline int provider_inline(int x) {
  ProviderPrivate p = {x + 1};
  return p.value;
}
String provider_body(void) => $x2c_embed_text("body-only.txt");
EOF
cat >"$inline_dep/src/consumer.x" <<'EOF'
#include "provider.x"
int consumer_value(int x) => provider_inline(x);
EOF
for extra in c1 c2 c3 c4; do
  printf '#include "provider.x"\nint %s_value(int x) => provider_inline(x);\n' \
    "$extra" >"$inline_dep/src/$extra.x"
done
cat >"$inline_dep/src/main.x" <<'EOF'
#include "provider.x"
int consumer_value(int x);
int main(void) => consumer_value(2) == 3 && provider_body().len() > 0 ? 0 : 1;
EOF
norm_dep() { sed 's/^[^:]*:/target:/' "$1"; }
(cd "$inline_dep" && "$X2C" translate -q --out-dir cold src/consumer.x)
! grep -Fq 'body-only.txt' "$inline_dep/cold/consumer.d" ||
  fail "cold consumer depfile unexpectedly recorded non-inline embed"
norm_dep "$inline_dep/cold/consumer.d" >"$inline_dep/cold.norm"
(cd "$inline_dep" && "$X2C" translate -q -j1 --out-dir batch \
  src/provider.x src/consumer.x)
grep -Fq 'body-only.txt' "$inline_dep/batch/provider.d" ||
  fail "provider depfile missed its own non-inline embed"
! grep -Fq 'body-only.txt' "$inline_dep/batch/provider.xi" ||
  fail "provider interface recorded a main-unit non-inline embed"
norm_dep "$inline_dep/batch/consumer.d" >"$inline_dep/batch.norm"
cmp -s "$inline_dep/cold.norm" "$inline_dep/batch.norm" ||
  fail "serial batch consumer depfile diverged from cold translate"
(cd "$inline_dep" && "$X2C" translate -q --out-dir warm src/provider.x &&
  "$X2C" translate -q --out-dir warm src/consumer.x)
norm_dep "$inline_dep/warm/consumer.d" >"$inline_dep/warm.norm"
cmp -s "$inline_dep/cold.norm" "$inline_dep/warm.norm" ||
  fail "warm interface consumer depfile diverged from cold translate"
(cd "$inline_dep" && "$X2C" translate -q -j4 --out-dir par \
  src/provider.x src/consumer.x src/c1.x src/c2.x src/c3.x src/c4.x)
norm_dep "$inline_dep/par/consumer.d" >"$inline_dep/par.norm"
cmp -s "$inline_dep/cold.norm" "$inline_dep/par.norm" ||
  fail "parallel translate consumer depfile diverged from cold translate"
(cd "$inline_dep" && "$X2C" build -q -j1 -c --build-dir bd-cold \
  -Xcc -iquote -Xcc warm src/consumer.x)
(cd "$inline_dep" && "$X2C" build -q -j4 --build-dir bd-par \
  --output app src/provider.x src/consumer.x \
  src/c1.x src/c2.x src/c3.x src/c4.x src/main.x)
"$inline_dep/app" || fail "inline-dep-parity program failed"
cold_bd=$(find "$inline_dep/bd-cold" -name consumer.d | head -1)
par_bd=$(find "$inline_dep/bd-par" -name consumer.d | head -1)
[[ -n $cold_bd && -n $par_bd ]] || fail "build depfiles missing"
! grep -Fq 'body-only.txt' "$par_bd" ||
  fail "x2c build -j4 consumer depfile inherited non-inline embed"
norm_dep "$cold_bd" >"$inline_dep/cold-bd.norm"
norm_dep "$par_bd" >"$inline_dep/par-bd.norm"
cmp -s "$inline_dep/cold.norm" "$inline_dep/cold-bd.norm" ||
  fail "cold build consumer depfile diverged from cold translate"
cmp -s "$inline_dep/cold-bd.norm" "$inline_dep/par-bd.norm" ||
  fail "x2c build -j4 consumer depfile diverged from cold build"

echo "header cache probes passed"
