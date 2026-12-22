import os
import json,subprocess,sys
from pathlib import Path
def get(cmd,body=None):
 return subprocess.run("ssh -o BatchMode=yes -o ConnectTimeout=5 -o UserKnownHostsFile=../../PW3_known_hosts -o StrictHostKeyChecking=yes -p 2222".split() + ["root@" + os.environ["PW3_HOST"]]+[cmd],input=body,stdout=subprocess.PIPE,check=True,timeout=150).stdout
def probe(name,code):
 data=get('/mnt/us/koreader/luajit -',(Path('probe.lua').read_text()+ '\n'+code).encode())
 rec=json.loads(data);Path(name+'.json').write_bytes(data);return rec
if __name__=='__main__':
 name=sys.argv[1]
 if name=='memory':
  x=probe(name,'emit(snap(true))');print(len(x['procs']),x['done']-x['start'],x['disk'].keys(), sorted([(p.get('pss',0),p['name']) for p in x['procs'].values()],reverse=True)[:8])
 else:
  x=probe(name,Path(sys.argv[2]).read_text());print(x.keys(),x.get('events',''))
