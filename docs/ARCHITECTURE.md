# Snowball Scuffle: architecture and module contract

Realistic VR snowball fighting in a snowed-in city. Godot 4.7.2, **Mobile renderer (Vulkan)**, Jolt,
GDScript. Plays in VR (OpenXR), flat desktop (mouse/keyboard or gamepad), couch split-screen, and over LAN.
Every kind of player shares one simulation.

## Modules (one directory each, one owner each)

| Node (`/root/Main/…`) | `Game.…` | Dir | Owns |
|---|---|---|---|
| World | `world` | `world/` + `assets/` | City generation, materials for buildings/props, collision, navigation, spawn points |
| Atmosphere | `atmosphere` | `atmosphere/` | Sky, sun/moon, lamps' light, fog, snowfall, snow ground shader + deformation, post, **all `gfx/*` + `perf/*` settings**, dynamic res, foveation, perf overlay |
| Audio | `audio` | `audio/` | Every sound, music, reverb, captions |
| Balls | `balls` | `combat/` | Snowball simulation, hits, splats, bursts, trails, trajectory preview |
| Snowmen | `snowmen` | `snowmen/` | AI, models, destruction, boss |
| Players | `players` | `player/` | VR rig, desktop/gamepad controllers, hands, scooping, shield, pouch, comfort, haptics, avatars, couch viewports |
| Powerups | `powerups` | `powerups/` | Pickups, effects, forts |
| Match | `match_ctl` | `match/` | Modes, rules, waves, scoring, match flow, bots for testing |
| UI | `ui` | `ui/` | Menus, settings page, lobby, VR pointer, HUD, wrist watch, scoreboard |
| (autoload) | `Net` | `net/` | LAN hosting/joining/discovery, roster, clock, player pose sync transport |

Core (`core/`: Defs, Settings, settings_schema, Events, Game, main, dev_harness) belongs to the integrator.
Do not edit files outside your directory. If you need a contract change, work around it and report it.
Access other modules only via `Game.<module>` duck-typed, guarded with `has_method()` where the other
module may still be a stub (`Node3D` with no script). Never `preload` another module's files.
Do not use the `class_name` of another module; prefix your own class_names with your module name.

## Authority model
* Offline == host with no peers. Same code path always; `Net.is_host()` is true offline.
* **Player pose, health, effects, shield**: owned by the machine the player sits at, broadcast to others.
* **Snowballs**: launched by the owner's machine, replicated as one launch event, then simulated
  analytically and identically everywhere (ballistic + drag + wind; no per-frame sync).
* **Hit on a player or shield**: decided by the *defender's* machine (VR-fair: what you blocked is blocked).
* **Hit on a snowman**: decided by the *thrower's* machine, reported to host. Balls thrown by snowmen are launched by host.
* **Snowmen, powerups, score, match flow**: host.
* RPCs live on the module nodes, whose paths are identical on every peer. Events are local presentation only.

## APIs (implement exactly; you may add more)

```gdscript
# Net (autoload)
signal roster_changed; signal connected; signal disconnected(reason); signal games_found(list)
var roster: Dictionary   # pid -> {pid, peer, slot, name, color, hat, team, kind(Defs.Kind), ready, ping}
is_host() / is_online() -> bool;  my_peer() -> int;  local_pids() -> Array[int];  time() -> float  # shared clock, s
host() -> Error;  join(address, port) -> Error;  leave();  start_search();  stop_search()
set_local_slots(slots: Array[Dictionary])   # [{kind, device, name, color, hat}] called by Players/UI
set_team(pid, team);  set_ready(pid, ready);  local_addresses() -> Array[String];  stats() -> Dictionary
send_pose(pid, PackedByteArray)  -> unreliable to others;  signal pose_received(pid, bytes, t)

# World
signal generated
generate(cfg: Dictionary) -> void   # awaitable; cfg.seed, cfg.city_size (0..2). Deterministic. Old city freed.
is_generated() -> bool;  bounds() -> AABB;  ground_height(x, z) -> float  # snow surface
is_snow(pos) -> bool                # can be scooped here
spawn_points(kind: String) -> Array[Transform3D]   # "player","red","blue","snowman","powerup","hill","menu","boss"
nav_path(from, to) -> PackedVector3Array;  random_street_point(near := Vector3.INF, radius := 0.0) -> Vector3
surface_at(collider: Object, pos: Vector3) -> String   # Events.ball_impact surface names
lamp_positions() -> PackedVector3Array             # street lamps, for Atmosphere's light pool and cones
enclosure(pos) -> float                            # 0 open square .. 1 tight alley, for reverb
minimap() -> Texture2D                             # top-down

# Atmosphere
apply_environment(time_of_day: int, weather: int, wind: float) -> void
wind_at(pos, t) -> Vector3;  stamp_snow(pos, radius, depth, dir := Vector3.ZERO)
snow_material() -> Material   # shared ground snow material World puts on terrain
flash_light(pos, color, energy, duration)   # pooled; respects access/reduce_flashes
quality_scale(key) ...

# Balls
throw_ball(p: Dictionary) -> int   # p: {owner, team, pos, vel, type := NORMAL, radius?, damage?, spin?, target?}; call on owner's machine
deflect(ball_id, pos, vel, new_owner, new_team)
predict(pos, vel, type, steps, dt) -> PackedVector3Array
solve_launch(from, to, speed, type := 0, high := false) -> Vector3   # initial velocity, wind + drag aware; ZERO if unreachable
active_near(pos, radius) -> Array[Dictionary]   # {id, owner, team, pos, vel, type}
burst(pos, normal, size, color := Color.WHITE)   # cosmetic snow burst
splat(pos, normal, size, collider)               # cosmetic decal
clear()
# Any collider with method on_ball_hit(hit) receives it. If the collider itself lacks it, meta "hit_owner" (Node) is tried.
# hit: {ball: {id, owner, team, type, radius, damage}, pos, normal, vel, speed, collider, zone, local: bool}
#   zone = collider.get_meta("zone", ""); local = this machine owns the thrower
# on_ball_hit returns "stop" (default), "pass" (ball ignores it) or "handled" (ball already deflected, no burst)

# Players
all() / local_players() -> Array[Node];  get_player(pid) -> Node
nearest(pos, alive_only := true) -> Node;  spawn_all();  respawn(pid, xform);  vr_player() -> Node
# Player node (local or remote proxy):
var pid, team, kind, is_local, display_name, color, health, alive: bool, velocity: Vector3
head_position() / chest_position() / feet_position() -> Vector3;  look_dir() -> Vector3;  camera() -> Camera3D (local only)
hand_transform(i) -> Transform3D   # 0 left, 1 right
apply_damage(amount, source_id, info := {})   # only acts when is_local; replicates
heal(amount);  add_effect(power: int, duration: float);  has_effect(power) -> bool;  effects() -> Dictionary  # power -> seconds left
set_frozen(bool)   # movement lock during countdown
give_balls(type, n);  ball_type() -> int  # special ammo
pouch_count() -> int;  shield_health() -> float  # 0..1
haptic(hand, strength 0..1, seconds)

# Snowmen
spawn(kind, pos, opts := {}) -> int;  clear();  alive_count(team_filter := -1) -> int;  get_snowman(id) -> Node
positions() -> Array[Dictionary]  # {id, kind, pos, health, team}
report_hit(id, zone, damage, impulse: Vector3, ball: Dictionary)   # call anywhere; routes to host
set_difficulty(d: int)

# Powerups
start(cfg) / stop();  active() -> Array[Dictionary]  # {uid, power, pos}
info(power) -> {name, description, icon: Texture2D, color, duration};  use_held(pid)   # "use powerup" button
held(pid) -> int  # -1 none

# Match
host_start(cfg: Dictionary)   # host only. Missing keys are filled from match/* settings
var cfg: Dictionary (mode, seed, difficulty, ...);  phase() -> String;  time_left() -> float
scores() -> Array[Dictionary]  # sorted {pid, name, color, team, score, kos, deaths, blocks, thrown, hits, best_throw}
team_scores() -> Dictionary;  wave() -> int;  lives(pid) -> int
abort_to_menu();  rematch();  can_hurt(attacker_id, attacker_team, victim_pid) -> bool
speed_limit() -> float

# UI
open_menu(page := "main");  close();  is_open() -> bool

# Audio
play(sound: StringName, pos: Vector3, volume_db := 0.0, pitch := 1.0);  play_ui(sound: StringName)
```

`Game.state`: MENU → (LOBBY) → LOADING → PLAYING → RESULTS → MENU. **Match** drives it from host_start on; UI drives MENU/LOBBY.
MENU state: World generates a city from a fixed menu seed, players stand at `spawn_points("menu")`, and the menu floats
in front of them. Settings must be live: use `Settings.watch(key, self, cb)`. You must consume every setting assigned to you.

## Performance budget (hard requirement)
Target: 90 Hz stereo on a standalone-class GPU, and a playable frame on the dev machine (Vega 7 iGPU).
Whole frame, stereo, Medium preset: **≤ 220 draw calls, ≤ 450k triangles, ≤ 3 ms total GDScript on the main thread, 0 per-frame allocations of nodes/materials**.
* Pool everything. MultiMesh or RenderingServer for repeated things. Never `instantiate()`/`queue_free()` per shot.
* No `hint_screen_texture`/`hint_depth_texture`/`SCREEN_TEXTURE` in gameplay shaders (breaks tile GPU passes). No full-screen
  quads besides vignette/visor (and hide those when idle). Alpha-blended area small. No SSAO/SSR/SDFGI/volumetric fog (not on Mobile).
* One shadowed directional light. Omni/spot lights are pooled and shadowless.
* All shaders must work with **multiview** (use VIEW_MATRIX / INV_VIEW_MATRIX / EYE_OFFSET correctly; billboards must not roll with the head).
* Warm up shaders/particles during LOADING so the first throw does not hitch.
* Stagger AI and scans; use `PhysicsServer3D`/direct space state with reused query objects.

## Visual direction
A real European old-town district the evening after a huge snowfall. Default is **blue hour**: cobalt sky, warm
sodium/tungsten lamps and lit windows, soft drifts against walls, snow on every ledge, crisp footprints, breath in the air.
Photoreal materials (CC0 scans), not cartoon or low-poly. Snow must read as snow: soft wrap/subsurface tint, blue
shadows, fine sparkle, rounded deposits. Snowmen are believable lumpy packed snow with twigs, coal, real carrots, that are
unsettling when they move.

## Testing (off-screen: never open windows on the user's desktop)
* `tools/import.sh` after adding assets or class_names (locked, safe concurrently).
* `tools/run.sh [--headless|--vr] [--scene res://your/test.tscn] [--size 1280x720] -- [args]` with `T=seconds` env as timeout.
* Args: `--shot=/abs.png --shot-after=5 --cam=x,y,z,yaw,pitch`, `--bench=6`, `--quit-after=s`, `--autostart=<Defs.Mode>`,
  `--seed= --tod=0..3 --weather=0..3`, `--skip=ui,snowmen` (stub modules), `--set=gfx/msaa:2;audio/master:0`.
* **Look at your screenshots** with the Read tool, critique them hard, and iterate.
* Put test scenes/scripts in `<module>/test/`. `tests/` is for the integrator.
* API reference for exactly this engine version: `/tmp/claude-1000/-home-terry/8c37b5d4-d47d-44b3-b2d1-af593cd79bfb/scratchpad/api/doc/classes/*.xml` — grep it instead of guessing.
* The machine is shared by several agents (8 threads, weak iGPU, 14 GB): run one game instance at a time (two for net tests), keep runs short,
  and never kill processes you did not start. GPU timings are noisy while others run; draw calls/prims are not.
