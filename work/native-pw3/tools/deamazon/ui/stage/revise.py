from device import remote
import tarfile
with tarfile.open('delta.tgz','w:gz') as tar:
 for file in ['app/KPPMainApp/js/KPPMainApp.js.hbc','opt/amazon/ebook/booklet/settings.jar']:
  tar.add('stage/'+file,arcname='rev/'+file)
remote('cd /opt/pw3-ui && test ! -e rev && tar xzf - && chmod -R go-w rev',stdin=open('delta.tgz','rb'))
remote("""set -e
cd /opt/pw3-ui
f=app/KPPMainApp/js/KPPMainApp.js.hbc
stop kppmainapp
trap 'start kppmainapp || true' EXIT
umount /$f
mv rev/$f $f
sh overlay.sh apply
""")
