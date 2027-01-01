#!/usr/bin/env python3
"""Exercise actual exec, including rollback, using disposable server images."""
import configparser
import os
from pathlib import Path
import re
import shlex
import shutil
import socket
import struct
import sys
import time

import stlib
from stlib import check


if not sys.platform.startswith('linux'):
    print('GNU/Linux server upgrades only')
    stlib.report()

ROOT = Path(__file__).resolve().parents[1]
TEST = Path(os.environ.get('SUPERTERM_TEST_BIN', ROOT / 'bin/superterm-test'))
RELEASE = Path(os.environ.get('SUPERTERM_RELEASE_BIN', ROOT / 'bin/superterm'))


def run(stage):
    home = stlib.fresh_home('upgrade')
    app = Path(home, 'superterm')
    stlib.BIN = str(app)
    shutil.copy(TEST, app)
    Path(home, '.superterm/superterm.ini').write_text(
        '[ui]\nlanguage=en\nbackground=none\n[autologin]\nlogin=0\n'
        '[session]\nserver=always\nmultithread=3\nautorestore=0\n')
    side = Path(home, '.superterm/sessions/demo.ini')

    def metadata():
        data = configparser.ConfigParser(interpolation=None)
        data.read(side)
        return dict(data['session'])

    def cli(*args):
        return stlib.run_cli(args, home, env={'LANG': 'C'})

    def replace(src):
        new = app.with_suffix('.next')
        shutil.copy(src, new)
        os.replace(new, app)

    def capture(pane):
        return cli('capture', '-H', 'demo:' + str(pane)).stdout

    def send(pane, text):
        assert cli('send', 'demo:' + str(pane), text).returncode == 0

    def wait_text(pane, pattern):
        deadline = time.monotonic() + 6
        while time.monotonic() < deadline:
            match = re.search(pattern, capture(pane))
            if match:
                return match
            time.sleep(.05)
        raise AssertionError(pattern)

    env = {'SUPERTERM_TESTING': '1', 'SUPERTERM_TEST_DAEMON_STAGE': stage}
    viewer = stlib.Client(home, args=['--session', 'demo'], env=env)
    other = None
    observer = None
    stream = b''

    def read_output():
        nonlocal stream
        frame = stlib.read_frame(observer, timeout=6)
        assert frame is not None, 'observer disconnected during upgrade'
        if frame[0] == stlib.FRAME_OUTPUT and frame[1] == 1:
            stream += frame[2]

    try:
        assert viewer.wait_until(lambda s: '[+]' in s)
        start = metadata()
        pid = start['pid']
        exe = Path('/proc', pid, 'exe')
        original = exe.stat().st_ino
        sock = side.with_suffix('.sock')
        inode = sock.stat().st_ino
        send(1, 'x=FIRST; seq 10300 10500; echo ONE_$$_$x')
        first = wait_text(1, r'ONE_(\d+)_FIRST')[1]
        history = capture(1)
        if not stage:
            check('wrong usage rejected', cli('upgrade').returncode == 2)
            check('abbreviated name refused', cli('upgrade', 'dem').returncode == 1)
            check('same inode is a no-op', cli('upgrade', 'demo').returncode == 0
                  and exe.stat().st_ino == original)
            viewer.send(b'\x11a', .5)
            assert viewer.wait_until(lambda s: '[Tab2]' in s)
        viewer.send(b'\x11v', .6)
        send(2, 'y=SECOND; echo TWO_$$_$y')
        second = wait_text(2, r'TWO_(\d+)_SECOND')[1]
        if not stage:
            other = stlib.Client(home, args=['attach', 'demo'])
            assert other.wait_until(lambda s: '[Tab2]' in s and 'TWO_' + second in s)
            other.drain(.3)
            viewer.drain(.3)
        threads = metadata()['threads']
        replace(TEST if stage else RELEASE)
        if not stage:
            # A different control peer with an unfinished frame may not be
            # discarded to make the upgrade work.
            with socket.socket(socket.AF_UNIX) as blocker:
                blocker.connect(str(sock))
                blocker.sendall(b'\x01')
                r = cli('upgrade', 'demo')
                check('busy daemon refuses transfer', r.returncode == 1
                      and 'busy' in r.stderr and exe.stat().st_ino == original)
            time.sleep(.15)
            observer = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            observer.connect(str(sock))
            observer.sendall(stlib.raw_frame(stlib.FRAME_ATTACH, -1,
                struct.pack('<iiiii', stlib.attach_proto_ver(), 100, 28,
                            stlib.ATTACH_CAP_EVENTS | stlib.ATTACH_CAP_TABS, 0)))
            while True:
                frame = stlib.read_frame(observer, timeout=6)
                assert frame is not None
                if frame[0] == stlib.FRAME_READY:
                    break
            send(2, 'n=0; while [ "$n" -lt 200 ]; do '
                 'printf "UPGRADE_LINE_%04d\\n" "$n"; '
                 'n=$((n+1)); sleep .01; done')
            while b'UPGRADE_LINE_0000' not in stream:
                read_output()
        result = cli('actualizar', 'demo')
        if stage:
            check('fault reported ' + stage, result.returncode == 1 and
                  ('(check)' if stage == 'upgrade-check' else 'resumed') in result.stderr)
            check('original image retained ' + stage, original == exe.stat().st_ino)
        else:
            check('new image actually executing', result.returncode == 0
                  and os.path.samefile(exe, app) and exe.stat().st_ino != original)
            while b'UPGRADE_LINE_0199' not in stream:
                read_output()
            lines = [int(n) for n in re.findall(rb'UPGRADE_LINE_(\d{4})', stream)]
            check('live output crosses exec without loss, duplication or reordering',
                  lines == list(range(200)))
            lines = [int(n) for n in re.findall(r'UPGRADE_LINE_(\d{4})', capture(2))]
            check('server retains every streamed line in history',
                  lines == list(range(200)))
            observer.close()
            observer = None
        now = metadata()
        check('daemon, birth, session and listener unchanged',
              all(now[key] == start[key] for key in ('pid', 'pid_identity', 'id', 'created'))
              and sock.stat().st_ino == inode and threads == now['threads'])
        viewer.send(b'echo LIVE_$$_$y\r', .35)
        live = 'LIVE_' + second + '_SECOND'
        check('original foreground shell and viewer respond',
              viewer.wait_until(lambda text: live in text))
        if other:
            check('peer sees the same output', other.wait_until(lambda text: live in text))
            other.send(b'\x11d', .3)
            assert other.wait_exit() == 0
            other.close()
            other = None
            viewer.send(b'\x11<', .5)
            assert viewer.wait_until(lambda s: '[main]' in s)
            check('hidden history byte-for-byte intact',
                  '10301' in history and capture(1) == history)
            viewer.send(b'\x11d', .35)
            assert viewer.wait_exit() == 0
            viewer.close()
            viewer = None
            replace(TEST)
            r = cli('upgrade', 'demo')
            check('second upgrade, detached', r.returncode == 0
                  and os.path.samefile(exe, app) and metadata()['attached'] == '0')
            viewer = stlib.Client(home, args=['attach', 'demo'])
            assert viewer.wait_until(lambda s: '[main]' in s)
            viewer.send(b'\x11>', .5)
            assert viewer.wait_until(lambda s: '[Tab2]' in s)
            check('split survived attach', 'TWO_' + second in capture(2))
            viewer.send(b'\x11<', .5)
        send(1, 'echo AGAIN_$$_$x')
        wait_text(1, 'AGAIN_' + first + '_FIRST')
        check('first shell retained variables', True)
        if not stage:
            replace(RELEASE)
            send(1, shlex.quote(str(app)) + ' actualizar demo; '
                 'status=$?; printf "PANE_UPGRADE_%s_%s\\n" "$status" "$x"')
            wait_text(1, r'PANE_UPGRADE_0_FIRST')
            check('upgrade invoked inside its own pane keeps the session',
                  os.path.samefile(exe, app) and metadata()['pid'] == pid)
            # A new child must still inherit the session chain after exec.
            assert cli('new', 'demo').returncode == 0
            send(2, 'echo CHAIN_$SUPERTERM_SESSION_CHAIN')
            wait_text(2, 'CHAIN_.*' + start['id'])
            check('new pane gets original session identity', True)
            assert cli('close', 'demo:2').returncode == 0
    finally:
        if observer:
            observer.close()
        if other:
            other.close()
        if viewer:
            viewer.close()
        stlib.close_all_daemons(home)


for fault in ('', 'upgrade-check', 'upgrade-resume'):
    run(fault)
stlib.report()
