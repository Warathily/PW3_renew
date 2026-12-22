from pathlib import Path
import sys
out=Path('stage')
out.mkdir(exist_ok=True)
src=Path('before/opt/pw3-art/studio') if '--live' in sys.argv else Path('../deamazon/art-study/studio')
def put(name,s):
 (out/name).write_bytes(s.encode())
def read(name):
 return (src/name).read_text(encoding='utf8')
s=read('settings.lua')
a=s.index(' local f=io.popen',s.index('local function atroot'))
s=s[:a]+s[s.index(' local im=X.XGetImage',a):]
s=s[:s.index('local tick=0')]+Path('events.lua').read_text()
put('settings.lua',s)
s=read('context.sh')
a=s.index(' wait=35')
s=s[:a]+''' wait=35
 if [ "$app" = com.lab126.booklet.settings ]; then
  if [ -n "$ui" ] && kill -0 "$ui" 2>/dev/null; then wait=30; else wait=2; fi
 elif [ "$app" = com.lab126.booklet.reader ] && [ -z "$last" ]; then wait=3
 fi
'''+s[s.index(' lipc-wait-event',a):]
put('context.sh',s)
s=(Path('before') if '--live' in sys.argv else Path('.')).joinpath('usr/sbin/tinyrot').read_text()
a=s.index('while read LINE; do')
s=s[:a]+'''while IFS=' 	' read -r FILE MAXSIZE FILEMAXSIZE EXTRA; do
    case "$FILE" in ''|\\#*) continue ;; esac
    [ -s "$FILE" ] || continue
'''+s[s.index('        if [ "$FILE" = "$MESSAGES_LOG"',a):]
s=s[:s.index('\t\tFILEMAXSIZE=\x60echo $LINE')]+'''    AGGR_FILE=aggregate
    rotate_file
'''+s[s.index('done < $FILES_CONF'):]
put('tinyrot',s)
s=read('snow.sh')
a=s.index(' for round in 1 2 3; do')
put('snow.sh',s[:a]+""" if [ -s /opt/pw3-art/studio/delta.lua ] && [ -x /mnt/us/koreader/luajit ]; then
  /mnt/us/koreader/luajit /opt/pw3-art/studio/animate.lua 2>/tmp/pw3-snow-error && continue
 fi
"""+s[a:])
