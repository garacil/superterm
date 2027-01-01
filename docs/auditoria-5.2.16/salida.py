"""Mide un desplazamiento y el tratamiento de LF en una PTY de prueba."""
import copy
import os
import pyte
from pathlib import Path
import re
import sys
import termios

sys.path.insert(0, 'test')
import stlib
stlib.BIN = os.path.abspath('bin/superterm')
home = stlib.fresh_home('salida')
folder = Path(home)
(folder / '.superterm/superterm.ini').write_text('''[ui]
background=none
language=en
desktop_notifications=0
[session]
server=always
autosave=0
autorestore=0
zoomanim=0
[autologin]
shell=/bin/bash
login=0
[class.measure]
cmd=python3 "$HOME/measure.py"
''')
(folder / 'measure.py').write_text(r'''
import os, random, tty
tty.setraw(0)
rng = random.Random(12)
def output(data):
    while data:
        data = data[os.write(1, data):]
def lines(n, mark):
    body = rng.randbytes(n*64).hex().encode()
    output(b''.join(b'\r\n'+body[j:j+128] for j in range(0,len(body),128))+mark)
output(b'READY_TEST')
while True:
    c=os.read(0,1)
    if not c: break
    if c==b'w': lines(60,b'!')
    elif c==b'l': lines(1,b'#')
    elif c==b'f': output(b'\x1b[2J\x1b[Habc\nD\r\nE')
''')
client = stlib.Client(home, args=['--session','prueba'], w=200, h=50)
def collect(key):
    start = len(client._raw)
    client.send(key, .45)
    return bytes(client._raw[start:])

def replay(screen, data):
    # Ensayo fuera de línea. Solo considera huecos de ASCII hexadecimal en
    # la misma fila y con atributos idénticos a los del cursor de escritura.
    stream = pyte.ByteStream(screen)
    out = bytearray()
    last = saved = 0
    for move in re.finditer(rb'\x1b\[(\d+);(\d+)H', data):
        piece = data[last:move.start()]
        stream.feed(piece)
        out.extend(piece)
        seq = move[0]
        y, x = int(move[1])-1, int(move[2])-1
        cur = screen.cursor
        if y == cur.y and 0 < x-cur.x < len(seq) and x < screen.columns:
            cells = [screen.buffer[y][j] for j in range(cur.x, x)]
            if all(len(c.data)==1 and c.data in '0123456789abcdef'
                   and cur.attrs._replace(data=c.data)==c for c in cells):
                seq = ''.join(c.data for c in cells).encode()
                saved += 1
        stream.feed(seq)
        out.extend(seq)
        last = move.end()
    out.extend(data[last:])
    stream.feed(data[last:])
    return saved, bytes(out)

def state(s):
    return (s.cursor.x, s.cursor.y, s.cursor.hidden, s.cursor.attrs, s.mode,
            [[s.buffer[y][x] for x in range(s.columns)] for y in range(s.lines)])

try:
    assert client.wait_until(lambda s:'READY_TEST' in s, 5)
    collect(b'w')
    before = copy.deepcopy(client.screen)
    data = collect(b'l')
    positions = re.findall(rb'\x1b\[\d+;\d+H', data)
    print('ventana', len(data), 'bytes, posiciones', len(positions),
          'bytes en posiciones', sum(map(len, positions)))
    changed, alternative = replay(before, data)
    assert state(before) == state(client.screen)
    print('simulación local, posiciones sustituidas', changed,
          'bytes resultantes', len(alternative), 'mismo estado en pyte')
    collect(b'\x11f')
    print('primera línea en modo completo', repr(collect(b'l')))
    old = termios.tcgetattr(client.fd)
    try:
        for post in (True, False):
            a = termios.tcgetattr(client.fd)
            if post:
                a[1] |= termios.OPOST | termios.ONLCR
            else:
                a[1] &= ~termios.OPOST
            termios.tcsetattr(client.fd, termios.TCSANOW, a)
            print('OPOST',post,'datos', repr(collect(b'f')),
                  'segunda fila',repr(client.screen.display[1][:5]))
            print('daemon', stlib.run_cli(['capture','.'],home).stdout.splitlines()[:3])
    finally:
        termios.tcsetattr(client.fd, termios.TCSANOW, old)
finally:
    client.close()
    stlib.close_all_daemons(home)
print('Comprobación de limpieza de los procesos de prueba')
stlib.report()
