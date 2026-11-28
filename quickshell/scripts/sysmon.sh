#!/bin/sh
# line 1: aggregate cpu jiffies   line 2: MemTotal MemAvailable (kB)   line 3: CPU temp (millidegrees)
head -n1 /proc/stat
awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{print t, a}' /proc/meminfo
t=0
for want in coretemp k10temp zenpower cpu_thermal acpitz; do
  for h in /sys/class/hwmon/hwmon*; do
    if [ "$(cat "$h/name" 2>/dev/null)" = "$want" ] && [ -f "$h/temp1_input" ]; then
      t=$(cat "$h/temp1_input"); break 2
    fi
  done
done
echo "$t"
