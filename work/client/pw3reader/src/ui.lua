local T=require("text")
local Store=require("store")
local U={}
U.__index=U
local floor=math.floor
local tabs={"书架","本地书库","传书同步","设置"}
local spacing={"紧凑","标准","宽松"}
function U.new(fb,font,config)
    return setmetatable({fb=fb,font=font,c=config,hits={}},U)
end
function U:hit(x,y)
    for _,r in ipairs(self.hits) do
        if x>=r[1] and x<r[1]+r[3] and y>=r[2] and y<r[2]+r[4] then
            if r.before then r.before() end
            if r.tap then
                r.tap(x,y)
                return "ui_handled",nil,(x-r[1])/(r[3]-1),r
            end
            return r[5],r[6],(x-r[1])/(r[3]-1),r
        end
    end
end
function U:area(x,y,w,h,id,v,tap)
    if not id then return end
    self.hits[#self.hits+1]={x,y,w,h,id,v,tap=tap}
end
function U:box(x,y,w,h,c)
    self.fb:rect(x,y,w,h,c or 0)
    self.fb:rect(x+2,y+2,w-4,h-4,255)
end
-- Measure complete UTF-8 characters, reserving the actual advance of the ellipsis.
function U:fit(t,size,w)
    local i,n,last=1,0,0
    local dots=self.font:width(46,size)*3
    while i<=#t do
        local cp,j=T.next(t,i)
        n=n+self.font:width(cp,size)
        if n>w then return dots<=w and t:sub(1,last).."..." or "" end
        if n+dots<=w then last=j-1 end
        i=j
    end
    return t
end

local function disk(f,x,y,r,c)
    for j=-r,r do
        local span=math.sqrt((r+.5)^2-j*j)
        local n=floor(span)
        f:rect(x-n+1,y+j,2*n-1,1,c)
        for k=-1,1,2 do
            local a=x+k*n
            if a>=0 and a<f.w and y+j>=0 and y+j<f.h then
                local i=(y+j)*f.w+a
                local alpha=math.min(1,span-n+.5)
                f.buf[i]=floor(f.buf[i]*(1-alpha)+c*alpha+.5)
            end
        end
    end
end
local function draw_circle_icon(f,x,y,r,on)
    disk(f,x,y,r,on and 48 or 16)
    if not on then disk(f,x,y,r-3,255) end
end
local function draw_radio(f,x,y,on)
    draw_circle_icon(f,x,y,17,false)
    if on then disk(f,x,y,9,0) end
end

-- Paths in a 40 px square, relative to the icon centre.
local paths={
    ["−"]={{-16,0,16,0}}, ["+"]={{-16,0,16,0},{0,-16,0,16}},
    ["<"]={{7,-14,-7,0,7,14}}, [">"]={{-7,-14,7,0,-7,14}},
    ["|<"]={{12,-14,-2,0,12,14},{-11,-14,-11,14}},
    [">|"]={{-12,-14,2,0,-12,14},{11,-14,11,14}},
    ["←"]={{-2,-14,-16,0,-2,14},{-16,0,17,0}},
    ["✓"]={{-15,0,-5,10,15,-12}}, ["✕"]={{-13,-13,13,13},{-13,13,13,-13}},
    ["⌂"]={{-18,-2,0,-18,18,-2},{-13,-6,-13,15,13,15,13,-6},{-4,15,-4,4,4,4,4,15}},
    ["⌫"]={{-21,0,-10,-13,20,-13,20,13,-10,13,-21,0},{-2,-6,10,6},{10,-6,-2,6}},
    ["↵"]={{16,-13,16,3,-16,3},{-6,-7,-16,3,-6,13}},
    ["⇧"]={{0,-17,17,1,8,1,8,15,-8,15,-8,1,-17,1,0,-17}},
    down={{-10,-5,0,5,10,-5}}, up={{-10,5,0,-5,10,5}},
    book={{0,15,-18,10,-18,-15,0,-10,18,-15,18,10,0,15,0,-10}},
    shield={{0,-18,16,-12,13,6,0,19,-13,6,-16,-12,0,-18},{-6,0,-1,5,7,-5}},
    hand={{-7,16,-18,1,-15,-3,-8,2,-8,-15,-5,-18,-2,-15,-2,-3,4,-9,15,-4,13,11,9,16,-7,16}},
    drive={{-18,4,-12,-14,12,-14,18,4,18,14,-18,14,-18,4,18,4},{8,9,12,9}},
    battery={{-18,-10,14,-10,14,10,-18,10,-18,-10},{18,-3,18,3},{-12,-5,-12,5},{-6,-5,-6,5}},
    usb={{0,16,0,-17,-4,-11,4,-11,0,-17},{0,8,-11,0,-11,-5},{0,3,11,-4,11,-10}},
}
paths["›"]=paths[">"]; paths["⬆"]=paths["⇧"]; paths["-"]=paths["−"]
local function icon(f,k,x,y,c)
    c=c or 16
    local function line(a,b,h,v,t)
        local n=math.max(1,math.abs(a-h),math.abs(b-v))
        t=t or 4
        for i=0,n do
            f:rect(x+floor(a+(h-a)*i/n+.5)-floor(t/2),y+floor(b+(v-b)*i/n+.5)-floor(t/2),t,t,c)
        end
    end
    local function arc(r,start,stop,dy)
        for i=start,stop,2 do
            local a=math.rad(i)
            f:rect(x+floor(r*math.cos(a)+.5)-2,y+(dy or 0)+floor(r*math.sin(a)+.5)-2,4,4,c)
        end
    end
    if k=="↻" then k="sync" elseif k=="☁" then k="cloud" elseif k=="☀" then k="sun" end
    if paths[k] then
        for _,p in ipairs(paths[k]) do
            for i=3,#p,2 do line(p[i-2],p[i-1],p[i],p[i+1]) end
        end
    elseif k=="user" then
        disk(f,x,y-9,8,c); arc(15,180,360,19)
    elseif k=="wifi" then
        for r=12,30,9 do arc(r,226,314,15) end
        disk(f,x,y+15,3,c)
    elseif k=="cloud" then
        for j=0,1 do
            local a=j==0 and c or 255
            disk(f,x,y-4,13-j*4,a); disk(f,x-12,y+4,9-j*4,a); disk(f,x+12,y+4,9-j*4,a)
            f:rect(x-12,y+3,25,11-j*4,a)
        end
    elseif k=="sun" or k=="settings" then
        local gear=k=="settings"
        disk(f,x,y,gear and 15 or 10,c); disk(f,x,y,6,255)
        for i=0,7 do
            local a,b=math.cos(i*math.pi/4),math.sin(i*math.pi/4)
            line(14*a,14*b,19*a,19*b,gear and 7 or 4)
        end
    elseif k=="palette" then
        disk(f,x,y,19,c); disk(f,x+13,y+10,10,255)
        for _,d in ipairs({{-10,3},{-6,-8},{5,-9}}) do disk(f,x+d[1],y+d[2],3,255) end
    elseif k=="grid" then
        for a=-15,3,18 do for b=-15,3,18 do f:rect(x+a,y+b,12,12,c) end end
    elseif k=="sync" then
        arc(16,-40,262); line(3,-16,14,-16); line(14,-16,14,-5)
    elseif k=="search" then
        disk(f,x-4,y-4,13,c); disk(f,x-4,y-4,9,255); line(6,6,17,17)
    elseif k=="globe" then
        arc(17,0,360); line(-17,0,17,0)
        for i=-14,14 do local a=floor(8*math.sqrt(1-(i/16)^2)); line(-a,i,-a,i); line(a,i,a,i) end
    elseif k=="star" then
        for i=0,4 do
            local a=i*4*math.pi/5
            line(18*math.sin(a),-18*math.cos(a),18*math.sin(a+4*math.pi/5),-18*math.cos(a+4*math.pi/5))
        end
    end
end
U.icon=icon
function U:center(x,y,w,text,size,c)
    if paths[text] or text=="☀" or text=="↻" or text=="☁" then return icon(self.fb,text,x+floor(w/2),y-floor(size*.36),c or 0) end
    text=self:fit(text,size,w)
    local i,width=1,0
    while i<=#text do
        local cp,j=T.next(text,i)
        width=width+self.font:width(cp,size)
        if width>w then break end
        i=j
    end
    self.font:draw(self.fb,x+math.max(0,floor((w-width)/2)),y,text,size,w,c)
end
function U:wrap(x,y,w,s,size,rows)
    for i=1,rows do
        if i==rows then return self:center(x,y,w,s,size) end
        local j=T.line(s,1,0,self.font,size,w)
        self:center(x,y,w,s:sub(1,j-1),size)
        s=s:sub(j)
        if s=="" then return end
        y=y+size+10
    end
end
function U:button(x,y,w,h,title,id,v,on)
    if id then self:area(x,y,w,h,id,v) end
    self.fb:rect(x,y,w,h,on and 0 or 232)
    self:center(x+5,y+floor(h/2)+12,w-10,title,33,on and 255 or id and 0 or 140)
end
function U:row(y,labels,id,values,selected)
    local w=floor(1020/#labels)
    for i,label in ipairs(labels) do
        local v=values and values[i] or i
        self:button(32+(i-1)*w,y,w-12,88,label,id,v,v==selected)
    end
end
function U:bar(x,y,w,value,id)
    self.fb:rect(x,y,w,10,198)
    local n=floor(w*value)
    self.fb:rect(x,y,n,10,0)
    if id then
        self.fb:rect(x+n-9,y-16,18,42,0)
        self:area(x,y-38,w,86,id)
    end
end
local function present(value)
    if value~=nil and tostring(value):find("%S") then return value end
end

function U.battery(s)
    local value=present(s.device_info and s.device_info.battery) or present(s.battery)
    local label=type(value)=="number" and (value.."%") or tostring(value or "--")
    local level=tonumber(label:match("^(%d+)%%")) or tonumber(label) or s.level or 0
    return label,math.max(0,math.min(100,level))
end

function U:chrome(s)
    local battery,level=U.battery(s)
    self:area(0,0,1072,64,"panel")
    self.font:draw(self.fb,32,44,self.c:time().."     "..(s.online and "Wi-Fi" or "离线"),31,500)
    self:center(674,44,300,"前光 "..s.light.."      "..battery,30)
    self:box(978,18,54,28)
    self.fb:rect(1032,26,6,12,0)
    self.fb:rect(983,23,floor(level*.44),18,0)
    self.fb:line(0,63,1072,0)
    local tw=floor(1072/#tabs)
    for i,v in ipairs(tabs) do
        local x=(i-1)*tw
        local w=(i==#tabs) and (1072-x) or tw
        self:button(x,1338,w,110,v,"tab",i,i==s.tab)
    end
end
local function draw_close_x(fb,cx,cy,r)
    r=r or 15
    for k=-r,r do
        fb:rect(cx+k-1,cy+k-1,4,4,0)
        fb:rect(cx+k-1,cy-k-1,4,4,0)
    end
end
local function draw_dither(fb,x,y,w,h)
    -- Kindle-style checkerboard dither scrim over underlying page (matches Photo 3!)
    for j=y,math.min(fb.h-1,y+h-1),2 do
        local p=fb.buf+j*fb.w
        local off=(j%4==0) and 0 or 1
        for i=x+off,math.min(fb.w-1,x+w-1),2 do p[i]=math.min(p[i],96) end
    end
    fb.dirty={0,0,fb.w,fb.h}
end
local week_cn={"日","一","二","三","四","五","六"}
local function fmt_date_wk(cfg)
    local ts=os.time()+(cfg.tz_offset_min or 480)*60
    local t=os.date("!*t",ts)
    return ("%d月%d日 星期%s"):format(t.month,t.day,week_cn[t.wday] or "六")
end
function U:panel(s)
    local battery,level=U.battery(s)
    -- Compact top-1/3 Quick Control Center (Kindle quick_actions.css HIG: crisp white + 8px solid black bottom border, ZERO muddy dither scrim!)
    self.hits={}
    local ps=s.ps or {}
    local ph=480
    self:area(0,ph,1072,1448-ph,"dismiss")
    self.fb:rect(0,0,1072,ph,255)
    self.fb:rect(0,ph-8,1072,8,0)
    -- Row 1 (y: 0..100): Time + inline Date + right Battery
    self.font:draw(self.fb,44,72,self.c:time(),52,200,0)
    self.font:draw(self.fb,216,70,fmt_date_wk(self.c),26,420,90)
    self:box(828,40,60,30,0)
    self.fb:rect(888,49,6,12,0)
    self.fb:rect(833,45,floor(level*.50),20,0)
    self.font:draw(self.fb,912,70,battery,32,120,0)
    self.fb:line(44,98,984,180)

    -- Row 2 (y: 112..282): 4-column Quick Grid (Wi-Fi | 飞行模式 | 反色 | 节能)
    local qitems={
        {n="Wi-Fi",k="wifi",on=(ps.wifi~=false)},
        {n="飞行模式",k="airplane",on=(ps.airplane==true)},
        {n="反色",k="invert",on=(ps.invert==true)},
        {n="节能",k="eco",on=(ps.eco==true)},
    }
    for i,q in ipairs(qitems) do
        local cx=156+(i-1)*253
        local cy=178
        self:area(cx-86,cy-54,172,146,"ps_toggle",q.k)
        draw_circle_icon(self.fb,cx,cy,44,q.on)
        local c=q.on and 255 or 20
        if i==1 then
            icon(self.fb,"wifi",cx,cy,c)
        elseif i==2 then
            self.fb:rect(cx-3,cy-22,6,44,c)
            self.fb:rect(cx-20,cy-3,40,6,c)
            self.fb:rect(cx-10,cy+14,20,5,c)
        elseif i==3 then
            self.fb:rect(cx-13,cy-16,22,32,c)
            self.fb:rect(cx-3,cy-11,18,22,q.on and 48 or 255)
        else
            self:box(cx-13,cy-18,26,36,c)
            self.fb:rect(cx-2,cy-11,4,26,c)
        end
        self:center(cx-86,cy+80,172,q.n,26,0)
    end
    self.fb:line(44,284,984,190)

    -- Row 3 (y: 296..428): Frontlight slider (前光灯 + % + - / bar / +)
    local lp=math.max(0,math.min(100,ps.light_pct or floor((s.light or 10)*100/24+0.5)))
    icon(self.fb,"sun",66,324)
    self.font:draw(self.fb,104,334,"前光灯",30,220,0)
    self.font:draw(self.fb,934,334,lp.."%",30,100,0)
    self:area(36,352,78,72,"ps_light_step",-5)
    icon(self.fb,"−",75,388)
    local bx,by,bw=128,370,816
    self.fb:rect(bx,by,bw,36,226)
    local kn=bx+20+floor((bw-40)*lp/100)
    self.fb:rect(bx,by,kn-bx,36,180)
    self:area(bx,by-16,bw,68,"ps_light_bar")
    draw_circle_icon(self.fb,kn,by+18,20,false)
    self:area(956,352,78,72,"ps_light_step",5)
    icon(self.fb,"+",995,388)

    -- Bottom grab handle (y: 436..476)
    self:area(380,432,312,44,"dismiss")
    self.fb:rect(486,454,100,8,120)
end
function U:books(s,db,list)
    local localTab=s.tab==2
    local grid=not localTab and self.c.shelf_view=="grid"
    if localTab then
        self.font:draw(self.fb,32,152,"本地书库   ·   "..#list.." 本",44,620)
        self:button(716,90,224,86,"重新扫描","tab",2)
        self:area(956,88,88,90,"open_settings")
        self:box(956,88,88,90,140)
        icon(self.fb,"settings",1000,133)
    else
        for i,t in ipairs({"全部","未读","已读"}) do self:button(32+(i-1)*142,90,132,86,t,"filter",i,i==s.filter) end
        self:button(472,90,206,86,grid and "切换列表" or "切换网格","view")
        self:button(692,90,248,86,"同步","sync")
        self:area(956,88,88,90,"open_settings")
        self:box(956,88,88,90,140)
        icon(self.fb,"settings",1000,133)
    end
    if #list==0 then
        self:wrap(110,600,852,localTab and "将 TXT 电子书放入 Kindle U 盘 documents 目录即可直接阅读" or
            "暂无书目，试试同步或打开本地书库",38,3)
    end
    local count=grid and 4 or 6
    local pages=math.max(1,math.ceil(#list/count))
    s.group=math.max(1,math.min(s.group,pages))
    for i=0,count-1 do
        local b=list[(s.group-1)*count+i+1]
        if not b then break end
        local a=b.path and (db.locals[b.path] or {}) or db:state(b)
        local tag=b.path and "本地" or "云端"
        local pct=a.percent or 0
        local progress=pct>0 and "已读 "..pct.."%" or
            a.pos and (a.pos.paragraph_index>0 or a.pos.char_offset>0) and "阅读中" or "未读"
        local note=a.conflict and "进度冲突" or a.pending and "待同步" or
            (b.path or db.files[Store.key(b)..".txt"]) and "离线就绪" or "在线"
        if grid then
            local x,y=32+i%2*516,216+floor(i/2)*500
            self:area(x,y,492,470,"open",b)
            self:box(x,y,492,394)
            self.fb:rect(x+2,y+2,110,56,0)
            self:center(x,y+40,112,tag,27,255)
            self:wrap(x+30,y+142,432,b.title,44,3)
            self.fb:line(x+196,y+299,100,80)
            self:center(x+18,y+354,456,b.author or "",30,70)
            self:bar(x,y+408,492,pct/100)
            self:center(x,y+460,492,progress.."   ·   "..note,28)
        else
            local y=208+i*166
            self:area(32,y,1008,156,"open",b)
            self.font:draw(self.fb,40,y+52,self:fit(b.title..(localTab and ".txt" or ""),39,982),39,982)
            local detail=localTab and ("%.1f KiB"):format(b.size/1024) or tag
            self.font:draw(self.fb,40,y+113,detail.."   "..(b.author or ""),29,530,70)
            self:center(574,y+113,460,progress.."   ·   "..note,29)
            self:bar(40,y+142,984,pct/100)
        end
    end
    if s.group>1 then self:button(32,1226,220,88,"上一页","group",-1) end
    if s.group<pages then self:button(820,1226,220,88,"下一页","group",1) end
    self:center(260,1260,552,s.group.." / "..pages.."    共 "..#list.." 本",28)
    self:center(260,1305,552,s.status,27)
end
function U:transfer(s,db,free)
    local pending,conflicts=0,0
    for _,b in ipairs(db.books) do
        local a=db:state(b)
        if a.pending then pending=pending+1 end
        if a.conflict then conflicts=conflicts+1 end
    end
    self.font:draw(self.fb,42,172,"传书同步",48,800)
    self:box(32,230,1008,660)
    local items={"私有网站",self.c.base_url,"连接状态     "..s.status,
        "上次同步     "..(db.last>0 and self.c:time(db.last,"%Y-%m-%d %H:%M") or "暂无"),
        "待同步进度     "..pending.."         进度冲突     "..conflicts,
        ("本地缓存     %.1f / %d MiB"):format(db:usage()/Store.MiB,self.c.cache_mib),
        ("剩余空间     %.1f MiB"):format(free/Store.MiB)}
    for i,t in ipairs(items) do self.font:draw(self.fb,84,230+i*86,t,35,916) end
    self:button(32,970,1008,116,"立即同步书库与进度","sync",nil,true)
    self:button(32,1120,1008,116,"清理可重建缓存（保留阅读进度）","clear")
end
local settings_schema={
    {g="连接与服务",items={
        {n="个人账户",s="个人身份与设备",fields={
            {n="设备名称",t="value",v="Kindle PW3"},{n="个人身份",t="value",v="未绑定"},{n="关联网站",t="value",v="未配置"},
        }},
        {n="网络与连接",s="Wi-Fi · 飞行模式",fields={
            {n="Wi-Fi",k="wifi",t="bool"},{n="飞行模式",k="airplane",t="bool"},
            {n="当前网络",t="value",v="未连接"},{n="IP 地址",t="value",device="ip",v="暂未获取"},
            {n="可用网络",t="action",v="查看"},{n="已保存网络",t="action",v="管理"},
        }},
        {n="同步与云服务",s="个人博客 · 数据同步",fields={
            {n="服务器地址",t="value",device="server",v="未配置"},{n="连接测试",t="action",v="测试连接"},
            {n="自动同步",k="autoSync",t="bool"},{n="仅 Wi-Fi 同步",k="wifiOnly",t="bool"},
            {n="同步范围",t="action",v="书籍、笔记、草稿"},{n="立即同步",t="action",v="执行"},{n="同步记录",t="action",v="查看"},
        }},
    }},
    {g="设备体验",items={
        {n="显示与墨水屏",s="前光灯 · 刷新策略",fields={
            {n="前光灯",k="light_pct",t="range"},
            {n="刷新模式",k="refresh",t="radio",opts={"清晰","均衡","快速"},desc={"阅读与图片","日常交互","输入与草图"}},
            {n="全屏刷新频率",t="value",v="待真机测试"},{n="立即全刷",t="action",v="执行"},
            {n="系统字号",k="systemFontSize",t="select",opts={"小","标准","大"}},
            {n="反色显示",k="invert",t="bool"},
        }},
        {n="个性化",s="主题 · 字体 · 屏保",fields={
            {n="系统主题",k="sysTheme",t="select",opts={"纸白","纯白"}},{n="系统字体",t="action",v="霞鹜文楷"},
            {n="息屏封面",k="sleep_cover",t="select",opts={"书籍封面","自定义壁纸","极简时钟"}},
            {n="预览息屏封面",t="action",v="立即预览"},{n="首页布局",t="action",v="设置"},{n="状态栏",t="action",v="设置"},
        }},
        {n="导航与交互",s="手势 · 输入法",fields={
            {n="底部手势",k="bottomGesture",t="bool"},{n="边缘返回",k="edgeBack",t="bool"},
            {n="触控区域",t="action",v="设置"},{n="输入法",t="action",v="中文 / 英文"},{n="键盘布局",t="action",v="设置"},
        }},
        {n="阅读设置",s="排版 · 翻页 · 字典",fields={
            {n="默认字号",k="readingSize",t="select",opts={"小","标准","大"}},{n="默认字体",t="action",v="默认"},
            {n="默认行距",k="lineSpacing",t="select",opts={"紧凑","标准","宽松"}},
            {n="翻页方式",k="pageTurn",t="select",opts={"点击与滑动","仅点击","仅滑动"}},{n="字典管理",t="action",v="查看"},
        }},
        {n="应用管理",s="阅读器 · 笔记 · 画板",fields={
            {n="阅读器",t="action",v="设置"},{n="个人博客",t="action",v="设置"},{n="笔记",t="action",v="设置"},
            {n="草稿",t="action",v="设置"},{n="画板",t="action",v="设置"},
        }},
    }},
    {g="系统管理",items={
        {n="存储与数据",s="文件 · 缓存 · 备份",fields={
            {n="存储容量",t="value",device="storage",v="待检测"},{n="本地文件",t="action",v="管理"},{n="离线缓存",t="action",v="管理"},
            {n="数据备份",t="action",v="导出"},{n="恢复备份",t="action",v="导入"},
        }},
        {n="电池与电源",s="休眠 · 节能",fields={
            {n="电池电量",t="value",device="battery",v="暂未获取"},
            {n="自动休眠",k="sleep",t="select",opts={"5 分钟","10 分钟","15 分钟","30 分钟","关闭"}},
            {n="自动关机",k="shutdown",t="select",opts={"关闭","30 分钟","60 分钟"}},
            {n="节能模式",k="eco",t="bool"},
        }},
        {n="安全与隐私",s="密码 · 私人数据",fields={
            {n="锁屏密码",k="lock",t="bool"},{n="服务器凭据",t="action",v="管理"},
            {n="私人数据",t="action",v="管理"},{n="诊断日志上传",k="diagnostics",t="bool"},
        }},
        {n="系统与设备",s="版本 · 更新 · 开发者",fields={
            {n="设备型号",t="value",device="model",v="暂未识别"},{n="系统版本",t="value",device="firmware",v="暂未获取"},
            {n="系统更新",t="action",v="检查"},{n="开发者选项",k="developer",t="bool"},
            {n="系统日志",t="action",v="查看"},{n="重启设备",t="action",v="执行"},{n="恢复系统",t="action",v="管理"},
        }},
    }},
}
local symbols={"user","wifi","cloud","sun","palette","hand","book","grid","drive","battery","shield","settings"}
local index=0
for _,section in ipairs(settings_schema) do
    for _,item in ipairs(section.items) do
        index=index+1
        item.symbol=symbols[index]
    end
end
local function find_settings_item(name)
    for _,sec in ipairs(settings_schema) do
        for _,it in ipairs(sec.items) do if it.n==name then return it end end
    end
end
function U:settings(s,custom,kual)
    local battery,level=U.battery(s)
    -- Standalone full-screen Settings page (no bottom tab bar; continuous vertical scroll!)
    self.hits={}
    self.fb:rect(0,0,1072,1448,255)
    -- Top status bar (full-width tap/pull opens Quick Control Center)
    self:area(0,0,1072,64,"panel")
    self.font:draw(self.fb,32,44,self.c:time().."     "..(s.online and "Wi-Fi" or "离线"),31,500)
    self:center(674,44,300,"前光 "..(s.light or 10).."      "..battery,30)
    self:box(978,18,54,28)
    self.fb:rect(1032,26,6,12,0)
    self.fb:rect(983,23,floor(level*.44),18,0)
    self.fb:line(0,63,1072,0)

    local ps=s.ps or {}
    local sub=s.settings_page and find_settings_item(s.settings_page) or nil
    -- Header row (y: 68..198)
    if sub then
        self:area(24,78,86,88,"ps_nav","")
        icon(self.fb,"←",66,124)
        self.font:draw(self.fb,112,142,sub.n,46,720,0)
        self.font:draw(self.fb,44,186,sub.s,26,800,90)
    else
        self.font:draw(self.fb,44,142,"设置",48,400,0)
        self.font:draw(self.fb,44,186,"设备偏好与个人服务",26,600,90)
    end
    -- Always provide top-right X to close standalone Settings and return to previous page (Home or Book)
    self:area(960,78,96,86,"close_settings")
    draw_close_x(self.fb,1008,120,16)

    if sub then
        local info=s.device_info or {}
        local top,bottom=216,1266
        local height=0
        local rows={}
        for _,f in ipairs(sub.fields) do
            local h=f.t=="radio" and 266 or 156
            rows[#rows+1]={f=f,offset=height,h=h}
            height=height+h
        end
        local limit=math.max(0,height-(bottom-top))
        if self.lastSettings~=sub then self.subOffset=0 end
        self.lastSettings=sub
        local sc=math.min(limit,self.subOffset)
        local function scroll(delta)
            self.subOffset=math.max(0,math.min(limit,sc+delta))
        end
        -- Share the already-dirty screen buffer. FB clips all rows to the viewport.
        local view=setmetatable({w=self.fb.w,h=bottom-top,buf=self.fb.buf+top*self.fb.w},
            {__index=self.fb})
        local function area(x,y,w,h,id,v)
            local first,last=math.max(0,y),math.min(view.h,y+h)
            if last-first>=32 then self:area(x,top+first,w,last-first,id,v) end
        end
        for _,row in ipairs(rows) do
            local f=row.f
            local y=row.offset-sc
            if y+row.h>0 and y<bottom-top then
                y=y+floor((row.h-(f.t=="radio" and 256 or f.t=="range" and 138 or 102))/2)
                if f.t=="bool" then
                    local on=(ps[f.k]==true)
                    self.font:draw(view,48,y+56,f.n,32,620,0)
                    view:rect(796,y+16,220,64,120)
                    view:rect(798,y+18,216,60,255)
                    area(796,y+16,110,64,"ps_set",{k=f.k,v=false})
                    area(906,y+16,110,64,"ps_set",{k=f.k,v=true})
                    if not on then view:rect(798,y+18,108,60,34) else view:rect(906,y+18,108,60,34) end
                    self.font:draw(view,837,y+58,"关",28,64,not on and 255 or 0)
                    self.font:draw(view,947,y+58,"开",28,64,on and 255 or 0)
                elseif f.t=="range" then
                    local lp=math.max(0,math.min(100,ps.light_pct or floor((s.light or 10)*100/24+0.5)))
                    self.font:draw(view,48,y+46,f.n,32,400,0)
                    self.font:draw(view,930,y+46,lp.."%",30,100,80)
                    local bx,by,bw=48,y+72,968
                    view:rect(bx,by,bw,38,226)
                    local kn=bx+20+floor((bw-40)*lp/100)
                    view:rect(bx,by,kn-bx,38,180)
                    area(bx,by-14,bw,66,"ps_light_bar")
                    draw_circle_icon(view,kn,by+19,19,false)
                elseif f.t=="radio" then
                    self.font:draw(view,48,y+44,f.n,32,400,0)
                    local cur=ps[f.k] or f.opts[2]
                    local ry=y+78
                    for oi,opt in ipairs(f.opts) do
                        area(48,ry-24,960,54,"ps_mode",opt)
                        draw_radio(view,76,ry,cur==opt)
                        self.font:draw(view,114,ry+12,opt.." — "..(f.desc[oi] or ""),28,860,0)
                        ry=ry+58
                    end
                elseif f.t=="select" then
                    local cur=ps[f.k] or f.opts[1]
                    area(44,y,984,96,"ps_select",{k=f.k,opts=f.opts})
                    self.font:draw(view,48,y+58,f.n,32,540,0)
                    self.font:draw(view,730,y+58,cur,30,244,80)
                    icon(view,">",998,y+48,80)
                elseif f.t=="action" then
                    area(44,y,984,96,"ps_action",f.n)
                    self.font:draw(view,48,y+58,f.n,32,620,0)
                    self.font:draw(view,730,y+58,f.v or "",28,244,80)
                    icon(view,">",998,y+48,80)
                else
                    self.font:draw(view,48,y+58,self:fit(f.n,32,440),32,440,0)
                    local value=f.v
                    if f.device=="battery" then
                        if battery~="--" then value=battery end
                    elseif f.device then
                        local supplied=present(info[f.device])
                        if f.device=="server" then supplied=supplied or present(self.c.base_url) end
                        value=tostring(supplied or f.v)
                    elseif f.n=="当前网络" and s.online then value="已连接"
                    elseif f.n=="设备名称" then value=self.c.device_name or value
                    elseif f.n=="全屏刷新频率" then value=self.c.gc16_every and (self.c.gc16_every.." 页") or value end
                    self.font:draw(view,520,y+58,self:fit(value,28,496),28,496,70)
                end
                view:line(44,row.offset-sc+row.h-4,984,205)
            end
        end
        if limit>0 then
            self:area(1028,top,44,bottom-top,"ps_scroll",0,function(_,y)
                scroll(floor((y-top)*limit/(bottom-top-1)+.5)-sc)
            end)
            local thumb=floor((bottom-top)^2/height)
            self.fb:rect(1040,top,6,bottom-top,222)
            self.fb:rect(1040,top+floor((bottom-top-thumb)*sc/limit),6,thumb,68)
            for i,delta in ipairs({-156,156}) do
                local x=i==1 and 48 or 834
                local enabled=i==1 and sc>0 or i==2 and sc<limit
                if enabled then self:area(x,1368,190,68,"ps_scroll",i,function() scroll(delta) end) end
                icon(self.fb,i==1 and "up" or "down",x+95,1402,enabled and 0 or 180)
            end
        end
        if s.settings_notice and #s.settings_notice>0 then
            self:wrap(48,1316,976,s.settings_notice,26,2)
        end
        self:area(360,1368,352,68,"ps_nav","")
        icon(self.fb,"⌂",448,1402,70)
        self:center(416,1414,284,"设置首页",28,70)
    else
        self.lastSettings=nil
        -- Continuous vertical-scroll list (no prev/next page buttons!)
        local rows={}
        local total_h=0
        for _,sec in ipairs(settings_schema) do
            rows[#rows+1]={group=sec.g, y=total_h, h=58}
            total_h=total_h+58
            for _,it in ipairs(sec.items) do
                rows[#rows+1]={item=it, y=total_h, h=124}
                total_h=total_h+124
            end
            total_h=total_h+16
        end
        local view_top,view_bot=208,1424
        local view_h=view_bot-view_top
        local max_scroll=math.max(0,total_h-view_h)
        local sc=math.max(0,math.min(max_scroll, s.settings_scroll or 0))
        s.settings_scroll=sc
        s.settings_max_scroll=max_scroll

        for _,r in ipairs(rows) do
            local ry=view_top+r.y-sc
            if ry+r.h>view_top and ry<view_bot then
                if r.group then
                    if ry>=view_top and ry+48<=view_bot then
                        self.fb:rect(40,ry,972,48,228)
                        self.font:draw(self.fb,56,ry+34,r.group,26,400,70)
                    end
                else
                    local it=r.item
                    local cy1=math.max(view_top,ry)
                    local cy2=math.min(view_bot,ry+122)
                    if cy2-cy1>=40 then
                        self:area(40,cy1,972,cy2-cy1,"ps_nav",it.n)
                        if ry+34>=view_top and ry+80<=view_bot then icon(self.fb,it.symbol,79,ry+57) end
                        if ry+54>=view_top+24 and ry+54<=view_bot then self.font:draw(self.fb,128,ry+54,it.n,34,740,0) end
                        if ry+96>=view_top+24 and ry+96<=view_bot then self.font:draw(self.fb,128,ry+96,it.s,26,740,90) end
                        if ry+72>=view_top+24 and ry+72<=view_bot then icon(self.fb,">",994,ry+60,90) end
                        if ry+122>=view_top and ry+122<=view_bot then self.fb:line(40,ry+122,972,180) end
                    end
                end
            end
        end
        -- Thin right scrollbar indicator
        if max_scroll>0 then
            self:area(1020,view_top,52,view_h,"ps_scroll",0,function(_,y)
                s.settings_scroll=floor((y-view_top)*max_scroll/(view_h-1)+.5)
            end)
            local track_h=view_h-24
            local thumb_h=math.max(80, floor(track_h*view_h/total_h))
            local thumb_y=view_top+12+floor((track_h-thumb_h)*sc/max_scroll)
            self.fb:rect(1036,view_top+12,6,track_h,220)
            self.fb:rect(1035,thumb_y,8,thumb_h,90)
        end
    end
end
function U:modal(title,lines,confirm)
    self.hits={}
    self:box(60,374,952,700)
    self:center(80,480,912,title,46)
    for i,t in ipairs(lines) do self:center(80,510+85*i,912,t,34) end
    if confirm then
        self:button(104,912,408,100,"取消","dismiss")
        self:button(560,912,408,100,"确认","confirm",confirm,true)
    else self:button(104,912,864,100,"关闭","dismiss") end
end
local function draw_wifi(fb,x,y,on)
    icon(fb,"wifi",x+16,y+14,on and 0 or 160)
end
local function draw_chevron(fb,cx,y)
    for i=0,34 do
        local dy=floor(i*10/34)
        fb:rect(cx-34+i,y+dy,2,4,0)
        fb:rect(cx+34-i,y+dy,2,4,0)
    end
end
local function draw_toc_icon(fb,x,y)
    for i=0,2 do
        local yy=y+i*14
        fb:rect(x,yy,5,5,0)
        fb:rect(x+12,yy+1,26,3,0)
    end
end
local function draw_note_icon(fb,x,y)
    fb:rect(x,y,30,36,0); fb:rect(x+3,y+3,24,30,255)
    fb:rect(x+8,y+10,14,3,0); fb:rect(x+8,y+18,14,3,0); fb:rect(x+8,y+26,10,3,0)
end
local function draw_bookmark_icon(fb,x,y,marked)
    fb:rect(x,y,28,38,0)
    if not marked then fb:rect(x+3,y+3,22,32,255) end
    fb:rect(x+10,y+30,8,8,255)
end
local function draw_search_icon(fb,x,y)
    icon(fb,"search",x+16,y+16)
end
local function draw_more_icon(fb,x,y)
    fb:rect(x,y+2,6,6,0); fb:rect(x,y+16,6,6,0); fb:rect(x,y+30,6,6,0)
end
local function fmt_mins(m)
    m=math.max(1,floor(m+0.5))
    if m>=60 then return ("%d小时%d分"):format(floor(m/60),m%60) end
    return m.."分"
end
local function fmt_cn_time(cfg)
    local h=tonumber(cfg:time(nil,"%H")) or 0
    local m=cfg:time(nil,"%M")
    local p=h<12 and "上午" or "下午"
    local h12=h%12; if h12==0 then h12=12 end
    return p..h12..":"..m
end
local function draw_toggle(fb,x,y,on)
    local c=on and 32 or 255
    for _,r in ipairs({26,23}) do
        local ink=r==26 and 28 or c
        disk(fb,x+26,y+26,r,ink)
        disk(fb,x+80,y+26,r,ink)
        fb:rect(x+26,y+26-r,54,2*r+1,ink)
    end
    disk(fb,x+(on and 80 or 26),y+26,18,on and 255 or 32)
end
local function draw_doc_icon(fb,x,y,lines,thick,checked)
    fb:rect(x,y,74,82,0)
    fb:rect(x+3,y+3,68,76,255)
    if lines==0 then
        -- 'A' icon for custom theme
        for i=0,40 do
            local d=floor(i*.37)
            fb:rect(x+35-d,y+19+i,5,1,0)
            fb:rect(x+35+d,y+19+i,5,1,0)
        end
        fb:rect(x+26,y+45,22,4,0)
    else
        local step=floor(54/math.max(1,lines))
        for i=0,lines-1 do fb:rect(x+14,y+14+i*step,46,thick or 3,40) end
    end
    if checked then
        for i=0,10 do fb:rect(x-10+i,y+4+i,4,4,0) end
        for i=0,18 do fb:rect(x+i,y+14-i,4,4,0) end
    end
end
local function draw_layout_card(fb,x,y,w,h,on,pad,gap,lines)
    local b=on and 5 or 2
    fb:rect(x,y,w,h,on and 0 or 110)
    fb:rect(x+b,y+b,w-b*2,h-b*2,255)
    local total=(lines-1)*gap+3
    local sy=y+floor((h-total)/2)
    for i=0,lines-1 do
        fb:rect(x+pad,sy+i*gap,w-pad*2,3,on and 0 or 100)
    end
end
local font_names={{name="霞鹜文楷"},{name="黑体"},{name="楷体"},{name="宋体"},{name="圆体"}}
local size_steps={22,25,28,31,34,38,42,46,50,54,58,64,70,76}
local function size_to_step(sz)
    local best,bd=6,999
    for i,v in ipairs(size_steps) do
        local d=math.abs(v-sz)
        if d<bd then best,bd=i,d end
    end
    return best
end
local footer_labels={"隐藏","本章还剩","全书还剩","书中位置"}
function U:aa_panel(s)
    local top=568
    self.hits={}
    -- Tap upper half preview to close Aa panel
    self:area(0,0,1072,top,"close_menu")
    self.fb:rect(0,top,1072,1448-top,255)
    self.fb:rect(0,top,1072,4,0)
    local aa_tab=s.aa_tab or 1
    if s.aa_manage then
        -- Photo 7: < 管理主题
        self:area(0,top+4,420,96,"aa_manage",false)
        icon(self.fb,"←",65,top+56)
        self.font:draw(self.fb,110,top+68,"管理主题",34,360,0)
        self.fb:line(0,top+104,1072,120)
        draw_doc_icon(self.fb,68,top+148,0,3,true)
        self.font:draw(self.fb,176,top+182,"自定义",34,260,0)
        self.font:draw(self.fb,176,top+222,"当前主题",28,260,90)
        local presets={{"紧凑",6,3},{"标准",5,3},{"大",4,5},{"低视力",3,6}}
        for i,pr in ipairs(presets) do
            local y=top+284+(i-1)*138
            draw_doc_icon(self.fb,68,y,pr[2],pr[3],false)
            self.font:draw(self.fb,176,y+52,pr[1],34,300,0)
            local enabled=not (s.hidden_themes and s.hidden_themes[i])
            self:area(860,y+10,140,76,"theme_vis",i)
            draw_toggle(self.fb,884,y+18,enabled)
        end
        return
    end
    -- Top 4 tabs: 主题 | 字体 | 布局 | 更多
    local tnames={"主题","字体","布局","更多"}
    for i,tn in ipairs(tnames) do
        local tx=80+(i-1)*266
        self:area(tx-76,top+4,260,96,"aa_tab",i)
        self.font:draw(self.fb,tx+26,top+68,tn,34,100,aa_tab==i and 0 or 70)
        if aa_tab==i then self.fb:rect(tx+6,top+94,108,8,0) end
    end
    self.fb:line(0,top+104,1072,120)

    if aa_tab==1 then
        -- Photo 2: 主题
        local theme=s.theme or "custom"
        local cards={
            {68,top+156,"custom","自定义","当前主题",0,3},
            {552,top+156,"compact","紧凑","",6,3},
            {68,top+340,"standard","标准","",5,3},
            {552,top+340,"large","大","",3,5},
        }
        for _,c in ipairs(cards) do
            self:area(c[1]-16,c[2]-16,420,132,"theme",c[3])
            draw_doc_icon(self.fb,c[1],c[2],c[6],c[7],theme==c[3])
            self.font:draw(self.fb,c[1]+104,c[2]+42,c[4],34,260,0)
            if theme==c[3] then self.font:draw(self.fb,c[1]+104,c[2]+80,"当前主题",26,260,90) end
        end
        -- 保存当前设置 button
        self:area(60,top+618,952,96,"save_theme")
        self:box(60,top+618,952,96,0)
        self:center(60,top+678,952,"保存当前设置",32,0)
        self.fb:line(60,top+752,952,140)
        self:area(40,top+768,992,96,"aa_manage",true)
        self.font:draw(self.fb,60,top+828,"管理主题",32,300,0)
        icon(self.fb,">",984,top+816)
    elseif aa_tab==2 then
        local fonts=s.fonts
        if not fonts and self.font.scan then
            self.scanned=self.scanned or self.font.scan()
            fonts=self.scanned
        end
        if not fonts or #fonts==0 then fonts=font_names end
        local fi=math.min(#fonts,self.c.font_family or 1)
        if self.c.font_path then
            for i,f in ipairs(fonts) do if f.path==self.c.font_path then fi=i; break end end
        end
        local pages=math.ceil(#fonts/8)
        local pg=math.max(1,math.min(pages,self.fontPage or math.ceil(fi/8)))
        for i=(pg-1)*8+1,math.min(pg*8,#fonts) do
            local x=86+(i-1)%2*480
            local y=top+166+floor((i-1)%8/2)*90
            local f=fonts[i]
            self:area(x-32,y-40,460,80,"font_family",i)
            if f.path and self.font.set_font then
                self.hits[#self.hits].tap=function()
                    if self.font:set_font(f.path) then
                        self.c.font_path,self.c.font_family=f.path,i
                    end
                end
            end
            draw_radio(self.fb,x,y,i==fi)
            self.font:draw(self.fb,x+44,y+11,self:fit(f.name,32,374),32,374,0)
        end
        self.font:draw(self.fb,68,top+536,"可向 fonts 目录导入新字体",26,630,90)
        if pages>1 then
            self:center(790,top+536,120,pg.."/"..pages,26)
            for _,d in ipairs({-1,1}) do
                local x=850+112*d
                if pg+d>=1 and pg+d<=pages then
                    self:area(x-42,top+482,84,82,"font_page",d,function() self.fontPage=pg+d end)
                    icon(self.fb,d<0 and "<" or ">",x,top+524)
                end
            end
        end
        self.fb:line(60,top+584,952,175)
        local step=size_to_step(self.c.font_size)
        local y=top+700
        self.font:draw(self.fb,68,y+12,"大小",34,120,0)
        self:area(204,y-48,88,96,"size_step",-1)
        icon(self.fb,"−",248,y,0)
        for i=1,14 do
            local x=304+(i-1)*43
            self:area(x,y-48,43,96,"size_set",size_steps[i])
            if i<=step then self.fb:rect(x+5,y-10,33,20,0)
            else self:box(x+5,y-10,33,20,112) end
            if i==step then self:center(x,y-26,43,tostring(step),25,0) end
        end
        self:area(918,y-48,88,96,"size_step",1)
        icon(self.fb,"+",962,y,0)
    elseif aa_tab==3 then
        -- Photo 4: 布局
        self.font:draw(self.fb,76,top+168,"方向",32,200,0)
        draw_layout_card(self.fb,76,top+208,116,144,true,22,16,6)
        draw_layout_card(self.fb,218,top+226,144,108,false,24,16,4)
        self.font:draw(self.fb,468,top+168,"页边距",32,200,0)
        local mpads={12,26,42}
        for i=1,3 do
            local mx=468+(i-1)*182
            self:area(mx,top+214,160,104,"margin",i)
            draw_layout_card(self.fb,mx,top+214,160,104,(self.c.margin or 2)==i,mpads[i],16,4)
        end
        self.font:draw(self.fb,76,top+432,"对齐",32,200,120)
        self.font:draw(self.fb,76,top+468,"不可用",26,200,140)
        draw_layout_card(self.fb,76,top+512,152,96,true,18,16,4)
        draw_layout_card(self.fb,250,top+512,152,96,false,18,16,4)
        self.font:draw(self.fb,468,top+432,"行间距",32,200,0)
        local lgaps={12,18,24}
        for i=1,3 do
            local lx=468+(i-1)*182
            self:area(lx,top+512,160,104,"line_spacing",i)
            draw_layout_card(self.fb,lx,top+512,160,104,(self.c.line_spacing or 2)==i,22,lgaps[i],4)
        end
    else
        -- Clean local-only Aa -> 更多 (Amazon-exclusive fake toggles removed per teardown)
        local gc_lbl=(self.c.gc16_every and self.c.gc16_every>0) and ("每 "..self.c.gc16_every.." 页") or "关闭"
        local rows={
            {id="footer_cycle", title="阅读进度", sub="点击阅读页左下角也可循环切换", kind="val", val=footer_labels[(s.footer_mode or 0)+1]},
            {id="show_clock", title="阅读时显示时钟", sub="在阅读页顶部显示当前时间", kind="toggle", on=self.c.show_clock==true},
            {id="gc16_cycle", title="全屏刷新频率", sub="定期清除水墨屏残影（推荐每 8 页）", kind="val", val=gc_lbl},
            {id="night_mode", title="深色反色模式", sub="黑底白字夜间阅读显示", kind="toggle", on=(self.c.invert==true)},
        }
        local y=top+124
        for idx,r in ipairs(rows) do
            self:area(40,y,992,152,r.id,r.v)
            self.font:draw(self.fb,68,y+64,r.title,34,540,0)
            self.font:draw(self.fb,68,y+108,r.sub,26,660,60)
            if r.kind=="toggle" then
                draw_toggle(self.fb,888,y+50,r.on)
            else
                icon(self.fb,">",984,y+75,50)
                local vt=r.val
                local vw,ii=0,1
                while ii<=#vt do local cp,jj=T.next(vt,ii); vw=vw+self.font:width(cp,32); ii=jj end
                self.font:draw(self.fb,944-vw,y+86,vt,32,vw+8,50)
            end
            if idx<#rows then self.fb:line(60,y+158,952,180) end
            y=y+170
        end
    end
end
function U:toc_panel(s,b,loc,total_loc,pctInt)
    self.hits={}
    local x,y,w,h=52,48,968,1316
    self.fb:rect(0,0,1072,1448,255)
    -- Bottom status strip outside modal (matches Photo 2 & 6)
    self.font:draw(self.fb,44,1424,"位置 #"..loc,24,300,40)
    local pt=pctInt.."%"
    local pw,ii=0,1
    while ii<=#pt do local cp,jj=T.next(pt,ii); pw=pw+self.font:width(cp,24); ii=jj end
    self.font:draw(self.fb,1028-pw,1424,pt,24,pw+8,40)
    -- Outer box
    self:box(x,y,w,h,0)
    -- Header: 前往 + X
    self.font:draw(self.fb,x+36,y+64,"前往",36,200,0)
    self:area(x+w-108,y+4,104,92,"close_menu")
    draw_close_x(self.fb,x+w-54,y+50,15)
    self.fb:line(x,y+96,w,0)
    -- Tabs: 目录 | 笔记和标注
    local tab=s.toc_tab or 1
    local mid=x+floor(w/2)
    self:area(x,y+96,floor(w/2),86,"toc_tab",1)
    self:area(mid,y+96,w-floor(w/2),86,"toc_tab",2)
    self:center(x,y+152,floor(w/2),"目录",34,tab==1 and 0 or 70)
    self:center(mid,y+152,w-floor(w/2),"笔记和标注",34,tab==2 and 0 or 70)
    self.fb:rect(mid,y+96,2,86,0)
    if tab==1 then
        self.fb:line(mid,y+182,w-floor(w/2),0)
        -- Fixed top rows: 开始 & 页码或位置 ▶
        self:area(x+4,y+186,w-8,116,"goto_start")
        self.font:draw(self.fb,x+44,y+258,"开始",34,300,0)
        self.fb:line(x+36,y+304,w-72,150)
        self:area(x+4,y+308,w-8,116,"open_loc_input")
        self.font:draw(self.fb,x+44,y+380,"页码或位置",34,360,0)
        -- Small right triangle ▶
        for k=0,10 do self.fb:rect(x+w-76+k,y+360+k,2,21-k*2,0) end
        self.fb:rect(x,y+426,w,3,0)
        -- Chapter list (real chapters extracted from book content, scrollable by page)
        local entries={{title="封面",page=1,loc=nil}}
        for _,ch in ipairs(s.chapters or {}) do entries[#entries+1]=ch end
        entries[#entries+1]={title="结束",page=-1,loc=nil}
        local per=7
        local pages=math.max(1,math.ceil(#entries/per))
        local tp=math.max(1,math.min(s.toc_page or 1,pages))
        s.toc_page=tp
        local ry=y+434
        for i=1,per do
            local idx=(tp-1)*per+i
            local e=entries[idx]
            if not e then break end
            local is_cur=e.loc and s.cur_chapter_idx==idx-1
            self:area(x+4,ry,w-8,104,"goto_chapter",e)
            if is_cur then self.fb:rect(x+14,ry+32,8,38,0) end
            self.font:draw(self.fb,x+44,ry+64,self:fit(e.title,34,w-240),34,w-240,0)
            if e.loc then
                local lt=tostring(e.loc)
                local lw,jj=0,1
                while jj<=#lt do local cp,kk=T.next(lt,jj); lw=lw+self.font:width(cp,32); jj=kk end
                self.font:draw(self.fb,x+w-48-lw,ry+64,lt,32,lw+8,40)
            end
            if i<per and idx<#entries then self.fb:line(x+36,ry+104,w-72,150) end
            ry=ry+108
        end
        if pages>1 then
            self:center(x,y+h-26,w,("第 %d / %d 页（上下滑动翻页）"):format(tp,pages),24,90)
        end
    else
        -- Photo 2: 笔记和标注 (with little triangle pointer under 我的, and jumpable notes/bookmarks list)
        self.fb:line(x,y+182,floor(w/2),0)
        self.font:draw(self.fb,x+44,y+236,"我的",28,80,30)
        self.font:draw(self.fb,x+118,y+236,"|   热门   |   公开",28,340,140)
        self.fb:line(x,y+262,w,120)
        -- Little downward pointer notch under 我的
        self.fb:rect(x+60,y+262,24,4,255)
        for k=0,11 do
            self.fb:rect(x+60+k,y+262+k,2,2,100)
            self.fb:rect(x+83-k,y+262+k,2,2,100)
        end
        local notes=s.notes or {}
        if #notes==0 then
            self:center(x,y+430,w,"您没有任何笔记或标注。",32,40)
        else
            local ny=y+284
            for i,nt in ipairs(notes) do
                if i>7 then break end
                self:area(x+4,ny,w-8,128,"goto_chapter",nt)
                self.font:draw(self.fb,x+44,ny+50,(nt.kind or "标注").." · 位置 #"..(nt.loc or 1),26,w-88,90)
                self.font:draw(self.fb,x+44,ny+96,nt.title or "",32,w-88,0)
                if i<#notes then self.fb:line(x+36,ny+128,w-72,150) end
                ny=ny+132
            end
        end
    end
end
function U:loc_input_panel(s,total_loc)
    self.hits={}
    -- Dialog card (matches Photo 4)
    local x,y,w,h=96,290,880,456
    self.fb:rect(x,y,w,h,255)
    self:box(x,y,w,h,0)
    self.font:draw(self.fb,x+52,y+86,"前往页码或位置",40,520,0)
    self.font:draw(self.fb,x+52,y+158,("输入位置（#1 - %d）"):format(total_loc),30,520,50)
    -- Numeric-only input box
    self:box(x+52,y+188,w-104,78,60)
    local val=s.loc_input or ""
    self.font:draw(self.fb,x+72,y+242,val.."|",36,w-144,0)
    -- Bottom 3 buttons: 取消 | 页码(disabled) | 位置(go)
    self:area(x+52,y+332,220,92,"loc_cancel")
    self:center(x+52,y+390,220,"取消",34,0)
    self:center(x+330,y+390,220,"页码",34,160)
    local ok=#val>0
    self:area(x+w-272,y+332,220,92,ok and "loc_go" or nil)
    self:center(x+w-272,y+390,220,"位置",34,ok and 0 or 140)

    -- Bottom keyboard matching Photo 4 (ONLY digits 0-9, backspace, enter active; symbols disabled!)
    local ky=896
    self.fb:rect(0,ky,1072,1448-ky,255)
    self.fb:rect(0,ky,1072,3,0)
    self.fb:line(0,ky+46,1072,170)
    local digits={"1","2","3","4","5","6","7","8","9","0"}
    for i,d in ipairs(digits) do
        local bx=24+(i-1)*102
        self:area(bx,ky+62,98,108,"loc_key",d)
        self:center(bx,ky+132,98,d,42,0)
    end
    local syms={"$","&","(",")","\"","'","-","+","/"}
    for i,sym in ipairs(syms) do
        local bx=70+(i-1)*104
        self:center(bx,ky+244,96,sym,36,150)
    end
    local syms2={"#~=","@","!","?",":",";",",","..."}
    for i,sym in ipairs(syms2) do
        local bx=36+(i-1)*104
        self:center(bx,ky+352,96,sym,32,150)
    end
    -- Backspace key (⌫)
    self:area(896,ky+288,144,104,"loc_bksp")
    icon(self.fb,"⌫",968,ky+340,0)
    -- Bottom row: ABC (disabled) | SPACE (disabled) | Enter (↵ -> go)
    self:center(36,ky+466,120,"ABC",32,150)
    self:box(188,ky+424,580,58,160)
    self:center(188,ky+464,580,"仅支持输入数字",26,150)
    self:area(896,ky+400,144,104,ok and "loc_go" or nil)
    self:center(896,ky+466,144,"↵",42,ok and 0 or 150)
end
local function draw_corner_ribbon(fb,x,y,filled)
    -- Kindle top-right swallowtail bookmark ribbon (38x52)
    if filled then
        fb:rect(x,y,38,52,20)
        for k=0,18 do fb:rect(x+19-k,y+52-floor(k*14/18),k*2,floor(k*14/18)+2,255) end
    else
        fb:rect(x,y,38,52,0)
        fb:rect(x+3,y+3,32,46,255)
        for k=0,18 do
            fb:rect(x+19-k,y+52-floor(k*14/18),k*2,floor(k*14/18)+2,255)
            fb:rect(x+19-k,y+50-floor(k*14/18),3,3,0)
            fb:rect(x+19+k-2,y+50-floor(k*14/18),3,3,0)
        end
    end
end
local function draw_circle_btn(fb,cx,cy,sym)
    disk(fb,cx,cy,22,20)
    if sym=="+" then
        fb:rect(cx-11,cy-2,22,4,255)
        fb:rect(cx-2,cy-11,4,22,255)
    else
        for k=-9,9 do
            fb:rect(cx+k-1,cy+k-1,4,4,255)
            fb:rect(cx+k-1,cy-k-1,4,4,255)
        end
    end
end
function U:bookmark_popover(s,b,p,n,loc,total_loc)
    self.hits={}
    local bms=s.bookmarks or {}
    local cur_bm_idx=nil
    for i,bm in ipairs(bms) do if bm.page==n then cur_bm_idx=i; break end end
    local filled=(cur_bm_idx~=nil)
    draw_corner_ribbon(self.fb,974,0,filled)
    -- Right popover box with upward notch pointing to ribbon (matches Photo 1 & Photo 3)
    local px,py,pw=632,88,404
    local sel=s.bm_selected or cur_bm_idx
    local rows={}
    if not filled then
        rows[#rows+1]={is_add=true,page=n,loc=loc,chapter=s.chapter or "正文"}
    end
    for i,bm in ipairs(bms) do rows[#rows+1]={bm=bm,idx=i,page=bm.page,loc=bm.loc,chapter=bm.chapter or "正文"} end
    local rh=116
    local ph=math.min(520, #rows*rh+20)
    self.fb:rect(px,py,pw,ph,255)
    self:box(px,py,pw,ph,0)
    -- Upward pointer triangle at x=993
    self.fb:rect(976,py,34,4,255)
    for k=0,16 do
        self.fb:rect(976+k,py-k,2,2,0)
        self.fb:rect(1009-k,py-k,2,2,0)
    end
    for i,r in ipairs(rows) do
        local ry=py+10+(i-1)*rh
        if ry+rh>py+ph then break end
        if r.is_add then
            -- Photo 1: Position + Chapter + (+) add button
            self:area(px+10,ry,pw-20,rh-8,"bm_add")
            self.font:draw(self.fb,px+28,ry+46,"位置 #"..r.loc,30,260,0)
            self.font:draw(self.fb,px+28,ry+84,self:fit(r.chapter,24,260),24,260,80)
            draw_circle_btn(self.fb,px+pw-52,ry+54,"+")
        else
            local is_sel=(sel==r.idx)
            if is_sel then
                self.fb:rect(px+14,ry+6,pw-106,rh-18,36)
            end
            self:area(px+14,ry+6,pw-106,rh-18,"bm_select",r.idx)
            self.font:draw(self.fb,px+28,ry+46,"位置 #"..r.loc,30,250,is_sel and 255 or 0)
            self.font:draw(self.fb,px+28,ry+84,self:fit(r.chapter,24,250),24,250,is_sel and 220 or 80)
            self:area(px+pw-88,ry+6,78,rh-18,"bm_del",r.idx)
            draw_circle_btn(self.fb,px+pw-52,ry+54,"x")
        end
        if i<#rows then self.fb:line(px+16,ry+rh-4,pw-32,170) end
    end
    -- Photo 3: Left mini page preview card (non-overlapping with right popover at x=632)
    if sel and bms[sel] then
        local bm=bms[sel]
        local cx,cy,cw,ch=40,218,572,980
        self.fb:rect(cx,cy,cw,ch,255)
        self:box(cx,cy,cw,ch,0)
        self:area(cx,cy,cw,ch,"goto_chapter",{page=bm.page,loc=bm.loc})
        local lines=p:layout(bm.page)
        local ly=cy+58
        for _,ln in ipairs(lines) do
            if ly>cy+ch-72 then break end
            self.font:draw(self.fb,cx+40,ly,ln,25,cw-80,30)
            ly=ly+38
        end
        self:center(cx,cy+ch-24,cw,("位置 #%d/%d"):format(bm.loc,total_loc),26,0)
    end
    -- Tap outside popover/preview closes it (registered LAST so buttons win)
    self:area(0,0,1072,1448,"bm_close")
end
function U:search_panel(s,b)
    local battery,level=U.battery(s)
    self.hits={}
    self.fb:rect(0,0,1072,1448,255)
    -- Row 1: Status bar (full-width expand hitbox matching user's red box: 0, 0, 1072x76)
    self:area(0,0,1072,76,"panel")
    self.font:draw(self.fb,40,48,fmt_cn_time(self.c),28,220,40)
    draw_chevron(self.fb,536,28)
    draw_wifi(self.fb,800,20,s.online)
    self.font:draw(self.fb,856,48,battery,28,110,40)
    self:box(962,20,60,30)
    self.fb:rect(1022,29,6,12,0)
    self.fb:rect(967,25,floor(level*.50),20,0)

    -- Row 2: Search input bar + X close button
    local sx,sy,sw,sh=44,96,876,86
    self:box(sx,sy,sw,sh,0)
    draw_search_icon(self.fb,sx+28,sy+26)
    local q=s.search_query or ""
    if #q==0 then
        self.font:draw(self.fb,sx+84,sy+56,"搜索电子书和笔记",32,sw-110,160)
    else
        self.font:draw(self.fb,sx+84,sy+56,q.."|",32,sw-110,0)
    end
    self:area(936,88,108,100,"close_menu")
    draw_close_x(self.fb,990,138,16)

    -- Middle area: either Search Results or Recent Search History (matches Photo)
    if s.search_results then
        self.font:draw(self.fb,44,244,("搜索结果（%d 条）"):format(#s.search_results),32,600,0)
        self:area(820,204,210,64,"search_back")
        self.font:draw(self.fb,852,244,"返回记录",28,180,70)
        self.fb:line(44,264,984,180)
        if #s.search_results==0 then
            self:center(44,440,984,"未找到匹配内容。",34,90)
        else
            local ry=282
            for i,res in ipairs(s.search_results) do
                if i>4 then break end
                self:area(44,ry,984,142,"goto_chapter",res)
                self.font:draw(self.fb,52,ry+46,"位置 #"..res.loc.."   ·   "..(res.chapter or "正文"),26,960,90)
                self.font:draw(self.fb,52,ry+96,res.snippet or "",30,960,0)
                if i<#s.search_results then self.fb:line(44,ry+138,984,180) end
                ry=ry+148
            end
        end
    else
        self.font:draw(self.fb,44,244,"最近搜索记录",32,400,0)
        self:area(790,204,240,64,"search_clear_hist")
        self.font:draw(self.fb,820,244,"清除历史记录",28,220,70)
        local hist=s.search_history or {}
        local hy=318
        for i,h in ipairs(hist) do
            if i>7 then break end
            self:area(44,hy-42,984,74,"search_pick_hist",h)
            self.font:draw(self.fb,52,hy,h,32,960,30)
            hy=hy+78
        end
    end

    self:keyboard(s)
end
function U:keyboard(s)
    -- Bottom QWERTY / 123 keyboard (matches Photo layout)
    local ky=896
    self.fb:rect(0,ky,1072,1448-ky,255)
    self.fb:rect(0,ky,1072,3,0)
    self.fb:line(0,ky+46,1072,170)
    local num=s.kb_num==true
    local up=s.kb_shift==true
    local row1=num and {"1","2","3","4","5","6","7","8","9","0"} or {"q","w","e","r","t","y","u","i","o","p"}
    local row2=num and {"$","&","(",")","\"","'","-","+","/"} or {"a","s","d","f","g","h","j","k","l"}
    local row3=num and {"#","@","!","?",":",";",","} or {"z","x","c","v","b","n","m"}
    for i,k in ipairs(row1) do
        local ch=(not num and up) and k:upper() or k
        local bx=24+(i-1)*102
        self:area(bx,ky+62,98,108,"search_key",ch)
        self:center(bx,ky+132,98,ch,40,0)
    end
    for i,k in ipairs(row2) do
        local ch=(not num and up) and k:upper() or k
        local bx=70+(i-1)*104
        self:area(bx,ky+174,98,108,"search_key",ch)
        self:center(bx,ky+244,98,ch,40,0)
    end
    -- Shift ⇧
    self:area(24,ky+286,120,108,"kb_shift")
    if up then self.fb:rect(36,ky+298,96,84,32) end
    icon(self.fb,"⇧",84,ky+340,up and 255 or 32)
    for i,k in ipairs(row3) do
        local ch=(not num and up) and k:upper() or k
        local bx=158+(i-1)*104
        self:area(bx,ky+286,98,108,"search_key",ch)
        self:center(bx,ky+356,98,ch,40,0)
    end
    -- Backspace ⌫
    self:area(896,ky+286,144,108,"search_bksp")
    icon(self.fb,"⌫",968,ky+340,0)
    -- Bottom row: 123/ABC | SPACE | . | ↵
    self:area(24,ky+400,136,104,"kb_num")
    self:center(24,ky+466,136,num and "ABC" or "123",34,0)
    self:area(188,ky+404,580,96,"search_key"," ")
    self:box(188,ky+424,580,58,130)
    self:center(188,ky+464,580,"SPACE",26,60)
    self:area(780,ky+400,104,104,"search_key",".")
    self:center(780,ky+466,104,".",42,0)
    self:area(896,ky+400,144,104,"search_go")
    self:center(896,ky+466,144,"↵",42,0)
end
function U:pageflip_panel(s,b,p,n,loc,total_loc)
    self.hits={}
    local pf=s.pf_page or n
    pf=math.max(1,math.min(p.total or 1,pf))
    s.pf_page=pf
    local ppos=p.pages and p.pages[pf]
    local ploc=1
    if ppos then
        if ppos.byte then ploc=1+floor(math.max(0,ppos.byte-1)/128)
        else ploc=1+(ppos.paragraph_index or 0)*4+floor((ppos.char_offset or 0)/40) end
    end
    local pf_chap="正文"
    for _,ch in ipairs(s.chapters or {}) do if ch.page<=pf then pf_chap=ch.title end end

    -- Center Page Flip preview card (matches Photos 1 & 2)
    local cx,cy,cw,ch=112,58,848,1030
    self.fb:rect(cx,cy,cw,ch,255)
    self:box(cx,cy,cw,ch,0)
    -- Close X button (tight top-right inside card, vector drawn so it never misses a font glyph)
    self:area(cx+cw-78,cy+4,74,74,"pf_close")
    draw_close_x(self.fb,cx+cw-40,cy+42,14)
    -- Left '<' and Right '>' tight hitboxes matching Photo 1 black highlight (84x196)
    self:area(cx+4,cy+412,84,196,"pf_turn",-1)
    icon(self.fb,"<",cx+46,cy+510,pf>1 and 0 or 160)
    self:area(cx+cw-88,cy+412,84,196,"pf_turn",1)
    icon(self.fb,">",cx+cw-46,cy+510,pf<(p.total or 1) and 0 or 160)
    -- Tap preview body to commit jump to pf_page
    self:area(cx+96,cy+84,cw-192,ch-148,"pf_commit")
    local lines=p:layout(pf)
    local ly=cy+92
    for _,ln in ipairs(lines) do
        if ly>cy+ch-88 then break end
        self.font:draw(self.fb,cx+108,ly,ln,26,cw-216,30)
        ly=ly+42
    end
    self:center(cx,cy+ch-26,cw,("位置 #%d/%d"):format(ploc,total_loc),26,0)

    -- Bottom control strip (y: 1140..1448)
    local by=1140
    self.fb:rect(0,by,1072,1448-by,255)
    self.fb:rect(0,by,1072,3,0)
    -- Row 1: tight |< and >| hitboxes matching Photo 2 black highlight (148x76 flush to edges)
    self:area(0,by+4,148,76,"pf_chap",-1)
    icon(self.fb,"|<",74,by+42,0)
    self:center(160,by+58,752,pf_chap,34,0)
    self:area(924,by+4,148,76,"pf_chap",1)
    icon(self.fb,">|",998,by+42,0)
    -- Row 2: tight progress track hitbox
    local tx,ty,tw=112,by+124,848
    self:box(tx,ty,tw,20,160)
    local ratio=(p.total and p.total>1) and (pf-1)/(p.total-1) or 0
    local kn=tx+floor(tw*ratio)
    if kn>tx then self.fb:rect(tx+2,ty+2,kn-tx,16,40) end
    self:area(tx,ty-20,tw,60,"pf_seek")
    draw_circle_icon(self.fb,kn,ty+10,32,false)
    -- Row 3: tight '< 位置 XXX' hitbox matching Photo 3 black highlight (0, by+226, 260x76)
    if pf~=n then
        self:area(0,by+226,260,76,"pf_back")
        icon(self.fb,"<",40,by+264)
        self.font:draw(self.fb,70,by+276,"位置 "..loc,30,186,0)
    end
    self:box(356,by+212,360,76,0)
    self.fb:rect(358,by+214,178,72,34)
    self.fb:rect(536,by+212,2,76,0)
    self:area(356,by+212,180,76,"pf_close")
    self:area(538,by+212,178,76,"sub","toc")
    self.fb:rect(424,by+234,6,32,255); self.fb:rect(436,by+234,18,32,255); self.fb:rect(460,by+234,6,32,255)
    for gx=0,2 do for gy=0,2 do self.fb:rect(612+gx*12,by+236+gy*10,7,6,110) end end
end
function U:reader(s,b,p,n,pct,menu,subpanel)
    local battery,level=U.battery(s)
    local size=self.c.font_size
    if self.c.show_clock and not menu then
        self:center(0,44,1072,fmt_cn_time(self.c),24,70)
    end
    for i,line in ipairs(p:layout(n)) do
        self.font:draw(self.fb,p.margin,p.margin+i*p.step-6,line,size,p.width)
    end
    local pos=p.pages and p.pages[n]
    local loc=1
    if pos then
        if pos.byte then loc=1+floor(math.max(0,pos.byte-1)/128)
        else loc=1+(pos.paragraph_index or 0)*4+floor((pos.char_offset or 0)/40) end
    end
    local total_loc=math.max(loc, p.total and p.total*12 or loc)
    if b.size and b.size>0 then total_loc=math.max(loc,1+floor(b.size/128)) end
    local rem_pages=math.max(0,(p.total or n)-n)
    local book_mins=math.max(1,rem_pages*1.5)
    local chap_mins=math.max(1,math.min(book_mins,math.max(1,math.ceil(rem_pages*0.45)*1.5)))
    local pctInt=floor(pct+0.5)
    local mode=s.footer_mode or 0
    local cur_bookmarked=false
    for _,bm in ipairs(s.bookmarks or {}) do if bm.page==n then cur_bookmarked=true; break end end
    s.bookmarked=cur_bookmarked
    if s.bm_open then
        self:bookmark_popover(s,b,p,n,loc,total_loc)
        return
    end
    if not menu then
        -- Top-right small bookmark hitbox matching user's exact red box (970, 0, 76x86)
        self:area(970,0,76,86,"bm_open")
        if cur_bookmarked then draw_corner_ribbon(self.fb,974,0,true) end
        -- Jump-back bar after any TOC / Start / Location jump (matches Photos 3, 5, 8!)
        if s.jump_back then
            self.fb:rect(0,1362,1072,86,255)
            self.fb:rect(0,1362,1072,3,0)
            local backText="返回到位置 "..s.jump_back.loc
            self:area(0,1365,420,83,"jump_return")
            self.font:draw(self.fb,44,1420,backText,30,360,0)
            self.fb:line(44,1428,236,0)
            self:area(760,1365,312,83,"jump_stay")
            self.font:draw(self.fb,888,1420,"留在此处",30,160,0)
            self.fb:line(888,1428,124,0)
            return
        end
        -- Precise bottom-left hitbox flush to left/bottom edge matching user's red box (0, 1392, 256x56)
        self:area(0,1392,256,56,"footer_cycle")
        self:draw_reader_footer(s,p,n,pctInt)
        return
    end
    -- Subpanels that take over screen
    if subpanel=="aa" then
        self:aa_panel(s)
        return
    elseif subpanel=="toc" then
        self:toc_panel(s,b,loc,total_loc,pctInt)
        return
    elseif subpanel=="loc_input" then
        self:loc_input_panel(s,total_loc)
        return
    elseif subpanel=="search" then
        self:search_panel(s,b)
        return
    elseif subpanel=="pageflip" then
        self:pageflip_panel(s,b,p,n,loc,total_loc)
        return
    end
    -- Kindle-style Top Reading HUD (matches Photo 1)
    self.fb:rect(0,0,1072,318,255)
    -- Top full-width status bar expand hitbox matching user's red box (0, 0, 1072x76)
    self:area(0,0,1072,76,"panel")
    self.font:draw(self.fb,40,48,fmt_cn_time(self.c),28,220,40)
    draw_chevron(self.fb,536,28)
    draw_wifi(self.fb,800,20,s.online)
    self.font:draw(self.fb,856,48,battery,28,110,40)
    self:box(962,20,60,30)
    self.fb:rect(1022,29,6,12,0)
    self.fb:rect(967,25,floor(level*.50),20,0)
    -- Row 2: Action icons
    self:area(20,86,250,96,"home")
    icon(self.fb,"←",62,136)
    self.font:draw(self.fb,106,148,"主页",34,154,0)
    self:area(464,86,88,96,"sub","aa")
    self.font:draw(self.fb,480,148,"Aa",36,64,0)
    self:area(568,86,84,96,"sub","toc"); draw_toc_icon(self.fb,592,118)
    self:area(664,86,84,96,"sub","note"); draw_note_icon(self.fb,690,116)
    self:area(760,86,84,96,"bookmark"); draw_bookmark_icon(self.fb,788,115,s.bookmarked)
    self:area(856,86,84,96,"sub","search"); draw_search_icon(self.fb,882,118)
    self:area(952,86,96,96,"sub","more"); draw_more_icon(self.fb,996,116)
    self.fb:line(0,196,1072,200)
    -- Row 3: Book title
    self.font:draw(self.fb,44,268,self:fit(b.title,34,984),34,984,0)
    self.fb:rect(0,314,1072,4,0)

    -- Bottom HUD always drawn first (so ⋮ dropdown floats over it like Photo 1!)
    self.fb:rect(0,1168,1072,280,255)
    self.fb:rect(0,1168,1072,4,0)
    self:center(40,1224,992,s.chapter or "正文",34,0)
    self:center(40,1284,992,("位置 #%d/%d  |  本章还剩：%s  |  %d%%"):format(loc,total_loc,fmt_mins(chap_mins),pctInt),28,50)
    self:box(356,1340,360,76,0)
    self.fb:rect(536,1340,2,76,0)
    self:area(356,1340,180,76,"sub","pageflip")
    self:area(538,1340,178,76,"sub","toc")
    self.fb:rect(424,1362,6,32,0); self.fb:rect(436,1362,18,32,0); self.fb:rect(460,1362,6,32,0)
    for gx=0,2 do for gy=0,2 do self.fb:rect(612+gx*12,1364+gy*10,7,6,110) end end

    -- Photo 1: ⋮ three-dot floating dropdown menu (no Kindle Store "关于本书", "设置" opens global settings)
    if subpanel=="more" then
        self.hits={}
        local mx,my,mw,mh=552,196,488,366
        self.fb:rect(mx,my,mw,mh,255)
        self:box(mx,my,mw,mh,0)
        self:area(mx+4,my+8,mw-8,108,"open_settings")
        self.font:draw(self.fb,mx+48,my+76,"设置",34,380,0)
        self.fb:line(mx+4,my+120,mw-8,180)
        local can_sync=(not b.path) and s.online
        self:area(mx+4,my+126,mw-8,108,can_sync and "sync" or nil)
        self.font:draw(self.fb,mx+48,my+194,"同步到最远阅读页",32,400,can_sync and 0 or 140)
        self.fb:line(mx+4,my+240,mw-8,180)
        self:area(mx+4,my+246,mw-8,108,"refresh")
        self.font:draw(self.fb,mx+48,my+314,"全刷清残影",32,380,0)
        -- Tap outside dropdown closes dropdown
        self:area(0,0,1072,1448,"sub_clear")
    end
end
function U:draw_reader_footer(s,p,n,pct)
    local mode=s.footer_mode or 0
    local pos=p and p.pages and p.pages[n]
    local loc=pos and pos.byte and (1+floor(math.max(0,pos.byte-1)/128)) or (n or 1)
    local total_pages=(p and (p.total or (p.pages and #p.pages))) or 1
    local pctInt=floor((pct or 0)+0.5)
    local rem_pages=math.max(0,total_pages-(n or 1))
    local book_mins=math.max(1,floor(rem_pages*0.9+0.5))
    local chap_mins=math.max(1,math.min(book_mins,floor((rem_pages%12+1)*0.9+0.5)))
    local margin=(p and p.margin) or 46
    self.fb:rect(0,1392,1072,56,255)
    if mode>0 then
        local leftText=mode==1 and ("本章还剩："..fmt_mins(chap_mins))
            or mode==2 and ("全书还剩："..fmt_mins(book_mins))
            or ("位置 #"..loc)
        self.font:draw(self.fb,margin,1424,leftText,24,420,40)
        local pctText=pctInt.."%"
        local pw,i=0,1
        while i<=#pctText do local cp,j=T.next(pctText,i); pw=pw+self.font:width(cp,24); i=j end
        self.font:draw(self.fb,1072-margin-pw,1424,pctText,24,pw+8,40)
    end
end
function U:comic_hud(s,b,page_num,total_pages,fit_mode)
    local pct=math.floor(page_num*100/math.max(1,total_pages)+0.5)
    -- Top HUD (same height & style as Kindle Reader HUD)
    self.fb:rect(0,0,1072,268,255)
    self:area(0,0,1072,76,"panel")
    self.font:draw(self.fb,40,48,fmt_cn_time(self.c),28,220,40)
    draw_chevron(self.fb,536,28)
    draw_wifi(self.fb,800,20,s.online)
    self.font:draw(self.fb,856,48,s.battery or "--",28,110,40)
    self:box(962,20,60,30)
    self.fb:rect(1022,29,6,12,0)
    self.fb:rect(967,25,floor((s.level or 0)*.50),20,0)
    -- Action row
    self:area(20,86,230,96,"home")
    icon(self.fb,"←",62,136)
    self.font:draw(self.fb,106,148,"主页",34,140,0)
    local mode_lbl=(fit_mode=="width") and "模式:适宽" or (fit_mode=="page") and "模式:整页" or "模式:自动"
    self:button(432,94,228,80,mode_lbl,"comic_fit",nil,fit_mode=="width")
    self:button(676,94,176,80,"全刷","refresh")
    self:button(868,94,176,80,"设置","open_settings")
    self.fb:line(0,192,1072,200)
    self.font:draw(self.fb,44,244,self:fit((b.format or "PDF").." · "..(b.title or ""),30,984),30,984,0)
    self.fb:rect(0,264,1072,4,0)
    -- Bottom HUD
    self.fb:rect(0,1220,1072,228,255)
    self.fb:rect(0,1220,1072,4,0)
    self:center(40,1274,992,("第 %d / %d 页  ·  %d%%"):format(page_num,total_pages,pct),30,0)
    -- Progress bar (tappable to jump page)
    self.fb:rect(64,1304,944,16,210)
    local fw=floor(944*math.max(0,math.min(100,pct))/100)
    if fw>0 then self.fb:rect(64,1304,fw,16,20) end
    self:area(64,1290,944,44,"comic_seek")
    self:button(64,1346,240,78,"上一页","comic_page",-1)
    self:button(416,1346,240,78,"返回阅读","close_menu")
    self:button(768,1346,240,78,"下一页","comic_page",1)
end
function U:lock(title)
    self.fb:rect(0,0,1072,1448,255)
    self:center(0,382,1072,self.c:time(nil,"%Y  /  %m  /  %d"),39)
    self:center(0,615,1072,self.c:time(),158)
    self.fb:rect(460,724,152,6,0)
    self:wrap(106,866,860,title or "PW3 OS",46,4)
    self:center(0,1324,1072,"短按底部电源键唤醒",32,75)
end
return U
