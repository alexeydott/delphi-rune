// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneIntegratedDetailTreeV2Selection;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses RuneErrors,RuneTableHeaderModel,RuneIntegratedHeaderModel;
type
  /// <summary>Provider admission distinguishes acquired, definite no-borrow denial and unresolved custody.</summary>
  TRuneDetailTreeV2BorrowAdmission=(rdv2baUnknown,rdv2baDeniedNoBorrow,rdv2baAcquired);
  /// <summary>Internal V2 leaf port supplied by the existing registered root owner; no independent child writer.</summary>
  TRuneDetailTreeV2Port=class abstract
  public
    /// <summary>Check exact creating owner thread; this is not a current receipt proof.</summary>
    function OwnerThread:Boolean;virtual;abstract;
    /// <summary>Exact creating thread, existing registered root receiver and outside native callback.</summary>
    function OwnerTurn:Boolean;virtual;abstract;
    /// <summary>Local copy-only callback custody; no worker/source call or message pump.</summary>
    function CaptureCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;virtual;abstract;
    /// <summary>Exact posted custody of the receiver's ignored native leaf event, never a fabricated receipt.</summary>
    function IgnoredCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;virtual;abstract;
    /// <summary>Positive exact current V2 family mounted stable view and independently verified native pair/witness.</summary>
    function StableMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
      const State:TRuneDetailTreeV2Snapshot):Boolean;virtual;abstract;
    /// <summary>Verify exact formerly mounted publication and pair have an observed collapsed disposition.</summary>
    function CollapsedMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp):Boolean;virtual;abstract;
    /// <summary>Observe actual provider instance/lifetime/revision ONLY, no second payload read, cursor, query or Apply.</summary>
    function ObserveWitness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;virtual;abstract;
    /// <summary>Current genuine owner action authorization; do not fabricate native focus.</summary>
    function EffectCurrent(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot):Boolean;virtual;abstract;
    /// <summary>Acquire exact owner-local natural borrow once; no effect or payload read. IDs non-reused across this root.</summary>
    function BeginBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot;
      out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;virtual;abstract;
    /// <summary>Only actual owner selection setter; return actual effect before any unrelated fallible operation.</summary>
    procedure ApplySelection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);virtual;abstract;
    /// <summary>One complete actual owner postread under the same live borrow, no second Apply or source reread.</summary>
    function ReadAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;virtual;abstract;
    /// <summary>One exact positive local borrow release after natural return; false/exception retains custody.</summary>
    function EndBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;virtual;abstract;
    /// <summary>Read exact receipt or scope-specific native state without performing a source effect.</summary>
    function NativeState(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;virtual;abstract;
    /// <summary>Read exact native child observation for supplied token or receipt.</summary>
    function NativeChild(const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;virtual;abstract;
    /// <summary>One existing registered transport status attempt; status itself proves nothing.</summary>
    procedure NativeStatus(const Request:TRuneDetailTreeV2LeafRequest);virtual;abstract;
    /// <summary>Exact host local custody completion, only after actual terminal ACK + stable mounted readback.</summary>
    function FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;virtual;abstract;
  end;
  /// <summary>Leaf selection drain outcome, including waiting, settled, held and busy.</summary>
  TRuneDetailTreeV2SelectionDrain=(rdv2sdIdle,rdv2sdWaiting,rdv2sdSettled,rdv2sdHeld,rdv2sdBusy);
  /// <summary>One V2 leaf action lane of the existing root controller; no public/native activation by this class.</summary>
  TRuneDetailTreeV2Selection=class
  private type
    TMount=record
      Publication:TRuneIntegratedDetailTreePublication;
      Pair:TRuneIntegratedPairStamp;
      Snapshot:TRuneDetailTreeV2Snapshot;
    end;
    TStep=(stCaptured,stReturned,stStaged,stTerminal);
  private
    FPort:TRuneDetailTreeV2Port;
    FMounts:array[0..3]of TMount;
    FCount,FIndex:Integer;
    FHave,FNegative,FBusy,FClosing,FHeld,FLocalBorrow,FLocalUnknown,FBeginOwnerAttempted,
      FBeginNativeAttempted,FApplyAttempted,FEffectAttempted,FReadAfterAttempted,FEndOwnerAttempted,
      FReturnedAttempted,FResolveAttempted,FAdoptAttempted,FDeclineAttempted,FAckAttempted,FFinishAttempted:Boolean;
    FReceipt:TRuneDetailTreeV2Receipt;
    FPrior,FAfter:TRuneDetailTreeV2Snapshot;
    FBorrowId,FBorrowFloor:UInt64;
    FEffect:TRuneDetailTreeV2Effect;
    FCandidate:TRuneIntegratedPairStamp;
    FTerminal,FLastSettled:TRuneDetailTreeV2Terminal;
    FStep:TStep;
    function MountIndex(const P:TRuneIntegratedDetailTreePublication):Integer;
    function CaptureCore(const Receipt:TRuneDetailTreeV2Receipt;Negative:Boolean):Boolean;
    function OwnerTurn:Boolean;
    function WitnessCurrent(const Expected:TRuneDetailTreeV2Witness):Boolean;
    function State(out S:TRuneDetailTreeV2LeafState):Boolean;
    function Debt(Phase:TRuneDetailTreeV2Phase;HasEffect:Boolean;Effect:TRuneDetailTreeV2Effect;
      Returned:Boolean;const Witness:TRuneDetailTreeV2Witness;Borrow:UInt64):Boolean;
    function Child(Role:TRuneDetailTreeV2ChildRole;const Pair:TRuneIntegratedPairStamp;
      const Expected:TRuneDetailTreeV2Snapshot):Boolean;
    procedure SendOnce(const R:TRuneDetailTreeV2LeafRequest;var Attempted:Boolean);
    function Request(Kind:TRuneDetailTreeV2LeafOp):TRuneDetailTreeV2LeafRequest;
    function CurrentMount:Boolean;
    function Decline:Boolean;
    function ExecuteBorrow:Boolean;
    function Resolve:Boolean;
    function Adopt:Boolean;
    function Acknowledge:Boolean;
    procedure ResetReceipt;
  public
    /// <summary>Create this lane with its existing owner port; does not establish a native family.</summary>
    constructor Create(Port:TRuneDetailTreeV2Port);
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Existing mount lane calls only after positive worker Mounted ACK and actual owner witness.</summary>
    function AddSettledMount(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
      const Snapshot:TRuneDetailTreeV2Snapshot):Boolean;
    /// <summary>Existing family lane calls only after verified actual native collapse ACK, no leaf custody.</summary>
    function ForgetCollapsedMount(const P:TRuneIntegratedDetailTreePublication):Boolean;
    /// <summary>Existing registered receiver callback only, copy local receipt and no provider effect.</summary>
    function Capture(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Capture a genuine ignored leaf receipt for exact no-call settlement, without source Apply.</summary>
    function CaptureIgnored(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Drain current posted owner turn; preserve unknown or busy custody instead of replaying an effect.</summary>
    function Pump:TRuneDetailTreeV2SelectionDrain;
    /// <summary>Request ordinary lane shutdown through its retained custody protocol.</summary>
    procedure RequestClose;
    /// <summary>True for a pending leaf receipt, active owner turn, local borrow, unresolved local custody or held state; stable mounts alone do not set this flag.</summary>
    function Tracking:Boolean;
    /// <summary>Return whether unresolved local or native custody still needs settlement.</summary>
    function CleanupPending:Boolean;
    /// <summary>True for a retained local borrow or unresolved local custody; not proof a borrow was acquired.</summary>
    function LocalBorrowActive:Boolean;
    /// <summary>Return the number of tracked leaf mounts.</summary>
    function MountCount:Integer;
  end;
  /// <summary>One V2 family transport status observation; unknown retains custody.</summary>
  TRuneDetailTreeV2FamilyStatus=(rdv2fsUnknown,rdv2fsOK,rdv2fsDenied);
  /// <summary>Family drain outcome, distinguishing disabled, idle, waiting, changed, held and busy.</summary>
  TRuneDetailTreeV2FamilyDrain=(rdv2fdDisabled,rdv2fdIdle,rdv2fdWaiting,rdv2fdChanged,rdv2fdHeld,rdv2fdBusy);
  /// <summary>Internal V2 family port for exact nested read custody alongside the same leaf owner port.</summary>
  TRuneDetailTreeV2FamilyPort=class(TRuneDetailTreeV2Port)
  public
    /// <summary>Check exact callback-local captured load token.</summary>
    function CaptureLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;virtual;abstract;
    /// <summary>Check exact ignored load-token custody on posted owner turn.</summary>
    function IgnoredLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;virtual;abstract;
    /// <summary>Read complete authoritative root header/body and declared relation catalogue for supplied pair.</summary>
    function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
      out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;abstract;
    /// <summary>Reattest exact root pair and detached expected header/body/relations.</summary>
    function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;virtual;abstract;
    /// <summary>One actual provider read, no source effect, no pump/cursor/query beyond explicitly owned original read.</summary>
    function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;virtual;abstract;
    /// <summary>Actual owner-local source occurrence observation before native BranchScope exists. No payload reread.</summary>
    function ObserveLoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;virtual;abstract;
    /// <summary>Observe exact native family state including debt, mounts and terminal identity.</summary>
    function NativeFamilyState(const Scope:TRuneIntegratedScope;out State:TRuneDetailTreeV2FamilyState):Boolean;virtual;abstract;
    /// <summary>Read exact native detached child associated with issued load token.</summary>
    function NativeReadChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;virtual;abstract;
    /// <summary>Submit one typed family read/lifecycle status to existing receiver.</summary>
    function NativeReadStatus(const Request:TRuneDetailTreeV2ReadRequest):TRuneDetailTreeV2FamilyStatus;virtual;abstract;
    /// <summary>Complete host local read custody only after matching terminal acknowledgement.</summary>
    function FinishReadTerminal(const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;virtual;abstract;
  end;
  /// <summary>One V2 family lane, same authoritative mount ledger as selection lane. Never an extra owner writer.</summary>
  TRuneDetailTreeV2Family=class
  private
    FPort:TRuneDetailTreeV2FamilyPort;
    FLeaf:TRuneDetailTreeV2Selection;
    FScope:TRuneIntegratedScope;
    FPair:TRuneIntegratedPairStamp;
    FRegistry:UInt64;
    FRootHeader:TRuneHeaderSnapshot;
    FRootBody:TRuneIntegratedBodyValue;
    FRootRelations:TRuneIntegratedDetailRelations;
    FTracking,FEnabled,FBusy,FClosing,FHeld,FLocalRead,FLocalReturned,FReadCalled,FReadGood,
      FEnableAttempted,FDisableAttempted,FHasLoad,FNegative,FBeginAttempted,FBeginOK,FReturnedAttempted,
      FCancelAttempted,FRejectAttempted,FResolveAttempted,FAdoptAttempted,FDiscardAttempted,
      FCollapseAttempted,FAckAttempted,FFinishAttempted:Boolean;
    FEnableStatus:TRuneDetailTreeV2FamilyStatus;
    FToken:TRuneIntegratedDetailTreeToken;
    FDetached:TRuneDetailTreeV2Snapshot;
    FPrepared,FStableProof:TRuneDetailTreeV2Selection.TMount;
    FPreparedAdd:Boolean;
    FRemoveIndex:Integer;
    FCollapse,FLoadPublication:TRuneIntegratedDetailTreePublication;
    FTerminal,FLastAck:TRuneDetailTreeV2FamilyTerminal;
    function OwnerTurn:Boolean;
    function State(out S:TRuneDetailTreeV2FamilyState):Boolean;
    function LastAckCurrent(const S:TRuneDetailTreeV2FamilyState):Boolean;
    function LedgerMatches(const S:TRuneDetailTreeV2FamilyState;Added,Removed:Integer):Boolean;
    function RootCurrent:Boolean;
    function ParentCurrent(const Token:TRuneIntegratedDetailTreeToken;out H:TRuneHeaderSnapshot;out B:TRuneIntegratedBodyValue):Boolean;
    function LoadWitnessCurrent:Boolean;
    function BranchWitnessCurrent(const Branch:TRuneIntegratedDetailTreeBranchScope;const Expected:TRuneDetailTreeV2Witness):Boolean;
    function SendOnce(const R:TRuneDetailTreeV2ReadRequest;var Attempted:Boolean):TRuneDetailTreeV2FamilyStatus;
    function TokenStatus(Kind:TRuneDetailTreeV2ReadOp;var Attempted:Boolean):TRuneDetailTreeV2FamilyStatus;
    function ReadDebt(const S:TRuneDetailTreeV2FamilyState;Phase:TRuneIntegratedDetailTreeReadPhase):Boolean;
    function CaptureLoadCore(const Token:TRuneIntegratedDetailTreeToken;Negative:Boolean):Boolean;
    function ReadBorrow(const S:TRuneDetailTreeV2FamilyState):Boolean;
    function ReadPrepared(const S:TRuneDetailTreeV2FamilyState):Boolean;
    function RecognizeTerminal(const S:TRuneDetailTreeV2FamilyState):Boolean;
    function Acknowledge(const S:TRuneDetailTreeV2FamilyState):Boolean;
    function StartCollapse:Boolean;
    function PumpCore:TRuneDetailTreeV2FamilyDrain;
    procedure ResetLoad;
    procedure ResetFamily;
    function Hold:TRuneDetailTreeV2FamilyDrain;
  public
    /// <summary>Create this lane with its existing owner port; does not establish a native family.</summary>
    constructor Create(Port:TRuneDetailTreeV2FamilyPort;Leaf:TRuneDetailTreeV2Selection);
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Enable explicit family for exact adopted root scope and pair.</summary>
    function Enable(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Capture exact issued load token before any posted provider read.</summary>
    function CaptureLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Capture exact ignored load token for no-call settlement.</summary>
    function CaptureIgnoredLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Capture exact issued leaf receipt for later posted owner handling.</summary>
    function CaptureLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Capture exact ignored leaf receipt for no-call settlement.</summary>
    function CaptureIgnoredLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Drain current posted owner turn; preserve unknown or busy custody instead of replaying an effect.</summary>
    function Pump:TRuneDetailTreeV2FamilyDrain;
    /// <summary>Request ordinary lane shutdown through its retained custody protocol.</summary>
    procedure RequestClose;
    /// <summary>Return whether lane still tracks registration, mounted state or outstanding custody.</summary>
    function Tracking:Boolean;
    /// <summary>Return whether unresolved local or native custody still needs settlement.</summary>
    function CleanupPending:Boolean;
    /// <summary>Return count of locally tracked mounted branches.</summary>
    function MountedCount:Integer;
    /// <summary>Return whether a local provider read borrow is active.</summary>
    function LocalReadActive:Boolean;
  end;

implementation
constructor TRuneDetailTreeV2Selection.Create(Port:TRuneDetailTreeV2Port);
begin inherited Create;if Port=nil then raise ERuneProtocolError.Create('C2 V2 owner port required');FPort:=Port;FIndex:=-1 end;
procedure TRuneDetailTreeV2Selection.BeforeDestruction;
begin
 if Tracking or(FCount<>0)then raise ERuneProtocolError.Create('C2 V2 leaf and mount custody remain');
 inherited
end;
function TRuneDetailTreeV2Selection.Tracking:Boolean;
begin Result:=FHave or FBusy or FLocalBorrow or FLocalUnknown or FHeld end;
function TRuneDetailTreeV2Selection.CleanupPending:Boolean;
begin Result:=Tracking end;
function TRuneDetailTreeV2Selection.LocalBorrowActive:Boolean;
begin Result:=FLocalBorrow or FLocalUnknown end;
function TRuneDetailTreeV2Selection.MountCount:Integer;
begin Result:=FCount end;
function TRuneDetailTreeV2Selection.OwnerTurn:Boolean;
begin try Result:=FPort.OwnerThread and FPort.OwnerTurn except Result:=False end end;
function TRuneDetailTreeV2Selection.MountIndex(const P:TRuneIntegratedDetailTreePublication):Integer;
var I:Integer;
begin Result:=-1;for I:=0 to FCount-1 do if FMounts[I].Publication.Matches(P)then Exit(I)end;
function TRuneDetailTreeV2Selection.AddSettledMount(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
 const Snapshot:TRuneDetailTreeV2Snapshot):Boolean;
var I:Integer;W:TRuneDetailTreeV2Witness;
begin
 Result:=False;if not OwnerTurn or Tracking or FClosing or(FCount>=Length(FMounts))or not P.Valid or not Pair.Matches(P.Pair)then Exit;
 Snapshot.Validate(P.Token);if not Pair.Header.Matches(Snapshot.Header.Stamp)then Exit;
 for I:=0 to FCount-1 do if FMounts[I].Publication.Scope.Path.Matches(P.Scope.Path)or
  (FMounts[I].Publication.Serial>=P.Token.Nonce)or(FMounts[I].Publication.Scope.SourceIncarnation>=P.Scope.SourceIncarnation)then Exit;
 FBusy:=True;try
  if not FPort.StableMountCurrent(P,Pair,Snapshot.Clone)or not FPort.ObserveWitness(P.Scope,W)or not W.Matches(Snapshot.Witness)or
   FClosing or not OwnerTurn then Exit;
  FMounts[FCount].Publication:=P;FMounts[FCount].Pair:=Pair;FMounts[FCount].Snapshot:=Snapshot.Clone;Inc(FCount);Result:=True
 finally FBusy:=False end
end;
function TRuneDetailTreeV2Selection.ForgetCollapsedMount(const P:TRuneIntegratedDetailTreePublication):Boolean;
var I,J:Integer;
begin
 Result:=False;if not OwnerTurn or Tracking then Exit;I:=MountIndex(P);if I<0 then Exit;
 for J:=I+1 to FCount-1 do if FMounts[J].Publication.Scope.Under(P.Scope)then Exit;
 FBusy:=True;try
  if not FPort.CollapsedMountCurrent(P,FMounts[I].Pair)or not OwnerTurn then Exit;
 finally FBusy:=False end;
 for J:=I to FCount-2 do FMounts[J]:=FMounts[J+1];
 Dec(FCount);FMounts[FCount]:=Default(TMount);Result:=True
end;
function TRuneDetailTreeV2Selection.Capture(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin Result:=CaptureCore(Receipt,False)end;
function TRuneDetailTreeV2Selection.CaptureIgnored(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin Result:=CaptureCore(Receipt,True)end;
function TRuneDetailTreeV2Selection.CaptureCore(const Receipt:TRuneDetailTreeV2Receipt;Negative:Boolean):Boolean;
var I,J:Integer;
begin
 Result:=False;if not FPort.OwnerThread or Tracking or not Receipt.Valid then Exit;
 I:=MountIndex(Receipt.Mount);if(I<0)or not FMounts[I].Pair.Matches(Receipt.Expected)then Exit;
 for J:=0 to FCount-1 do if FMounts[J].Publication.Scope.Under(Receipt.Branch)then Exit;
 // Exact registered receiver must acknowledge local copy-only ingress. No provider/source call.
 if Negative then begin if not OwnerTurn or not FPort.IgnoredCurrent(Receipt)then Exit end
 else if not FPort.CaptureCurrent(Receipt)then Exit;
 FHave:=True;FReceipt:=Receipt;FIndex:=I;FNegative:=Negative or FClosing;FStep:=stCaptured;Result:=True
end;
function TRuneDetailTreeV2Selection.WitnessCurrent(const Expected:TRuneDetailTreeV2Witness):Boolean;
var W:TRuneDetailTreeV2Witness;
begin Result:=OwnerTurn and FPort.ObserveWitness(FReceipt.Branch,W)and W.Matches(Expected)and OwnerTurn end;
function TRuneDetailTreeV2Selection.State(out S:TRuneDetailTreeV2LeafState):Boolean;
begin
 S:=Default(TRuneDetailTreeV2LeafState);Result:=OwnerTurn and FPort.NativeState(FReceipt,S)and S.Valid and S.Receipt.Matches(FReceipt)and OwnerTurn
end;
function TRuneDetailTreeV2Selection.Debt(Phase:TRuneDetailTreeV2Phase;HasEffect:Boolean;Effect:TRuneDetailTreeV2Effect;
 Returned:Boolean;const Witness:TRuneDetailTreeV2Witness;Borrow:UInt64):Boolean;
var S:TRuneDetailTreeV2LeafState;
begin Result:=State(S)and S.DebtMatches(FReceipt,Phase,HasEffect,Effect,Returned,Witness,Borrow)end;
function TRuneDetailTreeV2Selection.Child(Role:TRuneDetailTreeV2ChildRole;const Pair:TRuneIntegratedPairStamp;
 const Expected:TRuneDetailTreeV2Snapshot):Boolean;
var C:TRuneDetailTreeV2LeafChild;
begin Result:=OwnerTurn and FPort.NativeChild(FReceipt,C)and C.Matches(FReceipt,Role,Pair,Expected)and OwnerTurn end;
procedure TRuneDetailTreeV2Selection.SendOnce(const R:TRuneDetailTreeV2LeafRequest;var Attempted:Boolean);
begin
 if Attempted or not OwnerTurn then raise ERuneProtocolError.Create('C2 V2 one-shot owner/native attempt');
 R.Validate;Attempted:=True;
 // A thrown/lost status is reconciled only through exact typed actual readback.
 try FPort.NativeStatus(R)except on ERuneBridgeError do begin end;on ERuneProtocolError do begin end end
end;
function TRuneDetailTreeV2Selection.Request(Kind:TRuneDetailTreeV2LeafOp):TRuneDetailTreeV2LeafRequest;
begin Result:=Default(TRuneDetailTreeV2LeafRequest);Result.Kind:=Kind;Result.Receipt:=FReceipt end;
function TRuneDetailTreeV2Selection.CurrentMount:Boolean;
begin Result:=(FIndex>=0)and(FIndex<FCount)and FMounts[FIndex].Publication.Matches(FReceipt.Mount)and
 FMounts[FIndex].Pair.Matches(FReceipt.Expected)and FMounts[FIndex].Snapshot.Matches(FPrior)end;
function TRuneDetailTreeV2Selection.Decline:Boolean;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;
begin
 Result:=False;if FLocalBorrow or FLocalUnknown or FApplyAttempted or not CurrentMount or not WitnessCurrent(FPrior.Witness)or
 not Debt(rdv2pDelivered,False,rdv2eUnknown,False,FPrior.Witness,0)or
 not Child(rdv2crPreviousPassive,FReceipt.Expected,FPrior)then Exit;
 R:=Request(rdv2loDecline);R.Detached:=FPrior.Clone;R.Witness:=FPrior.Witness;SendOnce(R,FDeclineAttempted);
 FTerminal:=Default(TRuneDetailTreeV2Terminal);FTerminal.Receipt:=FReceipt;FTerminal.Outcome:=rdv2oCancelled;FTerminal.Actual:=FReceipt.Expected;
 if not State(S)or not S.TerminalMatches(FTerminal,False,FPrior.Witness,0)then Exit;
 FAfter:=FPrior.Clone;FStep:=stTerminal;Result:=True
end;
function TRuneDetailTreeV2Selection.ExecuteBorrow:Boolean;
var A:TRuneDetailTreeV2BorrowAdmission;R:TRuneDetailTreeV2LeafRequest;Prepared,KnownMarked,Released,CanEffect,NoNativeBorrow:Boolean;
begin
 Result:=False;if FBeginOwnerAttempted or not CurrentMount or not WitnessCurrent(FPrior.Witness)or
 not Debt(rdv2pDelivered,False,rdv2eUnknown,False,FPrior.Witness,0)or not Child(rdv2crPreviousPassive,FReceipt.Expected,FPrior)then Exit;
 if FClosing or FNegative or(FBorrowFloor=High(UInt64))or not FPrior.Accepts(FReceipt)or not FPort.EffectCurrent(FReceipt,FPrior.Clone)then Exit(Decline);
 if FClosing or FNegative then Exit(Decline);
 FBeginOwnerAttempted:=True;FLocalUnknown:=True;FBorrowId:=0;
 A:=FPort.BeginBorrow(FReceipt,FPrior.Clone,FBorrowId);
 case A of
 rdv2baDeniedNoBorrow:begin if FBorrowId<>0 then Exit;FLocalUnknown:=False;Exit(Decline)end;
 rdv2baAcquired:begin if(FBorrowId=0)or(FBorrowId<=FBorrowFloor)then Exit;FBorrowFloor:=FBorrowId;FLocalUnknown:=False;FLocalBorrow:=True end;
 else Exit end;
 Prepared:=False;KnownMarked:=False;NoNativeBorrow:=False;
 try
  if not OwnerTurn or not CurrentMount or not WitnessCurrent(FPrior.Witness)then Exit;
  R:=Request(rdv2loBegin);R.Detached:=FPrior.Clone;R.Witness:=FPrior.Witness;R.BorrowId:=FBorrowId;SendOnce(R,FBeginNativeAttempted);
  if not Debt(rdv2pBorrowed,False,rdv2eUnknown,False,FPrior.Witness,FBorrowId)then begin
   // A real accepted later edge can retire native admission before Begin.
   // Exact unchanged Delivered/null borrow readback permits no-call negative ONLY after natural local release.
   NoNativeBorrow:=Debt(rdv2pDelivered,False,rdv2eUnknown,False,FPrior.Witness,0)and
    Child(rdv2crPreviousPassive,FReceipt.Expected,FPrior)and WitnessCurrent(FPrior.Witness)
  end else begin
  FEffect:=rdv2eUnknown;
  // No effect if denied before setter. Every external proof may reenter and latch close.
  // A failed independent witness is held, never converted to a known no-call disposition.
  if not WitnessCurrent(FPrior.Witness)then Exit;
  CanEffect:=not FClosing and not FNegative and FPort.EffectCurrent(FReceipt,FPrior.Clone);
  if not OwnerTurn or not WitnessCurrent(FPrior.Witness)then Exit;
  // Final local cut AFTER all fallible owner/source reattestation, immediately before the sole setter.
  if FClosing or FNegative or not CanEffect then FEffect:=rdv2eNotApplied
  else begin
   FApplyAttempted:=True;
   try FPort.ApplySelection(FReceipt,FBorrowId,FEffect)except FEffect:=rdv2eUnknown end
  end;
  // Exactly one effect mark, BEFORE the first fallible complete owner postread.
  R:=Request(rdv2loEffect);R.Effect:=FEffect;R.BorrowId:=FBorrowId;SendOnce(R,FEffectAttempted);
  if(FEffect=rdv2eUnknown)or not Debt(rdv2pBorrowed,True,FEffect,False,FPrior.Witness,FBorrowId)then Exit;
  KnownMarked:=True;if FReadAfterAttempted then Exit;FReadAfterAttempted:=True;
  if not FPort.ReadAfter(FReceipt,FBorrowId,FAfter)or not OwnerTurn then Exit;
  FAfter:=FAfter.Clone;FAfter.Validate(FReceipt.Mount.Token);
  if FEffect=rdv2eCommitted then Prepared:=FPrior.ExactCommit(FReceipt,FAfter)else Prepared:=FPrior.Matches(FAfter);
  Prepared:=Prepared and WitnessCurrent(FAfter.Witness)
  end
 finally
  // Actual synchronous owner callback has naturally returned. Release local borrow exactly once,
  // even on adverse. No guessed force or retry of unknown local release.
  if FEndOwnerAttempted then raise ERuneProtocolError.Create('C2 V2 repeated local release');FEndOwnerAttempted:=True;
  try Released:=FPort.EndBorrow(FReceipt,FBorrowId)except Released:=False end;
  if Released then FLocalBorrow:=False else FLocalUnknown:=True
 end;
 if Released and NoNativeBorrow and not FApplyAttempted and not FEffectAttempted then begin
  FBorrowId:=0;Exit(Decline) // retain global issued local borrow floor, no native borrow was accepted
 end;
 if not Released or not KnownMarked or not Prepared or not OwnerTurn or not WitnessCurrent(FAfter.Witness)then Exit;
 R:=Request(rdv2loReturned);R.Witness:=FAfter.Witness;R.BorrowId:=FBorrowId;SendOnce(R,FReturnedAttempted);
 if not Debt(rdv2pReturned,True,FEffect,True,FAfter.Witness,FBorrowId)then Exit;
 FStep:=stReturned;Result:=True
end;
function TRuneDetailTreeV2Selection.Resolve:Boolean;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;C:TRuneDetailTreeV2LeafChild;
begin
 Result:=False;if FLocalBorrow or FLocalUnknown or not WitnessCurrent(FAfter.Witness)or not Debt(rdv2pReturned,True,FEffect,True,FAfter.Witness,FBorrowId)then Exit;
 R:=Request(rdv2loResolve);R.Detached:=FAfter.Clone;R.Witness:=FAfter.Witness;R.Effect:=FEffect;R.BorrowId:=FBorrowId;SendOnce(R,FResolveAttempted);
 if FEffect=rdv2eCommitted then begin
  if not Debt(rdv2pStaged,True,FEffect,True,FAfter.Witness,FBorrowId)or not FPort.NativeChild(FReceipt,C)or
   not FReceipt.CommittedPair(C.Pair)or not C.Matches(FReceipt,rdv2crStaged,C.Pair,FAfter)then Exit;
  FCandidate:=C.Pair;FStep:=stStaged
 end else begin
  FTerminal:=Default(TRuneDetailTreeV2Terminal);FTerminal.Receipt:=FReceipt;FTerminal.Outcome:=rdv2oRejected;FTerminal.Actual:=FReceipt.Expected;
  if not State(S)or not S.TerminalMatches(FTerminal,False,FAfter.Witness,FBorrowId)then Exit;
  FStep:=stTerminal
 end;
 Result:=True
end;
function TRuneDetailTreeV2Selection.Adopt:Boolean;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;
begin
 Result:=False;if not WitnessCurrent(FAfter.Witness)or not Debt(rdv2pStaged,True,rdv2eCommitted,True,FAfter.Witness,FBorrowId)or
 not Child(rdv2crStaged,FCandidate,FAfter)then Exit;
 R:=Request(rdv2loAdopt);R.Actual:=FCandidate;R.Witness:=FAfter.Witness;R.BorrowId:=FBorrowId;SendOnce(R,FAdoptAttempted);
 FTerminal:=Default(TRuneDetailTreeV2Terminal);FTerminal.Receipt:=FReceipt;FTerminal.Outcome:=rdv2oCommitted;FTerminal.Actual:=FCandidate;
 if not State(S)or not S.TerminalMatches(FTerminal,False,FAfter.Witness,FBorrowId)or
 not Child(rdv2crAdoptedAwaitAck,FCandidate,FAfter)then Exit;
 FStep:=stTerminal;Result:=True
end;
function TRuneDetailTreeV2Selection.Acknowledge:Boolean;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;Prepared:TMount;StableProof:TRuneDetailTreeV2Snapshot;
begin
 Result:=False;if FLocalBorrow or FLocalUnknown or not CurrentMount or not WitnessCurrent(FAfter.Witness)or
 not State(S)or not S.TerminalMatches(FTerminal,False,FAfter.Witness,FBorrowId)then Exit;
 // All potentially allocating detached copies precede the one native ACK. StableProof is separate
 // from Prepared so a read-port cannot accidentally alias the final mount data.
 Prepared.Publication:=FReceipt.Mount;Prepared.Pair:=FTerminal.Actual;Prepared.Snapshot:=FAfter.Clone;
 StableProof:=Prepared.Snapshot.Clone;
 R:=Request(rdv2loAck);R.Terminal:=FTerminal;R.Witness:=FAfter.Witness;R.BorrowId:=FBorrowId;
 if not CurrentMount or not WitnessCurrent(Prepared.Snapshot.Witness)then Exit;
 SendOnce(R,FAckAttempted);
 if not State(S)or not S.TerminalMatches(FTerminal,True,Prepared.Snapshot.Witness,FBorrowId)or
 not FPort.StableMountCurrent(Prepared.Publication,Prepared.Pair,StableProof)or
 not StableProof.Matches(Prepared.Snapshot)or not CurrentMount or
 not WitnessCurrent(Prepared.Snapshot.Witness)then Exit;
 // The last source witness follows the fallible stable read; exact local Host finish once.
 if FFinishAttempted then Exit;FFinishAttempted:=True;
 if not FPort.FinishTerminal(FTerminal)then Exit;
 // No second read, clone, external callback or fallible source proof after Host released receipt.
 FMounts[FIndex]:=Prepared;FLastSettled:=FTerminal;ResetReceipt;Result:=True
end;
procedure TRuneDetailTreeV2Selection.ResetReceipt;
begin
 FHave:=False;FNegative:=False;FIndex:=-1;FReceipt:=Default(TRuneDetailTreeV2Receipt);FPrior:=Default(TRuneDetailTreeV2Snapshot);
 FAfter:=Default(TRuneDetailTreeV2Snapshot);FBorrowId:=0;FEffect:=rdv2eUnknown;FCandidate:=Default(TRuneIntegratedPairStamp);
 FTerminal:=Default(TRuneDetailTreeV2Terminal);FStep:=stCaptured;
 FBeginOwnerAttempted:=False;FBeginNativeAttempted:=False;FApplyAttempted:=False;FEffectAttempted:=False;FReadAfterAttempted:=False;
 FEndOwnerAttempted:=False;FReturnedAttempted:=False;FResolveAttempted:=False;FAdoptAttempted:=False;FDeclineAttempted:=False;
 FAckAttempted:=False;FFinishAttempted:=False
end;
function TRuneDetailTreeV2Selection.Pump:TRuneDetailTreeV2SelectionDrain;
begin
 if FBusy then Exit(rdv2sdBusy);
 if FHeld or FLocalUnknown then Exit(rdv2sdHeld);
 if not FHave then Exit(rdv2sdIdle);
 if not OwnerTurn then Exit(rdv2sdWaiting);
 FBusy:=True;try
  try
   case FStep of
   stCaptured:begin FPrior:=FMounts[FIndex].Snapshot.Clone;if not ExecuteBorrow then FHeld:=True end;
   stReturned:if not Resolve then FHeld:=True;
   // Hidden private Book adoption is not a Drawn event. The next native offer
   // independently requires actual fresh retained readiness after ACK.
   stStaged:if not Adopt then FHeld:=True;
   stTerminal:begin if Acknowledge then Exit(rdv2sdSettled);FHeld:=True end
   end
  except FHeld:=True end;
  if FHeld then Result:=rdv2sdHeld else Result:=rdv2sdWaiting
 finally FBusy:=False end
end;
procedure TRuneDetailTreeV2Selection.RequestClose;
begin
 if not FPort.OwnerThread then raise ERuneProtocolError.Create('C2 V2 close requires creating owner thread');FClosing:=True
end;
function C2FamilySameRelations(const A,B:TRuneIntegratedDetailRelations):Boolean;
var I:Integer;
begin Result:=False;if Length(A)<>Length(B)then Exit;for I:=0 to High(A)do if not A[I].Matches(B[I])then Exit;Result:=True end;
constructor TRuneDetailTreeV2Family.Create(Port:TRuneDetailTreeV2FamilyPort;Leaf:TRuneDetailTreeV2Selection);
begin
 inherited Create;if(Port=nil)or(Leaf=nil)or(Leaf.FPort<>Port)then raise ERuneProtocolError.Create('C2 V2 same family/leaf owner port required');
 FPort:=Port;FLeaf:=Leaf;FRemoveIndex:=-1
end;
procedure TRuneDetailTreeV2Family.BeforeDestruction;
begin if Tracking or(FLeaf.MountCount<>0)then raise ERuneProtocolError.Create('C2 V2 family custody remains');inherited end;
function TRuneDetailTreeV2Family.Tracking:Boolean;
begin Result:=FTracking or FBusy or FLocalRead or FHeld or FLeaf.Tracking end;
function TRuneDetailTreeV2Family.CleanupPending:Boolean;
begin Result:=FBusy or FHeld or FLocalRead or FLeaf.CleanupPending or(FTracking and(FClosing or FHasLoad or FTerminal.Valid or FEnableAttempted or FDisableAttempted or FCollapseAttempted))end;
function TRuneDetailTreeV2Family.MountedCount:Integer;
begin Result:=FLeaf.MountCount end;
function TRuneDetailTreeV2Family.LocalReadActive:Boolean;
begin Result:=FLocalRead end;
function TRuneDetailTreeV2Family.OwnerTurn:Boolean;
begin try Result:=FPort.OwnerThread and FPort.OwnerTurn except Result:=False end end;
function TRuneDetailTreeV2Family.State(out S:TRuneDetailTreeV2FamilyState):Boolean;
begin
 S:=Default(TRuneDetailTreeV2FamilyState);Result:=OwnerTurn and FPort.NativeFamilyState(FScope,S)and S.MatchesBinding(FScope,FPair)and OwnerTurn
end;
function TRuneDetailTreeV2Family.LastAckCurrent(const S:TRuneDetailTreeV2FamilyState):Boolean;
begin Result:=(S.LastAck.Kind=FLastAck.Kind)and((FLastAck.Kind=rdv2fuNone)or S.LastAck.Matches(FLastAck))end;
function TRuneDetailTreeV2Family.LedgerMatches(const S:TRuneDetailTreeV2FamilyState;Added,Removed:Integer):Boolean;
var I,J:Integer;M:TRuneDetailTreeV2FamilyMount;
begin
 Result:=False;if(Added<0)or(Added>1)or(Removed>=FLeaf.FCount)then Exit;J:=0;
 for I:=0 to FLeaf.FCount-1 do if I<>Removed then begin
  if J>=Length(S.Mounted)then Exit;M:=S.Mounted[J];
  if not M.Stable or not M.Publication.Matches(FLeaf.FMounts[I].Publication)or not M.Actual.Matches(FLeaf.FMounts[I].Pair)or
   not M.Witness.Matches(FLeaf.FMounts[I].Snapshot.Witness)then Exit;Inc(J)
 end;
 if Added=1 then begin
  if not FPreparedAdd or(J>=Length(S.Mounted))or(FLeaf.FCount>=4)then Exit;M:=S.Mounted[J];
  if not M.Stable or not M.Publication.Matches(FPrepared.Publication)or not M.Actual.Matches(FPrepared.Pair)or not M.Witness.Matches(FPrepared.Snapshot.Witness)then Exit;Inc(J)
 end;
 Result:=J=Length(S.Mounted)
end;
function TRuneDetailTreeV2Family.RootCurrent:Boolean;
begin Result:=OwnerTurn and FPort.RootCurrent(FScope,FPair,FRootHeader.Clone,FRootBody.Clone,Copy(FRootRelations))and OwnerTurn end;
function TRuneDetailTreeV2Family.ParentCurrent(const Token:TRuneIntegratedDetailTreeToken;out H:TRuneHeaderSnapshot;out B:TRuneIntegratedBodyValue):Boolean;
var I:Integer;
begin
 H:=Default(TRuneHeaderSnapshot);B:=Default(TRuneIntegratedBodyValue);Result:=False;
 if not OwnerTurn or not Token.Valid or not Token.Root.Matches(FScope)or(Token.Registry<>FRegistry)or not RootCurrent then Exit;
 if Token.Parent.Kind=ridtpkRoot then begin
  if not Token.ParentPair.Matches(FPair)or not Token.MatchesRelation(FRootRelations)then Exit;H:=FRootHeader.Clone;B:=FRootBody.Clone;Exit(True)
 end;
 for I:=0 to FLeaf.FCount-1 do if FLeaf.FMounts[I].Publication.Scope.Matches(Token.Parent.Branch)then begin
  if not FLeaf.FMounts[I].Pair.Matches(Token.ParentPair)or not Token.MatchesRelation(FLeaf.FMounts[I].Snapshot.Relations)or
   not BranchWitnessCurrent(Token.Parent.Branch,FLeaf.FMounts[I].Snapshot.Witness)then Exit;
  H:=FLeaf.FMounts[I].Snapshot.Header.Clone;B:=FLeaf.FMounts[I].Snapshot.Body.Clone;Exit(True)
 end
end;
function TRuneDetailTreeV2Family.LoadWitnessCurrent:Boolean;
var W:TRuneDetailTreeV2Witness;
begin Result:=OwnerTurn and FPort.ObserveLoadWitness(FToken,W)and W.Matches(FDetached.Witness)and OwnerTurn end;
function TRuneDetailTreeV2Family.BranchWitnessCurrent(const Branch:TRuneIntegratedDetailTreeBranchScope;const Expected:TRuneDetailTreeV2Witness):Boolean;
var W:TRuneDetailTreeV2Witness;
begin Result:=OwnerTurn and FPort.ObserveWitness(Branch,W)and W.Matches(Expected)and OwnerTurn end;
function TRuneDetailTreeV2Family.SendOnce(const R:TRuneDetailTreeV2ReadRequest;var Attempted:Boolean):TRuneDetailTreeV2FamilyStatus;
begin
 Result:=rdv2fsUnknown;if Attempted or not OwnerTurn then Exit;R.Validate;Attempted:=True;
 try Result:=FPort.NativeReadStatus(R)except Result:=rdv2fsUnknown end
end;
function TRuneDetailTreeV2Family.TokenStatus(Kind:TRuneDetailTreeV2ReadOp;var Attempted:Boolean):TRuneDetailTreeV2FamilyStatus;
var R:TRuneDetailTreeV2ReadRequest;
begin R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=Kind;R.Token:=FToken;Result:=SendOnce(R,Attempted)end;
function TRuneDetailTreeV2Family.ReadDebt(const S:TRuneDetailTreeV2FamilyState;Phase:TRuneIntegratedDetailTreeReadPhase):Boolean;
begin Result:=S.Enabled and(S.Registry=FRegistry)and(S.Debt.Kind=rdv2fuRead)and S.Debt.Read.Token.Matches(FToken)and
 (S.Debt.Read.Phase=Phase)and LastAckCurrent(S)and LedgerMatches(S,0,-1)end;
procedure TRuneDetailTreeV2Family.ResetLoad;
begin
 FHasLoad:=False;FNegative:=False;FLocalRead:=False;FLocalReturned:=False;FReadCalled:=False;FReadGood:=False;
 FBeginAttempted:=False;FBeginOK:=False;FReturnedAttempted:=False;FCancelAttempted:=False;FRejectAttempted:=False;FResolveAttempted:=False;
 FAdoptAttempted:=False;FDiscardAttempted:=False;FToken:=Default(TRuneIntegratedDetailTreeToken);FDetached:=Default(TRuneDetailTreeV2Snapshot);
 FPrepared:=Default(TRuneDetailTreeV2Selection.TMount);FStableProof:=Default(TRuneDetailTreeV2Selection.TMount);FPreparedAdd:=False;FLoadPublication:=Default(TRuneIntegratedDetailTreePublication)
end;
procedure TRuneDetailTreeV2Family.ResetFamily;
begin
 ResetLoad;FTracking:=False;FEnabled:=False;FClosing:=False;FHeld:=False;FEnableAttempted:=False;FDisableAttempted:=False;
 FEnableStatus:=rdv2fsUnknown;FScope:=Default(TRuneIntegratedScope);FPair:=Default(TRuneIntegratedPairStamp);FRegistry:=0;
 FRootHeader:=Default(TRuneHeaderSnapshot);FRootBody:=Default(TRuneIntegratedBodyValue);FRootRelations:=nil;
 FTerminal:=Default(TRuneDetailTreeV2FamilyTerminal);FLastAck:=Default(TRuneDetailTreeV2FamilyTerminal);
 FCollapseAttempted:=False;FCollapse:=Default(TRuneIntegratedDetailTreePublication);FAckAttempted:=False;FFinishAttempted:=False;FRemoveIndex:=-1;
 // Preserve leaf FBorrowFloor across disabled/re-enabled same root. No source or native action.
 FLeaf.FClosing:=False
end;
function TRuneDetailTreeV2Family.Hold:TRuneDetailTreeV2FamilyDrain;
begin FHeld:=True;Result:=rdv2fdHeld end;
function TRuneDetailTreeV2Family.Enable(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
var S,S2:TRuneDetailTreeV2FamilyState;H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;Rels:TRuneIntegratedDetailRelations;R:TRuneDetailTreeV2ReadRequest;
begin
 Result:=False;if Tracking or(FLeaf.MountCount<>0)or not OwnerTurn or not Scope.Valid or not Pair.Valid or(Pair.Body.SourceEpoch<>Scope.OwnerIncarnation)then Exit;
 ResetFamily;FBusy:=True;try
  try
   if not FPort.NativeFamilyState(Scope,S)or not S.MatchesBinding(Scope,Pair)or S.Enabled or not S.Idle or(Length(S.Mounted)<>0)or FClosing then Exit;
   if not FPort.ReadRoot(Scope,Pair,H,B,Rels)or FClosing then Exit;H.Validate;B.ValidateFor(H);ValidateRuneIntegratedDetailRelations(Rels,B);
   if not H.Stamp.Matches(Pair.Header)or not FPort.RootCurrent(Scope,Pair,H.Clone,B.Clone,Copy(Rels))or FClosing then Exit;
   if not OwnerTurn or not FPort.NativeFamilyState(Scope,S2)or not S2.MatchesBinding(Scope,Pair)or S2.Enabled or not S2.Idle or
    (Length(S2.Mounted)<>0)or(S.LastAck.Kind<>S2.LastAck.Kind)or(S.LastAck.Valid and not S2.LastAck.Matches(S.LastAck))or FClosing then Exit;
   FScope:=Scope;FPair:=Pair;FRootHeader:=H.Clone;FRootBody:=B.Clone;FRootRelations:=Copy(Rels);FLastAck:=S.LastAck;FTracking:=True;
   R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roEnable;R.Scope:=Scope;R.Expected:=Pair;R.Relations:=Copy(FRootRelations);
   FEnableStatus:=SendOnce(R,FEnableAttempted);if not FEnableAttempted then begin ResetFamily;Exit end;
   if not State(S)or not S.Idle or(Length(S.Mounted)<>0)or not LastAckCurrent(S)then begin FHeld:=True;Exit end;
   if not S.Enabled then begin if FEnableStatus=rdv2fsDenied then ResetFamily else FHeld:=True;Exit end;
   if(FEnableStatus=rdv2fsDenied)or(S.Registry<=Scope.Lease)then begin FHeld:=True;Exit end;
   FEnabled:=True;FRegistry:=S.Registry;FEnableAttempted:=False;Result:=True
  except if FTracking then FHeld:=True end
 finally FBusy:=False;if not FTracking then ResetFamily end
end;
function TRuneDetailTreeV2Family.CaptureLoadCore(const Token:TRuneIntegratedDetailTreeToken;Negative:Boolean):Boolean;
begin
 Result:=False;if not FTracking or not FEnabled or FBusy or FHeld or FLeaf.Tracking or FHasLoad or FTerminal.Valid or
  FCollapseAttempted or FDisableAttempted or not Token.Valid or not Token.Root.Matches(FScope)or(Token.Registry<>FRegistry)then Exit;
 if Negative then begin if not OwnerTurn or not FPort.IgnoredLoadCurrent(Token)then Exit end
 else if not FPort.OwnerThread or not FPort.CaptureLoadCurrent(Token)then Exit;
 ResetLoad;FHasLoad:=True;FNegative:=Negative or FClosing;FToken:=Token;Result:=True
end;
function TRuneDetailTreeV2Family.CaptureLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=CaptureLoadCore(Token,False)end;
function TRuneDetailTreeV2Family.CaptureIgnoredLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=CaptureLoadCore(Token,True)end;
function TRuneDetailTreeV2Family.CaptureLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 Result:=FTracking and FEnabled and not FBusy and not FClosing and not FHeld and not FHasLoad and not FTerminal.Valid and
 not FCollapseAttempted and not FDisableAttempted and FLeaf.Capture(Receipt)
end;
function TRuneDetailTreeV2Family.CaptureIgnoredLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 Result:=FTracking and FEnabled and not FBusy and not FHeld and not FHasLoad and not FTerminal.Valid and
 not FCollapseAttempted and not FDisableAttempted and FLeaf.CaptureIgnored(Receipt)
end;
procedure TRuneDetailTreeV2Family.RequestClose;
begin
 if not FPort.OwnerThread then raise ERuneProtocolError.Create('C2 V2 family close owner thread');
 FClosing:=True;FLeaf.RequestClose
end;
function TRuneDetailTreeV2Family.ReadBorrow(const S:TRuneDetailTreeV2FamilyState):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;S2:TRuneDetailTreeV2FamilyState;CanRead:Boolean;
begin
 Result:=False;if not FBeginAttempted or not ReadDebt(S,ridtrpBorrowed)then Exit;
 if FLocalReturned then Exit(not FLocalRead);
 CanRead:=FBeginOK and not FClosing and not FNegative and not S.Debt.Read.Cancel and ParentCurrent(FToken,H,B)and
  State(S2)and ReadDebt(S2,ridtrpBorrowed)and not S2.Debt.Read.Cancel and OwnerTurn;
 if FClosing or not CanRead then FNegative:=True;
 FLocalRead:=True;
 try
  if not FNegative then begin
   FReadCalled:=True; // exactly one actual provider callback, only natural return matters
   try
    FReadGood:=FPort.ReadChild(FToken,H.Clone,B.Clone,FDetached);
    if FReadGood then begin FDetached:=FDetached.Clone;FDetached.Validate(FToken)end
   except FReadGood:=False end;
  end
 finally FLocalRead:=False;FLocalReturned:=True end;
 if FClosing then FNegative:=True;
 Result:=True
end;
function TRuneDetailTreeV2Family.ReadPrepared(const S:TRuneDetailTreeV2FamilyState):Boolean;
var C:TRuneDetailTreeV2MountedChild;P:TRuneIntegratedDetailTreePublication;
begin
 Result:=False;if not FResolveAttempted or not ReadDebt(S,ridtrpStaged)or not S.Debt.Read.HasPublication then Exit;
 P:=S.Debt.Read.Publication;
 if not FPort.NativeReadChild(FToken,C)or(C.Role<>rdv2crLoadStaged)or not C.Mount.Matches(P)or not C.Pair.Matches(P.Pair)or
  not C.Payload.Witness.Matches(FDetached.Witness)or
  (RuneIntegratedHeaderJson(C.Payload.Header)<>RuneIntegratedHeaderJson(FDetached.Header))or not C.Payload.Body.SameContent(FDetached.Body)or
  not C.Payload.View.Matches(FDetached.View)or not C2FamilySameRelations(C.Payload.Relations,FDetached.Relations)then Exit;
 // Actual provider source must still be the same occurrence before hidden native Adopt.
 if not LoadWitnessCurrent or not BranchWitnessCurrent(P.Scope,FDetached.Witness)then Exit;
 FPrepared.Publication:=P;FPrepared.Pair:=C.Pair;FPrepared.Snapshot:=FDetached.Clone;FStableProof:=FPrepared;
 FStableProof.Snapshot:=FPrepared.Snapshot.Clone;FPreparedAdd:=True;Result:=True
end;

function TRuneDetailTreeV2Family.RecognizeTerminal(const S:TRuneDetailTreeV2FamilyState):Boolean;
var T:TRuneIntegratedDetailTreeTerminal;I:Integer;Added,Removed:Integer;
begin
 Result:=False;if not LastAckCurrent(S)or(S.Terminal.Kind<>rdv2fuRead)or FTerminal.Valid then Exit;
 T:=S.Terminal.Read;Added:=0;Removed:=-1;
 case T.Kind of
 ridttkMounted:begin
  if not FHasLoad or not FAdoptAttempted or not FPreparedAdd or not T.Token.Matches(FToken)or
   not T.Publication.Matches(FPrepared.Publication)or not T.Actual.Matches(FPrepared.Pair)then Exit;Added:=1
 end;
 ridttkCancelled:if not FHasLoad or not FCancelAttempted or not T.Token.Matches(FToken)or FLocalRead then Exit;
 // A failed read-only Resolve may itself positively retire the exact returned token.
 ridttkRejected:if not FHasLoad or not(FRejectAttempted or FResolveAttempted)or not FLocalReturned or
  not FReturnedAttempted or not T.Token.Matches(FToken)or FLocalRead then Exit;
 ridttkDiscarded:if not FHasLoad or not FDiscardAttempted or not T.Token.Matches(FToken)or not T.Publication.Matches(FLoadPublication)then Exit;
 ridttkCollapsed:begin
  if FHasLoad or FLeaf.Tracking then Exit;
  Removed:=FLeaf.MountIndex(T.Publication);if Removed<0 then Exit;
  if not FLeaf.FMounts[Removed].Pair.Matches(T.Actual)or(FCollapseAttempted and not FCollapse.Matches(T.Publication))then Exit;
  for I:=0 to FLeaf.FCount-1 do if FLeaf.FMounts[I].Publication.Scope.Under(T.Publication.Scope)then Exit
 end;
 else Exit end;
 if not LedgerMatches(S,Added,Removed)then Exit;
 // Prepared mounted payload was cloned before Adopt. Keep removal index only,
 // no second mutable ledger. All local mutation follows exact read ACK.
 FRemoveIndex:=Removed;FTerminal:=S.Terminal;Result:=True
end;
function TRuneDetailTreeV2Family.Acknowledge(const S:TRuneDetailTreeV2FamilyState):Boolean;
var R:TRuneDetailTreeV2ReadRequest;Added,I:Integer;
begin
 Result:=False;if not FTerminal.Valid or(FLocalRead)or FLeaf.Tracking then Exit;
 Added:=0;if FTerminal.Read.Kind=ridttkMounted then Added:=1;
 if not LedgerMatches(S,Added,FRemoveIndex)then Exit;
 if S.Terminal.Matches(FTerminal)then begin
  if FAckAttempted or not LastAckCurrent(S)then Exit;
  R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roAck;R.Terminal:=FTerminal;
  if Added=1 then begin
   // Reattest true current provider after actual worker terminal/ledger read. No source Apply or second payload read.
   if not FPreparedAdd or not BranchWitnessCurrent(FPrepared.Publication.Scope,FPrepared.Snapshot.Witness)then Exit;
   R.Witness:=FPrepared.Snapshot.Witness
  end;
  SendOnce(R,FAckAttempted);Exit(FAckAttempted)
 end;
 if not FAckAttempted or not S.Acknowledged(FTerminal)or not S.Idle or FFinishAttempted then Exit;
 if Added=1 then begin
  if not FPort.StableMountCurrent(FPrepared.Publication,FPrepared.Pair,FStableProof.Snapshot)or
   not FStableProof.Publication.Matches(FPrepared.Publication)or not FStableProof.Pair.Matches(FPrepared.Pair)or
   not FStableProof.Snapshot.Matches(FPrepared.Snapshot)or not BranchWitnessCurrent(FPrepared.Publication.Scope,FPrepared.Snapshot.Witness)then Exit
 end
 else if FRemoveIndex>=0 then begin
  if not FPort.CollapsedMountCurrent(FTerminal.Read.Publication,FTerminal.Read.Actual)then Exit
 end;
 FFinishAttempted:=True;if not FPort.FinishReadTerminal(FTerminal,FHasLoad)then Exit;
 // Exact local Host finish is the last call. Only already prepared managed assignments follow.
 if Added=1 then begin FLeaf.FMounts[FLeaf.FCount]:=FPrepared;Inc(FLeaf.FCount)end
 else if FRemoveIndex>=0 then begin
  for I:=FRemoveIndex to FLeaf.FCount-2 do FLeaf.FMounts[I]:=FLeaf.FMounts[I+1];
  Dec(FLeaf.FCount);FLeaf.FMounts[FLeaf.FCount]:=Default(TRuneDetailTreeV2Selection.TMount)
 end;
 FLastAck:=FTerminal;FTerminal:=Default(TRuneDetailTreeV2FamilyTerminal);FAckAttempted:=False;FFinishAttempted:=False;FRemoveIndex:=-1;
 FCollapseAttempted:=False;FCollapse:=Default(TRuneIntegratedDetailTreePublication);
 if FHasLoad then ResetLoad;Result:=True
end;
function TRuneDetailTreeV2Family.StartCollapse:Boolean;
var I,J,Best:Integer;Leaf:Boolean;R:TRuneDetailTreeV2ReadRequest;
begin
 Result:=False;if FHasLoad or FTerminal.Valid or FLeaf.Tracking or FCollapseAttempted or(FLeaf.FCount=0)then Exit;
 Best:=-1;for I:=0 to FLeaf.FCount-1 do begin
  Leaf:=True;for J:=0 to FLeaf.FCount-1 do if FLeaf.FMounts[J].Publication.Scope.Under(FLeaf.FMounts[I].Publication.Scope)then Leaf:=False;
  if Leaf and((Best<0)or(FLeaf.FMounts[I].Publication.Scope.Path.Count>=FLeaf.FMounts[Best].Publication.Scope.Path.Count))then Best:=I
 end;
 if Best<0 then Exit;FCollapse:=FLeaf.FMounts[Best].Publication;
 R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roCollapse;R.Publication:=FCollapse;R.Branch:=FCollapse.Scope;R.Expected:=FLeaf.FMounts[Best].Pair;
 SendOnce(R,FCollapseAttempted);Result:=FCollapseAttempted
end;
function TRuneDetailTreeV2Family.PumpCore:TRuneDetailTreeV2FamilyDrain;
var I:Integer;S,S2:TRuneDetailTreeV2FamilyState;R:TRuneDetailTreeV2ReadRequest;H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;
 D:TRuneDetailTreeV2SelectionDrain;ExpectedLeafAck:TRuneDetailTreeV2FamilyTerminal;
begin
 if not FTracking then Exit(rdv2fdDisabled);
 if FLeaf.Tracking then begin
  if FClosing then FLeaf.RequestClose;D:=FLeaf.Pump;
  if D=rdv2sdHeld then Exit(Hold);
  if D<>rdv2sdSettled then Exit(rdv2fdWaiting);
  // Single ledger was updated by the exact leaf ACK. Observe the same global terminal identity,
  // no second mount writer and no source re-read.
  ExpectedLeafAck:=Default(TRuneDetailTreeV2FamilyTerminal);ExpectedLeafAck.Kind:=rdv2fuLeaf;ExpectedLeafAck.Leaf:=FLeaf.FLastSettled;
  if not State(S)or not S.LastAck.Matches(ExpectedLeafAck)or not LedgerMatches(S,0,-1)then Exit(Hold);
  FLastAck:=S.LastAck;Exit(rdv2fdChanged)
 end;
 // Each turn is bounded; each mutating native call is a one-shot attempt with independent readback.
 for I:=1 to 12 do begin
  if not State(S)then Exit(Hold);
  if FDisableAttempted then begin
   if S.Enabled or not S.Idle or(S.Registry<>0)or(Length(S.Mounted)<>0)or(FLeaf.MountCount<>0)or not LastAckCurrent(S)then Exit(Hold);
   ResetFamily;Exit(rdv2fdDisabled)
  end;
  if not FEnabled or not S.Enabled or(S.Registry<>FRegistry)then Exit(Hold);
  if FTerminal.Valid then begin
   if not Acknowledge(S)then Exit(Hold);
   if not FTerminal.Valid then Exit(rdv2fdChanged);
   Continue
  end;
  if not LastAckCurrent(S)then Exit(Hold);
  if S.Terminal.Valid then begin if not RecognizeTerminal(S)then Exit(Hold);Continue end;
  if not LedgerMatches(S,0,-1)then Exit(Hold);
  if FCollapseAttempted then Exit(Hold);
  if FHasLoad then begin
   if(S.Debt.Kind<>rdv2fuRead)or not S.Debt.Read.Token.Matches(FToken)then Exit(Hold);
   if FClosing then FNegative:=True;
   case S.Debt.Read.Phase of
    ridtrpIssued:begin
     if FNegative and not S.Debt.Read.Cancel then begin if FCancelAttempted then Exit(Hold);TokenStatus(rdv2roCancel,FCancelAttempted);if not FCancelAttempted then Exit(Hold)end;
     Exit(rdv2fdWaiting)
    end;
    ridtrpDelivered:begin
     if S.Debt.Read.Cancel then Exit(Hold);
     if FBeginAttempted then begin FNegative:=True;if FBeginOK then Exit(Hold)end;
     if not FNegative and(not ParentCurrent(FToken,H,B)or not State(S2)or not ReadDebt(S2,ridtrpDelivered)or S2.Debt.Read.Cancel)then FNegative:=True;
     if FClosing then FNegative:=True;
     if FNegative then begin if FCancelAttempted then Exit(Hold);TokenStatus(rdv2roCancel,FCancelAttempted);if not FCancelAttempted then Exit(Hold)end
     else begin FBeginOK:=TokenStatus(rdv2roBegin,FBeginAttempted)=rdv2fsOK;if not FBeginAttempted then Exit(Hold)end;
     Continue
    end;
    ridtrpBorrowed:begin
     if not ReadBorrow(S)or not State(S2)or not ReadDebt(S2,ridtrpBorrowed)then Exit(Hold);
     if FClosing then FNegative:=True;
     if FNegative and not S2.Debt.Read.Cancel then begin
      if FCancelAttempted then Exit(Hold);TokenStatus(rdv2roCancel,FCancelAttempted);if not FCancelAttempted then Exit(Hold);Continue
     end;
     if not FLocalReturned or FLocalRead or FReturnedAttempted then Exit(Hold);
     TokenStatus(rdv2roReturned,FReturnedAttempted);if not FReturnedAttempted then Exit(Hold);Continue
    end;
    ridtrpReturned:begin
     if not FReturnedAttempted or not FLocalReturned or FLocalRead or FResolveAttempted or FRejectAttempted then Exit(Hold);
     if FClosing or FNegative or not ParentCurrent(FToken,H,B)then begin FNegative:=True;if FCancelAttempted then Exit(Hold);TokenStatus(rdv2roCancel,FCancelAttempted);if not FCancelAttempted then Exit(Hold)end
     else if not FReadCalled or not FReadGood then begin TokenStatus(rdv2roReject,FRejectAttempted);if not FRejectAttempted then Exit(Hold)end
     else begin
      if not State(S2)or not ReadDebt(S2,ridtrpReturned)or S2.Debt.Read.Cancel then Exit(Hold);
      if not LoadWitnessCurrent or FClosing then begin FNegative:=True;Continue end;
      R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roResolve;R.Token:=FToken;R.Detached:=FDetached.Clone;R.Witness:=FDetached.Witness;
      if not LoadWitnessCurrent or FClosing then begin FNegative:=True;Continue end;
      SendOnce(R,FResolveAttempted);if not FResolveAttempted then Exit(Hold)
     end;Continue
    end;
    ridtrpStaged:begin
     if not FResolveAttempted or not S.Debt.Read.HasPublication then Exit(Hold);
     if FLoadPublication.Valid and not FLoadPublication.Matches(S.Debt.Read.Publication)then Exit(Hold);
     FLoadPublication:=S.Debt.Read.Publication;
     if FClosing or FNegative or FAdoptAttempted or not ReadPrepared(S)or not ParentCurrent(FToken,H,B)then FNegative:=True;
     if FClosing then FNegative:=True;
     R:=Default(TRuneDetailTreeV2ReadRequest);R.Publication:=FLoadPublication;
     if FNegative then begin if FDiscardAttempted then Exit(Hold);R.Kind:=rdv2roDiscard;SendOnce(R,FDiscardAttempted);if not FDiscardAttempted then Exit(Hold)end
     else begin
      if not State(S2)or not ReadDebt(S2,ridtrpStaged)or not S2.Debt.Read.HasPublication or not S2.Debt.Read.Publication.Matches(FLoadPublication)then Exit(Hold);
      if not LoadWitnessCurrent or not BranchWitnessCurrent(FLoadPublication.Scope,FDetached.Witness)or FClosing then begin FNegative:=True;Continue end;
      R.Kind:=rdv2roAdopt;R.Witness:=FDetached.Witness;SendOnce(R,FAdoptAttempted);if not FAdoptAttempted then Exit(Hold)
     end;Continue
    end;
    else Exit(Hold)
   end
  end;
  if not S.Idle then Exit(rdv2fdWaiting); // existing exact host ignored capture, never mint a provider read
  if not FClosing and not RootCurrent then RequestClose;
  if FClosing then begin
   if FLeaf.MountCount<>0 then begin if not StartCollapse then Exit(Hold);Continue end;
   R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roDisable;R.Scope:=FScope;R.Registry:=FRegistry;SendOnce(R,FDisableAttempted);if not FDisableAttempted then Exit(Hold);Continue
  end;
  Exit(rdv2fdIdle)
 end;
 Result:=rdv2fdWaiting
end;
function TRuneDetailTreeV2Family.Pump:TRuneDetailTreeV2FamilyDrain;
begin
 if FBusy or FLocalRead then Exit(rdv2fdBusy);if FHeld then Exit(rdv2fdHeld);
 if not FTracking then Exit(rdv2fdDisabled);if not OwnerTurn then Exit(rdv2fdWaiting);
 FBusy:=True;try try Result:=PumpCore except Result:=Hold end finally FBusy:=False end
end;

end.
