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
play :: proc(g: ^Game, secs, gap: f32) {
	wait: f32
	for t: f32 = 0; t < secs; t += DT {
		update(g, DT)
		take_sounds(g)
		wait -= DT
		if wait > 0 {continue}
		switch {
		case g.held == 0 && stock(g) > 0 && g.facing != .North:
			press(g, .Turn_Left)
			wait = gap
		case g.facing == .North && g.held == 0 && stock(g) > 0:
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
	testing.expect_value(t, g.held + stock(&g), TOTAL)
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
		testing.expect_value(t, g.handed + in_hands(g) + stock(g), TOTAL)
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
	testing.expect_value(t, g.held, HAND_MAX)
	g.held = 0
	press(g, .Action)
	testing.expect_value(t, g.held, HAND_MAX)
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
	testing.expect_value(t, h.handed + in_hands(&h) + stock(&h), TOTAL)
	bad := s
	bad.handed = TOTAL + 1
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.version = 9
	testing.expect(t, !from_save(&h, bad, 1))
	bad = s
	bad.time = transmute(f32)u32(0x7fc00000) // not a number
	testing.expect(t, !from_save(&h, bad, 1))
}

// How long a run takes at a person's pace. Prints; it only fails if a run never ends.
@(test)
pacing :: proc(t: ^testing.T) {
	g := started(31)
	next := 5
	for m in 1 ..= 600 {
		play(g, 60, 0.6)
		if m == 1 || m == next || g.handed == TOTAL {
			fmt.printfln("minute %d: %d handed, %d by you, %d joined", m, g.handed, g.by_you, g.joined)
			if m == next {next *= 2}
		}
		if g.handed == TOTAL {break}
	}
	testing.expect_value(t, g.handed, TOTAL)
}
