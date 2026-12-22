ffi.cdef[[
int XConnectionNumber(void*);
struct pw3_fd {int fd;short events,revents;};
int poll(struct pw3_fd*,unsigned long,int);
int XDamageQueryExtension(void*,int*,int*);
XID XDamageCreate(void*,XID,int);
void XDamageSubtract(void*,XID,XID,XID);
]]
local fd=ffi.new("struct pw3_fd[1]")
fd[0].fd=X.XConnectionNumber(d);fd[0].events=1
X.XSelectInput(d,parent,131072+32768)
local ok,D=pcall(ffi.load,"libXdamage.so")
local base=ffi.new("int[2]")
local damage
if ok and D.XDamageQueryExtension(d,base,base+1)~=0 then
 damage=D.XDamageCreate(d,parent,3)
end
local dirty=true
while true do
 while X.XPending(d)>0 do
  X.XNextEvent(d,ev);local e=ffi.cast("Click*",ev)
  if e.type==17 or e.type==18 then return
  elseif damage and e.type==base[0] then
   D.XDamageSubtract(d,damage,0,0);dirty=true
  elseif e.type==12 then
   if e.window==page then display() elseif e.window==button and not page then row() else dirty=true end
  elseif e.type==5 then press(e.window,e.x,e.y);dirty=true end
 end
 X.XFlush(d)
 if X.XPending(d)==0 then
  local timeout=page and 10000 or dirty and 100 or damage and 5000 or 900
  local n=ffi.C.poll(fd,1,timeout)
  if n<0 and ffi.errno()~=4 then return end
  if n==0 and not page then
   dirty=false
   local root=atroot()
   if root and not button then button=make(541,132)
   elseif not root and button then X.XDestroyWindow(d,button);button=nil end
  end
 end
end