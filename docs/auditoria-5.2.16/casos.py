"""Pruebas funcionales aisladas. Desde la raíz de una copia compilada."""
import os, sys, time, pathlib, configparser, subprocess
sys.path.insert(0,'test')
import stlib
stlib.BIN = os.path.abspath('bin/superterm')
base='''[ui]
background=none
language=en
[autologin]
shell=/bin/bash
login=0
[session]
server=always
autosave=0
autorestore=0
'''
def start(extra='',name='prueba'):
    global home,folder,client,ini
    home=stlib.fresh_home('audit')
    folder=pathlib.Path(home)
    ini=folder/'.superterm/superterm.ini'
    ini.write_text(base+extra)
    client=stlib.Client(home,args=['--session',name],w=100,h=32)
    assert client.wait_until(lambda s:'[+]' in s,6),client.text()
    client.drain(.45)
def end():
    client.close()
    stlib.close_all_daemons(home)
def cli(*args,stdin=''):
    r=stlib.run_cli(args,home,env={'LANG':'C'},stdin=stdin)
    print(*[s.replace(home,'$HOME') for s in args],'=>',r.returncode, r.stdout.rstrip()[:420].replace(home,'$HOME'),r.stderr.replace(home,'$HOME')[:230])
    return r
start('[class.small]\nscrollback=3\ncmd=seq 1 80\n', 'history')
try:
    cli('list')
    cli('list','history')
    cli('capture','history')
    cli('send','.', 'n')
    cli('send','.', 'key')
    cli('send','.', '--','-',stdin='')
    cli('send','.', '-K','Enter')
    cli('capture','.', '-L','1')
    cli('capture','.', '--lines','4294967297')
    cli('capture','.:4294967297','--lines','1')
    cli('resize','.', 'axb')
    cli('capture','.', '-o',str(folder/'missing'/'a.txt'))
    cli('capture','.', '-o','/dev/full')
    time.sleep(1.05)
    cli('new','.', '--class','small','--right')
    client.drain(.7)
    cli('list')
    cli('list','.')
    cli('organize','.', 'tile')
    cli('list','.')
    cli('close','.:2')
    cli('new','.', '--down')
    cli('organize','.', 'tile')
    cli('list','.')
    cli('close','.:2')
    cli('rename','.:1','a'*21+'ñ')
    raw=subprocess.check_output([stlib.BIN,'list','.'],
            env=dict(os.environ, HOME=home, SUPERTERM_INI=home+'/no-sys.ini'))
    print('list . en bytes', repr(raw.splitlines()[1][:35]))
    try:
        raw.decode('utf-8')
    except UnicodeDecodeError as err:
        print(err)
    cli('rename','.:1','"Ejemplo"')
    client.drain(.4)
    client.send(b'\x11l',.4)
    client.send(b'titlecheck\r',.55)
    cfg=configparser.ConfigParser(interpolation=None)
    cfg.read(ini)
    print('title literal INI', cfg.get('profile.titlecheck.window.main.pane.pane1','title',fallback='?'))
    client.send(b'\r',.4)
    client.send(b'\x11k',.65)
    cli('list','.')
    out=folder/'out.txt'
    out.write_text('PREVIO')
    cli('capture','.', '-o',str(out))
    print('antes PREVIO, después',repr(out.read_text()[:20]))
finally: end()
start('''default_profile=work
[profile.work]
tabs=1
windows=normal,off,split,hist
[class.small]
scrollback=3
cmd=seq 1 80
[profile.work.window.normal]
layout=V:500;L;L
panes=a,b
deskw=100
deskh=30
[profile.work.window.off]
enabled=0
layout=L
panes=p
[profile.work.window.off.pane.p]
cmd=echo ACTIVO > "$HOME"/marca
[profile.work.window.split]
layout=V:500;L;L
panes=a,b
deskw=100
deskh=30
[profile.work.window.hist]
layout=L
panes=p
[profile.work.window.hist.pane.p]
class=small
''')
try:
    print('barra',client.screen.display[-1])
    print('pestaña off, marca', (folder/'marca').read_text() if (folder/'marca').exists() else '-')
    cli('list','.')
    # La revisión inicial también asignaba una posición a la pestaña desactivada.
    for index in ('34' if 'off' in client.screen.display[-1] else '23'):
        client.send(b'\x11'+index.encode('ascii'),.6)
        print('barra',client.screen.display[-1])
        cli('list','.')
finally: end()

print("Comprobación de limpieza de los procesos de prueba")
stlib.report()
