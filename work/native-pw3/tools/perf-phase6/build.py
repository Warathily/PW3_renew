from pathlib import Path
Path("stage").mkdir(exist_ok=True)
s=Path('before/animate.lua').read_text()
s=s[:s.index('dofile(')]+"""package.path="/mnt/us/koreader/?.lua;"..package.path
package.cpath="/usr/lib/lua/?.so;"..package.cpath
require('ffi/posix_h')
require('ffi/mxcfb_kindle_h')
local lfs=assert(package.loadlib('/mnt/us/koreader/libs/libkoreader-lfs.so','luaopen_lfs'))()
local lipc=assert(require('liblipclua').init('com.pw3.snow'))
local function get(source,name)
 local ok,v=pcall(lipc.get_string_property,lipc,source,name)
 if ok then return v end
end
local function screen()
 if lfs.attributes('/mnt/us/pw3-art/DISABLE') then return false end
 if lfs.symlinkattributes('/tmp/pw3-scenes/current.png','target')~='snow.png' then return false end
 local app=get('com.lab126.appmgrd','activeApp')
 return app and app~='' and app~='com.lab126.booklet.reader' and get('com.lab126.powerd','state')=='screenSaver'
end
local function read(path)
 local f=io.open(path,'r');if not f then return end
 local line=f:read('*l');f:close();return line
end
local function geometry()
 local p='/sys/class/graphics/fb0/'
 return read(p..'name')=='mxc_epdc_fb' and read(p..'bits_per_pixel')=='8'
  and read(p..'stride')=='1088' and read(p..'virtual_size')=='1088,6144'
  and read(p..'pan')=='0,0' and read(p..'rotate')=='3'
end
"""+s[s.index('local frames='):]
s=s.replace('local function apply(frame,output)','local bytes=ffi.cast("const uint8_t*",packed)\nlocal function apply(frame,output)').replace('assert(output:seek("set",offset));assert(output:write(packed:sub(p+4,p+3+n)))','ffi.copy(output+offset,bytes+p+3,n)')
s=s[:s.index('local fb=')]+"""if not geometry() or not screen() then lipc:close();return end
local length=1575424
local fd=C.open('/dev/fb0',C.O_RDWR)
assert(fd>=0)
local ptr=C.mmap(nil,length,bit.bor(C.PROT_READ,C.PROT_WRITE),C.MAP_SHARED,fd,0)
assert(tonumber(ffi.cast('intptr_t',ptr))~=C.MAP_FAILED)
local fb=ffi.cast('uint8_t*',ptr)
"""+s[s.index('local u='):]
s=s[:s.index('local function screen()',s.index('local marker='))]+s[s.index('local function draw('):]
s=s.replace('for round=1,3 do','local function play()\nfor round=1,3 do').replace('if not screen() then return end','if not geometry() or not screen() then return end')
s=s.replace('assert(fb:seek("set",0));assert(fb:write(raw));','ffi.copy(fb,raw,length);')
s+="""

end
local ok,err=pcall(play)
C.munmap(ptr,length)
C.close(fd)
lipc:close()
assert(ok,err)
"""
Path('stage/animate.lua').write_bytes(s.encode())
