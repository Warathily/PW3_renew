from pathlib import Path
import re
out=Path('stage');out.mkdir(exist_ok=True)
guard=Path('guard.sh').read_text().rstrip()+'\n'
for name in ['fastmetrics','dmld','clickstream_logging','phd','dpmd']:
 p=Path('before',name+'.conf')
 s=p.read_bytes().decode()
 assert s.count('start on ')==1
 if 'pre-start script\n' in s:
  s=s.replace('pre-start script\n','pre-start script\n'+guard,1)
 else:
  pos=re.search(r'^(exec |script\n)',s,re.M).start()
  s=s[:pos]+'pre-start script\n'+guard+'end script\n\n'+s[pos:]
 (out/p.name).write_bytes(s.encode())
s=Path('before/book.lua').read_bytes()
assert s.count(b'"compression","0"')==1
(out/'book.lua').write_bytes(s.replace(b'"compression","0"',b'"compression","1"'))
