// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableHeaderModelTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneHeaderModelFixtureTests;
var Report:TStringList;N,I:Integer;
begin
  Report:=TStringList.Create;
  try
    try
      N:=RunRuneHeaderModelFixtureTests(Report);
      for I:=0 to Report.Count-1 do Writeln(Report[I]);
      if (N<>75) or (Report.Count<>75) then raise Exception.Create('unexpected model selftest count');
      Writeln('PASS total ',N)
    except on E:Exception do begin Writeln('FAIL ',E.ClassName,': ',E.Message);ExitCode:=1 end end
  finally Report.Free end
end.
