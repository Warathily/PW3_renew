local q={samples={},events={},app=app(),state=state()}
assert(q.state=="active")
local function button()cmd("lipc-set-prop -i com.lab126.powerd powerButton 1") end
local function mark()
 q.events[#q.events+1]={t=up(),power=state(),scene=cmd("readlink /tmp/pw3-scenes/current.png"),frame=read("/tmp/pw3-snow-frame")}
end
mark()
q.samples[1]=snap(false)
button()
pause(3800)
mark()
q.samples[2]=snap(false)
pause(20500)
q.samples[3]=snap(false)
mark()
if state()=="screenSaver" then button() end
pause(3600)
q.samples[4]=snap(false)
mark();q.finish=app();q.endstate=state();emit(q)