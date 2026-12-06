#!/usr/bin/env bash
# Per-core CPU + RAM/swap for eww. Bash builtins only: no process is spawned per tick.
# Prints one JSON line every INTERVAL seconds.

INTERVAL=2

exec {nap}<> <(:)   # an fd that never yields data; `read -t` on it is a fork-free sleep

declare -a prev_total prev_idle pct
ncpu=0

sample_cpu() {   # fills pct[0]=overall, pct[1..N]=cores
  local label user nice sys idle iow irq sirq steal rest total idl dt di n=0
  while read -r label user nice sys idle iow irq sirq steal rest; do
    [[ $label == cpu* ]] || break
    total=$(( user + nice + sys + idle + iow + irq + sirq + steal ))
    idl=$(( idle + iow ))
    dt=$(( total - ${prev_total[n]:-0} ))
    di=$(( idl - ${prev_idle[n]:-0} ))
    if (( dt > 0 )); then pct[n]=$(( (100 * (dt - di) + dt / 2) / dt )); else pct[n]=0; fi
    prev_total[n]=$total
    prev_idle[n]=$idl
    n=$(( n + 1 ))
  done < /proc/stat
  ncpu=$(( n - 1 ))
}

sample_mem() {
  local k v rest mt=0 ma=0 st=0 sf=0
  while read -r k v rest; do
    case $k in
      MemTotal:)     mt=$v ;;
      MemAvailable:) ma=$v ;;
      SwapTotal:)    st=$v ;;
      SwapFree:)     sf=$v ;;
    esac
  done < /proc/meminfo
  ram_used=$(( mt - ma ));  ram_total=$mt
  swap_used=$(( st - sf )); swap_total=$st
}

gib() {   # $1 = kB, $2 = variable name to fill with "x.y"
  local t=$(( $1 * 10 / 1048576 ))
  printf -v "$2" '%d.%d' $(( t / 10 )) $(( t % 10 ))
}

emit() {
  local cores="" i ru rt su st rp sp
  for (( i = 1; i <= ncpu; i++ )); do
    cores+="${cores:+,}{\"i\":$(( i - 1 )),\"v\":${pct[i]}}"
  done
  gib "$ram_used" ru;  gib "$ram_total" rt
  gib "$swap_used" su; gib "$swap_total" st
  rp=$(( ram_total  > 0 ? 100 * ram_used  / ram_total  : 0 ))
  sp=$(( swap_total > 0 ? 100 * swap_used / swap_total : 0 ))
  printf '{"n":%d,"avg":%d,"cores":[%s],"ram":{"used":"%s","total":"%s","pct":%d},"swap":{"used":"%s","total":"%s","pct":%d}}\n' \
    "$ncpu" "${pct[0]}" "$cores" "$ru" "$rt" "$rp" "$su" "$st" "$sp"
}

sample_cpu                   # priming pass, so the first real reading isn't a since-boot average
read -t 1 -u "$nap"
while true; do
  sample_cpu
  sample_mem
  emit
  read -t "$INTERVAL" -u "$nap"
done
