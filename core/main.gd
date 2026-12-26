extends Node3D
## Boots every module at a fixed node path (/root/Main/<Name>) so RPC paths match on all peers.

const MODULES := [
	["World", "world", "res://world/world.tscn"],
	["Atmosphere", "atmosphere", "res://atmosphere/atmosphere.tscn"],
	["Audio", "audio", "res://audio/audio.tscn"],
	["Balls", "balls", "res://combat/balls.tscn"],
	["Snowmen", "snowmen", "res://snowmen/snowmen.tscn"],
	["Players", "players", "res://player/players.tscn"],
	["Powerups", "powerups", "res://powerups/powerups.tscn"],
	["Match", "match_ctl", "res://match/match.tscn"],
	["UI", "ui", "res://ui/ui.tscn"],
]


func _enter_tree() -> void:
	Game.main = self


func _ready() -> void:
	_start_xr()
	var skip := Game.arg("skip").split(",", false)
	for m in MODULES:
		var node: Node = null
		if not (m[1] in skip) and ResourceLoader.exists(m[2]):
			var ps := load(m[2]) as PackedScene
			if ps:
				node = ps.instantiate()
		if node == null:
			push_warning("module stubbed: %s" % m[0])
			node = Node3D.new()
		node.name = m[0]
		Game.set(m[1], node)
		add_child(node)
	if Game.has_arg("shot") or Game.has_arg("bench") or Game.has_arg("quit-after") or Game.has_arg("cam"):
		var dev: Node = load("res://core/dev_harness.gd").new()
		dev.name = "Dev"
		add_child(dev)
	Game.state_changed.connect(_on_state_changed)
	Game.set_state(Game.State.MENU)
	if Game.has_arg("autostart") and Game.match_ctl.has_method("host_start"):
		await get_tree().process_frame
		await get_tree().process_frame
		var cfg := {mode = int(Game.arg("autostart")), seed = int(Game.arg("seed", "1234"))}
		if Game.has_arg("tod"): cfg.time_of_day = int(Game.arg("tod"))
		if Game.has_arg("weather"): cfg.weather = int(Game.arg("weather"))
		Game.match_ctl.host_start(cfg)
	else:
		_ensure_menu_city()


func _on_state_changed(s: int, _prev: int) -> void:
	if s == Game.State.MENU:
		_ensure_menu_city()


func _ensure_menu_city() -> void:
	if Game.world and Game.world.has_method("generate") and not Game.world.is_generated():
		await Game.world.generate({seed = int(Game.arg("seed", "7")), city_size = 1})
	if Game.state in [Game.State.MENU, Game.State.LOBBY] and Game.players and Game.players.has_method("spawn_all"):
		Game.players.spawn_all()


func _start_xr() -> void:
	if Game.has_arg("flat") or DisplayServer.get_name() == "headless":
		return
	var xr := XRServer.find_interface("OpenXR")
	if xr and (xr.is_initialized() or xr.initialize()):
		Game.xr_active = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# The Players module decides which viewport gets use_xr (root, or a SubViewport when
	# couch players share the desktop window).
