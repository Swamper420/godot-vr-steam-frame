class_name Defs
extends RefCounted
## Shared constants. Owned by core: other modules read, never edit.

# --- Physics layers (bit VALUES, usable directly in masks) ---
const L_WORLD := 1 << 0      # static city: ground, buildings, props
const L_DYNAMIC := 1 << 1    # knock-about props
const L_PLAYER := 1 << 2     # player body / head hitboxes
const L_SHIELD := 1 << 3     # shields
const L_SNOWMAN := 1 << 4    # snowman hit zones
const L_POWERUP := 1 << 5    # powerup pickups (Area3D)
const L_BALL := 1 << 6       # (only things that must query balls)
const L_UI := 1 << 7         # VR-pointer UI panels
const MASK_BALL := L_WORLD | L_DYNAMIC | L_PLAYER | L_SHIELD | L_SNOWMAN

# --- Teams ---
enum Team { NONE, RED, BLUE, SNOWMEN }
const TEAM_COLORS := [Color(0.95, 0.95, 1.0), Color(0.95, 0.22, 0.18), Color(0.2, 0.5, 1.0), Color(0.6, 0.95, 1.0)]

# --- Entity ids: players are 1..999, snowmen are >= 1000, 0 = nobody ---
const SNOWMAN_ID_BASE := 1000

# --- Snowball types ---
enum Ball { NORMAL, ICE, GIANT, CLUSTER, HOMING, EXPLOSIVE, SLUSH }
const BALL_DEFS := {
	Ball.NORMAL: {name = "Snowball", radius = 0.05, damage = 12.0, drag = 1.0},
	Ball.ICE: {name = "Iceball", radius = 0.045, damage = 24.0, drag = 0.6},
	Ball.GIANT: {name = "Boulder", radius = 0.17, damage = 45.0, drag = 0.8},
	Ball.CLUSTER: {name = "Cluster", radius = 0.06, damage = 8.0, drag = 1.0},
	Ball.HOMING: {name = "Seeker", radius = 0.055, damage = 16.0, drag = 0.7},
	Ball.EXPLOSIVE: {name = "Blizzard Bomb", radius = 0.075, damage = 40.0, drag = 0.9},
	Ball.SLUSH: {name = "Slushball", radius = 0.055, damage = 8.0, drag = 1.0}, # slows + smears visor
}

# --- Powerups ---
enum Power { COCOA, RAPID_PACK, ICE_BALLS, GIANT_BALLS, CLUSTER_BALLS, SEEKER_BALLS, BLIZZARD_BOMB,
	SLUSH_BALLS, REFLECT_SHIELD, SNOW_FORT, SPEED_SKATES, SLOW_TIME, DOUBLE_POINTS, SNOWMAN_ALLY }

# --- Game modes ---
enum Mode { SURVIVAL, FREE_FOR_ALL, TEAM_BATTLE, KING_OF_THE_HILL, BOSS_RUSH, SANDBOX }
const MODE_NAMES := ["Survival", "Free-for-All", "Team Battle", "King of the Hill", "Boss Rush", "Sandbox"]

# --- Snowman kinds ---
enum Snowman { GRUNT, PITCHER, BRUTE, SNIPER, BOMBER, SHIELDBEARER, KING }

# --- Local player input kinds ---
enum Kind { VR, KEYBOARD, GAMEPAD, BOT }

# --- Environment presets ---
enum TimeOfDay { DAY, GOLDEN_HOUR, BLUE_HOUR, NIGHT }
enum Weather { CLEAR, LIGHT_SNOW, HEAVY_SNOW, BLIZZARD }

const GRAVITY := 9.81
const AIR_DRAG := 0.018 # baseline k in a = -k*drag*|v|*v
const MAX_HEALTH := 100.0
