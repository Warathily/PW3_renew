from device import remote
f='app/KPPMainApp/js/KPPMainApp.js.hbc'
remote('cd /opt/pw3-ui && cat > rev/home.hbc && chmod 644 rev/home.hbc',stdin=open('stage/'+f,'rb'))
remote("""set -e
cd /opt/pw3-ui
f=app/KPPMainApp/js/KPPMainApp.js.hbc
stop kppmainapp
trap 'start kppmainapp || true' EXIT
umount /$f
mv rev/home.hbc $f
sh overlay.sh apply
""")
