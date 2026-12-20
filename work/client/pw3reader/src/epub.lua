local ffi=require("ffi")
local E={}
ffi.cdef[[
typedef struct {
 const unsigned char *next_in; unsigned int avail_in; unsigned long total_in;
 unsigned char *next_out; unsigned int avail_out; unsigned long total_out;
 const char *msg; void *state,*zalloc,*zfree,*opaque;
 int data_type; unsigned long adler,reserved;
} pw3_z_stream;
const char *zlibVersion(void);
int inflateInit2_(pw3_z_stream*,int,const char*,int);
int inflate(pw3_z_stream*,int);
int inflateEnd(pw3_z_stream*);
]]
local z
for _,name in ipairs(ffi.os=="Windows" and {"zlib1.dll","zlib.dll"} or {"libz.so.1"}) do
    local ok,lib=pcall(ffi.load,name)
    if ok then z=lib; break end
end
local function u16(s,i)
    local a,b=s:byte(i,i+1)
    return a+b*256
end
local function u32(s,i) return u16(s,i)+65536*u16(s,i+2) end
local function take(f,n)
    if n==0 then return "" end
    local s=f:read(n)
    assert(s and #s==n,"Truncated ZIP")
    return s
end
local function directory(f)
    local n=math.min(assert(f:seek("end")),65557)
    assert(f:seek("end",-n))
    local tail=take(f,n)
    local i=n-21
    while i>0 and not (tail:sub(i,i+3)=="PK\5\6" and i+21+u16(tail,i+20)==n) do i=i-1 end
    assert(i>0,"Missing ZIP directory")
    assert(u32(tail,i+4)==0 and u16(tail,i+10)<65535,"Unsupported split ZIP or ZIP64")
    assert(f:seek("set",u32(tail,i+16)))
    local entries={}
    for k=1,u16(tail,i+10) do
        local h=take(f,46)
        assert(h:sub(1,4)=="PK\1\2","Invalid ZIP directory")
        local name=take(f,u16(h,29))
        entries[name]={method=u16(h,11),size=u32(h,21),offset=u32(h,43),encrypted=u16(h,9)%2==1}
        assert(f:seek("cur",u16(h,31)+u16(h,33)))
    end
    return entries
end
local function stream(f,entry,emit)
    assert(not entry.encrypted,"Encrypted EPUB entry")
    assert(f:seek("set",entry.offset))
    local h=take(f,30)
    assert(h:sub(1,4)=="PK\3\4","Invalid ZIP header")
    assert(f:seek("cur",u16(h,27)+u16(h,29)))
    local left=entry.size
    local function chunk()
        local n=math.min(left,16384)
        left=left-n
        return take(f,n)
    end
    if entry.method==0 then
        while left>0 do emit(chunk()) end
        return
    end
    assert(entry.method==8,"Unsupported ZIP method "..entry.method)
    assert(z,"zlib unavailable for deflate")
    local a=ffi.new("pw3_z_stream[1]")
    local s=a[0]
    local buf=ffi.new("unsigned char[16384]")
    assert(z.inflateInit2_(a,-15,z.zlibVersion(),ffi.sizeof(s))==0,"inflateInit2_ failed")
    local ok,err=pcall(function()
        while true do
            local input=chunk()
            s.next_in,s.avail_in=input,#input
            repeat
                s.next_out,s.avail_out=buf,16384
                local rc=z.inflate(a,0)
                if s.avail_out<16384 then emit(ffi.string(buf,16384-s.avail_out)) end
                if rc==1 then return end
                assert(rc==0,"Invalid deflate stream")
            until s.avail_in==0
            -- Keep the Lua string alive through the final native read.
            assert(#input>0 or s.avail_out==0,"Truncated deflate")
        end
    end)
    z.inflateEnd(a)
    if not ok then error(err) end
end
local entities={amp="&",lt="<",gt=">",quot='"',apos="'",nbsp=" ",mdash="—",hellip="…"}
local function entity(k)
    if entities[k] then return entities[k] end
    local n=tonumber(k:match("^#(%d+)$") or "") or tonumber(k:match("^#x(%x+)$") or "",16)
    if not n or n>1114111 or (n>=55296 and n<=57343) then return "&"..k..";" end
    if n<128 then return string.char(n) end
    local tail=""
    local prefix=192
    for _,limit in ipairs({2048,65536,1114112}) do
        tail=string.char(128+n%64)..tail
        n=math.floor(n/64)
        if n<(limit==2048 and 32 or limit==65536 and 16 or 8) then break end
        prefix=128+prefix/2
    end
    return string.char(prefix+n)..tail
end
local function decode(s) return (s:gsub("&([#%w]+);",entity)) end
local function clean(s) return (s:gsub("%s+"," "):gsub("^ ",""):gsub(" $","")) end
local function resolve(base,href)
    local file,id=href:match("^([^#]*)#?(.*)$")
    local function unescape(s) return (s:gsub("%%(%x%x)",function(x) return string.char(tonumber(x,16)) end)) end
    if file=="" then return base,unescape(id) end
    local dir=file:sub(1,1)=="/" and "" or base:match("^.*/") or ""
    local parts={}
    for p in (dir..unescape(file)):gmatch("[^/]+") do
        if p==".." then assert(#parts>0,"Invalid EPUB path"); table.remove(parts)
        elseif p~="." then parts[#parts+1]=p end
    end
    return table.concat(parts,"/"),unescape(id)
end
-- A literal ">" is legal inside quoted XML attribute values.
local function tag_end(s,i)
    while true do
        local j=s:find("[>\"']",i)
        if not j then return end
        local c=s:sub(j,j)
        if c==">" then return j end
        local last=s:find(c,j+1,true)
        if not last then return end
        i=last+1
    end
end
-- Emit local XML names and preserve qualified attribute names.
local function xml(read,path,tag,text)
    local pending=""
    local stack={}
    local root=false
    local function chars(s) if text and s~="" then text(decode(s)) end end
    read(path,function(chunk)
        local s=pending..chunk
        local pos=1
        while true do
            local i=s:find("<",pos,true)
            if not i then
                local rest=s:sub(pos)
                pending=rest:match("&[#%w]*$") or ""
                if #pending>32 then pending="" end
                chars(rest:sub(1,#rest-#pending))
                break
            end
            chars(s:sub(pos,i-1))
            local comment=s:sub(i,i+3)=="<!--"
            local cdata=s:sub(i,i+8)=="<![CDATA["
            local j
            if comment or cdata then
                j=select(2,s:find(comment and "-->" or "]]>",i,true))
            else
                j=tag_end(s,i+1)
            end
            if not j then pending=s:sub(i); assert(#pending<1048576,"Oversized XML token"); break end
            if cdata and text then text(s:sub(i+9,j-3))
            elseif not comment then
                local raw=s:sub(i+1,j-1)
                local close,name=raw:match("^(/?)([%w_:.-]+)")
                if name then
                    local empty=raw:match("/%s*$")
                    if close=="/" then
                        assert(stack[#stack]==name,"Mismatched XML tag in "..path)
                        stack[#stack]=nil
                    else
                        if #stack==0 then
                            assert(not root,"Multiple XML roots in "..path)
                            root=true
                        end
                        if not empty then stack[#stack+1]=name end
                    end
                    name=name:match("[^:]+$")
                    local a={}
                    for k,q,v in raw:gmatch("([%w_:.-]+)%s*=%s*(['\"])(.-)%2") do a[k]=decode(v) end
                    tag(name,a,close=="/")
                    if empty then tag(name,a,true) end
                end
            end
            pos=j+1
        end
    end)
    assert(root and #stack==0 and pending=="","Incomplete XML in "..path)
end
local function toc(read,path,isnav)
    local targets,stack={},{}
    local active,label,link
    local function add(href,title)
        title=clean(title)
        if not href or title=="" then return end
        local file,id=resolve(path,href)
        targets[file]=targets[file] or {}
        targets[file][id]=title
    end
    xml(read,path,function(n,a,close)
        if isnav then
            if n=="nav" then active=not close and (" "..clean(a["epub:type"] or "").." "):find(" toc ",1,true)
            elseif active and n=="a" then
                if close then add(link,label); label=nil else link,label=a.href,"" end
            end
        elseif n=="navPoint" then
            if close then table.remove(stack) else stack[#stack+1]={} end
        elseif #stack>0 then
            if n=="text" then
                if close then stack[#stack].title=label; label=nil else label="" end
            elseif n=="content" and not close then add(a.src,stack[#stack].title or "") end
        end
    end,function(s) if label then label=label..s end end)
    return targets
end
local block={}
for k in ("p div section article li tr h1 h2 h3 h4 h5 h6 br hr blockquote pre"):gmatch("%w+") do block[k]=true end
local function extract(f,out)
    local entries=directory(f)
    local function read(path,emit)
        stream(f,assert(entries[path],"Missing EPUB entry: "..path),emit)
    end
    local opf
    xml(read,"META-INF/container.xml",function(n,a,close)
        if n=="rootfile" and not close and not opf then opf=a["full-path"] end
    end)
    assert(opf,"Missing OPF")
    local result={title="",author="",chapters={}}
    local manifest,spine={},{}
    local field,nav,ncx,tocid
    xml(read,opf,function(n,a,close)
        if close then
            if n=="title" or n=="creator" then field=nil end
        elseif n=="title" or n=="creator" then
            local key=n=="title" and "title" or "author"
            if result[key]=="" then field=key end
        elseif n=="item" then
            local file=resolve(opf,a.href)
            manifest[a.id]=file
            if (" "..clean(a.properties or "").." "):find(" nav ",1,true) then nav=file end
            if a["media-type"]=="application/x-dtbncx+xml" then ncx=file end
        elseif n=="spine" then tocid=a.toc
        elseif n=="itemref" then spine[#spine+1]=a.idref end
    end,function(s) if field then result[field]=result[field]..s end end)
    result.title,result.author=clean(result.title),clean(result.author)
    assert(#spine>0,"Empty EPUB spine")
    ncx=manifest[tocid] or ncx
    local targets=nav and toc(read,nav,true) or {}
    if not next(targets) and ncx then targets=toc(read,ncx,false) end
    local byte=1
    local function write(s)
        assert(out:write(s))
        byte=byte+#s
    end
    for _,id in ipairs(spine) do
        local path=assert(manifest[id],"Missing spine item "..id)
        local links=targets[path] or {}
        local body,hidden,line,space=false,0,false,false
        local marks={}
        local function mark(key)
            if key and links[key] then marks[#marks+1]=links[key] end
        end
        mark("")
        local function newline()
            if line then write("\n") end
            line,space=false,false
        end
        xml(read,path,function(n,a,close)
            if n=="body" then body=not close end
            if n=="script" or n=="style" then hidden=hidden+(close and -1 or 1) end
            if body and hidden==0 then
                if block[n] then newline() end
                if not close then mark(a.id or a.name) end
            end
        end,function(s)
            if not body or hidden>0 then return end
            local value=clean(s)
            if value=="" then space=true; return end
            if line and (space or s:match("^%s")) then write(" ") end
            for _,title in ipairs(marks) do
                local list=result.chapters
                list[#list+1]={title=title,byte=byte,loc=1+math.floor((byte-1)/128)}
            end
            if #marks>0 then marks={} end
            write(value)
            line,space=true,s:match("%s$")~=nil
        end)
        newline()
    end
    return result
end
function E.extract(path,dest)
    local f,err=io.open(path,"rb")
    if not f then return nil,err end
    local tmp=dest..".tmp"
    if path==dest or path==tmp then f:close(); return nil,"Output conflicts with EPUB" end
    local out,msg=io.open(tmp,"wb")
    if not out then f:close(); return nil,msg end
    local ok,res=pcall(extract,f,out)
    f:close()
    local closed,reason=out:close()
    if not ok or not closed then os.remove(tmp); return nil,ok and reason or res end
    local moved,e=pcall(require("userdata").replace,tmp,dest)
    if not moved then return nil,e end
    return res
end
return E
