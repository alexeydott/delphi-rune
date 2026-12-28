// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedFlatFacetWireTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel;
var Count:Integer;K,G:TRuneTableKey;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name) end;
function Swap(const Text,Old,New:string):string;
begin if Pos(Old,Text)=0 then raise Exception.Create('missing fixture replacement '+Old);Result:=StringReplace(Text,Old,New,[]) end;
function TokenOK(const J:string):Boolean;
var X:TRuneIntegratedFacetToken;
begin try X:=ReadRuneIntegratedFacetToken(J);Result:=X.Valid except on ERuneError do Result:=False end end;
function TerminalOK(const J:string):Boolean;
var X:TRuneIntegratedFacetTerminal;
begin try X:=ReadRuneIntegratedFacetTerminal(J);Result:=X.Valid except on ERuneError do Result:=False end end;
function StateOK(const J:string):Boolean;
var X:TRuneIntegratedFacetRegistryRead;
begin try X:=ReadRuneIntegratedFacetState(J);Result:=X.Scope.Valid except on ERuneError do Result:=False end end;
function PageOK(const J:string):Boolean;
var X:TRuneIntegratedFacetPageReply;
begin try X:=ReadRuneIntegratedFacetPage(J);Result:=X.Publication.Valid except on ERuneError do Result:=False end end;
function PageForOK(const P:TRuneIntegratedFacetPage;const T:TRuneIntegratedFacetToken;const H:TRuneHeaderSnapshot;const F:TRuneIntegratedFilterProfile):Boolean;
begin try P.ValidateFor(T,H,F);Result:=True except on ERuneError do Result:=False end end;
function ReceiptOK(const J:string;B1:Boolean):Boolean;
var R:TRuneIntegratedReceipt;
begin try R:=ReadRuneIntegratedReceipt(J,B1);Result:=R.Valid except on ERuneError do Result:=False end end;
function ProofOK(const R:TRuneIntegratedReceipt;const P:TRuneIntegratedFacetPage;const H:TRuneHeaderSnapshot;const F:TRuneIntegratedFilterProfile):Boolean;
begin try ValidateRuneIntegratedFacetWitness(R,P,H,F);Result:=True except on ERuneError do Result:=False end end;
function Action(M:TRuneHeaderFacetMode;const Values:array of TRuneHeaderScalar):TRuneHeaderAction;
var I:Integer;
begin
 Result:=Default(TRuneHeaderAction);Result.Kind:=rhaApplyFilter;Result.Column:=K;Result.Criterion.Column:=K;Result.Criterion.OperatorKind:=rhoFacetSet;
 Result.Criterion.Facet.Present:=True;Result.Criterion.Facet.Mode:=M;Result.Criterion.Facet.GroupingId:=G;
 SetLength(Result.Criterion.Facet.Rules,Length(Values));for I:=0 to High(Values) do begin Result.Criterion.Facet.Rules[I].Value:=Values[I];Result.Criterion.Facet.Rules[I].Include:=M=rhfmInclude end
end;
function Committed(const H:TRuneHeaderSnapshot;const A:TRuneHeaderAction):TRuneHeaderSnapshot;
begin Result:=H.Clone;Result.Columns[0].FilterActive:=True;Result.Columns[0].FilterSummary:='owner exact';SetLength(Result.Criteria,1);Result.Criteria[0]:=A.Criterion.Clone end;
procedure Baseline(out H:TRuneHeaderSnapshot;out F:TRuneIntegratedFilterProfile;out T:TRuneIntegratedFacetToken;out P:TRuneIntegratedFacetPage);
begin
 K:=TRuneTableKey.Signed(1);G:=TRuneTableKey.FromWire('t:group');H:=Default(TRuneHeaderSnapshot);F:=Default(TRuneIntegratedFilterProfile);
 H.Stamp.Source:=1;H.Stamp.Columns:=1;H.Stamp.Filters:=1;H.Stamp.Order:=1;H.Stamp.Choices:=1;H.SourceTotal:=2;H.AllowZeroVisible:=True;
 SetLength(H.Columns,1);SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=K;H.Columns[0].Key:=K;H.Columns[0].Caption:='Value';H.Columns[0].Visible:=True;H.Columns[0].Eligible:=True;
 H.Columns[0].Capabilities:=[rhcFilter,rhcReadChoices];H.Columns[0].Operators:=[rhoFacetSet];H.Columns[0].ValueKinds:=[rhsNull,rhsText];H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=120;H.Columns[0].EntryMode:=rheExplicit;
 F.Enabled:=True;SetLength(F.Columns,1);F.Columns[0].Column:=K;F.Columns[0].HasPolicy:=True;F.Columns[0].ClearAllowed:=True;F.Columns[0].Policy.Editor:=rifeFacet;F.Columns[0].Policy.Operators:=[rhoFacetSet];F.Columns[0].Policy.ValueKinds:=[rhsNull,rhsText];F.Columns[0].Policy.EntryMode:=rheExplicit;F.Columns[0].Policy.EmptyPolicy:=rifepReject;
 F.Columns[0].DistinctValues.Present:=True;F.Columns[0].DistinctValues.GroupingId:=G;F.Columns[0].DistinctValues.CatalogRevision:=1;F.Columns[0].DistinctValues.CatalogFingerprint:=string(StringOfChar('a',64));F.Columns[0].DistinctValues.MaxRules:=512;
 F.Columns[0].DistinctValues.AllowInclude:=True;F.Columns[0].DistinctValues.AllowExclude:=True;F.Columns[0].DistinctValues.AllowMatchNone:=True;F.ValidateFor(H);
 T:=Default(TRuneIntegratedFacetToken);T.Scope.Root:='neutral';T.Scope.Lease:=1;T.Scope.Attachment:=2;T.Scope.DocumentGeneration:=3;T.Scope.OwnerIncarnation:=4;T.Pair.Header:=H.Stamp;T.Pair.Body.Version.Generation:=1;T.Pair.Body.Version.Revision:=1;T.Pair.Body.SourceEpoch:=4;T.Pair.Body.DataEpoch:=1;T.Column:=K;T.GroupingId:=G;T.CatalogRevision:=1;T.CatalogFingerprint:=F.Columns[0].DistinctValues.CatalogFingerprint;T.Nonce:=High(UInt64)-1;
 P:=Default(TRuneIntegratedFacetPage);P.Complete:=True;P.CatalogFingerprint:=T.CatalogFingerprint;P.Total:=3;SetLength(P.Nodes,3);
 P.Nodes[0].Key:=TRuneTableKey.Text('a');P.Nodes[0].Value:=TRuneHeaderScalar.Text('A');P.Nodes[0].Caption:='A';P.Nodes[0].Enabled:=True;P.Nodes[0].HasRowCount:=True;P.Nodes[0].RowCount:=0;
 P.Nodes[1].Key:=TRuneTableKey.Text('b');P.Nodes[1].Value:=TRuneHeaderScalar.Text('B');P.Nodes[1].Caption:='B';P.Nodes[1].Enabled:=True;P.Nodes[1].HasRowCount:=True;P.Nodes[1].RowCount:=High(UInt64);
 P.Nodes[2].Key:=TRuneTableKey.Text('null');P.Nodes[2].Value:=TRuneHeaderScalar.Null;P.Nodes[2].Caption:='(Null)';P.Nodes[2].Enabled:=False
end;
procedure Run;
var H,H2:TRuneHeaderSnapshot;F,F2:TRuneIntegratedFilterProfile;T,U:TRuneIntegratedFacetToken;Id:TRuneIntegratedFacetPublicationId;
 P,Q:TRuneIntegratedFacetPage;Reply:TRuneIntegratedFacetPageReply;Term,Old,PriorAck,Cancelled:TRuneIntegratedFacetTerminal;St:TRuneIntegratedFacetRegistryRead;
 R,S:TRuneIntegratedReceipt;A:TRuneHeaderAction;J,L,B,Ready,PageWire,DraftWire:string;Pair:TRuneIntegratedPairStamp;Units,Bytes,ExpectedUnits,ExpectedBytes:Int64;
 function StateJson(const Pending,Publication,Terminal,LastAck:string):string;
 begin Result:='{"scope":'+T.Scope.ToJson+',"pair":'+Pair.ToJson+',"pending":'+Pending+',"publication":'+Publication+',"terminal":'+Terminal+',"last_ack":'+LastAck+'}' end;
begin
 Baseline(H,F,T,P);Pair:=T.Pair;J:=T.ToJson;U:=ReadRuneIntegratedFacetToken(J);
 Check(U.Matches(T) and (U.Nonce=High(UInt64)-1),'exact facet token max nonce typed roundtrip');
 Check(not TokenOK(Swap(J,'"nonce":18446744073709551614','"nonce":0')) and not TokenOK(Swap(J,'"path":[]','"path":[{}]')),'zero nonce and child scope denied');
 Check(not TokenOK(Swap(J,T.CatalogFingerprint,string(StringOfChar('A',64)))),'facet token uppercase fingerprint denied');
 Id.Token:=T;Id.Serial:=High(UInt64);Term:=Default(TRuneIntegratedFacetTerminal);Term.Token:=T;Term.Kind:=riftermResolved;Term.HasPublication:=True;Term.Publication:=Id;Old:=ReadRuneIntegratedFacetTerminal(Term.ToJson);
 Check(Old.Matches(Term) and not TerminalOK(Swap(Term.ToJson,'"kind":"resolved"','"kind":"cancelled"')),'resolved terminal exact publication, cancel cannot carry');
 Old:=Term;Old.Token.Nonce:=1;Old.Publication.Token:=Old.Token;Old.Publication.Serial:=2;Check(not Term.Matches(Old),'older terminal cannot acknowledge newer token');
 B:='{"token":'+J+',"phase":"offered"}';L:=StateJson(B,'null','null',Old.ToJson);St:=ReadRuneIntegratedFacetState(L);
 Check(St.MatchesPending(T) and St.HasLastAck and St.LastAck.Matches(Old),'new offered token retains older ack tombstone');
 Check(not StateOK(Swap(L,'"phase":"offered"','"phase":"executing"')),'executing token cannot retain old ack');
 PriorAck:=Old;Check(not StateOK(StateJson(B,'null','null',Term.ToJson)),'same token pending ack denied');
 Cancelled:=Default(TRuneIntegratedFacetTerminal);Cancelled.Token:=T;Cancelled.Kind:=riftermCancelled;
 Check(StateOK(StateJson('null','null',Cancelled.ToJson,PriorAck.ToJson)),'pre-Begin cancellation retains prior ack');
 Cancelled.Kind:=riftermRejected;Check(not StateOK(StateJson('null','null',Cancelled.ToJson,PriorAck.ToJson)),'rejection cannot retain old ack');
 B:='{"identity":'+Id.ToJson+',"phase":"pending_adoption"}';L:=StateJson('null',B,'null','null');St:=ReadRuneIntegratedFacetState(L);
 Check((St.PublicationPhase=rifpubPendingAdoption) and not St.MatchesReadyPage(Id),'pending adoption not ready');
 Check(not StateOK(StateJson('null',B,'null',PriorAck.ToJson)),'pending adoption cannot retain older ack');
 Old:=Term;Old.Kind:=riftermDiscarded;Check(StateOK(StateJson('null',B,Old.ToJson,'null')),'discarded retains exact pending publication until ack');
 Check(not StateOK(StateJson('null',B,Old.ToJson,PriorAck.ToJson)),'discarded cannot retain older ack');
 B:='{"identity":'+Id.ToJson+',"phase":"adopted"}';L:=StateJson('null',B,Term.ToJson,'null');St:=ReadRuneIntegratedFacetState(L);
 Check(not St.MatchesReadyPage(Id) and St.Terminal.Matches(Term),'resolved unacknowledged page not ready');
 Check(not StateOK(StateJson('null',B,Term.ToJson,PriorAck.ToJson)),'unacknowledged adoption cannot retain older ack');
 St:=ReadRuneIntegratedFacetState(StateJson('null',B,'null',Term.ToJson));Check(St.MatchesReadyPage(Id),'adopted resolved acknowledgement exact ready pair');
 Check(not StateOK(StateJson('null',B,'null','null')),'adopted page without exact ack denied');
 Inc(Pair.Body.Version.Revision);St:=ReadRuneIntegratedFacetState(StateJson('null',B,'null',Term.ToJson));Check(not St.MatchesReadyPage(Id),'retained old page after pair advance not ready');Pair:=T.Pair;
 L:='{"publication":'+Id.ToJson+',"page":'+P.ToJson+'}';Reply:=ReadRuneIntegratedFacetPage(L);
 Check(Reply.Publication.Matches(Id) and Reply.Page.Matches(P) and PageForOK(Reply.Page,T,H,F),'typed complete page exact roundtrip');
 Check(Reply.Page.Nodes[0].HasRowCount and (Reply.Page.Nodes[0].RowCount=0) and (Reply.Page.Nodes[1].RowCount=High(UInt64)) and not Reply.Page.Nodes[2].HasRowCount,'zero absent maximum row counts distinct');
 Check(not PageOK(Swap(L,'"row_count":0','"row_count":null')) and not PageOK(Swap(L,'"complete":true','"complete":false')) and not PageOK(Swap(L,'"total":3','"total":2')),'null count partial or wrong total denied');
 Q:=P.Clone;Q.Nodes[1].Key:=Q.Nodes[0].Key;Check(not PageForOK(Q,T,H,F),'duplicate facet node key denied');
 Q:=P.Clone;Q.Nodes[1].Value:=Q.Nodes[0].Value;Check(not PageForOK(Q,T,H,F),'duplicate typed facet selector denied');
 Q:=P.Clone;Q.Nodes[1].Value:=TRuneHeaderScalar.Signed(12);Check(not PageForOK(Q,T,H,F),'owner scalar kind drift denied');
 Q:=P.Clone;Q.Nodes[0].Caption:=#0;Check(not PageForOK(Q,T,H,F),'facet caption NUL denied');
 Q:=P.Clone;Q.Nodes[2].RowCount:=1;Check(not PageForOK(Q,T,H,F),'absent count cannot retain hidden payload');
 F2:=F.Clone;Inc(F2.Columns[0].DistinctValues.CatalogRevision);Check(not PageForOK(P,T,H,F2),'owner revision drift denies page');
 Q:=P.Clone;Q.Nodes:=nil;Q.Total:=0;Check(PageForOK(Q,T,H,F),'empty complete authoritative catalogue valid');
 Check((Pos('"kind":"resolve"',RuneIntegratedFacetResolveJson(T,P))>0) and (Pos('"kind":"ack"',RuneIntegratedFacetAckJson(Term))>0),'exact resolve and acknowledgement wire operations');
 R:=Default(TRuneIntegratedReceipt);R.Serial:=7;R.Scope:=T.Scope;R.Expected:=T.Pair;R.Action:=Action(rhfmExclude,[TRuneHeaderScalar.Text('A')]);Check(not R.Valid,'facet without fifth witness denied');
 R.FacetWitness.Present:=True;R.FacetWitness.Publication:=Id;R.FacetWitness.DraftRevision:=1;R.FacetWitness.Intent:=rifiSelection;SetLength(R.FacetWitness.TouchedKeys,1);R.FacetWitness.TouchedKeys[0]:=P.Nodes[0].Key;
 S:=ReadRuneIntegratedReceipt(R.ToJson,True);Check(S.Matches(R) and not ReceiptOK(R.ToJson,False) and ProofOK(R,P,H,F),'fifth witness exact opt-in and enabled touched proof');
 S:=R;S.Action.Criterion.Facet.Mode:=rhfmNone;Check(not S.Valid,'selection rejects sentinel mode');
 Ready:=StateJson('null','{"identity":'+Id.ToJson+',"phase":"adopted"}','null',Term.ToJson);
 PageWire:='{"publication":'+Id.ToJson+',"page":'+P.ToJson+'}';DraftWire:=RuneIntegratedB1ActionJson(R.Action);
 RuneIntegratedFacetReserveSize(R,P,Units,Bytes);
 ExpectedUnits:=P.TextUnits+5*(Length(T.Scope.Root)+Length(T.Column.Wire)+Length(T.GroupingId.Wire)+64)+Length(R.Scope.Root)+Length(P.Nodes[0].Key.Wire)+2*(Length(K.Wire)+Length(K.Wire)+Length(G.Wire)+1);
 ExpectedBytes:=Int64(Length(UTF8Encode(PageWire)))+Length(UTF8Encode(R.ToJson))+Length(UTF8Encode(DraftWire))+Length(UTF8Encode(Ready));
 Check((Units=ExpectedUnits) and (Bytes=ExpectedBytes),'reserve counts four encoded copies and duplicated action token text');
 S:=R;S.FacetWitness.TouchedKeys:=nil;Check(not ProofOK(S,P,H,F),'missing touched proof denied');
 S:=R;S.FacetWitness.TouchedKeys:=Copy(R.FacetWitness.TouchedKeys);S.FacetWitness.TouchedKeys[0]:=P.Nodes[2].Key;Check(not ProofOK(S,P,H,F),'disabled leaf cannot confer touched witness');
 S:=R;S.Action:=Action(rhfmExclude,[TRuneHeaderScalar.Text('unseen')]);Check(not ProofOK(S,P,H,F),'unseen added rule denied');
 A:=Action(rhfmExclude,[TRuneHeaderScalar.Text('missing')]);H2:=Committed(H,A);Check(not ProofOK(R,P,H2,F),'missing prior rule cannot disappear');
 S:=R;S.Action:=Action(rhfmExclude,[TRuneHeaderScalar.Text('A'),TRuneHeaderScalar.Text('missing')]);Check(ProofOK(S,P,H2,F),'unchanged historical rule retained with touched new rule');
 S:=R;S.FacetWitness.TouchedKeys:=Copy(R.FacetWitness.TouchedKeys);SetLength(S.FacetWitness.TouchedKeys,2);S.FacetWitness.TouchedKeys[0]:=P.Nodes[0].Key;S.FacetWitness.TouchedKeys[1]:=P.Nodes[1].Key;Check(ProofOK(S,P,H,F),'actual reverted enabled extra touches allowed');
 S.FacetWitness.TouchedKeys[1]:=P.Nodes[0].Key;Check(not S.Valid,'duplicate touched key denied');
 S:=R;S.Action:=Action(rhfmMatchNone,[]);S.FacetWitness.Intent:=rifiMatchNone;S.FacetWitness.TouchedKeys:=nil;Check(not ProofOK(S,P,H,F),'popup none cannot change disabled membership');
 Q:=P.Clone;Q.Nodes[2].Enabled:=True;Check(ProofOK(S,Q,H,F),'explicit none witness permitted all enabled membership');
 A:=Action(rhfmExclude,[TRuneHeaderScalar.Null]);H2:=Committed(H,A);S:=R;S.Action:=Default(TRuneHeaderAction);S.Action.Kind:=rhaClearFilter;S.Action.Column:=K;S.FacetWitness.Intent:=rifiClear;S.FacetWitness.TouchedKeys:=nil;
 Check(not ProofOK(S,P,H2,F) and ProofOK(S,Q,H2,F),'popup clear respects disabled membership');
 RuneIntegratedFacetReserveSize(S,Q,Units,Bytes);
 PageWire:='{"publication":'+Id.ToJson+',"page":'+Q.ToJson+'}';DraftWire:=RuneIntegratedB1ActionJson(S.Action);
 ExpectedUnits:=Q.TextUnits+5*(Length(T.Scope.Root)+Length(T.Column.Wire)+Length(T.GroupingId.Wire)+64)+Length(S.Scope.Root)+2*Length(K.Wire);
 ExpectedBytes:=Int64(Length(UTF8Encode(PageWire)))+Length(UTF8Encode(S.ToJson))+Length(UTF8Encode(DraftWire))+Length(UTF8Encode(Ready));
 Check((Units=ExpectedUnits) and (Bytes=ExpectedBytes),'clear reserve duplicates column and exact state without rules');
 S.FacetWitness:=Default(TRuneIntegratedFacetWitness);Check(S.Valid and ReceiptOK(S.ToJson,True) and (Pos('facet_witness',S.ToJson)=0),'ordinary clear receipt retains four fields');
end;
begin
 try Run;WriteLn('PASS integrated flat facet wire checks=',Count)
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
