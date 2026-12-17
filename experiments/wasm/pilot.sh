#!/usr/bin/env bash
# Run after make build-safe and make wasm-runtime.
set -euo pipefail

cd "$(dirname "$0")/../.."
out=$(mktemp -d /tmp/x2c-wasm-pilot.XXXXXXXX)
trap 'rm -rf "$out"' EXIT

stem="$out/magic-compile-time"
tools/wasm-build examples/magic/compile-time.x "$stem"
node --input-type=module -e \
  "import('file://$stem.js').then(m => m.default())" > "$stem.stdout"
diff -u examples/expected/magic-compile-time.stdout "$stem.stdout"
