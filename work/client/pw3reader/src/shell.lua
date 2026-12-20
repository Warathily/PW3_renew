-- PW3 OS External Shell UI (1:1 prototype based on PW3_External_UI_Prototype.html)
-- Scaled 2x from 536x724 logical layout -> 1072x1448 PW3 physical framebuffer
local U=require("ui")
local Sketch=require("sketch")
local Data=require("userdata")
local T = require("text")
local ok_mr,MR=pcall(require,"mupdf_reader")
if not ok_mr then MR=nil end
local floor = math.floor

local S = {}
S.__index = S

function S.new(fb, font, config, ui, store)
    return setmetatable({ fb = fb, font = font, c = config, ui = ui, store=store or Data.new() }, S)
end

-- Simple crisp 1-bit/grayscale geometric icons
local function draw_icon(fb, name, cx, cy, sz)
    local r = floor((sz or 36) / 2)
    if name == "home" then U.icon(fb,"⌂",cx,cy)
    elseif name == "note" then
        fb:rect(cx - r + 4, cy - r + 2, (r - 4) * 2, (r - 2) * 2, 20)
        fb:rect(cx - r + 7, cy - r + 5, (r - 7) * 2, (r - 5) * 2, 255)
        fb:rect(cx - r + 10, cy - 8, (r - 10) * 2, 3, 20)
        fb:rect(cx - r + 10, cy, (r - 10) * 2, 3, 20)
        fb:rect(cx - r + 10, cy + 8, r - 6, 3, 20)
    elseif name == "folder" then
        fb:rect(cx - r, cy - r + 8, r * 2, r * 2 - 12, 20)
        fb:rect(cx - r + 3, cy - r + 11, r * 2 - 6, r * 2 - 18, 255)
        fb:rect(cx - r, cy - r + 4, floor(r * 0.9), 6, 20)
    elseif name == "pen" then
        for k = -r + 4, r - 4 do fb:rect(cx + k, cy - k, 5, 5, 20) end
        fb:rect(cx - r + 2, cy + r - 3, r * 2 - 4, 3, 20)
    elseif name == "draw" then
        for k = -r + 2, r - 2 do
            local dy = floor(math.sin(k * 0.22) * (r * 0.45))
            fb:rect(cx + k, cy + dy, 4, 4, 20)
        end
        fb:rect(cx - r + 2, cy + r - 4, r * 2 - 4, 3, 20)
    elseif name == "plus" then
        fb:rect(cx - 12, cy - 2, 24, 4, 20); fb:rect(cx - 2, cy - 12, 4, 24, 20)
    elseif name == "more" then
        fb:rect(cx - 12, cy - 2, 5, 5, 20); fb:rect(cx - 2, cy - 2, 5, 5, 20); fb:rect(cx + 8, cy - 2, 5, 5, 20)
    elseif name == "list" then
        fb:rect(cx - 12, cy - 10, 24, 3, 20); fb:rect(cx - 12, cy, 24, 3, 20); fb:rect(cx - 12, cy + 10, 24, 3, 20)
    else U.icon(fb,name,cx,cy) end
end

function S:text(x,y,t,size,w,c)
    t=(t or ""):gsub("[\n\r]"," ")
    self.font:draw(self.fb,x,y,self.ui:fit(t,size,w),size,w,c)
end

function S:box(x, y, w, h, c)
    self.fb:rect(x, y, w, h, c or 140)
    self.fb:rect(x + 2, y + 2, w - 4, h - 4, 255)
end

function S:icon_btn(x, y, w, h, icon_name, id, val)
    self.ui:area(x, y, w, h, id, val)
    self:box(x, y, w, h, 170)
    draw_icon(self.fb, icon_name, x + floor(w / 2), y + floor(h / 2), 34)
end

function S:cover(x, y, w, h, b)
    -- 1. Try REAL book/comic cover thumbnail (PDF / MOBI / AZW3 / CBZ)
    if MR and b.path and w>=60 and h>=80 then
        local tw,th=w-4,h-4
        local thumb=MR.get_thumb(b.path,tw,th)
        if thumb then
            self.fb:rect(x, y, w, h, 0)
            self.fb:blit(x+2, y+2, thumb.w, thumb.h, thumb.buf, thumb.w)
            return
        end
    end
    -- 2. Clean Kindle HIG Pure B&W Editorial Cover (ZERO muddy gray fills!)
    self.fb:rect(x, y, w, h, 0)
    self.fb:rect(x + 2, y + 2, w - 4, h - 4, 255)
    self.fb:rect(x + 10, y + 2, 2, h - 4, 0)
    if w >= 120 then
        self.fb:rect(x + 20, y + 18, w - 32, 2, 0)
        self.fb:rect(x + 20, y + h - 22, w - 32, 2, 0)
    end
    local fsz = w >= 180 and 28 or w >= 120 and 23 or 18
    local title = b.t or b.title or ""
    self.ui:center(x + 14, y + floor(h * 0.48) + floor(fsz / 3), w - 24, title, fsz, 0)
    if w >= 120 and b.format then
        self.ui:center(x + 14, y + h - 32, w - 24, b.format, 20, 80)
    end
end

function S:progress_bar(x, y, w, pct)
    self.fb:rect(x, y, w, 6, 204)
    local fw = floor(w * math.max(0, math.min(100, pct or 0)) / 100)
    if fw > 0 then self.fb:rect(x, y, fw, 6, 40) end
end

function S:status_bar(s)
    local battery,level=U.battery(s)
    -- Top status bar (72px = 36*2), full-width tap/pull opens Quick Control Center
    self.ui:area(0, 0, 1072, 72, "panel")
    self:text(40, 48, self.c:time(), 26, 180, 30)
    -- Center small downward chevron ⌄
    for k = 0, 22 do
        local dy = floor(k * 9 / 22)
        self.fb:rect(536 - 22 + k, 32 + dy, 2, 3, 40)
        self.fb:rect(536 + 22 - k, 32 + dy, 2, 3, 40)
    end
    local right_txt = (s.online and "Wi-Fi" or "离线") .. "   前光 " .. (s.light or 10) .. "   " .. battery
    self.ui:center(620, 48, 340, right_txt, 24, 40)
    self:box(968, 22, 56, 28, 30)
    self.fb:rect(1024, 30, 6, 12, 30)
    self.fb:rect(973, 27, floor(level * 0.46), 18, 30)
    self.fb:line(0, 71, 1072, 185)
end

function S:bottom_nav(s)
    -- Bottom 4-tab nav: 首页 | 书库 | 博客 | 记录 (128px = 64*2)
    local y = 1320
    self.fb:rect(0, y, 1072, 128, 255)
    self.fb:rect(0, y, 1072, 2, 130)
    local navs = {
        { id = "home", ic = "home", label = "首页" },
        { id = "library", ic = "book", label = "书库" },
        { id = "blog", ic = "globe", label = "博客" },
        { id = "notes", ic = "note", label = "记录" },
    }
    local p = s.ext_page or "home"
    for i, n in ipairs(navs) do
        local x = (i - 1) * 268
        local active = (p == n.id) or (n.id == "library" and p == "local")
        self.ui:area(x, y, 268, 128, "ext_go", n.id)
        if active then self.fb:rect(x + 90, y + 2, 88, 6, 30) end
        draw_icon(self.fb, n.ic, x + 134, y + 48, 36)
        self.ui:center(x, y + 106, 268, n.label, 26, active and 0 or 90)
    end
end

function S:header(s, title, sub, has_back, actions)
    local y = 72
    local tx = 48
    if has_back then
        self.ui:area(24, y + 20, 84, 96, "ext_go", "home")
        U.icon(self.fb,"←",66,y+68)
        tx = 114
    end
    self:text(tx, y + 72, title, 54, 620, 0)
    if sub and #sub > 0 then
        self:text(tx, y + 114, sub, 24, 640, 100)
    end
    local ax = 1024
    for i = #(actions or {}), 1, -1 do
        local a = actions[i]
        ax = ax - 84
        self:icon_btn(ax, y + 28, 80, 80, a.ic, a.id, a.v)
        ax = ax - 14
    end
end

function S:section_head(y, title, link_label, id, v)
    self:text(48, y + 34, title, 34, 640, 0)
    if link_label and id then
        self.ui:area(780, y, 244, 52, id, v)
        self:text(836, y + 34, link_label, 26, 152, 90)
        U.icon(self.fb,"›",1002,y+26,90)
    end
end

function S:chips(y, vals, active, id)
    local x = 48
    for _, v in ipairs(vals) do
        local cw = #v > 6 and 168 or 120
        local on = (v == active)
        self.ui:area(x, y, cw, 62, id, v)
        if on then
            self.fb:rect(x, y, cw, 62, 40)
            self.ui:center(x, y + 42, cw, v, 26, 255)
        else
            self:box(x, y, cw, 62, 180)
            self.ui:center(x, y + 42, cw, v, 26, 30)
        end
        x = x + cw + 14
    end
end

function S:row_item(y, ic, title, meta, id, val, end_txt)
    self.ui:area(48, y, 976, 108, id, val)
    draw_icon(self.fb, ic, 80, y + 54, 40)
    self:text(128, y + 48, title, 32, 720, 0)
    self:text(128, y + 88, meta or "", 24, 720, 100)
    if end_txt and #end_txt > 0 then
        self:text(860, y + 64, end_txt, 24, 120, 100)
    end
    U.icon(self.fb,"›",1002,y+54,90)
    self.fb:line(48, y + 107, 976, 195)
end

-- 1. HOME (首页)
function S:page_home(s)
    local week_cn = { "日", "一", "二", "三", "四", "五", "六" }
    local t = os.date("!*t", os.time() + (self.c.tz_offset_min or 480) * 60)
    local sub = ("%d月%d日 · 星期%s"):format(t.month, t.day, week_cn[t.wday] or "日")
    self:header(s, "首页", sub, false, {
        { ic = "search", id = "ext_go", v = "library-search" },
        { ic = "settings", id = "open_settings" },
    })
    -- Section 1: 继续阅读 Hero card
    self:section_head(222, "继续阅读", "书库", "ext_go", "library")
    local hb = s.ext_books and s.ext_books[1]
    local hx, hy, hw, hh = 48, 276, 976, 304
    self:box(hx, hy, hw, hh, 140)
    if hb then
        self:cover(hx + 28, hy + 26, 184, 252, hb)
        self:text(hx + 244, hy + 62, "上次阅读", 24, 680, 100)
        self:text(hx + 244, hy + 114, hb.t, 44, 680, 0)
        self:text(hx + 244, hy + 158, (hb.a or "") .. " · " .. (hb.format or "TXT"), 24, 680, 100)
        self:progress_bar(hx + 244, hy + 180, 692, hb.p or 0)
        self:text(hx + 244, hy + 218, ("已读 %d%% · %s"):format(hb.p or 0, hb.local_file and "离线可读" or "云端"), 24, 680, 100)
        -- Primary solid black CTA button: 继续阅读 ›
        self.ui:area(hx + 244, hy + 234, 240, 56, "ext_read", hb.id)
        self.fb:rect(hx + 244, hy + 234, 240, 56, 40)
        self.ui:center(hx + 244, hy + 272, 240, "继续阅读", 26, 255)
        U.icon(self.fb,"›",hx+452,hy+262,255)
    
    else
        self.ui:center(hx,hy+154,hw,"暂无阅读记录",32,90)
    end

    -- Section 2: 最近阅读 (3 compact horizontal tiles)
    self:section_head(602, "最近阅读", "查看全部", "ext_go", "library")
    local books = s.ext_books or {}
    for i = 1, 3 do
        local b = books[i + 1]
        if b then
            local bx = 48 + (i - 1) * 332
            local by = 660
            self.ui:area(bx, by, 312, 150, "ext_book_sheet", b.id)
            self:cover(bx, by, 98, 138, b)
            self:text(bx + 114, by + 44, b.t, 27, 196, 0)
            local st = (b.p == 100) and "已读完" or (b.p and b.p > 0) and (b.p .. "%") or "未读"
            self:text(bx + 114, by + 92, st .. " · " .. (b.local_file and "本地" or "云端"), 22, 196, 100)
        end
    end

    -- Section 3: 快速访问 (4-column app grid)
    self:section_head(824, "快速访问", "全部工具", "ext_go", "tools")
    local qapps = {
        { ic = "folder", label = "本地书库", id = "ext_go", v = "local" },
        { ic = "pen", label = "新建笔记", id = "ext_new_note", v = "笔记" },
        { ic = "draw", label = "画板", id = "ext_new_note", v = "画板" },
        { ic = "sync", label = "传书同步", id = "ext_go", v = "sync" },
    }
    for i, a in ipairs(qapps) do
        local ax = 48 + (i - 1) * 248
        local ay = 882
        self.ui:area(ax, ay, 232, 138, a.id, a.v)
        self:box(ax, ay, 232, 138, 185)
        draw_icon(self.fb, a.ic, ax + 116, ay + 48, 42)
        self.ui:center(ax, ay + 116, 232, a.label, 26, 20)
    end

    -- Section 4: 最近文章
    self:section_head(1042, "最近文章", "个人博客", "ext_go", "blog")
    local art=s.ext_articles and s.ext_articles[1]
    if art then
        self:row_item(1098,"globe",art.t,"个人博客 · "..(art.cached and "已缓存" or "在线"),"ext_article_sheet",art.id,art.d)
    else
        self:text(48,1162,"暂无文章",28,600,90)
    end

    -- Bottom home status strip
    self:text(48, 1282, s.online and "本地优先 · 内容已缓存" or "离线模式", 24, 520, 100)
    self:text(760, 1282, s.ext_synced and "刚刚同步" or "暂无同步记录", 24, 264, 100)
end

-- 2. LIBRARY / LOCAL LIBRARY (书库 / 本地书库)
function S:page_library(s)
    local is_local = (s.ext_page == "local")
    local search=s.ext_lib_search_open
    if search then
        self.ui:area(48,100,860,88,"edit_query",nil,function() self.hideKeys=false end)
        self:box(48,100,860,88,48)
        U.icon(self.fb,"search",92,144)
        self:input(138,156,744,self.query or "","搜索书名或作者",true)
        self.ui:area(928,100,96,88,"ext_lib_search")
        U.icon(self.fb,"✕",976,144)
    else
        self:header(s, is_local and "本地书库" or "书库",
        is_local and "设备内的离线书籍" or "本地和云端统一管理",
        is_local, {
            { ic = "search", id = "ext_lib_search" },
            { ic = "more", id = "ext_lib_menu" },
        })
    end
    local lf = s.ext_lib_filter or "全部"
    self:chips(220, { "全部", "在读", "未读", "已读" }, lf, "ext_lib_filter")

    -- Filter books
    local list = {}
    local src = s.ext_lib_source or "全部来源"
    for _, b in ipairs(s.ext_books or {}) do
        local query=search and self.query or ""
        local ok=b.t:find(query,1,true) or (b.a or ""):find(query,1,true)
        if is_local and not b.local_file then ok = false end
        if not is_local and src == "本地" and not b.local_file then ok = false end
        if not is_local and src == "云端" and b.local_file then ok = false end
        if lf == "在读" and not (b.p > 0 and b.p < 100) then ok = false end
        if lf == "未读" and b.p ~= 0 then ok = false end
        if lf == "已读" and b.p ~= 100 then ok = false end
        if ok then list[#list + 1] = b end
    end

    -- Toolbar
    local ty = 296
    self:text(48, ty + 48, ("共 %d 本"):format(#list), 26, 180, 100)
    if not is_local then
        self.ui:area(240, ty + 6, 220, 64, "ext_lib_source")
        self:text(256, ty + 48, src, 26, 156, 30)
        U.icon(self.fb,"down",432,ty+38)
    end
    local sort_lbl = s.ext_lib_sort or "最近阅读"
    self.ui:area(520, ty + 6, 220, 64, "ext_lib_sort")
    self:text(536, ty + 48, sort_lbl, 26, 156, 30)
    U.icon(self.fb,"down",712,ty+38)
    local is_grid = (s.ext_lib_view or "grid") == "grid"
    self:icon_btn(944, ty, 80, 74, is_grid and "list" or "grid", "ext_lib_view")
    self.fb:line(48, ty + 82, 976, 190)

    if sort_lbl=="书名" then table.sort(list,function(a,b) return a.t<b.t end)
    elseif sort_lbl=="阅读进度" then table.sort(list,function(a,b) return a.p>b.p end) end
    local compact=search and not self.hideKeys
    local per = compact and (is_grid and 3 or 2) or is_grid and 6 or 5
    local pages = math.max(1, math.ceil(#list / per))
    local pg = math.max(1, math.min(s.ext_lib_pg or 1, pages))
    s.ext_lib_pg = pg

    if #list == 0 then
        self.ui:center(48, 660, 976, "暂无符合条件的书籍", 32, 100)
    elseif is_grid then
        for i = 0, per - 1 do
            local b = list[(pg - 1) * per + i + 1]
            if not b then break end
            local col, row_i = i % 3, floor(i / 3)
            local bx = 48 + col * 336
            local by = 400 + row_i * 408
            self.ui:area(bx, by, 304, 384, "ext_book_sheet", b.id)
            self:cover(bx, by, 304, 290, b)
            self:text(bx + 4, by + 332, b.t, 28, 296, 0)
            local st = (b.p == 100) and "已读完" or (b.p > 0 and (b.p .. "%") or "未读")
            self:text(bx + 4, by + 370, st .. " · " .. (b.local_file and "本地" or "云端"), 23, 296, 100)
        end
    else
        for i = 0, per - 1 do
            local b = list[(pg - 1) * per + i + 1]
            if not b then break end
            local ry = 398 + i * 158
            self.ui:area(48, ry, 976, 152, "ext_book_sheet", b.id)
            self:cover(48, ry + 14, 90, 124, b)
            self:text(162, ry + 54, b.t, 32, 680, 0)
            self:text(162, ry + 94, (b.a or "") .. " · " .. (b.format or "TXT") .. " · " .. (b.local_file and "本地" or "云端"), 24, 680, 100)
            self:progress_bar(162, ry + 114, 680, b.p or 0)
            self:text(896, ry + 82, (b.p or 0) .. "%", 26, 84, 90)
            U.icon(self.fb,"›",1002,ry+72,90)
            self.fb:line(48, ry + 150, 976, 195)
        end
    end

    -- Bottom pager
    local py = compact and 806 or 1236
    if pg > 1 then
        self.ui:area(240, py, 180, 62, "ext_lib_pg", -1)
        self:box(240, py, 180, 62, 180)
        self.ui:center(240, py + 42, 180, "上一页", 26, 30)
    end
    self.ui:center(430, py + 42, 212, ("%d / %d"):format(pg, pages), 26, 90)
    if pg < pages then
        self.ui:area(652, py, 180, 62, "ext_lib_pg", 1)
        self:box(652, py, 180, 62, 180)
        self.ui:center(652, py + 42, 180, "下一页", 26, 30)
    end
end

-- 3. BLOG (个人博客)
function S:page_blog(s)
    self:header(s, "个人博客", "从个人网站同步的内容", false, {
        { ic = "sync", id = "ext_sync_now" },
    })
    local bf = s.ext_blog_filter or "全部"
    self:chips(220, { "全部", "开发日志", "设计", "随笔", "离线" }, bf, "ext_blog_filter")
    self:text(48, 336, s.online and "个人站点 · 演示连接" or "离线", 26, 520, 100)
    self.ui:area(820, 296, 204, 56, "ext_go", "sync")
    self:text(846, 336, "连接管理", 26, 150, 80)
    U.icon(self.fb,"›",1002,326,80)
    self.fb:line(48, 360, 976, 190)

    local list = {}
    for _, a in ipairs(s.ext_articles or {}) do
        if bf == "全部" or (bf == "离线" and a.cached) or a.tag == bf then list[#list + 1] = a end
    end
    local y = 376
    for _, a in ipairs(list) do
        if y > 1120 then break end
        self.ui:area(48, y, 976, 210, "ext_article_sheet", a.id)
        self:text(48, y + 36, (a.tag or "") .. " · " .. (a.d or ""), 24, 500, 100)
        self:text(880, y + 36, a.cached and "离线就绪" or "在线", 24, 144, 90)
        self:text(48, y + 90, a.t, 36, 976, 0)
        self:text(48, y + 138, a.desc or "", 26, 976, 90)
        self:text(48, y + 184, "约 3 分钟阅读", 24, 300, 110)
        U.icon(self.fb,"›",1002,y+174,90)
        self.fb:line(48, y + 206, 976, 190)
        y = y + 216
    end
    self:text(48, 1284, "文章以设备原生排版阅读，不加载网页动画或原站复杂布局。", 22, 976, 110)
end

-- 4. NOTES (记录: 私人笔记 · 草稿 · 画板)
function S:page_notes(s)
    self:header(s, "记录", "私人笔记 · 草稿 · 画板", false, {
        { ic = "plus", id = "ext_new_note", v = "笔记" },
    })
    local nf = s.ext_note_filter or "全部"
    self:chips(220, { "全部", "笔记", "草稿", "画板" }, nf, "ext_note_filter")
    -- 3-column quick create grid
    local creates = {
        { ic = "note", label = "新建笔记", v = "笔记" },
        { ic = "pen", label = "新建草稿", v = "草稿" },
        { ic = "draw", label = "新建画板", v = "画板" },
    }
    for i, c in ipairs(creates) do
        local cx = 48 + (i - 1) * 332
        self.ui:area(cx, 306, 312, 140, "ext_new_note", c.v)
        self:box(cx, 306, 312, 140, 185)
        draw_icon(self.fb, c.ic, cx + 156, 356, 42)
        self.ui:center(cx, 424, 312, c.label, 26, 20)
    end
    self:section_head(476, "最近编辑")
    local list = {}
    for _, n in ipairs(s.ext_notes or {}) do
        if nf == "全部" or n.kind == nf then list[#list + 1] = n end
    end
    local start=math.min(self.noteStart or 0,math.max(0,floor((#list-1)/6)*6))
    for _,d in ipairs({-6,6}) do
        if start+d>=0 and start+d<#list then
            local x=d<0 and 790 or 920
            self.ui:area(x,462,100,66,"notes_page",d,function() self.noteStart=start+d end)
            U.icon(self.fb,d<0 and "<" or ">",x+50,494)
        end
    end
    for i = 0, math.min(5, #list-start-1) do
        local n = list[start+i+1]
        local col, row_i = i % 2, floor(i / 2)
        local nx = 48 + col * 500
        local ny = 536 + row_i * 252
        self.ui:area(nx, ny, 476, 232, "ext_note_sheet", n.id)
        self:box(nx, ny, 476, 232, 185)
        self:text(nx + 24, ny + 44, (n.kind or "笔记") .. " · " .. (n.date or ""), 24, 428, 100)
        self:text(nx + 24, ny + 96, n.t, 34, 428, 0)
        self:text(nx + 24, ny + 148, n.body or "空白记录", 26, 428, 90)
        self:text(nx + 24, ny + 204, "本地保存", 22, 200, 110)
    end
    self:text(48, 1286, "私人记录不会自动发布到博客。", 22, 976, 110)
end

-- 5. SYNC (传书与同步)
function S:page_sync(s)
    self:header(s, "传书与同步", "管理设备和个人服务器之间的数据", true, {
        { ic = "settings", id = "open_settings" },
    })
    -- Sync status card
    local cx, cy, cw, ch = 48, 226, 976, 312
    self:box(cx, cy, cw, ch, 140)
    self:text(cx + 32, cy + 52, "个人服务器", 24, 400, 100)
    self:text(cx + 32, cy + 108, s.online and "演示连接正常" or "离线", 40, 600, 0)
    self:text(cx + 32, cy + 156, "同步书籍、博客文章与私人记录", 26, 860, 100)
    self:text(cx + 32, cy + 194, "上次同步：" .. (s.ext_synced and "刚刚" or "暂无记录"), 26, 860, 100)
    self.ui:area(cx + 32, cy + 224, 240, 68, "ext_sync_now")
    self.fb:rect(cx + 32, cy + 224, 240, 68, 40)
    self.ui:center(cx + 32, cy + 268, 240, "立即同步", 28, 255)
    self.ui:area(cx + 292, cy + 224, 240, 68, "ext_toggle_net")
    self:box(cx + 292, cy + 224, 240, 68, 140)
    self.ui:center(cx + 292, cy + 268, 240, s.online and "模拟离线" or "恢复联网", 28, 20)

    self:section_head(564, "传书方式")
    self:row_item(620, "usb", "USB 导入", "通过电脑复制电子书", "ext_toast", "实际系统通过 USB 将书籍放入目录后扫描导入")
    self:row_item(728, "wifi", "局域网传书", "手机、电脑无线传输", "ext_toast", "实际系统在 Wi-Fi 下通过私有网站无线传书")
    self:row_item(836, "cloud", "个人书库", "从个人服务器下载文件", "ext_go", "library")
    self:section_head(964, "同步范围")
    self:row_item(1020, "book", "书籍与阅读进度", "本地及云端书库", "ext_toast", "已启用书籍与段落进度同步")
    self:row_item(1128, "note", "私人笔记与草稿", "仅保存到私人数据区", "ext_toast", "私人记录仅同步到私人加密区")
end

-- 6. FILES (文件管理)
function S:page_files(s)
    self:header(s, "文件管理", "设备内文件与文件夹", true, {
        { ic = "more", id = "ext_toast", v = "导入文件演示" },
    })
    local fld = s.ext_folder or "根目录"
    self.ui:area(48, 224, 220, 60, "ext_folder", "根目录")
    self:text(48, 268, "本机存储" .. (fld == "根目录" and "" or ("  /  " .. fld)), 28, 720, 30)
    self.fb:line(48, 294, 976, 190)
    local items = {}
    if fld == "根目录" then
        items = {
            { "folder", "书籍", "本地书籍", "ext_folder", "书籍" },
            { "folder", "笔记", "私人记录", "ext_folder", "笔记" },
            { "folder", "草稿", "待整理内容", "ext_folder", "草稿" },
            { "folder", "画板", "草图文件", "ext_folder", "画板" },
            { "folder", "下载", "离线文件", "ext_folder", "下载" },
        }
    elseif fld == "书籍" then
        for _, b in ipairs(s.ext_books or {}) do
            if b.local_file then items[#items + 1] = { "note", b.t .. "." .. (b.format or "txt"):lower(), b.format or "TXT", "ext_book_sheet", b.id } end
        end
    elseif fld == "下载" then
        for _, a in ipairs(s.ext_articles or {}) do
            if a.cached then items[#items + 1] = { "note", a.t, "离线文章", "ext_article_sheet", a.id } end
        end
    else
        for _, n in ipairs(s.ext_notes or {}) do
            if n.kind == fld then items[#items + 1] = { "note", n.t, n.kind, "ext_note_sheet", n.id } end
        end
    end
    local y = 310
    for _, it in ipairs(items) do
        if y > 1160 then break end
        self:row_item(y, it[1], it[2], it[3], it[4], it[5])
        y = y + 110
    end
    if #items == 0 then self.ui:center(48, 560, 976, "此文件夹为空", 30, 100) end
    self:text(48, 1284, "文件浏览为原型演示，不读取设备上的真实文件系统。", 22, 976, 110)
end

-- 7. TOOLS (全部工具)
function S:page_tools(s)
    self:header(s, "全部工具", "独立功能入口", true, {})
    self:section_head(224, "阅读与内容")
    local g1 = {
        { ic = "book", label = "书库", id = "ext_go", v = "library" },
        { ic = "folder", label = "本地书库", id = "ext_go", v = "local" },
        { ic = "globe", label = "个人博客", id = "ext_go", v = "blog" },
        { ic = "sync", label = "传书同步", id = "ext_go", v = "sync" },
    }
    for i, a in ipairs(g1) do
        local ax = 48 + (i - 1) * 248
        self.ui:area(ax, 282, 232, 140, a.id, a.v)
        self:box(ax, 282, 232, 140, 185)
        draw_icon(self.fb, a.ic, ax + 116, 330, 42)
        self.ui:center(ax, 398, 232, a.label, 26, 20)
    end
    self:section_head(452, "个人记录")
    local g2 = {
        { ic = "note", label = "笔记", id = "ext_go", v = "notes" },
        { ic = "pen", label = "草稿", id = "ext_note_kind", v = "草稿" },
        { ic = "draw", label = "画板", id = "ext_note_kind", v = "画板" },
        { ic = "star", label = "快速访问", id = "ext_go", v = "home" },
    }
    for i, a in ipairs(g2) do
        local ax = 48 + (i - 1) * 248
        self.ui:area(ax, 510, 232, 140, a.id, a.v)
        self:box(ax, 510, 232, 140, 185)
        draw_icon(self.fb, a.ic, ax + 116, 558, 42)
        self.ui:center(ax, 626, 232, a.label, 26, 20)
    end
    self:section_head(684, "设备管理")
    self:row_item(740, "folder", "文件管理", "本地文件与离线缓存", "ext_go", "files")
    self:row_item(850, "settings", "系统设置", "显示、阅读与设备偏好", "open_settings")
    self:row_item(960, "sync", "快捷控制中心", "网络与前光灯", "panel")
end

-- Bottom sheet overlay (book detail / article detail / note preview / library menu)
function S:sheet(s)
    local sh = s.ext_sheet
    if not sh then return end
    self.ui.hits = {}
    -- Dither backdrop above sheet
    local sy = 820
    for j = 0, sy - 1, 2 do
        local p = self.fb.buf + j * self.fb.w
        local off = (j % 4 == 0) and 0 or 1
        for i = off, self.fb.w - 1, 2 do p[i] = math.min(p[i], 110) end
    end
    self.ui:area(0, 0, 1072, sy, "ext_sheet_close")
    self.fb:rect(0, sy, 1072, 1448 - sy, 255)
    self.fb:rect(0, sy, 1072, 4, 30)
    self:text(48, sy + 76, sh.title or "", 42, 840, 0)
    self.ui:area(948, sy + 24, 80, 80, "ext_sheet_close")
    self:box(948, sy + 24, 80, 80, 160)
    U.icon(self.fb,"✕",988,sy+64)

    local first=sh.actions and sh.actions[1]
    if first and first.id=="ext_read" then
        for _,b in ipairs(s.ext_books) do
            if b.id==first.v then
                self:cover(48,sy+110,218,308,b)
                self:text(312,sy+170,b.a or "",36,700,0)
                self:text(312,sy+236,(b.format or "TXT").."    /    "..(b.local_file and "本地" or "云端"),28,700,72)
                self:progress_bar(312,sy+304,690,b.p)
                self:text(312,sy+368,"阅读进度   "..(b.p or 0).."%",28,690,60)
                self.ui:button(48,1280,316,108,"打开阅读器","ext_read",b.id,true)
                self.ui:button(380,1280,312,108,b.local_file and "删除缓存" or "下载到本地",
                    b.local_file and "ext_remove_cache" or "ext_book_dl",b.id)
                if b.local_file then self.ui.hits[#self.ui.hits].tap=function()
                    b.local_file=false
                    s.ext_sheet=nil
                end end
                self.ui:button(708,1280,316,108,b.p==100 and "标为未读" or "标为已读","ext_book_mark",b.id)
                return
            end
        end
    end
    local ty = sy + 132
    for _, ln in ipairs(sh.lines or {}) do
        self:text(48, ty, ln, 28, 976, 70)
        ty = ty + 48
    end
    local bx = 48
    local by = 1280
    for _, act in ipairs(sh.actions or {}) do
        local bw = floor(996/#sh.actions)-20
        self.ui:area(bx, by, bw, 88, act.id, act.v)
        if act.primary then
            self.fb:rect(bx, by, bw, 88, 40)
            self.ui:center(bx, by + 56, bw, act.label, 28, 255)
        else
            self:box(bx, by, bw, 88, 120)
            self.ui:center(bx, by + 56, bw, act.label, 28, 20)
        end
        bx = bx + bw + 20
    end
end

function S:load_notes(s)
    s.ext_notes=s.ext_notes or {}
    local ok,records=pcall(self.store.list_notes,self.store)
    if not ok then s.ext_toast="记录读取失败"; return end
    local seen={}
    for _,n in ipairs(records) do seen[n.id]=true end
    for _,n in ipairs(s.ext_notes) do
        if not seen[n.id] then records[#records+1]=n end
    end
    s.ext_notes=records
    self.loaded=s
end

function S:open_note(s,kind,record)
    local e={kind=kind,t="",body=""}
    if record then for k,v in pairs(record) do e[k]=v end end
    if kind=="画板" then
        local board=Sketch.new()
        if e.pgm and not board:load_pgm(self.store.dir.."/"..e.pgm) then
            s.ext_toast="无法打开画板"; return
        end
        if e.t=="" then e.t="画板 "..self.c:time() end
        self.board=board
    end
    self.edit=e
    self.field=e.t=="" and "t" or "body"
    self.cursor=#e[self.field]
    self.kb_shift,self.kb_num=false,false
    s.ext_toast=""
end

function S:finish(s,remove)
    local e=self.edit
    local list=s.ext_notes
    local ok=pcall(function()
        if remove then
            if e.id then self.store:delete_note(e.id) end
            return
        end
        if not e.id then
            e.id=1
            for _,n in ipairs(list) do
                if type(n.id)=="number" then e.id=math.max(e.id,n.id+1) end
            end
        end
        if e.t=="" then e.t=e.kind.." "..self.c:time() end
        e.date=self.c:time(nil,"%m.%d %H:%M")
        e.message=nil
        if self.board then
            local ffi=require("ffi")
            if ffi.os=="Windows" then ffi.C.CreateDirectoryA(self.store.dir,nil)
            else ffi.C.mkdir(self.store.dir,448) end
            e.pgm=("sketch-%d.pgm"):format(e.id)
            local path=self.store.dir.."/"..e.pgm
            assert(self.board:save_pgm(path..".tmp"))
            Data.replace(path..".tmp",path)
        end
        self.store:save_note(e)
    end)
    if not ok then e.message="写入失败，请检查存储空间"; return end
    for i,n in ipairs(list) do
        if n.id==e.id then table.remove(list,i); break end
    end
    if not remove then table.insert(list,1,e) end
    self.board,self.edit,self.noteStart=nil,nil,0
    s.ext_page,s.ext_note_filter="notes",e.kind
end

local function previous(t,i)
    i=i-1
    while i>0 and t:byte(i+1)>=128 and t:byte(i+1)<192 do i=i-1 end
    return math.max(0,i)
end

function S:input(x,y,w,t,hint,active)
    local start,width=#t,0
    while start>0 do
        local j=previous(t,start)
        local cp=T.next(t,j+1)
        local advance=self.font:width(cp,32)
        if width+advance>w-8 then break end
        width,start=width+advance,j
    end
    if t=="" then self:text(x+10,y,hint,32,w-10,136)
    else self:text(x,y,t:sub(start+1),32,w,0) end
    if active then self.fb:rect(x+width+3,y-30,3,38,0) end
end

function S:editor(s)
    local e=self.edit
    local ui=self.ui
    ui:area(32,32,104,84,"edit_back")
    U.icon(self.fb,"←",76,74)
    self:text(158,90,e.kind,40,300,0)
    ui:button(682,32,160,84,"删除","edit_delete")
    ui:button(862,32,160,84,"保存","edit_save",nil,true)
    ui:area(48,148,976,94,"edit_title")
    self:input(54,210,960,e.t,"标题",self.field=="t")
    self.fb:line(48,242,976,64)
    local t=e.body
    local lines={{start=0,width=0}}
    local i,active,cx=0,1,0
    while i<#t do
        local cp,j=T.next(t,i+1)
        local w=cp==10 and 0 or self.font:width(cp,30)
        local line=lines[#lines]
        if line.width+w>950 or cp==10 then
            line.stop=i
            line={start=cp==10 and j-1 or i,width=0}
            lines[#lines+1]=line
        end
        line.width=line.width+w
        i=j-1
        if i==self.cursor then active,cx=#lines,line.width end
    end
    lines[#lines].stop=#t
    local first=self.field=="body" and math.max(1,active-9) or 1
    for k=0,9 do
        local line=lines[first+k]
        local y=310+k*54
        self.fb:line(48,y+16,976,225)
        if line then
            self:text(54,y,t:sub(line.start+1,line.stop),30,964,0)
            if first+k==active and self.field=="body" then self.fb:rect(55+cx,y-28,3,36,0) end
        end
        ui:area(48,y-36,976,54,"edit_body",k,function(x)
            self.field="body"
            local pos,width=line and line.start or #t,54
            while line and pos<line.stop do
                local cp,j=T.next(t,pos+1)
                local w=self.font:width(cp,30)
                if width+w/2>x then break end
                pos,width=j-1,width+w
            end
            self.cursor=pos
        end)
    end
    if t=="" then self:text(68,310,"输入正文",30,620,148) end
    self:text(48,866,e.message or (active.." / "..#lines.." 行"),24,600,92)
    for _,d in ipairs({-1,1}) do
        local x=880+d*66
        ui:area(x-56,822,112,70,"edit_move",d,function()
            self.field="body"
            if d<0 then self.cursor=previous(t,math.min(#t,self.cursor))
            else local _,j=T.next(t,self.cursor+1); self.cursor=j and j-1 or #t end
        end)
        U.icon(self.fb,d<0 and "<" or ">",x,856,64)
    end
    ui:keyboard(self)
end

function S:key(s,id,v)
    if id=="kb_num" then self.kb_num=not self.kb_num; return end
    if id=="kb_shift" then self.kb_shift=not self.kb_shift; return end
    local e=self.edit
    if id=="search_go" then
        if not e then self.hideKeys=true; return end
        if self.field=="t" then self.field="body"; self.cursor=#e.body; return end
        v="\n"
    end
    local t=e and e[self.field] or self.query or ""
    local pos=e and self.cursor or #t
    local left=id=="search_bksp" and previous(t,pos) or pos
    v=v or ""
    t=t:sub(1,left)..v..t:sub(pos+1)
    if e then e[self.field],self.cursor=t,left+#v
    else self.query,s.ext_lib_pg=t,1 end
end

-- Bind only this frame's private controls. Other actions stay with the host.
function S:bind(s)
    for _,r in ipairs(self.ui.hits) do
        local id,v=r[5],r[6]
        if id=="ext_note_filter" then r.before=function() self.noteStart=0 end
        elseif id=="ext_go" and v~="library-search" then
            r.before=function() s.ext_lib_search_open=false end
        elseif id=="ext_new_note" then r.tap=function() self:open_note(s,v) end
        elseif id=="ext_note_sheet" then
            r.tap=function()
                for _,n in ipairs(s.ext_notes) do
                    if n.id==v then self:open_note(s,n.kind,n); return end
                end
            end
        elseif id=="ext_lib_search" or id=="ext_go" and v=="library-search" then
            r.tap=function()
                if id=="ext_go" then s.ext_page="library" end
                s.ext_lib_search_open=id=="ext_go" or not s.ext_lib_search_open
                self.query,s.ext_toast,s.ext_lib_pg="","",1
                self.hideKeys,self.kb_num,self.kb_shift=false,false,false
            end
        elseif id=="edit_back" or id=="sketch_back" then
            r.tap=function() self.edit,self.board=nil,nil end
        elseif id=="edit_save" or id=="sketch_save" or id=="edit_delete" then
            r.tap=function() self:finish(s,id=="edit_delete") end
        elseif id=="edit_title" then
            r.tap=function() self.field="t"; self.cursor=#self.edit.t end
        elseif id=="search_key" or id=="search_bksp" or id=="kb_shift" or id=="kb_num" or id=="search_go" then
            r.tap=function() self:key(s,id,v) end
        end
    end
end

function S:render(s)
    self.ui.hits = {}
    self.fb:rect(0, 0, 1072, 1448, 255)
    if self.loaded~=s then self:load_notes(s) end
    if self.edit then
        if self.board then self.board:render(self.fb,self.font,self.ui,self.edit)
        else self:editor(s) end
        self:bind(s)
        return
    end
    self:status_bar(s)
    local p = s.ext_page or "home"
    if p == "home" then self:page_home(s)
    elseif p == "library" or p == "local" then self:page_library(s)
    elseif p == "blog" then self:page_blog(s)
    elseif p == "notes" then self:page_notes(s)
    elseif p == "sync" then self:page_sync(s)
    elseif p == "files" then self:page_files(s)
    elseif p == "tools" then self:page_tools(s)
    else self:page_home(s) end
    if (p=="library" or p=="local") and s.ext_lib_search_open and not self.hideKeys then
        self.ui:keyboard(self)
    else
        self:bottom_nav(s)
    end
    if s.ext_toast and #s.ext_toast > 0 and not s.ext_lib_search_open then
        self.fb:rect(48, 1218, 976, 76, 40)
        self.ui:center(48, 1266, 976, s.ext_toast, 26, 255)
    end
    if s.ext_sheet then self:sheet(s) end
    self:bind(s)
end

return S
