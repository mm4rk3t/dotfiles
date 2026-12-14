#!/usr/bin/env bash
# Input method (ibus engine) for polybar.
#   ime.sh        -> print short label of the current engine
#   ime.sh next   -> switch to the next engine in the cycle
#   ime.sh prev   -> switch to the previous one
engines=(xkb:us::eng xkb:latam::spa xkb:ru::rus mozc-jp)
labels=(EN LA RU JA)
icon=$'\U000F030C'

cur=$(ibus engine 2>/dev/null) || { echo "$icon --"; exit 0; }
idx=0
for i in "${!engines[@]}"; do [ "${engines[$i]}" = "$cur" ] && idx=$i; done

case "$1" in
  next) ibus engine "${engines[$(( (idx + 1) % ${#engines[@]} ))]}" ;;
  prev) ibus engine "${engines[$(( (idx - 1 + ${#engines[@]}) % ${#engines[@]} ))]}" ;;
  *)    echo "$icon ${labels[$idx]}" ;;
esac
