// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneDetailTreeV2FamilyOwnerTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel,RuneIntegratedDetailTreeV2Selection;
type
 TPort=class(TRuneDetailTreeV2FamilyPort)
 public
  Lane:TRuneDetailTreeV2Selection;
  Mount:TRuneIntegratedDetailTreePublication;
  Pair,Candidate:TRuneIntegratedPairStamp;
  Source,Prior:TRuneDetailTreeV2Snapshot;
  Native:TRuneDetailTreeV2LeafState;
  CurrentReceipt:TRuneDetailTreeV2Receipt;
  InCallback,InBorrow,Ignored,Reject,Fault,Collapsed,CloseOnEffect,CloseOnFinalWitness,EffectProofSeen,AckStableDrift:Boolean;
  ApplyCalls,ReadCalls,BeginCalls,EndCalls,AckCalls,FinishCalls,BeginEntries,BeginWitnessCloseCalls:Integer;
  CloseOnBeginWitness,InBeginWitness,AdapterCloseLatched:Boolean;
  Serial,BorrowFloor:UInt64;
  Order:string;
  Family:TRuneDetailTreeV2Family;
  NativeFamily:TRuneDetailTreeV2FamilyState;
  RootH:TRuneHeaderSnapshot;RootB:TRuneIntegratedBodyValue;RootRelations:TRuneIntegratedDetailRelations;
  RootPair,CollapsedPair:TRuneIntegratedPairStamp;
  LoadToken:TRuneIntegratedDetailTreeToken;Loaded:TRuneDetailTreeV2Snapshot;
  WithFamily,LoadIgnored,DriftAfterResolve,DenyNativeBegin,HasParent,RejectDuringResolve,DenyResolveWithoutTerminal:Boolean;
  ParentMount:TRuneIntegratedDetailTreePublication;ParentPair:TRuneIntegratedPairStamp;ParentSource:TRuneDetailTreeV2Snapshot;
  CollapseDepths:string;FirstCollapsedPair:TRuneIntegratedPairStamp;
  LoadCalls,ReadBeginCalls,ReadAckCalls,ReadFinishCalls,DiscardCalls,CollapseCalls,DisableCalls,ResolveCalls:Integer;
  function FireLoad(Negative:Boolean):Boolean;
  procedure PrepareNested;
  procedure SyncLeaf;
  function CaptureLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
  function IgnoredLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
  function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
    out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
    const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
    const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;override;
  function ObserveLoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;override;
  function NativeFamilyState(const Scope:TRuneIntegratedScope;out State:TRuneDetailTreeV2FamilyState):Boolean;override;
  function NativeReadChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;override;
  function NativeReadStatus(const Request:TRuneDetailTreeV2ReadRequest):TRuneDetailTreeV2FamilyStatus;override;
  function FinishReadTerminal(const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;override;

  constructor Create(MaxWitness:Boolean=False;UseFamily:Boolean=False);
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
constructor TPort.Create(MaxWitness:Boolean;UseFamily:Boolean);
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
 Need(Mount.Valid);Source.Validate(Mount.Token);Lane:=TRuneDetailTreeV2Selection.Create(Self);WithFamily:=UseFamily;
 if UseFamily then begin
  RootH:=Source.Header.Clone;RootB:=Source.Body.Clone;RootPair:=Mount.Token.ParentPair;SetLength(RootRelations,1);
  RootRelations[0].Occurrence:='u:1';RootRelations[0].Slot:='detail';RootRelations[0].Revision:=7;
  NativeFamily.Scope:=Root;NativeFamily.Actual:=RootPair;Family:=TRuneDetailTreeV2Family.Create(Self,Lane)
 end else Need(Lane.AddSettledMount(Mount,Pair,Source))
end;
function TPort.Issue(Kind:TRuneDetailTreeV2ActionKind):TRuneDetailTreeV2Receipt;
begin
 Inc(Serial);Prior:=Source.Clone;Result:=Default(TRuneDetailTreeV2Receipt);Result.Serial:=Serial;Result.Registry:=Mount.Scope.Registry;
 Result.Root:=Mount.Scope.Root;Result.Branch:=Mount.Scope;Result.Mount:=Mount;Result.Expected:=Pair;Result.Action.Kind:=Kind;
 if Kind=rdv2akSelect then begin Result.Action.Target.Kind:=ribtCell;Result.Action.Target.Row:=TRuneTableKey.Unsigned(2);Result.Action.Target.Column:=TRuneTableKey.Unsigned(1)end;
 Need(Result.Valid);CurrentReceipt:=Result;Native:=Default(TRuneDetailTreeV2LeafState);Native.Receipt:=Result;Native.Phase:=rdv2pDelivered;Native.Witness:=Source.Witness;Order:='';SyncLeaf
end;
function TPort.Fire(Kind:TRuneDetailTreeV2ActionKind;Negative:Boolean):Boolean;
var R:TRuneDetailTreeV2Receipt;
begin
 R:=Issue(Kind);Ignored:=Negative;
 if Negative then begin if Family<>nil then Exit(Family.CaptureIgnoredLeaf(R))else Exit(Lane.CaptureIgnored(R))end;
 InCallback:=True;try if Family<>nil then Result:=Family.CaptureLeaf(R)else Result:=Lane.Capture(R)finally InCallback:=False end
end;
function TPort.Drain:Boolean;
var I:Integer;D:TRuneDetailTreeV2SelectionDrain;F:TRuneDetailTreeV2FamilyDrain;
begin Result:=False;for I:=1 to 8 do begin
 if Family<>nil then begin F:=Family.Pump;if F=rdv2fdChanged then Exit(True);if F=rdv2fdHeld then Exit end
 else begin D:=Lane.Pump;if D=rdv2sdSettled then Exit(True);if D=rdv2sdHeld then Exit end
 end
end;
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
 if OwnerTurn and HasParent and Branch.Matches(ParentMount.Scope)then begin Witness:=ParentSource.Witness;Exit(True)end;
 if Result and InBeginWitness and CloseOnBeginWitness then begin
  CloseOnBeginWitness:=False;Inc(BeginWitnessCloseCalls);AdapterCloseLatched:=True;Lane.RequestClose
 end;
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
var W:TRuneDetailTreeV2Witness;
begin
 BorrowId:=0;Inc(BeginEntries);Need(EffectCurrent(Receipt,Before)and not InBorrow);
 // Synthetic port mirrors the actual adapter's final reentrant observation/zero-call admission.
 InBeginWitness:=True;try Need(ObserveWitness(Receipt.Branch,W)and W.Matches(Before.Witness))finally InBeginWitness:=False end;
 if AdapterCloseLatched then Exit(rdv2baDeniedNoBorrow);
 Inc(BeginCalls);Inc(BorrowFloor);BorrowId:=BorrowFloor;InBorrow:=True;Order:=Order+'B';Result:=rdv2baAcquired
end;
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
 rdv2loBegin:begin Need(InBorrow and(R.BorrowId=BorrowFloor)and R.Detached.Matches(Prior));Order:=Order+'b';if DenyNativeBegin then Exit;Native.Phase:=rdv2pBorrowed;Native.BorrowId:=R.BorrowId end;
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
 Need(Native.Valid);SyncLeaf
end;
function TPort.FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;
begin Need(Native.HasLastAck and Native.LastAck.Matches(Terminal)and not InBorrow);Inc(FinishCalls);Order:=Order+'f';Result:=True end;
function TPort.FireLoad(Negative:Boolean):Boolean;
begin
 Need((Family<>nil)and NativeFamily.Enabled and NativeFamily.Idle);LoadToken:=Mount.Token;LoadIgnored:=Negative;
 NativeFamily.Debt:=Default(TRuneDetailTreeV2FamilyDebt);NativeFamily.Debt.Kind:=rdv2fuRead;NativeFamily.Debt.Read.Token:=LoadToken;
 NativeFamily.Debt.Read.Phase:=ridtrpDelivered;Need(NativeFamily.Valid);
 if Negative then Exit(Family.CaptureIgnoredLoad(LoadToken));
 InCallback:=True;try Result:=Family.CaptureLoad(LoadToken)finally InCallback:=False end
end;
procedure TPort.PrepareNested;
begin
 Need((Family<>nil)and(Family.MountedCount=1)and NativeFamily.Idle and not HasParent);
 HasParent:=True;ParentMount:=Mount;ParentPair:=Pair;ParentSource:=Source.Clone;
 Mount.Token.Parent:=Default(TRuneIntegratedDetailTreeParent);Mount.Token.Parent.Kind:=ridtpkBranch;Mount.Token.Parent.Branch:=ParentMount.Scope;
 Mount.Token.ParentPair:=ParentPair;Mount.Token.Path:=ParentMount.Scope.Path;Inc(Mount.Token.Path.Count);
 Mount.Token.Path.Parts[1].MasterOccurrence:='u:1';Mount.Token.Path.Parts[1].Relation:='nested';Mount.Token.RelationRevision:=8;
 Inc(Serial);Mount.Token.Nonce:=Serial;Inc(Serial);Mount.Serial:=Serial;Mount.Scope.Lease:=Serial;Mount.Scope.Path:=Mount.Token.Path;Inc(Mount.Scope.SourceIncarnation);
 Source:=ParentSource.Clone;Inc(Source.Header.Stamp.Source);Source.Relations:=nil;Source.View.HasTarget:=False;Source.View.Target:=Default(TRuneIntegratedBodyTarget);
 Source.View.SelectionEpoch:=1;Inc(Source.Witness.InstanceId);Inc(Source.Witness.Lifetime);Source.Witness.Revision:=1;
 Pair.Header:=Source.Header.Stamp;Inc(Pair.Body.Version.Generation);Pair.Body.Version.Revision:=1;Pair.Body.DataEpoch:=1;Pair.Body.SourceEpoch:=Mount.Scope.SourceIncarnation;Mount.Pair:=Pair;
 Need(Mount.Valid);Source.Validate(Mount.Token)
end;
function TPort.CaptureLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=InCallback and Token.Matches(LoadToken)end;
function TPort.IgnoredLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=OwnerTurn and LoadIgnored and Token.Matches(LoadToken)end;
function TPort.ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
 out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Header:=RootH.Clone;Body:=RootB.Clone;Relations:=Copy(RootRelations);Result:=OwnerTurn and Scope.Matches(Mount.Scope.Root)and Pair.Matches(RootPair)end;
function TPort.RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
begin
 Result:=OwnerTurn and Scope.Matches(Mount.Scope.Root)and Pair.Matches(RootPair)and Header.SameState(RootH)and Body.SameContent(RootB)and
 (Length(Relations)=1)and Relations[0].Matches(RootRelations[0])
end;
function TPort.ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Need(OwnerTurn and Family.LocalReadActive and Token.Matches(LoadToken)and
 (NativeFamily.Debt.Read.Phase=ridtrpBorrowed)and not NativeFamily.Debt.Read.Cancel);
 if Token.Parent.Kind=ridtpkRoot then Need(ParentHeader.SameState(RootH)and ParentBody.SameContent(RootB))
 else Need(HasParent and Token.Parent.Branch.Matches(ParentMount.Scope)and ParentHeader.SameState(ParentSource.Header)and ParentBody.SameContent(ParentSource.Body));
 Inc(LoadCalls);State:=Source.Clone;Result:=True
end;
function TPort.ObserveLoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;
begin Witness:=Source.Witness;Result:=OwnerTurn and Token.Matches(LoadToken)end;
function TPort.NativeFamilyState(const Scope:TRuneIntegratedScope;out State:TRuneDetailTreeV2FamilyState):Boolean;
begin State:=NativeFamily;Result:=OwnerTurn and Scope.Matches(State.Scope)and State.Valid end;
function TPort.NativeReadChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;
begin
 Child:=Default(TRuneDetailTreeV2MountedChild);Child.Mount:=Mount;Child.Pair:=Mount.Pair;Child.Role:=rdv2crLoadStaged;Child.Payload:=Loaded.Clone;
 Result:=OwnerTurn and Token.Matches(LoadToken)and(NativeFamily.Debt.Kind=rdv2fuRead)and(NativeFamily.Debt.Read.Phase=ridtrpStaged)
end;
function TPort.NativeReadStatus(const Request:TRuneDetailTreeV2ReadRequest):TRuneDetailTreeV2FamilyStatus;
var R:TRuneDetailTreeV2ReadRequest;T:TRuneDetailTreeV2FamilyTerminal;I:Integer;
 procedure Terminal(Kind:TRuneIntegratedDetailTreeTerminalKind;HasPublication,HasActual:Boolean);
 begin
  T:=Default(TRuneDetailTreeV2FamilyTerminal);T.Kind:=rdv2fuRead;T.Read.Token:=LoadToken;T.Read.Serial:=LoadToken.Nonce;T.Read.Kind:=Kind;
  T.Read.HasPublication:=HasPublication;T.Read.HasActual:=HasActual;
  if HasPublication then T.Read.Publication:=Mount;if HasActual then T.Read.Actual:=Pair;
  if Kind=ridttkCollapsed then begin Inc(Serial);T.Read.Serial:=Serial end;
  Need(T.Valid);NativeFamily.Debt:=Default(TRuneDetailTreeV2FamilyDebt);NativeFamily.Terminal:=T
 end;
begin
 R:=ReadRuneDetailTreeV2ReadRequest(Request.ToJson);Need(OwnerTurn);Result:=rdv2fsOK;
 case R.Kind of
 rdv2roEnable:begin Need(not NativeFamily.Enabled and NativeFamily.Idle and R.Expected.Matches(RootPair));NativeFamily.Enabled:=True;NativeFamily.Registry:=Mount.Scope.Registry end;
 rdv2roBegin:begin Need(NativeFamily.Debt.Read.Token.Matches(R.Token)and(NativeFamily.Debt.Read.Phase=ridtrpDelivered));Inc(ReadBeginCalls);NativeFamily.Debt.Read.Phase:=ridtrpBorrowed end;
 rdv2roReturned:begin Need(not Family.LocalReadActive and(NativeFamily.Debt.Read.Phase=ridtrpBorrowed));if NativeFamily.Debt.Read.Cancel then Terminal(ridttkCancelled,False,False)else NativeFamily.Debt.Read.Phase:=ridtrpReturned end;
 rdv2roResolve:begin
  Need(NativeFamily.Debt.Read.Phase=ridtrpReturned);Need(R.Detached.Matches(Source));Inc(ResolveCalls);
  if RejectDuringResolve or DenyResolveWithoutTerminal then begin
   // A status alone never proves retirement; only one case has the actual exact terminal.
   if RejectDuringResolve then Terminal(ridttkRejected,False,False);
   Exit(rdv2fsDenied)
  end;
  Loaded:=R.Detached.Clone;NativeFamily.Debt.Read.Phase:=ridtrpStaged;
  NativeFamily.Debt.Read.HasPublication:=True;NativeFamily.Debt.Read.Publication:=Mount;
  if DriftAfterResolve then Inc(Source.Witness.Revision)
 end;
 rdv2roAdopt:begin
  Need((NativeFamily.Debt.Read.Phase=ridtrpStaged)and R.Publication.Matches(Mount)and R.Witness.Matches(Source.Witness)and Loaded.Matches(Source));
  Terminal(ridttkMounted,True,True);I:=Length(NativeFamily.Mounted);SetLength(NativeFamily.Mounted,I+1);NativeFamily.Mounted[I].Publication:=Mount;
  NativeFamily.Mounted[I].Role:=rdv2crStable;NativeFamily.Mounted[I].Actual:=Pair;NativeFamily.Mounted[I].Witness:=Source.Witness
 end;
 rdv2roCancel:begin
  if NativeFamily.Debt.Read.Phase=ridtrpBorrowed then NativeFamily.Debt.Read.Cancel:=True else Terminal(ridttkCancelled,False,False)
 end;
 rdv2roReject:Terminal(ridttkRejected,False,False);
 rdv2roDiscard:begin Inc(DiscardCalls);Terminal(ridttkDiscarded,True,False)end;
 rdv2roCollapse:begin
  Need(NativeFamily.Idle and(R.Publication.Matches(Mount))and R.Expected.Matches(Pair)and(Length(NativeFamily.Mounted)>0));
  Inc(CollapseCalls);CollapsedPair:=R.Expected;if CollapseCalls=1 then FirstCollapsedPair:=R.Expected;
  CollapseDepths:=CollapseDepths+IntToStr(Mount.Scope.Path.Count);
  SetLength(NativeFamily.Mounted,Length(NativeFamily.Mounted)-1);Collapsed:=True;Terminal(ridttkCollapsed,True,True)
 end;
 rdv2roAck:begin
  Need(NativeFamily.Terminal.Matches(R.Terminal));if R.Terminal.Read.Kind=ridttkMounted then Need(R.Witness.Matches(Source.Witness));
  Inc(ReadAckCalls);NativeFamily.LastAck:=R.Terminal;NativeFamily.Terminal:=Default(TRuneDetailTreeV2FamilyTerminal)
 end;
 rdv2roDisable:begin Need(NativeFamily.Idle and(Length(NativeFamily.Mounted)=0)and(R.Registry=NativeFamily.Registry));Inc(DisableCalls);NativeFamily.Enabled:=False;NativeFamily.Registry:=0 end;
 else Need(False)end;
 Need(NativeFamily.Valid)
end;
function TPort.FinishReadTerminal(const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;
begin
 Need(NativeFamily.LastAck.Matches(Terminal)and NativeFamily.Idle and(CapturedLoad<>(Terminal.Read.Kind=ridttkCollapsed)));
 Inc(ReadFinishCalls);
 if(Terminal.Read.Kind=ridttkCollapsed)and HasParent then begin
  Mount:=ParentMount;Pair:=ParentPair;Source:=ParentSource.Clone;LoadToken:=Mount.Token;HasParent:=False;Collapsed:=False
 end;
 Result:=True
end;
procedure TPort.SyncLeaf;
var M:TRuneDetailTreeV2FamilyMount;I:Integer;BadUnion:TRuneDetailTreeV2FamilyTerminal;
begin
 if Family=nil then Exit;I:=High(NativeFamily.Mounted);Need((I>=0)and NativeFamily.Mounted[I].Publication.Matches(Mount));
 M:=Default(TRuneDetailTreeV2FamilyMount);M.Publication:=Mount;M.Witness:=Prior.Witness;
 NativeFamily.Debt:=Default(TRuneDetailTreeV2FamilyDebt);NativeFamily.Terminal:=Default(TRuneDetailTreeV2FamilyTerminal);
 if Native.Phase<>rdv2pNone then begin
  NativeFamily.Debt.Kind:=rdv2fuLeaf;NativeFamily.Debt.LeafReceipt:=Native.Receipt;NativeFamily.Debt.LeafPhase:=Native.Phase;
  NativeFamily.Debt.HasEffect:=Native.HasEffect;NativeFamily.Debt.Effect:=Native.Effect;NativeFamily.Debt.Returned:=Native.Returned;
  M.Role:=rdv2crPreviousPassive;M.Previous:=Native.Receipt.Expected;
  if Native.Phase=rdv2pStaged then begin M.Role:=rdv2crStaged;M.Candidate:=Candidate end
 end else if Native.HasTerminal then begin
  NativeFamily.Terminal.Kind:=rdv2fuLeaf;NativeFamily.Terminal.Leaf:=Native.Terminal;M.Actual:=Native.Terminal.Actual;
  if Native.Terminal.Outcome=rdv2oCommitted then begin M.Role:=rdv2crAdoptedAwaitAck;M.Witness:=Source.Witness end else M.Role:=rdv2crStable
 end else if Native.HasLastAck then begin
  // Actual family ACK is a closed union. Reject the old mixed fixture shape, then replace the whole arm.
  if NativeFamily.LastAck.Kind=rdv2fuRead then begin
   BadUnion:=NativeFamily.LastAck;BadUnion.Kind:=rdv2fuLeaf;BadUnion.Leaf:=Native.LastAck;
   Need(not BadUnion.Valid)
  end;
  NativeFamily.LastAck:=Default(TRuneDetailTreeV2FamilyTerminal);
  NativeFamily.LastAck.Kind:=rdv2fuLeaf;NativeFamily.LastAck.Leaf:=Native.LastAck;M.Role:=rdv2crStable;M.Actual:=Pair;M.Witness:=Source.Witness
 end;
 NativeFamily.Mounted[I]:=M;if Native.Phase<>rdv2pUncertain then Need(NativeFamily.Valid)
end;

var P,Q:TPort;R,Decoded:TRuneDetailTreeV2Receipt;N:TRuneDetailTreeV2Snapshot;Req:TRuneDetailTreeV2LeafRequest;BadRead:Boolean;I:Integer;FD:TRuneDetailTreeV2FamilyDrain;ChildAfter,ChildInitial:TRuneIntegratedPairStamp;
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
 P:=TPort.Create;P.DenyNativeBegin:=True;Need(P.Fire(rdv2akSelect,False));
 Check(P.Drain and(P.Order='BbEnkf')and(P.ApplyCalls=0)and(P.ReadCalls=0)and(P.BeginCalls=1)and(P.EndCalls=1),'native Begin denied exact no-borrow natural local release then decline');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);Check(P.Family.Enable(P.Mount.Scope.Root,P.RootPair),'explicit V2 family enabled exact idle root');
 Need(P.FireLoad(False));Check((P.LoadCalls=0)and(P.ReadBeginCalls=0),'versioned load captured no provider or native Begin');
 Check(P.Drain and(P.LoadCalls=1)and(P.ReadBeginCalls=1)and(P.ReadAckCalls=1)and(P.ReadFinishCalls=1)and(P.Family.MountedCount=1),'one actual synthetic readonly load natural return mount ACK same witness');
 Need(P.Fire(rdv2akSelect,False));Check(P.Drain and(P.ApplyCalls=1)and(P.Family.MountedCount=1)and P.CurrentReceipt.CommittedPair(P.Pair),'leaf selection updates same family ledger actual pair');
 P.Family.RequestClose;for I:=1 to 8 do begin FD:=P.Family.Pump;if FD in[rdv2fdDisabled,rdv2fdHeld]then Break end;
 Check((FD=rdv2fdDisabled)and(P.CollapseCalls=1)and(P.DisableCalls=1)and(P.ReadAckCalls=2)and(P.ReadFinishCalls=2)and
  P.CollapsedPair.Matches(P.Pair)and not P.CollapsedPair.Matches(P.Mount.Pair)and(P.Family.MountedCount=0)and(P.LoadCalls=1),'close collapses actual successor pair then positive disable');
 P.Family.Free;P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);Need(P.Family.Enable(P.Mount.Scope.Root,P.RootPair));P.DriftAfterResolve:=True;Need(P.FireLoad(False));
 Check(P.Drain and(P.LoadCalls=1)and(P.DiscardCalls=1)and(P.ReadFinishCalls=1)and(P.Family.MountedCount=0),'initial staged witness drift discarded no mount or second provider read');
 P.Family.RequestClose;Need(P.Family.Pump=rdv2fdDisabled);P.Family.Free;P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);Need(P.Family.Enable(P.Mount.Scope.Root,P.RootPair));Need(P.FireLoad(True));
 Check(P.Drain and(P.LoadCalls=0)and(P.ReadBeginCalls=0)and(P.ReadAckCalls=1)and(P.Family.MountedCount=0),'ignored versioned load exact cancel ACK no source read');
 P.Family.RequestClose;Need(P.Family.Pump=rdv2fdDisabled);P.Family.Free;P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);SetLength(P.Source.Relations,1);P.Source.Relations[0].Occurrence:='u:1';P.Source.Relations[0].Slot:='nested';P.Source.Relations[0].Revision:=8;
 Need(P.Family.Enable(P.Mount.Scope.Root,P.RootPair));Need(P.FireLoad(False));Need(P.Drain);P.PrepareNested;
 Need(P.FireLoad(False));Check(P.Drain and(P.Family.MountedCount=2)and(P.LoadCalls=2),'two actual owner readonly loads independent nested occurrence');
 N:=P.ParentSource.Clone;ChildInitial:=P.Pair;Need(P.Fire(rdv2akSelect,False));Need(P.Drain);ChildAfter:=P.Pair;
 Check(P.CurrentReceipt.CommittedPair(ChildAfter)and N.Matches(P.ParentSource)and(P.Family.MountedCount=2),'nested leaf selection preserves parent payload and witness');
 P.Family.RequestClose;for I:=1 to 10 do begin FD:=P.Family.Pump;if FD in[rdv2fdDisabled,rdv2fdHeld]then Break end;
 Check((FD=rdv2fdDisabled)and(P.CollapseDepths='21')and(P.CollapseCalls=2)and(P.ReadFinishCalls=4)and(P.Family.MountedCount=0)and P.FirstCollapsedPair.Matches(ChildAfter)and not P.FirstCollapsedPair.Matches(ChildInitial),
  'nested close deepest actual selected pair before parent and positive disabled root');
 P.Family.Free;P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);Need(P.Family.Enable(P.Mount.Scope.Root,P.RootPair));P.RejectDuringResolve:=True;N:=P.Source.Clone;
 Need(P.FireLoad(False));Need(P.Drain);
 Check((P.LoadCalls=1)and(P.ResolveCalls=1)and(P.ReadAckCalls=1)and(P.ReadFinishCalls=1)and(P.Family.MountedCount=0)and
  (P.NativeFamily.LastAck.Read.Kind=ridttkRejected)and(P.ApplyCalls=0)and N.Matches(P.Source),
  'read only Resolve denial exact retired Rejected terminal ACK without second read or effect');
 P.Family.RequestClose;Need(P.Family.Pump=rdv2fdDisabled);P.Family.Free;P.Lane.Free;P.Free;
 P:=TPort.Create(False,True);Need(P.Family.Enable(P.Mount.Scope.Root,P.RootPair));P.DenyResolveWithoutTerminal:=True;N:=P.Source.Clone;
 Need(P.FireLoad(False));Check(not P.Drain and(P.Family.Pump=rdv2fdHeld)and(P.LoadCalls=1)and(P.ResolveCalls=1)and
  (P.ReadAckCalls=0)and(P.ReadFinishCalls=0)and(P.ApplyCalls=0)and N.Matches(P.Source),
  'Resolve denied without authoritative terminal holds no replay or ACK');
 P:=TPort.Create;P.CloseOnBeginWitness:=True;N:=P.Source.Clone;Need(P.Fire(rdv2akSelect,False));
 Check(P.Drain and(P.BeginEntries=1)and(P.BeginWitnessCloseCalls=1)and(P.BeginCalls=0)and(P.EndCalls=0)and
  (P.ApplyCalls=0)and(P.ReadCalls=0)and(P.Order='nkf')and(P.AckCalls=1)and(P.FinishCalls=1)and N.Matches(P.Source),
  'reentrant close during adapter final Begin witness no provider borrow or Apply exact Decline ACK');
 P.Collapsed:=True;Need(P.Lane.ForgetCollapsedMount(P.Mount));P.Lane.Free;P.Free;
 // Deliberately retained detached synthetic debt, no real host, OS handle or source lifetime.
 // An unresolved owner lane must not be Force/Freed just to obtain a green test.
 Writeln('PASS C2 V2 detached family-owner checks=',Checks)
end.
