extends RefCounted
## Turns a partial match request into a complete, concrete rule set that every peer can rely on.
## The host resolves random choices here, before anything is broadcast.

const PREFIX := "match/"
## Everything the host decides for the whole match.
const KEYS := [
	"match/mode", "match/difficulty", "match/time_limit", "match/score_limit", "match/lives", "match/respawn",
	"match/friendly_fire", "match/player_damage", "match/speed_limit", "match/snowmen", "match/snowman_density",
	"match/bosses", "match/powerups", "match/powerup_rate", "match/shield_rules", "match/deflect",
	"match/city_size", "match/seed", "match/time_of_day", "match/weather", "match/wind",
]
const PVP := [Defs.Mode.FREE_FOR_ALL, Defs.Mode.TEAM_BATTLE, Defs.Mode.KING_OF_THE_HILL]
const LIVES := [Defs.Mode.SURVIVAL, Defs.Mode.BOSS_RUSH]

## Extras that are not user settings. A request may override any of them (tests do).
const EXTRAS := {
	bots = 0,              # AI players added by the host
	teams = false,         # King of the Hill: play it in teams
	countdown = 3.0,       # s, frozen before play
	intermission = 12.0,   # s, between waves
	protection = 2.5,      # s, no damage after a respawn
	overtime = 60.0,       # s, tie-break after the time limit
	boss_rounds = 5,       # Boss Rush length
	hill_radius = 5.0,     # m
	hill_hold = 60.0,      # s, before the ring moves
	hill_point = 2.0,      # s of holding per point
	load_timeout = 45.0,   # s the host waits for slow peers after it has loaded
}


static func resolve(request: Dictionary) -> Dictionary:
	var out := {}
	for key: String in request:
		out[key.trim_prefix(PREFIX)] = request[key]
	for key: String in KEYS:
		var k := key.trim_prefix(PREFIX)
		if out.get(k) == null:
			out[k] = Settings.value(key)
	for k: String in EXTRAS:
		if not out.has(k):
			out[k] = EXTRAS[k]
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	out.mode = clampi(int(out.mode), 0, Defs.Mode.size() - 1)
	out.seed = int(out.seed)
	if out.seed <= 0:
		out.seed = rng.randi_range(1, 999999)
	if int(out.time_of_day) >= Defs.TimeOfDay.size() or int(out.time_of_day) < 0:
		out.time_of_day = rng.randi_range(0, Defs.TimeOfDay.size() - 1)
	if int(out.weather) >= Defs.Weather.size() or int(out.weather) < 0:
		# A blizzard is a treat, not a one-in-four default.
		out.weather = rng.rand_weighted(PackedFloat32Array([3.0, 4.0, 2.0, 1.0]))
	out.pvp = out.mode in PVP
	out.has_lives = out.mode in LIVES
	out.teams = out.mode == Defs.Mode.TEAM_BATTLE or (out.mode == Defs.Mode.KING_OF_THE_HILL and bool(out.teams))
	return out
