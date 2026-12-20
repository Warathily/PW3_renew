-- Native MuPDF document & comic/manga/cover renderer for Kindle PW3 (ARMv7)
-- Supports PDF, CBZ, MOBI, AZW3, PNG, JPG via KOReader's libwrap-mupdf.so
local ffi=require("ffi")
local M={}
local Doc={}
Doc.__index=Doc

local mupdf_mod,mupdf_err
local chdir_ready=false

local function with_mupdf_cwd(fn)
    if ffi.os=="Windows" then return pcall(fn) end
    if not chdir_ready then
        pcall(ffi.cdef,"int chdir(const char *path);")
        chdir_ready=true
    end
    ffi.C.chdir("/mnt/us/koreader")
    local ok,a,b=pcall(fn)
    ffi.C.chdir("/mnt/us/pw3reader")
    return ok,a,b
end

local function ensure_mupdf()
    if mupdf_mod then return mupdf_mod end
    if mupdf_err then return nil,mupdf_err end
    if ffi.os=="Windows" then mupdf_err="MuPDF unavailable on Windows"; return nil,mupdf_err end
    if not package.path:find("/mnt/us/koreader/",1,true) then
        package.path=package.path..";/mnt/us/koreader/?.lua;/mnt/us/koreader/frontend/?.lua"
    end
    if not package.cpath:find("/mnt/us/koreader/",1,true) then
        package.cpath=package.cpath..";/mnt/us/koreader/?.so"
    end
    if not ffi.loadlib then
        ffi.loadlib=function(name)
            return ffi.load("/mnt/us/koreader/libs/lib"..name..".so")
        end
    end
    local ok,mod=pcall(require,"ffi/mupdf")
    if not ok then mupdf_err=tostring(mod); return nil,mupdf_err end
    mupdf_mod=mod
    return mupdf_mod
end

local function copy_bb_to_fb(bb,fb,dx,dy)
    local bw,bh=bb:getWidth(),bb:getHeight()
    local src=ffi.cast("const uint8_t*",bb.data)
    local stride=tonumber(bb.stride) or bw
    for row=0,bh-1 do
        local ty=dy+row
        if ty>=0 and ty<fb.h then
            local sx,tx,cw=0,dx,bw
            if tx<0 then sx=-tx; cw=cw+tx; tx=0 end
            if tx+cw>fb.w then cw=fb.w-tx end
            if cw>0 then
                ffi.copy(fb.buf+ty*fb.w+tx,src+row*stride+sx,cw)
            end
        end
    end
end

function M.available()
    local mod=ensure_mupdf()
    return mod~=nil
end

function M.open(path)
    local mod,err=ensure_mupdf()
    if not mod then return nil,err end
    local ok,doc=with_mupdf_cwd(function() return mod.openDocument(path) end)
    if not ok or not doc then return nil,tostring(doc or "open failed") end
    local ok_n,total=with_mupdf_cwd(function() return doc:getPages() end)
    if not ok_n or not total or total<1 then doc:close(); return nil,tostring(total or "empty document") end
    local chapters={}
    local ok_toc,toc=pcall(doc.getToc,doc)
    if ok_toc and type(toc)=="table" then
        for _,item in ipairs(toc) do
            if item.title and item.page then
                chapters[#chapters+1]={title=item.title,page=math.max(1,math.min(total,tonumber(item.page) or 1)),loc=tonumber(item.page) or 1}
            end
        end
    end
    return setmetatable({doc=doc,path=path,total=total,chapters=chapters},Doc)
end

function Doc:page_metrics(page_num,fb_w,fb_h,fit_mode)
    page_num=math.max(1,math.min(self.total,page_num or 1))
    local p=self.doc:openPage(page_num)
    local w,h=p:getSize({zoom=1,rotate=0})
    p:close()
    if w<=0 or h<=0 then w,h=fb_w,fb_h end
    local mode=fit_mode
    if not mode or mode=="auto" then
        mode=(h/w>1.95) and "width" or "page"
    end
    local scale=(mode=="width") and (fb_w/w) or math.min(fb_w/w,fb_h/h)
    local full_w=math.max(1,math.floor(w*scale+0.5))
    local full_h=math.max(1,math.floor(h*scale+0.5))
    local max_y=math.max(0,full_h-fb_h)
    return {mode=mode,scale=scale,raw_w=w,raw_h=h,full_w=full_w,full_h=full_h,max_y=max_y}
end

function Doc:render(fb,page_num,slice_y,fit_mode)
    page_num=math.max(1,math.min(self.total,page_num or 1))
    local p=self.doc:openPage(page_num)
    local w,h=p:getSize({zoom=1,rotate=0})
    if w<=0 or h<=0 then w,h=fb.w,fb.h end
    local mode=fit_mode
    if not mode or mode=="auto" then
        mode=(h/w>1.95) and "width" or "page"
    end
    local scale=(mode=="width") and (fb.w/w) or math.min(fb.w/w,fb.h/h)
    local full_w=math.max(1,math.floor(w*scale+0.5))
    local full_h=math.max(1,math.floor(h*scale+0.5))
    local max_y=math.max(0,full_h-fb.h)
    local sy=math.max(0,math.min(max_y,math.floor(slice_y or 0)))
    local rw=math.min(fb.w,full_w)
    local rh=math.min(fb.h,full_h-sy)
    local dx=math.floor((fb.w-rw)/2)
    local dy=math.floor((fb.h-rh)/2)
    local dc={zoom=scale,rotate=0,offset_x=0,offset_y=0,gamma=-1,saturation=1,background_cleanup=false}
    local ok,bb=with_mupdf_cwd(function() return p:draw_new(dc,rw,rh,0,sy) end)
    p:close()
    if not ok or not bb then return nil,tostring(bb) end
    fb:rect(0,0,fb.w,fb.h,255)
    copy_bb_to_fb(bb,fb,dx,dy)
    bb:free()
    return {page=page_num,total=self.total,slice_y=sy,max_y=max_y,full_h=full_h,mode=mode}
end

function Doc:step(page_num,slice_y,dir,fb_w,fb_h,fit_mode)
    local m=self:page_metrics(page_num,fb_w,fb_h,fit_mode)
    local step_h=math.floor(fb_h*0.86)
    local sy=math.max(0,math.min(m.max_y,slice_y or 0))
    if dir>0 then
        if m.max_y>0 and sy<m.max_y then
            return page_num,math.min(m.max_y,sy+step_h),true
        elseif page_num<self.total then
            return page_num+1,0,true
        end
    else
        if m.max_y>0 and sy>0 then
            return page_num,math.max(0,sy-step_h),true
        elseif page_num>1 then
            local pm=self:page_metrics(page_num-1,fb_w,fb_h,fit_mode)
            return page_num-1,pm.max_y,true
        end
    end
    return page_num,sy,false
end

function Doc:close()
    if self.doc then pcall(self.doc.close,self.doc); self.doc=nil end
end

-- Render page 1 of any image/PDF/MOBI/AZW3/CBZ as a full-screen cover onto fb
function M.render_cover(path,fb,fill)
    local mod=ensure_mupdf()
    if not mod or not path then return false end
    local ok,doc=with_mupdf_cwd(function() return mod.openDocument(path) end)
    if not ok or not doc then return false end
    local ok2=with_mupdf_cwd(function()
        local p=doc:openPage(1)
        local w,h=p:getSize({zoom=1,rotate=0})
        if w<=0 or h<=0 then p:close(); return end
        local scale=fill and math.max(fb.w/w,fb.h/h) or math.min(fb.w/w,fb.h/h)
        local full_w=math.max(1,math.floor(w*scale+0.5))
        local full_h=math.max(1,math.floor(h*scale+0.5))
        local ox=math.max(0,math.floor((full_w-fb.w)/2))
        local oy=math.max(0,math.floor((full_h-fb.h)/2))
        local rw=math.min(fb.w,full_w)
        local rh=math.min(fb.h,full_h)
        local dx=math.floor((fb.w-rw)/2)
        local dy=math.floor((fb.h-rh)/2)
        local dc={zoom=scale,rotate=0,offset_x=0,offset_y=0,gamma=-1,saturation=1,background_cleanup=false}
        local bb=p:draw_new(dc,rw,rh,ox,oy)
        p:close()
        if bb then
            fb:rect(0,0,fb.w,fb.h,255)
            copy_bb_to_fb(bb,fb,dx,dy)
            bb:free()
        end
    end)
    pcall(doc.close,doc)
    return ok2
end

-- Extract & cache real cover thumbnail (P5 PGM) for Library grid cards
local thumb_cache={}
local function hash_path(str)
    local h=5381
    for i=1,#str do h=(h*33+str:byte(i))%4294967296 end
    return ("%08x"):format(h)
end

local function read_pgm_raw(path)
    local f=io.open(path,"rb")
    if not f then return nil end
    local magic=f:read("*l")
    if magic~="P5" then f:close(); return nil end
    local dims=f:read("*l")
    local maxv=f:read("*l")
    local w,h=dims and dims:match("^(%d+)%s+(%d+)$")
    w,h=tonumber(w),tonumber(h)
    if not w or not h or maxv~="255" then f:close(); return nil end
    local data=f:read(w*h)
    f:close()
    if not data or #data~=w*h then return nil end
    local buf=ffi.new("uint8_t[?]",w*h)
    ffi.copy(buf,data,w*h)
    return {w=w,h=h,buf=buf}
end

function M.get_thumb(path,tw,th)
    if not path then return nil end
    local low=path:lower()
    if not (low:match("%.pdf$") or low:match("%.mobi$") or low:match("%.azw3$") or low:match("%.cbz$")) then
        return nil
    end
    tw,th=tw or 180,th or 240
    local key=path.."@"..tw.."x"..th
    if thumb_cache[key]~=nil then return thumb_cache[key] or nil end
    local dir=(ffi.os=="Windows") and "data/thumbs" or "/mnt/us/pw3reader/data/thumbs"
    local pgm=dir.."/"..hash_path(path).."_"..tw.."x"..th..".pgm"
    local cached=read_pgm_raw(pgm)
    if cached then thumb_cache[key]=cached; return cached end
    local mod=ensure_mupdf()
    if not mod then thumb_cache[key]=false; return nil end
    if ffi.os~="Windows" then os.execute("mkdir -p "..dir) end
    local ok,doc=with_mupdf_cwd(function() return mod.openDocument(path) end)
    if not ok or not doc then thumb_cache[key]=false; return nil end
    local result=nil
    with_mupdf_cwd(function()
        local p=doc:openPage(1)
        local w,h=p:getSize({zoom=1,rotate=0})
        if w<=0 or h<=0 then p:close(); return end
        local scale=math.max(tw/w,th/h)
        local fw,fh=math.max(tw,math.floor(w*scale+0.5)),math.max(th,math.floor(h*scale+0.5))
        local ox,oy=math.max(0,math.floor((fw-tw)/2)),math.max(0,math.floor((fh-th)/2))
        local dc={zoom=scale,rotate=0,offset_x=0,offset_y=0,gamma=-1,saturation=1,background_cleanup=false}
        local bb=p:draw_new(dc,tw,th,ox,oy)
        p:close()
        if bb then
            local buf=ffi.new("uint8_t[?]",tw*th)
            local src=ffi.cast("const uint8_t*",bb.data)
            local stride=tonumber(bb.stride) or tw
            for row=0,th-1 do ffi.copy(buf+row*tw,src+row*stride,tw) end
            bb:free()
            local f=io.open(pgm..".tmp","wb")
            if f then
                f:write(("P5\n%d %d\n255\n"):format(tw,th),ffi.string(buf,tw*th))
                f:close()
                os.rename(pgm..".tmp",pgm)
            end
            result={w=tw,h=th,buf=buf}
        end
    end)
    pcall(doc.close,doc)
    thumb_cache[key]=result or false
    return result
end

return M
