extends Node3D
## Sky, light, fog, snowfall, ground snow, lamps, render settings, dynamic resolution, perf overlay.
## Public API: apply_environment, wind_at, stamp_snow, snow_material, bind_material, flash_light,
## quality_scale, configure_viewport, register_warmup, warm_up, lamp_glow.

const Presets := preload("res://atmosphere/presets.gd")
const Deform := preload("res://atmosphere/snow_deform.gd")
const Lamps := preload("res://atmosphere/lamps.gd")
const Snowfall := preload("res://atmosphere/snowfall.gd")
const RenderSettings := preload("res://atmosphere/render_settings.gd")
const Overlay := preload("res://atmosphere/overlay.gd")
const SNOW_SHADER := preload("res://atmosphere/shaders/snow.gdshader")
const TEX := "res://atmosphere/textures/"
const WIND_ANGLE := 0.55                   # prevailing wind, radians
const LAMP_COLOR := Color(1.0, 0.58, 0.21)  # linear, about 2700 K
const LAMP_ENERGY := 6.5
const PARALLAX := [0, 0, 6, 10]            # by gfx/snow_deform

var time_of_day := 2
var weather := 1
var wind_scale := 0.5
var preset: Dictionary = {}

var env: Environment
var sun: DirectionalLight3D
var render: RenderSettings
var deform: Deform
var lamps: Lamps
var snow: Snowfall

var _sky_mat: ShaderMaterial
var _snow_mat: ShaderMaterial
var _snow_code := ""
var _bound: Array[WeakRef] = []            # other modules' materials lit by the lamp map
var _lamp_tex: Texture2D
var _lamp_rect := Vector4()
var _probes: Array[ReflectionProbe] = []
var _probe_nudge := 0.0
var _warm: Array[Material] = []
var _steps := {}                           # pid -> [last pos, side]
var _ground_y := 0.0
var _ground_t := 0.0
var _spin := 0.0
var _shaft_drift := Vector2.ZERO
var _powder := 0.0


func _ready() -> void:
	render = RenderSettings.new()
	render.name = "Render"
	add_child(render)
	_build_environment()
	_build_snow_material()

	deform = Deform.new()
	deform.name = "Deform"
	deform.material = _snow_mat
	deform.cameras = camera_positions
	deform.layers_changed.connect(func(_n: int) -> void: _update_snow_shader())
	add_child(deform)
	lamps = Lamps.new()
	lamps.name = "Lamps"
	lamps.cameras = camera_positions
	lamps.on_map_changed = _on_lamp_map
	add_child(lamps)
	snow = Snowfall.new()
	snow.name = "Snowfall"
	add_child(snow)
	bind_material(_snow_mat)
	bind_material(snow.mat)
	bind_material(snow.gust_mat)
	var overlay := Overlay.new()
	overlay.name = "Overlay"
	overlay.stats = render.stats
	add_child(overlay)
	_warm = [_snow_mat]

	_watch_settings(overlay)
	Events.footstep.connect(_on_footstep)
	Events.ball_impact.connect(_on_impact)
	Events.snowball_scooped.connect(func(_pid: int, _hand: int, pos: Vector3) -> void: stamp_snow(pos, 0.13, 0.10))
	if Game.world and Game.world.has_signal("generated"):
		Game.world.generated.connect(_on_world)
		if Game.world.has_method("is_generated") and Game.world.is_generated():
			_on_world()
	for k in ["time_of_day", "weather", "wind"]:
		Settings.watch("match/" + k, self, _preview)


# ---- public API ----------------------------------------------------------------------------------

func apply_environment(tod: int, wthr: int, wind: float) -> void:
	time_of_day = clampi(tod, 0, 3)
	weather = clampi(wthr, 0, 3)
	wind_scale = clampf(wind, 0.0, 3.0)
	preset = Presets.build(time_of_day, weather)
	_apply_preset()


## Pure function of position and shared time: every machine integrates the same snowball path.
func wind_at(pos: Vector3, t: float) -> Vector3:
	var w: Dictionary = preset.w
	var ang := WIND_ANGLE + 0.30 * sin(t * 0.043) + 0.16 * sin(t * 0.171 + pos.x * 0.012)
	var d := Vector3(cos(ang), 0.0, sin(ang))
	var ph := pos.x * 0.047 + pos.z * 0.031
	var g := 0.60 * sin(t * 0.61 - ph) + 0.28 * sin(t * 1.47 - ph * 2.3 + 1.3) + 0.12 * sin(t * 3.1 - ph * 4.1)
	var v: float = w.wind * wind_scale * (1.0 + w.gust * g)
	return Vector3(d.x * v, 0.06 * v * sin(t * 1.9 + ph), d.z * v)


## Press the snow down. With dir the mark is a boot print pointing that way, without it a round crater.
func stamp_snow(pos: Vector3, radius: float, depth: float, dir := Vector3.ZERO) -> void:
	deform.stamp(pos, radius, depth, dir)


func snow_material() -> Material:
	return _snow_mat


## Keep a ShaderMaterial that includes atmosphere/shaders/lamps.gdshaderinc supplied with the baked lamp light.
func bind_material(m: ShaderMaterial) -> void:
	_bound.append(weakref(m))
	_push_lamps(m)


func flash_light(pos: Vector3, color: Color, energy: float, duration: float) -> void:
	if int(Settings.value("gfx/dynamic_lights")) == 0:
		return
	if Settings.value("access/reduce_flashes"):
		energy *= 0.25
		duration = maxf(duration * 1.8, 0.35)
	lamps.flash(pos, color, energy, maxf(duration, 0.02))


## 0..n multiplier for a gfx option: quality_scale("particles"), quality_scale("shadows") ...
func quality_scale(key: String) -> float:
	key = key if "/" in key else "gfx/" + key
	if not Settings.by_key.has(key):
		return 1.0
	var e: Dictionary = Settings.by_key[key]
	var v: Variant = Settings.value(key)
	return float(v) / maxf(e.options.size() - 1, 1.0) if e.type == "enum" else float(v)


func configure_viewport(vp: Viewport) -> void:
	render.configure_viewport(vp)


## 0 by day .. 1 when street lamps and windows are lit. World can fade its emissive windows with it.
func lamp_glow() -> float:
	return preset.lamps


func register_warmup(m: Material) -> void:
	if not m in _warm:
		_warm.append(m)


func camera_positions() -> Array:
	var out := []
	for v in render.viewports():
		if is_instance_valid(v) and not v.disable_3d:
			var c := v.get_camera_3d()
			if c:
				out.append(c.global_position)
	return out


## Await behind the loading fade: draws every registered material and "warmup" node for a few frames.
func warm_up() -> void:
	var cam: Camera3D = null
	for v in render.viewports():
		if is_instance_valid(v) and v.get_camera_3d():
			cam = v.get_camera_3d()
			break
	if cam == null or DisplayServer.get_name() == "headless":
		return
	var rig := Node3D.new()
	add_child(rig)
	rig.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -1.5))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.02)
	for i in _warm.size():
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = _warm[i]
		mi.position = Vector3((i % 10) * 0.03 - 0.15, (i / 10) * 0.03, 0)
		rig.add_child(mi)
	var saved := []
	for n in get_tree().get_nodes_in_group("warmup"):
		if n is Node3D:
			saved.append([n, n.global_transform, n.visible])
			n.visible = true
			n.global_position = rig.global_position
			if n is GPUParticles3D or n is CPUParticles3D:
				n.restart()
	lamps.flash(rig.global_position, Color.WHITE, 0.01, 0.2)
	for i in 5:
		await get_tree().process_frame
	for s in saved:
		if is_instance_valid(s[0]):
			s[0].global_transform = s[1]
			s[0].visible = s[2]
			if s[0] is GPUParticles3D or s[0] is CPUParticles3D:
				s[0].emitting = false
	rig.queue_free()


# ---- construction --------------------------------------------------------------------------------

func _build_environment() -> void:
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://atmosphere/shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY   # filtered once per preset change, then free
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_sky_affect = 0.0                      # the sky shader has its own haze
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.adjustment_enabled = true
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	render.world_env = we
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_bake_mode = Light3D.BAKE_DISABLED
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.shadow_normal_bias = 1.4
	sun.shadow_bias = 0.06
	add_child(sun)


func _build_snow_material() -> void:
	_snow_mat = ShaderMaterial.new()
	_snow_mat.resource_name = "ground_snow"
	_update_snow_shader()
	for k: String in {fresh_tex = "snow_fresh", packed_tex = "snow_packed", cobble_tex = "cobble", macro_tex = "snow_macro", crystal_tex = "snow_crystals"}:
		var f: String = {fresh_tex = "snow_fresh", packed_tex = "snow_packed", cobble_tex = "cobble", macro_tex = "snow_macro", crystal_tex = "snow_crystals"}[k]
		_snow_mat.set_shader_parameter(k, load(TEX + f + ".png"))


## The ground covers half the screen: unused features are compiled out rather than branched over.
func _update_snow_shader() -> void:
	var q: int = Settings.value("gfx/snow_deform")
	var d := ""
	if q > 0 and RenderingServer.get_rendering_device():
		d += "#define DEFORM\n#define PARALLAX_STEPS %d\n" % PARALLAX[q]
		if deform and deform.layer_count() > 1:
			d += "#define DEFORM_LAYERS\n"
	if Settings.value("gfx/snow_sparkle"):
		d += "#define SPARKLE\n"
	if not preset.is_empty() and _powder > 0.0:
		d += "#define SPINDRIFT\n"
	if d == _snow_code and _snow_mat.shader:
		return
	_snow_code = d
	var s := Shader.new()
	s.code = SNOW_SHADER.code.replace("shader_type spatial;", "shader_type spatial;\n" + d)
	_snow_mat.shader = s


# ---- settings ------------------------------------------------------------------------------------

func _watch_settings(overlay: Node) -> void:
	Settings.watch("perf/overlay", self, overlay.set_mode)
	Settings.watch("gfx/snow_deform", self, func(v: int) -> void:
		_update_snow_shader()
		deform.set_quality(v))
	Settings.watch("gfx/snow_sparkle", self, func(_v: bool) -> void: _update_snow_shader())
	Settings.watch("gfx/snowfall_density", self, func(v: float) -> void:
		snow.density = v
		snow.refresh())
	Settings.watch("gfx/particles", self, func(v: float) -> void:
		snow.particles = v
		_apply_powder())
	Settings.watch("gfx/dynamic_lights", self, func(v: int) -> void:
		lamps.count = v)
	Settings.watch("gfx/light_cones", self, func(_v: bool) -> void: _apply_lamps())
	Settings.watch("gfx/reflections", self, func(_v: int) -> void: _build_probes())
	for k in ["shadows", "shadow_distance"]:
		Settings.watch("gfx/" + k, self, func(_v: Variant) -> void: _apply_shadows())
	for k in ["glow", "glow_strength", "fog_quality", "brightness", "contrast", "saturation", "tonemap"]:
		Settings.watch("gfx/" + k, self, func(_v: Variant) -> void: _apply_image())


## In the menu the match options are previewed live behind it. Matches call apply_environment themselves.
func _preview(_v: Variant = null) -> void:
	if Game.state in [Game.State.LOADING, Game.State.PLAYING, Game.State.RESULTS] and not preset.is_empty():
		return
	var tod: int = Settings.value("match/time_of_day")
	var w: int = Settings.value("match/weather")
	apply_environment(int(Game.arg("tod", str(tod if tod < 4 else 2))), int(Game.arg("weather", str(w if w < 4 else 1))),
			Settings.value("match/wind"))


func _apply_preset() -> void:
	var p := preset
	var w: Dictionary = p.w
	var s: Array = Presets.SKIES[p.sky]
	var c: Array = Presets.SKIES[w.cloud_sky]
	var turn: float = p.az / 360.0
	_sky_mat.set_shader_parameter("sky_clear", load(s[0]))
	_sky_mat.set_shader_parameter("sky_cloud", load(c[0]))
	_sky_mat.set_shader_parameter("rot", Vector4(s[1] - turn, c[1] - turn, 0, 0))
	_sky_mat.set_shader_parameter("cloud_mix", w.cloud_mix)
	_sky_mat.set_shader_parameter("tint_clear", p.tint)
	_sky_mat.set_shader_parameter("tint_cloud", p.cloud)
	_sky_mat.set_shader_parameter("saturation", Vector2(p.sat, p.cloud_sat))
	_sky_mat.set_shader_parameter("contrast", Vector2(p.con, 1.25))
	_sky_mat.set_shader_parameter("zenith", p.zenith)
	var haze := _haze()
	_sky_mat.set_shader_parameter("haze_color", Vector3(haze.r, haze.g, haze.b))
	_sky_mat.set_shader_parameter("haze", w.haze)
	_sky_mat.set_shader_parameter("glow_color", p.glow * (1.0 - w.haze) * (1.0 - w.cloud_mix * 0.6))
	_sky_mat.set_shader_parameter("ground_color", p.ground)
	var az := deg_to_rad(p.az)
	var el := deg_to_rad(p.el)
	var to_sun := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	_sky_mat.set_shader_parameter("light_dir", to_sun)
	_snow_mat.set_shader_parameter("sun_dir", to_sun)
	sun.basis = Basis.looking_at(-to_sun)
	sun.light_color = p.sun
	sun.light_energy = p.sun_e * w.sun
	sun.shadow_blur = w.blur
	env.ambient_light_energy = p.ambient * w.ambient
	snow.base_count = w.snow
	snow.fall = w.fall
	var flake: Color = p.flake
	snow.mat.set_shader_parameter("color", Vector3(flake.r, flake.g, flake.b))
	snow.refresh()
	snow.gust_mat.set_shader_parameter("color", Vector3(flake.r, flake.g, flake.b) * 0.8)
	deform.refill = w.refill
	_apply_image()
	_apply_shadows()
	_apply_lamps()
	_apply_powder()
	_rebake_probes()


func _haze() -> Color:
	var h: Color = preset.haze
	var l := h.get_luminance()
	return h.lerp(Color(l, l, l), 1.0 - preset.w.sat)


func _apply_image() -> void:
	if preset.is_empty():
		return
	var p := preset
	var w: Dictionary = p.w
	var tm: int = Settings.value("gfx/tonemap")
	env.tonemap_mode = [Environment.TONE_MAPPER_REINHARDT, Environment.TONE_MAPPER_FILMIC, Environment.TONE_MAPPER_AGX, Environment.TONE_MAPPER_ACES][tm]
	env.tonemap_white = [3.0, 4.0, 6.0, 6.0][tm]
	env.tonemap_agx_white = 6.0
	env.tonemap_agx_contrast = 1.25
	env.tonemap_exposure = p.exposure * [1.0, 1.05, 1.35, 1.0][tm] * Settings.value("gfx/brightness")
	env.adjustment_contrast = p.con_grade * Settings.value("gfx/contrast")
	env.adjustment_saturation = p.sat_grade * w.sat * Settings.value("gfx/saturation") * [1.0, 1.0, 1.12, 1.0][tm]
	env.glow_enabled = Settings.value("gfx/glow") and Settings.value("gfx/glow_strength") > 0.0
	env.glow_intensity = float(Settings.value("gfx/glow_strength")) * 0.9
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 0.95
	env.glow_hdr_scale = 1.5
	env.glow_hdr_luminance_cap = 4.0
	for i in 7:
		env.set_glow_level(i, [0.0, 0.5, 0.8, 0.8, 0.4, 0.0, 0.0][i])
	var fq: int = Settings.value("gfx/fog_quality")
	env.fog_enabled = fq > 0
	env.fog_light_color = _haze().linear_to_srgb()
	env.fog_light_energy = 1.0
	env.fog_density = w.fog
	env.fog_sun_scatter = 0.12 if time_of_day < 2 and weather < 2 else 0.0
	# negative density: the murk thickens with height, so roofs and towers dissolve into the snowfall
	env.fog_height = 9.0
	env.fog_height_density = -w.murk if fq > 1 else 0.0
	lamps.fx_mat.set_shader_parameter("fog", w.fog if fq > 0 else 0.0)


func _apply_shadows() -> void:
	var q: int = Settings.value("gfx/shadows")
	sun.shadow_enabled = q > 0 and sun.light_energy > 0.03
	sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_ORTHOGONAL,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][q]
	# a dim sky light only needs to ground nearby things: shadow casters are half the draw calls
	var far: float = Settings.value("gfx/shadow_distance")
	sun.directional_shadow_max_distance = lerpf(minf(far, 14.0), far, smoothstep(0.06, 0.35, sun.light_energy))
	sun.directional_shadow_split_1 = 0.25 if q == 3 else 0.08
	sun.directional_shadow_fade_start = 0.75
	RenderingServer.directional_shadow_atlas_set_size([256, 1024, 2048, 4096, 4096][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q])


func _apply_lamps() -> void:
	if preset.is_empty():
		return
	var w: Dictionary = preset.w
	var e: float = preset.lamps * LAMP_ENERGY
	lamps.set_energy(LAMP_COLOR.linear_to_srgb(), e)
	lamps.fx_mat.set_shader_parameter("color", Vector3(LAMP_COLOR.r, LAMP_COLOR.g, LAMP_COLOR.b))
	lamps.fx_mat.set_shader_parameter("shaft", w.shaft * preset.lamps if Settings.value("gfx/light_cones") else 0.0)
	lamps.fx_mat.set_shader_parameter("flakes", 0.0 if w.snow == 0 else 1.0)
	lamps.fx_mat.set_shader_parameter("halo", preset.lamps * lerpf(0.5, 1.0, w.glow_fog * 0.5))
	lamps.fx_mat.set_shader_parameter("halo_size", 0.45 + 0.22 * w.glow_fog)
	for i in range(_bound.size() - 1, -1, -1):
		var m := _bound[i].get_ref() as ShaderMaterial
		if m == null:
			_bound.remove_at(i)
		else:
			_push_lamps(m)


func _push_lamps(m: ShaderMaterial) -> void:
	var e: float = preset.lamps * LAMP_ENERGY if not preset.is_empty() else 0.0
	m.set_shader_parameter("lamp_color", Vector3(LAMP_COLOR.r, LAMP_COLOR.g, LAMP_COLOR.b) * e)
	m.set_shader_parameter("lamp_map", _lamp_tex)
	m.set_shader_parameter("lamp_rect", _lamp_rect)


func _on_lamp_map(tex: Texture2D, rect: Vector4) -> void:
	_lamp_tex = tex
	_lamp_rect = rect
	_apply_lamps()


func _apply_powder() -> void:
	if preset.is_empty():
		return
	var w: Dictionary = preset.w
	var k := clampf(wind_scale * 1.6, 0.0, 1.0)
	snow.base_curtains = int(w.curtains * k)
	snow.gust_mat.set_shader_parameter("strength", 0.42 * k)
	snow.refresh()
	_powder = w.spin * k * clampf(float(Settings.value("gfx/particles")) * 1.25, 0.0, 1.0)
	_update_snow_shader()


# ---- world ---------------------------------------------------------------------------------------

func _on_world() -> void:
	var w := Game.world
	deform.clear()
	_steps.clear()
	# the ground gets lamp light from the baked map, so keep the real lights off it
	var stack: Array[Node] = [w]
	var dense := false
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var gi := n as GeometryInstance3D
		if gi and _uses_snow(gi):
			gi.layers = Lamps.GROUND_LAYER
			var mi := gi as MeshInstance3D
			if mi and mi.mesh:
				var box := mi.mesh.get_aabb().size
				var verts: int = mi.mesh.surface_get_array_len(0) if mi.mesh is ArrayMesh else 0
				dense = dense or (verts > 0 and sqrt(box.x * box.z / verts) < 0.12)
	_snow_mat.set_shader_parameter("deform_vertex", 1.0 if dense else 0.0)
	var pos: PackedVector3Array = w.lamp_positions() if w.has_method("lamp_positions") else PackedVector3Array()
	var b: AABB = w.bounds() if w.has_method("bounds") else AABB()
	lamps.set_lamps(pos, b, ground_height)
	_build_probes()


func _uses_snow(gi: GeometryInstance3D) -> bool:
	if gi.material_override == _snow_mat:
		return true
	var mesh: Mesh = null
	if gi is MeshInstance3D:
		mesh = gi.mesh
		for i in gi.get_surface_override_material_count():
			if gi.get_surface_override_material(i) == _snow_mat:
				return true
	elif gi is MultiMeshInstance3D and gi.multimesh:
		mesh = gi.multimesh.mesh
	if mesh:
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i) == _snow_mat:
				return true
	return false


func ground_height(x: float, z: float) -> float:
	return Game.world.ground_height(x, z) if Game.world and Game.world.has_method("ground_height") else 0.0


# ---- reflection probes: a few, rendered once behind the loading fade --------------------------------

func _build_probes() -> void:
	for p in _probes:
		p.queue_free()
	_probes.clear()
	var q: int = Settings.value("gfx/reflections")
	if q == 0 or Game.world == null or not Game.world.has_method("spawn_points"):
		return
	var spots: Array = []
	for kind in ["hill", "menu", "player", "powerup"]:
		for x: Transform3D in Game.world.spawn_points(kind):
			var ok: bool = spots.size() < [0, 3, 6][q]
			for s: Vector3 in spots:
				ok = ok and s.distance_to(x.origin) > 28.0
			if ok:
				spots.append(x.origin)
	for s: Vector3 in spots:
		var p := ReflectionProbe.new()
		p.update_mode = ReflectionProbe.UPDATE_ONCE
		p.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		p.size = Vector3(44, 26, 44)
		p.blend_distance = 6.0
		p.max_distance = 60.0 if q == 1 else 160.0
		p.enable_shadows = q == 2
		p.mesh_lod_threshold = 4.0 if q == 1 else 1.0
		p.cull_mask = 0xFFFFF
		add_child(p)
		p.global_position = s + Vector3(0, 11.0, 0)
		p.origin_offset = Vector3(0, -8.6, 0)
		_probes.append(p)


func _rebake_probes() -> void:
	_probe_nudge = 0.01 - _probe_nudge
	for p in _probes:
		p.origin_offset.x = _probe_nudge  # any change re-renders an UPDATE_ONCE probe


# ---- marks in the snow ------------------------------------------------------------------------------

func _on_footstep(pid: int, pos: Vector3, strength: float) -> void:
	var st: Array = _steps.get(pid, [pos - Vector3(0, 0, 0.5), 1.0])
	var dir: Vector3 = pos - st[0]
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.08 else Vector3.FORWARD
	var side: float = -st[1]
	_steps[pid] = [pos, side]
	if Game.world and Game.world.has_method("is_snow") and not Game.world.is_snow(pos):
		return
	var right := Vector3(-dir.z, 0, dir.x)
	stamp_snow(pos + right * side * 0.09, 0.155, lerpf(0.055, 0.10, clampf(strength, 0.0, 1.0)), dir + right * side * 0.12)


func _on_impact(info: Dictionary) -> void:
	if info.get("surface", "") != "snow" or info.get("normal", Vector3.UP).y < 0.35:
		return
	var r: float = info.ball.get("radius", 0.05) if info.get("ball") is Dictionary else 0.05
	deform.stamp(info.pos, clampf(r * 2.0, 0.08, 0.6), clampf(r * 1.3, 0.04, 0.13), Vector3.ZERO, 0.7)


func _process(delta: float) -> void:
	if preset.is_empty():
		return
	var cams := camera_positions()
	var at: Vector3 = cams[0] if cams.size() else Vector3.ZERO
	var wind := wind_at(at, Net.time())
	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = 0.3
		_ground_y = ground_height(at.x, at.z)
	snow.step(delta, wind, _ground_y)
	if _powder > 0.0:
		_spin = fposmod(_spin + (1.2 + wind.length() * 0.8) * delta, 7560.0)
		var d := Vector2(cos(WIND_ANGLE), sin(WIND_ANGLE))
		_snow_mat.set_shader_parameter("spin", Vector4(d.x, d.y, _spin, _powder))
	if lamps.fx.visible and preset.w.snow > 0:
		_shaft_drift += Vector2(wind.length(), -preset.w.fall) * delta
		lamps.fx_mat.set_shader_parameter("drift", _shaft_drift)
