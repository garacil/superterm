program numeros;
{$mode objfpc}{$H+}
uses SysUtils;
var n: longint; test:string;
begin
 for test in ['99999999999','4294967297','2147483648','4294967296'] do
   writeln(test, ' try=',TryStrToInt(test,n),' valor=',StrToIntDef(test,-2));
end.
