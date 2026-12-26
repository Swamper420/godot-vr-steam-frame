extends Node
## Autoload "Events": local signal bus. Emitted on every machine that observes the event;
## purely for presentation (audio, HUD, haptics, stats). Never use it to replicate state.

# combat
signal ball_thrown(ball: Dictionary)                      # {id, owner, team, pos, vel, radius, type}
signal ball_impact(info: Dictionary)                      # {ball, pos, normal, surface: "snow|brick|metal|glass|wood|shield|player|snowman|ice", speed}
signal shield_blocked(info: Dictionary)                   # {pid, ball, pos, normal, speed, deflected: bool}
signal player_damaged(info: Dictionary)                   # {pid, amount, source, pos, dir, health, headshot}
signal player_ko(pid: int, killer: int)
signal player_respawned(pid: int)
signal snowball_scooped(pid: int, hand: int, pos: Vector3)
signal snowball_packed(pid: int, hand: int, quality: float)
signal footstep(pid: int, pos: Vector3, strength: float)
# snowmen
signal snowman_spawned(id: int, kind: int, pos: Vector3)
signal snowman_hit(info: Dictionary)                      # {id, kind, zone: "head|torso|base|arm", amount, health, pos, source}
signal snowman_died(info: Dictionary)                     # {id, kind, pos, killer}
signal snowman_windup(id: int, pos: Vector3)
signal snowman_taunt(id: int, pos: Vector3)
# powerups
signal powerup_spawned(uid: int, power: int, pos: Vector3)
signal powerup_collected(pid: int, power: int, pos: Vector3)
signal powerup_expired(pid: int, power: int)
# match
signal match_state(state: String, info: Dictionary)       # "loading|countdown|playing|intermission|results"
signal wave_started(wave: int, count: int)
signal wave_cleared(wave: int)
signal score_changed(pid: int, score: int, reason: String)
signal announce(text: String, priority: int)
# ui
signal ui_sound(kind: String)                             # "hover|click|back|slider|toggle|error|open|close"
signal toast(text: String)
