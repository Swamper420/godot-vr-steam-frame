class_name SnowmenTarget
extends RefCounted
## Cached view of something snowmen may fight: a player, or a snowman of another team. Refreshed by the manager.

var id := 0
var node: Object
var is_player := false
var valid := false
var team := 0
var head := Vector3.ZERO
var chest := Vector3.ZERO
var feet := Vector3.ZERO
var vel := Vector3.ZERO
var look := Vector3.FORWARD


## Within a cone around where it looks (cos of half angle).
func sees(p: Vector3, c: float) -> bool:
	return look.dot((p - head).normalized()) > c
