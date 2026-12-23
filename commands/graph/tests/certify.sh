#!/bin/sh
set -eu

cd "$(dirname "$0")/../../.."
tool=builds/0/libexec/x2c-graph
fixtures=commands/graph/tests/fixtures
tmp=${TMPDIR:-/tmp}/x2c-certify-tests.$$
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

certify_check() {
  expected=$1
  root=$2
  shift 2
  if $tool certify --root "$root" "$@" >"$tmp/certify-$root"; then
    actual=0
  else
    actual=$?
  fi
  if [ "$actual" -ne "$expected" ]; then
    echo "certify $root exited $actual, expected $expected" >&2
    cat "$tmp/certify-$root" >&2
    exit 1
  fi
  tr '\n' ' ' <"$tmp/certify-$root" | sed 's/  */ /g' \
    >"$tmp/certify-$root-line"
}

check_regions() {
  certify_check 1 certify_frame_store "$fixtures/certify.x"
  grep -q 'violation .*certify_frame_store.*region' \
    "$tmp/certify-certify_frame_store-line"
  certify_check 3 certify_unknown_frame_store "$fixtures/certify.x"
  grep -q 'stored through an unknown pointer' \
    "$tmp/certify-certify_unknown_frame_store-line"
  certify_check 0 certify_safe "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_safe-line"
  grep -q '(obstacles)' "$tmp/certify-certify_safe-line"
  certify_check 0 certify_scalar_rows "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_scalar_rows-line"
  certify_check 0 certify_wide_scoped "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_wide_scoped-line"
  certify_check 1 certify_wide_dangle "$fixtures/certify.x"
  grep -q 'violation .*certify_wide_dangle.*region' \
    "$tmp/certify-certify_wide_dangle-line"
  certify_check 0 certify_pure_branch "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_pure_branch-line"
  certify_check 0 certify_conditional_alloc "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_conditional_alloc-line"
  certify_check 1 certify_conditional_dangle "$fixtures/certify.x"
  grep -q 'violation .*certify_conditional_dangle.*region' \
    "$tmp/certify-certify_conditional_dangle-line"
  certify_check 1 certify_conditional_store "$fixtures/certify.x"
  grep -q 'violation .*certify_conditional_store.*region' \
    "$tmp/certify-certify_conditional_store-line"
}

check_printf() {
  certify_check 0 certify_literal_printf "$fixtures/certify.x"
  grep -q '(assumptions (native "printf" (summary 0 ())))' \
    "$tmp/certify-certify_literal_printf-line"
  certify_check 0 certify_file_printf "$fixtures/certify.x"
  grep -q '(assumptions (native "File_printf" (summary 0 ())))' \
    "$tmp/certify-certify_file_printf-line"
  certify_check 3 certify_write_printf "$fixtures/certify.x"
  grep -q 'call has no project body or lifetime effect contract' \
    "$tmp/certify-certify_write_printf-line"
  certify_check 3 certify_escaped_printf "$fixtures/certify.x"
  grep -q 'call has no project body or lifetime effect contract' \
    "$tmp/certify-certify_escaped_printf-line"
  certify_check 3 certify_dynamic_printf "$fixtures/certify.x"
  grep -q 'call has no project body or lifetime effect contract' \
    "$tmp/certify-certify_dynamic_printf-line"
}

check_escapes() {
  certify_check 1 certify_index_escape "$fixtures/certify.x"
  grep -q 'violation .*certify_index_escape.*region' \
    "$tmp/certify-certify_index_escape-line"
  certify_check 0 certify_nested "$fixtures/certify.x"
  grep -q '(status proved)' "$tmp/certify-certify_nested-line"
  certify_check 1 certify_dangle "$fixtures/certify.x"
  grep -q 'violation .*certify_dangle.*region' \
    "$tmp/certify-certify_dangle-line"
  certify_check 0 certify_transfer "$fixtures/certify.x"
  grep -q 'transferred storage must be released by its destination' \
    "$tmp/certify-certify_transfer-line"
}

check_obstacles() {
  certify_check 3 certify_unclosed "$fixtures/certify.x"
  grep -q 'region opening and lexical closing do not match' \
    "$tmp/certify-certify_unclosed-line"
  certify_check 3 certify_native_call "$fixtures/certify.x"
  grep -q 'call has no project body or lifetime effect contract' \
    "$tmp/certify-certify_native_call-line"
  certify_check 0 certify_native_call \
    --contracts "$fixtures/certify-native.effects" "$fixtures/certify.x"
  grep -q '(assumptions (native "certify_native" (summary 0 ())))' \
    "$tmp/certify-certify_native_call-line"
  certify_check 3 certify_pointer_arithmetic "$fixtures/certify.x"
  grep -q 'pointer arithmetic is outside the lifetime model' \
    "$tmp/certify-certify_pointer_arithmetic-line"
  certify_check 3 certify_pointer_cast "$fixtures/certify.x"
  grep -q 'pointer cast is outside the lifetime model' \
    "$tmp/certify-certify_pointer_cast-line"
  certify_check 3 certify_indirect "$fixtures/certify.x"
  grep -q 'call has no project body or lifetime effect contract' \
    "$tmp/certify-certify_indirect-line"
  certify_check 3 certify_missing "$fixtures/certify.x"
  grep -q 'selected root is unresolved' \
    "$tmp/certify-certify_missing-line"
  certify_check 3 certify_aggregate "$fixtures/certify.x"
  grep -q 'aggregate return may hide a borrowed pointer' \
    "$tmp/certify-certify_aggregate-line"
  certify_check 3 certify_top_root "$fixtures/certify-top.x"
  grep -q 'file-scope execution is outside the region walk' \
    "$tmp/certify-certify_top_root-line"
}

# A header the host cannot find may declare anything, wherever an active
# include names it. Text that only looks like a directive names nothing.
check_includes() {
  dir=$tmp/includes
  mkdir -p "$dir/part"
  body='int include_root(int x) { return x + 1; }'
  printf '#include "gone.h"\n%s\n' "$body" >"$dir/direct.x"
  printf '#include "gone.h"\n' >"$dir/nested.h"
  printf '#include "nested.h"\n%s\n' "$body" >"$dir/header.x"
  printf '#include "gone.h"\n%s\n' "$body" >"$dir/part/lost.x"
  printf 'module {\n  "part/lost.x"\n}\n' >"$dir/module.x"
  for unit in direct header module; do
    certify_check 3 include_root "$dir/$unit.x" 2>"$tmp/includes.err"
    grep -q 'preprocessing failed, so included code is unknown' \
      "$tmp/certify-include_root-line"
    grep -q 'gone\.h' "$tmp/includes.err"
  done
  printf 'typedef int Beside;\n' >"$dir/part/beside.h"
  cat >"$dir/part/text.x" <<'EOF'
#include "beside.h"
static String include_text(void) => %"
#include nothing
";
EOF
  cat >"$dir/found.x" <<'EOF'
#!/usr/bin/env x2c
#if 0
#include "gone.h"
#endif
#if __has_include("gone.h")
#include "gone.h"
#endif
#include "part/text.x"
int include_root(int x) { return x + 1; }
EOF
  certify_check 0 include_root "$dir/found.x"
}

check_target_order() {
  certify_check 1 certify_from_a "$fixtures/certify-static-a.x" \
    "$fixtures/certify-static-b.x"
  grep -q 'certify-static-a.x" "certify_static"' \
    "$tmp/certify-certify_from_a-line"
  certify_check 0 certify_from_b "$fixtures/certify-static-a.x" \
    "$fixtures/certify-static-b.x"
  cp "$tmp/certify-certify_from_b" "$tmp/certify-static-order"
  certify_check 0 certify_from_b "$fixtures/certify-static-b.x" \
    "$fixtures/certify-static-a.x"
  cmp "$tmp/certify-static-order" "$tmp/certify-certify_from_b"
  # Both file scopes reach the shared call; the first in target order wins.
  certify_check 3 certify_tie_root "$fixtures/certify-tie-b.x" \
    "$fixtures/certify-tie-a.x"
  tie_path='tie-a.x" "<top-level>") (target "[^"]*tie-b.x" '
  tie_path="$tie_path\"certify_tie_shared\")"
  grep -q "$tie_path" "$tmp/certify-certify_tie_root-line"
}

# Invalid input and failed parsing exit 2, apart from a violation's 1.
certify_rejects() {
  status=0
  $tool certify --root "$@" >"$tmp/certify-invalid.out" \
    2>"$tmp/certify-invalid.err" || status=$?
  if [ "$status" -ne 2 ]; then
    echo "certify $1 exited $status, expected 2" >&2
    exit 1
  fi
}

check_contracts() {
  cat >"$tmp/certify-invalid.effects" <<'EOF'
(native "xmalloc" (summary 0 ()))
EOF
  certify_rejects certify_safe --contracts "$tmp/certify-invalid.effects" \
    "$fixtures/certify.x"
  test ! -s "$tmp/certify-invalid.out"
  grep -q 'invalid or duplicate native contract' "$tmp/certify-invalid.err"
  cat >"$tmp/certify-invalid.effects" <<'EOF'
(native "certify_native" (summary 0 ()))
(native "certify_native" (summary 0 ()))
EOF
  certify_rejects certify_native_call \
    --contracts "$tmp/certify-invalid.effects" "$fixtures/certify.x"
  grep -q 'invalid or duplicate native contract' "$tmp/certify-invalid.err"
  cat >"$tmp/certify-invalid.effects" <<'EOF'
(native "certify_safe" (summary 0 ()))
EOF
  certify_rejects certify_safe --contracts "$tmp/certify-invalid.effects" \
    "$fixtures/certify.x"
  grep -q 'contract shadows source function' "$tmp/certify-invalid.err"
  certify_rejects certify_safe --contracts "$tmp/missing.effects" \
    "$fixtures/certify.x"
  certify_rejects certify_safe "$fixtures/malformed.x"
}

. commands/parallel.sh
for check in regions printf escapes obstacles includes target_order contracts
do
  parallel_start "certify_$check" "check_$check"
done
parallel_wait
