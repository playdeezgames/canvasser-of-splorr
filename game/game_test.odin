#+build !js
package game

import "core:fmt"
import "core:testing"

DT :: f32(1.0 / 60)

started :: proc(seed: u64) -> ^Game {
	g := new(Game, context.temp_allocator)
	g^ = new_game(seed)
	press(g, .Action)
	return g
}

// Plays like a person: offers to whoever is in reach, a press at most every gap seconds, and turns to the
// cartons when out. Ends facing the street.
play :: proc(g: ^Game, secs, gap: f32, buying := false) {
	wait: f32
	for t: f32 = 0; t < secs; t += DT {
		update(g, DT)
		take_sounds(g)
		wait -= DT
		if wait > 0 {continue}
		if buying { 	// the cheapest thing on offer, as soon as there is money for it; a trip to the phone costs time
			best := -1
			for u in Upgrade {if for_sale(g, u) && (best < 0 || price(g, u) < price(g, Upgrade(best))) {best = int(u)}}
			if best >= 0 && buy(g, Upgrade(best)) {
				wait = 6
				continue
			}
		}
		switch {
		case g.reading:
			press(g, .Action)
			wait = 2
		case g.held == 0 && (stock(g) > 0 || last_waiting(g)) && g.facing != .North:
			press(g, .Turn_Left)
			wait = gap
		case g.facing == .North && g.held == 0 && (stock(g) > 0 || last_waiting(g)):
			press(g, .Action)
			wait = gap
		case g.facing != .South:
			press(g, .Turn_Left)
			wait = gap
		case target(g) >= 0:
			press(g, .Action)
			wait = gap
		}
	}
}

@(test)
start_state :: proc(t: ^testing.T) {
	g := new_game(7)
	testing.expect_value(t, g.held + boxed(&g), TOTAL)
	testing.expect_value(t, cartons_left(&g), CARTONS)
	n := 0
	for p in g.people {if p.alive {n += 1}}
	testing.expect(t, n > 10, "the street starts with people on it")
	testing.expect_value(t, g.handed, 0)
}

@(test)
no_flyer_lost_or_made :: proc(t: ^testing.T) {
	g := started(11)
	for _ in 0 ..< 20 {
		play(g, 30, 0.5)
		testing.expect(t, stock(g) >= 0)
		testing.expect_value(t, g.handed + in_hands(g) + boxed(g), TOTAL)
		testing.expect(t, g.by_you <= g.handed)
	}
	testing.expect(t, g.by_you > 100, "ten minutes hands out more than two stacks")
}

@(test)
first_one_joins :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 20 {
		g := started(seed * 977)
		for _ in 0 ..< 600 {
			play(g, 1, 0.5)
			if g.joined > 0 {break}
		}
		testing.expect(t, g.joined > 0, "someone joins within ten minutes")
		testing.expect(t, g.by_you >= FIRST_JOIN)
		play(g, 60, 0.5)
		testing.expect(t, g.handed > g.by_you, "and hands some out")
	}
}

@(test)
refill_and_limits :: proc(t: ^testing.T) {
	g := started(3)
	g.facing = .North
	testing.expect(t, facing_cartons(g))
	press(g, .Action)
	testing.expect_value(t, g.held, STACKS[0])
	g.held = 0
	press(g, .Action)
	testing.expect_value(t, g.held, STACKS[0])
	press(g, .Forward) // into the cartons
	testing.expect_value(t, g.pz, 1)
}

@(test)
nobody_asked_twice :: proc(t: ^testing.T) {
	g := started(5)
	for &p in g.people {p = {}}
	g.people[0] = {alive = true, x = 6.5, z = 2.5, lane = 2.5, dir = 1, asked = true}
	testing.expect_value(t, target(g), -1)
	g.people[0].mood = .Waiting
	g.people[0].t = 5
	testing.expect_value(t, target(g), 0)
	press(g, .Action)
	testing.expect_value(t, g.handed, 1) // someone asking for another always takes it
}

@(test)
runs_out_exactly :: proc(t: ^testing.T) {
	g := started(9)
	g.handed, g.by_you, g.joined, g.away = TOTAL - 400, 500, 8, 3
	for u in Upgrade {
		g.level[u] = CATALOGUE[u].levels
		add_bought(g, u)
	}
	for _ in 0 ..< 1200 {
		play(g, 1, 0.5)
		testing.expect(t, g.handed <= TOTAL && stock(g) >= 0)
		if g.handed == TOTAL {break}
	}
	testing.expect_value(t, g.handed, TOTAL)
	testing.expect_value(t, in_hands(g), 0)
	testing.expect_value(t, describe(g), "That was the last one.")
	play(g, 30, 0.5)
	testing.expect_value(t, g.handed, TOTAL)
	testing.expect(t, over(g))
}

@(test)
the_last_one :: proc(t: ^testing.T) {
	g := started(23)
	g.handed, g.by_you, g.joined, g.away, g.held = TOTAL - 1, 900, 9, 9, 0
	g.level[.Plane] = 1
	add_bought(g, .Plane)
	for _ in 0 ..< 600 {update(g, DT)} // nobody else may take it
	testing.expect_value(t, g.handed, TOTAL - 1)
	testing.expect_value(t, cartons_left(g), 1)
	g.facing = .North
	press(g, .Action)
	testing.expect(t, g.reading && last_in_hand(g))
	testing.expect_value(t, boxed(g), 0)
	lines: [PAGE_MAX]string
	n := page(g, &lines)
	testing.expect_value(t, n, 7)
	for l in lines[:n] {
		testing.expect(t, len(l) > 5 && len(l) < 40)
		for ch in l {testing.expect(t, ch >= ' ' && ch <= '~')}
	}
	press(g, .Forward) // lowers it and does nothing else
	testing.expect(t, !g.reading && g.pz == 1)

	// Kept through a save while still in hand.
	h: Game
	testing.expect(t, from_save(&h, to_save(g), 4))
	testing.expect(t, last_in_hand(&h))

	g.facing = .South
	for &p in g.people {p = {}}
	press(g, .Action) // nobody there: reads it again
	testing.expect(t, g.reading)
	press(g, .Action)
	g.people[0] = {alive = true, x = 6.5, z = 2.5, lane = 2.5, dir = 1, speed = 1}
	press(g, .Action)
	testing.expect_value(t, g.handed, TOTAL) // the last one is never refused
	testing.expect(t, !over(g))
	for _ in 0 ..< 60 * OVER_WAIT + 5 {update(g, DT)}
	testing.expect(t, over(g))
	press(g, .Action) // too soon
	testing.expect_value(t, g.handed, TOTAL)
	testing.expect(t, from_save(&h, to_save(g), 4))
	testing.expect(t, over(&h))
	for _ in 0 ..< 120 {update(g, DT)}
	press(g, .Action)
	testing.expect_value(t, g.handed, 0)
	testing.expect_value(t, g.level[.Plane], 0)
	testing.expect(t, g.phase == .Play)
}

@(test)
longest_page :: proc(t: ^testing.T) {
	g := started(2)
	g.joined = 1
	for i in 0 ..< len(Upgrade) {add_bought(g, Upgrade(len(Upgrade) - 1 - i))}
	lines: [PAGE_MAX]string
	testing.expect_value(t, page(g, &lines), PAGE_MAX)
	testing.expect_value(t, lines[5], page_line(PAGE_UPGRADES + int(Upgrade.Plane))) // the order they were bought in
	testing.expect_value(t, page_line(PAGE_MAX), "")
}

@(test)
held_button :: proc(t: ^testing.T) {
	g := started(41)
	g.holding = true
	for _ in 0 ..< 60 * 60 {update(g, DT)}
	testing.expect(t, g.by_you > 30, "a minute of holding hands out most of a stack")
	testing.expect(t, g.held < STACKS[0])

	g.facing = .North // the cartons want a press
	g.held = 0
	for _ in 0 ..< 60 {update(g, DT)}
	testing.expect_value(t, g.held, 0)

	g.px = PHONE_X // and so does the phone
	for _ in 0 ..< 60 {update(g, DT)}
	testing.expect(t, !g.on_phone)
	press(g, .Action)
	testing.expect(t, g.on_phone)
	spent := g.spent
	for _ in 0 ..< 120 {update(g, DT)}
	testing.expect_value(t, g.spent, spent) // holding never buys
	g.on_phone = false

	g.facing, g.px = .South, 6
	g.handed, g.held = TOTAL - 1, 1 // nor gives away the last one
	for &h in g.helpers {h = {}}
	for _ in 0 ..< 60 * 20 {update(g, DT)}
	testing.expect_value(t, g.handed, TOTAL - 1)
}

litter_game :: proc(seed: u64, handed, pieces: int) -> ^Game {
	g := started(seed)
	g.handed, g.by_you, g.held = handed, handed, 0
	for u in Upgrade {g.rung += {u}}
	for i in 0 ..< pieces {add_litter(g, f32(i % 24) - 6, 2)}
	return g
}

@(test)
warden_fines :: proc(t: ^testing.T) {
	g := litter_game(3, 20_000, 100)
	want := fine(g)
	testing.expect_value(t, want, 260)
	for i in 0 ..< 60 * 60 {
		update(g, DT)
		if g.fined > 0 {break}
	}
	testing.expect(t, g.fined >= want && g.fined < want * 2) // more may be dropped while they walk over
	testing.expect_value(t, g.fined, g.spent)
	for _ in 0 ..< 60 * 60 {update(g, DT)}
	testing.expect_value(t, g.warden.state, Warden_State.Away)

	g = litter_game(3, 20_000, 100) // never more than a quarter of what the player has
	g.spent = 19_900
	testing.expect_value(t, fine(g), 25)
	g.spent = 20_000
	testing.expect_value(t, fine(g), 0)

	g = litter_game(3, 100, 100) // nobody comes this early
	for _ in 0 ..< 60 * 60 {update(g, DT)}
	testing.expect_value(t, g.fined, 0)
	testing.expect(t, !sweeper_for_hire(g))
}

@(test)
sweeper_clears :: proc(t: ^testing.T) {
	g := litter_game(8, 20_000, 150)
	g.warden.t = 1000
	price := sweep_price(g)
	testing.expect_value(t, price, 195)
	g.px, g.facing = PHONE_X, .North
	press(g, .Action)
	press(g, .Forward) // hanging up
	press(g, .Forward) // the sweeper, just above it
	press(g, .Action)
	testing.expect(t, g.sweeper.here)
	testing.expect_value(t, g.spent, price)
	press(g, .Action) // one at a time: this row is hanging up now
	testing.expect_value(t, g.spent, price)
	testing.expect(t, !g.on_phone)
	for _ in 0 ..< 60 * 14 {update(g, DT)}
	testing.expect(t, !g.sweeper.here)
	testing.expect(t, g.litter_n < 20)
}

@(test)
litter_overflows :: proc(t: ^testing.T) {
	g := litter_game(2, 1_000, 0)
	for i in 0 ..< MAX_LITTER + 5 {add_litter(g, f32(i), 2)}
	testing.expect_value(t, g.litter_n, MAX_LITTER)
	testing.expect_value(t, g.litter[4].x, f32(MAX_LITTER + 4))
	testing.expect_value(t, g.litter[5].x, 5)
}

@(test)
leftovers_come_back :: proc(t: ^testing.T) {
	// The cartons empty and the player with none: the helpers bring theirs back within half a minute.
	g := started(77)
	g.held = 0
	for q, i in POSTS {g.helpers[i] = {alive = true, x = q.x, z = q.y, post = i, state = .Working, stack = HELPER_MAX}}
	g.handed = TOTAL - 1 - in_hands(g)
	g.by_you, g.joined = 5_000, len(POSTS)
	testing.expect_value(t, stock(g), 0)
	for _ in 0 ..< 60 * 30 {update(g, DT)}
	for h in g.helpers {testing.expect_value(t, h.stack, 0)}
	testing.expect(t, stock(g) > 0 || last_waiting(g))
	testing.expect_value(t, g.handed + in_hands(g) + boxed(g), TOTAL)
}

@(test)
helpers_never_stuck :: proc(t: ^testing.T) {
	// The player standing in every cell in turn, a helper must still get a stack and get to work.
	for z in 0 ..< GRID_D {
		for x in 0 ..< GRID_W {
			if !can_stand(x, z) {continue}
			for post in -1 ..< len(POSTS) {
				g := started(21)
				g.px, g.pz = x, z
				g.helpers[0] = {alive = true, x = 9.3, z = 2.5, post = post, state = .To_Cartons}
				ok := false
				for _ in 0 ..< 60 * 60 {
					update(g, DT)
					h := &g.helpers[0]
					if h.state == .Working || !h.alive {ok = true; break}
				}
				testing.expectf(t, ok, "player at %d,%d post %d", x, z, post)
				free_all(context.temp_allocator)
			}
		}
	}
}

@(test)
saves :: proc(t: ^testing.T) {
	g := started(13)
	play(g, 400, 0.5)
	s := to_save(g)
	h: Game
	testing.expect(t, from_save(&h, s, 99))
	testing.expect_value(t, h.handed, g.handed)
	testing.expect_value(t, helping(&h), g.joined)
	testing.expect_value(t, h.handed + in_hands(&h) + boxed(&h), TOTAL)
	bad := s
	bad.handed = TOTAL + 1
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.spent = bad.handed + 1
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.level[.Arm] = 4
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.version = 9
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.time = transmute(f32)u32(0x7fc00000) // not a number
	testing.expect(t, !from_save(&h, bad, 1))
}

@(test)
old_saves :: proc(t: ^testing.T) {
	testing.expect_value(t, offset_of(Save, spent), SAVE_1_SIZE)
	testing.expect_value(t, (offset_of(Save, bought) + 3) / 4 * 4, SAVE_2_SIZE)
	h: Game
	testing.expect(t, from_save(&h, {version = 1, handed = 300, by_you = 250, joined = 2, held = 20, time = 60}, 5, SAVE_1_SIZE))
	testing.expect_value(t, cash(&h), 300)
	testing.expect(t, !from_save(&h, {version = 1, handed = 300}, 5, size_of(Save)))
	two := Save{version = 2, handed = 900, by_you = 700, joined = 3, held = 90, spent = 100}
	two.level[.Stack], two.level[.Line] = 1, 1
	testing.expect(t, from_save(&h, two, 5, SAVE_2_SIZE))
	testing.expect_value(t, h.bought_n, 2)
	three := to_save(&h)
	testing.expect(t, from_save(&h, three, 5))
	testing.expect_value(t, offset_of(Save, fined), SAVE_3_SIZE)
	live := three
	live.version, live.fined = 3, 0
	testing.expect(t, from_save(&h, live, 5, SAVE_3_SIZE))
	testing.expect_value(t, h.bought_n, 2)
	three.fined = three.spent + 1
	testing.expect(t, !from_save(&h, three, 5))
	three.fined = 0
	three.bought[1] = three.bought[0]
	testing.expect(t, !from_save(&h, three, 5))
}

@(test)
phone :: proc(t: ^testing.T) {
	g := started(17)
	g.handed, g.by_you = 45, 45
	update(g, DT)
	testing.expect(t, g.ringing)
	for c in ([?]Command{.Strafe_Left, .Strafe_Left, .Turn_Left, .Turn_Left}) {press(g, c)}
	testing.expect(t, facing_phone(g))
	press(g, .Forward) // into the phone box
	testing.expect_value(t, g.pz, 1)
	press(g, .Action)
	testing.expect(t, g.on_phone && !g.ringing)
	press(g, .Action) // the bigger stack
	testing.expect_value(t, g.level[.Stack], 1)
	testing.expect_value(t, cash(g), 5)
	press(g, .Action) // cannot afford the next
	testing.expect_value(t, g.level[.Stack], 1)
	testing.expect_value(t, cash(g), 5)
	press(g, .Forward) // up from the top wraps to hanging up
	press(g, .Action)
	testing.expect(t, !g.on_phone)
	press(g, .Action)
	press(g, .Turn_Left)
	testing.expect(t, !g.on_phone && g.facing == .North)
}

@(test)
fan_of_flyers :: proc(t: ^testing.T) {
	g := started(5)
	for &p in g.people {p = {}}
	for i in 0 ..< 5 {g.people[i] = {alive = true, x = 6.1 + 0.2 * f32(i), z = 2.5 + 0.1 * f32(i), lane = 2.5, dir = 1}}
	out: [4]int
	testing.expect_value(t, targets(g, &out), 1)
	g.level[.Fan] = 3
	testing.expect_value(t, targets(g, &out), 4)
	last: f32 = 0
	for i in out {
		dx, dz := g.people[i].x - 6.5, g.people[i].z - 1.5
		testing.expect(t, dx * dx + dz * dz >= last)
		last = dx * dx + dz * dz
	}
	g.held = 2
	testing.expect_value(t, targets(g, &out), 2)
	press(g, .Action)
	testing.expect(t, g.held >= 0)
}

// How long a run takes at a person's pace, buying as it goes. Prints when things were bought.
@(test)
pacing :: proc(t: ^testing.T) {
	g := started(31)
	was := g.level
	next := 5
	for m in 1 ..= 400 {
		play(g, 60, 0.6, true)
		for u in Upgrade {
			if g.level[u] != was[u] {fmt.printfln("  minute %d: %v %d", m, u, g.level[u])}
		}
		was = g.level
		if m % 10 == 0 || m == next || g.handed == TOTAL {
			fmt.printfln("minute %d: %d handed, %d by you, %d joined, $%d", m, g.handed, g.by_you, g.joined, cash(g))
		}
		if g.handed == TOTAL {break}
	}
	testing.expect_value(t, g.handed, TOTAL)
}
