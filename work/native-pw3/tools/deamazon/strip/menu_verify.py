from common import *
folder=Path('menu')
for path,name in [('/app/KPPMainApp/js/KPPMainApp.js.hbc','filtered.hbc'),('/opt/amazon/ebook/booklet/home.jar','home-menu.jar'),('/opt/pw3-ui/menu/before.hbc','before.hbc'),('/opt/pw3-ui/menu/home-before.jar','home-before.jar')]:
    expected=(folder/name).read_bytes()
    for attempt in range(2):
        if get('cat '+path)==expected:break
    else:raise ValueError(path)
    print('Matched',path)
remote('cd /opt/pw3-ui/menu && sh -n restore-all.sh && status framework && status kppmainapp')
