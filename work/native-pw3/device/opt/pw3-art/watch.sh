#!/bin/sh
while :; do
 if [ -x /mnt/us/koreader/luajit ] && [ -f /mnt/us/pw3-art/sea.png ] && [ ! -e /mnt/us/pw3-art/DISABLE ]; then
  /mnt/us/koreader/luajit /opt/pw3-art/studio/watch.lua
 fi
 sleep 15
done