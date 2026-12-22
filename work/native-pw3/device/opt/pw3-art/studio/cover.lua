local ffi=require("ffi")
local json=dofile("/mnt/us/koreader/common/dkjson.lua")
local root="/mnt/us/pw3-art/"
local db=ffi.load("/usr/lib/libsqlite3.so")
ffi.cdef[[
int sqlite3_open_v2(const char*,void**,int,const char*);
int sqlite3_prepare_v2(void*,const char*,int,void**,void*);
int sqlite3_step(void*);int sqlite3_finalize(void*);
const char *sqlite3_column_text(void*,int);
int sqlite3_close(void*);int sqlite3_busy_timeout(void*,int);
int sqlite3_changes(void*);const char *sqlite3_errmsg(void*);
int usleep(unsigned int);
]]
local out=ffi.new("void*[1]")
assert(db.sqlite3_open_v2("/var/local/cc.db",out,2,nil)==0)
local conn=out[0]
db.sqlite3_busy_timeout(conn,1500)
local function query(sql,n)
 local st=ffi.new("void*[1]")
 assert(db.sqlite3_prepare_v2(conn,sql,-1,st,nil)==0,ffi.string(db.sqlite3_errmsg(conn)))
 local rows={}
 while true do
  local r=db.sqlite3_step(st[0])
  if r==101 then break end
  assert(r==100,ffi.string(db.sqlite3_errmsg(conn)))
  local row={}
  for i=1,n do
   local x=db.sqlite3_column_text(st[0],i-1)
   row[i]=x~=nil and ffi.string(x) or ""
  end
  rows[#rows+1]=row
 end
 db.sqlite3_finalize(st[0])
 return rows
end
local function quote(s)return "'"..s:gsub("'","''").."'" end
local function trim(s)return (s:gsub("​",""):gsub("^%s+",""):gsub("%s+$","")) end
local function exists(path)
 local f=io.open(path,"rb");if not f then return false end
 local b=f:read(1);f:close();return b~=nil
end
local function header(path)
 local f=io.open(path,"rb");if not f then return "" end
 local h=f:read(65536);f:close();return h or ""
end
local function embedded(data,path)
 if data:sub(61,68)~="BOOKMOBI" then return true end
 local i=data:find("EXTH",1,true)
 if not i then return true end
 local function int(j)
  local a,b,c,d=data:byte(j,j+3)
  if not d then return -1 end
  return ((a*256+b)*256+c)*256+d
 end
 local count=int(i+8)
 if count<0 or count>1000 then return true end
 local j=i+12
 for k=1,count do
  local code,len=int(j),int(j+4)
  if code==201 or code==202 then
   if not path then return true end
   local m=int(79)+17
   if data:sub(m,m+3)~="MOBI" then return true end
   local rec=int(m+92)+int(j+8)
   if rec<0 or rec>16000 then return true end
   local start,stop=int(79+rec*8),int(87+rec*8)
   if start>0 and stop>start and stop-start<5000000 then
    local f=io.open(path,"rb");if not f then return true end
    f:seek("set",start);local bytes=f:read(stop-start);f:close()
    if bytes and bytes:sub(1,3)=="\255\216\255" then return bytes end
   end
  end
  if len<8 or j+len-1>#data then return true end
  j=j+len
 end
 return false
end
ffi.cdef[[int ucnv_convert_58(const char*,const char*,char*,int,const char*,int,int*);]]
local function textauthor(file,title)
 local b=header(file)
 local enc=b:sub(1,2)=="\255\254" and "UTF-16LE" or b:sub(1,2)=="\254\255" and "UTF-16BE" or "GB18030"
 local function pick(s)
  local prev=""
  for line in s:sub(1,4096):gmatch("[^\r\n]+") do
   line=trim(line)
   local a=line:match("^作者：(.+)") or line:match("^作者:(.+)") or line:match("^Author:%s*(.+)")
   if a then return trim(a:gsub("【.*$","")) end
   if prev:find(title,1,true) and #line>=6 and #line<=12 and not line:find("[%s%p%d]") and not line:find("第",1,true) and not line:find("。",1,true) then return line end
   if line~="" then prev=line end
  end
 end
 local a=pick(b)
 if a and not a:find("\0",1,true) then return a end
 local icu=ffi.load("/usr/lib/libicuuc.so")
 local buf=ffi.new("char[32768]")
 local code=ffi.new("int[1]")
 local n=icu.ucnv_convert_58("UTF-8",enc,buf,32768,b,math.min(#b,8192),code)
 if code[0]>0 or n<1 or n>32768 then return "" end
 return pick(ffi.string(buf,n)) or ""
end
local function metadata(r)
 local id,path,title,credits,mime,old,pos,key=unpack(r)
 local stem=path:match("([^/]+)$"):gsub("%.[^.]+$","")
 if key~="" and stem:sub(-#key-1)=="_"..key then stem=stem:sub(1,-#key-2) end
 title=trim(title)
 if title=="" then title=stem end
 local authors={}
 for _,v in ipairs(json.decode(credits) or {}) do
  local a=v.name and v.name.display
  if a and v.kind=="Author" and not a:find("@",1,true) and a~="SendToKindle" then authors[#authors+1]=a end
 end
 local author=table.concat(authors,"、")
 if author=="" and mime=="text/plain" then author=textauthor(path,title) end
 local tag
 for _,pattern in ipairs({"第%s*%d+%s*卷","第%s*%d+%s*话","第%s*%d+%s*話","第%s*%d+%s*册","第%s*%d+%s*版","卷%d+","話%d+%-?%d*","[Vv]ol%.?%s*%d+"}) do
  tag=title:match(pattern) or stem:match(pattern)
  if tag then break end
 end
 tag=tag or pos
 local manga=path:find("/漫画/",1,true) or title:find("漫画",1,true) or tag:find("话",1,true) or tag:find("話",1,true)
 local kind=manga and "漫画" or mime=="application/pdf" and "PDF" or mime=="application/x-mobi8-ebook" and r[9]=="PDOC" and "文章" or "图书"
 if manga then title=title:gsub("^%d+_","") end
 if tag~="" then
  local i,j=title:find(tag,1,true)
  if i then
   local t=trim((title:sub(1,i-1)..title:sub(j+1)):gsub("[_%- ]+$",""))
   if t=="机翻" then title=tag.." 机翻";tag="" elseif t=="" or t:match("^%d+$") then title=tag;tag="" else title=t end
  end
 end
 return title,author,kind,tag
end
local function original(path)
 if path:match("%.kfx$") then
  local f=io.open(path:sub(1,-5)..".sdr/assets/metadata.kfx","rb")
  if not f then return end
  local b=f:read(4000000);f:close()
  if not b or b:sub(1,4)~="CONT" then return end
  local i=b:find("\255\216\255",1,true)
  local j=i and b:find("\255\217",i+3,true)
  if j and not b:find("\255\216\255",j+2,true) then return b:sub(i,j+1) end
 elseif path:match("%.azw3$") or path:match("%.mobi$") then
  local data=embedded(header(path),path)
  if type(data)=="string" then return data end
 end
end
local rows=query([[select p_uuid,p_location,p_titles_0_nominal,j_credits,p_mimeType,p_thumbnail,
(select d_itemPositionLabel from Series where d_itemCdeKey=Entries.p_cdeKey limit 1),p_cdeKey,p_cdeType
from Entries where p_type='Entry:Item' and p_isVisibleInHome=1 and p_location like '/mnt/us/documents/%'
and p_cover is null and p_mimeType in ('application/pdf','text/plain','application/x-mobi8-ebook','application/x-mobipocket-ebook','application/x-kfx-ebook')]],9)
local draw,changed,recovered=nil,0,0
local function write(path,data)
 local f=assert(io.open(path..".tmp","wb"));assert(f:write(data));assert(f:close());assert(os.rename(path..".tmp",path))
end
local config="/var/local/pw3-art/selection"
local selection=trim(header(config))
if selection=="" then selection="fixed sea" end
local pool={}
for item in selection:gmatch(" ([a-z]+)") do
 if item=="fish" or item=="cloud" or item=="sea" or item=="qwen" or item=="gpt" or item=="gemini" or item=="grok" or item=="glm" then pool[#pool+1]=item end
end
assert(#pool>0 and (selection:match("^random ") or (#pool==1 and selection:match("^fixed "))))
math.randomseed(os.time()+math.floor(os.clock()*10000))
local rendered=0
local function process(r)
 local id,path,title,credits,mime,old=unpack(r)
 if not id:match("^[%w%-]+$") or path=="/mnt/us/documents/My Clippings.txt" or title:find("KPPMainAppV2_",1,true) then return end
 local base=root.."covers/"..id
 local record="/var/local/pw3-art/"..id
 local assignment="/var/local/pw3-art/styles/"..id
 local current=header(assignment)
 local managed=old==base.."-embedded.jpg" or old==base.."-null.png" or old==base.."-zero.png" or old==base.."-missing.png" or old==base.."-original.jpg"
 local function update(value)
  query("update Entries set p_thumbnail="..value.." where p_uuid="..quote(id).." and p_location="..quote(path).." and p_cover is null and "..(old=="" and "p_thumbnail is null" or "p_thumbnail="..quote(old)),0)
  changed=changed+db.sqlite3_changes(conn)
 end
 if managed then
  local prev=old==base.."-zero.png" and "0" or ""
  if old==base.."-missing.png" or old==base.."-original.jpg" then
   prev=header(record)
   if not prev:match("^/mnt/us/system/thumbnails/[^/]+$") then return end
   if exists(prev) then update(quote(prev));return end
  end
  if arg[1]=="restore" then update(prev=="" and "NULL" or quote(prev));return end
  if old==base.."-original.jpg" or old==base.."-embedded.jpg" then return end
  if exists(old) and arg[1]~="redo" and current:match("^([^\n]+)")==selection then return end
  r[6]=prev
 elseif arg[1]=="restore" then return end
 local source=r[6]
 local missing=source:match("^/mnt/us/system/thumbnails/[^/]+$")
 if missing then if exists(source) then return end
 elseif source~="" and not (source=="0" and mime=="application/pdf") then return end
 if not exists(path) then return end
 local art=original(path)
 if art==nil and not missing and mime~="application/pdf" and mime~="text/plain" and mime~="application/x-kfx-ebook" and embedded(header(path)) then return end
 local file=base..(source=="0" and "-zero" or missing and "-missing" or "-null")..".png"
 if art then file=base..(missing and "-original.jpg" or "-embedded.jpg") end
 if arg[1]=="preview" then print(art and "original" or "generate",title);return end
 if missing and not managed then write(record,source) end
 if art then write(file,art);recovered=recovered+1
 else
  local style=pool[math.random(#pool)]
  if current:match("^([^\n]+)")==selection then style=current:match("\n(%a+)$") or style end
  draw=draw or dofile("/opt/pw3-art/studio/render.lua")
  draw(file..".tmp",style,metadata(r))
  assert(os.rename(file..".tmp",file))
  write(assignment,selection.."\n"..style)
  rendered=rendered+1
 end
 if old~=file then update(quote(file)) end
 ffi.C.usleep(60000)
end
for _,r in ipairs(rows) do
 if arg[2] and r[1]~=arg[2] then else
 if arg[1]=="apply" and trim(header(config))~=selection then break end
 local ok,err=pcall(process,r)
 if not ok then print("error",r[1],err) end
 end
end
db.sqlite3_close(conn)
print("rendered",rendered,"updated",changed,"original",recovered)