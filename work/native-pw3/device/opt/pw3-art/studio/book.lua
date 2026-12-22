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
assert(db.sqlite3_open_v2("/var/local/cc.db",out,1,nil)==0)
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

local ctx=arg[1] or ""
local path=ctx:match("[?&]path=([^&]+)") or ctx:match("file://(/mnt/us/documents/[^?]*)") or ctx:match("app://com%.lab126%.booklet%.reader(/mnt/us/documents/[^?]*)")
if not path then os.exit(2) end
path=path:gsub("%%(%x%x)",function(h)return string.char(tonumber(h,16)) end)
local rows=query("select p_thumbnail from Entries where p_location='"..path:gsub("'","''").."' limit 1",1)
db.sqlite3_close(conn)
local thumb=rows[1] and rows[1][1]
if not thumb or not thumb:match("^/mnt/us/") then os.exit(3) end
ffi.cdef[[
void g_type_init(void);
void *gdk_pixbuf_new_from_file_at_scale(const char*,int,int,int,void*);
void *gdk_pixbuf_new(int,int,int,int,int);
void gdk_pixbuf_fill(void*,unsigned int);
int gdk_pixbuf_get_width(void*);int gdk_pixbuf_get_height(void*);
void gdk_pixbuf_copy_area(void*,int,int,int,int,void*,int,int);
int gdk_pixbuf_save(void*,const char*,const char*,void*,...);
]]
local o=ffi.load("libgobject-2.0.so")
o.g_type_init()
local g=ffi.load("libgdk_pixbuf-2.0.so")
local src=g.gdk_pixbuf_new_from_file_at_scale(thumb,1072,1448,1,nil)
if src==nil then os.exit(4) end
local dest=g.gdk_pixbuf_new(0,0,8,1072,1448)
assert(dest~=nil)
g.gdk_pixbuf_fill(dest,0xffffffff)
local a,b=g.gdk_pixbuf_get_width(src),g.gdk_pixbuf_get_height(src)
g.gdk_pixbuf_copy_area(src,0,0,a,b,dest,math.floor((1072-a)/2),math.floor((1448-b)/2))
local tmp="/tmp/pw3-scenes/book.new"
assert(g.gdk_pixbuf_save(dest,tmp,"png",nil,"compression","1",ffi.cast("void*",0))~=0)
assert(os.rename(tmp,"/tmp/pw3-scenes/book.png"))
