// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclActionUpdate;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON;

procedure AuditVclActionUpdate(Results: TJSONObject);

implementation

uses
  System.Classes, System.SysUtils, System.Actions, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ActnList,
  RuneProjection, RuneErrors, RuneHostController, VclToRuneJson;

type
  TControlAccess = class(TControl);

  TCounter = class
    Edit: TEdit;
    A: TAction;
    Updates, Executes, Clicks, Fallbacks: Integer;
    LastSender: TObject;
    procedure Update(Sender: TObject);
    procedure RoutedUpdate(Action: TBasicAction; var Handled: Boolean);
    procedure Execute(Sender: TObject);
    procedure Click(Sender: TObject);
    procedure Fallback(Sender: TObject; const Event: TRuneHostEvent);
  end;

procedure TCounter.Update(Sender: TObject);
begin
  Inc(Updates);
  LastSender := Sender;
  A.Enabled := Edit.Text <> 'BLOCK'
end;

procedure TCounter.RoutedUpdate(Action: TBasicAction; var Handled: Boolean);
begin
  if Action = A then
  begin
    Update(Action);
    Handled := True
  end
end;

procedure TCounter.Execute(Sender: TObject);
begin
  Inc(Executes);
  LastSender := Sender
end;

procedure TCounter.Click(Sender: TObject);
begin
  Inc(Clicks)
end;

procedure TCounter.Fallback(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(Fallbacks)
end;

procedure CheckMode(Mode: TRuneProjectionMode; Results: TJSONObject);
var
  F, Prior: TForm;
  B, PriorButton: TButton;
  Counter, PriorCounter: TCounter;
  List, UnrelatedList: TActionList;
  A, Unused: TAction;
  Outside: TComponent;
  Host: TRuneHostController;
  P: TVclRuneProjection;
  Event: TRuneHostEvent;
  PrevAppUpdate: TActionEvent;
  Prefix, ErrorMessage: string;
  Before, Executed: Integer;
  procedure RecordCheck(const Name: string; OK: Boolean);
  begin
    Results.AddPair(Prefix + Name, TJSONBool.Create(OK))
  end;
  procedure Build(const Name: string; Count: TCounter; out Form: TForm; out Button: TButton);
  begin
    Form := TForm.CreateNew(nil);
    Form.Name := Name;
    Form.ClientWidth := 260;
    Form.ClientHeight := 160;
    Form.AutoScroll := False;
    Count.Edit := TEdit.Create(Form);
    Count.Edit.Parent := Form;
    Count.Edit.Name := 'Code';
    Count.Edit.AutoSize := False;
    Count.Edit.SetBounds(10, 12, 230, 30);
    Count.Edit.Text := 'READY';
    Button := TButton.Create(Form);
    Button.Parent := Form;
    Button.Name := 'Commit';
    Button.Caption := 'Commit';
    Button.OnClick := Count.Click;
    Button.SetBounds(10, 60, 90, 35);
    PrepareVclProjectionLayout(Form)
  end;
  procedure Accept(const Name: string);
  var
    Snap: TVclRuneProjection;
  begin
    Snap := TVclRuneProjection.CreateProjection(F, '', Mode);
    try
      RecordCheck(Name, Snap.DiagnosticCount = 0)
    finally
      Snap.Free
    end
  end;
  procedure Refuse(const Name, Prop: string);
  var
    Snap: TVclRuneProjection;
    D: TRuneProjectionDiagnostic;
    Exact, Denied: Boolean;
    S: string;
    Count: Integer;
  begin
    Count := Counter.Updates;
    Snap := TVclRuneProjection.CreateProjection(F, '', Mode);
    try
      Exact := False;
      Denied := False;
      S := '';
      if Snap.DiagnosticCount = 1 then
      begin
        D := Snap.Diagnostics[0];
        Exact := (D.Code = 'unsupported-behavior') and (D.SourceClass = B.ClassName) and (D.PropertyName = Prop) and (D.Path = 'root/1')
      end;
      try
        Snap.ToJson
      except
        on X: ERuneSerializationError do
        begin
          Denied := True;
          S := X.Message
        end
      end;
      RecordCheck(Name, Exact and Denied and (Pos(B.Name, S) > 0) and (Pos(Prop, S) > 0));
      RecordCheck(Name + ' preflight is read-only', Counter.Updates = Count)
    finally
      Snap.Free
    end
  end;
  procedure NativeUpdate(const Name: string);
  var
    Start, Exec: Integer;
    Blocked, Allowed: Boolean;
  begin
    Start := Counter.Updates;
    Exec := Counter.Executes;
    Counter.Edit.Text := 'BLOCK';
    TControlAccess(B).InitiateAction;
    Blocked := not A.Enabled and not B.Enabled and (Counter.LastSender = A) and (Counter.Updates = Start + 1);
    Counter.Edit.Text := 'BLOCKX';
    TControlAccess(B).InitiateAction;
    Allowed := A.Enabled and B.Enabled and (Counter.LastSender = A) and (Counter.Updates = Start + 2);
    B.Click;
    RecordCheck(Name, Blocked and Allowed and (Counter.Executes = Exec + 1) and (Counter.LastSender = A))
  end;
  procedure Press;
  begin
    Host.Press('Commit');
    Host.CheckCallbackError
  end;

begin
  if Mode = rpmFixed then
    Prefix := 'fixed update: '
  else
    Prefix := 'responsive update: ';
  F := nil;
  Prior := nil;
  Host := nil;
  Counter := TCounter.Create;
  PriorCounter := TCounter.Create;
  Outside := TComponent.Create(nil);
  PrevAppUpdate := Application.OnActionUpdate;
  try
    Build('ActionUpdateForm', Counter, F, B);
    Build('PreviousUpdateForm', PriorCounter, Prior, PriorButton);
    // Unused OnUpdate actions and action lists, even with application-wide action callback, have no mapped client.
    UnrelatedList := TActionList.Create(F);
    UnrelatedList.OnUpdate := Counter.RoutedUpdate;
    Unused := TAction.Create(F);
    Unused.ActionList := UnrelatedList;
    Unused.OnUpdate := Counter.Update;
    Application.OnActionUpdate := Counter.RoutedUpdate;
    Accept('unlinked action and list/application callbacks on ordinary control accepted');
    Application.OnActionUpdate := nil;
    List := TActionList.Create(Outside);
    List.Name := 'ExternalActions';
    A := TAction.Create(Outside);
    A.Name := 'SealAction';
    A.ActionList := List;
    A.Caption := 'Commit';
    A.OnExecute := Counter.Execute;
    Counter.A := A;
    B.OnClick := nil;
    B.Action := A;
    Accept('mapped ordinary action without update accepted');
    Host := TRuneHostController.Create(nil);
    Host.OnControlEvent := Counter.Fallback;
    LoadVclForm(Host, F, '', Mode);
    Executed := Counter.Executes;
    Press;
    RecordCheck('ordinary action executes once with original sender', (Counter.Executes = Executed + 1) and (Counter.LastSender = A) and (Counter.Updates = 0));

    A.OnUpdate := Counter.Update;
    NativeUpdate('native own update disables and re-enables button then executes');
    Refuse('mapped own update refused', 'Action.OnUpdate');
    A.OnUpdate := nil;
    List.OnUpdate := Counter.RoutedUpdate;
    NativeUpdate('native external list update disables and re-enables button then executes');
    Refuse('mapped external list update refused', 'Action.ActionList.OnUpdate');
    List.OnUpdate := nil;
    Application.OnActionUpdate := Counter.RoutedUpdate;
    NativeUpdate('native application update disables and re-enables button then executes');
    Refuse('mapped application update refused', 'Application.OnActionUpdate');
    Application.OnActionUpdate := nil;

    LoadVclForm(Host, Prior, '', Mode);
    Press;
    A.OnUpdate := Counter.Update;
    ErrorMessage := '';
    Before := Counter.Updates;
    Executed := Counter.Executes;
    try
      LoadVclForm(Host, F, '', Mode)
    except
      on X: ERuneSerializationError do
        ErrorMessage := X.Message
    end;
    Press;
    RecordCheck('rejected replacement preserves previous document receiver', (Pos('Action.OnUpdate', ErrorMessage) > 0) and (PriorCounter.Clicks = 2) and (Counter.Updates = Before) and
      (Counter.Executes = Executed) and (Counter.Fallbacks = 0));
    A.OnUpdate := nil;
    LoadVclForm(Host, F, '', Mode);
    P := TVclRuneProjection.CreateProjection(F, '', Mode);
    try
      A.OnUpdate := Counter.Update;
      Event.ControlId := 'Commit';
      Event.Kind := 'press';
      Event.Payload := '{}';
      Before := Counter.Updates;
      Executed := Counter.Executes;
      RecordCheck('late mapped own update rejects press', P.DispatchHostEvent(Event) = rpdRejected);
      Press;
      RecordCheck('late mapped update invokes no callback or fallback', (Counter.Updates = Before) and (Counter.Executes = Executed) and (Counter.Fallbacks = 0));
      Event.ControlId := 'Code';
      Event.Kind := 'change';
      Event.Payload := '{"text":"BLOCK"}';
      RecordCheck('late update invalidates captured edit route', (P.DispatchHostEvent(Event) = rpdRejected) and (Counter.Edit.Text = 'BLOCKX'));
      // Isolate the subsequent witnesses from any model mutation on the old, faulty implementation.
      Counter.Edit.Text := 'BLOCKX';
      A.Enabled := True;
      Event.ControlId := 'Commit';
      Event.Kind := 'press';
      Event.Payload := '{}';
      A.OnUpdate := nil;
      List.OnUpdate := Counter.RoutedUpdate;
      RecordCheck('late mapped external list update rejects press', P.DispatchHostEvent(Event) = rpdRejected);
      List.OnUpdate := nil;
      Application.OnActionUpdate := Counter.RoutedUpdate;
      RecordCheck('late application action update rejects press', P.DispatchHostEvent(Event) = rpdRejected);
      Application.OnActionUpdate := nil;
      Executed := Counter.Executes;
      Press;
      RecordCheck('removed update restores ordinary mapped action', (Counter.Executes = Executed + 1) and (Counter.Fallbacks = 0));
      // Action links may be assigned after capture. An unused action does not enter the guard until attached.
      Unused.OnUpdate := Counter.Update;
      B.Action := Unused;
      RecordCheck('late linking to previously unlinked update action rejects press', P.DispatchHostEvent(Event) = rpdRejected);
      B.Action := A;
    finally
      P.Free
    end;
  finally
    Application.OnActionUpdate := PrevAppUpdate;
    Host.Free;
    Prior.Free;
    F.Free;
    Outside.Free;
    PriorCounter.Free;
    Counter.Free
  end
end;

procedure AuditVclActionUpdate(Results: TJSONObject);
var
  Mode: TRuneProjectionMode;
begin
  for Mode := Low(TRuneProjectionMode) to High(TRuneProjectionMode) do
    CheckMode(Mode, Results)
end;

end.
