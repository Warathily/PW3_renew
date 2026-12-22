from pathlib import Path
Path("stage").mkdir(exist_ok=True)
from lupa.luajit21 import LuaRuntime
from functools import lru_cache
import struct
lua=LuaRuntime(encoding=None)
frames=lua.execute(Path('../../device/opt/pw3-art/studio/delta.lua').read_bytes())
packed=bytearray()
meta=[]
def box(points):
 x,y=zip(*points)
 l,t=max(0,min(x)-8),max(0,min(y)-8)
 return l,t,min(1072,max(x)+16)-l,min(1448,max(y)+16)-t
def area(bs):return sum(w*h for x,y,w,h in bs)
@lru_cache(None)
def split(pts,n):
 best=[box(pts)]
 if n==1:return best
 for axis in [0,1]:
  values=sorted(set(p[axis] for p in pts))
  for a,b in zip(values,values[1:]):
   if b-a<24:continue
   left=tuple(p for p in pts if p[axis]<=a)
   right=tuple(p for p in pts if p[axis]>=b)
   for k in range(1,n):
    trial=split(left,k)+split(right,n-k)
    if area(trial)<area(best):best=trial
 return best
for i in range(1,7):
 fr=frames[i];rows=fr[b'rows']
 old=[tuple(v[j] for j in range(1,5)) for _,v in fr[b'boxes'].items()]
 pts=set();start=len(packed)
 for j in range(1,len(rows)+1):
  pos,val=rows[j][1],rows[j][2]
  y,x=divmod(pos,1088)
  assert 0<len(val)<256 and x+len(val)<=1072 and y<1448
  for xx in range(x,x+len(val)):pts.add((xx//8*8,y//8*8))
  packed+=pos.to_bytes(3,'little')+bytes([len(val)])+val
 boxes=min((split(tuple(sorted(pts)),4),old),key=area)
 for x,y in pts:assert any(l<=x<l+w and t<=y<t+h for l,t,w,h in boxes)
 print(i,len(rows),area(old),area(boxes),round(area(boxes)*100/1072/1448,2))
 meta.append('{first=%d,last=%d,boxes={%s}}'%(start+1,len(packed),','.join('{%d,%d,%d,%d}'%q for q in boxes)))
Path('stage/snow3.bin').write_bytes(packed)
s=Path('before/animate.lua').read_text()
s=s.replace('local frames=dofile("/opt/pw3-art/studio/delta.lua")','''local frames={'''+',\n'.join(meta)+'''}
local file=assert(io.open("/opt/pw3-art/studio/snow3.bin","rb"))
local packed=file:read("*a");file:close()
assert(#packed==frames[6].last)
local function apply(frame,output)
 local p=frame.first
 while p<=frame.last do
  local a,b,c,n=packed:byte(p,p+3)
  local offset=a+b*256+c*65536
  assert(n>0 and p+3+n<=frame.last and offset%1088+n<=1072 and offset<1575424)
  assert(output:seek("set",offset));assert(output:write(packed:sub(p+4,p+3+n)))
  p=p+4+n
 end
end''')
s=s[:s.index(' for _,row in')]+ ' apply(frame,fb)\n'+s[s.index(' local first=marker'):]
s=s.replace('assert(fb:write(raw))','assert(fb:write(raw));raw=nil;collectgarbage()')
Path('stage/animate.lua').write_bytes(s.encode())
