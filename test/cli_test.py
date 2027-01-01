#!/usr/bin/env python3
"""superterm test: bilingual CLI (list/send/capture/kill, help, exit codes)."""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))
import stlib
from stlib import check, run_cli

HOME = stlib.fresh_home('cli')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(ROOT, 'VERSION'), encoding='ascii') as version_file:
    EXPECTED_VERSION = version_file.read().strip()

# ---- release identity: every public spelling comes from VERSION ----
for version_args in (['version'], ['--version'], ['-V']):
    r = run_cli(version_args, HOME, env={'LANG': 'C'})
    check(' '.join(version_args) + ' reports VERSION exactly',
          r.returncode == 0 and
          r.stdout == 'superterm ' + EXPECTED_VERSION + '\n' and
          r.stderr == '')
# The binary reads VERSION through a generated include, so it can never drift.
# The README and the changelog are prose, so their agreement is asserted here
# rather than trusted.
def file_text(*parts):
    with open(os.path.join(ROOT, *parts), encoding='utf-8') as handle:
        return handle.read()


README = file_text('README.md')
check('the README title and download link match VERSION',
      README.startswith('# superterm ' + EXPECTED_VERSION + '\n') and
      '**[Download ' + EXPECTED_VERSION + ']' in README)
check('the changelog opens with VERSION',
      file_text('CHANGELOG.md').split('\n')[2].startswith(
          '## ' + EXPECTED_VERSION + ' '))

r = run_cli(['--help'], HOME, env={'LANG': 'C'})
check('--help reports VERSION in its first line',
      r.returncode == 0 and
      r.stdout.splitlines()[0] == 'superterm ' + EXPECTED_VERSION +
      ' - detachable terminal sessions for GNU/Linux and macOS')

# ---- help and usage errors (no sessions) ----
r = run_cli(['--help'], HOME, env={'LANG': 'C'})
check('--help exits 0', r.returncode == 0)
check('--help is English by default', 'Usage:' in r.stdout)
r = run_cli(['--ayuda'], HOME)
check('--ayuda exits 0', r.returncode == 0)
r = run_cli(['help', 'send'], HOME, env={'LANG': 'C'})
check('help send shows send help', 'send' in r.stdout and '-n' in r.stdout)
r = run_cli(['sned'], HOME)
check('unknown command exit 2', r.returncode == 2)
check('unknown command on stderr', 'sned' in r.stderr)
r = run_cli(['list'], HOME)
check('list with no sessions exit 1', r.returncode == 1)
r = run_cli(['send'], HOME)
check('send without target exit 2', r.returncode == 2)
r = run_cli(['capture'], HOME)
check('capture without target exit 2', r.returncode == 2)

# ---- Spanish via config ----
os.makedirs(HOME + '/.superterm', exist_ok=True)
with open(HOME + '/.superterm/superterm.ini', 'w') as f:
    f.write('[ui]\nlanguage=es\n')
r = run_cli(['--help'], HOME)
check('help follows config language (es)', 'Uso:' in r.stdout)
r = run_cli(['listar'], HOME)
check('spanish command accepted', r.returncode == 1)
check('spanish error message', 'sesiones' in r.stderr or 'sesiones' in r.stdout)
os.remove(HOME + '/.superterm/superterm.ini')

# ---- fallback via LANG with no config ----
r = run_cli(['--help'], HOME, env={'LANG': 'es_ES.UTF-8'})
check('LANG=es fallback', 'Uso:' in r.stdout)
r = run_cli(['--help'], HOME, env={'LANG': 'C'})
check('LANG=C stays English', 'Usage:' in r.stdout)

def write_config(language):
    with open(HOME + '/.superterm/superterm.ini', 'w') as config:
        config.write('[ui]\n'
                     f'language={language}\n'
                     'palette=color\n'
                     'background=none\n'
                     '[session]\n'
                     'server=always\n'
                     'autosave=0\n'
                     'autorestore=0\n')


write_config('en')

# ---- set up a genuinely detached session ----
c = stlib.Client(HOME, w=100, h=28)
c.drain(2.0)
c.send(b'seq 1 120\r', 1.2)
c.send(b'\x11', 0.4)
c.send(b'd', 0.9)
c.send(b'\r', 1.5)
time.sleep(0.6)
c.close()
socks = stlib.session_sockets(HOME)
check('detached session for CLI', len(socks) == 1)
SES = os.path.basename(socks[0])[:-5]

# ---- list ----
r = run_cli(['list'], HOME)
check('list sessions exit 0', r.returncode == 0)
check('list shows session', SES in r.stdout)
check('list shows clients column', 'CLIENTS' in r.stdout or
      'CLIENTES' in r.stdout)
r = run_cli(['list', SES], HOME)
check('list panes exit 0', r.returncode == 0)
check('list panes has TYPE local', 'local' in r.stdout)
check('list panes has size', 'x' in r.stdout)
write_config('es')
r = run_cli(['listar', SES], HOME)
check('listar panes in Spanish', 'TITULO' in r.stdout or 'PANEL' in r.stdout)
write_config('en')

# ---- send + capture (full round trip via CLI) ----
r = run_cli(['send', '.', 'echo', 'CLI_TOKEN_7'], HOME)
check('send exit 0', r.returncode == 0)
time.sleep(0.8)
r = run_cli(['capture', '.'], HOME)
check('capture visible exit 0', r.returncode == 0)
check('capture sees sent text', 'CLI_TOKEN_7' in r.stdout)
r = run_cli(['capture', '.', '--history'], HOME)
check('capture history includes scrollback',
      any(l.strip() == '1' for l in r.stdout.splitlines()))
r = run_cli(['capturar', '.', '--lineas', '5'], HOME)
check('capturar --lineas exact', len(r.stdout.splitlines()) == 5)
out = HOME + '/cap.txt'
r = run_cli(['capture', '.', '-o', out], HOME)
check('capture -o writes file', r.returncode == 0 and
      os.path.exists(out) and 'CLI_TOKEN_7' in open(out).read())
check('capture -o keeps stdout clean', r.stdout == '')

os.chmod(out, 0o640)
os.symlink('cap.txt', out + '.link')
r = run_cli(['capture', '.', '-o', out + '.link'], HOME)
check('capture preserves relative link and target mode',
      r.returncode == 0 and os.path.islink(out + '.link') and
      os.stat(out).st_mode & 0o777 == 0o640)
with open(out, 'w') as f:
    f.write('PREVIO')
r = run_cli(['capture', '.:4294967297', '-o', out], HOME)
check('oversized pane cannot alias 1 or truncate destination',
      r.returncode == 1 and open(out).read() == 'PREVIO')
for path in [HOME + '/absent/out'] + (['/dev/full'] if os.path.exists('/dev/full') else []):
    r = run_cli(['capture', '.', '-o', path], HOME)
    check('controlled capture error for ' + os.path.basename(path),
          r.returncode == 1 and 'superterm:' in r.stderr)
for args in (['capture', '.', '--lines', '4294967297'],
             ['capture', '.', '-L', '1'], ['send', '.', '-K', 'Enter'],
             ['resize', '.', 'axb']):
    check('usage error for ' + ' '.join(args), run_cli(args, HOME).returncode == 2)
for args in (['n'], ['key'], ['--', '-']):
    check('literal send ' + ' '.join(args),
          run_cli(['send', '-n', '.'] + args, HOME, stdin='').returncode == 0)
time.sleep(.3)
check('literal characters reached the shell', 'nkey-' in run_cli(['capture', '.'], HOME).stdout)
run_cli(['send', '.', '-k', 'C-c'], HOME)

# ---- send with keys and without newline ----
r = run_cli(['send', '-n', '.', 'partial'], HOME)
check('send -n exit 0', r.returncode == 0)
r = run_cli(['send', '.', '-k', 'C-c'], HOME)
check('send -k C-c exit 0', r.returncode == 0)
r = run_cli(['send', '.', '-k', 'NoSuchKey'], HOME)
check('unknown key exit 2', r.returncode == 2)

# ---- raw stdin ----
r = run_cli(['send', SES + ':1', '-'], HOME, stdin='echo VIA_STDIN\r')
check('send stdin exit 0', r.returncode == 0)
time.sleep(0.8)
r = run_cli(['capture', '.'], HOME)
check('stdin text arrived', 'VIA_STDIN' in r.stdout)

# ---- bad targets ----
r = run_cli(['send', 'nada:1', 'x'], HOME)
check('bad session exit 1', r.returncode == 1)
r = run_cli(['send', SES + ':9', 'x'], HOME)
check('bad pane exit 1', r.returncode == 1)

# ---- pane title, timestamp and split direction ----
created = run_cli(['list'], HOME).stdout.splitlines()[-1].split()[-2:]
time.sleep(1.05)
title = 'a' * 21 + 'ñ'
check('rename accepts multibyte title', run_cli(['rename', '.:1', title], HOME).returncode == 0)
check('list keeps the complete last character', title in run_cli(['list', '.'], HOME).stdout)
for option in ('--right', '--down'):
    check('create ' + option, run_cli(['new', '.:1', option], HOME).returncode == 0)
    run_cli(['organize', '.', 'tile'], HOME)
    sizes = [(int(x), int(y)) for x, y in re.findall(
        r'(\d+)x(\d+)', run_cli(['list', '.'], HOME).stdout)]
    check('tile follows ' + option, len(sizes) == 2 and
          all((w < 60 and h >= 20) if option == '--right' else (w > 60 and h < 20)
              for w, h in sizes))
    run_cli(['close', '.:2'], HOME)
check('created timestamp unchanged after edits',
      created == run_cli(['list'], HOME).stdout.splitlines()[-1].split()[-2:])

# ---- kill ----
r = run_cli(['kill'], HOME)
check('kill without name exit 2', r.returncode == 2)
r = run_cli(['matar', SES], HOME)
check('matar session exit 0', r.returncode == 0)
time.sleep(0.5)
check('session gone after kill', stlib.session_sockets(HOME) == [])

stlib.report()
