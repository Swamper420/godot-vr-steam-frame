extends StaticBody3D

var fort: Node3D


func on_ball_hit(hit: Dictionary) -> String:
	fort.ball_hit(hit)
	return "stop"
