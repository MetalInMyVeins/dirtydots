#!/usr/bin/env bash
# Auto-located weather for eww. Location from nearby Wi-Fi networks (BeaconDB), place name from
# OpenStreetMap, weather from Open-Meteo. Needs: curl, jq, nmcli (NetworkManager).
# One full update every 10 min. Offline: only a cheap local NetworkManager check every 30s.
# Test the location step alone with:  weather.sh --locate

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/eww-weather-loc"   # last good Wi-Fi fix: lat<TAB>lon<TAB>place
UA="eww-weather-widget/1.0 (https://github.com/YOUR_USER/YOUR_REPO)"   # Nominatim wants an identifiable UA
OFFLINE='{"ok":"no","forecast":[]}'

# --- location sources -------------------------------------------------------

wifi_fix() {   # prints "lat<TAB>lon"
  command -v nmcli >/dev/null || return 1
  local aps body
  aps=$(timeout 20 nmcli -t -f BSSID,SIGNAL dev wifi list --rescan yes 2>/dev/null \
        | sed 's/\\:/:/g' \
        | awk -F: 'NF>=7 { mac=$1; for(i=2;i<NF;i++) mac=mac ":" $i; print mac "\t" $NF }' \
        | sort -t$'\t' -k2 -nr | head -15)
  [ "$(printf '%s\n' "$aps" | grep -c .)" -ge 2 ] || return 1
  body=$(printf '%s\n' "$aps" | jq -Rn '{considerIp: false,
          wifiAccessPoints: [inputs | split("\t") | {macAddress: .[0], signalStrength: ((.[1] | tonumber) / 2 - 100)}]}')
  curl -fsS --max-time 10 -H 'Content-Type: application/json' -d "$body" \
       https://api.beacondb.net/v1/geolocate \
    | jq -r '.location // empty | [.lat, .lng] | @tsv'
}

ip_fix() {     # last resort only: coarse, and wrong in Bangladesh
  curl -fsS --max-time 10 https://ipwho.is/ \
    | jq -r 'select(.success == true) | [.latitude, .longitude] | @tsv'
}

place_name() { # $1=lat $2=lon -> city/town name in English (empty on failure)
  curl -fsS --max-time 10 -A "$UA" -H 'Accept-Language: en' -G \
       https://nominatim.openstreetmap.org/reverse \
       --data 'format=jsonv2' --data 'zoom=10' \
       --data-urlencode "lat=$1" --data-urlencode "lon=$2" \
    | jq -r '.address | (.city // .town // .village // .municipality // .county // .state_district // .state // empty)'
}

# Sets LAT, LON, PLACE, SRC (wifi | cache | ip)
resolve_location() {
  local fix clat clon cplace
  if fix=$(wifi_fix) && [ -n "$fix" ]; then
    SRC=wifi
  elif [ -s "$CACHE" ]; then                 # no Wi-Fi fix right now: keep the last known one
    IFS=$'\t' read -r LAT LON PLACE < "$CACHE"; SRC=cache
    [ -n "$PLACE" ] || PLACE="Current location"
    return 0
  elif fix=$(ip_fix) && [ -n "$fix" ]; then  # never had a Wi-Fi fix at all
    SRC=ip
  else
    return 1
  fi
  IFS=$'\t' read -r LAT LON <<< "$fix"

  if [ -s "$CACHE" ]; then                   # moved less than ~2 km: keep the cached fix
    IFS=$'\t' read -r clat clon cplace < "$CACHE"
    if awk -v a="$LAT" -v b="$LON" -v c="$clat" -v d="$clon" 'BEGIN{exit !((a-c)^2 + (b-d)^2 < 0.0004)}'; then
      LAT=$clat; LON=$clon; PLACE=$cplace
      if [ -z "$PLACE" ] && [ "$SRC" = wifi ]; then      # earlier name lookup failed: retry it
        PLACE=$(place_name "$LAT" "$LON")
        [ -n "$PLACE" ] && printf '%s\t%s\t%s\n' "$LAT" "$LON" "$PLACE" > "$CACHE"
      fi
      [ -n "$PLACE" ] || PLACE="Current location"
      return 0
    fi
  fi

  PLACE=$(place_name "$LAT" "$LON")
  [ "$SRC" = wifi ] && printf '%s\t%s\t%s\n' "$LAT" "$LON" "$PLACE" > "$CACHE"   # name may be empty: retried next cycle
  [ -n "$PLACE" ] || PLACE="Current location"
  return 0
}

if [ "$1" = "--locate" ]; then
  resolve_location && echo "source=$SRC lat=$LAT lon=$LON place=$PLACE" || echo "no location fix"
  exit
fi

# --- weather ----------------------------------------------------------------

FILTER=$(cat <<'EOF'
def desc:
  . as $c
  | if   $c == 0 then "Clear"
    elif $c == 1 then "Mostly clear"
    elif $c == 2 then "Partly cloudy"
    elif $c == 3 then "Overcast"
    elif $c == 45 or $c == 48 then "Fog"
    elif $c >= 51 and $c <= 57 then "Drizzle"
    elif $c >= 61 and $c <= 67 then "Rain"
    elif ($c >= 71 and $c <= 77) or $c == 85 or $c == 86 then "Snow"
    elif $c >= 80 and $c <= 82 then "Showers"
    elif $c >= 95 then "Thunderstorm"
    else "Cloudy" end;

def icon($day):
  . as $c
  | if   $c == 0 then (if $day == 1 then "☀️" else "🌙" end)
    elif $c == 1 or $c == 2 then (if $day == 1 then "⛅" else "☁️" end)
    elif $c == 3 then "☁️"
    elif $c == 45 or $c == 48 then "🌫️"
    elif $c >= 51 and $c <= 57 then "🌦️"
    elif ($c >= 71 and $c <= 77) or $c == 85 or $c == 86 then "❄️"
    elif $c >= 95 then "⛈️"
    else "🌧️" end;

. as $d
| ($d.hourly.time | map(select(. <= $d.current.time)) | length) as $i
| { ok: "yes",
    loc: $place,
    temp: ($d.current.temperature_2m | round | tostring),
    desc: ($d.current.weather_code | desc),
    icon: ($d.current.weather_code | icon($d.current.is_day)),
    forecast: ([0, 3, 6] | map($i + .) | map(
      . as $k
      | ($d.hourly.time[$k][11:13] | tonumber) as $h
      | { h: ((($h % 12) | if . == 0 then 12 else . end | tostring)
              + (if $h < 12 then " AM" else " PM" end)),
          icon: ($d.hourly.weather_code[$k] | icon($d.hourly.is_day[$k])),
          t: (($d.hourly.temperature_2m[$k] | round | tostring) + "°") })) }
EOF
)

fetch() {
  set -o pipefail
  resolve_location || return 1
  local url="https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&current=temperature_2m,weather_code,is_day&hourly=temperature_2m,weather_code,is_day&timezone=auto&forecast_days=2"
  curl -fsS --max-time 10 --retry 2 "$url" | jq -c --arg place "$PLACE" "$FILTER"
}

# --- main loop --------------------------------------------------------------

last=""
emit() { [ "$1" = "$last" ] || { echo "$1"; last=$1; }; }   # only tell eww when something changed

online() { [ "$(nmcli -t -g CONNECTIVITY general 2>/dev/null)" != none ]; }   # local query, no network traffic

delay=30
while true; do
  if ! online; then
    emit "$OFFLINE"; sleep 30; continue          # cheap check only: no scan, no curl
  fi
  if out=$(fetch 2>/dev/null) && [ -n "$out" ]; then
    emit "$out"; delay=30; sleep 600
  else
    emit "$OFFLINE"; sleep "$delay"              # online but a fetch failed: back off 30s, 60s, ... max 10 min
    delay=$(( delay * 2 > 600 ? 600 : delay * 2 ))
  fi
done
