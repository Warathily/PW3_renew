local ffi=require("ffi")
ffi.cdef[[
void g_type_init(void);void g_object_unref(void*);
void *cairo_image_surface_create_from_png(const char*);
void *cairo_image_surface_create(int,int,int);
int cairo_surface_status(void*);void cairo_surface_destroy(void*);
void *cairo_create(void*);void cairo_destroy(void*);
void cairo_scale(void*,double,double);void cairo_paint(void*);
void cairo_set_source_surface(void*,void*,double,double);
void cairo_set_source_rgb(void*,double,double,double);
void cairo_move_to(void*,double,double);
void cairo_rectangle(void*,double,double,double,double);void cairo_fill(void*);
int cairo_surface_write_to_png(void*,const char*);
void *pango_cairo_create_layout(void*);
void pango_cairo_show_layout(void*,void*);
void *pango_font_description_from_string(const char*);
void pango_font_description_free(void*);
void pango_font_description_set_absolute_size(void*,double);
void pango_layout_set_font_description(void*,void*);
void pango_layout_set_text(void*,const char*,int);
void pango_layout_set_width(void*,int);void pango_layout_set_wrap(void*,int);
void pango_layout_set_ellipsize(void*,int);void pango_layout_set_height(void*,int);
void pango_layout_get_pixel_size(void*,int*,int*);
]]
local o=ffi.load("libgobject-2.0.so")
o.g_type_init()
local c=ffi.load("libcairo.so")
local p=ffi.load("libpango-1.0.so")
local pc=ffi.load("libpangocairo-1.0.so")

ffi.cdef[[
void cairo_save(void*);void cairo_restore(void*);
void cairo_line_to(void*,double,double);void cairo_close_path(void*);
void cairo_set_line_width(void*,double);void cairo_stroke(void*);
void cairo_translate(void*,double,double);
void cairo_arc(void*,double,double,double,double,double);
unsigned char *cairo_image_surface_get_data(void*);
int cairo_image_surface_get_stride(void*);void cairo_surface_flush(void*);
]]
local cache={}
local font=p.pango_font_description_from_string("STHeiti Bold")
return function(width,height,transient)
 local s=c.cairo_image_surface_create(1,width,height)
 local cr=c.cairo_create(s)
 local l=pc.pango_cairo_create_layout(cr)
 local function color(v)c.cairo_set_source_rgb(cr,v,v,v) end
 local function box(x,y,w,h,v)color(v);c.cairo_rectangle(cr,x,y,w,h);c.cairo_fill(cr) end
 local function shape(pts,v,stroke)
  color(v);c.cairo_move_to(cr,pts[1],pts[2])
  for i=3,#pts,2 do c.cairo_line_to(cr,pts[i],pts[i+1]) end
  if stroke then c.cairo_set_line_width(cr,stroke);c.cairo_stroke(cr) else c.cairo_close_path(cr);c.cairo_fill(cr) end
 end
 local function pic(file,x,y,w,h,sw,sh)
  if not cache[file] then
   local bg=c.cairo_image_surface_create_from_png(file)
   assert(c.cairo_surface_status(bg)==0,file)
   cache[file]=bg
  end
  c.cairo_save(cr);c.cairo_translate(cr,x,y);c.cairo_scale(cr,w/sw,h/sh)
  c.cairo_set_source_surface(cr,cache[file],0,0);c.cairo_rectangle(cr,0,0,sw,sh);c.cairo_fill(cr);c.cairo_restore(cr)
  if transient then c.cairo_surface_destroy(cache[file]);cache[file]=nil end
 end
 box(0,0,width,height,1)
 local w,h=ffi.new("int[1]"),ffi.new("int[1]")
 local function label(str,x,y,width,size,min,limit,white)
  if str=="" then return 0 end
  p.pango_layout_set_ellipsize(l,0);p.pango_layout_set_height(l,-1)
  p.pango_layout_set_width(l,width*1024);p.pango_layout_set_wrap(l,2)
  p.pango_layout_set_text(l,str,-1)
  for z=size,min,-1 do
   p.pango_font_description_set_absolute_size(font,z*1024)
   p.pango_layout_set_font_description(l,font)
   p.pango_layout_get_pixel_size(l,w,h)
   if h[0]<=limit then break end
  end
  if h[0]>limit then
   p.pango_layout_set_height(l,limit*1024);p.pango_layout_set_ellipsize(l,3)
   p.pango_layout_get_pixel_size(l,w,h)
  end
  local v=white and 1 or 0
  c.cairo_set_source_rgb(cr,v,v,v);c.cairo_move_to(cr,x,y)
  pc.pango_cairo_show_layout(cr,l)
  return h[0]
 end

 local function finish(path,send)
  if path then assert(c.cairo_surface_write_to_png(s,path)==0) end
  if send then
   c.cairo_surface_flush(s)
   local data=c.cairo_image_surface_get_data(s)
   local buf=ffi.new("unsigned char[?]",width*height)
   for i=0,width*height-1 do local j=i*4;buf[i]=math.floor((data[j]*29+data[j+1]*150+data[j+2]*77)/256) end
   send(buf,width,height)
  end
  o.g_object_unref(l);c.cairo_destroy(cr);c.cairo_surface_destroy(s)
 end
 return label,box,shape,pic,finish
end