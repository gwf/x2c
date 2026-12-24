#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export X2C_DEPS_DIR="${X2C_DEPS_DIR:-$PWD/builds/lab-deps}"
make -f Makefile -f device-lab/web.mk builds/web/device.js
mkdir -p builds/device-lab
cp device-lab/public/* web/file-picker.mjs builds/web/device.js builds/web/device.wasm builds/device-lab/
node device-lab/samples.mjs
