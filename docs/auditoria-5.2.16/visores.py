"""Compara dos clientes del mismo daemon antes y después de salir de 1049."""
import os
import sys
from pathlib import Path
sys.path.insert(0, 'test')
import stlib
stlib.BIN = os.path.abspath('bin/superterm')
home = stlib.fresh_home('visores')
folder = Path(home)
(folder / '.superterm/superterm.ini').write_text('''[ui]
background=none
language=en
desktop_notifications=0
[session]
server=always
autosave=0
autorestore=0
[autologin]
shell=/bin/bash
login=0
[class.alterna]
cmd=python3 "$HOME/alt.py"
''')
(folder / 'alt.py').write_text(r'''
import os, tty
tty.setraw(0)
os.write(1,b'\x1b[2J\x1b[Habc\x1b[?1049hTEMPORAL')
os.read(0,1)
os.write(1,b'\x1b[?1049lX')
os.read(0,1)
''')
clients = []
try:
    for mode in ('--session', 'attach'):
        c = stlib.Client(home, args=[mode,'prueba'], w=100, h=32)
        clients.append(c)
        assert c.wait_until(lambda s:'TEMPORAL' in s, 5), c.text()
        print(mode, 'TEMPORAL')
    clients[0].send(b'x', .45)
    for i,c in enumerate(clients):
        c.drain(.5)
        print('Cliente',i+1, [s for s in c.screen.display if 'bc' in s])
    print('Daemon', stlib.run_cli(['capture','.'],home).stdout.splitlines()[0])
finally:
    for c in clients:
        c.close()
    stlib.close_all_daemons(home)
print('Comprobación de limpieza de los procesos de prueba')
stlib.report()
