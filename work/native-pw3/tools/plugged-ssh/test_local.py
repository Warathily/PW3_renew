"""Exercise the device shell branches offline, with all LIPC commands replaced."""
from pathlib import Path
import subprocess
import tempfile
import os

base=Path(__file__).parent.resolve()
src=(base/'wake.sh').read_text()
assert src.count('/sys/class/power_supply/max77696-charger/online')==1
src=src.replace('/sys/class/power_supply/max77696-charger/online','./online')
stub="""
lipc-get-prop() { [ "$1 $2" = 'com.lab126.powerd state' ] || return 50; cat ./state; }
lipc-set-prop() {
 [ "$*" = '-i com.lab126.powerd wakeUp 1' ] || return 51
 echo wake >> ./calls
 [ "$simulate" = 'stuck' ] || echo active > ./state
}
sleep() { :; }
"""
for state,online,mode,simulate,rc,count in [
 ('screenSaver',0,'wake','',3,0),
 ('screenSaver',1,'wake','',0,1),
 ('readyToSuspend',1,'wake','',0,1),
 ('active',0,'wake','',0,0),
 ('active',1,'wake','',0,0),
 ('screenSaver',1,'status','',0,0),
 ('screenSaver',1,'wake','stuck',5,1),
 ('unknown',1,'wake','',4,0)]:
 with tempfile.TemporaryDirectory(dir=base) as d:
  root=Path(d)
  (root/'online').write_bytes(f'{online}\n'.encode())
  (root/'state').write_bytes(f'{state}\n'.encode())
  (root/'calls').touch()
  run=subprocess.run([os.environ.get('PW3_BASH','bash'),'-s','--',mode],cwd=root,input=(stub+src).encode(),capture_output=True,env={**os.environ,'simulate':simulate})
  assert run.returncode==rc and len((root/'calls').read_text().splitlines())==count,run
  print(state,online,mode,simulate,'ok')
