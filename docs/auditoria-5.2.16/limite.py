"""Reproduce attach real por SSH sin depender de pyte en el remoto."""
import os
import re
import select
import subprocess
import sys
import time

host = sys.argv[1]
if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', host):
    raise ValueError('alias SSH')
ssh = ['ssh', '-oBatchMode=yes', '-oStrictHostKeyChecking=yes',
       '-oControlPath=none', '-oConnectTimeout=10']
ini = '''[ui]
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
cmd=python3 "$HOME/measure.py"
'''
app = r'''
import os, time, tty
tty.setraw(0)
for n in (0,4000,21500):
    if n: os.read(0,1)
    data=(b'X'*198+b'\r\n')*n+b'\x1b[2J\x1b[HREADY_LIMIT'
    while data:
        data=data[os.write(1,data):]
time.sleep(180)
'''

many = sys.argv[2:] == ['--varios']
if many:
    ini = ini.replace('scrollback=25000', 'cols=200\nrows=40')
    app = app.replace('(0,4000,21500)', '(0,10200)')

def run(cmd, data=None, check=True):
    proc = subprocess.run(ssh+[host, cmd], input=data, capture_output=True,
                          timeout=25, check=check)
    return proc.stdout.decode().strip()

root = run('mktemp -d /tmp/stlim.XXXXXXXX')
if not re.fullmatch(r'/tmp/stlim\.[a-zA-Z0-9]{8}', root):
    raise ValueError(root)
env = f'export HOME={root} SUPERTERM_INI={root}/none LANG=C.UTF-8; cd "$HOME"; '

def visit(op):
    cmd = env+'stty rows 45 cols 204 && exec superterm '+op+' prueba'
    proc = subprocess.Popen(ssh+['-tt',host,cmd], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE,env=dict(os.environ,TERM='xterm-256color'))
    seen = b''
    try:
        until = time.monotonic()+12
        detached = False
        while time.monotonic()<until:
            readable,_,_ = select.select([proc.stdout],[],[],.1)
            if not readable:
                if proc.poll() is not None:
                    break
                continue
            data = os.read(proc.stdout.fileno(),65536)
            if not data:
                break
            seen += data
            if b'READY_LIMIT' in seen and not detached:
                proc.stdin.write(b'\x11d')
                proc.stdin.flush()
                detached = True
        status = proc.wait(timeout=4)
        print(op,'marcador=',b'READY_LIMIT' in seen,'salida=',status,
              'timeout=',b'session screen snapshot timed out' in seen)
        if not detached:
            print('final', repr(seen[-160:]))
        return detached
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=5)

try:
    run(env+'mkdir .superterm && cat > .superterm/superterm.ini', ini.encode())
    run(env+'cat > measure.py',app.encode())
    print(run(env+'superterm -V'))
    if not visit('--session'):
        raise RuntimeError('No se pudo crear la sesión')
    if many:
        for i in range(2, 6):
            run(env+'superterm new prueba --class large')
    for step,minimum in enumerate((5, 6, 5) if many else (3900,25000)):
        if many:
            if minimum==6:
                run(env+'superterm new prueba --class large')
                add=[6]
            elif step==2:
                run(env+'superterm close prueba:6')
                add=[]
            else:
                add=range(1,6)
            for i in add:
                run(env+f'superterm send -n prueba:{i} x')
        else:
            run(env+'superterm send -n prueba x')
        for _ in range(10):
            info = run(env+'superterm list prueba')
            if many:
                rows = info.splitlines()[1:]
                if len(rows)==minimum and all('200x40' in r and '10000' in r for r in rows):
                    break
            elif int(info.split()[-2])>=minimum:
                break
        else:
            raise RuntimeError(info)
        print('antes', info if many else info.splitlines()[-1])
        if not visit('attach'):
            # No se descarga el contenido del historial. Se verifica la copia
            # en el HOME desechable del proceso remoto.
            stats = run(env+'''superterm capture prueba:1 --history > muestra.txt &&
                python3 -c 'from pathlib import Path
s=Path("muestra.txt").read_bytes()
print("bytes",len(s),"filas de 198 X",s.splitlines().count(b"X"*198),
      "marcador",b"READY_LIMIT" in s)' ''')
            print('captura del primer panel', stats)
        print('después',run(env+'superterm list prueba').splitlines()[-1])
finally:
    run(env+'superterm kill prueba',check=False)
    run('rm -r -- '+root)
