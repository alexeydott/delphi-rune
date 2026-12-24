// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMvvmDebtGuiVcl;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, Vcl.Forms, Autopilot.Bridge.Vcl, RuneMvvmDebtGuiForm;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TRuneMvvmDebtForm, DebtForm);
  Autopilot.Bridge.Vcl.StartBridge;
  try
    Application.Run;
  finally
    Autopilot.Bridge.Vcl.StopBridge;
    FreeAndNil(DebtForm);
  end;

end.
