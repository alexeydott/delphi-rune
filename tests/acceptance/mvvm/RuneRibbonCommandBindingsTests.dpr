// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonCommandBindingsTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneRibbon, RuneRibbonCommandBindings, RuneHostController;

const
  Tree = '{"kind":"form","name":"root","w":640,"h":400,"children":[{"kind":"ribbon","name":"Tools","w":640,"h":120}]}';
  Xml = '<customUI><ribbon><utilities id="utility" label="Utilities"><item id="utilityFirst" ref="first"/></utilities>' +
    '<qat id="quick"><item id="pinFirst" ref="first"/></qat>' +
    '<tabs><tab id="home" label="Home"><group id="work" label="Work"><button id="first" label="Same"/>' +
    '<button id="second" label="Same"/><toggleButton id="check" label="Toggle"/><button id="spare" label="Spare"/></group></tab>' +
    '<tab id="other" label="Other"><group id="elsewhere" label="Other"><button id="away" label="Away"/></group></tab></tabs></ribbon></customUI>';

var Checks: Integer;

procedure Need(Condition: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not Condition then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

type
  TOwner = class(TComponent)
  public
    Bindings: TRuneRibbonCommandBindings;
    Doc: TRuneHostController;
    Caption: string;
    Enabled, Shown, Checked, FailQuery, MutateQuery, Reenter, CloseOnExecute: Boolean;
    Calls, Queries: Integer;
    KillDuringQuery: TComponent;
    Last: TRuneRibbonEvent;
    Returned: TRuneRibbonBindingResult;
    procedure Query(const Id: string; var State: TRuneRibbonCommandState);
    procedure Execute(const E: TRuneRibbonEvent);
    procedure Action(const E: TRuneRibbonEvent);
  end;

procedure TOwner.Query(const Id: string; var State: TRuneRibbonCommandState);
begin
  Inc(Queries);
  if (Id = 'second') and FailQuery then
    raise Exception.Create('query failure');
  if MutateQuery then
    Bindings.Detach;
  if KillDuringQuery <> nil then
    FreeAndNil(KillDuringQuery);
  if Caption <> '' then
    State.Caption := Caption;
  State.Enabled := Enabled;
  State.Visible := Shown;
  State.Checked := Checked
end;

procedure TOwner.Execute(const E: TRuneRibbonEvent);
begin
  Inc(Calls);
  Last := E;
  if Reenter then
    Need(Bindings.Dispatch(E) = rbrRejected, 'recursive dispatch');
  if E.HasPressed then
    Checked := E.Pressed;
  if CloseOnExecute then
    Doc.Close
end;

procedure TOwner.Action(const E: TRuneRibbonEvent);
begin
  Returned := Bindings.Dispatch(E)
end;

function Receipt(R: TRuneRibbon; const Id, Kind: string): TRuneRibbonEvent;
var V: TRuneRibbonVersion;
begin
  V := R.ReadState.Version;
  Result := Default(TRuneRibbonEvent);
  Result.EventKind := 'ribbon_action';
  Result.Id := Id;
  Result.Kind := Kind;
  Result.SelectedIndex := -1;
  Result.Generation := V.Generation;
  Result.Revision := V.Revision
end;

function Same(const A, B: TRuneRibbonVersion): Boolean;
begin Result := (A.Generation = B.Generation) and (A.Revision = B.Revision) end;

type
  TControllerOwner = class(TRuneHostController)
  public
    procedure Query(const Id: string; var S: TRuneRibbonCommandState);
    procedure Execute(const E: TRuneRibbonEvent);
  end;

procedure TControllerOwner.Query(const Id: string; var S: TRuneRibbonCommandState);
begin
  S.Enabled := True
end;

procedure TControllerOwner.Execute(const E: TRuneRibbonEvent);
begin
  Need(False, 'freed controller receiver must never execute')
end;

procedure ControllerReceiver;
var
  OldDoc: TControllerOwner;
  NewDoc: TRuneHostController;
  B: TRuneRibbonCommandBindings;
  R: TRuneRibbon;
  E: TRuneRibbonEvent;
begin
  B := TRuneRibbonCommandBindings.Create(nil);
  OldDoc := TControllerOwner.Create(nil);
  NewDoc := TRuneHostController.Create(nil);
  try
    OldDoc.LoadTree(Tree);
    OldDoc.Ribbon('Tools').LoadXml(Xml);
    B.Bind('first', OldDoc, OldDoc.Query, OldDoc.Execute);
    B.Bind('second', OldDoc, OldDoc.Query, OldDoc.Execute);
    B.Attach(OldDoc, 'Tools');
    B.Detach;
    OldDoc.Free; OldDoc := nil;
    NewDoc.LoadTree(Tree);
    R := NewDoc.Ribbon('Tools');
    R.LoadXml(Xml);
    B.Attach(NewDoc, 'Tools');
    B.Refresh;
    Need(not R.ReadControl('first').Enabled and not R.ReadControl('second').Enabled,
      'a detached controller remains watched as an alias receiver');
    E := Receipt(R, 'first', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'detached controller tombstone remains claimed')
  finally
    OldDoc.Free;
    NewDoc.Free;
    B.Free
  end
end;

procedure Run;
var
  D: TRuneHostController;
  B: TRuneRibbonCommandBindings;
  O, Dead: TOwner;
  R: TRuneRibbon;
  E, Stale: TRuneRibbonEvent;
  V: TRuneRibbonVersion;
  Failed: Boolean;
  Calls: Integer;
begin
  D := TRuneHostController.Create(nil);
  B := TRuneRibbonCommandBindings.Create(nil);
  O := TOwner.Create(nil);
  Dead := TOwner.Create(nil);
  try
    O.Bindings := B;
    O.Doc := D;
    O.Enabled := True;
    O.Shown := True;
    Dead.Enabled := True;
    Dead.Shown := True;
    D.LoadTree(Tree);
    R := D.Ribbon('Tools');
    R.LoadXml(Xml);
    Failed := False;
    try B.Bind('first', O, O.Query, Dead.Execute) except on ERuneRibbonBindingError do Failed := True end;
    Need(Failed, 'receiver ownership must be exact');
    B.Bind('first', O, O.Query, O.Execute);
    B.Bind('second', O, O.Query, O.Execute);
    B.Bind('check', O, O.Query, O.Execute);
    B.Bind('spare', Dead, Dead.Query, Dead.Execute);
    B.Bind('away', O, O.Query, O.Execute);
    B.Attach(D, 'Tools');
    D.SetRibbonHandler('Tools', rhAction, O.Action);
    V := R.ReadState.Version;
    B.Refresh;
    Need(Same(V, R.ReadState.Version), 'no-op refresh changed version');

    // Real parser/handler and native state. The input receipt itself is synthetic.
    Need(R.HandleEvent('Tools', 'ribbon_action', '{"id":"first","kind":"button","generation":'+string(UIntToStr(V.Generation))+',"revision":'+string(UIntToStr(V.Revision))+'}'),
      'typed callback consumed');
    Need((O.Returned = rbrHandled) and (O.Calls = 1), 'existing route invokes binder');
    E := Receipt(R, 'first', 'button');
    Need(B.Dispatch(E) = rbrHandled, 'second direct click at same revision must execute');
    Need(O.Calls = 2, 'one invocation per received action');
    O.Reenter := True;
    E := Receipt(R, 'second', 'button');
    Need(B.Dispatch(E) = rbrHandled, 'ordinary second placement');
    Need((O.Calls = 3) and (O.Last.Id = 'second'), 'same label, exact placement');
    O.Reenter := False;
    E := Receipt(R, 'First', 'button');
    Need(B.Dispatch(E) = rbrUnclaimed, 'ID comparison must be case-sensitive');
    E := Receipt(R, 'first', 'button');
    E.EventKind := 'ribbon_change';
    Need(B.Dispatch(E) = rbrUnclaimed, 'change not a command');
    E.EventKind := 'ribbon_select_tab';
    Need(B.Dispatch(E) = rbrUnclaimed, 'tab selection not a command');
    E := Receipt(R, 'first', 'button'); E.Phase := repCommit;
    Need(B.Dispatch(E) = rbrRejected, 'ordinary action must have direct phase');
    E.Phase := repNone; E.Kind := 'toggleButton';
    Need(B.Dispatch(E) = rbrRejected, 'event kind must match exact command kind');
    E.Kind := 'button'; E.Action := 'pin'; E.SurfaceAction := rsaPin;
    Need(B.Dispatch(E) = rbrRejected, 'structural command is not an ordinary click');
    E.Action := ''; E.SurfaceAction := rsaNone; E.HasPinned := True;
    Need(B.Dispatch(E) = rbrRejected, 'navigation payload cannot authorize a click');
    E := Receipt(R, 'away', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'inactive tab must not execute');

    E := Receipt(R, 'first', 'button');
    E.Source := rsoQuickAccess; E.SourceId := 'pinFirst'; E.Phase := repCommit;
    Need((B.Dispatch(E) = rbrHandled) and (O.Last.SourceId = 'pinFirst'), 'QAT placement retained');
    E.Action := 'move';
    Need(B.Dispatch(E) = rbrRejected, 'QAT navigation does not execute the canonical command');
    E.Action := ''; E.SourceId := 'missing';
    Need(B.Dispatch(E) = rbrRejected, 'unknown QAT occurrence');
    E.Source := rsoUtilities; E.SourceId := 'utilityFirst';
    Need((B.Dispatch(E) = rbrHandled) and (O.Last.SourceId = 'utilityFirst'), 'utility placement retained');
    E.Id := 'second';
    Need(B.Dispatch(E) = rbrRejected, 'utility cannot route another command');

    D.Ribbon('Tools').SetEnabled('work', False);
    E := Receipt(R, 'first', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'disabled native ancestor');
    R.SetEnabled('work', True);
    O.Enabled := False;
    E := Receipt(R, 'first', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'current owner guard before refresh');
    O.Enabled := True;
    O.Caption := 'Renamed';
    V := R.ReadState.Version;
    Calls := O.Calls;
    O.FailQuery := True;
    Failed := False;
    try B.Refresh except on Exception do Failed := True end;
    Need(Failed and Same(V, R.ReadState.Version), 'query failure may not publish partial patch');
    O.FailQuery := False;
    O.MutateQuery := True;
    Failed := False;
    try B.Refresh except on ERuneRibbonBindingError do Failed := True end;
    Need(Failed and Same(V, R.ReadState.Version), 'query may not mutate bindings');
    O.MutateQuery := False;
    B.Refresh;
    Need((R.ReadState.Revision = V.Revision + 1) and (R.ReadControl('first').LabelText = 'Renamed') and
      (R.ReadControl('second').LabelText = 'Renamed') and (O.Calls = Calls), 'one atomic refresh without owner action');
    V := R.ReadState.Version;
    B.Refresh;
    Need(Same(V, R.ReadState.Version), 'refresh only real differences');

    // The native model has already committed the new toggle state.
    R.SetPressed('check', True);
    E := Receipt(R, 'check', 'toggleButton');
    E.HasPressed := True; E.Pressed := True;
    Need((B.Dispatch(E) = rbrHandled) and O.Checked, 'toggle adopts desired value once');
    V := R.ReadState.Version;
    B.Refresh;
    Need(Same(V, R.ReadState.Version) and R.ReadControl('check').Pressed, 'no second inversion');
    Stale := E;
    R.SetPressed('check', False);
    Need(B.Dispatch(Stale) = rbrRejected, 'stale stateful receipt');
    B.Refresh;
    Need(R.ReadControl('check').Pressed, 'explicit reconciliation takes owner value');
    O.Caption := 'Unpublished after failure';
    V := R.ReadState.Version;
    O.KillDuringQuery := Dead; Dead := nil;
    Failed := False;
    try B.Refresh except on ERuneRibbonBindingError do Failed := True end;
    Need(Failed and Same(V, R.ReadState.Version), 'receiver destruction during query must abort all updates');
    O.Caption := 'Renamed';
    B.Refresh;
    Need(not R.ReadControl('spare').Enabled, 'refresh immediately after lifetime loss reconciles tombstone');
    E := Receipt(R, 'spare', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'dead receiver retains claim');
    B.Refresh;
    Need(not R.ReadControl('spare').Enabled, 'dead binding disabled, no fallback');

    Stale := Receipt(R, 'first', 'button');
    R.LoadXml(Xml);
    Need(B.Dispatch(Stale) = rbrRejected, 'old import rejected');
    E := Receipt(R, 'first', 'button');
    Need(B.Dispatch(E) = rbrRejected, 'new import requires explicit attachment');
    B.Detach;
    Dead := TOwner.Create(nil);
    Dead.Enabled := True; Dead.Shown := True;
    B.Bind('spare', Dead, Dead.Query, Dead.Execute);
    B.Attach(D, 'Tools');
    B.Refresh;
    Dead.Free; Dead := nil;
    B.Refresh;
    Need(not R.ReadControl('spare').Enabled, 'dead receiver before direct refresh is disabled');
    B.Detach;
    B.Bind('spare', O, O.Query, O.Execute);
    B.Attach(D, 'Tools');
    B.Refresh;
    E := Receipt(R, 'spare', 'button');
    Need(B.Dispatch(E) = rbrHandled, 'replacement receiver after explicit rebind');
    E := Receipt(R, 'first', 'button');
    O.CloseOnExecute := True;
    Need(B.Dispatch(E) = rbrHandled, 'owner can close outside the actual native callback');
    Need(B.Dispatch(E) = rbrRejected, 'no subsequent access to closed host');
  finally
    Dead.Free;
    O.Free;
    D.Free;
    B.Free
  end
end;

begin
  try
    Run;
    ControllerReceiver;
    Writeln('PASS Ribbon command bindings ', Checks, ' checks')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
