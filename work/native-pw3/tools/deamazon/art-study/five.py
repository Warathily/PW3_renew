import os
import sys,subprocess,tarfile,io
from pathlib import Path
sys.path.insert(0,'../ui')
from device import remote
if sys.argv[1]=='backup':
 with open('before-five.tar','xb') as f:remote('tar cf - /opt/pw3-art/studio /var/local/pw3-art /mnt/us/pw3-art/covers /mnt/us/system/thumbnails',stdout=f)
 with open('before-five.db','xb') as f:remote('sqlite3 /var/local/cc.db ".backup /tmp/before-five.db" && cat /tmp/before-five.db',stdout=f)
 b=io.BytesIO()
 with tarfile.open(fileobj=b,mode='w',format=tarfile.USTAR_FORMAT) as t:
  for n,id in zip(["Qwen娘","GPT娘","Gemini娘","Grok娘","GLM娘"],["qwen","gpt","gemini","grok","glm"]):t.add(Path(os.environ["PW3_ART"],n+".png"),id+".png")
 remote('cd /mnt/us/pw3-art && tar xf -',input=b.getvalue())
else:
 for name in ['settings','sample','render','cover','paint']:
  p=Path('../../../device/opt/pw3-art/studio',name+'.lua')
  remote('cd /opt/pw3-art/studio && cat > '+p.name+'.new && mv '+p.name+'.new '+p.name,input=p.read_bytes())
