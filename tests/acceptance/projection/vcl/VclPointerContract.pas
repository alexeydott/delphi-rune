// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclPointerContract;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON;

procedure AuditVclPointerContract(Results: TJSONObject);

implementation

uses
  System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls,
  RuneErrors, RuneProjection, RuneHostController, VclToRuneJson, VclUnmappedInput;

type
  TControlAccess = class(TControl);

  TCounter = class
    Calls: Integer;
    procedure Count(Sender: TObject);
  end;

procedure TCounter.Count(Sender: TObject);
begin
  Inc(Calls);
end;

procedure CheckMode(Mode: TRuneProjectionMode; Results: TJSONObject);
var
  Form: TForm;
  Panel, Other: TPanel;
  Caption: TLabel;
  Edit: TEdit;
  Button: TButton;
  CheckBox: TCheckBox;
  Counter: TCounter;
  Projection: TVclRuneProjection;
  Event: TRuneHostEvent;
  Prefix: string;
  Base: Integer;

  procedure RecordCheck(const Name: string; Passed: Boolean);
  begin
    Results.AddPair(Prefix + Name, TJSONBool.Create(Passed));
  end;

// Control order and parent identity are part of the structured diagnostic.
  function SourcePath(C: TControl): string;
  var
    Parent: TWinControl;
    I: Integer;
  begin
    if C = Form then
      Exit('root');
    Parent := C.Parent;
    for I := 0 to Parent.ControlCount - 1 do
      if Parent.Controls[I] = C then
        Exit(SourcePath(Parent) + '/' + IntToStr(I));
    raise Exception.Create('Invalid fixture tree');
  end;

  procedure Unmapped(C: TControl; const PropertyName: string);
  var
    A: TControlAccess;
    Previous: TNotifyEvent;
    P: TVclRuneProjection;
    D: TRuneProjectionDiagnostic;
    Rejected, Exact: Boolean;
  begin
    A := TControlAccess(C);
    if PropertyName = 'OnClick' then
    begin
      Previous := A.OnClick;
      A.OnClick := Counter.Count;
    end
    else
    begin
      Previous := A.OnDblClick;
      A.OnDblClick := Counter.Count;
    end;
    try
      P := TVclRuneProjection.CreateProjection(Form, '', Mode);
      try
        Exact := False;
        if P.DiagnosticCount = 1 then
        begin
          D := P.Diagnostics[0];
          Exact := (D.Code = 'unsupported-behavior') and (D.SourceClass = C.ClassName) and (D.Path = SourcePath(C)) and (D.PropertyName = PropertyName);
        end;
        Rejected := False;
        try
          P.ToJson
        except
          on ERuneSerializationError do
            Rejected := True
        end;
        RecordCheck(C.ClassName + '.' + PropertyName + ' exact diagnostic', Exact and Rejected);
      finally
        P.Free;
      end;
    finally
      if PropertyName = 'OnClick' then
        A.OnClick := Previous
      else
        A.OnDblClick := Previous;
    end;
  end;

  function Route(const Id, Kind, Payload: string): TRuneProjectionDecision;
  begin
    Event.ControlId := Id;
    Event.Kind := Kind;
    Event.Payload := Payload;
    Result := Projection.DispatchHostEvent(Event);
  end;

begin
  if Mode = rpmFixed then
    Prefix := 'fixed pointer: '
  else
    Prefix := 'responsive pointer: ';
  Counter := TCounter.Create;
  try
    Form := TForm.CreateNew(nil);
    try
      Form.Name := 'Document';
      Form.AutoScroll := False;
      Form.ClientWidth := 440;
      Form.ClientHeight := 200;
      Panel := TPanel.Create(Form);
      Panel.Name := 'Body';
      Panel.Parent := Form;
      Panel.SetBounds(0, 0, 275, 170);
      Panel.ShowCaption := False;
      Panel.BevelOuter := bvNone;
      Other := TPanel.Create(Form);
      Other.Name := 'Other';
      Other.Parent := Form;
      Other.SetBounds(282, 0, 145, 170);
      Other.ShowCaption := False;
      Other.BevelOuter := bvNone;
      Caption := TLabel.Create(Form);
      Caption.Name := 'Status';
      Caption.Parent := Panel;
      Caption.AutoSize := False;
      Caption.SetBounds(12, 12, 215, 25);
      Edit := TEdit.Create(Form);
      Edit.Name := 'Draft';
      Edit.Parent := Panel;
      Edit.AutoSize := False;
      Edit.SetBounds(12, 45, 205, 25);
      Edit.Text := 'initial';
      Edit.OnChange := Counter.Count;
      Button := TButton.Create(Form);
      Button.Name := 'Apply';
      Button.Parent := Panel;
      Button.SetBounds(12, 80, 85, 30);
      Button.OnClick := Counter.Count;
      CheckBox := TCheckBox.Create(Form);
      CheckBox.Name := 'Keep';
      CheckBox.Parent := Panel;
      CheckBox.SetBounds(110, 80, 110, 30);
      CheckBox.OnClick := Counter.Count;
      PrepareVclProjectionLayout(Form);
      AuditUnmappedVclInput(Results, Form, [Form, Panel, Caption, Edit, Button, CheckBox], Mode);
      Base := Counter.Calls;
      Unmapped(Form, 'OnClick');
      Unmapped(Panel, 'OnClick');
      Unmapped(Caption, 'OnClick');
      Unmapped(Edit, 'OnClick');
      Unmapped(Form, 'OnDblClick');
      Unmapped(Panel, 'OnDblClick');
      Unmapped(Caption, 'OnDblClick');
      Unmapped(Edit, 'OnDblClick');
      // These two stock classes do not publish OnDblClick in DFM, but code can assign it.
      Unmapped(Button, 'OnDblClick');
      Unmapped(CheckBox, 'OnDblClick');
      RecordCheck('preflight never called a handler', Counter.Calls = Base);

      Projection := TVclRuneProjection.CreateProjection(Form, '', Mode);
      try
        RecordCheck('representable commands remain publishable', Projection.DiagnosticCount = 0);
        RecordCheck('button invokes OnClick once', (Route('Apply', 'press', '{}') = rpdHandled) and (Counter.Calls = Base + 1));
        RecordCheck('changed checkbox invokes OnClick once', (Route('Keep', 'change', '{"checked":true}') = rpdHandled) and CheckBox.Checked and (Counter.Calls = Base + 2));
        RecordCheck('same checkbox value is not a second click', (Route('Keep', 'change', '{"checked":true}') = rpdHandled) and (Counter.Calls = Base + 2));
        Edit.OnClick := Counter.Count;
        RecordCheck('late edit click rejects change without mutating text', (Route('Draft', 'change', '{"text":"blocked"}') = rpdRejected) and (Edit.Text = 'initial') and (Counter.Calls = Base + 2));
        Edit.OnClick := nil;
        RecordCheck('ordinary edit change remains usable', (Route('Draft', 'change', '{"text":"accepted"}') = rpdHandled) and (Edit.Text = 'accepted') and (Counter.Calls = Base + 3));
        Panel.OnDblClick := Counter.Count;
        RecordCheck('late parent double-click rejects descendant press', (Route('Apply', 'press', '{}') = rpdRejected) and (Counter.Calls = Base + 3));
        Panel.OnDblClick := nil;
        Form.OnClick := Counter.Count;
        RecordCheck('late form click rejects descendant press', (Route('Apply', 'press', '{}') = rpdRejected) and (Counter.Calls = Base + 3));
        Form.OnClick := nil;
        Other.OnClick := Counter.Count;
        Button.Parent := Other;
        RecordCheck('reparented command with unsupported ancestor rejected', (Route('Apply', 'press', '{}') = rpdRejected) and (Counter.Calls = Base + 3));
        Other.OnClick := nil;
        RecordCheck('removing late handler does not revive stale parent mapping', (Route('Apply', 'press', '{}') = rpdRejected) and (Counter.Calls = Base + 3));
      finally
        Projection.Free;
      end;
    finally
      Form.Free;
    end;
  finally
    Counter.Free;
  end;
end;

procedure AuditVclPointerContract(Results: TJSONObject);
begin
  CheckMode(rpmFixed, Results);
  CheckMode(rpmResponsive, Results);
end;

end.
