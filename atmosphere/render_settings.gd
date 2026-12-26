extends Node
## Applies gfx/* and perf/* engine settings to every 3D viewport and runs the dynamic-resolution governor.

const HZ := [0.0, 72.0, 80.0, 90.0, 120.0, 144.0]
const STEP := 0.05

var dyn := 1.0                              # current dynamic-resolution factor
var gpu_ms := 0.0                           # smoothed, all 3D viewports
var cpu_ms := 0.0
var budget_ms := 11.1
var world_env: WorldEnvironment               # set by atmosphere.gd
var _flat_scale := 1.0
var _sharpen: CompositorEffect
var _compositor: Compositor
var _vps: Array[Viewport] = []
var _scan := 0.0
var _busy := 0.0
var _idle := 0.0
var _cool := 3.0
var _fov_pressure := 0.0
var _xr: OpenXRInterface
var _multiplier := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_xr = XRServer.find_interface("OpenXR") as OpenXRInterface
	if _xr:
		_xr.session_begun.connect(_apply_xr)
	for k in ["render_scale", "msaa", "upscaler", "fsr_sharpness", "textures", "anisotropy", "shadows"]:
		Settings.watch("gfx/" + k, self, func(_v: Variant) -> void: _apply_all())
	for k in ["refresh_rate", "foveation", "foveation_dynamic"]:
		Settings.watch("perf/" + k, self, func(_v: Variant) -> void: _apply_xr())
	for k in ["dynamic_res", "dynamic_min", "gpu_target"]:
		Settings.watch("perf/" + k, self, func(_v: Variant) -> void: _reset_dyn())
	if DisplayServer.get_name() != "headless":
		Settings.watch("perf/desktop_fps", self, func(v: int) -> void: Engine.max_fps = 0 if Game.xr_active else v)
		Settings.watch("perf/vsync", self, func(v: bool) -> void:
			if not Game.xr_active:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED))
		Settings.watch("perf/window_mode", self, _window_mode)


func _window_mode(m: int) -> void:
	var modes := [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	var now := DisplayServer.window_get_mode()
	if now == modes[m] or (m == 0 and now == DisplayServer.WINDOW_MODE_MAXIMIZED):
		return
	DisplayServer.window_set_mode(modes[m])


func viewports() -> Array[Viewport]:
	return _vps


func _rescan() -> void:
	var list: Array[Viewport] = [get_tree().root]
	for n in get_tree().get_nodes_in_group("game_viewports"):
		if n is Viewport and not n in list:
			list.append(n)
	for v in list:
		if not v in _vps:
			configure_viewport(v)
	_vps = list


func _apply_all() -> void:
	for v in _vps:
		if is_instance_valid(v):
			configure_viewport(v)
	_apply_xr()


func configure_viewport(vp: Viewport) -> void:
	var s: int = Settings.value("gfx/msaa")
	vp.msaa_3d = s as Viewport.MSAA
	vp.use_debanding = true
	vp.anisotropic_filtering_level = int(Settings.value("gfx/anisotropy")) as Viewport.AnisotropicFiltering
	vp.positional_shadow_atlas_size = 0     # lamps are shadowless by design
	vp.vrs_mode = Viewport.VRS_XR if vp.use_xr and int(Settings.value("perf/foveation")) > 0 else Viewport.VRS_DISABLED
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	_scale(vp)


## Total 3D scale. In a headset gfx/render_scale resizes the swapchain and only the dynamic part scales here.
func _scale(vp: Viewport) -> void:
	var rs: float = Settings.value("gfx/render_scale")
	var s := dyn if vp.use_xr else rs * dyn
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = s
	if not vp.use_xr:
		_flat_scale = s
	_update_sharpen()
	# sharper mips when rendering below native keep texture detail through the upscale
	var bias: float = [1.5, 0.6, 0.0][int(Settings.value("gfx/textures"))]
	vp.texture_mipmap_bias = bias + (log(s) / log(2.0) * 0.5 if s < 1.0 else 0.0)


func _update_sharpen() -> void:
	if world_env == null:
		return
	var amount: float = Settings.value("gfx/fsr_sharpness")
	if int(Settings.value("gfx/upscaler")) == 1 and _flat_scale < 0.999 and amount > 0.0:
		if _sharpen == null:
			_sharpen = load("res://atmosphere/sharpen.gd").new()
			_compositor = Compositor.new()
			_compositor.compositor_effects = [_sharpen]
		_sharpen.sharpness = amount
		if world_env.compositor != _compositor:
			world_env.compositor = _compositor
	elif world_env.compositor:
		world_env.compositor = null


func _apply_xr() -> void:
	if _xr == null or not _xr.is_initialized():
		return
	var rs: float = Settings.value("gfx/render_scale")
	if not is_equal_approx(rs, _multiplier):
		_multiplier = rs
		_xr.render_target_size_multiplier = rs
	var fov: int = Settings.value("perf/foveation")
	var fdyn: bool = Settings.value("perf/foveation_dynamic")
	_xr.foveation_level = fov
	_xr.foveation_dynamic = fdyn and fov > 0
	if fov > 0:
		_apply_vrs()
	for v in _vps:
		if is_instance_valid(v) and v.use_xr:
			v.vrs_mode = Viewport.VRS_XR if fov > 0 else Viewport.VRS_DISABLED
	var want: float = HZ[int(Settings.value("perf/refresh_rate"))]
	if want > 0.0:
		var best := 0.0
		for r in _xr.get_available_display_refresh_rates():
			if absf(r - want) < absf(best - want):
				best = r
		if best > 0.0:
			_xr.display_refresh_rate = best


## Desktop GPUs foveate through variable rate shading rather than the OpenXR extension.
func _apply_vrs() -> void:
	var fov: int = Settings.value("perf/foveation")
	if fov <= 0:
		return
	var k := lerpf(0.5, 1.0, _fov_pressure) if Settings.value("perf/foveation_dynamic") else 1.0
	_xr.vrs_min_radius = [40.0, 36.0, 28.0, 22.0][fov]
	_xr.vrs_strength = maxf([0.1, 0.45, 0.75, 1.1][fov] * k, 0.1)


func _reset_dyn() -> void:
	if not Settings.value("perf/dynamic_res") and dyn != 1.0:
		dyn = 1.0
		_rescale()
	dyn = maxf(dyn, Settings.value("perf/dynamic_min"))


func _rescale() -> void:
	for v in _vps:
		if is_instance_valid(v):
			_scale(v)


func refresh_hz() -> float:
	if Game.xr_active and _xr:
		var r := _xr.display_refresh_rate
		return r if r > 10.0 else 90.0
	var hz := DisplayServer.screen_get_refresh_rate() if DisplayServer.get_name() != "headless" else 60.0
	hz = clampf(hz, 30.0, 144.0)            # -1 when unknown
	return minf(hz, Engine.max_fps) if Engine.max_fps > 0 else hz


func _process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.5
		_rescan()
		budget_ms = 1000.0 / refresh_hz()
	var g := 0.0
	var c := RenderingServer.get_frame_setup_time_cpu()
	for v in _vps:
		if is_instance_valid(v):
			var rid := v.get_viewport_rid()
			g += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			c += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var k := 1.0 - exp(-delta * 8.0)
	gpu_ms = lerpf(gpu_ms, g, k)
	cpu_ms = lerpf(cpu_ms, c, k)
	if Settings.value("perf/dynamic_res"):
		govern(gpu_ms, delta)


## Quick to give up pixels, slow to take them back, never oscillating: raising needs enough headroom
## that the predicted cost after the step still fits.
func govern(gpu: float, delta: float) -> void:
	var target: float = budget_ms * Settings.value("perf/gpu_target")
	_cool = maxf(_cool - delta, 0.0)
	_busy = _busy + delta if gpu > target else 0.0
	var up := dyn + STEP
	_idle = _idle + delta if gpu * (up * up) / (dyn * dyn) < target * 0.90 else 0.0
	if int(Settings.value("perf/foveation")) > 0 and Settings.value("perf/foveation_dynamic"):
		var fp := move_toward(_fov_pressure, 1.0 if gpu > target * 0.92 else 0.0, delta * 0.25)
		if absf(fp - _fov_pressure) > 0.0:
			var q := roundf(fp * 2.0) != roundf(_fov_pressure * 2.0)
			_fov_pressure = fp
			if q and _xr and _xr.is_initialized():
				_apply_vrs()
	if _cool > 0.0:
		return
	var lo: float = Settings.value("perf/dynamic_min")
	if _busy > 0.35 and dyn > lo + 0.001:
		var ideal := dyn * sqrt(target / maxf(gpu, 0.01))
		dyn = maxf(snappedf(clampf(ideal, dyn - 0.15, dyn - STEP), STEP), lo)
		_cool = 0.8
		_busy = 0.0
		_rescale()
	elif _idle > 3.0 and dyn < 0.999:
		dyn = minf(snappedf(up, STEP), 1.0)
		_cool = 1.5
		_idle = 0.0
		_rescale()


func stats() -> Dictionary:
	var vp: Viewport = _vps[0] if _vps.size() else get_tree().root
	for v in _vps:
		if is_instance_valid(v) and v.use_xr:
			vp = v
	var size := Vector2(vp.get_visible_rect().size)
	if vp.use_xr and _xr:
		size = _xr.get_render_target_size()
	size *= vp.scaling_3d_scale
	return {gpu = gpu_ms, cpu = cpu_ms, budget = budget_ms,
		res = "%d x %d%s   scale %d%%%s" % [size.x, size.y, " per eye" if vp.use_xr else "", roundi(vp.scaling_3d_scale * 100.0),
			"   %.0f Hz" % refresh_hz() if vp.use_xr else ""]}
