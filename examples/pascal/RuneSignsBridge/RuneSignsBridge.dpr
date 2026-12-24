// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneSignsBridge;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses System.SysUtils, Winapi.Windows, RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas', RuneSignWindow in 'RuneSignWindow.pas',
  RuneSignCatalog in '..\shared\RuneSignCatalog.pas', RuneBridge in '..\..\..\delphi\RuneBridge.pas';

var
  Window: TRuneSignWindow;

begin
  try
    try
      ConfigureRuneRenderer(ReadRuneRenderer)
    except
      on E: EArgumentException do
      begin
        ExitCode := 2;
        Exit
      end
    end;
    // Opt in to the bridge passive frame observer; no benchmark load or synthetic paint.
    Winapi.Windows.SetEnvironmentVariableW('RUNE_COMPARE_INTERACTIVE', 'metrics');
    Window := TRuneSignWindow.Create(DefaultSignAssetDir);
    try
      Window.Run
    finally
      Window.Free
    end;
  except
    on E: Exception do
    begin
      MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Road Signs - Rune Bridge', MB_ICONERROR);
      ExitCode := 1
    end
  end

end.
