#!/usr/bin/env bash
# Window manager / desktop glyph for eww (Nerd Font "linux-*" logos).
# Detection order, first one with a known glyph wins:
#   1. compositor-specific environment variables (Hyprland, Sway, i3)
#   2. XDG_CURRENT_DESKTOP / XDG_SESSION_DESKTOP / DESKTOP_SESSION
#   3. running processes (read from /proc, nothing is spawned)
# If nothing is recognised: Wayland logo on a Wayland session, Xorg logo otherwise.
# Test with:  wmlogo.sh --name

glyph_for() {   # $1 = lowercase name -> sets g (empty if unknown) and wm_name
  g=""
  case $1 in
    hyprland)                       g=$''; wm_name=hyprland ;;
    sway|swayfx)                    g=$''; wm_name=sway ;;
    i3|i3wm)                        g=$''; wm_name=i3 ;;
    bspwm)                          g=$''; wm_name=bspwm ;;
    awesome|awesomewm)              g=$''; wm_name=awesome ;;
    dwm)                            g=$''; wm_name=dwm ;;
    xmonad|xmonad-*)                g=$''; wm_name=xmonad ;;
    qtile)                          g=$''; wm_name=qtile ;;
    river)                          g=$''; wm_name=river ;;
    fluxbox)                        g=$''; wm_name=fluxbox ;;
    jwm)                            g=$''; wm_name=jwm ;;
    enlightenment)                  g=$''; wm_name=enlightenment ;;
    budgie|budgie-desktop)          g=$''; wm_name=budgie ;;
    deepin|dde)                     g=$''; wm_name=deepin ;;
    kde|plasma|plasmashell|plasmax11|plasmawayland|kwin_x11|kwin_wayland)
                                    g=$''; wm_name=plasma ;;
    gnome|gnome-shell|gnome-xorg|gnome-wayland|mutter)
                                    g=$''; wm_name=gnome ;;
    cinnamon|x-cinnamon|muffin)     g=$''; wm_name=cinnamon ;;
    xfce|xfce4|xfwm4)               g=$''; wm_name=xfce ;;
    mate|marco)                     g=$''; wm_name=mate ;;
    lxqt)                           g=$''; wm_name=lxqt ;;
    lxde)                           g=$''; wm_name=lxde ;;
  esac
}

pick() {   # $1 = candidate name; prints the glyph and exits if it is a known one
  glyph_for "$1"
  [ -n "$g" ] || return 0
  if [ "$SHOW_NAME" = 1 ]; then printf '%s\n' "$wm_name"; else printf '%s' "$g"; fi
  exit 0
}

SHOW_NAME=0; [ "$1" = "--name" ] && SHOW_NAME=1

# 1. compositor environment variables (Sway also exports I3SOCK, so it is checked first)
[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && pick hyprland
[ -n "$SWAYSOCK" ]                    && pick sway
[ -n "$I3SOCK" ]                      && pick i3

# 2. desktop names, e.g. XDG_CURRENT_DESKTOP="ubuntu:GNOME" -> ubuntu, gnome
for v in "$XDG_CURRENT_DESKTOP" "$XDG_SESSION_DESKTOP" "$DESKTOP_SESSION"; do
  v=${v,,}
  for tok in ${v//:/ }; do pick "$tok"; done
done

# 3. running processes
for f in /proc/[0-9]*/comm; do
  read -r c 2>/dev/null < "$f" || continue
  pick "${c,,}"
done

# fallback: no known window manager
if [ "$XDG_SESSION_TYPE" = wayland ] || [ -n "$WAYLAND_DISPLAY" ]; then
  [ "$SHOW_NAME" = 1 ] && echo wayland || printf '%s' $''
else
  [ "$SHOW_NAME" = 1 ] && echo xorg || printf '%s' $''
fi
