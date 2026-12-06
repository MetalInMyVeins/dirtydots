#!/usr/bin/env bash
# Network speed for eww. Bash builtins only: no process is spawned per tick.
# Prints one JSON line every INTERVAL seconds (integer).

INTERVAL=2
FLOOR=131072        # bar scale never drops below 128 KiB/s, so idle noise doesn't fill the bar

exec {nap}<> <(:)   # an fd that never yields data; `read -t` on it is a fork-free sleep

declare -A prev_rx prev_tx
peak_rx=$FLOOR; peak_tx=$FLOOR
tot_rx=0; tot_tx=0
prev_t=0

read_net() {   # sets d_rx, d_tx = bytes moved since the last call, summed over physical interfaces
  local line
  d_rx=0; d_tx=0
  while read -r line; do
    [[ $line == *:* ]] || continue
    set -- ${line/:/ }                 # $1=name  $2=rx bytes  $10=tx bytes
    case $1 in                         # skip loopback and virtual interfaces (VPN traffic is already
      lo|veth*|docker*|br-*|virbr*|vmnet*|tun*|tap*|wg*|tailscale*) continue ;;   # counted on the real NIC)
    esac
    if [[ -n ${prev_rx[$1]} ]]; then
      (( $2 >= prev_rx[$1] )) && d_rx=$(( d_rx + $2 - prev_rx[$1] ))
      (( ${10} >= prev_tx[$1] )) && d_tx=$(( d_tx + ${10} - prev_tx[$1] ))
    fi
    prev_rx[$1]=$2
    prev_tx[$1]=${10}
  done < /proc/net/dev
}

one_dec() {    # $1 = value*10, $2 = variable to fill: "x.y" below 10, whole number above
  if (( $1 < 100 )); then printf -v "$2" '%d.%d' $(( $1 / 10 )) $(( $1 % 10 ))
  else printf -v "$2" '%d' $(( $1 / 10 )); fi
}

rate_fmt() {   # $1 = bytes/s, $2 = value variable, $3 = unit variable
  local b=$1
  if (( b < 1024 )); then
    printf -v "$2" '%d' "$b"; printf -v "$3" 'B/s'
  elif (( b < 1048576 )); then
    one_dec $(( b * 10 / 1024 )) "$2"; printf -v "$3" 'KB/s'
  else
    one_dec $(( b * 10 / 1048576 )) "$2"; printf -v "$3" 'MB/s'
  fi
}

size_fmt() {   # $1 = bytes, $2 = variable to fill
  local b=$1
  if (( b < 1048576 )); then printf -v "$2" '%d KiB' $(( b / 1024 ))
  elif (( b < 1073741824 )); then printf -v "$2" '%d.%d MiB' $(( b / 1048576 )) $(( b * 10 / 1048576 % 10 ))
  else printf -v "$2" '%d.%02d GiB' $(( b / 1073741824 )) $(( b * 100 / 1073741824 % 100 ))
  fi
}

sample() {     # sets r_rx r_tx (bytes/s) and p_rx p_tx (bar percent)
  local now dt decayed
  read_net
  now=${EPOCHREALTIME/[.,]/}           # microseconds; real elapsed time, so timing jitter doesn't skew speeds
  dt=$(( now - prev_t )); prev_t=$now
  (( dt > 0 )) || dt=1000000
  r_rx=$(( d_rx * 1000000 / dt ))
  r_tx=$(( d_tx * 1000000 / dt ))
  tot_rx=$(( tot_rx + d_rx ))
  tot_tx=$(( tot_tx + d_tx ))
  decayed=$(( peak_rx - peak_rx / 50 )); peak_rx=$(( r_rx > decayed ? r_rx : decayed ))
  (( peak_rx < FLOOR )) && peak_rx=$FLOOR
  decayed=$(( peak_tx - peak_tx / 50 )); peak_tx=$(( r_tx > decayed ? r_tx : decayed ))
  (( peak_tx < FLOOR )) && peak_tx=$FLOOR
  p_rx=$(( 100 * r_rx / peak_rx ))
  p_tx=$(( 100 * r_tx / peak_tx ))
}

emit() {
  local dv du uv uu rx tx
  rate_fmt "$r_rx" dv du
  rate_fmt "$r_tx" uv uu
  size_fmt "$tot_rx" rx
  size_fmt "$tot_tx" tx
  printf '{"down":{"v":"%s","u":"%s","pct":%d},"up":{"v":"%s","u":"%s","pct":%d},"rx":"%s","tx":"%s"}\n' \
    "$dv" "$du" "$p_rx" "$uv" "$uu" "$p_tx" "$rx" "$tx"
}

sample                       # priming pass: records the starting counters
read -t 1 -u "$nap"
while true; do
  sample
  emit
  read -t "$INTERVAL" -u "$nap"
done
