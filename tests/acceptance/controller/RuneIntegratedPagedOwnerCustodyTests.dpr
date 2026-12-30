// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedPagedOwnerCustodyTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneIntegratedHeaderModel,RuneIntegratedGridController,RuneHostController;
const
 CriterionWire=
  '{"column":"i:1","operator":"facet_set","values":[],"paged_selection":{"grouping_id":"s:Z3JvdXA","mode":"exclude","rules":[{"selector":{"kind":"year","year":2026},"include":false}]}'+
  '}';
 WitnessWire=
  '{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filter'+
  's":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","'+
  'choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"draft_revision":1,"intent":"selecti'+
  'on","gestures":[{"publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{'+
  '"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"'+
  's:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session"'+
  ':1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1},"key":"year:2026","selector":{"kind":"year","year":2026},"desired":false,"revision":1}]}';

type
 TDefaultProvider=class(TRuneIntegratedGridProvider)
 public
  Calls:Integer;
  function Current(const Expected:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
 end;
function TDefaultProvider.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Inc(Calls);Result:=False end;
function TDefaultProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TDefaultProvider.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Inc(Calls);Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TDefaultProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
function TDefaultProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
procedure TDefaultProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin Inc(Calls);Reply.MarkRejected end;
var Count:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name)end;
procedure Run;
var R,Other,CopyR:TRuneIntegratedReceipt;T,Pub,Retired,OtherT,Obs,Adopted,Offered,Claimed:TRuneIntegratedTransaction;FinishRequest,DeclineRequest:string;
 C:TRuneIntegratedPagedOwnerCustody;L:TRuneIntegratedPagedOwnerAckLatch;
 P:TDefaultProvider;G:TRuneIntegratedGridController;H:TRuneHostController;
begin
 R:=Default(TRuneIntegratedReceipt);R.Serial:=8;R.HasPagedWitness:=True;
 R.PagedWitness:=ReadRuneIntegratedPagedWitness(WitnessWire);R.Scope:=R.PagedWitness.Catalogue.Scope;
 R.Expected:=R.PagedWitness.Catalogue.Pair;
 R.Action:=ReadRuneIntegratedB1Action('{"kind":"apply_filter","column":"i:1","criterion":'+CriterionWire+'}');
 Check(RuneIntegratedPagedOwnerReceiptValid(R),'only exact typed paged native receipt');
 Other:=R;Other.HasPagedWitness:=False;
 Check(not RuneIntegratedPagedOwnerReceiptValid(Other),'witnessless receipt denied');
 Other:=R;Other.Origin:=rihroProgrammaticWidth;
 Check(not RuneIntegratedPagedOwnerReceiptValid(Other),'programmatic origin denied');
 Other:=ReadRuneIntegratedReceipt(R.ToJson,True);Inc(Other.Serial);
 T:=Default(TRuneIntegratedTransaction);T.Receipt:=R;T.Phase:=ritTerminal;
 T.HasEffect:=True;T.Effect:=rheRejected;T.HasView:=True;T.View:=rhvCurrent;
 Pub:=T;Pub.Effect:=rheCommitted;Pub.View:=rhvPublished;Pub.HasActual:=True;
 Pub.Actual:=R.Expected;Inc(Pub.Actual.Body.Version.Revision);Inc(Pub.Actual.Body.DataEpoch);Inc(Pub.Actual.Header.Filters);
 Retired:=T;Retired.Effect:=rheCommitted;Retired.View:=rhvRetired;
 Check(RuneIntegratedPagedOwnerTerminalValid(T,R),'exact rejected current terminal');
 Check(RuneIntegratedPagedOwnerTerminalValid(Pub,R),'exact published successor terminal');
 Check(RuneIntegratedPagedOwnerTerminalValid(Retired,R),'retired is not publication');
 OtherT:=Pub;OtherT.Actual:=R.Expected;
 Check(not RuneIntegratedPagedOwnerTerminalValid(OtherT,R),'old pair is not actual successor');
 OtherT:=T;OtherT.Receipt:=Other;
 Check(not RuneIntegratedPagedOwnerTerminalValid(OtherT,R),'wrong serial denied');
 OtherT:=T;OtherT.HasActual:=True;OtherT.Actual:=Pub.Actual;
 Check(not RuneIntegratedPagedOwnerTerminalValid(OtherT,R),'current cannot carry actual publication');
 OtherT:=T;OtherT.View:=rhvPublished;
 Check(not RuneIntegratedPagedOwnerTerminalValid(OtherT,R),'publication needs actual successor');
 Adopted:=Pub;Adopted.Phase:=ritAdopted;Adopted.HasView:=False;
 FinishRequest:=RuneIntegratedFinishJson(R,rheCommitted,rhvPublished);
 Check(RuneIntegratedPagedOwnerInitialFinishAllowed(Adopted,R,FinishRequest),'ordinary finish only exact adopted-to-terminal transition');
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(Pub,R,FinishRequest),'ordinary terminal finish cannot bypass ACK latch');
 OtherT:=Adopted;OtherT.Receipt:=Other;
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(OtherT,R,FinishRequest),'ordinary finish wrong receipt denied');
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(Adopted,R,RuneIntegratedFinishJson(R,rheRejected,rhvPublished)),
  'ordinary finish wrong effect denied');
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(Adopted,R,RuneIntegratedFinishJson(R,rheCommitted,rhvCleanupPending)),
  'ordinary finish wrong view denied');
 OtherT:=Adopted;OtherT.Phase:=ritPublished;
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(OtherT,R,FinishRequest),'ordinary finish before adoption denied');
 OtherT:=Adopted;OtherT.Actual:=R.Expected;
 Check(not RuneIntegratedPagedOwnerInitialFinishAllowed(OtherT,R,FinishRequest),'ordinary finish requires real body successor');
 Offered:=Default(TRuneIntegratedTransaction);Offered.Receipt:=R;Offered.Phase:=ritOffered;
 Claimed:=Offered;Claimed.Phase:=ritClaimed;
 Check(RuneIntegratedPagedOwnerNoCallTransactionValid(Offered,R)and RuneIntegratedPagedOwnerNoCallTransactionValid(Claimed,R)and
  RuneIntegratedPagedOwnerNoCallTransactionValid(T,R),'exact offered claimed or rejected-current no-call proof');
 OtherT:=Claimed;OtherT.Receipt:=Other;
 Check(not RuneIntegratedPagedOwnerNoCallTransactionValid(OtherT,R),'foreign no-call receipt denied');
 OtherT:=Claimed;OtherT.HasEffect:=True;OtherT.Effect:=rheRejected;
 Check(not RuneIntegratedPagedOwnerNoCallTransactionValid(OtherT,R),'unspent no-call cannot have effect');
 OtherT:=Claimed;OtherT.Phase:=ritExecuting;
 Check(not RuneIntegratedPagedOwnerNoCallTransactionValid(OtherT,R),'executing receipt cannot infer no-call admission');
 Check(not RuneIntegratedPagedOwnerNoCallTransactionValid(Pub,R)and not RuneIntegratedPagedOwnerNoCallTransactionValid(Retired,R),
  'publication or retired terminal cannot infer rejected-current no-call');
 Check(RuneIntegratedPagedOwnerNoHoldReadAllowed(R,RuneIntegratedGetJson(R.Scope.Root))and
  RuneIntegratedPagedOwnerNoHoldReadAllowed(R,RuneIntegratedReceiptJson(riroGet,R)),'no-hold read own root and exact receipt only');
 Check(not RuneIntegratedPagedOwnerNoHoldReadAllowed(R,RuneIntegratedGetJson('Other'))and
  not RuneIntegratedPagedOwnerNoHoldReadAllowed(R,RuneIntegratedReceiptJson(riroGet,Other)),'no-hold foreign root or receipt read denied');
 Check(not RuneIntegratedPagedOwnerNoHoldReadAllowed(R,RuneIntegratedReceiptJson(riroBegin,R))and
  not RuneIntegratedPagedOwnerNoHoldReadAllowed(R,FinishRequest),'no-hold read does not admit mutation packet');
 DeclineRequest:=RuneIntegratedReceiptJson(riroDecline,R);
 Check(RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Offered,R,DeclineRequest)and
  RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Claimed,R,DeclineRequest),'no-hold exact unspent decline');
 Check(not RuneIntegratedPagedOwnerNoHoldDeclineAllowed(T,R,DeclineRequest),'already terminal no-hold cannot decline again');
 Check(not RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Claimed,R,RuneIntegratedReceiptJson(riroDecline,Other)),
  'no-hold foreign decline denied');
 Check(not RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Claimed,R,RuneIntegratedReceiptJson(riroBegin,R))and
  not RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Claimed,R,RuneIntegratedReceiptJson(riroRetire,R))and
  not RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Claimed,R,FinishRequest),'no-hold Begin retire ordinary Finish denied');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(not C.BeginAttempt(Default(TRuneIntegratedReceipt))and not C.Active,'invalid receipt cannot acquire local hold');
 Check(C.BeginAttempt(R)and C.AdmissionUnknown and C.LocalOnly,'acquire before external hook');
 Check(not C.BeginAttempt(R)and not C.CanApply and not C.Release,'in flight admission cannot reenter or release');
 CopyR:=ReadRuneIntegratedReceipt(R.ToJson,True);CopyR.PagedWitness.Gestures[0].Desired:=not CopyR.PagedWitness.Gestures[0].Desired;
 Check(not C.MatchesReceipt(CopyR)and C.MatchesReceipt(R),'exact witness matching');
 // Mutating the caller array after entry cannot mutate the model's detached retained receipt.
 CopyR:=R;CopyR.PagedWitness.Gestures[0].Desired:=not CopyR.PagedWitness.Gestures[0].Desired;
 Check(not C.MatchesReceipt(R),'caller dynamic array does not rewrite retained custody');
 CopyR.PagedWitness.Gestures[0].Desired:=not CopyR.PagedWitness.Gestures[0].Desired;
 Check(C.MatchesReceipt(R),'restored caller receipt matches exact retained custody');
 Check(C.AdmissionReturned(rpoUnknown)and not C.AdmissionReturned(rpoRetained),'unknown is not a positive binding');
 C.DispatchReturned;
 Check(not C.ObserveAck(T)and not C.BeginComplete(Obs)and not C.Release and C.LocalOnly,'unknown cannot infer local custody from terminal');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoDeniedNoHold),'explicit no-hold denial');
 Check(not C.CanApply and not C.BeginApply and not C.ObserveAck(T),'no effect and no ACK before dispatch return');
 C.DispatchReturned;
 Check(not C.ObserveAck(Pub)and not C.ObserveAck(Retired),'no owner call cannot claim committed terminal');
 OtherT:=T;OtherT.View:=rhvRetired;
 Check(RuneIntegratedPagedOwnerTerminalValid(OtherT,R)and not C.ObserveAck(OtherT),
  'known no-hold denies even definite rejected-retired without actual');
 OtherT:=T;OtherT.Receipt:=Other;
 Check(not C.ObserveAck(OtherT)and C.ObserveAck(T),'only same claimed receipt negative ACK');
 Check(C.AckKnown and C.LocalOnly and not C.BeginComplete(Obs)and C.Release and not C.Active,'no-hold negative ACK releases without completion hook');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoRetained)and C.CanApply,'positive custody enables one dispatch');
 Check(not C.OwnerProofAllowed(True,False,False,False)and C.OwnerProofAllowed(True,True,False,False),
  'positive local admission alone cannot prove Host Arm or open transport');
 Check(not C.OwnerProofAllowed(True,True,True,False),
  'Host positive ACK or attempted ACK before local clone still denies owner proof');
 Check(not C.OwnerProofAllowed(True,True,False,True),
  'exact local unbound failure hold denies proof even with positive admission');
 Check(C.BeginApply and not C.BeginApply and not C.CanApply,'only one owner effect entry');
 Check(not C.ObserveAck(Pub)and C.ApplyReturned and not C.ApplyReturned,'natural owner return is one-shot');
 Check(not C.ObserveAck(Pub),'cannot settle before outer dispatch unwinds');
 C.DispatchReturned;
 Check(C.ObserveAck(Pub)and C.ObserveAck(Pub)and C.LocalOnly,'exact ACK observation idempotent local only');
 OtherT:=Pub;Inc(OtherT.Actual.Body.Version.Revision);
 Check(not C.ObserveAck(OtherT)and not C.Release,'different terminal cannot replace known ACK');
 Check(C.BeginComplete(Obs)and RuneIntegratedPagedOwnerTerminalMatches(Pub,Obs)and not C.BeginComplete(OtherT),'one exact typed completion hook');
 Check(C.CompleteReturned(True)and not C.CompleteReturned(True)and C.CanRelease and C.Release,'positive local completion releases exactly once');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoRetained)and C.BeginApply,'positive binding with source entry');
 C.DispatchReturned;
 Check(C.ObserveAck(Retired)and not C.BeginComplete(Obs)and not C.Release and C.LocalOnly,'exceptional source return retains provisional custody');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoRetained)and C.BeginApply and C.ApplyReturned,
  'source Apply returned before later exceptional posted dispatch');
 C.DispatchUncertain;C.DispatchReturned;
 Check(C.LocalOnly and not C.CanApply and not C.OwnerProofAllowed(True,True,False,False),'exceptional dispatch after Apply return holds all owner proof');
 Check(not C.ObserveAck(Pub)and not C.BeginComplete(Obs)and not C.Release,
  'exceptional later dispatch cannot fake natural return or accept native terminal');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R),'admission attempt before exceptional unwind');
 C.DispatchUncertain;C.DispatchReturned;
 Check(not C.AdmissionReturned(rpoRetained)and C.LocalOnly and not C.OwnerProofAllowed(True,True,False,False),
  'exceptional admission cannot manufacture later positive binding');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoRetained),'positive binding without source call');
 C.DispatchReturned;
 Check(C.ObserveAck(T)and C.BeginComplete(Obs)and not C.CompleteReturned(False),'negative completion retains local hold');
 Check(not C.BeginComplete(Obs)and not C.CompleteReturned(True)and not C.Release and C.LocalOnly,'no retry or inferred completion after false hook');
 C:=Default(TRuneIntegratedPagedOwnerCustody);
 Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoRetained),'positive admission before completion exception');
 C.DispatchReturned;
 Check(C.ObserveAck(T)and C.BeginComplete(Obs),'positive native ACK before completion hook entered');
 Check(not C.BeginComplete(Obs)and not C.Release and C.LocalOnly,'completion exception or no return stays local-only without replay');
 L:=Default(TRuneIntegratedPagedOwnerAckLatch);
 Check(not L.RecordPositive and not L.Observe(Obs)and not L.Release(T),'no positive ACK before arm');
 Check(L.Arm(R)and not L.Arm(Other)and L.MatchesReceipt(R)and not L.MatchesReceipt(Other),'one exact host latch');
 Check(not L.RecordPositive and not L.Prepare(OtherT),'wrong terminal cannot prepare latch');
 Check(L.Prepare(T)and L.Prepare(T)and not L.Prepare(Pub),'prepare immutable exact terminal, retry only same');
 Check(not L.Observe(Obs)and not L.Release(T),'preparation is not native positive status');
 Check(L.RecordPositive and L.Positive and not L.RecordPositive and not L.Prepare(T),'positive status is one-shot without a callback');
 Check(L.Observe(Obs)and RuneIntegratedPagedOwnerTerminalMatches(Obs,T),'positive local observation');
 Obs.Receipt.PagedWitness.Gestures[0].Desired:=not Obs.Receipt.PagedWitness.Gestures[0].Desired;
 Check(not L.Release(Obs)and L.Observe(Obs)and RuneIntegratedPagedOwnerTerminalMatches(Obs,T),'mutated observation cannot release original');
 Check(L.Release(T)and not L.Armed and not L.Positive and not L.Observe(Obs),'local release exact after positive ACK');
 P:=TDefaultProvider.Create(nil);G:=TRuneIntegratedGridController.Create(nil);H:=TRuneHostController.Create(nil);
 try
  Check(not P.SupportsPagedReceiptCustody,'existing provider custody default deny');
  Check(P.BeginPagedReceiptCustody(R,Default(TRuneHeaderSnapshot),Default(TRuneIntegratedFilterProfile),Default(TRuneIntegratedBodyValue))=rpoDeniedNoHold,
   'default admission no hold and no effect');
  Check(not P.CompletePagedReceiptCustody(T),'default completion cannot claim positive release');
  C:=Default(TRuneIntegratedPagedOwnerCustody);
  if C.OwnerProofAllowed(True,True,False,False)then P.Current(R.Expected.Header);
  Check(P.Calls=0,'preadmission guarded owner reads zero');
  Check(C.BeginAttempt(R)and C.AdmissionReturned(rpoDeniedNoHold),'known no-hold binding for read guard');
  if C.OwnerProofAllowed(True,True,False,False)then P.Current(R.Expected.Header);
  C.DispatchReturned;
  if C.OwnerProofAllowed(True,True,False,False)then P.Current(R.Expected.Header);
  Check(P.Calls=0,'known no-hold denied owner reads before exact terminal ACK');
  Check(C.ObserveAck(T),'known no-hold exact rejected-current ACK observed');
  if C.OwnerProofAllowed(True,True,False,False)then P.Current(R.Expected.Header);
  Check(P.Calls=0,'known ACK but local receipt held still denies owner reads');
  Check(C.Release,'positive no-hold local release');
  if C.OwnerProofAllowed(True,True,False,False)then P.Current(R.Expected.Header);
  Check(P.Calls=0,'receipt bookkeeping not reset still denies owner read');
  if C.OwnerProofAllowed(False,False,False,False)then P.Current(R.Expected.Header);
  Check(P.Calls=1,'owner readiness read only after full positive settlement');
  P.Calls:=0;
  Check(not G.AttachCustodialPagedFacetFilters(H,'Grid',P,R.Expected.Body)and not G.Active and not G.Pending and not G.CleanupPending and(P.Calls=0),
   'explicit custody opt-in denied before registration or source calls');
  Check(G.Close and(P.Calls=0),'unbound denied opt-in closes without provider work')
 finally G.Free;P.Free;H.Free end
end;
procedure RunFiniteCustody;
var P,Q:TRuneIntegratedPagedValues;F,G:TRuneIntegratedFilterProfile;C:TRuneIntegratedFilterColumnProfile;S:TRuneHeaderPagedFacetSelection;
begin
 P:=Default(TRuneIntegratedPagedValues);P.Present:=True;P.Grouping:=rhpgCivilDateYmdFinite;
 P.GroupingId:=TRuneTableKey.Text('finite-custody');P.CatalogRevision:=1;P.CatalogFingerprint:=StringOfChar('a',64);
 P.AllowInclude:=True;P.AllowMatchNone:=True;P.MaxRules:=2;P.ValueKinds:=[rhsNull,rhsDate];P.HasFiniteUniverse:=True;
 SetLength(P.FiniteUniverse,2);P.FiniteUniverse[0]:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Null);
 P.FiniteUniverse[1]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,29);
 Q:=P.Clone;Q.FiniteUniverse[1]:=TRuneHeaderPagedFacetSelector.FromDay(2024,3,1);
 Check(not Q.MatchesChoices(P)and P.FiniteUniverse[1].Matches(TRuneHeaderPagedFacetSelector.FromDay(2024,2,29)),'finite direct retained profile clone detached');
 F:=Default(TRuneIntegratedFilterProfile);F.Enabled:=True;SetLength(F.Columns,1);
 F.Columns[0].Column:=TRuneTableKey.Signed(1);F.Columns[0].PagedValues:=P.Clone;
 G:=F.Clone;G.Columns[0].PagedValues.FiniteUniverse[1]:=Q.FiniteUniverse[1];
 Check(F.Columns[0].PagedValues.MatchesChoices(P)and not G.Columns[0].PagedValues.MatchesChoices(P),'finite full retained profile deep clone');
 C:=F.ForColumn(F.Columns[0].Column);C.PagedValues.FiniteUniverse[1]:=Q.FiniteUniverse[1];
 Check(F.Columns[0].PagedValues.MatchesChoices(P)and not C.PagedValues.MatchesChoices(P),'finite per column projection detached');
 S:=Default(TRuneHeaderPagedFacetSelection);S.Present:=True;S.Mode:=rhfmInclude;S.GroupingId:=P.GroupingId;SetLength(S.Rules,1);
 S.Rules[0].Selector:=P.FiniteUniverse[1];S.Rules[0].Include:=True;
 Check(P.SupportsApply(S)and Q.SupportsReadback(S)and not Q.SupportsApply(S),'finite retained old exact criterion not silently trimmed');
 Check((P.FiniteAllocatedBytes>=2*SizeOf(TRuneHeaderPagedFacetSelector))and(P.FiniteEncodedBytes>0),'finite real allocated and encoded universe budget')
end;

begin
 Run;RunFiniteCustody;
 WriteLn('PASS ',Count,' checks')
end.
