# Tabs inside a SuperTerm session

A **session** is the workspace you name, share and reconnect to. Since
5.2.16 it can hold up to 32 ordered **tabs**. Each tab has its own desktop
and up to 16 terminal **windows**. The menus and CLI also call these windows
*panes*. All tabs in a session share one server and one session name.

## Try it in a minute

1. Open a session. The bottom row marks the selected tab with brackets,
   usually `[main]`. Press `Ctrl-Q`, release it, then press `e`. Name the
   tab `build`.
2. Click `[+]` to open a shell in another tab. Rename it `logs`. The row
   now shows `build [logs][+]`. Run a command here.
3. Click `build` and use `Ctrl-Q v` to open a second window. Move it by
   its title bar, then minimize it with `Ctrl-Q -`. Switch back to `logs`.
   The command is still running or has finished, and the icon stays in
   `build`. Return to `build` and click the icon to restore the window.
4. Select `logs` and press `Ctrl-Q l` (lowercase L). Enter a profile name,
   for example `daily`. To start another copy, choose **Sessions → New
   session**, give the session a new name and choose `daily`. Both tabs
   open with `logs` selected.

## Controls

Open **Sessions** (`Sesiones` in Spanish) for tab actions or **Windows**
to pick an open tab by name. Substitute the prefix from `[keymap]` for
`Ctrl-Q` if you changed it.

| Action | Default shortcut | Result |
| --- | --- | --- |
| New tab | `Ctrl-Q a` | Append a tab with one shell and select it. It inherits the current desktop dimensions. |
| Rename tab | `Ctrl-Q e` | Edit the selected tab's label. |
| Previous or next | `Ctrl-Q <` or `Ctrl-Q >` | Wrap at either end. These shortcuts work in fullscreen. |
| Select by position | `Ctrl-Q 1` through `Ctrl-Q 9` | Select one of the first nine tabs in display order. |
| Cycle | `Ctrl-Q p` or `Ctrl-Q n` | Previous or next tab. Legacy profiles with one live tab use these and the number keys for profile windows. |
| Move left or right | `Ctrl-Q {` or `Ctrl-Q }` | Swap with the adjacent tab, keeping the same tab selected. Moving stops at the edge. |
| Close tab | `Ctrl-Q u` | Confirm termination of **all programs on this tab**. Esc cancels. |
| Save session as profile | `Ctrl-Q l` | Save all tabs together, including those hidden from view. |
| Manage sessions | `Ctrl-Q s` | Switch to a different session or manage its name and lifetime. |

Names must be unique within the session, ignoring case. Use 1–8 characters.
Avoid periods, commas, square brackets, double quotes, tildes and control
characters. New tabs receive an available label such as `Tab2`.
On narrow terminals the strip shows the selected tab and nearby labels.
Click the `<` and `>` buttons to reach the rest. Fullscreen hides the strip.

Closing a tab selects the tab to its right, or its left neighbor if it was
last in the row. At least one tab remains. Closing its final window with
`Ctrl-Q k` leaves an empty desktop where you can open a window with
`Ctrl-Q c`. An empty tab can also be saved.

## What stays live and what is saved

| Goal | Action | What happens |
| --- | --- | --- |
| Work on another tab | Click its label | Hidden terminals keep their processes, screen contents and scrollback. |
| Leave and return later | `Ctrl-Q d`, then `superterm --attach NAME` | The running server keeps every tab alive, including when no viewer is attached. |
| Update a compatible server on GNU/Linux | [`superterm upgrade NAME`](CLI.md#upgrade-a-running-server-on-gnulinux) | Install the new executable first. All tabs keep their live processes. |
| Recreate a layout after shutdown | `Ctrl-Q l`, then choose the profile in **Sessions → New session** | A new server launches the programs and restores the saved arrangement. |
| Launch an independent copy | `superterm --profile daily --session review` | Starts a new server and reconnects each SSH window, including windows on hidden tabs. |
| End a session | `Ctrl-Q x` in the last viewer, or `superterm kill NAME` | All tabs in that session close. The CLI command also closes a session with attached viewers. |

A profile captures the tab names, order and selection, each desktop's
dimensions, split tree and focus, and each window's title, bounds, icon
slot, minimized, maximized and fullscreen state. It records scrollback
capacity, working directories and window class references or observed
commands. A plain interactive shell starts as a new shell. Screen contents,
scrollback text, shell variables and process memory live only in the
running server.

When several windows share an SSH class, each can have its own
`postconnect` or `cmd`. Saving the profile keeps those overrides and
free-form `connect` commands with their windows. The class supplies the
login settings when the profile is reopened. A plain `ssh host` opens a
fresh login. Commands typed later inside that login are invisible to the
local launcher. For a specific remote session, use a command such as
`ssh -t host superterm attach logs` from the start.

**Review commands before sharing or relaunching a profile.** A foreground
command may include private arguments or repeat an action when it starts.
Saving again updates the profile. Changes made after saving remain in the
live session until you save them again. To preserve the current workspace
while opening another profile, use **Sessions → New session**. Activating a
profile directly or completing the quick wizard replaces the workspace.

## Example profile

This example opens two local shells on separate tabs and selects `logs`.
Add the profile sections to `~/.superterm/superterm.ini` under a name you
have not used. Choose the profile in **Sessions → New session**. To start
it by default, set `default_profile=worktabs` in the existing `[session]`
section.

```ini
[profile.worktabs]
name=worktabs
enabled=1
tabs=1
windows=build,logs
focused_window=1

[profile.worktabs.window.build]
layout=L
focused_pane=0
deskw=96
deskh=24
panes=shell

[profile.worktabs.window.build.pane.shell]
title=Build
bx=4
by=2
bw=72
bh=18

[profile.worktabs.window.logs]
layout=L
focused_pane=0
deskw=96
deskh=24
panes=shell

[profile.worktabs.window.logs.pane.shell]
title=Logs
bx=6
by=3
bw=80
bh=18
zoom=1
```

The [profile format](CONFIGURATION.md#saving-and-restoring-a-session-with-tabs)
uses `windows` for the ordered list of tabs and `panes` for the windows
inside each tab. The focus fields are zero-based. Here `focused_window=1`
selects the second tab. Restoring the maximized Logs window uses its saved
rectangle at `(6,3)`. For an empty tab, use empty `layout=` and `panes=`
values with `focused_pane=-1`.

## Shared sessions and troubleshooting

- **Another viewer switches tabs.** The selection, order, names, focus and
  window changes are shared. Local and [SSH viewers](SSH_SERVER.md) see
  the same tab. Use separate sessions for independent navigation.
- **The CLI targets a different window.** Pane numbers start at 1 on each
  tab. Run `superterm list NAME` to check the selected tab's windows before
  using a [pane command](CLI.md). A tab name cannot be used as a session
  name to reach a hidden window.
- **The server predates tabs.** Updating a client leaves existing servers
  running their original code. Start a new session with the updated binary.
  An older viewer attached to a new server can block tab changes until it
  detaches. Check the version on each viewer with `superterm --version`.
- **The layout is busy.** Finish any move or resize in the attached viewers,
  then retry the tab action.
- **The profile could not be saved.** Check that the session is reachable
  and the user configuration is writable. If another client edited the
  same profile, review the reloaded version before trying again.

For the server protocol, background PTY handling and regression test, see
[Tracing tab changes](DEBUGGING.md#tracing-tab-changes).
