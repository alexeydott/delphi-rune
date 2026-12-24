// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRenderStress;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, Winapi.Windows, Winapi.CommCtrl,
  RuneRenderStressModel in 'RuneRenderStressModel.pas',
  RuneRenderStressFmx in 'RuneRenderStressFmx.pas',
  RuneRenderStressRune in 'RuneRenderStressRune.pas',
  RuneBridge in '..\..\..\delphi\RuneBridge.pas',
  RuneErrors in '..\..\..\delphi\RuneErrors.pas';

function WriteDiagnostic(const Value: string; IsError: Boolean): Boolean;
var
  Slot: DWORD;
  Output: THandle;
  Mode, Written: Cardinal;
  Line: string;
  Bytes: UTF8String;
begin
  if IsError then
    Slot := STD_ERROR_HANDLE
  else
    Slot := STD_OUTPUT_HANDLE;
  Output := GetStdHandle(Slot);
  if (Output = 0) or (Output = INVALID_HANDLE_VALUE) then
  begin
    // A shell may already own a console; do not create one for Explorer.
    if AttachConsole(DWORD(-1)) then
      Output := GetStdHandle(Slot);
  end;
  if (Output = 0) or (Output = INVALID_HANDLE_VALUE) then
    Exit(False);
  Line := Value + sLineBreak;
  if GetConsoleMode(Output, Mode) then
    Result := WriteConsoleW(Output, PChar(Line), Length(Line), Written, nil)
  else
  begin
    Bytes := UTF8String(Line);
    Result := WriteFile(Output, Bytes[1], Length(Bytes), Written, nil);
  end;
end;

function ChooseMode: TStressMode;
const
  ButtonFmx = 1001;
  ButtonRune = 1002;
var
  Config: TTaskDialogConfig;
  Buttons: array [0 .. 1] of TTaskDialogButton;
  Chosen: Integer;
begin
  Result := smChoose;
  Config := Default (TTaskDialogConfig);
  Buttons[0].nButtonID := ButtonFmx;
  Buttons[0].pszButtonText := 'FMX only';
  Buttons[1].nButtonID := ButtonRune;
  Buttons[1].pszButtonText := 'Rune only';
  Config.cbSize := SizeOf(Config);
  Config.dwFlags := TDF_ALLOW_DIALOG_CANCELLATION;
  Config.dwCommonButtons := TDCBF_CANCEL_BUTTON;
  Config.pszWindowTitle := 'Rune Render Stress';
  Config.pszMainInstruction := 'Choose the window renderer';
  Config.pszContent := 'Both modes run the same configurable grid workload.';
  Config.cButtons := Length(Buttons);
  Config.pButtons := @Buttons[0];
  Config.nDefaultButton := ButtonRune;
  Chosen := 0;
  if TaskDialogIndirect(Config, @Chosen, nil, nil) >= 0 then
    case Chosen of
      ButtonFmx:
        Result := smFmx;
      ButtonRune:
        Result := smRune;
    end
  else
    case MessageBoxW(0, 'Yes = FMX only; No = Rune only.', 'Rune Render Stress - select mode', MB_YESNOCANCEL or MB_ICONQUESTION) of
      IDYES:
        Result := smFmx;
      IDNO:
        Result := smRune;
    end;
end;

procedure EnablePerMonitorDpi;
type
  TSetDpiContext = function(Value: DPI_AWARENESS_CONTEXT): BOOL; stdcall;
var
  SetContext: TSetDpiContext;
begin
  SetContext := TSetDpiContext(GetProcAddress(GetModuleHandle('user32.dll'), 'SetProcessDpiAwarenessContext'));
  // Respect an existing manifest or older Windows lacking PMv2.
  if Assigned(SetContext) then
    SetContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
end;

procedure Run;
var
  Options: TStressOptions;
  Args: TArray<string>;
  I: Integer;
begin
  SetLength(Args, ParamCount);
  for I := 1 to ParamCount do
    Args[I - 1] := ParamStr(I);
  Options := TStressOptions.Parse(Args);
  if Options.Help then
  begin
    if not WriteDiagnostic(StressUsage, False) then
      MessageBoxW(0, PChar(StressUsage), 'Rune Render Stress', MB_OK);
    Exit;
  end;
  EnablePerMonitorDpi;
  if Options.Mode = smChoose then
    if Length(Args) = 0 then
      Options.Mode := ChooseMode
    else
      Options.Mode := smRune;
  case Options.Mode of
    smFmx:
      RunStressFmx(Options);
    smRune:
      RunStressRune(Options);
  end;
end;

begin
  try
    Run;
  except
    on E: EArgumentException do
    begin
      if not WriteDiagnostic(E.Message + sLineBreak + StressUsage, True) then
        MessageBoxW(0, PChar(E.Message + sLineBreak + StressUsage), 'Rune Render Stress - error', MB_OK or MB_ICONERROR);
      ExitCode := 2;
    end;
    on E: Exception do
    begin
      if not WriteDiagnostic(E.ClassName + ': ' + E.Message, True) then
        MessageBoxW(0, PChar(E.ClassName + ': ' + E.Message), 'Rune Render Stress - error', MB_OK or MB_ICONERROR);
      ExitCode := 1;
    end;
  end;

end.
