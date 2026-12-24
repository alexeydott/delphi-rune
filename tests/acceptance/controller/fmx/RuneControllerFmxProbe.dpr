// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerFmxProbe;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, FMX.Forms, RuneEmbeddedFmx, Autopilot.Bridge.Fmx, ControllerFmxFixture, ControllerFmxRollback;

begin
  if (ParamCount = 2) and (ParamStr(1) = '--probe-rejected-canvas') then
  begin
    Application.Initialize;
    if not CheckRejectedCanvas(ParamStr(2)) then
      ExitCode := 3;
    Exit;
  end;
  ConfigureRuneFmxHostCanvas;
  Application.Initialize;
  FixtureApp := TAppObserver.Create;
  Application.OnIdle := FixtureApp.Idle;
  Application.OnException := FixtureApp.Error;
  try
    AForm := TControllerFmxForm.Build('Alpha', True);
    BForm := TControllerFmxForm.Build('Beta', False);
    try
      Application.MainForm := AForm;
      AForm.Show;
      BForm.Show;
      StartBridge;
      try
        Application.Run
      finally
        StopBridge
      end;
    finally
      FreeAndNil(BForm);
      FreeAndNil(AForm)
    end;
  finally
    Application.OnIdle := nil;
    Application.OnException := nil;
    FreeAndNil(FixtureApp);
  end;

end.
