#!/usr/bin/env bash
# Optional. Check the helper's per-call query cache on the wire.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d /tmp/x2c-meta-query.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
export X2C_CACHE_DIR="$work/cache"

cat >"$work/query.x" <<'EOF'
#include "x2c.x"
#include "meta.x"

meta int check(int fresh) {
  int a = Type.is_text(%("String"));
  int b = Type.is_text(%("String"));
  if (fresh) x2c_binding_fresh("probe");
  int c = Type.is_text(%("String"));
  return 100 * a + 10 * b + c;
}
int answer(void) => $check(0);
EOF
"${X2C:-$root/builds/0/x2c}" translate -q --out-dir "$work" "$work/query.x"

# Supply the compiler's answers on fd 3 and check every frame on fd 4.
frames() {
  local message
  for message in "$@"; do
    printf '%d\n%s' "${#message}" "$message"
  done
}

call='(call 1 "check" (0) ())'
query='(query "Type_is_text" (("String")))'
# Reuse even a false answer. A new call starts empty and a fresh binding
# invalidates earlier answers. A nested call interrupts the outer query,
# so the outer call must ask again after receiving its first answer.
frames "$call" '(answer 0)' \
  '(call 1 "check" (1) ())' '(answer 1)' '(answer ())' '(answer 0)' \
  "$call" "$call" '(answer 1)' '(answer 0)' '(answer 1)' '(quit)' |
  "$X2C_CACHE_DIR"/meta/project-*/helper 3<&0 4>"$work/replies"

frames "$query" '(value 0)' \
  "$query" '(query "x2c_binding_fresh" ("probe"))' "$query" '(value 110)' \
  "$query" "$query" '(value 111)' "$query" '(value 11)' |
  diff -u - "$work/replies"
