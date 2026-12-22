from menu_build import *
if get('cat '+dest)!=after.read_bytes():raise ValueError(dest)
if get('cat /opt/pw3-ui/menu/home-before.jar')!=before.read_bytes():raise ValueError(before)
remote('cd /opt/pw3-ui/menu && cat > restore.sh && sh -n restore.sh && status framework && status kppmainapp',input=Path('menu_restore.sh').read_text().encode())
