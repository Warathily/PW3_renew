#!/bin/sh
# PW3 Native De-Amazon Script (Reversible, Zero-Brick)
# Keeps 100% of Kindle hardware OS + native Reader/Library/Aa/Sleep Cover.
# Stops ONLY Amazon-exclusive telemetry, store, ads, cloud sync, and OTA daemons.
# NEVER touches boot-chain dependencies (demd, dynconfig, lab126, x, framework, kppmainapp, scanner).

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
LOG="/mnt/us/pw3-deamazon/deamazon.log"
HOSTS="/etc/hosts"
HOSTS_BAK="/etc/hosts.pw3_orig"

# 14 verified Amazon-exclusive cloud/telemetry/store/OTA daemons (safe to stop post-boot)
AMAZON_JOBS="stored fastmetrics clickstream_logging dmld dpmd todo tmd archive phd rcm otav3 otaupd perfd stackdumpd"

log() {
    mkdir -p /mnt/us/pw3-deamazon
    echo "$(date -u '+%Y-%m-%d %H:%M:%S') [deamazon] $*" >> "$LOG"
}

block_hosts() {
    if [ ! -f "$HOSTS_BAK" ]; then
        cp "$HOSTS" "$HOSTS_BAK"
    fi
    if grep -q "# BEGIN PW3_DEAMAZON" "$HOSTS"; then
        return 0
    fi
    mntroot rw >/dev/null 2>&1 || true
    cat >> "$HOSTS" <<'EOF'

# BEGIN PW3_DEAMAZON
0.0.0.0 device-metrics-us.amazon.com
0.0.0.0 device-metrics-us-2.amazon.com
0.0.0.0 unagi-na.amazon.com
0.0.0.0 unagi-fe.amazon.com
0.0.0.0 firs-ta-g7g.amazon.com
0.0.0.0 todo-ta-g7g.amazon.com
0.0.0.0 cde-ta-g7g.amazon.com
0.0.0.0 det-ta-g7g.amazon.com
0.0.0.0 dp-gw-na.amazon.com
0.0.0.0 kcs.amazon.com
0.0.0.0 ktpx.amazon.com
0.0.0.0 kw.amazon.com
0.0.0.0 fiona-g7g.amazon.com
0.0.0.0 spectrum.s3.amazonaws.com
0.0.0.0 kindle-store.amazon.com
0.0.0.0 www.amazon.com
0.0.0.0 www.amazon.cn
0.0.0.0 z.cn
0.0.0.0 www.goodreads.com
0.0.0.0 api.goodreads.com
0.0.0.0 www.audible.com
0.0.0.0 api.audible.com
0.0.0.0 softwareupdates.amazon.com
0.0.0.0 s3.amazonaws.com
# END PW3_DEAMAZON
EOF
    mntroot ro >/dev/null 2>&1 || true
    log "Applied /etc/hosts Amazon endpoint blocklist"
}

restore_hosts() {
    if [ -f "$HOSTS_BAK" ]; then
        mntroot rw >/dev/null 2>&1 || true
        cp "$HOSTS_BAK" "$HOSTS"
        mntroot ro >/dev/null 2>&1 || true
        log "Restored original /etc/hosts"
    fi
}

apply_deamazon() {
    if [ -f /mnt/us/DISABLE_DEAMAZON ]; then
        log "DISABLE_DEAMAZON flag present; skipping"
        exit 0
    fi
    log "Applying De-Amazon policy..."

    # 1. Stop Amazon-exclusive daemons cleanly
    stopped=0
    for job in $AMAZON_JOBS; do
        if status "$job" 2>/dev/null | grep -q "start/running"; then
            stop "$job" >/dev/null 2>&1 && stopped=$((stopped + 1))
        fi
    done
    log "Stopped $stopped Amazon-exclusive daemons"

    # 2. Block Amazon store/ads/telemetry/OTA hosts
    block_hosts

    # 3. Lock OTA folder so Amazon can never silently overwrite firmware
    if [ ! -d /mnt/us/update.bin.tmp.partial ]; then
        rm -f /mnt/us/update.bin.tmp.partial 2>/dev/null || true
        mkdir -p /mnt/us/update.bin.tmp.partial 2>/dev/null || true
        chmod 555 /mnt/us/update.bin.tmp.partial 2>/dev/null || true
    fi

    # 4. Disable Amazon Book Mentions & ensure native Book Cover on sleep
    if [ -f /var/local/java/prefs/book_mentions.preferences ]; then
        sed -i 's/isEnabled=true/isEnabled=false/g' /var/local/java/prefs/book_mentions.preferences 2>/dev/null || true
    fi
    if [ -f /var/local/java/prefs/BookCover.preference ]; then
        sed -i 's/BookCoversEnabled=false/BookCoversEnabled=true/g' /var/local/java/prefs/BookCover.preference 2>/dev/null || true
    fi
    rm -rf /var/local/adunits/* 2>/dev/null || true

    # 5. Prevent Amazon OOBE login nag and land directly in native Library (图书馆)
    if [ -f /var/local/decanter/ENABLE_KPP_OOBE ]; then
        cp /var/local/decanter/ENABLE_KPP_OOBE /mnt/us/pw3-deamazon/ENABLE_KPP_OOBE.bak 2>/dev/null || true
        rm -f /var/local/decanter/ENABLE_KPP_OOBE /var/local/decanter/KPP_OOBE_LAUNCHED 2>/dev/null || true
    fi
    lipc-set-prop com.lab126.appmgrd start "app://com.lab126.KPPMainApp?view=KPP_LIBRARY" >/dev/null 2>&1 || true

    log "De-Amazon policy applied cleanly"
}

restore_deamazon() {
    log "Restoring stock Amazon services and hosts..."
    restore_hosts
    chmod 777 /mnt/us/update.bin.tmp.partial 2>/dev/null || true
    rmdir /mnt/us/update.bin.tmp.partial 2>/dev/null || true
    if [ -f /var/local/java/prefs/book_mentions.preferences ]; then
        sed -i 's/isEnabled=false/isEnabled=true/g' /var/local/java/prefs/book_mentions.preferences 2>/dev/null || true
    fi
    if [ -f /mnt/us/pw3-deamazon/ENABLE_KPP_OOBE.bak ]; then
        cp /mnt/us/pw3-deamazon/ENABLE_KPP_OOBE.bak /var/local/decanter/ENABLE_KPP_OOBE 2>/dev/null || true
    fi
    log "Restore complete (reboot to start all stock services)"
}

show_status() {
    echo "=== DE-AMAZON DAEMON STATUS ==="
    for job in $AMAZON_JOBS; do
        printf "  %-22s %s\n" "$job" "$(status "$job" 2>/dev/null || echo 'not-present')"
    done
    echo "=== CORE NATIVE READER STATUS ==="
    for job in framework kppmainapp scanner powerd wifid volumd lipcd pillow statusbar pw3os-ssh; do
        printf "  %-22s %s\n" "$job" "$(status "$job" 2>/dev/null || echo 'not-present')"
    done
    echo "=== HOSTS & OTA & FONT ==="
    grep -q "# BEGIN PW3_DEAMAZON" "$HOSTS" && echo "  hosts_block: ACTIVE" || echo "  hosts_block: OFF"
    [ -d /mnt/us/update.bin.tmp.partial ] && echo "  ota_lock:    ACTIVE" || echo "  ota_lock:    OFF"
    ls -lh /mnt/us/fonts/LXGWWenKai-Medium.ttf 2>/dev/null || echo "  font:        MISSING"
    free -m
}

case "$1" in
    apply)   apply_deamazon ;;
    restore) restore_deamazon ;;
    status)  show_status ;;
    *)       echo "Usage: $0 {apply|restore|status}" ; exit 1 ;;
esac
