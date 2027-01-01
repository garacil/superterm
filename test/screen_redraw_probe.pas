program screen_redraw_probe;

{ A pane's redraw must leave a cleared terminal exactly where the program
  left its own: the same cells, cursor, pen, scrolling region and wrap state.
  Each case parses a stream into one screen, plays that screen's RedrawBytes
  into a second, cleared one, and compares them -- then feeds the same
  further bytes to both and compares again, which is what the program's
  next raw output does to the host terminal. }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, st_screen;

var
  Failed: boolean = False;

procedure Check(const AName: string; ACondition: boolean);
begin
  if ACondition then
    WriteLn(AName, ': OK')
  else
  begin
    WriteLn(AName, ': FAIL');
    Failed := True;
  end;
end;

function CellText(const C: TCell): RawByteString;
var
  I: integer;
begin
  if C.Len = 0 then
    Exit(' ');
  Result := '';
  for I := 0 to C.Len - 1 do
    Result := Result + C.Txt[I];
end;

// a blank a cleared terminal shows anyway: its foreground cannot be seen
function Plain(const C: TCell): boolean;
begin
  Result := (not C.Cont) and (CellText(C) = ' ') and
    ((C.Attr and A_BGDEF) <> 0) and (C.BgRGB = 0) and
    ((C.Attr and (A_UNDER or A_REVERSE)) = 0);
end;

function SameCell(const A, B: TCell): boolean;
begin
  if Plain(A) then
    Exit(Plain(B));
  Result := (A.Cont = B.Cont) and (CellText(A) = CellText(B)) and
    (A.Attr = B.Attr) and (A.FgRGB = B.FgRGB) and (A.BgRGB = B.BgRGB);
end;

function SameScreen(A, B: TScreen; out AWhy: string): boolean;
var
  X, Y: integer;
begin
  AWhy := '';
  for Y := 0 to A.Height - 1 do
    for X := 0 to A.Width - 1 do
      if not SameCell(A.Grid[Y][X], B.Grid[Y][X]) then
      begin
        AWhy := Format('cell %d,%d %s/%x/%x vs %s/%x/%x', [X, Y,
          CellText(A.Grid[Y][X]), A.Grid[Y][X].Attr, A.Grid[Y][X].FgRGB,
          CellText(B.Grid[Y][X]), B.Grid[Y][X].Attr, B.Grid[Y][X].FgRGB]);
        Exit(False);
      end;
  if (A.CursorX <> B.CursorX) or (A.CursorY <> B.CursorY) then
    AWhy := Format('cursor %d,%d vs %d,%d',
      [A.CursorX, A.CursorY, B.CursorX, B.CursorY])
  else if (A.Attr <> B.Attr) or (A.AttrFgRGB <> B.AttrFgRGB) or
     (A.AttrBgRGB <> B.AttrBgRGB) then
    AWhy := Format('pen %x/%x/%x vs %x/%x/%x', [A.Attr, A.AttrFgRGB,
      A.AttrBgRGB, B.Attr, B.AttrFgRGB, B.AttrBgRGB])
  else if (A.ScrollTop <> B.ScrollTop) or (A.ScrollBot <> B.ScrollBot) then
    AWhy := Format('region %d-%d vs %d-%d',
      [A.ScrollTop, A.ScrollBot, B.ScrollTop, B.ScrollBot])
  else if A.CursorVisible <> B.CursorVisible then
    AWhy := 'cursor visibility';
  Result := AWhy = '';
end;

procedure Feed(AScreen: TScreen; const AData: RawByteString);
begin
  if AData <> '' then
    AScreen.WriteBytes(AData[1], Length(AData));
end;

procedure RoundTrip(const AName: string; AW, AH: integer;
  const AStream, AThen: RawByteString);
var
  Source, Mirror: TScreen;
  Why: string;
begin
  Source := TScreen.Create(AW, AH, 0);
  Mirror := TScreen.Create(AW, AH, 0);
  try
    Feed(Source, AStream);
    Feed(Mirror, #27'[0m'#27'[2J'#27'[H' + Source.RedrawBytes);
    Check(AName + ' redraws identically', SameScreen(Source, Mirror, Why));
    if Why <> '' then
      WriteLn('  ', Why);
    Feed(Source, AThen);
    Feed(Mirror, AThen);
    Check(AName + ' continues identically', SameScreen(Source, Mirror, Why));
    if Why <> '' then
      WriteLn('  ', Why);
  finally
    Mirror.Free;
    Source.Free;
  end;
end;

procedure ScreenCases;
const
  Rows = 'ABCDE'#13#10'FGHIJ'#13#10'KLMNO'#27'[2;3H';
  Wide = #$E6#$BC#$A2;
var
  S: TScreen;

  procedure Expect(const AName, Data, Top, Middle, Bottom: RawByteString;
    W: integer = 10);
  begin
    S.Free;
    S := TScreen.Create(W, 3, 10);
    Feed(S, Data);
    Check(AName, (S.RenderSelection(0, 0, 0, W-1) = Top) and
       (S.RenderSelection(1, 0, 1, W-1) = Middle) and
       (S.RenderSelection(2, 0, 2, W-1) = Bottom));
  end;

begin
  S := nil;
  try
    Expect('ED0', Rows + #27'[J', 'ABCDE', 'FG', '');
    Expect('ED1', Rows + #27'[1J', '', '   IJ', 'KLMNO');
    Expect('ED3', 'old'#13#10'A'#13#10'B'#13#10'C'#27'[3J', 'A', 'B', 'C');
    Expect('DCH', 'ABCDE'#27'[4G'#27'[4P', 'ABC', '', '', 5);
    Expect('REP across margin', 'x'#27'[6b!', 'xxxx', 'xxx!', '', 4);
    Expect('IRM', 'ab'#13#27'[4hX'#27'[4l', 'Xab', '', '');
    Expect('DEC graphics', #27'(0lqqk'#27'(B',
      #$E2#$94#$8C#$E2#$94#$80#$E2#$94#$80#$E2#$94#$90, '', '');
    Expect('wide selection', 'A'+Wide+'B', 'A'+Wide+'B', '', '');
    Expect('combining at margin', 'abce'#$CC#$81, 'abce'#$CC#$81, '', '', 4);
    Expect('conceal', 'A'#27'[8mTEST'#27'[28mB', 'A    B', '', '');
    Expect('saved wrap', 'A'#27'7BCD'#27'8X', 'AXCD', '', '', 4);
    S.ResetHard;
    Feed(S, #27'[48;2;12;34;56mA'#27'[K');
    Check('erase RGB', S.Grid[0][1].BgRGB = $010C2238);
    Feed(S, #27'[?1049hTEMP'#13#10'B'#13#10'C');
    S.Resize(4, 2);
    Feed(S, #27'[?1049l');
    Check('no alternate history', S.HistoryRows = 0);
  finally
    S.Free;
  end;
end;

procedure HistoryCases;
var
  A, B: TScreen;
  M: TMemoryStream;
  H: TGridArray;
  I, X: integer;
  R, T: TRow;
  Good: boolean;
  Why: string;
begin
  A := TScreen.Create(10, 3, 6);
  B := TScreen.Create(1, 1, 0);
  M := TMemoryStream.Create;
  try
    Feed(A, 'one'#13#10'two'#13#10#27'[32mX'#27'[0mY'#13#10 +
      #$E6#$BC#$A2#13#10#13#10'six'#13#10'seven'#13#10'abc' +
      #27'[38;2;12;34;56m'#27'[?1049hTEMP'#27'[>4;');
    H := A.SnapshotRows;
    A.SaveToStream(M, 1);
    M.Position := 0;
    Check('visible snapshot before history', B.LoadFromStream(M) and
      (B.HistoryRows = 0) and (B.HistorySource = 1) and (Length(H) = 5));
    // Complete a split CSI, return to the main grid and scroll a live line
    // while old history is still in flight.
    Feed(A, '2m'#27'[?1049lX'#13#10'live');
    Feed(B, '2m'#27'[?1049lX'#13#10'live');
    Check('resumed parser and alternate cursor', SameScreen(A, B, Why) and
      (B.ModifyOtherKeys = 2) and (B.AttrFgRGB = $010C2238));
    Good := True;
    for I := High(H) downto 0 do
    begin
      M.Clear;
      TScreen.WriteHistoryRow(M, H[I]);
      M.Position := 0;
      Good := Good and B.PrependHistory(M);
    end;
    Good := Good and (A.HistoryRows = B.HistoryRows);
    for I := 0 to A.HistoryRows - 1 do
    begin
      R := A.AbsRow(I);
      T := B.AbsRow(I);
      Good := Good and (Length(R) = Length(T));
      for X := 0 to High(R) do Good := Good and SameCell(R[X], T[X]);
    end;
    Check('history contents and order', Good);
    Feed(B, #27'[3J');
    Check('ED3 cancels pending blocks', (B.HistorySource = 0) and (B.HistoryRows = 0));
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

begin
  ScreenCases;
  HistoryCases;
  RoundTrip('insert mode', 10, 3, 'abc'#13#27'[4h', 'X');
  RoundTrip('G1 graphics', 10, 3, #27')0'#14'lq', 'qk'#15'abc');
  RoundTrip('renditions', 40, 8,
    #27'[1;31mbold red'#27'[0m '#27'[2;94mfaint bright'#27'[0m'#13#10 +
    #27'[4;7;43munder rev'#27'[0m '#27'[8mhidden'#27'[28m '#27'[105mbg'#13#10 +
    #27'[0;38;5;200;48;5;17mpalette'#27'[38;2;255;100;0;48;2;0;80;200mrgb' +
    #27'[0m'#13#10#27'[44m'#27'[K'#27'[0m'#13#10 +
    #27'[3;5H'#27'[4;38;2;1;2;3mpen',
    'more'#13#10'next line');
  RoundTrip('wide and combining glyphs', 12, 3,
    #$E6#$BC#$A2'x'#$CC#$81#$E2#$9D#$AF' '#$E6#$BC#$A2#$E6#$BC#$A2,
    'yz');
  RoundTrip('pending wrap', 10, 4,
    #27'[2;1H'#27'[32m0123456789',
    'W'#13#10'X');
  RoundTrip('pending wrap after a wide glyph', 10, 4,
    #27'[3;1H01234567'#$E6#$BC#$A2,
    'W');
  RoundTrip('pending wrap at the bottom row', 10, 3,
    #27'[3;1H0123456789',
    'W');
  RoundTrip('autowrap off', 10, 3,
    #27'[?7l'#27'[1;1H0123456789AB',
    'CD'#13#10'e');
  RoundTrip('scrolling region', 20, 10,
    'top'#27'[3;7r'#27'[7;1Hbottom of region'#27'[10;1Hlast',
    #27'[7;1H'#10#10'scrolled');
  RoundTrip('hidden cursor', 10, 3,
    #27'[?25lhid',
    'den');
  RoundTrip('alternate screen', 20, 4,
    'main'#27'[?1049h'#27'[2;3H'#27'[35malt',
    ' still');
  if Failed then
    Halt(1);
end.
