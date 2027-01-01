# Debugging superterm

For the separate HeapTrc-instrumented build used to audit leaks, invalid
frees and overwrites, see [HEAP_DEBUGGING.md](HEAP_DEBUGGING.md). It documents
`make debug-heap`, per-process memory reports and multi-client stress runs.

superterm traces itself. A build made with `make debug` writes what it is
doing to a file, and if it dies it leaves a report with a backtrace that names
the source file and line. This is how to turn that on, how to read it, and how
to reproduce a problem without a person sitting in front of the terminal.

## The debug build

```sh
make debug          # -> bin/superterm-debug
```

That build carries the runtime checks — range and overflow — and, more
importantly, **it traces on its own**: no environment variable to remember.
The release build in `bin/superterm` keeps line information too (`-gl`), so a
crash report from it also names files and lines; what it does not do is trace
unless asked.

## Turning tracing on

| variable | effect |
|---|---|
| `SUPERTERM_DEBUG=/path/to/file.log` | where to write. A release build traces only when this is set |
| `SUPERTERM_DEBUG_FULL=1` | add the per-frame detail (`video: update`, `draw pane`). `=0` removes it even from a debug build |

A debug build defaults to `/tmp/st-crash.log`, in full mode. Either variable
given from outside wins, `SUPERTERM_DEBUG_FULL=0` included.

The client and the session daemon write to the same file when they share the
variable, and every line carries the role and the pid, so the two can be told
apart afterwards. Give the client a different file to keep them separate from
the start.

The shared file is opened with the operating system's append flag
(`O_CREAT|O_APPEND`) and a private creation mode (`0600`). Each complete
record, including its line ending, is
offered in one write and interrupted or short writes are retried. This avoids
the create/seek/write race of independent Pascal `Text` buffers when several
clients and the daemon start or trace at the same time.

## Tracing a session someone else is going to use

The daemon is a fork of the first client, so it inherits the tracing
variables. Create the session, detach it, and hand over the name: the daemon
stays alive and traces, and the other person attaches when they are ready.

```sh
python3 - <<'PY'
import sys
sys.path.insert(0, 'test')
import stlib
stlib.BIN = 'bin/superterm-debug'
c = stlib.Client('/root', w=120, h=40,
                 env={'SUPERTERM_DEBUG': '/tmp/st-dbg.log',
                      'SUPERTERM_DEBUG_FULL': '1'})
c.drain(3.5)
c.send(b'\x11', 0.5)      # the prefix key
c.send(b'd', 1.6)         # detach
c.wait_exit(timeout=10)
c.close()
print(stlib.run_cli(['list'], '/root').stdout)
PY
```

Then they attach with a trace file of their own:

```sh
SUPERTERM_DEBUG=/tmp/st-dbg-client.log SUPERTERM_DEBUG_FULL=1 \
  bin/superterm-debug attach <session>
```

Two things worth knowing:

- **Sessions are found through `HOME`.** A session created with `HOME=/root`
  appears in that user's ordinary `superterm list`; one created with a
  different `HOME` does not, and the `HOME=` has to travel with the attach
  command.
- Full tracing grows quickly. It is meant for a reproduction, not for a day.

## Reading a trace

Lines are `HH:MM:SS.mmm [pid role] message`, where the role is `client` or
`daemon`. The per-frame lines are the bulk of it and rarely what you want
first:

```sh
grep -v "video: update\|draw pane=" /tmp/st-dbg.log | less
```

| prefix | what it tells you |
|---|---|
| `mouse:` | `TERM`, kernel-console result, the console whose GPM mouse is followed (`gpmvt`, `0` for terminal-emulator input), `ButtonCount`, and the GPM socket (`waitfd`, `-1` when GPM is not connected) — **zero buttons means no mouse at all** |
| `mouse: gpm refused console N …` | GPM closed the connection before sending a single event: it serves a console only to root and to the owner of `/dev/ttyN`, and the line names that owner. SuperTerm does not retry |
| `mouse: gpm connection lost …` / `mouse: gpm reconnected …` | GPM went away after serving the client (a restart or an upgrade) and the client came back on its own; retries start after one second and double up to thirty |
| `video: client output reactor started/stopped` | the independent nonblocking `/dev/tty` writer, its bounded queue, and whether shutdown drained or abandoned bytes |
| `video: physical-submit` | bytes admitted by the UI, pending physical bytes, and admission time; this never includes time blocked in a terminal write |
| `== BOOT:` | startup, followed by `init: sysini=... classes=N profiles=N` |
| `startpane i=N ... win=... term=... scr=WxH` | a pane created locally, with the objects behind it |
| `attach: panes=N geom=N desk=WxH focused=N` | this client attached to a daemon, i.e. it is in remote mode |
| `resize: pane=N ...`, `resize master=fd` | size negotiation, and the ioctl that reaches the pty |
| `pass: ENTER/EXIT pane=N` | passthrough: a pane owning the terminal |
| `command-fifo: enqueue/dequeue seq=N ...` | the single global client-command order; dequeue sequence must match enqueue sequence |
| `layout-lock: acquire/release ...` | ownership of one pane (or every pane for `pane=-1`) during a visual action |
| `layout-commit: owner=N applied=0/1 revision=N` | the atomic final layout; `applied=0` is a rejected competing/stale proposal followed by one authoritative resync |
| `scrollbar: ScrollDraw pane=N value=...` | the scrollbar, and which pane it believes it drives |
| `fvui: RepaintChanges` | an incremental repaint |
| `spawn ok master=fd pid=N program=...` | the program behind a pane |

## When it crashes

The trace ends with a line like:

```
*** FATAL SIGSEGV (invalid memory access) -- report in /tmp/superterm-crash-client-1670688-20260823-145144-6984A5.log
```

The name carries the role, the pid, the date and a hash, so several reports
coexist without overwriting each other. Inside:

- the reason, the role, the pid and the parent, and how long the process had
  been up;
- **a backtrace with file and line**, which is usually the whole answer;
- the last 400 lines of trace.

Read the backtrace from the bottom up: it is the path that led there.

```
SYNCSCROLLBAR,  line 1361 of src/st_fvui.pas    <- died here
REPAINTCHANGES, line 472 of src/st_fvui.pas
DOCLOSEPANE,    line 3940 of src/st_fvui.pas
CLOSE,          line 1532 of src/st_fvui.pas
```

If the backtrace is bare addresses with no names, the binary was built without
line information: rebuild and reproduce.

## Reproducing without a terminal in front of you

`test/stlib.py` is the harness the test battery is built on. It starts a real
client on a pty and reads it with `pyte`, so anything a person can do to
superterm can be done from a script — and measured.

```python
import sys
sys.path.insert(0, 'test')
import stlib

c = stlib.Client(HOME, w=110, h=34, lang='en')   # or args=['--attach', 'name']
c.drain(2.5)
c.send(b'\x1bOQ', 1.5)             # F2
print(c.text())                     # the screen as text
c.screen.buffer[y][x].fg            # a cell's colour: 'default', 'green', 'ff6400'
c.raw()                             # every byte the client wrote to the terminal
stlib.run_cli(['list', '.'], HOME)  # the control CLI against the same session
```

`c.raw()` is the right tool for anything about the terminal itself — mouse
modes, SGR sequences, what is emitted and what is not. `c.screen.buffer` is
the right one for what ends up on screen, cell by cell.

For flicker regressions, `Client.begin_transition_capture()` records each
complete DEC synchronized renderer update separately. This matters because a
single PTY read can contain both the wrong intermediate frame and its final
correction; inspecting only the settled `pyte` screen would make that test
lie. The focused regression exercises two clients and checks minimize,
restore, maximize, character-by-character resize and both directions of
fullscreen (`Ctrl-Q f` with the default prefix):

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/layout_transition_test.py

SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/f5_output_layout_order_test.py
```

The fullscreen ordering test (kept in the legacy-named
`f5_output_layout_order_test.py`) uses two equal-size viewers plus
cursor-positioned output during both animation directions. It checks the
daemon screen, both client mirrors and both physical cursors, so a client
cannot resize optimistically
or parse queued output at a width different from the canonical PTY.

The raw-protocol preview regression verifies the transient half of the same
contract independently of rendering. The preview record introduced by
protocol v14+ remains cosmetic: it requires ordered BOUNDS/WIREFRAME relay to
observers with no owner echo, rejects stale, malformed and non-owner messages,
and proves that unlock or disconnect sends CLEAR without changing the
canonical revision, geometry or actual PTY size:

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/layout_preview_protocol_test.py
```

Protocol v15 adds the viewer-relative `FRAME_LAYOUT_PEER_EV` needed when two
clients own different panes from the same base revision. Its layout payload is
the normal canonical snapshot, but `Changes` is the receiving viewer's
preserve mask. The receiver applies every peer pane, shared focus and visible
lock immediately while retaining only its own in-flight rectangle and older
lease base. It does not treat that peer event as an acknowledgement of its own
commit.

The corresponding regression combines a strict raw-protocol oracle with two
mouse actors and a third physical viewer:

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/concurrent_gesture_test.py
```

Both clients acquire different panes at one revision, interleave one-cell
steps, and release in both orders with `dragcontent=1` and `dragcontent=0`.
The raw half requires the exact viewer-relative preserve/lock masks, ordered
preview sequences, canonical revisions `base+1` and `base+2`, and final PTY
sizes. The rendered half captures every synchronized presentation and proves
that the first committed rectangle coexists with the other still-moving
preview. It then sends another mouse step through the surviving old-base lease
and rejects any `final -> old -> final`, blank frame, destructive clear, stale
lock or divergent final screen.

`test/global_lock_queue_test.py` covers the structural counterpart. It puts
exactly 32 metadata frames in the UI's first Idle batch, followed by a
cancelled visible BOUNDS preview, 34 same-revision layouts and the grant PEER
frame. Tile, Cascade and Minimize all must consume that backlog without ever
presenting `new -> old -> new`, replaying the cosmetic rectangle or committing
it as real geometry.

A preview `CLEAR` is deliberately not a request to paint the old canonical
rectangle. It is ordered immediately before `FRAME_LAYOUT_EV` or
`FRAME_LAYOUT_PEER_EV`; the client keeps the last transient image until that
layout is applied in one suppressed presentation. This matters when Idle's
frame/time budget splits the two adjacent socket frames across ticks: clearing
eagerly would expose one stale frame even though wire order was correct.

The rendered wireframe regression complements that raw protocol oracle with
two real UI clients, monochrome attributes and synchronized output capture.
It pauses at six one-cell move steps and six one-cell grow steps, requiring
the same rectangle and monochrome attribute in both viewers: the actor uses
the ordinary outline and the observer uses its shaded `LOCK` form. It samples
the daemon after every step to prove that canonical pane
geometry and PTY size remain at the baseline until the single final commit,
and repeats keyboard resize with `Esc` to prove atomic cancellation without
changing the revision. Every DEC 2026 presentation is audited for clears,
stray text, partial panes and baseline rollbacks:

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/wireframe_preview_test.py
```

`test/global_command_fifo_test.py` first starts 16 synchronized logger
processes and validates all 1,920 long records for identity, completeness and
absence of mixed lines. It then opens three raw clients, submits 120
distinguishable commands concurrently, and proves from both the PTY text and
the full trace that global dequeue order is exactly global enqueue order.

Two narrower transition tests guard the recently fixed repaint paths:

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/palette_resize_transition_test.py

SUPERTERM_TEST_BIN="$PWD/bin/superterm-debug" \
python3 test/close_all_panes_test.py
```

The palette test inspects the attributes actually rendered before and after a
real PTY resize; it also rejects intermediate clears and duplicate paints.
The close-all test starts 16 panes with two attached clients and requires one
atomic 16-to-0 presentation in each, then proves that either client can create
and use the first pane again.

Useful keys, all of them the prefix byte (`\x11`, Ctrl-Q by default) plus a
chord: `\x11f` fullscreen, `\x11z` maximize, `\x11x` close the pane, `\x11o`
next pane, `\x111` go to window 1, `\x11x` exit. `\x11\x11` sends one literal
prefix. Bare keys now prove the opposite: `\x1b[15~` (F5), `\x1bOQ` (F2) and
`\x1bb` (Alt-b) must arrive at the pane unchanged and trigger nothing. Mouse
reports are SGR 1006: `\x1b[<0;COL;ROWM` presses and `...m` releases. Row 1 is
the menu bar — a click there opens a menu and swallows the keys that follow.

## Tracing tab changes

The [tab guide](TABS.md) describes the visible behavior. To reproduce a
switch, save, detach and restart in an isolated test home, run the focused
test from a configured checkout.

```sh
make test-runtime
SUPERTERM_TEST_BIN="$PWD/bin/superterm-test" python3 test/session_tabs_test.py
```

The test drives a real terminal with a custom prefix. It makes a background
shell write more than one PTY buffer, moves and minimizes a window, maximizes
another tab, checks two attached clients and restarts from the saved profile.
A successful switch keeps the same session ID and socket. A restart from
the profile creates a different ID.

### Following a switch through the source

1. **Request.** `TSuperApp.TabCommand` in `src/st_fvui.pas` sends
   `FRAME_TAB` (44) on the existing connection. The pane field holds the
   operation. Selection carries a zero-based index as text and rename
   carries the new label. The client advertises `ATTACH_CAP_TABS` (2) in
   protocol 16. The server rejects a change while a viewer lacks that
   capability or a layout lease is held.
2. **State.** In `src/st_server.pas`, `TDetachedSession.ChangeTab` stops
   pane workers, cancels previews and updates the ordered `FTabs` array.
   The selected slot refers to the session itself. Other `TTabState`
   objects keep their layouts, window geometry, focus, titles, PTYs and
   terminal screens. `psBackground` in the main poll loop continues to
   drain hidden PTYs into their screens. Only the selected tab streams
   output to viewers.
3. **Display.** The server increments its revision and sends
   `FRAME_SESSION`, one `FRAME_SCREEN` per selected pane and `FRAME_READY`.
   The optional session tail carries the active index, count and ordered
   names. `TSuperApp.ReceiveTab` collects screens in order before replacing
   the old views. An empty tab goes straight to `FRAME_READY`.
   Viewers advertising `ATTACH_CAP_STREAM` (4) get the current grids first.
   `FRAME_HISTORY` (47) then sends rows newest first, alternating panes
   when the socket is writable and live output has drained. Each row begins
   with a signed 32-bit cell count. A negative count encodes a uniform row
   as a template cell and one byte per glyph. Other rows carry full cells.
   Pane numbers refer to the snapshot. Clearing history discards later blocks
   from that snapshot. Older viewers receive the original complete screens.
   Renaming or moving the selected tab uses `FRAME_TAB_META` (48) with the
   session metadata alone when the viewer supports this capability.
4. **Acknowledgement.** Each viewer sends `FRAME_TAB_ACK` (45) with the
   installed revision. Until it matches `TabPending`, the server ignores
   that viewer's input and pane changes. This prevents a delayed keystroke
   from reaching a different program that reused a pane index. Detach,
   close and host size reports remain available.

### Following a profile save

`FRAME_CTL_TABS` (46) uses a separate control connection. The server pauses
pane workers and captures all tab layouts in one reactor turn. The reply
contains an INI profile with `tabs=1`. The client supplies the profile name
and calls `UpsertUserProfileAtomic` in `src/st_profiles.pas` to check for
conflicting edits and commit the file. Compare `windows`, `focused_window`
and each tab's `focused_pane`, bounds and `icon_slot` when investigating a
restore. `RestoreTabs` starts the remaining tabs from the same profile the
client used to construct the selected desktop.

## Traps worth knowing before you measure

- **A shell echoes what is typed**, and the echo carries the same words as the
  output. Waiting for a marker that also appears in the command line measures
  the echo. Assemble the marker in the shell — `E=EN'D'`, then `printf '%s' "$E"`
  — so the word exists only in the output.
- **A line printed with a trailing `\r` and no newline is overwritten by the
  next prompt.** The renderer coalesces frames on purpose, so a line that only
  existed between two frames may never be emitted at all. End in `\n` when the
  point is to check what was painted.
- **Pictures are read from where they are installed** — `$SUPERTERM_BACKGROUNDS`,
  `~/.superterm/backgrounds`, then the system directory — before the source
  tree. After editing a `.art`, run `make install` or you will measure the old
  one.
