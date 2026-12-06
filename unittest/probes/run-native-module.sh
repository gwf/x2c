#!/usr/bin/env bash
# Build a real host and verify module loading, retention, and cache publication.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
x2c=${X2C:-"$root/builds/0/x2c"}
src="$root/unittest/probes/native-module"
work=$(mktemp -d "${TMPDIR:-/tmp}/x2c-native-module.XXXXXX")
trap 'rm -rf "$work"' EXIT
export X2C_SCOPE_ACCOUNTING=1 X2C_CACHE_DIR="$work/cache"
cd "$work"
"$x2c" build --plain --export-runtime -o host "$src/host.x"
"$x2c" build --plain -o ordinary "$src/host.x"
host="$work/host"
if [[ $(uname) == Darwin ]]; then
  if "$x2c" build --plain --kind module -o missing.so "$src/functions.x" \
      >missing.log 2>&1; then exit 1; fi
  grep -F -- '--loader <host-exe>' missing.log >/dev/null
fi
for name in functions descriptors registered; do
  "$x2c" build --plain --kind module --loader "$host" -o "$name.so" "$src/$name.x"
done
./ordinary ordinary functions.so
awk 'BEGIN { print "long version(void) => 31;"; for (i=1;i<50;i++) print "// cold input" }' >change.x
./host live functions.so change.x descriptors.so registered.so
perl -pe 's/x2c-module-stamp:[0-9a-f]{16}/x2c-module-stamp:0000000000000000/g' \
  functions.so >mismatch.so
./host mismatch mismatch.so
# A file replaced before the child reads it must not publish under its old hash.
mkdir -p alternate/bin
cat >alternate/bin/x2c <<'SH'
#!/bin/sh
if test ! -e "$CHANGED"; then
  touch "$CHANGED"
  printf '%s\n' 'long version(void) => 79;' >"$EDITED"
fi
unset X2C_HOME
exec "$REAL_X2C" "$@"
SH
chmod +x alternate/bin/x2c
printf '%s\n' 'long version(void) => 13;' >race.x
export CHANGED="$work/changed" EDITED="$work/race.x" REAL_X2C="$x2c"
X2C_HOME="$work/alternate" ./host changed race.x
echo "native module host, ordinary host, stamp refusal and edited source passed"
