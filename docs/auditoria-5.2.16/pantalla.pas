program pantalla;
{$mode objfpc}{$H+}
uses SysUtils, Classes, st_screen;

const esc=#27; csi=#27'[';
procedure feed(s:TScreen; const t:RawByteString);
begin if t<>'' then s.WriteBytes(t[1],length(t)) end;

function row(s:TScreen; y:integer):RawByteString;
var m:TStringStream;
begin
  m:=TStringStream.Create('');
  s.RenderTextRange(y,1,m);
  result:=TrimRight(m.DataString);
  m.Free
end;

procedure show(s:TScreen);
var i:integer;
begin
  for i:=0 to s.HistoryRows+s.Height-1 do write('[',row(s,i),']');
  writeln(' hist=',s.HistoryRows,' xy=',s.CursorX,',',s.CursorY,
    ' fg=',IntToHex(s.AttrFgRGB,8),' mod=',s.ModifyOtherKeys)
end;
procedure pair(const name,pre,post:RawByteString);
var a,b:TScreen; m:TMemoryStream;
begin
  a:=TScreen.Create(10,3); b:=TScreen.Create(1,1);
  feed(a,pre);
  m:=TMemoryStream.Create;
  a.SaveToStream(m); m.Position:=0;
  if not b.LoadFromStream(m) then halt(2);
  feed(a,post); feed(b,post);
  writeln(name); write('  original ');show(a);write('  copia    ');show(b);
  b.Free; a.Free; m.Free
end;
procedure example(const name,seq:RawByteString; w:integer=10);
var a:TScreen;
begin
  a:=TScreen.Create(w,3); feed(a,seq);
  if name='alt_resize' then begin a.Resize(w,2);feed(a,csi+'?1049l') end;
  write(name,' ');show(a);
  if name='bce' then writeln('  bg=',IntToHex(a.Grid[0][0].BgRGB,8),
    ' borrado=',IntToHex(a.Grid[0][1].BgRGB,8));
  if (name='ancho') or (name='oculto') then
    writeln('  seleccion=[',a.RenderSelection(0,0,0,w-1),']');
  a.Free
end;
procedure history(w,h,lines,chars:integer);
var a,b:TScreen; m:TMemoryStream; i:integer; v:RawByteString; t,td:qword;
begin
  a:=TScreen.Create(w,h,lines); b:=TScreen.Create(1,1);
  m:=TMemoryStream.Create; v:=StringOfChar('x',chars)+#13#10;
  for i:=1 to lines+h-1 do feed(a,v);
  t:=GetTickCount64; a.SaveToStream(m); td:=GetTickCount64;
  m.Position:=0;
  if not b.LoadFromStream(m) then halt(2);
  writeln('hist=',a.HistoryRows,' ancho=',chars,' rejilla=',w,'x',h,
    ' bytes=',m.Size,' guardar_ms=',td-t,' leer_ms=',GetTickCount64-td);
  m.Free;b.Free;a.Free
end;
const rows='ABCDE'#13#10'FGHIJ'#13#10'KLMNO'#27'[2;3H';
begin
  writeln('sizeof(TCell)=',sizeof(TCell));
  pair('cursor_alt','abc'+csi+'?1049hTEMP',csi+'?1049lX');
  pair('color',csi+'38;2;12;34;56mA','B');
  pair('color_guardado',csi+'38;2;12;34;56mA'+esc+'7'+csi+'0m',esc+'8B');
  pair('teclado_partido',csi+'>4;','2mX');
  pair('rgb_partido',csi+'38:2::12:', '34:56mX');
  example('ED0',rows+csi+'J');example('ED1',rows+csi+'1J');
  example('ED3','old'#13#10'A'#13#10'B'#13#10'C'+csi+'3J');
  example('DCH','ABCDE'+csi+'4G'+csi+'4P',5);
  example('DEC',esc+'(0lqqk'+esc+'(B');
  example('REP','x'+csi+'3b!');
  example('IRM','ab'#13+csi+'4hX'+csi+'4l');
  example('bce',csi+'48;2;12;34;56mA'+csi+'K');
  example('ancho','A'#$E6#$BC#$A2'B');
  example('combinacion','abce'#$CC#$81,4);
  example('oculto','A'+csi+'8mTEST'+csi+'28mB');
  example('alt_resize','shell'+csi+'?1049hTEMP'#13#10'B'#13#10'C');
  example('restaurar_wrap','A'+esc+'7BCD'+esc+'8X',4);
  history(196,45,3987,128);
  if ParamStr(1)='grande' then history(200,40,25000,198)
end.
