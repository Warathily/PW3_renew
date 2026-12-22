from core_stage import *
with tarfile.open('core/extra-patch.tar') as t:
    extra=t.getnames()
assert len(extra)==2
data=get('cd /opt/amazon/ebook && tar cf - '+' '.join(extra))
with tarfile.open(fileobj=BytesIO(data)) as t,tarfile.open('core/extra-live.tar') as old:
    for f in extra:
        assert t.extractfile(f).read()==old.extractfile(f).read()
remote('cd /opt/pw3-core/original && tar xf -',input=data)
remote('cd /opt/pw3-core/trial && tar xf -',stdin=open('core/extra-patch.tar','rb'))
remote('''set -e
cd /opt/pw3-core
cat > extra
while read -r f; do
 cmp "original/$f" "/opt/amazon/ebook/$f"
 chmod 644 "trial/$f"
 test -s "trial/$f"
done < extra
cat extra >> files
stop framework
trap 'start framework' EXIT
while read -r f; do
 mount -o bind "/opt/pw3-core/trial/$f" "/opt/amazon/ebook/$f"
done < extra
date +%y%m%d:%H%M%S > began
cat began
''',input=('\n'.join(extra)+'\n').encode())
