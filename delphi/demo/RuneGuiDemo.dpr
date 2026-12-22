program RuneGuiDemo;

{$APPTYPE GUI}

{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.IOUtils, Winapi.Windows, FMX.Forms, FMX.Platform.Win,
  RuneDemoRenderMode in 'RuneDemoRenderMode.pas',
  RuneAtlasPresenter in 'RuneAtlasPresenter.pas',
  RuneAtlasDocument in 'RuneAtlasDocument.pas',
  RuneAtlasView in 'RuneAtlasView.pas' {AtlasForm},
  RuneControlsView in 'RuneControlsView.pas' {ControlsPage: TFrame},
  RuneControlsGallery in 'RuneControlsGallery.pas',
  RuneBridge in '..\RuneBridge.pas',
  FmxToRuneJson in '..\FmxToRuneJson.pas',
  RuneEventDispatch in '..\RuneEventDispatch.pas',
  RuneErrors in '..\RuneErrors.pas',
  RuneIdentity in '..\RuneIdentity.pas';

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
  if (SetWindowLongPtr(AppWindow, GWL_EXSTYLE,
    (ExStyle and not LONG_PTR(WS_EX_APPWINDOW)) or WS_EX_TOOLWINDOW) = 0) and
    (GetLastError <> ERROR_SUCCESS) then
    RaiseLastOSError;
end;

procedure RunDemo;
var
  Atlas: TAtlasPresenter;
begin
  try ConfigureRuneRenderer(ReadRuneRenderer)
  except on E:EArgumentException do begin ExitCode:=2; Exit end end;
  Application.Initialize;
  HideFmxTaskbarWindow;
  Atlas := TAtlasPresenter.Create(TPath.Combine(ExtractFilePath(ParamStr(0)), 'atlas-samples'));
  try
    Atlas.Run;
  finally
    Atlas.Free;
  end;
end;

begin
  try
    RunDemo;
  except
    on E: Exception do
    begin
      MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message),
        'Rune FMX - error', MB_OK or MB_ICONERROR);
      ExitCode := 1;
    end;
  end;
end.

