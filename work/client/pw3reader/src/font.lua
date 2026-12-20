local ffi=require("ffi")
local T=require("text")
local Font={}
Font.__index=Font
local default="/mnt/us/pw3reader/fonts/LXGWWenKai-Medium.ttf"
local dirs={"/mnt/us/pw3reader/fonts/","/mnt/us/fonts/","/usr/java/lib/fonts/","/var/local/font/mnt/zh-Hans_font/fonts/"}
local names={["LXGWWenKai-Medium"]="霞鹜文楷",STSongMedium="宋体",STHeitiMedium="黑体",
    ["NotoSansCJKsc-Regular"]="思源黑体"}
local fallback={"/usr/java/lib/fonts/STSongMedium.ttf","/usr/java/lib/fonts/STHeitiMedium.ttf",
    "/mnt/us/koreader/fonts/noto/NotoSansCJKsc-Regular.otf"}
function Font.scan(paths)
    local pipe
    if not paths then
        pipe=io.popen("find "..table.concat(dirs," ").." -maxdepth 1 -type f \\( -name '*.ttf' -o -name '*.otf' \\) -print 2>/dev/null")
        if not pipe then return {} end
        paths=pipe:lines()
    end
    local list={}
    for path in paths do
        local dir,name=path:match("^(.*/)([^/]+)%.[to]tf$")
        for _,root in ipairs(dirs) do
            if dir==root then list[#list+1]={name=names[name] or name,path=path}; break end
        end
    end
    if pipe then pipe:close() end
    table.sort(list,function(a,b)
        if a.path==b.path then return false end
        return a.path==default or (b.path~=default and a.path<b.path)
    end)
    return list
end
local function open_face(self,path)
    local f=ffi.new("FT_Face[1]")
    if self.ft.FT_New_Face(self.lib[0],path,0,f)==0 then return f[0] end
end
function Font:set_font(path)
    local face=open_face(self,path)
    if not face then return nil,"Cannot open font: "..path end
    for _,old in ipairs(self.faces) do self.ft.FT_Done_Face(old) end
    self.faces,self.path,self.nextFallback={face},path,1
    self.cache,self.tick,self.count,self.bytes={},0,0,0
    self.measureSize,self.widths=nil,nil
    return true
end
function Font.new(path)
    require("ffi/freetype_h")
    ffi.cdef[[FT_Error FT_Done_FreeType(FT_Library);]]
    local ft=ffi.load("/usr/lib/libfreetype.so.6")
    local l=ffi.new("FT_Library[1]")
    assert(ft.FT_Init_FreeType(l)==0)
    local self=setmetatable({faces={},ft=ft,lib=ffi.gc(l,function(lib) ft.FT_Done_FreeType(lib[0]) end)},Font)
    local preferred=path or require("config").font_path
    if self:set_font(preferred) or (preferred~=default and self:set_font(default)) then return self end
    for _,v in ipairs(Font.scan()) do
        if v.path:sub(1,#dirs[2])==dirs[2] and self:set_font(v.path) then return self end
    end
    for _,v in ipairs(fallback) do if self:set_font(v) then return self end end
    error("No readable font")
end
local function select_face(self,cp)
    for _,face in ipairs(self.faces) do
        if self.ft.FT_Get_Char_Index(face,cp)~=0 then return face end
    end
    while self.nextFallback<=#fallback do
        local path=fallback[self.nextFallback]
        self.nextFallback=self.nextFallback+1
        if path~=self.path then
            local face=open_face(self,path)
            if face then
                self.faces[#self.faces+1]=face
                if self.ft.FT_Get_Char_Index(face,cp)~=0 then return face end
            end
        end
    end
    return self.faces[1]
end
function Font:glyph(cp,size)
    local key=size*2097152+cp
    self.tick=self.tick+1
    local g=self.cache[key]
    if g then g.tick=self.tick; return g end
    local ft,f=self.ft,select_face(self,cp)
    assert(ft.FT_Set_Pixel_Sizes(f,0,size)==0)
    assert(ft.FT_Load_Char(f,cp,ffi.C.FT_LOAD_RENDER+ffi.C.FT_LOAD_NO_BITMAP)==0)
    local slot=f.glyph
    local b=slot.bitmap
    local n=b.pitch*b.rows
    assert(n>=0 and n<65536 and b.pitch>=b.width)
    g={tick=self.tick,w=b.width,h=b.rows,pitch=b.pitch,left=slot.bitmap_left,top=slot.bitmap_top,
      advance=math.floor(slot.advance.x/64),data=ffi.new("uint8_t[?]",n+1)}
    if n>0 then ffi.copy(g.data,b.buffer,n) end
    while self.count>=512 or self.bytes+n+1>4*1024*1024 do
        local k
        for id,v in pairs(self.cache) do if not k or v.tick<self.cache[k].tick then k=id end end
        self.bytes=self.bytes-ffi.sizeof(self.cache[k].data)
        self.cache[k]=nil
        self.count=self.count-1
    end
    self.count=self.count+1
    self.bytes=self.bytes+n+1
    self.cache[key]=g
    return g
end
function Font:width(cp,size)
    if self.measureSize~=size then self.measureSize,self.widths,self.measured=size,{},0 end
    local w=self.widths[cp]
    if w then return w end
    w=self:glyph(cp,size).advance
    if self.measured>=8192 then self.widths,self.measured={},0 end
    self.widths[cp],self.measured=w,self.measured+1
    return w
end
function Font:draw(f,x,y,s,size,width,color)
    local i,limit=1,x+width
    while i<=#s do
        local cp,j=T.next(s,i)
        local g=self:glyph(cp,size)
        if x+g.advance>limit then break end
        f:blit(x+g.left,y-g.top,g.w,g.h,g.data,g.pitch,color or 0)
        x,i=x+g.advance,j
    end
end
return Font
