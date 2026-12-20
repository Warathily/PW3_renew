local T={}
function T.next(s,i)
    local n=s:byte(i)
    if not n then return end
    if n<128 then return n,i+1 end
    local k=n<224 and 1 or n<240 and 2 or 3
    if n<194 or n>244 then return 65533,i+1 end
    local cp=n%2^(6-k)
    for j=1,k do
        local b=s:byte(i+j)
        if not b or b<128 or b>=192 then return 65533,i+1 end
        cp=cp*64+b-128
    end
    return cp,i+k+1
end
-- Return next byte and codepoint offset. Keep opening and closing marks attached.
function T.line(s,i,o,font,size,width)
    local w,prev,opening,start=0,nil,nil,i
    while i<=#s do
        local cp,j=T.next(s,i)
        local ch=s:sub(i,j-1)
        w=w+font:width(cp,size)
        if w>width and prev then
            if (opening or ("，。、？！；：）》」】,.!?"):find(ch,1,true)) and prev>start then
                return prev,o-1
            end
            break
        end
        opening=("（《「【"):find(ch,1,true)
        prev,i,o=i,j,o+1
    end
    return i,o
end
return T
