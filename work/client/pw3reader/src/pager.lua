local T=require("text")
local P={}
P.__index=P
function P.new(src,font,size,width,rows)
    local read
    local disk=type(src)~="table" or type(src.read)=="function"
    if not disk then
        read=function(p,b) return src[p+1] and src[p+1]:sub(b,b+8191) end
    else
        read=function(p,b)
            if not src:seek("set",b-1) then return end
            return src:read(8192)
        end
    end
    return setmetatable({read=read,disk=disk,font=font,size=size,width=width,
        rows=rows,pages={{paragraph_index=0,char_offset=0,byte=1}}},P)
end
function P:layout(n)
    if self.pre and self.pre.n==n then return self.pre.lines end
    local a=self.pages[n]
    if not a then return end
    local p,b,o=a.paragraph_index,a.byte,a.char_offset
    local lines={}
    local s,base
    for l=1,self.rows do
        if not s or b-base>#s-1024 then
            s,base=self.read(p,b),b
            if not s then break end
        end
        local i=b-base+1
        local e=s:find("\n",i,true)
        local last=e and e-1 or #s
        if e and last>=i and s:byte(last)==13 then last=last-1 end
        local part=s:sub(i,math.min(last,i+1023))
        local j,k=T.line(part,1,o,self.font,self.size,self.width)
        lines[l]=part:sub(1,j-1):gsub("\r$","")
        b,o=b+j-1,k
        if e and b-base==last then b=base+e-1 end
        if (e and b-base+1==e) or (not self.disk and #s<8192 and b-base==#s) then
            p,o,b=p+1,0,self.disk and b+1 or 1
            if not self.disk then s=nil end
        end
    end
    if not self.pages[n+1] then
        if self.read(p,b) then self.pages[n+1]={paragraph_index=p,char_offset=o,byte=b}
        else self.total=n end
    end
    return lines
end
function P:prepare(n,dir)
    self.pre=nil
    local lines=self:layout(n+dir)
    if lines then self.pre={n=n+dir,lines=lines} end
end
function P:locate(a,deadline)
    local function before(x)
        if a.byte and self.disk then return x.byte<=a.byte end
        return x.paragraph_index<a.paragraph_index or
          x.paragraph_index==a.paragraph_index and x.char_offset<=a.char_offset
    end
    while not self.total and before(self.pages[#self.pages]) do
        self:layout(#self.pages)
        if deadline and not self.total and before(self.pages[#self.pages]) and os.clock()>=deadline then return end
    end
    local lo,hi=1,#self.pages
    while lo<hi do
        local m=math.ceil((lo+hi)/2)
        if before(self.pages[m]) then lo=m else hi=m-1 end
    end
    return lo
end
function P.format(src,font,c)
    local margin=({24,46,80})[c.margin]
    local step=c.font_size+({10,18,28})[c.line_spacing]
    local p=P.new(src,font,c.font_size,1072-2*margin,math.floor((1404-2*margin)/step))
    p.margin,p.step=margin,step
    if p.disk and (p.read(0,1) or ""):sub(1,3)=="\239\187\191" then p.pages[1].byte=4 end
    return p
end
return P
