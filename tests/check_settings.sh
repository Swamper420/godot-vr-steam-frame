#!/usr/bin/env bash
# Fails if any settings key is never referenced by game code outside the schema and the UI's own page.
cd "$(dirname "$0")/.."; bad=0
for k in $(grep -oE '_(b|o|r|i|e|bind|color)\("[a-z]+/[a-z_0-9]+"' core/settings_schema.gd | grep -oE '[a-z]+/[a-z_0-9]+'); do
  hits=$(grep -rlE "\"$k\"" --include=*.gd net player combat snowmen world atmosphere powerups match ui audio 2>/dev/null | grep -v /test/ | tr '\n' ' ')
  if [[ -z $hits ]]; then echo "UNUSED  $k"; bad=$((bad+1)); elif [[ "${1:-}" == -v ]]; then echo "ok $k -> $hits"; fi
done; echo "unused: $bad"; exit $((bad>0))
