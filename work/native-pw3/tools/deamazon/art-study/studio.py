import os
from pathlib import Path
import io,tarfile,sys,subprocess,shlex
sys.path.insert(0,'../ui')
from device import remote
def read(cmd):return remote(cmd,stdout=subprocess.PIPE).stdout
for op in sys.argv[1:]:
 if op=='save':
  with open("studio-before.tar","xb") as f:f.write(read('tar cf - /opt/pw3-art /etc/upstart/pw3-snow.conf /etc/upstart/pw3-covers.conf /var/local/java/prefs/BookCover.preference /var/local/pw3-art /mnt/us/pw3-art/covers'))
  with open('studio-before.db','xb') as f:f.write(read('sqlite3 /var/local/cc.db ".backup /tmp/art-studio-before.db" && cat /tmp/art-studio-before.db'))
 elif op=='assets':
  for a,b in [('大肥鱼','fish'),('克劳德','cloud')]:
   remote('cat > /mnt/us/pw3-art/'+b+'.png',input=Path(os.environ["PW3_ART"],a+'.png').read_bytes())
 elif op=='push':
  b=io.BytesIO()
  with tarfile.open(fileobj=b,mode='w',format=tarfile.USTAR_FORMAT) as t:
   for p in Path('../../../device/opt/pw3-art/studio').glob('*'): t.add(p,p.name)
  remote('mkdir -p /opt/pw3-art/studio && cd /opt/pw3-art/studio && tar xf -',input=b.getvalue())
 elif op.startswith('tap'):
  x,y=map(int,op[3:].split(','))
  remote('/mnt/us/koreader/luajit - %d %d'%(x,y),input=Path('../ui/tap.lua').read_bytes())
