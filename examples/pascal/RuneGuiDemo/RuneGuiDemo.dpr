// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneGuiDemo;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.Classes, System.IOUtils, Winapi.Windows, FMX.Forms, FMX.Platform.Win,
  RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas',
  RuneAtlasPresenter in 'RuneAtlasPresenter.pas',
  RuneAtlasDocument in 'RuneAtlasDocument.pas',
  RuneAtlasView in 'RuneAtlasView.pas' {AtlasForm} ,
  RuneControlsView in 'RuneControlsView.pas' {ControlsPage: TFrame} ,
  RuneControlsGallery in 'RuneControlsGallery.pas',
  RuneBridge in '..\..\..\delphi\RuneBridge.pas',
  FmxToRuneJson in '..\..\..\delphi\FmxToRuneJson.pas',
  RuneEventDispatch in '..\..\..\delphi\RuneEventDispatch.pas',
  RuneErrors in '..\..\..\delphi\RuneErrors.pas',
  RuneIdentity in '..\..\..\delphi\RuneIdentity.pas';

var
  SelfTesting: Boolean;

procedure ReportSelftestError(const MessageText: string);
var
  H: THandle;
  B: TBytes;
  Count: DWORD;
begin
  H := GetStdHandle(STD_ERROR_HANDLE);
  B := TEncoding.UTF8.GetBytes(MessageText + sLineBreak);
  if (H <> 0) and (H <> INVALID_HANDLE_VALUE) and (Length(B) > 0) then
    WriteFile(H, B[0], Length(B), Count, nil);
  OutputDebugStringW(PWideChar(MessageText));
end;

procedure HideFmxTaskbarWindow;
var
  AppWindow: HWND;
  ExStyle: LONG_PTR;
begin
  // The FMX form is only the layout source. Its zero-sized application
  // window must stay available to FMX, but Rune is the only taskbar window.
  AppWindow := FMX.Platform.Win.ApplicationHWND;
  if AppWindow = 0 then
    Exit;
  ShowWindow(AppWindow, SW_HIDE);
  ExStyle := GetWindowLongPtr(AppWindow, GWL_EXSTYLE);
  SetLastError(ERROR_SUCCESS);
  if (SetWindowLongPtr(AppWindow, GWL_EXSTYLE, (ExStyle and not LONG_PTR(WS_EX_APPWINDOW)) or WS_EX_TOOLWINDOW) = 0) and (GetLastError <> ERROR_SUCCESS) then
    RaiseLastOSError;
end;

procedure RunDemo;
var
  Atlas: TAtlasPresenter;
  Trace: THandleStream;
  TracePath, Arg: string;
  Mode: TDemoRenderer;
  H: THandle;
  I: Integer;
begin
  Mode := drDefault;
  TracePath := '';
  I := 1;
  try
    while I <= ParamCount do
    begin
      Arg := ParamStr(I);
      if SameText(Arg, '--selftest') then
      begin
        if SelfTesting then
          raise EArgumentException.Create('Duplicate selftest switch');
        SelfTesting := True;
      end
      else if SameText(Arg, '--trace') then
      begin
        Inc(I);
        if (TracePath <> '') or (I > ParamCount) then
          raise EArgumentException.Create('Expected a new absolute trace filename');
        TracePath := ParamStr(I);
        if (TracePath = '') or not TPath.IsPathRooted(TracePath) or (ExpandFileName(TracePath) <> TracePath) then
          raise EArgumentException.Create('Trace must be an absolute filename');
      end
      else if not TryRendererSwitch(Arg, Mode) then
        raise EArgumentException.Create('Unknown switch: ' + Arg);
      Inc(I);
    end;
    if SelfTesting and (TracePath <> '') then
      raise EArgumentException.Create('Selftest does not create trace files');
    { Native video surfaces require the GPU compositor. Select Auto only for
      this application, never overwrite a caller's explicit environment policy.
      A command-line switch has priority. The core library default is unchanged. }
    if Mode <> drDefault then
      ConfigureRuneRenderer(Mode)
    else if System.SysUtils.GetEnvironmentVariable('RUNE_CPU_FIRST') = '' then
      ConfigureRuneRenderer(drAuto);
  except
    on E: EArgumentException do
    begin
      ExitCode := 2;
      Exit
    end
  end;
  Application.Initialize;
  HideFmxTaskbarWindow;
  H := INVALID_HANDLE_VALUE;
  Trace := nil;
  try
    if TracePath <> '' then
    begin
      H := CreateFileW(PWideChar(TracePath), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
      if H = INVALID_HANDLE_VALUE then
      begin
        ExitCode := 2;
        Exit
      end;
      Trace := THandleStream.Create(H);
    end;
    Atlas := TAtlasPresenter.Create(TPath.Combine(ExtractFilePath(ParamStr(0)), 'atlas-samples'), Trace);
    try
      if SelfTesting then
        Atlas.VerifyWorksheets
      else
        Atlas.Run;
    finally
      Atlas.Free
    end;
  finally
    Trace.Free;
    if H <> INVALID_HANDLE_VALUE then
      CloseHandle(H);
  end;
end;

begin
  try
    RunDemo;
  except
    on E: Exception do
    begin
      if SelfTesting then
        ReportSelftestError(E.ClassName + ': ' + E.Message)
      else
        MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Rune FMX - error', MB_OK or MB_ICONERROR);
      ExitCode := 1;
    end;
  end;

end.
