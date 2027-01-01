"""Mide una sesión temporal por SSH. Ejecútese como usuario normal."""
import fcntl, json, os, pty, re, select, shlex, struct, subprocess, sys
import termios, time

host = sys.argv[1]
if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*',host): raise ValueError('alias SSH')
n = int(sys.argv[2]) if len(sys.argv)>2 else 1
variant = sys.argv[3] if len(sys.argv)>3 else 'normal'
if variant not in ('normal','--flujo','--inicio'):
    raise ValueError('Usa ALIAS REPETICIONES [--flujo|--inicio]')
flow = variant == '--flujo'
startup = variant == '--inicio'
ssh = ['ssh', '-oBatchMode=yes', '-oStrictHostKeyChecking=yes',
       '-oControlPath=none', '-oConnectTimeout=10']
app = r'''
import os, random, tty, time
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
    if not c or c==b'q': break
    if c==b'w': lines(60,b'!')
    elif c==b's':
        t=time.monotonic()
        for i in range(80):
            time.sleep(max(0,t+(i+1)*.05-time.monotonic()))
            lines(1,b'')
        output(b'$')
    elif c==b'h': lines(4000,b'$')
    elif c.isdigit() or c in b'abcde': lines(1,b'#%&*+,-./:@^_~|'[int(c,16):int(c,16)+1])
    elif c==b'p': output(b'\x1b[2J\x1b[HREADY_TEST')
    else: output(c.upper())
'''
ini = '''[ui]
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
'''
def command(s, data=None, check=True):
    return subprocess.run(ssh+[host,s], input=data, capture_output=True,
                          timeout=25, check=check).stdout.decode().strip()

clock = time.perf_counter
def trial(kind, zipped, rep):
    root=command('mktemp -d /tmp/stmed.XXXXXXXX')
    if not re.fullmatch(r'/tmp/stmed\.[a-zA-Z0-9]{8}',root): raise ValueError(root)
    env=f'export HOME={root} SUPERTERM_INI={root}/none LANG=C.UTF-8; cd "$HOME"; '
    results=[]
    def visit(phase, action, fn):
        rec=dict(mode=kind, compression=zipped, rep=rep, phase=phase)
        master,slave=pty.openpty()
        fcntl.ioctl(slave,termios.TIOCSWINSZ,struct.pack("HHHH",50,200,0,0))
        start=clock()
        proc=subprocess.Popen(ssh+['-oCompression='+zipped,'-v','-tt',host,
              env+"printf 'BEGIN_MEASURE'; exec "+action],
              stdin=slave,stdout=slave,stderr=subprocess.PIPE,
              env=dict(os.environ,TERM='xterm-256color'))
        os.close(slave)
        queries=[]
        def read(trigger=b'', marker=None, pause=.14):
            sent=last=clock()
            buf=b''
            if trigger: os.write(master,trigger)
            while clock()-sent<12:
                ready,_,_=select.select([master],[],[],.01)
                if ready:
                    try: data=os.read(master,65536)
                    except OSError: break
                    if not data: break
                    last=clock()
                    for _ in range((buf[-3:]+data).count(b'\x1b[6n')):
                        os.write(master,[b'\x1b[5;1R',b'\x1b[1;1R',b'\x1b[1;2R'][len(queries)])
                        queries.append(last)
                    buf+=data
                if marker is not None and marker in buf: break
                if marker is None and clock()-last>=pause: break
            if marker is not None and marker not in buf:
                raise RuntimeError((kind,phase,trigger,marker,buf[-120:]))
            return buf,last
        def actions(keys):
            values=[]
            for key in keys:
                trigger=bytes([key])
                marker=trigger.upper()
                if trigger in b'0123456789abcde':
                    j=int(trigger,16)
                    marker=b'#%&*+,-./:@^_~|'[j:j+1]
                sent=clock()
                data,seen=read(trigger, marker)
                rest,_=read(pause=.09)
                values.append([round(1000*(seen-sent),2),len(data)+len(rest)])
            return values
        try:
            head,begin=read(marker=b'BEGIN_MEASURE')
            body,t=(b'',begin) if b'READY_TEST' in head else read(marker=b'READY_TEST')
            tail,end=read(pause=.28)
            rec.update(ssh_ms=round(1000*(begin-start),2),ready_ms=round(1000*(t-begin),2),
                       init_bytes=len(head.split(b'BEGIN_MEASURE',1)[1]+body+tail),
                       cpr_ms=[round(1000*(q-begin),2) for q in queries])
            if kind=='full': read(b'\x11f',pause=.6)
            if not startup: rec['echo']=actions(b'ijklmno')
            if fn=='load':
                read(b'w',b'!')
                read()
                if flow:
                    now=clock()
                    data,arrived=read(b's',b'$')
                    more,_=read(pause=.25)
                    rec['flow_ms']=round((arrived-now)*1000,2)
                    rec['flow_bytes']=len(data)+len(more)
                else:
                    rec['scroll']=actions(b'0123456789abcde')
                if kind=='full': read(b'\x11f',pause=.6)
                if kind!='direct':
                    read(b'p',b'READY_TEST')
                    read()
            if fn=='history':
                read(b'h',b'$')
                read(pause=.5)
                read(b'p',b'READY_TEST')
                read()
            os.write(master,b'q' if kind=='direct' else b'\x11d')
            read(pause=.45)
            _,err=proc.communicate(timeout=10)
            assert proc.returncode==0, proc.returncode
            count=re.search(rb'Transferred: sent (\d+), received (\d+)',err)
            if count: rec['ssh_received']=int(count[2])
            results.append(rec)
        finally:
            os.close(master)
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
    try:
        command(env+'mkdir .superterm && cat > .superterm/superterm.ini',ini.encode())
        command(env+'cat > measure.py',app.encode())
        if startup:
            visit('start','superterm --session measure','')
            for j in range(n):
                for tag in (('normal','acs') if j%2==0 else ('acs','normal')):
                    cmd='superterm attach measure'
                    if tag=='acs':
                        cmd='env SUPERTERM_CLIENT_ENCODING=acs '+cmd
                    visit(tag,cmd,'')
                    results[-1]['rep']=j
        elif kind=='direct':
            visit('start','python3 measure.py','load')
        else:
            visit('start','superterm --session measure','load')
            if not flow and kind=='window' and zipped=='no':
                results[-1]['hist']=int(command(env+'superterm list measure').split()[-2])
                for phase,fn in [('short',''),('fill','history'),('long','')]:
                    visit(phase,'superterm attach measure',fn)
                    if fn!='':
                        results[-1]['hist']=int(command(env+'superterm list measure').split()[-2])
        for row in results:
            print(json.dumps(row),flush=True)
    finally:
        if kind!='direct':
            command(env+'superterm kill measure',check=False)
        command('rm -r -- '+shlex.quote(root))
if startup:
    trial('window','no',0)
    sys.exit()
for rep in range(n):
    modes=[('direct','no'),('window','no'),('full','no'),('window','yes')]
    for mode,z in (modes if rep%2==0 else modes[::-1]):
        trial(mode,z,rep)
