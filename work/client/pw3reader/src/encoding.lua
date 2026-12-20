local ffi=require("ffi")
local bit=require("bit")
local band,bor,rshift,lshift=bit.band,bit.bor,bit.rshift,bit.lshift
local char,byte=string.char,string.byte
local E={}

local gbk_table=nil
local function load_gbk()
    if gbk_table then return gbk_table end
    local paths={"data/gbk_u16.bin","/mnt/us/pw3reader/data/gbk_u16.bin","pw3reader/data/gbk_u16.bin"}
    for _,p in ipairs(paths) do
        local f=io.open(p,"rb")
        if f then
            local raw=f:read("*a")
            f:close()
            if raw and #raw>=126*191*2 then
                local arr=ffi.new("uint16_t[?]",126*191)
                ffi.copy(arr,raw,126*191*2)
                gbk_table=arr
                return gbk_table
            end
        end
    end
    return nil
end

local function utf8_encode(cp)
    if cp<0x80 then return char(cp)
    elseif cp<0x800 then
        return char(bor(0xC0,rshift(cp,6)),bor(0x80,band(cp,0x3F)))
    elseif cp<0x10000 then
        return char(bor(0xE0,rshift(cp,12)),bor(0x80,band(rshift(cp,6),0x3F)),bor(0x80,band(cp,0x3F)))
    else
        return char(bor(0xF0,rshift(cp,18)),bor(0x80,band(rshift(cp,12),0x3F)),
            bor(0x80,band(rshift(cp,6),0x3F)),bor(0x80,band(cp,0x3F)))
    end
end

local function is_valid_utf8(s)
    local i,n=1,#s
    local multibyte=0
    while i<=n do
        local b=byte(s,i)
        if b<0x80 then
            i=i+1
        elseif b>=0xC2 and b<=0xDF then
            if i+1>n then break end
            local b2=byte(s,i+1)
            if b2<0x80 or b2>0xBF then return false end
            multibyte=multibyte+1; i=i+2
        elseif b>=0xE0 and b<=0xEF then
            if i+2>n then break end
            local b2,b3=byte(s,i+1),byte(s,i+2)
            if b2<0x80 or b2>0xBF or b3<0x80 or b3>0xBF then return false end
            if (b==0xE0 and b2<0xA0) or (b==0xED and b2>=0xA0) then return false end
            multibyte=multibyte+1; i=i+3
        elseif b>=0xF0 and b<=0xF4 then
            if i+3>n then break end
            local b2,b3,b4=byte(s,i+1),byte(s,i+2),byte(s,i+3)
            if b2<0x80 or b2>0xBF or b3<0x80 or b3>0xBF or b4<0x80 or b4>0xBF then return false end
            if (b==0xF0 and b2<0x90) or (b==0xF4 and b2>=0x90) then return false end
            multibyte=multibyte+1; i=i+4
        else
            return false
        end
    end
    return true,multibyte
end

function E.detect(sample)
    if not sample or #sample==0 then return "utf8" end
    if sample:sub(1,3)=="\239\187\191" then return "utf8_bom" end
    if sample:sub(1,2)=="\255\254" then return "utf16le" end
    if sample:sub(1,2)=="\254\255" then return "utf16be" end
    -- Heuristic for BOM-less UTF-16
    local z_even,z_odd,lim=0,0,math.min(#sample,512)
    for i=1,lim do
        if byte(sample,i)==0 then
            if i%2==0 then z_even=z_even+1 else z_odd=z_odd+1 end
        end
    end
    if lim>=16 then
        if z_even>lim*0.2 and z_odd<lim*0.05 then return "utf16le" end
        if z_odd>lim*0.2 and z_even<lim*0.05 then return "utf16be" end
    end
    if is_valid_utf8(sample) then return "utf8" end
    return "gbk"
end

local function hash_str(str)
    local h=5381
    for i=1,#str do h=(h*33+byte(str,i))%4294967296 end
    return ("%08x"):format(h)
end

local function convert_utf16(fin,fout,le)
    local carry=""
    local high_surrogate=nil
    local first=true
    while true do
        local chunk=fin:read(65536)
        if not chunk then break end
        if first then
            first=false
            if (le and chunk:sub(1,2)=="\255\254") or (not le and chunk:sub(1,2)=="\254\255") then
                chunk=chunk:sub(3)
            end
        end
        if #carry>0 then chunk=carry..chunk; carry="" end
        local n=#chunk
        if n%2==1 then carry=chunk:sub(n,n); n=n-1 end
        local out={}
        local k=0
        for i=1,n,2 do
            local b1,b2=byte(chunk,i),byte(chunk,i+1)
            local u=le and (b1+b2*256) or (b1*256+b2)
            if high_surrogate then
                if u>=0xDC00 and u<=0xDFFF then
                    local cp=0x10000+lshift(high_surrogate-0xD800,10)+(u-0xDC00)
                    k=k+1; out[k]=utf8_encode(cp)
                end
                high_surrogate=nil
            elseif u>=0xD800 and u<=0xDBFF then
                high_surrogate=u
            elseif u~=13 and u~=0xFEFF then
                k=k+1; out[k]=utf8_encode(u)
            end
        end
        if k>0 then assert(fout:write(table.concat(out))) end
    end
end

local function convert_gbk(fin,fout)
    local tbl=assert(load_gbk(),"Missing data/gbk_u16.bin")
    local carry=""
    while true do
        local chunk=fin:read(65536)
        if not chunk then break end
        if #carry>0 then chunk=carry..chunk; carry="" end
        local n=#chunk
        local out={}
        local k,i=0,1
        while i<=n do
            local b=byte(chunk,i)
            if b<0x80 then
                if b~=13 then k=k+1; out[k]=char(b) end
                i=i+1
            elseif b>=0x81 and b<=0xFE then
                if i==n then carry=chunk:sub(n,n); break end
                local b2=byte(chunk,i+1)
                if b2>=0x40 and b2<=0xFE and b2~=0x7F then
                    local cp=tbl[(b-0x81)*191+(b2-0x40)]
                    k=k+1; out[k]=utf8_encode(cp~=0 and cp or 0xFFFD)
                    i=i+2
                else
                    k=k+1; out[k]="?"
                    i=i+1
                end
            else
                k=k+1; out[k]="?"
                i=i+1
            end
        end
        if k>0 then assert(fout:write(table.concat(out))) end
    end
end

local function strip_utf8_bom(fin,fout)
    local first=true
    while true do
        local chunk=fin:read(65536)
        if not chunk then break end
        if first then first=false; if chunk:sub(1,3)=="\239\187\191" then chunk=chunk:sub(4) end end
        assert(fout:write(chunk))
    end
end

function E.ensure_utf8(src_path,cache_dir)
    local f,err=io.open(src_path,"rb")
    if not f then return nil,err end
    local sz=f:seek("end") or 0
    f:seek("set",0)
    local sample=f:read(16384) or ""
    local enc=E.detect(sample)
    if enc=="utf8" then f:close(); return src_path,"utf8" end
    cache_dir=(cache_dir or "data"):gsub("[/\\]+$","")
    local dest=("%s/utf8_%s_%d.txt"):format(cache_dir,hash_str(src_path),sz)
    local cf=io.open(dest,"rb")
    if cf then cf:close(); f:close(); return dest,enc end
    local tmp=dest..".tmp"
    local out,oerr=io.open(tmp,"wb")
    if not out then f:close(); return nil,oerr end
    f:seek("set",0)
    local ok,cerr=pcall(function()
        if enc=="utf8_bom" then strip_utf8_bom(f,out)
        elseif enc=="utf16le" then convert_utf16(f,out,true)
        elseif enc=="utf16be" then convert_utf16(f,out,false)
        else convert_gbk(f,out) end
    end)
    f:close()
    local closed,werr=out:close()
    if not ok or not closed then os.remove(tmp); return nil,ok and werr or cerr end
    local moved,merr=pcall(require("userdata").replace,tmp,dest)
    if not moved then os.remove(tmp); return nil,merr end
    return dest,enc
end

return E
