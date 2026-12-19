#!/usr/bin/env sh
# Run from anywhere. The Godot 4.3 export templates must be installed.
set -eu
cd "$(dirname "$0")/.."
output="${1:-builds/web}"
mkdir -p "$output"
"${GODOT_BIN:-godot}" --headless --export-release Web "$output/index.html"
cp web/loading.css web/loading.js "$output/"
