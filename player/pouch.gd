extends Node3D
## Canvas bag on the belt. Snowballs you put in are really in there; reach in to take one.

const Kit := preload("res://player/kit.gd")
const REACH := 0.17
const SPOTS := [Vector3(0, 0.045, 0.045), Vector3(0.008, 0.05, -0.04), Vector3(-0.01, 0.085, 0.004), Vector3(0.012, 0.0, 0.0), Vector3(-0.012, 0.082, 0.062), Vector3(0.012, 0.09, -0.062)]

var player: Node
var _bag: MeshInstance3D
var _balls: MultiMeshInstance3D
var _shown := -1
var _side := 0


func _ready() -> void:
	_bag = Kit.gear_node("pouch", Color.WHITE); _bag.set_instance_shader_parameter("snow", 0.10); add_child(_bag)
	_balls = MultiMeshInstance3D.new(); var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Kit.mesh("ball_low" if ResourceLoader.exists("res://player/mesh/ball_low.res") else "ball"); mm.instance_count = SPOTS.size(); mm.visible_instance_count = 0
	for i in SPOTS.size():
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(Vector3(i * 1.3, i * 2.1, i)).scaled(Vector3.ONE * 0.044), SPOTS[i]))
	_balls.multimesh = mm; _balls.material_override = Kit.ball_mat(); _balls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_balls)
	Settings.watch("throw/pouch_side", self, func(v): _side = v)


func mouth() -> Vector3: return global_transform * Vector3(0, 0.07, 0)


func near(p: Vector3) -> bool:
	return visible and (p.distance_to(mouth()) < REACH or p.distance_to(global_position) < REACH * 0.9)


func update(_delta: float) -> void:
	var on: bool = not player.in_menu and player.alive and int(Settings.value("throw/pouch_size")) > 0
	if visible != on: visible = on
	if not on: return
	var hips: Transform3D = player.avatar.hips_xf
	var s := 1.0 if player.shield_hand == 0 else -1.0       # throwing side
	if _side == 1: s = -s
	var x: Transform3D
	if _side == 2: x = player.avatar.chest_xf * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, -0.12, -0.235))
	else: x = hips * Transform3D(Basis(Vector3.UP, 0.35 if s > 0 else PI - 0.35), Vector3(0.262 * s, -0.045, -0.055))
	global_transform = x
	var n: int = player.pouch_count()
	if n != _shown:
		_shown = n; _balls.multimesh.visible_instance_count = mini(n, SPOTS.size()); _balls.visible = n > 0
