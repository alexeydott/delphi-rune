// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMvvmGuiVcl;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, Vcl.Forms, Autopilot.Bridge.Vcl, RuneMvvmGuiForm;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TRuneMvvmGuiForm, ProbeForm);
  Autopilot.Bridge.Vcl.StartBridge;
  try
    Application.Run;
  finally
    Autopilot.Bridge.Vcl.StopBridge;
    FreeAndNil(ProbeForm);
  end;

end.
