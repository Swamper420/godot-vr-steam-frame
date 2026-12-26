class_name SnowmenShield
extends AnimatableBody3D
## Bin lid or car door on a shield bearer's arm: stops balls from the front until it is knocked away.

var agent: SnowmenAgent
var door := false
var index := 0
var xf := Transform3D()
var _swing := 0.0
var _swing_v := 0.0
var _shape: CollisionShape3D


func _init() -> void:
	sync_to_physics = false
	collision_layer = 0
	collision_mask = 0
	set_meta("surface", "metal")
	_shape = CollisionShape3D.new()
	_shape.shape = BoxShape3D.new()
	add_child(_shape)


func equip(a: SnowmenAgent, is_door: bool) -> void:
	agent = a
	door = is_door
	(_shape.shape as BoxShape3D).size = Vector3(0.98, 1.05, 0.07) if door else Vector3(0.66, 0.66, 0.07)
	_shape.position = Vector3(0, 0.0, 0)
	_shape.disabled = false
	collision_layer = Defs.L_SHIELD
	_swing = 0.0
	_swing_v = 0.0


func drop() -> void:
	agent = null
	collision_layer = 0
	_shape.disabled = true


## The arm carries it: raised in front when alert, hanging at the side otherwise.
func follow(a: SnowmenAgent) -> void:
	var h := a.hand_position(-1)
	var fwd := Vector3(-sin(a.yaw), 0.0, -cos(a.yaw))
	var side := Vector3(-cos(a.yaw), 0.0, sin(a.yaw))
	var out := (fwd * 0.86 + side * 0.25).normalized() if a.alert > 0.5 else (side * 0.9 + fwd * 0.3).normalized()
	_swing_v += (-120.0 * _swing - 9.0 * _swing_v) * 0.016
	_swing += _swing_v * 0.016
	var b := Basis.looking_at(out.rotated(Vector3.UP, _swing * 0.5), Vector3.UP) * Basis(Vector3.RIGHT, _swing)
	xf = Transform3D(b, h + out * 0.05)
	global_transform = xf


func on_ball_hit(hit: Dictionary) -> String:
	if agent == null:
		return "pass"
	var b: Dictionary = hit.ball
	if int(b.owner) == agent.id:
		return "pass"
	_swing_v += clampf(hit.speed * 0.12, 0.5, 3.0)
	if hit.get("local", false):
		agent.mgr.report_hit(agent.id, "shield", b.damage, hit.vel * 0.03, {id = b.id, owner = b.owner, team = b.team, type = b.type, radius = b.radius,
			damage = b.damage, pos = hit.pos})
	return "stop"
