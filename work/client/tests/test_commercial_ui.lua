-- Run in pw3reader/src using the simulator's real Pillow adapter. Python:
-- import sys, tempfile
-- sys.path.insert(0, "../../../simulator")
-- from sim_server import PW3Simulator
-- with tempfile.TemporaryDirectory() as d:
--     sim = PW3Simulator()
--     sim.lua.globals().test_dir = d.replace(chr(92), "/")
--     sim.lua.execute("dofile('../../tests/test_commercial_ui.lua')")
local sim=assert(_SIM)
local dir=assert(test_dir)
local FB,U,Shell,Sketch=require("fb"),require("ui"),require("shell"),require("sketch")
local Data=require("userdata")
local fb=FB.new("off")
local s,font,c=sim.state,sim.font,sim.config
local ui=U.new(fb,font,c)
sim.fb,sim.ui=fb,ui
local function restart()
    sim.shell=Shell.new(fb,font,c,ui,Data.new(dir))
    s.ext_notes={}
end
restart()
local frames,hits=0,0
local function check(name)
    frames=frames+1
    for _,r in ipairs(ui.hits) do
        hits=hits+1
        local x,y,w,h,id=unpack(r)
        assert(id and x>=0 and y>=0 and w>0 and h>0 and x+w<=fb.w and y+h<=fb.h,
            ("%s %s %d %d %d %d"):format(name,tostring(id),x,y,w,h))
        -- Reader registers background gestures after the narrower foreground controls.
        if id~="toggle_menu" and id~="turn" and id~="bm_close" and id~="sub_clear" then
            for _,other in ipairs(ui.hits) do
                if other==r then break end
                assert(x+w<=other[1] or x>=other[1]+other[3] or y+h<=other[2] or y>=other[2]+other[4],
                    name.." overlap "..id.." "..other[5])
            end
        end
    end
end
local function render(name)
    sim.render()
    check(name)
end
local function find(id,value)
    for _,r in ipairs(ui.hits) do
        if r[5]==id and (value==nil or value==r[6]) then return r end
    end
end
local function tap(id,value)
    local r=assert(find(id,value),id.." "..tostring(value))
    sim.tap(r[1]+math.floor(r[3]/2),r[2]+math.floor(r[4]/2))
    check(id)
end

ui:chrome({tab=1,light=10,battery="80%"})
check("device navigation")
assert(find("tab",4))
ui:modal("确认",{},43)
check("modal")
assert(not ui:hit(780,510) and select(2,ui:hit(680,935))==43)
local long=string.rep("墨水屏ABC",48)
s.ext_books[1].t=long
s.ext_books[1].a="writer"
assert(ui:fit(long,32,188):sub(-3)=="...")
local captured
local original=font.draw
function font:draw(f,x,y,t,size,w,color)
    assert(not t:find("−",1,true) and not t:find("›",1,true) and not t:find("←",1,true)
        and (t~="+" or size==30 or size==26) and t~="<" and t~=">" and t~="|<" and t~=">|" and t~="⌫" and t~="↵" and t~="⇧",t)
    if captured and f~=fb then
        if x==48 then captured[y]=t
        elseif x==520 then captured[assert(captured[y])]=t end
    end
    return original(self,f,x,y,t,size,w,color)
end
for _,name in ipairs({"home","library","local","blog","notes","sync","files","tools"}) do
    s.ext_page=name
    render(name)
end
s.ext_page="library"; s.ext_lib_view="list"
render("list")
tap("ext_lib_search")
tap("search_key","w")
assert(find("ext_book_sheet",1) and not find("ext_book_sheet",2))
tap("search_key","q")
assert(not find("ext_book_sheet"))
tap("search_bksp")
tap("search_go")
tap("ext_book_sheet",1)
assert(find("ext_book_mark") and find("ext_remove_cache"))
tap("ext_sheet_close")
tap("ext_book_sheet",1); tap("ext_book_mark")
assert(s.ext_books[1].p==100)
tap("ext_book_sheet",1); tap("ext_remove_cache")
assert(not s.ext_books[1].local_file)
tap("ext_book_sheet",1); tap("ext_book_dl")
assert(s.ext_books[1].local_file)
tap("ext_lib_search")
tap("ext_go","notes")
for _,kind in ipairs({"笔记","草稿"}) do
    tap("ext_new_note",kind)
    tap("kb_shift"); tap("search_key","Q"); tap("search_go")
    tap("kb_num"); tap("search_key","1"); tap("search_go"); tap("search_key","+")
    tap("edit_save")
    restart(); render("reload")
    local found
    for _,n in ipairs(s.ext_notes) do if n.kind==kind then found=n end end
    assert(found and found.body=="1\n+" and found.t=="Q")
    tap("ext_note_sheet",found.id)
    tap("edit_delete")
    assert(#Data.new(dir):list_notes(kind)==0)
end
tap("ext_new_note","画板")
tap("sketch_pen",8)
tap("sketch_canvas")
assert(sim.shell.board.buf[480*960+480]==0)
sim.tap(56+580,312+480); check("connected stroke")
assert(sim.shell.board.buf[480*960+530]==0)
tap("sketch_lift")
sim.tap(56+580,312+580); check("new stroke")
assert(sim.shell.board.buf[530*960+580]==255)
tap("sketch_save")
restart(); render("board reload")
tap("ext_note_sheet",s.ext_notes[1].id)
assert(sim.shell.board.buf[480*960+480]==0)
tap("sketch_clear"); tap("sketch_back")
print("PASS Shell, search, book sheet, note/draft CRUD, sketch reopen")

s.ext_page="blog"; render("blog")
tap("ext_article_sheet"); tap("ext_sheet_close")
s.ext_page="library"; render("library menu")
tap("ext_lib_menu"); tap("ext_sheet_close")
s.view="settings"; s.settings_page=""
render("settings")
local names={}
for _,offset in ipairs({0,s.settings_max_scroll}) do
    s.settings_scroll=offset; render("settings scroll")
    for _,r in ipairs(ui.hits) do if r[5]=="ps_nav" then names[r[6]]=true end end
end
local count=0
s.settings_page="同步与云服务"
render("real settings")
tap("ps_scroll",2); tap("ps_scroll",1)
local function expect(page,label,expected)
    s.settings_page=page
    captured={}
    render(page)
    assert(captured[label]==expected,label.." expected "..expected..", got "..tostring(captured[label]))
    captured=nil
end
local savedBattery,savedServer=s.battery,c.base_url
s.device_info={ip="192.0.2.14",storage="1.8 / 4 GB",battery="73%",server="https://example.org",
    firmware="5.16.2",model="PW3"}
expect("网络与连接","IP 地址","192.0.2.14")
expect("存储与数据","存储容量","1.8 / 4 GB")
expect("电池与电源","电池电量","73%")
expect("同步与云服务","服务器地址","https://example.org")
expect("系统与设备","系统版本","5.16.2")
expect("系统与设备","设备型号","PW3")
s.device_info={ip="  ",battery=0,model="测试设备",storage=""}
expect("电池与电源","电池电量","0%")
expect("网络与连接","IP 地址","暂未获取")
expect("存储与数据","存储容量","待检测")
expect("系统与设备","设备型号","测试设备")
expect("同步与云服务","服务器地址",savedServer)
s.device_info=nil
expect("电池与电源","电池电量",savedBattery)
s.battery,c.base_url=nil,nil
expect("网络与连接","IP 地址","暂未获取")
expect("存储与数据","存储容量","待检测")
expect("电池与电源","电池电量","暂未获取")
expect("同步与云服务","服务器地址","未配置")
expect("系统与设备","系统版本","暂未获取")
expect("系统与设备","设备型号","暂未识别")
s.battery,c.base_url=savedBattery,savedServer
print("PASS device_info: 6 fields, partial, blank, zero, fallback and absent")
for name in pairs(names) do
    count=count+1
    s.settings_page=name; render(name)
    if find("ps_scroll",0) then tap("ps_scroll",0); ui.subOffset=0; render(name) end
    local n=0
    while find("ps_scroll",2) do tap("ps_scroll",2); n=n+1; assert(n<30) end
    if name=="同步与云服务" or name=="系统与设备" then assert(n>0) end
    while find("ps_scroll",1) do tap("ps_scroll",1); n=n-1; assert(n>=0) end
end
assert(count==12)
s.panel=true; render("quick")
for _,r in ipairs(ui.hits) do assert(r[2]==480 or r[2]+r[4]<=480) end
assert(fb.buf[479*fb.w]==0)
assert(ui:hit(780,510)=="dismiss")
for _,value in ipairs({0,50,100}) do
    s.ps.light_pct=value
    render("light "..value)
    local center=148+math.floor(776*value/100)
    assert(fb.buf[388*fb.w+center]==255 and fb.buf[388*fb.w+center+19]<128)
end
print("PASS settings + 12 subpages, scroll, 480px panel")

s.view="main"; s.panel=false; s.ext_page="library"; render("library")
tap("ext_book_sheet",1); tap("ext_read")
assert(s.view=="reader")
s.menu=true; render("reader HUD")
assert(ui:hit(100,50)=="panel" and ui:hit(100,130)=="home")
for i=1,4 do
    s.subpanel="aa"; s.aa_tab=i; render("Aa "..i)
    if i==2 then
        assert(find("font_family",5))
        local n=0
        for _,r in ipairs(ui.hits) do if r[5]=="size_set" then n=n+1 end end
        assert(n==14 and fb.buf[1268*fb.w+248]==0)
        tap("size_step",-1)
        assert(c.font_size==34)
        tap("size_set",76); assert(c.font_size==76)
        tap("size_set",38)
        s.fonts={}
        for k=1,11 do s.fonts[k]={name=long} end
        render("fonts"); tap("font_page",1); tap("font_family",11)
        assert(c.font_family==11)
    end
end
s.aa_more_page=2; render("more 2")
s.aa_manage=true; render("manage"); s.aa_manage=false
for _,sub in ipairs({"toc","loc_input","search","pageflip","more"}) do
    s.subpanel=sub; render(sub)
end
s.subpanel="search"; s.kb_num=true; render("reader numeric")
s.subpanel="toc"; s.toc_tab=2; render("TOC notes")
s.subpanel="pageflip"; s.pf_page=2; render("pageflip back")
s.menu=false; s.subpanel=nil; s.bm_open=true; s.bookmarks={}
render("bookmark"); s.bookmarks={{page=1,loc=1,chapter=long}}
render("bookmark preview")
s.view="sleep"; render("sleep")
print("PASS reader, Aa x4, dynamic fonts, TOC, location, search, Page Flip, bookmarks")

local a=Sketch.new()
a:render(fb,font,ui,{})
check("sketch")
fb:flush(FB.GC16)
local flush=fb.flush
function fb:flush(wave)
    assert(wave==FB.A2 and self.dirty[1]==a.left+16 and self.dirty[3]==a.left+85)
    return flush(self,wave)
end
a:draw(fb,20,40,80,40)
assert(fb.buf[(a.top+40)*fb.w+a.left+50]==0)
fb.flush=flush
for _,r in ipairs({2,4,8}) do
    a:stroke(959,959,0,0,r,0)
    assert(a.buf[0]==0 and a.buf[959*960+959]==0)
end
a:stroke(90,90,110,110,14,255)
assert(a.buf[100*960+100]==255)
local path=dir.."/roundtrip.pgm"
assert(a:save_pgm(path))
local b=Sketch.new()
assert(b:load_pgm(path))
for i=0,960*960-1 do assert(a.buf[i]==b.buf[i]) end
b:clear(); assert(b.buf[0]==255)
assert(not Sketch.new(9,9):load_pgm(path))
local small=Sketch.new(11,11)
small:stroke(0,0,0,0,2,10)
assert(small:save_pgm(path))
small:clear()
assert(small:load_pgm(path) and small.buf[0]==10)
print("PASS Bresenham, eraser, A2 dirty region, P5 round trip (921600 pixels)")
print(("PASS %d frames, %d hitboxes, 0 out of bounds"):format(frames,hits))
