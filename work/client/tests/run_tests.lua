package.path="./pw3reader/src/?.lua;./src/?.lua;"..package.path
local J,P,S,N,I,F=require("json"),require("pager"),require("store"),require("sync"),require("input"),require("fb")
local count=0
local function test(name,f)
    f(); count=count+1; print("PASS "..name)
end
local function pos(i,o) return {paragraph_index=i,char_offset=o or 0} end
local function ok(v,i) return {status="ok",progress_version=v,current=pos(i)} end
local function book()
    local r=ok(2,1); r.device="pw3"
    return {id=7,content_version="abc-123",readers={r}}
end
test("JSON Unicode + escapes + containers",function()
    local v=J.decode([[{"t":"中文\n\u4e2d\ud83d\ude03\"\\","a":[null,false,-2.5e2],"b":{},"c":[]}]])
    assert(v.t=='中文\n中😃"\\' and v.a[1]==J.null and v.a[2]==false and v.a[3]==-250)
    assert(J.encode(v.b)=="{}" and J.encode(v.c)=="[]" and J.decode(J.encode(v)).t==v.t)
    for _,s in ipairs({"01","[1,]","true false",'"\\ud800"','"\\x"',"{","1e","1."}) do assert(not pcall(J.decode,s)) end
end)
test("stream across split escapes",function()
    local s=[[{"paragraphs":["中\u6587","a\"b"]}]]
    local n,out=0,""
    local f={read=function() n=n+1; if n<=#s then return s:sub(n,n) end end}
    J.decode(f,function(t) out=out..(t or "|") end)
    assert(out=='中文|a"b|')
end)
local font={width=function(_,cp,size) return size end}
test("codepoint anchor + resize + reverse preparation",function()
    local t={"中文😃abc一二三四","末尾"}
    local p=P.new(t,font,1,4,1)
    assert(p:layout(1)[1]=="中文😃a")
    assert(p:locate(pos(0,4))==2 and p:locate(pos(1))==4)
    p:prepare(2,1); assert(p.pre.n==3)
    p:prepare(2,-1); assert(p.pre.n==1)
    local q=P.new(t,font,2,4,1)
    assert(q:locate(p.pages[2])==3 and q:locate(pos(0,9))==5)
    assert(q:locate(pos(1,2))==6)
    assert(P.new({"中国人，文"},font,1,3,1):layout(1)[1]=="中国")
end)
test("bounded disk windows",function()
    local text=("中a"):rep(5000).."\n尾\n"
    local offset=1
    local file={seek=function(_,_,b) offset=b+1; return b end,read=function(_,n)
        assert(n<=8192)
        if offset<=#text then return text:sub(offset,offset+n-1) end
    end}
    local p=P.new(file,font,1,21,10)
    local result={}
    repeat result[#result+1]=table.concat(p:layout(#p.pages)) until p.total
    assert(table.concat(result)==text:gsub("\n","") and p:locate(pos(1))==p.total)
end)
test("offline coalescing + persisted base + in-flight change",function()
    local d,b=S.new(100,true),book()
    d:move(b,pos(4),10); d:move(b,pos(5,2),20)
    d.states=J.decode(J.encode(d.states))
    b.readers[1].progress_version=6; d:refresh({b})
    local s=d:state(b)
    local p=s.pending
    assert(p.base_progress_version==2 and p.char_offset==2 and p.content_version==b.content_version)
    d:move(b,pos(9),30)
    d:reply(b,p,200,ok(7,5))
    assert(s.pending.paragraph_index==9 and s.pending.base_progress_version==7)
    assert(not d:reply(b,s.pending,409,{error="state"}) and s.pending)
    d:reply(b,s.pending,200,ok(8,9)); assert(not s.pending)
end)
for _,choice in ipairs({"incoming","current"}) do
    test("409 resolve "..choice,function()
        local d,b=S.new(100,true),book()
        d:move(b,pos(8),50)
        local s=d:state(b)
        d:reply(b,s.pending,409,{status="conflict",progress_version=3,current=pos(2),incoming=pos(8)})
        assert(s.conflict and s.pending)
        local r=d:resolution(b,choice)
        assert(r.base_progress_version==3 and r.choice==choice)
        local target=choice=="incoming" and 8 or 2
        d:reply(b,r,200,ok(4,target))
        assert(not s.conflict and not s.pending and s.pos.paragraph_index==target)
    end)
end
test("separate devices and changed content versions",function()
    local d,b=S.new(100,true),book()
    d:move(b,pos(6),40)
    local updated=book()
    updated.content_version="def-456"
    d:refresh({updated})
    assert(not d:state(updated).pending and d:state(b).pending.paragraph_index==6)
    updated.content_version=b.content_version
    updated.readers[1].device="second"
    assert(not d:state(updated).pending and d:state(b).pending)
end)
test("keep latest local after older incoming conflict",function()
    local d,b=S.new(100,true),book()
    d:move(b,pos(9),60)
    local s=d:state(b)
    d:reply(b,s.pending,409,{status="conflict",progress_version=4,current=pos(2),incoming=pos(7)})
    d:reply(b,d:resolution(b,"incoming"),200,ok(5,7))
    assert(s.pending.paragraph_index==9 and s.pending.base_progress_version==5)
end)
test("100 MiB LRU + pin + 512 MiB threshold",function()
    local d,b=S.new(100,true),book()
    d:move(b,pos(2),25)
    local m=S.MiB
    d.files={a={size=60*m,time=1},b={size=40*m,time=2}}
    d.clock=2; d:touch("a")
    assert(d:trim(0) and d:usage()==100*m)
    assert(d:trim(m) and d.files.a and not d.files.b)
    d.pin="a"; assert(not d:trim(41*m) and d:state(b).pending)
    assert(not S.prefetch(512*m-1) and S.prefetch(512*m))
end)
test("mTLS arguments + routing + backoff",function()
    local n=N.new(require("config"))
    n.body="body"
    local args=table.concat(n:args("/7/progress",pos(2))," ")
    for _,t in ipairs({"--tlsv1.2","--cert /var/local/pw3-reader/client.pem","--key /var/local/pw3-reader/client.key",
        "--cacert /var/local/pw3-reader/ca.pem","--connect-timeout 5","--max-time 15","/api/books/7/progress"}) do assert(args:find(t,1,true)) end
    function n:start(path) return assert(path==self.expected) end
    n.expected=""; n:fetch_books()
    n.expected="/7"; n:fetch_book_content(7)
    n.expected="/7/progress"; n:push_progress(7,{})
    n.expected="/7/resolve"; n:resolve_conflict(7,{})
    n:result(503); local retry=n.retry
    n:result(0); assert(n.retry>retry)
    for _,code in ipairs({401,403}) do n.blocked=false; n:result(code); assert(n.blocked and not n.retry) end
end)
test("touch B + single + A + debounce",function()
    local function id(x) return x end
    local d=setmetatable({slot=0,map={[0]=id,[1]=id,[53]=id,[54]=id}},I)
    local function syn(ms) return d:event(0,0,0,ms) end
    d:event(3,57,2); d:event(3,53,600); d:event(3,54,80); syn(0)
    d:event(3,53,120); d:event(3,57,-1); assert(syn(200).dir==1)
    d:event(1,330,1); d:event(3,0,125); d:event(3,1,81); syn(220)
    d:event(1,330,0); assert(not syn(265))
    d:event(3,53,420); d:event(3,54,100); d:event(0,2,0); syn(500)
    assert(syn(600).x==420)
end)
test("offscreen clipping + merged bounds + GC16 cadence",function()
    local f=F.new("off")
    f:rect(-1,-1,3,3,255); f:invert(1,1,3,3)
    assert(f.buf[0]==255 and f.buf[f.w+1]==0 and f.dirty[3]==4)
    for i=1,9 do f:line(0,0,3,0); f:flush(F.DU) end
    assert(f.count==0)
end)
local cfg,L,U,Power=require("config"),require("library"),require("ui"),require("power")
test("config atomic round trip + validation + UTC offset",function()
    local files={}
    local open,rename=io.open,os.rename
    io.open=function(path,mode)
        if mode=="wb" then return {write=function(_,s) files[path]=s; return true end,close=function() return true end} end
        if files[path] then return {read=function() return files[path] end,close=function() end} end
    end
    os.rename=function(a,b) files[b],files[a]=files[a],nil; return true end
    local c=cfg.load("settings")
    assert(c:time(0)=="08:00" and c.shelf_view=="grid")
    c.tz_offset_min,c.font_size,c.line_spacing,c.margin,c.gc16_every,c.shelf_view=-60,46,1,3,0,"list"
    c:save("settings")
    local d=cfg.load("settings")
    for k,v in pairs(c) do assert(d[k]==v) end
    assert(d:time(0)=="23:00" and not files["settings.tmp"])
    d.gc16_every=7
    assert(not pcall(d.save,d,"settings"))
    io.open,os.rename=open,rename
end)
test("TXT scan depth + hidden/system exclusion + mixed shelf",function()
    local paths={"一.txt","中文/二.txt",".a.txt","a/.b.txt","a/b/c.txt","a.sdr/b.txt","updates/b.txt",
        "dictionaries/c.txt","system/d.txt","b.pdf",".dir/c.txt"}
    local i=0
    local books=L.scan(function()
        i=i+1
        if paths[i] then return "/mnt/us/documents/"..paths[i] end
    end,function() return 512 end)
    assert(#books==2 and books[2].size==512)
    local db=S.new(100,true)
    db.books={book()}
    db:localMove(books[1],pos(0),0)
    db.locals=J.decode(J.encode(db.locals))
    assert(#L.shelf(db,books,1)==2 and L.shelf(db,books,2)[1]==books[1])
    assert(L.shelf(db,books,3)[1]==db.books[1] and next(db.states)~=nil)
end)
test("UTF-8 TXT BOM + CRLF + byte relocation on reflow",function()
    local data="\239\187\191"..("风过松林\r\n"):rep(120)
    local offset
    local file={seek=function(_,_,n) offset=n; return n end,read=function(_,n)
        if offset<#data then return data:sub(offset+1,offset+n) end
    end}
    local p=P.format(file,font,{font_size=32,line_spacing=1,margin=1})
    assert(p:layout(1)[1]=="风过松林")
    local a=p.pages[2]
    local q=P.format(file,font,{font_size=46,line_spacing=3,margin=3})
    local n=q:locate(a)
    assert(p.width>q.width and p.step<q.step and p.rows>q.rows)
    assert(n>1 and q.pages[n].byte<=a.byte and q.pages[n+1].byte>a.byte)
end)
function font:draw() end
test("four tabs + control center + modal isolation",function()
    local ui=U.new(F.new("off"),font,cfg)
    local s={tab=1,battery="51%+",light=8}
    ui:chrome(s)
    for i=1,4 do
        local id,v=ui:hit(268*i-1,1400)
        assert(id=="tab" and v==i)
    end
    assert(ui:hit(0,0)=="panel" and ui:hit(1071,63)=="panel")
    ui:panel(s)
    assert(ui:hit(550,1400)=="dismiss")
    for i,v in ipairs({0,4,10,18}) do
        local id,n=ui:hit(i*255-90,335)
        assert(id=="preset" and n==v)
    end
    assert(select(3,ui:hit(186,220))==0 and select(3,ui:hit(885,220))==1)
    assert(ui:hit(780,510)=="sleep")
    ui:modal("确认",{},43)
    assert(not ui:hit(780,510) and select(2,ui:hit(680,935))==43)
end)
test("pull from top + reading toolbar targets",function()
    local function id(x) return x end
    local d=setmetatable({slot=0,map={[0]=id,[1]=id}},I)
    d:event(1,330,1); d:event(3,0,500); d:event(3,1,20); d:event(0,0,0,10)
    d:event(3,1,300); d:event(1,330,0); assert(d:event(0,0,0,300).pull)
    local ui=U.new(F.new("off"),font,cfg)
    local p=P.format({"正文"},font,cfg)
    ui:reader({status="",light=4,battery="90%"},{title="标题",path="本地"},p,1,100,true)
    assert(ui:hit(100,50)=="home" and not ui:hit(710,50))
    assert(ui:hit(500,1012)=="jump" and ui:hit(880,1210)=="cycle" and not ui:hit(880,1340))
end)
test("powerd sleep save/cancel/lock + single wake refresh/sync",function()
    local log,locked={},false
    local function mark(x) log[#log+1]=x end
    for _,name in ipairs({"goingToScreenSaver","goingToScreenSaver","wakeupFromSuspend","outOfScreenSaver"}) do
        locked=Power.transition(locked,name,function() mark("save") end,function() mark("cancel") end,
            function(v) mark(v and "lock" or "refresh") end,function() mark("sync") end)
    end
    assert(not locked and table.concat(log,",")=="save,cancel,lock,refresh,sync")
end)
test("time-sliced locate finishes first page and resumes deep seek",function()
    local p=P.new({"abcdefghijk"},font,1,2,1)
    assert(p:locate(pos(0),0)==1)
    assert(not p:locate(pos(0,9),0))
    local page
    repeat page=p:locate(pos(0,9),0) until page
    assert(page==5)
end)
test("local progress separate from cloud and cache cleanup",function()
    local db=S.new(100,true)
    local b={path="/mnt/us/documents/中文.txt"}
    local anchor={byte=800,paragraph_index=10,char_offset=9}
    db:localMove(b,anchor,37)
    db.files={one={size=100,time=1}}
    assert(db:trim(db.limit) and db:usage()==0)
    local entry=J.decode(J.encode(db.locals))[b.path]
    assert(entry.pos.byte==800 and entry.pos.char_offset==9 and entry.percent==37)
    assert(not next(db.states))
end)
print(count.." tests passed")
