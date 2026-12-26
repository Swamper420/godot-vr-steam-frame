class_name SnowmenKinds
extends RefCounted
## Tuning tables: per kind and per difficulty (0 Snow angel .. 4 Absolute zero).

const B := Defs.Ball
## speed m/s, throw = ball speed m/s, windup/cool s, rmin/rmax preferred distance, sight m, err = extra aim error (deg),
## arm/head = share of max health that knocks the part off, turn rad/s, lurch = how jerky it moves (0..1)
const TABLE := [
	{name = "grunt", hp = 60.0, speed = 1.7, throw = 15.0, ball = B.NORMAL, windup = 0.75, cool = 2.6, rmin = 6.0, rmax = 13.0, sight = 32.0, err = 0.0, arm = 0.35, head = 0.55, turn = 2.6, lurch = 0.7, dodge = 0.7, burst = 1},
	{name = "pitcher", hp = 48.0, speed = 2.3, throw = 19.0, ball = B.NORMAL, windup = 0.46, cool = 1.5, rmin = 8.0, rmax = 17.0, sight = 36.0, err = -0.3, arm = 0.35, head = 0.55, turn = 3.4, lurch = 0.6, dodge = 1.0, burst = 1},
	{name = "brute", hp = 230.0, speed = 1.15, throw = 13.5, ball = B.GIANT, windup = 1.25, cool = 4.2, rmin = 4.0, rmax = 13.0, sight = 32.0, err = 0.4, arm = 0.30, head = 0.45, turn = 1.4, lurch = 1.0, dodge = 0.0, burst = 1},
	{name = "sniper", hp = 42.0, speed = 1.5, throw = 34.0, ball = B.ICE, windup = 1.7, cool = 4.6, rmin = 20.0, rmax = 42.0, sight = 60.0, err = -0.9, arm = 0.40, head = 0.50, turn = 2.4, lurch = 0.4, dodge = 0.5, burst = 1},
	{name = "bomber", hp = 100.0, speed = 1.3, throw = 14.5, ball = B.EXPLOSIVE, windup = 1.05, cool = 4.8, rmin = 9.0, rmax = 19.0, sight = 34.0, err = 0.6, arm = 0.35, head = 0.50, turn = 1.9, lurch = 0.8, dodge = 0.2, burst = 1},
	{name = "shieldbearer", hp = 95.0, speed = 1.5, throw = 14.0, ball = B.NORMAL, windup = 0.85, cool = 3.2, rmin = 4.5, rmax = 9.0, sight = 32.0, err = 0.2, arm = 0.45, head = 0.55, turn = 2.0, lurch = 0.6, dodge = 0.0, burst = 1},
	{name = "king", hp = 1100.0, speed = 1.05, throw = 17.0, ball = B.NORMAL, windup = 1.0, cool = 3.4, rmin = 7.0, rmax = 20.0, sight = 70.0, err = 0.0, arm = 9.0, head = 9.0, turn = 1.1, lurch = 1.0, dodge = 0.0, burst = 4},
]

const HP := [0.7, 1.0, 1.25, 1.55, 1.9]
const SPEED := [0.8, 1.0, 1.12, 1.25, 1.4]
const ERR := [6.5, 4.0, 2.6, 1.6, 0.9]            # degrees, one sigma
const REACT := [1.4, 0.9, 0.65, 0.45, 0.3]
const TOKENS := [1, 2, 3, 4, 6]                   # simultaneous attackers per player
const GAP := [2.2, 1.2, 0.75, 0.45, 0.25]         # shortest pause between throws at one player
const COOL := [1.6, 1.0, 0.82, 0.68, 0.55]
const WINDUP := [1.35, 1.1, 1.0, 0.92, 0.85]
const DODGE := [0.0, 0.18, 0.38, 0.58, 0.8]
const LEAD := [0.15, 0.6, 0.85, 0.97, 1.0]

const MIN_WINDUP := 0.45
const ZONE_MULT := {head = 1.75, torso = 1.0, base = 0.7, arm = 0.5}
const SHIELD_HP := 160.0
const PLATE_HP := 60.0
## Ice plates on the King: rest-pose azimuth (rad, 0 = front, + = his left... x = sin a * r, z = -cos a * r), height
const PLATES := [[0.0, 2.04], [-1.32, 2.12], [1.32, 2.12], [-0.44, 0.96], [0.63, 0.94], [PI, 2.02]]
