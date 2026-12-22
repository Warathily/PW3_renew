from context_menu import *
h=parse(before)
f=h.function_headers[9165]
raw=bytearray(before.read_bytes())
b=raw[f.offset:f.offset+f.bytecodeSizeInBytes]
check(len(b)==306 and h.strings[f.functionName]=='ContextMenuItem')
op=h.parser_module
def ins(inst,*a):return bytes([inst.opcode,*a])
def const(r,x):return ins(op.LoadConstString,r)+struct.pack('<H',h.strings.index(x))
check(h.strings[158]=='item' and h.strings[45]=='id' and h.strings[15373]=='isEnabled')
out=bytearray(b[:9])
out+=ins(op.GetByIdShort,12,0,5,158)+ins(op.GetByIdShort,11,12,6,45)
out+=ins(op.GetById,1,12,7,13,60)
out+=ins(op.JmpTrue,7,1)+b[0x6b:0x6f]
# Exact item IDs observed in the live context menu. Reuse existing string literals.
out+=const(1,'browser')
jump=len(out)
out+=ins(op.JStrictEqual,0,11,1)
out+=const(1,'l')+const(2,'e')+ins(op.Add,3,1,2)
for letter in 'ga':
 out+=const(2,letter)+ins(op.Add,3,3,2)
out+=ins(op.Add,3,3,1)
out+=ins(op.JStrictNotEqual,8,11,3)
out[jump+1]=len(out)-jump
out+=b[0x6b:0x6f]
out+=b[9:0x4f]
out+=ins(op.PutNewOwnByIdShort,1,11,238)
out+=b[0x6f:0x73]+b[0x7d:0x7f]+ins(op.Call2,5,6,10,11)+b[0x84:0x89]
# Read asrLabel once. Fall back to accessibilityLabel for undefined or empty.
out+=ins(op.GetById,5,12,8,251,56)
out+=ins(op.JStrictEqual,12,5,10)+const(6,'')+ins(op.JStrictNotEqual,9,5,6)
out+=b[0xb2:0xb7]+b[0xc4:0xd0]
# Preserve the original text and button renderers.
out+=b[0xd0:0x122]+ins(op.Mov,0,0)+b[0x122:]
print('size',len(out),len(b))
n=len(b)-len(out)
check(n>=0 and n%2==0)
out=out[:-2]+ins(op.LoadConstUndefined,10)*(n//2)+out[-2:]
raw[f.offset:f.offset+len(b)]=out
file=work/'filtered.hbc'
file.write_bytes(raw)
hh=HBCReader()
with file.open('rb') as stream:
 hh.read_whole_file(stream)
 ops=list(parse_hbc_bytecode(hh.function_headers[9165],hh))
 text='\n'.join(map(str,ops))
 (work/'render.txt').write_text(text,encoding='utf8')
 check(text.count('<Ret>')==3)
