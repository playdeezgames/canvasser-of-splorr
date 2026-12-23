// Money and what it buys. Every flyer anyone hands out pays $1, so cash is handed less spent and is never
// stored. Upgrades are bought over the phone; nobody says who is on the other end.
package game

PHONE_X :: 8 // the phone box fills this cell in row 0

Upgrade :: enum u8 {Stack, Line, Arm, Convincing, Place, Fan, Shoes, Recruit, Wipers, Letterboxes, Plane}
MAX_LEVEL :: 4

Entry :: struct {
	levels: int,
	unlock: int, // flyers handed out before the phone offers it
	price:  [MAX_LEVEL]int,
	name:   [MAX_LEVEL]string,
	blurb:  [MAX_LEVEL]string,
}

CATALOGUE := [Upgrade]Entry {
	.Stack = {4, 25, {40, 250, 1_200, 5_000}, {"A bigger stack", "A satchel", "A sack", "A trolley"}, {"Carry 100.", "Carry 200.", "Carry 350.", "Carry 500: a whole ream."}},
	.Line = {4, 40, {60, 400, 2_000, 6_000}, {"\"Excuse me.\"", "\"This is yours.\"", "\"You dropped this.\"", "\"It's about you.\""}, {"More people take one.", "More people take one.", "More people take one.", "Nearly everyone takes one."}},
	.Arm = {3, 100, {100, 700, 2_500, 0}, {"A quicker arm", "A quicker elbow", "A quicker wrist", ""}, {"Less wait between flyers.", "Less wait between flyers.", "Hardly any wait at all.", ""}},
	.Convincing = {3, 150, {150, 1_000, 4_000, 0}, {"Bolder print", "Nicer paper", "Colour", ""}, {"More readers join in.", "More readers join in.", "Many more readers join in.", ""}},
	.Place = {3, 200, {200, 1_500, 7_000, 0}, {"A bus stop", "A station", "A stadium", ""}, {"More people walk past.", "A lot more people walk past.", "The match is letting out.", ""}},
	.Fan = {3, 300, {300, 1_500, 5_000, 0}, {"One in each hand", "A fan of three", "A fan of four", ""}, {"Two people at a time.", "Three people at a time.", "Four people at a time.", ""}},
	.Shoes = {3, 600, {500, 2_500, 7_000, 0}, {"Comfortable shoes", "Coffee for everyone", "Matching hats", ""}, {"Those who joined in work faster.", "They work faster still.", "They have never been happier.", ""}},
	.Recruit = {1, 3_000, {3_000, 0, 0, 0}, {"Word of mouth", "", "", ""}, {"Their flyers bring people in too.", "", "", ""}},
	.Wipers = {1, 4_000, {2_500, 0, 0, 0}, {"Windscreen wipers", "", "", ""}, {"Every parked car gets one.", "", "", ""}},
	.Letterboxes = {1, 10_000, {6_000, 0, 0, 0}, {"Letterboxes", "", "", ""}, {"Every house gets one.", "", "", ""}},
	.Plane = {1, 35_000, {15_000, 0, 0, 0}, {"A plane", "", "", ""}, {"Everywhere gets some.", "", "", ""}},
}

// What each level is worth, level 0 first.
STACKS := [?]int{50, 100, 200, 350, 500}
TAKES := [?]f32{0.62, 0.70, 0.78, 0.86, 0.93}
ARMS := [?]f32{0.4, 0.3, 0.22, 0.15}
JOINS := [?]f32{0.006, 0.011, 0.017, 0.025}
CROWDS := [?]f32{1, 0.75, 0.55, 0.42} // times the gap between people
FANS := [?]int{1, 2, 3, 4}
AWAY_RATES := [?]f32{0.10, 0.14, 0.18, 0.23} // flyers a second from each helper on another street
POST_ARMS := [?]f32{1.2, 1.0, 0.8, 0.6} // seconds between flyers for the helpers across the road
WIPER_RATE :: 2
LETTERBOX_RATE :: 5
PLANE_RATE :: 14
RECRUIT_SHARE :: 0.25 // with word of mouth, helpers on this street recruit at this share of the player's chance
RECRUIT_PER :: 1_200 // and those elsewhere bring in one for this many flyers

cash :: proc(g: ^Game) -> int {return g.handed - g.spent}
hand_max :: proc(g: ^Game) -> int {return STACKS[g.level[.Stack]]}
arm_time :: proc(g: ^Game) -> f32 {return ARMS[g.level[.Arm]]}
bulk_rate :: proc(g: ^Game) -> f32 {
	return f32(g.level[.Wipers]) * WIPER_RATE + f32(g.level[.Letterboxes]) * LETTERBOX_RATE + f32(g.level[.Plane]) * PLANE_RATE
}

unlocked :: proc(g: ^Game, u: Upgrade) -> bool {return g.handed >= CATALOGUE[u].unlock}
for_sale :: proc(g: ^Game, u: Upgrade) -> bool {return unlocked(g, u) && g.level[u] < CATALOGUE[u].levels}
price :: proc(g: ^Game, u: Upgrade) -> int {return CATALOGUE[u].price[g.level[u]]}

// What the phone offers, in order.
offers :: proc(g: ^Game, out: ^[len(Upgrade)]Upgrade) -> int {
	n := 0
	for u in Upgrade {
		if for_sale(g, u) {
			out[n] = u
			n += 1
		}
	}
	return n
}

buy :: proc(g: ^Game, u: Upgrade) -> bool {
	if !for_sale(g, u) || cash(g) < price(g, u) {return false}
	g.spent += price(g, u)
	g.level[u] += 1
	if g.level[u] == 1 {add_bought(g, u)}
	sound(g, .Buy)
	return true
}

add_bought :: proc(g: ^Game, u: Upgrade) {
	g.bought[g.bought_n] = u
	g.bought_n += 1
}

is_phone_cell :: proc(x, z: int) -> bool {return x == PHONE_X && z == 0}
facing_phone :: proc(g: ^Game) -> bool {return is_phone_cell(g.px + DIR_DX[g.facing], g.pz + DIR_DZ[g.facing])}

// The phone rings when there is something new to buy, and stops once it is answered.
update_phone :: proc(g: ^Game) {
	for u in Upgrade {
		if unlocked(g, u) && !(u in g.rung) {
			g.rung += {u}
			if !g.ringing || u == .Stack {sound(g, .Ring)}
			g.ringing = !g.on_phone
			if u == .Stack {say(g, "The phone box by the cartons is ringing.")}
		}
	}
}

phone_press :: proc(g: ^Game, c: Command) {
	list: [len(Upgrade)]Upgrade
	n := offers(g, &list)
	sweep := sweeper_for_hire(g) // after the upgrades
	rows := n + (2 if sweep else 1) // the last row hangs up
	g.pick = min(g.pick, rows - 1) // what is offered can change while the phone is up
	switch c {
	case .Forward:
		g.pick = (g.pick + rows - 1) % rows
	case .Back:
		g.pick = (g.pick + 1) % rows
	case .Action:
		if sweep && g.pick == n {
			if hire_sweeper(g) {
				g.message = ""
			} else {
				say(g, "Yer short of money.")
				sound(g, .Bump)
			}
			return
		}
		if g.pick >= n {
			g.on_phone = false
			return
		}
		u := list[g.pick]
		if !buy(g, u) {
			say(g, "Yer short of money.")
			sound(g, .Bump)
			return
		}
		g.message = ""
		g.pick = min(g.pick, offers(g, &list)) // one sold out shortens the list
	case .Turn_Left, .Turn_Right, .Strafe_Left, .Strafe_Right:
		g.on_phone = false
	case .About:
	}
}
