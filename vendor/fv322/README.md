These units are the Free Vision sources from Free Pascal 3.2.2
(source commit `0d122c49534b480be9284c21bd60b53d99904346`).

The system Free Vision units cap views at 255 columns and store the detected
screen dimensions in byte-sized fields. Superterm needs wider terminal panes,
so `views.pas` and `drivers.pas` use an 8192-column draw buffer and word-sized
screen dimensions. The remaining units are rebuilt with them because their
interfaces depend on the Free Vision view and driver units.

`drivers.pas` also carries a small `{$IFDEF DARWIN}` change: on macOS the FPC
RTL mouse unit compiles as a `NOMOUSE` stub (Darwin is a BSD), so it never
enables xterm mouse reporting and `DetectMouse` returns 0. The `{$IFDEF DARWIN}`
blocks in `DetectMouse`/`EnableTmuxMouse` (and the `IsXtermClass` helper) enable
xterm SGR mouse reporting for xterm-class terminals so clicks and drag work in
Terminal.app/iTerm2. Linux/other platforms are unaffected (the branch is
compiled out). The incoming SGR sequences are decoded by the RTL keyboard unit,
which is not stubbed.

SuperTerm sets `Drivers.MouseDriverHandlesTracking` before initializing the
application. Its own `st_mouse` driver enables and disables tracking through
the nonblocking video writer. This bypasses the Free Vision fallback above,
whose direct stdout writes can stall shutdown on a full terminal queue.

`compile.sh` adds this directory before the installed Free Vision unit path;
the system package is not modified.

`views.pas` deliberately lets `TView.MakeLocal` walk the complete owner chain
even when an intermediate local coordinate is negative.  The upstream early
exit assumes that every owner starts inside its parent; SuperTerm's fixed
logical desktop uses a negative local origin for a client-side viewport.  The
complete traversal is the inverse of `MakeGlobal` and keeps mouse coordinates
correct while that viewport is scrolled.

`dialogs.pas` carries a second small `{$IFDEF DARWIN}` change: `TButton.Draw`'s
shadow half-blocks (#220/#223, drawn "as fp IDE") paint their ink in the palette's
shadow colour, which resolves to pure black over the dialog's light grey. On a DOS
VGA cell that read as a soft shade; a modern terminal font renders it as a solid
black bar. The darwin branch keeps the glyphs and lifts only the ink to dark grey
(`(Bc and $F0) or $08`), matching the dark-grey window shadows (`ShadowAttr $08`).
GNU/Linux and Windows builds are byte-identical to before (the branch is compiled
out).
