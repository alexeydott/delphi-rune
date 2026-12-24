// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ Functional checks for the portable event-consumer transaction. The installed native
  bridge produces every press, so this is not a direct mock of the dispatch method. }
var
  ProjectionHandled, ProjectionVisited, ProjectionDisposed: array [0 .. 15] of Integer;
  ProjectionReentry: Integer;

type
  TProjectionProbe = class(TComponent)
  public
    Id: Integer;
    Doc: TRuneHostController;
    TryNested, TryOwnerOnReserve: Boolean;
    TryOwnerWhenRetired: Boolean;
    RaiseWhenRetired, RaiseInOwnershipNotice, VetoFree: Boolean;
    procedure BeforeDestruction; override;
    procedure ValidateContainer(AComponent: TComponent); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    constructor Instantiate(N: Integer; D: TRuneHostController);
    destructor Destroy; override;
    function Consume(const Event: TRuneHostEvent): TRuneProjectionDecision;
  end;

constructor TProjectionProbe.Instantiate(N: Integer; D: TRuneHostController);
begin
  inherited Create(nil);
  Id := N;
  Doc := D
end;

procedure TProjectionProbe.BeforeDestruction;
begin
  if VetoFree then
    raise Exception.Create('Projection fixture vetoes disposal');
  inherited
end;

procedure TProjectionProbe.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if RaiseInOwnershipNotice and (AComponent = Self) and (Operation in [opInsert, opRemove]) then
    raise Exception.Create('The private slot must not broadcast provisional ownership to the receiver');
  inherited
end;

procedure TProjectionProbe.ValidateContainer(AComponent: TComponent);
begin
  if TryOwnerOnReserve then
  begin
    try
      Doc.Press('Projected')
    except
      on ERuneBridgeBusyError do
        Inc(ProjectionReentry)
    end;
  end;
  inherited ValidateContainer(AComponent);
end;

destructor TProjectionProbe.Destroy;
var
  Fault: Boolean;
begin
  Inc(ProjectionDisposed[Id]);
  Fault := RaiseWhenRetired;
  if TryOwnerWhenRetired then
    try
      Doc.SetTheme(rtmDark)
    except
      on ERuneBridgeBusyError do
        Inc(ProjectionReentry)
    end;
  inherited Destroy;
  if Fault then
    raise Exception.Create('Projection fixture disposal error');
end;

function TProjectionProbe.Consume(const Event: TRuneHostEvent): TRuneProjectionDecision;
var
  Candidate: TProjectionProbe;
  Guard: Boolean;
begin
  Inc(ProjectionVisited[Id]);
  if Event.Kind <> 'press' then
    Exit(rpdUnclaimed);
  if Event.ControlId = 'Blocked' then
    Exit(rpdRejected);
  if Event.ControlId = 'Fails' then
    raise Exception.Create('Projection fixture handler error');
  if Event.ControlId <> 'Projected' then
    Exit(rpdUnclaimed);
  if TryNested then
  begin
    Candidate := TProjectionProbe.Instantiate(12, Doc);
    Guard := False;
    try
      try
        Doc.LoadProjectedTree('{}', Candidate, Candidate.Consume)
      except
        on ERuneBridgeBusyError do
          Guard := True
      end;
      Need(Guard and (Candidate.Owner = nil), 'in-callback load declined without taking caller ownership');
    finally
      Candidate.Free
    end;
  end;
  Inc(ProjectionHandled[Id]);
  Result := rpdHandled;
end;

type
  TProjectedRawGuard = record
    Doc: TRuneHostController;
    CloseBusy, FreeBusy, Failed: Boolean end;
    PProjectedRawGuard = ^TProjectedRawGuard;
    procedure ProjectionRawGuard(Ctx: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;

  var
    V: PProjectedRawGuard;

  begin
    V := PProjectedRawGuard(Ctx);
    try
      try
        V.Doc.Close
      except
        on ERuneBridgeBusyError do
          V.CloseBusy := True
      end;
      try
        V.Doc.Free
      except
        on ERuneBridgeBusyError do
          V.FreeBusy := True
      end;
    except
      V.Failed := True
    end;
  end;

  procedure ExerciseProjectionDispatch;

  const
    ProjectionTree = '{"kind":"form","name":"root","w":480,"h":230,"children":[' + '{"kind":"button","name":"Projected","text":"Apply"},' + '{"kind":"button","name":"Blocked","text":"Block"},' +
      '{"kind":"button","name":"Fails","text":"Fail"},' + '{"kind":"button","name":"Loose","text":"Fallback"},' + '{"kind":"ribbon","name":"Tools","w":450,"h":120}]}';

  var
    C, D: TRuneHostController;
    A, B, Old, Q, Parent: TProjectionProbe;
    P: TProbe;
    L: TRuneHostLease;
    H: PRuneHost;
    Gate: Boolean;
    Serial: UInt64;
    Stream: TMemoryStream;
    Bytes: UTF8String;
    N, Base: Integer;
    Raw: PRuneHost;
    G: TProjectedRawGuard;

  begin
    C := TRuneHostController.Create(nil);
    D := TRuneHostController.Create(nil);
    P := TProbe.Create(nil);
    A := nil;
    B := nil;
    Q := nil;
    Parent := nil;
    try
      C.OnControlEvent := P.Miss;
      D.OnControlEvent := P.Miss;
      A := TProjectionProbe.Instantiate(1, C);
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      Old := A;
      A := nil;
      Need((Old.Owner <> nil) and C.HasTree, 'projection receiver is exclusively owned after commit');
      C.Press('Projected');
      Need((ProjectionHandled[1] = 1) and (P.Fallbacks = 0), 'native press reaches typed projection exactly once');
      C.Press('Loose');
      Need(P.Fallbacks = 1, 'unclaimed event reaches existing fallback');
      N := ProjectionVisited[1];
      C.Press('Blocked');
      Need((ProjectionVisited[1] = N + 1) and (P.Fallbacks = 1), 'rejected projected event does not leak to fallback');
      Gate := False;
      try
        C.Press('Fails')
      except
        on E: ERuneDispatchError do
          Gate := (E.ControlName = 'Fails') and (E.CauseClass = 'Exception')
      end;
      Need(Gate and (P.Fallbacks = 1), 'projected callback exception retained once and does not route twice');
      C.CheckCallbackError;
      C.RegisterHandler('Projected', 'press', P.Miss);
      N := ProjectionVisited[1];
      C.Press('Projected');
      Need((ProjectionVisited[1] = N) and (P.Fallbacks = 2), 'explicit exact registration wins over projection without replacement');
      C.Unregister('Projected', 'press');
      C.Press('Projected');
      Need(ProjectionHandled[1] = 2, 'removing only explicit override restores typed route');
      C.Ribbon('Tools').LoadXml(Xml);
      C.SetRibbonHandler('Tools', rhAction, P.Ribbon);
      H := C.BeginAttach(L);
      try
        N := ProjectionVisited[1];
        CheckRune('actual projected Ribbon precedence', rune_bridge_emit_test_event(H, 'Tools', 'ribbon_action', PAnsiChar(UTF8String(RibbonEvent))));
        C.CheckCallbackError;
        Need((P.RibbonCount = 1) and (ProjectionVisited[1] = N), 'installed Ribbon action still precedes projected dispatch');
        Q := TProjectionProbe.Instantiate(2, C);
        Gate := False;
        try
          C.LoadProjectedTree(ProjectionTree, Q, Q.Consume)
        except
          on ERuneBridgeBusyError do
            Gate := True
        end;
        Need(Gate and (Q.Owner = nil), 'active native presentation preserves caller and current component');
      finally
        C.EndAttach(L)
      end;
      Serial := C.Generation;
      Gate := False;
      Q.RaiseInOwnershipNotice := True;
      try
        C.LoadProjectedTree('{broken', Q, Q.Consume)
      except
        on ERuneError do
          Gate := True
      end;
      Need(ProjectionDisposed[2] = 0, 'declined candidate is NEVER consumed even if its component notification would raise');
      Need(Gate and (Q.Owner = nil) and (C.Generation = Serial) and (ProjectionDisposed[1] = 0), 'native parser rejected tree atomically and returned candidate to caller');
      C.Press('Projected');
      Need(ProjectionHandled[1] = 3, 'previous live native generation still dispatches after failed replacement');
      Gate := False;
      try
        C.LoadProjectedTree(ProjectionTree, Q, Old.Consume)
      except
        on ERuneProtocolError do
          Gate := True
      end;
      Need(Gate and (Q.Owner = nil) and (C.Generation = Serial), 'foreign method address is not accepted as the owning receiver');
      Gate := False;
      try
        C.LoadProjectedTree(ProjectionTree, Q, nil)
      except
        on ERuneProtocolError do
          Gate := True
      end;
      Need(Gate and (Q.Owner = nil), 'nil consumer method rejected without transfer');
      Gate := False;
      try
        C.LoadProjectedTree(ProjectionTree, nil, Q.Consume)
      except
        on ERuneProtocolError do
          Gate := True
      end;
      Need(Gate and (Q.Owner = nil), 'nil component rejected without taking any other receiver');
      Gate := False;
      try
        D.LoadProjectedTree(ProjectionTree, Old, Old.Consume)
      except
        on ERuneProtocolError do
          Gate := True
      end;
      Need(Gate and not D.HasTree and (Old.Owner <> nil), 'same receiver cannot be shared across documents');
      Q.TryNested := True;
      Q.TryOwnerOnReserve := True;
      Old.TryOwnerWhenRetired := True;
      C.LoadProjectedTree(ProjectionTree, Q, Q.Consume);
      Old := Q;
      Q := nil;
      Need((ProjectionDisposed[1] = 1) and (ProjectionReentry = 2) and (C.Generation <> Serial), 'ownership notifications cannot reenter, and successful replacement retires its old receiver once');
      C.Press('Projected');
      Need((ProjectionHandled[2] = 1) and (ProjectionHandled[1] = 3), 'new generation receives first press, not the former one');
      B := TProjectionProbe.Instantiate(3, D);
      D.LoadProjectedTree(ProjectionTree, B, B.Consume);
      B := nil;
      D.Press('Projected');
      Need((ProjectionHandled[3] = 1) and (ProjectionHandled[2] = 1), 'same identifiers in different documents remain isolated');
      // A buggy external owner freeing the adopted receiver cannot produce a dangling callback.
      // The complete dead binding is fail-closed until the next successful load.
      Base := P.Fallbacks;
      N := ProjectionVisited[2];
      Old.Destroying;
      C.Press('Loose');
      Need((ProjectionVisited[2] = N) and (P.Fallbacks = Base), 'destroying recipient fails closed before opRemove is delivered');
      Old.Free;
      C.Press('Loose');
      Need((ProjectionDisposed[2] = 1) and (P.Fallbacks = Base), 'early external free cannot dispatch a stale receiver or silently reroute its data');
      C.RegisterHandler('Loose', 'press', P.Miss);
      C.Press('Loose');
      Need(P.Fallbacks = Base + 1, 'explicit exact handler is preserved even after surprise retirement');
      C.Unregister('Loose', 'press');
      C.LoadTree(ProjectionTree);
      C.Press('Loose');
      Need(P.Fallbacks = Base + 2, 'plain tree clears stale projection and leaves fallback installed');
      A := TProjectionProbe.Instantiate(4, C);
      A.RaiseWhenRetired := True;
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      A := nil;
      A := TProjectionProbe.Instantiate(5, C);
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      A := nil;
      Gate := False;
      try
        C.CheckCallbackError
      except
        on E: ERuneDispatchError do
          Gate := E.EventKind = 'projection_dispose'
      end;
      Need(Gate and (ProjectionDisposed[4] = 1), 'a faulty old destructor is reported only after the new transfer commits');
      C.Press('Projected');
      Need(ProjectionHandled[5] = 1, 'faulty retired destructor never rolls back or erases the accepted new route');
      Stream := TMemoryStream.Create;
      try
        Bytes := UTF8String(ProjectionTree);
        Stream.WriteBuffer(Bytes[1], Length(Bytes));
        Stream.Position := 0;
        C.LoadTree(Stream)
      finally
        Stream.Free
      end;
      Base := P.Fallbacks;
      C.Press('Projected');
      Need((ProjectionDisposed[5] = 1) and (P.Fallbacks = Base + 1), 'successful stream replacement also retires projected generation');
      G := Default (TProjectedRawGuard);
      G.Doc := D;
      Serial := D.Generation;
      Raw := rune_host_create(@ProjectionRawGuard, @G);
      Need(Raw <> nil, 'create unrelated real native callback host');
      try
        CheckRune('foreign checked projection destroy', rune_bridge_emit_test_event(Raw, 'external', 'press', '{}'))
      finally
        CheckRune('release independent raw callback host', rune_host_destroy(Raw))
      end;
      Need(G.CloseBusy and G.FreeBusy and not G.Failed and (D.Generation = Serial) and (ProjectionDisposed[3] = 0), 'native BUSY preserves exact current adopted projection');
      D.Press('Projected');
      Need(ProjectionHandled[3] = 2, 'same typed projection still handles after native checked BUSY');
      D.Close;
      Need(ProjectionDisposed[3] = 1, 'explicit close destroys accepted projection exactly once');
      D.Close;
      Need(ProjectionDisposed[3] = 1, 'idempotent Close does not reclaim receiver twice');
      A := TProjectionProbe.Instantiate(8, C);
      A.VetoFree := True;
      Old := A;
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      A := nil;
      A := TProjectionProbe.Instantiate(9, C);
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      A := nil;
      Need((ProjectionDisposed[8] = 0) and (Old.Owner <> nil), 'a BeforeDestruction veto retains a live component owner after new commit');
      Gate := False;
      try
        C.CheckCallbackError
      except
        on E: ERuneDispatchError do
          Gate := E.EventKind = 'projection_dispose'
      end;
      Need(Gate, 'observable post-commit retirement veto');
      C.Press('Projected');
      Need(ProjectionHandled[9] = 1, 'new generation still handles despite retired receiver veto');
      A := TProjectionProbe.Instantiate(10, C);
      Serial := C.Generation;
      Gate := False;
      try
        C.LoadProjectedTree(ProjectionTree, A, A.Consume)
      except
        on E: Exception do
          Gate := Pos('vetoes disposal', E.Message) > 0
      end;
      Need(Gate and (A.Owner = nil) and (C.Generation = Serial) and (ProjectionDisposed[9] = 0), 'one pending veto blocks a second replacement before claiming caller resources or live tree');
      Gate := False;
      try
        C.Free
      except
        on E: Exception do
          Gate := Pos('vetoes disposal', E.Message) > 0
      end;
      Need(Gate and (Old.Owner <> nil) and C.HasTree, 'BeforeDestruction preserves controller and current native tree during a prior veto');
      Old.VetoFree := False;
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      Old := A;
      A := nil;
      Need((ProjectionDisposed[8] = 1) and (ProjectionDisposed[9] = 1), 'retry retires both generations once in order');
      Old.VetoFree := True;
      Gate := False;
      try
        C.Close
      except
        on ERuneBridgeBusyError do
          Gate := True
      end;
      Need(Gate and (Old.Owner <> nil) and (ProjectionDisposed[10] = 0) and not C.HasTree, 'new veto during Close retains receiver after checked native host was closed');
      Gate := False;
      try
        C.CheckCallbackError
      except
        on E: ERuneDispatchError do
          Gate := E.EventKind = 'projection_dispose'
      end;
      Need(Gate, 'close-phase veto diagnostic is retained');
      Old.VetoFree := False;
      C.Close;
      Need(ProjectionDisposed[10] = 1, 'retry Close releases final vetoed receiver exactly once');
      A := TProjectionProbe.Instantiate(6, C);
      C.LoadProjectedTree(ProjectionTree, A, A.Consume);
      A := nil;
      C.Free;
      C := nil;
      Need(ProjectionDisposed[6] = 1, 'ordinary controller destruction retires last live receiver');
      Parent := TProjectionProbe.Instantiate(7, nil);
      C := TRuneHostController.Create(Parent);
      Gate := False;
      try
        C.LoadProjectedTree(ProjectionTree, Parent, Parent.Consume)
      except
        on ERuneProtocolError do
          Gate := True
      end;
      Need(Gate and (Parent.Owner = nil) and (C.Owner = Parent) and not C.HasTree, 'adopting a controller ancestor is rejected without ownership cycle');
    finally
      A.Free;
      B.Free;
      Q.Free;
      C.Free;
      D.Free;
      P.Free;
      Parent.Free
    end;
  end;
