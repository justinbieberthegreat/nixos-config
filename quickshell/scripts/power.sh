#!/bin/sh
# PC|<percent>|<status>|<plugged 0/1>   laptop battery (percent empty on desktops)
# BT|<name>|<percent>|<icon>            every connected bluetooth device
ac=0
for p in /sys/class/power_supply/*; do
  case "$(cat "$p/type" 2>/dev/null)" in
    Mains|USB*) [ "$(cat "$p/online" 2>/dev/null)" = "1" ] && ac=1 ;;
  esac
done
bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)
if [ -n "$bat" ]; then
  echo "PC|$(cat "$bat/capacity" 2>/dev/null)|$(cat "$bat/status" 2>/dev/null)|$ac"
else
  echo "PC|||$ac"
fi
command -v bluetoothctl >/dev/null 2>&1 || exit 0
for mac in $(bluetoothctl devices 2>/dev/null | awk '{print $2}'); do
  info=$(bluetoothctl info "$mac" 2>/dev/null)
  printf '%s\n' "$info" | grep -q "Connected: yes" || continue
  name=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Name: //p' | head -n1)
  pct=$(printf '%s\n' "$info" | sed -n 's/.*Battery Percentage: 0x[0-9a-fA-F]* (\([0-9]*\)).*/\1/p' | head -n1)
  icon=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Icon: //p' | head -n1)
  echo "BT|$name|$pct|$icon"
done
