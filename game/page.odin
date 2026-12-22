// The last flyer. Everyone else runs out one short of TOTAL; the last one waits in the last carton for the
// player, who can read it, and then has to hand it out like the rest. What it says is scrambled in
// page_text.odin; the plain text is in the vault.
package game

PAGE_TITLE :: 0
PAGE_START :: 1 // two lines always there, then one if anyone joined and one if anything was bought
PAGE_JOINED :: 3
PAGE_BOUGHT :: 4
PAGE_END :: 5
PAGE_UPGRADES :: 6 // one each, in Upgrade order
PAGE_MAX :: 6 + len(Upgrade)

OVER_WAIT :: 6 // seconds from handing out the last one to the end card
OVER_GUARD :: 1.2 // the card ignores the button this long, for anyone still pressing it

// Nothing left anywhere but the last one.
last_waiting :: proc(g: ^Game) -> bool {return g.handed == TOTAL - 1 && g.held == 0}
last_in_hand :: proc(g: ^Game) -> bool {return g.handed == TOTAL - 1 && g.held == 1}
over :: proc(g: ^Game) -> bool {return g.handed >= TOTAL && g.over_t >= OVER_WAIT}

@(private = "file")
plain: [len(PAGE_TEXT)]u8

page_line :: proc(which: int) -> string {
	if plain[0] == 0 {for b, i in PAGE_TEXT {plain[i] = b ~ u8((i * 37 + 91) & 255)}}
	from, n := 0, 0
	for b, i in plain {
		if b != '\n' {continue}
		if n == which {return string(plain[from:i])}
		n += 1
		from = i + 1
	}
	return string(plain[from:]) if n == which else ""
}

// The lines of this run's page: the title, then the rest in order.
page :: proc(g: ^Game, out: ^[PAGE_MAX]string) -> int {
	n := 0
	add :: proc(out: ^[PAGE_MAX]string, n: ^int, which: int) {
		out[n^] = page_line(which)
		n^ += 1
	}
	add(out, &n, PAGE_TITLE)
	add(out, &n, PAGE_START)
	add(out, &n, PAGE_START + 1)
	if g.joined > 0 {add(out, &n, PAGE_JOINED)}
	if g.bought_n > 0 {add(out, &n, PAGE_BOUGHT)}
	for u in g.bought[:g.bought_n] {add(out, &n, PAGE_UPGRADES + int(u))}
	add(out, &n, PAGE_END)
	return n
}

// Another run, from the first flyer.
again :: proc(g: ^Game) {
	g^ = new_game(g.rng)
	g.phase = .Play
	sound(g, .Refill)
}
