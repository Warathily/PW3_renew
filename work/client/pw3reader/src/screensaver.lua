-- PW3 OS Sleep Screen Cover Engine
-- Modes: "book" (current book cover), "wallpaper" (custom/built-in images), "minimal" (editorial clock)
local ffi=require("ffi")
local MR=require("mupdf_reader")
local S={}
local wp_index=0

local function scan_images(dir)
    if ffi.os=="Windows" then return {} end
    local out={}
    local p=io.popen("find "..dir.." -maxdepth 1 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \\) 2>/dev/null | sort")
    if p then
        for line in p:lines() do out[#out+1]=line end
        p:close()
    end
    return out
end

function S.list_wallpapers()
    local custom=scan_images("/mnt/us/pw3reader/screensavers")
    if #custom>0 then return custom,true end
    local builtin=scan_images("/usr/share/blanket/screensaver")
    local filtered={}
    for _,p in ipairs(builtin) do
        if not p:find("blackbackground",1,true) then filtered[#filtered+1]=p end
    end
    return filtered,false
end

local function draw_footer_badge(fb,ui,title,time_str)
    -- Crisp white-backed badge at bottom so text is always readable over any artwork
    fb:rect(86,1338,900,82,0)
    fb:rect(90,1342,892,74,255)
    local txt=title and #title>0 and (title.."  ·  "..time_str) or ("PW3 OS  ·  "..time_str)
    ui:center(106,1391,860,ui:fit(txt,28,850),28,0)
end

function S.render(fb,ui,cfg,current)
    local mode=cfg.sleep_cover or "book"
    local title=current and current.title or nil
    if mode=="minimal" or not MR.available() then
        ui:lock(title)
        return "minimal"
    end

    if mode=="book" and current and current.path then
        local fmt=(current.format or ""):upper()
        if fmt=="PDF" or fmt=="CBZ" or fmt=="MOBI" or fmt=="AZW3" then
            if MR.render_cover(current.path,fb,false) then
                return "book_cover"
            end
        end
    end

    -- Wallpaper mode or fallback when current book has no embedded image cover
    local list=S.list_wallpapers()
    if #list>0 then
        wp_index=(wp_index%#list)+1
        if MR.render_cover(list[wp_index],fb,true) then
            return "wallpaper"
        end
    end

    ui:lock(title)
    return "minimal"
end

return S
