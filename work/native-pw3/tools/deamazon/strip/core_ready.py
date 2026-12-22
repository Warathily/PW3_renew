from common import *
import time
for i in range(30):
 output=get('status framework; status kppmainapp; status scanner').decode()
 if output.count('start/running')==3:
  print(output)
  break
 time.sleep(4)
else:
 raise RuntimeError(output)
pid=output.splitlines()[1].split()[-1]
assert pid.isdecimal()
remote('grep -E "KPPMainAppV2|libKSDKLibrary.so" /proc/'+pid+'/maps | head -6; date; df -k /')
