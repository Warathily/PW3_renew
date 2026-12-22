local ffi=require("ffi")
ffi.cdef[[
int inotify_init(void);
int inotify_add_watch(int,const char*,unsigned);
struct fdwait {int fd;short events,revents;};
struct notice {int wd;unsigned mask,cookie,len;char name[0];};
int poll(struct fdwait*,unsigned long,int);
long read(int,void*,unsigned long);
]]
local C=ffi.C
local fd=assert(C.inotify_init());assert(fd>=0)
local function watch(dir)
 local n=C.inotify_add_watch(fd,dir,2+128+256)
 assert(n>=0);return n
end
local db,config=watch("/var/local"),watch("/var/local/pw3-art")
local p=ffi.new("struct fdwait[1]");p[0].fd=fd;p[0].events=1
local buf=ffi.new("char[8192]")
local function enabled()
 local f=io.open("/mnt/us/pw3-art/DISABLE")
 if f then f:close();return false end
 f=io.open("/mnt/us/pw3-art/sea.png")
 if not f then return false end
 f:close();return true
end
local function active()
 local f=io.popen("lipc-get-prop com.lab126.powerd state")
 local v=f:read("*l");f:close();return v=="active"
end
local function uptime()
 local f=assert(io.open("/proc/uptime"));local t=f:read("*n");f:close();return t
end
local due=uptime()
local last=-60
while true do
 local wait=math.max(0,math.ceil((due-uptime())*1000))
 local n=C.poll(p,1,wait)
 if n<0 and ffi.errno()~=4 then return end
 if n>0 then
  local size=C.read(fd,buf,8192);if size<=0 then return end
  local pos=0
  while pos<size do
   local e=ffi.cast("struct notice*",buf+pos)
   local name=e.len>0 and ffi.string(e.name) or ""
   if e.wd==config and name=="selection" then due=uptime()
   elseif e.wd==-1 or (e.wd==db and name=="cc.db") then
    due=math.min(due,math.max(last+45,uptime()+8))
   end
   pos=pos+ffi.sizeof("struct notice")+e.len
  end
 end
 if uptime()>=due then
  if not enabled() then return end
  if active() then
   local rc=os.execute("nice -n 15 env LD_PRELOAD=/usr/lib/libfreetype.so:/usr/lib/libpangocairo-1.0.so /mnt/us/koreader/luajit /opt/pw3-art/studio/cover.lua apply >/tmp/pw3-covers.log 2>&1")
   last=uptime();due=last+(rc==0 and 450 or 45)
  else due=uptime()+45 end
 end
end