# CLAUDE.md

**Canvasser of SPLORR!!** (the user's title, December 22, 2026): a first-person wireframe browser game about handing out
100,000 flyers. Odin compiled to `js_wasm32`. Started December 22, 2026 from VHS Bootlegger's renderer and page.
`DESIGN.md` separates the user's decisions from provisional choices; record new rules there with the date.

- `game/`: all rules and state, no JS. The clock and the seed come in from outside. `game_test.odin` is
  `#+build !js`; its `pacing` test prints how long a run takes.
- `game/upgrades.odin`: money, the phone and the catalogue; the numbers to tune are at the top.
- `game/page.odin`, `game/page_text.odin`: the last flyer. The text is scrambled; to change it, edit the vault's copy
  and pipe it through `tools/scramble.py`. Never put the plain text in this repo.
- `src/web/main.odin`: drawing, HUD, saving, input. `web/index.html`: the canvas shim, sounds (ordered like
  `game.Sound`) and input mapping.
- `tools/qa-soak.sh`: whole games by scripted players (about a minute); run it after changing any number.
- `tools/test.sh`, `tools/build.sh` (`--size` for shipping), `tools/pages.sh` (builds `docs/`).
- The browser pane throttles frames: `memory.exports.qa_advance(secs)` steps and draws, `press(cmd)` sends a
  command (6 is the action), `qa_set(handed, by_you, joined, held)` jumps ahead, `qa_level(upgrade, level)` sets an upgrade,
  `qa_count(n)` reads counts.
- **Do not give away what the flyers say** anywhere in this repo (it is public), commit messages included, or in
  page copy, devlogs or screenshots. It is in the vault's game note (below), "The original idea" section.
- Vault: `/home/yermom/git/bok-of-splorr/splorr` (read `Home.md` first). Note: `Games/Canvasser of
  SPLORR!!.md`. GitHub Pages serves `main` `/docs` at
  https://playdeezgames.github.io/canvasser-of-splorr/: run `tools/pages.sh`, commit `docs/`, and push only when the
  user says push. Never ship unless the user says so. The local branch `before-public` holds the ending: never push it.
