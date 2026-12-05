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
consumer "$x2c" build -q --output client
consumer ./client >actual
printf '3 items\nbeta, ok\n' >expected
cmp expected actual
cat actual
"$x2c" remove -q feed
