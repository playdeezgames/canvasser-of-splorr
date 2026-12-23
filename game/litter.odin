// Flyers on the ground, the warden who fines the player for them, and the sweeper who clears them for a price.
package game

LITTER_FROM :: 500 // handed out before any of this starts
LITTER_LEAST :: 10 // on the ground, for the warden to bother or the sweeper to come
WARDEN_EVERY :: 200 // seconds between visits, and up to WARDEN_SPREAD more
WARDEN_SPREAD :: 120
WARDEN_SPEED :: 1.1
WARDEN_COUNTS :: 3 // seconds, counting
// A fine is never more than a quarter of the cash, nor of what came in since the last visit. Without the second, a
// player who mostly leaves it to the helpers is fined faster than they can save, and never finishes.
FINE_SHARE :: 4
SWEEPER_SPEED :: 3.2
PLANE_LITTER :: 12 // with a plane, one in this many of what it drops is left lying

Warden_State :: enum u8 {Away, Coming, Counting, Leaving}
Warden :: struct {
	state: Warden_State,
	x, z:  f32,
	dir:   f32,
	t:     f32, // until the next visit, or left to count
	phase: f32,
}

Sweeper :: struct {
	here:  bool,
	x, z:  f32,
	phase: f32,
}

add_litter :: proc(g: ^Game, x, z: f32) {
	l := Litter{x, z, roll(g) * 3.14}
	if g.litter_n < MAX_LITTER {
		g.litter[g.litter_n] = l
		g.litter_n += 1
	} else {
		g.litter[g.litter_old] = l // the oldest is lost under the new ones
		g.litter_old = (g.litter_old + 1) % MAX_LITTER
	}
}

// What each flyer on the ground is worth to the warden, in dollars: $1 at first, about $40 by the end.
litter_rate :: proc(g: ^Game) -> f32 {
	k := f32(g.handed) / 10_000
	return 1 + 0.4 * k * k
}

fine :: proc(g: ^Game) -> int {
	if g.litter_n < LITTER_LEAST {return 0}
	return min(int(f32(g.litter_n) * litter_rate(g)), cash(g) / FINE_SHARE, (g.handed - g.fined_at) / FINE_SHARE)
}

// The sweeper charges half of what the ground is worth to the warden.
sweep_price :: proc(g: ^Game) -> int {return max(10, int(f32(g.litter_n) * litter_rate(g) / 2))}
sweeper_for_hire :: proc(g: ^Game) -> bool {
	return g.handed >= LITTER_FROM && g.handed < TOTAL - 1 && g.litter_n >= LITTER_LEAST && !g.sweeper.here
}

hire_sweeper :: proc(g: ^Game) -> bool {
	if !sweeper_for_hire(g) || cash(g) < sweep_price(g) {return false}
	g.spent += sweep_price(g)
	g.sweeper = {here = true, x = STREET_LO, z = NEAR_LANES[2]}
	sound(g, .Sweep)
	return true
}

update_litter :: proc(g: ^Game, dt: f32) {
	px, pz := player_pos(g)
	// One pass from end to end; whatever is dropped behind stays for next time.
	if s := &g.sweeper; s.here {
		was := s.x
		s.x += SWEEPER_SPEED * dt
		s.phase += SWEEPER_SPEED * dt * 4
		lane := NEAR_LANES[1] if pz > 3 && abs(px - s.x) < 2.5 else NEAR_LANES[2]
		s.z += clamp(lane - s.z, -2.5 * dt, 2.5 * dt)
		for i := 0; i < g.litter_n; {
			if x := g.litter[i].x; x > was - 1 && x <= s.x {
				g.litter_n -= 1
				g.litter[i] = g.litter[g.litter_n]
			} else {
				i += 1
			}
		}
		g.litter_old = 0
		if s.x > STREET_HI {s.here = false}
	}

	w := &g.warden
	switch w.state {
	case .Away:
		if g.handed < LITTER_FROM || g.handed >= TOTAL - 1 {return}
		w.t -= dt
		if w.t > 0 || g.litter_n < LITTER_LEAST {return}
		w.state = .Coming
		w.dir = 1 if roll(g) < 0.5 else -1
		w.x = STREET_LO if w.dir > 0 else STREET_HI
		w.z = NEAR_LANES[1]
		say(g, "A litter warden is coming.")
		sound(g, .Whistle)
	case .Coming, .Leaving:
		w.x += w.dir * WARDEN_SPEED * dt
		w.phase += WARDEN_SPEED * dt * 4.5
		// Past the player on another row, and beside them to talk.
		row := NEAR_LANES[1] if pz < 2 || pz > 3 else NEAR_LANES[2]
		w.z += clamp(row - w.z, -dt, dt)
		if w.state == .Coming && (px - w.x) * w.dir < 0.9 {w.state, w.t = .Counting, WARDEN_COUNTS}
		if w.x < STREET_LO - 0.5 || w.x > STREET_HI + 0.5 {
			w.state = .Away
			w.t = WARDEN_EVERY + WARDEN_SPREAD * roll(g)
		}
	case .Counting:
		w.t -= dt
		if w.t > 0 {return}
		w.state = .Leaving
		n := fine(g)
		g.fined_at = g.handed
		if n > 0 {
			g.spent += n
			g.fined += n
			g.last_fine = n
			g.fine_t = 4
			sound(g, .Fine)
		} else {
			say(g, "\"Very tidy.\"")
		}
	}
}
