from run import *
s=Path('../../device/opt/pw3-art/studio/animate.lua').read_text()
code=s[:s.index('if not geometry()')]+"""
assert(get('com.lab126.powerd','state')=='active')
assert(get('com.lab126.appmgrd','activeApp')=='com.lab126.booklet.reader')
assert(not screen() and geometry())
assert(ffi.sizeof("struct mxcfb_update_data")==72)
local length=1575424
local function raw(i)
 local f=assert(io.open('/mnt/us/pw3-art/'..i..'.raw','rb'))
 local b=f:read('*a');f:close();assert(#b==length);return b
end
local buf=ffi.new('uint8_t[?]',length)
ffi.copy(buf,raw(1),length)
for r=1,3 do
 for _,id in ipairs({2,3,4,5,6,1}) do
  apply(frames[id],buf)
  assert(ffi.string(buf,length)==raw(id))
 end
end
print("18 frames exact")
local fd=C.open('/dev/fb0',C.O_RDWR)
assert(fd>=0)
local ptr=C.mmap(nil,length,C.PROT_READ,C.MAP_SHARED,fd,0)
assert(tonumber(ffi.cast('intptr_t',ptr))~=C.MAP_FAILED)
local f=assert(io.open('/dev/fb0','rb'))
local same=ffi.string(ptr,length)==f:read(length);f:close()
assert(C.munmap(ptr,length)==0)
C.close(fd);lipc:close()
print("read-only map match",same)
assert(same)
"""
print(get('/mnt/us/koreader/luajit -',code.encode()).decode())
