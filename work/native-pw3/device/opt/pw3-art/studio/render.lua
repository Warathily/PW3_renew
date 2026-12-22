local canvas=dofile("/opt/pw3-art/studio/paint.lua")
local root="/mnt/us/pw3-art/"
return function(path,style,title,author,kind,tag)
 local label,box,shape,pic,finish=canvas(360,540)
 local function info() return tag~="" and kind.." · "..tag or kind end
 if style=="qwen" then
  pic(root.."qwen.png",0,0,360,540,1024,1536)
  label(info(),22,383,233,17,14,23)
  label(title,22,408,312,34,17,73)
  label(author,63,485,227,17,13,24)
 elseif style=="gpt" then
  pic(root.."gpt.png",0,0,360,540,1024,1536)
  box(19,20,6,23,0)
  label(info(),35,19,156,18,14,24)
  label(title,18,54,204,39,19,113)
  label(author,19,172,175,18,14,27)
 elseif style=="gemini" then
  pic(root.."gemini.png",0,0,360,540,1024,1536)
  label(info(),222,178,126,17,13,32)
  local h=label(title,222,218,126,31,16,169)
  box(223,226+h,48,2,0)
  label(author,222,238+h,126,17,13,52)
 elseif style=="grok" then
  pic(root.."grok.png",0,0,360,540,1024,1536)
  label(info(),23,382,127,16,12,20,true)
  label(title,23,405,312,33,17,74,true)
  label(author,65,484,227,17,13,24,true)
 elseif style=="glm" then
  pic(root.."glm.png",0,0,360,540,1024,1536)
  label(info(),21,317,140,18,13,23)
  label(title,20,348,208,34,17,107)
  label(author,22,461,175,18,13,25)
 elseif style=="fish" then
  pic(root.."fish.png",0,0,360,540,1024,1535)
  shape({115,371,260,220,360,127,360,430,250,437,206,465,114,448},1)
  label(info(),230,265,120,17,13,25)
  local h=label(title,169,311,178,34,17,104)
  shape({158,417,332,417},0,2)
  label(author,152,421,136,18,13,29)
 elseif style=="cloud" then
  pic(root.."cloud.png",0,0,360,540,1024,1536)
  box(0,144,159,181,1)
  label(info(),12,148,143,19,14,25)
  label(title,12,181,141,33,16,106)
  box(13,290,65,2,0)
  label(author,12,297,144,18,13,27)
 else
  pic(root.."sea.png",0,0,360,540,1200,1800)
  box(18,14,66,29,0)
  label(kind,28,15,55,21,17,28,true)
  label(tag,93,14,97,22,16,30)
  local height=label(title,17,57,201,41,21,145)
  label(author,19,65+height,312,22,17,29)
 end
 finish(path)
end