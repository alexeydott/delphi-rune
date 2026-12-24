// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclActionShortcuts;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON;

procedure AuditVclActionShortcuts(Results: TJSONObject);

implementation

uses
  System.Classes, System.SysUtils, System.Actions, Winapi.Windows, Winapi.Messages, Vcl.Forms, Vcl.Controls,
  Vcl.StdCtrls, Vcl.ActnList, Vcl.ActnMan, Vcl.Menus, RuneProjection, RuneErrors,
  RuneHostController, VclToRuneJson;

type
  TActionAccess = class(TAction);

  TCounter = class
    Actions, Clicks, Fallbacks: Integer;
    LastSender: TObject;
    procedure Execute(Sender: TObject);
    procedure Click(Sender: TObject);
    procedure Fallback(Sender: TObject; const Event: TRuneHostEvent);
  end;

procedure TCounter.Execute(Sender: TObject);
begin
  Inc(Actions);
  LastSender := Sender
end;

procedure TCounter.Click(Sender: TObject);
begin
  Inc(Clicks);
  LastSender := Sender
end;

procedure TCounter.Fallback(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(Fallbacks)
end;

procedure CheckMode(Mode: TRuneProjectionMode; Results: TJSONObject);
var
  F, Prior: TForm;
  B, PreviousButton: TButton;
  Counter, PreviousCounter: TCounter;
  List, Outside: TActionList;
  Manager: TActionManager;
  Holder, ExternalOwner: TComponent;
  A, Loose: TAction;
  P: TVclRuneProjection;
  Host: TRuneHostController;
  Event: TRuneHostEvent;
  Prefix, ErrorMessage: string;
  Before, Clicks: Integer;
  procedure RecordCheck(const Name: string; OK: Boolean);
  begin
    Results.AddPair(Prefix + Name, TJSONBool.Create(OK))
  end;
  procedure Build(const Name: string; Count: TCounter; out Form: TForm; out Button: TButton);
  begin
    Form := TForm.CreateNew(nil);
    Form.Name := Name;
    Form.ClientWidth := 220;
    Form.ClientHeight := 120;
    Form.AutoScroll := False;
    Button := TButton.Create(Form);
    Button.Parent := Form;
    Button.Name := 'Commit';
    Button.Caption := 'Commit';
    Button.OnClick := Count.Click;
    Button.SetBounds(10, 10, 90, 35);
    PrepareVclProjectionLayout(Form)
  end;
  function NativeShortcut(Key: Word): Boolean;
  var
    Msg: TWMKey;
  begin
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Key;
    Msg.KeyData := 1;
    Result := F.IsShortCut(Msg)
  end;
  function OwnerPath(C: TComponent): string;
  begin
    if C = F then
      Exit('root');
    Result := OwnerPath(C.Owner) + '/components/' + IntToStr(C.ComponentIndex)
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
  procedure Refuse(const Name, Prop: string; Action: TAction; Container: TCustomActionList);
  var
    Snap: TVclRuneProjection;
    D: TRuneProjectionDiagnostic;
    Exact, Denied: Boolean;
    S: string;
  begin
    Snap := TVclRuneProjection.CreateProjection(F, '', Mode);
    try
      Exact := False;
      Denied := False;
      S := '';
      if Snap.DiagnosticCount = 1 then
      begin
        D := Snap.Diagnostics[0];
        Exact := (D.Code = 'unsupported-behavior') and (D.SourceClass = Action.ClassName) and (D.PropertyName = Prop) and (D.Path = OwnerPath(Container) + '/actions/' + IntToStr(Action.Index))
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
      RecordCheck(Name, Exact and Denied and (Pos(Action.Name, S) > 0) and (Pos(Prop, S) > 0) and (Pos('PRIVATE-CAPTION', S) = 0))
    finally
      Snap.Free
    end
  end;
  procedure Press;
  begin
    Host.Press('Commit');
    Host.CheckCallbackError
  end;

begin
  if Mode = rpmFixed then
    Prefix := 'fixed shortcuts: '
  else
    Prefix := 'responsive shortcuts: ';
  F := nil;
  Prior := nil;
  Host := nil;
  Counter := TCounter.Create;
  PreviousCounter := TCounter.Create;
  ExternalOwner := TComponent.Create(nil);
  try
    Build('ActionForm', Counter, F, B);
    Build('PreviousForm', PreviousCounter, Prior, PreviousButton);
    Holder := TComponent.Create(F);
    Holder.Name := 'NonvisualHolder';
    Loose := TAction.Create(F);
    Loose.Name := 'Loose';
    Loose.ShortCut := ShortCut(VK_F8, []);
    Loose.OnExecute := Counter.Execute;
    Outside := TActionList.Create(ExternalOwner);
    A := TAction.Create(ExternalOwner);
    A.ActionList := Outside;
    A.ShortCut := ShortCut(VK_F9, []);
    A.OnExecute := Counter.Execute;
    Accept('unrelated components, unlisted action and outside list accepted');
    RecordCheck('ordinary form shortcut lookup ignores unattached actions and outside list', not NativeShortcut(VK_F8) and not NativeShortcut(VK_F9) and (Counter.Actions = 0));
    // Native form lookup is recursively owned, not merely visually parented.
    List := TActionList.Create(Holder);
    List.Name := 'NestedCommands';
    A := TAction.Create(ExternalOwner);
    A.Name := 'RegisteredShipment';
    A.ActionList := List;
    A.Caption := 'PRIVATE-CAPTION';
    A.OnExecute := Counter.Execute;
    Accept('actual list with no shortcut accepted');
    RecordCheck('read-only preflight did not create an empty secondary list', not TActionAccess(A).SecondaryShortCutsCreated);
    A.ShortCut := ShortCut(VK_F8, []);
    Refuse('primary only on nested list externally owned registered action', 'ShortCut', A, List);
    Before := Counter.Actions;
    RecordCheck('native primary lookup executes original registered action', NativeShortcut(VK_F8) and (Counter.Actions = Before + 1) and (Counter.LastSender = A));
    A.ShortCut := 0;
    A.SecondaryShortCuts.Add('F9');
    Refuse('secondary only on nested list externally owned registered action', 'SecondaryShortCuts', A, List);
    Before := Counter.Actions;
    RecordCheck('native secondary lookup executes original registered action', NativeShortcut(VK_F9) and (Counter.Actions = Before + 1) and (Counter.LastSender = A));
    A.ShortCut := ShortCut(VK_F8, []);
    Refuse('both primary and secondary installed', 'ShortCut', A, List);
    A.Enabled := False;
    Refuse('disabled action still has unsupported configured shortcut', 'ShortCut', A, List);
    A.Enabled := True;
    Host := TRuneHostController.Create(nil);
    Host.OnControlEvent := PreviousCounter.Fallback;
    LoadVclForm(Host, Prior, '', Mode);
    Press;
    ErrorMessage := '';
    Before := Counter.Actions;
    Clicks := Counter.Clicks;
    try
      LoadVclForm(Host, F, '', Mode)
    except
      on X: ERuneSerializationError do
        ErrorMessage := X.Message
    end;
    Press;
    RecordCheck('failed shortcut replacement preserves preceding document and receiver', (Pos('RegisteredShipment', ErrorMessage) > 0) and (PreviousCounter.Clicks = 2) and (Counter.Actions = Before)
      and (Counter.Clicks = Clicks) and (PreviousCounter.Fallbacks = 0));
    A.ShortCut := 0;
    A.SecondaryShortCuts.Clear;
    // A nonempty secondary list with no reachable shortcut has no native shortcut route.
    A.SecondaryShortCuts.Add('not a shortcut');
    Accept('zero-valued secondary entry does not install a shortcut');
    A.SecondaryShortCuts.Clear;
    P := TVclRuneProjection.CreateProjection(F, '', Mode);
    try
      LoadVclForm(Host, F, '', Mode);
      Before := Counter.Clicks;
      Event.ControlId := 'Commit';
      Event.Kind := 'press';
      Event.Payload := '{}';
      A.ShortCut := ShortCut(VK_F8, []);
      RecordCheck('late primary shortcut rejects claimed event without native callback', (P.DispatchHostEvent(Event) = rpdRejected) and (Counter.Clicks = Before));
      Press;
      RecordCheck('late shortcut cannot escape into fallback or another receiver', (Counter.Clicks = Before) and (PreviousCounter.Fallbacks = 0));
      A.ShortCut := 0;
      A.SecondaryShortCuts.Add('F9');
      RecordCheck('late secondary shortcut rejects claimed event', (P.DispatchHostEvent(Event) = rpdRejected) and (Counter.Clicks = Before));
      A.SecondaryShortCuts.Clear;
      // Registration itself can change after capture: do not inspect only the originally seen action list.
      Manager := TActionManager.Create(F);
      Manager.Name := 'LateManager';
      A.ActionList := Manager;
      A.ShortCut := ShortCut(VK_F8, []);
      Refuse('action manager registered shortcut', 'ShortCut', A, Manager);
      Before := Counter.Actions;
      RecordCheck('native action manager lookup executes original action', NativeShortcut(VK_F8) and (Counter.Actions = Before + 1) and (Counter.LastSender = A));
      RecordCheck('late manager registration rejects existing route', P.DispatchHostEvent(Event) = rpdRejected);
      A.ShortCut := 0;
      Before := Counter.Clicks;
      Press;
      RecordCheck('clearing unsupported shortcut restores captured ordinary click', (Counter.Clicks = Before + 1) and (PreviousCounter.Fallbacks = 0));
    finally
      P.Free
    end;
    // No blanket ban on ordinary buttons linked to an action without shortcuts.
    B.OnClick := nil;
    B.Action := A;
    Accept('ordinary action-linked button without shortcuts accepted');
    Before := Counter.Actions;
    LoadVclForm(Host, F, '', Mode);
    Press;
    RecordCheck('action-linked button still executes its actual action once', (Counter.Actions = Before + 1) and (Counter.LastSender = A));
    // Native does not walk components owned by a list (only that list's registrations).
    Outside := TActionList.Create(List);
    Outside.Name := 'HiddenNestedList';
    A := TAction.Create(Outside);
    A.ActionList := Outside;
    A.ShortCut := ShortCut(VK_F8, []);
    A.OnExecute := Counter.Execute;
    Accept('list nested inside another list is not in native shortcut ownership walk');
    Before := Counter.Actions;
    RecordCheck('native list boundary ignores nested unvisited list', not NativeShortcut(VK_F8) and (Counter.Actions = Before));
  finally
    Host.Free;
    Prior.Free;
    F.Free;
    ExternalOwner.Free;
    PreviousCounter.Free;
    Counter.Free
  end
end;

procedure AuditVclActionShortcuts(Results: TJSONObject);
var
  Mode: TRuneProjectionMode;
begin
  for Mode := Low(TRuneProjectionMode) to High(TRuneProjectionMode) do
    CheckMode(Mode, Results)
end;

end.
