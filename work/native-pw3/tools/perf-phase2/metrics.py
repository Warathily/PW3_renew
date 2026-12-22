from pathlib import Path
import subprocess as sp,zipfile,sys
jar='EInkFastMetricService.jar'
source=Path('../deamazon/strip/core/lib')/jar
name='com/amazon/kindle/fastmetrics/restricted/FastMetricsServiceImpl.class'
if '--live' in sys.argv:
 live=Path('before/opt/amazon/ebook/lib')/jar
 assert live.read_bytes()==source.read_bytes()
target=Path('stage')/jar
def inspect(path):
 return sp.check_output(['javap','-classpath',str(path),'-c','-p',name[:-6].replace('/','.')])
assert b'http://127.0.0.1:7668/command/' in inspect(source)
sp.run(['javac','-XDignore.symbol.file','Metrics.java'],check=True)
with zipfile.ZipFile(source) as z:
 Path('before.class').write_bytes(z.read(name))
 sp.run(['java','Metrics','before.class','after.class'],check=True)
 with zipfile.ZipFile(target,'w') as out:
  for entry in z.infolist():
   data=z.read(entry)
   out.writestr(entry,Path('after.class').read_bytes() if entry.filename==name else data)
with zipfile.ZipFile(source) as a,zipfile.ZipFile(target) as b:
 assert a.namelist()==b.namelist()
 assert [k for k in a.namelist() if a.read(k)!=b.read(k)]==[name]
body=inspect(target).replace(b"\r",b"").split(b'private synchronized boolean Gj(java.lang.String);')[1].split(b'\n\n')[0]
assert b'iconst_0' in body and b'ireturn' in body and b'invoke' not in body
print(body)
