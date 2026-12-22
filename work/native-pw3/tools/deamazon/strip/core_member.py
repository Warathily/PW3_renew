from common import *
from io import BytesIO
files=['app/lib/libKSDKLibrary.so','app/bin/KPPMainAppV2']
def compare(folder):
 data=get('cd / && tar cf - '+' '.join(files))
 with tarfile.open(fileobj=BytesIO(data)) as t:
  for f in files:
   if t.extractfile(f).read()!=Path(folder,f).read_bytes():raise RuntimeError(f)
 print('Both files match',folder,flush=True)
if __name__=='__main__':
 compare('core')
 remote("""set -e
 cd /opt/pw3-core
 mkdir membership
 cd membership
 tar xf -
 chmod 755 app/lib/libKSDKLibrary.so app/bin/KPPMainAppV2
 mkdir -p old/app/bin old/app/lib
 for f in app/lib/libKSDKLibrary.so app/bin/KPPMainAppV2; do
  test -s "$f"
  ln "/$f" "old/$f"
 done
 """,stdin=open('core/membership.tar','rb'))
 remote("""set -e
 cd /opt/pw3-core/membership
 stop kppmainapp
 trap 'start kppmainapp' EXIT
 sleep 2
 for f in app/lib/libKSDKLibrary.so app/bin/KPPMainAppV2; do
  mount -o bind "/opt/pw3-core/membership/$f" "/$f"
 done
 date +%y%m%d:%H%M%S > began
 cat began
 """)
 compare('core/membership')
