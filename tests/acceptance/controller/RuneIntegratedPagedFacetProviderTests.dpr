// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedPagedFacetProviderTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}Classes,SysUtils,{$IFDEF MSWINDOWS}Windows,{$ENDIF}{$ELSE}
 System.Classes,System.SysUtils,{$IFDEF MSWINDOWS}Winapi.Windows,{$ELSE}System.Diagnostics,{$ENDIF}{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneIntegratedHeaderModel,RuneIntegratedGridController;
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
 CancelledWire=
  '{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":'+
  '1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_da'+
  'te_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent"'+
  ':null,"search":""},"cursor":null,"limit":128},"kind":"cancelled","publication":null}';

type
 TProbeMode=(pmFalse,pmRaise,pmPage);
 TProvider=class(TRuneIntegratedGridProvider)
 public
  Mode:TProbeMode;
  Expected:TRuneHeaderStamp;
  AllowCurrent:Boolean;
  Calls,CurrentCalls,ApplyCalls:Integer;
  LastToken:TRuneIntegratedPagedToken;
  ReceivedParent:TRuneHeaderSnapshot;
  ReceivedBody:TRuneIntegratedBodyValue;
  ReturnedPage:TRuneIntegratedPagedPage;
  function Current(const Stamp:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Stamp:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
  function ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
   const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;override;
  function DefaultRead(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;
 end;
function TProvider.Current(const Stamp:TRuneHeaderStamp):Boolean;
begin Inc(CurrentCalls);Result:=AllowCurrent and Expected.Matches(Stamp) end;
function TProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TProvider.ReadBody(const Stamp:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=False end;
function TProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=False end;
procedure TProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin Inc(ApplyCalls);raise Exception.Create('unexpected source Apply') end;
function TProvider.ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;
begin
 Inc(Calls);LastToken:=Token;ReceivedParent:=Parent.Clone;ReceivedBody:=Body.Clone;
 // Mutate aliases in our borrowed detached copies. Caller truth must survive.
 H:=Parent;B:=Body;H.Columns[0].Caption:='local alias mutation';B.Data.Rows[0].Cells[0]:='local alias mutation';
 Page:=Default(TRuneIntegratedPagedPage);
 if Mode=pmRaise then raise Exception.Create('provider returned exceptionally');
 Result:=Mode=pmPage;if Result then Page:=ReturnedPage.Clone
end;
function TProvider.DefaultRead(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;
begin Result:=inherited ReadFilterFacetPage(Token,Parent,Body,Page) end;
var Count:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name) end;
function FixtureClock:UInt64;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetTickCount64
{$ELSEIF DEFINED(FPC)}Result:=SysUtils.GetTickCount64
{$ELSE}Result:=UInt64(TStopwatch.GetTimeStamp)
{$ENDIF}
end;
procedure Run;
var T,U:TRuneIntegratedPagedToken;R:TRuneIntegratedPagedPageReply;P:TRuneIntegratedPagedPage;
 H:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;Policy:TRuneIntegratedPagedValues;
 S,Ack:TRuneIntegratedPagedState;Neg,PosTerm:TRuneIntegratedPagedTerminal;
 L:TRuneIntegratedPagedReadLease;Provider:TProvider;Chain:TRuneIntegratedPagedChain;Grid:TRuneIntegratedGridController;
 CallsBefore:Integer;Raised:Boolean;Action:TRuneHeaderAction;Profile:TRuneIntegratedFilterProfile;
 procedure Pending(const Tok:TRuneIntegratedPagedToken;Phase:TRuneIntegratedPagedPendingPhase);
 begin
  S:=Default(TRuneIntegratedPagedState);S.Scope:=Tok.Catalogue.Scope;S.HasCatalogue:=True;S.Catalogue:=Tok.Catalogue;
  S.PendingPhase:=Phase;S.Pending:=Tok;S.Retired:=Phase=rippgRetiring
 end;
 procedure BeginLocal(const Tok:TRuneIntegratedPagedToken);
 begin
  L:=Default(TRuneIntegratedPagedReadLease);Pending(Tok,rippgIssued);
  if not L.Capture(Tok)or not L.BeforeBegin(S)then raise Exception.Create('begin fixture invalid');
  Pending(Tok,rippgBegun)
 end;
 procedure Acknowledge(const Terminal:TRuneIntegratedPagedTerminal;Retired:Boolean=False);
 begin
  Ack:=Default(TRuneIntegratedPagedState);Ack.Scope:=Terminal.Token.Catalogue.Scope;Ack.HasCatalogue:=True;Ack.Catalogue:=Terminal.Token.Catalogue;
  Ack.HasLastAck:=True;Ack.LastAck:=Terminal;Ack.Retired:=Retired
 end;
 procedure NegativeFor(const Tok:TRuneIntegratedPagedToken;Kind:TRuneIntegratedPagedTerminalKind);
 begin Neg:=Default(TRuneIntegratedPagedTerminal);Neg.Token:=Tok;Neg.Kind:=Kind end;
 function RequestRejected(const Tok:TRuneIntegratedPagedToken):Boolean;
 begin
  try Chain.ValidateRequest(Tok,Policy);Result:=False
  except on ERuneHeaderError do Result:=True;on ERuneProtocolError do Result:=True end
 end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);R:=ReadRuneIntegratedPagedPage(PageWire);
 H:=Default(TRuneHeaderSnapshot);H.Stamp:=T.Catalogue.Pair.Header;H.SourceTotal:=2;H.AllowZeroVisible:=True;
 SetLength(H.Columns,1);SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=T.Catalogue.Column;
 H.Columns[0].Key:=T.Catalogue.Column;H.Columns[0].Caption:='Date';H.Columns[0].Visible:=True;H.Columns[0].Eligible:=True;
 H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=120;
 H.Columns[0].Capabilities:=[rhcFilter,rhcReadChoices];H.Columns[0].Operators:=[rhoFacetSet];H.Columns[0].ValueKinds:=[rhsDate,rhsNull];H.Columns[0].EntryMode:=rheExplicit;H.Validate;
 Body:=Default(TRuneIntegratedBodyValue);Body.Data.Selection:=TRuneTableSelection.Clear;Body.Data.Sort:=TRuneTableSort.None;
 SetLength(Body.Data.Columns,1);Body.Data.Columns[0]:=TRuneTableColumn.Make(T.Catalogue.Column,'Date',120);
 SetLength(Body.Data.Rows,2);Body.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(1),['2026-01-01']);Body.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(2),['2026-01-02']);Body.ValidateFor(H);
 Policy:=Default(TRuneIntegratedPagedValues);Policy.Present:=True;Policy.Grouping:=T.Catalogue.Grouping;Policy.GroupingId:=T.Catalogue.GroupingId;
 Policy.CatalogRevision:=T.Catalogue.CatalogRevision;Policy.CatalogFingerprint:=T.Catalogue.CatalogFingerprint;Policy.MaxRules:=512;
 Policy.ValueKinds:=[rhsNull,rhsDate];Policy.AllowInclude:=True;Policy.AllowExclude:=True;Policy.AllowMatchNone:=True;
 Provider:=TProvider.Create(nil);Grid:=TRuneIntegratedGridController.Create(nil);Chain:=TRuneIntegratedPagedChain.Create;
 try
  Provider.Expected:=H.Stamp;Provider.AllowCurrent:=True;Provider.ReturnedPage:=R.Page.Clone;Provider.Mode:=pmFalse;
  Check(not Provider.DefaultRead(T,H,Body,P)and(Length(P.Nodes)=0)and(Provider.Calls=0),'default paged provider denies');
  Check(not Grid.Active and not Grid.Pending and not Grid.CleanupPending,'default controller passive');
  Profile:=Default(TRuneIntegratedFilterProfile);Profile.Enabled:=True;SetLength(Profile.Columns,1);
  Profile.Columns[0].Column:=T.Catalogue.Column;Profile.Columns[0].PagedValues:=Policy;
  Action:=Default(TRuneHeaderAction);Action.Kind:=rhaClearFilter;Action.Column:=T.Catalogue.Column;
  Check(not RuneIntegratedHeldPagedMutationAllowed(Action,Profile),'plain clear on held paged column denied before source');
  Action.Kind:=rhaApplyFilter;Check(not RuneIntegratedHeldPagedMutationAllowed(Action,Profile),'apply on held paged column denied before source');
  Action.Column:=TRuneTableKey.Unsigned(99);Check(RuneIntegratedHeldPagedMutationAllowed(Action,Profile),'ordinary scalar filter route not blocked');
  Action.Kind:=rhaSetColumnVisible;Action.Column:=T.Catalogue.Column;Check(RuneIntegratedHeldPagedMutationAllowed(Action,Profile),'chooser remains on existing route');
  U:=T;U.Query.HasParent:=True;U.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(1900);
  Check(RequestRejected(U)and(Provider.Calls=0),'unknown initial parent denied before provider');
  U:=T;U.HasCursor:=True;U.Cursor:='wrong';Check(RequestRejected(U)and(Provider.Calls=0),'wrong initial cursor denied before provider');
  BeginLocal(T);Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and L.Returned and not L.InFlight and(Provider.Calls=1),'negative provider actually returns once');
  Check(Provider.LastToken.Matches(T)and Provider.ReceivedParent.SameState(H)and Provider.ReceivedBody.SameContent(Body),'provider receives exact detached token parent body');
  Check((H.Columns[0].Caption='Date')and(Body.Data.Rows[0].Cells[0]='2026-01-01'),'provider alias cannot mutate retained source snapshots');
  Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and(Provider.Calls=1),'second provider read denied');
  NegativeFor(T,rippgtRejected);
  Ack:=Default(TRuneIntegratedPagedState);Check(not L.EndAfterAck(Ack,Neg)and L.HasToken,'negative return alone no terminal ACK');
  Acknowledge(Neg);Check(L.EndAfterAck(Ack,Neg)and not L.HasToken,'exact rejected ACK releases natural return');
  U:=T;Inc(U.Nonce);BeginLocal(U);Provider.Mode:=pmRaise;Raised:=False;
  try if RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)then raise Exception.Create('unexpected success')
  except on E:Exception do Raised:=E.Message='provider returned exceptionally' end;
  Check(Raised and L.Returned and not L.InFlight and(Provider.Calls=2),'exception natural return retains exact read debt');
  NegativeFor(U,rippgtCancelled);Acknowledge(Neg);Check(L.EndAfterAck(Ack,Neg),'exception exact cancellation ACK');
  Inc(U.Nonce);BeginLocal(U);CallsBefore:=Provider.Calls;Provider.AllowCurrent:=False;Provider.Mode:=pmPage;
  Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and not L.ReadAttempted and(Provider.Calls=CallsBefore),'stale actual owner denies borrowed read');
  Provider.AllowCurrent:=True;
  Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,0,P)and not L.ReadAttempted and(Provider.Calls=CallsBefore),'expired observation denies before provider entry');
  T:=U;Inc(T.Nonce);Pending(T,rippgBegun);
  Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and not L.ReadAttempted and(Provider.Calls=CallsBefore),'foreign newer token denied');
  Pending(U,rippgRetiring);Check(not RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and L.HasToken and(Provider.Calls=CallsBefore),'retired delivered read stays held');
  NegativeFor(T,rippgtCancelled);Acknowledge(Neg,True);Check(not L.EndAfterAck(Ack,Neg),'stale terminal does not clear old token');
  NegativeFor(U,rippgtCancelled);Acknowledge(Neg,True);Check(L.EndAfterAck(Ack,Neg)and not L.HasToken,'retired unentered exact token ACK releases');
  // Fresh positive owner page through the same real borrowed helper.
  T:=ReadRuneIntegratedPagedToken(TokenWire);BeginLocal(T);Provider.Mode:=pmPage;
  Check(RuneIntegratedReadPagedProviderOnce(Provider,L,S,H,Body,FixtureClock,P)and L.Returned and(Provider.Calls=CallsBefore+1),'positive complete provider once');
  Check(P.Complete and P.HasTotal and(P.Total=2)and not P.HasNext and P.Matches(R.Page),'bounded complete page preserves exact tokens and metadata');
  Chain.ValidatePage(T,P,Policy);Check((Chain.SeenCount=0)and not Chain.Complete,'page validation not positive ACK');
  Check(L.BeforeResolve(S)and not L.BeforeResolve(S),'one resolve marker after natural return');
  S:=Default(TRuneIntegratedPagedState);S.Scope:=T.Catalogue.Scope;S.HasCatalogue:=True;S.Catalogue:=T.Catalogue;
  S.PublicationPhase:=rippgpPendingAdoption;S.Publication:=R.Publication;
  Check(L.LearnPublication(S)and L.BeforeAdopt(S)and not L.BeforeAdopt(S),'exact known page one adopt');
  PosTerm:=ReadRuneIntegratedPagedTerminal(ResolvedWire);Ack:=Default(TRuneIntegratedPagedState);
  Check(not L.EndAfterAck(Ack,PosTerm)and(Chain.SeenCount=0),'resolved page without actual ACK cannot publish');
  Acknowledge(PosTerm);
  Check(Chain.AcceptAfterAck(Ack,PosTerm,P,Policy)and Chain.Complete and(Chain.Loaded=2),'exact positive ACK advances bounded page once');
  Check(L.EndAfterAck(Ack,PosTerm)and not L.HasToken,'positive local read custody released');
  Check(Chain.AcceptAfterAck(Ack,PosTerm,P,Policy)and(Chain.SeenCount=2),'positive ACK replay is readback only');
  Check(RequestRejected(T),'stale ACKed token denied before provider');
  U:=T;Inc(U.Nonce);U.HasCursor:=True;U.Cursor:='wrong';Check(RequestRejected(U),'wrong continuation denied before provider');
  U:=T;Inc(U.Nonce);U.Query.HasParent:=True;U.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(1900);
  Check(RequestRejected(U),'unknown continuation parent denied before provider');
  Check(not RuneIntegratedPagedReplacementAckCandidate(Ack,PosTerm),'current ACK is not replacement recovery');
  S:=Default(TRuneIntegratedPagedState);S.Scope:=T.Catalogue.Scope;S.HasCatalogue:=True;S.Catalogue:=T.Catalogue;Inc(S.Catalogue.Session);
  Check(RuneIntegratedPagedReplacementAckCandidate(S,PosTerm)and not S.Acknowledged(PosTerm),'new catalogue is recovery candidate not ACK proof');
  Neg:=PosTerm;Inc(Neg.Token.Catalogue.Scope.Lease);Check(not RuneIntegratedPagedReplacementAckCandidate(S,Neg),'foreign scope never old ACK recovery');
  Check(Provider.ApplyCalls=0,'no provider source Apply on page read or cleanup')
 finally
  Chain.Free;Grid.Free;Provider.Free
 end
end;
procedure RunFinitePages;
var T,U:TRuneIntegratedPagedToken;V:TRuneIntegratedPagedValues;P,Q:TRuneIntegratedPagedPage;
 C:TRuneIntegratedPagedChain;A:TRuneIntegratedPagedState;Term:TRuneIntegratedPagedTerminal;
 function PageOK(const X:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage):Boolean;
 begin try C.ValidatePage(X,Page,V);Result:=True except on ERuneError do Result:=False end end;
 procedure Ack(const X:TRuneIntegratedPagedToken;Serial:UInt64);
 begin
  Term:=Default(TRuneIntegratedPagedTerminal);Term.Token:=X;Term.Kind:=rippgtResolved;Term.HasPublication:=True;
  Term.Publication.Token:=X;Term.Publication.Serial:=Serial;
  A:=Default(TRuneIntegratedPagedState);A.Scope:=X.Catalogue.Scope;A.HasCatalogue:=True;A.Catalogue:=X.Catalogue;A.HasLastAck:=True;A.LastAck:=Term
 end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);T.Catalogue.Grouping:=rhpgCivilDateYmdFinite;
 V:=Default(TRuneIntegratedPagedValues);V.Present:=True;V.Grouping:=T.Catalogue.Grouping;V.GroupingId:=T.Catalogue.GroupingId;
 V.CatalogRevision:=T.Catalogue.CatalogRevision;V.CatalogFingerprint:=T.Catalogue.CatalogFingerprint;
 V.MaxRules:=4;V.AllowInclude:=True;V.AllowMatchNone:=True;V.ValueKinds:=[rhsNull,rhsDate];V.HasFiniteUniverse:=True;
 SetLength(V.FiniteUniverse,4);V.FiniteUniverse[0]:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Null);
 V.FiniteUniverse[1]:=TRuneHeaderPagedFacetSelector.FromDay(2023,12,31);
 V.FiniteUniverse[2]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,28);V.FiniteUniverse[3]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,29);
 P:=Default(TRuneIntegratedPagedPage);P.HasTotal:=True;P.Total:=3;P.HasNext:=True;P.NextCursor:='finite-next';SetLength(P.Nodes,2);
 P.Nodes[0].Key:=TRuneTableKey.Text('blank');P.Nodes[0].Selector:=V.FiniteUniverse[0];P.Nodes[0].Enabled:=True;P.Nodes[0].Caption:='Blank';
 P.Nodes[1].Key:=TRuneTableKey.Text('2023');P.Nodes[1].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2023);
 P.Nodes[1].Enabled:=True;P.Nodes[1].WholeSubtree:=True;P.Nodes[1].Caption:='2023';
 C:=TRuneIntegratedPagedChain.Create;
 try
  Check(PageOK(T,P)and(C.Loaded=0),'finite complete first slice pre ACK not advanced');
  Q:=P.Clone;Q.HasTotal:=False;Q.Total:=0;Check(not PageOK(T,Q),'finite missing total denied');
  Q:=P.Clone;Q.Nodes[0].Enabled:=False;Check(not PageOK(T,Q),'finite disabled leaf denied');
  Q:=P.Clone;Q.Nodes[1].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2025);Check(not PageOK(T,Q),'finite unknown branch denied');
  Q:=P.Clone;Q.Complete:=True;Q.HasNext:=False;Q.NextCursor:='';Q.Total:=2;Check(not PageOK(T,Q),'finite false complete total denied');
  Ack(T,1);Check(C.AcceptAfterAck(A,Term,P,V)and(C.Loaded=2),'finite exact first ACK');
  U:=T;Inc(U.Nonce);U.HasCursor:=True;U.Cursor:=P.NextCursor;
  Q:=Default(TRuneIntegratedPagedPage);Q.HasTotal:=True;Q.Total:=3;Q.Complete:=True;SetLength(Q.Nodes,1);
  Q.Nodes[0].Key:=TRuneTableKey.Text('2024');Q.Nodes[0].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2024);
  Q.Nodes[0].Caption:='2024';Q.Nodes[0].Enabled:=True;Q.Nodes[0].WholeSubtree:=True;
  Check(PageOK(U,Q),'finite exact next slice');
  Ack(U,2);Check(C.AcceptAfterAck(A,Term,Q,V)and C.Complete and(C.Loaded=3),'finite exact second ACK');
  U:=T;U.Nonce:=3;U.Query.Search:='2024';Q.Total:=1;
  Check(PageOK(U,Q),'finite searched subset explicit total');
  Ack(U,3);Check(C.AcceptAfterAck(A,Term,Q,V)and(C.Loaded=1),'finite searched read retains whole branch authority');
  U:=T;U.Nonce:=4;U.Query.HasParent:=True;U.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(2024);
  Q.Nodes[0].Key:=TRuneTableKey.Text('2024-02');Q.Nodes[0].Selector:=TRuneHeaderPagedFacetSelector.FromMonth(2024,2);Q.Nodes[0].Caption:='2024-02';
  Check(PageOK(U,Q),'finite branch derives exact child from whole universe');
  Q.Nodes[0].Selector:=TRuneHeaderPagedFacetSelector.FromMonth(2024,3);
  Check(not PageOK(U,Q),'finite unknown child denied')
 finally C.Free end
end;

begin try Run;RunFinitePages;WriteLn('PASS paged facet provider checks='+IntToStr(Count))
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName+': '+E.Message);Halt(1) end end
end.
