local J=require("json")
local ffi=require("ffi")
local U={}
local Store={}
Store.__index=Store
if ffi.os=="Windows" then
    ffi.cdef[[
        int __stdcall MoveFileExA(const char*,const char*,unsigned long);
        int __stdcall CreateDirectoryA(const char*,void*);
    ]]
else
    ffi.cdef[[int mkdir(const char*, unsigned int);]]
end
function U.replace(tmp,path)
    local ok,err=os.rename(tmp,path)
    if not ok and ffi.os=="Windows" then ok=ffi.C.MoveFileExA(tmp,path,1)~=0 end
    if not ok then os.remove(tmp); error(err) end
    return true
end
function U.write_json(path,data)
    local s=J.encode(data)
    local tmp=path..".tmp"
    local f=assert(io.open(tmp,"wb"))
    local ok,err=f:write(s)
    local closed,msg=f:close()
    if not ok or not closed then os.remove(tmp); error(err or msg) end
    return U.replace(tmp,path)
end
function U.new(dir)
    return setmetatable({dir=(dir or "data"):gsub("[/\\]+$","")},Store)
end
local function read(self,name)
    local f,err,code=io.open(self.dir.."/"..name..".json","rb")
    if not f then
        assert(code==2 or not err,err)
        return name=="bookmarks" and {} or J.array()
    end
    local s=f:read("*a")
    f:close()
    local t=J.decode(s)
    assert(type(t)=="table" and t~=J.null and J.isarray(t)==(name~="bookmarks"),name)
    return t
end
local function save(self,name,t)
    if ffi.os=="Windows" then ffi.C.CreateDirectoryA(self.dir,nil)
    else ffi.C.mkdir(self.dir,448) end
    return U.write_json(self.dir.."/"..name..".json",t)
end
function Store:list_bookmarks(key)
    return read(self,"bookmarks")[key] or J.array()
end
function Store:has_bookmark(key,page)
    for i,v in ipairs(self:list_bookmarks(key)) do if v.page==page then return true,i end end
    return false
end
function Store:add_bookmark(key,item)
    assert(type(key)=="string" and key~="" and item.page)
    local t=read(self,"bookmarks")
    local list=t[key] or J.array()
    for _,v in ipairs(list) do if v.page==item.page then return false end end
    list[#list+1]=item
    t[key]=list
    return save(self,"bookmarks",t)
end
function Store:remove_bookmark(key,i)
    local t=read(self,"bookmarks")
    if not t[key] or not t[key][i] then return false end
    table.remove(t[key],i)
    return save(self,"bookmarks",t)
end
function Store:list_notes(kind)
    local out=J.array()
    for _,v in ipairs(read(self,"notes")) do
        if not kind or v.kind==kind then out[#out+1]=v end
    end
    return out
end
function Store:save_note(note)
    local list=read(self,"notes")
    local index=#list+1
    local nextid=1
    for i,v in ipairs(list) do
        if note.id~=nil and note.id==v.id then index=i end
        if type(v.id)=="number" then nextid=math.max(nextid,v.id+1) end
    end
    note.id=note.id or nextid
    list[index]=note
    save(self,"notes",list)
    return note.id
end
function Store:delete_note(id)
    local list=read(self,"notes")
    for i,v in ipairs(list) do
        if v.id==id then table.remove(list,i); return save(self,"notes",list) end
    end
    return false
end
function Store:get_history() return read(self,"search_history") end
function Store:push_history(q)
    assert(type(q)=="string")
    if not q:find("%S") then return false end
    local out=J.array({q})
    for _,v in ipairs(self:get_history()) do
        if v~=q then out[#out+1]=v end
        if #out==20 then break end
    end
    return save(self,"search_history",out)
end
function Store:clear_history() return save(self,"search_history",J.array()) end
local default=U.new()
for k,method in pairs(Store) do
    if type(method)=="function" then U[k]=function(...) return method(default,...) end end
end
return U
