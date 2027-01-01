#!/usr/bin/env python3
"""Render managed wiki pages from one committed source revision; no push."""
import argparse
from pathlib import Path
import posixpath
import re
import subprocess
from urllib.parse import quote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
REPO = 'https://github.com/garacil/superterm'
PAGES = {
    'README.md': 'Home',
    'docs/CLI.md': 'CLI',
    'docs/CONFIGURATION.md': 'Configuration',
    'docs/SSH_SERVER.md': 'SSH',
    'docs/SSH_QUICKSTART.md': 'SSH-Quickstart',
    'docs/TABS.md': 'Tabs',
    'docs/LIVE_UPGRADE.md': 'Live-Upgrade',
    'docs/validation/LIVE_UPGRADE_20270101.md': 'Live-Upgrade-Validation',
    'docs/BUILDING.md': 'Development',
    'docs/DEBUGGING.md': 'Troubleshooting',
}
LINK = re.compile(r'(!?)\[([^\]]*)\]\(([^)]+)\)')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True)


def section(text, start, end):
    return text.split(start, 1)[1].split(end, 1)[0].strip() + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--wiki', type=Path, required=True)
    parser.add_argument('--ref', required=True, help='Committed source tag or SHA')
    args = parser.parse_args()
    wiki = args.wiki.resolve()
    checkout = subprocess.check_output(
        ['git', '-C', str(wiki), 'rev-parse', '--show-toplevel'], text=True).strip()
    if Path(checkout).resolve() != wiki or wiki == ROOT:
        parser.error('--wiki must name the separate wiki checkout root')
    commit = git('rev-parse', '--verify', args.ref + '^{commit}').strip()
    files = set(git('ls-tree', '-r', '--name-only', commit).splitlines())

    def source(name):
        return git('show', commit + ':' + name)

    def render(text, name):
        def link(match):
            image, label, target = match.groups()
            own_blob = REPO + '/blob/main/'
            own_raw = 'https://raw.githubusercontent.com/garacil/superterm/main/'
            if target.startswith((own_blob, own_raw)):
                prefix = own_blob if target.startswith(own_blob) else own_raw
                resolved, sep, anchor = target[len(prefix):].partition('#')
            else:
                if urlsplit(target).scheme or target.startswith('#'):
                    return match[0]
                path, sep, anchor = target.partition('#')
                resolved = posixpath.normpath(posixpath.join(posixpath.dirname(name), path))
            if resolved not in files:
                raise ValueError('Missing source link: ' + name + ' -> ' + target)
            if not image and resolved in PAGES:
                url = REPO + '/wiki/' + PAGES[resolved]
            elif image:
                url = 'https://raw.githubusercontent.com/garacil/superterm/' + commit + '/' + quote(resolved)
            else:
                url = REPO + '/blob/' + commit + '/' + quote(resolved)
            return image + '[' + label + '](' + url + (sep + anchor if sep else '') + ')'

        text = LINK.sub(link, text)
        first, separator, body = text.partition('\n')
        provenance = ('\n\nSource: [' + args.ref + '](' + REPO + '/tree/' + commit +
                      '), [' + name + '](' + REPO + '/blob/' + commit + '/' + name + ').\n\n')
        return first + provenance + body.lstrip('\n') if separator else first + provenance

    outputs = {page + '.md': render(source(name), name)
               for name, page in PAGES.items()}
    readme = source('README.md')
    outputs['Usage.md'] = render('# Using SuperTerm\n\n' + section(
        readme, '## Run\n', '## Configuration\n'), 'README.md')
    outputs['Installation.md'] = render('# Installing SuperTerm\n\n' + section(
        readme, '## Installation\n', '## Current Limits and Roadmap\n') +
        '\nSee [the full build and packaging guide](docs/BUILDING.md).\n', 'README.md')
    architecture = '''# Architecture

One session daemon owns ordered tabs, each with a logical desktop and up to
16 PTY-backed windows. It retains process state, screens and scrollback while
local or SSH clients render the selected tab and send input. A viewer resize
changes its viewport; explicit desktop actions change the shared geometry.

```text
local / standard SSH viewer
             | private Unix socket
       session daemon
             |-- tab: PTYs, parser, history, layout
             |-- tab: PTYs, parser, history, layout
             `-- bounded client and worker queues
```

On GNU/Linux, a compatible daemon can replace its executable after a restore
rehearsal, retaining its PID, PTYs and connected sockets. See
[live upgrades](docs/LIVE_UPGRADE.md), [tabs](docs/TABS.md) and
[the SSH boundary](docs/SSH_SERVER.md).

'''
    architecture += section(source('docs/BUILDING.md'), '## Source tree\n', '## Dependencies\n')
    # This excerpt originated in BUILDING, where links are relative to docs/.
    architecture = architecture.replace('(LIVE_UPGRADE.md)', '(docs/LIVE_UPGRADE.md)')
    outputs['Architecture.md'] = render(architecture, 'README.md')
    titles = ['Home', 'Installation', 'Usage', 'Tabs', 'Live-Upgrade',
              'Live-Upgrade-Validation', 'SSH', 'SSH-Quickstart', 'CLI',
              'Configuration', 'Screenshots', 'Architecture', 'Development',
              'Troubleshooting']
    outputs['_Sidebar.md'] = ('### SuperTerm\n\n' +
        '\n'.join('- [' + t.replace('-', ' ') + '](' + REPO + '/wiki/' + t + ')'
                  for t in titles) + '\n\n[Repository](' + REPO + ') · [Releases](' + REPO + '/releases)\n')
    outputs['_Footer.md'] = ('Source snapshot: [' + args.ref + '](' + REPO + '/tree/' + commit +
        '). GNU/Linux release artifacts; native macOS source support is documented separately.\n\n'
        '[Project site](https://www.superterm.org) · [Repository](' + REPO + ')\n')
    screenshots = wiki / 'Screenshots.md'
    if screenshots.exists():
        text = screenshots.read_text()
        marker = '<!-- historical-captures -->'
        if marker not in text:
            heading, _, body = text.partition('\n')
            outputs['Screenshots.md'] = (heading + '\n\n' + marker +
                '\nThese captures retain their original version labels. For current controls, tabs and live updates see '
                '[Usage](' + REPO + '/wiki/Usage), [Tabs](' + REPO + '/wiki/Tabs) and '
                '[Live Upgrade](' + REPO + '/wiki/Live-Upgrade). They do not prove the new upgrade behavior.\n\n' + body.lstrip('\n'))
    changed = []
    for name, text in sorted(outputs.items()):
        path = wiki / name
        if not path.exists() or path.read_text() != text:
            path.write_text(text)
            changed.append(name)
    print('Rendered', len(outputs), 'pages from', commit, '; changed:', ', '.join(changed) or 'none')


if __name__ == '__main__':
    main()
