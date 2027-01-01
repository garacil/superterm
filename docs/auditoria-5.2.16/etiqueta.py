"""Observa el coste de cambiar una etiqueta, con y sin historial."""
import sys, os, time
from pathlib import Path
sys.path.insert(0,'test')
import stlib
stlib.BIN=os.path.abspath('bin/superterm')
home=stlib.fresh_home('etiqueta')
Path(home+'/.superterm/superterm.ini').write_text('''[ui]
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
c=stlib.Client(home,args=['--session','prueba'],w=204,h=45)
try:
    assert c.wait_until(lambda s:'[+]' in s,6)
    for count in (0,4000,21500):
        if count:
            cli('send','.',f'''python3 -c 'print(("X"*198+"\\n")*{count})'; echo FIN_{count}''')
            deadline=time.monotonic()+15
            while time.monotonic()<deadline:
                c.drain(.2)
                if f'FIN_{count}' in cli('capture','.').splitlines(): break
            else: raise RuntimeError('No terminó la salida')
        c.drain(.4)
        print(cli('list','.'))
        for step in range(3):
            c.send(b'\x11e',.3)
            name=f'T{count}{step}'
            c.send(name.encode(),.2)
            offset=len(c._raw)
            t=time.perf_counter()
            c.send(b'\r',.01)
            c.wait_until(lambda s:'['+name+']' in s or not c.alive(),3)
            print('nombre',name,'visible=',('['+name+']' in c.text()),'vivo=',c.alive(),'ms=',round(1000*(time.perf_counter()-t),2),'bytes=',len(c._raw)-offset)
            if not c.alive() or '['+name+']' not in c.text():
                print(c.text()[-560:])
                print('list tras cambio',cli('list'))
                break
finally:
    c.close()
    stlib.close_all_daemons(home)

print("Comprobación de limpieza de los procesos de prueba")
stlib.report()
