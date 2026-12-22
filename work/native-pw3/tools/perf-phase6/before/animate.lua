local ffi=require("ffi")
local C=ffi.C
dofile("/mnt/us/koreader/ffi/mxcfb_kindle_h.lua")
ffi.cdef[[
int ioctl(int,unsigned long,...);

int open(const char*,int,...); int poll(void*,unsigned long,int);
]]
local frames={{first=1,last=6033,boxes={{24,64,224,816},{352,24,688,464},{544,776,240,176},{784,536,272,144}}},
{first=6034,last=12068,boxes={{32,64,216,840},{344,56,288,368},{672,64,376,616},{552,792,224,184}}},
{first=12069,last=18095,boxes={{560,792,216,208},{104,40,536,296},{24,408,224,528},{672,0,384,656}}},
{first=18096,last=24109,boxes={{16,120,224,816},{344,40,304,320},{664,0,392,688},{560,816,224,208}}},
{first=24110,last=30092,boxes={{16,80,216,744},{360,56,288,328},{656,0,392,776},{552,840,232,208}}},
{first=30093,last=36086,boxes={{16,80,224,776},{360,16,648,384},{736,400,320,320},{544,744,240,304}}}}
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
end
local fb=assert(io.open("/dev/fb0","r+b"))
fb:setvbuf("no")
local fd=C.open("/dev/fb0",2)
assert(fd>=0)
local u=ffi.new("struct mxcfb_update_data[1]")
local m=ffi.new("struct mxcfb_update_marker_data[1]")
local data=u[0]
data.temp=C.TEMP_USE_AUTO
data.waveform_mode=C.WAVEFORM_MODE_GC16
data.update_mode=C.UPDATE_MODE_PARTIAL
data.hist_bw_waveform_mode=C.WAVEFORM_MODE_DU
data.hist_gray_waveform_mode=C.WAVEFORM_MODE_GC16
local marker=10000
local function screen()
 local f=io.popen([[lipc-get-prop com.lab126.powerd state; readlink /tmp/pw3-scenes/current.png; lipc-get-prop com.lab126.appmgrd activeApp; test ! -e /mnt/us/pw3-art/DISABLE && echo enabled]])
 local state,scene,app,flag=f:read("*l","*l","*l","*l");f:close()
 return state=="screenSaver" and scene=="snow.png" and app and app~="" and app~="com.lab126.booklet.reader" and flag=="enabled"
end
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
for round=1,3 do
 for _,id in ipairs({2,3,4,5,6,1}) do
  local start=now()
  if not screen() then return end
  if round==1 and id==2 then
   local f=assert(io.open("/mnt/us/pw3-art/2.raw","rb"))
   local raw=f:read("*a");f:close();assert(#raw==1575424)
   if not screen() then return end
   assert(fb:seek("set",0));assert(fb:write(raw));raw=nil;collectgarbage()
   assert(os.execute("/mnt/us/koreader/fbink -q -w -s top=0,left=0,width=1072,height=1448 -W GC16 >/dev/null 2>&1")==0)
  else draw(frames[id]) end
  local f=assert(io.open("/tmp/pw3-snow-frame","w"));f:write(round," ",id,"\n");f:close()
  C.poll(nil,0,math.max(100,math.floor((start+2-now())*1000)))
 end
end