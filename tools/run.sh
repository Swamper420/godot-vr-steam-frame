#!/usr/bin/env bash
# Runs the game off-screen on the real GPU (no window on the user's desktop).
#   tools/run.sh [--headless|--vr|--scene res://x.tscn|--size WxH] -- --user-args
# --headless: logic only, no GPU.  --vr: simulated OpenXR headset (needs tools/monado.sh start)
cd "$(dirname "$0")/.."
SCR=/tmp/claude-1000/-home-terry/8c37b5d4-d47d-44b3-b2d1-af593cd79bfb/scratchpad
MON=/tmp/claude-1000/-home-terry/8c37b5d4-d47d-44b3-b2d1-af593cd79bfb/scratchpad/monado
engine=(--display-driver wayland --xr-mode off); extra=(); size=1600x900; vr=0
while [[ $# -gt 0 && "$1" != "--" ]]; do case "$1" in
  --headless) engine=(--headless --xr-mode off);; --vr) vr=1; engine=(--display-driver wayland);;
  --scene) extra+=("$2"); shift;; --size) size=$2; shift;; *) extra+=("$1");; esac; shift; done
[[ "${1:-}" == "--" ]] && shift
if [[ $vr == 1 ]]; then export XR_RUNTIME_JSON=$(ls $MON/b/openxr_monado-dev.json $MON/b/src/xrt/targets/openxr/*.json 2>/dev/null | head -1); extra+=(--xr-mode on); fi
export WAYLAND_DISPLAY=${GAME_DISPLAY:-wayland-swarm} DISPLAY=
[[ $vr == 1 ]] || set -- --flat "$@"
exec timeout ${T:-120} godot "${engine[@]}" --audio-driver Dummy --resolution $size "${extra[@]}" -- --fresh-settings "$@"
