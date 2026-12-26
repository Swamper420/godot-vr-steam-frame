extends RefCounted
## Every one-shot: which files, how far it carries, how much it matters. Files are sfx/<id>_1.wav .. _n.wav and
## already share a loudness per family (see gen/), so `db` here is purely a mixing decision.

const DIR := "res://audio/sfx/"
const POST := 2048

## Bus indices: W world (reverb, occlusion), B body (the player's own, dry), U interface, A announcer
enum { W, B, U, A }

## id: [bus, dB, size (m at which it is at full level), reach (m), priority 0..5, pitch spread, max at once, caption]
const TABLE := {
	&"snow/scoop": [W, -2.0, 1.6, 25.0, 2, .07, 6, ""],
	&"snow/pack": [W, -3.0, 1.4, 20.0, 2, .06, 6, ""],
	&"snow/pack_done": [W, -2.0, 1.6, 20.0, 2, .05, 4, ""],
	&"snow/drip_ice": [W, -6.0, 3.0, 30.0, 0, .12, 2, ""],
	&"foot/deep": [W, -1.0, 2.0, 32.0, 1, .08, 8, ""],
	&"foot/packed": [W, -2.0, 2.0, 32.0, 1, .08, 8, ""],
	&"foot/cobble": [W, -2.0, 2.2, 36.0, 1, .08, 8, ""],
	&"foot/land": [W, -4.0, 2.5, 36.0, 1, .06, 3, ""],
	&"throw/whoosh": [W, -1.0, 2.2, 30.0, 2, .08, 6, ""],
	&"throw/heavy": [W, 0.0, 2.8, 40.0, 2, .06, 4, ""],
	&"throw/near_miss": [B, 0.0, 2.0, 12.0, 4, .06, 3, "Snowball whizzes past"],
	&"throw/near_miss_big": [B, 0.0, 2.5, 16.0, 4, .05, 2, "Something big flies past"],
	&"impact/snow": [W, 0.0, 3.0, 55.0, 2, .08, 10, ""],
	&"impact/brick": [W, 0.0, 3.4, 65.0, 2, .08, 10, ""],
	&"impact/metal": [W, 0.0, 4.2, 80.0, 2, .10, 6, ""],
	&"impact/glass": [W, 0.0, 3.6, 65.0, 2, .08, 6, ""],
	&"impact/wood": [W, 0.0, 3.8, 70.0, 2, .10, 6, ""],
	&"impact/ice": [W, 0.0, 3.6, 65.0, 2, .08, 8, ""],
	&"impact/ice_shatter": [W, 0.0, 5.0, 80.0, 3, .06, 4, "Ice shatters"],
	&"impact/body": [W, 1.0, 3.2, 55.0, 4, .07, 6, ""],
	&"impact/head": [B, -1.0, 2.0, 12.0, 5, .05, 2, "Snowball hits you in the face"],
	&"impact/snowman": [W, 1.0, 4.0, 70.0, 3, .08, 8, ""],
	&"impact/snowman_head": [W, 1.0, 4.4, 75.0, 3, .06, 5, ""],
	&"impact/explosion": [W, 2.0, 11.0, 160.0, 5, .06, 4, "Explosion"],
	&"shield/clang": [W, 0.0, 4.0, 75.0, 4, .05, 5, "Shield clangs"],
	&"shield/ring": [W, 1.0, 5.0, 90.0, 5, .04, 4, "Shield rings, snowball sent back"],
	&"shield/wood": [W, 0.0, 3.8, 65.0, 4, .06, 5, "Shield thuds"],
	&"shield/ice": [W, 0.0, 3.8, 65.0, 4, .06, 5, "Ice shield knocks"],
	&"shield/crack": [W, 0.0, 4.0, 50.0, 4, .06, 2, "Shield cracks"],
	&"snowman/creak": [W, -1.0, 2.8, 30.0, 1, .10, 4, "Snow creaks"],
	&"snowman/growl": [W, -1.0, 3.2, 40.0, 2, .09, 3, "Snowman growls"],
	&"snowman/taunt": [W, 0.0, 4.0, 60.0, 3, .10, 3, "Snowman chuckles"],
	&"snowman/windup": [W, 0.0, 4.2, 55.0, 4, .08, 5, "Snowman winds up"],
	&"snowman/hurt": [W, -1.0, 3.6, 50.0, 3, .10, 4, ""],
	&"snowman/spawn": [W, 0.0, 4.0, 60.0, 3, .07, 4, "Snowman rises from the snow"],
	&"snowman/death": [W, 1.0, 5.0, 85.0, 4, .07, 5, "Snowman collapses"],
	&"king/roar": [W, 1.0, 16.0, 260.0, 5, .03, 2, "The Snow King roars"],
	&"king/slam": [W, 1.0, 13.0, 200.0, 5, .04, 2, "The ground shakes"],
	&"king/death": [W, 1.0, 16.0, 260.0, 5, .0, 1, "The Snow King falls apart"],
	&"player/breath": [B, -3.0, 1.0, 8.0, 0, .05, 1, ""],
	&"player/pant": [B, -3.0, 1.0, 8.0, 1, .05, 1, ""],
	&"player/hurt": [W, -1.0, 2.8, 45.0, 4, .04, 4, ""],
	&"player/ko": [W, 0.0, 4.0, 65.0, 5, .04, 3, "Player knocked out"],
	&"player/freeze": [B, -2.0, 1.5, 12.0, 4, .04, 1, "Freezing"],
	&"player/respawn": [W, -1.0, 3.2, 40.0, 3, .03, 3, ""],
	&"power/spawn": [W, 0.0, 4.5, 60.0, 3, .0, 3, "Powerup appears"],
	&"power/use": [W, 0.0, 3.0, 40.0, 4, .03, 3, ""],
	&"fort/build": [W, 0.0, 5.0, 70.0, 4, .05, 2, "Snow fort rises"],
	&"city/bell": [W, 0.0, 60.0, 900.0, 3, .0, 4, "Church bell in the distance"],
	&"city/snow_slide": [W, 0.0, 7.0, 90.0, 1, .08, 1, "Snow slides off a roof"],
	&"match/tick": [A, 0.0, 0.0, 0.0, 5, .0, 2, ""],
	&"match/go": [A, 0.0, 0.0, 0.0, 5, .0, 1, "Horn: go!"],
	&"match/wave_horn": [A, 0.0, 0.0, 0.0, 5, .0, 1, "Horn: a wave is coming"],
	&"match/boss_horn": [A, 0.0, 0.0, 0.0, 5, .0, 1, "Deep horn: something huge is coming"],
	&"match/hill": [A, -1.0, 0.0, 0.0, 4, .0, 1, ""],
	&"match/score": [A, -2.0, 0.0, 0.0, 2, .0, 2, ""],
	&"match/hit_tick": [B, -2.0, 0.0, 0.0, 4, .02, 3, ""],
	&"match/low_health": [B, 1.0, 0.0, 0.0, 4, .0, 1, ""],
	&"ui/hover": [U, 0.0, 0.0, 0.0, 2, .03, 1, ""],
	&"ui/click": [U, 0.0, 0.0, 0.0, 3, .02, 2, ""],
	&"ui/back": [U, 0.0, 0.0, 0.0, 3, .02, 1, ""],
	&"ui/slider": [U, 0.0, 0.0, 0.0, 2, .02, 1, ""],
	&"ui/toggle": [U, 0.0, 0.0, 0.0, 3, .02, 1, ""],
	&"ui/error": [U, 0.0, 0.0, 0.0, 3, .0, 1, ""],
	&"ui/open": [U, 0.0, 0.0, 0.0, 3, .0, 1, ""],
	&"ui/close": [U, 0.0, 0.0, 0.0, 3, .0, 1, ""],
	&"ui/toast": [U, 0.0, 0.0, 0.0, 3, .0, 1, ""],
}

## Powerup families: Defs.Power -> file stem (power/<family>_pickup, _expire)
const FAMILY := {
	Defs.Power.COCOA: &"warm", Defs.Power.RAPID_PACK: &"ammo", Defs.Power.ICE_BALLS: &"ice", Defs.Power.GIANT_BALLS: &"ammo",
	Defs.Power.CLUSTER_BALLS: &"ammo", Defs.Power.SEEKER_BALLS: &"ammo", Defs.Power.BLIZZARD_BOMB: &"blast", Defs.Power.SLUSH_BALLS: &"ice",
	Defs.Power.REFLECT_SHIELD: &"shield", Defs.Power.SNOW_FORT: &"shield", Defs.Power.SPEED_SKATES: &"speed", Defs.Power.SLOW_TIME: &"time",
	Defs.Power.DOUBLE_POINTS: &"score", Defs.Power.SNOWMAN_ALLY: &"ally",
}
const PICKUP := [W, 0.0, 3.0, 45.0, 4, .0, 3, ""]
const EXPIRE := [W, 0.0, 2.5, 25.0, 3, .0, 3, ""]

const SURFACE := {
	"snow": &"impact/snow", "brick": &"impact/brick", "metal": &"impact/metal", "glass": &"impact/glass", "wood": &"impact/wood",
	"ice": &"impact/ice", "shield": &"shield/clang", "player": &"impact/body", "snowman": &"impact/snowman",
}
const SHIELD := [&"shield/clang", &"shield/wood", &"shield/wood", &"shield/ice"]   # by shield/style

const UI := {"hover": &"ui/hover", "click": &"ui/click", "back": &"ui/back", "slider": &"ui/slider", "toggle": &"ui/toggle",
	"error": &"ui/error", "open": &"ui/open", "close": &"ui/close", "toast": &"ui/toast"}

## Friendly names other modules may use with Game.audio.play().
const ALIAS := {
	&"scoop": &"snow/scoop", &"pack": &"snow/pack", &"throw": &"throw/whoosh", &"explosion": &"impact/explosion", &"shatter": &"impact/ice_shatter",
	&"clang": &"shield/clang", &"deflect": &"shield/ring", &"shield_crack": &"shield/crack", &"shield_break": &"impact/ice_shatter", &"fort": &"fort/build",
	&"roar": &"king/roar", &"slam": &"king/slam", &"growl": &"snowman/growl", &"land": &"foot/land", &"bell": &"city/bell", &"freeze": &"player/freeze",
	&"powerup_use": &"power/use", &"horn": &"match/wave_horn", &"hill": &"match/hill",
}

const LOOPS := {
	"wind_calm": "res://audio/loops/wind_calm.ogg", "wind_gusty": "res://audio/loops/wind_gusty.ogg", "wind_blizzard": "res://audio/loops/wind_blizzard.ogg",
	"city": "res://audio/loops/city.ogg", "lamp": "res://audio/loops/lamp.ogg", "glide": "res://audio/loops/glide.ogg", "shimmer": "res://audio/loops/shimmer.ogg",
	"slow_time": "res://audio/loops/slow_time.ogg", "flight": "res://audio/loops/flight.ogg",
}
const MUSIC := {
	"menu": "res://audio/music/menu.ogg", "calm": "res://audio/music/calm.ogg", "tension": "res://audio/music/tension.ogg", "combat": "res://audio/music/combat.ogg",
	"boss": "res://audio/music/boss.ogg", "win": "res://audio/music/sting_win.ogg", "lose": "res://audio/music/sting_lose.ogg", "clear": "res://audio/music/sting_clear.ogg",
}


static func table() -> Dictionary:
	var t := TABLE.duplicate()
	for f: StringName in [&"warm", &"ammo", &"ice", &"blast", &"shield", &"speed", &"time", &"score", &"ally"]:
		t[StringName("power/%s_pickup" % f)] = PICKUP
		t[StringName("power/%s_expire" % f)] = EXPIRE
	return t


static func loop(name: String) -> AudioStream:
	var s: AudioStreamOggVorbis = load(LOOPS[name] if LOOPS.has(name) else MUSIC[name])
	s.loop = not name in ["win", "lose", "clear"]
	if s.loop:
		# Files carry POST extra samples that repeat the start. Looping by beat count makes the engine crossfade
		# 256 samples into them, so not even the codec's block edges can click.
		var secs := s.get_length() - POST / 44100.0
		s.beat_count = 96 if MUSIC.has(name) else 16
		s.bpm = s.beat_count * 60.0 / secs
	return s
