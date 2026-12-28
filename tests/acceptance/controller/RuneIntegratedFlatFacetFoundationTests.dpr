// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedFlatFacetFoundationTests;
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
function SelectionOK(const F:TRuneHeaderFacetSelection;Kinds:TRuneHeaderScalarKinds;Limit:Cardinal):Boolean;
begin try F.Validate(Kinds,Limit);Result:=True except on ERuneError do Result:=False end end;
function ProfileOK(const F:TRuneIntegratedFilterProfile;const H:TRuneHeaderSnapshot):Boolean;
begin try F.ValidateFor(H);Result:=True except on ERuneError do Result:=False end end;
function HeaderReadOK(const J:string):Boolean;
var X:TRuneIntegratedFilterHeaderProjection;
begin try X:=ReadRuneIntegratedB1Header(J);Result:=X.Base.Stamp.Valid except on ERuneError do Result:=False end end;
function HeaderWriteOK(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedFilterProfile):Boolean;
var J:string;
begin try J:=RuneIntegratedB1HeaderJson(H,P);Result:=J<>'' except on ERuneError do Result:=False end end;
function ActionReadOK(const J:string):Boolean;
var A:TRuneHeaderAction;
begin try A:=ReadRuneIntegratedB1Action(J);Result:=A.Column.Valid except on ERuneError do Result:=False end end;
function ActionWriteOK(const A:TRuneHeaderAction):Boolean;
var J:string;
begin try J:=RuneIntegratedB1ActionJson(A);Result:=J<>'' except on ERuneError do Result:=False end end;
function ReceiptReadOK(const J:string):Boolean;
var R:TRuneIntegratedReceipt;
begin try R:=ReadRuneIntegratedReceipt(J,True);Result:=R.Valid except on ERuneError do Result:=False end end;
function Allowed(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedFilterProfile;const A:TRuneHeaderAction):Boolean;
begin try ValidateRuneIntegratedFilterAction(A,H,P);Result:=True except on ERuneError do Result:=False end end;
function TransitionOK(const H,H2:TRuneHeaderSnapshot;const P,P2:TRuneIntegratedFilterProfile):Boolean;
begin try ValidateRuneIntegratedB1HeaderTransition(H,H2,P,P2);Result:=True except on ERuneError do Result:=False end end;
function CommitOK(const A:TRuneHeaderAction;const H,H2:TRuneHeaderSnapshot;const P,P2:TRuneIntegratedFilterProfile;const B:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedFilterCommitContent(A,H,H2,P,P2,B);Result:=True except on ERuneError do Result:=False end end;
function UnchangedOK(const A:TRuneHeaderAction;const H:TRuneHeaderSnapshot;const P:TRuneIntegratedFilterProfile;const B:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedFilterUnchangedContent(A,H,H,P,P,B,B);Result:=True except on ERuneError do Result:=False end end;
function StateOK(const H:TRuneHeaderSnapshot):Boolean;
begin try H.Validate;Result:=True except on ERuneError do Result:=False end end;
function MakeAction(M:TRuneHeaderFacetMode;const Values:array of TRuneHeaderScalar):TRuneHeaderAction;
var I:Integer;
begin
 Result:=Default(TRuneHeaderAction);Result.Kind:=rhaApplyFilter;Result.Column:=K;Result.Criterion.Column:=K;Result.Criterion.OperatorKind:=rhoFacetSet;
 Result.Criterion.Facet.Present:=True;Result.Criterion.Facet.Mode:=M;Result.Criterion.Facet.GroupingId:=G;
 SetLength(Result.Criterion.Facet.Rules,Length(Values));for I:=0 to High(Values) do begin
  Result.Criterion.Facet.Rules[I].Value:=Values[I];Result.Criterion.Facet.Rules[I].Include:=M=rhfmInclude end
end;
function ClearAction:TRuneHeaderAction;
begin Result:=Default(TRuneHeaderAction);Result.Kind:=rhaClearFilter;Result.Column:=K end;
function Committed(const H:TRuneHeaderSnapshot;const A:TRuneHeaderAction):TRuneHeaderSnapshot;
begin Result:=H.Clone;Result.Columns[0].FilterActive:=True;Result.Columns[0].FilterSummary:='owner exact';SetLength(Result.Criteria,1);Result.Criteria[0]:=A.Criterion.Clone end;
procedure Baseline(out H:TRuneHeaderSnapshot;out P:TRuneIntegratedFilterProfile);
var I:Integer;
begin
 K:=TRuneTableKey.Signed(1);G:=TRuneTableKey.FromWire('t:distinct-v1');H:=Default(TRuneHeaderSnapshot);P:=Default(TRuneIntegratedFilterProfile);
 H.Stamp.Source:=1;H.Stamp.Columns:=1;H.Stamp.Filters:=1;H.Stamp.Order:=1;H.Stamp.Choices:=1;H.SourceTotal:=2;H.AllowZeroVisible:=True;
 SetLength(H.Columns,2);SetLength(H.VisibleOrder,2);P.Enabled:=True;SetLength(P.Columns,2);
 for I:=0 to 1 do begin
  H.Columns[I].Key:=TRuneTableKey.Signed(I+1);H.VisibleOrder[I]:=H.Columns[I].Key;H.Columns[I].Caption:='Value';H.Columns[I].Visible:=True;H.Columns[I].Eligible:=True;
  H.Columns[I].Capabilities:=[rhcFilter,rhcReadChoices];H.Columns[I].Operators:=[rhoFacetSet];H.Columns[I].ValueKinds:=[rhsNull,rhsText];
  H.Columns[I].MinWidth:=28;H.Columns[I].MaxWidth:=4096;H.Columns[I].EffectiveWidth:=120;H.Columns[I].EntryMode:=rheExplicit;
  P.Columns[I].Column:=H.Columns[I].Key;P.Columns[I].ClearAllowed:=True;P.Columns[I].HasPolicy:=True;
  P.Columns[I].Policy.Editor:=rifeFacet;P.Columns[I].Policy.Operators:=[rhoFacetSet];P.Columns[I].Policy.ValueKinds:=[rhsNull,rhsText];
  P.Columns[I].Policy.EntryMode:=rheExplicit;P.Columns[I].Policy.EmptyPolicy:=rifepReject;
  P.Columns[I].DistinctValues.Present:=True;P.Columns[I].DistinctValues.GroupingId:=G;P.Columns[I].DistinctValues.CatalogRevision:=1;
  P.Columns[I].DistinctValues.CatalogFingerprint:=string(StringOfChar('a',64));P.Columns[I].DistinctValues.MaxRules:=512;
  P.Columns[I].DistinctValues.AllowInclude:=True;P.Columns[I].DistinctValues.AllowExclude:=True;P.Columns[I].DistinctValues.AllowMatchNone:=True
 end;
 H.Validate;P.ValidateFor(H)
end;
function MakeBody(const H:TRuneHeaderSnapshot):TRuneIntegratedBodyValue;
var I:Integer;
begin
 Result:=Default(TRuneIntegratedBodyValue);Result.Data.Selection:=TRuneTableSelection.Clear;Result.Data.Sort:=TRuneTableSort.None;
 SetLength(Result.Data.Columns,Length(H.VisibleOrder));for I:=0 to High(H.VisibleOrder) do
  Result.Data.Columns[I]:=TRuneTableColumn.Make(H.VisibleOrder[I],H.Columns[I].Caption,H.Columns[I].EffectiveWidth);
 SetLength(Result.Data.Rows,Integer(H.SourceTotal));for I:=0 to High(Result.Data.Rows) do Result.Data.Rows[I]:=TRuneTableRow.Make(TRuneTableKey.Signed(I+1),['A','B']);
 Result.ValidateFor(H)
end;
function MakeLarge(const H:TRuneHeaderSnapshot):TRuneHeaderSnapshot;
var I:Integer;
begin
 Result:=H.Clone;SetLength(Result.Columns,RuneHeaderMaxColumns);
 for I:=0 to High(Result.Columns) do begin
  if I>1 then begin Result.Columns[I].Key:=TRuneTableKey.Signed(I+1);Result.Columns[I].MinWidth:=28;Result.Columns[I].MaxWidth:=4096;Result.Columns[I].EffectiveWidth:=120;Result.Columns[I].EntryMode:=rheExplicit end;
  Result.Columns[I].Caption:=string(StringOfChar('x',RuneHeaderMaxText))
 end;Result.Validate
end;
procedure Run;
var H,H2,H3:TRuneHeaderSnapshot;P,P2:TRuneIntegratedFilterProfile;A,B,N,C:TRuneHeaderAction;
 F:TRuneHeaderFacetSelection;X:TRuneIntegratedFilterHeaderProjection;R:TRuneIntegratedReceipt;V:TRuneHeaderScalar;
 Body:TRuneIntegratedBodyValue;J,L: string;I,TU:Integer;
begin
 Baseline(H,P);
 Check((Ord(rhoOwnerRaw)=13) and (Ord(rhoOwnerToken)=14) and (Ord(rhoFacetSet)=15) and (Ord(rifeDate)=7) and (Ord(rifeFacet)=8),'existing operator and editor ordinals unchanged');
 C:=Default(TRuneHeaderAction);C.Kind:=rhaApplyFilter;C.Column:=K;C.Criterion.Column:=K;C.Criterion.OperatorKind:=rhoBlanks;
 L:='{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"blanks","values":[]}}';
 Check((RuneIntegratedB1ActionJson(C)=L) and ActionReadOK(L),'legacy blank action bytes unchanged');
 A:=MakeAction(rhfmExclude,[TRuneHeaderScalar.Null,TRuneHeaderScalar.Text(''),TRuneHeaderScalar.Text('Blue')]);
 Check(SelectionOK(A.Criterion.Facet,[rhsNull,rhsText],512),'flat exclude canonical null empty and text distinct');
 B:=A.Clone;B.Criterion.Facet.Rules[2].Value:=TRuneHeaderScalar.Text('Green');
 Check(not A.Criterion.Matches(B.Criterion) and (A.Criterion.Facet.Rules[2].Value.TextValue='Blue'),'criterion clone detaches facet rules');
 Check(RuneHeaderFacetScalarCompare(TRuneHeaderScalar.Text(string(WideChar($E000))),TRuneHeaderScalar.Text(string(WideChar($D83D))+string(WideChar($DE00))))<0,'canonical raw UTF8 order differs from UTF16 locale');
 Check(RuneHeaderFacetScalarCompare(TRuneHeaderScalar.Signed(-10),TRuneHeaderScalar.Signed(-2))<0,'canonical signed payload lexical order');
 Check(RuneHeaderFacetScalarCompare(TRuneHeaderScalar.Unsigned(10),TRuneHeaderScalar.Unsigned(2))<0,'canonical unsigned payload lexical order');
 Check(RuneHeaderFacetScalarCompare(TRuneHeaderScalar.BooleanValue(False),TRuneHeaderScalar.BooleanValue(True))<0,'canonical boolean payload order');
 Check(RuneHeaderFacetScalarCompare(TRuneHeaderScalar.Decimal('1.0'),TRuneHeaderScalar.Decimal('1.00'))<0,'canonical decimal exact representation preserved');
 B:=MakeAction(rhfmExclude,[TRuneHeaderScalar.Null,TRuneHeaderScalar.Text(''),TRuneHeaderScalar.BooleanValue(False),TRuneHeaderScalar.Signed(-10),TRuneHeaderScalar.Unsigned(High(UInt64)),TRuneHeaderScalar.Decimal('1.0'),TRuneHeaderScalar.Date('2026-12-27')]);
 Check(SelectionOK(B.Criterion.Facet,RuneHeaderFacetKinds,512) and (B.Criterion.Facet.TextUnits=Length(G.Wire)+37),'exact facet variable text counts all canonical payloads');
 F:=A.Criterion.Facet.Clone;F.Rules[1].Value:=TRuneHeaderScalar.Null;Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'duplicate exact selector denied');
 F:=A.Criterion.Facet.Clone;F.Rules[1].Value:=TRuneHeaderScalar.Text('z');Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'reversed selector order denied');
 F:=A.Criterion.Facet.Clone;F.Rules[0].Include:=True;Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'mixed rule sign denied flat mode');
 F:=A.Criterion.Facet.Clone;F.Mode:=rhfmMatchNone;Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'match none with rules denied');
 F:=A.Criterion.Facet.Clone;F.Rules:=nil;Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'empty exclude not clear alias');
 F.Mode:=rhfmInclude;Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'empty include not match none alias');
 F:=A.Criterion.Facet.Clone;Check(not SelectionOK(F,[rhsText],512) and not SelectionOK(F,RuneHeaderFacetKinds,2),'kind and per-policy rule cap strict');
 V:=Default(TRuneHeaderScalar);V.Kind:=rhsText;V.TextValue:=#0;B:=MakeAction(rhfmExclude,[V]);F:=B.Criterion.Facet;
 Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'facet embedded NUL denied');
 F:=A.Criterion.Facet.Clone;SetLength(F.Rules,65);
 for I:=0 to High(F.Rules) do begin F.Rules[I].Include:=False;F.Rules[I].Value:=TRuneHeaderScalar.Text(Copy('000'+IntToStr(I),Length('000'+IntToStr(I))-3,4)+string(StringOfChar('x',RuneHeaderMaxText-4))) end;
 Check(not SelectionOK(F,RuneHeaderFacetKinds,512),'facet per-selection text cap independent of rule count');
 N:=MakeAction(rhfmMatchNone,[]);Check(SelectionOK(N.Criterion.Facet,RuneHeaderFacetKinds,512),'explicit match none zero rules allowed');
 H3:=Committed(H,N);Inc(H3.Stamp.Filters);
 Check(not HeaderWriteOK(H3,P),'exact match-none nonzero initial projection denied');
 Check(not TransitionOK(H,H3,P,P),'exact match-none nonzero refresh denied');
 H3.SourceTotal:=0;L:=RuneIntegratedB1HeaderJson(H3,P);
 Check(HeaderReadOK(L) and not HeaderReadOK(Swap(L,'"source_total":0','"source_total":1')),'exact match-none zero readback only');
 P2:=P.Clone;P2.Columns[0].DistinctValues.AllowMatchNone:=False;H3.SourceTotal:=1;X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H3,P2));
 Check(X.Columns[0].Kind=rifckOpaque,'unsupported historical match-none opaque not inferred zero');
 J:=RuneIntegratedB1ActionJson(A);B:=ReadRuneIntegratedB1Action(J);
 Check(B.Criterion.Matches(A.Criterion) and (RuneIntegratedB1ActionJson(B)=J) and (Pos('"values":[],"selection":',J)>0),'facet action exact four-field criterion roundtrip');
 Check(not ActionReadOK(Swap(J,'"values":[],','')) and not ActionReadOK(Swap(J,'"values":[]','"values":[{"kind":"null"}]')),'facet mandatory empty values strict');
 Check(not ActionReadOK(Swap(J,'"mode":"exclude"','"mode":"unknown"')) and not ActionReadOK(Swap(J,'"kind":"value"','"kind":"date_year"')),'unknown facet mode and grouped selector denied flat');
 Check(not ActionReadOK(Swap(J,'"include":false','"include":null')),'explicit null rule sign denied');
 Check(not ActionReadOK(Swap(J,'"mode":"exclude"','"mode":"exclude","bogus":false')),'facet selection unknown field denied');
 C.Criterion.Facet:=A.Criterion.Facet.Clone;Check(not ActionWriteOK(C),'legacy scalar hidden facet payload denied');
 C:=ClearAction;C.Criterion.Facet:=A.Criterion.Facet.Clone;Check(not ActionWriteOK(C),'clear hidden facet payload denied');
 C:=Default(TRuneHeaderAction);C.Kind:=rhaSetColumnVisible;C.Column:=K;C.Criterion.Facet:=A.Criterion.Facet.Clone;Check(not ActionWriteOK(C),'chooser hidden facet payload denied');
 J:=RuneIntegratedB1HeaderJson(H,P);X:=ReadRuneIntegratedB1Header(J);
 Check(X.Columns[0].FacetAvailable and RuneIntegratedB1HeaderReadbackMatches(J,H,P) and (Pos('"distinct_values":',J)>0),'facet opt-in header exact projection roundtrip');
 Check(not HeaderReadOK(Swap(J,'"catalog_fingerprint":"'+P.Columns[0].DistinctValues.CatalogFingerprint+'"','"catalog_fingerprint":null')),'explicit null fingerprint denied');
 Check(not HeaderReadOK(Swap(J,'"grouping":"flat"','"grouping":"date_tree"')),'unqualified grouping denied');
 Check(not HeaderReadOK(Swap(J,'"max_rules":512','"max_rules":513')),'overbound facet max rules denied');
 P2:=P.Clone;P2.Columns[0].DistinctValues.CatalogFingerprint:=string(StringOfChar('A',64));Check(not ProfileOK(P2,H),'uppercase fingerprint denied');
 P2:=P.Clone;P2.Columns[0].DistinctValues.CatalogRevision:=0;Check(not ProfileOK(P2,H),'zero catalogue revision denied');
 P2:=P.Clone;P2.Columns[0].DistinctValues:=Default(TRuneIntegratedDistinctValues);Check(not ProfileOK(P2,H),'facet editor without metadata denied');
 H2:=H.Clone;P2:=P.Clone;for I:=0 to 1 do begin
  H2.Columns[I].Capabilities:=[rhcFilter];H2.Columns[I].Operators:=[rhoEqual,rhoBlanks];H2.Columns[I].ValueKinds:=[rhsNull,rhsText];
  P2.Columns[I].Policy.Editor:=rifeText;P2.Columns[I].Policy.Operators:=H2.Columns[I].Operators;P2.Columns[I].Policy.ValueKinds:=H2.Columns[I].ValueKinds;P2.Columns[I].Policy.EmptyPolicy:=rifepLiteral;
  P2.Columns[I].DistinctValues:=Default(TRuneIntegratedDistinctValues) end;
 L:=RuneIntegratedB1HeaderJson(H2,P2);X:=ReadRuneIntegratedB1Header(L);Check((Pos('distinct_values',L)=0) and not X.Columns[0].FacetAvailable and RuneIntegratedB1HeaderReadbackMatches(L,H2,P2),'legacy scalar profile no facet metadata or authority');
 P2.Columns[0].DistinctValues:=P.Columns[0].DistinctValues;Check(not ProfileOK(P2,H2),'legacy editor cannot opt in facet metadata');
 P2:=P.Clone;P2.Columns[0].DatePicker.Present:=True;Check(not ProfileOK(P2,H),'facet and date picker mutually exclusive');
 P2:=P.Clone;P2.Columns[0].Policy.ValueKinds:=[rhsText,rhsSigned];Check(not ProfileOK(P2,H),'facet two non-null kinds denied');
 P2:=P.Clone;P2.Columns[0].DistinctValues.AllowInclude:=False;P2.Columns[0].DistinctValues.AllowExclude:=False;P2.Columns[0].DistinctValues.AllowMatchNone:=False;Check(not ProfileOK(P2,H),'no facet mode permission denied');
 H2:=H.Clone;H2.Columns[0].ChoiceImmediate:=True;Check(not ProfileOK(P,H2),'old immediate choice writer not facet permission');
 Check(not TryRuneIntegratedFilterText(H,P,K,rhoFacetSet,'Blue',B),'facet text input route denied');
 Check(Allowed(H,P,A) and Allowed(H,P,N) and not Allowed(H,P,ClearAction),'absent permits exclude or none not clear');
 B:=MakeAction(rhfmInclude,[TRuneHeaderScalar.Text('Blue')]);Check(not Allowed(H,P,B),'absent to include mode inversion denied');
 H2:=Committed(H,A);Check(Allowed(H2,P,A) and not Allowed(H2,P,B) and Allowed(H2,P,ClearAction),'existing exclude mode stable with explicit clear');
 H3:=Committed(H,N);H3.SourceTotal:=0;Check(Allowed(H3,P,B) and not Allowed(H3,P,A),'match none to include only');
 H3:=Committed(H,B);Check(not Allowed(H3,P,A) and Allowed(H3,P,N),'include cannot flip mode but explicit none authorized');
 P2:=P.Clone;P2.Columns[0].DistinctValues.GroupingId:=TRuneTableKey.FromWire('t:changed');X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H2,P2));
 Check((X.Columns[0].Kind=rifckOpaque) and not X.Columns[0].FacetAvailable and Allowed(H2,P2,ClearAction),'old grouping mismatch authoritative opaque clear only');
 P2:=P.Clone;P2.Columns[0].DistinctValues.AllowExclude:=False;X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H2,P2));
 Check((X.Columns[0].Kind=rifckOpaque) and not Allowed(H2,P2,A),'old exact mode no longer supported remains opaque');
 P2:=P.Clone;P2.Columns[0].DistinctValues.MaxRules:=2;X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H2,P2));
 Check(X.Columns[0].Kind=rifckOpaque,'old exact rule count beyond lowered cap remains opaque');
 H3:=H2.Clone;H3.Columns[0].ValueKinds:=[rhsSigned];P2:=P.Clone;P2.Columns[0].Policy.ValueKinds:=[rhsSigned];X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(H3,P2));
 Check((X.Columns[0].Kind=rifckOpaque) and H3.Criteria[0].Matches(A.Criterion),'historical stored criterion survives current scalar policy change');
 H2:=H.Clone;P2:=P.Clone;P2.Columns[1].DistinctValues.CatalogFingerprint:=string(StringOfChar('b',64));Inc(P2.Columns[1].DistinctValues.CatalogRevision);
 Check(not TransitionOK(H,H2,P,P2),'changed catalogue requires choices epoch advance');
 Inc(H2.Stamp.Choices);Check(TransitionOK(H,H2,P,P2),'choices-only catalogue transition no filter or columns epoch');
 P2.Columns[1].DistinctValues.CatalogRevision:=1;Check(not TransitionOK(H,H2,P,P2),'same revision changed fingerprint even newer choices denied');
 P2:=P.Clone;P2.Columns[1].DistinctValues.CatalogRevision:=2;H3:=H2.Clone;Inc(H3.Stamp.Choices);Check(TransitionOK(H,H2,P,P2) and not TransitionOK(H2,H3,P2,P),'revision advance same fingerprint allowed per-column regression denied despite newer global choices');
 H2:=H.Clone;P2:=P.Clone;P2.Columns[0].DistinctValues.GroupingId:=TRuneTableKey.FromWire('t:changed');Inc(H2.Stamp.Columns);
 Check(not TransitionOK(H,H2,P,P2),'grouping change requires both columns and choices');Inc(H2.Stamp.Choices);Check(TransitionOK(H,H2,P,P2),'grouping change exact dual facet successor');
 H2:=Committed(H,N);Inc(H2.Stamp.Filters);H2.SourceTotal:=0;Body:=MakeBody(H2);P2:=P.Clone;Inc(P2.Columns[1].DistinctValues.CatalogRevision);P2.Columns[1].DistinctValues.CatalogFingerprint:=string(StringOfChar('b',64));Inc(H2.Stamp.Choices);
 Check(CommitOK(N,H,H2,P,P2,Body),'match none exact target commit zero body and unrelated choices successor');
 Check(UnchangedOK(N,H2,P2,Body),'same exact committed match none unchanged content');
 H3:=H2.Clone;H3.Stamp.Choices:=H.Stamp.Choices;Check(not CommitOK(N,H,H3,P,P2,Body),'filter commit cannot omit derived choices successor');
 H3:=H2.Clone;H3.SourceTotal:=1;Check(not CommitOK(N,H,H3,P,P2,MakeBody(H3)),'match none cannot commit positive logical result');
 H3:=H.Clone;Inc(H3.Stamp.Choices);Check(not CommitOK(N,H,H3,P,P2,MakeBody(H3)),'choice-only refresh cannot prove filter commit');
 R:=Default(TRuneIntegratedReceipt);R.Serial:=1;R.Scope.Root:='neutral';R.Scope.Lease:=1;R.Scope.Attachment:=1;R.Scope.DocumentGeneration:=1;R.Scope.OwnerIncarnation:=1;R.Expected.Header:=H.Stamp;R.Expected.Body.Version.Generation:=1;R.Expected.Body.Version.Revision:=1;R.Expected.Body.SourceEpoch:=1;R.Expected.Body.DataEpoch:=1;R.Action:=A;
 Check(not R.Valid,'facet receipt held pending explicit native witness transport');
 Check(not ReceiptReadOK('{"serial":1,"scope":'+R.Scope.ToJson+',"expected":'+R.Expected.ToJson+',"action":'+RuneIntegratedB1ActionJson(A)+'}'),'legacy four-field facet receipt cannot confer authority');
 H2:=MakeLarge(H);Check(not HeaderWriteOK(H2,P),'facet metadata over projected text budget denied before writer');
 TU:=Length(G.Wire)+64;H2.Columns[0].Caption:=Copy(H2.Columns[0].Caption,1,RuneHeaderMaxText-2*TU);J:=RuneIntegratedB1HeaderJson(H2,P);
 Check(RuneIntegratedB1HeaderReadbackMatches(J,H2,P),'exact projected facet metadata text budget writer reader agree');
 H3:=H.Clone;SetLength(H3.Columns,9);SetLength(H3.Criteria,9);F:=Default(TRuneHeaderFacetSelection);F.Present:=True;F.Mode:=rhfmInclude;F.GroupingId:=G;SetLength(F.Rules,RuneHeaderMaxFacetRules);
 // Four ASCII digits sort lexically and represent distinct exact text values.
 for I:=0 to High(F.Rules) do begin F.Rules[I].Include:=True;F.Rules[I].Value:=TRuneHeaderScalar.Text(Copy('000'+IntToStr(I),Length('000'+IntToStr(I))-3,4)) end;
 for I:=0 to High(H3.Columns) do begin if I>1 then begin H3.Columns[I]:=H.Columns[0];H3.Columns[I].Key:=TRuneTableKey.Signed(I+1);H3.Columns[I].Visible:=False end;
  H3.Columns[I].FilterActive:=True;H3.Columns[I].FilterSummary:='owner exact';H3.Criteria[I].Column:=H3.Columns[I].Key;H3.Criteria[I].OperatorKind:=rhoFacetSet;H3.Criteria[I].Facet:=F.Clone end;
 Check(not StateOK(H3),'aggregate rules across columns bounded before header publication');
end;
begin
 try Run;Writeln('PASS integrated flat facet foundation checks=',Count)
 except on E:Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
