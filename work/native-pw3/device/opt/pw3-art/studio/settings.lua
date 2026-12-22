local ffi=require("ffi")
local canvas=dofile("/opt/pw3-art/studio/paint.lua")
ffi.cdef[[
typedef unsigned long XID;
typedef struct {int type;unsigned long serial;int send;void *display;XID window,root,subwindow,time;int x,y,x_root,y_root;unsigned int state,button;int same;} Click;
void* XOpenDisplay(const char*);int XDefaultScreen(void*);void* XDefaultVisual(void*,int);
XID XCreateSimpleWindow(void*,XID,int,int,unsigned,unsigned,unsigned,unsigned long,unsigned long);
int XGetWindowAttributes(void*,XID,void*);int XMapRaised(void*,XID);int XUnmapWindow(void*,XID);int XSelectInput(void*,XID,long);
int XDestroyWindow(void*,XID);int XFlush(void*);int XPending(void*);int XNextEvent(void*,void*);
void* XCreateGC(void*,XID,unsigned long,void*);int XFreeGC(void*,void*);
void* XCreateImage(void*,void*,unsigned,int,int,void*,unsigned,unsigned,int,int);
void* XGetImage(void*,XID,int,int,unsigned,unsigned,unsigned long,int);
int XPutImage(void*,XID,void*,void*,int,int,int,int,unsigned,unsigned);
unsigned long XGetPixel(void*,int,int);int XDestroyImage(void*);
void *malloc(size_t);int usleep(unsigned);
]]
local X=ffi.load("libX11.so")
local d=X.XOpenDisplay(":0.0");assert(d~=nil)
local parent=assert(tonumber(arg[1]))
local gc=X.XCreateGC(d,parent,0,nil)
local visual=X.XDefaultVisual(d,X.XDefaultScreen(d))
local ev=ffi.new("long[32]")
local button,page
local folder="/var/local/pw3-art/"
local names={"大肥鱼","克劳德","海风","Qwen娘","GPT娘","Gemini娘","Grok娘","GLM娘"}
local styles={"fish","cloud","sea","qwen","gpt","gemini","grok","glm"}
local choice={};local mode="random"
local function read(f)
 local file=io.open(folder..f,"r");if not file then return end
 local v=file:read("*l");file:close();return v
end
local function load()
 local v=read("selection") or "fixed sea"
 mode=v:match("^%a+")
 for i,s in ipairs(styles) do choice[i]=v:find(" "..s,1,true)~=nil end
end
local function save()
 local out=mode
 for i,s in ipairs(styles) do if choice[i] then out=out.." "..s end end
 if out==mode then return false end
 local f=assert(io.open(folder.."selection.new","w"));assert(f:write(out,"\n"));assert(f:close())
 assert(os.rename(folder.."selection.new",folder.."selection"));return true
end
local function make(top,h)
 local w=X.XCreateSimpleWindow(d,parent,0,top,1072,h,0,0,255)
 X.XSelectInput(d,w,32768+4+8);X.XMapRaised(d,w);return w
end
local function put(w,x,y)
 return function(buf,a,b)
  local p=ffi.C.malloc(a*b);assert(p~=nil);ffi.copy(p,buf,a*b)
  local im=X.XCreateImage(d,visual,8,2,0,p,a,b,8,a);assert(im~=nil)
  X.XPutImage(d,w,gc,im,0,0,x or 0,y or 0,a,b)
  X.XDestroyImage(im);X.XFlush(d)
 end
end
local function row()
 local text,box,path,pic,finish=canvas(1072,132)
 box(46,0,980,2,.83)
 box(48,42,52,53,0);box(53,47,42,43,1)
 path({54,85,69,68,79,77,89,65,98,81,98,89,54,89},0)
 box(60,54,9,9,0)
 text("通用书封",130,36,420,39,32,60)
 path({958,48,977,67,958,86},0,5)
 finish(nil,put(button))
end
local front,previous,lastMode,lastMessage
local function full(message)
 local text,box,path,pic,finish=canvas(1072,1232,true)
 text("‹  返回",42,32,224,36,28,56)
 text("通用书封",440,27,260,43,36,60)
 box(0,113,1072,2,.75)
 for i,m in ipairs({"random","fixed"}) do
  local x=46+(i-1)*490
  box(x,140,488,84,0);if m~=mode then box(x+3,143,482,78,1) end
  text(i==1 and "随机分配" or "指定一款",x+168,157,300,37,30,60,m==mode)
 end
 local n=0
 for i,s in ipairs(styles) do
  local x=46+((i-1)%4)*252
  local y=248+math.floor((i-1)/4)*382
  local v=choice[i];if v then n=n+1 end
  box(x,y,222,328,v and 0 or .67)
  pic("/mnt/us/pw3-art/sample-"..s..".png",x+5,y+5,212,318,360,540)
  box(x+156,y+10,56,56,1);box(x+160,y+14,48,48,0)
  if v then path({x+168,y+36,x+180,y+48,x+200,y+25},1,6) else box(x+164,y+18,40,40,1) end
  text(names[i],x+({65,65,80,52,61,40,58,60})[i],y+332,179,31,27,43)
 end
 text(message or (mode=="random" and "每本书随机选一款，重新打开时保持不变。" or "所有无封面的书籍使用同一款书封。"),46,1014,990,30,26,46)
 box(46,1070,978,2,.7)
 text("已选 "..n.." 款",46,1120,360,36,30,55)
 box(681,1097,343,103,n>0 and 0 or .62)
 text("保存",813,1120,165,40,32,62,true)
 finish(nil,function(buf,w,h) front=buf;put(page)(buf,w,h) end)
end
local function release()
 front=nil;previous=nil;lastMode=nil;lastMessage=nil
 collectgarbage()
end
local function display(message,exposed)
 if exposed and front then put(page)(front,1072,1232);return end
 if not front then
  full(message)
 else
  local rects={}
  local function patch(x,y,w,h,paint)
   local text,box,path,pic,finish=canvas(w,h)
   paint(text,box,path)
   finish(nil,function(data)
    for j=0,h-1 do ffi.copy(front+(y+j)*1072+x,data+j*w,w) end
   end)
  end
  local function dirty(x,y,w,h)
   rects[#rects+1]={x,y,w,h}
  end
  if mode~=lastMode then
   patch(0,140,1072,84,function(text,box)
    for i,m in ipairs({"random","fixed"}) do
     local x=46+(i-1)*490
     box(x,0,488,84,0);if m~=mode then box(x+3,3,482,78,1) end
     text(i==1 and "随机分配" or "指定一款",x+168,17,300,37,30,60,m==mode)
    end
   end)
   dirty(44,140,984,84)
  end
  local n,old=0,0
  for i=1,#styles do
   local v=not not choice[i]
   if v then n=n+1 end
   if previous[i] then old=old+1 end
   if v~=previous[i] then
    local x,y=46+((i-1)%4)*252,248+math.floor((i-1)/4)*382
    local c=v and 0 or 171
    for j=0,327 do
     local p=front+(y+j)*1072+x
     if j<5 or j>=323 then ffi.fill(p,222,c)
     else ffi.fill(p,5,c);ffi.fill(p+217,5,c) end
    end
    patch(x+156,y+10,56,56,function(text,box,path)
     box(4,4,48,48,0)
     if v then path({12,26,24,38,44,15},1,6) else box(8,8,40,40,1) end
    end)
    dirty(x-2,y,224,328)
   end
  end
  if message~=lastMessage or mode~=lastMode then
   patch(0,1008,1072,60,function(text)
    text(message or (mode=="random" and "每本书随机选一款，重新打开时保持不变。" or "所有无封面的书籍使用同一款书封。"),46,6,990,30,26,46)
   end)
   dirty(0,1008,1072,60)
  end
  if n~=old then
   patch(40,1100,376,96,function(text) text("已选 "..n.." 款",6,20,360,36,30,55) end)
   dirty(40,1100,376,96)
   if n==0 or old==0 then
    patch(680,1096,348,108,function(text,box)
     box(1,1,343,103,n>0 and 0 or .62)
     text("保存",133,24,165,40,32,62,true)
    end)
    dirty(680,1096,348,108)
   end
  end
  if #rects>4 then put(page)(front,1072,1232)
  else
   for _,r in ipairs(rects) do
    local x,y,w,h=unpack(r)
    local buf=ffi.new("unsigned char[?]",w*h)
    for j=0,h-1 do ffi.copy(buf+j*w,front+(y+j)*1072+x,w) end
    put(page,x,y)(buf,w,h)
   end
  end
 end
 previous={}
 for i=1,#styles do previous[i]=not not choice[i] end
 lastMode,lastMessage=mode,message
end
local function atroot()
 local im=X.XGetImage(d,parent,44,64,60,430,255,2)
 if im==nil then return false end
 local count=0
 for _,pt in ipairs({{51,290},{73,300},{74,310},{57,420},{90,430},{49,550},{98,560},{48,690},{73,700}}) do
  if X.XGetPixel(im,pt[1]-44,pt[2]-280)<110 then count=count+1 end
 end
 X.XDestroyImage(im);return count>=8
end
local function press(w,x,y)
 if w==button and not page then load();page=make(0,1232);return end
 if not page or w~=page then return end
 if y<115 and x<300 then X.XDestroyWindow(d,page);page=nil;release();return end
 if y>=136 and y<=230 then
  mode=x<536 and "random" or "fixed"
  if mode=="fixed" then local found=false;for i=1,#styles do if choice[i] and not found then found=true else choice[i]=false end end end
 elseif y>=245 and y<1009 and x>=32 and x<1040 then
  local i=math.floor((x-32)/252)+1+4*math.floor((y-245)/382)
  if mode=="fixed" then choice={};choice[i]=true else choice[i]=not choice[i] end
 elseif y>=1090 and x>=660 then
  if save() then display("已保存，后台将更新书封。重新载入书库后可见。");return end
  display("请至少选择一款书封。");return
 else return end
 display()
end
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
   if e.window==page then display(nil,true) elseif e.window==button and not page then row() else dirty=true end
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