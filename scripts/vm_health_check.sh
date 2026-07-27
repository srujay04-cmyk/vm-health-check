#!/usr/bin/env bash

# vm_health_check.sh
# Checks CPU, Memory and Disk utilization and reports VM health.
# Usage: vm_health_check.sh [explain]
# Target: Ubuntu

set -euo pipefail

THRESHOLD=60
EXPLAIN=false
if [[ ${1:-} == "explain" ]]; then
  EXPLAIN=true
fi

# Get CPU usage over 1 second interval using /proc/stat
get_cpu_usage() {
  # read first sample
  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  prev_idle=$((idle + iowait))
  prev_non_idle=$((user + nice + system + irq + softirq + steal))
  prev_total=$((prev_idle + prev_non_idle))

  sleep 1

  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  idle=$((idle + iowait))
  non_idle=$((user + nice + system + irq + softirq + steal))
  total=$((idle + non_idle))

  totald=$((total - prev_total))
  idled=$((idle - prev_idle))

  if [ "$totald" -eq 0 ]; then
    echo "0"
    return
  fi

  cpu_usage=$(awk -v t=$totald -v i=$idled 'BEGIN {printf "%.1f", (1 - (i/t)) * 100}')
  echo "$cpu_usage"
}

# Get memory usage using /proc/meminfo (based on available memory)
get_mem_usage() {
  mem_total=$(grep MemTotal /proc/meminfo | awk '{print $2}')
  mem_avail=$(grep MemAvailable /proc/meminfo | awk '{print $2}')

  if [ -z "$mem_total" ] || [ -z "$mem_avail" ]; then
    echo "0"
    return
  fi

  mem_used_pct=$(awk -v t=$mem_total -v a=$mem_avail 'BEGIN {printf "%.1f", (1 - (a/t)) * 100}')
  echo "$mem_used_pct"
}

# Get disk usage for root partition '/'
get_disk_usage() {
  # Use df and extract the Use% for the / mount point
  # This will return a number like 34 or 80 (no trailing %)
  disk_used=$(df --output=pcent / | tail -1 | tr -dc '0-9')
  if [ -z "$disk_used" ]; then
    echo "0"
    return
  fi
  echo "$disk_used"
}

cpu=$(get_cpu_usage)
mem=$(get_mem_usage)
disk=$(get_disk_usage)

# Decide health: if any parameter is greater than THRESHOLD -> Not healthy, else Healthy
is_unhealthy() {
  # Compare floats using awk
  awk -v c="$cpu" -v m="$mem" -v d="$disk" -v t="$THRESHOLD" 'BEGIN {
    if (c > t || m > t || d > t) exit 0; else exit 1
  }'
  # awk exit code 0 means condition true (unhealthy), so return same
  return $?
}

if is_unhealthy; then
  STATUS="Not healthy"
else
  STATUS="Healthy"
fi

# Output
echo "VM Health: $STATUS"

if [ "$EXPLAIN" = true ]; then
  echo "Details (threshold = ${THRESHOLD}%):"
  printf "  CPU Usage:    %s%%\n" "$cpu"
  printf "  Memory Usage: %s%%\n" "$mem"
  printf "  Disk Usage:   %s%%\n" "$disk"

  if [ "$STATUS" = "Not healthy" ]; then
    echo "Reasons:"
    # List which metrics are over threshold
    awk -v c="$cpu" -v m="$mem" -v d="$disk" -v t="$THRESHOLD" 'BEGIN {
      if (c > t) printf "  - CPU usage (" c "%) is above " t "%\n";
      if (m > t) printf "  - Memory usage (" m "%) is above " t "%\n";
      if (d > t) printf "  - Disk usage (" d "%) is above " t "%\n";
    }'
  else
    echo "All monitored metrics are at or below ${THRESHOLD}% utilization."
  fi
fi
