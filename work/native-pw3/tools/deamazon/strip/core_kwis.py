from common import *
import tempfile
f='lib/KWISClientSDK.jar'
data=get('cat /opt/amazon/ebook/'+f)
with tempfile.TemporaryDirectory(dir='core') as folder:
 root=Path(folder).resolve()
 (root/'live.jar').write_bytes(data)
 for folder,j in [('one',root/'live.jar'),('two',Path('core/patched',f).resolve())]:
  (root/folder).mkdir()
  subprocess.run(['jar','xf',j],cwd=root/folder,check=True)
 def contents(folder):
  return {p.relative_to(folder):p.read_bytes() for p in folder.rglob('*') if p.is_file()}
 assert contents(root/'one')==contents(root/'two')
 print('All KWIS members identical')
 Path('core/kwis-trial.jar').write_bytes(data)
