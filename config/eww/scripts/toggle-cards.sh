#!/usr/bin/env bash
# Toggle the cards between the bottom layer (behind windows) and the overlay layer (above everything).
# The new set is opened BEFORE the old one is closed, so the data scripts never lose their last user
# and never restart (a weather.sh restart would redo the Wi-Fi scan and network lookups).

BOTTOM=(glassclock sysmon netmon)
TOP=(glassclock-top sysmon-top netmon-top)

if eww active-windows | grep -q -- '-top'; then
  eww open-many "${BOTTOM[@]}" && eww close "${TOP[@]}"
else
  eww open-many "${TOP[@]}" && eww close "${BOTTOM[@]}"
fi
