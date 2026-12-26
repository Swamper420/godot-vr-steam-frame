extends Node3D
## Two couch players who are nothing but cameras.

class P extends Node:
	var kind := Defs.Kind.GAMEPAD
	var cam: Camera3D
	func camera() -> Camera3D: return cam

var cams: Array = []
var _p: Array[Node] = []


func local_players() -> Array[Node]:
	while _p.size() < cams.size():
		var p := P.new()
		p.cam = cams[_p.size()]
		add_child(p)
		_p.append(p)
	return _p
