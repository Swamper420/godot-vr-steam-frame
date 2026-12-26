# Frame Breaker VR (Steam Frame / Godot 4.8)

Cross-platform **Godot 4.8 OpenXR** VR arcade wave shooter targeting:
- **Windows (x86_64)** — PCVR via SteamVR / OpenXR
- **Linux ARM64 (SteamOS)** — Standalone **Steam Frame** native ARM64 builds
- **Desktop Fallback** — Fully playable on a regular monitor with mouse & keyboard when no headset is attached

## Gameplay

**Frame Breaker VR** drops you into a lightweight sci-fi firing range built for high refresh rates (90–120 Hz) on standalone ARM64 tiled GPUs:

- **Survival Mode**: Escalating waves of targets (`ORB`, weaving `DART` drones that fire interceptable plasma bolts, 3-HP `HEAVY` targets, and emerald `FOCUS` crystals). You start with 5 shields and recover `+1` shield on each wave clear.
- **Arcade Mode (60s)**: Fast-paced 60-second high-score blitz with continuous target refills and a `1x`–`5x` combo multiplier.
- **Eye-Gaze Focus Bonus**: Looking at emerald `FOCUS` crystals via OpenXR eye-gaze tracking (or head gaze when eye tracking is unavailable) charges them for a **2x point bonus**.
- **Intercept Enemy Bolts**: Shoot incoming red plasma orbs out of the air for `+50` block bonus points.
- **Persistent High Scores**: Best scores are saved per mode to `user://highscore.cfg`.
- **Self-Contained Procedural Audio**: All sound effects (laser, hit chimes, explosions, wave clear, damage, UI click, game over) are synthesized in GDScript via 16-bit PCM `AudioStreamWAV`.

## Controls

### VR (OpenXR Controllers)
- **Trigger (digital or analog)**: Fire blaster / click hovered 3D menu button
- **Left Thumbstick**: Smooth movement inside the arena
- **Right Thumbstick**: 30° snap turn
- **Right A/X Button**: Cycle dynamic foveation level (`0`–`3`) at runtime
- **Left B/Y or Menu Button**: Return to menu during play
- **Haptics**: Tactile pulses on firing, hitting, destroying, UI clicks, and taking damage

### Desktop Fallback (No HMD Required)
- **Left Click**: Capture cursor / fire blaster / click 3D menu button
- **Mouse**: Aim
- **WASD**: Move inside the arena
- **1 / 2**: Start Survival / Arcade (60s)
- **F**: Cycle simulated foveation level (`0`–`3`)
- **R**: Restart current mode
- **M**: Return to menu
- **ESC**: Release mouse cursor

## Key Technical Features

- **Godot 4.8 Vulkan Mobile Renderer**: Tuned for standalone ARM64 tiled GPUs (4x MSAA, ETC2/ASTC VRAM compression for ARM64, S3TC/BPTC for Windows).
- **Foveated Rendering & Eye Tracking**:
  - OpenXR VRS (`vrs/mode=2` / `Viewport.VRS_XR`)
  - Dynamic foveated rendering (`openxr/foveation_level=3`, `openxr/foveation_dynamic=true`)
  - Subsampled foveated rendering images (`openxr/foveation_with_subsampled_images=true`) for ARM64 memory bandwidth savings
  - Eye gaze interaction (`openxr/extensions/eye_gaze_interaction=true`) & hand tracking enabled
- **Headset Refresh-Rate Sync**: Automatically disables desktop VSync and matches `physics_ticks_per_second` to the active HMD refresh rate.
- **Automated Headless Smoke Test**: `tests/smoke_test.gd` verifies scene instantiation, menu UI, Survival & Arcade spawning, target destruction scoring/combo, foveation cycling, and clean menu return.
- **Automated GitHub CI & Releases**:
  - Every push/PR to `main` validates the project (`godot --headless --import`), runs the headless smoke test, and exports both **Windows x86_64** and **Linux ARM64** artifacts.
  - Pushing a semver tag (`v*`) automatically builds both targets, computes `SHA256SUMS.txt`, and publishes a **GitHub Release**.

## Local Testing & Export Commands

With Godot 4.8 installed locally (plus 4.8 export templates):

```bash
# Import project & run automated headless smoke test
godot --headless --import --quit
godot --headless --script res://tests/smoke_test.gd

# Windows x86_64
godot --headless --export-release "Windows Desktop" build/windows/steam-frame-vr.exe

# Linux ARM64 (Steam Frame)
godot --headless --export-release "Linux ARM64" build/linux-arm64/steam-frame-vr.arm64
```

## Release Flow

Create and push a version tag to trigger an automated GitHub Release:

```bash
git tag v0.2.0
git push origin v0.2.0
```

You can also trigger a release manually from the **Actions → Release** tab via `workflow_dispatch`.

## Deploying to Steam Frame

Enable Developer Mode on your Steam Frame headset and deploy over SSH:

```bash
./scripts/deploy_steam_frame.sh deck@<steam-frame-ip>
```
