    # Keep manual starts available. Follow the existing local policy only when mounted.
    if [ -n "$UPSTART_EVENTS" ] && [ -x /mnt/us/pw3-deamazon/deamazon.sh ] && [ ! -f /mnt/us/DISABLE_DEAMAZON ]; then
        stop
        exit 0
    fi
