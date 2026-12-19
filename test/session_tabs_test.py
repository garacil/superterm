#!/usr/bin/env python3
"""Drive the tab strip through a real viewer, including a zero-pane session."""
import configparser
import os
import socket

import stlib
from stlib import check

home = stlib.fresh_home('session-tabs')
with open(home + '/.superterm/superterm.ini', 'w') as config:
    config.write('[ui]\nlanguage=en\nbackground=none\npalette=mono\n'
                 '[session]\nserver=always\nautorestore=0\n'
                 '[keymap]\nprefix=ctrl-b\n')


def status():
    return client.screen.display[-1]


def wait_tab(name):
    return client.wait_until(lambda _: '[' + name + ']' in status(), 5)


def click(label):
    x = status().index(label) + 1 + len(label) // 2
    point = f'\x1b[<0;{x};{client.h}'
    client.send((point + 'M' + point + 'm').encode(), 0.3)


def session_id(name):
    ini = configparser.ConfigParser()
    ini.read(os.path.join(stlib.sessions_dir(home), name + '.ini'))
    return ini.get('session', 'id')


client = stlib.Client(home, args=['--session', 'alpha'], w=80, h=24)
try:
    check('current session and new tab', wait_tab('alpha') and '[+]' in status())
    alpha_id = session_id('alpha')
    client.send(b"token=RUNNING; echo SHELL_$token\r")
    check('shell ready', 'SHELL_RUNNING' in client.text())
    click('[+]')
    check('plus opens the session dialog',
          client.wait_until(lambda t: 'Session name:' in t, 4))
    client.send(b'\r', 0.3)
    check('new empty session is selected', wait_tab('session') and 'alpha' in status())
    check('old workspace is hidden', 'SHELL_RUNNING' not in client.text())
    check('rename active tab',
          stlib.run_cli(['rename-session', 'session', 'beta'], home).returncode == 0
          and wait_tab('beta') and 'session' not in status())
    click('alpha')
    check('click restores screen', wait_tab('alpha') and 'SHELL_RUNNING' in client.text())
    client.send(b'echo STILL_$token\r')
    check('same shell and daemon', 'STILL_RUNNING' in client.text()
          and session_id('alpha') == alpha_id)
    client.send(b'\x02<', 0.3)
    check('previous wraps using the configured prefix', wait_tab('beta'))
    client.send(b'\x02>', 0.3)
    check('next wraps to alpha', wait_tab('alpha'))
    client.send(b'\x02f', 0.4)
    check('fullscreen hides the tab row',
          client.wait_until(lambda _: '[+]' not in status(), 4))
    client.send(b'\x02>', 0.3)
    check('switch out of fullscreen to an empty desktop', wait_tab('beta'))
    client.send(b'\x02<', 0.4)
    check('return to the fullscreen shell',
          client.wait_until(lambda t: 'STILL_RUNNING' in t and '[+]' not in status(), 4))
    client.send(b'\x02a', 0.4)
    check('new session dialog visible over fullscreen',
          client.wait_until(lambda t: 'Session name:' in t, 4))
    client.send(b'\x1b', 0.5)
    check('cancel restores fullscreen',
          client.wait_until(lambda t: 'Session name:' not in t and '[+]' not in status(), 4))
    client.send(b'\x02f', 0.4)
    check('leave fullscreen', wait_tab('alpha'))
    client.send(b'\x02a', 0.4)
    check('prefix opens new session', 'Session name:' in client.text())
    client.send(b'\r', 0.4)
    check('three sessions', wait_tab('session') and 'beta' in status())
    client.resize(20, 24)
    check('narrow host keeps active tab and navigation',
          '[session]' in status() and '<' in status() and '>' in status())
    click('>')
    check('overflow navigation selects alpha', wait_tab('alpha'))
    client.resize(100, 30)
    check('wide host restores all tabs',
          all(label in status() for label in ('[alpha]', 'beta', 'session', '[+]')))
    check('background rename refreshes without input',
          stlib.run_cli(['rename-session', 'beta', 'delta'], home).returncode == 0
          and client.wait_until(lambda _: 'delta' in status() and 'beta' not in status(), 5))
    check('background close removes the tab',
          stlib.run_cli(['kill', 'session'], home).returncode == 0
          and client.wait_until(lambda _: 'session' not in status(), 5))

    # A legacy viewer owns the target exclusively. Force a real refusal
    # after selection and check that rollback is both visible and usable.
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as exclusive:
        exclusive.settimeout(4)
        exclusive.connect(os.path.join(stlib.sessions_dir(home), 'delta.sock'))
        exclusive.sendall(stlib.raw_frame(stlib.FRAME_ATTACH, -1, b''))
        check('exclusive viewer owns empty target',
              stlib.read_frame(exclusive)[0] == stlib.FRAME_SESSION and
              stlib.read_frame(exclusive)[0] == stlib.FRAME_READY)
        click('delta')
        check('failed switch reports rollback visibly',
              client.wait_until(lambda t: 'previous session' in t and 'restored.' in t, 4))
        client.send(b'\r', 0.3)
        client.send(b'echo BACK_$token\r', 0.5)
        check('original shell still accepts commands',
              wait_tab('alpha') and 'BACK_RUNNING' in client.text())

    client.send(b'\x02d', 0.3)
    check('detach preserves both sessions',
          client.wait_exit() == 0 and len(stlib.session_sockets(home)) == 2)
    client.close()

    client = stlib.Client(home, args=['--attach', 'delta'], env={
        'SUPERTERM': '1', 'SUPERTERM_SESSION_CHAIN': alpha_id,
        'SUPERTERM_ALLOW_NESTED': ''})
    check('nested viewer omits its ancestor', wait_tab('delta') and 'alpha' not in status())
    client.send(b'\x02>', 0.3)
    check('navigation cannot reach ancestor', '[delta]' in status())
    client.send(b'\x02d', 0.3)
    check('nested viewer exits cleanly', client.wait_exit() == 0)
finally:
    client.close()
    stlib.close_all_daemons(home)
stlib.report()
