#!/usr/bin/env bash
# Whole games by scripted players in different styles, side by side, plus random button mashing.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
odin test game -define:QA_SOAK=true -define:ODIN_TEST_THREADS=7 -o:minimal -out:build/game_soak \
	-define:ODIN_TEST_NAMES=game.soak_keen_1,game.soak_keen_2,game.soak_keen_3,game.soak_relaxed_1,game.soak_relaxed_2,game.soak_relaxed_3,game.soak_away_1,game.soak_away_2,game.soak_hold_1,game.soak_hold_2,game.soak_sweeps_1,game.soak_sweeps_2,game.soak_no_phone_1,game.soak_lets_them_1,game.soak_mash_1,game.soak_mash_2,game.soak_mash_3 2>&1 |
	grep -vE '^\[INFO|^$'
