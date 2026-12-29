// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneDetailTreeV2SelectionOwnerTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel,RuneIntegratedDetailTreeV2Selection;
type
 TPort=class(TRuneDetailTreeV2Port)
 public
  Lane:TRuneDetailTreeV2Selection;
  Mount:TRuneIntegratedDetailTreePublication;
  Pair,Candidate:TRuneIntegratedPairStamp;
  Source,Prior:TRuneDetailTreeV2Snapshot;
  Native:TRuneDetailTreeV2LeafState;
  CurrentReceipt:TRuneDetailTreeV2Receipt;
  InCallback,InBorrow,Ignored,Reject,Fault,Collapsed,CloseOnEffect,CloseOnFinalWitness,EffectProofSeen,AckStableDrift:Boolean;
  ApplyCalls,ReadCalls,BeginCalls,EndCalls,AckCalls,FinishCalls:Integer;
  Serial,BorrowFloor:UInt64;
  Order:string;
  constructor Create(MaxWitness:Boolean=False);
  function Issue(Kind:TRuneDetailTreeV2ActionKind):TRuneDetailTreeV2Receipt;
  function Fire(Kind:TRuneDetailTreeV2ActionKind;Negative:Boolean):Boolean;
  function Drain:Boolean;
  function OwnerThread:Boolean;override;
  function OwnerTurn:Boolean;override;
  function CaptureCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;override;
  function IgnoredCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;override;
  function StableMountCurrent(const P:TRuneIntegratedDetailTreePublication;const A:TRuneIntegratedPairStamp;
    const State:TRuneDetailTreeV2Snapshot):Boolean;override;
  function CollapsedMountCurrent(const P:TRuneIntegratedDetailTreePublication;const A:TRuneIntegratedPairStamp):Boolean;override;
  function ObserveWitness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;override;
  function EffectCurrent(const Receipt:TRuneDetailTreeV2Receipt;const Before:TRuneDetailTreeV2Snapshot):Boolean;override;
  function BeginBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Before:TRuneDetailTreeV2Snapshot;out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;override;
  procedure ApplySelection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);override;
  function ReadAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;override;
  function EndBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;override;
  function NativeState(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;override;
  function NativeChild(const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;override;
  procedure NativeStatus(const Request:TRuneDetailTreeV2LeafRequest);override;
  function FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;override;
 end;
var Checks:Integer;
procedure Need(V:Boolean);begin if not V then raise Exception.Create('synthetic owner invariant')end;
procedure Check(V:Boolean;const S:string);begin Need(V);Inc(Checks);Writeln('PASS ',S)end;
constructor TPort.Create(MaxWitness:Boolean);
var K:TRuneTableKey;Root:TRuneIntegratedScope;
begin
 inherited Create;Serial:=22;BorrowFloor:=100;
 Root.Root:='neutral_v2_leaf';Root.Lease:=10;Root.OwnerIncarnation:=9;Root.Attachment:=11;Root.DocumentGeneration:=12;
 Source.Header.Stamp.Source:=100;Source.Header.Stamp.Columns:=1;Source.Header.Stamp.Filters:=1;Source.Header.Stamp.Order:=1;Source.Header.Stamp.Choices:=1;
 Source.Header.SourceTotal:=2;Source.Header.AllowZeroVisible:=True;K:=TRuneTableKey.Unsigned(1);
 SetLength(Source.Header.Columns,1);Source.Header.Columns[0].Key:=K;Source.Header.Columns[0].Caption:='C';Source.Header.Columns[0].Visible:=True;
 Source.Header.Columns[0].MinWidth:=28;Source.Header.Columns[0].MaxWidth:=4096;Source.Header.Columns[0].EffectiveWidth:=112;
 SetLength(Source.Header.VisibleOrder,1);Source.Header.VisibleOrder[0]:=K;Source.Body.Data.Selection:=TRuneTableSelection.Clear;Source.Body.Data.Sort:=TRuneTableSort.None;
 SetLength(Source.Body.Data.Columns,1);Source.Body.Data.Columns[0]:=TRuneTableColumn.Make(K,'C',112);
 SetLength(Source.Body.Data.Rows,2);Source.Body.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(1),['same']);Source.Body.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(2),['same']);
 Source.View.Interactive:=True;Source.View.Mode:=ribsmCell;Source.View.ClearAllowed:=True;Source.View.SelectionEpoch:=1;
 Source.Witness.InstanceId:=700;Source.Witness.Lifetime:=800;Source.Witness.Revision:=1;if MaxWitness then Source.Witness.Revision:=High(UInt64);
 Mount.Token.Root:=Root;Mount.Token.Registry:=20;Mount.Token.Nonce:=21;Mount.Token.Parent.Kind:=ridtpkRoot;Mount.Token.Parent.Root:=Root;
 Mount.Token.ParentPair.Header:=Source.Header.Stamp;Mount.Token.ParentPair.Body.Version.Generation:=19;Mount.Token.ParentPair.Body.Version.Revision:=1;
 Mount.Token.ParentPair.Body.DataEpoch:=1;Mount.Token.ParentPair.Body.SourceEpoch:=9;Mount.Token.Path.Count:=1;
 Mount.Token.Path.Parts[0].MasterOccurrence:='u:1';Mount.Token.Path.Parts[0].Relation:='detail';Mount.Token.RelationRevision:=7;
 Mount.Serial:=22;Mount.Scope.Root:=Root;Mount.Scope.Registry:=20;Mount.Scope.Lease:=22;Mount.Scope.SourceIncarnation:=100;Mount.Scope.Path:=Mount.Token.Path;
 Pair.Header:=Source.Header.Stamp;Pair.Body.Version.Generation:=110;Pair.Body.Version.Revision:=1;Pair.Body.DataEpoch:=1;Pair.Body.SourceEpoch:=100;Mount.Pair:=Pair;
 Need(Mount.Valid);Source.Validate(Mount.Token);Lane:=TRuneDetailTreeV2Selection.Create(Self);Need(Lane.AddSettledMount(Mount,Pair,Source))
end;
function TPort.Issue(Kind:TRuneDetailTreeV2ActionKind):TRuneDetailTreeV2Receipt;
begin
 Inc(Serial);Prior:=Source.Clone;Result:=Default(TRuneDetailTreeV2Receipt);Result.Serial:=Serial;Result.Registry:=Mount.Scope.Registry;
 Result.Root:=Mount.Scope.Root;Result.Branch:=Mount.Scope;Result.Mount:=Mount;Result.Expected:=Pair;Result.Action.Kind:=Kind;
 if Kind=rdv2akSelect then begin Result.Action.Target.Kind:=ribtCell;Result.Action.Target.Row:=TRuneTableKey.Unsigned(2);Result.Action.Target.Column:=TRuneTableKey.Unsigned(1)end;
 Need(Result.Valid);CurrentReceipt:=Result;Native:=Default(TRuneDetailTreeV2LeafState);Native.Receipt:=Result;Native.Phase:=rdv2pDelivered;Native.Witness:=Source.Witness;Order:=''
end;
function TPort.Fire(Kind:TRuneDetailTreeV2ActionKind;Negative:Boolean):Boolean;
var R:TRuneDetailTreeV2Receipt;
begin
 R:=Issue(Kind);Ignored:=Negative;
 if Negative then Exit(Lane.CaptureIgnored(R));
 InCallback:=True;try Result:=Lane.Capture(R)finally InCallback:=False end
end;
function TPort.Drain:Boolean;
var I:Integer;D:TRuneDetailTreeV2SelectionDrain;
begin Result:=False;for I:=1 to 8 do begin D:=Lane.Pump;if D=rdv2sdSettled then Exit(True);if D=rdv2sdHeld then Exit end end;
function TPort.OwnerThread:Boolean;begin Result:=True end;
function TPort.OwnerTurn:Boolean;begin Result:=not InCallback end;
function TPort.CaptureCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;begin Result:=InCallback and Receipt.Matches(CurrentReceipt)end;
function TPort.IgnoredCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;begin Result:=not InCallback and Ignored and Receipt.Matches(CurrentReceipt)end;
function TPort.StableMountCurrent(const P:TRuneIntegratedDetailTreePublication;const A:TRuneIntegratedPairStamp;const State:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Result:=OwnerTurn and not Collapsed and P.Matches(Mount)and A.Matches(Pair)and State.Matches(Source);
 if Result and AckStableDrift and Native.HasLastAck then begin AckStableDrift:=False;Inc(Source.Witness.Revision)end
end;
function TPort.CollapsedMountCurrent(const P:TRuneIntegratedDetailTreePublication;const A:TRuneIntegratedPairStamp):Boolean;
begin Result:=OwnerTurn and Collapsed and P.Matches(Mount)and A.Matches(Pair)end;
function TPort.ObserveWitness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;
begin
 Witness:=Source.Witness;Result:=OwnerTurn and Branch.Matches(Mount.Scope);
 if Result and CloseOnFinalWitness and EffectProofSeen and(Native.Phase=rdv2pBorrowed)and not Native.HasEffect then begin
  CloseOnFinalWitness:=False;Lane.RequestClose
 end
end;
function TPort.EffectCurrent(const Receipt:TRuneDetailTreeV2Receipt;const Before:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Result:=OwnerTurn and Receipt.Matches(CurrentReceipt)and Before.Matches(Source);
 if Result and(Native.Phase=rdv2pBorrowed)then begin
  EffectProofSeen:=True;
  if CloseOnEffect then begin CloseOnEffect:=False;Lane.RequestClose end
 end
end;
function TPort.BeginBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Before:TRuneDetailTreeV2Snapshot;out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;
begin Need(EffectCurrent(Receipt,Before)and not InBorrow);Inc(BeginCalls);Inc(BorrowFloor);BorrowId:=BorrowFloor;InBorrow:=True;Order:=Order+'B';Result:=rdv2baAcquired end;
procedure TPort.ApplySelection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);
begin
 Need(OwnerTurn and InBorrow and Receipt.Matches(CurrentReceipt)and(BorrowId=BorrowFloor)and(Native.Phase=rdv2pBorrowed)and not Native.HasEffect);
 Inc(ApplyCalls);Order:=Order+'A';if Fault then raise Exception.Create('synthetic possible effect');
 if Reject then begin Effect:=rdv2eRejected;Exit end;
 Inc(Source.Witness.Revision);Inc(Source.View.SelectionEpoch);Source.View.HasTarget:=Receipt.Action.Kind=rdv2akSelect;
 Source.View.Target:=Default(TRuneIntegratedBodyTarget);if Source.View.HasTarget then Source.View.Target:=Receipt.Action.Target;
 Effect:=rdv2eCommitted
end;
function TPort.ReadAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;
begin Need(OwnerTurn and InBorrow and Receipt.Matches(CurrentReceipt)and(BorrowId=BorrowFloor)and Native.HasEffect);Inc(ReadCalls);Order:=Order+'R';State:=Source.Clone;Result:=True end;
function TPort.EndBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;
begin Need(InBorrow and Receipt.Matches(CurrentReceipt)and(BorrowId=BorrowFloor));Inc(EndCalls);Order:=Order+'E';InBorrow:=False;Result:=True end;
function TPort.NativeState(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;
begin State:=Native;Result:=OwnerTurn and State.Valid and State.Receipt.Matches(Receipt)end;
function TPort.NativeChild(const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;
begin
 Child:=Default(TRuneDetailTreeV2LeafChild);Child.Receipt:=Receipt;
 if Native.Phase=rdv2pDelivered then begin Child.Role:=rdv2crPreviousPassive;Child.Pair:=Receipt.Expected;Child.Payload:=Prior.Clone end
 else if Native.Phase=rdv2pStaged then begin Child.Role:=rdv2crStaged;Child.Pair:=Candidate;Child.Payload:=Source.Clone end
 else if Native.HasTerminal and(Native.Terminal.Outcome=rdv2oCommitted)then begin Child.Role:=rdv2crAdoptedAwaitAck;Child.Pair:=Candidate;Child.Payload:=Source.Clone end;
 Child.Payload.Witness:=Default(TRuneDetailTreeV2Witness);Result:=OwnerTurn and(Child.Role<>rdv2crNone)and Receipt.Matches(CurrentReceipt)
end;
procedure TPort.NativeStatus(const Request:TRuneDetailTreeV2LeafRequest);
var T:TRuneDetailTreeV2Terminal;R:TRuneDetailTreeV2LeafRequest;
begin
 R:=ReadRuneDetailTreeV2LeafRequest(Request.ToJson);Need(OwnerTurn and R.Receipt.Matches(CurrentReceipt));
 case R.Kind of
 rdv2loBegin:begin Need(InBorrow and(R.BorrowId=BorrowFloor)and R.Detached.Matches(Prior));Order:=Order+'b';Native.Phase:=rdv2pBorrowed;Native.BorrowId:=R.BorrowId end;
 rdv2loEffect:begin Need(InBorrow and not Native.HasEffect);Order:=Order+'M';Native.HasEffect:=True;Native.Effect:=R.Effect;if R.Effect=rdv2eUnknown then Native.Phase:=rdv2pUncertain end;
 rdv2loReturned:begin Need(not InBorrow and R.Witness.Matches(Source.Witness));Order:=Order+'t';Native.Phase:=rdv2pReturned;Native.Returned:=True;Native.Witness:=R.Witness end;
 rdv2loResolve:begin Need(not InBorrow and R.Detached.Matches(Source));Order:=Order+'s';
  if R.Effect=rdv2eCommitted then begin Candidate:=Pair;Inc(Candidate.Body.Version.Revision);Inc(Candidate.Body.DataEpoch);Native.Phase:=rdv2pStaged end
  else begin T:=Default(TRuneDetailTreeV2Terminal);T.Receipt:=R.Receipt;T.Outcome:=rdv2oRejected;T.Actual:=Pair;Native.Phase:=rdv2pNone;Native.HasEffect:=False;Native.Returned:=False;Native.HasTerminal:=True;Native.Terminal:=T end
 end;
 rdv2loAdopt:begin Need(R.Actual.Matches(Candidate));Order:=Order+'d';T:=Default(TRuneDetailTreeV2Terminal);T.Receipt:=R.Receipt;T.Outcome:=rdv2oCommitted;T.Actual:=Candidate;
  Native.Phase:=rdv2pNone;Native.HasEffect:=False;Native.Returned:=False;Native.HasTerminal:=True;Native.Terminal:=T
 end;
 rdv2loDecline:begin Need(not InBorrow and R.Detached.Matches(Prior));Order:=Order+'n';T:=Default(TRuneDetailTreeV2Terminal);T.Receipt:=R.Receipt;T.Outcome:=rdv2oCancelled;T.Actual:=Pair;
  Native.Phase:=rdv2pNone;Native.HasTerminal:=True;Native.Terminal:=T
 end;
 rdv2loAck:begin Need(Native.HasTerminal and Native.Terminal.Matches(R.Terminal));Order:=Order+'k';Inc(AckCalls);Native.HasTerminal:=False;Native.HasLastAck:=True;Native.LastAck:=R.Terminal;Pair:=R.Terminal.Actual end;
 else Need(False)end;
 Need(Native.Valid)
end;
function TPort.FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;
begin Need(Native.HasLastAck and Native.LastAck.Matches(Terminal)and not InBorrow);Inc(FinishCalls);Order:=Order+'f';Result:=True end;
var P,Q:TPort;R,Decoded:TRuneDetailTreeV2Receipt;N:TRuneDetailTreeV2Snapshot;Req:TRuneDetailTreeV2LeafRequest;BadRead:Boolean;
begin
 P:=TPort.Create;
 R:=P.Issue(rdv2akSelect);Decoded:=ReadRuneDetailTreeV2LeafEvent('{"version":2,"receipt":'+R.ToJson+'}');
 Check(Decoded.Matches(R),'exact version2 leaf event');
 BadRead:=False;try Decoded:=ReadRuneDetailTreeV2LeafEvent('{"version":1,"receipt":'+R.ToJson+'}')except BadRead:=True end;
 Check(BadRead,'v1 event cannot enter v2');
 Req:=Default(TRuneDetailTreeV2LeafRequest);Req.Kind:=rdv2loBegin;Req.Receipt:=R;Req.Detached:=P.Source.Clone;Req.Witness:=P.Source.Witness;Req.BorrowId:=101;
 Check(ReadRuneDetailTreeV2LeafRequest(Req.ToJson).BorrowId=101,'typed begin exact witness and borrow');
 BadRead:=False;try Req:=ReadRuneDetailTreeV2LeafRequest(StringReplace(Req.ToJson,'"borrow":101','"borrow":0',[]))except BadRead:=True end;
 Check(BadRead,'zero borrow denied');
 N:=P.Source.Clone;N.View.HasTarget:=True;N.View.Target:=R.Action.Target;Inc(N.View.SelectionEpoch);Inc(N.Witness.Revision);
 Check(P.Source.ExactCommit(R,N),'one independent typed selection successor');
 Inc(N.View.SelectionEpoch);Check(not P.Source.ExactCommit(R,N),'selection epoch skip denied');
 Need(P.Fire(rdv2akSelect,False));Check((P.ApplyCalls=0)and(P.BeginCalls=0),'copy only native callback');
 Check(P.Drain and(P.Order='BbAMREtsdkf')and(P.ApplyCalls=1)and(P.ReadCalls=1)and(P.EndCalls=1)and(P.FinishCalls=1),'posted exactly one apply mark read natural return adopt ACK');
 Need(P.Fire(rdv2akClearSelection,False));Check(P.Drain and not P.Source.View.HasTarget and(P.ApplyCalls=2),'same branch typed clear actual readback');
 P.Reject:=True;Need(P.Fire(rdv2akSelect,False));Check(P.Drain and(P.Order='BbAMREtskf')and(P.ApplyCalls=3)and not P.Source.View.HasTarget,'known owner rejection exact same state');
 Need(P.Fire(rdv2akSelect,True));Check(P.Drain and(P.Order='nkf')and(P.ApplyCalls=3)and(P.BeginCalls=3),'ignored exact preeffect decline no provider');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 Q:=TPort.Create;Q.Fault:=True;Need(Q.Fire(rdv2akSelect,False));
 Check(not Q.Drain and Q.Lane.CleanupPending and(Q.ApplyCalls=1)and(Q.ReadCalls=0)and(Q.EndCalls=1)and not Q.Lane.LocalBorrowActive,'unknown effect marked before any postread held natural borrow release');
 Check((Q.Lane.Pump=rdv2sdHeld)and(Q.ApplyCalls=1)and(Q.AckCalls=0),'held unknown no replay or ACK');
 // Shared-lane close is reentrant during exact last EffectCurrent or WitnessCurrent (not merely Grid adapter).
 P:=TPort.Create;P.CloseOnEffect:=True;Need(P.Fire(rdv2akSelect,False));
 Check(P.Drain and(P.Order='BbMREtskf')and(P.ApplyCalls=0)and(P.ReadCalls=1)and(P.EndCalls=1)and not P.Source.View.HasTarget,'reentrant close in effect proof forbids setter');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 P:=TPort.Create;P.CloseOnFinalWitness:=True;Need(P.Fire(rdv2akSelect,False));
 Check(P.Drain and(P.Order='BbMREtskf')and(P.ApplyCalls=0)and(P.ReadCalls=1)and(P.EndCalls=1)and not P.Source.View.HasTarget,'reentrant close in final witness forbids setter');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 P:=TPort.Create;P.AckStableDrift:=True;Need(P.Fire(rdv2akSelect,False));
 Check(not P.Drain and(P.ApplyCalls=1)and(P.AckCalls=1)and(P.FinishCalls=0)and P.Lane.CleanupPending and
  (P.Lane.Pump=rdv2sdHeld)and(P.AckCalls=1),'post ACK stable read witness drift held before local finish no replay');
 // Exact worker successor is +1, not merely monotone. Exhausted source or model budget must never start an owner borrow.
 P:=TPort.Create;R:=Default(TRuneDetailTreeV2Receipt);R.Serial:=23;R.Registry:=P.Mount.Scope.Registry;
 R.Root:=P.Mount.Scope.Root;R.Branch:=P.Mount.Scope;R.Mount:=P.Mount;R.Expected:=P.Pair;R.Action.Kind:=rdv2akSelect;
 R.Action.Target.Kind:=ribtCell;R.Action.Target.Row:=TRuneTableKey.Unsigned(2);R.Action.Target.Column:=TRuneTableKey.Unsigned(1);
 Need(R.Valid);N:=P.Source.Clone;N.View.HasTarget:=True;N.View.Target:=R.Action.Target;
 Inc(N.View.SelectionEpoch);Inc(N.Witness.Revision,2);
 Check(not P.Source.ExactCommit(R,N),'provider witness revision skip denied');
 N:=P.Source.Clone;N.Witness.Revision:=High(UInt64);
 Check(not N.Accepts(R),'exhausted provider revision denies selection');
 N:=P.Source.Clone;N.View.SelectionEpoch:=High(UInt64);
 Check(not N.Accepts(R),'exhausted selection epoch denies selection');
 R.Expected.Body.Version.Revision:=High(UInt64);R.Expected.Body.DataEpoch:=High(UInt64);
 Check(R.Valid and not P.Source.Accepts(R),'exhausted native pair denies selection');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 P:=TPort.Create(True);Need(P.Fire(rdv2akSelect,False));
 Check(P.Drain and(P.Order='nkf')and(P.BeginCalls=0)and(P.ApplyCalls=0)and(P.ReadCalls=0),'exhausted witness actual preeffect decline with no borrow');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 // Deliberately retained detached synthetic debt, no real host, OS handle or source lifetime.
 // An unresolved owner lane must not be Force/Freed just to obtain a green test.
 Writeln('PASS C2 V2 detached selection-owner checks=',Checks)
end.
