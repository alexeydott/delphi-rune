// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHybridVcl;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  System.SysUtils, Vcl.Forms, RuneHybridVclForm in 'RuneHybridVclForm.pas'
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

var
  Form: THybridVclForm;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'delphi-rune | Hybrid VCL';
  Application.CreateForm(THybridVclForm, Form);
{$IFDEF AUTOPILOT}Autopilot.Bridge.Vcl.StartBridge;
  try {$ENDIF}
    Application.Run;
{$IFDEF AUTOPILOT} finally
    Autopilot.Bridge.Vcl.StopBridge
  end; {$ENDIF}

end.