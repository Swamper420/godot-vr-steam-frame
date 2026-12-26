#!/usr/bin/env bash
# look.sh OUTDIR [extra --user-args]: renders the photo booth
O=$1; shift; mkdir -p $O; cd "$(dirname "$0")/../.."
T=150 tools/run.sh --fixed-fps 90 --size 1280x720 --scene res://combat/test/look.tscn -- --out=$O "--set=gfx/msaa:2" "$@" 2>&1 | grep -v "hand_tracking\|get_setting_with"
