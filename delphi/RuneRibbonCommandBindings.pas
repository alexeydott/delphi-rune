// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbonCommandBindings;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils, Generics.Collections,
{$ELSE}
  System.Classes, System.SysUtils, System.Generics.Collections,
{$ENDIF}
  RuneErrors, RuneRibbon, RuneHostController;

type
  /// <summary>Invalid declaration, lifetime or operation of a Ribbon command binding.</summary>
  ERuneRibbonBindingError = class(ERuneError);

  /// <summary>Only unclaimed events may be routed to another command consumer.</summary>
  TRuneRibbonBindingResult = (rbrUnclaimed, rbrHandled, rbrRejected);

  /// <summary>Resolved command appearance; Checked applies only to toggle buttons.</summary>
  TRuneRibbonCommandState = record
    Caption: string;
    Enabled, Visible, Checked: Boolean;
  end;

  /// <summary>Read owner state for one exact control ID. Supply authoritative properties;
  /// the initial values are the current native snapshot. Do not execute, mutate Rune,
  /// dispatch messages, or destroy objects in this query.</summary>
  TRuneRibbonCommandQuery = procedure(const Id: string; var State: TRuneRibbonCommandState) of object;

  /// <summary>Consume the original committed event once. A toggle event carries the
  /// requested Checked value; do not invert it again. Errors are propagated; never retry it automatically.</summary>
  TRuneRibbonCommandExecute = procedure(const Event: TRuneRibbonEvent) of object;

  /// <summary>Explicit owner-thread bindings for ordinary Ribbon buttons and toggle buttons.</summary>
  /// <remarks>Declare bindings, import the Ribbon, then Attach. Call Dispatch exactly once
  /// from its existing OnAction handler, and Refresh separately after owner changes (also
  /// to reconcile a rejected toggle with the owner). Only rbrUnclaimed permits fallback.
  /// Multiple ordinary XML IDs may map to the same receiver; QAT and fixed utilities
  /// carry their distinct SourceId in the original event. No RTTI invocation, polling,
  /// event-hook replacement or ownership of the controller/receiver is involved.
  /// Detach before reimport or rebind. A dead receiver retains its claimed ID until
  /// Rebind or destruction. A stale document is never updated by an old binding.
  /// Keep the binder alive for the duration of Dispatch/Refresh; defer destruction or
  /// reconfiguration until outside either callback. Use only on the creating UI thread.</remarks>
  TRuneRibbonCommandBindings = class(TComponent)
  private type
    TEntry = record
      Id: string;
      Receiver: TComponent;
      Query: TRuneRibbonCommandQuery;
      Execute: TRuneRibbonCommandExecute;
    end;
    TIndex = TDictionary<string, Integer>;
  private
    FEntries: array of TEntry;
    FIndex: TIndex;
    FDoc: TRuneHostController;
    FNode: string;
    FTreeGeneration, FRibbonGeneration: UInt64;
    FThread: NativeUInt;
    FLifetimeChanged: Boolean;
    FBusy: Boolean;
    procedure CheckThread;
    procedure CheckIdle;
    function Snapshot(out S: TRuneRibbonSnapshot): Boolean;
    class function IndexSnapshot(const S: TRuneRibbonSnapshot): TIndex; static;
    class function CommandKind(const Kind: string): Boolean; static;
    class function Available(const S: TRuneRibbonSnapshot; Map: TIndex;
      Index: Integer; Direct: Boolean): Boolean; static;
    class function Occurrence(const S: TRuneRibbonSnapshot; const E: TRuneRibbonEvent): Boolean; static;
    function QueryAt(I: Integer; const C: TRuneRibbonControl; out State: TRuneRibbonCommandState): Boolean;
    function StillAttached: Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Create a binder confined to the calling UI thread.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Release weak registrations. Destruction during a binding callback is rejected.</summary>
    destructor Destroy; override;
    /// <summary>Reject destruction while an owner query or command is active.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Declare or replace an exact case-sensitive ID while detached.
    /// Both nonnil typed methods must belong to the explicitly supplied live receiver.</summary>
    procedure Bind(const Id: string; Receiver: TComponent; Query: TRuneRibbonCommandQuery;
      Execute: TRuneRibbonCommandExecute);
    /// <summary>Validate all declared IDs against an already imported button/toggle model.
    /// Capture its generation and borrow the controller. Does not install handlers.</summary>
    procedure Attach(Doc: TRuneHostController; const Node: string);
    /// <summary>Forget the attached document; retain declared IDs for another explicit attachment.</summary>
    procedure Detach;
    /// <summary>Dispatch a typed ordinary action. No automatic refresh or retry.
    /// Returns rbrRejected for a claimed stale, dead, unavailable, or unsupported occurrence.</summary>
    function Dispatch(const Event: TRuneRibbonEvent): TRuneRibbonBindingResult; reintroduce;
    /// <summary>Query live declarations once from one snapshot and atomically apply only
    /// changed appearance fields. A failed query or stale snapshot publishes no partial patch;
    /// a no-op makes no native revision. Dead declarations are disabled while still claimed.</summary>
    procedure Refresh;
  end;

implementation

{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}
uses Winapi.Windows;
{$ENDIF}

function BindingThread: NativeUInt;
begin
{$IFDEF FPC}
  Result := System.GetCurrentThreadID;
{$ELSE}
{$IFDEF MSWINDOWS}
  Result := GetCurrentThreadId;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
{$ENDIF}
end;

procedure Bad(const Text: string);
begin
  raise ERuneRibbonBindingError.Create(Text)
end;

constructor TRuneRibbonCommandBindings.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FThread := BindingThread;
  FIndex := TIndex.Create;
end;

procedure TRuneRibbonCommandBindings.CheckThread;
begin
  if FThread <> BindingThread then
    Bad('Ribbon bindings require their creating UI thread')
end;

procedure TRuneRibbonCommandBindings.CheckIdle;
begin
  CheckThread;
  if FBusy then
    Bad('Ribbon bindings cannot be reconfigured during dispatch or query')
end;

procedure TRuneRibbonCommandBindings.BeforeDestruction;
begin
  CheckIdle;
  inherited
end;

destructor TRuneRibbonCommandBindings.Destroy;
var
  I, J: Integer;
  Receiver: TComponent;
begin
  Detach;
  for I := 0 to High(FEntries) do
  begin
    Receiver := FEntries[I].Receiver;
    if Receiver = nil then
      Continue;
    Receiver.RemoveFreeNotification(Self);
    // One notification registration per component, not one per declaration.
    for J := I to High(FEntries) do
      if FEntries[J].Receiver = Receiver then
        FEntries[J].Receiver := nil
  end;
  FIndex.Free;
  inherited
end;

procedure TRuneRibbonCommandBindings.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
begin
  if Operation = opRemove then
  begin
    if AComponent = FDoc then
    begin
      FLifetimeChanged := True;
      FDoc := nil
    end;
    for I := 0 to High(FEntries) do
      if FEntries[I].Receiver = AComponent then
      begin
        FLifetimeChanged := True;
        FEntries[I].Receiver := nil;
        FEntries[I].Query := nil;
        FEntries[I].Execute := nil
      end
  end;
  inherited
end;

class function TRuneRibbonCommandBindings.CommandKind(const Kind: string): Boolean;
begin
  Result := (Kind = 'button') or (Kind = 'toggleButton')
end;

procedure TRuneRibbonCommandBindings.Bind(const Id: string; Receiver: TComponent;
  Query: TRuneRibbonCommandQuery; Execute: TRuneRibbonCommandExecute);
var
  I, J: Integer;
  Previous: TComponent;
begin
  CheckIdle;
  if FDoc <> nil then
    Bad('Detach Ribbon bindings before declaring commands');
  if (Id = '') or (Receiver = nil) or (Receiver = Self) or
     (csDestroying in Receiver.ComponentState) or
     not Assigned(Query) or not Assigned(Execute) or
     (TMethod(Query).Data <> Pointer(Receiver)) or
     (TMethod(Execute).Data <> Pointer(Receiver)) then
    Bad('A command requires an exact ID and methods of its live receiver');
  Receiver.FreeNotification(Self);
  Previous := nil;
  if not FIndex.TryGetValue(Id, I) then
  begin
    I := Length(FEntries);
    SetLength(FEntries, I + 1);
    FIndex.Add(Id, I);
    FEntries[I].Id := Id
  end
  else
    Previous := FEntries[I].Receiver;
  FEntries[I].Receiver := Receiver;
  FEntries[I].Query := Query;
  FEntries[I].Execute := Execute;
  if (Previous <> nil) and (Previous <> Receiver) then
  begin
    for J := 0 to High(FEntries) do
      if FEntries[J].Receiver = Previous then
        Exit;
    Previous.RemoveFreeNotification(Self)
  end
end;

class function TRuneRibbonCommandBindings.IndexSnapshot(const S: TRuneRibbonSnapshot): TIndex;
var
  I: Integer;
begin
  Result := TIndex.Create;
  try
    for I := 0 to High(S.Controls) do
      Result.Add(S.Controls[I].Id, I)
  except
    Result.Free;
    raise
  end
end;

procedure TRuneRibbonCommandBindings.Attach(Doc: TRuneHostController; const Node: string);
var
  I, J: Integer;
  S: TRuneRibbonSnapshot;
  Map: TIndex;
begin
  CheckIdle;
  if (FDoc <> nil) or (Doc = nil) or (csDestroying in Doc.ComponentState) then
    Bad('Attach requires a detached binder and a live controller');
  S := Doc.Ribbon(Node).ReadState;
  Map := IndexSnapshot(S);
  try
    for I := 0 to High(FEntries) do
      if not Map.TryGetValue(FEntries[I].Id, J) or not CommandKind(S.Controls[J].Kind) then
        Bad('Binding must identify an ordinary Ribbon button or toggle button: ' + FEntries[I].Id)
  finally
    Map.Free
  end;
  Doc.FreeNotification(Self);
  FDoc := Doc;
  FNode := Node;
  FTreeGeneration := Doc.Generation;
  FRibbonGeneration := S.Generation
end;

procedure TRuneRibbonCommandBindings.Detach;
var
  Previous: TRuneHostController;
  I: Integer;
begin
  CheckIdle;
  Previous := FDoc;
  FDoc := nil;
  FNode := '';
  FTreeGeneration := 0;
  FRibbonGeneration := 0;
  if Previous = nil then
    Exit;
  // The controller may itself implement a bound command. Retain its one
  // notification registration for every surviving receiver declaration.
  for I := 0 to High(FEntries) do
    if FEntries[I].Receiver = Previous then
      Exit;
  Previous.RemoveFreeNotification(Self)
end;

function TRuneRibbonCommandBindings.StillAttached: Boolean;
begin
  Result := (FDoc <> nil) and not (csDestroying in FDoc.ComponentState) and
    FDoc.HasTree and (FDoc.Generation = FTreeGeneration)
end;

function TRuneRibbonCommandBindings.Snapshot(out S: TRuneRibbonSnapshot): Boolean;
begin
  Result := False;
  if not StillAttached then
    Exit;
  S := FDoc.Ribbon(FNode).ReadState;
  Result := S.Generation = FRibbonGeneration
end;

class function TRuneRibbonCommandBindings.Available(const S: TRuneRibbonSnapshot;
  Map: TIndex; Index: Integer; Direct: Boolean): Boolean;
var
  N, Steps: Integer;
  C: TRuneRibbonControl;
  Id: string;
begin
  Result := False;
  if Direct then
  begin
    if S.Backstage.Open then
      Exit;
    if S.Controls[Index].Parent = '' then
      for Id in S.Commands do
        if Id = S.Controls[Index].Id then
          Exit
  end;
  Steps := 0;
  N := Index;
  repeat
    C := S.Controls[N];
    if not (C.Enabled and C.Visible) then
      Exit;
    if Direct and (((C.Kind = 'tab') and (C.Id <> S.ActiveTab)) or
      (C.Kind = 'page')) then
      Exit;
    if C.Parent = '' then
      Exit(True);
    Inc(Steps);
    if (Steps >= Length(S.Controls)) or not Map.TryGetValue(C.Parent, N) then
      Exit
  until False
end;

class function TRuneRibbonCommandBindings.Occurrence(const S: TRuneRibbonSnapshot;
  const E: TRuneRibbonEvent): Boolean;
var
  I: Integer;
begin
  Result := False;
  // Ordinary command receipts carry no structural navigation, editor, or
  // collection payload. Do not reinterpret an unrelated action as a click.
  if (E.Action <> '') or (E.SurfaceAction <> rsaNone) or
     (E.ItemId <> '') or (E.ItemTag <> '') or (E.BeforeId <> '') or
     E.HasPinned or E.HasQatPosition or E.HasOpen or (E.ActivePage <> '') or
     E.Color.HasValue or E.HasAutomatic or E.HasNoColor or E.HasCount or
     (Length(E.UndoIds) <> 0) or E.HasValue or E.HasText or (E.Href <> '') or
     (E.SelectedIndex <> -1) then
    Exit;
  case E.Source of
    rsoUnspecified, rsoControl:
      Result := (E.Phase = repNone) and (E.SourceId = '');
    rsoQuickAccess:
      begin
        if (E.Phase <> repCommit) or not (S.Qat.Present and S.Qat.Visible) or S.Backstage.Open then
          Exit;
        I := S.Qat.PlacementIndex(E.SourceId);
        Result := (I >= 0) and S.Qat.Items[I].Pinned and (S.Qat.Items[I].CommandId = E.Id);
      end;
    rsoUtilities:
      begin
        if (E.Phase <> repCommit) or not (S.Utilities.Present and S.Utilities.Visible) then
          Exit;
        I := S.Utilities.PlacementIndex(E.SourceId);
        Result := (I >= 0) and (S.Utilities.Items[I].CommandId = E.Id)
      end
  end
end;

function TRuneRibbonCommandBindings.QueryAt(I: Integer; const C: TRuneRibbonControl;
  out State: TRuneRibbonCommandState): Boolean;
var
  Receiver: TComponent;
  Q: TRuneRibbonCommandQuery;
begin
  State.Caption := C.LabelText;
  State.Enabled := C.Enabled;
  State.Visible := C.Visible;
  State.Checked := C.Pressed;
  Receiver := FEntries[I].Receiver;
  Q := FEntries[I].Query;
  if (Receiver = nil) or (csDestroying in Receiver.ComponentState) or not Assigned(Q) then
    Exit(False);
  Q(C.Id, State);
  Result := StillAttached and not FLifetimeChanged and (FEntries[I].Receiver = Receiver)
end;

function TRuneRibbonCommandBindings.Dispatch(const Event: TRuneRibbonEvent): TRuneRibbonBindingResult;
var
  I, J: Integer;
  S, AfterQuery: TRuneRibbonSnapshot;
  Map: TIndex;
  C: TRuneRibbonControl;
  State: TRuneRibbonCommandState;
  Execute: TRuneRibbonCommandExecute;
begin
  CheckThread;
  Result := rbrUnclaimed;
  if (Event.EventKind <> 'ribbon_action') or not FIndex.TryGetValue(Event.Id, I) then
    Exit;
  Result := rbrRejected;
  if FBusy then
    Exit;
  FBusy := True;
  FLifetimeChanged := False;
  try
    if not Snapshot(S) or (Event.Generation <> S.Generation) or
       (Event.Revision <> S.Revision) or not Occurrence(S, Event) then
      Exit;
    Map := IndexSnapshot(S);
    try
      if not Map.TryGetValue(Event.Id, J) then
        Exit;
      C := S.Controls[J];
      if not CommandKind(C.Kind) or (Event.Kind <> C.Kind) or
         (Event.ItemId <> '') or not Available(S, Map, J, Event.Source in [rsoUnspecified, rsoControl]) then
        Exit;
      if ((C.Kind = 'toggleButton') <> Event.HasPressed) or
         (Event.HasPressed and (Event.Pressed <> C.Pressed)) then
        Exit;
      if not QueryAt(I, C, State) or not (State.Enabled and State.Visible) then
        Exit;
      if not Snapshot(AfterQuery) or (AfterQuery.Revision <> S.Revision) then
        Exit;
      Execute := FEntries[I].Execute
    finally
      Map.Free
    end;
    Execute(Event);
    // No reads of the controller or receiver after application code.
    Result := rbrHandled
  finally
    FBusy := False
  end
end;

procedure TRuneRibbonCommandBindings.Refresh;
var
  S: TRuneRibbonSnapshot;
  Map: TIndex;
  Model: TRuneRibbonModelDelta;
  D: TRuneRibbonDelta;
  State: TRuneRibbonCommandState;
  C: TRuneRibbonControl;
  I, J, N: Integer;
begin
  CheckIdle;
  FBusy := True;
  FLifetimeChanged := False;
  try
    if not Snapshot(S) then
      Bad('Ribbon bindings are detached or stale; attach explicitly to the imported model');
    Map := IndexSnapshot(S);
    try
      Model := Default(TRuneRibbonModelDelta);
      Model.Fields := [rmfControls];
      SetLength(Model.Controls, Length(FEntries));
      N := 0;
      for I := 0 to High(FEntries) do
      begin
        if not Map.TryGetValue(FEntries[I].Id, J) or not CommandKind(S.Controls[J].Kind) then
          Bad('Ribbon command binding no longer matches the imported model');
        C := S.Controls[J];
        if not QueryAt(I, C, State) then
        begin
          if not StillAttached or FLifetimeChanged then
            Bad('Ribbon binding lost an endpoint during a query');
          if FEntries[I].Receiver <> nil then
            Bad('Ribbon command receiver became unavailable during a query');
          State.Caption := C.LabelText;
          State.Visible := C.Visible;
          State.Checked := C.Pressed;
          State.Enabled := False
        end;
        D := Default(TRuneRibbonDelta);
        if C.LabelText <> State.Caption then
        begin
          Include(D.Fields, rrLabel);
          D.LabelText := State.Caption
        end;
        if C.Enabled <> State.Enabled then
        begin
          Include(D.Fields, rrEnabled);
          D.Enabled := State.Enabled
        end;
        if C.Visible <> State.Visible then
        begin
          Include(D.Fields, rrVisible);
          D.Visible := State.Visible
        end;
        if (C.Kind = 'toggleButton') and (C.Pressed <> State.Checked) then
        begin
          Include(D.Fields, rrPressed);
          D.Pressed := State.Checked
        end;
        if D.Fields <> [] then
        begin
          Model.Controls[N].Id := C.Id;
          Model.Controls[N].Delta := D;
          Inc(N)
        end
      end;
      if N > 0 then
      begin
        SetLength(Model.Controls, N);
        FDoc.Ribbon(FNode).ApplyModelAt(Model, S.Version)
      end
    finally
      Map.Free
    end
  finally
    FBusy := False
  end
end;

end.
