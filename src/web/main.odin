// Browser layer: wireframe 3D drawing (Load the Truck's renderer, by way of VHS Bootlegger), the HUD, sounds,
// saving and input routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:time"
import "fly:game"

foreign import canvas "canvas"
@(default_calling_convention = "contextless")
foreign canvas {
	// rgb is 0xRRGGBB; coordinates are logical pixels, y down.
	clear_screen :: proc(rgb: u32) ---
	// A filled polygon of n points (x, y pairs), outlined. fill_alpha 0 leaves it hollow.
	poly :: proc(pts: [^]f32, n: i32, fill: u32, fill_alpha: f32, line: u32, dashed: bool) ---
	line :: proc(x1, y1, x2, y2: f32, rgb: u32) ---
	play_sound :: proc(sound: i32) ---
	// Bitmap text (m5x7). y is the baseline; x is the centre when centered.
	draw_text :: proc(x, y: f32, text: string, rgb: u32, scale: i32, centered: bool) ---
	// True when the page runs on a TV with only a remote (index.html?remote).
	remote_mode :: proc() -> b32 ---
	// The run, kept between visits. load_state returns how many bytes it wrote into buf, 0 for no save.
	save_state :: proc(buf: rawptr, n: i32) ---
	load_state :: proc(buf: rawptr, n: i32) -> i32 ---
}

W :: 320
H :: 200
HORIZON :: 100
FOV_DEG :: 70
PITCH_DEG :: 9
NEAR :: 0.05
EYE :: 1.6
BACK :: 0.45 // the camera stands this far behind the centre of the player's cell
WALL_H :: 4.6

BG :: 0x050a07
GROUND :: 0x1c4a2e
KERB :: 0x2f7d4c
WALL_LINE :: 0x3fa866
WALL_DIM :: 0x256b40
PERSON :: 0x8fd6a4
FAR_PERSON :: 0x5c9c70
HELPER :: 0xc8a2ff
CARD :: 0xf2c14e
PAPER :: 0xffffff
PHONE :: 0x5ac8fa
WARDEN :: 0xff5c5c
PHONE_DIM :: 0x2f7ea3
LITTER :: 0x9fb5a6
HILITE :: 0xffffff
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a

V3 :: [3]f32

Cam :: struct {
	pos:  V3,
	f, r: V3,
}

ctx: runtime.Context
state: game.Game
cam: Cam
focal: f32
pitch_cos, pitch_sin: f32
remote: bool
save_t: f32
anim: f32 // seconds, for the ringing phone and what falls from the plane

seed :: proc() -> u64 {return u64(time.now()._nsec)}

main :: proc() {
	ctx = context
	remote = bool(remote_mode())
	s: game.Save
	if n := load_state(&s, size_of(s)); n <= 0 || !game.from_save(&state, s, seed(), int(n)) {
		state = game.new_game(seed())
	}
	focal = (W / 2) / math.tan(f32(FOV_DEG) * math.PI / 360)
}

save :: proc() {
	save_t = 0
	s := game.to_save(&state)
	save_state(&s, size_of(s))
}

@(export)
press :: proc "c" (cmd: i32) {
	context = ctx
	if cmd < 0 || cmd > i32(max(game.Command)) {return}
	game.press(&state, game.Command(cmd))
}

// The action button (Space, a click low in the middle, A on a gamepad) went down or came up.
@(export)
hold :: proc "c" (on: b32) {
	context = ctx
	state.holding = bool(on)
}

// Back on a TV remote: from play back to the title (true); on the title, false so the host app exits.
@(export)
back :: proc "c" () -> b32 {
	context = ctx
	if state.phase == .Title {return false}
	state.phase = .Title
	save()
	return true
}

// The page asks this so a click on the title's bottom strip opens About instead of starting.
@(export)
on_title :: proc "c" () -> b32 {
	context = ctx
	return state.phase == .Title && !remote
}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
}

// QA: 1 when someone is in reach; and the counts: 0 handed, 1 by the player, 2 joined, 3 held, 4 away, 5 cash.
@(export)
qa_target :: proc "c" () -> i32 {
	context = ctx
	return i32(game.target(&state) >= 0)
}
@(export)
qa_count :: proc "c" (which: i32) -> i32 {
	context = ctx
	switch which {
	case 0:
		return i32(state.handed)
	case 1:
		return i32(state.by_you)
	case 2:
		return i32(state.joined)
	case 3:
		return i32(state.held)
	case 4:
		return i32(state.away)
	case 5:
		return i32(game.cash(&state))
	}
	return -1
}

// QA: puts the run at these counts, the way a save would.
@(export)
qa_set :: proc "c" (handed, by_you, joined, held: i32) -> b32 {
	context = ctx
	ok := game.from_save(&state, {version = game.SAVE_VERSION, handed = handed, by_you = by_you, joined = joined, held = held, litter = by_you / 8}, seed())
	state.phase = .Play
	draw()
	return b32(ok)
}

// QA: the warden's next visit starts now.
@(export)
qa_warden :: proc "c" () {
	context = ctx
	state.warden = {}
}

// QA: sets one upgrade's level (in Upgrade order), without paying.
@(export)
qa_level :: proc "c" (which, level: i32) {
	context = ctx
	u := game.Upgrade(clamp(which, 0, i32(max(game.Upgrade))))
	state.level[u] = clamp(int(level), 0, game.CATALOGUE[u].levels)
}

tick :: proc(dt: f32) {
	anim += dt
	ease_down(dt)
	game.update(&state, dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
	save_t += dt
	if save_t >= 1 && state.phase == .Play {save()}
}

@(export)
step :: proc(dt: f64, c: runtime.Context) -> bool {
	context = ctx
	tick(f32(min(dt, 0.1)))
	draw()
	free_all(context.temp_allocator)
	return true
}

// --- Camera and projection -------------------------------------------------------------------

dir_v :: proc(d: game.Dir) -> V3 {return {f32(game.DIR_DX[d]), 0, f32(game.DIR_DZ[d])}}

// Facing the cartons the player looks down at them, so the low ones can be seen. down eases between 0 and 1.
DOWN_DEG :: 27
down: f32

ease_down :: proc(dt: f32) {
	to: f32 = 1 if state.phase == .Play && game.facing_cartons(&state) else 0
	down += clamp(to - down, -dt * 5, dt * 5)
}

make_cam :: proc(g: ^game.Game) -> Cam {
	pitch := (PITCH_DEG + (DOWN_DEG - PITCH_DEG) * down * down * (3 - 2 * down)) * math.PI / 180
	pitch_cos, pitch_sin = math.cos(pitch), math.sin(pitch)
	f := dir_v(g.facing)
	return {V3{f32(g.px) + 0.5, EYE, f32(g.pz) + 0.5} - f * BACK, f, dir_v(game.turn(g.facing, 1))}
}

to_cam :: proc(p: V3) -> V3 {
	d := p - cam.pos
	y, z := d.y, d.x * cam.f.x + d.z * cam.f.z
	return {d.x * cam.r.x + d.z * cam.r.z, y * pitch_cos + z * pitch_sin, z * pitch_cos - y * pitch_sin}
}

project :: proc(c: V3) -> (x, y: f32) {
	return W / 2 + c.x / c.z * focal, HORIZON - c.y / c.z * focal
}

// Clips a camera-space polygon to the near plane and draws it.
draw_cam_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	clipped: [12]V3
	n := 0
	for i in 0 ..< len(pts) {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		a_in, b_in := a.z >= NEAR, b.z >= NEAR
		if a_in {
			clipped[n] = a
			n += 1
		}
		if a_in != b_in {
			t := (NEAR - a.z) / (b.z - a.z)
			clipped[n] = a + (b - a) * t
			n += 1
		}
	}
	if n < 3 {return}
	flat: [24]f32
	for i in 0 ..< n {
		flat[i * 2], flat[i * 2 + 1] = project(clipped[i])
	}
	poly(&flat[0], i32(n), fill, fill_alpha, line_rgb, dashed)
}

// A world polygon filled with the background (hiding what is behind it) or hollow (fill_alpha 0).
draw_world_poly :: proc(pts: []V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	fill_world_poly(pts, BG, fill_alpha, line_rgb, dashed)
}

fill_world_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	c: [8]V3
	for p, i in pts {c[i] = to_cam(p)}
	draw_cam_poly(c[:len(pts)], fill, fill_alpha, line_rgb, dashed)
}

draw_world_line :: proc(a, b: V3, rgb: u32) {
	ca, cb := to_cam(a), to_cam(b)
	if ca.z < NEAR && cb.z < NEAR {return}
	if ca.z < NEAR {ca = ca + (cb - ca) * ((NEAR - ca.z) / (cb.z - ca.z))}
	if cb.z < NEAR {cb = cb + (ca - cb) * ((NEAR - cb.z) / (ca.z - cb.z))}
	x1, y1 := project(ca)
	x2, y2 := project(cb)
	line(x1, y1, x2, y2, rgb)
}

BOX_FACES := [6][4]int{{0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 5, 4}, {2, 3, 7, 6}, {0, 1, 3, 2}, {4, 5, 7, 6}}

// Draws the faces of a box that face the camera. corners are in camera space; bit 0 of the index is
// the high x, bit 1 the high y, bit 2 the high z.
draw_cam_box :: proc(corners: [8]V3, fill_alpha: f32, line_rgb: u32, dashed: bool) {
	centre: V3
	for c in corners {centre += c}
	centre /= 8
	for face in BOX_FACES {
		q := [4]V3{corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]}
		fc := (q[0] + q[1] + q[2] + q[3]) / 4
		n := fc - centre
		if n.x * fc.x + n.y * fc.y + n.z * fc.z >= 0 {continue} // facing away
		draw_cam_poly(q[:], BG, fill_alpha, line_rgb, dashed)
	}
}

draw_world_box :: proc(lo, hi: V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	corners: [8]V3
	for i in 0 ..< 8 {
		corners[i] = to_cam({lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z})
	}
	draw_cam_box(corners, fill_alpha, line_rgb, dashed)
}

// --- The street ------------------------------------------------------------------------------

X0 :: f32(game.STREET_LO) - 6
X1 :: f32(game.STREET_HI) + 6

draw_ground :: proc() {
	// Paving on both pavements, a kerb on each side of the road, and its broken centre line.
	for z in 1 ..< game.GRID_D {draw_world_line({X0, 0, f32(z)}, {X1, 0, f32(z)}, GROUND)}
	for x := X0; x <= X1; x += 1 {
		draw_world_line({x, 0, 0}, {x, 0, game.GRID_D}, GROUND)
		if int(x) % 2 == 0 {draw_world_line({x, 0, game.ROAD_END}, {x, 0, game.FAR_WALL}, GROUND)}
	}
	for z in ([?]f32{game.GRID_D, game.GRID_D + 0.15, game.ROAD_END - 0.15, game.ROAD_END}) {
		draw_world_line({X0, 0, z}, {X1, 0, z}, KERB)
	}
	mid := f32(game.GRID_D + game.ROAD_END) / 2
	for x := X0; x < X1; x += 3 {draw_world_line({x, 0, mid}, {x + 1.4, 0, mid}, KERB)}
	for l in state.litter[:state.litter_n] {
		c, s := math.cos(l.turn), math.sin(l.turn)
		q: [4]V3
		for &v, i in q {
			a: f32 = 0.105 if i == 0 || i == 3 else -0.105
			b: f32 = 0.148 if i < 2 else -0.148
			v = {l.x + a * c - b * s, 0.005, l.z + a * s + b * c}
		}
		draw_world_poly(q[:], 1, LITTER)
	}
}

// A row of shops along z = wz, seen only from its own side (dir +1 when the street is at greater z).
draw_shops :: proc(wz, dir: f32) {
	if (cam.pos.z - wz) * dir <= 0 {return}
	rect :: proc(x0, x1, y0, y1, z: f32, rgb: u32) {
		q := [4]V3{{x0, y0, z}, {x1, y0, z}, {x1, y1, z}, {x0, y1, z}}
		draw_world_poly(q[:], 1, rgb)
	}
	n := 0
	for x := X0; x < X1; x += 4 {
		h := WALL_H + 0.5 * f32((n * 7) % 3)
		rect(x, x + 4, 0, h, wz, WALL_LINE)
		rect(x + 0.3, x + 2.5, 0.6, 2.3, wz, WALL_DIM) // the shop window
		rect(x + 2.8, x + 3.7, 0, 2.3, wz, WALL_DIM) // the door
		rect(x + 0.2, x + 3.8, 2.5, 3.0, wz, WALL_DIM) // the sign, with nothing on it
		for w in 0 ..< 2 {rect(x + 0.6 + f32(w) * 1.7, x + 1.6 + f32(w) * 1.7, 3.4, 4.2, wz, WALL_DIM)}
		n += 1
	}
}

// The places the pavement can be: a bus stop at the kerb, a station clock over the far shops, and a stadium
// at the end of the street. Each stays when the next arrives.
draw_stadium :: proc() {
	if state.level[.Place] < 3 {return}
	x: f32 = 42
	if cam.f.x <= 0 {return} // at the east end of the street
	for z in ([?]f32{1.5, 10.5}) {
		draw_world_box({x + 4, 0, z - 0.2}, {x + 4.3, 9, z + 0.2}, 1, WALL_LINE)
		draw_world_box({x + 4, 9, z - 1.8}, {x + 4.3, 11, z + 1.8}, 1, HILITE)
		for i in 1 ..< 4 {draw_world_line({x + 3.99, 9, z - 1.8 + 0.9 * f32(i)}, {x + 3.99, 11, z - 1.8 + 0.9 * f32(i)}, HILITE)}
		draw_world_line({x + 3.99, 10, z - 1.8}, {x + 3.99, 10, z + 1.8}, HILITE)
	}
	draw_world_box({x, 0, -8}, {x + 3, 5, 20}, 1, WALL_LINE)
	for z: f32 = -8; z < 20; z += 2 {draw_world_line({x - 0.01, 0, z}, {x - 0.01, 5, z}, WALL_DIM)}
	draw_world_line({x - 0.01, 3.6, -8}, {x - 0.01, 3.6, 20}, WALL_LINE)
}

draw_station :: proc() {
	if state.level[.Place] < 2 || cam.pos.z > game.FAR_WALL {return}
	z := f32(game.FAR_WALL) - 0.02
	q := [4]V3{{4.4, 2.45, z}, {8.6, 2.45, z}, {8.6, 4.5, z}, {4.4, 4.5, z}}
	draw_world_poly(q[:], 1, TEXT)
	c := V3{6.5, 3.45, z - 0.02}
	face: [8]V3
	for &v, i in face {
		a := (f32(i) + 0.5) * math.PI / 4
		v = c + {0.85 * math.cos(a), 0.85 * math.sin(a), 0}
	}
	draw_world_poly(face[:], 1, HILITE)
	m := state.time / 60 * math.TAU / 60 // the minute hand keeps the run's own time
	draw_world_line(c, c + {-0.7 * math.sin(m), 0.7 * math.cos(m), 0}, HILITE)
	draw_world_line(c, c + {-0.45 * math.sin(m / 12), 0.45 * math.cos(m / 12), 0}, HILITE)
}

BUS_STOP :: V3{9.6, 0, 3.92}
draw_bus_stop :: proc() {
	b := BUS_STOP
	draw_world_box({b.x - 0.03, 0, b.z - 0.03}, {b.x + 0.03, 2.2, b.z + 0.03}, 1, TEXT)
	draw_world_box({b.x - 0.25, 2.2, b.z - 0.03}, {b.x + 0.25, 2.65, b.z + 0.03}, 1, TEXT)
}

draw_phone :: proc() {
	g := &state
	faced := g.phase == .Play && game.facing_phone(g)
	blink := g.ringing && math.mod(anim, 1.6) < 0.8
	rgb: u32 = HILITE if faced || blink else PHONE
	x0 := f32(game.PHONE_X) + 0.1
	if blink {x0 += 0.015 * math.sin(anim * 60)}
	x1, z1: f32 = x0 + 0.8, 0.85
	draw_world_box({x0, 0, 0.05}, {x1, 2.25, z1}, 1, rgb)
	draw_world_box({x0 - 0.04, 2.25, 0.02}, {x1 + 0.04, 2.42, z1 + 0.04}, 1, rgb)
	if cam.pos.z > z1 {
		// The door's panes, with the phone behind them.
		for r in 0 ..< 3 {
			y := 0.55 + f32(r) * 0.55
			q := [4]V3{{x0 + 0.1, y, z1 + 0.005}, {x1 - 0.1, y, z1 + 0.005}, {x1 - 0.1, y + 0.48, z1 + 0.005}, {x0 + 0.1, y + 0.48, z1 + 0.005}}
			draw_world_poly(q[:], 1, PHONE_DIM)
		}
		h := [4]V3{{x0 + 0.3, 1.2, z1 + 0.01}, {x0 + 0.5, 1.2, z1 + 0.01}, {x0 + 0.5, 1.5, z1 + 0.01}, {x0 + 0.3, 1.5, z1 + 0.01}}
		draw_world_poly(h[:], 1, rgb)
	}
}

// What the plane drops: flyers turning over as they come down, over the whole street.
draw_falling :: proc() {
	if state.level[.Plane] == 0 || game.stock(&state) <= 0 {return}
	for i in 0 ..< 70 {
		k := f32(i)
		fall := math.mod(k * 0.618 + anim * (0.10 + 0.04 * math.mod(k * 0.37, 1)), 1)
		x := f32(game.STREET_LO) + math.mod(k * 7.31, f32(game.STREET_HI - game.STREET_LO)) + 0.5 * math.sin(anim * 1.3 + k)
		z := 0.5 + math.mod(k * 3.77, 11)
		y := 8 * (1 - fall)
		c, s := math.cos(anim * 1.7 + k), math.sin(anim * 1.7 + k)
		q := [4]V3{{x - 0.1, y - 0.14 * s, z - 0.14 * c}, {x + 0.1, y - 0.14 * s, z - 0.14 * c}, {x + 0.1, y + 0.14 * s, z + 0.14 * c}, {x - 0.1, y + 0.14 * s, z + 0.14 * c}}
		if to_cam({x, y, z}).z > 0.8 {draw_world_poly(q[:], 1, PAPER)}
	}
}

CARTON_W :: 0.4
CARTON_H :: 0.28
CARTON_COLS :: 5

// Twenty cartons, five across and four high. They go from the top, the right-hand end first.
draw_cartons :: proc() {
	left := game.cartons_left(&state)
	faced := state.phase == .Play && game.facing_cartons(&state) && game.target(&state) < 0
	rgb: u32 = HILITE if faced else CARD
	// Columns far to near from the camera, each from the bottom up.
	cols := [CARTON_COLS]int{0, 1, 2, 3, 4}
	// The very last one stands in the middle, where it is faced from either cell.
	mid :: proc(c: int) -> f32 {
		at := 2 if game.boxed(&state) == 1 else c
		return f32(game.CARTON_X) + (f32(at) + 0.5) * CARTON_W
	}
	for i in 1 ..< CARTON_COLS {
		for j := i; j > 0 && abs(mid(cols[j]) - cam.pos.x) > abs(mid(cols[j - 1]) - cam.pos.x); j -= 1 {
			cols[j], cols[j - 1] = cols[j - 1], cols[j]
		}
	}
	for c in cols {
		for r in 0 ..< game.CARTONS / CARTON_COLS {
			if r * CARTON_COLS + c >= left {break}
			x, y := mid(c) - CARTON_W / 2, f32(r) * CARTON_H
			draw_world_box({x + 0.01, y, 0.12}, {x + CARTON_W - 0.01, y + CARTON_H, 0.62}, 1, rgb)
			draw_world_line({x + CARTON_W / 2, y + CARTON_H - 0.08, 0.625}, {x + CARTON_W / 2, y + CARTON_H, 0.625}, rgb) // tape
		}
	}
}

// --- People ----------------------------------------------------------------------------------

// Parts of one figure, collected and drawn far to near.
Part :: struct {
	c:    [8]V3, // world corners, indexed as draw_cam_box wants
	rgb:  u32,
	dist: f32,
}
parts: [12]Part
part_n: int

Pose :: struct {
	at:   V3,
	f, r: V3,
	h:    f32, // height over 1.7 m
	rgb:  u32,
}

// A box on a figure: y0 to y1 up, w wide, d deep, off to one side; its bottom and top may sit at different
// distances forward, which is how a limb swings.
limb :: proc(p: Pose, y0, y1, w, d, side, fwd0, fwd1: f32, rgb: u32) {
	if part_n >= len(parts) {return}
	part := &parts[part_n]
	part_n += 1
	centre: V3
	for i in 0 ..< 8 {
		s := side + (w / 2 if i & 1 != 0 else -w / 2)
		up := i & 2 != 0
		fw := (fwd1 if up else fwd0) + (d / 2 if i & 4 != 0 else -d / 2)
		v := p.at + p.r * s + p.f * fw
		v.y = (y1 if up else y0) * p.h
		part.c[i] = v
		centre += v / 8
	}
	part.rgb = rgb
	e := centre - cam.pos
	part.dist = e.x * e.x + e.y * e.y + e.z * e.z
}

Figure :: struct {
	x, z, fx, fz: f32,
	look:         u32,
	phase:        f32,
	moving:       bool,
	reading:      bool, // a flyer held up to the face
	flyer:        bool, // carried at the side
	offering:     bool, // an arm held out with a flyer in it
	stack:        bool, // a stack under the other arm
	bowed:        bool, // head down
	rgb:          u32,
}

draw_figure :: proc(fg: Figure) {
	part_n = 0
	p := Pose{at = {fg.x, 0, fg.z}, f = {fg.fx, 0, fg.fz}, r = {-fg.fz, 0, fg.fx}, h = 0.9 + 0.2 * f32((fg.look >> 4) & 15) / 15, rgb = fg.rgb}
	wide := 0.34 + 0.1 * f32((fg.look >> 8) & 7) / 7
	sw: f32 = 0.24 * math.sin(fg.phase) if fg.moving else 0
	limb(p, 0, 0.82, 0.13, 0.14, -0.09, sw, 0, fg.rgb)
	limb(p, 0, 0.82, 0.13, 0.14, 0.09, -sw, 0, fg.rgb)
	if (fg.look >> 11) & 3 == 0 { 	// a long coat
		limb(p, 0.5, 1.42, wide + 0.04, 0.26, 0, 0, 0, fg.rgb)
	} else {
		limb(p, 0.82, 1.42, wide, 0.22, 0, 0, 0, fg.rgb)
	}
	nod: f32 = 0.08 if fg.bowed || fg.reading else 0
	limb(p, 1.46 - nod, 1.7 - nod, 0.19, 0.2, 0, nod, nod, fg.rgb)
	if (fg.look >> 13) & 3 == 0 {limb(p, 1.7 - nod, 1.78 - nod, 0.25, 0.27, 0, nod, nod, fg.rgb)} // a hat
	arm := wide / 2 + 0.06
	switch {
	case fg.reading:
		limb(p, 1.12, 1.38, 0.09, 0.1, -arm + 0.04, 0.26, 0, fg.rgb)
		limb(p, 1.12, 1.38, 0.09, 0.1, arm - 0.04, 0.26, 0, fg.rgb)
		limb(p, 1.12, 1.42, 0.21, 0.01, 0, 0.34, 0.36, PAPER)
	case fg.offering:
		limb(p, 1.1, 1.38, 0.09, 0.1, arm - 0.03, 0.42, 0, fg.rgb)
		limb(p, 1.08, 1.36, 0.21, 0.01, arm - 0.03, 0.5, 0.52, PAPER)
		limb(p, 0.85, 1.4, 0.09, 0.1, -arm, 0.12, 0, fg.rgb)
	case:
		limb(p, 0.8, 1.4, 0.09, 0.1, -arm, -sw * 0.8, 0, fg.rgb)
		limb(p, 0.8, 1.4, 0.09, 0.1, arm, sw * 0.8, 0, fg.rgb)
		if fg.flyer {limb(p, 0.58, 0.86, 0.01, 0.2, arm, sw * 0.8, sw * 0.8, PAPER)}
	}
	if fg.stack {
		limb(p, 0.95, 1.07, 0.23, 0.3, -arm, 0.18, 0.18, PAPER)
	} else if (fg.look >> 15) & 3 == 0 {
		limb(p, 0.5, 0.78, 0.1, 0.3, -arm - 0.04, -sw * 0.8, 0, fg.rgb) // a bag
	}
	for i in 1 ..< part_n {
		k := parts[i]
		j := i - 1
		for j >= 0 && parts[j].dist < k.dist {
			parts[j + 1] = parts[j]
			j -= 1
		}
		parts[j + 1] = k
	}
	for &q in parts[:part_n] {
		c: [8]V3
		for v, i in q.c {c[i] = to_cam(v)}
		draw_cam_box(c, 1, q.rgb, false)
	}
}

draw_person :: proc(p: ^game.Person, targeted: bool) {
	fg := Figure {
		x      = p.x,
		z      = p.z,
		fx     = p.dir,
		look   = p.look,
		phase  = p.phase,
		flyer  = p.flyer,
		rgb    = HILITE if targeted else FAR_PERSON if p.far else PERSON,
		moving = p.mood == .Walking || p.mood == .Carrying || (p.mood == .Reacting && (p.t <= 0 || p.react == .Run || p.react == .Cry)),
	}
	fg.reading = p.mood == .Reading
	fg.bowed = p.mood == .Reacting && p.react == .Cry
	// Those who want another, and those who look back, turn to face you.
	if (p.mood == .Waiting || p.mood == .Reacting && p.react == .Look_Back && p.t > 0) && !p.far {
		dx, dz := cam.pos.x - p.x, cam.pos.z - p.z
		if d := math.sqrt(dx * dx + dz * dz); d > 0.1 {fg.fx, fg.fz = dx / d, dz / d}
	}
	draw_figure(fg)
}

draw_helper :: proc(h: ^game.Helper) {
	draw_figure({x = h.x, z = h.z, fx = h.fx, fz = h.fz, look = h.look, phase = h.phase, moving = h.moving && h.state != .Working, stack = h.stack > 0, offering = h.state == .Working && h.arm > 0.7, rgb = HELPER})
}

draw_warden :: proc() {
	w := &state.warden
	fg := Figure{x = w.x, z = w.z, fx = w.dir, look = 0x8880 | 1 << 11, phase = w.phase, moving = w.state != .Counting, rgb = WARDEN}
	if w.state == .Counting { 	// writing it down, facing the player
		dx, dz := cam.pos.x - w.x, cam.pos.z - w.z
		if d := math.sqrt(dx * dx + dz * dz); d > 0.1 {fg.fx, fg.fz = dx / d, dz / d}
		fg.reading = true
	}
	draw_figure(fg)
}

draw_sweeper :: proc() {
	s := &state.sweeper
	draw_figure({x = s.x, z = s.z, fx = 1, look = 0xa880, phase = s.phase, moving = true, rgb = PHONE})
	// The broom, going from side to side ahead of them.
	side := 0.35 * math.sin(s.phase * 0.7)
	draw_world_line({s.x + 0.15, 1.15, s.z + 0.1}, {s.x + 0.75, 0.12, s.z + side}, CARD)
	draw_world_box({s.x + 0.7, 0, s.z + side - 0.22}, {s.x + 0.8, 0.14, s.z + side + 0.22}, 1, CARD)
}

// Everything that stands up, drawn far to near by its distance on the ground.
Thing :: struct {
	kind: enum {Cartons, Phone, Bus_Stop, Person, Helper, Warden, Sweeper},
	i:    int,
	dist: f32,
}

draw_scene :: proc() {
	g := &state
	cam = make_cam(g)
	draw_ground()
	draw_shops(0, 1)
	draw_stadium()
	draw_shops(game.FAR_WALL, -1)
	draw_station()
	things: [game.MAX_PEOPLE + game.MAX_HELPERS + 5]Thing
	n := 0
	add :: proc(things: []Thing, n: ^int, t: Thing, x, z: f32) {
		dx, dz := x - cam.pos.x, z - cam.pos.z
		if dx * cam.f.x + dz * cam.f.z < 0.1 {return} // behind the camera
		things[n^] = t
		things[n^].dist = dx * dx + dz * dz
		n^ += 1
	}
	// The cartons' nearest point: they are wide, and nothing gets behind them.
	add(things[:], &n, {kind = .Cartons}, clamp(cam.pos.x, game.CARTON_X, game.CARTON_X + 2), 0.4)
	add(things[:], &n, {kind = .Phone}, game.PHONE_X + 0.5, 0.6)
	if g.level[.Place] > 0 {add(things[:], &n, {kind = .Bus_Stop}, BUS_STOP.x, BUS_STOP.z)}
	if g.warden.state != .Away {add(things[:], &n, {kind = .Warden}, g.warden.x, g.warden.z)}
	if g.sweeper.here {add(things[:], &n, {kind = .Sweeper}, g.sweeper.x, g.sweeper.z)}
	for &p, i in g.people {if p.alive {add(things[:], &n, {kind = .Person, i = i}, p.x, p.z)}}
	for &h, i in g.helpers {if h.alive {add(things[:], &n, {kind = .Helper, i = i}, h.x, h.z)}}
	for i in 1 ..< n {
		k := things[i]
		j := i - 1
		for j >= 0 && things[j].dist < k.dist {
			things[j + 1] = things[j]
			j -= 1
		}
		things[j + 1] = k
	}
	lit: [4]int
	lit_n := game.targets(g, &lit) if g.phase == .Play && !g.on_phone && !g.reading else 0
	for t in things[:n] {
		switch t.kind {
		case .Cartons:
			draw_cartons()
		case .Phone:
			draw_phone()
		case .Bus_Stop:
			draw_bus_stop()
		case .Warden:
			draw_warden()
		case .Sweeper:
			draw_sweeper()
		case .Person:
			on := false
			for i in lit[:lit_n] {if i == t.i {on = true}}
			draw_person(&g.people[t.i], on)
		case .Helper:
			draw_helper(&g.helpers[t.i])
		}
	}
	draw_falling()
	if g.phase == .Play && !g.on_phone && !g.reading && !game.over(g) {
		// Nearest first; a line that would land on another goes under it, and past four it is not drawn.
		said_n = 0
		if g.warden.state == .Counting {
			w := game.Person{x = g.warden.x, z = g.warden.z, say_t = 1, say = "One, two, three..."}
			draw_speech(&w)
		}
		#reverse for t in things[:n] {if t.kind == .Person {draw_speech(&g.people[t.i])}}
	}
}

said: [12][3]f32 // left, right and baseline of what has been said this frame
said_n: int

draw_speech :: proc(p: ^game.Person) {
	if p.say_t <= 0 {return}
	c := to_cam({p.x, 1.95, p.z})
	if c.z < 0.7 || c.z > 13 {return}
	x, y := project(c)
	if x < 12 || x > W - 12 {return}
	half := f32(len(p.say)) * 2.5 + 3
	mid := clamp(x, half, W - half)
	at := max(y, 38)
	again := true
	for tries := 0; again; tries += 1 {
		if tries > 3 || said_n >= len(said) {return}
		again = false
		for o in said[:said_n] {
			if mid + half > o[0] && mid - half < o[1] && abs(at - o[2]) < 9 {
				at = o[2] + 9
				again = true
				break
			}
		}
	}
	said[said_n] = {mid - half, mid + half, at}
	said_n += 1
	draw_text(mid, at, p.say, DIM if p.far else HILITE, 1, true)
}

// The player's stack, low in the view, and the flyer going out on a held-out arm.
draw_held :: proc() {
	g := &state
	if g.held > 0 {
		thick := 0.012 + 0.24 * math.sqrt(f32(g.held) / 500)
		corners: [8]V3
		for i in 0 ..< 8 {
			corners[i] = {-0.5 if i & 1 == 0 else -0.24, -0.36 if i & 2 == 0 else -0.36 + thick, 0.9 if i & 4 == 0 else 1.2}
		}
		draw_cam_box(corners, 1, PAPER, false)
	}
	if g.arm > 0 {
		k := math.sin(g.arm / game.arm_time(g) * math.PI) // out and back
		z, y := 0.75 + 0.5 * k, -0.42 + 0.2 * k
		q := [4]V3{{0.02, y - 0.13, z}, {0.23, y - 0.13, z}, {0.23, y + 0.13, z + 0.05}, {0.02, y + 0.13, z + 0.05}}
		draw_cam_poly(q[:], BG, 1, PAPER)
		// Print on it, too small to read.
		for i in 0 ..< 4 {
			ly := y + 0.08 - f32(i) * 0.05
			x1, y1 := project({0.05, ly, z + 0.02})
			x2, y2 := project({0.2 if i % 2 == 0 else 0.16, ly, z + 0.02})
			line(x1, y1, x2, y2, DIM)
		}
	}
}

// --- HUD -------------------------------------------------------------------------------------

text :: proc(x, y: f32, s: string, rgb: u32 = TEXT, scale: i32 = 1, centered := false) {
	draw_text(x, y, s, rgb, scale, centered)
}

// The last flyer, held up to read.
draw_page :: proc() {
	lines: [game.PAGE_MAX]string
	n := game.page(&state, &lines)
	top := 100 - (f32(n) * 9 + 24) / 2
	bottom := 200 - top
	pts := [8]f32{58, top, 262, top, 262, bottom, 58, bottom}
	poly(&pts[0], 4, BG, 1, PAPER, false)
	text(W / 2, top + 14, lines[0], HILITE, 1, true)
	line(68, top + 18.5, 252, top + 18.5, DIM)
	buf: [64]u8
	y := top + 30
	for l, i in lines[1:n] {
		num := fmt.bprintf(buf[:], "%d.", i + 1)
		text(88 - f32(len(num)) * 5, y, num, DIM)
		text(92, y, l)
		y += 9
	}
}

draw_over :: proc() {
	g := &state
	fill_band(44, 118)
	a, b: [16]u8
	buf: [64]u8
	text(W / 2, 66, "100,000 FLYERS", HILITE, 2, true)
	text(W / 2, 86, fmt.bprintf(buf[:], "You handed out %s of them yerself.", game.commas(a[:], g.by_you)), TEXT, 1, true)
	text(W / 2, 98, fmt.bprintf(buf[:], "%s %s joined in.", game.commas(b[:], g.joined), "person" if g.joined == 1 else "people"), HELPER, 1, true)
	mins := int(g.time / 60)
	text(W / 2, 110, fmt.bprintf(buf[:], "It took %d:%02d:%02d.", mins / 60, mins % 60, int(g.time) % 60), TEXT, 1, true)
	if g.fined > 0 {
		c: [16]u8
		text(W / 2, 122, fmt.bprintf(buf[:], "You were fined $%s for litter.", game.commas(c[:], g.fined)), WARDEN, 1, true)
	}
	text(W / 2, 138, "A van has just pulled up with twenty more cartons.", DIM, 1, true)
	text(W / 2, 154, "Press Select to go again" if remote else "Press Space or click to go again", HILITE, 1, true)
}

draw_hud :: proc() {
	g := &state
	buf: [64]u8
	nbuf: [16]u8
	#partial switch g.phase {
	case .About:
		fill_band(36, 130)
		text(W / 2, 54, "ABOUT", HILITE, 2, true)
		text(W / 2, 72, "Canvasser of SPLORR!!", TEXT, 1, true)
		text(W / 2, 84, "A SPLORR!! game by TheGrumpyGameDev.", TEXT, 1, true)
		text(W / 2, 100, "Made in Odin by an AI agent (Claude Code)", DIM, 1, true)
		text(W / 2, 110, "at the author's direction.", DIM, 1, true)
		text(W / 2, 126, "Font: m5x7 by Daniel Linssen (CC0).", DIM, 1, true)
		text(W / 2, 152, "Press Space or click to go back", HILITE, 1, true)
		return
	case .Title:
		fill_band(40, 140)
		text(W / 2, 60, "CANVASSER OF SPLORR!!", HILITE, 2, true)
		text(W / 2, 78, "Hand out 100,000 flyers. Answer the phone.", TEXT, 1, true)
		if g.handed > 0 {text(W / 2, 90, fmt.bprintf(buf[:], "So far: %s", game.commas(nbuf[:], g.handed)), TEXT, 1, true)}
		if remote {
			text(W / 2, 106, "Up/Down: walk   Left/Right: turn", DIM, 1, true)
			text(W / 2, 116, "Rewind/Fast-forward: sidestep   Back: quit", DIM, 1, true)
			text(W / 2, 126, "Select: hold out a flyer, or take more", DIM, 1, true)
			text(W / 2, 136, "Keep Select held down to keep handing them out", DIM, 1, true)
			text(W / 2, 150, "Press Select to start", HILITE, 1, true)
		} else {
			text(W / 2, 106, "Space: hold out a flyer, or take more from the cartons", DIM, 1, true)
			text(W / 2, 116, "W/S or Up/Down: walk   Q/E or Left/Right: turn   A/D: sidestep", DIM, 1, true)
			text(W / 2, 126, "Mouse: click sides to turn, top to walk, bottom for Space", DIM, 1, true)
			text(W / 2, 136, "Keep Space held down to keep handing them out", DIM, 1, true)
			text(W / 2, 150, "Press Space or click to continue" if g.handed > 0 else "Press Space or click to start", HILITE, 1, true)
			text(W / 2, 170, "About: press I or click here", DIM, 1, true)
		}
		return
	}
	if game.over(g) {
		draw_over()
		return
	}
	if g.reading {
		draw_page()
		return
	}
	draw_held()
	// The top line on a dark backing, with the count as a bar under it.
	pts := [8]f32{0, 0, W, 0, W, 16, 0, 16}
	poly(&pts[0], 4, BG, 0.85, BG, false)
	text(4, 10, fmt.bprintf(buf[:], "%s / 100,000", game.commas(nbuf[:], g.handed)), HILITE)
	if n := game.helping(g); n > 0 {
		hbuf: [32]u8
		text(W / 2, 10, fmt.bprintf(hbuf[:], "%d %s joined in", n, "has" if n == 1 else "have"), HELPER, 1, true)
	}
	cbuf: [24]u8
	held := fmt.bprintf(cbuf[:], "In hand: %d", g.held)
	text(W - 4 - 5 * f32(len(held)), 10, held, TEXT if g.held > 0 else CARD)
	line(0, 15.5, W, 15.5, GROUND)
	line(0, 15.5, W * f32(g.handed) / game.TOTAL, 15.5, HILITE)
	mbuf, cbuf2: [16]u8
	text(4, 26, fmt.bprintf(mbuf[:], "$%s", game.commas(cbuf2[:], game.cash(g))), CARD)
	if g.ringing {text(W - 4 - 5 * 18, 26, "The phone is ringing", PHONE)}
	if g.warden.state == .Coming {text(W - 4 - 5 * 18, 37, "A warden is coming", WARDEN)}
	if g.on_phone {
		draw_catalogue()
		return
	}
	if g.fine_t > 0 {
		fa: [16]u8
		fb: [64]u8
		backed_line(H - 6, fmt.bprintf(fb[:], "Fined $%s for litter.", game.commas(fa[:], g.last_fine)), WARDEN)
	} else if g.message != "" {
		backed_line(H - 6, g.message, HILITE)
	} else if d := game.describe(g); d != "" {
		backed_line(H - 6, d, DIM)
	}
}

// What the phone offers: one line each, the chosen one's blurb under the list.
draw_catalogue :: proc() {
	g := &state
	fill_band(32, 162)
	text(W / 2, 44, "\"What do you need?\"", PHONE, 1, true)
	list: [len(game.Upgrade)]game.Upgrade
	n := game.offers(g, &list)
	y: f32 = 58
	sweep := 1 if game.sweeper_for_hire(g) else 0
	pick := min(g.pick, n + sweep)
	for i in 0 ..= n + sweep {
		sel := i == pick
		col: u32 = HILITE if sel else TEXT
		if i < n + sweep && i == n {
			p := game.sweep_price(g)
			if game.cash(g) < p {col = DIM}
			text(40, y, "A street sweeper", col)
			nbuf, pbuf: [16]u8
			t := fmt.bprintf(pbuf[:], "$%s", game.commas(nbuf[:], p))
			text(W - 40 - 5 * f32(len(t)), y, t, col)
		} else if i == n + sweep {
			text(40, y, "Hang up", HILITE if sel else DIM)
		} else {
			u := list[i]
			p := game.price(g, u)
			if game.cash(g) < p {col = DIM}
			text(40, y, game.CATALOGUE[u].name[g.level[u]], col)
			nbuf, pbuf: [16]u8
			t := fmt.bprintf(pbuf[:], "$%s", game.commas(nbuf[:], p))
			text(W - 40 - 5 * f32(len(t)), y, t, col)
		}
		if sel {text(30, y, ">", HILITE)}
		y += 9
	}
	if sweep == 1 && pick == n {
		sbuf: [64]u8
		text(W / 2, 176, fmt.bprintf(sbuf[:], "There are %d flyers on the ground.", g.litter_n), TEXT, 1, true)
	}
	if pick < n {
		u := list[pick]
		text(W / 2, 176, game.CATALOGUE[u].blurb[g.level[u]], TEXT, 1, true)
	}
	if g.message != "" {
		text(W / 2, 188, g.message, HILITE, 1, true)
	} else {
		text(W / 2, 188, "Up/Down: choose   Space: buy   Turn: hang up", DIM, 1, true)
	}
}

// A centred line of text on a dark backing, so the scene's lines don't run through it (December 14, 2026,
// after the playthrough found the box table's edge crossing its line). The width is estimated: m5x7 is
// about 5 px a character.
backed_line :: proc(y: f32, s: string, rgb: u32) {
	w := f32(len(s)) * 5 + 12
	x0, x1 := max(0, W / 2 - w / 2), min(W, W / 2 + w / 2)
	pts := [8]f32{x0, y - 9, x1, y - 9, x1, y + 3, x0, y + 3}
	poly(&pts[0], 4, BG, 0.85, BG, false)
	text(W / 2, y, s, rgb, 1, true)
}

fill_band :: proc(y, h: f32) {
	pts := [8]f32{0, y, W, y, W, y + h, 0, y + h}
	poly(&pts[0], 4, BG, 0.85, BG, false)
}

draw :: proc() {
	clear_screen(BG)
	draw_scene()
	draw_hud()
}
