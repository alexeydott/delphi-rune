// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RunePosixPathProbe;
{$mode delphiunicode}

uses cthreads, {$IFDEF TEST_WIDE_MANAGER}cwstring, {$ENDIF} SysUtils, RuneBridge, RuneWireUtf8;

var
  Expected: UnicodeString;

begin
  try
    if (ParamCount <> 2) or not TryRuneUtf8Path(RawByteString(PAnsiChar(System.argv[2])), Expected) then
      raise Exception.Create('Invalid probe arguments');
    if ParamStr(1) = 'direct' then
      LoadBridgeLib(Expected)
    else
      LoadBridgeLib;
    if RuneBridgeLoadedPath <> Expected then
      raise Exception.Create('Wrong library selected');
    Writeln('OK: exact module');
  except
    on E: Exception do
    begin
      Writeln(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
