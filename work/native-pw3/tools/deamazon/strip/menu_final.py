from common import *
folder=Path('menu')
path='/app/KPPMainApp/js/KPPMainApp.js.hbc'
if get('cat /opt/pw3-ui'+path)!=(folder/'before.hbc').read_bytes():raise ValueError('old overlay')
if get('cat '+path)!=(folder/'filtered.hbc').read_bytes():raise ValueError('trial overlay')
remote("""set -e
cd /opt/pw3-ui/menu
cat > restore-all.sh
sh -n restore-all.sh
f=/opt/pw3-ui/app/KPPMainApp/js/KPPMainApp.js.hbc
grep -Fq " /opt/pw3-ui/menu/live.hbc /app/KPPMainApp/js/KPPMainApp.js.hbc " /proc/self/mountinfo
cmp live.hbc /app/KPPMainApp/js/KPPMainApp.js.hbc
if [ ! -f before.hbc ]; then ln "$f" before.hbc; fi
cmp "$f" before.hbc
if [ ! -f "$f.menu" ]; then ln live.hbc "$f.menu"; fi
cmp "$f.menu" live.hbc
stop kppmainapp
trap "start kppmainapp" EXIT
sleep 4
umount /app/KPPMainApp/js/KPPMainApp.js.hbc
mv -f "$f.menu" "$f"
cmp live.hbc "$f"
sync
trap - EXIT
reboot
""",input=Path('menu_restore_all.sh').read_text().encode())
