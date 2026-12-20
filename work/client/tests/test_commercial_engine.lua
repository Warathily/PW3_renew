package.path="./pw3reader/src/?.lua;"..package.path
local cfg,Font,L=require("config"),require("font"),require("library")
local C,U,E=require("chapters"),require("userdata"),require("epub")
local ffi=require("ffi")
local root="pw3_test_"..tostring({}):match("%x+$")
if ffi.os=="Windows" then
    ffi.cdef[[int __stdcall RemoveDirectoryA(const char*);]]
    assert(ffi.C.CreateDirectoryA(root,nil)~=0)
else
    ffi.cdef[[int rmdir(const char*);]]
    assert(ffi.C.mkdir(root,448)==0)
end
local function file(name) return root.."/"..name end
local function put(name,s)
    local f=assert(io.open(file(name),"wb"))
    assert(f:write(s)); assert(f:close())
end
local function paths(t)
    local i=0
    return function() i=i+1; return t[i] end
end
local count=0
local function test(name,fn)
    fn()
    count=count+1
    print("PASS "..name)
end
local function run()
local default="/mnt/us/pw3reader/fonts/LXGWWenKai-Medium.ttf"
test("font priority, names and face replacement",function()
    local a=Font.scan(paths({"/mnt/us/fonts/My Font.otf",default,"/usr/java/lib/fonts/STSongMedium.ttf",
        "/var/local/font/mnt/zh-Hans_font/fonts/Z.ttf","/mnt/us/fonts/q.txt","/other/a.ttf"}))
    assert(#a==4 and a[1].path==default and a[1].name=="霞鹜文楷")
    assert(a[2].name=="My Font" and a[3].name=="宋体" and a[4].name=="Z")
    if not pcall(ffi.typeof,"FT_Face") then ffi.cdef[[typedef void* FT_Face;]] end
    local freed=0
    local mock=setmetatable({ft={
        FT_New_Face=function(_,p,_,f) if p~=default then return 1 end; f[0]=ffi.cast("void*",1); return 0 end,
        FT_Done_Face=function() freed=freed+1 end
    },lib={[0]=1},faces={1,2},cache={1},widths={1}},Font)
    assert(not mock:set_font("missing") and freed==0)
    assert(mock:set_font(default) and freed==2 and not next(mock.cache) and not mock.widths)
end)
test("20 settings, legacy migration, atomic overwrite and validation",function()
    put("config.json",'{"font_size":32,"gc16_every":10}')
    local c=cfg.load(file("config.json"))
    assert(c.font_size==32 and c.font_path==default and c.gc16_every==10 and cfg.gc16_every==8)
    local values={base_url="https://example.org",device_name="阅读器",font_path="/mnt/us/fonts/a.otf",
        font_size=76,line_spacing=3,margin=3,refresh_mode="快速",gc16_every=8,invert=true,eco=true,
        show_clock=true,footer_mode=3,theme="large",auto_sync=true,wifi_only=false,sleep_min=30,
        page_turn="仅滑动",shelf_view="list",cache_mib=1,tz_offset_min=-60}
    for k,v in pairs(values) do c[k]=v end
    c:save()
    local d=cfg.load(file("config.json"))
    for k,v in pairs(values) do assert(d[k]==v,k) end
    assert(d:pad()==80 and d:line_height()==104 and d:time(0)=="23:00")
    for _,v in ipairs({22,25,28,31,34,38,42,46,50,54,58,64,70,76}) do d.font_size=v; d:save() end
    for k,v in pairs(values) do
        d[k]=type(v)=="boolean" and 1 or type(v)=="number" and 999 or ""
        assert(not pcall(d.save,d),k)
        d[k]=v
    end
    for _,v in ipairs({21,37.5,77}) do d.font_size=v; assert(not pcall(d.save,d)) end
    assert(cfg.load(file("config.json")).font_size==76)
end)
test("failed config writes preserve the previous settings",function()
    local path=file("config.json")
    local c=cfg.load(path)
    c.gc16_every=7
    assert(not pcall(c.save,c))
    c.gc16_every=15
    local open=io.open
    local closed=false
    io.open=function(name,mode)
        if name==path..".tmp" and mode=="wb" then
            return {write=function() return nil,"no space" end,close=function() closed=true; return true end}
        end
        return open(name,mode)
    end
    local ok,err=pcall(c.save,c)
    io.open=open
    assert(not ok and closed and tostring(err):find("no space",1,true))
    assert(cfg.load(path).gc16_every==8 and not io.open(path..".tmp","rb"))
end)
test("TXT BOM CRLF offsets, limits and prose rejection",function()
    local text="\239\187\191前言\r\n"..("内容"):rep(50).."\r\n第一章 开端\r\n序列\r\n第十章是正文\r\nChapter 12\r\n二十\r\n后记"
    put("book",text)
    local list=C.scan_txt(file("book"))
    assert(#list==5 and list[1].byte==4 and #C.scan_txt(file("book"),2)==2)
    for i,ch in ipairs(list) do
        local b=text:find(ch.title,1,true)
        local title,index=C.find_current(list,b)
        assert(b==ch.byte and ch.loc==1+math.floor((b-1)/128) and title==ch.title and index==i)
    end
    put("book",("x"):rep(32767).."\r\n　　第二回\r\n第3节")
    list=C.scan_txt(file("book"))
    assert(#list==2 and list[1].byte==32776 and list[2].title=="第3节")
    put("book","没有目录\nChapter x\n一二")
    assert(#C.scan_txt(file("book"))==0)
end)
test("restart bookmarks, notes and history",function()
    local u=U.new(root)
    assert(u:add_bookmark("book",{page=7,loc=22}))
    assert(not u:add_bookmark("book",{page=7}))
    local id=u:save_note({kind="draft",text="草稿"})
    u:save_note({kind="draft",id=id,text="修改"})
    u:save_note({kind="board",points={{1,2}}})
    for i=1,23 do u:push_history(tostring(i)) end
    u:push_history("9")
    package.loaded.userdata=nil
    u=require("userdata").new(root)
    assert(u:has_bookmark("book",7) and not u:has_bookmark("other",7))
    assert(#u:list_notes()==2 and u:list_notes("draft")[1].text=="修改")
    local h=u:get_history()
    assert(#h==20 and h[1]=="9" and h[2]=="23" and h[20]=="4")
    assert(u:clear_history() and u:delete_note(id) and u:remove_bookmark("book",1))
    u=U.new(root)
    assert(#u:get_history()==0 and #u:list_notes()==1 and #u:list_bookmarks("book")==0)
end)
test("library multi-format depth and exclusions",function()
    local t={"a.txt","b/b.epub","a/b/c.epub",".a.epub","b/.b.txt","a.sdr/b.epub","d.pdf","e.mobi","f.azw3","g.cbz","h.kfx","._junk.mobi","KPPMainAppV2_crash.txt"}
    for i,p in ipairs(t) do t[i]="/mnt/us/documents/"..p end
    local b=L.scan(paths(t),function() return 66 end)
    assert(#b==6 and b[1].format=="TXT" and b[2].format=="EPUB" and b[3].format=="PDF" and b[4].format=="MOBI" and b[5].format=="AZW3" and b[6].format=="CBZ" and b[2].local_file and b[2].size==66)
end)
-- Python's standard ZIP writer supplies independent stored and raw deflate fixtures.
local broken_xhtml
for method=0,8,8 do
test(method==0 and "stored NCX" or "deflate EPUB3 nav",function()
    local script=[=[
import io,zipfile
b=io.BytesIO()
z=zipfile.ZipFile(b,'w',compression=METHOD)
w=z.writestr
w('mimetype','application/epub+zip',compress_type=0)
w('META-INF/container.xml','<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
nav=METHOD==8
item='<item id="toc" properties="nav" href="toc/nav.xhtml"/>' if nav else '<item id="toc" media-type="application/x-dtbncx+xml" href="toc.ncx"/>'
w('OPS/book.opf','<package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title>A &amp; B</dc:title><dc:creator>Writer</dc:creator></metadata><manifest>'+item+'<item id="b" href="b.xhtml"/><item id="a" href="a.xhtml"/></manifest><spine toc="toc"><itemref idref="a"/><itemref idref="b"/></spine></package>')
w('OPS/toc/nav.xhtml','<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="../a.xhtml">One</a></li><li><a href="../b.xhtml#p">Two</a></li><li><a href="../b.xhtml#end">Three</a></li></ol></nav></body></html>')
w('OPS/toc.ncx','<ncx><navMap><navPoint><navLabel><text>One</text></navLabel><content src="a.xhtml"/></navPoint><navPoint><navLabel><text>Two</text></navLabel><content src="b.xhtml#p"/></navPoint></navMap></ncx>')
w('OPS/b.xhtml','<html><body><p>Intro</p><p title="a > b" id="p">B &amp; <em>&#20013;</em></p><p id="end">Last</p></body></html>')
w('OPS/a.xhtml','<html><head><title>hidden</title></head><body><script>hidden</script><p>'+'A'*40000+'</p></body></html>')
z.close()
print(b.getvalue().hex())
]=]
    script=script:gsub("METHOD",method):gsub("\n",";"):gsub('^;',''):gsub('"','\\x22')
    local p=assert(io.popen('python -B -c "'..script..'"'))
    local hex=assert(p:read("*l"))
    p:close()
    local archive=hex:gsub("..",function(pair) return string.char(tonumber(pair,16)) end)
    if method==0 then broken_xhtml=archive:gsub("Last</p>","Last</b>",1) end
    put("book",archive)
    local loader=ffi.load
    ffi.load=function() error("zlib unavailable") end
    local plain=assert(loadfile("pw3reader/src/epub.lua"))()
    ffi.load=loader
    local value,err=plain.extract(file("book"),file("out"))
    if method==0 then assert(value,err) else assert(not value and err:find("zlib unavailable",1,true)) end
    local meta=assert(E.extract(file("book"),file("out")))
    assert(meta.title=="A & B" and meta.author=="Writer")
    local list=meta.chapters
    assert(#list==(method==8 and 3 or 2) and list[1].title=="One" and list[1].byte==1 and list[2].title=="Two")
    assert(list[2].byte==40008 and list[2].loc==313)
    local f=assert(io.open(file("out"),"rb"))
    local s=f:read("*a"); f:close()
    assert(s==("A"):rep(40000).."\nIntro\nB & 中\nLast\n")
    if method==8 then
        assert(list[3].title=="Three" and list[3].byte==s:find("Last",1,true))
    end
end)
end
test("invalid ZIP and malformed XHTML keep the old output",function()
    put("out","previous")
    local function preserved()
        local f=assert(io.open(file("out"),"rb"))
        local value=f:read("*a")
        f:close()
        assert(value=="previous" and not io.open(file("out.tmp"),"rb"))
    end
    put("book","broken")
    assert(not E.extract(file("book"),file("out")))
    preserved()
    put("book",broken_xhtml)
    local ok,err=E.extract(file("book"),file("out"))
    assert(not ok and err:find("Mismatched XML tag",1,true))
    preserved()
end)
end
local ok,err=xpcall(run,debug.traceback)
for _,name in ipairs({"config.json","book","out","notes.json","bookmarks.json","search_history.json"}) do
    os.remove(file(name)); os.remove(file(name)..".tmp")
end
if ffi.os=="Windows" then ffi.C.RemoveDirectoryA(root) else ffi.C.rmdir(root) end
assert(ok,err)
print(count.." commercial engine tests passed")
