# Handoff, 2026-12-26: work stopped early to save tokens. NOT PLAYABLE YET.

Eight parallel agents were stopped mid-task. None delivered a final report; their code is unreviewed.
Read docs/ARCHITECTURE.md first: it is the contract between modules. The full agent prompts are in docs/BRIEFS.md.

## State (observed by booting the project)
- Load without a script error at boot: World, Atmosphere, Audio, Balls, Powerups, Match, UI, Net. Behaviour not verified by the integrator.
- Players: `player/players.tscn` and its manager script do not exist, so the module is stubbed. The parts do
  (vr_rig, flat_rig, avatar, shield, pouch, throw_estimator, pose_codec, comfort...).
- Snowmen: does not compile. `brain.gd`/`snowmen.gd` use `var x := <untyped>`; at least `dx`, `dz`, `d2` remain
  (change `:=` to `=`), more may surface. Every `tick`/`emerge`/`new` error at boot follows from this.
- A free-camera shot with UI skipped showed sky and snowfall but no city. Cause not investigated.
- Unused settings: `perf/mirror`, `net/send_rate` (both belong to Players). Used does not mean tested.
- UI agent's last note: the flat HUD layout collapses to zero size.
- Snowmen agent's last note: the King's ice plates look cartoonish; debris, manager and networking came next.
- Never run: the modes, LAN between two copies, couch play, full game in VR, performance, exports.

## Next steps
1. Fix the snowmen compile errors.  2. Write the Players manager + scene.  3. Find why the city is missing.
4. `tests/soak.sh` (all modes), `tests/check_settings.sh`, the `<module>/test/` scenes.
5. LAN with two copies, couch, VR, then performance against the budget, then exports.

## Tooling
- Godot 4.7.2: `~/.local/bin/godot`; export templates for Linux x64/arm64 and Windows x64 are installed.
- `tools/run.sh` needs the off-screen display, which is no longer running:
  `kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --width 1920 --height 1080 --socket wayland-swarm`
- `tools/monado.sh`, `tools/run.sh --vr` and the API path in ARCHITECTURE.md point into a temporary folder that a reboot may
  clear. Rebuild Monado from gitlab.freedesktop.org/monado/monado (needs Eigen + Vulkan-Headers) and update the paths;
  regenerate the API reference with `godot --headless --doctool <dir>`.
