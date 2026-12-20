import base64, http.client, io, ipaddress, json, re, socket, sys
from urllib.parse import urlsplit, quote
from bs4 import BeautifulSoup
from PIL import Image, ImageOps


def fetch(url):
    u = urlsplit(url)
    if (u.scheme not in ('http','https') or u.username is not None
            or not re.fullmatch('[a-z0-9.-]+', u.hostname or '')
            or u.port not in (None, 443 if u.scheme == 'https' else 80)):
        raise ValueError()
    cls = http.client.HTTPSConnection if u.scheme == 'https' else http.client.HTTPConnection
    conn = cls(u.hostname, timeout=5)
    records = socket.getaddrinfo(u.hostname, conn.port, socket.AF_INET, socket.SOCK_STREAM)
    for record in records:
        ip = ipaddress.ip_address(record[4][0])
        if not ip.is_global or ip.is_multicast or ip in ipaddress.ip_network('192.0.0.0/24'):
            raise ValueError()
    # Pin the TCP destination while retaining the original Host and TLS name.
    conn._create_connection = lambda *a, **kw: socket.create_connection(records[0][4], 5)
    try:
        target = (u.path or '/') + ('?' + u.query if u.query else '')
        conn.request('GET', quote(target, safe="/%?=&:+,;@"))
        r = conn.getresponse()
        mime = r.headers.get_content_type()
        if r.status != 200 or mime not in ('text/html','text/plain'):
            raise ValueError()
        data = r.read(2000001)
        if len(data)>2000000:
            raise ValueError()
        return data.decode(r.headers.get_content_charset() or 'utf-8'), mime
    finally:
        conn.close()


def picture(data):
    if not data:
        return None
    with Image.open(io.BytesIO(base64.b64decode(data, validate=True)), formats=['PNG','JPEG']) as im:
        if im.width*im.height>12000000 or max(im.size)>10000:
            raise ValueError()
        rgba = ImageOps.exif_transpose(im).convert('RGBA')
        gray = Image.new('L', rgba.size, 255)
        gray.paste(rgba.convert('L'), mask=rgba.getchannel('A'))
        gray.thumbnail((1072,10000), Image.Resampling.LANCZOS)
        out = io.BytesIO()
        gray.point([round(v/17)*17 for v in range(256)]).save(out, 'PNG')
        return base64.b64encode(out.getvalue()).decode()


def extract(d):
    fmt, body = d['format'], d.get('body','')
    title = author = ''
    if fmt == 'url':
        body, mime = fetch(d['url'])
        fmt = 'html' if mime=='text/html' else 'text'
    if fmt == 'html':
        soup = BeautifulSoup(body,'html.parser')
        meta = soup.find('meta', attrs={'name':'author'})
        author = meta.get('content','') if meta else ''
        heading = soup.title or soup.h1
        title = heading.get_text(strip=True) if heading else ''
        for tag in soup.select('head,title,script,style,nav,aside,footer,form,noscript,template,svg,[hidden]'):
            tag.extract()
        root = soup.article or soup.main or soup.body or soup
        for tag in root.select('br,p,div,section,h1,h2,h3,h4,h5,h6,li,blockquote,tr,pre'):
            tag.insert_before('\n')
            tag.insert_after('\n')
        body = root.get_text()
    elif fmt == 'markdown':
        body = re.sub(r'(?m)^[ \t]*(?:#{1,6}|>|[-+*]|\d+\.)[ \t]+','',body)
        body = re.sub(r'!?\[([^\]\n]*)\]\([^\n)]*\)',r'\1',body)
        body = re.sub(r'(?m)^\x60{3}.*$', '', body)
        body = re.sub(r'(\*\*|__|~~|\x60|\*|_)([^\n]+?)\1',r'\2',body)
    paragraphs = [s.strip() for s in body.splitlines() if s.strip()]
    if not paragraphs or len(paragraphs)>50000:
        raise ValueError()
    return dict(title=(title or paragraphs[0])[:200], author=author[:200],
                paragraphs=paragraphs, image=picture(d.get('image')))


if __name__ == '__main__':
    try:
        print(json.dumps(extract(json.load(sys.stdin.buffer))))
    except Exception:
        sys.exit(1)
