from core_stage import *
extra=tarfile.open('core/extra-patch.tar').getnames()
allfiles=files+extra
data=get('cd /opt/amazon/ebook && tar cf - '+' '.join(allfiles))
with tarfile.open(fileobj=BytesIO(data)) as t:
    for f in allfiles:
        path=Path('core/kwis-trial.jar') if f=='lib/KWISClientSDK.jar' else Path('core/patched',f)
        assert t.extractfile(f).read()==path.read_bytes(),f
print('All active JARs matched',len(allfiles))
remote('date; status framework; status kppmainapp; pidof cvm; grep -F ".jar " /proc/self/mountinfo | cut -c1-125')
