#!/usr/bin/env bash
set -euo pipefail

# Steam Frame (SteamOS Linux ARM64) launcher helper.
# Ensures Vulkan / OpenXR environment defaults are clean for standalone execution.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "${SCRIPT_DIR}/steam-frame-vr.arm64" --rendering-driver vulkan "$@"
