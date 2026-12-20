local ffi=require("ffi")
local C=ffi.C
local F={DU=1,GC16=2,GC16_FAST=3,A2=4,GL16=5,REAGL=8}
F.__index=F
local function check(n) assert(n>=0,"fb errno "..ffi.errno()); return n end
function F.new(mode)
    local f=setmetatable({w=1072,h=1448,count=0,marker=0},F)
    if mode~="off" then
        require("ffi/posix_h")
        require("ffi/linux_fb_h")
        require("ffi/mxcfb_kindle_h")
        assert(ffi.sizeof("struct mxcfb_update_data")==72)
        local fd=check(C.open("/dev/fb0",C.O_CLOEXEC+(mode=="info" and 0 or C.O_RDWR)))
        local fix=ffi.new("struct fb_fix_screeninfo[1]")
        local v=ffi.new("struct fb_var_screeninfo[1]")
        check(C.ioctl(fd,C.FBIOGET_FSCREENINFO,fix))
        check(C.ioctl(fd,C.FBIOGET_VSCREENINFO,v))
        f.stride=fix[0].line_length
        local a=v[0]
        print(a.xres,a.yres,a.bits_per_pixel,f.stride)
        assert(a.xres==f.w and a.yres==f.h and a.bits_per_pixel==8 and f.stride>=a.xoffset+f.w)
        if mode=="info" then C.close(fd); return f end
        f.len=f.stride*(a.yoffset+f.h)
        assert(f.len<=fix[0].smem_len)
        f.map=C.mmap(nil,f.len,C.PROT_READ+C.PROT_WRITE,C.MAP_SHARED,fd,0)
        assert(f.map~=ffi.cast("void *",-1))
        f.dst=ffi.cast("uint8_t*",f.map)+a.yoffset*f.stride+a.xoffset
        f.fd=fd
    end
    f.buf=ffi.new("uint8_t[?]",f.w*f.h)
    return f
end
function F:rect(x,y,w,h,color,bitmap,pitch)
    local l,t,r,b=math.max(x,0),math.max(y,0),math.min(x+w,self.w),math.min(y+h,self.h)
    if l>=r or t>=b then return end
    local d=self.dirty or {l,t,r,b}
    self.dirty={math.min(d[1],l),math.min(d[2],t),math.max(d[3],r),math.max(d[4],b)}
    for j=t,b-1 do
        local p=self.buf+j*self.w+l
        if bitmap then
            local src=bitmap+(j-y)*pitch+l-x
            if color then
                for i=0,r-l-1 do p[i]=p[i]+(color-p[i])*src[i]/255 end
            else ffi.copy(p,src,r-l) end
        elseif color then ffi.fill(p,r-l,color)
        else for i=0,r-l-1 do p[i]=255-p[i] end end
    end
end
function F:line(x,y,w,c) self:rect(x,y,w,2,c) end
function F:invert(x,y,w,h) self:rect(x,y,w,h) end
function F:blit(x,y,w,h,p,pitch,c) self:rect(x,y,w,h,c,p,pitch) end
function F:wait()
    if not self.busy then return end
    local m=ffi.new("struct mxcfb_update_marker_data[1]")
    m[0].update_marker=self.marker
    check(C.ioctl(self.fd,C.MXCFB_WAIT_FOR_UPDATE_COMPLETE,m))
    self.busy=false
end
function F:flush(wave)
    if not self.dirty and wave~=F.GC16 then return end
    self:wait()
    local full=wave==F.GC16 or (not self.pageMode and self.count>=8)
    local d=full and {0,0,self.w,self.h} or self.dirty
    if full then wave=F.GC16 end
    self.dirty=nil
    self.count=full and 0 or self.count+1
    if not self.fd then return end
    local x,y,w,h=d[1],d[2],d[3]-d[1],d[4]-d[2]
    for j=y,y+h-1 do ffi.copy(self.dst+j*self.stride+x,self.buf+j*self.w+x,w) end
    local u=ffi.new("struct mxcfb_update_data[1]")
    self.marker=self.marker+1
    local a=u[0]
    a.update_region={y,x,w,h}
    a.waveform_mode=wave
    a.update_mode=(full or wave==F.REAGL) and 1 or 0
    a.temp=C.TEMP_USE_AUTO
    if wave==F.DU then a.flags=C.EPDC_FLAG_FORCE_MONOCHROME end
    if wave==F.REAGL then a.hist_bw_waveform_mode=wave; a.hist_gray_waveform_mode=wave end
    a.update_marker=self.marker
    check(C.ioctl(self.fd,C.MXCFB_SEND_UPDATE,u))
    self.busy=true
    check(C.ioctl(self.fd,C.MXCFB_WAIT_FOR_UPDATE_SUBMISSION,ffi.new("uint32_t[1]",self.marker)))
end
function F:flush_region(x,y,w,h,wave)
    local l,t=math.max(0,math.floor(x)),math.max(0,math.floor(y))
    local r,b=math.min(self.w,math.floor(x+w)),math.min(self.h,math.floor(y+h))
    if l>=r or t>=b then return end
    self:wait()
    self.dirty=nil
    if not self.fd then return end
    local rw,rh=r-l,b-t
    for j=t,b-1 do ffi.copy(self.dst+j*self.stride+l,self.buf+j*self.w+l,rw) end
    local u=ffi.new("struct mxcfb_update_data[1]")
    self.marker=self.marker+1
    local a=u[0]
    a.update_region={t,l,rw,rh}
    a.waveform_mode=wave or F.GL16
    a.update_mode=(wave==F.GC16) and 1 or 0
    a.temp=C.TEMP_USE_AUTO
    if a.waveform_mode==F.DU then a.flags=C.EPDC_FLAG_FORCE_MONOCHROME end
    a.update_marker=self.marker
    check(C.ioctl(self.fd,C.MXCFB_SEND_UPDATE,u))
    self.busy=true
    check(C.ioctl(self.fd,C.MXCFB_WAIT_FOR_UPDATE_SUBMISSION,ffi.new("uint32_t[1]",self.marker)))
end
function F:close()
    self:wait()
    if self.fd then C.munmap(self.map,self.len); C.close(self.fd) end
end
return F
