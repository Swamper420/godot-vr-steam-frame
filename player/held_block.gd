extends AnimatableBody3D
## Collider of a snowball held in the hand: stops one incoming ball, both burst.
var player: Node
var hand := 0


func on_ball_hit(hit: Dictionary) -> String:
	if hit.ball.owner == player.pid or not player.is_local or player.held_type[hand] < 0:
		return "pass"
	player.held_type[hand] = -1
	player.haptic(hand, 0.9, 0.09)
	if Game.balls and Game.balls.has_method("burst"): Game.balls.burst(global_position, -hit.vel.normalized(), 0.06)
	var info := {pid = player.pid, ball = hit.ball, pos = hit.pos, normal = hit.normal, speed = hit.speed, deflected = false}
	Events.shield_blocked.emit(info)
	player.players.broadcast("blocked", info)
	return "stop"
