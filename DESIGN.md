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
- The 25th flyer onward, the first reader joins for certain; after that 1.5% of those who read one from the
  player's own hand. Helpers' flyers do not recruit yet.
- Helpers fetch 40 at a time from the cartons and work five places across the road, so they never ask the
  player's passers-by first. Everyone after the fifth takes a stack, walks off the street, and hands out
  0.35 a second from then on, straight from the cartons.
- A scripted player pressing at a person's pace finishes in about 2 hours 15 minutes with no upgrades.
- Saved in `localStorage` every second: the counts, not the positions of people.

## Not built yet

Money and upgrades, other places, the last flyer (today the game just says "That was the last one."), picking
litter up, music, the "Send feedback" link, a cover and screenshots.
