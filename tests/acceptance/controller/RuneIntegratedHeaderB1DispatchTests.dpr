// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedHeaderB1DispatchTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneTableCellModel,
 RuneIntegratedHeaderModel,RuneIntegratedGridController;
type
 TPassiveProvider=class(TRuneIntegratedGridProvider)
 public
  Calls:Integer;
  function Current(const Expected:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
 end;
function TPassiveProvider.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Inc(Calls);Result:=False end;
function TPassiveProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TPassiveProvider.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Inc(Calls);Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TPassiveProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
function TPassiveProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
procedure TPassiveProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin Inc(Calls);Reply.MarkRejected end;
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText) end;
function ReceiptRejected(const J:string;B1:Boolean):Boolean;
var R:TRuneIntegratedReceipt;
begin Result:=False;try R:=ReadRuneIntegratedReceipt(J,B1);if R.Valid then Exit(False) except on ERuneError do Result:=True end end;
function StateRejected(const J:string;B1:Boolean):Boolean;
var R:TRuneIntegratedReadState;
begin Result:=False;try R:=ReadRuneIntegratedState(J,B1);if R.Scope.Valid then Exit(False) except on ERuneError do Result:=True end end;
function CommitContentOK(const A:TRuneHeaderAction;const Old,Fresh:TRuneHeaderSnapshot;
 const P,Q:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedFilterCommitContent(A,Old,Fresh,P,Q,Body);Result:=True except on ERuneError do Result:=False end end;
function UnchangedContentOK(const A:TRuneHeaderAction;const Old,Fresh:TRuneHeaderSnapshot;
 const P,Q:TRuneIntegratedFilterProfile;const OldBody,NewBody:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedFilterUnchangedContent(A,Old,Fresh,P,Q,OldBody,NewBody);Result:=True except on ERuneError do Result:=False end end;
function OwnerContentOK(const Old,Fresh:TRuneHeaderSnapshot;const P,Q:TRuneIntegratedFilterProfile;
 const OldBody,FreshBody:TRuneIntegratedBodyValue):Boolean;
begin try Result:=RuneIntegratedB1OwnerContentCurrent(Old,Fresh,P,Q,OldBody,FreshBody) except on ERuneError do Result:=False end end;
procedure Run;
var K:TRuneTableKey;H,H2:TRuneHeaderSnapshot;P,P2:TRuneIntegratedFilterProfile;Body,Body2:TRuneIntegratedBodyValue;
 S:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;OldBody:TRuneIntegratedBodyStamp;
 Receipt,Other,Decoded:TRuneIntegratedReceipt;A:TRuneHeaderAction;R,R2:TRuneIntegratedReadState;Tx:TRuneIntegratedTransaction;
 J,HeaderJson,TxJson,BodyJson,EmptyJson,Req:string;Passive:TPassiveProvider;Grid:TRuneIntegratedGridController;
 function Execution(const Value:TRuneIntegratedReadState):Boolean;
 begin Result:=RuneIntegratedB1ExecutionMatches(Value,S,Pair,Receipt,H,P,Body) end;
begin
 K:=TRuneTableKey.Unsigned(1);H:=Default(TRuneHeaderSnapshot);H.Stamp.Source:=91;H.Stamp.Columns:=11;
 H.Stamp.Filters:=12;H.Stamp.Order:=13;H.Stamp.Choices:=14;H.SourceTotal:=1;H.AllowZeroVisible:=True;
 SetLength(H.Columns,1);H.Columns[0].Key:=K;H.Columns[0].Caption:='Text';H.Columns[0].Visible:=True;H.Columns[0].Eligible:=True;
 H.Columns[0].Capabilities:=[rhcVisibility,rhcFilter];H.Columns[0].Operators:=[rhoEqual,rhoContains];
 H.Columns[0].ValueKinds:=[rhsText];H.Columns[0].EntryMode:=rheOwnerDelayed;H.Columns[0].DelayMs:=200;
 H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=112;
 SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=K;
 P:=Default(TRuneIntegratedFilterProfile);P.Enabled:=True;SetLength(P.Columns,1);P.Columns[0].Column:=K;
 P.Columns[0].HasPolicy:=True;P.Columns[0].ClearAllowed:=True;P.Columns[0].Policy.Editor:=rifeText;
 P.Columns[0].Policy.Operators:=[rhoEqual,rhoContains];P.Columns[0].Policy.ValueKinds:=[rhsText];
 P.Columns[0].Policy.EntryMode:=rheOwnerDelayed;P.Columns[0].Policy.DelayMs:=200;P.Columns[0].Policy.EmptyPolicy:=rifepLiteral;
 P.ValidateFor(H);P2:=P.Clone;P2.Columns[0].Policy.EmptyPolicy:=rifepReject;
 Check(P.Columns[0].Policy.EmptyPolicy=rifepLiteral,'profile retained independently of caller array');
 Passive:=TPassiveProvider.Create(nil);try
  Grid:=TRuneIntegratedGridController.Create(nil);try
   Check(not Passive.ReadInlineFilterProfile(H,P2) and not P2.Enabled and not Grid.Active and (Passive.Calls=0),'default provider and controller are passive without binding')
  finally Grid.Free end
 finally Passive.Free end;
 Body:=Default(TRuneIntegratedBodyValue);Body.Data.Selection:=TRuneTableSelection.Clear;Body.Data.Sort:=TRuneTableSort.None;
 SetLength(Body.Data.Columns,1);Body.Data.Columns[0]:=TRuneTableColumn.Make(K,'Text',112);
 SetLength(Body.Data.Rows,1);Body.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(5),['alpha']);Body.ValidateFor(H);
 Check(OwnerContentOK(H,H,P,P,Body,Body),'fresh complete owner header profile body exact');
 H2:=H.Clone;Body2:=Body.Clone;Body2.Data.Rows[0].Cells[0]:='changed actual owner row';
 Check(H2.Stamp.Matches(H.Stamp) and not OwnerContentOK(H,H2,P,P,Body,Body2),'same header stamp changed owner row blocks execution');
 H2:=H.Clone;H2.SourceTotal:=2;Body2:=Body.Clone;SetLength(Body2.Data.Rows,2);
 Body2.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(6),['new row']);
 Check(H2.Stamp.Matches(H.Stamp) and not OwnerContentOK(H,H2,P,P,Body,Body2),'same header stamp changed logical count blocks execution');
 H2:=H.Clone;H2.OpaqueOwnerSummary:='changed owner state';
 Check(H2.Stamp.Matches(H.Stamp) and not OwnerContentOK(H,H2,P,P,Body,Body),'same header stamp changed owner state blocks execution');
 P2:=P.Clone;P2.Columns[0].Policy.EmptyPolicy:=rifepReject;
 Check(not OwnerContentOK(H,H,P,P2,Body,Body),'changed owner profile blocks execution even same header stamp');
 Body2:=Body.Clone;Body2.Data.Rows:=nil;
 Check(not OwnerContentOK(H,H,P,P,Body,Body2),'invalid incomplete fresh owner body blocks execution');
 Pair.Header:=H.Stamp;Pair.Body.Version.Generation:=3;Pair.Body.Version.Revision:=5;Pair.Body.DataEpoch:=7;Pair.Body.SourceEpoch:=9;
 OldBody:=Pair.Body;Dec(OldBody.Version.Revision);Dec(OldBody.DataEpoch);
 S.Root:='neutral_grid';S.Lease:=20;S.OwnerIncarnation:=Pair.Body.SourceEpoch;S.Attachment:=21;S.DocumentGeneration:=22;
 Receipt:=Default(TRuneIntegratedReceipt);
 Receipt.Serial:=High(UInt64);Receipt.Scope:=S;Receipt.Expected:=Pair;
 Check(TryRuneIntegratedFilterText(H,P,K,rhoContains,'alpha',Receipt.Action),'exact typed owner filter candidate');
 J:=Receipt.ToJson;Other:=ReadRuneIntegratedReceipt(J,True);
 Check(Other.Matches(Receipt) and ReceiptRejected(J,False),'B1 receipt explicit profile parser only');
 Other:=Receipt;Other.Action:=Default(TRuneHeaderAction);Other.Action.Kind:=rhaSetColumnVisible;Other.Action.Column:=K;Other.Action.Flag:=False;
 Decoded:=ReadRuneIntegratedReceipt(Other.ToJson);Check(Decoded.Matches(Other),'legacy receipt remains accepted off');
 TxJson:='{"receipt":'+J+',"phase":"executing","effect":null,"view":null,"actual":null}';
 Tx:=ReadRuneIntegratedTransaction('{"transaction":'+TxJson+'}',True);
 Check((Tx.Phase=ritExecuting) and Tx.MatchesReceipt(Receipt) and not Tx.HasEffect,'exact B1 executing transaction decode');
 HeaderJson:=RuneIntegratedB1HeaderJson(H,P);
 BodyJson:='{"snapshot":'+RuneTableCellDataJson(Body.Data,Default(TRuneTableKey),Default(TRuneTableKey),False)+
  ',"capabilities":{"press":false,"double":false,"enter":false,"copy":false}}';
 J:='{"scope":'+S.ToJson+',"actual":'+Pair.ToJson+',"body":'+Pair.Body.ToJson+',"body_value":'+BodyJson+
  ',"header":'+HeaderJson+',"transaction":'+TxJson+',"publication":null,"source_uncertain":false,"retired":false,"presented":false,"enabled":false}';
 R:=ReadRuneIntegratedState(J,True);
 Check(Execution(R) and not R.Presented and not R.Enabled,'current executing B1 pair is exact without guessing Drawn');
 Check(StateRejected(J,False),'default active state parser rejects unrequested B1 profile');
 Check(StateRejected(StringReplace(J,HeaderJson,RuneIntegratedHeaderJson(H),[]),True),'B1 cannot accept silent passive projection');
 R2:=R;R2.Transaction.Phase:=ritClaimed;Check(not Execution(R2),'claimed is not executing authority');
 R2:=R;R2.Transaction.HasEffect:=True;R2.Transaction.Effect:=rheCommitted;Check(not Execution(R2),'already marked effect cannot execute again');
 R2:=R;Inc(R2.Actual.Body.Version.Revision);Check(not Execution(R2),'stale body pair cannot execute');
 R2:=R;Inc(R2.Scope.Lease);Check(not Execution(R2),'different live scope cannot execute');
 R2:=R;R2.Retired:=True;Check(not Execution(R2),'retired pair cannot execute');
 R2:=R;R2.SourceUncertain:=True;Check(not Execution(R2),'uncertain source cannot execute');
 R2:=R;R2.Enabled:=True;Check(not Execution(R2),'impossible enabled executing state refused');
 R2:=R;R2.Transaction.Receipt.Action.Criterion:=Receipt.Action.Criterion.Clone;
 R2.Transaction.Receipt.Action.Criterion.Values[0]:=TRuneHeaderScalar.Text('other');
 Check(not Execution(R2),'same native serial with changed requested operand refused');
 R2:=R;R2.Body:=R.Body.Clone;R2.Body.Data.Rows[0].Cells[0]:='other';Check(not Execution(R2),'same stamp different body content refused');
 R2:=R;P2:=P.Clone;P2.Columns[0].Policy.EmptyPolicy:=rifepReject;R2.ProjectedHeader:=RuneIntegratedB1HeaderJson(H,P2);
 Check(not Execution(R2),'same stamp different policy refused');
 EmptyJson:='{"scope":'+S.ToJson+',"actual":null,"body":'+OldBody.ToJson+',"body_value":null,"header":null,"transaction":null,"publication":null,"source_uncertain":false,"retired":false,"presented":false,"enabled":false}';
 R2:=ReadRuneIntegratedState(EmptyJson,True);Check(not R2.HasPair and R2.Scope.Matches(S) and not Execution(R2),'B1 provisional scope not executable');
 Req:=RuneIntegratedB1InstallJson(S,OldBody,H,P,Body);
 Check((Pos('"op":"install_at"',Req)>0) and (Pos(HeaderJson,Req)>0) and (Pos('"press":false',Req)>0),'explicit install carries complete B1 projection and readonly body');
 H2:=H.Clone;H2.Columns[0].FilterActive:=True;H2.Columns[0].FilterSummary:='alpha';SetLength(H2.Criteria,1);
 H2.Criteria[0]:=Receipt.Action.Criterion.Clone;Inc(H2.Stamp.Filters);H2.SourceTotal:=0;
 Body2:=Body.Clone;Body2.Data.Rows:=nil;
 Check(CommitContentOK(Receipt.Action,H,H2,P,P,Body2),'pre-CAS exact owner result without predicted stamp');
 Req:=RuneIntegratedB1PublishJson(Receipt,H2,P,Body2);
 Check((Pos('"op":"publish_pair"',Req)>0) and (Pos(Receipt.ToJson,Req)>0) and (Pos(RuneIntegratedB1HeaderJson(H2,P),Req)>0),'one publish request links same native receipt and actual owner result');
 Check(not CommitContentOK(Receipt.Action,H,H,P,P,Body),'missing committed typed criterion cannot publish');
 Check(UnchangedContentOK(Receipt.Action,H2,H2,P,P,Body2,Body2),'exact prior request unchanged can publish unchanged content');
 Check(TryRuneIntegratedFilterText(H2,P,K,rhoContains,'different',A) and not UnchangedContentOK(A,H2,H2,P,P,Body2,Body2),'changed request unchanged cannot publish');
 A:=Default(TRuneHeaderAction);A.Kind:=rhaClearFilter;A.Column:=K;
 Check(not UnchangedContentOK(A,H2,H2,P,P,Body2,Body2),'active clear unchanged cannot publish');
end;
begin
 try Run;Writeln('PASS total ',Checks) except on E:Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
