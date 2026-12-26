extends RefCounted
## Every user-facing option. Owned by core. The settings page is generated from this table and
## tests/ check that every key is consumed somewhere, so no option may be a dud.
## entry: {key, section, group, label, type, default, tip, [min,max,step,unit,pct], [options], [needs, restart]}

const CUSTOM_PRESET := 5
const PRESET_NAMES := ["Potato", "Low", "Medium", "High", "Insane", "Custom"]

## key -> value for [Potato, Low, Medium, High, Insane]
const PRESET_KEYS := {
	"gfx/render_scale": [0.7, 0.85, 1.0, 1.0, 1.25],
	"gfx/msaa": [0, 1, 1, 2, 2],
	"gfx/shadows": [0, 1, 2, 3, 4],
	"gfx/shadow_distance": [15.0, 25.0, 35.0, 50.0, 80.0],
	"gfx/textures": [0, 1, 2, 2, 2],
	"gfx/anisotropy": [0, 1, 2, 3, 4],
	"gfx/view_distance": [70.0, 110.0, 160.0, 220.0, 350.0],
	"gfx/lod_bias": [0.5, 0.75, 1.0, 1.3, 2.0],
	"gfx/snow_deform": [0, 1, 2, 3, 3],
	"gfx/snow_sparkle": [false, true, true, true, true],
	"gfx/snowfall_density": [0.3, 0.5, 0.8, 1.0, 1.6],
	"gfx/particles": [0.3, 0.5, 0.8, 1.0, 1.5],
	"gfx/splats": [32, 64, 128, 256, 512],
	"gfx/interiors": [false, true, true, true, true],
	"gfx/light_cones": [false, true, true, true, true],
	"gfx/dynamic_lights": [0, 2, 4, 8, 12],
	"gfx/reflections": [0, 0, 1, 1, 2],
	"gfx/glow": [false, false, true, true, true],
	"gfx/fog_quality": [0, 1, 1, 2, 2],
	"gfx/debris": [8, 24, 48, 96, 192],
}

static var _out: Array
static var _sec: String
static var _grp: String


static func _e(key: String, label: String, type: String, def: Variant, tip: String, extra := {}) -> void:
	var d := {key = key, section = _sec, group = _grp, label = label, type = type, default = def, tip = tip}
	d.merge(extra)
	_out.append(d)


static func _b(key: String, label: String, def: bool, tip: String, extra := {}) -> void:
	_e(key, label, "bool", def, tip, extra)


static func _o(key: String, label: String, def: int, options: Array, tip: String, extra := {}) -> void:
	extra = extra.duplicate(); extra.options = options
	_e(key, label, "enum", def, tip, extra)


## r = [min, max, step]
static func _r(key: String, label: String, def: float, r: Array, unit: String, tip: String, extra := {}) -> void:
	extra = extra.duplicate(); extra.merge({min = r[0], max = r[1], step = r[2], unit = unit})
	_e(key, label, "range", def, tip, extra)


static func _i(key: String, label: String, def: int, r: Array, unit: String, tip: String, extra := {}) -> void:
	extra = extra.duplicate(); extra.merge({min = r[0], max = r[1], step = r[2], unit = unit})
	_e(key, label, "int", def, tip, extra)


static func _bind(key: String, label: String, def: String, tip := "") -> void:
	_e(key, label, "binding", def, tip)


static func build() -> Array:
	_out = []
	# ---------------------------------------------------------------- GRAPHICS
	_sec = "Graphics"
	_grp = "Quality"
	_o("gfx/preset", "Quality preset", 2, PRESET_NAMES, "Sets every option below at once. Changing one afterwards switches to Custom.")
	_r("gfx/render_scale", "Render scale", 1.0, [0.5, 2.0, 0.05], "x", "Resolution of the 3D image relative to the headset or window. The biggest performance lever.")
	_o("gfx/msaa", "Anti-aliasing", 1, ["Off", "MSAA 2x", "MSAA 4x", "MSAA 8x"], "Smooths geometry edges. 4x looks best in a headset.")
	_o("gfx/upscaler", "Upscaling filter", 1, ["Bilinear", "FSR 1.0"], "Used when render scale is below 1 on the desktop view.")
	_r("gfx/fsr_sharpness", "Upscaling sharpness", 0.8, [0.0, 1.0, 0.05], "", "How strongly FSR sharpens.", {needs = "gfx/upscaler"})
	_o("gfx/textures", "Texture detail", 2, ["Half", "Balanced", "Full"], "Sharpness of surfaces, by mip bias.")
	_o("gfx/anisotropy", "Anisotropic filtering", 2, ["Off", "2x", "4x", "8x", "16x"], "Keeps streets sharp at grazing angles.")
	_grp = "World"
	_r("gfx/view_distance", "View distance", 160.0, [40.0, 400.0, 10.0], "m", "How far detailed city geometry is drawn.")
	_r("gfx/lod_bias", "Detail distance", 1.0, [0.25, 3.0, 0.05], "x", "Higher keeps full-detail models further away.")
	_b("gfx/occlusion", "Occlusion culling", true, "Skips drawing what buildings hide. Leave on unless troubleshooting.")
	_b("gfx/interiors", "Room interiors", true, "Shows parallax rooms behind lit windows.")
	_o("gfx/reflections", "Reflections", 1, ["Sky only", "Static probes", "High-res probes"], "Reflections on ice, glass and cars.")
	_grp = "Lighting"
	_o("gfx/shadows", "Shadow quality", 2, ["Off", "Low", "Medium", "High", "Ultra"], "Resolution and softness of sun and moon shadows.")
	_r("gfx/shadow_distance", "Shadow distance", 35.0, [10.0, 100.0, 5.0], "m", "How far away shadows are drawn.", {needs = "gfx/shadows"})
	_i("gfx/dynamic_lights", "Dynamic lights", 4, [0, 16, 1], "", "Nearby street lamps and effects that cast real light.")
	_b("gfx/light_cones", "Light shafts", true, "Glowing cones of lit snow under street lamps.")
	_b("gfx/glow", "Glow", true, "Bloom around bright lights.")
	_r("gfx/glow_strength", "Glow strength", 0.6, [0.0, 1.5, 0.05], "", "Intensity of the bloom.", {needs = "gfx/glow"})
	_o("gfx/fog_quality", "Fog", 1, ["Off", "Distance", "Distance + height"], "Atmospheric haze.")
	_grp = "Snow"
	_o("gfx/snow_deform", "Snow deformation", 2, ["Off", "Low", "Medium", "High"], "Footprints, trails and impact craters that stay in the snow.")
	_b("gfx/snow_sparkle", "Snow sparkle", true, "Tiny glints from individual ice crystals.")
	_r("gfx/snowfall_density", "Snowfall density", 0.8, [0.0, 2.0, 0.1], "x", "Number of falling flakes.")
	_r("gfx/particles", "Particle amount", 0.8, [0.1, 2.0, 0.1], "x", "Snow bursts, breath and drifting powder.")
	_i("gfx/splats", "Snow splats", 128, [0, 512, 16], "", "How many snowball marks stay on walls.")
	_i("gfx/debris", "Snowman debris", 48, [0, 256, 8], "", "Maximum loose chunks from smashed snowmen.")
	_grp = "Image"
	_r("gfx/brightness", "Brightness", 1.0, [0.5, 1.5, 0.05], "x", "Overall exposure.")
	_r("gfx/contrast", "Contrast", 1.0, [0.8, 1.3, 0.02], "x", "Difference between dark and bright.")
	_r("gfx/saturation", "Saturation", 1.0, [0.0, 1.5, 0.05], "x", "Colour strength.")
	_o("gfx/tonemap", "Tone mapping", 2, ["Neutral", "Filmic", "AgX", "ACES"], "How bright light is compressed for the display.")
	# ---------------------------------------------------------------- PERFORMANCE
	_sec = "Performance"
	_grp = "Frame rate"
	_o("perf/refresh_rate", "Headset refresh rate", 0, ["Headset default", "72 Hz", "80 Hz", "90 Hz", "120 Hz", "144 Hz"], "Used if your headset supports it.")
	_b("perf/dynamic_res", "Dynamic resolution", true, "Lowers resolution for a moment instead of dropping frames.")
	_r("perf/dynamic_min", "Lowest dynamic scale", 0.7, [0.5, 1.0, 0.05], "x", "Dynamic resolution never goes below this.", {needs = "perf/dynamic_res"})
	_r("perf/gpu_target", "GPU headroom target", 0.85, [0.6, 0.95, 0.05], "", "Share of each frame the GPU may use before resolution drops.", {pct = true, needs = "perf/dynamic_res"})
	_o("perf/foveation", "Foveated rendering", 0, ["Off", "Low", "Medium", "High"], "Renders the edges of your view at lower detail. Leave Off if your headset flickers.")
	_b("perf/foveation_dynamic", "Dynamic foveation", false, "Foveation only rises when the GPU is busy.", {needs = "perf/foveation"})
	_grp = "Desktop window"
	_i("perf/desktop_fps", "Desktop frame cap", 0, [0, 240, 10], "fps", "0 means no cap.")
	_b("perf/vsync", "Vertical sync", true, "Desktop play only. The headset has its own timing.")
	_o("perf/window_mode", "Window mode", 0, ["Windowed", "Borderless full screen", "Exclusive full screen"], "How the desktop window is shown.")
	_o("perf/mirror", "Headset mirror", 1, ["Off", "Headset view", "Couch players"], "What the monitor shows while someone plays in VR.")
	_grp = "Overlay"
	_o("perf/overlay", "Performance overlay", 0, ["Off", "FPS", "Detailed"], "Frame rate, frame times and draw calls.")
	# ---------------------------------------------------------------- VR COMFORT
	_sec = "VR Comfort"
	_grp = "Movement"
	_o("vr/locomotion", "Movement type", 0, ["Smooth", "Teleport", "Arm swing", "Room-scale only"], "How you move around the city.")
	_o("vr/move_direction", "Move relative to", 0, ["Head", "Movement hand"], "Which way is forward on the stick.")
	_o("vr/turn_mode", "Turning", 0, ["Snap", "Smooth", "Off"], "Snap turning is gentler on most stomachs.")
	_o("vr/snap_angle", "Snap angle", 1, ["22.5°", "30°", "45°", "60°", "90°"], "How far each snap turns you.")
	_r("vr/smooth_turn_speed", "Smooth turn speed", 120.0, [30.0, 360.0, 10.0], "°/s", "Speed when Turning is set to Smooth.")
	_r("vr/move_speed", "Walk speed", 3.0, [1.0, 5.0, 0.1], "m/s", "Base speed. In matches the host's rules set the maximum.")
	_b("vr/sprint", "Allow sprint", true, "Click the movement stick to run.")
	_b("vr/jump", "Allow jump", true, "Turn off if jumping makes you queasy.")
	_grp = "Comfort"
	_o("vr/vignette", "Movement vignette", 1, ["Off", "Light", "Medium", "Strong"], "Darkens the edge of your view while you move.")
	_b("vr/vignette_turn", "Vignette while turning", true, "Also apply it to turning.", {needs = "vr/vignette"})
	_b("vr/fade_on_teleport", "Fade on teleport and snap", false, "Short blink instead of an instant cut.")
	_b("vr/horizon_lock", "Steady view on knockback", true, "Hits never push or shake your view.")
	_grp = "Body"
	_o("vr/posture", "Play posture", 0, ["Standing", "Seated"], "Seated raises you to standing height.")
	_r("vr/height_offset", "Height adjustment", 0.0, [-0.5, 0.8, 0.01], "m", "Raises or lowers your view.")
	_r("vr/world_scale", "World scale", 1.0, [0.8, 1.25, 0.01], "x", "Changes how big the city feels.")
	_o("vr/dominant_hand", "Throwing hand", 1, ["Left", "Right"], "Your shield goes on the other arm.")
	_b("vr/crouch_button", "Crouch button", true, "Duck without bending your knees.")
	_b("vr/boundary_fade", "Fade in walls", true, "Darkens the view if your head goes inside something solid.")
	# ---------------------------------------------------------------- THROWING & SHIELD
	_sec = "Throwing & Shield"
	_grp = "Throwing"
	_r("throw/power", "Throw strength", 1.75, [0.8, 3.0, 0.05], "x", "Multiplies your real arm speed.")
	_o("throw/assist", "Aim assist", 1, ["Off", "Light", "Medium", "Strong"], "Gently bends throws toward what you were aiming for.")
	_i("throw/smoothing", "Release smoothing", 5, [2, 12, 1], "frames", "Controller frames used to measure a throw.")
	_r("throw/release_threshold", "Release sensitivity", 0.30, [0.1, 0.9, 0.05], "", "How far the grip must open to let go.", {pct = true})
	_o("throw/grab_mode", "Holding snowballs", 0, ["Hold grip", "Toggle grip"], "Toggle is easier on tired hands.")
	_o("throw/grab_button", "Grab with", 2, ["Grip", "Trigger", "Either"], "Which control picks up snow.")
	_r("throw/angle_offset", "Throw angle trim", 0.0, [-20.0, 20.0, 1.0], "°", "Corrects throws that always land high or low.")
	_b("throw/trajectory", "Show aim arc", false, "Draws the predicted path of a snowball in your hand.")
	_grp = "Snowballs"
	_o("throw/packing", "Snow packing", 1, ["Instant", "Squeeze to pack", "Two-handed"], "How a scoop of snow turns into a proper ball. Tighter balls fly faster and hit harder.")
	_b("throw/ground_scoop", "Scoop from the ground", true, "Grab any snow you can reach, not only the drifts.")
	_r("throw/reach_assist", "Reach assist", 0.55, [0.0, 1.2, 0.05], "m", "Extra reach for scooping, so you bend less.")
	_i("throw/pouch_size", "Pouch size", 6, [0, 12, 1], "balls", "Snowballs you can carry on your hip.")
	_o("throw/pouch_side", "Pouch side", 0, ["Throwing hand", "Shield hand", "Chest"], "Where the snowball pouch hangs.")
	_grp = "Shield"
	_o("shield/style", "Shield", 0, ["Trash-can lid", "Wooden round shield", "Sled", "Ice shield"], "Looks and size. All block the same way.")
	_o("shield/mount", "Shield grip", 0, ["Strapped to forearm", "Held in hand", "Grab from back"], "Strapped keeps your hand free for snowballs.")
	_r("shield/angle", "Shield tilt", 0.0, [-60.0, 60.0, 5.0], "°", "Rotates the shield on your arm.")
	_r("shield/offset", "Shield distance", 0.06, [0.0, 0.25, 0.01], "m", "Gap between your arm and the shield.")
	_b("shield/see_through", "See-through when close", true, "Fades the shield when it covers your eyes.")
	# ---------------------------------------------------------------- CONTROLS
	_sec = "Controls"
	_grp = "VR controllers"
	_o("ctl/move_hand", "Movement stick", 0, ["Left", "Right"], "The other stick turns.")
	_r("ctl/deadzone", "Stick dead zone", 0.18, [0.05, 0.5, 0.01], "", "Ignores small stick drift.", {pct = true})
	_bind("ctl/vr_jump", "Jump", "ax_button:turn")
	_bind("ctl/vr_crouch", "Crouch", "by_button:turn")
	_bind("ctl/vr_power", "Use powerup", "ax_button:move")
	_bind("ctl/vr_menu", "Menu", "menu_button:any")
	_grp = "Haptics"
	_b("ctl/haptics", "Vibration", true, "Feel snow crunch, throws, blocks and hits.")
	_r("ctl/haptics_strength", "Vibration strength", 0.8, [0.0, 1.0, 0.05], "", "Overall intensity.", {pct = true, needs = "ctl/haptics"})
	_grp = "Mouse and keyboard"
	_r("ctl/mouse_sens", "Mouse sensitivity", 1.0, [0.1, 4.0, 0.05], "x", "Look speed.")
	_b("ctl/mouse_invert", "Invert mouse Y", false, "Moving the mouse up looks down.")
	_r("ctl/fov", "Field of view", 80.0, [60.0, 110.0, 1.0], "°", "Desktop and couch players only.")
	_bind("ctl/key_forward", "Move forward", "key:W")
	_bind("ctl/key_back", "Move back", "key:S")
	_bind("ctl/key_left", "Move left", "key:A")
	_bind("ctl/key_right", "Move right", "key:D")
	_bind("ctl/key_jump", "Jump", "key:Space")
	_bind("ctl/key_crouch", "Crouch", "key:Ctrl")
	_bind("ctl/key_sprint", "Sprint", "key:Shift")
	_bind("ctl/key_throw", "Throw (hold to charge)", "mouse:1")
	_bind("ctl/key_shield", "Raise shield", "mouse:2")
	_bind("ctl/key_scoop", "Scoop snow", "key:E")
	_bind("ctl/key_power", "Use powerup", "key:Q")
	_bind("ctl/key_scores", "Scoreboard", "key:Tab")
	_grp = "Gamepad"
	_r("ctl/pad_sens", "Look sensitivity", 1.0, [0.2, 3.0, 0.05], "x", "Right-stick look speed.")
	_b("ctl/pad_invert", "Invert look Y", false, "Pushing the stick up looks down.")
	_r("ctl/pad_aim_assist", "Gamepad aim assist", 0.5, [0.0, 1.0, 0.05], "", "Slows the view as you pass a target.", {pct = true})
	# ---------------------------------------------------------------- AUDIO
	_sec = "Audio"
	_grp = "Volume"
	_r("audio/master", "Master", 0.9, [0.0, 1.0, 0.05], "", "Everything.", {pct = true})
	_r("audio/sfx", "Effects", 1.0, [0.0, 1.0, 0.05], "", "Throws, impacts and snowmen.", {pct = true})
	_r("audio/ambience", "City and wind", 0.8, [0.0, 1.0, 0.05], "", "Wind, distant traffic and bells.", {pct = true})
	_r("audio/music", "Music", 0.55, [0.0, 1.0, 0.05], "", "Adapts to how fierce the fight is.", {pct = true})
	_r("audio/ui", "Menus", 0.7, [0.0, 1.0, 0.05], "", "Clicks and chimes.", {pct = true})
	_r("audio/announcer", "Announcements", 0.9, [0.0, 1.0, 0.05], "", "Wave horns and match signals.", {pct = true})
	_grp = "Sound"
	_b("audio/hrtf", "Street reverb", true, "Echo that changes between open squares and alleys.")
	_r("audio/whoosh", "Near-miss whoosh", 1.0, [0.0, 1.5, 0.05], "", "Volume of snowballs passing your head.", {pct = true})
	_b("audio/hit_tone", "Hit confirmation", true, "A soft tick when your throw lands.")
	_b("audio/mute_unfocused", "Mute in background", true, "Silent when the window is not focused, unless you are in VR.")
	_i("audio/voices", "Simultaneous sounds", 48, [16, 96, 8], "", "Lower this if the CPU is struggling.")
	# ---------------------------------------------------------------- INTERFACE
	_sec = "Interface"
	_grp = "HUD"
	_o("hud/wrist", "VR status display", 0, ["Wrist watch", "Floating", "Off"], "Where health, score and powerups appear.")
	_o("hud/wrist_hand", "Watch hand", 1, ["Shield hand", "Throwing hand"], "Which wrist wears the watch.", {needs = "hud/wrist"})
	_r("hud/scale", "HUD size", 1.0, [0.6, 1.8, 0.05], "x", "Size of text and icons.")
	_r("hud/opacity", "HUD opacity", 0.9, [0.2, 1.0, 0.05], "", "Transparency of HUD elements.", {pct = true})
	_b("hud/nameplates", "Player names", true, "Names above other players.")
	_b("hud/health_bars", "Snowman health", true, "Small bars above damaged snowmen.")
	_b("hud/damage_numbers", "Damage numbers", false, "Numbers that pop off your hits.")
	_b("hud/hit_direction", "Hit direction", true, "Frost at the edge of your view shows where a hit came from.")
	_b("hud/threat", "Incoming warning", true, "Marks snowballs heading for you from outside your view.")
	_b("hud/visor_snow", "Snow on your face", true, "Hits to the head leave snow on your goggles.")
	_b("hud/hints", "Hints", true, "Tips for new players.")
	_b("hud/crosshair", "Crosshair", true, "Desktop and couch players only.")
	_color("hud/crosshair_color", "Crosshair colour", Color(1, 1, 1), "", {needs = "hud/crosshair"})
	_grp = "Menus"
	_r("ui/menu_distance", "VR menu distance", 1.8, [0.8, 4.0, 0.1], "m", "How far away the menu floats.")
	_r("ui/menu_scale", "VR menu size", 1.0, [0.6, 1.6, 0.05], "x", "Size of the floating menu.")
	_b("ui/menu_follow", "Menu follows you", true, "Recentres when you look away.")
	_o("ui/units", "Units", 0, ["Metric", "Imperial"], "For throw speed and distance statistics.")
	# ---------------------------------------------------------------- MATCH RULES
	_sec = "Match Rules"
	_grp = "Match"
	_o("match/mode", "Mode", 0, ["Survival", "Free-for-All", "Team Battle", "King of the Hill", "Boss Rush", "Sandbox"], "Used when you host or play alone.")
	_o("match/difficulty", "Difficulty", 1, ["Snow angel", "Normal", "Hard", "Blizzard", "Absolute zero"], "Snowman health, aim, speed and numbers.")
	_i("match/time_limit", "Time limit", 8, [0, 30, 1], "min", "Player-versus-player modes. 0 means none.")
	_i("match/score_limit", "Score limit", 25, [0, 100, 5], "", "First to this score wins. 0 means none.")
	_i("match/lives", "Lives", 3, [0, 10, 1], "", "Survival lives per player. 0 means unlimited.")
	_i("match/respawn", "Respawn delay", 4, [0, 15, 1], "s", "Time on the ground after a knock-out.")
	_b("match/friendly_fire", "Friendly fire", false, "Teammates can hit each other.")
	_r("match/player_damage", "Player damage taken", 1.0, [0.25, 3.0, 0.25], "x", "Multiplies damage to players.")
	_r("match/speed_limit", "Movement speed limit", 5.0, [2.0, 7.0, 0.5], "m/s", "Keeps VR and desktop players even.")
	_grp = "Snowmen"
	_b("match/snowmen", "Snowmen in PvP modes", true, "Snowmen join player-versus-player matches.")
	_r("match/snowman_density", "Snowman numbers", 1.0, [0.25, 3.0, 0.25], "x", "Multiplies how many roam the city.")
	_b("match/bosses", "Bosses", true, "The Snow King arrives every fifth wave.")
	_grp = "Items"
	_b("match/powerups", "Powerups", true, "Powerups appear around the city.")
	_r("match/powerup_rate", "Powerup rate", 1.0, [0.25, 3.0, 0.25], "x", "How often they appear.")
	_o("match/shield_rules", "Shield durability", 1, ["Unbreakable", "Cracks and recovers", "Breaks for good"], "What happens when a shield takes too many hits.")
	_b("match/deflect", "Shield deflection", true, "Swing the shield into a snowball to send it back.")
	_grp = "City"
	_o("match/city_size", "City size", 1, ["Cosy", "Standard", "Sprawling"], "Bigger suits more players.")
	_i("match/seed", "City seed", 0, [0, 999999, 1], "", "0 builds a new city each match. Share a number to share a city.")
	_o("match/time_of_day", "Time of day", 2, ["Day", "Golden hour", "Blue hour", "Night", "Surprise me"], "Lighting for the match.")
	_o("match/weather", "Weather", 1, ["Clear", "Light snow", "Heavy snow", "Blizzard", "Surprise me"], "Blizzards cut visibility and push snowballs.")
	_r("match/wind", "Wind strength", 0.5, [0.0, 2.0, 0.1], "x", "Bends the flight of snowballs.")
	# ---------------------------------------------------------------- MULTIPLAYER
	_sec = "Multiplayer"
	_grp = "You"
	_e("net/name", "Player name", "string", "Player", "Shown to everyone in the match.", {max_length = 16})
	_color("net/color", "Jacket colour", Color(0.16, 0.55, 0.85), "Your colour outside team modes.")
	_o("net/hat", "Hat", 1, ["None", "Bobble hat", "Ushanka", "Top hat", "Headphones"], "What others see on your head.")
	_grp = "Local network"
	_i("net/port", "Port", 24565, [1024, 65535, 1], "", "Must match on every device.")
	_i("net/max_players", "Player limit", 8, [2, 12, 1], "", "Including couch players.")
	_b("net/discoverable", "Visible on local network", true, "Lets others find your game without typing an address.")
	_e("net/last_address", "Last address", "string", "", "Filled in when you join by address.", {max_length = 64})
	_r("net/interpolation", "Interpolation delay", 60.0, [20.0, 200.0, 5.0], "ms", "Raise this if other players stutter on Wi-Fi.")
	_i("net/send_rate", "Update rate", 45, [15, 90, 5], "Hz", "How often your movement is sent.")
	_b("net/late_join", "Allow late joining", true, "Players can join a match in progress.")
	_grp = "Couch play"
	_i("net/couch_players", "Couch players", 0, [0, 4, 1], "", "Extra players sharing this computer's screen, on gamepads or keyboard and mouse.")
	_o("net/couch_layout", "Two-player split", 0, ["Side by side", "Stacked"], "How two couch players share the screen.")
	_b("net/couch_keyboard", "First couch player uses keyboard", true, "Off means every couch player needs a gamepad.")
	# ---------------------------------------------------------------- ACCESSIBILITY
	_sec = "Accessibility"
	_grp = "Vision"
	_o("access/colorblind", "Team colours", 0, ["Red and blue", "Orange and blue", "Yellow and purple", "White and black"], "Choose a pair you can tell apart.")
	_b("access/outline", "Highlight opponents", false, "Bright rim light around snowmen and rivals.")
	_b("access/ball_trails", "Snowball trails", true, "Makes snowballs easier to track.")
	_b("access/high_contrast_ui", "High-contrast menus", false, "Solid backgrounds and stronger text.")
	_r("access/text_scale", "Text size", 1.0, [0.8, 1.6, 0.05], "x", "Menus and HUD text.")
	_b("access/reduce_flashes", "Reduce flashes", false, "Softens bright, sudden effects.")
	_b("access/reduce_motion", "Reduce camera motion", false, "No head bob, screen shake or menu animation on desktop.")
	_grp = "Hearing"
	_b("access/captions", "Sound captions", false, "Names important sounds and where they came from.")
	_b("access/mono", "Mono audio", false, "Same sound in both ears.")
	_grp = "Play"
	_o("access/one_handed", "One-handed play", 0, ["Off", "Left hand only", "Right hand only"], "Shield mounts itself and one controller does everything.")
	_r("access/game_speed", "Game speed", 1.0, [0.5, 1.0, 0.05], "x", "Slows everything. Solo play only.")
	_b("access/auto_scoop", "Automatic snowballs", false, "Your hand refills with snow by itself.")
	_b("access/auto_shield", "Shield helper", false, "Nudges your shield toward incoming snowballs.")
	# ---------------------------------------------------------------- ADVANCED
	_sec = "Advanced"
	_grp = "Diagnostics"
	_b("adv/show_hitboxes", "Show hitboxes", false, "Draws the shapes used for hits.")
	_b("adv/show_nav", "Show snowman paths", false, "Draws where snowmen plan to walk.")
	_b("adv/net_stats", "Network statistics", false, "Ping, loss and bandwidth.")
	_b("adv/log_verbose", "Detailed log", false, "Writes more to the log file for bug reports.")
	return _out


static func _color(key: String, label: String, def: Color, tip: String, extra := {}) -> void:
	_e(key, label, "color", def, tip, extra)
