#!/bin/sh
dir=/mnt/us/pw3-art
while [ ! -s "$dir/1.png" ]; do sleep 3; done
sh /opt/pw3-art/studio/mount.sh || exit 1
(
 sleep 18
 if [ "$(lipc-get-prop com.lab126.kindlecurator isBookCoverEnabled)" = 1 ]; then
  lipc-set-prop -i com.lab126.kindlecurator enableBookCover 0
 fi
) &
screen() { [ "$(lipc-get-prop com.lab126.powerd state)" = screenSaver ] && [ ! -e "$dir/DISABLE" ] && [ "$(readlink /tmp/pw3-scenes/current.png)" = snow.png ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp)" != com.lab126.booklet.reader ]; }
while :; do
 lipc-wait-event com.lab126.powerd goingToScreenSaver >/dev/null || { sleep 5; continue; }
 sleep 3
 screen || continue
 fbset | grep -q 'geometry 1072 1448 1088 6144 8' || continue
 [ -x /mnt/us/koreader/fbink ] || continue
 if [ -s /opt/pw3-art/studio/delta.lua ] && [ -x /mnt/us/koreader/luajit ]; then
  /mnt/us/koreader/luajit /opt/pw3-art/studio/animate.lua 2>/tmp/pw3-snow-error && continue
 fi
 for round in 1 2 3; do
  for frame in 2 3 4 5 6 1; do
   [ "$(stat -c %s "$dir/$frame.raw")" -eq 1575424 ] || break 2
   screen || break 2
   dd if="$dir/$frame.raw" of=/dev/fb0 bs=1575424 count=1 2>/dev/null || break 2
   /mnt/us/koreader/fbink -q -w -s top=0,left=0,width=1072,height=1448 -W GC16 >/dev/null 2>&1 || break 2
   echo "$round $frame" > /tmp/pw3-snow-frame
   sleep 2
  done
 done
done