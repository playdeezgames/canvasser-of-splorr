#+build !js
// Whole games by scripted players, through real commands only, looking for traps and dead stretches. Slow, so
// only with -define:QA_SOAK=true (tools/qa-soak.sh).
package game

import "core:fmt"
import "core:testing"

SOAK_DT :: f32(1.0 / 30) // half the frame rate of the tests, to save time
QA_SOAK :: #config(QA_SOAK, false)

Style :: struct {
	name:     string,
	gap:      f32, // between presses
	shop:     f32, // seconds between trips to the phone; 0 never goes
	idle:     f32, // of every ten minutes, how many are spent away from the keyboard
	hold:     bool, // keeps the button down instead of pressing for each
	sweeps:   bool, // rings for the sweeper when the warden is coming
	joinless: bool, // only the phone and the cartons: stops handing out once ten have joined
}

Bot :: struct {
	g:                  ^Game,
	wait, shop_t:       f32,
	presses, swept, sweeps: int,
	dry, dry_max:       f32, // seconds with an empty hand and nothing to do about it
}

tap :: proc(b: ^Bot, c: Command, gap: f32) {
	press(b.g, c)
	b.presses += 1
	b.wait = gap
}

face :: proc(b: ^Bot, d: Dir, gap: f32) -> bool {
	if b.g.facing == d {return true}
	tap(b, .Turn_Left if turn(b.g.facing, -1) == d else .Turn_Right, gap)
	return false
}

// Walks along row 1 by sidestepping while facing north, then acts.
stand_at :: proc(b: ^Bot, x: int, gap: f32) -> bool {
	if !face(b, .North, gap) {return false}
	if b.g.px == x {return true}
	tap(b, .Strafe_Right if x > b.g.px else .Strafe_Left, gap)
	return false
}

bot_step :: proc(b: ^Bot, s: Style) {
	g := b.g
	if g.facing != .South || g.held == 0 {g.holding = false}
	if g.reading {tap(b, .Action, 2); return}
	if g.on_phone {
		list: [len(Upgrade)]Upgrade
		n := offers(g, &list)
		best := -1
		for u, i in list[:n] {if price(g, u) <= cash(g) && (best < 0 || price(g, u) < price(g, list[best])) {best = i}}
		if s.sweeps && best < 0 && sweeper_for_hire(g) && sweep_price(g) <= cash(g) {
			if g.pick != n {tap(b, .Back, s.gap); return}
			b.swept += sweep_price(g)
			b.sweeps += 1
			tap(b, .Action, s.gap)
			return
		}
		if best < 0 {tap(b, .Turn_Left, s.gap); b.shop_t = s.shop; return}
		if g.pick != best {tap(b, .Back, s.gap); return}
		tap(b, .Action, s.gap)
		return
	}
	if s.shop > 0 && b.shop_t <= 0 && g.handed < TOTAL - 1 {
		can := false
		for u in Upgrade {if for_sale(g, u) && price(g, u) <= cash(g) {can = true}}
		if s.sweeps && g.litter_n > 80 && sweeper_for_hire(g) && sweep_price(g) <= cash(g) {can = true}
		if !can {b.shop_t = 5} else {
			if stand_at(b, PHONE_X, s.gap) {tap(b, .Action, s.gap)}
			return
		}
	}
	if g.held == 0 && (stock(g) > 0 || last_waiting(g)) {
		if stand_at(b, CARTON_X + 1, s.gap) {tap(b, .Action, s.gap)}
		return
	}
	if s.joinless && g.joined >= 10 && stock(g) > 0 {return}
	if !face(b, .South, s.gap) {return}
	if s.hold && !last_in_hand(g) {
		if !g.holding {g.holding = true; b.presses += 1}
		return
	}
	if target(g) >= 0 && g.arm <= 0 {tap(b, .Action, s.gap)}
}

run_style :: proc(t: ^testing.T, s: Style, seed: u64) {
	g := new(Game)
	defer free(g)
	g^ = new_game(seed)
	b := Bot{g = g, shop_t = 30}
	press(g, .Action)
	quiet, quiet_max, quiet_at: f32 // since something last happened: a purchase or a join, before all is bought
	was_spent, was_joined := 0, 0
	secs: f32
	for secs = 0; secs < 60 * 60 * 8 && g.handed < TOTAL; secs += SOAK_DT {
		update(g, SOAK_DT)
		take_sounds(g)
		b.wait -= SOAK_DT
		b.shop_t -= SOAK_DT
		away := s.idle > 0 && int(secs / 60) % 10 >= 10 - int(s.idle)
		if b.wait <= 0 && !away {bot_step(&b, s)}
		if g.held == 0 && stock(g) == 0 && !last_waiting(g) {b.dry += SOAK_DT; b.dry_max = max(b.dry_max, b.dry)} else {b.dry = 0}
		if g.spent != was_spent || g.joined != was_joined {quiet = 0; was_spent, was_joined = g.spent, g.joined}
		quiet += SOAK_DT
		if quiet > quiet_max {quiet_max, quiet_at = quiet, secs}
		if g.handed + g.held + stock(g) > TOTAL || g.held < 0 || g.held > hand_max(g) || cash(g) < 0 || !can_stand(g.px, g.pz) {
			testing.expectf(t, false, "%s: broken at %d", s.name, g.handed)
			return
		}
	}
	bought := 0
	for u in Upgrade {bought += g.level[u]}
	fmt.printfln("%-10s seed %d: %d handed in %d min, %d by you, %d presses, %d joined, %d bought, $%d over, $%d fined, %d sweeps $%d; quietest %ds (ended at minute %d); waited %ds with nothing to hand out", s.name, seed, g.handed, int(secs / 60), g.by_you, b.presses, g.joined, bought, cash(g), g.fined, b.sweeps, b.swept, int(quiet_max), int(quiet_at / 60), int(b.dry_max))
	testing.expectf(t, g.handed == TOTAL, "%s never finished", s.name)
}

when QA_SOAK {
	@(test) soak_keen_1 :: proc(t: ^testing.T) {run_style(t, {name = "keen", gap = 0.35, shop = 10}, 7919)}
	@(test) soak_keen_2 :: proc(t: ^testing.T) {run_style(t, {name = "keen", gap = 0.35, shop = 10}, 15838)}
	@(test) soak_keen_3 :: proc(t: ^testing.T) {run_style(t, {name = "keen", gap = 0.35, shop = 10}, 23757)}
	@(test) soak_relaxed_1 :: proc(t: ^testing.T) {run_style(t, {name = "relaxed", gap = 1.0, shop = 90}, 104729)}
	@(test) soak_relaxed_2 :: proc(t: ^testing.T) {run_style(t, {name = "relaxed", gap = 1.0, shop = 90}, 209458)}
	@(test) soak_relaxed_3 :: proc(t: ^testing.T) {run_style(t, {name = "relaxed", gap = 1.0, shop = 90}, 314187)}
	@(test) soak_away_1 :: proc(t: ^testing.T) {run_style(t, {name = "away half", gap = 0.6, shop = 30, idle = 5}, 1299709)}
	@(test) soak_away_2 :: proc(t: ^testing.T) {run_style(t, {name = "away half", gap = 0.6, shop = 30, idle = 5}, 2599418)}
	@(test) soak_hold_1 :: proc(t: ^testing.T) {run_style(t, {name = "holds", gap = 0.6, shop = 30, hold = true}, 8080)}
	@(test) soak_hold_2 :: proc(t: ^testing.T) {run_style(t, {name = "holds", gap = 0.6, shop = 30, hold = true}, 9090)}
	@(test) soak_sweeps_1 :: proc(t: ^testing.T) {run_style(t, {name = "sweeps", gap = 0.5, shop = 30, hold = true, sweeps = true}, 111)}
	@(test) soak_sweeps_2 :: proc(t: ^testing.T) {run_style(t, {name = "sweeps", gap = 0.5, shop = 30, hold = true, sweeps = true}, 222)}
	@(test) soak_no_phone_1 :: proc(t: ^testing.T) {run_style(t, {name = "no phone", gap = 0.6}, 4242)}
	@(test) soak_lets_them_1 :: proc(t: ^testing.T) {run_style(t, {name = "lets them", gap = 0.6, shop = 30, joinless = true}, 555)}

	// Buttons at random: nothing may break or stick, and a save must always load back the same.
	@(test) soak_mash_1 :: proc(t: ^testing.T) {mash(t, 1, 4)}
	@(test) soak_mash_2 :: proc(t: ^testing.T) {mash(t, 5, 8)}
	@(test) soak_mash_3 :: proc(t: ^testing.T) {mash(t, 9, 12)}
	mash :: proc(t: ^testing.T, from, to: u64) {
		for seed in from ..= to {
			g := new(Game)
			defer free(g)
			g^ = new_game(seed * 31337)
			g.phase = .Play
			start := seed % 3
			if start == 1 {g.handed, g.by_you, g.joined, g.away, g.held = 60_000, 5_000, 90, 85, 10}
			if start == 2 {g.handed, g.by_you, g.joined, g.away, g.held = TOTAL - 300, 5_000, 90, 85, 10}
			r := new_game(seed)
			for i in 0 ..< 30 * 60 * 12 {
				update(g, SOAK_DT)
				take_sounds(g)
				if i % 40 == 0 {g.holding = pick(&r, 2) == 0}
				if i % 6 == 0 {press(g, Command(pick(&r, len(Command))))}
				if g.handed + g.held + stock(g) > TOTAL || g.held > hand_max(g) || cash(g) < 0 || !can_stand(g.px, g.pz) {
					testing.expectf(t, false, "mash seed %d broke at %d", seed, g.handed)
					break
				}
				if i % 600 == 0 {
					h: Game
					s := to_save(g)
					ok := from_save(&h, s, 1)
					if !ok || h.handed != g.handed || h.spent != g.spent || h.joined != g.joined {
						testing.expectf(t, false, "mash seed %d save lost at %d: %v", seed, g.handed, s)
						break
					}
				}
			}
		}
	}
}
