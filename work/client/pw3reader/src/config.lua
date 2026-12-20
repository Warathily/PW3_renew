local J=require("json")
local path="/mnt/us/pw3reader/config.json"
local defaults={
    base_url="https://192.168.1.11:8443",device_name="Kindle PW3",
    font_path="/mnt/us/pw3reader/fonts/LXGWWenKai-Medium.ttf",font_size=38,
    line_spacing=2,margin=2,refresh_mode="均衡",gc16_every=8,invert=false,
    eco=false,show_clock=false,footer_mode=0,theme="custom",auto_sync=false,
    wifi_only=true,sleep_min=10,sleep_cover="book",page_turn="点击与滑动",shelf_view="grid",
    cache_mib=100,tz_offset_min=480
}
local options={line_spacing={1,2,3},margin={1,2,3},refresh_mode={"清晰","均衡","快速"},
    gc16_every={0,6,8,10,15},footer_mode={0,1,2,3},theme={"custom","compact","standard","large"},
    sleep_min={0,5,10,15,30},sleep_cover={"book","wallpaper","minimal"},page_turn={"点击与滑动","仅点击","仅滑动"},shelf_view={"grid","list"}}
local function validate(c)
    for k,v in pairs(defaults) do assert(type(c[k])==type(v),k) end
    assert(c.base_url:match("^https://[%w%.%-]+:%d+$") or c.base_url:match("^https://[%w%.%-]+$"),"base_url")
    assert(c.device_name:find("%S") and not c.device_name:find("%c"),"device_name")
    assert(c.font_path:match("^/.+%.[to]tf$") and not c.font_path:find("%c"),"font_path")
    for k,r in pairs({font_size={22,76},cache_mib={1,100},tz_offset_min={-840,840}}) do
        assert(c[k]%1==0 and c[k]>=r[1] and c[k]<=r[2],k)
    end
    for k,list in pairs(options) do
        local valid=false
        for _,v in ipairs(list) do if c[k]==v then valid=true end end
        assert(valid,k)
    end
end
local methods={cert_dir="/var/local/pw3-reader"}
local files=setmetatable({},{__mode="k"})
function methods.load(file)
    file=file or path
    local f=io.open(file,"rb")
    local t={}
    if f then local s=f:read("*a"); f:close(); t=J.decode(s) end
    assert(type(t)=="table" and t~=J.null and not J.isarray(t))
    local c={}
    for k,v in pairs(defaults) do c[k]=v; if t[k]~=nil then c[k]=t[k] end end
    validate(c)
    files[c]=file
    return setmetatable(c,{__index=methods})
end
function methods:save(file)
    validate(self)
    return require("userdata").write_json(file or files[self] or path,self)
end
function methods:line_height() return self.font_size+({10,18,28})[self.line_spacing] end
function methods:pad() return ({24,46,80})[self.margin] end
function methods:time(t,format)
    return os.date("!"..(format or "%H:%M"),(t or os.time())+self.tz_offset_min*60)
end
return methods.load(path)
