// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedPagedMutationProofTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel,RuneIntegratedGridController;
const
 TokenWire=
  '{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filter'+
  's":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","'+
  'choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"se'+
  'arch":""},"cursor":null,"limit":128}';
 PageWire=
  '{"publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"sourc'+
  'e":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grou'+
  'ping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"q'+
  'uery":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1},"page":{"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,'+
  '"whole_subtree":true,"row_count":120},{"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"(Empty)","enabled":true,"whole_subtree":false,"row_count":null}],'+
  '"total":2,"next_cursor":null,"complete":true}}';
 ResolvedWire=
  '{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":'+
  '1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_da'+
  'te_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent"'+
  ':null,"search":""},"cursor":null,"limit":128},"kind":"resolved","publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"'+
  'attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"s'+
  'ource_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1}}';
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

var Count:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name)end;
procedure MakeBaseline(const T:TRuneIntegratedPagedToken;out H:TRuneHeaderSnapshot;out F:TRuneIntegratedFilterProfile;out Policy:TRuneIntegratedPagedValues);
begin
 H:=Default(TRuneHeaderSnapshot);F:=Default(TRuneIntegratedFilterProfile);Policy:=Default(TRuneIntegratedPagedValues);
 H.Stamp:=T.Catalogue.Pair.Header;H.SourceTotal:=2;H.AllowZeroVisible:=True;SetLength(H.Columns,1);SetLength(H.VisibleOrder,1);
 H.VisibleOrder[0]:=T.Catalogue.Column;H.Columns[0].Key:=T.Catalogue.Column;H.Columns[0].Caption:='Date';H.Columns[0].Visible:=True;H.Columns[0].Eligible:=True;
 H.Columns[0].Capabilities:=[rhcFilter,rhcReadChoices];H.Columns[0].Operators:=[rhoFacetSet];H.Columns[0].ValueKinds:=[rhsNull,rhsDate];
 H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=120;H.Columns[0].EntryMode:=rheExplicit;
 F.Enabled:=True;SetLength(F.Columns,1);F.Columns[0].Column:=T.Catalogue.Column;F.Columns[0].HasPolicy:=True;F.Columns[0].ClearAllowed:=True;
 F.Columns[0].Policy.Editor:=rifeFacet;F.Columns[0].Policy.Operators:=[rhoFacetSet];F.Columns[0].Policy.ValueKinds:=[rhsNull,rhsDate];F.Columns[0].Policy.EntryMode:=rheExplicit;F.Columns[0].Policy.EmptyPolicy:=rifepReject;
 Policy.Present:=True;Policy.Grouping:=T.Catalogue.Grouping;Policy.GroupingId:=T.Catalogue.GroupingId;
 Policy.CatalogRevision:=T.Catalogue.CatalogRevision;Policy.CatalogFingerprint:=T.Catalogue.CatalogFingerprint;Policy.MaxRules:=512;Policy.ValueKinds:=[rhsNull,rhsDate];
 Policy.AllowInclude:=True;Policy.AllowExclude:=True;Policy.AllowMatchNone:=True;F.Columns[0].PagedValues:=Policy;F.ValidateFor(H)
end;

procedure Run;
var T,U:TRuneIntegratedPagedToken;R:TRuneIntegratedPagedPageReply;Term:TRuneIntegratedPagedTerminal;
 Ack:TRuneIntegratedPagedState;H,H2:TRuneHeaderSnapshot;F:TRuneIntegratedFilterProfile;Policy:TRuneIntegratedPagedValues;
 Chain:TRuneIntegratedPagedChain;W,W2:TRuneIntegratedPagedWitness;A,A2:TRuneHeaderAction;
 Receipt,Other:TRuneIntegratedReceipt;Page,Big:TRuneIntegratedPagedPage;N:TRuneIntegratedPagedNode;
 I,J,Accepted:Integer;Cost:Int64;Raw:string;
 procedure AckOf(const Token:TRuneIntegratedPagedToken;Serial:UInt64);
 begin
  Term:=Default(TRuneIntegratedPagedTerminal);Term.Token:=Token;Term.Kind:=rippgtResolved;Term.HasPublication:=True;
  Term.Publication.Token:=Token;Term.Publication.Serial:=Serial;
  Ack:=Default(TRuneIntegratedPagedState);Ack.Scope:=Token.Catalogue.Scope;Ack.HasCatalogue:=True;Ack.Catalogue:=Token.Catalogue;
  Ack.HasLastAck:=True;Ack.LastAck:=Term
 end;
 function ProofOK(const V:TRuneIntegratedPagedWitness;const Act:TRuneHeaderAction;const Header:TRuneHeaderSnapshot):Boolean;
 begin try ValidateRuneIntegratedPagedActionWitness(V,Act,Header,F,Chain);Result:=True
 except on ERuneError do Result:=False end end;
 function PageOK(const Token:TRuneIntegratedPagedToken;const P:TRuneIntegratedPagedPage):Boolean;
 begin try Chain.ValidatePage(Token,P,Policy);Result:=True except on ERuneError do Result:=False end end;
 function ReceiptOK(const Json:string;InlineB1:Boolean=True):Boolean;
 var X:TRuneIntegratedReceipt;
 begin try X:=ReadRuneIntegratedReceipt(Json,InlineB1);Result:=X.Valid except on ERuneError do Result:=False end end;
 function ObservationCost(const Token:TRuneIntegratedPagedToken;const P:TRuneIntegratedPagedPage):Int64;
 var K:Integer;
 begin
  Result:=2048+6*(Length(Token.Catalogue.Scope.Root)+Length(Token.Catalogue.Column.Wire)+Length(Token.Catalogue.GroupingId.Wire)+
   Length(Token.Catalogue.CatalogFingerprint)+Length(Token.Query.Search));
  if Token.HasCursor then Inc(Result,6*Length(Token.Cursor));
  if Token.Query.HasParent then Inc(Result,6*Token.Query.Parent.TextUnits);
  for K:=0 to High(P.Nodes)do Inc(Result,512+6*(Length(P.Nodes[K].Key.Wire)+Length(P.Nodes[K].Caption)+P.Nodes[K].Selector.TextUnits))
 end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);R:=ReadRuneIntegratedPagedPage(PageWire);Page:=R.Page.Clone;
 MakeBaseline(T,H,F,Policy);
 W:=ReadRuneIntegratedPagedWitness(WitnessWire);A:=ReadRuneIntegratedB1Action('{"kind":"apply_filter","column":"i:1","criterion":'+CriterionWire+'}');
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Check(PageOK(T,Page)and(Chain.ObservationCount=0)and not ProofOK(W,A,H),'pre-Resolve validation never authorizes a marker');
  AckOf(T,1);Check(Chain.AcceptAfterAck(Ack,Term,Page,Policy)and Chain.AcknowledgedMatches(Ack),'exact positive ACK admits independent marker ledger');
  Cost:=ObservationCost(T,Page);Check((Chain.ObservationCount=2)and(Chain.ObservationBytes=Cost),'exact deterministic per-publication observation budget');
  Check(Chain.AcceptAfterAck(Ack,Term,Page,Policy)and(Chain.ObservationCount=2)and(Chain.ObservationBytes=Cost),'idempotent ACK does not recharge observation');
  Check(ProofOK(W,A,H)and Chain.TryAcknowledgedMarker(W.Gestures[0],N)and N.Enabled and N.WholeSubtree,'actual published year marker exact replay');
  Receipt:=Default(TRuneIntegratedReceipt);Receipt.Serial:=8;Receipt.Scope:=T.Catalogue.Scope;Receipt.Expected:=T.Catalogue.Pair;Receipt.Action:=A;
  Check(not Receipt.Valid,'plain paged apply remains denied without witness');
  Receipt.HasPagedWitness:=True;Receipt.PagedWitness:=W;
  Raw:=Receipt.ToJson;Other:=ReadRuneIntegratedReceipt(Raw,True);Check(Receipt.Valid and Other.Matches(Receipt),'exclusive typed paged receipt roundtrip');
  Check(not ReceiptOK(Raw,False),'legacy opt-out reader denies paged witness');
  Check(not ReceiptOK(Copy(Raw,1,Length(Raw)-1)+',"facet_witness":null}'),'mutually exclusive witness fields');
  W2:=W;W2.Gestures:=Copy(W.Gestures);Inc(W2.Gestures[0].Publication.Serial);
  Check(not ProofOK(W2,A,H),'known selector with unacknowledged publication denied');
  H2:=H.Clone;Inc(H2.Stamp.Choices);Check(not ProofOK(W,A,H2),'changed header epoch denies old paged proof');
  U:=T;Inc(U.Nonce);U.Query.Search:='2026';AckOf(U,2);
  Check(Chain.AcceptAfterAck(Ack,Term,Page,Policy)and(Chain.SeenCount=2)and(Chain.ObservationCount=4),'same stable nodes new publication consumes occurrence budget');
  Check(ProofOK(W,A,H),'old acknowledged gesture survives page-view replacement');
  U:=T;U.Nonce:=3;U.Query.HasParent:=True;U.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(2026);
  Big:=Default(TRuneIntegratedPagedPage);Big.HasTotal:=True;Big.Total:=1;Big.Complete:=True;SetLength(Big.Nodes,1);
  Big.Nodes[0].Key:=TRuneTableKey.Text('month:2026-01');Big.Nodes[0].Selector:=TRuneHeaderPagedFacetSelector.FromMonth(2026,1);
  Big.Nodes[0].Caption:='01';Big.Nodes[0].Enabled:=True;Big.Nodes[0].WholeSubtree:=True;
  AckOf(U,3);Check(Chain.AcceptAfterAck(Ack,Term,Big,Policy),'exact child publication ACK');
  W2:=W;W2.Gestures:=Copy(W.Gestures);SetLength(W2.Gestures,2);W2.DraftRevision:=2;
  W2.Gestures[1].Publication:=Term.Publication;W2.Gestures[1].Key:=Big.Nodes[0].Key;W2.Gestures[1].Selector:=Big.Nodes[0].Selector;
  W2.Gestures[1].Revision:=2;W2.Gestures[1].Desired:=True;
  A2:=A;A2.Criterion:=A.Criterion.Clone;SetLength(A2.Criterion.PagedFacet.Rules,2);
  A2.Criterion.PagedFacet.Rules[1].Selector:=Big.Nodes[0].Selector;A2.Criterion.PagedFacet.Rules[1].Include:=True;
  Check(ProofOK(W2,A2,H),'year exclusion with exact month override replay');
  Check(not ProofOK(W2,A,H),'replayed final predicate mismatch denied');
  SetLength(W2.Gestures,3);W2.Gestures[2]:=W2.Gestures[1];W2.Gestures[2].Revision:=3;W2.DraftRevision:=3;
  Check(not ProofOK(W2,A2,H),'duplicate no-op gesture denied');
  W2:=Default(TRuneIntegratedPagedWitness);W2.Catalogue:=T.Catalogue;W2.Intent:=rifiMatchNone;
  A2:=A;A2.Criterion:=A.Criterion.Clone;A2.Criterion.PagedFacet.Mode:=rhfmMatchNone;A2.Criterion.PagedFacet.Rules:=nil;
  Check(ProofOK(W2,A2,H),'explicit match-none reset without fake gestures');
  W2.DraftRevision:=513;Check(not W2.Valid,'reset draft revision bounded');
 finally Chain.Free end;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Page:=R.Page.Clone;Page.Nodes[0].Enabled:=False;Page.Nodes[0].WholeSubtree:=False;AckOf(T,1);
  Check(Chain.AcceptAfterAck(Ack,Term,Page,Policy)and not ProofOK(W,A,H),'disabled branch marker cannot authorize toggle')
 finally Chain.Free end;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  H2:=H.Clone;H2.Columns[0].FilterActive:=True;H2.Columns[0].FilterSummary:='old exact';SetLength(H2.Criteria,1);H2.Criteria[0]:=A.Criterion.Clone;
  Page:=R.Page.Clone;AckOf(T,1);Check(Chain.AcceptAfterAck(Ack,Term,Page,Policy),'old exact current catalogue read');
  W2:=Default(TRuneIntegratedPagedWitness);W2.Catalogue:=T.Catalogue;W2.Intent:=rifiClear;
  A2:=Default(TRuneHeaderAction);A2.Kind:=rhaClearFilter;A2.Column:=A.Column;
  Check(ProofOK(W2,A2,H2)and not ProofOK(W2,A2,H),'explicit clear requires actual old predicate')
 finally Chain.Free end;
 // Independent repeated publication bound. Distinct node count is not the occurrence count.
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Big:=Default(TRuneIntegratedPagedPage);Big.HasTotal:=True;Big.Total:=128;Big.Complete:=True;SetLength(Big.Nodes,128);
  for J:=0 to High(Big.Nodes)do begin
   Big.Nodes[J].Key:=TRuneTableKey.Text('year:'+IntToStr(1900+J));
   Big.Nodes[J].Selector:=TRuneHeaderPagedFacetSelector.FromYear(1900+J);Big.Nodes[J].Caption:='Y';Big.Nodes[J].Enabled:=True;Big.Nodes[J].WholeSubtree:=True
  end;
  for I:=1 to 32 do begin U:=T;U.Nonce:=I;U.Query.Search:=IntToStr(I);AckOf(U,I);
   if not Chain.AcceptAfterAck(Ack,Term,Big,Policy)then raise Exception.Create('bounded first 4096 markers')end;
  Check((Chain.ObservationCount=4096)and(Chain.SeenCount=128),'4096 publication occurrences independent of distinct keys');
  U:=T;U.Nonce:=33;U.Query.Search:='33';Check(not PageOK(U,Big)and(Chain.ObservationCount=4096),'prospective occurrence overflow denied before Resolve')
 finally Chain.Free end;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  for J:=0 to High(Big.Nodes)do Big.Nodes[J].Caption:=StringOfChar('x',512);
  Accepted:=0;
  for I:=1 to 32 do begin U:=T;U.Nonce:=I;U.Query.Search:=IntToStr(I);
   if not PageOK(U,Big)then Break;AckOf(U,I);
   if not Chain.AcceptAfterAck(Ack,Term,Big,Policy)then raise Exception.Create('bounded byte ACK');Inc(Accepted)
  end;
  Check((Accepted>0)and(Accepted<32)and(Chain.ObservationBytes<=4194304)and(Chain.ObservationCount=Accepted*128),'independent conservative observation byte cap');
  Check(not PageOK(U,Big)and(Chain.ObservationCount=Accepted*128),'byte overflow rejected before marker admission')
 finally Chain.Free end
end;
procedure MakeFinite(var T:TRuneIntegratedPagedToken;out H:TRuneHeaderSnapshot;out F:TRuneIntegratedFilterProfile;out P:TRuneIntegratedPagedValues);
begin
 MakeBaseline(T,H,F,P);T.Catalogue.Grouping:=rhpgCivilDateYmdFinite;
 P.Grouping:=T.Catalogue.Grouping;P.AllowExclude:=False;P.MaxRules:=7;P.HasFiniteUniverse:=True;
 SetLength(P.FiniteUniverse,7);
 P.FiniteUniverse[0]:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Null);
 P.FiniteUniverse[1]:=TRuneHeaderPagedFacetSelector.FromDay(2023,12,31);
 P.FiniteUniverse[2]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,28);
 P.FiniteUniverse[3]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,29);
 P.FiniteUniverse[4]:=TRuneHeaderPagedFacetSelector.FromDay(2024,3,1);
 P.FiniteUniverse[5]:=TRuneHeaderPagedFacetSelector.FromDay(2024,3,31);
 P.FiniteUniverse[6]:=TRuneHeaderPagedFacetSelector.FromDay(2025,1,1);
 F.Columns[0].PagedValues:=P.Clone;
 F.ValidateFor(H)
end;
procedure RunFiniteReplay;
var T:TRuneIntegratedPagedToken;H,H2:TRuneHeaderSnapshot;F:TRuneIntegratedFilterProfile;P:TRuneIntegratedPagedValues;
 Page:TRuneIntegratedPagedPage;Ack:TRuneIntegratedPagedState;Term:TRuneIntegratedPagedTerminal;Chain:TRuneIntegratedPagedChain;
 W,W2:TRuneIntegratedPagedWitness;A,A2:TRuneHeaderAction;I,J:Integer;
 LargePolicy:TRuneIntegratedPagedValues;LargeHeader:TRuneHeaderSnapshot;LargeProfile,OtherOwned:TRuneIntegratedFilterProfile;OwnedBytes,SmallReceiptBytes:Int64;
 ExtraProfiles:array[0..7]of TRuneIntegratedFilterProfile;SmallReceipt,LargeReceipt:TRuneIntegratedReceipt;Denied:Boolean;
 DetachedPair:TRuneIntegratedReadState;DetachedBody:TRuneIntegratedBodyValue;
 function ProofOK(const X:TRuneIntegratedPagedWitness;const Act:TRuneHeaderAction;const Header:TRuneHeaderSnapshot):Boolean;
 begin try ValidateRuneIntegratedPagedActionWitness(X,Act,Header,F,Chain);Result:=True except on ERuneError do Result:=False end end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);MakeFinite(T,H,F,P);
 Page:=Default(TRuneIntegratedPagedPage);Page.HasTotal:=True;Page.Total:=4;Page.Complete:=True;SetLength(Page.Nodes,4);
 Page.Nodes[0].Selector:=P.FiniteUniverse[0];Page.Nodes[0].Caption:='Blank';Page.Nodes[0].Key:=TRuneTableKey.Text('blank');Page.Nodes[0].Enabled:=True;
 for I:=1 to 3 do begin
  Page.Nodes[I].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2022+I);
  Page.Nodes[I].Caption:=IntToStr(2022+I);Page.Nodes[I].Key:=TRuneTableKey.Text('year:'+IntToStr(2022+I));
  Page.Nodes[I].Enabled:=True;Page.Nodes[I].WholeSubtree:=True
 end;
 Term:=Default(TRuneIntegratedPagedTerminal);Term.Token:=T;Term.Kind:=rippgtResolved;Term.HasPublication:=True;
 Term.Publication.Token:=T;Term.Publication.Serial:=1;
 Ack:=Default(TRuneIntegratedPagedState);Ack.Scope:=T.Catalogue.Scope;Ack.HasCatalogue:=True;Ack.Catalogue:=T.Catalogue;Ack.HasLastAck:=True;Ack.LastAck:=Term;
 W:=Default(TRuneIntegratedPagedWitness);W.Catalogue:=T.Catalogue;W.Intent:=rifiAllCurrent;
 A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=T.Catalogue.Column;
 A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoFacetSet;A.Criterion.PagedFacet.Present:=True;A.Criterion.PagedFacet.Mode:=rhfmInclude;
 A.Criterion.PagedFacet.GroupingId:=P.GroupingId;SetLength(A.Criterion.PagedFacet.Rules,7);
 for I:=0 to 6 do begin A.Criterion.PagedFacet.Rules[I].Selector:=P.FiniteUniverse[I];A.Criterion.PagedFacet.Rules[I].Include:=True end;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Check(W.Valid and not ProofOK(W,A,H),'finite AllCurrent before exact ACK denied');
  Check(not Chain.AcceptAfterAck(Ack,Term,Page,P,4194304)and(Chain.Loaded=0),'finite competing retained ownership denies before ACK advancement');
  Check(Chain.AcceptAfterAck(Ack,Term,Page,P),'finite exact acknowledged root');
  Check(ProofOK(W,A,H),'finite AllCurrent exact entire domain from absence');
  LargePolicy:=P.Clone;LargePolicy.MaxRules:=256;SetLength(LargePolicy.FiniteUniverse,256);
  for I:=0 to 255 do LargePolicy.FiniteUniverse[I]:=TRuneHeaderPagedFacetSelector.FromDay(2000+I,1,1);
  LargeProfile:=F.Clone;SetLength(LargeProfile.Columns,256);LargeHeader:=H.Clone;SetLength(LargeHeader.Columns,256);
  for J:=0 to 255 do begin
   LargeProfile.Columns[J]:=F.Columns[0].Clone;LargeProfile.Columns[J].Column:=TRuneTableKey.Signed(J+1);
   LargeProfile.Columns[J].PagedValues:=LargePolicy.Clone;
   LargeHeader.Columns[J]:=H.Columns[0];LargeHeader.Columns[J].Key:=LargeProfile.Columns[J].Column;
   LargeHeader.Columns[J].Visible:=J=0
  end;
  LargeProfile.ValidateFor(LargeHeader);OtherOwned:=LargeProfile.Clone;OwnedBytes:=LargeProfile.FiniteAllocatedBytes+OtherOwned.FiniteAllocatedBytes;
  Check((OwnedBytes>4194304)and OtherOwned.Columns[255].PagedValues.MatchesChoices(LargePolicy),'finite actual competing profile arrays cross replay byte cap');
  try ValidateRuneIntegratedPagedActionWitness(W,A,H,F,Chain,OwnedBytes);raise Exception.Create('finite competing proof accepted')
  except on ERuneError do begin end end;
  Check(Chain.Loaded=4,'finite competing retained proof denied without page mutation');
  // Measure additional actually detached arrays, rather than assuming a fixed platform record width.
  for J:=Low(ExtraProfiles)to High(ExtraProfiles)do begin
   ExtraProfiles[J]:=LargeProfile.Clone;Inc(OwnedBytes,ExtraProfiles[J].FiniteAllocatedBytes);
   if OwnedBytes>16*1024*1024 then Break
  end;
  Check(OwnedBytes>16*1024*1024,'finite multiple actual retained profiles cross full header cap');
  Denied:=False;
  try RuneIntegratedB1HeaderMatches(H,H,F,F,OwnedBytes)
  except on ERuneError do Denied:=True end;
  Check(Denied and(Chain.Loaded=4),'finite full header coexistence denied without page advancement');
  SmallReceipt:=Default(TRuneIntegratedReceipt);SmallReceipt.Serial:=11;SmallReceipt.Scope:=T.Catalogue.Scope;
  SmallReceipt.Expected:=T.Catalogue.Pair;SmallReceipt.Action:=A;SmallReceipt.HasPagedWitness:=True;SmallReceipt.PagedWitness:=W;
  SmallReceiptBytes:=RuneIntegratedFiniteReceiptBytes(SmallReceipt);
  Check(SmallReceipt.Valid and(SmallReceiptBytes>SizeOf(TRuneIntegratedReceipt))and
   (RuneIntegratedFiniteCustodyReserve(SmallReceipt,True)>RuneIntegratedFiniteCustodyReserve(SmallReceipt,False)),'finite exact receipt distinct custodial copy reservation');
  // Detached protocol values only, not a real native observation. The same
  // valid pair/executing receipt must fail when the actual extra owned arrays
  // cross the existing combined header budget.
  DetachedBody:=Default(TRuneIntegratedBodyValue);DetachedBody.Data.Selection:=TRuneTableSelection.Clear;DetachedBody.Data.Sort:=TRuneTableSort.None;
  SetLength(DetachedBody.Data.Columns,1);DetachedBody.Data.Columns[0]:=TRuneTableColumn.Make(T.Catalogue.Column,'Date',120);
  SetLength(DetachedBody.Data.Rows,2);DetachedBody.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(1),['2024-02-28']);
  DetachedBody.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(2),['2024-02-29']);DetachedBody.ValidateFor(H);
  DetachedPair:=Default(TRuneIntegratedReadState);DetachedPair.Scope:=T.Catalogue.Scope;DetachedPair.HasPair:=True;
  DetachedPair.Actual:=T.Catalogue.Pair;DetachedPair.BodyStamp:=T.Catalogue.Pair.Body;
  DetachedPair.ProjectedHeader:=RuneIntegratedB1HeaderJson(H,F);DetachedPair.Body:=DetachedBody.Clone;
  DetachedPair.Transaction.Phase:=ritExecuting;DetachedPair.Transaction.Receipt:=SmallReceipt;
  Check(RuneIntegratedB1MatchesPair(DetachedPair,T.Catalogue.Scope,H,F,DetachedBody)and
   RuneIntegratedB1ExecutionMatches(DetachedPair,T.Catalogue.Scope,T.Catalogue.Pair,SmallReceipt,H,F,DetachedBody),'finite exact detached pair and executing receipt bounded');
  Denied:=False;try RuneIntegratedB1MatchesPair(DetachedPair,T.Catalogue.Scope,H,F,DetachedBody,OwnedBytes)
  except on ERuneError do Denied:=True end;
  Check(Denied,'finite actual extra owned arrays denied through pair serialization');
  Denied:=False;try RuneIntegratedB1ExecutionMatches(DetachedPair,T.Catalogue.Scope,T.Catalogue.Pair,SmallReceipt,H,F,DetachedBody,OwnedBytes)
  except on ERuneError do Denied:=True end;
  Check(Denied and(DetachedPair.Transaction.Phase=ritExecuting),'finite actual extra arrays forwarded through execution match with no mutation');
  Check(RuneIntegratedDetailParentContentCurrent(H,H,DetachedBody,DetachedBody,True,F,F),
   'finite detached fresh parent exact content with ordinary ownership');
  Denied:=False;try RuneIntegratedDetailParentContentCurrent(H,H,DetachedBody,DetachedBody,True,F,F,OwnedBytes)
  except on ERuneError do Denied:=True end;
  Check(Denied and RuneIntegratedDetailParentContentCurrent(H,H,DetachedBody,DetachedBody,False,F,F,OwnedBytes),
   'finite fresh parent extra actual arrays denied in B1 only without passive path change');
  W2:=ReadRuneIntegratedPagedWitness(W.ToJson);Check(W2.Matches(W),'finite AllCurrent strict wire roundtrip');
  W2:=W;W2.Catalogue.Grouping:=rhpgCivilDateYmd;Check(not W2.Valid,'wildcard AllCurrent invalid');
  H2:=H.Clone;H2.Columns[0].FilterActive:=True;H2.Columns[0].FilterSummary:='exact full finite';SetLength(H2.Criteria,1);H2.Criteria[0]:=A.Criterion.Clone;
  Check(not ProofOK(W,A,H2),'finite same prior AllCurrent no-op rejected');
  A2:=A;A2.Criterion:=A.Criterion.Clone;SetLength(A2.Criterion.PagedFacet.Rules,6);
  Check(not ProofOK(W,A2,H),'finite AllCurrent subset denied');
  W2:=W;W2.Intent:=rifiSelection;W2.DraftRevision:=1;SetLength(W2.Gestures,1);
  W2.Gestures[0].Publication:=Term.Publication;W2.Gestures[0].Key:=Page.Nodes[2].Key;
  W2.Gestures[0].Selector:=Page.Nodes[2].Selector;W2.Gestures[0].Revision:=1;W2.Gestures[0].Desired:=False;
  SetLength(A2.Criterion.PagedFacet.Rules,3);A2.Criterion.PagedFacet.Rules[2]:=A.Criterion.PagedFacet.Rules[6];
  Check(ProofOK(W2,A2,H),'finite acknowledged year deselect replays all enumerated descendants');
  LargeReceipt:=SmallReceipt;LargeReceipt.Action:=A2;LargeReceipt.PagedWitness:=W2;
  SmallReceiptBytes:=RuneIntegratedFiniteReceiptBytes(LargeReceipt);
  LargeReceipt.PagedWitness.Gestures:=Copy(W2.Gestures);SetLength(LargeReceipt.PagedWitness.Gestures,512);
  for I:=1 to 511 do begin
   LargeReceipt.PagedWitness.Gestures[I]:=W2.Gestures[0];LargeReceipt.PagedWitness.Gestures[I].Revision:=I+1;
   LargeReceipt.PagedWitness.Gestures[I].Desired:=Odd(I)
  end;
  LargeReceipt.PagedWitness.DraftRevision:=512;
  Check(LargeReceipt.Valid and
   (RuneIntegratedFiniteReceiptBytes(LargeReceipt)>=SmallReceiptBytes+511*SizeOf(TRuneIntegratedPagedGesture)),
   'finite actual independently allocated witness gesture descriptors charged');
  A2.Criterion.PagedFacet.Rules[2].Selector:=P.FiniteUniverse[2];
  Check(not ProofOK(W2,A2,H),'finite altered final leaves denied');
  A2.Criterion.PagedFacet.Rules[2]:=A.Criterion.PagedFacet.Rules[6];Inc(W2.Gestures[0].Publication.Serial);
  Check(not ProofOK(W2,A2,H),'finite foreign marker denied');
  W2:=W;W2.Intent:=rifiMatchNone;A2.Criterion.PagedFacet.Mode:=rhfmMatchNone;A2.Criterion.PagedFacet.Rules:=nil;
  Check(ProofOK(W2,A2,H),'finite explicit MatchNone not empty Include');
  W2:=W;W2.Intent:=rifiClear;A2:=Default(TRuneHeaderAction);A2.Kind:=rhaClearFilter;A2.Column:=A.Column;
  Check(not ProofOK(W2,A2,H)and ProofOK(W2,A2,H2),'finite Clear exact present predicate only')
 finally Chain.Free end;
 // Separate fresh empty-domain catalogue: rejected ACK has no display authority;
 // a genuine positive empty page retains the historical exact predicate for Clear.
 P.FiniteUniverse:=nil;Inc(P.CatalogRevision);P.CatalogFingerprint:=StringOfChar('b',64);
 F.Columns[0].PagedValues:=P.Clone;T.Catalogue.CatalogRevision:=P.CatalogRevision;
 T.Catalogue.CatalogFingerprint:=P.CatalogFingerprint;Inc(T.Catalogue.Session);
 W2.Catalogue:=T.Catalogue;Term.Token:=T;Term.Kind:=rippgtRejected;Term.HasPublication:=False;Term.Publication:=Default(TRuneIntegratedPagedPublication);
 Ack.Catalogue:=T.Catalogue;Ack.LastAck:=Term;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Check(Chain.AcceptNegativeAfterAck(Ack,Term,P)and not ProofOK(W2,A2,H2),'finite Clear denied after exact negative ACK')
 finally Chain.Free end;
 Chain:=TRuneIntegratedPagedChain.Create;
 try
  Term.Kind:=rippgtResolved;Term.HasPublication:=True;Term.Publication.Token:=T;Term.Publication.Serial:=2;Ack.LastAck:=Term;
  Page:=Default(TRuneIntegratedPagedPage);Page.HasTotal:=True;Page.Complete:=True;
  Check(Chain.AcceptAfterAck(Ack,Term,Page,P)and ProofOK(W2,A2,H2),'finite known empty positive page Clear only');
  W.Catalogue:=T.Catalogue;Check(not ProofOK(W,A,H2),'finite known empty positive page AllCurrent denied')
 finally Chain.Free end
end;

begin
 try Run;RunFiniteReplay;WriteLn('PASS paged mutation proof checks='+IntToStr(Count))
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName+': '+E.Message);Halt(1)end end
end.
