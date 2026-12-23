// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneAutopilotDemo;

{$APPTYPE GUI}
{$IFNDEF AUTOPILOT}
{$MESSAGE FATAL 'Instrumented test only. Use RuneGuiDemo.dpr for production.'}
{$ENDIF}

{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.IOUtils, FMX.Forms,
  Autopilot.Bridge.Fmx,
  RuneAtlasPresenter, RuneQAShellDrop in 'features\RuneQAShellDrop.pas',
  RuneAutopilotHost in 'RuneAutopilotHost.pas';

procedure Run;
var
  Atlas: TAtlasPresenter;
  Harness: TRuneAutopilotHost;
begin
  if (ParamCount <> 2) or (ParamStr(1) <> '--atlas') or (ParamStr(2) = '') then
    raise EArgumentException.Create('Expected --atlas <sample-directory>.');
  Application.Initialize;
  Atlas := TAtlasPresenter.Create(ExpandFileName(ParamStr(2)));
  try
    Harness := TRuneAutopilotHost.Create(nil);
    try
      StartBridge;
      try
        Atlas.Run;
      finally
        StopBridge;
      end;
    finally
      Harness.Free;
    end;
  finally
    Atlas.Free;
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      ExitCode := 1;
      TFile.WriteAllText('atlas-fixture.error.txt', E.ClassName + ': ' + E.Message, TEncoding.UTF8);
    end;
  end;
end.

