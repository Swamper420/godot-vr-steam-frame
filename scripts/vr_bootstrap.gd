extends Node3D

## Frame Breaker VR — OpenXR bootstrapper and game manager.
## Targets Windows PCVR (x86_64) and Steam Frame (Linux ARM64) with:
## - OpenXR VRS_XR, dynamic/eye-tracked foveated rendering, and refresh-rate physics sync
## - VR thumbstick smooth move & snap turn locomotion
## - Full Desktop fallback (mouse-look, WASD, center crosshair, click to shoot/select)
## - Two playable modes (Survival waves & Arcade 60s blitz) with persistent high scores

enum GameState { MENU, PLAYING, GAME_OVER }
enum GameMode { SURVIVAL, ARCADE }

const ARENA_MOVE_RADIUS: float = 4.2
const MAX_SHIELDS: int = 5
const ARCADE_DURATION: float = 60.0
const HIGHSCORE_PATH: String = "user://highscore.cfg"
const EYE_GAZE_COS_THRESHOLD: float = 0.9925 # ~7 degrees cone
const COMBO_TIMEOUT: float = 4.5
const SNAP_TURN_ANGLE: float = deg_to_rad(30.0)
const SNAP_TURN_COOLDOWN: float = 0.32

const TARGET_SCRIPT: GDScript = preload("res://scripts/target_entity.gd")
const PROJECTILE_SCRIPT: GDScript = preload("res://scripts/projectile.gd")
const HIT_BURST_SCRIPT: GDScript = preload("res://scripts/hit_burst.gd")
const SCORE_POPUP_SCRIPT: GDScript = preload("res://scripts/score_popup.gd")
const DIEGETIC_BUTTON_SCRIPT: GDScript = preload("res://scripts/diegetic_button.gd")

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var eye_gaze_tracker: XRController3D = $XROrigin3D/EyeGazeTracker
@onready var sfx: SoundFX = $SoundFX
@onready var targets_container: Node3D = $TargetsContainer
@onready var projectiles_container: Node3D = $ProjectilesContainer
@onready var effects_container: Node3D = $EffectsContainer
@onready var ui_container: Node3D = $UIContainer
@onready var scoreboard_label: Label3D = $ScoreboardLabel
@onready var status_label: Label3D = $StatusLabel

var xr_interface: OpenXRInterface
var _xr_active: bool = false
var _foveation_level: int = 3
var _foveation_dynamic: bool = true
var _hud_timer: float = 0.0

# Game state
var _state: GameState = GameState.MENU
var _mode: GameMode = GameMode.SURVIVAL
var _score: int = 0
var _best_survival: int = 0
var _best_arcade: int = 0
var _combo: int = 0
var _combo_timer: float = 0.0
var _shields: int = MAX_SHIELDS
var _wave: int = 1
var _wave_remaining_to_spawn: int = 0
var _spawn_timer: float = 0.0
var _arcade_time_left: float = ARCADE_DURATION
var _wave_clear_delay: float = 0.0
var _eye_gaze_active: bool = false

# Locomotion state
var _snap_turn_timer: float = 0.0
var _desktop_yaw: float = 0.0
var _desktop_pitch: float = 0.0
var _desktop_mouse_captured: bool = false
var _desktop_fire_cooldown: float = 0.0
var _desktop_hovered_button: DiegeticButton = null

# UI references
var _menu_root: Node3D
var _menu_title_label: Label3D
var _menu_sub_label: Label3D
var _btn_survival: DiegeticButton
var _btn_arcade: DiegeticButton
var _btn_foveation: DiegeticButton
var _desktop_hud: CanvasLayer
var _crosshair_dot: ColorRect


func _ready() -> void:
	_load_highscores()
	_init_openxr()
	_connect_controllers()
	_build_menu_ui()
	_build_desktop_overlay()
	_set_state(GameState.MENU)
	_update_scoreboard()
	_update_status_hud()


func _init_openxr() -> void:
	var iface := XRServer.find_interface("OpenXR")
	if iface == null:
		push_warning("OpenXR interface not found. Running in desktop preview mode.")
		return

	if not iface.is_initialized():
		if not iface.initialize():
			push_warning("OpenXR failed to initialize (no active headset/runtime?). Running in desktop preview mode.")
			return

	xr_interface = iface as OpenXRInterface
	_xr_active = xr_interface != null and xr_interface.is_initialized()
	if not _xr_active:
		return

	# Disable VSync on the desktop mirror window so the HMD controls frame pacing.
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	var vp := get_viewport()
	vp.use_xr = true
	vp.vrs_mode = Viewport.VRS_XR

	_configure_foveation()
	_sync_refresh_rate()
	print(
		"OpenXR initialized | OS=%s Arch=%s | Foveation supported=%s level=%d dynamic=%s"
		% [
			OS.get_name(),
			Engine.get_architecture_name(),
			str(xr_interface.is_foveation_supported()),
			xr_interface.foveation_level,
			str(xr_interface.foveation_dynamic),
		]
	)


func _configure_foveation() -> void:
	if xr_interface == null:
		return
	if xr_interface.is_foveation_supported():
		xr_interface.foveation_level = _foveation_level
		xr_interface.foveation_dynamic = _foveation_dynamic


func _sync_refresh_rate() -> void:
	if xr_interface == null:
		return
	var hz: float = xr_interface.display_refresh_rate
	if hz > 0.0:
		Engine.physics_ticks_per_second = int(round(hz))


func _connect_controllers() -> void:
	if left_controller:
		if left_controller.has_signal("blaster_fired"):
			left_controller.connect("blaster_fired", Callable(self, "_on_blaster_fired"))
		left_controller.button_pressed.connect(_on_left_button_pressed)
		if not _xr_active and left_controller.has_method("set_laser_visible"):
			left_controller.call("set_laser_visible", false)

	if right_controller:
		if right_controller.has_signal("blaster_fired"):
			right_controller.connect("blaster_fired", Callable(self, "_on_blaster_fired"))
		right_controller.button_pressed.connect(_on_right_button_pressed)
		if not _xr_active and right_controller.has_method("set_laser_visible"):
			right_controller.call("set_laser_visible", false)


func _build_menu_ui() -> void:
	_menu_root = Node3D.new()
	_menu_root.name = "MenuPanel"
	_menu_root.position = Vector3(0.0, 1.75, -3.4)
	ui_container.add_child(_menu_root)

	# Backdrop panel
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Color(0.05, 0.08, 0.14, 0.92)
	bg_mat.roughness = 0.55
	bg_mat.metallic = 0.3
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var bg_mesh := BoxMesh.new()
	bg_mesh.size = Vector3(2.4, 1.65, 0.04)
	bg_mesh.material = bg_mat
	var bg_inst := MeshInstance3D.new()
	bg_inst.mesh = bg_mesh
	bg_inst.position = Vector3(0.0, 0.0, -0.05)
	_menu_root.add_child(bg_inst)

	_menu_title_label = Label3D.new()
	_menu_title_label.text = "FRAME BREAKER VR"
	_menu_title_label.position = Vector3(0.0, 0.55, 0.01)
	_menu_title_label.pixel_size = 0.0038
	_menu_title_label.font_size = 54
	_menu_title_label.outline_size = 8
	_menu_title_label.modulate = Color(0.28, 0.88, 1.0)
	_menu_root.add_child(_menu_title_label)

	_menu_sub_label = Label3D.new()
	_menu_sub_label.text = "Shoot targets  •  Gaze at green crystals for 2x bonus"
	_menu_sub_label.position = Vector3(0.0, 0.30, 0.01)
	_menu_sub_label.pixel_size = 0.0022
	_menu_sub_label.font_size = 34
	_menu_sub_label.outline_size = 5
	_menu_sub_label.modulate = Color(0.86, 0.92, 1.0)
	_menu_root.add_child(_menu_sub_label)

	_btn_survival = DIEGETIC_BUTTON_SCRIPT.new() as DiegeticButton
	_btn_survival.label_text = "PLAY SURVIVAL"
	_btn_survival.button_size = Vector2(1.05, 0.24)
	_btn_survival.accent_color = Color(0.18, 0.82, 1.0)
	_btn_survival.position = Vector3(0.0, 0.0, 0.02)
	_btn_survival.activated.connect(_on_play_survival)
	_menu_root.add_child(_btn_survival)

	_btn_arcade = DIEGETIC_BUTTON_SCRIPT.new() as DiegeticButton
	_btn_arcade.label_text = "PLAY ARCADE (60s)"
	_btn_arcade.button_size = Vector2(1.05, 0.24)
	_btn_arcade.accent_color = Color(0.98, 0.56, 0.18)
	_btn_arcade.position = Vector3(0.0, -0.30, 0.02)
	_btn_arcade.activated.connect(_on_play_arcade)
	_menu_root.add_child(_btn_arcade)

	_btn_foveation = DIEGETIC_BUTTON_SCRIPT.new() as DiegeticButton
	_btn_foveation.label_text = "FOVEATION: LVL %d" % _foveation_level
	_btn_foveation.button_size = Vector2(1.05, 0.22)
	_btn_foveation.accent_color = Color(0.28, 0.94, 0.58)
	_btn_foveation.position = Vector3(0.0, -0.58, 0.02)
	_btn_foveation.activated.connect(_on_foveation_button)
	_menu_root.add_child(_btn_foveation)


func _build_desktop_overlay() -> void:
	if _xr_active or DisplayServer.get_name() == "headless":
		return

	_desktop_hud = CanvasLayer.new()
	_desktop_hud.name = "DesktopHUD"
	add_child(_desktop_hud)

	# Crisp center reticle
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desktop_hud.add_child(center)

	_crosshair_dot = ColorRect.new()
	_crosshair_dot.custom_minimum_size = Vector2(6.0, 6.0)
	_crosshair_dot.color = Color(0.35, 0.95, 1.0, 0.92)
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_crosshair_dot)

	# Subtle control hint bar at bottom
	var hint := Label.new()
	hint.text = "Desktop Mode: Click to aim/fire  |  WASD move  |  1 Survival  2 Arcade  |  F Foveation  |  R Restart  |  ESC release cursor"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -34.0
	hint.offset_bottom = -8.0
	hint.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0, 0.85))
	hint.add_theme_font_size_override("font_size", 14)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desktop_hud.add_child(hint)


func _input(event: InputEvent) -> void:
	if _xr_active or DisplayServer.get_name() == "headless":
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if not _desktop_mouse_captured:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
				_desktop_mouse_captured = true
			_desktop_fire_or_click()

	elif event is InputEventMouseMotion and _desktop_mouse_captured:
		var mm := event as InputEventMouseMotion
		_desktop_yaw -= mm.relative.x * 0.0024
		_desktop_pitch = clampf(_desktop_pitch - mm.relative.y * 0.0024, deg_to_rad(-65.0), deg_to_rad(65.0))
		xr_camera.rotation = Vector3(_desktop_pitch, _desktop_yaw, 0.0)

	elif event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			match key_ev.keycode:
				KEY_ESCAPE:
					if _desktop_mouse_captured:
						Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
						_desktop_mouse_captured = false
				KEY_1:
					start_game(GameMode.SURVIVAL)
				KEY_2:
					start_game(GameMode.ARCADE)
				KEY_F:
					cycle_foveation()
				KEY_R:
					start_game(_mode)
				KEY_M:
					return_to_menu()


func _process(delta: float) -> void:
	if _desktop_fire_cooldown > 0.0:
		_desktop_fire_cooldown = maxf(0.0, _desktop_fire_cooldown - delta)

	_update_locomotion(delta)
	_update_eye_gaze()

	if not _xr_active:
		_update_desktop_hover()

	if _state == GameState.PLAYING:
		_update_gameplay(delta)

	_hud_timer += delta
	if _hud_timer >= 0.2:
		_hud_timer = 0.0
		_update_scoreboard()
		_update_status_hud()


func _update_locomotion(delta: float) -> void:
	if _xr_active:
		# Smooth move on left thumbstick
		if left_controller:
			var move_vec: Vector2 = left_controller.get_vector2("primary")
			if move_vec.length() > 0.14:
				var forward: Vector3 = -xr_camera.global_transform.basis.z
				forward.y = 0.0
				forward = forward.normalized()
				var right: Vector3 = xr_camera.global_transform.basis.x
				right.y = 0.0
				right = right.normalized()
				var dir: Vector3 = right * move_vec.x + forward * move_vec.y
				xr_origin.global_position += dir * 2.8 * delta
				_clamp_player_to_arena()

		# Snap turn on right thumbstick
		if _snap_turn_timer > 0.0:
			_snap_turn_timer = maxf(0.0, _snap_turn_timer - delta)
		if right_controller and _snap_turn_timer <= 0.0:
			var turn_vec: Vector2 = right_controller.get_vector2("primary")
			if absf(turn_vec.x) > 0.72:
				var sign_val: float = -1.0 if turn_vec.x > 0.0 else 1.0
				xr_origin.rotate_y(sign_val * SNAP_TURN_ANGLE)
				_snap_turn_timer = SNAP_TURN_COOLDOWN
	else:
		# Desktop WASD movement
		var input_x: float = 0.0
		var input_z: float = 0.0
		if Input.is_physical_key_pressed(KEY_A):
			input_x -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			input_x += 1.0
		if Input.is_physical_key_pressed(KEY_W):
			input_z += 1.0
		if Input.is_physical_key_pressed(KEY_S):
			input_z -= 1.0

		if input_x != 0.0 or input_z != 0.0:
			var forward: Vector3 = -xr_camera.global_transform.basis.z
			forward.y = 0.0
			forward = forward.normalized()
			var right: Vector3 = xr_camera.global_transform.basis.x
			right.y = 0.0
			right = right.normalized()
			var dir: Vector3 = (right * input_x + forward * input_z).normalized()
			xr_origin.global_position += dir * 3.4 * delta
			_clamp_player_to_arena()


func _clamp_player_to_arena() -> void:
	var pos := Vector2(xr_origin.global_position.x, xr_origin.global_position.z)
	if pos.length() > ARENA_MOVE_RADIUS:
		pos = pos.normalized() * ARENA_MOVE_RADIUS
		xr_origin.global_position.x = pos.x
		xr_origin.global_position.z = pos.y


func _update_eye_gaze() -> void:
	var gaze_origin: Vector3 = xr_camera.global_position
	var gaze_dir: Vector3 = -xr_camera.global_transform.basis.z.normalized()
	_eye_gaze_active = false

	if _xr_active and eye_gaze_tracker and eye_gaze_tracker.get_has_tracking_data():
		gaze_origin = eye_gaze_tracker.global_position
		gaze_dir = -eye_gaze_tracker.global_transform.basis.z.normalized()
		_eye_gaze_active = true

	for child in targets_container.get_children():
		if child is TargetEntity:
			var target := child as TargetEntity
			var to_target: Vector3 = (target.global_position - gaze_origin).normalized()
			var is_looking: bool = gaze_dir.dot(to_target) >= EYE_GAZE_COS_THRESHOLD
			target.set_gazed(is_looking)


func _update_desktop_hover() -> void:
	var next_btn: DiegeticButton = null
	var world: World3D = get_world_3d()
	if world != null and xr_camera != null:
		var origin: Vector3 = xr_camera.global_position
		var dir: Vector3 = -xr_camera.global_transform.basis.z.normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 24.0, 2)
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit: Dictionary = world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var collider: Object = hit.get("collider") as Object
			if collider is DiegeticButton:
				next_btn = collider as DiegeticButton

	if next_btn != _desktop_hovered_button:
		if _desktop_hovered_button != null and is_instance_valid(_desktop_hovered_button):
			_desktop_hovered_button.set_hovered(false)
		_desktop_hovered_button = next_btn
		if _desktop_hovered_button != null:
			_desktop_hovered_button.set_hovered(true)

	if _crosshair_dot:
		_crosshair_dot.color = Color(1.0, 0.9, 0.25, 1.0) if next_btn != null else Color(0.35, 0.95, 1.0, 0.92)


func _desktop_fire_or_click() -> void:
	if _desktop_hovered_button != null and is_instance_valid(_desktop_hovered_button):
		_desktop_hovered_button.trigger()
		return

	if _desktop_fire_cooldown > 0.0:
		return
	_desktop_fire_cooldown = 0.16

	var dir: Vector3 = -xr_camera.global_transform.basis.z.normalized()
	var origin: Vector3 = xr_camera.global_position + dir * 0.45 + xr_camera.global_transform.basis.y * -0.08
	_spawn_player_bolt(origin, dir, Color(0.28, 0.92, 1.0))
	if sfx:
		sfx.play_shoot()


func _on_blaster_fired(origin: Vector3, direction: Vector3, controller: XRController3D) -> void:
	var bolt_color: Color = Color(0.2, 0.88, 1.0) if controller == right_controller else Color(1.0, 0.62, 0.2)
	_spawn_player_bolt(origin, direction, bolt_color)
	if sfx:
		sfx.play_shoot()


func _spawn_player_bolt(origin: Vector3, direction: Vector3, color: Color) -> void:
	var bolt: Projectile = PROJECTILE_SCRIPT.new() as Projectile
	projectiles_container.add_child(bolt)
	bolt.setup_player_bolt(origin, direction, color)


func _on_left_button_pressed(button_name: String) -> void:
	if button_name == "by_button" or button_name == "menu_button":
		if _state == GameState.PLAYING:
			return_to_menu()


func _on_right_button_pressed(button_name: String) -> void:
	# Allow cycling foveation level (0..3) at runtime with the A/X button for profiling.
	if button_name == "ax_button":
		cycle_foveation()


func _on_play_survival() -> void:
	if sfx:
		sfx.play_ui_click()
	start_game(GameMode.SURVIVAL)


func _on_play_arcade() -> void:
	if sfx:
		sfx.play_ui_click()
	start_game(GameMode.ARCADE)


func _on_foveation_button() -> void:
	if sfx:
		sfx.play_ui_click()
	cycle_foveation()


func cycle_foveation() -> void:
	_foveation_level = (_foveation_level + 1) % 4
	if xr_interface and xr_interface.is_foveation_supported():
		xr_interface.foveation_level = _foveation_level
	if _btn_foveation:
		_btn_foveation.set_label("FOVEATION: LVL %d" % _foveation_level)
	_update_status_hud()


func start_game(mode: int) -> void:
	_mode = mode as GameMode
	_clear_entities()

	_score = 0
	_combo = 0
	_combo_timer = 0.0
	_shields = MAX_SHIELDS
	_wave = 1
	_arcade_time_left = ARCADE_DURATION
	_wave_clear_delay = 0.0
	_spawn_timer = 0.25

	if _mode == GameMode.SURVIVAL:
		_wave_remaining_to_spawn = 6
	else:
		_wave_remaining_to_spawn = 0

	_set_state(GameState.PLAYING)

	# Spawn initial wave cluster immediately so gameplay feels responsive (and tests see targets right away)
	var initial_count: int = 3 if _mode == GameMode.SURVIVAL else 5
	for i in range(initial_count):
		_spawn_target()
		if _mode == GameMode.SURVIVAL:
			_wave_remaining_to_spawn = maxi(_wave_remaining_to_spawn - 1, 0)

	_update_scoreboard()


func return_to_menu() -> void:
	_clear_entities()
	_set_state(GameState.MENU)
	_update_scoreboard()


func _set_state(new_state: GameState) -> void:
	_state = new_state
	if _menu_root:
		_menu_root.visible = (_state != GameState.PLAYING)

	match _state:
		GameState.MENU:
			_menu_title_label.text = "FRAME BREAKER VR"
			_menu_title_label.modulate = Color(0.28, 0.88, 1.0)
			_menu_sub_label.text = "Best Survival: %d  •  Best Arcade: %d" % [_best_survival, _best_arcade]
		GameState.PLAYING:
			pass
		GameState.GAME_OVER:
			var best: int = _best_survival if _mode == GameMode.SURVIVAL else _best_arcade
			var mode_name: String = "SURVIVAL" if _mode == GameMode.SURVIVAL else "ARCADE 60s"
			_menu_title_label.text = "GAME OVER — %s" % mode_name
			_menu_title_label.modulate = Color(1.0, 0.48, 0.28)
			_menu_sub_label.text = "Final Score: %d  •  Best: %d  •  Wave: %d" % [_score, best, _wave]


func _clear_entities() -> void:
	for child in targets_container.get_children():
		child.queue_free()
	for child in projectiles_container.get_children():
		child.queue_free()
	for child in effects_container.get_children():
		child.queue_free()


func _update_gameplay(delta: float) -> void:
	# Combo decay
	if _combo > 0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_combo = 0

	if _mode == GameMode.ARCADE:
		_arcade_time_left -= delta
		if _arcade_time_left <= 0.0:
			_arcade_time_left = 0.0
			_finish_game()
			return

		var active_count: int = get_active_targets().size()
		_spawn_timer -= delta
		if active_count < 6 and _spawn_timer <= 0.0:
			_spawn_target()
			_spawn_timer = 0.55
	else:
		if _wave_clear_delay > 0.0:
			_wave_clear_delay -= delta
			if _wave_clear_delay <= 0.0:
				_wave += 1
				_wave_remaining_to_spawn = 6 + (_wave - 1) * 3
				_spawn_timer = 0.2
			return

		if _wave_remaining_to_spawn > 0:
			_spawn_timer -= delta
			if _spawn_timer <= 0.0:
				_spawn_target()
				_wave_remaining_to_spawn -= 1
				_spawn_timer = maxf(0.45, 1.35 - float(_wave - 1) * 0.12)
		elif get_active_targets().is_empty():
			# Wave cleared!
			if sfx:
				sfx.play_wave_clear()
			_shields = mini(_shields + 1, MAX_SHIELDS)
			_spawn_score_popup(Vector3(0.0, 2.3, -4.0), "WAVE %d CLEAR! +1 SHIELD" % _wave, Color(0.35, 1.0, 0.65))
			_wave_clear_delay = 1.6


func _spawn_target() -> void:
	var target: TargetEntity = TARGET_SCRIPT.new() as TargetEntity
	targets_container.add_child(target)

	var angle: float = randf_range(-deg_to_rad(52.0), deg_to_rad(52.0))
	var dist: float = randf_range(5.4, 8.6)
	var height: float = randf_range(1.15, 3.25)
	var spawn_pos := Vector3(sin(angle) * dist, height, -cos(angle) * dist)

	var chosen_type: TargetEntity.TargetType = _pick_target_type()
	target.setup(chosen_type, spawn_pos, xr_camera.global_position, _wave, _mode == GameMode.SURVIVAL)
	target.damaged.connect(_on_target_damaged)
	target.destroyed.connect(_on_target_destroyed)
	target.escaped.connect(_on_target_escaped)
	target.fired_bolt.connect(_on_enemy_fired_bolt)


func _pick_target_type() -> TargetEntity.TargetType:
	var roll: float = randf()
	if _mode == GameMode.SURVIVAL and _wave == 1:
		if roll < 0.62:
			return TargetEntity.TargetType.ORB
		elif roll < 0.84:
			return TargetEntity.TargetType.FOCUS
		else:
			return TargetEntity.TargetType.DART

	if roll < 0.45:
		return TargetEntity.TargetType.ORB
	elif roll < 0.67:
		return TargetEntity.TargetType.DART
	elif roll < 0.84:
		return TargetEntity.TargetType.FOCUS
	else:
		return TargetEntity.TargetType.HEAVY


func _on_target_damaged(target: TargetEntity, remaining_hp: int, hit_pos: Vector3) -> void:
	_combo = mini(_combo + 1, 5)
	_combo_timer = COMBO_TIMEOUT
	if sfx:
		sfx.play_hit(_combo)
	_spawn_hit_burst(hit_pos, target.get_accent_color(), 6)
	_spawn_score_popup(hit_pos + Vector3(0.0, 0.25, 0.0), "HP %d" % remaining_hp, Color(1.0, 0.82, 0.35))
	_pulse_both_haptics(150.0, 0.25, 0.035)


func _on_target_destroyed(target: TargetEntity, points_awarded: int, was_gazed: bool, hit_pos: Vector3) -> void:
	_combo = mini(_combo + 1, 5)
	_combo_timer = COMBO_TIMEOUT
	var total_pts: int = points_awarded * maxi(_combo, 1)
	_score += total_pts

	if sfx:
		sfx.play_destroy()
	_spawn_hit_burst(hit_pos, target.get_accent_color(), 14)

	var popup_text: String = "+%d" % total_pts
	var popup_color: Color = Color(1.0, 0.94, 0.4)
	if was_gazed:
		popup_text = "FOCUS 2x! +%d" % total_pts
		popup_color = Color(0.28, 1.0, 0.62)
	_spawn_score_popup(hit_pos + Vector3(0.0, 0.3, 0.0), popup_text, popup_color)
	_pulse_both_haptics(110.0, 0.38, 0.05)
	_update_scoreboard()


func _on_target_escaped(_target: TargetEntity) -> void:
	if _state != GameState.PLAYING or _mode != GameMode.SURVIVAL:
		return
	_damage_player()


func _on_enemy_fired_bolt(origin: Vector3, target_pos: Vector3) -> void:
	if _state != GameState.PLAYING:
		return
	var bolt: Projectile = PROJECTILE_SCRIPT.new() as Projectile
	projectiles_container.add_child(bolt)
	bolt.setup_enemy_bolt(origin, target_pos)
	bolt.hit_player.connect(_on_enemy_bolt_hit_player)
	bolt.intercepted.connect(_on_enemy_bolt_intercepted)


func _on_enemy_bolt_hit_player(_bolt: Projectile) -> void:
	if _state != GameState.PLAYING:
		return
	_damage_player()


func _on_enemy_bolt_intercepted(_bolt: Projectile, pos: Vector3) -> void:
	_score += 50 * maxi(_combo, 1)
	if sfx:
		sfx.play_hit(_combo + 1)
	_spawn_hit_burst(pos, Color(1.0, 0.38, 0.18), 8)
	_spawn_score_popup(pos + Vector3(0.0, 0.25, 0.0), "BLOCK +%d" % (50 * maxi(_combo, 1)), Color(1.0, 0.65, 0.22))
	_update_scoreboard()


func _damage_player() -> void:
	_shields = maxi(_shields - 1, 0)
	_combo = 0
	_combo_timer = 0.0
	if sfx:
		sfx.play_damage()
	_pulse_both_haptics(75.0, 0.8, 0.16)
	_update_scoreboard()
	if _shields <= 0:
		_finish_game()


func _finish_game() -> void:
	if _mode == GameMode.SURVIVAL and _score > _best_survival:
		_best_survival = _score
		_save_highscores()
	elif _mode == GameMode.ARCADE and _score > _best_arcade:
		_best_arcade = _score
		_save_highscores()

	_clear_entities()
	if sfx:
		sfx.play_game_over()
	_set_state(GameState.GAME_OVER)
	_update_scoreboard()


func _spawn_hit_burst(pos: Vector3, color: Color, count: int) -> void:
	var burst: HitBurst = HIT_BURST_SCRIPT.new() as HitBurst
	effects_container.add_child(burst)
	burst.setup(pos, color, count)


func _spawn_score_popup(pos: Vector3, label_text: String, color: Color) -> void:
	var popup: ScorePopup = SCORE_POPUP_SCRIPT.new() as ScorePopup
	effects_container.add_child(popup)
	popup.setup(pos, label_text, color)


func _pulse_both_haptics(freq: float, amp: float, duration: float) -> void:
	if not _xr_active:
		return
	if left_controller and left_controller.has_method("pulse_haptic"):
		left_controller.call("pulse_haptic", freq, amp, duration)
	if right_controller and right_controller.has_method("pulse_haptic"):
		right_controller.call("pulse_haptic", freq, amp, duration)


func _load_highscores() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(HIGHSCORE_PATH) != OK:
		return
	_best_survival = int(cfg.get_value("scores", "survival", 0))
	_best_arcade = int(cfg.get_value("scores", "arcade", 0))


func _save_highscores() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("scores", "survival", _best_survival)
	cfg.set_value("scores", "arcade", _best_arcade)
	cfg.save(HIGHSCORE_PATH)


func _update_scoreboard() -> void:
	if scoreboard_label == null:
		return

	var mode_str: String = "SURVIVAL" if _mode == GameMode.SURVIVAL else "ARCADE"
	var best: int = _best_survival if _mode == GameMode.SURVIVAL else _best_arcade
	var metric_str: String = ""
	if _mode == GameMode.SURVIVAL:
		var pips: String = ""
		for i in range(MAX_SHIELDS):
			pips += "◆ " if i < _shields else "◇ "
		metric_str = "WAVE %d  |  SHIELDS: %s" % [_wave, pips.strip_edges()]
	else:
		metric_str = "TIME: %.1fs" % maxf(_arcade_time_left, 0.0)

	scoreboard_label.text = (
		"%s  |  SCORE: %d  |  BEST: %d  |  COMBO: x%d\n%s"
		% [mode_str, _score, best, maxi(_combo, 1), metric_str]
	)


func _update_status_hud() -> void:
	if status_label == null:
		return

	var fps: int = Engine.get_frames_per_second()
	var platform_str: String = "%s (%s)" % [OS.get_name(), Engine.get_architecture_name()]
	var xr_str: String = "Desktop Fallback"
	var fov_str: String = "Level %d (Sim)" % _foveation_level
	if _xr_active and xr_interface:
		xr_str = "OpenXR %.0f Hz" % maxf(xr_interface.display_refresh_rate, 0.0)
		if xr_interface.is_foveation_supported():
			fov_str = "Level %d (%s)" % [
				xr_interface.foveation_level,
				"Dyn" if xr_interface.foveation_dynamic else "Fixed",
			]
		else:
			fov_str = "Unsupported"

	var gaze_str: String = "Eye Gaze" if _eye_gaze_active else "Head Gaze"
	status_label.text = (
		"TELEMETRY\n"
		+ "%s | %d FPS\n" % [platform_str, fps]
		+ "%s\n" % xr_str
		+ "Foveation: %s\n" % fov_str
		+ "Focus: %s" % gaze_str
	)


# Public helpers for automated smoke testing and external tooling
func get_active_targets() -> Array[TargetEntity]:
	var result: Array[TargetEntity] = []
	for child in targets_container.get_children():
		if child is TargetEntity and not child.is_queued_for_deletion():
			result.append(child as TargetEntity)
	return result


func get_state() -> int:
	return _state


func get_score() -> int:
	return _score


func get_combo() -> int:
	return _combo


func get_foveation_level() -> int:
	return _foveation_level
