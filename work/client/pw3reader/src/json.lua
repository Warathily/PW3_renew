local J={null={}}
local array={}
function J.array(t) return setmetatable(t or {},array) end
function J.isarray(t) return getmetatable(t)==array end
local escapes={['"']='"',['\\']='\\',['/']='/',n='\n',r='\r',t='\t',b='\b',f='\f'}
local function quote(s)
    return '"'..s:gsub('[%z\1-\31"\\]',function(c) return ('\\u%04x'):format(c:byte()) end)..'"'
end
function J.encode(t,depth)
    depth=depth or 0
    assert(depth<80)
    if t==J.null then return "null" end
    local kind=type(t)
    if kind=="string" then return quote(t) end
    if kind=="boolean" then return tostring(t) end
    if kind=="number" then assert(math.abs(t)<math.huge); return ("%.17g"):format(t) end
    assert(kind=="table")
    local a=J.isarray(t) or t[1]~=nil
    local out={}
    for k,v in pairs(t) do
        if a then assert(type(k)=="number" and k>=1 and k<=#t and k%1==0)
        else assert(type(k)=="string"); out[#out+1]=quote(k)..":"..J.encode(v,depth+1) end
    end
    if not a then return "{"..table.concat(out,",").."}" end
    for i=1,#t do out[i]=J.encode(t[i],depth+1) end
    return "["..table.concat(out,",").."]"
end
local function utf(n)
    local char=string.char
    if n<128 then return char(n) end
    local t=char(128+n%64)
    if n<2048 then return char(192+math.floor(n/64))..t end
    t=char(128+math.floor(n/64)%64)..t
    if n<65536 then return char(224+math.floor(n/4096))..t end
    return char(240+math.floor(n/262144),128+math.floor(n/4096)%64)..t
end
-- File input uses a bounded window. A paragraph sink receives decoded runs.
function J.decode(input,sink)
    local file=type(input)~="string" and input
    local s,i=file and "" or input,1
    local function peek()
        if i>#s and file then s=file:read(32768) or ""; i=1 end
        return s:sub(i,i)
    end
    local function ws()
        while peek():find("[ \t\r\n]") do i=i+1 end
        return peek()
    end
    local function take(c) assert(peek()==c,"JSON expected "..c); i=i+1 end
    local function hex()
        local r=""
        for _=1,4 do local c=peek(); assert(c:find("%x")); r=r..c; i=i+1 end
        return tonumber(r,16)
    end
    local function str(write)
        take('"')
        local a={}
        local function add(v) if write then write(v) else a[#a+1]=v end end
        while true do
            assert(peek()~="","unfinished string")
            local j=s:find('[%z\1-\31"\\]',i) or #s+1
            if j>i then add(s:sub(i,j-1)); i=j end
            if j<=#s then
                if peek()=='"' then i=i+1; return table.concat(a) end
                take('\\')
                local c=peek(); i=i+1
                if c=="u" then
                    local n=hex()
                    if n>=55296 and n<56320 then
                        take('\\'); take('u')
                        local l=hex(); assert(l>=56320 and l<57344)
                        n=65536+(n-55296)*1024+l-56320
                    else assert(n<55296 or n>=57344) end
                    add(utf(n))
                else add(assert(escapes[c],"bad escape")) end
            end
        end
    end
    local function value(d,stream)
        assert(d<80)
        local c=ws()
        if c=='"' then return str() end
        if c=="[" or c=="{" then
            local a=c=="["
            local t=a and J.array() or {}
            local stop=a and "]" or "}"
            take(c)
            if ws()~=stop then
                repeat
                    ws()
                    if stream then str(sink); sink(nil)
                    elseif a then t[#t+1]=value(d+1)
                    else
                        local k=str(); ws(); take(":"); assert(t[k]==nil)
                        t[k]=value(d+1,d==0 and k=="paragraphs" and sink)
                    end
                    if ws()==stop then break end
                    take(",")
                until false
            end
            take(stop); return t
        end
        for k,v in pairs({["true"]=true,["false"]=false,["null"]=J.null}) do
            if c==k:sub(1,1) then for l in k:gmatch(".") do take(l) end; return v end
        end
        local r=""
        local function eat(p)
            local x=peek()
            if x:find(p) then i=i+1; r=r..x; return true end
        end
        local function digits() assert(eat("%d")); while eat("%d") do end end
        eat("-")
        if not eat("0") then digits() end
        if eat("%.") then digits() end
        if eat("[Ee]") then eat("[+-]"); digits() end
        local n=tonumber(r); assert(n and math.abs(n)<math.huge); return n
    end
    local t=value(0)
    assert(ws()=="","trailing JSON"); return t
end
return J
