local ffi=require("ffi")
ffi.cdef[[int usleep(unsigned); int getpid(void);]]
local json=dofile("/mnt/us/koreader/common/dkjson.lua")
local function read(p)
 local f=io.open(p,"r");if not f then return "" end
 local data=f:read("*a");f:close();return data or ""
end
local function cmd(s)
 local f=io.popen(s); local a=f:read("*a");f:close();return a:gsub("%s+$","")
end
local function up()return tonumber(read("/proc/uptime"):match("^[%d.]+")) end
local function nums(s)
 local t={};for n in s:gmatch("%d+") do t[#t+1]=tonumber(n) end;return t
end
local function snap(pss)
 local a={pid=ffi.C.getpid(),procs={},start=up(),datetime=os.date("%Y-%m-%d %H:%M:%S")}
 local list=cmd("ls -d /proc/[0-9]*/task/[0-9]* 2>/dev/null")
 for pid,tid in list:gmatch("/proc/(%d+)/task/(%d+)") do
  local path="/proc/"..pid
  if tid==pid then
   local name,rest=read(path.."/stat"):match("^%d+ %((.*)%) (.+)")
   if name then
    local r={}; for x in rest:gmatch("%S+") do r[#r+1]=tonumber(x) or x end
    local proc={name=name,parent=r[2],state=r[1],cpu=r[12]+r[13],born=r[20],threads=r[18],rss=r[22]*4,maj=r[10],sched=0,wait=0,runtime=0}
    a.procs[pid]=proc
    if pss then
     local sm=read(path.."/smaps")
     if sm~="" then
      proc.pss=0;proc.private=0
      for v in sm:gmatch("\nPss:%s+(%d+)") do proc.pss=proc.pss+tonumber(v) end
      for v in sm:gmatch("\nPrivate_%a+:%s+(%d+)") do proc.private=proc.private+tonumber(v) end
     end
    end
   end
  end
 end
 for pid,tid in list:gmatch("/proc/(%d+)/task/(%d+)") do
  local proc=a.procs[pid]
  if proc then
   local s=nums(read("/proc/"..pid.."/task/"..tid.."/schedstat"))
   if s[3] then proc.sched=proc.sched+s[3];proc.wait=proc.wait+s[2];proc.runtime=proc.runtime+s[1] end
  end
 end
 a.disk={};for d,s in read("/proc/diskstats"):gmatch("%s(mm[c]blk0%S*)%s+([^\n]+)") do a.disk[d]=nums(s) end
 a.freq=read("/sys/devices/system/cpu/cpu0/cpufreq/stats/time_in_state")
 a.mem=read("/proc/meminfo");a.vm=read("/proc/vmstat");a.irq=read("/proc/interrupts")
 a.wake=read("/sys/kernel/debug/wakeup_sources")
 local st=read("/proc/stat");a.cpu=nums(st:match("cpu +([^\n]+)"))
 for _,k in ipairs({"ctxt","intr","processes"}) do a[k]=tonumber(st:match(k.." (%d+)")) end
 a.done=up();return a
end
local function pause(ms) ffi.C.usleep(ms*1000) end
local function state()return (cmd("lipc-get-prop com.lab126.powerd state")) end
local function app()return (cmd("lipc-get-prop com.lab126.appmgrd activeApp")) end
local function emit(obj)print(json.encode(obj))end
