local ffi=require("ffi")
local C=ffi.C
local I={}
I.__index=I
function I.open(w,h)
    require("ffi/linux_input_h")
    ffi.cdef[[struct input_absinfo { int value, minimum, maximum, fuzz, flat, resolution; };]]
    local fd=C.open("/dev/input/event1",C.O_CLOEXEC+C.O_NONBLOCK)
    assert(fd>=0,"event1")
    if C.ioctl(fd,C.EVIOCGRAB,ffi.new("int",1))~=0 then C.close(fd); error("EVIOCGRAB") end
    local function axis(code,len)
        local a=ffi.new("struct input_absinfo[1]")
        -- Linux 3.0 EVIOCGABS = _IOR('E',0x40+code,struct input_absinfo)
        if C.ioctl(fd,0x80004540+ffi.sizeof(a)*65536+code,a)<0 then return end
        local lo,hi=a[0].minimum,a[0].maximum
        if hi<=lo then return end
        return function(v) return math.min(len-1,math.max(0,math.floor((v-lo)*(len-1)/(hi-lo)+0.5))) end
    end
    local map={[53]=axis(53,w),[54]=axis(54,h),[0]=axis(0,w),[1]=axis(1,h)}
    assert(map[53] and map[54] or map[0] and map[1],"touch axes")
    local p=ffi.new("struct pollfd[1]")
    p[0].fd,p[0].events=fd,C.POLLIN
    return setmetatable({fd=fd,p=p,map=map,slot=0,ev=ffi.new("struct input_event[32]")},I)
end
function I:event(t,c,v,ms)
    if t==3 then
        if c==47 then self.slot=v
        elseif self.slot==0 and not self.skip then
            if c==57 then self.down=v>=0
            elseif self.map[c] then
                if c==0 or c==53 then self.x=self.map[c](v) else self.y=self.map[c](v) end
                self.seen=true
            end
        end
    elseif t==1 and c==330 then self.down=v==1
    elseif t==0 and c==2 then self.typeA=true; self.skip=self.seen
    elseif t==0 and c==3 then self.down=false; self.start=nil
    elseif t==0 and c==0 then
        if self.typeA then self.down=self.seen or false end
        self.seen,self.skip=false,false
        if self.down and self.x and self.y then
            if not self.start then
                self.start={self.x,self.y,ms}
                self.px,self.py=self.x,self.y
                if self.drag_mode then return {drag=true,x0=self.x,y0=self.y,x1=self.x,y1=self.y} end
            elseif self.drag_mode and (self.x~=self.px or self.y~=self.py) then
                local ox,oy=self.px or self.x,self.py or self.y
                self.px,self.py=self.x,self.y
                return {drag=true,x0=ox,y0=oy,x1=self.x,y1=self.y}
            end
        elseif not self.down and self.start then
            local a=self.start
            self.start,self.px,self.py=nil,nil,nil
            if self.drag_mode then
                local dx,dy=self.x-a[1],self.y-a[2]
                if math.abs(dx)<55 and math.abs(dy)<55 and ms-a[3]<900 then return {x=self.x,y=self.y} end
                return
            end
            local dx,dy=self.x-a[1],self.y-a[2]
            if self.last and ms-self.last<100 and math.abs(self.x-self.lx)<50 and math.abs(self.y-self.ly)<50 then return end
            self.last,self.lx,self.ly=ms,self.x,self.y
            if a[2]<64 and dy>120 and dy>math.abs(dx) then return {pull=true} end
            if math.abs(dy)>90 and math.abs(dy)>math.abs(dx)*1.5 then return {scroll=-dy} end
            if math.abs(dx)>120 and math.abs(dx)>math.abs(dy)*2 then return {dir=dx<0 and 1 or -1} end
            if math.abs(dx)<55 and math.abs(dy)<55 and ms-a[3]<900 then return {x=self.x,y=self.y} end
        end
    end
end
function I:poll(timeout)
    local hits={}
    local n=C.poll(self.p,1,timeout)
    if n<0 and ffi.errno()==4 then return hits end
    assert(n>=0)
    while n>0 do
        local bytes=tonumber(C.read(self.fd,self.ev,ffi.sizeof(self.ev)))
        if bytes<0 and ffi.errno()==C.EAGAIN then break end
        assert(bytes>0,"touch read")
        for j=0,bytes/ffi.sizeof(self.ev[0])-1 do
            local e=self.ev[j]
            local hit=self:event(e.type,e.code,e.value,tonumber(e.time.tv_sec)*1000+tonumber(e.time.tv_usec)/1000)
            if hit then hits[#hits+1]=hit end
        end
        if bytes<ffi.sizeof(self.ev) then break end
    end
    return hits
end
function I:close()
    C.ioctl(self.fd,C.EVIOCGRAB,ffi.new("int",0))
    C.close(self.fd)
end
return I
