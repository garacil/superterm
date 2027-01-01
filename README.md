# superterm 5.2.18

> **One live terminal workspace. Every SSH-capable screen.**

> ### 🖥️ Real demonstration · 3:08 — SuperTerm doing real work with Pizarra and Tiza
>
> A complete, non-mock recording: the console, `masterp` and `s-masterp` exchange
> messages through Tiza and Pizarra inside a SuperTerm desktop. It is the text
> workspace turned into an operations centre.
>
> [![SuperTerm doing real work with Pizarra and Tiza — open the video player](https://raw.githubusercontent.com/garacil/pizarra/main/screenshots/pizarra-superterm-complete-video-cover.png)](https://garacil.github.io/pizarra/video.html)
>
> **[▶ Open the video player](https://garacil.github.io/pizarra/video.html)** · [Download the original MP4 (96 MB)](https://github.com/garacil/pizarra/releases/download/v1.1.22/pizarra-superterm-complete-demo.mp4)

![SuperTerm connects from an ordinary interactive SSH client](screenshots/ssh-anywhere.png)

`superterm` is a persistent, shared, multi-client terminal workspace for
GNU/Linux and macOS. A session holds up to 32 tabs, each with its own
Turbo Vision-style desktop and up to 16 PTY-backed terminal windows.
One server keeps all tabs alive so you can detach, reconnect, move to
another screen or work together.

**If your device has an SSH client, it already has a SuperTerm client.** If a
device or hosted terminal can start a standard interactive SSH session, it can
open the workspace. There are no SuperTerm packages, plugins, configuration
changes or custom network clients to install on that device:

```sh
ssh -p 8022 user@server
```

**[Download 5.2.18](https://github.com/garacil/superterm/releases/latest)** ·
**[Run it locally](#run-locally)** ·
**[Organize windows in tabs](docs/TABS.md)** ·
**[Publish it over SSH](#publish-it-over-ssh)** ·
**[SSH deployment quickstart](docs/SSH_QUICKSTART.md)** ·
**[Read the SSH guide](docs/SSH_SERVER.md)** ·
**[Visit superterm.org](https://www.superterm.org)**

Version 5.2.18 adds [live server upgrades](docs/LIVE_UPGRADE.md) on GNU/Linux
and [explicit profile launching](docs/CLI.md#sessions). The GNU/Linux release
contains the portable, Arch, Debian and RPM packages with matching checksums.

![superterm four-pane workspace](screenshots/four-pane.png)

Four independent terminals in one workspace: a process list, disk usage, an
application log and git history. Each pane owns its process, terminal state,
size and scrollback; every attached viewer sees the same focused desktop.

## Why SuperTerm

| What you need | What SuperTerm provides |
|---|---|
| Work that outlives a terminal window | `Ctrl-Q d`, a dropped connection or closing an SSH terminal removes the viewer, not the live panes. Reconnect to the same desktop. |
| The same workspace on another screen | Attach locally through a private Unix socket or remotely with ordinary interactive `ssh`; no SuperTerm-specific client is installed on the viewing device. |
| A terminal you can share live | Up to 8 attached clients see the same panes, focus, layout and changes. Input is applied in arrival order, and a stalled viewer cannot block the others. |
| More than one shell | Each tab can run up to 16 PTY-backed panes with local commands, remote SSH sessions and full-screen terminal applications. |
| Repeatable and scriptable workspaces | Profiles and window classes describe layouts; the bilingual CLI can create, focus, resize, feed and capture panes from another shell. |
| Native, direct implementation | Free Pascal produces the optimized native binary; SuperTerm uses POSIX PTYs, `poll` and Unix sockets directly, without an external event-loop library. |

The SuperTerm host runs natively on GNU/Linux or macOS. Viewers can be local
terminal windows, another machine on the LAN, a remote laptop or mobile
terminal, or a browser-hosted shell that provides a standard `ssh` command and
forwards terminal input. The host is where SuperTerm and the live processes
run; the other screen is simply an SSH terminal.

![Two clients attached to one session](screenshots/multiuser.png)

Two clients attached at once. Text typed in one appears live in the other, as
does input injected from a third shell with the control CLI.

## Quick start

### Run locally

Install a package from the
[latest release](https://github.com/garacil/superterm/releases/latest), then:

```sh
superterm
```

Press `Ctrl-Q d` to detach without stopping the panes. Return with:

```sh
superterm --attach
```

Or build and run directly from this checkout:

```sh
./configure
make release
./bin/superterm
```

See [Installation](#installation) for package and system/user-local install
options, or [`docs/BUILDING.md`](docs/BUILDING.md) for the complete build
reference.

### Update a live server on GNU/Linux

Install the new executable at the original server path, then use that
installed executable as the session's ordinary user:

```sh
superterm upgrade work
# Spanish: superterm actualizar work
```

Both server builds must support compatible live-upgrade state. The command
preserves the daemon PID, windows on every tab, running processes, SSH
connections, scrollback and connected viewers. It also works from a pane in
the session being upgraded. I/O pauses briefly while state is transferred.

Sessions started with a release through 5.2.17 do not have this mechanism.
They remain open on their original server. Installing a binary alone does
not upgrade a running server. See the [complete procedure, refusals and
validation scope](docs/LIVE_UPGRADE.md).

### Publish it over SSH

After installing SuperTerm on a GNU/Linux or macOS server in a protected,
root-owned system path, create the separate OpenSSH service:

```sh
sudo superterm ssh-server setup
sudoedit /etc/superterm/sshd/server.ini
```

The generated configuration listens only on loopback. To publish it on a LAN,
deliberately replace `listen` with an address owned by that server; for example
(replace this documentation address with the real one):

```ini
[server]
listen=192.0.2.20:8022
```

Validate before applying the change, then connect from any standard
interactive SSH client:

```sh
sudo superterm ssh-server check
sudo superterm ssh-server restart
ssh -p 8022 user@server
```

OpenSSH tries the client's usual keys and, when enabled by the server policy,
can fall back to a PAM-approved Unix-account password. The user's private key
stays on the client. A normal interactive `ssh` allocates the required PTY;
`-tt` is only needed when the caller has no interactive terminal and must force
one.

The service is intentionally explicit about addresses, authentication and
privileged installation. Follow the complete, auditable procedure in
[`docs/SSH_SERVER.md`](docs/SSH_SERVER.md) when publishing it on a network,
especially an Internet-facing one. For a concise LAN setup with explicit
validation and stop conditions, use the
[SSH deployment quickstart](docs/SSH_QUICKSTART.md).

## Standard SSH outside, one SuperTerm session inside

SuperTerm does not invent a second encrypted transport. It gives the operating
system's OpenSSH server a dedicated listener and forced interactive entry, then
attaches that authenticated user to the same private session engine used by a
local client:

```text
standard ssh client
        |
        | encrypted TCP + authentication + outer PTY
        v
dedicated OpenSSH listener (for example server:8022)
        |
        | restricted ForceCommand, now running as the authenticated user
        v
SuperTerm client -> private 0600 Unix socket -> one live session daemon
                                              |-- PTY-backed pane 1
                                              |-- PTY-backed pane 2
                                              `-- shared canonical desktop
```

The inner binary session protocol never listens on the LAN. Only standard SSH
crosses the network, so there is no custom client to distribute or a separate
cryptographic implementation to trust.

This dedicated instance coexists with the host's ordinary `sshd`:

| | Ordinary host SSH | Dedicated SuperTerm SSH |
|---|---|---|
| Typical endpoint | `server:22` | `server:8022` (configurable) |
| Process, service and PID | Existing SSH service | Separate SuperTerm-owned service |
| Configuration and host keys | `/etc/ssh` | `/etc/superterm/sshd` |
| Result after login | Normal shell/service | Forced SuperTerm UI |
| Intended facilities | Shell, commands, SCP/SFTP, tunnels | Interactive SuperTerm sessions |

`superterm ssh-server setup` never writes under `/etc/ssh`, never replaces the
normal host keys and never stops or restarts the ordinary SSH service. Its
listener endpoints are explicit and independently configurable; the generated
default is loopback on port 8022. Both listeners reuse the installed OpenSSH
implementation and can run at the same time. The dedicated entry rejects
remote commands, SCP/SFTP, forwarding, X11, agent forwarding and sessions
without a PTY; keep ordinary SSH for those facilities.

Detach, network loss or closing the remote terminal drops only that viewer.
The daemon, panes and processes remain alive on the host, and the next local or
SSH client receives the current canonical desktop. Live sessions do not
survive a host reboot; profiles and preferences do.

## Feature reference

### Persistent, shared sessions

- Every session is a server from launch (tmux-style): the visible terminal is
  the first attached client. Named sessions live under
  `~/.superterm/sessions/`; use `Ctrl-Q d`, the `Ctrl-Q s` session picker,
  `superterm --attach` and `superterm --list-sessions` to leave and return.
  `[session] server=detach` restores the classic detach-only flow.
- **Tabs inside a session** share one server. Click `[+]` on the bottom
  row to open a shell in a new tab. Each tab keeps its own windows,
  positions, minimized icons and zoom state. Programs in hidden tabs keep
  running. Click a name to switch, or use the arrows on a narrow terminal.
  Brackets mark the tab selected for everyone viewing this session.
- **Save all tabs** with `Ctrl-Q l` or **Sessions → Save session as profile**.
  Open the profile from **Profiles** or pick it when creating a session.
  This starts programs again with the saved layouts. To return to the
  running programs and their scrollback, detach with `Ctrl-Q d` and reattach
  to the same server before shutting down the computer.
- Up to 8 clients can attach to one session. Pane positions and
  sizes, minimized/maximized/fullscreen state and focus are shared; input is
  delivered in arrival order. Live move/resize outlines are synchronized, and
  per-pane leases allow different clients to manipulate different panes
  concurrently. Each tab has a logical desktop size stored with its
  profile/session. Attach and host `SIGWINCH` only change that viewer's local
  viewport: they never resize the desktop, its windows or its PTYs. A smaller
  terminal starts at desktop coordinate `(0,0)` and gets horizontal/vertical
  scrollbars; a larger one leaves margin. That margin is marked rather than
  left blank: the CP437 shades `178/177/176` screen it, solid against the
  desktop edge and thinning outward through a cloud-like scatter rather than
  hard bands, with `LIMIT` set on a diagonal in reverse video -- the letters
  are the cells left unpainted. It is
  drawn by each client from its own viewport, so it costs the daemon nothing
  and differs per viewer; `Desktop -> Mark the desktop limit` turns it off.
  Bounded flow control prevents a stalled viewer from blocking the rest.
- The `Desktop` / `Escritorio` menu is the only interactive way to change the
  canonical desktop: adopt the current terminal's usable character area, enter
  dimensions from `20x8` through `8192x4094`, or inspect the logical desktop,
  complete IDE, terminal and viewport sizes. Shrinking never scales windows.
  Their sizes and PTYs stay unchanged; a window is translated only by the
  minimum needed to leave a draggable part of its title reachable.
- Opening, splitting, focusing, resizing, maximizing, minimizing, restoring or
  closing panes operates on real PTYs. One visible layout supports up to 16
  panes, and closing every pane leaves a live empty desktop ready for another.
- `Ctrl-Q f` gives the focused pane the whole terminal. Raw PTY streaming is
  geometry-safe only when every attached terminal has the same physical grid
  and that grid exactly matches canonical fullscreen; otherwise clients remain
  in the synchronized renderer and their local viewports may scroll. The same
  chord restores the previous window rectangle.
- Normal maximize and fullscreen always derive from the canonical desktop,
  never from the smallest or most recently attached terminal. Restore returns
  to the exact pre-maximize rectangle. A maximize stops immediately above the
  minimized icons instead of burying them, on the first paint and on every
  frame of the zoom animation; minimizing or restoring any other window
  re-fits it. Fullscreen is the exception and still owns the whole terminal.
- Minimized icons keep stable slots, filled left to right in rows from the
  bottom. Restoring leaves a hole and the next minimization reuses the first
  free hole; existing icons never jump. Minimizing a focused window preserves
  the shared focus until a viewer explicitly selects another window.

### Workspaces and automation

- Window classes (`[class.*]`) are reusable pane definitions for local
  commands and structured SSH connections with keys, agents, optional
  `sshpass` password support and post-connect commands.
- Profiles (`[profile.*]`) describe named workspaces, windows and pane layouts.
  Legacy `[t-*]` terminals and `[template.*]` INI/SQLite templates are still
  read and migrated. Automatic local fallback save/restore uses
  `~/.superterm/session.ini`.
- `superterm --profile daily --session review` starts an independent copy of
  a saved workspace. Each SSH pane reconnects using its own saved command;
  existing sessions keep running. See [tabs and saved profiles](docs/TABS.md).
- The quick session wizard launches one to four panes without editing a
  configuration file. Each pane accepts a connection command and optional
  post-connect input.
- The bilingual control CLI accepts English and Spanish commands and long
  options without case/accent distinctions: `list/listar`, `send/enviar`,
  `capture/capturar`, `kill/matar`, `new/nueva`, `close/cerrar`,
  `focus/foco`, `rename/renombrar`, `resize/tamano`,
  `minimize/minimizar`, `restore/restaurar`, `zoom/ampliar` and
  `organize/organizar`, plus `upgrade/actualizar` for compatible GNU/Linux
  servers. The built-in `--help` index documents every command;
  the narrative reference is [`docs/CLI.md`](docs/CLI.md).

```sh
superterm send prod:2 tail -f /var/log/syslog   # type into any pane
superterm capture prod:2 --history | grep ERROR # capture scrollback
superterm new prod --cmd htop -t Monitor        # open a pane from outside
superterm focus prod:Monitor                    # move the shared focus
superterm organize prod grid                    # re-tile every window
superterm listar prod                           # the same CLI, en español
```

### Terminal fidelity and interface

- On UTF-8 host terminals, truecolor and 256-color escape sequences, real
  UTF-8 glyphs, two-column emoji, combining marks, faint and concealed text
  are preserved in tiled, windowed and maximized panes. Each viewer is probed
  independently before its first frame. A legacy-width result selects a
  7-bit DEC Special Graphics/ASCII compatibility renderer for that viewer,
  without changing the shared desktop or any other client.
- The configurable prefix defaults to `Ctrl-Q`; `prefix f` controls
  fullscreen/restore, while physical `F5` remains input for the focused pane.
  A custom keyboard driver handles lone `Esc`, CSI/SS3 keys, bracketed paste
  and X10/SGR mouse input.
- Copy mode, host paste, OSC 52 and a client-local ten-item clipboard history
  work with local and SSH panes. Pane scrollback is available from the frame,
  mouse wheel, keyboard and control CLI.
- The English/Spanish interface, three palettes, optional wireframe drag and
  zoom transition are selectable at runtime. Every attached client sees the
  same shared window operations. While a window is moved or resized, the
  themed status line shows `Window X,Y  WxH` (`Ventana X,Y  WxH`) for that
  active window. This temporary indicator is not the desktop size; use
  `Desktop -> Show current dimensions...` for the canonical desktop.
- Nine RGB ASCII-art desktop backgrounds ship as runtime-readable text files;
  custom files can be dropped into `~/.superterm/backgrounds/` without a
  rebuild and displayed centred, tiled, stretched or fitted.
- Vendored FreeVision sources in `vendor/fv322` provide the project's
  wide-screen and tmux mouse fixes without modifying the system FreeVision
  installation.

### Native runtime

- The release build is compiled by Free Pascal with `-O4` to native code and
  talks directly to POSIX PTYs, processes, Unix sockets and SQLite APIs.
- The default daemon is a bounded, nonblocking `fpPoll` reactor. Optional
  per-pane reactors can parse independent PTY streams on multiple CPU cores;
  `multithread=1` preserves the single reactor, while `auto` or a total thread
  limit enables dynamic workers on GNU/Linux and macOS.
- The interactive UI waits on keyboard, session-socket or PTY activity and
  physical-output progress. It wakes for real work immediately; its bounded
  timeout exists only to service UI and terminal timers, not as a fixed sleep
  before every event.
- A dedicated client output reactor owns a separately opened, nonblocking
  `/dev/tty` descriptor and an 8 MiB bounded queue. Complete ANSI frames remain
  indivisible, superseded framebuffer states coalesce, and a slow terminal
  cannot prevent keyboard, mouse, menu, detach, or session-lifecycle handling.
- Detached-daemon creation pauses that reactor across `fork` and recreates it
  only in the interactive parent, so no child inherits a thread object without
  its POSIX thread. Intentional zoom-animation frames retain their exact order;
  ordinary intermediate frames still collapse to the latest visible state.
- On a GNU/Linux virtual console the mouse is GPM's. SuperTerm speaks GPM's
  client protocol itself, without ever blocking, and paints its own pointer,
  because the kernel console draws none that survives a repaint. That holds on
  the console itself (proved with the kernel console ioctl) and behind a
  transparent relay such as `sudo su`, whose PTY still says `TERM=linux` while
  the relay sits on the console; tmux, screen, SSH and terminal emulators keep
  xterm/SGR mouse input through the terminal descriptor. Hold Shift to use
  GPM's own selection instead.
- GNU/Linux and macOS share the UI, VT engine, layout, configuration, session
  protocol and control CLI. Platform-specific PTY/process and service-manager
  adapters are selected at compile time.

## Screenshots

**Copy and paste, with a history.** The `Clipboard` / `Portapapeles` menu keeps
the ten most recent items. `Ctrl-Q [` copies from the pane, `Ctrl-Q ]` pastes
the newest item, and `Ctrl-Q h` opens the history to choose one, each row saying
where it came from. It works the same when the pane is an SSH connection,
because a pane's own copy travels as OSC 52:

| The menu | The history |
|---|---|
| ![The Clipboard menu](screenshots/clipboard-menu.png) | ![Choosing an item to paste](screenshots/clipboard-history.png) |

**Focus changes the border, not the terminal.** An unfocused pane is no longer
darkened into greyscale. Both panes below ran the same output and keep the
application's exact colours; only the border and the title say which one has
the focus. Nothing in the pane interior changes, so moving the focus sends
nothing over a slow link:

![Two panes keeping their colours, focused and not](screenshots/focus-colour.png)

**Minimize, restore, or close every window at once**, from the `Windows` /
`Ventanas` menu. Closing all leaves the desktop and the live session attached;
either client can create the first pane again. The per-window entries stay in
`Panes` / `Paneles`:

![Minimize all and restore all in the Windows menu](screenshots/windows-menu.png)

**A picture on the desktop, behind the windows.** Nine ship, and your own drop
into `~/.superterm/backgrounds/` without rebuilding. The colours are real RGB,
not the 16-colour grid. Every generated picture uses completely filled RGB
cells, painted by the terminal itself so no font seam appears between them.
On a configuration-free first run, this Alien hacker is already selected over
a monochrome `120x50` shared desktop, with one `80x25` shell waiting in its
minimized icon.

![Alien hacker on the desktop, with a minimized pane](screenshots/desktop-goody.png)

They are picked from `Options > Desktop background`, and the desktop follows
the choice straight away:

![Choosing a desktop picture](screenshots/backgrounds.gif)

| | |
| --- | --- |
| ![Alien hacker](screenshots/bg-goody.png) | ![7kas phoenix](screenshots/bg-phoenix.png) |
| ![London skyline](screenshots/bg-london.png) | ![Alaska range](screenshots/bg-alaska.png) |
| ![Open field](screenshots/bg-field.png) | ![Sea at sunset](screenshots/bg-sea.png) |
| ![Stone wall, tiled](screenshots/bg-wall.png) | ![Truchet weave, tiled](screenshots/bg-weave.png) |

The last two, and the circuit board, are seamless patterns meant for the tiled
layout: they repeat across the desktop with no visible join.

**The desktop's colour is yours.** `Options > Desktop colour...` opens a picker
over the sixteen text-mode colours -- click one, or move with the arrows. Black
is the default, and it fills the desktop and the empty cells of a picture
alike:

![Choosing the desktop colour](screenshots/desktop-colour.gif)

**Three palettes, and the picture stays.** Colour, black and white, and
monochrome, switched from `Options > Color palette`. A picture keeps its own
colours in all three -- what shows between the windows is the picture you
chose:

![Switching the colour palette](screenshots/palette.gif)

**Menus and dialogs cast a real shadow** over whatever is behind them, picture
included:

![A menu over the desktop picture](screenshots/menu-shadow.png)

**The history is reachable** with the scrollbar in every window's right frame
column, the wheel, and `Ctrl-Q PgUp`/`PgDn`:

![Scrolling back through a pane's history](screenshots/scrollback.png)

**A workspace, and `Ctrl-Q f` giving one pane the whole terminal.**
Four windows share the desktop — a log tailer, a `watch` on disk usage, `top`
in the centre, and a fourth minimized to a title bar at the bottom. `Ctrl-Q f`
maximizes the focused pane and hands it the entire terminal, so `top` reflows
into the full screen; the same chord brings the desktop back with every window
where it was. Every attached viewer sees the expanding or contracting outline,
not only the client which pressed the key. It is the optional zoom transition
(`[session] zoomanim`, off by default — the instant switch is the fast one):

![The fullscreen zoom transition](screenshots/zoom-transition.gif)

**superterm in action — one capture per feature.**

A workspace built entirely from another shell — panes opened with `new`,
renamed with `rename`, re-tiled with `organize grid`, commands typed with
`send` — while the attached client watches it happen:

![A workspace driven from the CLI](screenshots/cli-windows.png)

Listing sessions and pane details (live command, size, scrollback lines,
focus flags) — note the English command with Spanish output, and the
Spanish `listar` alias:

![Session and pane listing](screenshots/cli-list.png)

Typing into a pane and capturing its screen or its whole scrollback from
another shell, pipe-clean:

![Send and capture round-trip](screenshots/cli-send-capture.png)

The bilingual built-in help (`--help` / `--ayuda`):

![The CLI help in Spanish](screenshots/cli-help.png)

Reusable window classes, named workspaces, and detachable sessions, all edited
in the app and stored in one INI file:

| Window classes | Profiles |
|---|---|
| ![Window class manager](screenshots/classes.png) | ![Profile manager](screenshots/profiles.png) |

| Detachable sessions | Quick session wizard |
|---|---|
| ![Session picker](screenshots/sessions.png) | ![Session wizard](screenshots/wizard.png) |

More captures are on the [Screenshots wiki page](https://github.com/garacil/superterm/wiki/Screenshots).

## Platform Support

`superterm` is a native cross-platform project for **GNU/Linux** and **macOS**
(Apple Silicon and Intel). Each target has a native terminal/process backend;
the VT engine, FreeVision desktop, profiles, configuration format, command-line
help and terminal model are shared.

| Target | Maintained branch | Native backend | Session service |
| --- | --- | --- | --- |
| GNU/Linux | `main` | POSIX PTY + `fpPoll` | Full shared detached daemon and optional OpenSSH TCP entry |
| macOS | `macos-support` | BSD PTY + `libproc` | Full shared detached daemon and optional OpenSSH TCP entry |

The GNU/Linux and macOS server implementation is shared. The PTY/process backend
is selected at compile time with `{$IFDEF DARWIN}`:

- **GNU/Linux** allocates the pseudo-terminal with the SysV `posix_openpt` sequence
  and reads process titles from `/proc`.
- **macOS** allocates it with BSD `openpty` + `login_tty` and reads process
  titles with `libproc`/`sysctl`. Free Pascal auto-defines `DARWIN`, so no build
  flag is required — run superterm in Terminal.app or iTerm2 exactly as on GNU/Linux.

The optional dedicated SSH administrator also selects the native service
manager in `src/st_ssh_server.pas`: systemd on GNU/Linux and launchd on macOS.
Session, UI and SSH-entry protocol code remains shared.

See [`docs/MACOS.md`](docs/MACOS.md) for native macOS build, terminal and
platform details.

### Branch direction

`main` is the development branch. `macos-support` is the downstream platform
branch: it receives the tested changes from `main`, then adds only its
platform-specific build or backend work. It is **never** a pull-request source
for `main` and is never merged back into it. GitHub may offer a generic
“Compare & pull request” button after a platform-branch push; that is an
automatic GitHub prompt, not the project integration direction.

## Why Free Pascal

Free Pascal is part of SuperTerm's runtime design, not just its implementation
language:

- FPC produces an optimized native executable (`-O4` for release builds), with
  no language VM between SuperTerm and the operating system's PTYs, processes,
  sockets and `poll` interface.
- Its POSIX and SQLite bindings let the session daemon use platform primitives
  directly. The reactor has no external event-library dependency and no
  `FD_SETSIZE` ceiling.
- FreeVision supplies the text-mode UI and window model in the same
  native codebase. SuperTerm vendors the exact sources it needs, so it neither
  patches the system installation nor depends on a graphical desktop.
- Strong typing and Pascal's managed types suit the VT parser, layout tree,
  serialized session state and bounded client queues, while conditional
  compilation confines platform differences to the PTY/process, CPU-count and
  service-manager adapters.
- The implementation is exercised by the same PTY-driven regression suite on
  GNU/Linux, macOS Apple Silicon and macOS Intel.

The efficiency claim is deliberately concrete: native compilation, direct OS
interfaces, incremental terminal rendering, nonblocking bounded I/O and an
optional multicore reactor. It is not a claim that one language is universally
faster than another.

## Requirements

Build requirements:

- Free Pascal Compiler 3.2.2 or a compatible Free Pascal 3.x release.
- Free Pascal FV, FCL, DB, and POSIX thread units (`fp-units-misc` provides
  `PThreads` on Debian/Ubuntu).
- GNU make.
- A POSIX host: GNU/Linux (with `/proc`) or macOS (Apple Silicon or Intel).

Test requirements:

- Python 3.
- Python packages `pyte` and Pillow.
- `rsvg-convert` (`librsvg2-bin` on Debian/Ubuntu, `librsvg` with Homebrew)
  for the reproducible artwork check.

Remote requirements:

- `openssh-client` for SSH connections.
- The operating system's OpenSSH server for the optional dedicated encrypted
  TCP entry (`openssh-server` on Debian/Ubuntu; included with macOS). See
  [`docs/SSH_SERVER.md`](docs/SSH_SERVER.md).
- `sshpass` only for an outgoing SSH pane explicitly configured with a
  password. Incoming passwords for the dedicated SuperTerm service are
  handled by the system OpenSSH/PAM stack; SSH keys remain preferred.

## Build

The project includes a self-contained POSIX `configure` script. It is not
generated by GNU Autoconf. It detects the compiler and test tools, then creates
the ignored `Makefile` from `Makefile.in`.

```sh
./configure
make release
```

The optimized release binary is `bin/superterm` and uses Free Pascal `-O4`.
The debug build is separate and uses symbols and line information:

```sh
make debug
```

The debug binary is `bin/superterm-debug` and uses `-O1 -g -gl -dDEBUG`.

Useful configure options:

```sh
./configure --prefix="$HOME/.local" \
  --sysconfdir="$HOME/.config"
./configure --with-fpc=/usr/local/bin/fpc
./configure --with-python=/usr/bin/python3
```

On Debian/Ubuntu or macOS, dependencies can be installed explicitly:

```sh
./configure --install-deps
```

On macOS, this uses Homebrew for missing Free Pascal/Python tools;
`libsqlite3` and the system OpenSSH server already ship with macOS. The build
commands remain identical on both platforms.

The compatibility wrapper remains available:

```sh
./compile.sh
./compile.sh -B
```

Use `make info` to inspect the selected compiler, target, prefix, and paths.
See [`docs/BUILDING.md`](docs/BUILDING.md) for the source tree, vendor units,
build modes, installation, and platform boundaries, and
[`docs/DEBUGGING.md`](docs/DEBUGGING.md) for the tracing build, how to read a
trace, the crash report with its backtrace, and how to reproduce a problem
from a script.

## Tests

The tests launch isolated PTYs and do not attach to or restart a user's tmux
server.

```sh
make test
```

The suite inventory and the user-visible contract frozen by every suite are in
[`test/README.md`](test/README.md). The build treats every Free Pascal warning,
note, and hint as an error, and foundation guards prevent suite-list drift,
uncatalogued terminal-emulator parse failures, ambiguous child reaping, and
wire-constant drift. Performance evidence is collected separately with the
interleaved harness documented in
[`docs/BUILDING.md`](docs/BUILDING.md#tests); no accepted change may regress
main's measured p50, p95, desktop-area scaling, native bytes, or frame count.

The suite covers pane operations, large terminal sizes, xterm and tmux mouse
input, focus routing, session restore, configured terminals, templates,
SQLite templates, the session wizard, language switching, window controls, and
the nonblocking session daemon under partial frames, stalled readers and file
descriptors above 1023. It also checks the isolated SSH configuration,
administration boundary, package removal and standard-client transport.
GitHub Actions runs it on GNU/Linux, macOS Apple Silicon and macOS Intel; the
real encrypted listener is repeated in an isolated privileged step on each.

Individual tests are also runnable directly:

```sh
python3 test/drive_test.py
python3 test/large_screen_test.py
python3 test/mouse_backend_test.py
python3 test/mouse_test.py
SUPERTERM_TEST_TERM=tmux-256color python3 test/mouse_test.py
python3 test/mouse_focus_test.py
python3 test/restore_test.py
python3 test/sysconfig_test.py
python3 test/template_test.py
python3 test/sqlite_test.py
python3 test/wizard_test.py
python3 test/language_test.py
python3 test/window_test.py
python3 test/detach_test.py
python3 test/nonblocking_server_test.py
```

The contextual-help test compares the release binary with the isolated
test-only runtime, so build and identify both when running it alone:

```sh
make release test-runtime
SUPERTERM_RELEASE_BIN="$PWD/bin/superterm" \
SUPERTERM_TEST_BIN="$PWD/bin/superterm-test" \
python3 test/cli_help_test.py
```

## Command-line help

The executable contains a structured, navigable reference. Its deterministic
plain-text output is suitable for terminals and scripts, needs no
live session or privileges, and does not open the IDE or modify user/service
state:

```sh
./bin/superterm --help             # topic index
./bin/superterm --help sessions    # one functional area
./bin/superterm send --help        # one command, every option and example
./bin/superterm --help ssh         # standard SSH client entry
./bin/superterm --help ssh-server  # isolated OpenSSH administration
./bin/superterm --help all         # complete reference in one output
```

`help TOPIC`, `--help TOPIC`, `-h TOPIC`, the quoted `'-?' TOPIC` form and
`COMMAND --help` share the same pages.
Commands, topics and documented long control options have English and Spanish
aliases (`--ayuda sesiones`, `enviar --ayuda`), matched without case or accent
sensitivity. Short options remain exact (`-H` is history, while `-h` is help).
An unknown topic exits with status 2 instead of silently showing
an unrelated page. The longer narrative reference is
[`docs/CLI.md`](docs/CLI.md).

## Run

```sh
./bin/superterm
```

Since 3.0 the session is named when it starts (`--session NAME`, else the
active profile, else `session`) and `Ctrl-Q d` detaches instantly, with no
dialog. To return to a live session:

```sh
./bin/superterm --attach            # one session: direct; several: picker
./bin/superterm --attach dev        # attach by name
./bin/superterm list                # sessions table (also --list-sessions)
```

Plain `superterm` also offers the session picker at startup when live
sessions exist. Every launch starts a per-user session server at
`~/.superterm/sessions/<name>.sock` with a `<name>.ini` metadata sidecar
(the pre-existing single `~/.superterm/session.sock` from older builds is
still recognized). The server owns the PTY masters, process groups,
terminal parsers, and scrollback, so leaving the client — or losing it —
does not close local shells or remote SSH connections. With several clients,
`Ctrl-Q x` closes only the client that requested the exit; the session ends when
its last attached client exits. A detached live session already is the saved
state, so there are no separate "save and exit" or "exit without saving"
paths. The explicit CLI `kill`
command remains an immediate session-wide close. Inside the app, `Ctrl-Q s`
opens the session picker to attach to or permanently close other sessions.
`Ctrl-Q d` detaches the viewer and leaves every tab running. Reattaching
shows the tab currently selected in that session. To recreate the workspace
after a reboot, save a profile with `Ctrl-Q l`. See [Tabs inside a
session](docs/TABS.md) for a walkthrough and a two-tab example.

Optional diagnostics:

```sh
SUPERTERM_DEBUG=/tmp/superterm-debug.log ./bin/superterm
```

Do not put passwords in command lines or debug logs.

## Controls

**Every superterm action starts with the prefix. No bare key is ever taken
from the program running in the pane** -- not a function key, not Alt, not
Tab, nothing. `Ctrl-Q` is the default prefix; `[keymap] prefix` can change it.
After the prefix, an unbound key sends the prefix byte plus that key to the
pane, so nothing is lost either way.

Most chords are the ones tmux binds, so the muscle memory transfers.

| Chord | Action |
| --- | --- |
| `Ctrl-Q v` / `Ctrl-Q b` | Split the focused pane vertically / horizontally |
| `Ctrl-Q k` | Close (kill) the focused pane; closing the last one leaves an empty desktop |
| `Ctrl-Q o` / `Ctrl-Q i` | Next / previous pane |
| `Ctrl-Q w` | Pane list: pick a pane, restoring it if minimized |
| `Ctrl-Q z` | Maximize or restore the focused pane |
| `Ctrl-Q f` | Give the focused pane the whole terminal, or restore the IDE |
| `Ctrl-Q -` / `Ctrl-Q +` | Minimize the focused pane / restore them all |
| `Ctrl-Q g` | Move or resize the focused pane |
| `Ctrl-Q` arrows | Resize the focused pane |
| `Ctrl-Q PgUp` / `Ctrl-Q PgDn` | History: a page back / forward |
| `Ctrl-Q Home` / `Ctrl-Q End` | History: oldest line / back to live |
| `Ctrl-Q 1..9` | Select tab N, or window N in a legacy profile |
| `Ctrl-Q n` / `Ctrl-Q p` | Next / previous tab or legacy profile window |
| `Ctrl-Q ,` | Rename the focused pane's title |
| `Ctrl-Q t` | Tile the windows (opening one no longer re-tiles) |
| `Ctrl-Q r` | Refresh the display |
| `Ctrl-Q c` | Open a window class in a new pane |
| `Ctrl-Q a` | Open a new tab with a shell, like clicking `[+]` |
| `Ctrl-Q <` / `Ctrl-Q >` | Previous / next tab, also in fullscreen |
| `Ctrl-Q e` | Rename the selected tab (up to 8 characters) |
| `Ctrl-Q {` / `Ctrl-Q }` | Move the selected tab left / right |
| `Ctrl-Q u` | Confirm closing this tab and all its windows |
| `Ctrl-Q l` | Save all tabs and windows as a profile |
| `Sessions` → `New session...` | Start a separate session |
| `Ctrl-Q s` | Session picker: attach to, rename or close sessions |
| `Ctrl-Q d` | Detach the live session; reattach with `superterm --attach` |
| `Sessions` → `Rename session...` | Rename the session you are attached to |
| `Ctrl-Q [` | Enter pane copy mode. Move with arrows/PgUp/PgDn, press Space to start a selection and Enter to copy; mouse drag also copies |
| `Ctrl-Q ]` | Paste the newest clipboard-history item into the focused pane |
| `Ctrl-Q h` | Choose one of the ten most recent clipboard items to paste |
| `Ctrl-Q m` | Open the menu bar (it has no bare key of its own) |
| `Ctrl-Q ?` | Help: the whole key map, in one dialog |
| `Ctrl-Q x` | Exit; the last attached viewer closes the live session. It is `x`, not `q`: the prefix is already `Ctrl-Q`, and `q` is a key you press constantly to leave `less`, `man` and `vim` |
| `Ctrl-Q Ctrl-Q` | Send one literal `Ctrl-Q` to the pane |
| `Ctrl-Q Ctrl-Q f` | Toggle fullscreen in a SuperTerm nested inside the focused pane |
| Host terminal Paste | Add the pasted UTF-8 text to history and send it atomically to the focused local or SSH pane |
| `superterm` inside a pane | Works: a new session, or any session this pane does not live inside of. Attaching to the pane's own session (or one above it) is refused -- it would mirror forever. The picker never offers those |
| Mouse wheel | Scroll the pane's history (three lines a notch), with no prefix: a wheel is not a key. On the alternate screen -- `less`, `vim` -- it sends arrow keys instead |
| Double-click a window title | Toggle that pane between its normal rectangle and IDE maximized size; the exact normal rectangle and focus are preserved |
| Mouse, inside a pane | An application that asks for the mouse (`htop`, `mc`, `vim` with `mouse=a`, another superterm) gets it: clicks, drags, the wheel — including a wheel notch taken while a button is held, which does not end the drag — in the protocol it asked for, at pane coordinates. The frame, title bar, menu and status line always stay superterm's |

### Two different things are called a name

A **pane title** is the text in a window's title bar. It belongs to that pane
and is forgotten when the pane closes. Change it with `Ctrl-Q ,`, or from
another shell with `superterm rename TARGET NEW_TITLE`.

A **session name** is the identity of the workspace itself: it is what you
attach to (`superterm --attach NAME`), what the control CLI addresses
(`superterm send NAME:2 ...`), and what `superterm list` shows. It outlives
every pane in it. Change it with `superterm rename-session SESSION NEW_NAME`,
from the session picker (`Ctrl-Q s`), or from `Sessions` → `Rename session...`
for the one you are in.

They are separate commands because they are separate objects, and `rename`
only ever means the title:

```sh
superterm rename         build:2 Nightly build   # the title of pane 2
superterm rename-session build   nightly         # the session, now addressed as nightly:2
```

Omitting `:PANE` selects the focused pane — the same rule every pane command
follows — so `superterm rename build Nightly` retitles a pane and says which
session it was in. It does not rename the session.

Renaming a live session is safe with clients attached: the socket they connect
through, the session's description and its name lock all move together, and
attached clients follow the new name without interruption.

Everything else goes straight to the focused pane, and to nowhere at all when
no pane is focused. That includes Alt: `Alt-b`, `Alt-f`, `Alt-.` and the rest
reach readline, emacs and vim as `ESC` plus the key, on every terminal.

Every modifier the terminal reports reaches the pane too, encoded the way
xterm and tmux encode it: `Shift-Up` as `ESC [ 1 ; 2 A`, `Ctrl-Alt-Left`,
`Shift-F5`, `Ctrl-Shift-Del`, `Shift-Ins`, `Alt-Enter`, `Alt->` and `Alt` with
any character, accented letters included. A program that asks for xterm's
`modifyOtherKeys` (`ESC [ > 4 ; 1 m` or `; 2 m`) gets the keys a VT100 had no
code for -- `Ctrl-Enter`, `Ctrl-Shift-A`, `Ctrl-.` -- as `ESC [ 27 ; m ; code ~`
reports; while such a program has the focus superterm asks its own terminal
for them, and gives that up again afterwards and on exit. The prefix works the
same in either form.

Changing pane focus changes only the window border/title and cursor. Terminal
content keeps exactly the same colors and attributes in every pane, focused or
not, and unchanged interiors are not retransmitted on a focus switch.

The same actions are available from the `Panes`, `Windows`, `Classes`,
`Profiles`, `Sessions`, `Desktop`, `Options`, `Clipboard`, and `Help` menus.
`Desktop` contains `Adjust to this terminal size`, `Follow this terminal
size` (an opt-in switch: the shared desktop then adopts this terminal's work
area whenever the terminal settles at a new size), `Modify dimensions...`
(`20x8` through `8192x4094`) and `Show current dimensions...`. The
`Windows` menu contains `Minimize all windows`, `Restore all windows`,
`Close all windows`, `Tile`, `Organize`, `Cascade`, `List`, and
`Refresh display`. `Options` holds the
language (`English`/`Espanol`, applied immediately), the color palette (color,
black and white, monochrome), and the autosave/autorestore toggles. In Spanish
mode the menus are `Paneles`, `Ventanas`, `Clases`, `Perfiles`, `Sesiones`,
`Escritorio`, `Opciones`, `Portapapeles`, and `Ayuda`.

Clipboard history is client-local, kept only in memory, deduplicated and
limited to ten UTF-8 items. Copying from a pane also writes the outer host
clipboard with OSC 52, so it works when the pane is an SSH connection and
when SuperTerm itself is reached over SSH, provided the terminal emulator
allows OSC 52 writes. OSC 52 writes produced by applications in a pane are
added to the same history; clipboard-read queries from panes are not answered.
The outer terminal's normal paste action is received through bracketed-paste
mode and is re-wrapped only when the focused application requested it.

## Session Wizard

Open `Sessions -> Quick session wizard`. In Spanish mode use
`Sesiones -> Asistente de sesion rapida...`.

The wizard asks for one to four panes. For each pane enter:

1. A connection command, such as `ssh -tt alice@prod.example.com`,
   `mosh alice@host`, `tmux attach -t remote`, or a local command.
2. An optional command to feed to the connection after it starts, such as
   `tmux new-session -A -s production`.

The wizard collects all entries before replacing the current runtime, so
canceling leaves the current panes unchanged. It does not modify INI or SQLite
templates and does not store credentials. Commands run under the configured
login shell and are intentionally not parsed or validated.

For persistent remote consoles, SSH keys and a command such as this are
recommended:

```text
Connection command: ssh -tt alice@prod.example.com
After connecting:   tmux new-session -A -s alice-prod
```

The post-connect input is sent as the connection starts. Password prompts may
consume the same input, so key-based authentication is recommended.

## Configuration

There are two configuration roles:

- `~/.superterm/superterm.ini` stores user preferences (language, prefix key,
  autosave, default profile) and the user's own window classes and profiles.
- `$SUPERTERM_INI`, or `/etc/superterm/superterm.ini` when unset, can provide
  shared window classes and profiles.

They may be the same file for a personal installation:

```sh
export SUPERTERM_INI="$HOME/.superterm/superterm.ini"
```

Classes and profiles from both files are merged by name; the user file wins.
The application creates `~/.superterm` with mode `700` automatically and
writes its own files with mode `600`.

### User settings

```ini
[autologin]
shell=/bin/bash
login=1

[keymap]
prefix=ctrl-q               ; ctrl-a..ctrl-z, a letter, or 1..26

[ui]
language=en                 ; en (default) or es
palette=mono                ; mono (installation default), color, or bw
background=goody            ; Alien hacker (stable compatibility identifier)
background_mode=center

[session]
autosave=1
autorestore=1               ; use 0 for a fresh profile startup
default_profile=daily
default_session=daily-ssh   ; optional dedicated SSH-entry session name
ssh_session=last            ; resume last SSH session; or default
```

The language value accepts `en`, `english`, `es`, `spanish`, or `espanol`.
The legacy `default_template`, `default_session`, and `default_window` keys
select the startup profile and window in older configurations. Profiles
with `tabs=1` use the saved tab order and `focused_window`. Configuration
keys and values such as `ini`, `sqlite`, `L`, `V`, and `H` are stable format
identifiers and must not be translated.

### Window classes

A window class (`[class.NAME]`) is a reusable pane definition. Its type is
derived from the fields: `connect` makes a free command class, `host` makes a
structured SSH class, and neither makes a local class. Legacy `[t-*]`
sections are still read and are migrated to `[class.*]` on save.

```ini
[class.production]
name=production
enabled=1
host=prod.example.com
user=alice
port=22
key=~/.ssh/id_ed25519
postconnect=tmux new -A -s main
scrollback=20000

[class.monitor]
name=monitor
enabled=1
cmd=htop
```

For SSH classes, `postconnect` is passed as the remote command, making
`tmux new -A` natural; `password` (base64) is supported through `sshpass`
but keys or an agent are preferred. For command and local classes,
`postconnect` is fed through the connection's standard input. A configured
local/free command is supervised: normal completion, Ctrl-C, or Ctrl-\ ends
that command and leaves a usable interactive local shell in the pane instead
of closing its PTY.

### Profiles

A profile (`[profile.NAME]`) stores a named workspace. In a saved tab profile,
`tabs=1` opens all entries in `windows` together, with a separate pane layout
for each tab. The [example with tabs](docs/TABS.md#example-profile) uses
two local shells. The example below uses the older profile format, which
opens one workspace at a time. Legacy `[template.*]` sections (INI or
SQLite `[storage]`) are still read and flattened into profiles.

```ini
[profile.daily]
name=daily
enabled=1
focused_window=0
windows=servers,logs

[profile.daily.window.servers]
enabled=1
layout=V:500;L;L
focused_pane=0
panes=prod,mon

[profile.daily.window.servers.pane.prod]
enabled=1
class=production

[profile.daily.window.servers.pane.mon]
enabled=1
class=monitor

[profile.daily.window.logs]
layout=L
focused_pane=0
panes=shell

[profile.daily.window.logs.pane.shell]
title=Logs
```

Pane fields (`cmd`, `cwd`, `connect`, `postconnect`, `scrollback`) override
the referenced class. Layout ratios range from `0` to `1000`. Switch profile
windows with `Ctrl-Q 1..9` or `Ctrl-Q n`/`p`.

See [`docs/CONFIGURATION.md`](docs/CONFIGURATION.md) for the complete
grammar, the SSH command structure, postconnect semantics, detached session
storage, and legacy compatibility (`[t-*]`, `[template.*]`, SQLite storage,
old `prefix=2`), and [`docs/WIZARD.md`](docs/WIZARD.md) for the wizard
behavior.

### Fallback session

With `server=detach`, a local workspace outside a profile can save its
single split tree, commands, working directories and classes in
`~/.superterm/session.ini` on exit. With `autorestore=1` (the default),
SuperTerm reads this file at startup when no profile takes priority.
Use a [tab profile](docs/TABS.md) to save multiple desktops.

## Source Layout

```text
src/
├── superterm.lpr   Program entry point and early SSH/TUI dispatch.
├── st_fvui.pas     FreeVision application, menus, panes, focus, and polling.
├── st_dialogs.pas  Class/profile managers, session picker, pane list.
├── st_layout.pas   Binary V/H split tree and pane rectangles.
├── st_pty.pas      POSIX PTYs, fork/exec, I/O, resize, and process cleanup.
├── st_screen.pas   VT100/ANSI parser and virtual screen for each pane.
├── st_clipboard.pas Ten-item client clipboard history and OSC 52 helpers.
├── st_cli.pas      Bilingual control-command parser and daemon client.
├── st_cli_help.pas Structured contextual CLI help and examples.
├── st_server.pas   Session daemon, live tabs, protocol and enumeration.
├── st_server_upgrade.inc Private live-daemon checkpoint and restore.
├── st_upgrade.pas  GNU/Linux sealed checkpoints and rehearsed exec.
├── st_ssh_entry.pas Restricted OpenSSH ForceCommand session adapter.
├── st_ssh_server.pas Dedicated sshd configuration and service administration.
├── st_session.pas  Fallback session and split tree serialization.
├── st_wclass.pas   Window classes ([class.*], legacy [t-*] reader).
├── st_profiles.pas Tab profiles and legacy template flattening.
├── st_config.pas   User settings, prefix key, palette, and paths.
├── st_templates.pas Legacy INI and SQLite template loading.
├── st_kbd.pas      Custom keyboard driver (ESC timeout, CSI/SS3, mouse).
├── st_mouse.pas    PTY/xterm and GNU/Linux virtual-console mouse selection.
├── st_video.pas    Wide renderer, nonblocking output reactor, cursor restore.
├── st_keys.pas     FreeVision key codes to terminal escape sequences.
└── st_debug.pas    Optional runtime logging.
```

`vendor/fv322` is compiled locally before system FreeVision units. It contains
the `Objects`, `Drivers`, `Views`, `Menus`, `App`, `Dialogs`, and `MsgBox`
units plus the project-specific wide-screen and tmux mouse fixes.

## Installation

Prebuilt x86_64 GNU/Linux packages for every release are on the
[releases page](https://github.com/garacil/superterm/releases/latest): a
portable tarball for x86_64 GNU/Linux with glibc 2.34 or newer, plus `.deb`,
`.rpm` and Arch `.pkg.tar.zst`. Each file ships with its `.sha256`. The
[5.2.18 release](https://github.com/garacil/superterm/releases/tag/v5.2.18)
also provides macOS tarballs for Apple Silicon (`arm64`) and for both Intel
and Apple Silicon (`universal`). The binaries are signed ad hoc and have
no Apple notarization. See the [macOS build notes](packaging/macos/README.md).

To build from source instead, for a system install:

```sh
./configure --prefix=/usr/local --sysconfdir=/etc
make release
sudo make install
```

The install contains the executable, README, the Markdown guides in `docs/`, and an
example configuration. An existing configuration is never overwritten.
The optional TCP service is never enabled merely by copying files; prepare or
refresh it explicitly with `sudo superterm ssh-server setup` as described in
[`docs/SSH_SERVER.md`](docs/SSH_SERVER.md).

For a user-local install:

```sh
./configure --prefix="$HOME/.local" \
  --sysconfdir="$HOME/.config"
make install
```

Ensure `$HOME/.local/bin` is in `PATH`.

## Current Limits and Roadmap

Current limitations:

- The dedicated SSH entry is an interactive SuperTerm UI, not a general SSH
  shell: it deliberately rejects remote commands, SCP/SFTP and forwarding.
  Run the ordinary host `sshd` alongside it for those facilities.
- The visible layout supports 16 panes; the wizard intentionally limits a
  quick launch to four panes.
- FreeVision window chrome uses its classic palette. Pane contents and desktop
  art use the rich renderer to preserve their truecolor/256-color data and
  UTF-8 glyphs.
- Activating a profile recreates local PTYs; only detached sessions keep
  processes alive across a switch.
- SSH post-connect commands are passed through SSH as remote commands; the
  wizard feeds its optional command through the connection input stream.

Planned platform and runtime work includes better connection readiness/retry
state and continued macOS parity polish.

## License and Author

Project site: <https://www.superterm.org> · Documentation:
[the wiki](https://github.com/garacil/superterm/wiki) · Releases:
[GitHub](https://github.com/garacil/superterm/releases)

Author: Germán Luis Aracil Boned — August 2026.

### Thanks

- [@fp-textmode-ide](https://github.com/fp-textmode-ide) — reported all four
  of the issues this release closes, and every one of them was real:
  [#1](https://github.com/garacil/superterm/issues/1) `Alt`+key never reaching
  the pane, which turned out to be two independent defects and led to the key
  policy this version ships;
  [#2](https://github.com/garacil/superterm/issues/2) the wheel being lost
  while a button is held;
  [#3](https://github.com/garacil/superterm/issues/3) backspace appearing to
  delete at the wrong place under kitty; and
  [#4](https://github.com/garacil/superterm/issues/4) a block cursor drawn over
  a configured underline one — #3 and #4 being the same second cursor. Fixed.

superterm is free software, released under the GNU General Public License
version 3 (see the `LICENSE` file). The bundled FreeVision fork in
`vendor/fv322` keeps its own licensing notices.
