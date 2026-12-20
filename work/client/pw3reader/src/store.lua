local J=require("json")
local S={MiB=1048576}
S.__index=S
local root="data/"
local function write(name,t)
    local f=assert(io.open(root..name..".tmp","wb"))
    assert(f:write(J.encode(t))); assert(f:close())
    assert(os.rename(root..name..".tmp",root..name))
end
local function read(name,default)
    local f=io.open(root..name,"rb")
    if not f then return default end
    local s=f:read("*a"); f:close()
    return J.decode(s)
end
function S.key(book)
    local device=assert(book.readers[1].device)
    assert(book.content_version:match("^[%x%-]+$"))
    return device:gsub(".",function(c) return ("%02x"):format(c:byte()) end)
      .."_"..("%.0f"):format(book.id).."_"..book.content_version
end
function S.new(limit,memory)
    local self=setmetatable({limit=limit*S.MiB,memory=memory,locals={},last=0,states={},books=J.array(),files={},clock=0},S)
    if not memory then
        self.locals=read("local_progress.json",{})
        self.last=read("last_sync.json",0)
        self.states=read("progress.json",{})
        self.books=read("books.json",J.array())
        local old=read("files.json",{})
        local list=assert(io.popen("ls -1 data"))
        for name in list:lines() do
            if name:match("^transfer%-%d+%-%d+$") or name:match("^transfer%-%d+%-%d+%.code$") or name=="body.tmp" then
                os.remove(root..name)
            elseif name:match("^%x+_%d+_[%x%-]+%.txt$") or name:match("^%x+_%d+_[%x%-]+%.png$") then
                local f=assert(io.open(root..name,"rb"))
                local t=old[name] and old[name].time or 0
                self.clock=math.max(self.clock,t)
                self.files[name]={time=t,size=assert(f:seek("end"))}
                f:close()
            end
        end
        list:close()
        self:trim(0)
    end
    return self
end
function S:synced()
    self.last=os.time()
    if not self.memory then write("last_sync.json",self.last) end
end
function S:localMove(b,a,pct)
    self.locals[b.path]={pos=a,percent=pct,time=os.time()}
    if not self.memory then write("local_progress.json",self.locals) end
end
function S:save()
    if not self.memory then write("progress.json",self.states) end
end
function S:state(b)
    local k=S.key(b)
    if not self.states[k] then
        local r=b.readers[1]
        self.states[k]={version=r.progress_version,pos=r.current,conflict=r.status=="conflict" and r or nil}
    end
    return self.states[k]
end
function S:refresh(books)
    for _,b in ipairs(books) do
        local s,r=self:state(b),b.readers[1]
        if not s.pending then
            if s.pos.paragraph_index~=r.current.paragraph_index or s.pos.char_offset~=r.current.char_offset then s.percent=nil end
            s.version,s.pos=r.progress_version,r.current
        end
        s.conflict=r.status=="conflict" and r or nil
    end
    self.books=books
    self:save()
    if not self.memory then write("books.json",books) end
end
function S:move(b,a,percent)
    local s=self:state(b)
    s.pending={content_version=b.content_version,base_progress_version=s.pending and s.pending.base_progress_version or s.version,
      paragraph_index=a.paragraph_index,char_offset=a.char_offset}
    s.pos={paragraph_index=a.paragraph_index,char_offset=a.char_offset}
    s.percent=percent
    self:save()
end
function S:resolution(b,choice)
    local c=assert(self:state(b).conflict)
    assert(choice=="incoming" or choice=="current")
    return {choice=choice,content_version=b.content_version,base_progress_version=c.progress_version}
end
function S:reply(b,sent,code,r)
    local s=self:state(b)
    if code==409 and r.status=="conflict" then s.conflict=r
    elseif code==200 and r.status=="ok" then
        s.version,s.conflict=r.progress_version,nil
        if sent==s.pending or sent.choice=="current" or
           (sent.choice and (not s.pending or (s.pending.paragraph_index==r.current.paragraph_index and s.pending.char_offset==r.current.char_offset))) then
            if sent.choice then s.percent=nil end
            s.pending,s.pos=nil,r.current
        elseif s.pending then s.pending.base_progress_version=s.version end
    else return false end
    self:save()
    return true
end
function S:usage()
    local n=0
    for _,v in pairs(self.files) do n=n+v.size end
    return n
end
function S:trim(extra)
    if extra>self.limit then return false end
    local used=self:usage()
    while used+extra>self.limit do
        local key
        for k,v in pairs(self.files) do
            if k~=self.pin and (not key or v.time<self.files[key].time) then key=k end
        end
        if not key then return false end
        if not self.memory then assert(os.remove(root..key)) end
        used=used-self.files[key].size
        self.files[key]=nil
    end
    return true
end
function S.prefetch(bytes) return bytes>=512*S.MiB end
function S:touch(name)
    self.clock=self.clock+1
    self.files[name].time=self.clock
    if not self.memory then write("files.json",self.files) end
    return root..name
end
function S:install(b,path,image)
    local name=S.key(b)..(image and ".png" or ".txt")
    local f=assert(io.open(path,"rb"))
    if not image then
        local out=assert(io.open(root.."body.tmp","wb"))
        local ok,meta=pcall(J.decode,f,function(run) assert(out:write(run or "\n")) end)
        f:close()
        assert(out:close())
        if not ok or meta.id~=b.id or meta.content_version~=b.content_version or not meta.paragraphs then
            os.remove(root.."body.tmp"); return false
        end
        path=root.."body.tmp"; f=assert(io.open(path,"rb"))
    end
    local size=f:seek("end"); f:close()
    if size==0 or not self:trim(size) then os.remove(path); return false end
    assert(os.rename(path,root..name))
    self.files[name]={size=size}
    return self:touch(name)
end
return S
