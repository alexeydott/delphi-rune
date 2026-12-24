// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneAnimationBridge;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses System.SysUtils, Winapi.Windows, RuneAnimationBridgeRunner;

procedure Report(const Msg: string);
var
  H: THandle;
  Written: DWORD;
  Text: UTF8String;
begin
  OutputDebugString(PChar(Msg));
  Text := UTF8Encode(Msg + sLineBreak);
  H := GetStdHandle(STD_ERROR_HANDLE);
  if (H <> 0) and (H <> INVALID_HANDLE_VALUE) and (Length(Text) > 0) then
    WriteFile(H, Text[1], Length(Text), Written, nil)
  else if ParamCount = 0 then
    MessageBox(0, PChar(Msg), 'Rune Animation - Bridge', MB_OK or MB_ICONERROR);
end;

begin
  try
    RunAnimationBridge
  except
    on E: Exception do
    begin
      Report(E.ClassName + ': ' + E.Message);
      ExitCode := 1
    end
  end

end.