local ffi=require("ffi")
local C=ffi.C
local J=require("json")
local N={}
N.__index=N
function N.new(config)
    return setmetatable({config=config,delay=5},N)
end
function N:result(code)
    if code==401 or code==403 then
        self.blocked=true; self.retry=nil; return "请检查设备授权"
    elseif code==0 or code>=500 then
        self.retry=os.time()+self.delay
        self.delay=math.min(self.delay*2,300)
        return "离线 · 等待重试"
    end
    self.retry=nil
    if code==200 then self.delay=5; return "已连接" end
    return "请求失败 "..code
end
function N:args(path,payload)
    local dir=self.config.cert_dir
    local a={"/usr/bin/curl","-q","-sS","--proto","=https","--noproxy","*",
      "--cacert",dir.."/ca.pem","--cert",dir.."/client.pem","--key",dir.."/client.key",
      "--tlsv1.2","--connect-timeout","5","--max-time","15","--max-filesize","16000000",
      "-o",self.body,"-w","%{http_code}"}
    if payload then
        a[#a+1]="-H"; a[#a+1]="Content-Type: application/json"
        a[#a+1]="--data-binary"; a[#a+1]=J.encode(payload)
    end
    a[#a+1]=self.config.base_url.."/api/books"..path
    return a
end
function N:start(path,payload,callback,raw)
    assert(not self.pid and not self.blocked)
    require("ffi/posix_h")
    self.serial=(self.serial or 0)+1
    self.body="data/transfer-"..C.getpid().."-"..self.serial
    self.status=self.body..".code"
    local args=self:args(path,payload)
    local argv=ffi.new("char *[?]",#args+1)
    for i,v in ipairs(args) do argv[i-1]=ffi.cast("char *",v) end
    local pid=C.fork()
    if pid==0 then
        local out=C.open(self.status,C.O_CREAT+C.O_TRUNC+C.O_WRONLY,ffi.new("int",384))
        if out<0 or C.dup2(out,1)<0 or C.unsetenv("LD_LIBRARY_PATH")~=0 then C._exit(126) end
        C.execvp(args[1],argv)
        C._exit(127)
    end
    if pid<0 then return callback(0,{},self:result(0)) end
    self.pid,self.callback,self.raw=pid,callback,raw
end
function N:poll(cancel)
    if not self.pid then return end
    local status=ffi.new("int[1]")
    if cancel then C.kill(self.pid,C.SIGTERM) end
    local n
    repeat n=C.waitpid(self.pid,status,cancel and 0 or C.WNOHANG) until n>=0 or ffi.errno()~=4
    if n==0 or n<0 and ffi.errno()==4 then return end
    self.pid=nil
    local code,data=0,{}
    local f=io.open(self.status,"rb")
    if f then
        if n>0 and status[0]==0 then code=f:read("*n") or 0 end
        f:close()
    end
    os.remove(self.status)
    if not cancel then
        if code==200 and self.raw then data=self.body
        elseif code==200 or code==409 then
            f=io.open(self.body,"rb")
            if f then
                local ok,t=pcall(J.decode,f); f:close()
                if ok and type(t)=="table" then data=t else code=0 end
            else code=0 end
        end
        local file=self.body
        self.callback(code,data,self:result(code))
        os.remove(file)
    else os.remove(self.body) end
end
local function path(id)
    assert(id>0 and id%1==0)
    return ("/%.0f"):format(id)
end
function N:fetch_books(cb) self:start("",nil,cb) end
function N:fetch_book_content(id,cb) self:start(path(id),nil,cb,true) end
function N:fetch_image(id,cb) self:start(path(id).."/image",nil,cb,true) end
function N:push_progress(id,p,cb) self:start(path(id).."/progress",p,cb) end
function N:resolve_conflict(id,p,cb) self:start(path(id).."/resolve",p,cb) end
function N.free()
    require("ffi/posix_h")
    local s=ffi.new("struct statvfs[1]")
    if C.statvfs("/mnt/us",s)~=0 then return 0 end
    return tonumber(s[0].f_bavail)*tonumber(s[0].f_frsize)
end
return N
