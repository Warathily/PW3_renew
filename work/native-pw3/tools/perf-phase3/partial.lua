local front,previous,lastMode,lastMessage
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