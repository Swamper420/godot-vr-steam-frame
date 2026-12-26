extends StaticBody3D

var board: Node3D
var index := 0


func on_ball_hit(hit: Dictionary) -> String:
	board.ball_hit(index, hit)
	return "stop"
