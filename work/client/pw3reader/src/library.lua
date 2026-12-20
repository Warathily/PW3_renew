local L={}
local root="/mnt/us/documents/"
local function measure(path)
    local f=io.open(path,"rb")
    if f then local n=f:seek("end"); f:close(); return n end
end
local exts={txt="TXT",epub="EPUB",pdf="PDF",cbz="CBZ",mobi="MOBI",azw3="AZW3"}
function L.scan(paths,size)
    local pipe
    if not paths then
        pipe=assert(io.popen("find "..root.." -maxdepth 2 \\( -name '.*' -o -name '*.sdr' -o -name dictionaries -o -name updates -o -name system \\) -prune -o -type f \\( -name '*.txt' -o -name '*.epub' -o -name '*.pdf' -o -name '*.cbz' -o -name '*.mobi' -o -name '*.azw3' \\) -print"))
        paths=pipe:lines()
    end
    local books={}
    for path in paths do
        local rel=path:sub(#root+1)
        local dir=rel:match("^([^/]+)/")
        local name,ext=rel:match("([^/]+)%.([^./]+)$")
        local fmt=ext and exts[ext:lower()]
        if path:sub(1,#root)==root and fmt and not rel:find("/.*/") and not rel:find("^/") and not rel:find("^%.")
           and not name:find("^%.") and not name:find("^KPPMainAppV2_") and dir~="dictionaries" and dir~="updates" and dir~="system"
           and not (dir and dir:match("%.sdr$")) then
            local bytes=(size or measure)(path)
            if bytes and bytes>0 then books[#books+1]={path=path,title=name,author=dir or "documents",size=bytes,format=fmt,local_file=true} end
        end
    end
    if pipe then pipe:close() end
    table.sort(books,function(a,b) return a.path<b.path end)
    return books
end
function L.shelf(db,books,filter)
    local out={}
    local function add(b,s)
        local read=(s.percent or 0)>0 or s.pos.paragraph_index>0 or s.pos.char_offset>0
        if filter==1 or (filter==3)==read then out[#out+1]=b end
    end
    for _,b in ipairs(books) do
        if db.locals[b.path] then add(b,db.locals[b.path]) end
    end
    table.sort(out,function(a,b) return db.locals[a.path].time>db.locals[b.path].time end)
    for _,b in ipairs(db.books) do add(b,db:state(b)) end
    return out
end
return L
