from common import *
from io import BytesIO
base='/opt/pw3-core'
with tarfile.open('core/patch.tar') as t:
    files=t.getnames()
    assert len(files)==10
    for f in files:
        assert f in [p.relative_to('core/patched').as_posix() for p in Path('core/patched').rglob('*.jar')]
        assert t.extractfile(f).read()==Path('core/patched',f).read_bytes()
if __name__=='__main__':
    cmd='cd /opt/amazon/ebook && tar cf - '+' '.join(files)
    data=get(cmd)
    with tarfile.open(fileobj=BytesIO(data)) as t,tarfile.open('core/original.tar') as old:
        for f in files:
            assert t.extractfile(f).read()==old.extractfile(f).read(),f
    print('Live originals matched',len(files),flush=True)
    remote('set -e; mkdir -m 700 '+base+'; cd '+base+'; mkdir original trial; cd original; tar xf -',input=data)
    remote('set -e; cd '+base+'/trial; tar xf -',stdin=open('core/patch.tar','rb'))
    remote('set -e; cd '+base+'''; cat > files
while read -r f; do
 cmp "original/$f" "/opt/amazon/ebook/$f"
 test -s "trial/$f"
 chmod 644 "trial/$f"
done < files
df -k /''',input=('\n'.join(files)+'\n').encode())
