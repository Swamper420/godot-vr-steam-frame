extends RefCounted
## Names, looks and numbers of every powerup.
## duration: s the effect lasts. amount: health, balls or lifetime. held: kept until "use powerup".

const P := Defs.Power
const TABLE := {
	P.COCOA: {name = "Hot cocoa", description = "Thaws you out. Restores 60 health.", icon = "cocoa",
		color = Color(1.0, 0.62, 0.36), duration = 0.0, amount = 60.0, held = false, weight = 3.0},
	P.RAPID_PACK: {name = "Snowball press", description = "Every scoop is a perfect snowball for 20 seconds.", icon = "rapid_pack",
		color = Color(0.72, 0.9, 1.0), duration = 20.0, amount = 0.0, held = false, weight = 2.0},
	P.ICE_BALLS: {name = "Iceballs", description = "Eight hard, fast ones. They hurt.", icon = "ice_balls",
		color = Color(0.45, 0.8, 1.0), duration = 0.0, amount = 8.0, held = false, ball = Defs.Ball.ICE, weight = 2.0},
	P.GIANT_BALLS: {name = "Boulders", description = "Three snowballs the size of a head.", icon = "giant_balls",
		color = Color(0.86, 0.92, 1.0), duration = 0.0, amount = 3.0, held = false, ball = Defs.Ball.GIANT, weight = 1.6},
	P.CLUSTER_BALLS: {name = "Cluster balls", description = "Five that break into many on the way.", icon = "cluster_balls",
		color = Color(0.8, 0.86, 1.0), duration = 0.0, amount = 5.0, held = false, ball = Defs.Ball.CLUSTER, weight = 1.8},
	P.SEEKER_BALLS: {name = "Seekers", description = "Five that bend toward whoever you aim at.", icon = "seeker_balls",
		color = Color(1.0, 0.36, 0.3), duration = 0.0, amount = 5.0, held = false, ball = Defs.Ball.HOMING, weight = 1.5},
	P.BLIZZARD_BOMB: {name = "Blizzard bombs", description = "Two bursts that flatten everything within 3 metres.", icon = "blizzard_bomb",
		color = Color(0.5, 0.66, 1.0), duration = 0.0, amount = 2.0, held = false, ball = Defs.Ball.EXPLOSIVE, weight = 1.3},
	P.SLUSH_BALLS: {name = "Slushballs", description = "Six wet ones. They slow and blind.", icon = "slush_balls",
		color = Color(0.2, 0.88, 0.95), duration = 0.0, amount = 6.0, held = false, ball = Defs.Ball.SLUSH, weight = 1.5},
	P.REFLECT_SHIELD: {name = "Mirror shield", description = "Everything you block flies back for 12 seconds.", icon = "reflect_shield",
		color = Color(1.0, 0.86, 0.5), duration = 12.0, amount = 0.0, held = true, weight = 1.5},
	P.SNOW_FORT: {name = "Snow fort", description = "Raises a wall in front of you, with holes to throw through.", icon = "snow_fort",
		color = Color(0.45, 0.66, 1.0), duration = 0.0, amount = 0.0, held = true, weight = 1.6},
	P.SPEED_SKATES: {name = "Speed skates", description = "A third faster for 20 seconds, but slower to stop.", icon = "speed_skates",
		color = Color(1.0, 0.5, 0.45), duration = 20.0, amount = 0.0, held = false, weight = 1.8},
	P.SLOW_TIME: {name = "Stopped watch", description = "Six slow seconds. Online, only your opponents slow down.", icon = "slow_time",
		color = Color(1.0, 0.78, 0.4), duration = 6.0, amount = 0.0, held = true, weight = 1.2},
	P.DOUBLE_POINTS: {name = "Double points", description = "Everything you score counts twice for 25 seconds.", icon = "double_points",
		color = Color(1.0, 0.72, 0.24), duration = 25.0, amount = 0.0, held = false, weight = 1.3},
	P.SNOWMAN_ALLY: {name = "Snowman kit", description = "Builds a snowman that throws for you.", icon = "snowman_ally",
		color = Color(0.62, 1.0, 0.86), duration = 0.0, amount = 50.0, held = true, weight = 1.4},
}

static var _cache := {}


static func of(power: int) -> Dictionary:
	if not TABLE.has(power):
		return {}
	if not _cache.has(power):
		var d: Dictionary = TABLE[power].duplicate()
		d.power = power
		d.icon = load("res://powerups/icons/%s.svg" % TABLE[power].icon)
		_cache[power] = d
	return _cache[power]


static func key(power: int) -> String:
	return TABLE[power].icon
