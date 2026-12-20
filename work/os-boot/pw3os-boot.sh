#!/bin/sh
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
umask 077

LOG="/mnt/us/pw3reader/boot.log"
LOCK="/var/tmp/pw3reader.lock"
LUA="/mnt/us/koreader/luajit"

log() {
  echo "$(date -u '+%Y-%m-%d %H:%M:%S') [pw3os-boot] $*" >> "$LOG"
}

restore_stock_kindle() {
  reason="$1"
  log "Restoring stock Kindle UI: $reason"
  killall -CONT awesome 2>/dev/null || true
  lipc-set-prop com.lab126.pillow disableEnablePillow enable 2>/dev/null || true
  rm -f /mnt/us/DONT_START_FRAMEWORK
  if ! status framework 2>/dev/null | grep -q "start/running"; then
    start framework 2>/dev/null || true
  fi
  sleep 2
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null || true
}

# 1. Emergency USB bypass: drop DISABLE_PW3OS on /mnt/us to boot stock Kindle
if [ -f /mnt/us/DISABLE_PW3OS ]; then
  log "DISABLE_PW3OS detected; booting stock Kindle"
  if [ -f /mnt/us/DONT_START_FRAMEWORK ]; then
    restore_stock_kindle "DISABLE_PW3OS"
  fi
  exit 0
fi

# 2. Only auto-takeover on boot when DONT_START_FRAMEWORK is active (PW3 OS boot mode)
if [ ! -f /mnt/us/DONT_START_FRAMEWORK ]; then
  log "DONT_START_FRAMEWORK not set; staying in stock Kindle mode"
  exit 0
fi

# Wait briefly for /mnt/us/pw3reader and devices
i=0
while [ $i -lt 20 ]; do
  [ -x "$LUA" ] && [ -f /mnt/us/pw3reader/src/app.lua ] && [ -e /dev/fb0 ] && [ -e /dev/input/event1 ] && break
  sleep 1
  i=$((i + 1))
done

if [ ! -x "$LUA" ] || [ ! -f /mnt/us/pw3reader/src/app.lua ]; then
  restore_stock_kindle "missing luajit or app.lua"
  exit 1
fi

# Single-instance guard
if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK" 2>/dev/null)" 2>/dev/null; then
  log "Already running (pid=$(cat "$LOCK")), exiting"
  exit 0
fi
echo "$$" > "$LOCK"

cleanup() {
  rm -f "$LOCK"
}
trap cleanup EXIT

cd /mnt/us/pw3reader || { restore_stock_kindle "cd failed"; exit 1; }
unset LUA_INIT LUA_CPATH
export LD_LIBRARY_PATH="/mnt/us/koreader/libs"
export LUA_PATH='./src/?.lua;/mnt/us/koreader/?.lua'
export LUA_CPATH='/mnt/us/koreader/?.so'
export PW3OS_BOOT_MODE=1

# Wait briefly for X/awesome/blanket splash settle
sleep 2
lipc-set-prop com.lab126.pillow disableEnablePillow disable 2>/dev/null || true
killall -STOP awesome 2>/dev/null || true

# Crash-loop protection: max 3 unexpected exits within 60 seconds
crashes=0
window_start=$(date +%s)

while true; do
  if [ -f /mnt/us/DISABLE_PW3OS ]; then
    restore_stock_kindle "DISABLE_PW3OS appeared"
    exit 0
  fi

  log "Starting PW3 OS app.lua"
  "$LUA" src/app.lua >> "$LOG" 2>&1
  rc=$?
  log "app.lua exited with code=$rc"

  if [ "$rc" -eq 42 ]; then
    # User explicitly requested switching to native Kindle UI
    restore_stock_kindle "user switch (rc=42)"
    exit 0
  fi

  if [ "$rc" -eq 43 ]; then
    # User explicitly requested device reboot
    log "Rebooting device by user request (rc=43)"
    sync
    reboot
    exit 0
  fi

  now=$(date +%s)
  if [ $((now - window_start)) -gt 60 ]; then
    crashes=0
    window_start=$now
  fi
  crashes=$((crashes + 1))

  if [ "$crashes" -ge 3 ]; then
    echo "$(date -u) PW3 OS crashed 3 times within 60s (last rc=$rc); auto-falling back to stock Kindle" >> /mnt/us/pw3reader/boot_failsafe.log
    restore_stock_kindle "3 crashes in 60s"
    exit 1
  fi

  sleep 1
done
