local ffi=require("ffi")
local floor,min,max=math.floor,math.min,math.max
local Sketch={}
Sketch.__index=Sketch

function Sketch.new(w,h)
    w,h=w or 960,h or 960
    assert(w>0 and h>0 and w%1==0 and h%1==0)
    local self=setmetatable({w=w,h=h,buf=ffi.new("uint8_t[?]",w*h),radius=4},Sketch)
    self:clear()
    return self
end

function Sketch:clear()
    self:lift()
    ffi.fill(self.buf,self.w*self.h,255)
end

function Sketch:stroke(x,y,x1,y1,r,color)
    x,y,x1,y1=floor(x),floor(y),floor(x1),floor(y1)
    r=floor(r or self.radius)
    color=color or (r==14 and 255 or 0)
    local dx,dy=math.abs(x1-x),-math.abs(y1-y)
    local sx,sy=x<x1 and 1 or -1,y<y1 and 1 or -1
    local err=dx+dy
    while true do
        for j=max(-r,-y),min(r,self.h-1-y) do
            local span=floor(math.sqrt(r*r-j*j))
            local a,b=max(0,x-span),min(self.w-1,x+span)
            if a<=b then ffi.fill(self.buf+(y+j)*self.w+a,b-a+1,color) end
        end
        if x==x1 and y==y1 then break end
        local e=2*err
        if e>=dy then err=err+dy; x=x+sx end
        if e<=dx then err=err+dx; y=y+sy end
    end
end

function Sketch:save_pgm(path)
    local file,msg=io.open(path,"wb")
    if not file then return nil,msg end
    local ok,err=file:write(("P5\n%d %d\n255\n"):format(self.w,self.h),ffi.string(self.buf,self.w*self.h))
    local closed,why=file:close()
    if not ok or not closed then return nil,err or why end
    return true
end

function Sketch:load_pgm(path)
    local file,msg=io.open(path,"rb")
    if not file then return nil,msg end
    local function token()
        local c=file:read(1)
        while c and (c:match("%s") or c=="#") do
            if c=="#" then file:read("*l") end
            c=file:read(1)
        end
        local t=""
        while c and not c:match("%s") and #t<16 do
            t=t..c
            c=file:read(1)
        end
        return t
    end
    local magic,w,h,gray=token(),token(),token(),token()
    if magic~="P5" or tonumber(w)~=self.w or tonumber(h)~=self.h or gray~="255" then
        file:close()
        return nil,"PGM header or dimensions"
    end
    local n=self.w*self.h
    local pixels=file:read(n)
    file:close()
    if not pixels or #pixels~=n then return nil,"Incomplete PGM"
    end
    ffi.copy(self.buf,pixels,n)
    return true
end

-- Canvas-relative samples. Only submit the damaged rectangle to the EPDC.
function Sketch:draw(fb,x,y,x1,y1)
    local r=self.radius
    x,y,x1,y1=floor(x),floor(y),floor(x1),floor(y1)
    local l,t=max(0,min(x,x1)-r),max(0,min(y,y1)-r)
    local b,d=min(self.w-1,max(x,x1)+r),min(self.h-1,max(y,y1)+r)
    if b<l or d<t then return end
    self:stroke(x,y,x1,y1,r)
    fb:blit(self.left+l,self.top+t,b-l+1,d-t+1,self.buf+t*self.w+l,self.w)
    fb:flush(fb.A2)
end

-- Hosts with move events can stream samples and lift on release.
function Sketch:lift()
    self.lastX,self.lastY=nil,nil
end

function Sketch:sample(fb,x,y)
    if x<0 or y<0 or x>=self.w or y>=self.h then self:lift(); return end
    self:draw(fb,self.lastX or x,self.lastY or y,x,y)
    self.lastX,self.lastY=x,y
end

function Sketch:render(fb,font,ui,s)
    ui.hits={}
    fb:rect(0,0,fb.w,fb.h,255)
    ui:area(32,32,166,88,"sketch_back")
    ui.icon(fb,"←",64,76)
    ui:center(88,88,100,"返回",30)
    ui:center(212,90,490,s.t or "画板",38)
    ui:button(724,32,140,88,"清空","sketch_clear")
    ui.hits[#ui.hits].tap=function() self:clear() end
    ui:button(880,32,140,88,"保存","sketch_save",nil,true)
    fb:line(56,144,960,176)
    for i,r in ipairs({2,4,8,14}) do
        local x=56+(i-1)*244
        ui:button(x,176,228,84,({"细","中","粗","橡皮"})[i],"sketch_pen",r,r==self.radius)
        ui.hits[#ui.hits].tap=function() self:lift(); self.radius=r end
    end
    self.left,self.top=floor((fb.w-self.w)/2),312
    local x,y=self.left,self.top
    fb:rect(x-3,y-3,self.w+6,self.h+6,0)
    fb:blit(x,y,self.w,self.h,self.buf,self.w)
    ui:area(x,y,self.w,self.h,"sketch_canvas",nil,function(a,b)
        self:sample(fb,a-x,b-y)
    end)
    ui:button(816,1312,200,86,"抬笔","sketch_lift",nil,self.lastX~=nil)
    ui.hits[#ui.hits].tap=function() self:lift() end
    ui:center(56,1364,730,s.message or "点按连线，抬笔后开始下一笔",26,92)
end
return Sketch
