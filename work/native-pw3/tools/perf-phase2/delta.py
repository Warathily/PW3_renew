import numpy as np
from pathlib import Path
def pack(frames,dest):
 assert len(frames)==6 and all(len(x)==1088*1448 for x in frames)
 out=['return {']
 for i,frame in enumerate(frames):
  a=np.frombuffer(frames[i-1],dtype='u1').reshape(1448,1088)
  b=np.frombuffer(frame,dtype='u1').reshape(1448,1088)
  y,x=np.where(a[:,:1072]!=b[:,:1072])
  assert 0<len(y)<50000
  shadow=a.copy()
  out.append('{rows={')
  for t in np.unique(y):
   line=x[y==t]
   for part in np.split(line,np.where(np.diff(line)>8)[0]+1):
    l,r=int(part[0]),int(part[-1])+1
    shadow[t,l:r]=b[t,l:r]
    out.append('{%d,"%s"},'%(t*1088+l,''.join('\\%03d'%v for v in b[t,l:r])))
  assert np.array_equal(shadow[:,:1072],b[:,:1072])
  out.append('},boxes={')
  boxes=[]
  for key in np.unique(y//160*10+x//216):
   mask=(y//160*10+x//216)==key
   xx,yy=x[mask],y[mask]
   boxes.append((max(0,int(xx.min())//8*8-8),max(0,int(yy.min())//8*8-8),min(1072,int(xx.max())//8*8+16),min(1448,int(yy.max())//8*8+16)))
  def area(q):return (q[2]-q[0])*(q[3]-q[1])
  def cost(q,r):
   z=(min(q[0],r[0]),min(q[1],r[1]),max(q[2],r[2]),max(q[3],r[3]))
   return area(z)-area(q)-area(r),z,q,r
  while len(boxes)>1:
   c,z,q,r=min(cost(q,r) for j,q in enumerate(boxes) for r in boxes[:j])
   if len(boxes)<=4 and c>3000:break
   boxes.remove(q);boxes.remove(r);boxes.append(z)
  covered=np.zeros_like(x,dtype=bool)
  for l,t,r,d in boxes:
   covered|=(x>=l)&(x<r)&(y>=t)&(y<d)
   out.append('{%d,%d,%d,%d},'%(l,t,r-l,d-t))
  assert covered.all()
  print(i+1,len(x),len(boxes),round(sum(map(area,boxes))/1072/1448*100,2))
  out.append('}},')
 dest.write_bytes(('\n'.join(out)+'}').encode())
if __name__=='__main__':
 from PIL import Image
 fs=sorted(Path('../deamazon/art-study/鲸与初雪/交付/六帧').glob('*.png'))
 frames=[]
 for f in fs:
  im=Image.open(f);assert im.size==(1072,1448) and im.mode=='L',im.mode
  frames.append(np.pad(np.asarray(im),((0,0),(0,16))).tobytes())
 pack(frames,Path('fixture.lua'))
