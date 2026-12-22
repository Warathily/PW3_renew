local ffi=require("ffi")
ffi.cdef[[
typedef struct _XDisplay Display;
Display *XOpenDisplay(const char *);
int XCloseDisplay(Display *);
int XSync(Display *,int);
int XTestFakeMotionEvent(Display *,int,int,int,unsigned long);
int XTestFakeButtonEvent(Display *,unsigned int,int,unsigned long);
]]
local x=ffi.load("/usr/lib/libX11.so")
local t=ffi.load("/usr/lib/libXtst.so")
local d=x.XOpenDisplay(":0.0")
assert(d~=nil)
assert(t.XTestFakeMotionEvent(d,0,tonumber(arg[1]),tonumber(arg[2]),0)~=0)
t.XTestFakeButtonEvent(d,1,1,20)
t.XTestFakeButtonEvent(d,1,0,90)
x.XSync(d,0)
x.XCloseDisplay(d)
