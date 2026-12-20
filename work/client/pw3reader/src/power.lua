local ffi=require("ffi")
local C=ffi.C
local P={}
local bl="/sys/class/backlight/max77696-bl/brightness"
local function read(path,fmt)
    local f=io.open(path)
    if f then local v=f:read(fmt or "*n"); f:close(); return v end
end
local function command(cmd)
    local f=io.popen(cmd)
    if f then local s=f:read("*a"); f:close(); return s end
    return ""
end
function P.online() return read("/sys/class/net/wlan0/operstate","*l")=="up" end
function P.status()
    local n=read("/sys/devices/system/wario_battery/wario_battery0/battery_capacity")
    return (n or "?").."%"..(read("/sys/devices/system/wario_charger/wario_charger0/charging")==1 and "+" or ""),n
end
function P.light()
    local v=tonumber(command("lipc-get-prop -i com.lab126.powerd flIntensity"))
    if not v then return 0 end
    return v==0 and read(bl)==0 and 0 or math.min(24,v+1)
end
function P.set(v)
    v=math.max(0,math.min(24,v))
    local f=io.open("/var/tmp/pw3reader-light","w")
    if not f then return P.light() end
    f:close()
    if os.execute("lipc-set-prop com.lab126.powerd flIntensity "..math.max(0,v-1))~=0 then return P.light() end
    if v==0 then f=io.open(bl,"w"); if f then f:write("0"); f:close() end end
    return v
end
function P.sleep() return os.execute("lipc-set-prop com.lab126.powerd powerButton 1")==0 end
local boot,disable="/mnt/us/DONT_START_FRAMEWORK","/mnt/us/DISABLE_PW3OS"
local function exists(path)
    local f=io.open(path)
    if f then f:close(); return true end
    return false
end
function P.custom() return exists(boot) and not exists(disable) end
function P.boot(custom)
    if custom then
        local f=io.open(boot,"a")
        if not f then return false end
        f:close()
        if exists(disable) then os.remove(disable) end
    elseif exists(boot) then os.remove(boot) end
    return P.custom()==custom
end
function P.info()
    local ip=command("ip -4 addr show wlan0"):match("inet ([%d.]+)/")
    local rss=read("/proc/self/status","*a") or ""
    return {"PW3 OS  ·  "..jit.version.."  "..ffi.arch,"IP   "..(ip or "离线"),
        "常驻内存   "..(rss:match("VmRSS:%s*([^\n]+)") or "—"),
        "设备 UTC   "..os.date("!%Y-%m-%d %H:%M:%S")}
end

-- A single-shot waiter flushes stdout on exit even when connected to a pipe.
local events={"goingToScreenSaver","outOfScreenSaver","wakeupFromSuspend"}
local pid,fd,buf,retry,checkWake
function P.close()
    if not pid then return end
    C.close(fd)
    C.kill(pid,C.SIGTERM)
    repeat local n=C.waitpid(pid,nil,0) until n>=0 or ffi.errno()~=4
    pid=nil
end
local function start()
    require("ffi/posix_h")
    local pipe=ffi.new("int[2]")
    if C.pipe(pipe)~=0 then return end
    local args={"lipc-wait-event","com.lab126.powerd",table.concat(events,",")}
    local argv=ffi.new("char *[4]")
    for i,v in ipairs(args) do argv[i-1]=ffi.cast("char *",v) end
    local child=C.fork()
    if child==0 then
        C.close(pipe[0])
        if C.dup2(pipe[1],1)<0 then C._exit(126) end
        C.close(pipe[1])
        C.execvp(args[1],argv)
        C._exit(127)
    end
    C.close(pipe[1])
    if child<0 then C.close(pipe[0]); return end
    pid,fd,buf=child,pipe[0],""
    if C.fcntl(fd,C.F_SETFL,ffi.new("int",C.O_NONBLOCK))<0 then P.close() end
end
local data=ffi.new("char[512]")
function P.poll(locked)
    if not locked then checkWake=nil
    elseif not checkWake then checkWake=os.time()+3
    elseif os.time()>=checkWake then
        checkWake=os.time()+3
        if command("lipc-get-prop -s com.lab126.powerd state"):match("^active%s*$") then
            return "outOfScreenSaver"
        end
    end
    if not pid then
        if retry and os.time()<retry then return end
        start()
        if not pid then retry=os.time()+2; return end
    end
    local n=tonumber(C.read(fd,data,512))
    if n<0 then return end
    if n>0 then
        buf=buf..ffi.string(data,n)
        for _,name in ipairs(events) do
            if buf:find(name,1,true) then P.close(); start(); return name end
        end
    else P.close(); retry=os.time()+2 end
end
function P.transition(locked,event,save,cancel,render,resume)
    if event==events[1] and not locked then
        save(); cancel(); render(true); return true
    elseif locked and (event==events[2] or event==events[3]) then
        render(false); resume(); return false
    end
    return locked
end
return P
