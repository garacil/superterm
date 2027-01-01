program session_values_probe;
{$mode objfpc}{$H+}
uses SysUtils, Classes, st_layout, st_session, st_profiles, st_wclass;
var
  a,b:TProfileSpec;
  l:TLayout;
  p:TPaneArray;
  m:TMemoryStream;
  w,h:integer;
  path:string;
begin
  path:=GetTempFileName(GetTempDir,'stg');
  l:=TLayout.Create;
  try
    setlength(p,1);
    p[0].Title:='"Ejemplo"';
    p[0].Args:=TStringArray.Create('prueba','"literal"','  espacios  ','');
    SaveSession(path,l,p,100,30);
    if not LoadSession(path,l,p,w,h) then halt(2);
    if (p[0].Title <> '"Ejemplo"') or (Length(p[0].Args) <> 4) or
       (p[0].Args[1] <> '"literal"') or (p[0].Args[2] <> '  espacios  ') or
       (p[0].Args[3] <> '') then halt(3);
    writeln('session.ini titulo=[',p[0].Title,'] arg1=[',p[0].Args[1],'] arg2=[',p[0].Args[2],']');
  finally
    l.free;
    DeleteFile(path)
  end;
  a:=default(TProfileSpec);
  a.Name:='demo'; a.Enabled:=true; a.Origin:=coUser; a.Tabs:=true;
  SetLength(a.Windows,1);
  a.Windows[0].Name:='main'; a.Windows[0].Layout:='L';
  SetLength(a.Windows[0].Panes,1);
  a.Windows[0].Panes[0].Name:='p';
  a.Windows[0].Panes[0].Title:='"Ejemplo"';
  a.Windows[0].Panes[0].Cmd:='''sleep'' ''5''';
  m:=TMemoryStream.Create;
  try
    WriteProfileSnapshot(m,a); m.Position:=0;
    if not ReadProfileSnapshot(m,b) then halt(2);
    if (b.Windows[0].Panes[0].Title <> a.Windows[0].Panes[0].Title) or
       (b.Windows[0].Panes[0].Cmd <> a.Windows[0].Panes[0].Cmd) then halt(4);
    writeln('perfil antes titulo=[',a.Windows[0].Panes[0].Title,'] cmd=[',a.Windows[0].Panes[0].Cmd,']');
    writeln('perfil tras copia titulo=[',b.Windows[0].Panes[0].Title,'] cmd=[',b.Windows[0].Panes[0].Cmd,']')
  finally m.free end
end.
