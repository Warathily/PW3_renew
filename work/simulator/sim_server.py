#!/usr/bin/env python3
"""
PW3 OS 实时桌面模拟器 (VS Code Simple Browser / 浏览器 1:1 像素预览与交互测试)
- 直接运行 work/client/pw3reader/src/ 下的真实 LuaJIT 2.1 UI/排版/存储代码
- 1072x1448 8-bit 灰度帧缓冲 -> PNG 实时预览
- 支持鼠标点击、拖拽滑动、热区线框调试 (Hitbox Overlay)、电源键休眠/唤醒、断网/409冲突模拟、代码热重载
"""
import ctypes
import io
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
CLIENT_SRC = ROOT / "work" / "client" / "pw3reader" / "src"
TOOLS_DIR = ROOT / "work" / "client" / ".tools"
SIM_DIR = Path(__file__).resolve().parent

sys.path.insert(0, str(TOOLS_DIR))
from lupa.luajit21 import LuaRuntime  # noqa: E402
from PIL import Image, ImageFont  # noqa: E402

W, H = 1072, 1448


def find_cn_font():
    candidates = [
        r"G:\字体_落霞孤鹜\LxgwWenKai-main\fonts\TTF\LXGWWenKai-Medium.ttf",
        r"C:\Windows\Fonts\simsun.ttc",
        r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
        str(ROOT / "PW3_USB_20261218_232637" / "files" / "koreader" / "fonts" / "noto" / "NotoSansCJKsc-Regular.otf"),
    ]
    for p in candidates:
        if os.path.exists(p):
            return p
    raise RuntimeError("No Chinese font found for simulator")


class PillFontAdapter:
    """Drop-in replacement for font.lua on Windows using Pillow ImageFont."""

    def __init__(self, font_path):
        self.font_path = font_path
        self.fonts = {}
        self.glyph_cache = {}

    def _font(self, size):
        s = int(size)
        if s not in self.fonts:
            self.fonts[s] = ImageFont.truetype(self.font_path, s)
        return self.fonts[s]

    def _glyph(self, cp, size):
        key = (int(cp), int(size))
        g = self.glyph_cache.get(key)
        if g is not None:
            return g
        ch = chr(int(cp))
        f = self._font(size)
        try:
            adv = int(round(f.getlength(ch)))
        except Exception:
            adv = int(size)
        bbox = f.getbbox(ch)
        if not bbox:
            g = (adv, 0, 0, 0, 0, b"")
            self.glyph_cache[key] = g
            return g
        x0, y0, x1, y1 = bbox
        gw, gh = max(1, x1 - x0), max(1, y1 - y0)
        img = Image.new("L", (gw, gh), 0)
        from PIL import ImageDraw
        ImageDraw.Draw(img).text((-x0, -y0), ch, fill=255, font=f)
        # Estimate ascent offset relative to baseline (~0.82 * size)
        ascent = int(round(size * 0.82))
        g = (adv, x0, ascent - y0, gw, gh, img.tobytes())
        if len(self.glyph_cache) > 4096:
            self.glyph_cache.clear()
        self.glyph_cache[key] = g
        return g

    def width(self, cp, size):
        return self._glyph(cp, size)[0]


class PW3Simulator:
    def __init__(self):
        self.lock = threading.RLock()
        self.font_path = find_cn_font()
        self.font_adapter = PillFontAdapter(self.font_path)
        self.last_mtime = self._scan_mtime()
        self.boot_sim()

    def _scan_mtime(self):
        m = 0.0
        for p in CLIENT_SRC.glob("*.lua"):
            try:
                m = max(m, p.stat().st_mtime)
            except OSError:
                pass
        return m

    def boot_sim(self):
        with self.lock:
            os.chdir(str(CLIENT_SRC))
            self.lua = LuaRuntime(unpack_returned_tuples=True)
            self.lua.execute('package.path = "./?.lua;;"')
            self._init_lua_state()
            self._render_frame()

    def _init_lua_state(self):
        # Provide Python-backed glyph drawer to Lua so ui.lua renders 1:1 into fb.buf
        adapter = self.font_adapter

        def py_glyph(cp, size):
            return adapter._glyph(cp, size)

        self.lua.globals()._py_glyph = py_glyph
        self.lua.globals()._sim_root = str(ROOT).replace("\\", "/")
        self.lua.execute(r'''
local ffi = require("ffi")
local T = require("text")
local FB = require("fb")
local U = require("ui")
local Shell = require("shell")
local Pager = require("pager")

-- Font adapter matching font.lua API
local Font = {}
Font.__index = Font
function Font.new() return setmetatable({}, Font) end
function Font:width(cp, size)
    local adv = _py_glyph(cp, size)
    return adv
end
function Font:draw(fb, x, y, text, size, max_w, color)
    local i, cx, lim = 1, x, x + (max_w or 1072)
    color = color or 0
    while i <= #text do
        local cp, j = T.next(text, i)
        local adv, left, top, gw, gh, data = _py_glyph(cp, size)
        if cx + adv > lim then break end
        if gw > 0 and gh > 0 then
            local buf = ffi.cast("const uint8_t*", data)
            fb:blit(cx + left, y - top, gw, gh, buf, gw, color)
        end
        cx = cx + adv
        i = j
    end
end

_SIM = {}
_SIM.fb = FB.new("off")
_SIM.font = Font.new()
_SIM.config = {
    base_url = "https://192.168.1.11:8443",
    font_size = 38,
    line_spacing = 2,
    margin = 2,
    gc16_every = 8,
    shelf_view = "grid",
    tz_offset_min = 480,
    time = function(self, ts, fmt)
        return os.date("!" .. (fmt or "%H:%M"), (ts or os.time()) + (self.tz_offset_min or 480) * 60)
    end,
    line_height = function(self)
        local extra = ({10, 18, 28})[self.line_spacing or 2] or 18
        return self.font_size + extra
    end,
    pad = function(self)
        return ({36, 56, 80})[self.margin or 2] or 56
    end,
}
_SIM.ui = U.new(_SIM.fb, _SIM.font, _SIM.config)
_SIM.shell = Shell.new(_SIM.fb, _SIM.font, _SIM.config, _SIM.ui)

-- Sample cloud & local books for interactive preview
local sample_paras_1 = {
    "欢迎来到 Kindle PW3 自研轻量水墨屏操作系统（PW3 OS）实时模拟器！",
    "你现在在 VS Code 或浏览器中看到的，是与 Kindle PW3 真机 100% 同源的 LuaJIT 2.1 渲染画面（1072 × 1448 像素，8-bit 灰度帧缓冲）。",
    "点击页面右侧 28% 或向左滑动可翻到下一页，点击左侧 28% 或向右滑动可回到上一页，点击屏幕中央 44% 可呼出上下阅读工具栏。",
    "点击顶部状态栏任意位置或向下滑动，可以呼出下拉控制中心，调节 0–24 级前光亮度、一键全刷、同步、休眠或切回原生 Kindle 系统。",
    "你还可以点击右侧调试栏的「显示触控热区」，一眼看清当前界面上每一个可点击控件的精确边界和事件 ID，方便我们一起把 UI 和 UX 打磨到像文石/掌阅/Kindle 一样顺手！",
    "本系统采用双向 TLS（mTLS）与局域网私有网站同步：手机投送文章，Kindle 离线阅读并按段落锚点保存进度，重连后自动同步，遇到离线冲突时保留双位置供你选择。",
}
local sample_paras_2 = {
    "前言",
    "一位真正的作家永远只为内心写作，只有内心才会真实地告诉他，他的自私、他的高尚是多么突出。内心让他真实地了解自己，一旦了解了自己也就了解了世界。",
    "第一章 神职者",
    "好的电子书系统应当像一张安静的白纸：当你想找书、调灯、传书时，每个按钮的边界清晰明了、一眼可知可点；当你真正开始阅读时，一切控件退场，只留下锐利的文字与恰到好处的留白。",
    "在 300 PPI 的 6 英寸墨水屏上，1 毫米约等于 11.8 个像素。这意味着按钮高度至少要达到 88 至 110 像素，手指点击才会从容不迫。",
    "第二章 殉教者",
    "悠子老师下落不明。难以相信不过几个月前我们还在每天见面。老师没有把夺去宝贝女儿的两个少年交由法律制裁而自己动手，然后就从我们面前消失了。",
    "没有彩色提示和鼠标悬停态，所以我们用实线边框、反白选中态和明确的图标+中文标签，彻底消除「不知道点哪里」的困惑。",
    "第三章 慈爱者",
    "离线阅读与跨端同步结合：手机投送文章，Kindle 离线翻页并按位置保存进度，重新联网自动增量同步，出现冲突时保留双位置供用户选择。",
    "第四章 求道者",
    "点击目录里的任意章节或输入纯数字位置号跳转后，页面底部会出现「返回到位置 XXXX」和「留在此处」，随时一键回到刚才读的地方。",
}

_SIM.books = {
    {
        id = 1, kind = "cloud", title = "Kindle PW3 自研轻量桌面联调首篇", author = "手机私有网站",
        content_version = "ad80d54a-cba7-4e23-b676-00f68069ab16", cached = true, has_image = 0, progress = 35, unread = false,
        paragraphs = sample_paras_1,
        readers = {{ device = "pw3", status = "ok", progress_version = 2, current = { paragraph_index = 0, char_offset = 0 } }},
    },
    {
        id = 2, kind = "cloud", title = "水墨屏 UI/UX 与 HUD 设计原则", author = "产品设计蓝图",
        content_version = "bd91e65b-dca8-4f34-a787-11a79170bc27", cached = true, has_image = 0, progress = 0, unread = true,
        paragraphs = sample_paras_2,
        readers = {{ device = "pw3", status = "ok", progress_version = 0, current = { paragraph_index = 0, char_offset = 0 } }},
    },
    {
        id = 3, kind = "local", path = "/mnt/us/documents/三体全集.txt", title = "三体全集", author = "本地 TXT",
        size = 2480120, progress = 18, unread = false, paragraphs = sample_paras_2,
    },
    {
        id = 4, kind = "local", path = "/mnt/us/documents/人类简史.txt", title = "人类简史", author = "本地 TXT",
        size = 842100, progress = 0, unread = true, paragraphs = sample_paras_1,
    },
}

_SIM.db = {
    books = _SIM.books,
    locals = {
        ["/mnt/us/documents/三体全集.txt"] = { percent = 18, pos = { paragraph_index = 1, char_offset = 0 } },
        ["/mnt/us/documents/人类简史.txt"] = { percent = 0, pos = { paragraph_index = 0, char_offset = 0 } },
    },
    files = { ["1-ad80d54a-cba7-4e23-b676-00f68069ab16.txt"] = true, ["2-bd91e65b-dca8-4f34-a787-11a79170bc27.txt"] = true },
    last = os.time(),
    state = function(self, b)
        return {
            percent = b.progress or 0,
            pos = { paragraph_index = 0, char_offset = 0 },
            conflict = _SIM.state.conflict and b.id == 1 or nil,
            pending = _SIM.state.pending > 0 and b.id == 1 or nil,
        }
    end,
    usage = function(self) return _SIM.state.cache_bytes end,
}

_SIM.state = {
    view = "main",       -- main | reader | sleep
    tab = 1,             -- 1=书架 2=本地书库 3=传书同步 4=设置
    filter = 1,          -- 1=全部 2=未读 3=已读
    group = 1,
    panel = false,
    menu = false,
    modal = nil,
    conflict = nil,
    light = 10,
    online = true,
    battery = "92%",
    level = 92,
    boot_os = true,
    status = "已同步 · 刚刚",
    pending = 0,
    cache_bytes = 1280 * 1024,
    free_bytes = 2053 * 1024 * 1024,
    book = nil,
    pages = nil,
    page = 1,
    footer_mode = 0,     -- 0=空白(默认) 1=本章还剩 2=全书还剩 3=位置#XXX
    subpanel = nil,      -- nil | "aa" | "toc" | "loc_input" | "search" | "more"
    bookmarked = false,
    search_history = {"laos", "Kindle"},
    search_query = "",
    search_results = nil,
    ps = {
        wifi = true, airplane = false, invert = false, eco = false,
        light_pct = 45, refresh = "均衡", autoSync = false, wifiOnly = true,
        systemFontSize = "标准", sysTheme = "纸白", bottomGesture = true,
        edgeBack = false, readingSize = "标准", lineSpacing = "标准",
        pageTurn = "点击与滑动", sleep = "10 分钟", shutdown = "关闭",
        lock = false, diagnostics = false, developer = false,
    },
    settings_page = "",
    settings_scroll = 0,
    settings_max_scroll = 0,
    settings_return_view = "main",
    settings_notice = "",
    quick_notice = "",
    -- External Shell Prototype State (matches PW3_External_UI_Prototype.html)
    ext_page = "home",
    ext_lib_filter = "全部",
    ext_lib_source = "全部来源",
    ext_lib_sort = "最近阅读",
    ext_lib_view = "grid",
    ext_lib_pg = 1,
    ext_blog_filter = "全部",
    ext_note_filter = "全部",
    ext_folder = "根目录",
    ext_synced = false,
    ext_toast = "",
    ext_sheet = nil,
    ext_books = {
        { id = 1, t = "三体", a = "刘慈欣", p = 35, format = "EPUB", local_file = true, style = 0, paragraphs = sample_paras_2 },
        { id = 2, t = "人类简史", a = "尤瓦尔·赫拉利", p = 18, format = "EPUB", local_file = true, style = 1, paragraphs = sample_paras_1 },
        { id = 3, t = "局外人", a = "阿尔贝·加缪", p = 0, format = "TXT", local_file = true, style = 2, paragraphs = sample_paras_2 },
        { id = 4, t = "献给阿尔吉侬的花束", a = "丹尼尔·凯斯", p = 0, format = "EPUB", local_file = false, style = 3, paragraphs = sample_paras_1 },
        { id = 5, t = "禅与摩托车维修艺术", a = "罗伯特·波西格", p = 100, format = "EPUB", local_file = true, style = 4, paragraphs = sample_paras_2 },
        { id = 6, t = "设计中的设计", a = "原研哉", p = 0, format = "PDF", local_file = false, style = 5, paragraphs = sample_paras_1 },
        { id = 7, t = "小王子", a = "圣埃克苏佩里", p = 0, format = "EPUB", local_file = true, style = 3, paragraphs = sample_paras_2 },
    },
    ext_articles = {
        { id = 1, t = "水墨屏 UI/UX 与 HUD 设计原则", tag = "设计", d = "2026.12.19", desc = "关于电子纸终端的视觉层级、触控区域和局部刷新策略。", cached = true, paragraphs = sample_paras_2 },
        { id = 2, t = "Kindle PW3 自研轻量桌面联调首篇", tag = "开发日志", d = "2026.12.18", desc = "记录从原厂阅读器到个人墨水屏终端的第一次联调。", cached = true, paragraphs = sample_paras_1 },
        { id = 3, t = "关于电影收藏与个人记录", tag = "随笔", d = "2026.12.12", desc = "把观看过的作品整理成可以反复回顾的个人档案。", cached = false, paragraphs = sample_paras_2 },
        { id = 4, t = "一个属于自己的数字空间", tag = "随笔", d = "2026.12.05", desc = "在不同设备之间建立低干扰的信息流。", cached = false, paragraphs = sample_paras_1 },
    },
    ext_notes = {
        { id = 1, t = "墨水屏设计随记", body = "避免过多灰色层级；列表优先分页。", kind = "笔记", date = "今天" },
        { id = 2, t = "个人博客接口规划", body = "书籍、文章、草稿分离；优先离线缓存。", kind = "草稿", date = "昨天" },
        { id = 3, t = "首页布局草图", body = "继续阅读 / 最近内容 / 快速访问", kind = "画板", date = "12.18" },
    },
}

local function is_chapter_heading(line)
    local s = line:match("^%s*(.-)%s*$")
    if #s == 0 or #s > 72 then return false end
    if s:match("^前言") or s:match("^序言") or s:match("^序$") or s:match("^楔子") or s:match("^引子") or s:match("^尾声") or s:match("^后记") or s:match("^番外") then return true end
    if s:match("^第[%d一二三四五六七八九十百千万零两]+[章节回卷部篇]") then return true end
    if s:match("^[Cc][Hh][Aa][Pp][Tt][Ee][Rr]%s+%d+") then return true end
    if s:match("^[一二三四五六七八九十]+$") then return true end
    return false
end

local function make_pager(book)
    local pad = _SIM.config:pad()
    local w = 1072 - pad * 2
    local lh = _SIM.config:line_height()
    local max_lines = math.max(1, math.floor((1448 - 110 - 90) / lh))
    local pages = {}
    local page_meta = {}
    local chapters = {}
    local cur = {}
    local cur_byte = 1
    local page_start_byte = 1
    for _, para in ipairs(book.paragraphs or {}) do
        if is_chapter_heading(para) then
            local pno = #pages + 1
            local cloc = 1 + math.floor(math.max(0, cur_byte - 1) / 128)
            chapters[#chapters + 1] = { title = para:match("^%s*(.-)%s*$"), page = pno, loc = cloc }
        end
        local s = para
        while #s > 0 do
            local j = T.line(s, 1, 0, _SIM.font, _SIM.config.font_size, w)
            if j <= 1 then j = 2 end
            local chunk = s:sub(1, j - 1)
            cur[#cur + 1] = chunk
            cur_byte = cur_byte + #chunk
            s = s:sub(j)
            if #cur >= max_lines then
                pages[#pages + 1] = cur
                page_meta[#page_meta + 1] = { byte = page_start_byte }
                cur = {}
                page_start_byte = cur_byte
            end
        end
        if #cur > 0 and #cur < max_lines then cur[#cur + 1] = "" end
    end
    if #cur > 0 or #pages == 0 then
        pages[#pages + 1] = cur
        page_meta[#page_meta + 1] = { byte = page_start_byte }
    end
    return {
        margin = pad, width = w, step = lh, total = #pages, pages = page_meta, chapters = chapters,
        layout = function(_, n) return pages[n] or {} end,
    }
end

local function cur_loc(p, page)
    local pos = p and p.pages and p.pages[page]
    if pos and pos.byte then return 1 + math.floor(math.max(0, pos.byte - 1) / 128) end
    return 1
end

local function do_jump(s, target_page)
    local p = s.pages
    if not p then return end
    local old_page = s.page
    local old_loc = cur_loc(p, old_page)
    local np = target_page < 0 and p.total or math.max(1, math.min(p.total, target_page))
    s.page = np
    s.jump_back = { page = old_page, loc = old_loc }
    s.menu = false
    s.subpanel = nil
    s.bm_open = false
end

local function filtered_books()
    local out = {}
    for _, b in ipairs(_SIM.books) do
        local keep = true
        if _SIM.state.filter == 2 then keep = (b.progress or 0) == 0
        elseif _SIM.state.filter == 3 then keep = (b.progress or 0) > 0 end
        if keep then out[#out + 1] = b end
    end
    return out
end

local function local_books()
    local out = {}
    for _, b in ipairs(_SIM.books) do
        if b.path then out[#out + 1] = b end
    end
    return out
end

function _SIM.render()
    local s = _SIM.state
    local fb = _SIM.fb
    local ui = _SIM.ui
    fb:rect(0, 0, 1072, 1448, 255)
    ui.hits = {}

    if s.view == "sleep" then
        ui:lock(s.book and s.book.title or "PW3 OS · 墨屿阅读")
    elseif s.view == "reader" and s.book then
        local p = s.pages or make_pager(s.book)
        s.pages = p
        s.chapters = p.chapters or {}
        s.page = math.max(1, math.min(s.page, p.total))
        -- Resolve current chapter title for HUD
        s.chapter = "正文"
        s.cur_chapter_idx = nil
        for ci, ch in ipairs(s.chapters) do
            if ch.page <= s.page then s.chapter = ch.title; s.cur_chapter_idx = ci end
        end
        local pct = math.floor(s.page * 100 / math.max(1, p.total))
        ui:reader(s, s.book, p, s.page, pct, s.menu, s.subpanel)
        if s.conflict then
            ui:modal("阅读进度冲突", {
                "云端位置：第 " .. (s.conflict.current.paragraph_index + 1) .. " 段",
                "本机位置：第 " .. (s.conflict.incoming.paragraph_index + 1) .. " 段",
                "点击「确认」保留本机，点击「取消」采用云端",
            }, "resolve_incoming")
        elseif s.panel then
            ui:panel(s)
        elseif not s.menu and not s.bm_open then
            -- Top menu zone strictly up to y=282 (above black divider); below -> 1/3 prev, 2/3 next
            ui:area(0, 0, 1072, 282, "toggle_menu", "顶部点击/下滑呼出菜单")
            ui:area(0, 282, 357, 1166, "turn", -1)
            ui:area(357, 282, 715, 1166, "turn", 1)
        end
    elseif s.view == "settings" then
        ui:settings(s, s.boot_os, true)
        if s.panel then ui:panel(s) end
    else
        _SIM.shell:render(s)
        if s.panel then ui:panel(s) end
    end
    if s.modal then
        ui:modal(s.modal.title, s.modal.lines, s.modal.confirm)
    end
    if s.ps and s.ps.invert then
        fb:invert(0, 0, 1072, 1448)
    end
end

function _SIM.get_hits()
    local out = {}
    for i, r in ipairs(_SIM.ui.hits) do
        local vstr = ""
        if type(r[6]) == "table" then vstr = r[6].title or tostring(r[6].id or "")
        elseif r[6] ~= nil then vstr = tostring(r[6]) end
        out[i] = { x = r[1], y = r[2], w = r[3], h = r[4], id = tostring(r[5]), v = vstr }
    end
    return out
end

function _SIM.tap(x, y)
    local s = _SIM.state
    if s.view == "sleep" then
        s.view = s.book and "reader" or "main"
        _SIM.render()
        return "wake"
    end
    local id, v, ratio = _SIM.ui:hit(x, y)
    if not id then
        if s.panel then s.panel = false; _SIM.render(); return "dismiss_panel" end
        if s.menu then s.menu = false; _SIM.render(); return "dismiss_menu" end
        return "miss"
    end
    if id == "ui_handled" then
        -- Already handled by self-contained UI/Shell tap handler
    elseif id == "panel" then s.panel = true; s.subpanel = nil; s.ext_sheet = nil; s.quick_notice = ""
    elseif id == "ext_go" then
        s.ext_toast = ""; s.ext_sheet = nil; s.panel = false; s.view = "main"
        s.ext_page = (v == "library-search") and "library" or tostring(v or "home")
        s.ext_lib_pg = 1; s.ext_folder = "根目录"
    elseif id == "ext_lib_filter" then s.ext_lib_filter = tostring(v); s.ext_lib_pg = 1
    elseif id == "ext_lib_source" then
        local nxt = ({ ["全部来源"] = "本地", ["本地"] = "云端", ["云端"] = "全部来源" })[s.ext_lib_source or "全部来源"] or "全部来源"
        s.ext_lib_source = nxt; s.ext_lib_pg = 1
    elseif id == "ext_lib_sort" then
        local nxt = ({ ["最近阅读"] = "书名", ["书名"] = "阅读进度", ["阅读进度"] = "最近阅读" })[s.ext_lib_sort or "最近阅读"] or "最近阅读"
        s.ext_lib_sort = nxt
    elseif id == "ext_lib_view" then s.ext_lib_view = (s.ext_lib_view == "grid") and "list" or "grid"; s.ext_lib_pg = 1
    elseif id == "ext_lib_pg" then s.ext_lib_pg = math.max(1, (s.ext_lib_pg or 1) + (tonumber(v) or 0))
    elseif id == "ext_lib_search" then s.ext_toast = "搜索框原型演示（按书名/作者过滤）"
    elseif id == "ext_lib_menu" then
        s.ext_sheet = {
            title = "书库管理",
            lines = { "选择常用书库快捷视图或传书入口：" },
            actions = {
                { label = "仅看本地书库", id = "ext_go", v = "local", primary = true, w = 280 },
                { label = "传书与同步", id = "ext_go", v = "sync", w = 260 },
            },
        }
    elseif id == "ext_blog_filter" then s.ext_blog_filter = tostring(v)
    elseif id == "ext_note_filter" then s.ext_note_filter = tostring(v)
    elseif id == "ext_note_kind" then s.ext_page = "notes"; s.ext_note_filter = tostring(v)
    elseif id == "ext_folder" then s.ext_folder = tostring(v or "根目录")
    elseif id == "ext_sync_now" then
        if not s.online then s.ext_toast = "离线状态，无法同步"
        else s.ext_synced = true; s.ext_toast = "已模拟完成同步" end
    elseif id == "ext_toggle_net" then
        s.online = not s.online; s.ps.wifi = s.online; s.ps.airplane = not s.online
        s.ext_toast = s.online and "已恢复模拟联网" or "已切换为模拟离线"
    elseif id == "ext_toast" then s.ext_toast = tostring(v or "")
    elseif id == "ext_sheet_close" then s.ext_sheet = nil
    elseif id == "ext_book_sheet" then
        local b = nil
        for _, it in ipairs(s.ext_books or {}) do if it.id == tonumber(v) then b = it; break end end
        if b then
            s.ext_sheet = {
                title = b.t,
                lines = {
                    (b.a or "") .. " · " .. (b.format or "TXT"),
                    b.local_file and "本地文件 · 离线可读" or "云端书籍 · 需要下载",
                    "当前阅读进度：" .. (b.p or 0) .. "%",
                },
                actions = {
                    { label = "打开阅读器", id = "ext_read", v = b.id, primary = true, w = 260 },
                    { label = b.local_file and (b.p == 100 and "标为未读" or "标为已读") or "下载到本地", id = b.local_file and "ext_book_mark" or "ext_book_dl", v = b.id, w = 260 },
                },
            }
        end
    elseif id == "ext_book_dl" then
        for _, it in ipairs(s.ext_books or {}) do if it.id == tonumber(v) then it.local_file = true; break end end
        s.ext_sheet = nil; s.ext_toast = "已模拟下载到本地"
    elseif id == "ext_book_mark" then
        for _, it in ipairs(s.ext_books or {}) do if it.id == tonumber(v) then it.p = (it.p == 100) and 0 or 100; break end end
        s.ext_sheet = nil; s.ext_toast = "阅读状态已更新"
    elseif id == "ext_read" then
        local b = nil
        for _, it in ipairs(s.ext_books or {}) do if it.id == tonumber(v) then b = it; break end end
        if b then
            s.book = { id = b.id, title = b.t, author = b.a, size = 128000, paragraphs = b.paragraphs or sample_paras_2 }
            s.pages = make_pager(s.book); s.page = 1; s.view = "reader"; s.menu = false; s.subpanel = nil; s.ext_sheet = nil; s.jump_back = nil
        end
    elseif id == "ext_article_sheet" then
        local a = nil
        for _, it in ipairs(s.ext_articles or {}) do if it.id == tonumber(v) then a = it; break end end
        if a then
            s.ext_sheet = {
                title = a.t,
                lines = { (a.d or "") .. " · " .. (a.tag or ""), a.desc or "", "使用设备原生阅读器展示正文。" },
                actions = {
                    { label = "进入阅读器", id = "ext_read_article", v = a.id, primary = true, w = 260 },
                    { label = a.cached and "已离线缓存" or "离线缓存", id = "ext_art_cache", v = a.id, w = 240 },
                },
            }
        end
    elseif id == "ext_art_cache" then
        for _, it in ipairs(s.ext_articles or {}) do if it.id == tonumber(v) then it.cached = true; break end end
        s.ext_sheet = nil; s.ext_toast = "文章已模拟缓存"
    elseif id == "ext_read_article" then
        local a = nil
        for _, it in ipairs(s.ext_articles or {}) do if it.id == tonumber(v) then a = it; break end end
        if a then
            s.book = { id = 100 + a.id, title = a.t, author = a.tag, size = 64000, paragraphs = a.paragraphs or sample_paras_1 }
            s.pages = make_pager(s.book); s.page = 1; s.view = "reader"; s.menu = false; s.subpanel = nil; s.ext_sheet = nil; s.jump_back = nil
        end
    elseif id == "ext_new_note" then
        s.ext_sheet = {
            title = "新建" .. tostring(v or "笔记"),
            lines = { "原型演示：此处可创建新的" .. tostring(v or "笔记") .. "并保存在本地私人数据区。", "私人记录不会自动发布到博客。" },
            actions = {
                { label = "保存示例", id = "ext_save_demo_note", v = tostring(v or "笔记"), primary = true, w = 240 },
                { label = "取消", id = "ext_sheet_close", w = 200 },
            },
        }
    elseif id == "ext_save_demo_note" then
        local k = tostring(v or "笔记")
        table.insert(s.ext_notes, 1, { id = #s.ext_notes + 1, t = "新" .. k .. " " .. _SIM.config:time(), body = "演示会话保存的本地记录。", kind = k, date = "刚刚" })
        s.ext_sheet = nil; s.ext_page = "notes"; s.ext_note_filter = k; s.ext_toast = "已保存至当前演示会话"
    elseif id == "ext_note_sheet" then
        local n = nil
        for _, it in ipairs(s.ext_notes or {}) do if it.id == tonumber(v) then n = it; break end end
        if n then
            s.ext_sheet = {
                title = n.t,
                lines = { (n.kind or "笔记") .. " · " .. (n.date or ""), n.body or "" },
                actions = { { label = "关闭", id = "ext_sheet_close", primary = true, w = 220 } },
            }
        end
    elseif id == "sub_clear" then s.subpanel = nil
    elseif id == "ps_toggle" and v then
        s.ps[v] = not s.ps[v]
        if v == "airplane" and s.ps.airplane then s.ps.wifi = false end
        if v == "wifi" and s.ps.wifi then s.ps.airplane = false end
        s.online = s.ps.wifi and not s.ps.airplane
    elseif id == "ps_set" and type(v) == "table" then
        s.ps[v.k] = v.v
        if v.k == "airplane" and v.v then s.ps.wifi = false end
        if v.k == "wifi" and v.v then s.ps.airplane = false end
        s.online = s.ps.wifi and not s.ps.airplane
    elseif id == "ps_light_step" then
        s.ps.light_pct = math.max(0, math.min(100, (s.ps.light_pct or 45) + (tonumber(v) or 0)))
        s.light = math.floor(s.ps.light_pct * 24 / 100 + 0.5)
    elseif id == "ps_light_bar" then
        local pct = math.floor((ratio or 0) * 20 + 0.5) * 5
        s.ps.light_pct = math.max(0, math.min(100, pct))
        s.light = math.floor(s.ps.light_pct * 24 / 100 + 0.5)
    elseif id == "ps_mode" then s.ps.refresh = tostring(v)
    elseif id == "ps_full_refresh" then s.quick_notice = "已触发全屏刷新演示，未操作实际设备。"
    elseif id == "ps_sync_manage" then
        if s.view ~= "settings" then s.settings_return_view = s.view end
        s.panel = false; s.menu = false; s.subpanel = nil; s.view = "settings"; s.settings_page = "同步与云服务"; s.settings_notice = ""
    elseif id == "ps_nav" then s.settings_page = tostring(v or ""); s.settings_notice = ""
    elseif id == "ps_select" and type(v) == "table" then
        local cur = s.ps[v.k] or v.opts[1]
        local nxt = v.opts[1]
        for i, opt in ipairs(v.opts) do if opt == cur then nxt = v.opts[(i % #v.opts) + 1]; break end end
        s.ps[v.k] = nxt
    elseif id == "ps_action" then
        s.settings_notice = (v == "立即全刷") and "已触发全屏刷新演示，未操作实际设备。" or (tostring(v) .. "：此功能需要在实际系统中实现，当前仅为交互演示。")
    elseif id == "airplane" then s.online = not s.online; s.ps.airplane = not s.online; s.ps.wifi = s.online
    elseif id == "open_settings" then
        if s.view ~= "settings" then s.settings_return_view = s.view end
        s.panel = false; s.menu = false; s.subpanel = nil; s.view = "settings"; s.settings_page = ""; s.settings_notice = ""
    elseif id == "close_settings" then
        s.view = (s.settings_return_view == "reader" and s.book) and "reader" or "main"
        s.menu = false; s.subpanel = nil; s.panel = false
    elseif id == "dismiss" then
        if s.conflict then s.conflict = nil; s.status = "已采用云端进度" end
        s.panel = false; s.modal = nil; if s.view ~= "reader" then s.menu = false end
    elseif id == "tab" then s.tab = tonumber(v) or 1; s.group = 1; s.panel = false
    elseif id == "filter" then s.filter = tonumber(v) or 1; s.group = 1
    elseif id == "group" then s.group = math.max(1, s.group + (tonumber(v) or 0))
    elseif id == "view" then _SIM.config.shelf_view = (_SIM.config.shelf_view == "grid") and "list" or "grid"
    elseif id == "light" then s.light = math.max(0, math.min(24, s.light + (tonumber(v) or 0)))
    elseif id == "preset" then s.light = math.max(0, math.min(24, tonumber(v) or 0))
    elseif id == "level" then s.light = math.max(0, math.min(24, math.floor((ratio or 0) * 24 + 0.5)))
    elseif id == "sleep" then s.panel = false; s.view = "sleep"
    elseif id == "sync" then s.status = s.online and ("已同步 · " .. _SIM.config:time()) or "离线 · 无法连接"
    elseif id == "refresh" then s.panel = false; s.status = "已完成全刷清残影"
    elseif id == "ask" then
        s.modal = (v == 43) and { title = "确认重启设备？", lines = {"将执行 sync && reboot"}, confirm = 43 }
            or { title = "切换到原生 Kindle 系统？", lines = {"将恢复原厂 framework 与原生主页"}, confirm = 42 }
    elseif id == "info" then
        s.modal = { title = "系统信息", lines = {"固件：Kindle 5.16.2.1.1 (PW3)", "内存：5.9 MiB / 406 MiB 可用", "局域网 IP：192.168.1.41"}, confirm = nil }
    elseif id == "confirm" then
        if v == "resolve_incoming" then s.conflict = nil; s.status = "冲突已解决：保留本机位置"
        else s.modal = nil; s.panel = false; s.status = "模拟器已拦截系统指令: " .. tostring(v) end
    elseif id == "boot" then s.boot_os = not s.boot_os
    elseif id == "font_size" then _SIM.config.font_size = tonumber(v) or 38; if s.book then s.pages = make_pager(s.book) end
    elseif id == "line_spacing" then _SIM.config.line_spacing = tonumber(v) or 2; if s.book then s.pages = make_pager(s.book) end
    elseif id == "margin" then _SIM.config.margin = tonumber(v) or 2; if s.book then s.pages = make_pager(s.book) end
    elseif id == "gc16_every" then _SIM.config.gc16_every = tonumber(v) or 8
    elseif id == "size" then
        local sizes = {32, 38, 46}
        local idx = 2
        for i, sz in ipairs(sizes) do if sz == _SIM.config.font_size then idx = i end end
        _SIM.config.font_size = sizes[math.max(1, math.min(3, idx + (tonumber(v) or 0)))]
        if s.book then s.pages = make_pager(s.book) end
    elseif id == "cycle" then
        _SIM.config.line_spacing = (_SIM.config.line_spacing % 3) + 1
        if s.book then s.pages = make_pager(s.book) end
    elseif id == "toc_tab" then s.toc_tab = tonumber(v) or 1
    elseif id == "goto_start" then do_jump(s, 1)
    elseif id == "goto_chapter" and type(v) == "table" then do_jump(s, v.page or 1)
    elseif id == "open_loc_input" then s.subpanel = "loc_input"; s.loc_input = ""
    elseif id == "loc_cancel" then s.subpanel = "toc"; s.loc_input = ""
    elseif id == "loc_key" then
        -- Strictly digits 0-9 only, no # or symbols allowed
        local ch = tostring(v or "")
        if ch:match("^%d$") and #(s.loc_input or "") < 7 then s.loc_input = (s.loc_input or "") .. ch end
    elseif id == "loc_bksp" then
        local cur = s.loc_input or ""
        if #cur > 0 then s.loc_input = cur:sub(1, #cur - 1) end
    elseif id == "loc_go" then
        local target_loc = tonumber(s.loc_input)
        if target_loc and s.pages and s.pages.pages then
            local target_page = 1
            for pi = 1, #s.pages.pages do
                if cur_loc(s.pages, pi) <= target_loc then target_page = pi else break end
            end
            s.loc_input = ""
            do_jump(s, target_page)
        end
    elseif id == "jump_return" then
        if s.jump_back then s.page = s.jump_back.page; s.jump_back = nil end
    elseif id == "jump_stay" then s.jump_back = nil
    elseif id == "open" and type(v) == "table" then
        s.book = v; s.pages = make_pager(v); s.page = 1; s.view = "reader"; s.menu = false; s.panel = false; s.subpanel = nil; s.jump_back = nil
    elseif id == "footer_cycle" then s.footer_mode = ((s.footer_mode or 0) + 1) % 4
    elseif id == "sub" then
        if v == "note" then s.subpanel = "toc"; s.toc_tab = 2
        elseif v == "toc" then s.subpanel = "toc"; s.toc_tab = 1
        elseif v == "search" then s.subpanel = "search"; s.search_query = ""; s.search_results = nil
        elseif v == "pageflip" then s.subpanel = "pageflip"; s.pf_page = s.page
        else s.subpanel = (s.subpanel == v) and nil or v end
        s.aa_manage = false
    elseif id == "pf_close" then s.subpanel = nil; s.menu = false; s.pf_page = nil
    elseif id == "pf_turn" then
        local tot = s.pages and s.pages.total or 1
        s.pf_page = math.max(1, math.min(tot, (s.pf_page or s.page) + (tonumber(v) or 0)))
    elseif id == "pf_seek" then
        local tot = s.pages and s.pages.total or 1
        s.pf_page = math.max(1, math.min(tot, 1 + math.floor((ratio or 0) * (tot - 1) + 0.5)))
    elseif id == "pf_chap" then
        local curp = s.pf_page or s.page
        local chs = s.chapters or {}
        if tonumber(v) < 0 then
            local target = 1
            for _, ch in ipairs(chs) do if ch.page < curp then target = ch.page end end
            s.pf_page = target
        else
            local target = s.pages and s.pages.total or curp
            for _, ch in ipairs(chs) do if ch.page > curp then target = ch.page; break end end
            s.pf_page = target
        end
    elseif id == "pf_back" then s.pf_page = s.page
    elseif id == "pf_commit" then
        local target = s.pf_page or s.page
        s.pf_page = nil
        if target ~= s.page then do_jump(s, target) else s.subpanel = nil; s.menu = false end
    elseif id == "search_key" then
        if #(s.search_query or "") < 40 then s.search_query = (s.search_query or "") .. tostring(v or "") end
        s.search_results = nil
    elseif id == "search_bksp" then
        local q = s.search_query or ""
        if #q > 0 then s.search_query = q:sub(1, #q - 1) end
        s.search_results = nil
    elseif id == "kb_shift" then s.kb_shift = not s.kb_shift
    elseif id == "kb_num" then s.kb_num = not s.kb_num
    elseif id == "search_clear_hist" then s.search_history = {}
    elseif id == "search_back" then s.search_results = nil
    elseif id == "search_pick_hist" or id == "search_go" then
        local q = (id == "search_pick_hist") and tostring(v or "") or (s.search_query or "")
        q = q:match("^%s*(.-)%s*$")
        if #q > 0 then
            s.search_query = q
            -- Save to recent history (dedup)
            s.search_history = s.search_history or {}
            for i = #s.search_history, 1, -1 do if s.search_history[i] == q then table.remove(s.search_history, i) end end
            table.insert(s.search_history, 1, q)
            -- Full-text search across book pages (case-insensitive)
            local ql = q:lower()
            local res = {}
            if s.pages then
                for pi = 1, s.pages.total do
                    local lines = s.pages.layout(s.pages, pi)
                    for _, ln in ipairs(lines) do
                        if ln:lower():find(ql, 1, true) then
                            res[#res + 1] = { page = pi, loc = cur_loc(s.pages, pi), chapter = s.chapter or "正文", snippet = ln }
                            break
                        end
                    end
                end
            end
            s.search_results = res
        end
    elseif id == "aa_tab" then s.aa_tab = tonumber(v) or 1; s.aa_manage = false
    elseif id == "aa_manage" then s.aa_manage = (v == true)
    elseif id == "theme" then
        s.theme = v
        if v == "compact" then _SIM.config.font_size = 31; _SIM.config.line_spacing = 1; _SIM.config.margin = 1
        elseif v == "standard" then _SIM.config.font_size = 38; _SIM.config.line_spacing = 2; _SIM.config.margin = 2
        elseif v == "large" then _SIM.config.font_size = 50; _SIM.config.line_spacing = 3; _SIM.config.margin = 2 end
        if s.book then s.pages = make_pager(s.book) end
    elseif id == "theme_vis" then
        s.hidden_themes = s.hidden_themes or {}
        s.hidden_themes[v] = not s.hidden_themes[v]
    elseif id == "save_theme" then s.theme = "custom"; s.status = "已保存为自定义主题"
    elseif id == "font_family" then _SIM.config.font_family = tonumber(v) or 3
    elseif id == "size_set" then _SIM.config.font_size = tonumber(v) or 38; s.theme = "custom"; if s.book then s.pages = make_pager(s.book) end
    elseif id == "size_step" then
        local steps = {22,25,28,31,34,38,42,46,50,54,58,64,70,76}
        local best, bd = 6, 999
        for i, sv in ipairs(steps) do if math.abs(sv - _SIM.config.font_size) < bd then best, bd = i, math.abs(sv - _SIM.config.font_size) end end
        _SIM.config.font_size = steps[math.max(1, math.min(14, best + (tonumber(v) or 0)))]
        s.theme = "custom"
        if s.book then s.pages = make_pager(s.book) end
    elseif id == "show_clock" then _SIM.config.show_clock = not _SIM.config.show_clock
    elseif id == "gc16_cycle" then
        local nxt = ({[6]=10,[10]=15,[15]=0,[0]=6})[_SIM.config.gc16_every or 8] or 6
        _SIM.config.gc16_every = nxt
    elseif id == "night_mode" then s.night_mode = not s.night_mode
    elseif id == "aa_more_page" then s.aa_more_page = tonumber(v) or 1
    elseif id == "more_toggle" and v then s[v] = (s[v] == nil) and (v == "pinyin") or not s[v]
    elseif id == "word_wise" then s.word_wise = not s.word_wise
    elseif id == "bookmark" or id == "bm_open" then
        s.menu = false; s.subpanel = nil; s.bm_open = true; s.bm_selected = nil
        for i, bm in ipairs(s.bookmarks or {}) do if bm.page == s.page then s.bm_selected = i; break end end
    elseif id == "bm_close" then s.bm_open = false; s.bm_selected = nil
    elseif id == "bm_add" then
        s.bookmarks = s.bookmarks or {}
        local l = cur_loc(s.pages, s.page)
        s.bookmarks[#s.bookmarks + 1] = { page = s.page, loc = l, chapter = s.chapter or "正文" }
        -- First-time add: close popover immediately, show solid corner ribbon; preview opens on next tap
        s.bm_open = false; s.bm_selected = nil
    elseif id == "bm_select" then s.bm_selected = tonumber(v)
    elseif id == "bm_del" then
        local idx = tonumber(v)
        if s.bookmarks and idx and s.bookmarks[idx] then
            table.remove(s.bookmarks, idx)
            s.bm_selected = nil
        end
    elseif id == "close_menu" then s.menu = false; s.subpanel = nil; s.aa_manage = false; s.bm_open = false
    elseif id == "home" or id == "exit" then s.view = "main"; s.menu = false; s.subpanel = nil; s.aa_manage = false
    elseif id == "turn" then s.page = math.max(1, math.min(s.pages and s.pages.total or 1, s.page + (tonumber(v) or 0)))
    elseif id == "start" then s.page = 1
    elseif id == "toggle_menu" then s.menu = not s.menu; s.subpanel = nil; s.aa_manage = false
    elseif id == "jump" then s.page = math.max(1, math.min(s.pages and s.pages.total or 1, math.floor((ratio or 0) * (s.pages and s.pages.total or 1) + 0.5)))
    elseif id == "clear" then s.cache_bytes = 0; s.status = "已清理可重建缓存"
    end
    _SIM.render()
    return tostring(id)
end

function _SIM.swipe(dir, delta, from_top)
    local s = _SIM.state
    if s.view == "settings" and (s.settings_page == nil or s.settings_page == "") and not s.panel then
        local step = math.abs(tonumber(delta) or 360)
        local sc = s.settings_scroll or 0
        if dir == "up" then
            s.settings_scroll = math.min(s.settings_max_scroll or 0, sc + step)
        elseif dir == "down" then
            if from_top then s.panel = true
            else s.settings_scroll = math.max(0, sc - step) end
        end
    elseif s.view == "reader" and not s.conflict then
        if s.menu and s.subpanel == "aa" and (s.aa_tab == 4) then
            if dir == "up" then s.aa_more_page = 2
            elseif dir == "down" then s.aa_more_page = 1 end
        elseif s.menu and s.subpanel == "toc" and (s.toc_tab or 1) == 1 then
            if dir == "up" then s.toc_page = (s.toc_page or 1) + 1
            elseif dir == "down" then s.toc_page = math.max(1, (s.toc_page or 1) - 1) end
        elseif dir == "down" and from_top then s.menu = true
        elseif not s.menu and dir == "left" then s.page = math.min(s.pages and s.pages.total or 1, s.page + 1)
        elseif not s.menu and dir == "right" then s.page = math.max(1, s.page - 1) end
    elseif s.view == "main" and dir == "down" and from_top then
        s.panel = true
    end
    _SIM.render()
end

function _SIM.action(act)
    local s = _SIM.state
    if act == "power" then
        if s.view == "sleep" then s.view = s.book and "reader" or "main"
        else s.view = "sleep"; s.panel = false; s.menu = false end
    elseif act == "toggle_net" then
        s.online = not s.online
        s.status = s.online and "已恢复 Wi-Fi" or "离线模式"
    elseif act == "conflict" then
        if not s.book then s.book = _SIM.books[1]; s.pages = make_pager(s.book); s.page = 1 end
        s.view = "reader"; s.menu = false
        s.conflict = { current = { paragraph_index = 2, char_offset = 0 }, incoming = { paragraph_index = 4, char_offset = 0 } }
    end
    _SIM.render()
end

function _SIM.frame_ptr()
    return tonumber(ffi.cast("uintptr_t", _SIM.fb.buf))
end
''')

    def _render_frame(self):
        # Note: ui.lua might have slightly different method names; guard gracefully
        try:
            self.lua.execute("_SIM.render()")
            self.last_error = None
        except Exception as e:
            self.last_error = str(e)

    def check_hot_reload(self):
        m = self._scan_mtime()
        if m > self.last_mtime:
            self.last_mtime = m
            self.boot_sim()
            return True
        return False

    def get_png(self):
        with self.lock:
            self.check_hot_reload()
            ptr = int(self.lua.eval("_SIM.frame_ptr()"))
            raw = ctypes.string_at(ptr, W * H)
            img = Image.frombytes("L", (W, H), raw)
            buf = io.BytesIO()
            img.save(buf, format="PNG", compress_level=1)
            return buf.getvalue()

    def get_meta(self):
        with self.lock:
            self.check_hot_reload()
            hits_lua = self.lua.eval("_SIM.get_hits()")
            hits = [dict(hits_lua[i]) for i in range(1, len(hits_lua) + 1)]
            st = self.lua.eval("_SIM.state")
            return {
                "width": W,
                "height": H,
                "view": st.view,
                "tab": st.tab,
                "light": st.light,
                "online": bool(st.online),
                "panel": bool(st.panel),
                "menu": bool(st.menu),
                "mtime": self.last_mtime,
                "error": self.last_error,
                "hits": hits,
            }

    def tap(self, x, y):
        with self.lock:
            res = self.lua.eval(f"_SIM.tap({int(x)}, {int(y)})")
            return {"action": res, "meta": self.get_meta()}

    def swipe(self, direction, delta=0, from_top=False):
        with self.lock:
            ft = "true" if from_top else "false"
            self.lua.eval(f'_SIM.swipe("{direction}", {int(delta or 0)}, {ft})')
            return {"meta": self.get_meta()}

    def hw_action(self, act):
        with self.lock:
            self.lua.eval(f'_SIM.action("{act}")')
            return {"meta": self.get_meta()}


SIM = None


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send_json(self, obj, code=200):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        p = urlparse(self.path).path
        if p == "/" or p == "/index.html":
            html = (SIM_DIR / "index.html").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(html)
        elif p == "/frame.png":
            png = SIM.get_png()
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(png)))
            self.end_headers()
            self.wfile.write(png)
        elif p == "/meta":
            self._send_json(SIM.get_meta())
        else:
            self.send_error(404)

    def do_POST(self):
        p = urlparse(self.path).path
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length) or b"{}")
        if p == "/tap":
            self._send_json(SIM.tap(body.get("x", 0), body.get("y", 0)))
        elif p == "/swipe":
            self._send_json(SIM.swipe(body.get("dir", "left"), body.get("delta", 0), bool(body.get("from_top", False))))
        elif p == "/hw":
            self._send_json(SIM.hw_action(body.get("action", "power")))
        elif p == "/reload":
            SIM.boot_sim()
            self._send_json(SIM.get_meta())
        else:
            self.send_error(404)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 3030
    SIM = PW3Simulator()
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"PW3 OS Simulator listening on http://127.0.0.1:{port} (error={SIM.last_error})", flush=True)
    srv.serve_forever()
