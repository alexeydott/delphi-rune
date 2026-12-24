// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ControllerFmxRollback;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
function CheckRejectedCanvas(const ReportPath: string): Boolean;

implementation

uses System.Classes, System.SysUtils, FMX.Forms, FMX.Controls, FMX.Types, FMX.Graphics,
  RuneControllerFmx, RuneEmbeddedFmx, RuneHostController, RuneErrors;

function CheckRejectedCanvas(const ReportPath: string): Boolean;
const
  DemoTree = '{"kind":"form","name":"Root","w":400,"h":150,"children":[]}';
var
  Form: TForm;
  Controller: TRuneHostController;
  Slot: TRuneFmxHost;
  Binding: TRuneFmxBinding;
  Report: TStringList;
  OriginalCount: Integer;
  Failure: string;
  Retried: Boolean;
begin
  Report := TStringList.Create;
  try
    Form := TForm.CreateNew(nil);
    try
      Form.Caption := 'Default FireMonkey canvas rollback probe';
      Slot := TRuneFmxHost.Create(Form);
      Slot.Parent := Form;
      Slot.SetBounds(0, 0, 300, 100);
      Form.Show;
      Application.ProcessMessages;
      Report.Values['canvas'] := Form.Canvas.ClassName;
      Controller := TRuneHostController.Create(Form);
      Controller.LoadTree(DemoTree);
      OriginalCount := Slot.ComponentCount;
      Failure := '';
      try
        Binding := BindRuneFmx(Controller, Slot);
        Binding.Free;
      except
        on E: ERuneError do
          Failure := E.Message;
      end;
      Report.Values['error'] := Failure;
      Report.Values['released'] := BoolToStr(not Controller.Attached, True);
      Report.Values['slot_clean'] := BoolToStr((Slot.Adapter = nil) and (Slot.AttachmentSerial = 0) and (Slot.ComponentCount = OriginalCount), True);
      Retried := False;
      if not Controller.Attached then
      begin
        Controller.Close;
        Controller.LoadTree(DemoTree);
        Retried := Controller.HasTree;
      end;
      Report.Values['same_controller_usable'] := BoolToStr(Retried, True);
      Result := Form.Canvas.ClassNameIs('TCanvasD2D') and (Pos('ConfigureRuneFmxHostCanvas', Failure) > 0) and (Report.Values['released'] = 'True') and (Report.Values['slot_clean'] = 'True')
        and Retried;
    finally
      Form.Free;
    end;
    Report.Values['pass'] := BoolToStr(Result, True);
    Report.SaveToFile(ReportPath, TEncoding.UTF8);
  finally
    Report.Free;
  end;
end;

end.
