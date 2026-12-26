> **Branch `full-game`: unfinished, not playable yet.** See [docs/HANDOFF.md](docs/HANDOFF.md). The text below describes the proof of concept on `main`.

# Snowball Scuffle

A VR snowball-fight proof of concept built with [Godot 4.7](https://godotengine.org) (stable 4.7.2), [Godot XR Tools 4.5.1](https://github.com/GodotVR/godot-xr-tools) and the [Godot OpenXR Vendors plugin 5.1.0](https://github.com/GodotVR/godot_openxr_vendors).

Grab snowballs from the mounds, stash spares in the hip bag, hurl them at the snowman, and block incoming fire with the trash lid, your physics hands, or even a snowball held mid-air. First to 10 hits wins; 5 hits against you and you restart.

## Gameplay

| Action | How |
| --- | --- |
| Make / take a snowball | Reach into a snow mound and **grip** |
| Throw | Swing your arm and release **grip** (velocity tracked by XR Tools) |
| Store in bag | Drop or throw a snowball into the **hip bag** |
| Take from bag | **Grip** at the bag (hovering ball) |
| Block | Hold the **trash lid**, catch with your **physics hands**, or hold a snowball in the incoming path |
| Move / turn | Left stick move (strafe), right stick snap turn |

The snowman enemy packs a snowball (visible wind-up), leads its aim, and lobs with real ballistic arcs. It respawns after every takedown.

## Requirements

- [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (editor + export templates for 4.7.2)
- An OpenXR runtime: SteamVR (Windows/Linux desktop), Monado, or the Steam Frame runtime
- Vulkan-capable GPU (the project uses the Mobile renderer — works on desktop and standalone hardware)

Both addons are vendored in `addons/`, so a plain `git clone` is enough — no asset-library installs.

## Running

```
godot --editor   # open the project once so resources import
```

Then press Play (F5), or run directly:

```
godot --main-pack .godot/... # not needed — just: godot
```

If no OpenXR runtime is found, the game still launches flat (desktop window, static camera) and shows a red warning label.

Headless sanity check (no editor):

```
godot --headless --quit-after 120
```

## Platforms / export presets

| Preset | Target |
| --- | --- |
| `Linux Desktop` | Linux x86_64 (SteamVR via PC, or streamed to a headset) |
| `Windows Desktop` | Windows x86_64 (SteamVR) |
| `Steam Frame (Linux ARM64)` | Native ARM64 build for Valve's [Steam Frame](https://partner.steamgames.com/doc/steamhardware/steamframe) |

All presets embed the PCK into the binary for easy upload. Build from the editor (Project > Export...) or headless:

```
godot --headless --export-release "Linux Desktop"
godot --headless --export-release "Windows Desktop"
godot --headless --export-release "Steam Frame (Linux ARM64)"
```

### Steam Frame notes

Per Valve's [Godot on Steam Frame guide](https://partner.steamgames.com/doc/steamhardware/steamframe/engines/godot):

- Steam Frame runs SteamOS on ARM64 (Snapdragon 8 Gen 3) and supports native ARM64 binaries, Windows/Linux titles through FEX/Proton, and Android APKs via Lepton. The native ARM64 preset here avoids emulation overhead.
- The stock `openxr_action_map.tres` (from XR Tools) binds the Oculus Touch, Valve Index, HTC Vive and KHR Simple interaction profiles. Steam Frame is compatible with the **Oculus Touch** profile, so controllers work out of the box. Godot 4.6+ also ships a dedicated Steam Frame Controller profile if you want native bindings later.
- Deploy to a dev-kit headset with the [Steam DevKit Tool](https://partner.steamgames.com/doc/steamframe/loadgames) or adb (Lepton) — see Valve's docs.
- The vendors plugin ships `linux/arm64` binaries (`.bin/linux/*/arm64`), kept in this repo, so ARM64 exports load the vendor extensions.
- Android (APK via Lepton) is also possible with this project — add an Android preset with `XR mode: OpenXR` per Valve's guide. Not configured here to keep the PoC lean.

## Foveated rendering

- `xr/openxr/foveation_level = 3` + `foveation_dynamic = true` in `project.godot` (compatibility-renderer path, and the levels the vendors plugin consumes).
- `rendering/vrs/mode = XR` — the Mobile (Vulkan) renderer generates the VRS density map for foveated rendering on OpenXR runtimes that support it (Steam Frame does).
- The OpenXR Vendors plugin (installed per Valve's guidance, 5.1.0) enables vendor foveation extensions on runtimes that expose them.
- Eye-tracked foveation on Steam Frame uses the OpenXR eye-gaze interaction extension — enable under Project Settings > OpenXR > Extensions if you build that far.

## Repo layout

```
project.godot               engine config (XR, foveation, VRS, physics layers)
openxr_action_map.tres      XR controller bindings (from XR Tools)
export_presets.cfg          Linux x64 / Windows x64 / Linux ARM64 presets
scenes/main.tscn            arena + XR player rig (physics hands, bag, world)
scenes/objects/*.tscn       snowball, splat, pile, bag, shield, snowman enemy
scripts/*.gd                game rules, ball physics, enemy AI, bag, pile
addons/godot-xr-tools/      vendored XR Tools 4.5.1 (MIT)
addons/godotopenxrvendors/  vendored OpenXR Vendors 5.1.0 (linux/windows binaries kept)
```

## Licenses

- `addons/godot-xr-tools` — MIT (see its `LICENSE`).
- `addons/godotopenxrvendors` — see the `LICENSE` files inside (`meta`, `pico`, `khronos`, ... directories).
- Everything else in this repo — do what you like, no warranty.
