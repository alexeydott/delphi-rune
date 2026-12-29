// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneIntegratedDetailTreeLane;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableHeaderModel,RuneIntegratedHeaderModel;
type
  /// <summary>Result of one passive registered transport status attempt; unknown is not denial.</summary>
  TRuneDetailTreeStatus=(rdtsUnknown,rdtsOK,rdtsDenied);
  /// <summary>Passive family drain outcome, including retained cleanup and busy state.</summary>
  TRuneDetailTreeDrain=(rdtdDisabled,rdtdIdle,rdtdWaiting,rdtdMounted,rdtdCleanupPending,rdtdBusy);
  /// <summary>Internal passive owner-port seam bound to exact existing root receiver, owner thread and registered native transport.</summary>
  /// <remarks>No provider in callback, no message pump, source mutation or second root writer. Status is not actual readback.</remarks>
  TRuneDetailTreeOwnerPort=class abstract
  public
    /// <summary>Check exact creating owner thread; this is not a current receipt proof.</summary>
    function OwnerThread:Boolean;virtual;abstract;
    /// <summary>Check existing owner turn is current and outside native callback.</summary>
    function OwnerTurn:Boolean;virtual;abstract;
    /// <summary>Local true actor callback identity only; implementation must not query native or source from callback.</summary>
    function CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;virtual;
    /// <summary>Local exact ignored event custody only, not caller-created positive token.</summary>
    function IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;virtual;
    /// <summary>Observe exact complete already-adopted root owner state and relation catalogue, default deny.</summary>
    function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
      out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Reattest full current root owner state including actual adopted Pair and current relation catalogue.</summary>
    function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Read-only provider attestation of an actual retained passive branch; no second child read.</summary>
    function BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>One posted natural synchronous borrow for an exact native-issued token; default denies.</summary>
    function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
      out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Read exact receipt or scope-specific native state without performing a source effect.</summary>
    function NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;virtual;abstract;
    /// <summary>Read exact native child observation for supplied token or receipt.</summary>
    function NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;virtual;abstract;
    /// <summary>Submit one typed status operation to the existing registered receiver.</summary>
    function NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;virtual;abstract;
    /// <summary>Exact host-side local custody release after independently verified native terminal ACK; no new native effect.</summary>
    function FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;virtual;
  end;
  /// <summary>One isolated passive C2 family lane belonging to one existing owner controller. No public/native activation.</summary>
  TRuneIntegratedDetailTreeLane=class
  private
    FPort:TRuneDetailTreeOwnerPort;
    FTracking,FEnabled,FBusy,FClosing,FProblem,FEnableAttempted,FDisableAttempted:Boolean;
    FEnableStatus:TRuneDetailTreeStatus;
    FScope:TRuneIntegratedScope;
    FPair:TRuneIntegratedPairStamp;
    FRegistry:UInt64;
    FRootHeader:TRuneHeaderSnapshot;
    FRootBody:TRuneIntegratedBodyValue;
    FRootRelations:TRuneIntegratedDetailRelations;
    FCount:Integer;
    FMounts:array[0..3]of TRuneIntegratedDetailTreeChild;
    FHasToken,FNegative,FBeginAttempted,FBeginOK,FNativeBorrowSeen,FLocalBorrow,FLocalStarted,FLocalReturned,
      FProviderCalled,FProviderGood,FCancelAttempted,FReturnedAttempted,FResolveAttempted,FRejectAttempted,FAdoptAttempted,FDiscardAttempted:Boolean;
    FToken:TRuneIntegratedDetailTreeToken;
    FChildHeader:TRuneHeaderSnapshot;
    FChildBody:TRuneIntegratedBodyValue;
    FChildRelations:TRuneIntegratedDetailRelations;
    FPublication:TRuneIntegratedDetailTreePublication;
    FPrepared:TRuneIntegratedDetailTreeChild;
    FTerminal,FLastAck:TRuneIntegratedDetailTreeTerminal;
    FAckAttempted,FHostFinishAttempted,FCollapseAttempted:Boolean;
    FCollapse:TRuneIntegratedDetailTreePublication;
    function SourceTurn:Boolean;
    function ReadState(out State:TRuneIntegratedDetailTreeState):Boolean;
    function Status(const Request:TRuneIntegratedDetailTreeRequest;var Attempted:Boolean):TRuneDetailTreeStatus;
    function TokenStatus(Kind:TRuneIntegratedDetailTreeRequestKind;var Attempted:Boolean):TRuneDetailTreeStatus;
    function PublicationStatus(Kind:TRuneIntegratedDetailTreeRequestKind;var Attempted:Boolean):TRuneDetailTreeStatus;
    function RootCurrent:Boolean;
    function ParentCurrent(const Token:TRuneIntegratedDetailTreeToken;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue):Boolean;
    function MountIndex(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
    function LedgerMatches(const State:TRuneIntegratedDetailTreeState;Added,Removed:Integer):Boolean;
    function LastAckCurrent(const State:TRuneIntegratedDetailTreeState):Boolean;
    function ReconcileEnable(const State:TRuneIntegratedDetailTreeState):Boolean;
    function ReconcileDisable(const State:TRuneIntegratedDetailTreeState):Boolean;
    function LoadBorrow(const State:TRuneIntegratedDetailTreeState):Boolean;
    function ReadPrepared(const State:TRuneIntegratedDetailTreeState):Boolean;
    function RecognizeTerminal(const State:TRuneIntegratedDetailTreeState):Boolean;
    function FinishAck(const State:TRuneIntegratedDetailTreeState):Boolean;
    function StartCollapse:Boolean;
    function PumpCore:TRuneDetailTreeDrain;
    procedure ResetLoad;
    procedure ResetFamily;
    function Debt:TRuneDetailTreeDrain;
  public
    /// <summary>Create this lane with its existing owner port; does not establish a native family.</summary>
    constructor Create(Port:TRuneDetailTreeOwnerPort);
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Explicit root opt-in; exact fresh disabled readback, no C1, no fallback, real native readiness required by Port.</summary>
    function Enable(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Only the registered native event receiver may call this copy-only ingress.</summary>
    function Capture(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Actual copied ignored event, accepted by the same port as negative-only; never calls provider.</summary>
    function CaptureNegative(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Posted owner turn only; exact one-attempt status/readback, bounded progress.</summary>
    function Pump:TRuneDetailTreeDrain;
    /// <summary>Local close latch only, no query-time side effect or native/provider work.</summary>
    procedure RequestClose;
    /// <summary>Return whether lane still tracks registration, mounted state or outstanding custody.</summary>
    function Tracking:Boolean;
    /// <summary>Return whether this lane is currently enabled.</summary>
    function Enabled:Boolean;
    /// <summary>Return whether unresolved local or native custody still needs settlement.</summary>
    function CleanupPending:Boolean;
    /// <summary>Return count of locally tracked mounted branches.</summary>
    function MountedCount:Integer;
    /// <summary>Return whether lane still owns a local provider borrow.</summary>
    function LocalBorrowActive:Boolean;
  end;
implementation
function TRuneDetailTreeOwnerPort.CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=False end;
function TRuneDetailTreeOwnerPort.IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=False end;
function TRuneDetailTreeOwnerPort.ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
 out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False end;
function TRuneDetailTreeOwnerPort.RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
begin Result:=False end;
function TRuneDetailTreeOwnerPort.BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
begin Result:=False end;
function TRuneDetailTreeOwnerPort.ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False end;
function TRuneDetailTreeOwnerPort.FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;
begin Result:=False end;
constructor TRuneIntegratedDetailTreeLane.Create(Port:TRuneDetailTreeOwnerPort);
begin inherited Create;if Port=nil then raise ERuneProtocolError.Create('C2 owner port required');FPort:=Port end;
procedure TRuneIntegratedDetailTreeLane.BeforeDestruction;
begin
 if FTracking or FBusy or FLocalBorrow then raise ERuneProtocolError.Create('C2 owner lane must retire exactly before destruction');
 inherited
end;
function TRuneIntegratedDetailTreeLane.Tracking:Boolean;
begin Result:=FTracking or FBusy end;
function TRuneIntegratedDetailTreeLane.Enabled:Boolean;
begin Result:=FEnabled end;
function TRuneIntegratedDetailTreeLane.CleanupPending:Boolean;
begin Result:=FBusy or(FTracking and(FProblem or FClosing or FHasToken or FTerminal.Valid or FEnableAttempted or FDisableAttempted or FCollapseAttempted))end;
function TRuneIntegratedDetailTreeLane.MountedCount:Integer;
begin Result:=FCount end;
function TRuneIntegratedDetailTreeLane.LocalBorrowActive:Boolean;
begin Result:=FLocalBorrow end;
function TRuneIntegratedDetailTreeLane.SourceTurn:Boolean;
begin try Result:=FPort.OwnerThread and FPort.OwnerTurn and not FLocalBorrow except Result:=False end end;
function TRuneIntegratedDetailTreeLane.ReadState(out State:TRuneIntegratedDetailTreeState):Boolean;
begin
 State:=Default(TRuneIntegratedDetailTreeState);Result:=False;if not FTracking or not SourceTurn then Exit;
 try Result:=FPort.NativeState(FScope,State)and State.MatchesBinding(FScope,FPair)
 except Result:=False end
end;
function TRuneIntegratedDetailTreeLane.Status(const Request:TRuneIntegratedDetailTreeRequest;var Attempted:Boolean):TRuneDetailTreeStatus;
begin
 Result:=rdtsUnknown;if Attempted or not FTracking or not SourceTurn then Exit;
 try Request.Validate;if Request.ReadOnly or not Request.RootScope.Matches(FScope)then Exit;
  Attempted:=True;Result:=FPort.NativeStatus(Request)
 except Result:=rdtsUnknown end
end;
function TRuneIntegratedDetailTreeLane.TokenStatus(Kind:TRuneIntegratedDetailTreeRequestKind;var Attempted:Boolean):TRuneDetailTreeStatus;
var R:TRuneIntegratedDetailTreeRequest;
begin R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=Kind;R.Token:=FToken;Result:=Status(R,Attempted)end;
function TRuneIntegratedDetailTreeLane.PublicationStatus(Kind:TRuneIntegratedDetailTreeRequestKind;var Attempted:Boolean):TRuneDetailTreeStatus;
var R:TRuneIntegratedDetailTreeRequest;
begin R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=Kind;R.Publication:=FPublication;Result:=Status(R,Attempted)end;
function TRuneIntegratedDetailTreeLane.RootCurrent:Boolean;
begin Result:=False;if not SourceTurn then Exit;
 try Result:=FPort.RootCurrent(FScope,FPair,FRootHeader.Clone,FRootBody.Clone,Copy(FRootRelations)) except Result:=False end end;
function TRuneIntegratedDetailTreeLane.MountIndex(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
var I:Integer;
begin Result:=-1;for I:=0 to FCount-1 do if FMounts[I].Publication.Scope.Matches(Scope)then Exit(I)end;
function TRuneIntegratedDetailTreeLane.ParentCurrent(const Token:TRuneIntegratedDetailTreeToken;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue):Boolean;
var I:Integer;C:TRuneIntegratedDetailTreeChild;M:TRuneIntegratedDetailTreeChild;
begin
 Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Result:=False;
 if not Token.Valid or not Token.Root.Matches(FScope)or(Token.Registry<>FRegistry)or not RootCurrent then Exit;
 if Token.Parent.Kind=ridtpkRoot then begin
  if not Token.ParentPair.Matches(FPair)or not Token.MatchesRelation(FRootRelations)then Exit;
  Header:=FRootHeader.Clone;Body:=FRootBody.Clone;Exit(True)
 end;
 I:=MountIndex(Token.Parent.Branch);if I<0 then Exit;M:=FMounts[I];
 if not M.Actual.Matches(Token.ParentPair)or not Token.MatchesRelation(M.Relations)or not SourceTurn then Exit;
 try
  if not FPort.NativeChild(M.Publication.Token,C)or not C.Adopted or not C.Publication.Matches(M.Publication)or not C.Actual.Matches(M.Actual)or
   not C.MatchesResolved(M.Publication.Token,M.Header,M.Body,M.Relations)then Exit;
  if not FPort.BranchCurrent(M.Publication.Scope,M.Header.Clone,M.Body.Clone,Copy(M.Relations)) then Exit;
  Header:=M.Header.Clone;Body:=M.Body.Clone;Result:=RootCurrent
 except Result:=False end
end;
function TRuneIntegratedDetailTreeLane.LedgerMatches(const State:TRuneIntegratedDetailTreeState;Added,Removed:Integer):Boolean;
var I,J:Integer;M:TRuneIntegratedDetailTreeMount;
begin
 Result:=False;if(Added<0)or(Added>1)or(Removed< -1)or(Removed>=FCount)or((Added<>0)and(Removed>=0))then Exit;
 J:=0;for I:=0 to FCount-1 do if I<>Removed then begin
  if J>=Length(State.Mounted)then Exit;M:=State.Mounted[J];
  if not M.Publication.Matches(FMounts[I].Publication)or not M.Actual.Matches(FMounts[I].Actual)then Exit;Inc(J)
 end;
 if Added=1 then begin if(J>=Length(State.Mounted))or(FCount>=4)or not FPrepared.Publication.Valid then Exit;
  M:=State.Mounted[J];if not M.Publication.Matches(FPrepared.Publication)or not M.Actual.Matches(FPrepared.Actual)then Exit;Inc(J)end;
 Result:=J=Length(State.Mounted)
end;
function TRuneIntegratedDetailTreeLane.LastAckCurrent(const State:TRuneIntegratedDetailTreeState):Boolean;
begin Result:=(State.HasLastAck=FLastAck.Valid)and(not State.HasLastAck or State.LastAck.Matches(FLastAck))end;
function TRuneIntegratedDetailTreeLane.Debt:TRuneDetailTreeDrain;
begin FProblem:=True;Result:=rdtdCleanupPending end;
procedure TRuneIntegratedDetailTreeLane.ResetLoad;
begin
 FHasToken:=False;FNegative:=False;FBeginAttempted:=False;FBeginOK:=False;FNativeBorrowSeen:=False;FLocalBorrow:=False;FLocalStarted:=False;FLocalReturned:=False;
 FProviderCalled:=False;FProviderGood:=False;FCancelAttempted:=False;FReturnedAttempted:=False;FResolveAttempted:=False;FRejectAttempted:=False;FAdoptAttempted:=False;FDiscardAttempted:=False;
 FToken:=Default(TRuneIntegratedDetailTreeToken);FChildHeader:=Default(TRuneHeaderSnapshot);FChildBody:=Default(TRuneIntegratedBodyValue);FChildRelations:=nil;
 FPublication:=Default(TRuneIntegratedDetailTreePublication);FPrepared:=Default(TRuneIntegratedDetailTreeChild)
end;
procedure TRuneIntegratedDetailTreeLane.ResetFamily;
var I:Integer;
begin
 ResetLoad;FTracking:=False;FEnabled:=False;FClosing:=False;FProblem:=False;FEnableAttempted:=False;FDisableAttempted:=False;FEnableStatus:=rdtsUnknown;
 FScope:=Default(TRuneIntegratedScope);FPair:=Default(TRuneIntegratedPairStamp);FRegistry:=0;FRootHeader:=Default(TRuneHeaderSnapshot);FRootBody:=Default(TRuneIntegratedBodyValue);FRootRelations:=nil;
 for I:=0 to 3 do FMounts[I]:=Default(TRuneIntegratedDetailTreeChild);FCount:=0;
 FTerminal:=Default(TRuneIntegratedDetailTreeTerminal);FLastAck:=Default(TRuneIntegratedDetailTreeTerminal);FAckAttempted:=False;FHostFinishAttempted:=False;
 FCollapseAttempted:=False;FCollapse:=Default(TRuneIntegratedDetailTreePublication)
end;
function TRuneIntegratedDetailTreeLane.ReconcileEnable(const State:TRuneIntegratedDetailTreeState):Boolean;
begin
 Result:=False;if not FEnableAttempted or not State.MatchesBinding(FScope,FPair)or State.HasPending or State.HasTerminal or(Length(State.Mounted)<>0)or not LastAckCurrent(State)then Exit;
 if not State.Enabled then begin if FEnableStatus=rdtsDenied then begin ResetFamily;Result:=True end;Exit end;
 if(FEnableStatus=rdtsDenied)or(State.Registry<=FScope.Lease)then Exit;
 FEnabled:=True;FRegistry:=State.Registry;FEnableAttempted:=False;FProblem:=False;Result:=True
end;
function TRuneIntegratedDetailTreeLane.ReconcileDisable(const State:TRuneIntegratedDetailTreeState):Boolean;
begin Result:=FDisableAttempted and not State.Enabled and(State.Registry=0)and not State.HasPending and not State.HasTerminal and
 (Length(State.Mounted)=0)and(FCount=0)and not FHasToken and not FTerminal.Valid and LastAckCurrent(State);
 if Result then ResetFamily end;
function TRuneIntegratedDetailTreeLane.Enable(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;Rels:TRuneIntegratedDetailRelations;St,St2:TRuneIntegratedDetailTreeState;R:TRuneIntegratedDetailTreeRequest;
begin
 Result:=False;if FTracking or FBusy or not SourceTurn or not Scope.Valid or not Pair.Valid or(Pair.Body.SourceEpoch<>Scope.OwnerIncarnation)then Exit;
 ResetFamily;FBusy:=True;try
  try
   if not FPort.NativeState(Scope,St)or not St.MatchesBinding(Scope,Pair)or St.Enabled or St.HasPending or St.HasTerminal or(Length(St.Mounted)<>0)or FClosing then Exit;
   if not FPort.ReadRoot(Scope,Pair,H,B,Rels)or FClosing then Exit;H.Validate;B.ValidateFor(H);ValidateRuneIntegratedDetailRelations(Rels,B);
   if not H.Stamp.Matches(Pair.Header)or not FPort.RootCurrent(Scope,Pair,H.Clone,B.Clone,Copy(Rels))or FClosing then Exit;
   if not SourceTurn or not FPort.NativeState(Scope,St2)or not St2.MatchesBinding(Scope,Pair)or St2.Enabled or St2.HasPending or St2.HasTerminal or
    (Length(St2.Mounted)<>0)or(St2.HasLastAck<>St.HasLastAck)or(St.HasLastAck and not St2.LastAck.Matches(St.LastAck))or FClosing then Exit;
   FScope:=Scope;FPair:=Pair;FRootHeader:=H.Clone;FRootBody:=B.Clone;FRootRelations:=Copy(Rels);if St.HasLastAck then FLastAck:=St.LastAck;
   FTracking:=True;R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokEnable;R.Scope:=Scope;R.Expected:=Pair;R.Relations:=Copy(FRootRelations);
   FEnableStatus:=Status(R,FEnableAttempted);
   if not FEnableAttempted then begin ResetFamily;Exit end;
   if not ReadState(St)or not ReconcileEnable(St)then begin FProblem:=True;Exit end;
   Result:=FEnabled
  except if FTracking then FProblem:=True end
 finally FBusy:=False;if not FTracking then ResetFamily end
end;
function TRuneIntegratedDetailTreeLane.Capture(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin
 Result:=False;if not FTracking or not FEnabled or FBusy or FHasToken or FTerminal.Valid or FDisableAttempted or FCollapseAttempted or
  not Token.Valid or not Token.Root.Matches(FScope)or(Token.Registry<>FRegistry)then Exit;
 try if not FPort.OwnerThread or not FPort.CaptureCurrent(Token)then Exit;
  ResetLoad;FToken:=Token;FHasToken:=True;FNegative:=FClosing or FProblem;Result:=True
 except FProblem:=True end
end;
function TRuneIntegratedDetailTreeLane.CaptureNegative(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin
 Result:=False;if not FTracking or not FEnabled or FBusy or FHasToken or FTerminal.Valid or
  not Token.Valid or not Token.Root.Matches(FScope)or(Token.Registry<>FRegistry)then Exit;
 try if not FPort.OwnerThread or not FPort.IgnoredCurrent(Token)then Exit;
  ResetLoad;FToken:=Token;FHasToken:=True;FNegative:=True;Result:=True
 except FProblem:=True end
end;
procedure TRuneIntegratedDetailTreeLane.RequestClose;
begin try if (FTracking or FBusy)and FPort.OwnerThread then FClosing:=True except FProblem:=True end end;
function TRuneIntegratedDetailTreeLane.LoadBorrow(const State:TRuneIntegratedDetailTreeState):Boolean;
var H,C:TRuneHeaderSnapshot;B,D:TRuneIntegratedBodyValue;Rels:TRuneIntegratedDetailRelations;S:TRuneIntegratedDetailTreeState;CanRead:Boolean;
begin
 Result:=False;if not FBeginAttempted or not State.HasPending or not State.Pending.Token.Matches(FToken)or
  (State.Pending.Phase<>ridtrpBorrowed)then Exit;
 FNativeBorrowSeen:=True;if FLocalStarted then Exit(FLocalReturned and not FLocalBorrow);
 // A known native Borrowed phase is exact custody, not permission to invoke
 // a provider after an ambiguous Begin reply. Enter a real local borrow scope
 // even for negative cleanup; providerCalled=False is never a source read.
 CanRead:=FBeginOK and not FClosing and not FNegative and not State.Pending.Cancel and
  ParentCurrent(FToken,H,B)and ReadState(S)and S.Enabled and(S.Registry=FRegistry)and S.HasPending and
  S.Pending.Token.Matches(FToken)and(S.Pending.Phase=ridtrpBorrowed)and not S.Pending.Cancel and LedgerMatches(S,0,-1)and LastAckCurrent(S);
 if FClosing then CanRead:=False;
 if not CanRead then FNegative:=True;
 FLocalStarted:=True;FLocalBorrow:=True;
 try
  if CanRead then begin
   FProviderCalled:=True;C:=Default(TRuneHeaderSnapshot);D:=Default(TRuneIntegratedBodyValue);Rels:=nil;
   try
    FProviderGood:=FPort.ReadChild(FToken,H.Clone,B.Clone,C,D,Rels);
    if FProviderGood then begin ValidateRuneIntegratedDetailTreeDetached(FToken,C,D,Rels);
     FChildHeader:=C.Clone;FChildBody:=D.Clone;FChildRelations:=Copy(Rels)
    end
   except FProviderGood:=False end
  end
 finally FLocalBorrow:=False;FLocalReturned:=True end;
 if FClosing or(FProviderCalled and not FNegative and not ParentCurrent(FToken,H,B))then FNegative:=True;
 Result:=True
end;
function TRuneIntegratedDetailTreeLane.ReadPrepared(const State:TRuneIntegratedDetailTreeState):Boolean;
var C:TRuneIntegratedDetailTreeChild;
begin
 Result:=False;if not FResolveAttempted or not FProviderGood or not State.HasPending or not State.Pending.Token.Matches(FToken)or
  (State.Pending.Phase<>ridtrpStaged)or not State.Pending.HasPublication then Exit;
 if FPublication.Valid and not FPublication.Matches(State.Pending.Publication)then Exit;
 FPublication:=State.Pending.Publication; // only exact attempted Resolve may learn native identity
 try
  if not FPort.NativeChild(FToken,C)or C.Adopted or not C.Publication.Matches(FPublication)or
   not C.MatchesResolved(FToken,FChildHeader,FChildBody,FChildRelations)then Exit;
  // Secure all local detached data before any Adopt attempt. Fixed ledger
  // capacity checked again on mounted terminal, no guessed native scope.
  FPrepared:=C;FPrepared.Header:=C.Header.Clone;FPrepared.Body:=C.Body.Clone;FPrepared.Relations:=Copy(C.Relations);Result:=True
 except Result:=False end
end;
function TRuneIntegratedDetailTreeLane.RecognizeTerminal(const State:TRuneIntegratedDetailTreeState):Boolean;
var T:TRuneIntegratedDetailTreeTerminal;C:TRuneIntegratedDetailTreeChild;I,J:Integer;
begin
 Result:=False;if not State.HasTerminal or FTerminal.Valid or FLocalBorrow then Exit;T:=State.Terminal;
 if FHasToken then begin
  if not T.Token.Matches(FToken)then Exit;
  if(FBeginOK or FNativeBorrowSeen)and(not FLocalReturned or not FReturnedAttempted)then begin FNegative:=True;Exit end;
  case T.Kind of
   ridttkCancelled:if not LedgerMatches(State,0,-1)then Exit;
   ridttkRejected:if not FReturnedAttempted or(not FRejectAttempted and not FResolveAttempted)or not LedgerMatches(State,0,-1)then Exit;
   ridttkDiscarded:if not FDiscardAttempted or not T.Publication.Matches(FPublication)or not LedgerMatches(State,0,-1)then Exit;
   ridttkMounted:begin
    if not FAdoptAttempted or not FPrepared.Publication.Valid or not T.Publication.Matches(FPublication)or not T.Publication.Matches(FPrepared.Publication)or
      not LedgerMatches(State,1,-1)then Exit;
    // Positive Mounted and Adopted exact child readback are both required.
    try if not FPort.NativeChild(FToken,C)or not C.Adopted or not C.Publication.Matches(FPrepared.Publication)or not C.Actual.Matches(T.Actual)or
      not C.MatchesResolved(FToken,FPrepared.Header,FPrepared.Body,FPrepared.Relations)then Exit;
     FPrepared.Adopted:=True
    except Exit end
   end;
   else Exit
  end
 end else begin
  // Native renderer collapse is terminal-only. It reuses an old token,
  // but the exact new terminal serial/publication is the ACK identity.
  if T.Kind<>ridttkCollapsed then Exit;
  I:=MountIndex(T.Publication.Scope);if(I<0)or not FMounts[I].Publication.Matches(T.Publication)or not FMounts[I].Actual.Matches(T.Actual)then Exit;
  if FCollapseAttempted and not FCollapse.Matches(T.Publication)then Exit;
  for J:=0 to FCount-1 do if FMounts[J].Publication.Scope.Under(T.Publication.Scope)then Exit;
  if not LedgerMatches(State,0,I)then Exit
 end;
 FTerminal:=T;FAckAttempted:=False;FHostFinishAttempted:=False;Result:=True
end;
function TRuneIntegratedDetailTreeLane.FinishAck(const State:TRuneIntegratedDetailTreeState):Boolean;
var R:TRuneIntegratedDetailTreeRequest;J,Added,Removed:Integer;
begin
 Result:=False;if not FTerminal.Valid or FLocalBorrow then Exit;
 Added:=0;Removed:=-1;
 if FTerminal.Kind=ridttkMounted then begin if not FHasToken or not FPrepared.Adopted then Exit;Added:=1 end;
 if FTerminal.Kind=ridttkCollapsed then begin Removed:=MountIndex(FTerminal.Publication.Scope);if Removed<0 then Exit end;
 if not LedgerMatches(State,Added,Removed)then Exit;
 if State.HasTerminal and State.Terminal.Matches(FTerminal)then begin
  if FAckAttempted or not LastAckCurrent(State)then Exit;
  R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokAck;R.Terminal:=FTerminal;Status(R,FAckAttempted);Exit(FAckAttempted)
 end;
 if not FAckAttempted or not State.Acknowledged(FTerminal)or FHostFinishAttempted or not SourceTurn then Exit;
 // The real port must release *only* the exact local captured load/terminal
 // after its own native readback. Any newer pending remains independent.
 FHostFinishAttempted:=True;
 try if not FPort.FinishTerminal(FTerminal,FHasToken)then Exit except Exit end;
 if Added=1 then begin FMounts[FCount]:=FPrepared;Inc(FCount)end;
 if Removed>=0 then begin for J:=Removed to FCount-2 do FMounts[J]:=FMounts[J+1];Dec(FCount);FMounts[FCount]:=Default(TRuneIntegratedDetailTreeChild);
  FCollapseAttempted:=False;FCollapse:=Default(TRuneIntegratedDetailTreePublication)
 end;
 FLastAck:=FTerminal;FTerminal:=Default(TRuneIntegratedDetailTreeTerminal);FAckAttempted:=False;FHostFinishAttempted:=False;
 if FHasToken then ResetLoad;FProblem:=False;Result:=True
end;
function TRuneIntegratedDetailTreeLane.StartCollapse:Boolean;
var I,J,Best:Integer;Leaf:Boolean;R:TRuneIntegratedDetailTreeRequest;
begin
 Result:=False;if not FClosing or FHasToken or FTerminal.Valid or FCollapseAttempted or(FCount=0)then Exit;
 Best:=-1;for I:=0 to FCount-1 do begin Leaf:=True;
  for J:=0 to FCount-1 do if FMounts[J].Publication.Scope.Under(FMounts[I].Publication.Scope)then Leaf:=False;
  if Leaf and((Best<0)or(FMounts[I].Publication.Scope.Path.Count>=FMounts[Best].Publication.Scope.Path.Count))then Best:=I
 end;
 if Best<0 then Exit;FCollapse:=FMounts[Best].Publication;
 R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokCollapse;R.Branch:=FCollapse.Scope;R.Expected:=FCollapse.Pair;R.Publication:=FCollapse;
 Status(R,FCollapseAttempted);Result:=FCollapseAttempted
end;
function TRuneIntegratedDetailTreeLane.PumpCore:TRuneDetailTreeDrain;
var I:Integer;S,S2:TRuneIntegratedDetailTreeState;H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;R:TRuneIntegratedDetailTreeRequest;
begin
 if not FTracking then Exit(rdtdDisabled);
 // Bounded posted owner turns; native source work and each status attempt
 // are distinct. On any ambiguous state retain custody, no positive replay.
 for I:=1 to 12 do begin
  if not ReadState(S)then Exit(Debt);
  if FEnableAttempted then begin if not ReconcileEnable(S)then Exit(Debt);if not FTracking then Exit(rdtdDisabled);Continue end;
  if FDisableAttempted then begin if ReconcileDisable(S)then Exit(rdtdDisabled)else Exit(Debt)end;
  if not FEnabled or not S.Enabled or(S.Registry<>FRegistry)then Exit(Debt);
  if FTerminal.Valid then begin if not FinishAck(S)then Exit(Debt);Continue end;
  if not LastAckCurrent(S)then Exit(Debt);
  if S.HasTerminal then begin if not RecognizeTerminal(S)then Exit(Debt);Continue end;
  if not LedgerMatches(S,0,-1)then Exit(Debt);
  if FCollapseAttempted then Exit(Debt);
  if FClosing and FHasToken then FNegative:=True;
  if FHasToken then begin
   if not S.HasPending or not S.Pending.Token.Matches(FToken)then Exit(Debt);
   case S.Pending.Phase of
    ridtrpIssued:begin
     // Actual actor delivery may still be in progress. No Begin/read while issued.
     if FNegative and not S.Pending.Cancel then begin if FCancelAttempted then Exit(Debt);TokenStatus(ridtrokCancel,FCancelAttempted);if not FCancelAttempted then Exit(Debt)end;
     Exit(rdtdWaiting)
    end;
    ridtrpDelivered:begin
     if S.Pending.Cancel then Exit(Debt);
     if FBeginAttempted then begin FNegative:=True;if FBeginOK then Exit(Debt)end;
     if not FNegative and(not ParentCurrent(FToken,H,B)or not ReadState(S2)or not S2.Enabled or(S2.Registry<>FRegistry)or
      not S2.HasPending or not S2.Pending.Token.Matches(FToken)or(S2.Pending.Phase<>ridtrpDelivered)or S2.Pending.Cancel or
      not LastAckCurrent(S2)or not LedgerMatches(S2,0,-1))then FNegative:=True;
     if FClosing then FNegative:=True;
     if FNegative then begin if FCancelAttempted then Exit(Debt);TokenStatus(ridtrokCancel,FCancelAttempted);if not FCancelAttempted then Exit(Debt)end
     else begin FBeginOK:=TokenStatus(ridtrokBeginRead,FBeginAttempted)=rdtsOK;if not FBeginAttempted then Exit(Debt)end;
     Continue
    end;
    ridtrpBorrowed:begin
     if not LoadBorrow(S)then Exit(Debt);
     if not ReadState(S2)or not S2.Enabled or(S2.Registry<>FRegistry)or not S2.HasPending or not S2.Pending.Token.Matches(FToken)or
      (S2.Pending.Phase<>ridtrpBorrowed)or not LedgerMatches(S2,0,-1)or not LastAckCurrent(S2)then Exit(Debt);
     if FClosing then FNegative:=True;
     if FNegative and not S2.Pending.Cancel then begin
      if FCancelAttempted then Exit(Debt);TokenStatus(ridtrokCancel,FCancelAttempted);if not FCancelAttempted then Exit(Debt);Continue
     end;
     if not FLocalReturned or FLocalBorrow or FReturnedAttempted then Exit(Debt);
     TokenStatus(ridtrokReturned,FReturnedAttempted);if not FReturnedAttempted then Exit(Debt);Continue
    end;
    ridtrpReturned:begin
     if not FReturnedAttempted or not FLocalReturned or FLocalBorrow then Exit(Debt);
     if FResolveAttempted or FRejectAttempted then Exit(Debt);
     if FClosing or FNegative or not ParentCurrent(FToken,H,B)then begin
      FNegative:=True;if FCancelAttempted then Exit(Debt);TokenStatus(ridtrokCancel,FCancelAttempted);if not FCancelAttempted then Exit(Debt)
     end else if not FProviderCalled or not FProviderGood then begin TokenStatus(ridtrokReject,FRejectAttempted);if not FRejectAttempted then Exit(Debt)end
     else begin
      if not ReadState(S2)or not S2.Enabled or(S2.Registry<>FRegistry)or not S2.HasPending or not S2.Pending.Token.Matches(FToken)or
       (S2.Pending.Phase<>ridtrpReturned)or S2.Pending.Cancel or not LedgerMatches(S2,0,-1)or not LastAckCurrent(S2)then Exit(Debt);
      if FClosing then begin FNegative:=True;Continue end;
      R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokResolve;R.Token:=FToken;R.Header:=FChildHeader.Clone;R.Body:=FChildBody.Clone;R.Relations:=Copy(FChildRelations);
      Status(R,FResolveAttempted);if not FResolveAttempted then Exit(Debt)
     end;Continue
    end;
    ridtrpStaged:begin
     if not FResolveAttempted or not S.Pending.HasPublication then Exit(Debt);
     if FPublication.Valid and not FPublication.Matches(S.Pending.Publication)then Exit(Debt);
     FPublication:=S.Pending.Publication;
     if FClosing or FNegative or FAdoptAttempted or not ReadPrepared(S)or not ParentCurrent(FToken,H,B)then FNegative:=True;
     if FClosing then FNegative:=True;
     if FNegative then begin if FDiscardAttempted then Exit(Debt);PublicationStatus(ridtrokDiscard,FDiscardAttempted);if not FDiscardAttempted then Exit(Debt)end
     else begin
      if not ReadState(S2)or not S2.Enabled or(S2.Registry<>FRegistry)or not S2.HasPending or not S2.Pending.Token.Matches(FToken)or
       (S2.Pending.Phase<>ridtrpStaged)or not S2.Pending.HasPublication or not S2.Pending.Publication.Matches(FPublication)or
       not LedgerMatches(S2,0,-1)or not LastAckCurrent(S2)then Exit(Debt);
      if FClosing then begin FNegative:=True;Continue end;
      PublicationStatus(ridtrokAdopt,FAdoptAttempted);if not FAdoptAttempted then Exit(Debt)
     end;Continue
    end;
    else Exit(Debt)
   end
  end;
  if S.HasPending then Exit(Debt); // not captured: await exact Host ignored/read custody; never mint a read
  if not FClosing and not RootCurrent then FClosing:=True;
  if FClosing then begin
   if FCount<>0 then begin if not StartCollapse then Exit(Debt);Continue end;
   R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokDisable;R.Scope:=FScope;R.Registry:=FRegistry;Status(R,FDisableAttempted);if not FDisableAttempted then Exit(Debt);Continue
  end;
  FProblem:=False;if FCount>0 then Exit(rdtdMounted)else Exit(rdtdIdle)
 end;
 Result:=rdtdWaiting
end;
function TRuneIntegratedDetailTreeLane.Pump:TRuneDetailTreeDrain;
begin
 if FBusy or FLocalBorrow then Exit(rdtdBusy);
 if not FTracking then Exit(rdtdDisabled);
 if not SourceTurn then Exit(rdtdBusy);
 FBusy:=True;try try Result:=PumpCore except Result:=Debt end finally FBusy:=False end
end;
end.
