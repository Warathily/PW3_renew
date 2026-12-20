local ffi=require("ffi")
ffi.cdef[[
typedef struct {
 void *opaque;
 uint32_t version,width,height,format,flags,colormap_entries,warning_or_error;
 char message[64];
} png_image;
int png_image_begin_read_from_file(png_image *, const char *);
int png_image_finish_read(png_image *, const void *, void *, int32_t, void *);
void png_image_free(png_image *);
]]
return function(path,f)
    local png=ffi.load("/usr/lib/libpng16.so.16")
    local a=ffi.new("png_image[1]")
    a[0].version=1
    if png.png_image_begin_read_from_file(a,path)==0 then png.png_image_free(a); return false end
    local w,h=a[0].width,a[0].height
    if w<1 or h<1 or w>1072 or h>10000 or w*h>12000000 then png.png_image_free(a); return false end
    a[0].format=0
    local pixels=ffi.new("uint8_t[?]",w*h)
    local ok=png.png_image_finish_read(a,nil,pixels,w,nil)
    png.png_image_free(a)
    if ok==0 then return false end
    local scale=math.max(1,w/f.w,h/(f.h-120))
    local dw,dh=math.floor(w/scale),math.floor(h/scale)
    local row=ffi.new("uint8_t[?]",dw)
    for y=0,dh-1 do
        for x=0,dw-1 do row[x]=pixels[math.floor(y*scale)*w+math.floor(x*scale)] end
        f:blit(math.floor((f.w-dw)/2),y,dw,1,row,dw)
    end
    return true
end
