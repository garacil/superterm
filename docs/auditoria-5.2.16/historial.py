"""Prueba de reconexión con dos tamaños de historial en PTY aisladas."""
import os, sys, time
from pathlib import Path
sys.path.insert(0,'test')
import stlib
stlib.BIN=os.path.abspath('bin/superterm')
home=stlib.fresh_home('history')
folder=Path(home)
(folder/'.superterm/superterm.ini').write_text('''[ui]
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
[class.large]
scrollback=25000
''')
def cli(*args):
    r=stlib.run_cli(args,home,env={'LANG':'C'})
    assert r.returncode==0,(args,r.stderr)
    return r.stdout
def visit(create=False):
    a=['--session' if create else 'attach','prueba']
    c=stlib.Client(home,args=a,w=204,h=45,env={'SUPERTERM_DEBUG':home+'/audit.log',
                                               'SUPERTERM_DEBUG_FULL':'0'})
    try:
        shown=c.wait_until(lambda s:'[+]' in s or not c.alive(),7)
        print(a[0], 'interfaz=', '[+]' in c.text(), 'vivo=', c.alive())
        if c.alive(): c.send(b'\x11d',.3)
        print('exit=',c.wait_exit())
    finally: c.close()
try:
    visit(True)
    for count in (4000,21500):
        cli('send','.',f'''python3 -c 'print(("X"*198+"\\n")*{count})'; echo FIN_{count}''')
        deadline=time.monotonic()+15
        while time.monotonic()<deadline:
            time.sleep(.2)
            if f'FIN_{count}' in cli('capture','.').splitlines(): break
        else: raise RuntimeError('No terminó la salida')
        print(cli('list','.'))
        visit()
        print('Sigue disponible:',cli('list','.').splitlines()[-1])
    print('\n'.join(x for x in (folder/'audit.log').read_text().splitlines() if 'attach:' in x)[-1100:])
finally: stlib.close_all_daemons(home)

print("Comprobación de limpieza de los procesos de prueba")
stlib.report()
