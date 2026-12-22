if __debug__:raise RuntimeError('Use python -O')
from device import remote
from pathlib import Path
from hermes_dec.parsers.hbc_file_parser import HBCReader
from hermes_dec.parsers.hbc_bytecode_parser import parse_hbc_bytecode
import subprocess,struct
work=Path('../strip/menu')
path='/app/KPPMainApp/js/KPPMainApp.js.hbc'
before=work/'before.hbc'
def check(condition):
 if not condition: raise ValueError('Unexpected context menu bytecode')
def parse(p):
 h=HBCReader()
 with p.open('rb') as f:h.read_whole_file(f)
 return h
def trial(file):
 remote('''set -e
 cd /opt/pw3-ui/menu
 cat > next.hbc
 chmod 644 next.hbc
 stop kppmainapp
 trap 'start kppmainapp' EXIT
 sleep 3
 f=/app/KPPMainApp/js/KPPMainApp.js.hbc
 if grep -Fq " /opt/pw3-ui/menu/live.hbc $f " /proc/self/mountinfo; then umount "$f"; fi
 mv next.hbc live.hbc
 mount -o bind /opt/pw3-ui/menu/live.hbc "$f"
 ''',stdin=file.open('rb'))
if __name__=='__main__':
 raw=remote('cat '+path,stdout=subprocess.PIPE).stdout
 check(raw==Path('stage'+path).read_bytes())
 with before.open('xb') as f:f.write(raw)
 h=parse(before)
 f=h.function_headers[9165]
 check(h.strings[f.functionName]=='ContextMenuItem' and h.strings[45]=='id' and h.strings[163]=='label')
 check(sum(g.offset==f.offset for g in h.function_headers)==1)
 data=bytearray(raw)
 pos=f.offset+0x118
 check(data[pos+4]==163)
 data[pos+4]=45
 file=work/'inspect.hbc'
 file.write_bytes(data)
 trial(file)
