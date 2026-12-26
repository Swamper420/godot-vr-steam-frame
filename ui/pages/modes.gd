class_name UiModes
extends RefCounted
## Words and icons for the game modes, shared by the pages.

const ICONS := ["mode_survival", "mode_ffa", "mode_team", "mode_hill", "mode_boss", "mode_sandbox"]
const SHORT := ["Snowmen come up the street in waves.", "Everyone against everyone.", "Two teams, one street.",
	"Hold the lantern ring.", "Five rounds with the Snow King.", "Practise. Nothing can hurt you."]
const LONG := [
	"Snowmen come up the street in waves, each one bigger than the last. Hold out together for as long as you can.",
	"Everyone against everyone. Each knock-out scores, and the first to reach the limit takes the street.",
	"Two teams share one street. Cover each other, and the first team to the limit wins.",
	"Stand inside the lantern ring to score, and keep everyone else out. The ring moves every minute.",
	"The Snow King gets up again five times, and he is taller every time.",
	"The city is yours. Practise throws on the targets, try every powerup and take in the view."]
const PVP := [1, 2, 3]
const TIPS := [
	"Squeeze snow for a moment longer. A tight ball flies faster and hits harder.",
	"Swing your shield into a snowball to send it back.",
	"Snowmen lean back before they throw. That is your cue to move.",
	"Hits to the head hurt more, for snowmen and for you.",
	"Cocoa heals. The mug steams, so look for it down the alleys.",
	"You can grab snow from ledges and car roofs, not only from the ground.",
	"Watch the breath in the cold air. It gives away anyone behind a corner.",
	"A shield recovers when you give it a moment out of the fight.",
	"In a blizzard the wind bends every throw. Aim upwind.",
	"Your watch shows health, snowballs and the wave. Just turn your wrist.",
]


static func difficulty_name(i: int) -> String:
	return Settings.by_key["match/difficulty"].options[i]


## Does this match rule do anything in this mode?
static func applies(key: String, mode: int) -> bool:
	match key:
		"match/time_limit", "match/score_limit", "match/snowmen", "match/friendly_fire": return mode in PVP
		"match/respawn": return mode in PVP or mode == 5
		"match/lives": return mode in [0, 4]
		"match/bosses": return mode == 0
		"match/snowman_density": return mode != 4
		"match/difficulty", "match/player_damage": return mode != 5
	return true
