// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedDetailTreeOwnerLaneTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel,RuneIntegratedDetailTreeLane;
type
 TDefaultPort=class(TRuneDetailTreeOwnerPort)
 public
  function OwnerThread:Boolean;override;
  function OwnerTurn:Boolean;override;
  function NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;override;
  function NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;override;
  function NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;override;
 end;
 TReadMode=(rmGood,rmFalse,rmException,rmClose,rmReenter);
 TFakePort=class(TDefaultPort)
 public
  Lane:TRuneIntegratedDetailTreeLane;
  Scope:TRuneIntegratedScope;
  Pair:TRuneIntegratedPairStamp;
  RootHeader:TRuneHeaderSnapshot;
  RootBody:TRuneIntegratedBodyValue;
  RootRelations:TRuneIntegratedDetailRelations;
  State:TRuneIntegratedDetailTreeState;
  Prepared:TRuneIntegratedDetailTreeChild;
  Children:array[0..3]of TRuneIntegratedDetailTreeChild;
  NativeCount:Integer;
  NextSerial,NextSource:UInt64;
  Calls:array[TRuneIntegratedDetailTreeRequestKind]of Integer;
  Order:string;
  ReadCalls,RootReads,RootProofs,BranchProofs,NativeReads,FinishCalls:Integer;
  ThreadOK,InCallback,SourceOK,BranchOK,ReadStateOK,EnableDenied,EnableLost,BeginLost,ResolveReadLoss,ChildMismatch,AckLost,
   InjectPendingAfterAck,FinishOK,CloseDuringRootRead,OwnerThreadThrows,MalformedTerminalRead:Boolean;
  ReadMode:TReadMode;
  ReenterDrain,EnableReenterDrain:TRuneDetailTreeDrain;
  EnableTrackingObserved,EnableCleanupObserved:Boolean;
  LastCollapseDepths:string;
  Captured,Ignored:TRuneIntegratedDetailTreeToken;
  constructor Create;
  function OwnerThread:Boolean;override;
  function OwnerTurn:Boolean;override;
  function CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
  function IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
  function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
   out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
   const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
   const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
   const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
   out Relations:TRuneIntegratedDetailRelations):Boolean;override;
  function NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;override;
  function NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;override;
  function NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;override;
  function FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;override;
  function Mint(const Occurrence:string;ParentIndex:Integer=-1):TRuneIntegratedDetailTreeToken;
  function Fire(const Token:TRuneIntegratedDetailTreeToken):Boolean;
  procedure NativeCollapse(Index:Integer);
  procedure Negative(Kind:TRuneIntegratedDetailTreeTerminalKind;const Token:TRuneIntegratedDetailTreeToken);
  function IndexOf(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
 end;
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText)end;
procedure Need(Value:Boolean);
begin if not Value then raise Exception.Create('fake typed transport invariant')end;
function TDefaultPort.OwnerThread:Boolean;begin Result:=True end;
function TDefaultPort.OwnerTurn:Boolean;begin Result:=True end;
function TDefaultPort.NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;
begin State:=Default(TRuneIntegratedDetailTreeState);Result:=False end;
function TDefaultPort.NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;
begin Child:=Default(TRuneIntegratedDetailTreeChild);Result:=False end;
function TDefaultPort.NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;
begin Result:=rdtsUnknown end;
procedure MakeValue(const Caption,First,Second:string;Source:UInt64;out H:TRuneHeaderSnapshot;out B:TRuneIntegratedBodyValue);
var K:TRuneTableKey;
begin
 H:=Default(TRuneHeaderSnapshot);H.Stamp.Source:=Source;H.Stamp.Columns:=1;H.Stamp.Filters:=1;H.Stamp.Order:=1;H.Stamp.Choices:=1;H.SourceTotal:=1;H.AllowZeroVisible:=True;
 K:=TRuneTableKey.Unsigned(1);SetLength(H.Columns,1);H.Columns[0].Key:=K;H.Columns[0].Caption:=Caption;H.Columns[0].Visible:=True;H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=112;
 SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=K;B:=Default(TRuneIntegratedBodyValue);B.Data.Selection:=TRuneTableSelection.Clear;B.Data.Sort:=TRuneTableSort.None;
 SetLength(B.Data.Columns,1);B.Data.Columns[0]:=TRuneTableColumn.Make(K,Caption,112);
 if Second<>''then begin H.SourceTotal:=2;SetLength(B.Data.Rows,2);B.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(1),[First]);B.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(2),[Second])end
 else begin SetLength(B.Data.Rows,1);B.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(5),[First])end;
 B.ValidateFor(H)
end;
function PairFor(const H:TRuneHeaderSnapshot;Source:UInt64):TRuneIntegratedPairStamp;
begin Result:=Default(TRuneIntegratedPairStamp);Result.Header:=H.Stamp;Result.Body.Version.Generation:=Source+10;Result.Body.Version.Revision:=2;Result.Body.DataEpoch:=2;Result.Body.SourceEpoch:=Source end;
function SameRelations(const A,B:TRuneIntegratedDetailRelations):Boolean;
var I:Integer;
begin Result:=False;if Length(A)<>Length(B)then Exit;for I:=0 to High(A)do if not A[I].Matches(B[I])then Exit;Result:=True end;
constructor TFakePort.Create;
begin
 inherited;ThreadOK:=True;SourceOK:=True;BranchOK:=True;ReadStateOK:=True;FinishOK:=True;NextSerial:=20;NextSource:=100;
 Scope.Root:='neutral_c2_lane';Scope.Lease:=10;Scope.OwnerIncarnation:=9;Scope.Attachment:=11;Scope.DocumentGeneration:=12;
 MakeValue('Root','first','second',91,RootHeader,RootBody);Pair:=PairFor(RootHeader,9);
 SetLength(RootRelations,2);RootRelations[0].Occurrence:='u:1';RootRelations[0].Slot:='detail';RootRelations[0].Revision:=7;
 RootRelations[1]:=RootRelations[0];RootRelations[1].Occurrence:='u:2';
 State:=Default(TRuneIntegratedDetailTreeState);State.Scope:=Scope;State.Actual:=Pair;Lane:=TRuneIntegratedDetailTreeLane.Create(Self)
end;
function TFakePort.OwnerThread:Boolean;begin if OwnerThreadThrows then raise ERuneProtocolError.Create('fixture owner thread fault');Result:=ThreadOK end;
function TFakePort.OwnerTurn:Boolean;begin Result:=ThreadOK and not InCallback end;
function TFakePort.CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=ThreadOK and InCallback and Captured.Matches(Token)end;
function TFakePort.IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=ThreadOK and Ignored.Matches(Token)end;
function TFakePort.ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
 out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Inc(RootReads);Header:=RootHeader.Clone;Body:=RootBody.Clone;Relations:=Copy(RootRelations);
 if CloseDuringRootRead then begin EnableTrackingObserved:=Lane.Tracking;EnableCleanupObserved:=Lane.CleanupPending;EnableReenterDrain:=Lane.Pump;Lane.RequestClose end;
 Result:=OwnerTurn and SourceOK and Scope.Matches(Self.Scope)and Pair.Matches(Self.Pair)end;
function TFakePort.RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
begin Inc(RootProofs);Result:=OwnerTurn and SourceOK and Scope.Matches(Self.Scope)and Pair.Matches(Self.Pair)and Header.SameState(RootHeader)and Body.SameContent(RootBody)and SameRelations(Relations,RootRelations)end;
function TFakePort.IndexOf(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
var I:Integer;
begin Result:=-1;for I:=0 to NativeCount-1 do if Children[I].Publication.Scope.Matches(Scope)then Exit(I)end;
function TFakePort.BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
var I:Integer;
begin Inc(BranchProofs);I:=IndexOf(Scope);Result:=OwnerTurn and BranchOK and(I>=0)and Header.SameState(Children[I].Header)and Body.SameContent(Children[I].Body)and SameRelations(Relations,Children[I].Relations)end;
function TFakePort.ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
begin
 Need(OwnerTurn and Lane.LocalBorrowActive and State.HasPending and State.Pending.Token.Matches(Token)and(State.Pending.Phase=ridtrpBorrowed)and
  (Length(ParentBody.Data.Rows)>0)and ParentHeader.Stamp.Valid);Inc(ReadCalls);Order:=Order+' read';
 Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;
 if ReadMode=rmException then raise ERuneProtocolError.Create('fixture provider exception');
 if ReadMode=rmFalse then Exit(False);
 if ReadMode=rmClose then Lane.RequestClose;
 if ReadMode=rmReenter then ReenterDrain:=Lane.Pump;
 MakeValue('Child','value '+Token.Path.Parts[Token.Path.Count-1].MasterOccurrence,'',92,Header,Body);
 if Token.Path.Count=1 then begin SetLength(Relations,1);Relations[0].Occurrence:='u:5';Relations[0].Slot:='nested';Relations[0].Revision:=8 end;
 Result:=True
end;
function TFakePort.NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;
begin Inc(NativeReads);State:=Self.State;State.Mounted:=Copy(Self.State.Mounted);
 if MalformedTerminalRead and State.HasPending and(State.Pending.Phase=ridtrpBorrowed)then begin
  MalformedTerminalRead:=False;State.HasTerminal:=True;State.Terminal:=Default(TRuneIntegratedDetailTreeTerminal);State.Terminal.Token:=State.Pending.Token;
  State.Terminal.Serial:=State.Pending.Token.Nonce;State.Terminal.Kind:=ridttkCancelled;State.HasPending:=False;State.Pending:=Default(TRuneIntegratedDetailTreePending)
 end;
 Result:=OwnerTurn and ReadStateOK and Scope.Matches(Self.Scope)and State.Valid end;
function TFakePort.NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;
var I:Integer;
begin
 Result:=False;Child:=Default(TRuneIntegratedDetailTreeChild);if not OwnerTurn then Exit;
 if State.HasPending and(State.Pending.Phase=ridtrpStaged)and Prepared.Publication.Token.Matches(Token)then begin
  Child:=Prepared;Child.Header:=Prepared.Header.Clone;Child.Body:=Prepared.Body.Clone;Child.Relations:=Copy(Prepared.Relations);
  if ChildMismatch then Child.Body.Data.Rows[0].Cells[0]:='mismatched actual child';Exit(True)
 end;
 for I:=0 to NativeCount-1 do if Children[I].Publication.Token.Matches(Token)then begin Child:=Children[I];Child.Header:=Child.Header.Clone;Child.Body:=Child.Body.Clone;Child.Relations:=Copy(Child.Relations);Exit(True)end
end;
function TFakePort.Mint(const Occurrence:string;ParentIndex:Integer):TRuneIntegratedDetailTreeToken;
begin
 Need(State.Enabled and not State.HasPending and not State.HasTerminal);Inc(NextSerial);Result:=Default(TRuneIntegratedDetailTreeToken);Result.Root:=Scope;Result.Registry:=State.Registry;Result.Nonce:=NextSerial;
 if ParentIndex<0 then begin Result.Parent.Kind:=ridtpkRoot;Result.Parent.Root:=Scope;Result.ParentPair:=Pair;Result.Path.Count:=1;Result.Path.Parts[0].MasterOccurrence:=Occurrence;Result.Path.Parts[0].Relation:='detail';Result.RelationRevision:=7 end
 else begin Need(ParentIndex<NativeCount);Result.Parent.Kind:=ridtpkBranch;Result.Parent.Branch:=Children[ParentIndex].Publication.Scope;Result.ParentPair:=Children[ParentIndex].Actual;Result.Path:=Result.Parent.Branch.Path;Inc(Result.Path.Count);
  Result.Path.Parts[Result.Path.Count-1].MasterOccurrence:=Occurrence;Result.Path.Parts[Result.Path.Count-1].Relation:='nested';Result.RelationRevision:=8 end;
 Need(Result.Valid);State.HasPending:=True;State.Pending:=Default(TRuneIntegratedDetailTreePending);State.Pending.Token:=Result;State.Pending.Phase:=ridtrpDelivered;Need(State.Valid)
end;
function TFakePort.Fire(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Captured:=Token;InCallback:=True;try Result:=Lane.Capture(Token)finally InCallback:=False;Captured:=Default(TRuneIntegratedDetailTreeToken)end end;
procedure TFakePort.Negative(Kind:TRuneIntegratedDetailTreeTerminalKind;const Token:TRuneIntegratedDetailTreeToken);
begin
 State.HasTerminal:=True;State.Terminal:=Default(TRuneIntegratedDetailTreeTerminal);State.Terminal.Token:=Token;State.Terminal.Serial:=Token.Nonce;State.Terminal.Kind:=Kind;
 if Kind=ridttkDiscarded then begin State.Terminal.HasPublication:=True;State.Terminal.Publication:=Prepared.Publication;Prepared:=Default(TRuneIntegratedDetailTreeChild)end;
 State.HasPending:=False;State.Pending:=Default(TRuneIntegratedDetailTreePending);Need(State.Valid)
end;
procedure TFakePort.NativeCollapse(Index:Integer);
var I:Integer;C:TRuneIntegratedDetailTreeChild;
begin
 Need((Index>=0)and(Index<NativeCount)and not State.HasPending and not State.HasTerminal);C:=Children[Index];
 for I:=0 to NativeCount-1 do Need(not Children[I].Publication.Scope.Under(C.Publication.Scope));
 LastCollapseDepths:=LastCollapseDepths+IntToStr(C.Publication.Scope.Path.Count);Inc(NextSerial);State.HasTerminal:=True;State.Terminal:=Default(TRuneIntegratedDetailTreeTerminal);
 State.Terminal.Serial:=NextSerial;State.Terminal.Token:=C.Publication.Token;State.Terminal.Kind:=ridttkCollapsed;State.Terminal.HasPublication:=True;State.Terminal.Publication:=C.Publication;State.Terminal.HasActual:=True;State.Terminal.Actual:=C.Actual;
 for I:=Index to NativeCount-2 do begin Children[I]:=Children[I+1];State.Mounted[I]:=State.Mounted[I+1]end;
 Dec(NativeCount);Children[NativeCount]:=Default(TRuneIntegratedDetailTreeChild);SetLength(State.Mounted,NativeCount);Need(State.Valid)
end;
function TFakePort.NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;
var T:TRuneIntegratedDetailTreeToken;K:Integer;
begin
 Need(OwnerTurn and not Lane.LocalBorrowActive and not Request.ReadOnly and Request.RootScope.Matches(Scope));Request.Validate;Inc(Calls[Request.Kind]);Result:=rdtsOK;
 case Request.Kind of
 ridtrokEnable:begin
  Order:=Order+' enable';Need(not State.Enabled and Request.Expected.Matches(Pair)and SameRelations(Request.Relations,RootRelations));
  if EnableDenied then Exit(rdtsDenied);if State.HasLastAck then Inc(NextSerial);State.Enabled:=True;State.Registry:=NextSerial;if EnableLost then Result:=rdtsUnknown
 end;
 ridtrokBeginRead:begin Order:=Order+' begin';Need(State.HasPending and State.Pending.Token.Matches(Request.Token)and(State.Pending.Phase=ridtrpDelivered));State.Pending.Phase:=ridtrpBorrowed;if BeginLost then Result:=rdtsUnknown end;
 ridtrokCancel:begin Order:=Order+' cancel';Need(State.HasPending and State.Pending.Token.Matches(Request.Token));T:=State.Pending.Token;
  if State.Pending.Phase in[ridtrpIssued,ridtrpBorrowed]then State.Pending.Cancel:=True else begin Need(State.Pending.Phase in[ridtrpDelivered,ridtrpReturned]);Negative(ridttkCancelled,T)end end;
 ridtrokReturned:begin Order:=Order+' returned';Need(State.HasPending and State.Pending.Token.Matches(Request.Token)and(State.Pending.Phase=ridtrpBorrowed));
  if State.Pending.Cancel then Negative(ridttkCancelled,Request.Token)else State.Pending.Phase:=ridtrpReturned end;
 ridtrokReject:begin Order:=Order+' reject';Need(State.HasPending and State.Pending.Token.Matches(Request.Token)and(State.Pending.Phase=ridtrpReturned));Negative(ridttkRejected,Request.Token)end;
 ridtrokResolve:begin
  Order:=Order+' resolve';Need(State.HasPending and State.Pending.Token.Matches(Request.Token)and(State.Pending.Phase=ridtrpReturned));Inc(NextSerial);Inc(NextSource);
  Prepared:=Default(TRuneIntegratedDetailTreeChild);Prepared.Publication.Token:=Request.Token;Prepared.Publication.Serial:=NextSerial;Prepared.Publication.Scope.Root:=Scope;Prepared.Publication.Scope.Registry:=State.Registry;
  Prepared.Publication.Scope.Lease:=NextSerial;Prepared.Publication.Scope.SourceIncarnation:=NextSource;Prepared.Publication.Scope.Path:=Request.Token.Path;
  Prepared.Header:=Request.Header.Clone;Prepared.Body:=Request.Body.Clone;Prepared.Relations:=Copy(Request.Relations);Prepared.Publication.Pair:=PairFor(Prepared.Header,NextSource);Prepared.Actual:=Prepared.Publication.Pair;
  State.Pending.Phase:=ridtrpStaged;State.Pending.HasPublication:=True;State.Pending.Publication:=Prepared.Publication;
  if ResolveReadLoss then begin ReadStateOK:=False;Result:=rdtsUnknown end
 end;
 ridtrokAdopt:begin
  Order:=Order+' adopt';Need(State.HasPending and(State.Pending.Phase=ridtrpStaged)and Prepared.Publication.Matches(Request.Publication)and(NativeCount<4));Prepared.Adopted:=True;
  Children[NativeCount]:=Prepared;SetLength(State.Mounted,NativeCount+1);State.Mounted[NativeCount].Publication:=Prepared.Publication;State.Mounted[NativeCount].Actual:=Prepared.Actual;Inc(NativeCount);
  State.HasTerminal:=True;State.Terminal:=Default(TRuneIntegratedDetailTreeTerminal);State.Terminal.Token:=Prepared.Publication.Token;State.Terminal.Serial:=State.Terminal.Token.Nonce;State.Terminal.Kind:=ridttkMounted;
  State.Terminal.HasPublication:=True;State.Terminal.Publication:=Prepared.Publication;State.Terminal.HasActual:=True;State.Terminal.Actual:=Prepared.Actual;
  State.HasPending:=False;State.Pending:=Default(TRuneIntegratedDetailTreePending);Prepared:=Default(TRuneIntegratedDetailTreeChild)
 end;
 ridtrokDiscard:begin Order:=Order+' discard';Need(State.HasPending and(State.Pending.Phase=ridtrpStaged)and Prepared.Publication.Matches(Request.Publication));Negative(ridttkDiscarded,Request.Publication.Token)end;
 ridtrokCollapse:begin Order:=Order+' collapse';K:=IndexOf(Request.Branch);Need((K>=0)and Children[K].Publication.Matches(Request.Publication));NativeCollapse(K)end;
 ridtrokAck:begin
  Order:=Order+' ack';Need(State.HasTerminal and State.Terminal.Matches(Request.Terminal));State.HasLastAck:=True;State.LastAck:=State.Terminal;
  State.HasTerminal:=False;State.Terminal:=Default(TRuneIntegratedDetailTreeTerminal);
  if InjectPendingAfterAck then begin InjectPendingAfterAck:=False;Ignored:=Mint('u:2')end;
  if AckLost then Result:=rdtsUnknown
 end;
 ridtrokDisable:begin Order:=Order+' disable';Need(State.Enabled and not State.HasPending and not State.HasTerminal and(NativeCount=0)and(Request.Registry=State.Registry));State.Enabled:=False;State.Registry:=0 end;
 else Need(False)end;
 Need(State.Valid)
end;
function TFakePort.FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;
begin
 Inc(FinishCalls);Order:=Order+' finish';Result:=OwnerTurn and FinishOK and State.Acknowledged(Terminal)and(CapturedLoad=(Terminal.Kind<>ridttkCollapsed))
end;
procedure CloseAndFree(P:TFakePort);
var I:Integer;
begin
 P.Lane.RequestClose;for I:=1 to 4 do if P.Lane.Pump=rdtdDisabled then Break;
 Need(not P.Lane.Tracking and not P.State.Enabled and(P.NativeCount=0));P.Lane.Free;P.Free
end;
procedure Run;
var P:TFakePort;D:TDefaultPort;L:TRuneIntegratedDetailTreeLane;T,T2,T3,T4,Empty:TRuneIntegratedDetailTreeToken;H,H2:TRuneHeaderSnapshot;B,B2:TRuneIntegratedBodyValue;
 R:TRuneIntegratedDetailRelations;N,CallsBefore,SourceBefore:Integer;A:TRuneIntegratedDetailTreeTerminal;Drain:TRuneDetailTreeDrain;
begin
 D:=TDefaultPort.Create;L:=TRuneIntegratedDetailTreeLane.Create(D);try
  Empty:=Default(TRuneIntegratedDetailTreeToken);H:=Default(TRuneHeaderSnapshot);B:=Default(TRuneIntegratedBodyValue);
  Check(not D.ReadRoot(Default(TRuneIntegratedScope),Default(TRuneIntegratedPairStamp),H,B,R)and(Length(R)=0),'C2 default root catalogue denies');
  Check(not D.ReadChild(Empty,H,B,H2,B2,R)and not D.BranchCurrent(Default(TRuneIntegratedDetailTreeBranchScope),H,B,R),'C2 default child and branch provider deny');
  Check(not D.CaptureCurrent(Empty)and not D.IgnoredCurrent(Empty)and not D.FinishTerminal(Default(TRuneIntegratedDetailTreeTerminal),False),'C2 default ingress and local end deny');
  Check(not L.Tracking and(L.Pump=rdtdDisabled)and not L.CleanupPending,'C2 unbound lane has no authority');
 finally L.Free;D.Free end;
 P:=TFakePort.Create;P.ThreadOK:=False;Check(not P.Lane.Enable(P.Scope,P.Pair)and(P.NativeReads=0)and(P.ReadCalls=0),'C2 wrong owner thread denies before transport');
 P.ThreadOK:=True;P.InCallback:=True;Check(not P.Lane.Enable(P.Scope,P.Pair)and(P.Calls[ridtrokEnable]=0),'C2 callback cannot enable');P.InCallback:=False;
 P.EnableDenied:=True;Check(not P.Lane.Enable(P.Scope,P.Pair)and not P.Lane.Tracking and not P.State.Enabled,'C2 definite unsupported exact disabled no debt');
 P.EnableDenied:=False;P.CloseDuringRootRead:=True;Check(not P.Lane.Enable(P.Scope,P.Pair)and not P.Lane.Tracking and(P.Calls[ridtrokEnable]=1),'C2 close during Enable root read prevents native reserve');
 Check(P.EnableTrackingObserved and P.EnableCleanupObserved and(P.EnableReenterDrain=rdtdBusy),'C2 initial owner preflight visibly fences all reentry');P.CloseDuringRootRead:=False;
 P.EnableLost:=True;Check(P.Lane.Enable(P.Scope,P.Pair)and P.Lane.Enabled and(P.Calls[ridtrokEnable]=2),'C2 lost Enable reply exact actual enabled reconciles');
 T:=P.Mint('u:1');CallsBefore:=P.NativeReads;SourceBefore:=P.RootProofs;Check(not P.Lane.Capture(T),'C2 fabricated noncallback capture denied');
 Check(P.Fire(T)and(P.NativeReads=CallsBefore)and(P.RootProofs=SourceBefore)and(P.ReadCalls=0),'C2 real captured token copies only');
 P.InCallback:=True;Check((P.Lane.Pump=rdtdBusy)and(P.Calls[ridtrokBeginRead]=0),'C2 provider and Begin denied in callback');P.InCallback:=False;
 P.ReadMode:=rmReenter;Drain:=P.Lane.Pump;Check((Drain=rdtdMounted)and(P.ReenterDrain=rdtdBusy)and(P.ReadCalls=1),'C2 posted read cannot reenter owner pump');
 Check((P.Calls[ridtrokBeginRead]=1)and(P.Calls[ridtrokReturned]=1)and(P.Calls[ridtrokResolve]=1)and(P.Calls[ridtrokAdopt]=1)and(P.Calls[ridtrokAck]=1)and(P.FinishCalls=1),'C2 one exact Begin Return Resolve Adopt ACK End');
 Check((P.Order=' enable enable begin read returned resolve adopt ack finish')and(P.Lane.MountedCount=1)and not P.Lane.LocalBorrowActive,'C2 exact natural-return order and retained mount');
 Check((P.Lane.Pump=rdtdMounted)and(P.ReadCalls=1)and(P.Calls[ridtrokAck]=1),'C2 settled mount never replays');
 P.ReadMode:=rmGood;T2:=P.Mint('u:2');Need(P.Fire(T2));Check((P.Lane.Pump=rdtdMounted)and(P.Lane.MountedCount=2)and not P.Children[0].Publication.Scope.Matches(P.Children[1].Publication.Scope),'C2 two independent sibling branches');
 T3:=P.Mint('u:5',0);Need(P.Fire(T3));Check((P.Lane.Pump=rdtdMounted)and(P.Lane.MountedCount=3)and(P.BranchProofs>0),'C2 immediate branch source attested for nested read');
 T4:=P.Mint('u:5',1);Need(P.Fire(T4));Check((P.Lane.Pump=rdtdMounted)and(P.Lane.MountedCount=4)and not T3.Path.Matches(T4.Path),'C2 identical child row IDs retain independent full paths');
 Check((P.ReadCalls=4)and(P.Calls[ridtrokAdopt]=4)and(P.Calls[ridtrokAck]=4),'C2 four bounded native mounts no duplicate provider');
 P.Lane.RequestClose;Check(P.Lane.CleanupPending and(P.Calls[ridtrokCollapse]=0),'C2 close request local latch only');
 for N:=1 to 4 do if P.Lane.Pump=rdtdDisabled then Break;
 Check(not P.Lane.Tracking and(P.LastCollapseDepths='2211')and(P.Calls[ridtrokCollapse]=4)and(P.Calls[ridtrokDisable]=1),'C2 deepest-first exact collapse and disable');
 Check((P.Calls[ridtrokAck]=8)and(P.FinishCalls=8)and(P.ReadCalls=4)and not P.State.Enabled,'C2 close ACKs all terminal identities without provider');P.Lane.Free;P.Free;
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));T:=P.Mint('u:1');P.OwnerThreadThrows:=True;Check(not P.Fire(T)and(P.ReadCalls=0)and(P.Calls[ridtrokBeginRead]=0),'C2 callback owner-thread fault cannot escape or invoke provider');
 P.OwnerThreadThrows:=False;P.Ignored:=T;Need(P.Lane.CaptureNegative(T));Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=0)and(P.Calls[ridtrokCancel]=1),'C2 exact ignored fault custody drains negative only');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.MalformedTerminalRead:=True;T:=P.Mint('u:1');Need(P.Fire(T));
 Check((P.Lane.Pump=rdtdCleanupPending)and(P.Calls[ridtrokBeginRead]=1)and(P.Calls[ridtrokAck]=0)and(P.ReadCalls=0),'C2 positive Begin cannot ACK malformed premature terminal');
 Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=0)and(P.Calls[ridtrokCancel]=1)and(P.Calls[ridtrokReturned]=1)and(P.Calls[ridtrokAck]=1),'C2 exact Borrowed recovery ends actual local negative scope before ACK');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.BeginLost:=True;T:=P.Mint('u:1');Need(P.Fire(T));
 Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=0)and(P.Calls[ridtrokBeginRead]=1)and(P.Calls[ridtrokCancel]=1)and(P.Calls[ridtrokReturned]=1),'C2 unknown Begin actual Borrowed negative natural local return no provider');
 Check((P.Order=' enable begin cancel returned ack finish')and(P.Calls[ridtrokResolve]=0)and not P.Lane.LocalBorrowActive,'C2 ambiguous Begin never resolves or replays');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.ReadMode:=rmFalse;T:=P.Mint('u:1');Need(P.Fire(T));Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=1)and(P.Calls[ridtrokReturned]=1)and(P.Calls[ridtrokReject]=1)and(P.Calls[ridtrokResolve]=0),'C2 provider false exact Returned then Reject');
 P.ReadMode:=rmException;T:=P.Mint('u:2');Need(P.Fire(T));Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=2)and(P.Calls[ridtrokReturned]=2)and(P.Calls[ridtrokReject]=2)and(P.Calls[ridtrokAck]=2),'C2 provider exception natural return and sole reject');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.ReadMode:=rmClose;T:=P.Mint('u:1');Need(P.Fire(T));Check((P.Lane.Pump=rdtdDisabled)and(P.ReadCalls=1)and(P.Calls[ridtrokCancel]=1)and(P.Calls[ridtrokReturned]=1)and(P.Calls[ridtrokResolve]=0),'C2 close during actual local borrow settles Cancel Returned before disable');
 Check(P.Order=' enable begin read cancel returned ack finish disable','C2 close borrow exact order no early free');P.Lane.Free;P.Free;
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));T:=P.Mint('u:1');Need(P.Fire(T));Need(P.Lane.Pump=rdtdMounted);P.BranchOK:=False;T2:=P.Mint('u:5',0);Need(P.Fire(T2));
 Check((P.Lane.Pump=rdtdMounted)and(P.ReadCalls=1)and(P.Calls[ridtrokBeginRead]=1)and(P.Calls[ridtrokCancel]=1)and(P.Lane.MountedCount=1),'C2 stale branch preflight cancels without provider');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.ResolveReadLoss:=True;T:=P.Mint('u:1');Need(P.Fire(T));
 Check((P.Lane.Pump=rdtdCleanupPending)and P.Lane.Tracking and(P.ReadCalls=1)and(P.Calls[ridtrokResolve]=1)and(P.Calls[ridtrokAdopt]=0),'C2 lost Resolve State read retains exact debt');
 Check((P.Lane.Pump=rdtdCleanupPending)and(P.ReadCalls=1)and(P.Calls[ridtrokResolve]=1),'C2 unresolved readback no provider or resolve replay');
 P.ReadStateOK:=True;P.ResolveReadLoss:=False;Check((P.Lane.Pump=rdtdMounted)and(P.ReadCalls=1)and(P.Calls[ridtrokResolve]=1)and(P.Calls[ridtrokAdopt]=1),'C2 exact staged readback recovers without replay');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.ChildMismatch:=True;T:=P.Mint('u:1');Need(P.Fire(T));Check((P.Lane.Pump=rdtdIdle)and(P.ReadCalls=1)and(P.Calls[ridtrokResolve]=1)and(P.Calls[ridtrokDiscard]=1)and(P.Calls[ridtrokAdopt]=0),'C2 mismatched actual staged child exact discard not adoption');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));P.AckLost:=True;P.InjectPendingAfterAck:=True;T:=P.Mint('u:1');Need(P.Fire(T));
 Check((P.Lane.Pump=rdtdCleanupPending)and(P.Lane.MountedCount=1)and(P.Calls[ridtrokAck]=1)and(P.FinishCalls=1)and P.State.HasPending,'C2 lost ACK exact tombstone releases old only newer pending held');
 Check(P.Lane.CaptureNegative(P.Ignored),'C2 exact retained ignored token accepts negative custody');
 Check((P.Lane.Pump=rdtdMounted)and(P.ReadCalls=1)and(P.Calls[ridtrokCancel]=1)and(P.Calls[ridtrokAck]=2)and(P.FinishCalls=2),'C2 ignored pending cleanup never invokes provider');CloseAndFree(P);
 P:=TFakePort.Create;Need(P.Lane.Enable(P.Scope,P.Pair));T:=P.Mint('u:1');Need(P.Fire(T));Need(P.Lane.Pump=rdtdMounted);T2:=P.Mint('u:2');Need(P.Fire(T2));Need(P.Lane.Pump=rdtdMounted);
 A:=P.State.LastAck;P.NativeCollapse(0);Check((P.Calls[ridtrokCollapse]=0)and P.State.HasTerminal and not P.State.Terminal.Matches(A),'C2 native renderer terminal-only collapse exact new identity');
 Check((P.Lane.Pump=rdtdMounted)and(P.Lane.MountedCount=1)and(P.ReadCalls=2)and(P.Calls[ridtrokCollapse]=0)and(P.Calls[ridtrokAck]=3),'C2 terminal-only collapse ACK wake removes exact one sibling');
 P.SourceOK:=False;Check((P.Lane.Pump=rdtdDisabled)and(P.Calls[ridtrokCollapse]=1)and(P.Calls[ridtrokDisable]=1)and(P.ReadCalls=2),'C2 stale root exact teardown no new provider');P.Lane.Free;P.Free
end;
begin
 try Run;Writeln('PASS C2 detail tree owner lane checks=',Checks)
 except on E:Exception do begin Writeln(ErrOutput,E.Message);Halt(1)end end
end.
