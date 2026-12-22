#!/usr/bin/env bash
# Native tests for the rules, and at the same time a wasm type check of the web layer. The tests build at
# -o:minimal: a higher level takes over half a minute to compile and saves a few seconds of running.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
odin check src/web -collection:fly=. -target:js_wasm32 -vet-shadowing -vet-unused &
check=$!
odin test game -define:ODIN_TEST_THREADS=4 -o:minimal -out:build/game_test
wait "$check"
