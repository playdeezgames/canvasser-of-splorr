// The rules of Canvasser of SPLORR!!: a pavement, people walking past, a stack of flyers in hand,
// twenty cartons against the wall, and the people who read one and join in. No drawing, no JS, no clock:
// time comes in through update, chance from the game's own generator.
package game

import "core:fmt"

TOTAL :: 100_000
CARTON :: 5_000 // ten reams of 500
CARTONS :: TOTAL / CARTON

// The near pavement is a grid the player walks: x along the street (east is +x), z from the shop wall (0)
// to the kerb (GRID_D). The road and the far pavement lie beyond it.
GRID_W :: 12
GRID_D :: 4
ROAD_END :: 9
FAR_WALL :: 12
STREET_LO :: -14 // people come and go here, out past the grid's ends
STREET_HI :: GRID_W + 14
CARTON_X :: 5 // the cartons fill this cell and the next, in row 0

HELPER_MAX :: 40 // a helper's stack
REACH_AHEAD :: 2.2 // two cells: from row 1 this reaches the kerb
REACH_SIDE :: 0.95

// Chances, out of 1; how many take one is in TAKES. Of the rest, some refuse and some pretend not to see you.
REFUSE_SHARE :: 0.53
LITTER_CHANCE :: 0.14 // of those who read one
FIRST_JOIN :: 25 // the first reader after this many joins for certain; after that, by JOINS

MAX_PEOPLE :: 128
MAX_LITTER :: 160
POSTS := [?][2]f32{{6.0, 9.6}, {1.5, 9.6}, {10.5, 9.6}, {-3, 9.6}, {15, 9.6}} // where helpers stand: across the road, so they never ask the player's passers-by first
MAX_HELPERS :: 24 // on the street at once, those on their way included
NEAR_GAP :: 0.7 // seconds between people, on average
FAR_GAP :: 1.3

Dir :: enum u8 {North, East, South, West}
DIR_DX := [Dir]int{.North = 0, .East = 1, .South = 0, .West = -1}
DIR_DZ := [Dir]int{.North = -1, .East = 0, .South = 1, .West = 0}

Command :: enum {Forward, Back, Turn_Left, Turn_Right, Strafe_Left, Strafe_Right, Action, About}
Phase :: enum {Title, About, Play}
Sound :: enum {Step, Bump, Take, Refuse, Refill, Litter, Join, Round, Ring, Buy, Whistle, Fine, Sweep}

// What someone is doing. A flyer goes Carrying (walking off with it), Reading (stopped), then a reaction.
Mood :: enum u8 {Walking, Carrying, Reading, Reacting, Waiting}
Reaction :: enum u8 {None, Laugh, Cry, Run, Finally, Mother, Knew, Look_Back}

Person :: struct {
	alive:   bool,
	x, z:    f32,
	lane:    f32, // the z they are making for
	dir:     f32, // 1 east, -1 west
	speed:   f32,
	far:     bool, // on the far pavement
	asked:   bool, // already offered one
	mine:    bool, // the player's flyer, not a helper's
	flyer:   bool, // holding one
	mood:    Mood,
	react:   Reaction,
	t:       f32, // seconds left in the mood
	litter:  f32, // seconds until they drop it, when over 0
	say:     string,
	say_t:   f32,
	last:    bool, // has the last flyer
	look:    u32, // bits for the drawing: height, hat, bag
	phase:   f32, // of the walk
}

Helper_State :: enum u8 {To_Cartons, To_Post, Working, Leaving}
Helper :: struct {
	alive:  bool,
	x, z:   f32,
	fx, fz: f32, // facing
	state:  Helper_State,
	post:   int, // -1: bound for another street
	stack:  int,
	arm:    f32, // cooldown
	look:   u32,
	phase:  f32,
	moving: bool,
}

Litter :: struct {x, z, turn: f32}

Game :: struct {
	phase:       Phase,
	px, pz:      int,
	facing:      Dir,
	held:        int,
	handed:      int, // everyone's, up to TOTAL
	by_you:      int,
	joined:      int, // everyone who has ever joined
	away:        int, // helpers on other streets
	away_part:   f32,
	away_new:    f32, // part of a person brought in on other streets
	spent:       int,
	level:       [Upgrade]int,
	rung:        bit_set[Upgrade], // the phone has rung for these
	ringing:     bool,
	on_phone:    bool,
	pick:        int, // the row chosen on the phone
	bought:      [len(Upgrade)]Upgrade, // in the order each was first bought
	bought_n:    int,
	holding:     bool, // the action button is held down
	closing:     bool, // the cartons have run out once
	reading:     bool, // the last flyer, held up
	over_t:      f32, // since the last one was handed out
	time:        f32,
	arm:         f32, // the player's cooldown, arm_time down to 0
	people:      [MAX_PEOPLE]Person,
	helpers:     [MAX_HELPERS]Helper,
	litter:      [MAX_LITTER]Litter,
	litter_n:    int, // on the ground now
	litter_old:  int, // the next to go when there is no room for more
	plane_part:  f32, // toward the next flyer the plane leaves lying
	warden:      Warden,
	sweeper:     Sweeper,
	fined:       int, // in all; part of spent
	fined_at:    int, // handed out at the last visit
	last_fine:   int, // shown while fine_t runs
	fine_t:      f32,
	near_t:      f32,
	far_t:       f32,
	message:     string,
	message_t:   f32,
	sounds:      [16]Sound,
	sound_count: int,
	rng:         u64,
}

new_game :: proc(seed: u64) -> (g: Game) {
	g.rng = seed | 1
	g.px, g.pz, g.facing = CARTON_X + 1, 1, .South
	g.held = STACKS[0]
	for _ in 0 ..< 60 * 25 {update_street(&g, 1.0 / 60)} // a street with people already on it
	g.sound_count = 0
	return
}

// --- Chance ----------------------------------------------------------------------------------

roll :: proc(g: ^Game) -> f32 { 	// 0 up to 1
	g.rng ~= g.rng << 13
	g.rng ~= g.rng >> 7
	g.rng ~= g.rng << 17
	return f32((g.rng * 0x2545F4914F6CDD1D) >> 40) / f32(1 << 24)
}

pick :: proc(g: ^Game, n: int) -> int {return min(int(roll(g) * f32(n)), n - 1)}

// --- Counting --------------------------------------------------------------------------------

in_hands :: proc(g: ^Game) -> int {
	n := g.held
	for h in g.helpers {if h.alive {n += h.stack}}
	return n
}

// What is in the cartons. Worked out, never stored, so no flyer can be lost or made.
boxed :: proc(g: ^Game) -> int {return TOTAL - g.handed - in_hands(g)}

// What anyone may take from them: all but the last one, which is kept for the player (page.odin).
stock :: proc(g: ^Game) -> int {return max(0, boxed(g) - 1)}

cartons_left :: proc(g: ^Game) -> int {return (boxed(g) + CARTON - 1) / CARTON}

helping :: proc(g: ^Game) -> int {
	n := g.away
	for h in g.helpers {if h.alive {n += 1}}
	return n
}

count_one :: proc(g: ^Game) {
	g.handed += 1
	if g.handed == 100 || g.handed == 1_000 || g.handed % 10_000 == 0 {sound(g, .Round)}
}

sound :: proc(g: ^Game, s: Sound) {
	if g.sound_count < len(g.sounds) {
		g.sounds[g.sound_count] = s
		g.sound_count += 1
	}
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.sound_count
	g.sound_count = 0
	return g.sounds[:n]
}

say :: proc(g: ^Game, s: string) {g.message, g.message_t = s, 2.5}

// --- The player ------------------------------------------------------------------------------

turn :: proc(d: Dir, by: int) -> Dir {return Dir((int(d) + by + 4) % 4)}

is_carton_cell :: proc(x, z: int) -> bool {return z == 0 && (x == CARTON_X || x == CARTON_X + 1)}

can_stand :: proc(x, z: int) -> bool {
	return x >= 0 && x < GRID_W && z >= 0 && z < GRID_D && !is_carton_cell(x, z) && !is_phone_cell(x, z)
}

facing_cartons :: proc(g: ^Game) -> bool {
	return is_carton_cell(g.px + DIR_DX[g.facing], g.pz + DIR_DZ[g.facing])
}

press :: proc(g: ^Game, c: Command) {
	switch g.phase {
	case .Title:
		#partial switch c {
		case .Action:
			g.phase = .Play
		case .About:
			g.phase = .About
		}
		return
	case .About:
		if c == .Action || c == .About {g.phase = .Title}
		return
	case .Play:
		if g.on_phone {
			phone_press(g, c)
			return
		}
		if g.reading {
			g.reading = false // any button lowers it
			return
		}
		if over(g) {
			if c == .Action && g.over_t >= OVER_WAIT + OVER_GUARD {again(g)}
			return
		}
	}
	switch c {
	case .Forward:
		walk(g, g.facing)
	case .Back:
		walk(g, turn(g.facing, 2))
	case .Strafe_Left:
		walk(g, turn(g.facing, -1))
	case .Strafe_Right:
		walk(g, turn(g.facing, 1))
	case .Turn_Left:
		g.facing = turn(g.facing, -1)
	case .Turn_Right:
		g.facing = turn(g.facing, 1)
	case .Action:
		act(g)
	case .About:
	}
}

walk :: proc(g: ^Game, d: Dir) {
	x, z := g.px + DIR_DX[d], g.pz + DIR_DZ[d]
	if can_stand(x, z) {
		g.px, g.pz = x, z
		sound(g, .Step)
	} else {
		sound(g, .Bump)
	}
}

player_pos :: proc(g: ^Game) -> (f32, f32) {return f32(g.px) + 0.5, f32(g.pz) + 0.5}

// Who the next press would hold flyers out to: those in reach who have not been asked, nearest first, no more
// than the player can manage at once or has flyers for.
targets :: proc(g: ^Game, out: ^[4]int) -> int {
	x, z := player_pos(g)
	fx, fz := f32(DIR_DX[g.facing]), f32(DIR_DZ[g.facing])
	dist: [4]f32
	n := 0
	most := min(FANS[g.level[.Fan]], g.held)
	for &p, i in g.people {
		if !p.alive || (p.asked && p.mood != .Waiting) {continue}
		dx, dz := p.x - x, p.z - z
		ahead, side := dx * fx + dz * fz, dx * fz - dz * fx
		if ahead < 0.2 || ahead > REACH_AHEAD || abs(side) > REACH_SIDE {continue}
		d := dx * dx + dz * dz
		at := n
		for at > 0 && dist[at - 1] > d {at -= 1}
		if at >= most {continue}
		n = min(n + 1, most)
		for k := n - 1; k > at; k -= 1 {out[k], dist[k] = out[k - 1], dist[k - 1]}
		out[at], dist[at] = i, d
	}
	return n
}

// The nearest of them, or -1.
target :: proc(g: ^Game) -> int {
	t: [4]int
	return t[0] if targets(g, &t) > 0 else -1
}

act :: proc(g: ^Game) {
	t: [4]int
	if n := targets(g, &t); n > 0 {
		if g.arm > 0 {return}
		g.arm = arm_time(g)
		for i in t[:n] {
			last := last_in_hand(g)
			if offer(g, &g.people[i], true, last) {
				g.held -= 1
				g.by_you += 1
				count_one(g)
			}
		}
		return
	}
	switch {
	case facing_phone(g):
		g.on_phone, g.ringing, g.pick, g.message = true, false, 0, ""
	case facing_cartons(g) && last_waiting(g):
		g.held, g.reading, g.message = 1, true, ""
		sound(g, .Take)
	case last_in_hand(g):
		g.reading = true
	case facing_cartons(g):
		n := min(hand_max(g) - g.held, stock(g))
		if n > 0 {
			g.held += n
			sound(g, .Refill)
		} else {
			say(g, "Yer hands are full." if g.held >= hand_max(g) else "The others are bringing the rest back.")
		}
	case g.handed >= TOTAL:
		say(g, "That was the last one.")
	case g.held == 0:
		say(g, "Yer out of flyers. Get more from the cartons." if stock(g) > 0 else "There is one left, in the last carton." if last_waiting(g) else "The others are bringing the rest back.")
	}
}

// Holds a flyer out to someone. True when they take it; whoever held it out does the counting.
offer :: proc(g: ^Game, p: ^Person, mine: bool, last := false) -> bool {
	again := p.mood == .Waiting // they asked for another
	p.asked = true
	r := roll(g)
	take := TAKES[g.level[.Line]] if mine else TAKES[0]
	switch {
	case last:
		p.flyer, p.mine, p.last = true, true, true
		p.mood, p.t = .Carrying, 0.6
		sound(g, .Take)
		return true
	case again || r < take:
		p.flyer, p.mine = true, mine
		if again {
			speak(p, "Bless you.", 2)
			p.mood, p.react = .Reacting, .None
			p.t = 0.2
		} else {
			p.mood, p.t = .Carrying, 0.5 + roll(g) * 1.2
		}
		if mine {sound(g, .Take)}
		return true
	case r < take + (1 - take) * REFUSE_SHARE:
		lines := [?]string{"No thanks.", "Not today.", "I'm late.", "I had one yesterday.", "Is it free?", "No."}
		speak(p, lines[pick(g, len(lines))], 1.8)
		if mine {sound(g, .Refuse)}
	case:
		if mine {sound(g, .Refuse)}
	}
	return false
}

speak :: proc(p: ^Person, s: string, secs: f32) {p.say, p.say_t = s, secs}

// The bottom line: what pressing the button would do.
describe :: proc(g: ^Game) -> string {
	i := target(g)
	switch {
	case i >= 0:
		return "They want another. Hold one out." if g.people[i].mood == .Waiting else "Hold out a flyer."
	case facing_phone(g):
		return "The phone is ringing. Answer it." if g.ringing else "A phone box. Pick up the phone."
	case facing_cartons(g):
		if last_waiting(g) {return "There is one left. Take it."}
		if last_in_hand(g) {return "Empty cartons."}
		if stock(g) == 0 {return "The others are bringing the rest back." if g.handed < TOTAL else "Empty cartons."}
		if g.held >= hand_max(g) {return "Cartons of flyers. Yer hands are full."}
		return "Take a stack of flyers."
	case g.handed >= TOTAL:
		return "That was the last one."
	case last_waiting(g):
		return "There is one left, in the last carton."
	case last_in_hand(g):
		return "The last one. Read it, or hand it to someone."
	case g.held == 0:
		return "Out of flyers. The cartons are against the wall." if stock(g) > 0 else "The others are bringing the rest back."
	}
	return ""
}

// --- Time ------------------------------------------------------------------------------------

update :: proc(g: ^Game, dt: f32) {
	if g.phase == .Play {
		if g.handed >= TOTAL {g.over_t += dt} else {g.time += dt}
		g.arm = max(0, g.arm - dt)
		if g.message_t > 0 {
			g.message_t -= dt
			if g.message_t <= 0 {g.message = ""}
		}
		// Held down, the button keeps handing out as fast as the arm goes. It does only that: the phone, the
		// cartons and the last flyer each want a press of their own.
		if g.holding && g.arm <= 0 && !g.on_phone && !g.reading && !last_in_hand(g) && target(g) >= 0 {act(g)}
		update_helpers(g, dt)
		update_phone(g)
		g.fine_t = max(0, g.fine_t - dt)
		update_litter(g, dt)
	}
	update_street(g, dt)
}

update_street :: proc(g: ^Game, dt: f32) {
	g.near_t -= dt
	if g.near_t <= 0 {
		g.near_t = NEAR_GAP * CROWDS[g.level[.Place]] * (0.4 + 1.2 * roll(g))
		spawn(g, false)
	}
	g.far_t -= dt
	if g.far_t <= 0 {
		g.far_t = FAR_GAP * CROWDS[g.level[.Place]] * (0.4 + 1.2 * roll(g))
		spawn(g, true)
	}
	for &p in g.people {if p.alive {update_person(g, &p, dt)}}
}

NEAR_LANES := [?]f32{1.5, 2.5, 3.5}
FAR_LANES := [?]f32{10.4, 11.0, 11.5}

spawn :: proc(g: ^Game, far: bool) {
	for &p in g.people {
		if p.alive {continue}
		p = {}
		p.alive, p.far = true, far
		p.dir = 1 if roll(g) < 0.5 else -1
		p.x = STREET_LO if p.dir > 0 else STREET_HI
		p.lane = FAR_LANES[pick(g, 3)] if far else NEAR_LANES[pick(g, 3)]
		p.z = p.lane
		p.speed = 0.9 + 0.7 * roll(g)
		p.look = u32(roll(g) * f32(1 << 24))
		p.phase = roll(g) * 6
		return
	}
}

update_person :: proc(g: ^Game, p: ^Person, dt: f32) {
	if p.say_t > 0 {p.say_t -= dt}
	if p.litter > 0 {
		p.litter -= dt
		if p.litter <= 0 && p.flyer {drop(g, p)}
	}
	moving := true
	speed := p.speed
	switch p.mood {
	case .Walking:
	case .Carrying:
		p.t -= dt
		if p.t <= 0 {p.mood, p.t = .Reading, 1.0 + 0.8 * roll(g)}
	case .Reading:
		moving = false
		p.t -= dt
		if p.t <= 0 {finish_reading(g, p)}
	case .Reacting:
		p.t -= dt
		#partial switch p.react {
		case .Laugh, .Finally, .Knew, .Look_Back:
			moving = p.t <= 0
		case .Run:
			speed = 3.4
		case .Cry:
			speed *= 0.5
		}
	case .Waiting:
		moving = false
		p.t -= dt
		if p.t <= 0 {
			p.mood, p.react = .Reacting, .None
			speak(p, "Never mind.", 1.5)
		}
	}
	if !p.alive || !moving {return}
	// Around the player, not through them.
	if !p.far {
		x, z := player_pos(g)
		ahead := (x - p.x) * p.dir
		if ahead > -0.3 && ahead < 3 && abs(p.lane - z) < 0.8 {
			side: f32 = 1 if p.lane <= NEAR_LANES[0] || (p.lane < NEAR_LANES[2] && p.look & 1 == 0) else -1
			p.lane = clamp(p.lane + side, NEAR_LANES[0], NEAR_LANES[2])
		}
	}
	p.x += p.dir * speed * dt
	step := dt * max(0.9, speed * 0.7)
	p.z += clamp(p.lane - p.z, -step, step)
	p.phase += speed * dt * 4.5
	if p.x < STREET_LO - 0.5 || p.x > STREET_HI + 0.5 {p.alive = false}
}

drop :: proc(g: ^Game, p: ^Person) {
	p.flyer = false
	add_litter(g, p.x - p.dir * 0.2, p.z)
	x, _ := player_pos(g)
	if !p.far && abs(p.x - x) < 7 {sound(g, .Litter)}
}

finish_reading :: proc(g: ^Game, p: ^Person) {
	if p.last { 	// looks at you, and goes on their way
		p.mood, p.react, p.t = .Reacting, .Look_Back, 1.8
		return
	}
	chance: f32 = 0
	if p.mine {
		chance = JOINS[g.level[.Convincing]] if g.joined > 0 else 1 if g.by_you >= FIRST_JOIN else 0
	} else if g.level[.Recruit] > 0 {
		chance = JOINS[g.level[.Convincing]] * RECRUIT_SHARE
	}
	if chance > 0 && roll(g) < chance && join(g, p) {return}
	p.mood, p.react, p.t = .Reacting, .None, 0
	r := roll(g)
	switch {
	case r < 0.08:
		p.react, p.t = .Laugh, 1.6
		speak(p, "Ha ha ha!", 1.8)
	case r < 0.15:
		p.react = .Cry
		speak(p, "Oh. Oh no.", 2.5)
	case r < 0.21:
		p.react = .Run
		speak(p, "!", 2)
	case r < 0.28:
		p.react, p.t = .Finally, 0.9
		speak(p, "Finally.", 2)
	case r < 0.34 && p.mine:
		p.react, p.t = .Mother, 7
		p.mood = .Waiting
		speak(p, "Another, for my mother?", 7)
	case r < 0.41:
		p.react, p.t = .Knew, 0.8
		speak(p, "I knew it.", 2)
	case r < 0.48:
		p.react, p.t = .Look_Back, 1.4 // turns to look at you, and says nothing
	case r < 0.48 + LITTER_CHANCE:
		p.litter = 0.6 + 2.5 * roll(g)
	}
}

// --- Helpers ---------------------------------------------------------------------------------

join :: proc(g: ^Game, p: ^Person) -> bool {
	for &h in g.helpers {
		if h.alive {continue}
		h = {alive = true, x = p.x, z = p.z, fx = p.dir, look = p.look, phase = p.phase, state = .To_Cartons, post = free_post(g)}
		p.alive = false
		g.joined += 1
		sound(g, .Join)
		return true
	}
	return false // the street is full of them; a rare case, and this reader just walks on
}

free_post :: proc(g: ^Game) -> int {
	next: for _, i in POSTS {
		for h in g.helpers {if h.alive && h.post == i {continue next}}
		return i
	}
	return -1
}

HELPER_SPEED :: 1.5
CARTON_SPOT_Z :: 1.1 // in front of the cartons

// Moves a helper toward a point, sliding round the player and the cartons. True on arrival.
go :: proc(g: ^Game, h: ^Helper, tx, tz, dt: f32) -> bool {
	dx, dz := tx - h.x, tz - h.z
	d := dx * dx + dz * dz
	if d < 0.01 {
		h.moving = false
		return true
	}
	inv := 1 / sqrt(d)
	h.fx, h.fz = dx * inv, dz * inv
	h.moving = true
	step := min(HELPER_SPEED * dt, 1 / inv)
	h.x += h.fx * step
	h.z += h.fz * step
	h.phase += HELPER_SPEED * dt * 4.5
	if h.z < CARTON_SPOT_Z - 0.05 && h.x > CARTON_X - 0.3 && h.x < CARTON_X + 2.3 {h.z = CARTON_SPOT_Z - 0.05}
	x, z := player_pos(g)
	ox, oz := h.x - x, h.z - z
	if o := ox * ox + oz * oz; o < 0.7 * 0.7 && (tx - x) * (tx - x) + (tz - z) * (tz - z) > 0.7 * 0.7 {
		h.x += (-oz * 1.6 + ox) * HELPER_SPEED * dt
		h.z += (ox * 1.6 + oz) * HELPER_SPEED * dt
	}
	return false
}

sqrt :: proc(v: f32) -> f32 { 	// Newton's, from a fair guess: nothing here needs core:math
	if v <= 0 {return 0}
	r := v if v > 1 else 1
	for _ in 0 ..< 16 {r = (r + v / r) / 2}
	return r
}

update_helpers :: proc(g: ^Game, dt: f32) {
	// Once the cartons run out, those on this street bring back what they have left and stop fetching, so the
	// player is not kept waiting while they hand out the last of it.
	if stock(g) == 0 {g.closing = true}
	for &h, i in g.helpers {
		if !h.alive {continue}
		h.arm = max(0, h.arm - dt)
		switch h.state {
		case .To_Cartons:
			if (stock(g) == 0 || g.closing) && h.stack == 0 && h.post >= 0 { // nothing to fetch
				h.state = .To_Post
				continue
			}
			// Each comes to their own place along the cartons.
			if go(g, &h, CARTON_X + 0.4 + 0.4 * f32(i % 4), CARTON_SPOT_Z, dt) || reached_cartons(&h) {
				if g.closing {
					h.stack = 0 // back in the cartons
				} else {
					h.stack += min(HELPER_MAX - h.stack, stock(g))
				}
				h.state = .To_Post if h.post >= 0 else .Leaving
			}
		case .To_Post:
			q := POSTS[h.post]
			if go(g, &h, q.x, q.y, dt) {
				h.state = .Working
				h.fx, h.fz = 0, 1 // toward the people passing
			}
		case .Working:
			if h.stack == 0 {
				if stock(g) > 0 && !g.closing {h.state = .To_Cartons}
				continue
			}
			if g.closing {
				h.state = .To_Cartons
				continue
			}
			if h.arm > 0 {continue}
			for &p in g.people {
				if !p.alive || p.asked {continue}
				if abs(p.x - h.x) > 0.8 || abs(p.z - h.z) > 1.9 {continue}
				h.arm = POST_ARMS[g.level[.Shoes]]
				if offer(g, &p, false) {
					h.stack -= 1
					count_one(g)
				}
				break
			}
		case .Leaving:
			east := i % 2 == 0
			if go(g, &h, STREET_HI if east else STREET_LO, 1.5, dt) {
				// What they carry goes back in the reckoning; from here they are only a rate.
				h.alive = false
				g.away += 1
			}
		}
	}
	if stock(g) <= 0 {return}
	away := f32(g.away) * AWAY_RATES[g.level[.Shoes]]
	if g.level[.Recruit] > 0 {
		g.away_new += away * dt / RECRUIT_PER
		if g.away_new >= 1 {
			g.away_new -= 1
			g.away += 1
			g.joined += 1
		}
	}
	g.away_part += (away + bulk_rate(g)) * dt
	if g.level[.Plane] > 0 {
		g.plane_part += PLANE_RATE * dt / PLANE_LITTER
		if g.plane_part >= 1 {
			g.plane_part -= 1
			add_litter(g, STREET_LO + roll(g) * (STREET_HI - STREET_LO), 1 + 10.5 * roll(g))
		}
	}
	for g.away_part >= 1 && stock(g) > 0 {
		g.away_part -= 1
		count_one(g)
	}
}

// Near enough to the cartons to take a stack, when the exact place is blocked by the player.
reached_cartons :: proc(h: ^Helper) -> bool {
	return h.z < 1.75 && h.x > CARTON_X && h.x < CARTON_X + 2
}

// --- Saving ----------------------------------------------------------------------------------

SAVE_VERSION :: 4
Save :: struct {
	version, handed, by_you, joined, held, litter: i32,
	time:                                         f32,
	// Version 1, before the phone, ends here.
	spent:                                        i32,
	level:                                        [Upgrade]u8,
	// Version 2 ends here.
	bought:                                       [len(Upgrade)]u8, // an Upgrade plus one; 0 for none
	// Version 3 ends here.
	fined:                                        i32,
}
SAVE_1_SIZE :: 28
SAVE_2_SIZE :: 44
SAVE_3_SIZE :: 56

to_save :: proc(g: ^Game) -> (s: Save) {
	s = {version = SAVE_VERSION, handed = i32(g.handed), by_you = i32(g.by_you), joined = i32(g.joined), held = i32(g.held), litter = i32(g.litter_n), fined = i32(g.fined), time = g.time, spent = i32(g.spent)}
	for u in Upgrade {s.level[u] = u8(g.level[u])}
	for u, i in g.bought[:g.bought_n] {s.bought[i] = u8(u) + 1}
	return
}

// A new game carrying a save's counts, from the size bytes read back over an empty Save. Helpers come back to
// the street and to the others. False leaves g alone.
from_save :: proc(g: ^Game, s: Save, seed: u64, size := size_of(Save)) -> bool {
	switch s.version {
	case 1:
		if size != SAVE_1_SIZE {return false}
	case 2:
		if size != SAVE_2_SIZE {return false}
	case 3:
		if size != SAVE_3_SIZE {return false}
	case SAVE_VERSION:
		if size != size_of(Save) {return false}
	case:
		return false
	}
	seen: bit_set[Upgrade]
	for u in Upgrade {if int(s.level[u]) > CATALOGUE[u].levels {return false}}
	if s.version >= 3 {
		for b in s.bought {
			if b == 0 {break}
			if int(b) > len(Upgrade) || Upgrade(b - 1) in seen {return false}
			seen += {Upgrade(b - 1)}
		}
		for u in Upgrade {if (s.level[u] > 0) != (u in seen) {return false}}
	}
	if s.handed < 0 || s.handed > TOTAL || s.by_you < 0 || s.by_you > s.handed || s.spent < 0 || s.spent > s.handed {return false}
	if s.joined < 0 || s.joined > s.handed || s.held < 0 || int(s.held) > STACKS[s.level[.Stack]] || s.handed + s.held > TOTAL {return false}
	if s.version == SAVE_VERSION && (s.fined < 0 || s.fined > s.spent) {return false}
	if s.litter < 0 || !(s.time >= 0 && s.time < 1e9) {return false}
	g^ = new_game(seed)
	g.handed, g.by_you, g.joined, g.held, g.time = int(s.handed), int(s.by_you), int(s.joined), int(s.held), s.time
	g.spent = int(s.spent)
	if s.version == SAVE_VERSION {g.fined = int(s.fined)}
	g.fined_at = g.handed
	g.warden.t = 60 // time to settle in before the next visit
	for u in Upgrade {
		g.level[u] = int(s.level[u])
		if unlocked(g, u) && s.version > 1 {g.rung += {u}} // heard already
	}
	if s.version >= 3 {
		for b in s.bought {if b > 0 {add_bought(g, Upgrade(b - 1))}}
	} else {
		for u in Upgrade {if g.level[u] > 0 {add_bought(g, u)}} // the order was not kept
	}
	if g.handed >= TOTAL {g.over_t = OVER_WAIT}
	here := min(g.joined, len(POSTS))
	for i in 0 ..< here {
		q := POSTS[i]
		g.helpers[i] = {alive = true, x = q.x, z = q.y, fz = 1, post = i, state = .Working, look = u32(roll(g) * f32(1 << 24))}
	}
	g.away = g.joined - here
	for _ in 0 ..< min(int(s.litter), MAX_LITTER) {
		far := roll(g) < 0.3
		z := 9.3 + 2.4 * roll(g) if far else 1.1 + 2.7 * roll(g)
		add_litter(g, STREET_LO + roll(g) * (STREET_HI - STREET_LO), z)
	}
	return true
}

// 12345 as 12,345.
commas :: proc(buf: []u8, n: int) -> string {
	if n < 1000 {return fmt.bprintf(buf, "%d", n)}
	return fmt.bprintf(buf, "%d,%03d", n / 1000, n % 1000)
}
