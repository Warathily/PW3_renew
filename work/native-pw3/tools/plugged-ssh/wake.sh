#!/bin/sh
set -eu
mode=${1:-wake}
power=/sys/class/power_supply/max77696-charger/online
read -r plugged < "$power"
state=$(lipc-get-prop com.lab126.powerd state)
printf 'external_power=%s state=%s\n' "$plugged" "$state"
case "$mode" in
 status) exit 0 ;;
 wake) ;;
 *) exit 2 ;;
esac
[ "$state" != active ] || exit 0
[ "$plugged" = 1 ] || { echo 'not on external power' >&2; exit 3; }
case "$state" in
 screenSaver|readyToSuspend)
  read -r plugged < "$power"
  [ "$plugged" = 1 ] || exit 3
  lipc-set-prop -i com.lab126.powerd wakeUp 1
  ;;
 *) echo "unchanged state=$state" >&2; exit 4 ;;
esac
for i in 1 2 3 4 5; do
 sleep 1
 state=$(lipc-get-prop com.lab126.powerd state)
 if [ "$state" = active ];then echo 'state=active';exit 0;fi
done
echo "wake not confirmed state=$state" >&2
exit 5
