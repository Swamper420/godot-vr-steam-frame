# Snowball Scuffle

Realistic VR snowball fighting in a snowed-in European old-town district, built with [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (**Mobile renderer / Vulkan**, **Jolt Physics**), [Godot XR Tools 4.5.1](https://github.com/GodotVR/godot-xr-tools), and the [Godot OpenXR Vendors plugin 5.1.0](https://github.com/GodotVR/godot_openxr_vendors).

Play solo or multiplayer across **VR (OpenXR)**, **desktop (mouse/keyboard or gamepad)**, **couch split-screen** (up to 4 flat players sharing one screen), and **LAN** (up to 12 players by default ceiling, 8 default limit). Every player type shares one simulation and deterministic city generation.

## Features

### Game Modes

| Mode | Description |
| --- | --- |
| **Survival** | Fight escalating waves of snowmen with configurable lives; the Snow King arrives every fifth wave (when bosses are enabled). |
| **Free-for-All** | Every player for themselves against rivals (and optional snowmen). |
| **Team Battle** | Red vs. Blue team matches with optional friendly fire and colorblind-friendly palettes. |
| **King of the Hill** | Fight to hold the active hill zone in the city. |
| **Boss Rush** | Take on boss encounters directly. |
| **Sandbox** | Open practice in the snowed-in city with full environment and match customization. |

All modes support configurable difficulty (*Snow angel*, *Normal*, *Hard*, *Blizzard*, *Absolute zero*), city size (*Cosy*, *Standard*, *Sprawling*), city seed, time of day (*Day*, *Golden hour*, *Blue hour*, *Night*), weather (*Clear*, *Light snow*, *Heavy snow*, *Blizzard*), and wind strength.

### Snowmen Archetypes

| Archetype | Behavior |
| --- | --- |
| **Grunt** | Standard lumpy-snow fighter with balanced speed, health, and throws. |
| **Pitcher** | Faster, quicker wind-up, rapid throws, and agile dodging. |
| **Brute** | Heavy, high-health powerhouse that hurls giant boulders. |
| **Sniper** | Long-range marksman firing fast iceballs from across the district. |
| **Bomber** | Lobs explosive blizzard bombs with splash damage. |
| **Shieldbearer** | Advances behind a destructible shield (`160` HP). |
| **King** | Boss enemy with six breakable ice armor plates and burst throws. |

### Powerups

Pickups spawn across the city during matches (instant effects activate on pickup; held items are triggered with the **Use powerup** button):

- **Hot cocoa** — Restores 60 health.
- **Snowball press** — Every scoop is a perfect snowball for 20 s.
- **Iceballs** (8) — Hard, fast, high-damage throws.
- **Boulders** (3) — Giant head-sized snowballs.
- **Cluster balls** (5) — Split into multiple projectiles mid-flight.
- **Seekers** (5) — Bend toward the target you aim at.
- **Blizzard bombs** (2) — Explosive bursts flattening everything within 3 m.
- **Slushballs** (6) — Wet throws that slow targets and smear their view.
- **Mirror shield** *(held)* — Reflects everything you block for 12 s.
- **Snow fort** *(held)* — Raises a throw-through snow wall in front of you.
- **Speed skates** — 33% faster movement for 20 s, with slower stopping.
- **Stopped watch** *(held)* — Slows time for 6 s (online, slows only opponents).
- **Double points** — Doubles all score earned for 25 s.
- **Snowman kit** *(held)* — Builds an allied snowman that fights for you.

### Shield Deflection

Every player carries a shield (choose from *Trash-can lid*, *Wooden round shield*, *Sled*, or *Ice shield*; strapped to forearm, held in hand, or grabbed from back in VR). Blocking is **defender-authoritative**, so shots you block on your headset or screen always count as blocked.

Swinging your shield into an incoming snowball at speed (**≥ 1.3 m/s**) deflects it back at attackers when `Shield deflection` is enabled in match rules. Shields can be set to *Unbreakable*, *Cracks and recovers* (default), or *Breaks for good*.

## Controls

All bindings, sensitivities, dominant hand, and comfort options are configurable in-game under **Controls**, **VR Comfort**, and **Throwing & Shield**.

### VR (OpenXR)

| Action | Default |
| --- | --- |
| Move | Left stick (configurable movement hand; Smooth, Teleport, Arm swing, or Room-scale only) |
| Turn | Right stick (Snap at 30° default, Smooth, or Off) |
| Scoop / hold snowball | **Grip** or **Trigger** at snowdrifts or ground snow (configurable) |
| Pack & throw | Squeeze to pack (configurable: *Instant*, *Squeeze to pack*, *Two-handed*), swing arm and release |
| Pouch | Drop into or grab from the hip/chest pouch (default size: 6 snowballs) |
| Shield | Strapped to off-hand forearm by default (or held / grabbed from back) |
| Jump | A / X button on turn hand |
| Crouch | B / Y button on turn hand |
| Use powerup | A / X button on move hand |
| Menu | Menu button (either hand) |

### Mouse & Keyboard

| Action | Default |
| --- | --- |
| Move | `W` `A` `S` `D` |
| Look | Mouse |
| Jump | `Space` |
| Crouch | `Ctrl` |
| Sprint | `Shift` |
| Throw (hold to charge) | Left Mouse Button (`mouse:1`) |
| Raise shield | Right Mouse Button (`mouse:2`) |
| Scoop snow | `E` |
| Use powerup | `Q` |
| Scoreboard | `Tab` |

### Gamepad

| Action | Default |
| --- | --- |
| Move / Sprint | Left stick / Click Left stick |
| Look | Right stick (with configurable aim assist) |
| Jump | `A` (South button) |
| Crouch (toggle) | `B` (East button) |
| Throw (hold to charge) | Right Trigger (`RT`) |
| Raise shield | Left Trigger (`LT`) |
| Scoop snow | `X` (West button) |
| Use powerup | `Y` (North button) |

## Requirements

- [Godot 4.7.2 (stable)](https://godotengine.org/download/archive/4.7.2-stable/) editor + **export templates for 4.7.2**
- A **Vulkan-capable GPU** (uses the Mobile renderer — works on desktop GPUs and standalone headsets)
- **Optional:** An OpenXR runtime for VR play (SteamVR on Windows/Linux, Monado, or the Steam Frame runtime). Without one, the game launches normally on desktop.

Both XR addons are vendored in `addons/`, so a plain `git clone` is enough — no asset-library installs required.

## Building & Running from Source

Open the project once in the Godot editor to import resources (or run `tools/import.sh`):

```bash
godot --editor
```

Press **Play (`F5`)** in the editor, or run directly from the command line:

```bash
godot
```

Headless sanity check (no window or GPU):

```bash
godot --headless --quit-after 120
```

Development runs off-screen via `tools/run.sh` (see script header for `--headless`, `--vr`, `--scene`, `--size`, and pass-through args).

### Export Presets

All three presets in `export_presets.cfg` embed the PCK into the executable (`binary_format/embed_pck=true`).

| Preset | Target | Output Path |
| --- | --- | --- |
| `Linux Desktop` | Linux x86_64 | `builds/linux-x64/SnowballScuffle.x86_64` |
| `Windows Desktop` | Windows x86_64 | `builds/windows-x64/SnowballScuffle.exe` |
| `Steam Frame (Linux ARM64)` | Native Linux ARM64 for Valve's [Steam Frame](https://partner.steamgames.com/doc/steamhardware/steamframe) | `builds/steam-frame-arm64/SnowballScuffle.arm64` |

Export from **Project > Export...** or headless:

```bash
godot --headless --export-release "Linux Desktop"
godot --headless --export-release "Windows Desktop"
godot --headless --export-release "Steam Frame (Linux ARM64)"
```

## Steam Frame Notes

Per Valve's [Godot on Steam Frame guide](https://partner.steamgames.com/doc/steamhardware/steamframe/engines/godot):

- Steam Frame runs SteamOS on ARM64 (Snapdragon 8 Gen 3) and supports native ARM64 binaries, Windows/Linux titles through FEX/Proton, and Android APKs via Lepton. The native ARM64 preset here avoids emulation overhead.
- The stock `openxr_action_map.tres` (from XR Tools) binds the Oculus Touch, Valve Index, HTC Vive, and KHR Simple interaction profiles. Steam Frame is compatible with the **Oculus Touch** profile, so controllers work out of the box. Godot 4.6+ also ships a dedicated Steam Frame Controller profile if you want native bindings later.
- Deploy to a dev-kit headset with the [Steam DevKit Tool](https://partner.steamgames.com/doc/steamframe/loadgames) or adb (Lepton) — see Valve's docs.
- The vendors plugin ships `linux/arm64` binaries (`.bin/linux/*/arm64`), kept in this repo, so ARM64 exports load the vendor extensions.
- Android (APK via Lepton) is also possible with this project — add an Android preset with `XR mode: OpenXR` per Valve's guide.

## Foveated Rendering

- `xr/openxr/foveation_level = 3` and `xr/openxr/foveation_dynamic = true` in `project.godot` (also adjustable live under **Performance** settings).
- `rendering/vrs/mode = 2` (`XR`) — the Mobile (Vulkan) renderer generates the VRS density map for foveated rendering on OpenXR runtimes that support it (Steam Frame does).
- The OpenXR Vendors plugin (5.1.0) enables vendor foveation extensions on runtimes that expose them.
- Eye-tracked foveation on Steam Frame uses the OpenXR eye-gaze interaction extension — enable under **Project Settings > OpenXR > Extensions** if desired.

## Repository Layout

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the full module contract, networking authority model, and performance budget.

```text
project.godot               engine config (Mobile Vulkan, Jolt, OpenXR, foveation, VRS, layers)
openxr_action_map.tres      XR controller bindings (from XR Tools)
export_presets.cfg          Linux x64 / Windows x64 / Steam Frame (Linux ARM64) presets
LICENSE                     MIT License
core/                       autoloads & core loop (Defs, Settings, settings_schema, Events, Game, main)
world/                      deterministic old-town city generation, props, collision, navigation, spawns
atmosphere/                 sky, lighting, snowfall, snow ground deformation, post, gfx/perf settings
audio/                      SFX, ambience, adaptive music, street reverb, sound captions
combat/                     analytic snowball simulation, hits, splats, bursts, trails, trajectory arc
snowmen/                    snowman archetypes, AI, destruction, debris, shieldbearer & Snow King boss
player/                     VR rig, desktop/gamepad controllers, hands, scooping, shield, pouch, split-screen
powerups/                   pickup spawning, held/active effects, snow forts, icons
match/                      game modes, wave director, rules, scoring, match flow, bots
ui/                         menus, settings UI, lobby, VR pointer, HUD, wrist watch, scoreboard
net/                        LAN hosting/joining/discovery, roster, shared clock, pose sync
assets/                     textures, props, and asset pipeline scripts
docs/                       architecture contract and handoff docs
tests/                      automated checks (settings coverage, soak tests)
tools/                      helper scripts (import.sh, run.sh, monado.sh)
addons/
  godot-xr-tools/           vendored XR Tools 4.5.1 (MIT)
  godotopenxrvendors/       vendored OpenXR Vendors 5.1.0 (linux/windows binaries kept)
```

## Licenses

- Project code and original assets — [MIT License](LICENSE).
- `addons/godot-xr-tools` — MIT (see its `LICENSE`).
- `addons/godotopenxrvendors` — see the `LICENSE` files inside (`meta`, `pico`, `khronos`, ... directories).
- `ui/fonts` — Federant and Atkinson Hyperlegible Next under the SIL Open Font License 1.1 (see [ui/CREDITS.md](ui/CREDITS.md)).
