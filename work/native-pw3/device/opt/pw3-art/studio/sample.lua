local draw=dofile("/opt/pw3-art/studio/render.lua")
for _,s in ipairs({"qwen","gpt","gemini","grok","glm"}) do
 draw("/mnt/us/pw3-art/sample-"..s..".png",s,"献给阿尔吉侬的花束","丹尼尔·凯斯","图书","")
end