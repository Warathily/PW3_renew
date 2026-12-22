#!/bin/sh
base=/opt/pw3-art/studio
cd /tmp/pw3-scenes || exit 1
last=
ui=
select_image(){
 ln -sf "$1" next.png && mv -f next.png current.png
}
while :; do
 app=$(lipc-get-prop com.lab126.appmgrd activeApp)
 if [ "$app" = com.lab126.booklet.reader ]; then
  ctx=$(lipc-get-prop com.lab126.appmgrd activeContext)
  if [ -n "$ctx" ] && { [ "$ctx" != "$last" ] || [ /var/local/pw3-art/selection -nt book.png ]; }; then
   if /mnt/us/koreader/luajit "$base/book.lua" "$ctx" && [ "$ctx" = "$(lipc-get-prop com.lab126.appmgrd activeContext)" ]; then
    select_image book.png
    last="$ctx"
   else
    select_image snow.png
    last=
   fi
  fi
 elif [ -n "$app" ];then
  if [ -n "$last" ] || [ "$(readlink current.png)" != snow.png ];then select_image snow.png;fi
  last=
 fi
 if [ "$app" = com.lab126.booklet.settings ]; then
  if [ -z "$ui" ] || ! kill -0 "$ui" 2>/dev/null;then
   win=$(DISPLAY=:0.0 xwininfo -root -tree | awk '/ID:com.lab126.booklet.settings_/ && /1072x1232/ && /IsViewable/ {print $1;exit}')
   if [ -n "$win" ];then
    LD_PRELOAD=/usr/lib/libfreetype.so:/usr/lib/libpangocairo-1.0.so /mnt/us/koreader/luajit "$base/settings.lua" "$win" >/tmp/pw3-art-ui.log 2>&1 &
    ui=$!
   fi
  fi
 fi
 if [ "$app" != "$(lipc-get-prop com.lab126.appmgrd activeApp)" ];then usleep 250000;continue;fi
 wait=35
 if [ "$app" = com.lab126.booklet.settings ]; then
  if [ -n "$ui" ] && kill -0 "$ui" 2>/dev/null; then wait=30; else wait=2; fi
 elif [ "$app" = com.lab126.booklet.reader ] && [ -z "$last" ]; then wait=3
 fi
 lipc-wait-event -s "$wait" com.lab126.appmgrd appStarted,appStateChange,historyChange >/dev/null 2>&1
 usleep 280000
done