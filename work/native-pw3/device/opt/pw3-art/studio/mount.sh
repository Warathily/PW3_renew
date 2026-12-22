#!/bin/sh
set -eu
here=/var/tmp/pw3-scenes
dst=/usr/share/blanket/screensaver
mkdir -p "$here/files" "$here/stock"
if ! grep -Fq " $here/stock " /proc/mounts; then mount -o bind "$dst" "$here/stock"; fi
if [ ! -s "$here/snow.png" ]; then cp /mnt/us/pw3-art/1.png "$here/snow.png"; fi
cd "$here"
if [ ! -s current.png ]; then ln -sf snow.png current.png; fi
if ! grep -Fq " $dst " /proc/mounts; then
 for path in "$here"/stock/*; do
  name=${path##*/}
  case "$name" in
   bg_ss[0-9][0-9].png) ln -sf "$here/current.png" "files/$name" ;;
   *) ln -sf "$path" "files/$name" ;;
  esac
 done
 mount -o bind "$here/files" "$dst"
fi
if [ "$(lipc-get-prop com.lab126.kindlecurator isBookCoverEnabled)" = 1 ]; then
 lipc-set-prop -i com.lab126.kindlecurator enableBookCover 0
fi