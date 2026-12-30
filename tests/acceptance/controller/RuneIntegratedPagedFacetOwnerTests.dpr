// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedPagedFacetOwnerTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneBindingJson,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel,RuneIntegratedGridController;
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
 AdoptedWire=
  '{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"l'+
  'ease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,'+
  '"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint'+
  '":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"pending":null,"publication":{"identity":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid"'+
  ',"path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"'+
  'generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catal'+
  'og_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1}'+
  ',"phase":"adopted"},"terminal":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{'+
  '"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"'+
  's:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session"'+
  ':1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"kind":"resolved","publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"l'+
  'ease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,'+
  '"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint'+
  '":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1}},"last_ack":n'+
  'ull,"retired":false}';
 EmptyWire=
  '{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"catalogue":null,"pending":null,"publication":null,"terminal"'+
  ':null,"last_ack":null,"retired":false}';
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
 ResetWire=
  '{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filter'+
  's":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","'+
  'choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"draft_revision":1,"intent":"clear",'+
  '"gestures":[]}';
 Request0=
  '{"op":"paged_facet","paged_facet":{"kind":"state","scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1}}}';
 Request1=
  '{"op":"paged_facet","paged_facet":{"kind":"begin","token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_gener'+
  'ation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:'+
  '1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128}}}';
 Request2=
  '{"op":"paged_facet","paged_facet":{"kind":"resolve","token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_gen'+
  'eration":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"'+
  'i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"page":{"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption'+
  '":"2026","enabled":true,"whole_subtree":true,"row_count":120},{"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"(Empty)","enabled":true,"whole_subtree":f'+
  'alse,"row_count":null}],"total":2,"next_cursor":null,"complete":true}}}';
 Request3=
  '{"op":"paged_facet","paged_facet":{"kind":"page","publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"'+
  'document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}'+
  '},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1}}}';
 Request4=
  '{"op":"paged_facet","paged_facet":{"kind":"adopt","publication":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,'+
  '"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7'+
  '}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"serial":1}}}';
 Request5=
  '{"op":"paged_facet","paged_facet":{"kind":"ack","terminal":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"docu'+
  'ment_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"c'+
  'olumn":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"kind":"resolved","publication":{"token":{"catalogue":{"scope":{"instance":'+
  '{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body"'+
  ':{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revis'+
  'ion":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":12'+
  '8},"serial":1}}}}';
 Request6=
  '{"op":"paged_facet","paged_facet":{"kind":"reject","token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_gene'+
  'ration":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i'+
  ':1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128}}}';
 Request7=
  '{"op":"paged_facet","paged_facet":{"kind":"cancel","token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_gene'+
  'ration":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"column":"i'+
  ':1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128}}}';
 Request8=
  '{"op":"paged_facet","paged_facet":{"kind":"ack","terminal":{"token":{"catalogue":{"scope":{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"docu'+
  'ment_generation":1},"pair":{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}},"c'+
  'olumn":"i:1","grouping_id":"s:Z3JvdXA","grouping":"civil_date_ymd","choices_revision":4,"catalog_revision":37,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'+
  'aaaaaaaaaaaaaaaaa","session":1},"nonce":1,"query":{"parent":null,"search":""},"cursor":null,"limit":128},"kind":"cancelled","publication":null}}}';

var Count:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name) end;
function Swap(const S,Old,New:string):string;
begin if Pos(Old,S)=0 then raise Exception.Create('fixture replacement absent');Result:=StringReplace(S,Old,New,[]) end;
function TokenOK(const J:string):Boolean;
var V:TRuneIntegratedPagedToken;
begin try V:=ReadRuneIntegratedPagedToken(J);Result:=V.Valid except on ERuneError do Result:=False end end;
function StateOK(const J:string):Boolean;
var V:TRuneIntegratedPagedState;
begin try V:=ReadRuneIntegratedPagedState(J);Result:=V.Valid except on ERuneError do Result:=False end end;
function TerminalOK(const J:string):Boolean;
var V:TRuneIntegratedPagedTerminal;
begin try V:=ReadRuneIntegratedPagedTerminal(J);Result:=V.Valid except on ERuneError do Result:=False end end;
function PageOK(const J:string):Boolean;
var V:TRuneIntegratedPagedPageReply;
begin try V:=ReadRuneIntegratedPagedPage(J);Result:=V.Publication.Valid except on ERuneError do Result:=False end end;
function WitnessOK(const J:string):Boolean;
var V:TRuneIntegratedPagedWitness;
begin try V:=ReadRuneIntegratedPagedWitness(J);Result:=V.Valid except on ERuneError do Result:=False end end;
function SelectionOK(const S:TRuneHeaderPagedFacetSelection;Grouping:TRuneHeaderPagedFacetGrouping):Boolean;
begin try S.Validate(Grouping,RuneHeaderFacetKinds,RuneHeaderMaxFacetRules);Result:=True except on ERuneError do Result:=False end end;
function ChainPageOK(C:TRuneIntegratedPagedChain;const T:TRuneIntegratedPagedToken;const P:TRuneIntegratedPagedPage;const V:TRuneIntegratedPagedValues):Boolean;
begin try C.ValidatePage(T,P,V);Result:=True except on ERuneError do Result:=False end end;
function ApplyOK(const A:TRuneHeaderAction;const H:TRuneHeaderSnapshot;const F:TRuneIntegratedFilterProfile):Boolean;
begin try ValidateRuneIntegratedFilterAction(A,H,F);Result:=True except on ERuneError do Result:=False end end;
function HeaderOK(const H:TRuneHeaderSnapshot;const F:TRuneIntegratedFilterProfile):Boolean;
var J:string;
begin try J:=RuneIntegratedB1HeaderJson(H,F);Result:=J<>'' except on ERuneError do Result:=False end end;
function HeaderTransitionOK(const H,H2:TRuneHeaderSnapshot;const F,F2:TRuneIntegratedFilterProfile):Boolean;
begin try ValidateRuneIntegratedB1HeaderTransition(H,H2,F,F2);Result:=True except on ERuneError do Result:=False end end;
function ActionOK(const J:string):Boolean;
var A:TRuneHeaderAction;
begin try A:=ReadRuneIntegratedB1Action(J);Result:=A.Kind=rhaApplyFilter except on ERuneError do Result:=False end end;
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
var T,U:TRuneIntegratedPagedToken;S,Ack:TRuneIntegratedPagedState;P,Q:TRuneIntegratedPagedPage;
 R,R2:TRuneIntegratedPagedPageReply;Projection:TRuneIntegratedFilterColumnProjection;HeaderRead:TRuneIntegratedFilterHeaderProjection;Term,Neg:TRuneIntegratedPagedTerminal;W,W2:TRuneIntegratedPagedWitness;L:TRuneIntegratedPagedReadLease;
 C:TRuneIntegratedPagedChain;Policy:TRuneIntegratedPagedValues;H,H2:TRuneHeaderSnapshot;F,F2:TRuneIntegratedFilterProfile;
 A,B:TRuneHeaderAction;Sel,CopySel:TRuneHeaderPagedFacetSelection;ActionWire:string;
 procedure Pending(const V:TRuneIntegratedPagedToken;Phase:TRuneIntegratedPagedPendingPhase);
 begin
  S:=Default(TRuneIntegratedPagedState);S.Scope:=V.Catalogue.Scope;S.HasCatalogue:=True;S.Catalogue:=V.Catalogue;S.Pending:=V;S.PendingPhase:=Phase;
  S.Retired:=Phase=rippgRetiring
 end;
 procedure Acknowledge(const V:TRuneIntegratedPagedTerminal);
 begin
  Ack:=Default(TRuneIntegratedPagedState);Ack.Scope:=V.Token.Catalogue.Scope;Ack.HasCatalogue:=True;Ack.Catalogue:=V.Token.Catalogue;Ack.HasLastAck:=True;Ack.LastAck:=V
 end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);MakeBaseline(T,H,F,Policy);
 Check(T.Valid and (T.Nonce=1) and (T.Limit=128),'exact grouped token');
 Check(T.Matches(ReadRuneIntegratedPagedToken(T.ToJson)),'token canonical roundtrip');
 Check(not TokenOK(Swap(TokenWire,'"limit":128','"limit":129')),'page limit exact');
 Check(not TokenOK(Swap(TokenWire,'"choices_revision":4','"choices_revision":3')),'choice epoch matches pair');
 Check(not TokenOK(Swap(TokenWire,'"cursor":null','"cursor":""')),'empty cursor denied');
 Check(not TokenOK(Swap(TokenWire,'"nonce":1','"nonce":"1"')),'nonce JSON integer exact');
 Check(not TokenOK(Swap(TokenWire,'"parent":null','"parent":{"kind":"day","year":2026,"month":1,"day":1}')),'leaf cannot parent');
 U:=T;U.Query.Search:=StringOfChar('a',256);
 Check(U.Valid,'search scalar limit accepted');
 U.Query.Search:=U.Query.Search+'a';
 Check(not U.Valid,'search scalar limit denied');
 U:=T;U.HasCursor:=True;U.Cursor:=StringOfChar('x',512);
 Check(U.Valid,'opaque cursor byte limit accepted');
 U.Cursor:=U.Cursor+'x';Check(not U.Valid,'opaque cursor byte limit denied');
 U:=T;U.Query.Search:='x'+#0;Check(not U.Valid,'search NUL denied');
 R:=ReadRuneIntegratedPagedPage(PageWire);P:=R.Page;
 Check((Length(P.Nodes)=2) and P.Nodes[0].WholeSubtree and (P.Nodes[0].RowCount=120) and not P.Nodes[1].HasRowCount,'owner exact page and unknown count');
 R2:=ReadRuneIntegratedPagedPage(PageWire);Check(P.Matches(R2.Page),'page roundtrip detached');
 Check(RuneIntegratedPagedResolveJson(T,P,Policy)=Request2,'exact resolve packet');
 Check(RuneIntegratedPagedStateJson(T.Catalogue.Scope)=Request0,'exact state packet');
 Check(RuneIntegratedPagedTokenJson(ripgBegin,T)=Request1,'exact begin packet');
 Check(RuneIntegratedPagedPublicationJson(ripgPage,R.Publication)=Request3,'exact page read packet');
 Check(RuneIntegratedPagedPublicationJson(ripgAdopt,R.Publication)=Request4,'exact adopt packet');
 Check(not PageOK(Swap(PageWire,'"enabled":true,"whole_subtree":true','"enabled":false,"whole_subtree":true')),'disabled branch no authority');
 Check(not PageOK(Swap(PageWire,'"kind":"null"','"kind":"date","value":"2026-01-01"')),'civil date alias rejected');
 Check(not PageOK(Swap(PageWire,'"key":"null"','"key":"year:2026"')),'duplicate stable key rejected');
 Check(not PageOK(Swap(PageWire,'"total":2','"total":1')),'complete count mismatch rejected');
 Check(not PageOK(Swap(PageWire,'"next_cursor":null','"next_cursor":"more"')),'complete cursor mismatch rejected');
 Term:=ReadRuneIntegratedPagedTerminal(ResolvedWire);Neg:=ReadRuneIntegratedPagedTerminal(CancelledWire);
 Check(Term.Valid and Term.HasPublication and not Neg.HasPublication,'positive and negative terminal distinct');
 Check(RuneIntegratedPagedAckJson(Term)=Request5,'exact resolved ACK packet');
 Check(RuneIntegratedPagedAckJson(Neg)=Request8,'exact cancelled ACK packet');
 Check(RuneIntegratedPagedTokenJson(ripgReject,T)=Request6,'exact reject packet');
 Check(RuneIntegratedPagedTokenJson(ripgCancel,T)=Request7,'exact cancel packet');
 Check(not TerminalOK(Swap(CancelledWire,'"kind":"cancelled"','"kind":"resolved"')),'resolved terminal cannot omit publication');
 S:=ReadRuneIntegratedPagedState(EmptyWire);Check(S.Valid and not S.HasCatalogue,'empty state exact scope only');
 S:=ReadRuneIntegratedPagedState(AdoptedWire);Check(S.Valid and S.HasTerminal and (S.PublicationPhase=rippgpAdopted),'adopted terminal before ACK');
 Check(not StateOK(Swap(AdoptedWire,'"retired":false','"retired":true')),'retired positive publication denied');
 Check(not StateOK(Swap(EmptyWire,'"retired":false','"retired":true')),'empty retired state denied');
 W:=ReadRuneIntegratedPagedWitness(WitnessWire);Check(W.Valid and (Length(W.Gestures)=1) and (W.Intent=rifiSelection),'ordered witness structure');
 W2:=ReadRuneIntegratedPagedWitness(W.ToJson);Check(W.Matches(W2),'exact typed witness roundtrip');
 Check(not WitnessOK(Swap(WitnessWire,'"revision":1}]}','"revision":9}]}')),'witness revision order denied');
 W:=ReadRuneIntegratedPagedWitness(ResetWire);Check(W.Valid and (W.Intent=rifiClear) and (Length(W.Gestures)=0),'explicit clear witness');
 // Exact old stable action path remains denied without the new matched native route.
 ActionWire:='{"kind":"apply_filter","column":"i:1","criterion":'+CriterionWire+'}';
 A:=ReadRuneIntegratedB1Action(ActionWire);Check(A.Criterion.PagedFacet.Present and A.Criterion.Facet.EmptyPayload,'durable grouped criterion distinct from flat');
 B:=ReadRuneIntegratedB1Action(RuneIntegratedB1ActionJson(A));Check(A.Criterion.Matches(B.Criterion),'criterion roundtrip');
 Check(not ActionOK(Swap(ActionWire,'"year":2026','"year":10000')),'invalid civil year');
 Check(ApplyOK(A,H,F) and HeaderOK(H,F),'declared exact paged policy permits criterion shape');
 H2:=H.Clone;H2.Columns[0].FilterActive:=True;H2.Columns[0].FilterSummary:='exact old';SetLength(H2.Criteria,1);H2.Criteria[0]:=A.Criterion.Clone;Inc(H2.Stamp.Filters);
 F2:=F.Clone;F2.Columns[0].PagedValues.AllowExclude:=False;
 Projection:=RuneIntegratedProjectFilter(H2,F2,T.Catalogue.Column);Check(Projection.Kind=rifckExact,'same group old criterion retained exactly');
 HeaderRead:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H2,F2));
 Check(HeaderRead.Columns[0].Profile.PagedValues.MatchesPolicy(F2.Columns[0].PagedValues) and HeaderRead.Columns[0].Criterion.Matches(A.Criterion),'paged metadata and ineligible prior reader parity');
 Check(not ApplyOK(A,H2,F2),'ineligible prior denies new Apply');
 B:=Default(TRuneHeaderAction);B.Kind:=rhaClearFilter;B.Column:=T.Catalogue.Column;
 Check(ApplyOK(B,H2,F2),'ineligible prior explicit clear');
 H2.Criteria[0].PagedFacet.Mode:=rhfmMatchNone;H2.Criteria[0].PagedFacet.Rules:=nil;
 Check(not HeaderOK(H2,F),'persisted match-none cannot report nonzero rows');
 H2.SourceTotal:=0;Check(HeaderOK(H2,F),'match-none preserves zero-row schema');
 F2:=F.Clone;F2.Columns[0].PagedValues.CatalogFingerprint:=StringOfChar('b',64);
 Check(not HeaderTransitionOK(H,H,F,F2),'same revision changed fingerprint denied');
 Inc(F2.Columns[0].PagedValues.CatalogRevision);Check(not HeaderTransitionOK(H,H,F,F2),'catalogue refresh needs choices epoch');
 H2:=H.Clone;Inc(H2.Stamp.Choices);Check(HeaderTransitionOK(H,H2,F,F2),'choices epoch permits catalogue-only refresh');
 Sel:=A.Criterion.PagedFacet.Clone;SetLength(Sel.Rules,3);Sel.Rules[1].Selector:=TRuneHeaderPagedFacetSelector.FromMonth(2026,1);Sel.Rules[1].Include:=True;
 Sel.Rules[2].Selector:=TRuneHeaderPagedFacetSelector.FromDay(2026,1,2);Sel.Rules[2].Include:=False;
 Check(SelectionOK(Sel,rhpgCivilDateYmd) and (Sel.StateOf(TRuneHeaderPagedFacetSelector.FromYear(2026))=rhprsMixed),'typed civil branch mixed state');
 Check(Sel.Selected(TRuneHeaderPagedFacetSelector.FromDay(2026,1,3)) and not Sel.Selected(TRuneHeaderPagedFacetSelector.FromDay(2026,1,2)),'most-specific date override');
 Check(Sel.Selected(TRuneHeaderPagedFacetSelector.FromDay(2025,1,1)) and Sel.Selected(TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Null)),'true complement outside loaded branches');
 CopySel:=Sel.Clone;CopySel.Rules[2].Include:=True;Check(not SelectionOK(CopySel,rhpgCivilDateYmd) and SelectionOK(Sel,rhpgCivilDateYmd),'redundant override rejected and clone detached');
 L:=Default(TRuneIntegratedPagedReadLease);Pending(T,rippgIssued);
 Check(L.Capture(T) and not L.Capture(T) and L.BeforeBegin(S) and not L.BeforeBegin(S),'one local accepted begin');
 Pending(T,rippgBegun);Check(L.BeforeRead(S) and not L.BeforeRead(S),'one borrowed provider read');
 Acknowledge(Neg);Check(not L.EndAfterAck(Ack,Neg),'cancel ACK cannot erase borrowed read');
 L.AfterRead;Check(L.Returned and L.BeforeResolve(S) and not L.BeforeResolve(S),'natural return before one resolve');
 S:=ReadRuneIntegratedPagedState(AdoptedWire);Check(not L.CanAcceptTerminal(Term),'cannot invent positive adoption from terminal');
 S.PublicationPhase:=rippgpPendingAdoption;S.HasTerminal:=False;S.Terminal:=Default(TRuneIntegratedPagedTerminal);
 Check(L.LearnPublication(S) and L.BeforeAdopt(S) and not L.BeforeAdopt(S),'exact learned publication one adopt');
 Acknowledge(Term);Check(L.EndAfterAck(Ack,Term) and not L.HasToken,'positive exact ACK settles local lease');
 C:=TRuneIntegratedPagedChain.Create;
 try
  Check(ChainPageOK(C,T,P,Policy) and (C.SeenCount=0),'detached validation does not advance chain');
  Check(C.AcceptAfterAck(Ack,Term,P,Policy) and (C.SeenCount=2) and C.Complete,'only positive ACK advances history');
  Check(C.AcceptAfterAck(Ack,Term,P,Policy) and (C.SeenCount=2),'exact repeated ACK readback idempotent');
  Q:=P.Clone;Q.Nodes[0].Caption:='different';
  Check(not C.AcceptAfterAck(Ack,Term,Q,Policy),'same ACK changed data denied');
  U:=T;Inc(U.Nonce);U.Query.Search:='different';
  Check(ChainPageOK(C,U,P,Policy),'exact reobservation under new search');
  Check(not ChainPageOK(C,U,Q,Policy),'same key changed metadata across query denied');
  U.Query.HasParent:=True;U.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(1900);
  Check(not ChainPageOK(C,U,P,Policy),'unseen parent denied');
 finally C.Free end;
 C:=TRuneIntegratedPagedChain.Create;
 try
  Q:=P.Clone;Q.HasTotal:=False;Q.Total:=0;Q.Complete:=False;Q.HasNext:=True;Q.NextCursor:='opaque-A';
  Acknowledge(Term);Check(C.AcceptAfterAck(Ack,Term,Q,Policy) and not C.Complete and (C.Loaded=2),'first unknown-total page ACK');
  U:=T;Inc(U.Nonce);U.HasCursor:=True;U.Cursor:='wrong';
  Check(not ChainPageOK(C,U,Q,Policy),'foreign cursor denied');
  U.Cursor:='opaque-A';Check(not ChainPageOK(C,U,Q,Policy),'cursor loop and duplicate page denied');
  Q.Nodes:=Copy(P.Nodes,0,1);Q.Nodes[0].Key:=TRuneTableKey.FromWire('year:2025');Q.Nodes[0].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2025);
  Q.Complete:=True;Q.HasNext:=False;Q.NextCursor:='';
  Check(ChainPageOK(C,U,Q,Policy),'exact next opaque cursor accepted');
  Term.Token:=U;Term.Publication.Token:=U;Inc(Term.Publication.Serial);Acknowledge(Term);
  Check(C.AcceptAfterAck(Ack,Term,Q,Policy) and C.Complete and (C.Loaded=3) and (C.SeenCount=3),'bounded chain completes without invented total');
  Inc(U.Nonce);Check(not ChainPageOK(C,U,Q,Policy),'completed chain cannot continue');
 finally C.Free end;
 // Original token terminal for the separate stale ACK case.
 Term:=ReadRuneIntegratedPagedTerminal(ResolvedWire);
 L:=Default(TRuneIntegratedPagedReadLease);U:=T;Inc(U.Nonce);Pending(U,rippgIssued);Check(L.Capture(U),'second token held independently');
 Ack.HasLastAck:=True;Ack.LastAck:=Term;Check(not L.EndAfterAck(Ack,Term),'old ACK cannot release newer token');
 Pending(U,rippgRetiring);Check(S.Valid and not L.BeforeBegin(S) and L.HasToken,'retired delivered token retains local debt');
 Neg.Token:=U;Acknowledge(Neg);Ack.Retired:=True;Check(L.EndAfterAck(Ack,Neg) and not L.HasToken,'retired exact negative ACK releases unstarted lease');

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
procedure RunFinite;
var T:TRuneIntegratedPagedToken;H,H2:TRuneHeaderSnapshot;F,F2:TRuneIntegratedFilterProfile;
 P,Q:TRuneIntegratedPagedValues;S:TRuneHeaderPagedFacetSelection;A:TRuneHeaderAction;J,K,LeafField:string;StartAt,FinishAt:Integer;
 Projection:TRuneIntegratedFilterHeaderProjection;Children:TRuneHeaderPagedFacetSelectors;I:Integer;
 function POK(const V:TRuneIntegratedPagedValues):Boolean;
 begin try V.Validate;Result:=True except on ERuneError do Result:=False end end;
 function HeaderWireOK(const V:string):Boolean;
 var X:TRuneIntegratedFilterHeaderProjection;
 begin try X:=ReadRuneIntegratedB1Header(V);Result:=Length(X.Columns)>0 except on ERuneError do Result:=False end end;
 function ParserOK(const V:string;Limited:Boolean;Expected:Integer):Boolean;
 var D:TRuneBindingJson;
 begin
  try
   if Limited then D:=TRuneBindingJson.Create(V,'finite_universe',256)else D:=TRuneBindingJson.Create(V);
   try Result:=(D.Root.Field('finite_universe').Count=Expected)and((D.BoundedDocumentBytes>0)=Limited)
   finally D.Free end
  except on ERuneError do Result:=False end
 end;
begin
 T:=ReadRuneIntegratedPagedToken(TokenWire);MakeFinite(T,H,F,P);
 J:=RuneIntegratedB1HeaderJson(H,F);Projection:=ReadRuneIntegratedB1Header(J);
 Check((Pos('"grouping":"civil_date_ymd_finite"',J)>0)and(Pos('"finite_universe":[',J)>0)and
  Projection.Columns[0].Profile.PagedValues.MatchesChoices(P),'finite canonical header roundtrip');
 K:=StringReplace(J,'"civil_date_ymd_finite"','"civil_date_ymd"',[]);
 Check(not HeaderWireOK(K),'old wildcard rejects supplied finite universe');
 StartAt:=Pos(',"finite_universe":[',J);if StartAt=0 then raise Exception.Create('finite field anchor');
 FinishAt:=StartAt;while(FinishAt<=Length(J))and(J[FinishAt]<>']')do Inc(FinishAt);
 if FinishAt>Length(J)then raise Exception.Create('finite field end');
 LeafField:=Copy(J,StartAt,FinishAt-StartAt+1);
 K:=StringReplace(J,LeafField,'',[]);
 Check(not HeaderWireOK(K),'finite missing wire universe denied');
 K:=StringReplace(J,LeafField,',"finite_universe":null',[]);
 Check(not HeaderWireOK(K),'finite null wire universe denied');
 K:=StringReplace(J,LeafField,LeafField+LeafField,[]);
 Check(not HeaderWireOK(K),'finite duplicate wire universe denied');
 K:=StringReplace(J,LeafField,',"finite_universe":[]',[]);
 Check(HeaderWireOK(K),'finite empty wire universe is explicit and readable');
 K:='{"'+Char(92)+'u0066inite_universe":[';
 for I:=0 to 255 do begin if I>0 then K:=K+',';K:=K+'null'end;
 Check(ParserOK(K+']}',True,256),'finite parser escaped field exact 256 before typed decode');
 Check(not ParserOK(K+',null]}',True,257),'finite parser escaped field cap257 rejected');
 Check(ParserOK(K+',null]}',False,257),'generic parser default old named array remains unrestricted');
 Q:=P.Clone;Q.HasFiniteUniverse:=False;Check(not POK(Q),'finite absent universe denied');
 Q:=P.Clone;Q.FiniteUniverse[2]:=Q.FiniteUniverse[1];Check(not POK(Q),'finite duplicate leaf denied');
 Q:=P.Clone;Q.FiniteUniverse[2]:=TRuneHeaderPagedFacetSelector.FromMonth(2024,2);Check(not POK(Q),'finite ancestor in universe denied');
 Q:=P.Clone;Q.FiniteUniverse[0]:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Date('2024-02-28'));Check(not POK(Q),'finite date value alias denied');
 Q:=P.Clone;Q.MaxRules:=6;Check(not POK(Q),'finite universe current cap denied');
 Q:=P.Clone;Q.AllowExclude:=True;Check(not POK(Q),'finite exclude permission denied');
 Children:=P.FiniteChildren(False,Default(TRuneHeaderPagedFacetSelector));
 Check((Length(Children)=4)and Children[0].Matches(P.FiniteUniverse[0])and
  Children[2].Matches(TRuneHeaderPagedFacetSelector.FromYear(2024)),'finite typed root complete');
 Children:=P.FiniteChildren(True,TRuneHeaderPagedFacetSelector.FromYear(2024));
 Check((Length(Children)=2)and Children[1].Matches(TRuneHeaderPagedFacetSelector.FromMonth(2024,3)),'finite year immediate children');
 S:=Default(TRuneHeaderPagedFacetSelection);S.Present:=True;S.Mode:=rhfmInclude;S.GroupingId:=P.GroupingId;SetLength(S.Rules,1);
 S.Rules[0].Selector:=P.FiniteUniverse[3];S.Rules[0].Include:=True;
 Check(P.SupportsApply(S)and S.Selected(P.FiniteUniverse[3])and not S.Selected(TRuneHeaderPagedFacetSelector.FromDay(2024,2,27)),'finite exact leaf excludes future sibling');
 Check(S.FiniteStateOf(TRuneHeaderPagedFacetSelector.FromYear(2024),P.FiniteUniverse)=rhprsMixed,'finite branch state from complete universe');
 Q:=P.Clone;Q.FiniteUniverse:=nil;
 Check(POK(Q)and Q.SupportsReadback(S)and not Q.SupportsApply(S),'finite known empty preserves old readback clear only');
 Q:=P.Clone;
 // Keep sorted canonical universe after removing the old leap leaf.
 Q.FiniteUniverse[2]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,27);
 Q.FiniteUniverse[3]:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,28);
 Check(POK(Q)and Q.SupportsReadback(S)and not Q.SupportsApply(S),'finite missing historical leaf stays exact but not editable');
 Check((S.FiniteStateOf(TRuneHeaderPagedFacetSelector.FromYear(2024),Q.FiniteUniverse)=rhprsExcluded)and
   (Length(S.Rules)=1)and S.Rules[0].Selector.Matches(P.FiniteUniverse[3]),'finite missing historical leaf current intersection retains exact prior rule');
 H2:=H.Clone;Inc(H2.Stamp.Choices);F2:=F.Clone;F2.Columns[0].PagedValues:=Q.Clone;
 Check(not HeaderTransitionOK(H,H2,F,F2),'finite same catalogue revision changed universe denied');
 Inc(F2.Columns[0].PagedValues.CatalogRevision);
 Check(not HeaderTransitionOK(H,H2,F,F2),'finite new revision same fingerprint changed universe denied');
 F2.Columns[0].PagedValues.CatalogFingerprint:=StringOfChar('b',64);
 Check(HeaderTransitionOK(H,H2,F,F2),'finite changed universe exact new revision and fingerprint');
 A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=T.Catalogue.Column;
 A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoFacetSet;A.Criterion.PagedFacet:=S.Clone;
 Check(ApplyOK(A,H,F),'finite absent include exact permitted');
 A.Criterion.PagedFacet.Rules[0].Selector:=TRuneHeaderPagedFacetSelector.FromYear(2024);
 Check(not ApplyOK(A,H,F),'finite durable ancestor apply denied')
end;

begin
 try Run;RunFinite;WriteLn('PASS paged facet owner detached '+IntToStr(Count))
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName+': '+E.Message);Halt(1) end end
end.
