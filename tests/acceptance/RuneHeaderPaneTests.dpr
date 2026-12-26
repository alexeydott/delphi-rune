// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHeaderPaneTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneTableHeaderCompanion;
var N:Integer;
begin
  try
    N:=RunRuneHeaderCompanionPaneSelfTests;
    if N<>24 then raise Exception.Create('unexpected pane selftest count');
    Writeln('PASS pane pure ',N);
    N:=RunRuneHeaderCompanionEditDecoderSelfTests;
    if N<>17 then raise Exception.Create('unexpected edit decoder selftest count');
    Writeln('PASS existing edit decoder ',N)
  except on E:Exception do begin Writeln('FAIL ',E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
