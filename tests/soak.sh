#!/usr/bin/env bash
# Runs every mode end-to-end off-screen and reports script errors. T=seconds per mode.
cd "$(dirname "$0")/.."; S=${T:-40}; fail=0
for m in 0 1 2 3 4 5; do
  out=$(T=$((S+60)) tools/run.sh "$@" -- --autostart=$m --seed=$((100+m)) --bots=3 --quit-after=$S 2>&1)
  n=$(grep -cE "SCRIPT ERROR|^ERROR|Parse Error" <<<"$out"); [[ $n -gt 0 ]] && fail=1
  echo "mode $m: $n errors"; grep -E -A3 "SCRIPT ERROR|^ERROR" <<<"$out" | sort | uniq -c | sort -rn | head -12
done; exit $fail
