local ffi=require("ffi")
local C=ffi.C
dofile("/mnt/us/koreader/ffi/mxcfb_kindle_h.lua")
ffi.cdef[[
int ioctl(int,unsigned long,...);

int open(const char*,int,...); int poll(void*,unsigned long,int);
]]
local frames=dofile("/opt/pw3-art/studio/delta.lua")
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
 for _,row in ipairs(frame.rows) do
  assert(fb:seek("set",row[1]));assert(fb:write(row[2]))
 end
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
   assert(fb:seek("set",0));assert(fb:write(raw))
   assert(os.execute("/mnt/us/koreader/fbink -q -w -s top=0,left=0,width=1072,height=1448 -W GC16 >/dev/null 2>&1")==0)
  else draw(frames[id]) end
  local f=assert(io.open("/tmp/pw3-snow-frame","w"));f:write(round," ",id,"\n");f:close()
  C.poll(nil,0,math.max(100,math.floor((start+2-now())*1000)))
 end
end