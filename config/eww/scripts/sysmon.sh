#!/usr/bin/env bash
# Per-core CPU + RAM/swap + top processes for eww. Bash builtins only: no process is spawned per tick
# (the one exception is a single getconf call at startup, for the page size).
# Prints one JSON line every INTERVAL seconds.

INTERVAL=2

exec {nap}<> <(:)   # an fd that never yields data; `read -t` on it is a fork-free sleep

declare -a prev_total prev_idle pct
ncpu=0
dt_all=0            # jiffies elapsed across all cores since the last sample (from the aggregate "cpu" line)

declare -A pt_a pt_b                # per-pid CPU ticks: previous and current sample, swapped every tick
pt_prev=pt_a; pt_cur=pt_b
PAGE_KB=$(( $(getconf PAGESIZE 2>/dev/null || echo 4096) / 1024 ))

sample_cpu() {   # fills pct[0]=overall, pct[1..N]=cores
  local label user nice sys idle iow irq sirq steal rest total idl dt di n=0
  while read -r label user nice sys idle iow irq sirq steal rest; do
    [[ $label == cpu* ]] || break
    total=$(( user + nice + sys + idle + iow + irq + sirq + steal ))
    idl=$(( idle + iow ))
    dt=$(( total - ${prev_total[n]:-0} ))
    di=$(( idl - ${prev_idle[n]:-0} ))
    (( n == 0 )) && dt_all=$dt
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

sample_proc() {   # sets tc_name/tc_pct (top CPU, % of one core like top) and tm_name/tm_kb (top resident memory)
  local -n prev=$pt_prev cur=$pt_cur
  local f pid line comm rest pt pd best_pd=0 best_rss=0 t
  cur=()
  tc_name="idle"; tc_pct=0; tm_name="-"; tm_kb=0
  for f in /proc/[0-9]*/stat; do
    read -r line 2>/dev/null < "$f" || continue          # process may have exited since the glob
    comm=${line#*(}; comm=${comm%)*}                     # name sits in parens and may contain spaces
    rest=${line##*) }
    set -- $rest                                         # $1 = field 3 (state), so field N is ${N-2}
    pt=$(( ${12} + ${13} ))                              # utime + stime (fields 14, 15)
    pid=${f#/proc/}; pid=${pid%/stat}
    cur[$pid]=$pt
    if [[ -n ${prev[$pid]} ]]; then
      pd=$(( pt - prev[$pid] ))
      if (( pd > best_pd )); then best_pd=$pd; tc_name=$comm; fi
    fi
    if (( ${22} > best_rss )); then best_rss=${22}; tm_name=$comm; fi   # rss in pages (field 24)
  done
  (( best_pd > 0 && dt_all > 0 )) && tc_pct=$(( (100 * ncpu * best_pd + dt_all / 2) / dt_all ))
  tm_kb=$(( best_rss * PAGE_KB ))
  t=$pt_prev; pt_prev=$pt_cur; pt_cur=$t                 # this sample becomes the baseline for the next
}

gib() {   # $1 = kB, $2 = variable name to fill with "x.y"
  local t=$(( $1 * 10 / 1048576 ))
  printf -v "$2" '%d.%d' $(( t / 10 )) $(( t % 10 ))
}

kb_fmt() {   # $1 = kB, $2 = variable to fill: "NNN MiB" below 1 GiB, "x.y GiB" above
  if (( $1 < 1048576 )); then printf -v "$2" '%d MiB' $(( $1 / 1024 ))
  else gib "$1" "$2"; printf -v "$2" '%s GiB' "${!2}"; fi
}

emit() {
  local cores="" i ru rt su st rp sp tcn tmn tmv
  for (( i = 1; i <= ncpu; i++ )); do
    cores+="${cores:+,}{\"i\":$(( i - 1 )),\"v\":${pct[i]}}"
  done
  gib "$ram_used" ru;  gib "$ram_total" rt
  gib "$swap_used" su; gib "$swap_total" st
  rp=$(( ram_total  > 0 ? 100 * ram_used  / ram_total  : 0 ))
  sp=$(( swap_total > 0 ? 100 * swap_used / swap_total : 0 ))
  tcn=${tc_name//[\"\\]/}; tmn=${tm_name//[\"\\]/}       # keep the JSON valid whatever a process is called
  kb_fmt "$tm_kb" tmv
  printf '{"n":%d,"avg":%d,"cores":[%s],"ram":{"used":"%s","total":"%s","pct":%d},"swap":{"used":"%s","total":"%s","pct":%d},"top":{"cpu":{"name":"%s","pct":%d},"mem":{"name":"%s","v":"%s"}}}\n' \
    "$ncpu" "${pct[0]}" "$cores" "$ru" "$rt" "$rp" "$su" "$st" "$sp" "$tcn" "$tc_pct" "$tmn" "$tmv"
}

sample_cpu                   # priming pass, so the first real reading isn't a since-boot average
sample_proc
read -t 1 -u "$nap"
while true; do
  sample_cpu
  sample_mem
  sample_proc
  emit
  read -t "$INTERVAL" -u "$nap"
done
