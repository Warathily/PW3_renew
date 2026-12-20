#!/bin/sh
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
umask 077
cd /mnt/us/pw3reader || exit 1
unset LD_LIBRARY_PATH LUA_INIT LUA_CPATH
export LUA_PATH='./src/?.lua;/mnt/us/koreader/?.lua'
lua=/mnt/us/koreader/luajit
case "$1" in
 --self-test) "$lua" src/app.lua "$1" && LD_LIBRARY_PATH= /usr/bin/curl -q -V; exit $? ;;
 --smoke-render) exec "$lua" src/app.lua "$1" ;;
 '') ;;
 *) exit 2 ;;
esac
lock=/var/tmp/pw3reader.lock
dump=/var/tmp/pw3reader-fb.dump
bl=/sys/class/backlight/max77696-bl/brightness
exec 2>>last_error.log
(set -C; echo "$$" > "$lock") || exit 1
dumping= pending= child= stopped= started= disabled= cleaned= stage=snapshot
cleanup() {
    rc=$?
    trap - EXIT
    trap '' INT TERM HUP
    [ -z "$cleaned" ] || return
    cleaned=1
    if [ -n "$child" ] && kill -0 "$child" 2>/dev/null; then
        kill -TERM "$child"
        sleep 1
        kill -KILL "$child" 2>/dev/null
        wait "$child" 2>/dev/null
    fi
    if [ "$stopped" = 1 ] && [ "$(pidof awesome)" = "$wm" ]; then killall -CONT awesome; fi
    if [ "$started" = 1 ]; then cat "$dump" > /dev/fb0; fi
    if [ "$dumping" = 1 ]; then rm -f "$dump"; fi
    if [ "$disabled" = 1 ]; then lipc-set-prop com.lab126.pillow disableEnablePillow enable; fi
    if [ -f /var/tmp/pw3reader-light ] && [ "$started" = 1 ]; then
        lipc-set-prop com.lab126.powerd flIntensity "$fl"
        echo "$brightness" > "$bl"
        rm -f /var/tmp/pw3reader-light
    fi
    if [ "$disabled" = 1 ]; then lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home; fi
    [ "$rc" = 0 ] || [ "$rc" = 42 ] || [ "$rc" = 43 ] || echo "$(date) exit=$rc stage=$stage" >&2
    rm -f "$lock.state" "$lock"
    if [ "$rc" = 43 ]; then sync; reboot; fi
    exit "$rc"
}
trap cleanup EXIT
signal() {
    if [ "$critical" = 1 ]; then pending=$1; else exit "$1"; fi
}
checkpoint() {
    critical=
    [ -z "$pending" ] || exit "$pending"
}
critical=
trap 'signal 130' INT
trap 'signal 143' TERM
trap 'signal 129' HUP
wm=$(pidof awesome) || exit 1
case "$wm" in ''|*[!0-9]*) exit 1;; esac
state=$(sed -n 's/^State:[[:space:]]*\([A-Z]\).*/\1/p' "/proc/$wm/status" 2>/dev/null)
case "$state" in R|S|D) ;; *) echo "awesome unavailable or already stopped (wm=$wm state=$state)" >&2; exit 1;; esac
fl=$(lipc-get-prop -i com.lab126.powerd flIntensity) || exit 1
brightness=$(cat "$bl") || exit 1
case "$fl:$brightness" in :*|*:|*[!0-9:]*) exit 1;; esac
echo "$wm $state $fl $brightness" > "$lock.state" || exit 1
mkdir -p data || exit 1
rm -f /var/tmp/pw3reader-light
dumping=1
cat /dev/fb0 > "$dump" && [ -s "$dump" ] || exit 1
critical=1
stage=pillow
lipc-set-prop com.lab126.pillow disableEnablePillow disable || exit 1
disabled=1
stage=awesome
killall -STOP awesome || exit 1
stopped=1
grep -q '^State:.*T' "/proc/$wm/status" || exit 1
stage=reader
started=1
"$lua" src/app.lua &
child=$!
checkpoint
wait "$child"
rc=$?
child=
exit "$rc"
