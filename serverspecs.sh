#!/usr/bin/env bash
#
# serverspecs.sh — portable server spec reporter
#
# Prints a full hardware/OS/network summary for the host it runs on.
# Pure shell + standard utilities, no dependencies. Works on Linux & macOS.
#
# Usage:
#   ./serverspecs.sh            # human-readable report
#   ./serverspecs.sh --json     # machine-readable JSON
#   ./serverspecs.sh --no-color # disable ANSI colors
#
# Copy to any box:  scp serverspecs.sh user@host:  &&  ssh user@host 'bash serverspecs.sh'
# Or one-shot:      ssh user@host 'bash -s' < serverspecs.sh

set -u

# ---------- options ----------
JSON=0
COLOR=1
for arg in "$@"; do
  case "$arg" in
    --json)     JSON=1 ;;
    --no-color) COLOR=0 ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//; 1d'
      exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

[ -t 1 ] || COLOR=0   # no color when piped

if [ "$COLOR" = 1 ]; then
  B=$'\033[1m'; DIM=$'\033[2m'; C=$'\033[36m'; G=$'\033[32m'; R=$'\033[0m'
else
  B=''; DIM=''; C=''; G=''; R=''
fi

OS="$(uname -s 2>/dev/null || echo unknown)"

# ---------- helpers ----------
have() { command -v "$1" >/dev/null 2>&1; }

# trim leading/trailing whitespace
trim() { sed 's/^[[:space:]]*//; s/[[:space:]]*$//'; }

# convert bytes to human readable
human() {
  awk -v b="${1:-0}" 'BEGIN{
    split("B KB MB GB TB PB", u);
    s=1;
    while (b>=1024 && s<6){ b/=1024; s++ }
    printf (b==int(b) ? "%d %s" : "%.1f %s"), b, u[s]
  }'
}

# json string escaper
jesc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/ /g'; }

# ---------- collectors (set GLOBAL_* vars) ----------
collect() {
  HOSTNAME_="$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo unknown)"
  KERNEL="$(uname -r 2>/dev/null)"
  ARCH="$(uname -m 2>/dev/null)"

  if [ "$OS" = "Darwin" ]; then
    OS_NAME="macOS $(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null))"
    MODEL="$(sysctl -n hw.model 2>/dev/null)"

    CPU_MODEL="$(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
    CPU_CORES="$(sysctl -n hw.physicalcpu 2>/dev/null)"
    CPU_THREADS="$(sysctl -n hw.logicalcpu 2>/dev/null)"

    MEM_TOTAL="$(sysctl -n hw.memsize 2>/dev/null)"
    # free memory: pages free * page size
    PGSIZE="$(sysctl -n hw.pagesize 2>/dev/null || echo 4096)"
    FREE_PAGES="$(vm_stat 2>/dev/null | awk '/Pages free/{gsub(/\./,"",$3); print $3}')"
    INACT_PAGES="$(vm_stat 2>/dev/null | awk '/Pages inactive/{gsub(/\./,"",$3); print $3}')"
    MEM_FREE=$(( ( ${FREE_PAGES:-0} + ${INACT_PAGES:-0} ) * PGSIZE ))

    UPTIME_="$(uptime 2>/dev/null | sed 's/.*up //; s/,[[:space:]]*[0-9]* user.*//' | trim)"
    LOADAVG="$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' | trim)"

  else
    # Linux / other
    if [ -r /etc/os-release ]; then
      OS_NAME="$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-$NAME}")"
    else
      OS_NAME="$OS"
    fi
    MODEL="$(cat /sys/devices/virtual/dmi/id/product_name 2>/dev/null | trim)"
    [ -z "$MODEL" ] && MODEL="$(cat /sys/firmware/devicetree/base/model 2>/dev/null | tr -d '\0')"

    CPU_MODEL="$(awk -F: '/model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null | trim)"
    [ -z "$CPU_MODEL" ] && CPU_MODEL="$(awk -F: '/Model|Hardware/{print $2; exit}' /proc/cpuinfo 2>/dev/null | trim)"
    CPU_THREADS="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
    CPU_CORES="$(awk -F: '/cpu cores/{print $2; exit}' /proc/cpuinfo 2>/dev/null | trim)"
    [ -z "$CPU_CORES" ] && CPU_CORES="$CPU_THREADS"

    MEM_TOTAL=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo 2>/dev/null || echo 0) * 1024 ))
    MEM_AVAIL_KB="$(awk '/MemAvailable/{print $2}' /proc/meminfo 2>/dev/null)"
    [ -z "$MEM_AVAIL_KB" ] && MEM_AVAIL_KB="$(awk '/MemFree/{print $2}' /proc/meminfo 2>/dev/null)"
    MEM_FREE=$(( ${MEM_AVAIL_KB:-0} * 1024 ))

    UPTIME_="$(uptime -p 2>/dev/null | sed 's/^up //')"
    [ -z "$UPTIME_" ] && UPTIME_="$(awk '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60); printf "%dd %dh %dm", d,h,m}' /proc/uptime 2>/dev/null)"
    LOADAVG="$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)"
  fi

  # disk: root filesystem
  DISK_LINE="$(df -k / 2>/dev/null | awk 'NR==2{print $2, $3, $4}')"
  DISK_TOTAL=$(( $(echo "$DISK_LINE" | awk '{print $1}') * 1024 ))
  DISK_USED=$(( $(echo "$DISK_LINE" | awk '{print $2}') * 1024 ))
  DISK_FREE=$(( $(echo "$DISK_LINE" | awk '{print $3}') * 1024 ))

  # primary IP
  if have ip; then
    IP_LOCAL="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')"
  fi
  [ -z "${IP_LOCAL:-}" ] && IP_LOCAL="$(hostname -I 2>/dev/null | awk '{print $1}')"
  if [ -z "${IP_LOCAL:-}" ] && [ "$OS" = "Darwin" ]; then
    IP_LOCAL="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null)"
  fi
  [ -z "${IP_LOCAL:-}" ] && IP_LOCAL="unknown"
}

collect

# ---------- output ----------
if [ "$JSON" = 1 ]; then
  printf '{\n'
  printf '  "hostname": "%s",\n'       "$(jesc "$HOSTNAME_")"
  printf '  "os": "%s",\n'             "$(jesc "$OS_NAME")"
  printf '  "kernel": "%s",\n'         "$(jesc "$KERNEL")"
  printf '  "arch": "%s",\n'           "$(jesc "$ARCH")"
  printf '  "model": "%s",\n'          "$(jesc "$MODEL")"
  printf '  "cpu_model": "%s",\n'      "$(jesc "$CPU_MODEL")"
  printf '  "cpu_cores": %s,\n'        "${CPU_CORES:-0}"
  printf '  "cpu_threads": %s,\n'      "${CPU_THREADS:-0}"
  printf '  "mem_total_bytes": %s,\n'  "${MEM_TOTAL:-0}"
  printf '  "mem_free_bytes": %s,\n'   "${MEM_FREE:-0}"
  printf '  "disk_total_bytes": %s,\n' "${DISK_TOTAL:-0}"
  printf '  "disk_used_bytes": %s,\n'  "${DISK_USED:-0}"
  printf '  "disk_free_bytes": %s,\n'  "${DISK_FREE:-0}"
  printf '  "ip_local": "%s",\n'       "$(jesc "$IP_LOCAL")"
  printf '  "uptime": "%s",\n'         "$(jesc "$UPTIME_")"
  printf '  "loadavg": "%s"\n'         "$(jesc "$LOADAVG")"
  printf '}\n'
  exit 0
fi

row() { printf "  ${C}%-14s${R} %s\n" "$1" "$2"; }

printf "\n${B}%s${R} ${DIM}(%s)${R}\n" "$HOSTNAME_" "$IP_LOCAL"
printf "${DIM}  %s${R}\n\n" "$(date 2>/dev/null)"

printf "${B}${G}System${R}\n"
row "OS"        "$OS_NAME"
row "Kernel"    "$KERNEL"
row "Arch"      "$ARCH"
[ -n "$MODEL" ] && row "Model" "$MODEL"
row "Uptime"    "${UPTIME_:-unknown}"
row "Load avg"  "${LOADAVG:-unknown}"

printf "\n${B}${G}CPU${R}\n"
row "Model"     "${CPU_MODEL:-unknown}"
row "Cores"     "${CPU_CORES:-?} physical / ${CPU_THREADS:-?} logical"

printf "\n${B}${G}Memory${R}\n"
row "Total"     "$(human "$MEM_TOTAL")"
row "Available" "$(human "$MEM_FREE")"

printf "\n${B}${G}Disk (/)${R}\n"
row "Total"     "$(human "$DISK_TOTAL")"
row "Used"      "$(human "$DISK_USED")"
row "Free"      "$(human "$DISK_FREE")"

printf "\n"
