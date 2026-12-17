#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
builds/0/x2c help web | grep -F 'x2c web preview PUBLIC'
