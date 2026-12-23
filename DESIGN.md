# Design

The ending is not in this file, because this repo is public: it is in the vault's note on the game.

## The user's decisions (December 22, 2026)

- "using the same sort of visuals as vhs bootlegger. but in this case, you have paper flyers and yer handing
  them out to npcs. and you have hand out 100,000 of them."
- "Upgrades and helpers": an incremental, not 100,000 by hand.
- Nobody knows what the flyers are for, until the player reads the last one (what it says: the vault).
- Title: "Canvasser of SPLORR!!" (the first playable's working title was Flyer Distributor of SPLORR!!).
- Helpers come from people who took a flyer: "They read the flyer". The game never says why they join.

## First playable (December 22, 2026; Claude's choices, all provisional)

- Load the Truck's controls: a grid, four facings, one action button.
- A 12 by 4 pavement with shops behind, a road, and a far pavement. People walk past on both.
- Hold a flyer out to whoever is in reach (two cells ahead). 62% take it, 20% refuse, the rest pretend not to
  see you. Nobody is asked twice, except someone who wants another for their mother.
- Takers walk on, stop, read it, then react: laugh, cry, run, "Finally.", "I knew it.", look back at you, or
  drop it. Dropped flyers still count and stay on the ground (the newest 160).
- 50 in hand; 20 cartons of 5,000 against the wall, which empty from the top.
- The 25th flyer onward, the first reader joins for certain; after that a few of those who read one from the
  player's own hand.
- Helpers fetch 40 at a time from the cartons and work five places across the road, so they never ask the
  player's passers-by first. Everyone after the fifth takes a stack, walks off the street, and hands out
  flyers at a steady rate from then on, straight from the cartons.
- Saved in `localStorage` every second: the counts, not the positions of people.

## Upgrades (December 22, 2026; the user said "Upgrades", the rest is Claude's and provisional)

- Every flyer anyone hands out pays $1. Cash is flyers handed out less what has been spent.
- Upgrades are bought from a phone box by the cartons. It rings when there is something new. Nobody says who is
  on the other end.
- Eleven upgrades, in `game/upgrades.odin`: a bigger stack (to 500), a better opening line, a quicker arm, more
  readers joining in, busier places (bus stop, station, stadium, each drawn on the street), handing to up to four
  people at once, faster helpers, helpers' own flyers recruiting, windscreen wipers, letterboxes, and a plane.
- Slower growth than the first playable to make room for them: 0.6% of the player's readers join at first (up to
  2.5%), and helpers elsewhere hand out 0.10 a second (up to 0.23).
- The `pacing` test's scripted player, which never pauses and buys the cheapest thing at once, buys something
  every three to five minutes and finishes in about 1 hour 36 minutes. A person will take longer.
- Saves from before the phone still load; everything handed out so far counts as money.

## The last flyer (December 22, 2026; built at the user's "Build it", the details are Claude's)

- Everyone else runs out one short of 100,000. The last one waits in the last carton for the player, who reads
  it, can read it again, and then has to hand it out. Nobody refuses that one.
- What it says is scrambled in `game/page_text.odin` (made by `tools/scramble.py`), so that reading the source does
  not spoil it. The plain text and how it is put together are in the vault.
- Then the run's totals, a van with twenty more cartons, and a new run from nothing.
- Saves from before this still load.

## QA pass (December 22, 2026)

`tools/qa-soak.sh` plays ten whole games in five styles through real commands, and mashes buttons at random.

- Fixed: with the cartons empty and nothing in hand, the player could wait up to four minutes for the helpers across
  the road to hand out their last stacks. They now bring them back to the cartons.
- Every style finishes: 93 to 104 minutes for a keen player, 104 to 116 relaxed, 132 to 150 away half the time, about
  6 hours without ever answering the phone.
- A run was 6,000 to 11,000 button presses. **The user, December 22, 2026: "Yes, hold Space".** Held down, the action
  button (Space, Enter, a click or touch low in the middle, A on a gamepad) keeps handing out at the arm's speed. It
  does only that: the cartons, the phone and the last flyer each want a press. A run is then about 600 presses and
  takes as long as a keen player's.
- For the user (since answered, see Litter): $24,600 is left with nothing to buy; the longest gap
  with nobody joining and nothing bought is about four minutes for a keen or relaxed player.

## Litter (December 23, 2026)

The money sink. The user: "i like the street sweeper idea, but lets also have occasional fines for litter."
Rules in `game/litter.odin`.

- **Litter** is what people drop, and with the plane, one in twelve of what it drops. Up to 160 on the ground.
- **The warden** (red) comes every 3 to 5 minutes once 500 are handed out, counts what is on the ground beside the
  player and fines them per flyer: $1 each at first, about $40 by the end. Under ten on the ground: "Very tidy."
- **A fine is at most a quarter of the cash, and a quarter of what came in since the last visit.** Without the second
  limit a player who leaves it to the helpers is fined faster than they can save and never finishes (found by
  `tools/qa-soak.sh`).
- **The sweeper** (blue) is rung for from the phone, last above "Hang up", for half of what the ground is worth to
  the warden. One pass from end to end; people go on dropping them behind.
- Over whole games: a player who never sweeps is fined about $7,000 to $18,000; one who sweeps often pays about $10,500
  for 25 sweeps and $3,000 in fines. Everything can still be bought, with $4,000 to $18,000 left where it was $24,600.

## Not built yet

Starting over in the middle of a run, picking litter up, music, the "Send feedback" link, a cover and screenshots.
