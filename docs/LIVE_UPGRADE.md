# Update a running SuperTerm server

On GNU/Linux, `superterm upgrade SESSION` (Spanish: `superterm actualizar
SESION`) can replace a compatible live server without closing its terminals
or SSH connections. The command targets one exact session name.

The first release with this feature is 5.2.18. Published releases through
5.2.17 do not contain it. Some intervening development builds also contained
the mechanism while reporting 5.2.17, so the running server's capability
matters, not just the invoking client's version. A server which lacks support
stays open and reports that the operation is unsupported.

## Procedure

1. Build or obtain a compatible replacement for the same GNU/Linux host.
2. Install it at the original path used to start the server. Keep that path
   and use an installation method which replaces the old file rather than
   rewriting the executing image in place.
3. Use that installed executable as the account which owns the session.
   An administrator may install it, but the session command runs without
   `sudo`. A separately copied build-tree executable has a different file
   identity and can be refused even when its bytes are identical.
4. Finish any drag, pending login, tab switch or deferred history transfer.
   Run the command with the session's exact name:

   ```sh
   superterm list
   superterm upgrade work
   # Spanish alias:
   superterm actualizar work
   ```

   The two spellings are alternatives. It is also valid to invoke the command
   from one of the session's own terminal windows.

5. Check the exit status and the reply. A successful reply identifies the
   session, unchanged daemon PID and new server version. Confirm that the
   existing windows still accept input and produce output.

The command can run while viewers are attached or while the session is
detached. Repeating it against the same executable file is a successful no-op.
Installing a binary, detaching or reconnecting a viewer alone does not replace
the running server.

## What survives

| State | Result |
| --- | --- |
| Server process and private listener | Same PID, birth identity and listener socket. |
| Tabs and windows | Order, selected tab, layout ratios, geometry, focus and window state are restored. |
| Running programs | Existing PTY masters and child processes are retained. Shell variables and remote process state remain in those processes. |
| SSH connections | Incoming SSH viewers and outgoing SSH panes continue using their existing connections. No SSH service restart is part of this command. |
| Terminal contents | Screen, parser state, alternate screen and scrollback are transferred. |
| Buffered traffic | Pending pane input and connected-client input/output buffers are transferred. Remaining worker results are drained before the checkpoint. |
| Attached viewers | Their connections stay open. Each viewer continues running its original client code until it detaches and reattaches. |

I/O pauses during the transfer. This is not a host-reboot migration or a
disk checkpoint which can revive a session after a server crash. Normal
connection-loss and stalled-viewer policies still apply.

## Refusals and return codes

| Result | Exit | Action |
| --- | --- | --- |
| Success or same executable | `0` | Continue using the workspace. |
| Unsupported | `1` | Leave the old session running. The mechanism cannot be installed retroactively into that process. |
| Busy | `1` | Finish the pending operation and retry. The CLI makes bounded retries only after an explicit busy refusal. |
| Image refused | `1` | Check the original install path, executable permissions and ownership, and invoke the same installed file. |
| State too large | `1` | The old server continues. The anonymous checkpoint is limited to 512 MiB, with bounded individual fields. |
| Restore check refused | `1` | The candidate did not pass restoration rehearsal. The old server remains active. |
| Rollback reported | `1` | A controlled restore failure returned to the pinned original executable. Check the session before another attempt. |
| Missing final confirmation | `3` | The outcome is unknown to the caller. Inspect the session; do not assume refusal or replay automatically. |
| Invalid arguments | `2` | Supply one exact session name, not `.` or an abbreviation. |

Both images must agree on the private checkpoint format and the checked
protocol/record layouts. An incompatible image must pass the rehearsal
before it can adopt any state. Changing the executable's path is not a
supported migration. macOS does not implement this live-upgrade path.

## How the transfer works

The reactor waits for a settled command/layout state, joins its pane workers
and drains their remaining output. It writes the private checkpoint to a
sealed anonymous memory file. This file is inherited inside the daemon;
it is not sent through the public control socket.

A child executes the pinned candidate and validates the complete restore
without adopting or operating on the live panes. Only a successful, complete
rehearsal permits the daemon to execute that candidate itself. The restored
reactor acknowledges success. A controlled load failure can execute the pinned
original image and restore the same checkpoint.

```mermaid
flowchart LR
  A[Running server] --> B[Join workers and drain output]
  B --> C[Seal private checkpoint]
  C --> D{Candidate restore rehearsal}
  D -->|refused| A
  D -->|passed| E[Replace daemon executable]
  E --> F[Restore and acknowledge]
  E -->|controlled restore failure| G[Restore original executable]
  G --> A
```

The mechanism is implemented in [st_upgrade.pas](https://github.com/garacil/superterm/blob/main/src/st_upgrade.pas),
[st_server_upgrade.inc](https://github.com/garacil/superterm/blob/main/src/st_server_upgrade.inc) and the guarded
entry in [superterm.lpr](https://github.com/garacil/superterm/blob/main/src/superterm.lpr). Its descriptor and memory-file
behavior follows the primary Linux references for
[execve](https://man7.org/linux/man-pages/man2/execve.2.html),
[memfd_create](https://man7.org/linux/man-pages/man2/memfd_create.2.html) and
[file sealing](https://man7.org/linux/man-pages/man2/F_ADD_SEALS.2const.html).

## Verification

The [dated validation report](https://github.com/garacil/superterm/blob/main/docs/validation/LIVE_UPGRADE_20270101.md) records
120 distinct regression suites on the isolated upgrade revision and five
focused suites on the subsequent profile integration. It distinguishes those
revisions, Linux-only coverage and a separate termination-fixture follow-up.
It is not a claim that all suites ran on one exact current revision.

Permanent coverage includes:

- [server_upgrade_test.py](https://github.com/garacil/superterm/blob/main/test/server_upgrade_test.py): actual image
  replacement, unchanged daemon/listener, multiple viewers and tabs, 200
  ordered live lines, shell variables, detached upgrade, invocation from an
  existing pane, refusal and controlled rollback;
- [ssh_transport_test.py](https://github.com/garacil/superterm/blob/main/test/ssh_transport_test.py): two real incoming
  OpenSSH viewers and the same outgoing remote shell across exec, with a
  disposable binary and isolated loopback listeners;
- [profile_ssh_test.py](https://github.com/garacil/superterm/blob/main/test/profile_ssh_test.py): retained per-window
  connection recipes and independent profile launches using a deterministic
  local SSH fixture. This test is distinct from the real OpenSSH coverage.

For general operation see [CLI](CLI.md), [tabs and profiles](TABS.md) and the
[dedicated SSH service](SSH_SERVER.md).
