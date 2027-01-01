(*
  Author: German Luis Aracil Boned
  Project: superterm - terminal with autologin, splits and sessions
  Unit: st_screen - virtual screen + VT100/ANSI parser
*)

unit st_screen;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Math, Classes;

const
  MAX_SCREEN_SCROLLBACK = 100000;
  // Geometry the snapshot validator accepts. It must not be narrower than the
  // geometry the application itself can build: a pane on an 8192-column
  // terminal is a legal screen, and capping the loader at 4096 meant such a
  // screen could be saved but never loaded back -- the attach failed and the
  // pane came up as garbage. Kept in one place so producer and consumer agree.
  MAX_SCREEN_COLS = 8192;   // >= the vendor's MaxViewWidth
  MAX_SCREEN_ROWS = 4096;
  // attribute bits
  A_BOLD = $0100;
  A_UNDER = $0200;
  A_REVERSE = $0400;
  A_FGDEF = $0800;
  A_BGDEF = $1000;
  // Bright foreground. Kept SEPARATE from A_BOLD: A_BOLD is the WEIGHT
  // (SGR 1 / 22) while this is the high bit of the 16-color foreground (SGR
  // 90-97 and the bright half of an approximated 256-color). Overloading
  // A_BOLD meant SGR 22 ("normal intensity") also demoted the COLOR, which
  // turned a TUI's grey text pure black. Bit 3 of the fg nibble is free
  // (it only ever holds 0..7), so every "Attr and $FFF0" that changes the
  // foreground clears the bright bit automatically.
  A_FGBRIGHT = $0008;
  // SGR 2: faint / dim. Rich TUIs mark all their secondary text with it
  // (hints, shortcuts, placeholders); ignoring it painted that text at exactly
  // the same weight as the primary text and flattened the UI's hierarchy.
  // Mutually exclusive with A_BOLD, and SGR 22 clears both.
  A_FAINT = $2000;
  // SGR 8: conceal. The application asked for this text NOT to be shown --
  // TUI password fields and form widgets use it -- so rendering it in clear
  // leaks the secret onto the screen, into the scrollback and into `capture`.
  A_CONCEAL = $4000;

type
  TCell = record
    Txt: array[0..7] of AnsiChar;
    Len: byte;
    Attr: word;
    Cont: boolean; // continuation cell of a wide character
    // truecolor kept alongside the 16-color Attr fallback: 0 = use Attr,
    // else $01RRGGBB. The rich renderer emits these directly; the CP437
    // FreeVision path keeps using Attr.
    FgRGB, BgRGB: LongWord;
  end;

  TRow = array of TCell;
  TGridArray = array of TRow;
  // psDcs/psDcsEsc consume string sequences (DCS ESC P, SOS ESC X, PM ESC ^,
  // APC ESC _) up to their ST/BEL terminator and DISCARD them, so an app's
  // capability query (e.g. XTGETTCAP "ESC P + q ... ESC \") never leaks its
  // payload onto the grid as stray characters. Appended to keep existing
  // ordinals stable for the serialized parser state.
  TParserState = (psGround, psEsc, psCsi, psOsc, psCharset, psOscEsc,
    psDcs, psDcsEsc);
  TCharBuf = array[0..7] of AnsiChar; // buffer for one UTF-8 codepoint
  // what the application asked the terminal to report about the mouse.
  // ?9 X10 presses | ?1000 presses and releases | ?1002 plus motion while a
  // button is held | ?1003 plus every motion. Kept as a bitmask, so that
  // "?1002h ?1003h ?1003l" falls back to ?1002 the way xterm does.
  TMouseTrack = (mtOff, mtX10, mtNormal, mtButton, mtAny);
  // and in which encoding: X10 bytes (the default), UTF-8 (?1005), SGR
  // (?1006), urxvt (?1015) or pixels (?1016, reported in cells here)
  TMouseProto = (mpX10, mpUtf8, mpSGR, mpUrxvt, mpPixel);

  TOsc52Event = record
    Selection: RawByteString;
    Payload: RawByteString;
  end;
  TOsc52EventArray = array of TOsc52Event;

  TScreen = class
  private
    FGrid: TGridArray;
    FAltGrid: TGridArray;   // alt screen buffer
    FUsingAlt: boolean;
    FPendingWrap, FSaveWrap, FAltSaveWrap: boolean;
    FInsertMode, FShiftG1: boolean;
    FGraphics: array[0..1] of boolean;
    FCharsetTarget: AnsiChar;
    FLastGlyph: TCharBuf;
    FLastLen: byte;
    // scrollback
    FSBRing: array of TRow;
    FSBCount: integer;
    FSBHead: integer;
    FHistoryToken: integer;  // original pane index + 1 until replacement/clear
    FViewTop: integer;         // 0 = live; >0 = lines back
    // parser
    FPState: TParserState;
    FPParams: array[0..15] of integer;
    FPCount: integer;
    // which CSI parameters were introduced by ':' rather than ';'. The colon
    // form of truecolor is "38:2:<colour-space>:R:G:B" -- it carries an extra
    // field the semicolon form does not -- so the separator has to be known
    // or the channels come out shifted by one.
    FPColon: array[0..15] of boolean;
    FPPriv: boolean;
    FPrivOther: boolean;    // CSI private intro < = > (consumed but NOT acted on)
    FPrivIntro: AnsiChar;   // which of < = > it was
    FUtfBuf: array[0..7] of byte;
    FUtfLen: byte;
    FUtfNeed: byte;
    FOscBuf: RawByteString;
    FOscLen: integer;
    FSaveX, FSaveY: integer;
    // DECSC (ESC 7) saves cursor AND graphic rendition; DECRC (ESC 8) restores
    // both. Keeping only the position left attributes leaking across a restore.
    FSaveAttr: word;
    FSaveFgRGB, FSaveBgRGB: LongWord;
    // The alternate screen (?1049) has its OWN save slot in xterm, independent
    // of DECSC, and it too saves the graphic rendition. Without this an app
    // that exits the alt screen without an explicit SGR reset (some do
    // exactly that) left its last attributes -- typically bold -- applied
    // to every byte the shell printed afterwards.
    FAltSaveX, FAltSaveY: integer;
    FAltSaveAttr: word;
    FAltSaveFgRGB, FAltSaveBgRGB: LongWord;
    FInterm: AnsiChar;      // CSI intermediate byte (e.g. ' ' of DECSCUSR)
    FAutoWrap: boolean;     // DECAWM ?7 (default on)
    // DECCKM ?1: the cursor keys send SS3 (ESC O A) instead of CSI (ESC [ A).
    // Every curses program sets it (keypad(TRUE)), and then IGNORES the CSI
    // form -- which is why the arrows did nothing in top and htop.
    FAppCursor: boolean;
    // DECKPAM (ESC =) / DECKPNM (ESC >): numeric keypad in application mode.
    // Parsed and kept so it does not leak as text; FreeVision cannot tell a
    // keypad arrow from a cursor arrow, so there is nothing to translate.
    FAppKeypad: boolean;
    FBracketedPaste: boolean;
    FMouseBits: word;          // bit0 ?9, bit1 ?1000, bit2 ?1002, bit3 ?1003
    FMouseProto: TMouseProto;
    // xterm's modifyOtherKeys as the application set it with CSI > 4 ; n m:
    // 0 = keys as a VT100 sends them, 1 = modified keys that have no such
    // form are reported, 2 = every modified key is reported
    FModifyOtherKeys: byte;
    FOscOverflow: boolean;
    FOsc52Queue: TOsc52EventArray;
    function GetMouseTrack: TMouseTrack;
    procedure ClearCell(var C: TCell);
    procedure EraseCell(var C: TCell; AAttr: word);
    procedure InsertCells(N: integer);
    procedure ResizeGrid(var AGrid: TGridArray; OldWidth, OldHeight,
      NewWidth, NewHeight: integer);
    procedure CopyGrid(const Source: TGridArray; out Target: TGridArray);
    procedure BlankRow(y: integer; AAttr: word);
    procedure AppendZeroWidth(const S: RawByteString);
    procedure PutAsciiChar(b: byte; AAttr: word);
    procedure PutRawChar(const b: TCharBuf; alen: byte; AAttr: word);
    procedure ScrollUp(n: integer);
    procedure ScrollDown(n: integer);
    procedure LineFeed;
    procedure PutCharByte(b: byte);
    procedure DoCSI(final: AnsiChar);
    procedure DoPrivateCSI(final: AnsiChar);
    procedure DispatchEsc(c: AnsiChar);
    procedure FinishOsc;
    procedure QueueOsc52(const ASelection, APayload: RawByteString);
    function GetParam(i, def: integer): integer;
    procedure SetCellStr(x, y: integer; const S: RawByteString; AAttr: word);
    procedure EraseRange(x1, y1, x2, y2: integer; AAttr: word);
    procedure PushScrollRow(const R: TRow);
  public
    Width, Height: integer;
    CursorX, CursorY: integer;
    ScrollTop, ScrollBot: integer;
    CursorVisible: boolean;
    CursorStyle: integer;   // DECSCUSR: 0 def | 1/2 block | 3/4 under | 5/6 bar
    Attr: word; // current attr of the stream (16-color fallback)
    AttrFgRGB, AttrBgRGB: LongWord; // current truecolor of the stream (0=none)
    Dirty: boolean;
    MaxScrollBack: integer;    // history capacity (0 = no history)
    constructor Create(AWidth, AHeight: integer; AMaxScrollBack: integer = 10000);
    destructor Destroy; override;
    procedure Resize(AWidth, AHeight: integer);
    procedure WriteBytes(const Buf; Count: integer);
    procedure ClampCursor;
    procedure ResetSoft;
    // RIS (ESC c): full reset -- what `reset` sends (terminfo rs1). Unlike the
    // soft reset it also ERASES the screen, leaves the alternate buffer and
    // drops the scrollback.
    procedure ResetHard;
    // what the application asked the keyboard to send (see the fields)
    property AppCursorKeys: boolean read FAppCursor;
    property AppKeypad: boolean read FAppKeypad;
    property BracketedPaste: boolean read FBracketedPaste;
    property ModifyOtherKeys: byte read FModifyOtherKeys;
    // mouse reporting the application asked for (mtOff = it wants none)
    property MouseTrack: TMouseTrack read GetMouseTrack;
    property MouseProto: TMouseProto read FMouseProto;
    function ViewOffset: integer;
    // absolute viewport position: 0 = live screen, N = N lines back
    procedure SetViewOffset(AOffset: integer);
    procedure ScrollViewport(ADelta: integer);  // + back, - forward
    // the application is on the alternate screen (?1049): there is no
    // history there, and the scrollbar and the wheel behave accordingly
    property UsingAlt: boolean read FUsingAlt;
    function DisplayRow(y: integer): TRow;
    procedure SaveToStream(Stream: TStream; HistoryToken: integer = 0);
    function SnapshotRows: TGridArray;
    class procedure WriteHistoryRow(Stream: TStream; const Row: TRow); static;
    function PrependHistory(Stream: TStream): boolean;
    property HistorySource: integer read FHistoryToken;
    function LoadFromStream(Stream: TStream): boolean;
    // text capture: absolute rows 0..HistoryRows-1 = history (the oldest
    // first) and HistoryRows..HistoryRows+Height-1 = live screen
    class function CellWidth(const S: RawByteString): integer; static;
    function HistoryRows: integer;
    function AbsRow(AIndex: integer): TRow;
    procedure RenderTextRange(AFrom, ACount: integer; AOut: TStream);
    function RenderSelection(AStartRow, AStartCol, AEndRow,
      AEndCol: integer): RawByteString;
    // the bytes that draw the live grid on a cleared terminal of this size
    // and leave its cursor, pen, scrolling region and autowrap as the
    // program left them, so the program's next bytes can follow on directly
    function RedrawBytes: RawByteString;
    function TakeOsc52(out ASelection, APayload: RawByteString): boolean;
    property Grid: TGridArray read FGrid;
  end;

implementation

const
  MAX_OSC_BYTES = 2 * 1024 * 1024;
  MAX_OSC52_EVENTS = 16;
  MAX_SELECTION_BYTES = 1024 * 1024 - 16;

// history rows are stored without their trailing blanks (see below)
function TrimRow(const R: TRow): TRow; forward;

constructor TScreen.Create(AWidth, AHeight: integer; AMaxScrollBack: integer);
begin
  inherited Create;
  Width := AWidth;
  Height := AHeight;
  CursorX := 0;
  CursorY := 0;
  ScrollTop := 0;
  ScrollBot := Height - 1;
  CursorVisible := True;
  CursorStyle := 0;
  Attr := A_FGDEF or A_BGDEF;
  AttrFgRGB := 0;
  AttrBgRGB := 0;
  // saved-cursor slots start at the default rendition: restoring one that was
  // never saved must not paint black on black
  FSaveAttr := A_FGDEF or A_BGDEF;
  FSaveFgRGB := 0;
  FSaveBgRGB := 0;
  FAltSaveAttr := A_FGDEF or A_BGDEF;
  FAltSaveFgRGB := 0;
  FAltSaveBgRGB := 0;
  Dirty := True;
  FUsingAlt := False;
  FAutoWrap := True;
  FAppCursor := False;
  FAppKeypad := False;
  FBracketedPaste := False;
  FMouseBits := 0;
  FMouseProto := mpX10;
  FOscOverflow := False;
  FOscLen := 0;
  FOsc52Queue := nil;
  FInterm := #0;
  MaxScrollBack := AMaxScrollBack;
  if MaxScrollBack < 0 then
    MaxScrollBack := 0;
  if MaxScrollBack > MAX_SCREEN_SCROLLBACK then
    MaxScrollBack := MAX_SCREEN_SCROLLBACK;
  FHistoryToken := 0;
  FSBCount := 0;
  FSBHead := 0;
  FViewTop := 0;
  if MaxScrollBack > 0 then
    SetLength(FSBRing, MaxScrollBack);
  Resize(AWidth, AHeight);
end;

destructor TScreen.Destroy;
begin
  inherited;
end;

procedure TScreen.ClearCell(var C: TCell);
begin
  FillChar(C, SizeOf(C), 0);
  C.Attr := A_FGDEF or A_BGDEF;
end;

procedure TScreen.EraseCell(var C: TCell; AAttr: word);
begin
  ClearCell(C);
  C.Attr := AAttr;
  C.FgRGB := AttrFgRGB;
  C.BgRGB := AttrBgRGB;
end;

procedure TScreen.InsertCells(N: integer);
var
  Remaining, I: integer;
begin
  N := Min(N, Width - CursorX);
  if N <= 0 then Exit;
  Remaining := Width - CursorX - N;
  if Remaining > 0 then
    Move(FGrid[CursorY][CursorX], FGrid[CursorY][CursorX + N],
      Remaining * SizeOf(TCell));
  for I := CursorX to CursorX + N - 1 do EraseCell(FGrid[CursorY][I], Attr);
end;

procedure TScreen.ResizeGrid(var AGrid: TGridArray; OldWidth, OldHeight,
  NewWidth, NewHeight: integer);
var
  NewGrid: TGridArray;
  x, y, CopyWidth, CopyHeight: integer;
begin
  if AGrid = nil then
    Exit;
  NewGrid := Default(TGridArray);
  SetLength(NewGrid, NewHeight);
  for y := 0 to NewHeight - 1 do
  begin
    SetLength(NewGrid[y], NewWidth);
    for x := 0 to NewWidth - 1 do
      ClearCell(NewGrid[y][x]);
  end;
  CopyWidth := Min(OldWidth, NewWidth);
  CopyHeight := Min(OldHeight, NewHeight);
  for y := 0 to CopyHeight - 1 do
    for x := 0 to CopyWidth - 1 do
      NewGrid[y][x] := AGrid[y][x];
  AGrid := NewGrid;
end;

procedure TScreen.CopyGrid(const Source: TGridArray; out Target: TGridArray);
var
  y: integer;
begin
  Target := Default(TGridArray);
  SetLength(Target, Length(Source));
  for y := 0 to High(Source) do
    Target[y] := Copy(Source[y], 0, Length(Source[y]));
end;

procedure TScreen.BlankRow(y: integer; AAttr: word);
var
  x: integer;
begin
  if (y < 0) or (y >= Height) then
    Exit;
  for x := 0 to Width - 1 do
  begin
    EraseCell(FGrid[y][x], AAttr);
  end;
end;

procedure TScreen.Resize(AWidth, AHeight: integer);
var
  NewGrid: TGridArray;
  x, y, cw, ch, Lost, Spare, SrcY, OldWidth, OldHeight: integer;
begin
  cw := AWidth;
  ch := AHeight;
  if cw < 1 then cw := 1;
  if ch < 1 then ch := 1;
  // clamp here so no caller can build a screen the serializer cannot round
  // trip (a resize request arrives from the network and is not trusted)
  if cw > MAX_SCREEN_COLS then cw := MAX_SCREEN_COLS;
  if ch > MAX_SCREEN_ROWS then ch := MAX_SCREEN_ROWS;
  Lost := 0;
  if (cw = Width) and (ch = Height) and (FGrid <> nil) then
    Exit;
  OldWidth := Width;
  OldHeight := Height;
  NewGrid := Default(TGridArray);
  SetLength(NewGrid, ch);
  for y := 0 to ch - 1 do
  begin
    SetLength(NewGrid[y], cw);
    for x := 0 to cw - 1 do
      ClearCell(NewGrid[y][x]);
  end;
  if FGrid <> nil then
  begin
    // when shrinking: the top lines that are lost go to the history
    Lost := OldHeight - ch;
    if Lost < 0 then
      Lost := 0;
    // ...but give up the BOTTOM rows first, while they are blank and below the
    // cursor. A pane is created at one size and laid out to its final, slightly
    // smaller one a moment later (108x31 -> 106x30 here). If the program in it
    // has already written its first line by then, scrolling the top away puts
    // that line in the scrollback and off the visible screen -- for a shrink
    // that had empty rows going spare. That is how a window class whose command
    // starts `echo SOMETHING` lost its first line on macOS, where openpty lets
    // the child write before the layout settles; GNU/Linux normally resized
    // first and so never showed it. Sleeping before the echo "fixed" it for the
    // same reason, which is what gave the ordering away.
    // Real terminals shrink this way: empty space below the cursor goes before
    // any content does.
    Spare := 0;
    y := OldHeight - 1;
    while (Spare < Lost) and (y > CursorY) and
          (Length(TrimRow(FGrid[y])) = 0) do
    begin
      Inc(Spare);
      Dec(y);
    end;
    Dec(Lost, Spare);
    // blank rows are not worth keeping: a fresh pane shrunk by the tiler
    // would otherwise start life with "history" and grow a scrollbar for it
    if (Lost > 0) and not FUsingAlt then
      for y := 0 to Lost - 1 do
        if Length(TrimRow(FGrid[y])) > 0 then
          PushScrollRow(Copy(FGrid[y], 0, OldWidth));
    for y := 0 to ch - 1 do
    begin
      if ch < OldHeight then
        SrcY := y + Lost
      else
        SrcY := y;
      if SrcY < OldHeight then
        for x := 0 to Min(cw, OldWidth) - 1 do
          NewGrid[y][x] := FGrid[SrcY][x];
    end;
  end;
  if FAltGrid <> nil then
    ResizeGrid(FAltGrid, OldWidth, OldHeight, cw, ch);
  FGrid := NewGrid;
  Width := cw;
  Height := ch;
  if CursorX >= Width then CursorX := Width - 1;
  Dec(CursorY, Lost);
  if CursorY >= Height then CursorY := Height - 1;
  if CursorY < 0 then CursorY := 0;
  ScrollTop := 0;
  ScrollBot := Height - 1;
  FPendingWrap := False;
  if FViewTop > FSBCount then
    FViewTop := FSBCount;
  Dirty := True;
end;

function TScreen.GetMouseTrack: TMouseTrack;
begin
  if (FMouseBits and 8) <> 0 then Result := mtAny
  else if (FMouseBits and 4) <> 0 then Result := mtButton
  else if (FMouseBits and 2) <> 0 then Result := mtNormal
  else if (FMouseBits and 1) <> 0 then Result := mtX10
  else Result := mtOff;
end;

function TScreen.ViewOffset: integer;
begin
  Result := FViewTop;
end;

procedure TScreen.SetViewOffset(AOffset: integer);
begin
  if (FSBCount <= 0) or (AOffset < 0) then
    AOffset := 0;
  if AOffset > FSBCount then
    AOffset := FSBCount;
  if AOffset = FViewTop then
    Exit;
  FViewTop := AOffset;
  Dirty := True;
end;

procedure TScreen.ScrollViewport(ADelta: integer);
var
  T: Int64;
begin
  // Int64: ScrollViewport(MaxInt) is the "go to the top" idiom, and
  // FViewTop + MaxInt overflowed, wrapped negative, and landed on 0 --
  // the bottom -- whenever the view was already scrolled
  T := Int64(FViewTop) + ADelta;
  if T < 0 then T := 0;
  if T > FSBCount then T := FSBCount;
  SetViewOffset(T);
end;

function TScreen.DisplayRow(y: integer): TRow;
var
  k, a, slot: integer;
begin
  Result := nil;
  if (y < 0) or (y >= Height) then
    Exit;
  if FViewTop > FSBCount then
    k := FSBCount
  else
    k := FViewTop;
  a := FSBCount - k + y;
  if a < FSBCount then
  begin
    slot := (FSBHead - FSBCount + a + MaxScrollBack) mod MaxScrollBack;
    Result := Copy(FSBRing[slot], 0, MaxInt);
  end
  else
    Result := Copy(FGrid[a - FSBCount], 0, MaxInt);
end;

procedure WriteScreenString(Stream: TStream; const S: RawByteString);
var
  L: Longint;
begin
  L := Length(S);
  Stream.WriteBuffer(L, SizeOf(L));
  if L > 0 then
    Stream.WriteBuffer(S[1], L);
end;

function ReadScreenString(Stream: TStream; out S: RawByteString): boolean;
var
  L: Longint;
begin
  Result := False;
  S := '';
  L := Default(Longint);
  Stream.ReadBuffer(L, SizeOf(L));
  if (L < 0) or (L > MAX_OSC_BYTES) then
    Exit;
  SetLength(S, L);
  if L > 0 then
    Stream.ReadBuffer(S[1], L);
  Result := True;
end;

procedure SaveScreenGrid(Stream: TStream; const G: TGridArray);
var
  Y, N: Longint;
begin
  N := Length(G);
  Stream.WriteBuffer(N, SizeOf(N));
  for Y := 0 to N - 1 do
  begin
    N := Length(G[Y]);
    Stream.WriteBuffer(N, SizeOf(N));
    if N > 0 then Stream.WriteBuffer(G[Y][0], N * SizeOf(TCell));
  end;
end;

function LoadScreenGrid(Stream: TStream; out G: TGridArray): boolean;
var
  Y, Rows, Cols: Longint;
begin
  Result := False;
  G := nil;
  Rows := Default(Longint);
  Cols := Default(Longint);
  Stream.ReadBuffer(Rows, SizeOf(Rows));
  if (Rows < 0) or (Rows > MAX_SCREEN_ROWS) then
    Exit;
  SetLength(G, Rows);
  for Y := 0 to Rows - 1 do
  begin
    Stream.ReadBuffer(Cols, SizeOf(Cols));
    if (Cols < 0) or (Cols > MAX_SCREEN_COLS) then
      Exit;
    SetLength(G[Y], Cols);
    if Cols > 0 then Stream.ReadBuffer(G[Y][0], Cols * SizeOf(TCell));
  end;
  Result := True;
end;

function TScreen.HistoryRows: integer;
begin
  Result := FSBCount;
end;

function TScreen.AbsRow(AIndex: integer): TRow;
var
  Slot: integer;
begin
  Result := nil;
  if AIndex < 0 then
    Exit;
  if AIndex < FSBCount then
  begin
    // same ring formula as SaveToStream/DisplayRow
    Slot := (FSBHead - FSBCount + AIndex + MaxScrollBack) mod MaxScrollBack;
    Result := FSBRing[Slot];
  end
  else if AIndex - FSBCount < Height then
    Result := FGrid[AIndex - FSBCount];
end;

// one row of cells to plain UTF-8 text: the raw bytes of each cell
// (Txt[0..Len-1]), a space for empty cells, wide-character continuations
// are skipped, and trailing blanks are trimmed
function RowToUtf8(const R: TRow): RawByteString;
var
  x, i, LastNonBlank: integer;
  S: RawByteString;
begin
  Result := '';
  if R = nil then
    Exit;
  LastNonBlank := -1;
  for x := 0 to High(R) do
    if (not R[x].Cont) and ((R[x].Attr and A_CONCEAL) = 0) and (R[x].Len > 0) and
       ((R[x].Len <> 1) or (R[x].Txt[0] <> ' ')) then
      LastNonBlank := x;
  S := '';
  for x := 0 to LastNonBlank do
  begin
    if R[x].Cont then
      continue;
    if (R[x].Len = 0) or ((R[x].Attr and A_CONCEAL) <> 0) then
      S := S + ' '
    else
      for i := 0 to R[x].Len - 1 do
        S := S + R[x].Txt[i];
  end;
  Result := S;
end;

procedure TScreen.RenderTextRange(AFrom, ACount: integer; AOut: TStream);
var
  Total, i: integer;
  S: RawByteString;
const
  NL: AnsiChar = #10;
begin
  Total := FSBCount + Height;
  if AFrom < 0 then
    AFrom := 0;
  if AFrom + ACount > Total then
    ACount := Total - AFrom;
  for i := AFrom to AFrom + ACount - 1 do
  begin
    S := RowToUtf8(AbsRow(i));
    if Length(S) > 0 then
      AOut.WriteBuffer(S[1], Length(S));
    AOut.WriteBuffer(NL, 1);
  end;
end;

function TScreen.RenderSelection(AStartRow, AStartCol, AEndRow,
  AEndCol: integer): RawByteString;
var
  R: TRow;
  Row, X, I, C1, C2, T: integer;
  Line: RawByteString;
begin
  Result := '';
  if (AEndRow < AStartRow) or
     ((AEndRow = AStartRow) and (AEndCol < AStartCol)) then
  begin
    T := AStartRow; AStartRow := AEndRow; AEndRow := T;
    T := AStartCol; AStartCol := AEndCol; AEndCol := T;
  end;
  if AStartRow < 0 then AStartRow := 0;
  if AEndRow >= FSBCount + Height then AEndRow := FSBCount + Height - 1;
  if (AStartRow > AEndRow) or (AStartRow >= FSBCount + Height) then
    Exit;

  for Row := AStartRow to AEndRow do
  begin
    R := AbsRow(Row);
    if Row = AStartRow then C1 := AStartCol else C1 := 0;
    if Row = AEndRow then C2 := AEndCol else C2 := Width - 1;
    if C1 < 0 then C1 := 0;
    if C2 >= Width then C2 := Width - 1;
    if (C1 < Length(R)) and R[C1].Cont then
      while (C1 > 0) and R[C1].Cont do Dec(C1);
    Line := '';
    if C1 <= C2 then
      for X := C1 to C2 do
      begin
        if (X < Length(R)) and R[X].Cont then Continue;
        if (X >= Length(R)) or (R[X].Len = 0) or ((R[X].Attr and A_CONCEAL) <> 0) then
          Line := Line + ' '
        else
          for I := 0 to R[X].Len - 1 do
            Line := Line + R[X].Txt[I];
      end;
    while (Line <> '') and (Line[Length(Line)] = ' ') do
      SetLength(Line, Length(Line) - 1);
    if Length(Result) + Length(Line) + Ord(Row < AEndRow) >
       MAX_SELECTION_BYTES then
      Exit('');
    Result := Result + Line;
    if Row < AEndRow then
      Result := Result + #10;
  end;
end;

function TScreen.RedrawBytes: RawByteString;
var
  Buf, Pen, Want: RawByteString;
  BufLen, Rows, Cols, x, y, Last, Col: integer;
  R: TRow;

  procedure Put(const S: RawByteString);
  var
    NewCap: integer;
  begin
    if S = '' then
      Exit;
    if BufLen + Length(S) > Length(Buf) then
    begin
      NewCap := Length(Buf) * 2;
      if NewCap < 4096 then NewCap := 4096;
      while NewCap < BufLen + Length(S) do
        NewCap := NewCap * 2;
      SetLength(Buf, NewCap);
    end;
    Move(S[1], Buf[BufLen + 1], Length(S));
    Inc(BufLen, Length(S));
  end;

  function Color(AValue: LongWord; AExtended: integer): RawByteString;
  begin
    if (AValue shr 24) = 1 then
      Result := ';' + IntToStr(AExtended) + ';2;' +
        IntToStr((AValue shr 16) and $FF) + ';' +
        IntToStr((AValue shr 8) and $FF) + ';' + IntToStr(AValue and $FF)
    else
      Result := ';' + IntToStr(AExtended) + ';5;' + IntToStr(AValue and $FF);
  end;

  // a reset, then exactly the rendition the parser recorded: the colours
  // are the program's, so nothing here folds bold into bright or paints a
  // default background
  function Rendition(AAttr: word; AFg, ABg: LongWord): RawByteString;
  var
    n: integer;
  begin
    Result := #27'[0';
    if (AAttr and A_BOLD) <> 0 then Result := Result + ';1';
    if (AAttr and A_FAINT) <> 0 then Result := Result + ';2';
    if (AAttr and A_UNDER) <> 0 then Result := Result + ';4';
    if (AAttr and A_REVERSE) <> 0 then Result := Result + ';7';
    if (AAttr and A_CONCEAL) <> 0 then Result := Result + ';8';
    if ((AFg shr 24) = 1) or ((AFg shr 24) = 3) then
      Result := Result + Color(AFg, 38)
    else if (AAttr and A_FGDEF) = 0 then
    begin
      n := AAttr and $07;
      if (AAttr and A_FGBRIGHT) <> 0 then
        Result := Result + ';' + IntToStr(90 + n)
      else
        Result := Result + ';' + IntToStr(30 + n);
    end;
    if ((ABg shr 24) = 1) or ((ABg shr 24) = 3) then
      Result := Result + Color(ABg, 48)
    else if (AAttr and A_BGDEF) = 0 then
    begin
      n := (AAttr shr 4) and $0F;
      if n < 8 then
        Result := Result + ';' + IntToStr(40 + n)
      else
        Result := Result + ';' + IntToStr(92 + n);
    end;
    Result := Result + 'm';
  end;

  function Glyph(const C: TCell): RawByteString;
  var
    k: integer;
  begin
    if C.Len = 0 then
      Exit(' ');
    SetLength(Result, C.Len);
    Move(C.Txt[0], Result[1], C.Len);
    // a control byte would act instead of being drawn
    for k := 1 to Length(Result) do
      if (byte(Result[k]) < $20) or (byte(Result[k]) = $7F) then
        Exit(' ');
  end;

  // what a cleared terminal already shows there
  function Blank(const C: TCell): boolean;
  begin
    Result := (not C.Cont) and
      ((C.Len = 0) or ((C.Len = 1) and (C.Txt[0] = ' '))) and
      ((C.Attr and A_BGDEF) <> 0) and (C.BgRGB = 0) and
      ((C.Attr and (A_UNDER or A_REVERSE)) = 0);
  end;

  procedure PutCell(const C: TCell);
  begin
    Want := Rendition(C.Attr, C.FgRGB, C.BgRGB);
    if Want <> Pen then
    begin
      Put(Want);
      Pen := Want;
    end;
    Put(Glyph(C));
  end;

begin
  Buf := '';
  BufLen := 0;
  Rows := Min(Height, Length(FGrid));
  // nothing may wrap or scroll while the rows are laid down
  Pen := #27'[0m';
  // The host may still be in the previous pane's insert or graphics mode.
  Put(#15#27'(B'#27')B'#27'[4l'#27'[?7l' + Pen);
  for y := 0 to Rows - 1 do
  begin
    R := FGrid[y];
    Cols := Min(Width, Length(R));
    Last := Cols - 1;
    while (Last >= 0) and Blank(R[Last]) do
      Dec(Last);
    if Last < 0 then
      Continue;
    Put(#27'[' + IntToStr(y + 1) + 'H');
    Col := 0;
    for x := 0 to Last do
    begin
      if R[x].Cont then
        Continue;
      // the terminal's idea of a glyph's width may not be ours: say where
      // every cell goes rather than trust the one before it
      if Col <> x then
        Put(#27'[' + IntToStr(x + 1) + 'G');
      PutCell(R[x]);
      if (x + 1 < Cols) and R[x + 1].Cont then
        Col := x + 2
      else
        Col := x + 1;
    end;
  end;
  // DECSTBM homes the cursor, so the region goes before the cursor does
  if (ScrollTop >= 0) and (ScrollTop < ScrollBot) and (ScrollBot < Height) then
    Put(#27'[' + IntToStr(ScrollTop + 1) + ';' + IntToStr(ScrollBot + 1) + 'r')
  else
    Put(#27'[r');
  if FAutoWrap then
    Put(#27'[?7h');
  if FPendingWrap and FAutoWrap and (CursorY >= 0) and (CursorY < Rows) and
     (Width > 0) and (Length(FGrid[CursorY]) >= Width) then
  begin
    // the program filled the last column and its next character wraps:
    // write that cell once more so the terminal is waiting to wrap too
    x := Width - 1;
    if (x > 0) and FGrid[CursorY][x].Cont then
      Dec(x);
    Put(#27'[' + IntToStr(CursorY + 1) + ';' + IntToStr(x + 1) + 'H');
    PutCell(FGrid[CursorY][x]);
  end
  else
    Put(#27'[' + IntToStr(CursorY + 1) + ';' + IntToStr(CursorX + 1) + 'H');
  Put(Rendition(Attr, AttrFgRGB, AttrBgRGB));
  if FGraphics[0] then Put(#27'(0');
  if FGraphics[1] then Put(#27')0');
  if FShiftG1 then Put(#14);
  if FInsertMode then Put(#27'[4h');
  if CursorVisible then
    Put(#27'[?25h')
  else
    Put(#27'[?25l');
  SetLength(Buf, BufLen);
  Result := Buf;
end;

procedure TScreen.QueueOsc52(const ASelection, APayload: RawByteString);
var
  I, N: integer;
begin
  N := Length(FOsc52Queue);
  if N >= MAX_OSC52_EVENTS then
  begin
    for I := 1 to N - 1 do
      FOsc52Queue[I - 1] := FOsc52Queue[I];
    SetLength(FOsc52Queue, N - 1);
    N := N - 1;
  end;
  SetLength(FOsc52Queue, N + 1);
  FOsc52Queue[N].Selection := ASelection;
  FOsc52Queue[N].Payload := APayload;
end;

function TScreen.TakeOsc52(out ASelection, APayload: RawByteString): boolean;
var
  I, N: integer;
begin
  N := Length(FOsc52Queue);
  Result := N > 0;
  if not Result then
  begin
    ASelection := '';
    APayload := '';
    Exit;
  end;
  ASelection := FOsc52Queue[0].Selection;
  APayload := FOsc52Queue[0].Payload;
  for I := 1 to N - 1 do
    FOsc52Queue[I - 1] := FOsc52Queue[I];
  SetLength(FOsc52Queue, N - 1);
end;

procedure TScreen.FinishOsc;
var
  Rest, Selection, Payload: RawByteString;
  P: integer;
begin
  SetLength(FOscBuf, FOscLen);
  if (not FOscOverflow) and (Copy(FOscBuf, 1, 3) = '52;') then
  begin
    Rest := Copy(FOscBuf, 4, MaxInt);
    P := Pos(';', Rest);
    if P > 0 then
    begin
      Selection := Copy(Rest, 1, P - 1);
      if Selection = '' then Selection := 'c';
      Payload := Copy(Rest, P + 1, MaxInt);
      QueueOsc52(Selection, Payload);
    end;
  end;
  FOscBuf := '';
  FOscLen := 0;
  FOscOverflow := False;
  FPState := psGround;
end;

// PushScrollRow replaces entire rows. A shallow snapshot therefore pins
// immutable rows while the PTY keeps appending, wrapping and even closing.
function TScreen.SnapshotRows: TGridArray;
var
  I: integer;
begin
  Result := nil;
  SetLength(Result, FSBCount);
  for I := 0 to FSBCount - 1 do Result[I] := AbsRow(I);
end;

// A negative length marks a uniform single-byte row. Other rows, including
// wide glyphs and mixed colours, use the original lossless cell format.
class procedure TScreen.WriteHistoryRow(Stream: TStream; const Row: TRow);
var
  N, X: Longint;
  Bytes: array[0..MAX_SCREEN_COLS-1] of AnsiChar;
begin
  N := Length(Row);
  if (N > 1) and (N <= MAX_SCREEN_COLS) then
  begin
    X := 0;
    while (X < N) and (Row[X].Len = 1) and not Row[X].Cont and
      (Row[X].Attr = Row[0].Attr) and (Row[X].FgRGB = Row[0].FgRGB) and
      (Row[X].BgRGB = Row[0].BgRGB) do
    begin
      Bytes[X] := Row[X].Txt[0];
      Inc(X);
    end;
    if X = N then
    begin
      N := -N;
      Stream.WriteBuffer(N, SizeOf(N));
      Stream.WriteBuffer(Row[0], SizeOf(TCell));
      Stream.WriteBuffer(Bytes[0], X);
      Exit;
    end;
  end;
  Stream.WriteBuffer(N, SizeOf(N));
  if N > 0 then Stream.WriteBuffer(Row[0], N * SizeOf(TCell));
end;

// Frames arrive newest first. Prepend to the current ring, never overwrite
// output received after READY. A clear cancels the history token altogether.
function TScreen.PrependHistory(Stream: TStream): boolean;
var
  N, Slot, X: Longint;
  Bytes: array[0..MAX_SCREEN_COLS-1] of AnsiChar;
  Row: TRow;
begin
  Result := False;
  N := 0;
  try
    while (Stream.Position < Stream.Size) and (FSBCount < MaxScrollBack) do
    begin
      Stream.ReadBuffer(N, SizeOf(N));
      if (N < -MAX_SCREEN_COLS) or (N > MAX_SCREEN_COLS) then Exit;
      Row := nil;
      SetLength(Row, Abs(N));
      if N < 0 then
      begin
        Stream.ReadBuffer(Row[0], SizeOf(TCell));
        if (Row[0].Len <> 1) or Row[0].Cont then Exit;
        Bytes[0] := #0;
        Stream.ReadBuffer(Bytes[0], -N);
        for X := 0 to -N - 1 do
        begin
          Row[X] := Row[0];
          Row[X].Txt[0] := Bytes[X];
        end;
      end
      else if N > 0 then Stream.ReadBuffer(Row[0], N * SizeOf(TCell));
      Slot := (FSBHead - FSBCount - 1 + MaxScrollBack) mod MaxScrollBack;
      FSBRing[Slot] := Row;
      Inc(FSBCount);
    end;
    Result := True;
  except
    on EReadError do Exit;
  end;
end;

procedure TScreen.SaveToStream(Stream: TStream; HistoryToken: integer);
var
  I, Slot, N: Longint;
  B: byte;
begin
  Stream.WriteBuffer(Width, SizeOf(Width));
  Stream.WriteBuffer(Height, SizeOf(Height));
  Stream.WriteBuffer(CursorX, SizeOf(CursorX));
  Stream.WriteBuffer(CursorY, SizeOf(CursorY));
  Stream.WriteBuffer(ScrollTop, SizeOf(ScrollTop));
  Stream.WriteBuffer(ScrollBot, SizeOf(ScrollBot));
  B := Ord(CursorVisible); Stream.WriteBuffer(B, SizeOf(B));
  Stream.WriteBuffer(CursorStyle, SizeOf(CursorStyle));
  Stream.WriteBuffer(Attr, SizeOf(Attr));
  B := Ord(Dirty); Stream.WriteBuffer(B, SizeOf(B));
  Stream.WriteBuffer(MaxScrollBack, SizeOf(MaxScrollBack));
  B := Ord(FUsingAlt); Stream.WriteBuffer(B, SizeOf(B));
  B := Ord(FPendingWrap); Stream.WriteBuffer(B, SizeOf(B));
  N := Ord(FPState); Stream.WriteBuffer(N, SizeOf(N));
  Stream.WriteBuffer(FPParams, SizeOf(FPParams));
  Stream.WriteBuffer(FPCount, SizeOf(FPCount));
  B := Ord(FPPriv); Stream.WriteBuffer(B, SizeOf(B));
  Stream.WriteBuffer(FUtfBuf, SizeOf(FUtfBuf));
  Stream.WriteBuffer(FUtfLen, SizeOf(FUtfLen));
  Stream.WriteBuffer(FUtfNeed, SizeOf(FUtfNeed));
  WriteScreenString(Stream, Copy(FOscBuf, 1, FOscLen));
  Stream.WriteBuffer(FSaveX, SizeOf(FSaveX));
  Stream.WriteBuffer(FSaveY, SizeOf(FSaveY));
  Stream.WriteBuffer(FInterm, SizeOf(FInterm));
  B := Ord(FAutoWrap); Stream.WriteBuffer(B, SizeOf(B));
  SaveScreenGrid(Stream, FGrid);
  SaveScreenGrid(Stream, FAltGrid);

  if HistoryToken = 0 then N := FSBCount else N := 0;
  Stream.WriteBuffer(N, SizeOf(N));
  Stream.WriteBuffer(FViewTop, SizeOf(FViewTop));
  if (MaxScrollBack > 0) and (N > 0) then
    for I := 0 to FSBCount - 1 do
    begin
      Slot := (FSBHead - FSBCount + I + MaxScrollBack) mod MaxScrollBack;
      N := Length(FSBRing[Slot]);
      Stream.WriteBuffer(N, SizeOf(N));
      if N > 0 then Stream.WriteBuffer(FSBRing[Slot][0], N * SizeOf(TCell));
    end;
  // tolerant tail: keyboard modes. An old reader stops after the ring and
  // never sees this; a new reader checks there is something left to read.
  N := 0;
  if FAppCursor then N := N or 1;
  if FAppKeypad then N := N or 2;
  if FBracketedPaste then N := N or 4;
  N := N or (Longint(FMouseBits and $F) shl 4) or (Longint(Ord(FMouseProto)) shl 8);
  N := N or (Longint(FModifyOtherKeys and 3) shl 12);
  Stream.WriteBuffer(N, SizeOf(N));
  // Optional v16 extension. Old viewers stop at the keyboard mode word.
  Stream.WriteBuffer(HistoryToken, SizeOf(HistoryToken));
  Stream.WriteBuffer(AttrFgRGB, SizeOf(AttrFgRGB));
  Stream.WriteBuffer(AttrBgRGB, SizeOf(AttrBgRGB));
  Stream.WriteBuffer(FSaveAttr, SizeOf(FSaveAttr));
  Stream.WriteBuffer(FSaveFgRGB, SizeOf(FSaveFgRGB));
  Stream.WriteBuffer(FSaveBgRGB, SizeOf(FSaveBgRGB));
  Stream.WriteBuffer(FAltSaveX, SizeOf(FAltSaveX));
  Stream.WriteBuffer(FAltSaveY, SizeOf(FAltSaveY));
  Stream.WriteBuffer(FAltSaveAttr, SizeOf(FAltSaveAttr));
  Stream.WriteBuffer(FAltSaveFgRGB, SizeOf(FAltSaveFgRGB));
  Stream.WriteBuffer(FAltSaveBgRGB, SizeOf(FAltSaveBgRGB));
  Stream.WriteBuffer(FPColon, SizeOf(FPColon));
  Stream.WriteBuffer(FPrivOther, SizeOf(FPrivOther));
  Stream.WriteBuffer(FPrivIntro, SizeOf(FPrivIntro));
  Stream.WriteBuffer(FOscOverflow, SizeOf(FOscOverflow));
  Stream.WriteBuffer(FSaveWrap, SizeOf(FSaveWrap));
  Stream.WriteBuffer(FAltSaveWrap, SizeOf(FAltSaveWrap));
  Stream.WriteBuffer(FInsertMode, SizeOf(FInsertMode));
  Stream.WriteBuffer(FShiftG1, SizeOf(FShiftG1));
  Stream.WriteBuffer(FGraphics, SizeOf(FGraphics));
  Stream.WriteBuffer(FCharsetTarget, SizeOf(FCharsetTarget));
  Stream.WriteBuffer(FLastGlyph, SizeOf(FLastGlyph));
  Stream.WriteBuffer(FLastLen, SizeOf(FLastLen));
end;

function TScreen.LoadFromStream(Stream: TStream): boolean;
var
  I, N, Cols, MaxSB, StateValue: Longint;
  B: byte;
begin
  Result := False;
  B := Default(byte);
  N := Default(Longint);
  Cols := Default(Longint);
  MaxSB := Default(Longint);
  StateValue := Default(Longint);
  FHistoryToken := 0;
  try
    Stream.ReadBuffer(Width, SizeOf(Width));
    Stream.ReadBuffer(Height, SizeOf(Height));
    if (Width < 1) or (Width > MAX_SCREEN_COLS) or
       (Height < 1) or (Height > MAX_SCREEN_ROWS) then
      Exit;
    Stream.ReadBuffer(CursorX, SizeOf(CursorX));
    Stream.ReadBuffer(CursorY, SizeOf(CursorY));
    Stream.ReadBuffer(ScrollTop, SizeOf(ScrollTop));
    Stream.ReadBuffer(ScrollBot, SizeOf(ScrollBot));
    Stream.ReadBuffer(B, SizeOf(B)); CursorVisible := B <> 0;
    Stream.ReadBuffer(CursorStyle, SizeOf(CursorStyle));
    Stream.ReadBuffer(Attr, SizeOf(Attr));
    Stream.ReadBuffer(B, SizeOf(B)); Dirty := B <> 0;
    Stream.ReadBuffer(MaxSB, SizeOf(MaxSB));
    if (MaxSB < 0) or (MaxSB > MAX_SCREEN_SCROLLBACK) then
      Exit;
    MaxScrollBack := MaxSB;
    Stream.ReadBuffer(B, SizeOf(B)); FUsingAlt := B <> 0;
    Stream.ReadBuffer(B, SizeOf(B)); FPendingWrap := B <> 0;
    Stream.ReadBuffer(StateValue, SizeOf(StateValue));
    if (StateValue < Ord(Low(FPState))) or
       (StateValue > Ord(High(FPState))) then
      Exit;
    FPState := TParserState(StateValue);
    Stream.ReadBuffer(FPParams, SizeOf(FPParams));
    Stream.ReadBuffer(FPCount, SizeOf(FPCount));
    Stream.ReadBuffer(B, SizeOf(B)); FPPriv := B <> 0;
    Stream.ReadBuffer(FUtfBuf, SizeOf(FUtfBuf));
    Stream.ReadBuffer(FUtfLen, SizeOf(FUtfLen));
    Stream.ReadBuffer(FUtfNeed, SizeOf(FUtfNeed));
    if not ReadScreenString(Stream, FOscBuf) then
      Exit;
    FOscLen := Length(FOscBuf);
    Stream.ReadBuffer(FSaveX, SizeOf(FSaveX));
    Stream.ReadBuffer(FSaveY, SizeOf(FSaveY));
    Stream.ReadBuffer(FInterm, SizeOf(FInterm));
    Stream.ReadBuffer(B, SizeOf(B)); FAutoWrap := B <> 0;
    if not LoadScreenGrid(Stream, FGrid) then
      Exit;
    if (Length(FGrid) <> Height) then
      Exit;
    for I := 0 to Height - 1 do
      if Length(FGrid[I]) <> Width then
        Exit;
    if not LoadScreenGrid(Stream, FAltGrid) then
      Exit;
    if (Length(FAltGrid) <> 0) and (Length(FAltGrid) <> Height) then
      Exit;
    if Length(FAltGrid) = Height then
      for I := 0 to Height - 1 do
        if Length(FAltGrid[I]) <> Width then
          Exit;

    Stream.ReadBuffer(N, SizeOf(N));
    if (N < 0) or (N > MaxScrollBack) then
      Exit;
    FSBCount := N;
    Stream.ReadBuffer(FViewTop, SizeOf(FViewTop));
    if FViewTop < 0 then FViewTop := 0;
    if FViewTop > FSBCount then FViewTop := FSBCount;
    FSBHead := 0;
    SetLength(FSBRing, MaxScrollBack);
    for I := 0 to FSBCount - 1 do
    begin
      Stream.ReadBuffer(Cols, SizeOf(Cols));
      if (Cols < 0) or (Cols > MAX_SCREEN_COLS) then
        Exit;
      SetLength(FSBRing[I], Cols);
      if Cols > 0 then Stream.ReadBuffer(FSBRing[I][0], Cols * SizeOf(TCell));
    end;
    if MaxScrollBack > 0 then
      FSBHead := FSBCount mod MaxScrollBack;
    // tolerant tail (see SaveToStream): absent in a snapshot from an older
    // daemon, in which case the modes are learned from the live stream
    FAppCursor := False;
    FAppKeypad := False;
    FBracketedPaste := False;
    FMouseBits := 0;
    FMouseProto := mpX10;
    FModifyOtherKeys := 0;
    if Stream.Position + SizeOf(Cols) <= Stream.Size then
    begin
      Stream.ReadBuffer(Cols, SizeOf(Cols));
      FAppCursor := (Cols and 1) <> 0;
      FAppKeypad := (Cols and 2) <> 0;
      FBracketedPaste := (Cols and 4) <> 0;
      FMouseBits := (Cols shr 4) and $F;
      if ((Cols shr 8) and 7) <= Ord(High(TMouseProto)) then
        FMouseProto := TMouseProto((Cols shr 8) and 7);
      if ((Cols shr 12) and 3) <= 2 then
        FModifyOtherKeys := (Cols shr 12) and 3;
    end;
    if Stream.Position < Stream.Size then
    begin
      Stream.ReadBuffer(FHistoryToken, SizeOf(FHistoryToken));
      Stream.ReadBuffer(AttrFgRGB, SizeOf(AttrFgRGB));
      Stream.ReadBuffer(AttrBgRGB, SizeOf(AttrBgRGB));
      Stream.ReadBuffer(FSaveAttr, SizeOf(FSaveAttr));
      Stream.ReadBuffer(FSaveFgRGB, SizeOf(FSaveFgRGB));
      Stream.ReadBuffer(FSaveBgRGB, SizeOf(FSaveBgRGB));
      Stream.ReadBuffer(FAltSaveX, SizeOf(FAltSaveX));
      Stream.ReadBuffer(FAltSaveY, SizeOf(FAltSaveY));
      Stream.ReadBuffer(FAltSaveAttr, SizeOf(FAltSaveAttr));
      Stream.ReadBuffer(FAltSaveFgRGB, SizeOf(FAltSaveFgRGB));
      Stream.ReadBuffer(FAltSaveBgRGB, SizeOf(FAltSaveBgRGB));
      Stream.ReadBuffer(FPColon, SizeOf(FPColon));
      Stream.ReadBuffer(FPrivOther, SizeOf(FPrivOther));
      Stream.ReadBuffer(FPrivIntro, SizeOf(FPrivIntro));
      Stream.ReadBuffer(FOscOverflow, SizeOf(FOscOverflow));
      Stream.ReadBuffer(FSaveWrap, SizeOf(FSaveWrap));
      Stream.ReadBuffer(FAltSaveWrap, SizeOf(FAltSaveWrap));
      Stream.ReadBuffer(FInsertMode, SizeOf(FInsertMode));
      Stream.ReadBuffer(FShiftG1, SizeOf(FShiftG1));
      Stream.ReadBuffer(FGraphics, SizeOf(FGraphics));
      Stream.ReadBuffer(FCharsetTarget, SizeOf(FCharsetTarget));
      Stream.ReadBuffer(FLastGlyph, SizeOf(FLastGlyph));
      Stream.ReadBuffer(FLastLen, SizeOf(FLastLen));
      if FLastLen > SizeOf(FLastGlyph) then Exit;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

class function TScreen.CellWidth(const S: RawByteString): integer;
var
  b: byte;
  cp: cardinal;
begin
  Result := 1;
  if Length(S) = 0 then
    Exit;
  b := byte(S[1]);
  if b < $80 then
    Exit;
  if b < $C0 then
    Exit;
  if b < $E0 then
  begin
    if Length(S) < 2 then Exit;
    cp := ((b and $1F) shl 6) or (byte(S[2]) and $3F);
  end
  else if b < $F0 then
  begin
    if Length(S) < 3 then Exit;
    cp := ((b and $0F) shl 12) or ((byte(S[2]) and $3F) shl 6) or (byte(S[3]) and $3F);
  end
  else
  begin
    if Length(S) < 4 then Exit;
    cp := ((b and $07) shl 18) or ((byte(S[2]) and $3F) shl 12) or
      ((byte(S[3]) and $3F) shl 6) or (byte(S[4]) and $3F);
  end;
  // ZERO width: combining marks, variation selectors and the zero-width
  // joiner/spaces. A terminal does not advance for these, and neither must we
  // -- treating them as one column shifted the rest of the line by one for
  // every emoji written as base+VS16 (the routine form of the warning, check
  // and arrow symbols).
  if ((cp >= $0300) and (cp <= $036F)) or
     ((cp >= $1AB0) and (cp <= $1AFF)) or
     ((cp >= $1DC0) and (cp <= $1DFF)) or
     ((cp >= $20D0) and (cp <= $20FF)) or
     ((cp >= $FE00) and (cp <= $FE0F)) or
     ((cp >= $FE20) and (cp <= $FE2F)) or
     ((cp >= $200B) and (cp <= $200F)) then
    Exit(0);
  // TWO columns: CJK/fullwidth, plus the emoji-presentation blocks
  if ((cp >= $1100) and (cp <= $115F)) or
     ((cp >= $2E80) and (cp <= $A4CF)) or
     ((cp >= $AC00) and (cp <= $D7A3)) or
     ((cp >= $F900) and (cp <= $FAFF)) or
     ((cp >= $FE30) and (cp <= $FE6F)) or
     ((cp >= $FF00) and (cp <= $FF60)) or
     ((cp >= $FFE0) and (cp <= $FFE6)) or
     ((cp >= $20000) and (cp <= $3FFFD)) or
     ((cp >= $1F300) and (cp <= $1F64F)) or
     ((cp >= $1F680) and (cp <= $1F6FF)) or
     ((cp >= $1F900) and (cp <= $1FAFF)) or
     (cp = $1F004) or (cp = $1F0CF) or
     ((cp >= $1F18E) and (cp <= $1F19A)) or
     (cp = $231A) or (cp = $231B) or (cp = $23E9) or (cp = $23EA) or
     (cp = $23EB) or (cp = $23EC) or (cp = $23F0) or (cp = $23F3) or
     (cp = $25FD) or (cp = $25FE) or (cp = $2614) or (cp = $2615) or
     ((cp >= $2648) and (cp <= $2653)) or (cp = $267F) or (cp = $2693) or
     (cp = $26A1) or (cp = $26AA) or (cp = $26AB) or (cp = $26BD) or
     (cp = $26BE) or (cp = $26C4) or (cp = $26C5) or (cp = $26CE) or
     (cp = $26D4) or (cp = $26EA) or (cp = $26F2) or (cp = $26F3) or
     (cp = $26F5) or (cp = $26FA) or (cp = $26FD) or (cp = $2705) or
     (cp = $270A) or (cp = $270B) or (cp = $2728) or (cp = $274C) or
     (cp = $274E) or ((cp >= $2753) and (cp <= $2755)) or (cp = $2757) or
     ((cp >= $2795) and (cp <= $2797)) or (cp = $27B0) or (cp = $27BF) or
     (cp = $2B1B) or (cp = $2B1C) or (cp = $2B50) or (cp = $2B55) then
    Result := 2;
end;

procedure TScreen.SetCellStr(x, y: integer; const S: RawByteString; AAttr: word);
var
  i: integer;
begin
  if (x < 0) or (x >= Width) or (y < 0) or (y >= Height) then
    Exit;
  ClearCell(FGrid[y][x]);
  FGrid[y][x].Len := Min(Length(S), 7);
  for i := 1 to FGrid[y][x].Len do
    FGrid[y][x].Txt[i - 1] := S[i];
  FGrid[y][x].Attr := AAttr;
  FGrid[y][x].FgRGB := AttrFgRGB;
  FGrid[y][x].BgRGB := AttrBgRGB;
  if CellWidth(S) = 2 then
  begin
    FGrid[y][x].Cont := False;
    if x + 1 < Width then
    begin
      ClearCell(FGrid[y][x + 1]);
      FGrid[y][x + 1].Cont := True;
      FGrid[y][x + 1].Attr := AAttr;
      FGrid[y][x + 1].FgRGB := AttrFgRGB;
      FGrid[y][x + 1].BgRGB := AttrBgRGB;
    end;
  end;
end;

// A history row without its trailing default blanks. A cell is 24 bytes and
// a typical shell line uses a fraction of the width, so keeping whole rows
// made a 10000-line history cost tens of megabytes per pane -- twice, daemon
// and client -- and the attach snapshot shipped all of it. The readers are
// already length-agnostic (DisplayRow pads, the serialiser writes a length
// per row), so this changes nothing on the wire.
function TrimRow(const R: TRow): TRow;
var
  Last, x: integer;
begin
  Last := -1;
  for x := 0 to High(R) do
    if R[x].Cont or (R[x].FgRGB <> 0) or (R[x].BgRGB <> 0) or
       (R[x].Attr <> (A_FGDEF or A_BGDEF)) or
       ((R[x].Len > 0) and ((R[x].Len <> 1) or (R[x].Txt[0] <> ' '))) then
      Last := x;
  Result := Copy(R, 0, Last + 1);
end;

procedure TScreen.PushScrollRow(const R: TRow);
begin
  if MaxScrollBack <= 0 then
    Exit;
  FSBRing[FSBHead] := TrimRow(R);
  FSBHead := (FSBHead + 1) mod MaxScrollBack;
  if FSBCount < MaxScrollBack then
    Inc(FSBCount);
  // A reader scrolled back stays on what they are reading, like xterm and
  // tmux: new output must not drag the view. While the ring still grows the
  // count and the offset rise together and the view is unchanged; once it is
  // full, the oldest row is destroyed and everything shifts one slot, so the
  // offset rises to follow the same content. The clamp is the natural stop.
  if FViewTop > 0 then
  begin
    Inc(FViewTop);
    if FViewTop > FSBCount then
      FViewTop := FSBCount;
  end;
end;

procedure TScreen.ScrollUp(n: integer);
var
  y: integer;
begin
  if n > Height then
    n := Height;
  if n < 1 then
    Exit;
  while n > 0 do
  begin
    Dec(n);
    // The ALTERNATE screen has no scrollback: xterm never pushes its lines to
    // the history. A full-screen app that scrolls (a TUI repainting, an
    // editor, less) would otherwise flood the pane's history with its own
    // transient frames and bury the real shell output.
    if (ScrollTop = 0) and (not FUsingAlt) then
      PushScrollRow(Copy(FGrid[0], 0, Width));
    for y := ScrollTop to ScrollBot - 1 do
      FGrid[y] := Copy(FGrid[y + 1], 0, Width);
    BlankRow(ScrollBot, Attr);
  end;
  Dirty := True;
end;

procedure TScreen.ScrollDown(n: integer);
var
  y: integer;
begin
  if n > Height then
    n := Height;
  if n < 1 then
    Exit;
  while n > 0 do
  begin
    Dec(n);
    for y := ScrollBot downto ScrollTop + 1 do
      FGrid[y] := Copy(FGrid[y - 1], 0, Width);
    BlankRow(ScrollTop, Attr);
  end;
  Dirty := True;
end;

procedure TScreen.LineFeed;
begin
  if CursorY = ScrollBot then
    ScrollUp(1)
  else if CursorY < Height - 1 then
    Inc(CursorY);
  FPendingWrap := False;
  Dirty := True;
end;

// Attach a zero-width sequence to the cell just written. Emoji are routinely
// sent as base + U+FE0F, and that selector turns a 1-column base into a
// 2-column emoji, so the promotion has to happen here too or the rest of the
// line drifts by one.
procedure TScreen.AppendZeroWidth(const S: RawByteString);
var
  px, i, room: integer;
  IsVS16: boolean;
begin
  if FPendingWrap then px := CursorX else px := CursorX - 1;
  while (px >= 0) and (px < Width) and FGrid[CursorY][px].Cont do
    Dec(px);
  if (px < 0) or (px >= Width) then
    Exit;
  if FGrid[CursorY][px].Len = 0 then
    Exit;
  room := 8 - FGrid[CursorY][px].Len;
  if Length(S) <= room then
  begin
    for i := 1 to Length(S) do
    begin
      FGrid[CursorY][px].Txt[FGrid[CursorY][px].Len] := S[i];
      Inc(FGrid[CursorY][px].Len);
    end;
  end;
  IsVS16 := (Length(S) = 3) and (byte(S[1]) = $EF) and (byte(S[2]) = $B8) and
            (byte(S[3]) = $8F);
  if IsVS16 and (px + 1 < Width) and (not FGrid[CursorY][px + 1].Cont) and
     (CursorX = px + 1) then
  begin
    // base + VS16 now occupies two columns
    ClearCell(FGrid[CursorY][px + 1]);
    FGrid[CursorY][px + 1].Cont := True;
    FGrid[CursorY][px + 1].Attr := FGrid[CursorY][px].Attr;
    FGrid[CursorY][px + 1].FgRGB := FGrid[CursorY][px].FgRGB;
    FGrid[CursorY][px + 1].BgRGB := FGrid[CursorY][px].BgRGB;
    Inc(CursorX);
    if CursorX >= Width then
    begin
      CursorX := Width - 1;
      FPendingWrap := FAutoWrap;
    end;
  end;
  Dirty := True;
end;

procedure TScreen.PutRawChar(const b: TCharBuf; alen: byte; AAttr: word);
var
  S: RawByteString;
  i: integer;
  w: integer;
begin
  S := Default(RawByteString);
  SetLength(S, alen);
  for i := 0 to alen - 1 do
    S[i + 1] := b[i];
  w := CellWidth(S);
  if w = 0 then
  begin
    // combining mark / variation selector: it belongs to the glyph already
    // written, so append it there (if it fits) and do NOT advance. A VS16
    // additionally promotes its base to emoji presentation, i.e. two columns.
    AppendZeroWidth(S);
    Exit;
  end;
  if FPendingWrap then
  begin
    CursorX := 0;
    LineFeed;
  end;
  if CursorX + w > Width then
  begin
    if not FAutoWrap then
    begin
      CursorX := Width - w;
      if CursorX < 0 then CursorX := 0;
    end
    else
    begin
      CursorX := 0;
      LineFeed;
    end;
  end;
  if FInsertMode then InsertCells(w);
  SetCellStr(CursorX, CursorY, S, AAttr);
  FLastGlyph := b;
  FLastLen := alen;
  Inc(CursorX, w);
  if CursorX >= Width then
  begin
    CursorX := Width - 1;
    if FAutoWrap then
      FPendingWrap := True
    else
      FPendingWrap := False;
  end
  else
    FPendingWrap := False;
  Dirty := True;
end;

// Printable ASCII is the overwhelmingly common terminal-output path. Going
// through PutRawChar used to allocate a managed RawByteString for every byte,
// only for CellWidth to return 1 immediately and SetCellStr to copy that byte
// back into the fixed-size cell. Keep the exact one-column semantics in-place:
// pending wrap, no-wrap overwrite, rendition, cursor and dirty state all match
// the general path, while ordinary output performs no managed allocation.
procedure TScreen.PutAsciiChar(b: byte; AAttr: word);
begin
  if FPendingWrap then
  begin
    CursorX := 0;
    LineFeed;
  end;
  if CursorX + 1 > Width then
  begin
    if not FAutoWrap then
    begin
      CursorX := Width - 1;
      if CursorX < 0 then CursorX := 0;
    end
    else
    begin
      CursorX := 0;
      LineFeed;
    end;
  end;
  if FInsertMode then InsertCells(1);
  FLastGlyph[0] := AnsiChar(b);
  FLastLen := 1;
  ClearCell(FGrid[CursorY][CursorX]);
  FGrid[CursorY][CursorX].Txt[0] := AnsiChar(b);
  FGrid[CursorY][CursorX].Len := 1;
  FGrid[CursorY][CursorX].Attr := AAttr;
  FGrid[CursorY][CursorX].FgRGB := AttrFgRGB;
  FGrid[CursorY][CursorX].BgRGB := AttrBgRGB;
  Inc(CursorX);
  if CursorX >= Width then
  begin
    CursorX := Width - 1;
    if FAutoWrap then
      FPendingWrap := True
    else
      FPendingWrap := False;
  end
  else
    FPendingWrap := False;
  Dirty := True;
end;

procedure TScreen.PutCharByte(b: byte);
const
  // DEC Special Graphics, positions 5F..7E in the designated G0 or G1 set.
  Graphics: array[$5F..$7E] of string[3] = (
    #$C2#$A0, #$E2#$97#$86, #$E2#$96#$92, #$E2#$90#$89, #$E2#$90#$8C, #$E2#$90#$8D, #$E2#$90#$8A, #$C2#$B0,
    #$C2#$B1, #$E2#$90#$A4, #$E2#$90#$8B, #$E2#$94#$98, #$E2#$94#$90, #$E2#$94#$8C, #$E2#$94#$94, #$E2#$94#$BC,
    #$E2#$8E#$BA, #$E2#$8E#$BB, #$E2#$94#$80, #$E2#$8E#$BC, #$E2#$8E#$BD, #$E2#$94#$9C, #$E2#$94#$A4, #$E2#$94#$B4,
    #$E2#$94#$AC, #$E2#$94#$82, #$E2#$89#$A4, #$E2#$89#$A5, #$CF#$80, #$E2#$89#$A0, #$C2#$A3, #$C2#$B7);
var
  arr: TCharBuf;
  i: integer;
begin
  if (FUtfLen = 0) and (b < $80) then
  begin
    if FGraphics[Ord(FShiftG1)] and (b in [$5F..$7E]) then
    begin
      arr := Default(TCharBuf);
      Move(Graphics[b][1], arr[0], Length(Graphics[b]));
      PutRawChar(arr, Length(Graphics[b]), Attr);
    end
    else PutAsciiChar(b, Attr);
    Exit;
  end;
  arr := Default(TCharBuf);
  if FUtfLen = 0 then
  begin
    FUtfBuf[0] := b;
    FUtfLen := 1;
    if b < $C0 then FUtfNeed := 1
    else if b < $E0 then FUtfNeed := 2
    else if b < $F0 then FUtfNeed := 3
    else FUtfNeed := 4;
    Exit;
  end;
  if (b and $C0) = $80 then
  begin
    if FUtfLen < 8 then
    begin
      FUtfBuf[FUtfLen] := b;
      Inc(FUtfLen);
    end;
  end
  else
  begin
    // broken sequence: emit as-is and reprocess
    for i := 0 to FUtfLen - 1 do
    begin
      arr[0] := AnsiChar(FUtfBuf[i]);
      PutRawChar(arr, 1, Attr);
    end;
    FUtfLen := 0;
    PutCharByte(b);
    Exit;
  end;
  if FUtfLen >= FUtfNeed then
  begin
    for i := 0 to FUtfLen - 1 do
      arr[i] := AnsiChar(FUtfBuf[i]);
    PutRawChar(arr, FUtfLen, Attr);
    FUtfLen := 0;
  end;
end;

procedure TScreen.EraseRange(x1, y1, x2, y2: integer; AAttr: word);
var
  x, y: integer;
begin
  for y := y1 to y2 do
  begin
    if (y < 0) or (y >= Height) then
      continue;
    for x := x1 to x2 do
    begin
      if (x < 0) or (x >= Width) then
        continue;
      EraseCell(FGrid[y][x], AAttr);
    end;
  end;
  Dirty := True;
end;

// minimum squared distance against the 16-color xterm palette; the
// returned index uses ANSI order (0 black, 1 red, ... 7 white, +8 bright)
function Ansi16FromRgb(R, G, B: integer): integer;
const
  PAL: array[0..15, 0..2] of integer = (
    (0, 0, 0), (205, 0, 0), (0, 205, 0), (205, 205, 0),
    (0, 0, 238), (205, 0, 205), (0, 205, 205), (229, 229, 229),
    (127, 127, 127), (255, 0, 0), (0, 255, 0), (255, 255, 0),
    (92, 92, 255), (255, 0, 255), (0, 255, 255), (255, 255, 255));
var
  i, d, bestd, dr, dg, db: integer;
begin
  // CSI parameters arrive unbounded: clamp to a valid channel
  if R < 0 then R := 0;
  if R > 255 then R := 255;
  if G < 0 then G := 0;
  if G > 255 then G := 255;
  if B < 0 then B := 0;
  if B > 255 then B := 255;
  Result := 7;
  bestd := High(integer);
  for i := 0 to 15 do
  begin
    dr := R - PAL[i][0];
    dg := G - PAL[i][1];
    db := B - PAL[i][2];
    d := dr * dr + dg * dg + db * db;
    if d < bestd then
    begin
      bestd := d;
      Result := i;
    end;
  end;
end;

// xterm-256 index -> ANSI 16 (approximated 6x6x6 cube and gray ramp);
// -1 = invalid index, the caller uses the default color
function Ansi16From256(N: integer): integer;
const
  CUBE: array[0..5] of integer = (0, 95, 135, 175, 215, 255);
var
  c, L: integer;
begin
  if (N >= 0) and (N < 16) then
    Exit(N);
  if (N >= 16) and (N <= 231) then
  begin
    c := N - 16;
    Exit(Ansi16FromRgb(CUBE[c div 36], CUBE[(c div 6) mod 6], CUBE[c mod 6]));
  end;
  if (N >= 232) and (N <= 255) then
  begin
    L := 8 + 10 * (N - 232);
    Exit(Ansi16FromRgb(L, L, L));
  end;
  Result := -1;
end;

function TScreen.GetParam(i, def: integer): integer;
begin
  if (i <= FPCount) and (FPParams[i] <> -1) then
    Result := FPParams[i]
  else
    Result := def;
end;

// CSI > 4 ; n m sets xterm's modifyOtherKeys, CSI > 4 n (and n = 0) turns it
// off -- the same two sequences tmux follows (input.c, INPUT_CSI_MODSET and
// INPUT_CSI_MODOFF). Every other private sequence is consumed and ignored.
procedure TScreen.DoPrivateCSI(final: AnsiChar);
begin
  if (FPrivIntro <> '>') or (GetParam(0, 0) <> 4) then
    Exit;
  case final of
    'm':
      case GetParam(1, 0) of
        1: FModifyOtherKeys := 1;
        2: FModifyOtherKeys := 2;
      else
        FModifyOtherKeys := 0;
      end;
    'n': FModifyOtherKeys := 0;
  end;
end;

procedure TScreen.DoCSI(final: AnsiChar);
var
  p1, p2, i, n: integer;
  rr, gg, bb, idx, base: integer;
  RGBVal: LongWord;
begin
  case final of
    'A':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Height then n := Height;
        Dec(CursorY, n);
        if CursorY < ScrollTop then CursorY := ScrollTop;
        FPendingWrap := False;
      end;
    'B', 'e':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Height then n := Height;
        Inc(CursorY, n);
        if CursorY > ScrollBot then CursorY := ScrollBot;
        FPendingWrap := False;
      end;
    'C', 'a':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Width then n := Width;
        Inc(CursorX, n);
        if CursorX >= Width then CursorX := Width - 1;
        FPendingWrap := False;
      end;
    'D':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Width then n := Width;
        Dec(CursorX, n);
        if CursorX < 0 then CursorX := 0;
        FPendingWrap := False;
      end;
    'E':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Height then n := Height;
        Inc(CursorY, n);
        if CursorY > ScrollBot then CursorY := ScrollBot;
        CursorX := 0;
        FPendingWrap := False;
      end;
    'F':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Height then n := Height;
        Dec(CursorY, n);
        if CursorY < ScrollTop then CursorY := ScrollTop;
        CursorX := 0;
        FPendingWrap := False;
      end;
    'G', '`':
      begin
        CursorX := GetParam(0, 1) - 1;
        if CursorX >= Width then CursorX := Width - 1;
        if CursorX < 0 then CursorX := 0;
        FPendingWrap := False;
      end;
    'd':
      begin
        CursorY := GetParam(0, 1) - 1;
        if CursorY >= Height then CursorY := Height - 1;
        if CursorY < 0 then CursorY := 0;
        FPendingWrap := False;
      end;
    'H', 'f':
      begin
        CursorY := GetParam(0, 1) - 1;
        CursorX := GetParam(1, 1) - 1;
        if CursorX >= Width then CursorX := Width - 1;
        if CursorY >= Height then CursorY := Height - 1;
        if CursorX < 0 then CursorX := 0;
        if CursorY < 0 then CursorY := 0;
        FPendingWrap := False;
      end;
    'J':
      begin
        n := GetParam(0, 0);
        case n of
          0: begin
               EraseRange(CursorX, CursorY, Width - 1, CursorY, Attr);
               for i := CursorY + 1 to Height - 1 do BlankRow(i, Attr);
             end;
          1: begin
               for i := 0 to CursorY - 1 do BlankRow(i, Attr);
               EraseRange(0, CursorY, CursorX, CursorY, Attr);
             end;
          2:
            for i := 0 to Height - 1 do
              BlankRow(i, Attr);
          3:
            begin
              // ED3 erases saved lines only. ED2 clears the visible grid.
              for i := 0 to High(FSBRing) do FSBRing[i] := nil;
              FHistoryToken := 0;
              FSBCount := 0;
              FSBHead := 0;
              FViewTop := 0;
            end;
        end;
        Dirty := True;
      end;
    'K':
      begin
        n := GetParam(0, 0);
        case n of
          0: EraseRange(CursorX, CursorY, Width - 1, CursorY, Attr);
          1: EraseRange(0, CursorY, CursorX, CursorY, Attr);
          2: EraseRange(0, CursorY, Width - 1, CursorY, Attr);
        end;
      end;
    'L':
      begin
        if (CursorY >= ScrollTop) and (CursorY <= ScrollBot) then
        begin
          n := GetParam(0, 1);
          if n < 1 then n := 1;
          if n > Height then n := Height;
          for i := ScrollBot downto CursorY + n do
            FGrid[i] := Copy(FGrid[i - n], 0, Width);
          for i := CursorY to Min(CursorY + n - 1, ScrollBot) do
            BlankRow(i, Attr);
          Dirty := True;
        end;
      end;
    'M':
      begin
        if (CursorY >= ScrollTop) and (CursorY <= ScrollBot) then
        begin
          n := GetParam(0, 1);
          if n < 1 then n := 1;
          if n > Height then n := Height;
          for i := CursorY to ScrollBot - n do
            FGrid[i] := Copy(FGrid[i + n], 0, Width);
          for i := Max(ScrollBot - n + 1, CursorY) to ScrollBot do
            BlankRow(i, Attr);
          Dirty := True;
        end;
      end;
    '@': InsertCells(Max(1, GetParam(0, 1)));
    'b':
      if FLastLen > 0 then
      begin
        n := Min(65535, Max(1, GetParam(0, 1)));
        for i := 1 to n do PutRawChar(FLastGlyph, FLastLen, Attr);
      end;
    'P':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Width then n := Width;
        for i := CursorX to Width - 1 - n do
          FGrid[CursorY][i] := FGrid[CursorY][i + n];
        for i := Max(Width - n, CursorX) to Width - 1 do
          EraseCell(FGrid[CursorY][i], Attr);
        Dirty := True;
      end;
    'X':
      begin
        n := GetParam(0, 1);
        if n < 1 then n := 1;
        if n > Width then n := Width;
        EraseRange(CursorX, CursorY, Min(CursorX + n - 1, Width - 1), CursorY, Attr);
      end;
    'm':
      begin
        if (FPCount = 0) and (FPParams[0] = -1) then
        begin
          Attr := A_FGDEF or A_BGDEF;
          AttrFgRGB := 0;
          AttrBgRGB := 0;
          Exit;
        end;
        i := 0;
        while i <= FPCount do
        begin
          n := GetParam(i, 0);
          case n of
            0: begin Attr := A_FGDEF or A_BGDEF; AttrFgRGB := 0; AttrBgRGB := 0; end;
            1: Attr := (Attr or A_BOLD) and (not A_FAINT);
            2: Attr := (Attr or A_FAINT) and (not A_BOLD);
            3, 5, 6, 9, 23, 29: ;
            8: Attr := Attr or A_CONCEAL;
            28: Attr := Attr and (not A_CONCEAL);
            4: Attr := Attr or A_UNDER;
            7: Attr := Attr or A_REVERSE;
            21, 22: Attr := Attr and (not (A_BOLD or A_FAINT));
            24: Attr := Attr and (not A_UNDER);
            27: Attr := Attr and (not A_REVERSE);
            30..37: begin Attr := ((Attr and $FFF0) and (not A_FGDEF)) or word(n - 30); AttrFgRGB := 0; end;
            39: begin Attr := (Attr and $FFF0) or A_FGDEF; AttrFgRGB := 0; end;
            40..47: begin Attr := ((Attr and $FF0F) and (not A_BGDEF)) or (word(n - 40) shl 4); AttrBgRGB := 0; end;
            49: begin Attr := (Attr and $FF0F) or A_BGDEF; AttrBgRGB := 0; end;
            90..97: begin Attr := ((Attr and $FFF0) and (not A_FGDEF)) or word(n - 90) or A_FGBRIGHT; AttrFgRGB := 0; end;
            100..107: begin Attr := ((Attr and $FF0F) and (not A_BGDEF)) or
              (word(n - 92) shl 4); AttrBgRGB := 0; end;
            38, 48:
              begin
                // 38/48;5;N (indexed) consumes 2 extra; 38/48;2;r;g;b
                // (truecolor) consumes 4; both approximate to ANSI 16
                p2 := GetParam(i + 1, -1);
                RGBVal := 0;   // 0 = no truecolor; keep the 16-color fallback
                if p2 = 5 then
                begin
                  idx := GetParam(i + 2, -1);
                  p1 := Ansi16From256(idx);
                  // Keep the EXACT palette index for the rich renderer
                  // ($030000NN). Rich TUIs paint nearly everything with
                  // 38;5;N, and flattening that to 16 colors collapsed four
                  // distinct shades into the same grey. Indexes 0..15 stay
                  // untagged so they keep honouring the user's terminal theme.
                  if (idx >= 16) and (idx <= 255) then
                    RGBVal := $03000000 or LongWord(idx);
                  Inc(i, 2);
                end
                else if p2 = 2 then
                begin
                  // colon form carries a colour-space id between the 2 and the
                  // red channel (usually empty): "38:2::R:G:B"
                  base := i + 2;
                  if (base <= 15) and FPColon[base] then
                    Inc(base);
                  rr := GetParam(base, 0);
                  gg := GetParam(base + 1, 0);
                  bb := GetParam(base + 2, 0);
                  // preserve the exact RGB for the rich renderer ($01RRGGBB)
                  RGBVal := $01000000 or (LongWord(rr and $FF) shl 16) or
                    (LongWord(gg and $FF) shl 8) or LongWord(bb and $FF);
                  p1 := Ansi16FromRgb(rr, gg, bb);
                  Inc(i, (base - i) + 2);
                end
                else
                  p1 := -1; // unknown form: default color
                if n = 38 then
                begin
                  AttrFgRGB := RGBVal;
                  // SGR 38 selects a COLOR and must never touch the weight:
                  // a dark 256-color used to cancel a preceding SGR 1, and a
                  // bright one used to fake bold. "and $FFF0" clears the old
                  // bright bit for us.
                  if p1 < 0 then
                    Attr := (Attr and $FFF0) or A_FGDEF
                  else if p1 < 8 then
                    Attr := ((Attr and $FFF0) and (not A_FGDEF)) or word(p1)
                  else
                    Attr := ((Attr and $FFF0) and (not A_FGDEF)) or
                      word(p1 and 7) or A_FGBRIGHT;
                end
                else
                begin
                  AttrBgRGB := RGBVal;
                  if p1 < 0 then
                    Attr := (Attr and $FF0F) or A_BGDEF
                  else
                    Attr := ((Attr and $FF0F) and (not A_BGDEF)) or
                      (word(p1) shl 4);
                end;
              end;
          end;
          Inc(i);
        end;
      end;
    'r':
      // CSI ? Pm r is XTRESTORE, the counterpart of XTSAVE above; it is not
      // DECSTBM and must not touch the scrolling region.
      if not FPPriv then
      begin
        p1 := GetParam(0, 1);
        p2 := GetParam(1, Height);
        if (p1 < 1) then p1 := 1;
        if (p2 > Height) then p2 := Height;
        if p2 > p1 then
        begin
          ScrollTop := p1 - 1;
          ScrollBot := p2 - 1;
          CursorX := 0;
          CursorY := ScrollTop;
        end;
      end;
    's':
      // CSI ? Pm s is XTSAVE, which saves DEC private modes and has nothing to
      // do with the cursor. Without this guard a program that brackets its
      // mouse or bracketed-paste changes with XTSAVE/XTRESTORE -- a common and
      // correct thing to do -- silently moved this pane's saved cursor. The
      // guard is a condition rather than an Exit because DoCSI has an epilogue
      // that every branch owes it.
      if not FPPriv then
      begin
        // CSI s (SCP) is xterm's save-cursor: same slot and same payload as
        // DECSC, so it carries the graphic rendition too. Saving only the
        // position let a prompt or TUI that brackets its colouring with
        // CSI s ... CSI u leak its last attribute into the stream.
        FSaveWrap := FPendingWrap;
        FSaveX := CursorX;
        FSaveY := CursorY;
        FSaveAttr := Attr;
        FSaveFgRGB := AttrFgRGB;
        FSaveBgRGB := AttrBgRGB;
      end;
    'u':
      begin
        CursorX := FSaveX;
        CursorY := FSaveY;
        ClampCursor;
        FPendingWrap := FSaveWrap and (CursorX = Width - 1);
        Attr := FSaveAttr;
        AttrFgRGB := FSaveFgRGB;
        AttrBgRGB := FSaveBgRGB;
      end;
    'q':
      begin
        // DECSCUSR: CSI Ps SP q  (cursor style)
        if FInterm = ' ' then
          CursorStyle := GetParam(0, 0);
      end;
    'S': ScrollUp(GetParam(0, 1));
    'T': ScrollDown(GetParam(0, 1));
    'h', 'l':
      begin
        if not FPPriv then
          for i := 0 to FPCount do
            if GetParam(i, 0) = 4 then FInsertMode := final = 'h';
        if FPPriv then
        begin
            for i := 0 to FPCount do
            begin
              n := GetParam(i, 0);
              case n of
                25: CursorVisible := (final = 'h');
                7: FAutoWrap := (final = 'h');
                1: FAppCursor := (final = 'h');
                2004: FBracketedPaste := (final = 'h');
                9: if final = 'h' then FMouseBits := FMouseBits or 1
                   else FMouseBits := FMouseBits and not 1;
                1000: if final = 'h' then FMouseBits := FMouseBits or 2
                      else FMouseBits := FMouseBits and not 2;
                1002: if final = 'h' then FMouseBits := FMouseBits or 4
                      else FMouseBits := FMouseBits and not 4;
                1003: if final = 'h' then FMouseBits := FMouseBits or 8
                      else FMouseBits := FMouseBits and not 8;
                1005: if final = 'h' then FMouseProto := mpUtf8
                      else FMouseProto := mpX10;
                1006: if final = 'h' then FMouseProto := mpSGR
                      else FMouseProto := mpX10;
                1015: if final = 'h' then FMouseProto := mpUrxvt
                      else FMouseProto := mpX10;
                1016: if final = 'h' then FMouseProto := mpPixel
                      else FMouseProto := mpX10;
                47, 1047, 1049:
                begin
                  if final = 'h' then
                  begin
                    if not FUsingAlt then
                    begin
                       CopyGrid(FGrid, FAltGrid);
                      FUsingAlt := True;
                      FViewTop := 0;   // a scrolled-back view would paint history over the app
                      if n = 1049 then
                      begin
                        // xterm: ?1049h saves the cursor AND the graphic
                        // rendition into its own slot (independent of DECSC)
                        FAltSaveWrap := FPendingWrap;
                        FAltSaveX := CursorX;
                        FAltSaveY := CursorY;
                        FAltSaveAttr := Attr;
                        FAltSaveFgRGB := AttrFgRGB;
                        FAltSaveBgRGB := AttrBgRGB;
                        EraseRange(0, 0, Width - 1, Height - 1, Attr);
                      end;
                      FPendingWrap := False;
                      CursorX := 0;
                      CursorY := 0;
                    end;
                  end
                  else
                  begin
                    if FUsingAlt then
                    begin
                      FUsingAlt := False;
                      FViewTop := 0;
                      if FAltGrid <> nil then
                        FGrid := Copy(FAltGrid, 0, Height);
                      FAltGrid := nil;
                      if n = 1049 then
                      begin
                        // ?1049l restores cursor AND graphic rendition. This is
                        // what a real terminal does, and why an app may exit the
                        // alt screen without an explicit SGR reset; restoring
                        // only the cursor left its last attributes (bold) stuck
                        // on every byte the shell printed afterwards.
                        CursorX := FAltSaveX;
                        CursorY := FAltSaveY;
                        ClampCursor;
                        FPendingWrap := FAltSaveWrap and (CursorX = Width - 1);
                        Attr := FAltSaveAttr;
                        AttrFgRGB := FAltSaveFgRGB;
                        AttrBgRGB := FAltSaveBgRGB;
                      end;
                    end;
                  end;
                  Dirty := True;
                end;
            end;
          end;
        end;
      end;
  end;
  Dirty := True;
end;

procedure TScreen.DispatchEsc(c: AnsiChar);
var
  i: integer;
begin
  case c of
    '[':
      begin
        FPState := psCsi;
        FPCount := 0;
        for i := 0 to High(FPParams) do
        begin
          FPParams[i] := -1;
          FPColon[i] := False;
        end;
        FPPriv := False;
        FPrivOther := False;
        FInterm := #0;
        Exit;
      end;
    ']':
      begin
        // Keep OSC payloads out of the visible grid until BEL or ST ends them.
        FOscBuf := '';
        FOscLen := 0;
        FOscOverflow := False;
        FPState := psOsc;
        Exit;
      end;
    '(', ')', '*', '+':
      begin
        FCharsetTarget := c;
        FPState := psCharset;
        Exit;
      end;
    'P', 'X', '^', '_':
      begin
        // DCS/SOS/PM/APC: swallow the whole string until ST (ESC \) or BEL
        FPState := psDcs;
        Exit;
      end;
    '7':
      begin
        // DECSC saves cursor position AND graphic rendition (SGR)
        FSaveWrap := FPendingWrap;
        FSaveX := CursorX;
        FSaveY := CursorY;
        FSaveAttr := Attr;
        FSaveFgRGB := AttrFgRGB;
        FSaveBgRGB := AttrBgRGB;
        FPState := psGround;
      end;
    '8':
      begin
        // DECRC restores both, so attributes do not leak past a restore
        CursorX := FSaveX;
        CursorY := FSaveY;
        ClampCursor;
        FPendingWrap := FSaveWrap and (CursorX = Width - 1);
        Attr := FSaveAttr;
        AttrFgRGB := FSaveFgRGB;
        AttrBgRGB := FSaveBgRGB;
        FPState := psGround;
      end;
    'D': LineFeed;
    'M':
      begin
        if CursorY = ScrollTop then
          ScrollDown(1)
        else if CursorY > 0 then
          Dec(CursorY);
        FPendingWrap := False;
      end;
    'E':
      begin
        CursorX := 0;
        LineFeed;
      end;
    '=': FAppKeypad := True;    // DECKPAM
    '>': FAppKeypad := False;   // DECKPNM
    'c': ResetHard;   // RIS: `reset` expects the screen cleared, not just homed
  else
    ; // =, >, etc: ignore
  end;
  if FPState <> psCsi then
    FPState := psGround;
end;

// A saved cursor can outlive a Resize, so every restore path must clamp:
// an out-of-range CursorY silently swallows all further output (writes land
// outside the grid), which looks like the pane going dead.
procedure TScreen.ClampCursor;
begin
  if CursorX < 0 then CursorX := 0;
  if CursorY < 0 then CursorY := 0;
  if CursorX > Width - 1 then CursorX := Width - 1;
  if CursorY > Height - 1 then CursorY := Height - 1;
end;

procedure TScreen.ResetSoft;
begin
  FLastLen := 0;
  FGraphics[0] := False;
  FGraphics[1] := False;
  FShiftG1 := False;
  FInsertMode := False;
  FSaveWrap := False;
  FAltSaveWrap := False;
  Attr := A_FGDEF or A_BGDEF;
  AttrFgRGB := 0;
  AttrBgRGB := 0;
  CursorX := 0;
  CursorY := 0;
  ScrollTop := 0;
  ScrollBot := Height - 1;
  CursorVisible := True;
  CursorStyle := 0;
  FAutoWrap := True;
  FAppCursor := False;
  FAppKeypad := False;
  FBracketedPaste := False;
  FMouseBits := 0;
  FMouseProto := mpX10;
  FModifyOtherKeys := 0;
  FPendingWrap := False;
end;

procedure TScreen.ResetHard;
var
  y: integer;
begin
  FMouseBits := 0;
  FMouseProto := mpX10;
  // back to the normal screen buffer (discard the alternate one)
  FUsingAlt := False;
  FAltGrid := nil;
  ResetSoft;
  // RIS erases the screen -- this is what `reset` expects and what was
  // missing: the cursor homed but the old contents stayed on screen
  for y := 0 to Height - 1 do
    BlankRow(y, Attr);
  // ...and drops the scrollback
  FHistoryToken := 0;
  FSBCount := 0;
  FSBHead := 0;
  FViewTop := 0;
  // parser and saved-state slots back to a clean slate
  FPState := psGround;
  FPCount := 0;
  FPPriv := False;
  FPrivOther := False;
  FInterm := #0;
  FUtfLen := 0;
  FUtfNeed := 0;
  FOscBuf := '';
  FOscLen := 0;
  FOscOverflow := False;
  FOsc52Queue := nil;
  FSaveX := 0;
  FSaveY := 0;
  FSaveAttr := A_FGDEF or A_BGDEF;
  FSaveFgRGB := 0;
  FSaveBgRGB := 0;
  FAltSaveX := 0;
  FAltSaveY := 0;
  FAltSaveAttr := A_FGDEF or A_BGDEF;
  FAltSaveFgRGB := 0;
  FAltSaveBgRGB := 0;
  Dirty := True;
end;

procedure TScreen.WriteBytes(const Buf; Count: integer);
var
  P: ^byte;
  b: byte;
  i, NewCap: integer;
begin
  P := @Buf;
  for i := 0 to Count - 1 do
  begin
    b := P^;
    Inc(P);
    case FPState of
      psGround:
        begin
          case b of
            27: FPState := psEsc;
            13:
              begin
                CursorX := 0;
                FPendingWrap := False;
              end;
            10, 11, 12: LineFeed;
            8:
              begin
                if CursorX > 0 then
                  Dec(CursorX);
                FPendingWrap := False;
              end;
            9:
              begin
                CursorX := ((CursorX div 8) + 1) * 8;
                if CursorX >= Width then
                  CursorX := Width - 1;
                FPendingWrap := False;
              end;
            7: ; // bell
            14, 15: FShiftG1 := b = 14;
          else
            if b >= 32 then
              PutCharByte(b);
          end;
        end;
      psEsc:
        DispatchEsc(AnsiChar(b));
      psCsi:
        begin
          if (b >= $30) and (b <= $39) then
          begin
            if FPCount > 15 then FPCount := 15;
            if FPParams[FPCount] = -1 then
              FPParams[FPCount] := b - $30
            else if FPParams[FPCount] >= (MaxInt div 10) then
              FPParams[FPCount] := MaxInt
            else
              FPParams[FPCount] := FPParams[FPCount] * 10 + (b - $30);
          end
          else if (b = Ord(';')) or (b = Ord(':')) then
          begin
            // ':' separates subparameters (38:5:196m from modern emitters);
            // treating it as ';' avoids printing the rest as text, but the
            // distinction is remembered for the truecolor case below
            Inc(FPCount);
            if FPCount > 15 then FPCount := 15;
            FPColon[FPCount] := (b = Ord(':'));
          end
          else if b = Ord('?') then
            // '?' = DEC private: DECSET/DECRST (?1049h, ?25h...) ARE handled
            FPPriv := True
          else if (b >= $3C) and (b <= $3E) then
            // '<' '=' '>' introduce OTHER private CSIs -- modifyOtherKeys
            // "ESC[>4;2m", the kitty keyboard "ESC[>1u"/"ESC[<u" TUIs emit.
            // Consume them so the params/final byte do NOT leak as "4m"/"u",
            // but do NOT act on them (applying "m" would wrongly set underline).
            // DoPrivateCSI takes the few that are about the keyboard.
          begin
            FPrivOther := True;
            FPrivIntro := AnsiChar(b);
          end
          else if (b >= $20) and (b <= $2F) then
          begin
            FInterm := AnsiChar(b);   // intermediate: ' ' of DECSCUSR etc.
          end
          else if (b >= $40) and (b <= $7E) then
          begin
            if not FPrivOther then
              DoCSI(AnsiChar(b))
            else
              DoPrivateCSI(AnsiChar(b));
            FPState := psGround;
            FPPriv := False;
            FPrivOther := False;
            FInterm := #0;
          end
          else
          begin
            FPState := psGround;
            FPPriv := False;
            FPrivOther := False;
            FInterm := #0;
          end;
        end;
      psOsc:
        begin
          if b = 7 then
            FinishOsc            // BEL ends OSC
          else if b = 27 then
            FPState := psOscEsc
          else
          begin
            if FOscLen < MAX_OSC_BYTES then
            begin
              if FOscLen = Length(FOscBuf) then
              begin
                NewCap := Length(FOscBuf);
                if NewCap = 0 then NewCap := 1024
                else NewCap := NewCap * 2;
                if NewCap > MAX_OSC_BYTES then NewCap := MAX_OSC_BYTES;
                SetLength(FOscBuf, NewCap);
              end;
              Inc(FOscLen);
              FOscBuf[FOscLen] := AnsiChar(b);
            end
            else
              FOscOverflow := True;
          end;
        end;
      psOscEsc:
        begin
          if b = Ord('\') then
            FinishOsc
          else
          begin
            FOscBuf := '';
            FOscLen := 0;
            FOscOverflow := False;
            FPState := psGround;
          end;
        end;
      psCharset:
        begin
          if FCharsetTarget in ['(', ')'] then
            FGraphics[Ord(FCharsetTarget = ')')] := b = Ord('0');
          FPState := psGround;
        end;
      psDcs:
        begin
          if b = 7 then
            FPState := psGround     // BEL ends the string
          else if b = 27 then
            FPState := psDcsEsc;    // maybe ST (ESC \)
          // any other byte is part of the payload: discard it
        end;
      psDcsEsc:
        begin
          // ESC \ = ST (end). A bare ESC starts a new sequence, but for a
          // discarded string just return to ground either way.
          FPState := psGround;
        end;
    end;
  end;
  Dirty := True;
end;

end.
