import io, sys, socket, http.client, base64
from pathlib import Path
from unittest.mock import patch
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from process import extract, picture


class Stream(io.BytesIO):
    def setsockopt(self, *args):
        pass

    def sendall(self, data):
        assert b'Host: example.org' in data

    def makefile(self, *args):
        return io.BytesIO(self.getvalue())


def address(ip):
    return (socket.AF_INET, socket.SOCK_STREAM, 6, '', (ip, 80))


def blocked(fn):
    try:
        fn()
    except ValueError:
        return
    raise AssertionError('Expected rejection')


data = {'format':'url', 'url':'http://example.org/article'}
with patch('socket.getaddrinfo') as dns, patch('socket.create_connection') as connect:
    dns.return_value = [address('1.1.1.1'),address('10.0.0.1')]
    blocked(lambda: extract(data))
    connect.assert_not_called()
    dns.return_value = [address('1.1.1.1')]
    connect.return_value = Stream(b'HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n\r\n'
                                  b'<title>T</title><nav>X</nav><main><p>A</p><p>B</p></main>')
    article = extract(data)
    assert article['title']=='T' and article['paragraphs']==['A','B']
    connect.assert_called_once_with(('1.1.1.1',80),5)
    connect.return_value = Stream(b'HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1/\r\n\r\n')
    blocked(lambda: extract(data))
    assert connect.call_count==2

out = io.BytesIO()
Image.new('L',(10001,1)).save(out,'PNG')
blocked(lambda: picture(base64.b64encode(out.getvalue())))

