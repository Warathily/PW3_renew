local C={}
local short={["十"]=true,["二十"]=true}
for n in ("一二三四五六七八九"):gmatch("...") do short[n]=true; short["十"..n]=true end
local function separator(s)
    return s=="" or s:match("^%s") or s:match("^[:%-]") or s:match("^　") or s:match("^：") or s:match("^—")
end
local function heading(s)
    if #s>240 then return false end
    if short[s] then return true end
    for _,prefix in ipairs({"前言","序","楔子","引子","尾声","后记","番外"}) do
        if s:sub(1,#prefix)==prefix then return separator(s:sub(#prefix+1)) end
    end
    local tail=s:match("^Chapter%s+%d+(.*)$")
    if tail then return separator(tail) end
    if s:sub(1,3)~="第" then return false end
    local i=4
    while i<=#s do
        if s:sub(i,i):match("%d") then i=i+1
        elseif i+2<=#s and ("一二三四五六七八九十百千万零两"):find(s:sub(i,i+2),1,true) then i=i+3
        else break end
    end
    return i>4 and i+2<=#s and ("章节回卷部篇"):find(s:sub(i,i+2),1,true) and separator(s:sub(i+3))
end
function C.scan_txt(path,max_chapters)
    local f=assert(io.open(path,"rb"))
    local list,start,line={},1,""
    local function finish()
        if not line then return end
        local i=1
        if start==1 and line:sub(1,3)=="\239\187\191" then i=4 end
        while i<=#line do
            if line:sub(i,i):match("%s") then i=i+1
            elseif line:sub(i,i+2)=="　" then i=i+3
            else break end
        end
        local title=line:sub(i):gsub("%s+$","")
        while title:sub(-3)=="　" do title=title:sub(1,-4):gsub("%s+$","") end
        if heading(title) then
            local offset=start+i-1
            list[#list+1]={title=title,byte=offset,loc=1+math.floor((offset-1)/128)}
        end
    end
    -- Bound memory even when a file contains no line breaks.
    local base=1
    while not max_chapters or #list<max_chapters do
        local chunk=f:read(8192)
        if not chunk then finish(); break end
        local i=1
        while i<=#chunk do
            local j=chunk:find("\n",i,true)
            local stop=j or #chunk+1
            if line then
                if #line+stop-i>512 then line=nil else line=line..chunk:sub(i,stop-1) end
            end
            if not j then break end
            finish()
            if max_chapters and #list>=max_chapters then break end
            start,line,i=base+j,"",j+1
        end
        base=base+#chunk
    end
    f:close()
    return list
end
function C.find_current(list,byte)
    local lo,hi=1,#list
    while lo<=hi do
        local mid=math.floor((lo+hi)/2)
        if list[mid].byte<=byte then lo=mid+1 else hi=mid-1 end
    end
    if hi>0 then return list[hi].title,hi end
    return nil,0
end
return C
