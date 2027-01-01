program bloques;
{$mode objfpc}{$H+}
{ Microprueba en memoria. Compara los mismos registros sin incluir red, PTY
  ni cabeceras de protocolo. Alterna el orden y reutiliza los buffers. }
uses Classes, SysUtils, st_screen;
const filas=3987; columnas=128; vueltas=10;
var
  grilla, copia:TGridArray;
  a,b:TMemoryStream;
  i,j,r:integer;

procedure escribir(m:TMemoryStream; bloque:boolean);
var y,x,n:integer;
begin
  m.Position:=0;
  for y:=0 to high(grilla) do begin
    n:=length(grilla[y]);
    m.WriteBuffer(n,sizeof(n));
    if bloque then begin
      if n>0 then m.WriteBuffer(grilla[y][0],n*sizeof(TCell))
    end else
      for x:=0 to n-1 do m.WriteBuffer(grilla[y][x],sizeof(TCell))
  end
end;

procedure leer(m:TMemoryStream; bloque:boolean);
var y,x,n:integer;
begin
  m.Position:=0;
  for y:=0 to high(copia) do begin
    m.ReadBuffer(n,sizeof(n));
    if n<>length(copia[y]) then halt(2);
    if bloque then begin
      if n>0 then m.ReadBuffer(copia[y][0],n*sizeof(TCell))
    end else
      for x:=0 to n-1 do m.ReadBuffer(copia[y][x],sizeof(TCell))
  end
end;

procedure medir(m:TMemoryStream; bloque:boolean);
var inicio,mitad,fin:qword; k:integer;
begin
  inicio:=GetTickCount64;
  for k:=1 to vueltas do escribir(m,bloque);
  mitad:=GetTickCount64;
  for k:=1 to vueltas do leer(m,bloque);
  fin:=GetTickCount64;
  for k:=0 to high(grilla) do
    if not CompareMem(@grilla[k][0],@copia[k][0],columnas*sizeof(TCell)) then halt(3);
  writeln(r,',',ord(bloque),',',m.Size,',',mitad-inicio,',',fin-mitad)
end;

begin
  setlength(grilla,filas,columnas);
  setlength(copia,filas,columnas);
  for i:=0 to filas-1 do
    for j:=0 to columnas-1 do begin
      grilla[i][j].Len:=1;
      grilla[i][j].Txt[0]:=chr(65+(j+i) mod 26);
      grilla[i][j].Attr:=i;
    end;
  a:=TMemoryStream.Create;
  b:=TMemoryStream.Create;
  escribir(a,false); escribir(b,true);
  leer(a,false); leer(b,true);
  writeln('ronda,por_filas,bytes,escribir_10_ms,leer_10_ms');
  for r:=1 to 12 do begin
    if odd(r) then begin medir(a,false); medir(b,true) end
    else begin medir(b,true); medir(a,false) end;
    if (a.Size<>b.Size) or not CompareMem(a.Memory,b.Memory,a.Size) then halt(4)
  end;
  b.Free; a.Free
end.
