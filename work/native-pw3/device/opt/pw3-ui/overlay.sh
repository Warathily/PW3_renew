#!/bin/sh
set -eu
cd /opt/pw3-ui
files="
/app/KPPMainApp/js/KPPMainApp.js.hbc
/app/KPPMainApp/locale/zh_CN/LC_MESSAGES/mainapp.mo
/opt/amazon/ebook/booklet/settings.jar
/opt/amazon/ebook/lib/settings-zh.jar
/usr/share/webkit-1.0/pillow/javascripts/quick_actions_items.js
/usr/share/webkit-1.0/pillow/javascripts/quick_actions_provider.js
/usr/share/webkit-1.0/pillow/javascripts/quick_actions_lipc_event_handler.js
/usr/share/webkit-1.0/pillow/javascripts/search_bar.js"
case "$1" in
apply)
  grep -Fxq "System Software Version: 002-juno_16020101_muscat_wario-409747" /etc/version.txt || exit 0
  [ ! -e DISABLED ] && [ ! -e /mnt/us/DISABLE_PW3_UI ] || exit 0
  for f in $files; do test -s ".$f" && test -f "$f" || exit 1; done
  for f in $files; do
    if ! grep -Fq " $f " /proc/mounts; then
      mount -o bind "/opt/pw3-ui$f" "$f" || { sh ./overlay.sh undo; exit 1; }
    fi
  done ;;
undo)
  for f in $files; do
    if grep -Fq " $f " /proc/mounts; then umount "$f"; fi
  done ;;
disable)
  touch DISABLED
  echo "Disabled for next boot" ;;
*) exit 2 ;;
esac