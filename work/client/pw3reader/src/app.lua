package.path="./src/?.lua;/mnt/us/koreader/?.lua"
local ffi=require("ffi")
local FB,Font=require("fb"),require("font")
local smoke=arg[1]=="--smoke-render"
if arg[1]=="--self-test" then
    print(jit.version,ffi.arch)
    assert(Font.new():width(20013,38)>0)
    FB.new("info")
    return
end
local Store,Pager,Net=require("store"),require("pager"),require("sync")
local cfg,power=require("config"),require("power")
local UI,Library=require("ui"),require("library")
local Shell,Epub,Chapters,UserData=require("shell"),require("epub"),require("chapters"),require("userdata")
local Encoding,MupdfReader,Screensaver=require("encoding"),require("mupdf_reader"),require("screensaver")
local J=require("json")
local input,fb,font,db,net,ui,shell,udata

local size_steps={22,25,28,31,34,38,42,46,50,54,58,64,70,76}
local sleep_cover_labels={book="书籍封面",wallpaper="自定义壁纸",minimal="极简时钟"}
local sleep_cover_keys={["书籍封面"]="book",["自定义壁纸"]="wallpaper",["极简时钟"]="minimal"}
local books,overlay,info,locked,exitCode={},nil,nil,false,nil
local in_settings,settings_from_reader,preview_cover=false,false,false
local mdoc,mpage,mslice,mfit=nil,1,0,"auto"
local s={
    tab=1,filter=1,group=1,status="离线",light=0,battery="—",level=0,online=false,
    footer_mode=cfg.footer_mode or 0,theme=cfg.theme or "custom",
    ext_page="home",ext_lib_filter="全部",ext_lib_source="全部来源",
    ext_lib_sort="最近阅读",ext_lib_view=cfg.shelf_view or "grid",ext_lib_pg=1,
    ext_blog_filter="全部",ext_note_filter="全部",ext_folder="根目录",
    ext_books={},ext_articles={},ext_notes={},ext_files={},
    settings_page="",settings_scroll=0,settings_notice="",quick_notice="",
    ps={
        wifi=true,airplane=false,invert=cfg.invert or false,eco=cfg.eco or false,
        light_pct=45,refresh=cfg.refresh_mode or "均衡",
        auto_sync=cfg.auto_sync or false,wifi_only=cfg.wifi_only~=false,
        sleep_min=(cfg.sleep_min or 10).." 分钟",page_turn=cfg.page_turn or "点击与滑动",
        sleep_cover=sleep_cover_labels[cfg.sleep_cover or "book"] or "书籍封面",
    },
    chapters={},bookmarks={},search_history={},fonts={},device_info={},
}
local current,source,pager,page,menu,picture,dialog
local dirty,full,quit=true,true,false
local sync,open,draw,send,advance,percent
local locating
local turns,seek=0,nil
local last_font_path=cfg.font_path

local function hash_str(str)
    local h=5381
    for i=1,#str do h=(h*33+str:byte(i))%4294967296 end
    return ("%08x"):format(h)
end

local function book_key(b)
    if not b then return nil end
    return b.path or Store.key(b)
end

local function cur_byte()
    local pos=pager and pager.pages and pager.pages[page]
    return pos and pos.byte or 1
end

local function cur_loc(p,n)
    local pos=p and p.pages and p.pages[n]
    return pos and pos.byte and (1+math.floor(math.max(0,pos.byte-1)/128)) or (n or 1)
end

local function map_chapters()
    if not s.chapters or #s.chapters==0 or not pager or not pager.pages then return end
    local pi=1
    local np=#pager.pages
    for _,ch in ipairs(s.chapters) do
        local b=ch.byte or 1
        while pi<np and pager.pages[pi+1].byte<=b do pi=pi+1 end
        ch.page=pi
    end
end

local function update_chapter()
    if s.chapters and #s.chapters>0 then
        local title=Chapters.find_current(s.chapters,cur_byte())
        s.chapter=title or s.chapters[1].title or "正文"
    else
        s.chapter="正文"
    end
end

local function refresh_device_info()
    local ip="未连接"
    if not smoke then
        local p=io.popen("ifconfig wlan0 2>/dev/null | sed -n 's/.*inet addr:\\([0-9.]*\\).*/\\1/p'")
        if p then local v=p:read("*l"); p:close(); if v and #v>0 then ip=v end end
    end
    local free_mb=math.floor((Net.free() or 0)/(1024*1024))
    s.device_info={
        model="Kindle Paperwhite 3 (DP75SDI)",
        firmware="PW3 OS 1.0 · Kindle 5.16.2.1.1",
        ip=ip,
        storage=("剩余 %d MiB"):format(free_mb),
        battery=s.battery or "—",
        server=cfg.base_url or "",
    }
end

local function sync_ext_lists()
    local list,arts,files={},{},{}
    local idx=1
    for _,b in ipairs(db.books or {}) do
        local st=db:state(b)
        local cached=db.files[Store.key(b)..".txt"]~=nil
        local item={
            id=idx,t=b.title or "未命名",a=b.author or "云端推送",
            format="TXT",p=st.percent or 0,local_file=cached,
            size=b.size or 0,style=(idx-1)%6,_ref=b,_cloud=true,
        }
        list[#list+1]=item
        arts[#arts+1]={
            id=idx,t=b.title or "未命名",d="云端同步",tag=b.author or "文章",
            desc=cached and "已离线缓存 · 点击立即阅读" or "云端文章 · 点击下载阅读",
            cached=cached,_ref=b,
        }
        idx=idx+1
    end
    for _,b in ipairs(books or {}) do
        local st=db.locals[b.path]
        local item={
            id=idx,t=b.title or "未命名",a=b.author or "本地文档",
            format=b.format or "TXT",p=st and st.percent or 0,local_file=true,
            size=b.size or 0,path=b.path,style=(idx-1)%6,_ref=b,_cloud=false,
        }
        list[#list+1]=item
        files[#files+1]={
            name=(b.title or "未命名").."."..(b.format=="EPUB" and "epub" or "txt"),
            dir=b.author=="documents" and "根目录" or (b.author or "根目录"),
            size=b.size or 0,path=b.path,id=idx,_ref=b,
        }
        idx=idx+1
    end
    s.ext_books=list
    s.ext_articles=arts
    s.ext_files=files
end

local function save()
    if not current or locating then return end
    if mdoc and current.path then
        local pct=math.floor(mpage*100/math.max(1,mdoc.total)+0.5)
        db:localMove(current,{paragraph_index=mpage-1,char_offset=mslice,page=mpage,slice_y=mslice},pct)
    elseif current.path then
        local old=db.locals[current.path]
        db:localMove(current,old and old.pos or pager.pages[page],percent())
    else db:save() end
end

local function home()
    save()
    locating=nil
    if mdoc then mdoc:close(); mdoc=nil end
    if source and type(source)~="table" and source.close then source:close() end
    source,current,pager,menu,picture,db.pin,seek=nil,nil,nil,nil,nil,nil,nil
    mpage,mslice,mfit=1,0,"auto"
    s.subpanel,s.aa_manage,s.bm_open,s.bm_selected,s.jump_back=nil,false,false,nil,nil
    sync_ext_lists()
    dirty,full=true,true
    collectgarbage()
end

local function locate(a)
    page=pager:locate(a,os.clock()+.025)
    locating=not page and a or nil
    if page then map_chapters(); update_chapter() end
    dirty=true
end

local function layout(a)
    pager=Pager.format(source,font,cfg)
    locate(a)
    dirty,seek=true,nil
end

local function ready(manual)
    if net.pid then s.status="同步中"; dirty=true; return false end
    if manual then net.blocked=false; net.retry=nil end
    if net.blocked then return false end
    s.status="同步中"; dirty=true
    return true
end

local function findConflict()
    for _,b in ipairs(db.books) do
        if db:state(b).conflict then dialog=b; dirty=true; return true end
    end
    dialog=nil
end

send=function(b,p,done)
    local function reply(code,r,msg)
        dirty=true
        s.status=msg
        if db:reply(b,p,code,r) then
            if code==409 then dialog=b; s.status="位置冲突"; return end
            dialog=nil
            if current and not current.path and Store.key(b)==Store.key(current) and not db:state(b).pending then
                locate(db:state(b).pos)
            end
            if done then done() end
        elseif code==409 then
            dialog=nil
            s.status="版本变化 · 请同步"
            if p.choice then sync(false) end
        end
    end
    if p.choice then net:resolve_conflict(b.id,p,reply)
    else net:push_progress(b.id,p,reply) end
end

sync=function(manual)
    if not ready(manual) then return end
    net:fetch_books(function(code,r,msg)
        s.status=msg; dirty=true
        if code~=200 then return end
        db:refresh(r.books)
        sync_ext_lists()
        if current and not current.path then
            local found=false
            for _,b in ipairs(db.books) do
                if Store.key(b)==Store.key(current) then
                    found=true
                    local entry=db:state(b)
                    if not entry.pending and not entry.conflict then locate(entry.pos) end
                end
            end
            if not found then home(); s.status="书目已更新" end
        end
        local i=0
        local function nextBook()
            if current and current.path then
                for _,b in ipairs(db.books) do
                    if db:state(b).conflict then s.status="位置冲突"; return end
                end
            elseif findConflict() then return end
            while i<#db.books do
                i=i+1
                local b=db.books[i]
                local p=db:state(b).pending
                if p then return send(b,p,nextBook) end
            end
            db:synced()
            s.status="已同步 "..cfg:time()
            s.ext_synced=true
            s.ext_toast="同步完成 "..cfg:time()
            sync_ext_lists()
            dirty=true
        end
        nextBook()
    end)
end

local function fetchImage(b,auto)
    local name=Store.key(b)..".png"
    if db.files[name] then
        if not auto then picture=true; menu=false; dirty=true end
        return
    end
    if auto and (net.pid or net.retry or not Store.prefetch(Net.free())) then return end
    if not ready(not auto) then return end
    net:fetch_image(b.id,function(code,path,msg)
        s.status=msg
        if code==200 then
            if db:install(b,path,true) then
                if not auto and current==b then picture=true; menu=false end
            else s.status="图片缓存不足" end
        end
        dirty=dirty or not auto or not current or menu
    end)
end

local function load_book_meta(b,txt_path,epub_chapters)
    local key=book_key(b)
    s.bookmarks=udata and key and udata:list_bookmarks(key) or {}
    s.search_history=udata and udata:get_history() or {}
    s.bm_open,s.bm_selected,s.jump_back,s.subpanel=false,nil,nil,nil
    if epub_chapters and #epub_chapters>0 then
        s.chapters=epub_chapters
    elseif txt_path then
        local ok,chs=pcall(Chapters.scan_txt,txt_path,200)
        s.chapters=(ok and type(chs)=="table") and chs or {}
    else
        s.chapters={}
    end
end

open=function(b)
    if b.path then
        local fmt=(b.format or ""):upper()
        local low=b.path:lower()
        if fmt=="PDF" or fmt=="CBZ" or fmt=="MOBI" or fmt=="AZW3"
           or low:match("%.pdf$") or low:match("%.cbz$") or low:match("%.mobi$") or low:match("%.azw3$") then
            if mdoc then mdoc:close(); mdoc=nil end
            local doc,err=MupdfReader.open(b.path)
            if not doc then
                s.status="文档打开失败"
                s.ext_toast="无法打开 "..fmt..": "..tostring(err or "")
                dirty=true
                return
            end
            mdoc=doc
            current=b
            in_settings,overlay,menu,preview_cover=false,nil,false,false
            s.chapters=doc.chapters or {}
            local old=db.locals[b.path]
            local pos=old and old.pos or {}
            mpage=math.max(1,math.min(doc.total,tonumber(pos.page) or ((tonumber(pos.paragraph_index) or 0)+1)))
            mslice=math.max(0,tonumber(pos.slice_y) or tonumber(pos.char_offset) or 0)
            mfit="auto"
            dirty,full=true,true
            save()
            return
        end
        local txt_path=b.path
        local epub_chs=nil
        if fmt=="EPUB" or low:match("%.epub$") then
            local base="data/epub_"..hash_str(b.path)
            local cached_txt=base..".txt"
            local cached_ch=base..".ch.json"
            local f=io.open(cached_txt,"rb")
            if f then
                f:close()
                local cf=io.open(cached_ch,"rb")
                if cf then
                    local ok,dec=pcall(J.decode,cf:read("*a"))
                    cf:close()
                    if ok and type(dec)=="table" then epub_chs=dec end
                end
            else
                s.status="正在解析 EPUB…"
                local res,err=Epub.extract(b.path,cached_txt)
                if not res then
                    s.status="EPUB 解析失败"
                    s.ext_toast="EPUB 解析失败: "..tostring(err or "")
                    dirty=true
                    return
                end
                epub_chs=res.chapters or {}
                if res.title and #res.title>0 then b.title=res.title end
                if res.author and #res.author>0 then b.author=res.author end
                pcall(UserData.write_json,cached_ch,epub_chs)
            end
            txt_path=cached_txt
        else
            -- Auto-detect and transcode GBK/GB18030/UTF-16LE/UTF-16BE TXT to cached UTF-8
            local utf8_path,enc_err=Encoding.ensure_utf8(b.path,smoke and "/tmp" or "data")
            if not utf8_path then
                s.status="编码转换失败"
                s.ext_toast="编码转换失败: "..tostring(enc_err or "")
                dirty=true
                return
            end
            txt_path=utf8_path
        end
        source=io.open(txt_path,"rb")
        if not source then s.status="文件不可用，请重新扫描"; s.ext_toast=s.status; dirty=true; return end
        b.size=source:seek("end")
        if b.size==0 then source:close(); source=nil; s.status="空文件"; s.ext_toast=s.status; dirty=true; return end
        current=b
        in_settings,overlay,menu=false,nil,false
        load_book_meta(b,txt_path,epub_chs)
        local old=db.locals[b.path]
        local pos=old and old.pos or {paragraph_index=0,char_offset=0}
        if pos.byte and pos.byte>b.size then pos={paragraph_index=0,char_offset=0} end
        layout(pos)
        if page then
            pager:layout(page)
            map_chapters(); update_chapter()
            db:localMove(b,pos,percent())
        end
        return
    end
    local entry=db:state(b)
    if entry.conflict then dialog=b; dirty=true; return end
    local name=Store.key(b)..".txt"
    if db.files[name] then
        db.pin=name
        local txt_path=db:touch(name)
        source=assert(io.open(txt_path,"rb"))
        current=b
        in_settings,overlay,menu=false,nil,false
        load_book_meta(b,txt_path,nil)
        layout(entry.pos)
        if b.has_image==1 then fetchImage(b,true) end
    elseif ready(true) then
        s.status="下载中"
        s.ext_toast="正在下载书籍…"
        net:fetch_book_content(b.id,function(code,path,msg)
            dirty=true; s.status=msg
            if code==200 then
                if db:install(b,path) then
                    sync_ext_lists()
                    if not current then open(b) end
                else s.status="请同步或清理空间" end
            elseif code~=401 and code~=403 then s.status="下载失败 · 点书重试" end
        end)
    end
end

percent=function()
    if pager.total==page then return 100 end
    local sz=current.path and current.size or (db.files[db.pin] and db.files[db.pin].size) or 1
    return math.min(99,math.floor(100*(pager.pages[page].byte-1)/math.max(1,sz)))
end

local function move(n)
    if not pager or n==page or not pager.pages[n] then return end
    advance=n>page and 1 or -1
    page=n
    pager:layout(n)
    update_chapter()
    if current.path then db:localMove(current,pager.pages[n],percent())
    else db:move(current,pager.pages[n],percent()) end
    turns=turns+1
    if cfg.gc16_every>0 and turns>=cfg.gc16_every then full=true end
    dirty=true
end

local function label(...) font:draw(fb,...) end
local function button(x,y,w,h,title,action) ui:button(x,y,w,h,title,action) end

local function reader()
    if mdoc then
        local info_r,err=mdoc:render(fb,mpage,mslice,mfit)
        if not info_r then
            fb:rect(0,0,fb.w,fb.h,255)
            ui:center(50,640,972,"页面渲染失败: "..tostring(err or ""),32)
            ui:button(346,760,380,94,"返回书库","home")
            return
        end
        mslice=info_r.slice_y
        if menu then
            ui:comic_hud(s,current,mpage,mdoc.total,mfit)
        else
            -- Subtle bottom-right page indicator in non-HUD mode if footer_mode > 0
            if (s.footer_mode or 0)>0 then
                fb:rect(872,1404,196,40,255)
                ui:center(872,1434,196,("%d/%d"):format(mpage,mdoc.total),24,40)
            end
        end
        return
    end
    if locating then
        ui:center(50,605,972,current.title,42)
        ui:center(50,727,972,"正在定位阅读进度…",32)
        ui:button(346,824,380,94,"返回","home")
        return
    end
    if picture then
        local ok,shown=pcall(require("image"),db:touch(Store.key(current)..".png"),fb)
        if not ok or not shown then label(120,700,"图片读取失败",38,800) end
        button(38,1330,990,90,"返回正文",function() picture=false; full=true end)
        return
    end
    pager:layout(page)
    map_chapters()
    update_chapter()
    if not current.path then db:state(current).percent=percent() end
    ui:reader(s,current,pager,page,percent(),menu,s.subpanel)
end

local function conflict()
    ui.hits={}
    local b=dialog
    local entry=db:state(b)
    local c=entry.conflict
    local a=entry.pending or c.incoming
    fb:rect(62,390,948,670,0); fb:rect(66,394,940,662,255)
    label(108,475,"位置冲突 · "..b.title,42,840)
    local function position(y,title,v)
        label(108,y,title.."  第 "..(v.paragraph_index+1).." 段，偏移 "..v.char_offset,36,850)
    end
    position(578,"本机",a)
    position(654,"云端",c.current)
    local function choose(choice)
        if ready(true) then
            send(b,db:resolution(b,choice),function() sync(false) end)
        end
    end
    button(110,720,385,108,"保留本机",function() choose("incoming") end)
    button(550,720,385,108,"采用云端",function() choose("current") end)
    label(110,900,s.status,30,800)
    button(110,930,820,90,"稍后处理",function() dialog=nil end)
end

local function flush_mode()
    if full then return FB.GC16 end
    if current and not menu and not dialog and not overlay and not in_settings then
        if cfg.refresh_mode=="清晰" then return FB.GC16
        elseif cfg.refresh_mode=="快速" then return FB.DU
        else return FB.REAGL end
    end
    return FB.GC16_FAST
end

draw=function()
    dirty=false
    ui.hits={}
    fb:rect(0,0,fb.w,fb.h,255)
    if preview_cover then
        Screensaver.render(fb,ui,cfg,current)
        fb:flush(FB.GC16)
        full=false
        return
    end
    if in_settings then
        ui:settings(s,power.custom(),not os.getenv("PW3OS_BOOT_MODE"))
    elseif current then
        reader()
    else
        shell:render(s)
    end
    if overlay=="panel" then ui:panel(s)
    elseif overlay=="info" then ui:modal("系统信息",info)
    elseif overlay then
        ui:modal(overlay==42 and "切换到原生 Kindle？" or "重启设备？",
            {overlay==42 and "下次开机也将进入原生系统" or "设备将立即重新启动"},overlay)
    end
    if dialog then conflict() end
    if cfg.invert then fb:invert(0,0,fb.w,fb.h) end
    fb:flush(flush_mode())
    if full then turns=0 end
    full=false
end

local function change(k,v)
    local old=cfg[k]
    if old==v then return end
    cfg[k]=v
    if not pcall(cfg.save,cfg) then cfg[k]=old; s.status="设置保存失败"; return end
    if current and (k=="font_size" or k=="line_spacing" or k=="margin" or k=="font_path") then
        local a=current.path and db.locals[current.path] or db:state(current)
        layout(a.pos)
    end
end

local function set_wireless(on)
    s.online=on
    s.ps.wifi=on
    s.ps.airplane=not on
    if not smoke then
        os.execute("lipc-set-prop com.lab126.cmd wirelessEnable "..(on and "1" or "0").." >/dev/null 2>&1")
    end
    s.status=on and "已开启 Wi-Fi" or "飞行模式已开启"
end

local function jump(ratio)
    if pager.total then
        move(1+math.floor(ratio*(pager.total-1)+.5))
        seek=nil
    else seek=ratio end
end

local function find_ext_book(v)
    local id=tonumber(v)
    for _,it in ipairs(s.ext_books or {}) do if it.id==id then return it end end
end

local function find_ext_article(v)
    local id=tonumber(v)
    for _,it in ipairs(s.ext_articles or {}) do if it.id==id then return it end end
end

local function action(id,v,ratio)
    dirty=true
    if type(id)=="function" then id()
    elseif id=="ui_handled" then
        if cfg.font_path~=last_font_path then
            last_font_path=cfg.font_path
            pcall(cfg.save,cfg)
            if current then
                local a=current.path and db.locals[current.path] or db:state(current)
                layout(a.pos)
            end
        end
    elseif id=="panel" then overlay="panel"; s.subpanel=nil; s.quick_notice=""
    elseif id=="sub_clear" then s.subpanel=nil
    -- External Shell actions
    elseif id=="ext_go" then
        s.ext_sheet=nil; s.ext_toast=""; full=true
        if v=="library" or v=="local" then books=Library.scan(); sync_ext_lists() end
        s.ext_page=(v=="library-search") and "library" or tostring(v or "home")
        s.ext_lib_pg=1; s.ext_folder="根目录"
    elseif id=="ext_lib_filter" then s.ext_lib_filter=tostring(v); s.ext_lib_pg=1
    elseif id=="ext_lib_source" then
        s.ext_lib_source=({["全部来源"]="本地",["本地"]="云端",["云端"]="全部来源"})[s.ext_lib_source or "全部来源"] or "全部来源"
        s.ext_lib_pg=1
    elseif id=="ext_lib_sort" then
        s.ext_lib_sort=({["最近阅读"]="书名",["书名"]="阅读进度",["阅读进度"]="最近阅读"})[s.ext_lib_sort or "最近阅读"] or "最近阅读"
    elseif id=="ext_lib_view" then
        s.ext_lib_view=(s.ext_lib_view=="grid") and "list" or "grid"
        change("shelf_view",s.ext_lib_view)
        s.ext_lib_pg=1
    elseif id=="ext_lib_pg" then s.ext_lib_pg=math.max(1,(s.ext_lib_pg or 1)+(tonumber(v) or 0))
    elseif id=="ext_lib_menu" then
        s.ext_sheet={
            title="书库管理",
            lines={"选择常用书库快捷视图或重新扫描本地目录："},
            actions={
                {label="重新扫描本地书库",id="ext_rescan",primary=true,w=300},
                {label="传书与同步",id="ext_go",v="sync",w=260},
            },
        }
    elseif id=="ext_rescan" then
        books=Library.scan(); sync_ext_lists()
        s.ext_sheet=nil; s.ext_toast=("已扫描 %d 本本地书籍"):format(#books)
    elseif id=="ext_blog_filter" then s.ext_blog_filter=tostring(v)
    elseif id=="ext_note_filter" then s.ext_note_filter=tostring(v)
    elseif id=="ext_note_kind" then s.ext_page="notes"; s.ext_note_filter=tostring(v)
    elseif id=="ext_folder" then s.ext_folder=tostring(v or "根目录")
    elseif id=="ext_sync_now" then
        if not s.online then s.ext_toast="离线状态，请先开启 Wi-Fi"
        else sync(true); s.ext_toast="正在与私有服务器同步…" end
    elseif id=="ext_toggle_net" then
        set_wireless(not s.online)
        s.ext_toast=s.online and "已开启 Wi-Fi" or "已切换至飞行模式"
    elseif id=="ext_toast" then s.ext_toast=tostring(v or "")
    elseif id=="ext_sheet_close" then s.ext_sheet=nil; full=true
    elseif id=="ext_book_sheet" then
        local b=find_ext_book(v)
        if b then
            s.ext_sheet={
                title=b.t,
                lines={
                    (b.a or "").." · "..(b.format or "TXT"),
                    b.local_file and "已就绪 · 离线可读" or "云端书籍 · 点击下载到本地",
                    "当前阅读进度："..(b.p or 0).."%",
                },
                actions={
                    {label="打开阅读器",id="ext_read",v=b.id,primary=true,w=260},
                    {label=b.local_file and (b.p==100 and "标为未读" or "标为已读") or "下载到本地",
                     id=b.local_file and "ext_book_mark" or "ext_book_dl",v=b.id,w=260},
                },
            }
        end
    elseif id=="ext_book_dl" then
        local b=find_ext_book(v)
        s.ext_sheet=nil
        if b and b._ref then open(b._ref) end
    elseif id=="ext_book_mark" then
        local b=find_ext_book(v)
        if b then b.p=(b.p==100) and 0 or 100 end
        s.ext_sheet=nil; s.ext_toast="阅读状态已更新"
    elseif id=="ext_read" then
        local b=find_ext_book(v)
        s.ext_sheet=nil
        if b and b._ref then open(b._ref) end
    elseif id=="ext_article_sheet" then
        local a=find_ext_article(v)
        if a then
            s.ext_sheet={
                title=a.t,
                lines={(a.d or "").." · "..(a.tag or ""),a.desc or "","使用原生阅读器展示正文。"},
                actions={
                    {label="进入阅读器",id="ext_read_article",v=a.id,primary=true,w=260},
                    {label=a.cached and "已离线缓存" or "离线缓存",id="ext_art_cache",v=a.id,w=240},
                },
            }
        end
    elseif id=="ext_art_cache" or id=="ext_read_article" then
        local a=find_ext_article(v)
        s.ext_sheet=nil
        if a and a._ref then open(a._ref) end
    -- Quick Control Center & Standalone Settings actions
    elseif id=="ps_toggle" and v then
        if v=="wifi" then set_wireless(not s.ps.wifi)
        elseif v=="airplane" then set_wireless(s.ps.airplane)
        elseif v=="invert" then s.ps.invert=not s.ps.invert; change("invert",s.ps.invert); full=true
        elseif v=="eco" then s.ps.eco=not s.ps.eco; change("eco",s.ps.eco)
        elseif v=="auto_sync" then s.ps.auto_sync=not s.ps.auto_sync; change("auto_sync",s.ps.auto_sync)
        elseif v=="wifi_only" then s.ps.wifi_only=not s.ps.wifi_only; change("wifi_only",s.ps.wifi_only)
        else s.ps[v]=not s.ps[v] end
    elseif id=="ps_set" and type(v)=="table" then
        if v.k=="wifi" then set_wireless(v.v)
        elseif v.k=="airplane" then set_wireless(not v.v)
        elseif v.k=="invert" then s.ps.invert=v.v; change("invert",v.v); full=true
        elseif v.k=="eco" then s.ps.eco=v.v; change("eco",v.v)
        else s.ps[v.k]=v.v end
    elseif id=="ps_light_step" then
        s.ps.light_pct=math.max(0,math.min(100,(s.ps.light_pct or 45)+(tonumber(v) or 0)))
        s.light=power.set(math.floor(s.ps.light_pct*24/100+0.5))
    elseif id=="ps_light_bar" then
        s.ps.light_pct=math.max(0,math.min(100,math.floor((ratio or 0)*20+0.5)*5))
        s.light=power.set(math.floor(s.ps.light_pct*24/100+0.5))
    elseif id=="ps_mode" then
        s.ps.refresh=tostring(v)
        change("refresh_mode",s.ps.refresh)
    elseif id=="ps_full_refresh" then
        overlay=nil; full=true
    elseif id=="ps_sync_manage" then
        overlay=nil; menu=false; s.subpanel=nil
        if current then settings_from_reader=true end
        in_settings=true; s.settings_page="同步与云服务"; s.settings_notice=""
    elseif id=="ps_nav" then
        s.settings_page=v or ""; s.settings_notice=""
        if s.settings_page=="系统与设备" or s.settings_page=="存储与空间" or s.settings_page=="电池与电源" then
            refresh_device_info()
        end
    elseif id=="ps_scroll" then s.settings_page_idx=v or 1
    elseif id=="ps_select" and type(v)=="table" then
        local cur=s.ps[v.k] or v.opts[1]
        local nxt=v.opts[1]
        for i,opt in ipairs(v.opts) do if opt==cur then nxt=v.opts[(i%#v.opts)+1]; break end end
        s.ps[v.k]=nxt
        if v.k=="page_turn" then change("page_turn",nxt)
        elseif v.k=="sleep_cover" then
            change("sleep_cover",sleep_cover_keys[nxt] or "book")
        elseif v.k=="sleep_min" then
            local m=tonumber(nxt:match("%d+")) or 0
            change("sleep_min",m)
        end
    elseif id=="ps_action" then
        if v=="立即全刷" then full=true; s.settings_notice="已完成全屏刷新"
        elseif v=="预览息屏封面" then preview_cover=true; full=true
        elseif v=="立即同步" then sync(true); s.settings_notice="已发起同步请求"
        elseif v=="立即休眠" then
            in_settings=false; overlay=nil
            if not power.sleep() then s.status="休眠失败" end
        elseif v=="重启设备" then overlay=43
        elseif v=="切回原生 Kindle" or v=="切换原生系统" then overlay=42
        elseif v=="清理缓存" then
            if net.pid then s.settings_notice="同步中，请稍后清理"
            else db:trim(db.limit); s.settings_notice="已清理本地缓存，阅读进度已保留" end
        elseif v=="重新扫描字体" then
            s.fonts=Font.scan(); ui.scanned=s.fonts
            s.settings_notice=("已扫描 %d 款字体"):format(#s.fonts)
        else
            s.settings_notice=tostring(v).."：已执行"
        end
    elseif id=="airplane" then set_wireless(not s.online)
    elseif id=="open_settings" then
        overlay=nil; menu=false; s.subpanel=nil; full=true
        settings_from_reader=(current~=nil)
        in_settings=true; s.settings_page=""; s.settings_notice=""
        refresh_device_info()
    elseif id=="close_settings" then
        in_settings=false; s.settings_page=""; s.settings_notice=""; full=true
        if settings_from_reader and current then
            settings_from_reader=false; menu=false; s.subpanel=nil
        end
    elseif id=="dismiss" then overlay=nil; full=true
    elseif id=="sync" then overlay=nil; sync(true)
    elseif id=="clear" then
        if net.pid then s.status="同步中，请稍后清理"
        else db:trim(db.limit); s.status="已清理缓存，进度已保留" end
    elseif id=="open" then open(v)
    -- Reader HUD actions
    elseif id=="footer_cycle" then
        s.footer_mode=((s.footer_mode or 0)+1)%4
        change("footer_mode",s.footer_mode)
        -- Kindle-accurate partial refresh: ONLY update the bottom footer text band (0,1392,1072,56) with GL16!
        if current and not mdoc and not menu and not overlay and not in_settings and not dialog then
            ui:draw_reader_footer(s,pager,page,percent())
            if cfg.invert then fb:invert(0,1392,1072,56) end
            fb:flush_region(0,1392,1072,56,FB.GL16)
            dirty=false
        end
    elseif id=="sub" then
        if v=="note" then s.subpanel="toc"; s.toc_tab=2
        elseif v=="toc" then s.subpanel="toc"; s.toc_tab=1
        elseif v=="search" then s.subpanel="search"; s.search_query=""; s.search_results=nil
        elseif v=="pageflip" then s.subpanel="pageflip"; s.pf_page=page
        elseif v=="aa" then
            if s.subpanel=="aa" then s.subpanel=nil
            else s.subpanel="aa"; s.fonts=Font.scan(); ui.scanned=s.fonts end
        else s.subpanel=(s.subpanel==v) and nil or v end
        s.aa_manage=false
    elseif id=="pf_close" then s.subpanel=nil; menu=false; s.pf_page=nil; full=true
    elseif id=="pf_turn" then
        local tot=pager and (pager.total or #pager.pages) or 1
        s.pf_page=math.max(1,math.min(tot,(s.pf_page or page)+(v or 0)))
    elseif id=="pf_seek" then
        local tot=pager and (pager.total or #pager.pages) or 1
        s.pf_page=math.max(1,math.min(tot,1+math.floor((ratio or 0)*(tot-1)+0.5)))
    elseif id=="pf_chap" then
        local curp=s.pf_page or page
        local chs=s.chapters or {}
        if v<0 then
            local target=1
            for _,ch in ipairs(chs) do if (ch.page or 1)<curp then target=ch.page or 1 end end
            s.pf_page=target
        else
            local target=pager and (pager.total or #pager.pages) or curp
            for _,ch in ipairs(chs) do if (ch.page or 1)>curp then target=ch.page or 1; break end end
            s.pf_page=target
        end
    elseif id=="pf_back" then s.pf_page=page
    elseif id=="pf_commit" then
        local target=s.pf_page or page
        s.pf_page=nil
        if target~=page then
            s.jump_back={page=page,loc=cur_loc(pager,page)}; menu=false; s.subpanel=nil; seek=nil; move(target)
        else s.subpanel=nil; menu=false end
    elseif id=="search_key" then
        if #(s.search_query or "")<40 then s.search_query=(s.search_query or "")..tostring(v or "") end
        s.search_results=nil
    elseif id=="search_bksp" then
        local q=s.search_query or ""
        if #q>0 then s.search_query=q:sub(1,#q-1) end
        s.search_results=nil
    elseif id=="kb_shift" then s.kb_shift=not s.kb_shift
    elseif id=="kb_num" then s.kb_num=not s.kb_num
    elseif id=="search_clear_hist" then
        s.search_history={}
        if udata then pcall(udata.clear_history,udata) end
    elseif id=="search_back" then s.search_results=nil
    elseif id=="search_pick_hist" or id=="search_go" then
        local q=(id=="search_pick_hist") and tostring(v or "") or (s.search_query or "")
        q=q:match("^%s*(.-)%s*$")
        if #q>0 then
            s.search_query=q
            if udata then pcall(udata.push_history,udata,q); s.search_history=udata:get_history() end
            local ql=q:lower()
            local res={}
            if pager and pager.pages then
                for pi=1,#pager.pages do
                    for _,ln in ipairs(pager:layout(pi)) do
                        if ln:lower():find(ql,1,true) then
                            res[#res+1]={page=pi,loc=cur_loc(pager,pi),chapter=s.chapter or "正文",snippet=ln}
                            break
                        end
                    end
                    if #res>=40 then break end
                end
            end
            s.search_results=res
        end
    elseif id=="aa_tab" then s.aa_tab=v; s.aa_manage=false
    elseif id=="aa_manage" then s.aa_manage=v
    elseif id=="theme" then
        s.theme=v; change("theme",v)
        if v=="compact" then change("font_size",31); change("line_spacing",1); change("margin",1)
        elseif v=="standard" then change("font_size",38); change("line_spacing",2); change("margin",2)
        elseif v=="large" then change("font_size",46); change("line_spacing",3); change("margin",2) end
    elseif id=="theme_vis" then s.hidden_themes=s.hidden_themes or {}; s.hidden_themes[v]=not s.hidden_themes[v]
    elseif id=="save_theme" then s.theme="custom"; change("theme","custom"); s.status="已保存当前主题"
    elseif id=="font_family" then cfg.font_family=v
    elseif id=="size_set" then
        local sz=tonumber(v) or 38
        change("font_size",math.max(22,math.min(76,sz))); s.theme="custom"
    elseif id=="size_step" then
        local idx=6
        for i,sz in ipairs(size_steps) do if sz==cfg.font_size then idx=i; break end end
        local target=size_steps[math.max(1,math.min(#size_steps,idx+(tonumber(v) or 0)))]
        change("font_size",target); s.theme="custom"
    elseif id=="show_clock" then change("show_clock",not cfg.show_clock)
    elseif id=="gc16_cycle" then
        local nxt=({[6]=8,[8]=10,[10]=15,[15]=0,[0]=6})[cfg.gc16_every or 8] or 8
        change("gc16_every",nxt)
    elseif id=="night_mode" then
        s.ps.invert=not s.ps.invert; change("invert",s.ps.invert); full=true
    elseif id=="aa_more_page" then s.aa_more_page=v
    elseif id=="more_toggle" and v then s[v]=(s[v]==nil) and (v=="pinyin") or not s[v]
    elseif id=="word_wise" then s.word_wise=not s.word_wise
    elseif id=="toc_tab" then s.toc_tab=v
    elseif id=="goto_start" then
        s.jump_back={page=page,loc=cur_loc(pager,page)}; menu=false; s.subpanel=nil; seek=nil; move(1)
    elseif id=="goto_chapter" and type(v)=="table" then
        s.jump_back={page=page,loc=cur_loc(pager,page)}; menu=false; s.subpanel=nil; seek=nil
        move(v.page<0 and (pager.total or #pager.pages) or (v.page or 1))
    elseif id=="open_loc_input" then s.subpanel="loc_input"; s.loc_input=""
    elseif id=="loc_cancel" then s.subpanel="toc"; s.loc_input=""
    elseif id=="loc_key" then
        local ch=tostring(v or "")
        if ch:match("^%d$") and #(s.loc_input or "")<7 then s.loc_input=(s.loc_input or "")..ch end
    elseif id=="loc_bksp" then
        local cur=s.loc_input or ""
        if #cur>0 then s.loc_input=cur:sub(1,#cur-1) end
    elseif id=="loc_go" then
        local tloc=tonumber(s.loc_input)
        if tloc and pager and pager.pages then
            local tp=1
            for pi=1,#pager.pages do
                if cur_loc(pager,pi)<=tloc then tp=pi else break end
            end
            s.loc_input=""; s.jump_back={page=page,loc=cur_loc(pager,page)}; menu=false; s.subpanel=nil; seek=nil; move(tp)
        end
    elseif id=="jump_return" then
        if s.jump_back then local bp=s.jump_back.page; s.jump_back=nil; seek=nil; move(bp) end
    elseif id=="jump_stay" then s.jump_back=nil
    elseif id=="bookmark" or id=="bm_open" then
        menu=false; s.subpanel=nil; s.bm_open=true; s.bm_selected=nil
        for i,bm in ipairs(s.bookmarks or {}) do if bm.page==page then s.bm_selected=i; break end end
    elseif id=="bm_close" then s.bm_open=false; s.bm_selected=nil; full=true
    elseif id=="bm_add" then
        local item={page=page,loc=cur_loc(pager,page),chapter=s.chapter or "正文"}
        local key=book_key(current)
        if udata and key then
            pcall(udata.add_bookmark,udata,key,item)
            s.bookmarks=udata:list_bookmarks(key)
        else
            s.bookmarks=s.bookmarks or {}; s.bookmarks[#s.bookmarks+1]=item
        end
        s.bm_open=false; s.bm_selected=nil
    elseif id=="bm_select" then s.bm_selected=v
    elseif id=="bm_del" then
        local key=book_key(current)
        if udata and key and v then
            pcall(udata.remove_bookmark,udata,key,v)
            s.bookmarks=udata:list_bookmarks(key)
        elseif s.bookmarks and v and s.bookmarks[v] then
            table.remove(s.bookmarks,v)
        end
        s.bm_selected=nil
    elseif id=="comic_fit" and mdoc then
        mfit=(mfit=="auto") and "width" or (mfit=="width") and "page" or "auto"
        mslice=0; full=true
    elseif id=="comic_page" and mdoc then
        mpage=math.max(1,math.min(mdoc.total,mpage+(tonumber(v) or 0)))
        mslice=0; turns=turns+1
        if cfg.gc16_every>0 and turns>=cfg.gc16_every then full=true end
        save()
    elseif id=="comic_seek" and mdoc then
        mpage=math.max(1,math.min(mdoc.total,1+math.floor((ratio or 0)*(mdoc.total-1)+0.5)))
        mslice=0; full=true; save()
    elseif id=="close_menu" then menu=false; s.subpanel=nil; s.aa_manage=false; s.bm_open=false; full=true
    elseif id=="home" then home()
    elseif id=="turn" then seek=nil; move(page+v)
    elseif id=="start" then seek=nil; move(1)
    elseif id=="jump" then jump(ratio)
    elseif id=="image" then fetchImage(current,false)
    elseif id=="refresh" then overlay=nil; menu=false; full=true
    elseif id=="size" then
        local idx=6
        for i,sz in ipairs(size_steps) do if sz==cfg.font_size then idx=i; break end end
        change("font_size",size_steps[math.max(1,math.min(#size_steps,idx+(tonumber(v) or 0)))])
    elseif id=="cycle" then change("line_spacing",cfg.line_spacing%3+1)
    elseif id=="light" then s.light=power.set(s.light+v); s.ps.light_pct=math.floor(s.light*100/24+0.5)
    elseif id=="level" then s.light=power.set(math.floor(ratio*24+.5)); s.ps.light_pct=math.floor(s.light*100/24+0.5)
    elseif id=="preset" then s.light=power.set(v); s.ps.light_pct=math.floor(s.light*100/24+0.5)
    elseif id=="sleep" then
        overlay=nil
        if not power.sleep() then s.status="休眠失败" end
    elseif id=="ask" then overlay=v
    elseif id=="info" then overlay="info"; info=power.info()
    elseif id=="boot" then s.status=power.boot(v) and "已切换，重启生效" or "切换失败"
    elseif id=="confirm" then
        overlay=nil
        if v==42 and not power.boot(false) then s.status="切换失败"; return end
        quit,exitCode=true,v
    elseif id=="exit" then quit,exitCode=true,0
    else change(id,v) end
end

local function handle(hits)
    for _,hit in ipairs(hits) do
        if preview_cover then
            preview_cover=false; dirty=true; full=true; return
        end
        if hit.drag and shell and shell.board and not current and not in_settings and not overlay and not dialog then
            local bd=shell.board
            if bd.left and bd.top and hit.x1>=bd.left and hit.x1<bd.left+bd.w and hit.y1>=bd.top and hit.y1<bd.top+bd.h then
                bd:draw(fb,hit.x0-bd.left,hit.y0-bd.top,hit.x1-bd.left,hit.y1-bd.top)
            end
        elseif hit.scroll and in_settings and (s.settings_page or "")=="" and not overlay and not dialog then
            s.settings_scroll=math.max(0,math.min(s.settings_max_scroll or 0,(s.settings_scroll or 0)+hit.scroll))
            dirty=true
        elseif hit.pull and not dialog and not overlay then
            if current and not locating and not picture and not in_settings then menu=true; dirty=true; return end
            return action("panel")
        else
            local x,y=hit.x,hit.y
            if x then
                local id,v,r,b=ui:hit(x,y)
                if id then
                    -- Kindle HIG: NEVER flash ugly global black invert boxes on tap; let partial/clean redraw handle it!
                    return action(id,v,r)
                end
            end
            if current and not in_settings and not locating and not dialog and not overlay and not picture and not hit.pull then
                if menu and x then menu=false; s.subpanel=nil; dirty=true; full=true; return end
                if not hit.dir and not hit.scroll and y and y<282 then menu=true; s.subpanel=nil; dirty=true; return end
                if mdoc then
                    local dir=hit.dir or (hit.scroll and (hit.scroll>0 and 1 or -1)) or (x and (x<fb.w/3 and -1 or 1) or 1)
                    local np,ns,moved=mdoc:step(mpage,mslice,dir,fb.w,fb.h,mfit)
                    if moved then
                        mpage,mslice=np,ns
                        turns=turns+1
                        if cfg.gc16_every>0 and turns>=cfg.gc16_every then full=true end
                        save(); dirty=true
                    end
                    return
                end
                local dir=hit.dir or (x<fb.w/3 and -1 or 1)
                seek=nil
                move(page+dir)
            end
        end
    end
end

local function demo()
    local b={id=1,title="山间来信",author="离线排版测试",content_version="abcd",has_image=0,
        readers={{device="demo",current={paragraph_index=0,char_offset=0},progress_version=0}}}
    db:refresh({b})
    s.battery,s.level,s.light,s.online="92%",92,8,true
    s.fonts=Font.scan()
    refresh_device_info()
    sync_ext_lists()
    for _,pg in ipairs({"home","library","blog","notes","sync","files","tools"}) do
        s.ext_page=pg; draw()
    end
    -- Test standalone Settings + Quick Control Center
    action("open_settings"); draw()
    action("ps_nav","系统与设备"); draw()
    action("close_settings"); draw()
    overlay="panel"; draw(); overlay=nil
    -- Test Reader + HUD + Aa + TOC + PageFlip
    current=b
    db.pin=Store.key(b)..".txt"
    db.files[db.pin]={size=10000}
    source={}
    for i=1,80 do source[i]=("山风掠过松林，溪水绕过石桥。Kindle PW3 · 第 "..i.." 段。"):rep(4) end
    s.chapters={{title="第一章 山间来信",byte=1,loc=1,page=1}}
    local start=os.clock()
    layout(db:state(b).pos)
    assert(page==1)
    while not pager.total do pager:layout(#pager.pages) end
    print(("pages=%d pagination_cpu_ms=%.2f fonts=%d local_books=%d"):format(
        pager.total,(os.clock()-start)*1000,#s.fonts,#books))
    draw()
    menu=true; draw()
    action("sub","aa"); draw()
    action("sub","toc"); draw()
    action("sub","pageflip"); draw()
    action("home"); draw()
    ui:lock(b.title)
    collectgarbage()
    print(("Lua_KiB=%.1f buffer_bytes=%d"):format(collectgarbage("count"),ffi.sizeof(fb.buf)))
    local f=io.open("/proc/self/status")
    if f then
        for line in f:lines() do if line:match("^VmRSS") or line:match("^VmHWM") then print(line) end end
        f:close()
    end
end

local function update()
    s.battery,s.level=power.status()
    s.online=power.online()
    s.ps.wifi=s.online
    s.ps.airplane=not s.online
    s.light=power.light()
    s.ps.light_pct=math.floor((s.light or 0)*100/24+0.5)
    dirty=true
end

local function event(name)
    locked=power.transition(locked,name,save,function()
        net:poll(true)
        net.retry=nil
        s.status="已暂停同步"
        input.start=nil
    end,function(asleep)
        if asleep then
            Screensaver.render(fb,ui,cfg,current)
            fb:flush(FB.GC16)
            fb:wait()
        else
            update()
            full=true
            draw()
        end
    end,function()
        if s.online and not (current and current.path) and not net.blocked and not dialog then sync(false) end
    end)
end

local function run()
    font=Font.new()
    if not smoke then assert(os.execute("mkdir -p data")==0) end
    udata=UserData.new(smoke and "/tmp/pw3_smoke_data" or "data")
    db=Store.new(cfg.cache_mib,smoke)
    net=Net.new(cfg)
    books=Library.scan()
    fb=FB.new(smoke and "off" or nil)
    fb.pageMode=true
    ui=UI.new(fb,font,cfg)
    shell=Shell.new(fb,font,cfg,ui,udata)
    s.fonts=Font.scan()
    sync_ext_lists()
    if smoke then return demo() end
    input=require("input").open(fb.w,fb.h)
    power.poll()
    update()
    refresh_device_info()
    draw()
    sync(false)
    local tick=math.floor(os.time()/60)
    while not quit do
        input.drag_mode=(not current and not in_settings and not overlay and not dialog and shell.board~=nil)
        local hits=input:poll(locked and 250 or locating and 1 or (input.drag_mode and 16 or 60))
        local name=power.poll(locked)
        if name then event(name) end
        if not locked then
            local now=os.time()
            if math.floor(now/60)~=tick then tick=math.floor(now/60); update() end
            if not name and #hits>0 then handle(hits) end
            if quit then break end
            net:poll()
            if net.retry and now>=net.retry and not net.pid and not dialog then sync(false) end
            if dirty then draw()
            elseif locating and not dialog and not overlay then
                page=pager:locate(locating,os.clock()+.015)
                if page then
                    locating=nil
                    dirty=true
                    pager:layout(page)
                    map_chapters(); update_chapter()
                    save()
                end
            elseif pager and not picture and not dialog and not overlay and not in_settings then
                local dir=advance or 1
                if pager.pages[page+dir] and (not pager.pre or pager.pre.n~=page+dir) then pager:prepare(page,dir) end
                if not pager.total then
                    local stop=os.clock()+.012
                    repeat pager:layout(#pager.pages) until pager.total or os.clock()>=stop
                    if pager.total then
                        map_chapters()
                        if seek then jump(seek) end
                        dirty=true
                    end
                end
            end
        end
    end
    save()
end

local ok,err=xpcall(run,debug.traceback)
power.close()
if net then net:poll(true) end
if input then input:close() end
if fb then fb:close() end
if not ok then error(err) end
if exitCode then os.exit(exitCode) end
