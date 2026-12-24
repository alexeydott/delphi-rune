// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneClaimedHostTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
  RuneBridge, RuneErrors, RuneHostController, RuneControls, RuneRichControls;

const
  Tree = '{"kind":"form","name":"root","w":300,"h":200,"children":[' + '{"kind":"button","name":"Action","text":"Action"},' + '{"kind":"button","name":"Other","text":"Other"},' +
    '{"kind":"button","name":"Loose","text":"Loose"},' + '{"kind":"edit","name":"Value","text":"Initial"}]}';

var
  Checks, Handled, Visited, DisposalCount, Refreshes, Guards, Exact, Fallback, Signals: Integer;

procedure Need(Ok: Boolean; const Why: string);
begin
  Inc(Checks);
  if not Ok then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Why){$ELSE}Why{$ENDIF})
end;

function Key(const Id, Kind: string): TRuneRouteKey;
begin
  Result.ControlId := Id;
  Result.Kind := Kind
end;

type
  TProbe = class(TComponent)
  public
    Doc, Other: TRuneHostController;
    Lease: TRuneHostLease;
    Unclaim, Fail, RaiseRefresh, RemoveDuringRefresh, InsideEvent, DeferOnly: Boolean;
    constructor Make(C: TRuneHostController);
    destructor Destroy; override;
    function Route(const E: TRuneHostEvent): TRuneProjectionDecision;
    procedure Refresh(Sender: TObject);
    procedure ExactEvent(Sender: TObject; const E: TRuneHostEvent);
    procedure FallbackEvent(Sender: TObject; const E: TRuneHostEvent);
    procedure Ordinary(Sender: TObject; const E: TRuneControlEvent);
    procedure Rich(Sender: TObject; const E: TRuneRichEvent);
    procedure Signal(Sender: TObject);
  end;

constructor TProbe.Make(C: TRuneHostController);
begin
  inherited Create(nil);
  Doc := C
end;

destructor TProbe.Destroy;
begin
  Inc(DisposalCount);
  inherited
end;

function TProbe.Route(const E: TRuneHostEvent): TRuneProjectionDecision;
begin
  Inc(Visited);
  if Fail then
    raise Exception.Create('fixture event error');
  if Unclaim then
    Exit(rpdUnclaimed);
  if InsideEvent then
    Doc.RefreshProjection;
  Inc(Handled);
  Result := rpdHandled;
end;

procedure TProbe.Refresh(Sender: TObject);
begin
  Need(Sender = Doc, 'refresh sender is controller');
  Need(Doc.CallbackActive and RuneHostCallbackActive, 'refresh is a protected controller callback');
  Inc(Refreshes);
  if DeferOnly then
  begin
    Doc.DeferErrorSignal(Lease);
    Exit
  end;
  if RaiseRefresh then
    raise Exception.Create('fixture refresh error');
  try
    Doc.RefreshProjection
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Doc.Press('Action')
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Doc.LoadTree(Tree)
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Doc.Close
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Doc.Free
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Other.Close
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  try
    Other.Press('Action')
  except
    on ERuneBridgeBusyError do
      Inc(Guards)
  end;
  if Doc.Attached then
    try
      Doc.EndAttach(Lease)
    except
      on ERuneBridgeBusyError do
        Inc(Guards)
    end;
  Doc.SetText('Other', 'Refreshed');
  Doc.PatchEditJson('Value', '{"rev":12,"text":"Refreshed","caret":5}');
  Need(Pos('"text":"Refreshed"', Doc.ReadEditJson('Value')) > 0, 'quiet edit patch available in refresh');
  if RemoveDuringRefresh then
    Owner.RemoveComponent(Self);
end;

procedure TProbe.ExactEvent(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Exact)
end;

procedure TProbe.FallbackEvent(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Fallback)
end;

procedure TProbe.Ordinary(Sender: TObject; const E: TRuneControlEvent);
begin
  Inc(Exact)
end;

procedure TProbe.Rich(Sender: TObject; const E: TRuneRichEvent);
begin
  Inc(Exact)
end;

procedure TProbe.Signal(Sender: TObject);
begin
  Need(Doc.CallbackActive, 'error notification stays within lifecycle guard');
  Inc(Signals)
end;

type
  TWrongThread = class(TThread)
  public
    Doc: TRuneHostController;
    Count: Integer;
    procedure Execute; override;
  end;

procedure TWrongThread.Execute;
begin
  try
    Doc.RefreshProjection
  except
    on ERuneBridgeThreadError do
      Inc(Count)
  end;
  try
    Doc.ReadEditJson('Value')
  except
    on ERuneBridgeThreadError do
      Inc(Count)
  end;
  try
    Doc.PatchEditJson('Value', '{}')
  except
    on ERuneBridgeThreadError do
      Inc(Count)
  end;
end;

procedure ExerciseClaims;
var
  C: TRuneHostController;
  A, Probe, Current: TProbe;
  Claims: TRuneRouteKeys;
  G: UInt64;
  OldVisited, OldDisposalCount: Integer;
  Gate: Boolean;
  L: TRuneHostLease;
  H: PRuneHost;
begin
  C := TRuneHostController.Create(nil);
  Probe := TProbe.Make(C);
  A := nil;
  try
    C.LoadTree(Tree);
    C.OnControlEvent := Probe.FallbackEvent;
    C.RegisterHandler('Action', 'press', Probe.ExactEvent);
    G := C.Generation;
    A := TProbe.Make(C);
    Gate := False;
    try
      C.LoadClaimedTree(Tree, A, A.Route, [Key('Action', 'press')])
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil) and (C.Generation = G), 'prior exact route collision is non-destructive');
    C.Press('Action');
    Need(Exact = 1, 'prior exact route preserved');
    C.Unregister('Action', 'press');
    Gate := False;
    try
      C.LoadClaimedTree(Tree, A, A.Route, [Key('Action', 'press'), Key('Other', 'press'), Key('Action', 'press')])
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil) and (C.Generation = G), 'duplicate keys rejected before publication');
    Gate := False;
    try
      C.LoadClaimedTree(Tree, A, A.Route, [Key('Action' + #0, 'press')])
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil), 'invalid identifier rejected');
    Gate := False;
    try
      C.LoadClaimedTree(Tree, A, A.Route, [Key('Action', 'ribbon_action')])
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil), 'Ribbon namespace reserved');
    SetLength(Claims, 3);
    Claims[0] := Key('Value', 'control_change');
    Claims[1] := Key('Action', 'press');
    Claims[2] := Key('Value', 'control_status');
    C.RegisterHandler('Other', 'press', Probe.ExactEvent);
    C.LoadClaimedTree(Tree, A, A.Route, Claims);
    Current := A;
    A := nil;
    G := C.Generation;
    Claims[1] := Key('Other', 'press');
    SetLength(Claims, 0); // caller must not mutate the published key set
    C.Press('Action');
    Need((Handled = 1) and (Visited = 1), 'real native press delivered only once to copied claim');
    C.Press('Other');
    Need((Exact = 2) and (Visited = 1), 'unrelated exact route survives');
    C.Press('Loose');
    Need((Fallback = 1) and (Visited = 1), 'unclaimed ID reaches fallback');
    Gate := False;
    try
      C.RegisterHandler('Action', 'press', Probe.ExactEvent)
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'later raw override rejected');
    Gate := False;
    try
      C.RegisterOrdinary('Value', 'control_change', Probe.Ordinary)
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'later ordinary override rejected');
    Gate := False;
    try
      C.RegisterRich('Value', 'control_status', Probe.Rich)
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'later rich override rejected');
    C.Unregister('Action', 'press');
    C.Press('Action');
    Need(Handled = 2, 'Unregister cannot remove a claimed key');
    Current.Unclaim := True;
    C.Press('Action');
    Need((Visited = 3) and (Handled = 2) and (Fallback = 1), 'claimed unclaimed response is fail closed');
    Current.Unclaim := False;
    H := C.BeginAttach(L);
    try
      CheckRune('test distinct case kind', rune_bridge_emit_test_event(H, 'Action', 'PRESS', '{}'));
      Need((Visited = 3) and (Fallback = 2), 'wire kind is exact and case sensitive');
      CheckRune('test distinct case identifier', rune_bridge_emit_test_event(H, 'action', 'press', '{}'));
      Need((Visited = 3) and (Fallback = 3), 'claimed wire ID is exact and case sensitive');
      CheckRune('test claimed rich key routing', rune_bridge_emit_test_event(H, 'Value', 'control_change', '{}'));
      Need((Visited = 4) and (Handled = 3), 'claimed non-press key routes as declared');
    finally
      C.EndAttach(L)
    end;
    A := TProbe.Make(C);
    OldDisposalCount := DisposalCount;
    Gate := False;
    try
      C.LoadClaimedTree('{broken', A, A.Route, [Key('Action', 'press')])
    except
      on ERuneBridgeError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil) and (C.Generation = G) and (DisposalCount = OldDisposalCount), 'failed native load leaves prior claim and receiver intact');
    C.Press('Action');
    Need(Handled = 4, 'prior generation continues dispatch');
    Gate := False;
    try
      C.RefreshProjection
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'claimed tree is not a source projection');
    Current.Owner.RemoveComponent(Current);
    Current.Free;
    OldVisited := Visited;
    C.Press('Action');
    Need((Visited = OldVisited) and (Fallback = 3), 'lost receiver retains only its claim tombstone');
    C.Press('Loose');
    Need(Fallback = 4, 'lost claim receiver cannot swallow unrelated events');
    Gate := False;
    try
      C.RegisterHandler('Action', 'press', Probe.ExactEvent)
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'lost generation keeps its reservation');
    C.LoadTree(Tree);
    Need(C.Generation <> G, 'ordinary replacement advances generation');
    C.RegisterHandler('Action', 'press', Probe.ExactEvent);
    C.Press('Action');
    Need(Exact = 3, 'successful replacement releases claims');
    C.Close;
    Need(not C.HasTree, 'normal close releases tree');
  finally
    A.Free;
    C.Free;
    Probe.Free
  end;
end;

procedure ExerciseRefresh;
var
  C, D: TRuneHostController;
  A, Probe, Current: TProbe;
  Gate: Boolean;
  G: UInt64;
  H: PRuneHost;
  W: TWrongThread;
  Prior: Integer;
begin
  C := TRuneHostController.Create(nil);
  D := TRuneHostController.Create(nil);
  Probe := TProbe.Make(C);
  A := nil;
  try
    C.LoadTree(Tree);
    D.LoadTree(Tree);
    G := C.Generation;
    A := TProbe.Make(C);
    A.Other := D;
    Gate := False;
    try
      C.LoadProjectedTree(Tree, A, A.Route, nil, Probe.Refresh)
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (A.Owner = nil) and (C.Generation = G), 'foreign refresh method rejected before native load');
    C.LoadProjectedTree(Tree, A, A.Route, nil, A.Refresh);
    Current := A;
    A := nil;
    G := C.Generation;
    W := TWrongThread.Create(True);
    try
      W.Doc := C;
      W.Start;
      W.WaitFor;
      Need(W.Count = 3, 'owner-thread checks on all new refresh/edit methods')
    finally
      W.Free
    end;
    H := C.BeginAttach(Current.Lease);
    Need(H <> nil, 'fixture holds a real native lease');
    try
      C.RefreshProjection;
      Need((Refreshes = 1) and (Guards = 8) and C.Attached and (C.Generation = G), 'refresh prevents transitions and leaves lease intact');
      Need(not C.CallbackActive and not RuneHostCallbackActive, 'guard unwinds normally');
      Need(Pos('"text":"Refreshed"', C.ReadEditJson('Value')) > 0, 'quiet patch survived refresh');
      Gate := False;
      try
        C.PatchEditJson('Value', '{"rev":11,"text":"Stale"}')
      except
        on E: ERuneBridgeError do
          Gate := E.Status = RUNE_STALE
      end;
      Need(Gate and (Pos('"text":"Refreshed"', C.ReadEditJson('Value')) > 0), 'stale edit raises exact status without replacing authoritative value');
      Current.RaiseRefresh := True;
      Gate := False;
      try
        C.RefreshProjection
      except
        on E: Exception do
          Gate := Pos('fixture refresh error', E.Message) > 0
      end;
      Need(Gate and not C.CallbackActive and C.Attached, 'refresh exception unwinds guard without detach');
      Current.RaiseRefresh := False;
      Current.InsideEvent := True;
      Prior := Refreshes;
      C.Press('Action');
      Need((Refreshes = Prior + 1) and not C.CallbackActive, 'explicit refresh inside native dispatch allows quiet patches');
      Current.InsideEvent := False;
      Current.Fail := True;
      C.SetDeferredErrorSignal(Current.Lease, Current.Signal);
      CheckRune('fixture retains callback error', rune_bridge_emit_test_event(H, 'Action', 'press', '{}'));
      Need(Signals = 1, 'one pending error notification');
      Current.DeferOnly := True;
      C.RefreshProjection;
      Need(Signals = 2, 'protected refresh drains its deferred transport after unwinding');
      Gate := False;
      try
        C.CheckCallbackError
      except
        on ERuneDispatchError do
          Gate := True
      end;
      Need(Gate, 'original callback error retained through refresh');
      C.CheckCallbackError;
      Current.DeferOnly := False;
      Current.Fail := False;
      C.SetDeferredErrorSignal(Current.Lease, nil);
    finally
      C.EndAttach(Current.Lease)
    end;
    Current.RemoveDuringRefresh := True;
    Gate := False;
    try
      C.RefreshProjection
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate and (Current.Owner = nil) and not C.CallbackActive, 'lost receiver during refresh detected safely');
    Current.Free;
    Gate := False;
    try
      C.RefreshProjection
    except
      on ERuneProtocolError do
        Gate := True
    end;
    Need(Gate, 'lost receiver cannot refresh again');
    C.LoadTree(Tree);
    C.Press('Action');
    Need(not C.CallbackActive, 'controller reusable after lost projection');
  finally
    A.Free;
    C.Free;
    D.Free;
    Probe.Free
  end;
end;

begin
  try
    ExerciseClaims;
    ExerciseRefresh;
    Writeln('RuneClaimedHostTests: PASS (', Checks, ' checks)')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end;
  end;

end.
