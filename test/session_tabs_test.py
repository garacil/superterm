#!/usr/bin/env python3
"""Tabs share one session. Each tab owns its windows, focus and PTYs."""
import configparser
import os

import stlib
from stlib import check

home = stlib.fresh_home('session-tabs')
path = home + '/.superterm/superterm.ini'
with open(path, 'w') as config:
    config.write('[ui]\nlanguage=en\nbackground=none\npalette=mono\n'
                 '[session]\nserver=always\nautorestore=0\nmultithread=3\n'
                 '[keymap]\nprefix=ctrl-b\n')


def status():
    return client.screen.display[-1]


def wait_tab(name):
    return client.wait_until(lambda _: '[' + name + ']' in status(), 5)


def click(label):
    x = status().index(label) + 1 + len(label) // 2
    point = f'\x1b[<0;{x};{client.h}'
    client.send((point + 'M' + point + 'm').encode(), 0.3)


def chord(key):
    client.send(b'\x02' + key.encode(), 0.35)


def identity():
    ini = configparser.ConfigParser()
    ini.read(os.path.join(stlib.sessions_dir(home), 'alpha.ini'))
    return ini.get('session', 'id')


def windows():
    data = stlib.run_cli(['list', 'alpha'], home, env={'LANG': 'C'})
    return [line for line in data.stdout.splitlines() if line and line[0].isdigit()]


def flags():
    return [row.split()[-1] for row in windows()]


def detach():
    chord('d')
    check('viewer detaches cleanly', client.wait_exit() == 0)
    client.close()


client = stlib.Client(home, args=['--session', 'alpha'], w=96, h=26)
try:
    check('initial tab belongs to alpha', wait_tab('main') and '[+]' in status())
    alpha = identity()
    client.send(b"token=RUNNING; echo SHELL_$token\r")
    check('shell ready', 'SHELL_RUNNING' in client.text())
    # End marker can be written only after the daemon drains the hidden PTY.
    client.send(b"(sleep 1; yes . | head -c 100000; touch ~/done; echo BG_$token)&\r", 0.1)
    click('[+]')
    check('plus opens a shell inside alpha', wait_tab('Tab2') and
          len(stlib.session_sockets(home)) == 1 and identity() == alpha)
    check('old workspace is hidden', 'SHELL_RUNNING' not in client.text())
    chord('e')
    check('rename dialog', 'Tab name:' in client.text())
    client.send(b'workshop9\r', 0.5)
    check('eight character name', wait_tab('workshop') and 'workshop9' not in status())
    check('background PTY keeps draining', client.wait_until(
        lambda _: os.path.exists(home + '/done'), 6))
    click('main')
    check('click restores background output', wait_tab('main') and
          client.wait_until(lambda t: 'BG_RUNNING' in t, 4))
    client.send(b'echo STILL_$token\r')
    check('same shell after switching', 'STILL_RUNNING' in client.text())
    chord('<')
    check('previous wraps using configured prefix', wait_tab('workshop'))
    chord('{')
    check('move active tab left', '[workshop]' in status() and
          status().index('[workshop]') < status().index('main'))
    chord('}')
    check('move active tab right', status().index('main') < status().index('[workshop]'))
    chord('v')
    check('split belongs to this tab', len(windows()) == 2)
    chord(',')
    client.send(b'SIDE\r', 0.5)
    # Drag the newly opened (smaller) window by its title.
    y, line = next((y, line) for y, line in enumerate(client.screen.display)
                   if 'SIDE' in line)
    x = line.index('SIDE')
    client.send(f'\x1b[<0;{x+1};{y+1}M'.encode(), 0.15)
    client.send(f'\x1b[<32;{x+5};{y+3}M'.encode(), 0.15)
    client.send(f'\x1b[<0;{x+5};{y+3}m'.encode(), 0.5)
    check('window moved', 'SIDE' in client.screen.display[y+2][x+4:])
    chord('-')
    check('icon on workshop', 'M' in flags()[1])
    chord('>')
    check('main has one window and no parked icon', wait_tab('main') and
          len(windows()) == 1 and 'SIDE' not in client.text() and 'M' not in flags()[0])
    chord('z')
    check('main maximized', 'Z' in flags()[0])
    click('workshop')
    check('minimized state survives other tab zoom', wait_tab('workshop') and
          len(windows()) == 2 and 'M' in flags()[1] and 'Z' not in flags()[0])
    chord('a')
    check('third tab starts clean', wait_tab('Tab3') and len(windows()) == 1)
    client.resize(20, 26)
    check('narrow host exposes arrows', '[Tab3]' in status() and '<' in status())
    click('>')
    check('overflow wraps to main', wait_tab('main') and 'Z' in flags()[0])
    client.resize(96, 26)
    chord('<')
    chord('u')
    check('close asks before killing programs', 'Close this tab' in client.text())
    client.send(b'\x1b', 0.4)
    check('cancel keeps the tab', wait_tab('Tab3'))
    chord('u')
    client.send(b'y', 0.4)
    check('close removes just one tab', wait_tab('workshop') and 'Tab3' not in status())
    chord('l')
    client.send(b'work\r', 0.5)
    check('save confirmation visible', 'Profile saved: work' in client.text())
    client.send(b'\r', 0.3)
    ini = configparser.ConfigParser(interpolation=None)
    ini.read(path)
    check('profile includes ordered tabs and selection',
          ini['profile.work']['windows'] == 'main,workshop' and
          ini['profile.work']['focused_window'] == '1')
    side = ini['profile.work.window.workshop.pane.pane2']
    check('profile stores hidden zoom and moved icon',
          ini['profile.work.window.main.pane.pane1']['zoom'] == '1' and
          side['min'] == '1' and side['icon_slot'] == '0' and
          side['title'] == 'SIDE' and side.getint('bx') == 20 and side.getint('by') == 6)
    detach()
    client = stlib.Client(home, args=['--attach', 'alpha'], w=96, h=26)
    check('reattach keeps selection and daemon', wait_tab('workshop') and identity() == alpha)
    peer = stlib.Client(home, args=['--attach', 'alpha'], w=96, h=26)
    try:
        check('second viewer gets both tabs', peer.wait_until(
            lambda t: '[workshop]' in t and 'main' in t, 5))
        chord('<')
        check('live tab switch reaches both viewers', wait_tab('main') and
              peer.wait_until(lambda t: '[main]' in t and 'STILL_RUNNING' in t, 5))
        peer.send(b'\x02d', 0.3)
        check('second viewer detaches', peer.wait_exit() == 0)
    finally:
        peer.close()
    detach()
    stlib.close_all_daemons(home)
    client = stlib.Client(home, args=['--session', 'alpha'], w=96, h=26)
    check('fresh daemon restores saved tab and two windows',
          wait_tab('workshop') and identity() != alpha and len(windows()) == 2 and
          'M' in flags()[1])
    chord('+')
    check('restore icon to moved position', 'SIDE' in client.screen.display[y+2][x+4:])
    click('main')
    check('hidden zoom survives restart', wait_tab('main') and len(windows()) == 1
          and 'Z' in flags()[0])
    chord('f')
    check('fullscreen hides row', client.wait_until(lambda _: '[+]' not in status(), 4))
    chord('>')
    check('switch out of fullscreen', wait_tab('workshop'))
    chord('<')
    check('return to fullscreen', client.wait_until(lambda _: '[+]' not in status(), 4))
    chord('f')
    check('leave fullscreen', wait_tab('main'))
    detach()
finally:
    client.close()
    stlib.close_all_daemons(home)

# Start a profile with one disabled tab and no explicit pane rectangles.
home = stlib.fresh_home('tab-classes')
with open(home + '/.superterm/superterm.ini', 'w') as config:
    config.write("""[ui]
background=none
language=en
[session]
server=always
autosave=0
autorestore=0
default_profile=work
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
cmd=echo ACTIVO > "$HOME"/unexpected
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
""")
client = stlib.Client(home, args=['--session', 'fixture'], w=100, h=32)
try:
    def pane_info():
        return stlib.run_cli(['list', 'fixture'], home).stdout.splitlines()[1:]

    check('profile starts at its first enabled tab', wait_tab('normal'))
    client.send(b'\x112', .6)
    check('disabled tabs neither spawn a command nor consume a slot',
          wait_tab('split') and 'off' not in status() and
          not os.path.exists(home + '/unexpected'))
    sizes = pane_info()
    check('hidden panes use the split rectangles',
          len(sizes) == 2 and '45x27' in sizes[0] and '46x27' in sizes[1])
    client.send(b'\x113', .6)
    check('hidden pane inherits class history', wait_tab('hist') and
          pane_info()[0].split()[-2] == '3')
    added = stlib.run_cli(['new', 'fixture', '--class', 'small'], home)
    client.drain(.7)
    check('new pane inherits class history', added.returncode == 0 and
          len(pane_info()) == 2 and pane_info()[1].split()[-2] == '3')
finally:
    client.close()
    stlib.close_all_daemons(home)
stlib.report()
