# Steam Frame VR (Godot 4.8)

Cross-platform **Godot 4.8 OpenXR** VR game template targeting:
- **Windows (x86_64)** — PCVR via SteamVR / OpenXR
- **Linux ARM64 (SteamOS)** — Standalone **Steam Frame** native ARM64 builds

## Key Features

- **Godot 4.8 Vulkan Mobile Renderer**: Tuned for standalone ARM64 tiled GPUs (4x MSAA, ETC2/ASTC VRAM compression for ARM64, S3TC/BPTC for Windows).
- **Foveated Rendering & Eye Tracking**:
  - OpenXR VRS (`vrs/mode=2` / `Viewport.VRS_XR`)
  - Dynamic foveated rendering (`openxr/foveation_level=3`, `openxr/foveation_dynamic=true`)
  - Subsampled foveated rendering images (`openxr/foveation_with_subsampled_images=true`) for ARM64 memory bandwidth savings
  - Eye gaze interaction (`openxr/extensions/eye_gaze_interaction=true`) & hand tracking enabled
  - Press right controller **A/X** at runtime to cycle foveation levels (`0`–`3`) on the live 3D HUD
- **Headset Refresh-Rate Sync**: Automatically disables desktop VSync and matches `physics_ticks_per_second` to the active HMD refresh rate.
- **Automated GitHub CI & Releases**:
  - Every push/PR to `main` validates the project (`godot --headless --import`) and exports both **Windows x86_64** and **Linux ARM64** artifacts.
  - Pushing a semver tag (`v*`) automatically builds both targets, computes `SHA256SUMS.txt`, and publishes a **GitHub Release**.

## Release Flow

Create and push a version tag to trigger an automated GitHub Release:

```bash
git tag v0.1.0
git push origin v0.1.0
```

GitHub Actions (`.github/workflows/release.yml`) will:
1. Download and cache **Godot 4.8-stable** and official export templates.
2. Export `steam-frame-vr-v0.1.0-windows-x86_64.zip` (embedded `.pck`).
3. Export `steam-frame-vr-v0.1.0-linux-arm64.tar.gz` (embedded `.pck` + `launch-steam-frame.sh`).
4. Generate `SHA256SUMS.txt` and publish the GitHub Release with auto-generated release notes.

You can also trigger a release manually from the **Actions → Release** tab via `workflow_dispatch`.

## Local Export Commands

With Godot 4.8 installed locally (plus 4.8 export templates):

```bash
# Windows x86_64
godot --headless --export-release "Windows Desktop" build/windows/steam-frame-vr.exe

# Linux ARM64 (Steam Frame)
godot --headless --export-release "Linux ARM64" build/linux-arm64/steam-frame-vr.arm64
```

## Deploying to Steam Frame

Enable Developer Mode on your Steam Frame headset and deploy over SSH:

```bash
./scripts/deploy_steam_frame.sh deck@<steam-frame-ip>
```
