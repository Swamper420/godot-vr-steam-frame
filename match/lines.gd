extends RefCounted
## What the match says out loud. The host picks key + variant; each peer formats it, so units
## and names are always the reader's own.

const L := {
	# streaks and skill
	streak3 = ["{n} has found the range.", "{n} is warming up nicely.", "Three for {n}, and dry gloves."],
	streak5 = ["{n} is clearing the street.", "Somebody check {n}'s sleeves.", "Five without a scratch for {n}."],
	streak8 = ["{n} has not been touched since teatime.", "Neighbours are drawing the curtains on {n}."],
	streak12 = ["The council has been asked to grit {n}.", "Snow now falls around {n}, not on."],
	streak_end = ["{n} ends {v}'s run at {k}.", "{v}'s run stops at {k}. Thank {n}."],
	multi2 = ["Two in one breath from {n}.", "{n} fitted two in."],
	multi3 = ["{n}: three down before the first one landed.", "Three. {n} did not even stand up straight."],
	headshot = ["{n} knocked the hat clean off {v}.", "{v} has snow in both ears. That was {n}."],
	deflect = ["{v} got their own snowball back, courtesy of {n}.", "{n} returned it to sender. {v} signed for it."],
	long = ["{n}, from {d}.", "{d}. {n} will be telling that one for years.", "{n} hit {v} from {d} away."],
	first = ["{n} opens the account.", "First one lands, and it is {n}'s."],
	# survival
	wave = ["Wave {k}. {c} coming up the street.", "Wave {k}. Count {c} hats.", "Wave {k}. {c} of them, and they brought twigs."],
	wave_new_pitcher = ["Wave {k}. Some of these have an arm on them."],
	wave_new_shieldbearer = ["Wave {k}. They have found the bin lids."],
	wave_new_bomber = ["Wave {k}. If one runs at you, do not hug it."],
	wave_new_brute = ["Wave {k}. Someone rolled one far too big."],
	wave_new_sniper = ["Wave {k}. Mind the far end of the street."],
	wave_boss = ["Wave {k}. Something large is moving the parked cars.", "Wave {k}. The church bell just rang itself."],
	stragglers = ["{c} left. Listen for the crunch.", "{c} still out there somewhere."],
	cleared = ["Street's clear. Supplies near you, {k} seconds.", "Quiet again. {k} seconds, and something useful has turned up."],
	boss_down = ["The King is a puddle.", "The crown rolls into the gutter."],
	out = ["{n} is out until the street is clear.", "{n} has gone in for soup. Hold the street."],
	back = ["{n} is back outside.", "{n} found dry gloves."],
	last_life = ["Last life. Keep your head down."],
	last_standing = ["Only {n} left out here."],
	boss_round = ["Round {k} of {c}. He is getting up again.", "Round {k} of {c}. Taller this time."],
	# player versus player
	go_ffa = ["Everyone for themselves. First to {k}."],
	go_ffa_open = ["Everyone for themselves."],
	go_team = ["Two sides, one street. First to {k}."],
	go_team_open = ["Two sides, one street."],
	go_hill = ["Hold the lantern ring. First to {k}."],
	go_hill_open = ["Hold the lantern ring."],
	go_survival = ["They are coming up from the river. Pack your snow."],
	go_boss = ["He was somebody's garden ornament once. Good luck."],
	go_sandbox = ["Practice yard. Nothing here can hurt you."],
	minute = ["One minute left."],
	ten = ["Ten seconds."],
	overtime = ["Level at the bell. Next point takes it."],
	lead_player = ["{n} takes the lead.", "{n} goes in front."],
	lead_team = ["{t} go in front.", "{t} take the lead."],
	near_limit = ["{n} needs one more good throw.", "{n} is almost there."],
	near_limit_team = ["{t} are almost there."],
	hill_soon = ["The lanterns move in ten seconds."],
	hill_moved = ["The ring has moved. Look for the lanterns."],
	hill_taken = ["{n} holds the ring."],
	hill_taken_team = ["{t} hold the ring."],
	hill_contested = ["The ring is being argued over."],
	joined = ["{n} wandered in from the cold."],
	left = ["{n} has gone home for tea."],
	# end of match
	win_player = ["{n} takes it, {k} points."],
	win_team = ["{t} take the street, {k} to {c}."],
	draw = ["Dead level. Nobody buys the cocoa."],
	overrun = ["The street belongs to the snowmen. You reached wave {k}."],
	victory = ["The square is quiet. That was the last of the Kings."],
}
const TEAM_NAMES := ["Nobody", "Red", "Blue", "The snowmen"]
const TEAM_ALT := {1: ["Orange", "Blue"], 2: ["Yellow", "Purple"], 3: ["White", "Black"]}


static func variants(key: String) -> int:
	return L[key].size() if L.has(key) else 1


static func team_name(t: int) -> String:
	var alt: int = int(Settings.value("access/colorblind"))
	if (t == Defs.Team.RED or t == Defs.Team.BLUE) and TEAM_ALT.has(alt):
		return TEAM_ALT[alt][t - 1]
	return TEAM_NAMES[clampi(t, 0, 3)]


static func distance(m: float) -> String:
	if int(Settings.value("ui/units")) == 1:
		return "%d feet" % roundi(m * 3.28084)
	return "%d metres" % roundi(m)


## a: {n, v: names; k, c: numbers; t: team; d: metres}
static func text(key: String, variant: int, a: Dictionary) -> String:
	var opts: Array = L.get(key, [key])
	var f := {}
	for k: String in a:
		match k:
			"t": f[k] = team_name(int(a[k]))
			"d": f[k] = distance(float(a[k]))
			_: f[k] = str(a[k])
	return str(opts[variant % opts.size()]).format(f)
