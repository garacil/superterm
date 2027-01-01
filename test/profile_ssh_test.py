#!/usr/bin/env python3
"""A profile launches a separate daemon and keeps each window's SSH recipe."""
import configparser
import os
from pathlib import Path
import shutil
import socket
import sys
import threading
import time

import stlib
from stlib import check


home = stlib.fresh_home('ssh-profile')
base = Path(home)
image = base / 'superterm'
shutil.copy(stlib.BIN, image)
stlib.BIN = str(image)
ini = base / '.superterm/superterm.ini'
# Exercise the real structured exec path without network access or credentials.
ssh = base / 'ssh'
ssh.write_text("""#!/bin/sh
echo "CONNECTED_$$ $*"
while read -r line; do echo "REPLY_$$ $line"; done
""")
ssh.chmod(0o755)
env = {'PATH': home + ':' + os.environ['PATH']}
seed = f"""[ui]
background=none
language=en
[session]
default_profile=fleet
server=always
multithread=3
[autologin]
shell=/bin/bash
login=0
[class.remote]
host=example.invalid
user=operator
port=2233
postconnect=default-command
[profile.fleet]
name=fleet
enabled=1
tabs=1
windows=build,logs
focused_window=0
[profile.fleet.window.build]
layout=V:500;L;L
panes=a,b
[profile.fleet.window.build.pane.a]
class=remote
postconnect=superterm attach build-a
[profile.fleet.window.build.pane.b]
class=remote
cmd=superterm attach build-b
[profile.fleet.window.logs]
layout=H:500;L;L
panes=c,d
[profile.fleet.window.logs.pane.c]
class=remote
postconnect=superterm attach logs
[profile.fleet.window.logs.pane.d]
connect={ssh} other.invalid
[profile.off]
enabled=0
windows=
[profile.broken]
tabs=1
windows=start,missing
[profile.broken.window.start]
layout=L
panes=a
[profile.broken.window.start.pane.a]
cmd=touch {home}/unexpected
[profile.broken.window.missing]
layout=L
panes=b
[profile.broken.window.missing.pane.b]
class=unavailable
cmd=touch {home}/wrong-host
"""
ini.write_text(seed)


def cli(*args):
    return stlib.run_cli(args, home, env=env)


def save(viewer, name):
    viewer.send(b'\x11l', .3)
    assert viewer.wait_until(lambda s: 'Profile name:' in s)
    viewer.send(name.encode() + b'\r', .5)
    assert viewer.wait_until(lambda s: 'Profile saved: ' + name in s)
    viewer.send(b'\r', .3)
    config = configparser.ConfigParser(interpolation=None)
    config.read(ini)
    return config


def capture(session, pane, marker):
    end = time.monotonic() + 6
    while time.monotonic() < end:
        r = cli('capture', session + ':' + str(pane))
        if r.returncode == 0 and marker in r.stdout.replace('\n', ''):
            return r.stdout.replace('\n', '')
        time.sleep(.1)
    raise AssertionError((session, marker, r.stdout[:260]))


original = stlib.Client(home, args=['--session', 'original'], w=180, h=42, env=env)
other = None
try:
    assert original.wait_until(lambda s: '[build]' in s)
    capture('original', 1, 'build-a')
    capture('original', 2, 'build-b')
    # Replacing an executable without closing the session must retain the
    # per-pane recipe as well as the live PTYs.
    if sys.platform.startswith('linux'):
        new = image.with_suffix('.next')
        shutil.copy(image, new)
        os.replace(new, image)
        # A concurrent probe momentarily occupies a control slot. The
        # command may retry the explicit busy reply after that peer leaves.
        with socket.socket(socket.AF_UNIX) as probe:
            probe.connect(str(base / '.superterm/sessions/original.sock'))
            probe.sendall(b'\x01')
            timer = threading.Timer(.05, probe.close)
            timer.start()
            try:
                check('short control overlap clears during upgrade',
                      cli('upgrade', 'original').returncode == 0)
            finally:
                timer.join()
    copy = save(original, 'copy')
    for tab, pane, key, value in (
            ('build', 1, 'postconnect', 'superterm attach build-a'),
            ('build', 2, 'cmd', 'superterm attach build-b'),
            ('logs', 1, 'postconnect', 'superterm attach logs'),
            ('logs', 2, 'connect', str(ssh) + ' other.invalid')):
        sec = f'profile.copy.window.{tab}.pane.pane{pane}'
        check(f'{tab}/{pane} keeps {key}', copy.get(sec, key, fallback='') == value)
    for args, code in [
            (['--profile'], 2), (['--profile', 'off'], 1),
            (['--profile', 'absent'], 1), (['--perfil', 'copy', '--sesion'], 2),
            (['--profile', 'copy', '--profile', 'fleet'], 2),
            (['--session', 'original', '--profile', 'copy'], 1)]:
        check('reject ' + ' '.join(args), cli(*args).returncode == code)
    before = ini.read_bytes()
    failed = stlib.Client(home, args=['--profile', 'broken'], env=env)
    try:
        status = failed.wait_exit()
        check('missing hidden class refuses the entire launch before commands',
              status is not None and os.waitstatus_to_exitcode(status) == 1
              and not (base / 'unexpected').exists() and not (base / 'wrong-host').exists())
    finally:
        failed.close()
    other = stlib.Client(home, args=['--sesion', 'again', '--perfil', 'copy'],
                         w=180, h=42, env=env)
    check('explicit profile bypasses picker', other.wait_until(
        lambda s: '[build]' in s and 'build-b' in s))
    for pane, name in [(1, 'build-a'), (2, 'build-b')]:
        old = capture('original', pane, name)
        new = capture('again', pane, name)
        check(name + ' has a new transport with the same destination',
              'operator@example.invalid' in new and old.split()[0] != new.split()[0] and
              'default-command' not in new)
    other.send(b'\x11>', .5)
    assert other.wait_until(lambda s: '[logs]' in s)
    capture('again', 1, 'superterm attach logs')
    capture('again', 2, 'other.invalid')
    check('old workspace is still selected on its own tab',
          'build-a' in capture('original', 1, 'build-a'))
    check('launch leaves configuration alone', ini.read_bytes() == before)
    again = save(other, 'roundtrip')
    check('another save keeps the hidden SSH target',
          again['profile.roundtrip.window.build.pane.pane2']['cmd']
          == 'superterm attach build-b')
    other.send(b'\x11d', .4)
    assert other.wait_exit() == 0
    other.close()
    other = stlib.Client(home, args=['--profile', 'copy'], w=180, h=42, env=env)
    check('English profile-only form names a new daemon',
          other.wait_until(lambda s: '[build]' in s and 'build-a' in s)
          and 'build-b' in capture('copy', 2, 'build-b'))
finally:
    if other:
        other.close()
    original.close()
    stlib.close_all_daemons(home)
stlib.report()
