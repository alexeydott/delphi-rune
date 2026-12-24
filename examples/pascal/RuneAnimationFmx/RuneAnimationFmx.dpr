// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{$IFNDEF RUNE_FMX_SKIA}
program RuneAnimationFmx;
{$ENDIF}
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, Winapi.Windows,
{$IFDEF RUNE_FMX_SKIA}System.Skia, FMX.Skia, FMX.Skia.Canvas.GL, {$ENDIF}
  FMX.Forms, RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas',
  RuneDemoFmxRenderer in '..\shared\RuneDemoFmxRenderer.pas', RuneAnimationFmxTrace in 'RuneAnimationFmxTrace.pas',
  RuneAnimationFmxScene in 'RuneAnimationFmxScene.pas';

function ReadDecimal(const Switch, Value: string): Integer;
var
  C: Char;
begin
  if Value <> '' then
  begin
    for C in Value do
      if not CharInSet(C, ['0' .. '9']) then
        raise EArgumentException.Create(Switch + ' requires an unsigned decimal integer');
    if TryStrToInt(Value, Result) then
      Exit;
  end;
  raise EArgumentException.Create(Switch + ' requires an unsigned decimal integer');
end;

procedure Run(var ErrorText: string);
type
  TDpi = function(Value: DPI_AWARENESS_CONTEXT): BOOL; stdcall;
var
  Grid, Count, I: Integer;
  K, Path: string;
  Renderer: TDemoRenderer;
  Load, GridSeen, CountSeen, TraceSeen: Boolean;
  Size: TAnimationFmxSize;
  SetDpi: TDpi;
  Trace: TAnimTrace;
  Form: TAnimationFmxForm;
  ErrorTick: Int64;
begin
  ErrorTick := 0;
  Renderer := drDefault;
  Grid := TAnimationFmxSize.DefaultGrid;
  Count := 0;
  Load := False;
  GridSeen := False;
  CountSeen := False;
  TraceSeen := False;
  Path := '';
  I := 1;
  while I <= ParamCount do
  begin
    K := ParamStr(I);
    if TryRendererSwitch(K, Renderer) then
    begin
    end
    else if SameText(K, '--grid') then
    begin
      Inc(I);
      if GridSeen or (I > ParamCount) then
        raise EArgumentException.Create('--grid requires one side length');
      Grid := ReadDecimal(K, ParamStr(I));
      GridSeen := True;
    end
    else if SameText(K, '--count') then
    begin
      Inc(I);
      if CountSeen or (I > ParamCount) then
        raise EArgumentException.Create('--count requires one active count');
      Count := ReadDecimal(K, ParamStr(I));
      CountSeen := True;
    end
    else if SameText(K, '--load') then
    begin
      if Load then
        raise EArgumentException.Create('Duplicate --load');
      Load := True
    end
    else if SameText(K, '--trace') then
    begin
      Inc(I);
      if TraceSeen or (I > ParamCount) or (ParamStr(I) = '') then
        raise EArgumentException.Create('--trace requires one new absolute filename');
      TraceSeen := True;
      Path := ParamStr(I)
    end
    else
      raise EArgumentException.Create('Unknown switch: ' + K);
    Inc(I);
  end;
  Size := TAnimationFmxSize.Checked(Grid, Count, not CountSeen);
  if Renderer = drDefault then
    Renderer := drAuto;
  Trace := TAnimTrace.Create(Path, RendererName(Renderer), Size);
  try
    try
      SetDpi := TDpi(GetProcAddress(GetModuleHandle('user32.dll'), 'SetProcessDpiAwarenessContext'));
      if Assigned(SetDpi) then
        SetDpi(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
{$IFDEF RUNE_FMX_SKIA}
      if TSkVersion.ToString <> '7.3.0' then
        raise EInvalidOpException.Create('FMX Skia requires Skia4Delphi 7.3.0');
      GlobalUseSkia := True;
      GlobalUseSkiaGLSwapInterval := 0;
      GlobalUseSkiaRasterWhenAvailable := Renderer = drCpu;
{$ELSE}
      ConfigureFmxRenderer(Renderer);
{$ENDIF}
      Application.Initialize;
      Form := TAnimationFmxForm.CreateStand(Trace, Load);
      try
        Application.MainForm := Form;
        Form.Show;
        Application.Run
      finally
        if Form.FirstError <> '' then
        begin
          ErrorText := Form.FirstError;
          ErrorTick := Form.FirstErrorTick
        end;
        Form.Free
      end;
    except
      on E: Exception do
      begin
        if ErrorText = '' then
        begin
          ErrorText := E.ClassName + ': ' + E.Message;
          ErrorTick := AnimTick
        end;
      end
    end;
    if ErrorText <> '' then
      Trace.Add(arError, ErrorTick, 0, 0, 0, ErrorText);
  finally
    try
      Trace.Flush
    finally
      Trace.Free
    end
  end;
end;

procedure Diagnostic(const M: string);
var
  H: THandle;
  B: UTF8String;
  W: DWORD;
begin
  OutputDebugStringW(PWideChar(M));
  H := GetStdHandle(STD_ERROR_HANDLE);
  B := UTF8String(M + sLineBreak);
  if (H <> 0) and (H <> INVALID_HANDLE_VALUE) then
    if WriteFile(H, B[1], Length(B), W, nil) and (W = DWORD(Length(B))) then
      Exit;
  // Explorer double-click has neither an attached console nor command-line switches.
  // Never block a CLI/automated failure on a modal acknowledgement.
  if ParamCount = 0 then
    MessageBoxW(0, PWideChar(M), 'Rune Animation - FMX', MB_OK or MB_ICONERROR)
end;

var
  ErrorText: string;

begin
  try
    Run(ErrorText)
  except
    on E: Exception do
    begin
      if ErrorText = '' then
        ErrorText := E.ClassName + ': ' + E.Message
      else
        ErrorText := ErrorText + sLineBreak + 'Additional error: ' + E.ClassName + ': ' + E.Message;
    end
  end;
  if ErrorText <> '' then
  begin
    ExitCode := 1;
    Diagnostic(ErrorText)
  end;

end.
