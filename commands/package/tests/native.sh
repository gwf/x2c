#!/bin/sh
# Build the bind smoke-test library from a pinned local upstream archive.
set -eu
x2c=$1
scratch=$2
repo=$(cd "$(dirname "$0")/../../.." && pwd -P)
mkdir -p "$scratch/author/upstream" "$scratch/client"
cd "$scratch"
scratch=$(pwd -P)
export X2C_DEPS_DIR="$scratch/cache"
export X2C_CACHE_DIR="$scratch/compiler-cache"
if test "$(uname -s)" = Darwin; then
  mkdir host-tools
  ln -s /usr/bin/python3 host-tools/python3
  export PATH="$scratch/host-tools:$PATH"
fi
cp "$repo"/commands/bind/tests/feed.[ch] author/upstream/
cp "$repo/commands/bind/tests/consumer.x" client/main.x
(cd author && tar czf upstream.tar.gz upstream)
"$x2c" bind --package feed --header author/upstream/feed.h -o author/feed
mv author/feed/src/feed.x author/feed/src/bindings.x
cat >author/feed/src/feed.xp <<'X2C'
#include "bindings.x"
int layout_number(void):
  return 4
X2C
cat >>author/feed/src/bindings.x <<'X2C'
meta int native_number(int n);
int native_number(int n) => n + 1;
meta int field_number(void) {
  feed_stats counts = {.items = 36};
  return counts.items;
}
macro Expression $feed.native_number() using native_number => native_number(1);
macro Expression $feed.field_number() using field_number => field_number();
X2C
cat >author/feed/Makefile <<'MAKE'
PACKAGE := feed
DEPENDENCY_PREFIX_VAR := FEED_PREFIX
include ../package.mk
PACKAGE_X_FLAGS += --x-include-dir $(FEED_PREFIX)/include
PACKAGE_C_FLAGS := --c-include-dir src --c-include-dir $(FEED_PREFIX)/include
PACKAGE_LINK := --x-include-dir $(PACKAGE_DEPS)/include $(PACKAGE_DEPS)/lib/libfeed.a
MAKE
sha=$(shasum -a 256 author/upstream.tar.gz | cut -d' ' -f1)
cat >author/feed/dependency.json <<JSON
{
  "schema": 1, "name": "feed", "version": "1.0",
  "sources": [{"name": "feed", "url": "file://$scratch/author/upstream.tar.gz",
               "root": "upstream", "sha256": "$sha"}],
  "steps": [
    {"argv": ["{cc}", "-c", "{source_feed}/feed.c", "-o", "feed.o"]},
    {"argv": ["{ar}", "rcs", "{prefix}/lib/libfeed.a", "feed.o"]}
  ],
  "copies": [{"from": "{source_feed}/feed.h", "to": "{prefix}/include/feed.h"}],
  "receipts": ["{prefix}/include/feed.h", "{prefix}/lib/libfeed.a"]
}
JSON
"$x2c" install "$scratch/author/feed"
pkg=$("$x2c" env home)/packages/feed
test -f "$pkg/builds/libfeed.a"
test -f "$pkg/builds/feed.module"
grep -Fxq -- '--x-include-dir' "$pkg/builds/feed.native.rsp"
mv author author.offline
cat >client/x2c.toml <<'TOML'
[target.client]
sources = ["main.x"]
TOML
cd client
# The consumer can read the installed package and the isolated shared cache.
# On macOS also deny file reads from the checkout and the author's sources.
consumer() {
  if test "$(uname -s)" = Darwin; then
    sandbox-exec -p "(version 1)(allow default)(deny file-read* (subpath \"$repo\") (subpath \"$scratch/author.offline\"))" "$@"
  else
    "$@"
  fi
}
cat >qualifier.x <<'SOURCE'
import "feed";
char *message(void) { return feed_strerror(0); }
SOURCE
if consumer "$x2c" translate --no-interfaces --out-dir cold qualifier.x >cold.log 2>&1; then
  echo "lost const on feed_strerror" >&2
  exit 1
fi
grep -Fq 'cannot convert const char * to char *' cold.log
cat >feed-calculation.x <<'X2C'
import "feed" as f;
int main(void) { printf("%d\n", $feed.native_number() + $feed.field_number() + f.layout_number()); }
X2C
consumer "$x2c" run -q feed-calculation.x >meta.out
printf '42\n' | cmp - meta.out
cat meta.out
consumer "$x2c" build -q --output client
consumer ./client >actual
printf '3 items\nbeta, ok\n' >expected
cmp expected actual
cat actual
"$x2c" remove -q feed
cd "$scratch/author.offline/feed"
printf 'build:\n\t@mkdir -p builds; touch builds/libfeed.a\n' >Makefile
if "$x2c" install "$PWD" 2>missing; then exit 1; else test "$?" = 2; fi
grep -Fq 'did not produce builds/feed.native.rsp' missing
test ! -e "$pkg"
