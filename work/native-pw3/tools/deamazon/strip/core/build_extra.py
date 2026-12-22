from pathlib import Path
import subprocess,shutil,tarfile,tempfile
from collections import Counter
def run(*a,**kw):
 return subprocess.run(a,check=True,**kw)
plan=[line.split('\t') for line in Path('extra.tsv').read_text().splitlines()]
targets={(a,b,c):mode for a,b,c,mode in plan}
assert len(targets)==len(plan)
jars=[j for folder in ('lib','booklet') for j in Path(folder).glob('*.jar') if j.stem in {a for a,b,c in targets}]
assert len(jars)==len({a for a,b,c in targets})
run('javac','-XDignore.symbol.file','Trace.java','Patch.java')
def names(j):
 return Counter(s for s in subprocess.check_output(['jar','tf',str(j)],text=True).splitlines() if not s.endswith('/'))
with tempfile.TemporaryDirectory(dir='.') as tmp:
 stage=Path(tmp)
 for j in jars:
  shutil.copytree(Path('raw')/j.stem,stage/j.stem)
 run('java','Patch','extra.tsv',stage)
 for j in jars:
  dest=Path('patched')/j
  dest.parent.mkdir(parents=True,exist_ok=True)
  run('jar','cfM',dest,'-C',stage/j.stem,'.')
  before,after=names(j),names(dest)
  if before!=after: raise ValueError((j,list((before-after).keys())[:8],list((after-before).keys())[:8]))
  unpack=stage/'check'/j.stem
  unpack.mkdir(parents=True)
  run('jar','xf',dest.resolve(),cwd=unpack)
  for entry in before:
   src=Path('raw')/j.stem/entry
   changed=(unpack/entry).read_bytes()!=src.read_bytes()
   assert changed==((j.stem,entry[:-6]) in {(a,b) for a,b,c in targets} and entry.endswith('.class')),entry
 with open('extra-after.txt','wb') as out:
  run('java','-Dfile.encoding=UTF-8','-cp',Path.cwd(),'Trace',*[j.stem for j in jars],cwd=stage/'check',stdout=out)
from moregraph import g
seen=set()
after={}
for line in open('extra-after.txt',encoding='utf8'):
 a,b,c,d,e=line.rstrip('\n').split(' ',4)
 after.setdefault((a,b,c),[]).append((d,e))
stems={j.stem for j in jars}
for (folder,b,c),edges in g.items():
 key=(Path(folder).name,b,c)
 if key[0] not in stems: continue
 new=after.pop(key)
 if key not in targets:
  assert edges==new,key
  continue
 seen.add(key)
 assert edges[0]==new[0]
 assert all((d=='C' and ' <init>(' in e) or (d=='S' and e in ('Offline','')) for d,e in new[1:]),key
assert not after and seen==set(targets)
with tarfile.open('extra-patch.tar','w') as out:
 for j in jars:out.add(Path('patched')/j,arcname=j.as_posix())
print('Verified',len(seen),'methods',len({(a,b) for a,b,c in seen}),'classes',len(jars),'archives')
