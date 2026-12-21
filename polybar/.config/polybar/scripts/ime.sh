#!/usr/bin/env bash
# Input method switcher for polybar and i3.
# EN, LA and RU are xkb groups of one keymap (us,latam,ru), so i3 keeps
# matching bindings by the us group whichever is active; ibus only
# provides Japanese (Mozc, engine mozc-on: starts in hiragana; mozc-jp
# starts in direct input), typed on the us group. ibus must not touch
# the keymap; init sets that up.
#   ime.sh        -> print short label of the current input
#   ime.sh next   -> switch to the next input in the cycle
#   ime.sh prev   -> switch to the previous one
#   ime.sh init   -> load the keymap and ibus settings (session start)
layouts=us,latam,ru
labels=(EN LA RU JA)  # indexed by input id: 0-2 xkb groups, 3 Mozc
order=(1 0 3 2)       # cycle order: LA -> EN -> JA -> RU
icon=$'\U000F030C'

# Get (no arg) or lock (arg) the active xkb group, via libX11.
xkbgroup() {
  python3 -I - "$@" <<'PY'
import ctypes, sys
x = ctypes.CDLL("libX11.so.6")
x.XOpenDisplay.restype = ctypes.c_void_p
d = x.XOpenDisplay(None)
if not d: sys.exit(1)
if len(sys.argv) > 1:
    x.XkbLockGroup(ctypes.c_void_p(d), 0x100, int(sys.argv[1])); x.XFlush(ctypes.c_void_p(d))
else:
    st = (ctypes.c_ubyte * 32)()  # XkbStateRec, group is the first byte
    x.XkbGetState(ctypes.c_void_p(d), 0x100, st); print(st[0])
PY
}

current() {
  [ "$(ibus engine 2>/dev/null)" = mozc-on ] && echo 3 || xkbgroup
}

set_input() {
  if [ "$1" = 3 ]; then xkbgroup 0; ibus engine mozc-on
  else ibus engine xkb:us::eng; xkbgroup "$1"; fi
}

# Move $1 steps (+1/-1) along the cycle order from the current input.
step() {
  local c i
  c=$(current) || return
  for i in "${!order[@]}"; do [ "${order[i]}" = "$c" ] && break; done
  set_input "${order[(i + $1 + 4) % 4]}"
}

case "$1" in
  init)
    setxkbmap -layout "$layouts"
    g=org.freedesktop.ibus.general
    gsettings set $g use-system-keyboard-layout true
    gsettings set $g preload-engines "['xkb:us::eng', 'mozc-on']"
    gsettings set $g engines-order "['xkb:us::eng', 'mozc-on']"
    # $mod+i is the only input switch: drop every ibus hotkey
    for k in triggers trigger next-engine next-engine-in-menu prev-engine \
             previous-engine enable-unconditional disable-unconditional; do
      gsettings set $g.hotkey $k "@as []"
    done
    gsettings set org.freedesktop.ibus.panel.emoji hotkey "@as []"
    gsettings set org.freedesktop.ibus.panel.emoji unicode-hotkey "@as []" ;;
  next) step 1 ;;
  prev) step -1 ;;
  *)    i=$(current) || { echo "$icon --"; exit 0; }; echo "$icon ${labels[$i]}" ;;
esac
