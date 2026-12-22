from common import *
import tempfile
folder=Path('menu')
folder.mkdir(exist_ok=True)
dest='/opt/amazon/ebook/booklet/home.jar'
before=folder/'home-before.jar'
after=folder/'home-menu.jar'
def build():
    data=get('cat '+dest)
    if not before.exists():before.write_bytes(data)
    if data!=before.read_bytes() or data!=Path('core/patched/booklet/home.jar').read_bytes():raise ValueError('home.jar changed')
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        root=Path(tmp)
        subprocess.run(['jar','xf',before.resolve()],cwd=root,check=True)
        cls=root/'com/amazon/kindle/home/menu/HomeMenuItemFactory.class'
        buf=cls.read_bytes()
        # r and s build the browser action, t builds the legal action after Settings.
        for seq,count in [('2a b8 0076 3a06 1906 1224 b8 0079 3a07 2b 1907 b8 0080',2),
                          ('2a b8 006e 3a04 1904 122a b8 0079 3a05 2b 1905 b8 0080',1)]:
            block=bytes.fromhex(seq)
            if buf.count(block)!=count:raise ValueError((seq,buf.count(block)))
            buf=buf.replace(block,bytes(len(block)))
        cls.write_bytes(buf)
        subprocess.run(['jar','cfM',after.resolve(),'.'],cwd=root,check=True)
        with tempfile.TemporaryDirectory(dir=folder) as tmp2:
            out=Path(tmp2)
            subprocess.run(['jar','xf',after.resolve()],cwd=out,check=True)
            def readfiles(path):
                return {p.relative_to(path):p.read_bytes() for p in path.rglob('*') if p.is_file()}
            if readfiles(root)!=readfiles(out):raise ValueError('archive')
    code=subprocess.check_output(['javap','-classpath',after,'-p','-c','com.amazon.kindle.home.menu.HomeMenuItemFactory'],text=True)
    section=code[code.index('public static java.util.List<javax.swing.Action> r('):code.index('public static java.util.List<java.util.List<javax.swing.Action>> u(')]
    if 'menu.legal.label' in section or 'menu.experimental.label' in section or section.count('menu.settings.label')!=1 or section.count('nop')!=63:raise ValueError('menu actions')
    print('OK',len(data),after.stat().st_size)
if __name__=='__main__':build()
