#!/usr/bin/env bash
set -euo pipefail

# Push and run the Linux ARM64 build on a Steam Frame headset in Developer Mode over SSH.
# Usage: ./scripts/deploy_steam_frame.sh <steam-frame-host> [remote-dir]

HOST="${1:?Usage: $0 <user@steam-frame-ip> [remote-dir]}"
REMOTE_DIR="${2:-~/steam-frame-vr}"
LOCAL_BUILD="build/linux-arm64"

if [ ! -f "${LOCAL_BUILD}/steam-frame-vr.arm64" ]; then
  echo "Error: ${LOCAL_BUILD}/steam-frame-vr.arm64 not found."
  echo "Build first with: godot --headless --export-release \"Linux ARM64\" ${LOCAL_BUILD}/steam-frame-vr.arm64"
  exit 1
fi

ssh "${HOST}" "mkdir -p ${REMOTE_DIR}"
scp "${LOCAL_BUILD}/steam-frame-vr.arm64" scripts/launch-steam-frame.sh "${HOST}:${REMOTE_DIR}/"
ssh "${HOST}" "chmod +x ${REMOTE_DIR}/steam-frame-vr.arm64 ${REMOTE_DIR}/launch-steam-frame.sh"
echo "Deployed to ${HOST}:${REMOTE_DIR}. Run on headset with: ${REMOTE_DIR}/launch-steam-frame.sh"
