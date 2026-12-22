local ffi=require("ffi")
local C=ffi.C
package.path="/mnt/us/koreader/?.lua;"..package.path
package.cpath="/usr/lib/lua/?.so;"..package.cpath
require('ffi/posix_h')
require('ffi/mxcfb_kindle_h')
local lfs=assert(package.loadlib('/mnt/us/koreader/libs/libkoreader-lfs.so','luaopen_lfs'))()
local lipc=assert(require('liblipclua').init('com.pw3.snow'))
local function get(source,name)
 local ok,v=pcall(lipc.get_string_property,lipc,source,name)
 if ok then return v end
end
local function screen()
 if lfs.attributes('/mnt/us/pw3-art/DISABLE') then return false end
 if lfs.symlinkattributes('/tmp/pw3-scenes/current.png','target')~='snow.png' then return false end
 local app=get('com.lab126.appmgrd','activeApp')
 return app and app~='' and app~='com.lab126.booklet.reader' and get('com.lab126.powerd','state')=='screenSaver'
end
local function read(path)
 local f=io.open(path,'r');if not f then return end
 local line=f:read('*l');f:close();return line
end
local function geometry()
 local p='/sys/class/graphics/fb0/'
 return read(p..'name')=='mxc_epdc_fb' and read(p..'bits_per_pixel')=='8'
  and read(p..'stride')=='1088' and read(p..'virtual_size')=='1088,6144'
  and read(p..'pan')=='0,0' and read(p..'rotate')=='3'
end
local frames={{first=1,last=6033,boxes={{24,64,224,816},{352,24,688,464},{544,776,240,176},{784,536,272,144}}},
{first=6034,last=12068,boxes={{32,64,216,840},{344,56,288,368},{672,64,376,616},{552,792,224,184}}},
{first=12069,last=18095,boxes={{560,792,216,208},{104,40,536,296},{24,408,224,528},{672,0,384,656}}},
{first=18096,last=24109,boxes={{16,120,224,816},{344,40,304,320},{664,0,392,688},{560,816,224,208}}},
{first=24110,last=30092,boxes={{16,80,216,744},{360,56,288,328},{656,0,392,776},{552,840,232,208}}},
{first=30093,last=36086,boxes={{16,80,224,776},{360,16,648,384},{736,400,320,320},{544,744,240,304}}}}
local file=assert(io.open("/opt/pw3-art/studio/snow3.bin","rb"))
local packed=file:read("*a");file:close()
assert(#packed==frames[6].last)
local bytes=ffi.cast("const uint8_t*",packed)
local function apply(frame,output)
 local p=frame.first
 while p<=frame.last do
  local a,b,c,n=packed:byte(p,p+3)
  local offset=a+b*256+c*65536
  assert(n>0 and p+3+n<=frame.last and offset%1088+n<=1072 and offset<1575424)
  ffi.copy(output+offset,bytes+p+3,n)
  p=p+4+n
 end
end
if not geometry() or not screen() then lipc:close();return end
local length=1575424
local fd=C.open('/dev/fb0',C.O_RDWR)
assert(fd>=0)
local ptr=C.mmap(nil,length,bit.bor(C.PROT_READ,C.PROT_WRITE),C.MAP_SHARED,fd,0)
assert(tonumber(ffi.cast('intptr_t',ptr))~=C.MAP_FAILED)
local fb=ffi.cast('uint8_t*',ptr)
local u=ffi.new("struct mxcfb_update_data[1]")
local m=ffi.new("struct mxcfb_update_marker_data[1]")
local data=u[0]
data.temp=C.TEMP_USE_AUTO
data.waveform_mode=C.WAVEFORM_MODE_GC16
data.update_mode=C.UPDATE_MODE_PARTIAL
data.hist_bw_waveform_mode=C.WAVEFORM_MODE_DU
data.hist_gray_waveform_mode=C.WAVEFORM_MODE_GC16
local marker=10000
local function draw(frame)
 apply(frame,fb)
 local first=marker+1
 for _,box in ipairs(frame.boxes) do
  marker=marker+1
  data.update_marker=marker
  local r=data.update_region
  r.left,r.top,r.width,r.height=unpack(box)
  assert(C.ioctl(fd,C.MXCFB_SEND_UPDATE,u)>=0)
 end
 for i=first,marker do
  m[0].update_marker=i
  assert(C.ioctl(fd,C.MXCFB_WAIT_FOR_UPDATE_COMPLETE,m)>=0)
 end
end
local function now()
 local f=assert(io.open("/proc/uptime"))
 local t=f:read("*n");f:close();return t
end
local function play()
for round=1,3 do
 for _,id in ipairs({2,3,4,5,6,1}) do
  local start=now()
  if not geometry() or not screen() then return end
  if round==1 and id==2 then
   local f=assert(io.open("/mnt/us/pw3-art/2.raw","rb"))
   local raw=f:read("*a");f:close();assert(#raw==1575424)
   if not geometry() or not screen() then return end
   ffi.copy(fb,raw,length);raw=nil;collectgarbage()
   assert(os.execute("/mnt/us/koreader/fbink -q -w -s top=0,left=0,width=1072,height=1448 -W GC16 >/dev/null 2>&1")==0)
  else draw(frames[id]) end
  local f=assert(io.open("/tmp/pw3-snow-frame","w"));f:write(round," ",id,"\n");f:close()
  C.poll(nil,0,math.max(100,math.floor((start+2-now())*1000)))
 end
end

end
local ok,err=pcall(play)
C.munmap(ptr,length)
C.close(fd)
lipc:close()
assert(ok,err)
