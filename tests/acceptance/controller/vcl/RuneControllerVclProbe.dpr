// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerVclProbe;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, Vcl.Forms, Autopilot.Bridge.Vcl, ControllerVclFixture;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  FixtureApp := TAppObserver.Create;
  Application.OnMessage := FixtureApp.Message;
  Application.OnIdle := FixtureApp.Idle;
  Application.OnException := FixtureApp.Error;
  try
    Application.CreateForm(TControllerVclForm, AForm);
    BForm := TControllerVclForm.Create(nil);
    try
      AForm.Show;
      BForm.Show;
      Autopilot.Bridge.Vcl.StartBridge;
      try
        Application.Run
      finally
        Autopilot.Bridge.Vcl.StopBridge
      end
    finally
      FreeAndNil(BForm);
      FreeAndNil(AForm)
    end
  finally
    Application.OnMessage := nil;
    Application.OnIdle := nil;
    Application.OnException := nil;
    FreeAndNil(FixtureApp)
  end

end.