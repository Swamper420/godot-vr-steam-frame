extends Node3D

## OpenXR bootstrapper targeting Windows PCVR (x86_64) and Steam Frame (Linux ARM64).
## Configures Variable Rate Shading (VRS_XR), dynamic/eye-tracked foveated rendering,
## headset refresh-rate physics sync, and a desktop fallback when no HMD is attached.

@onready var status_label: Label3D = $StatusLabel
@onready var demo_cube: MeshInstance3D = $DemoCube
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController

var xr_interface: OpenXRInterface
var _foveation_level: int = 3
var _foveation_dynamic: bool = true
var _hud_timer: float = 0.0


func _ready() -> void:
	_init_openxr()
	if right_controller:
		right_controller.button_pressed.connect(_on_right_button_pressed)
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

	# Disable VSync on the desktop mirror window so the HMD controls frame pacing.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	var vp := get_viewport()
	vp.use_xr = true
	vp.vrs_mode = Viewport.VRS_XR

	if xr_interface:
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
	var hz := xr_interface.display_refresh_rate
	if hz > 0.0:
		Engine.physics_ticks_per_second = int(round(hz))


func _on_right_button_pressed(button_name: String) -> void:
	# Allow cycling foveation level (0..3) at runtime with the A/X button for profiling.
	if button_name == "ax_button" and xr_interface and xr_interface.is_foveation_supported():
		_foveation_level = (_foveation_level + 1) % 4
		xr_interface.foveation_level = _foveation_level
		_update_status_hud()


func _process(delta: float) -> void:
	if demo_cube:
		demo_cube.rotate_y(delta * 0.7)
		demo_cube.rotate_x(delta * 0.35)

	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_update_status_hud()


func _update_status_hud() -> void:
	if status_label == null:
		return
	var fps := Engine.get_frames_per_second()
	var platform_str := "%s (%s)" % [OS.get_name(), Engine.get_architecture_name()]
	var xr_str := "Desktop Preview (No OpenXR Runtime)"
	var fov_str := "N/A"
	if xr_interface and xr_interface.is_initialized():
		xr_str = "OpenXR Active @ %.0f Hz" % max(xr_interface.display_refresh_rate, 0.0)
		if xr_interface.is_foveation_supported():
			fov_str = "Level %d (%s)" % [
				xr_interface.foveation_level,
				"Dynamic" if xr_interface.foveation_dynamic else "Fixed",
			]
		else:
			fov_str = "Not supported by runtime"

	status_label.text = (
		"Steam Frame VR Starter\n"
		+ "%s | %d FPS\n" % [platform_str, fps]
		+ "%s\n" % xr_str
		+ "Foveation: %s" % fov_str
	)
