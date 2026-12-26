# Handoff — Snowball Scuffle v1.0.0 (Complete)

The remaining integration items from the 2026-12-26 handoff have been finished and verified for the **v1.0.0** release.

## Completed
1. **Snowmen compile & asset fixes**: Fixed strict-typing parse errors in `snowmen/brain.gd` (`p`, `bold`) and `snowmen/fx.gd` (`p`), and added a procedural `TorusMesh` fallback for the missing `snowmen/models/wave_0.res` ground-slam ring mesh.
2. **Players module implemented**: Added `player/players.tscn` and `player/players.gd` implementing the full `Players` contract (local/remote player lifecycle, VR/desktop/gamepad/bot rigs, couch split-screen `SubViewport`s, `perf/mirror`, `net/send_rate` pose sync, replicated events, `hud_root`/`wrist_anchor`/`head_anchor`, aim-assist target queries, mouse capture). Also fixed strict-typing errors in `player/player.gd`, `player/vr_rig.gd`, `player/shield.gd`, and added a fallback in `player/pouch.gd` for the missing `player/mesh/ball_low.res`.
3. **Menu city & flat HUD sizing**: Updated `core/main.gd` to generate the deterministic menu city on entering `MENU` (when not `--autostart`ing) and place players at `spawn_points("menu")`. Updated `ui/hud/player_hud.gd` to defer initial `_fit()` and inherit parent size so the flat HUD never collapses to zero size, and fixed `player.rig.charge` -> `player.rig.charge()`.
4. **CI & Release pipelines**: Updated `.github/workflows/ci.yml` and `.github/workflows/release.yml` for Godot 4.7.2, all 3 presets (`Linux Desktop`, `Windows Desktop`, `Steam Frame (Linux ARM64)`), settings/unit checks, and `snowball-scuffle` artifact naming. Added `dist/` to `.gitignore`.
5. **Documentation**: Updated `README.md` for Snowball Scuffle v1.0.0.

## Verification (2026-12-26)
- `bash tests/check_settings.sh`: **exit 0** (`unused: 0`).
- `godot --headless --path . -s player/test/unit.gd`: **exit 0** (`UNIT OK` — throw estimator, still-hand drop, pose codec roundtrip, short packet rejection).
- Headless boot (`--headless --xr-mode off --audio-driver Dummy -- --fresh-settings --quit-after=5`): **exit 0**, 0 script/parse errors.
- 6-mode soak test (`T=15 bash tests/soak.sh --headless` with 3 bots): **0 script/parse errors across all 6 modes** (only Godot exit-time `resources still in use at exit` diagnostic remains).

## Remaining notes (non-blocking)
- Headless/off-screen GPU visual capture (needs `kwin_wayland` + `tools/monado.sh`), live two-machine LAN testing, couch hardware testing, and Steam Frame headset testing were not run in this environment.
- `snowmen/models/wave_0.res` and `player/mesh/ball_low.res` are absent and currently use procedural/existing-mesh fallbacks.
- Minor exit-time leaked ObjectDB/resource warnings occur on shutdown.
