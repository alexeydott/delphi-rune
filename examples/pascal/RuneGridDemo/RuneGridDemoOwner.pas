// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneGridDemoOwner;

{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, RuneTableModel, RuneTableHeaderModel, RuneTableHeaderController,
  RuneIntegratedHeaderModel, RuneIntegratedGridController;

const
  GridDemoTableId='Inventory';
  CATALOGUE_COUNT=10;
  VISIBLE_COUNT=7;
  ROW_COUNT=37;

type
  /// A deterministic in-memory owner. Only the typed controller calls Apply.
  TGridDemoOwner=class(TRuneIntegratedGridProvider)
  private
    FState:TRuneHeaderSnapshot;
    FApplyCalls,FCommits,FRejects,FUnchanged,FFilterCommits,FWidthCommits,FExternalWidthChanges:Integer;
    FLastAction:string;
    FSelection:TRuneIntegratedBodySelection;FCopySource:TRuneIntegratedCopySource;
    FPolicyEpoch,FSelectionEpoch,FPressClock:UInt64;FBodyCalls,FCopyCalls:Integer;
    FLastAttempt,FLastPageToken:TRuneIntegratedPagedToken;
    FNextCursor:string;FNextOffset:Integer;
    function BuildBodyPolicy(const Body:TRuneIntegratedBodyValue):TRuneIntegratedBodyActionProfile;
  public
    constructor Create(AOwner:TComponent);override;
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
    function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
    function ReadInlineFilterProfile(const State:TRuneHeaderSnapshot;out Profile:TRuneIntegratedFilterProfile):Boolean;override;
    function ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;override;
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
    function ReadBodyActionProfile(const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;out Profile:TRuneIntegratedBodyActionProfile):Boolean;override;
    function CanApplyBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;override;
    function SettleAndDisarmBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;override;
    procedure ApplyBody(const Action:TRuneIntegratedBodyAction;const BeforeState:TRuneHeaderSnapshot;const BeforeBody:TRuneIntegratedBodyValue;const BeforeProfile:TRuneIntegratedBodyActionProfile;out Reply:TRuneIntegratedBodyReply);override;
    function SetExternalColumnWidth(const Column:TRuneTableKey;WidthDIP:Single):Boolean;
    property WidthCommits:Integer read FWidthCommits;
    property ExternalWidthChanges:Integer read FExternalWidthChanges;
    property BodyCalls:Integer read FBodyCalls;
    property CopyCalls:Integer read FCopyCalls;
    property ApplyCalls:Integer read FApplyCalls;
    property Commits:Integer read FCommits;
    property Rejects:Integer read FRejects;
    property Unchanged:Integer read FUnchanged;
    property FilterCommits:Integer read FFilterCommits;
    property LastAction:string read FLastAction;
  end;

function DemoColumnKey(I:Integer):TRuneTableKey;
function RunGridDemoOwnerSelfTest:Integer;

implementation

uses System.SysUtils, Vcl.Clipbrd, RuneHostController, RuneErrors, RuneTableCellPresentation;

procedure Fail(const S:string);
begin raise Exception.Create(S) end;

procedure Require(Value:Boolean;const Why:string);
begin if not Value then Fail(Why) end;

function DemoColumnKey(I:Integer):TRuneTableKey;
begin
  if I=0 then Exit(TRuneTableKey.Signed(11));
  if I=1 then Exit(TRuneTableKey.Unsigned(11));
  Result:=TRuneTableKey.Text('demo-field-'+IntToStr(I))
end;

function CaptionAt(I:Integer):string;
const Labels:array[0..9]of string=(
  'ID','Item','Category','Description',
  'Quantity','Start date','Status','Owner','Location','Grouped date');
begin
  if I<=High(Labels) then Exit(Labels[I]);
  Result:='Additional field '+IntToStr(I+1)
end;

// Typed immutable synthetic domain; captions are never used to recover keys.
function GroupedDate(R:Integer):TRuneHeaderPagedFacetSelector;
begin
  case R mod 7 of
    0:Result:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Null);
    1:Result:=TRuneHeaderPagedFacetSelector.FromDay(2023,12,31);
    2:Result:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,28);
    3:Result:=TRuneHeaderPagedFacetSelector.FromDay(2024,2,29);
    4:Result:=TRuneHeaderPagedFacetSelector.FromDay(2024,3,1);
    5:Result:=TRuneHeaderPagedFacetSelector.FromDay(2024,3,31)
  else Result:=TRuneHeaderPagedFacetSelector.FromDay(2025,1,1)
  end
end;

function GroupedKey(const S:TRuneHeaderPagedFacetSelector):TRuneTableKey;
begin
  S.Validate(rhpgCivilDateYmdFinite);
  Result:=TRuneTableKey.Text('date:'+IntToStr(Ord(S.Kind))+':'+IntToStr(S.Year)+':'+IntToStr(S.Month)+':'+IntToStr(S.Day))
end;

function GroupedCaption(const S:TRuneHeaderPagedFacetSelector):string;
begin
  case S.Kind of
    rhpsValue:Result:='(Blank)';
    rhpsYear:Result:=Format('%.4d',[S.Year]);
    rhpsMonth:Result:=Format('%.4d-%.2d',[S.Year,S.Month]);
    rhpsDay:Result:=Format('%.4d-%.2d-%.2d',[S.Year,S.Month,S.Day])
  else begin Fail('invalid grouped date selector');Result:='' end
  end
end;

function DisplayValue(R,C:Integer):string;
begin
  case C of
    0:Result:=Format('%.3d',[R+1]);
    1:Result:='Item '+Format('%.3d',[R+1]);
    2:Result:=Format('Group %d',[R mod 4+1]);
    3:Result:='Example inventory record '+Format('%.3d',[R+1]);
    4:Result:=IntToStr((R+1)*3);
    5:Result:=Format('2026-12-%.2d',[R mod 28+1]);
    6:if R mod 3=0 then Result:='Closed' else Result:='Open';
    7:Result:='Team '+IntToStr(R mod 3+1);
    8:Result:='Site '+IntToStr(R mod 5+1);
    9:Result:=GroupedCaption(GroupedDate(R));
  else Result:=''
  end
end;

function OwnerPresetKey:TRuneTableKey;
begin Result:=TRuneTableKey.Text('default-columns') end;

procedure RebuildVisibleOrder(var H:TRuneHeaderSnapshot);
var I,N:Integer;
begin
  SetLength(H.VisibleOrder,Length(H.Columns));N:=0;
  for I:=0 to High(H.Columns) do if H.Columns[I].Visible then begin
    H.VisibleOrder[N]:=H.Columns[I].Key;Inc(N)
  end;
  SetLength(H.VisibleOrder,N)
end;

function PixelWidthBits(Value:Single):Cardinal;
begin Move(Value,Result,SizeOf(Result))end;

function ExactSyntheticPixelWidth(const C:TRuneHeaderColumn;WidthDIP:Single):Boolean;
var Pixels:Integer;Canonical:Single;
begin
 Result:=True;
 if C.PixelPPI<>0 then begin
  Pixels:=RuneIntegratedColumnWidthPixels(C,WidthDIP);
  Canonical:=Single(Double(Pixels)*96.0/Double(C.PixelPPI));
  Result:=PixelWidthBits(Canonical)=PixelWidthBits(WidthDIP)
 end
end;

function MakeHeader:TRuneHeaderSnapshot;
var I:Integer;
begin
  Result:=Default(TRuneHeaderSnapshot);
  Result.Stamp.Source:=1;Result.Stamp.Columns:=1;Result.Stamp.Filters:=1;Result.Stamp.Order:=1;Result.Stamp.Choices:=1;
  Result.SourceTotal:=ROW_COUNT;Result.AllowZeroVisible:=True;Result.AllowMultiSort:=False;
  Result.OpaqueOwnerSummary:='37 of 37 rows | no active filters';
  SetLength(Result.Columns,CATALOGUE_COUNT);
  for I:=0 to High(Result.Columns) do begin
    Result.Columns[I].Key:=DemoColumnKey(I);Result.Columns[I].Caption:=CaptionAt(I);
    Result.Columns[I].Visible:=I<VISIBLE_COUNT;Result.Columns[I].Eligible:=True;
    Result.Columns[I].Capabilities:=[rhcVisibility,rhcSort,rhcResize];
    // Synthetic first two owner stores represent integer physical pixels at a
    // declared fixed 144 PPI, independent of actual renderer/monitor scaling.
    // Other columns deliberately retain legacy continuous DIP.
    if I<2 then Result.Columns[I].PixelPPI:=144;
    Result.Columns[I].MinWidth:=28;Result.Columns[I].MaxWidth:=4096;
    Result.Columns[I].EffectiveWidth:=100+(I mod 3)*12;
    if I=3 then Result.Columns[I].EffectiveWidth:=218;
    if I=5 then Result.Columns[I].EffectiveWidth:=150;
    if I=0 then Result.Columns[I].EffectiveWidth:=80;
    Result.Columns[I].EntryMode:=rheExplicit;
    // Delayed text, complete paged distinct category, explicit number and civil date.
    case I of
      1:begin
        Include(Result.Columns[I].Capabilities,rhcFilter);
        Result.Columns[I].Operators:=[rhoEqual,rhoContains];Result.Columns[I].ValueKinds:=[rhsText];
        Result.Columns[I].EntryMode:=rheOwnerDelayed;Result.Columns[I].DelayMs:=250
      end;
      2:begin
        Result.Columns[I].Capabilities:=Result.Columns[I].Capabilities+[rhcFilter,rhcReadChoices];
        Result.Columns[I].Operators:=[rhoFacetSet];Result.Columns[I].ValueKinds:=[rhsText];
        Result.Columns[I].EntryMode:=rheExplicit
      end;
      5:begin
        Include(Result.Columns[I].Capabilities,rhcFilter);
        Result.Columns[I].Operators:=[rhoEqual,rhoGreaterEqual];Result.Columns[I].ValueKinds:=[rhsDate]
      end;
      9:begin
        Result.Columns[I].Capabilities:=Result.Columns[I].Capabilities+[rhcFilter,rhcReadChoices];
        Result.Columns[I].Operators:=[rhoFacetSet];Result.Columns[I].ValueKinds:=[rhsNull,rhsDate];
        Result.Columns[I].EntryMode:=rheExplicit
      end;
      4:begin
        Include(Result.Columns[I].Capabilities,rhcFilter);
        Result.Columns[I].Operators:=[rhoEqual,rhoGreaterEqual];Result.Columns[I].ValueKinds:=[rhsSigned];
        Result.Columns[I].EntryMode:=rheExplicit
      end
    end
  end;
  SetLength(Result.Presets,1);Result.Presets[0].Key:=OwnerPresetKey;
  Result.Presets[0].Caption:='Default';Result.Presets[0].Enabled:=True;
  RebuildVisibleOrder(Result);Result.Validate
end;

function CategoryPolicy:TRuneIntegratedPagedValues;
begin
  Result:=Default(TRuneIntegratedPagedValues);Result.Present:=True;
  Result.Grouping:=rhpgPagedFlat;
  Result.GroupingId:=TRuneTableKey.Text('inventory-category-v1');
  Result.CatalogRevision:=1;
  // SHA-256 of the four ordered synthetic UTF-8 labels, LF-terminated.
  Result.CatalogFingerprint:='d932fb88b05cbc3d2d1c61808022eaaf07c91732c9a14f0daa72372e7e55ed25';
  Result.ValueKinds:=[rhsText];Result.MaxRules:=4;
  Result.AllowInclude:=True;Result.AllowExclude:=True;Result.AllowMatchNone:=True;Result.Validate
end;

function GroupedDatePolicy:TRuneIntegratedPagedValues;
var I:Integer;
begin
  Result:=Default(TRuneIntegratedPagedValues);Result.Present:=True;
  Result.Grouping:=rhpgCivilDateYmdFinite;Result.GroupingId:=TRuneTableKey.Text('inventory-grouped-date-v1');
  Result.CatalogRevision:=1;
  // SHA-256 of the immutable ordered synthetic domain (typed null + ISO dates, LF terminated).
  Result.CatalogFingerprint:='032c2112e89a8168c0bda075593128bafdc5c92bba78bb4827a6619a7c30668d';
  Result.ValueKinds:=[rhsNull,rhsDate];Result.MaxRules:=7;
  Result.AllowInclude:=True;Result.AllowMatchNone:=True;Result.HasFiniteUniverse:=True;
  SetLength(Result.FiniteUniverse,7);
  for I:=0 to High(Result.FiniteUniverse)do Result.FiniteUniverse[I]:=GroupedDate(I);
  Result.Validate
end;

function MakeProfile(const H:TRuneHeaderSnapshot):TRuneIntegratedFilterProfile;
const FilterColumns:array[0..4] of Integer=(1,2,4,5,9);
var I,K:Integer;
begin
  Result:=Default(TRuneIntegratedFilterProfile);Result.Enabled:=True;SetLength(Result.Columns,Length(FilterColumns));
  for I:=0 to High(FilterColumns) do begin
    K:=FilterColumns[I];Result.Columns[I].Column:=H.Columns[K].Key;
    Result.Columns[I].HasPolicy:=True;Result.Columns[I].ClearAllowed:=True;
    case K of
      2:begin
        Result.Columns[I].Policy.Editor:=rifeFacet;
        Result.Columns[I].PagedValues:=CategoryPolicy
      end;
      9:begin
        Result.Columns[I].Policy.Editor:=rifeFacet;
        Result.Columns[I].PagedValues:=GroupedDatePolicy
      end;
      4:Result.Columns[I].Policy.Editor:=rifeSigned;
      5:begin
        Result.Columns[I].Policy.Editor:=rifeDate;
        Result.Columns[I].DatePicker.Present:=True;
        Result.Columns[I].DatePicker.ShowToday:=True;
        Result.Columns[I].DatePicker.LocaleTag:='en-US';
        Result.Columns[I].DatePicker.MinISO:='2026-12-01';
        Result.Columns[I].DatePicker.MaxISO:='2026-12-31';
        Result.Columns[I].DatePicker.TodayISO:='2026-12-15'
      end
    else Result.Columns[I].Policy.Editor:=rifeText
    end;
    Result.Columns[I].Policy.Operators:=H.Columns[K].Operators;
    Result.Columns[I].Policy.ValueKinds:=H.Columns[K].ValueKinds;
    Result.Columns[I].Policy.EntryMode:=H.Columns[K].EntryMode;
    Result.Columns[I].Policy.DelayMs:=H.Columns[K].DelayMs;
    if K in [2,9] then Result.Columns[I].Policy.EmptyPolicy:=rifepReject else Result.Columns[I].Policy.EmptyPolicy:=rifepClear
  end;
  Result.ValidateFor(H)
end;

function CriterionIndex(const H:TRuneHeaderSnapshot;const K:TRuneTableKey):Integer;
var I:Integer;
begin
  for I:=0 to High(H.Criteria) do if H.Criteria[I].Column.Matches(K) then Exit(I);
  Result:=-1
end;

function CriterionLabel(const C:TRuneHeaderCriterion):string;
var V:TRuneHeaderScalar;
begin
  if C.PagedFacet.Present then begin
    case C.PagedFacet.Mode of
      rhfmInclude:Result:='Included typed values';
      rhfmExclude:Result:='Excluded typed values';
      rhfmMatchNone:Result:='Matches no rows'
    else Result:='Typed selection'
    end;
    Exit
  end;
  Require(Length(C.Values)=1,'exact criterion arity');V:=C.Values[0];
  case C.OperatorKind of
    rhoEqual:Result:='= ';
    rhoContains:Result:='contains ';
    rhoGreaterEqual:Result:='>= ';
  else Fail('unsupported demo operator')
  end;
  case V.Kind of
    rhsText,rhsDate:Result:=Result+V.TextValue;
    rhsSigned:Result:=Result+IntToStr(V.SignedValue)
  else Fail('unsupported demo scalar')
  end
end;

function RowMatches(const H:TRuneHeaderSnapshot;R:Integer):Boolean;
var C:TRuneHeaderCriterion;K:Integer;V:TRuneHeaderScalar;Text:string;Quantity:Int64;
begin
  for C in H.Criteria do begin
    K:=H.ColumnIndex(C.Column);Require(K in [1,2,4,5,9],'criterion subset');
    if K=2 then begin
      Require(C.PagedFacet.Present,'typed category selection');
      if not C.PagedFacet.Selected(TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Text(DisplayValue(R,K))))then Exit(False);
      Continue
    end;
    if K=9 then begin
      Require(C.PagedFacet.Present,'typed grouped date selection');
      if not C.PagedFacet.Selected(GroupedDate(R))then Exit(False);
      Continue
    end;
    Require(Length(C.Values)=1,'typed scalar criterion');V:=C.Values[0];
    if K=4 then begin
      Require(V.Kind=rhsSigned,'typed quantity');Quantity:=(R+1)*3;
      case C.OperatorKind of
        rhoEqual:begin if Quantity<>V.SignedValue then Exit(False) end;
        rhoGreaterEqual:begin if Quantity<V.SignedValue then Exit(False) end;
      else Fail('unsupported quantity op')
      end
    end else if K=5 then begin
      Require(V.Kind=rhsDate,'typed Gregorian date');Text:=DisplayValue(R,K);
      case C.OperatorKind of
        rhoEqual:begin if Text<>V.TextValue then Exit(False) end;
        rhoGreaterEqual:begin if Text<V.TextValue then Exit(False) end
      else Fail('unsupported date operator')
      end
    end else begin
      Require(V.Kind=rhsText,'typed text');Text:=DisplayValue(R,K);
      case C.OperatorKind of
        rhoEqual:begin if Text<>V.TextValue then Exit(False) end;
        rhoContains:begin if Pos(V.TextValue,Text)=0 then Exit(False) end;
      else Fail('unsupported text op')
      end
    end
  end;
  Result:=True
end;

function MatchedRowCount(const H:TRuneHeaderSnapshot):Integer;
var I:Integer;
begin Result:=0;for I:=0 to ROW_COUNT-1 do if RowMatches(H,I) then Inc(Result) end;

procedure RefreshFilterReadback(var H:TRuneHeaderSnapshot);
var I,K:Integer;S:string;
begin
  H.SourceTotal:=MatchedRowCount(H);S:='';
  for I:=0 to High(H.Columns) do begin
    K:=CriterionIndex(H,H.Columns[I].Key);
    H.Columns[I].FilterActive:=K>=0;H.Columns[I].FilterSummary:='';
    if K>=0 then begin
      H.Columns[I].FilterSummary:=CriterionLabel(H.Criteria[K]);
      if S<>'' then S:=S+' AND ';
      S:=S+H.Columns[I].Caption+' '+H.Columns[I].FilterSummary
    end
  end;
  if S='' then S:='no active filters';
  H.OpaqueOwnerSummary:=Format('%d of %d rows | %s',[H.SourceTotal,ROW_COUNT,S])
end;

procedure ChangeFilter(var H:TRuneHeaderSnapshot;const A:TRuneHeaderAction);
var I,K,N:Integer;
begin
  K:=CriterionIndex(H,A.Column);N:=Length(H.Criteria);
  if A.Kind=rhaApplyFilter then begin
    if K<0 then begin K:=N;SetLength(H.Criteria,N+1) end;
    H.Criteria[K]:=A.Criterion.Clone
  end else begin
    Require((A.Kind=rhaClearFilter) and (K>=0),'active clear only');
    for I:=K to N-2 do H.Criteria[I]:=H.Criteria[I+1];
    SetLength(H.Criteria,N-1)
  end;
  RefreshFilterReadback(H)
end;

function CompareSampleRows(A,B,C:Integer;Descending:Boolean):Integer;
begin
  if C in [0,4] then Result:=A-B
  else Result:=CompareStr(DisplayValue(A,C),DisplayValue(B,C));
  if Result<>0 then begin
    if Descending then Result:=-Result
  end else Result:=A-B // stable total order for equal displayed values
end;

function MakeBody(const H:TRuneHeaderSnapshot):TRuneIntegratedBodyValue;
var I,J,K,C,N,T,R:Integer;RowOrder:array[0..ROW_COUNT-1]of Integer;
begin
  Result:=Default(TRuneIntegratedBodyValue);
  Result.Data.Selection:=TRuneTableSelection.Clear;
  Result.Data.Sort:=TRuneTableSort.None;
  Result.Presentation:=TRuneTableCellPresentation.None;
  C:=Length(H.VisibleOrder);
  SetLength(Result.Data.Columns,C);
  for I:=0 to C-1 do begin
    K:=H.ColumnIndex(H.VisibleOrder[I]);Require(K>=0,'unknown visible key');
    Result.Data.Columns[I]:=TRuneTableColumn.Make(H.Columns[K].Key,H.Columns[K].Caption,H.Columns[K].EffectiveWidth,False)
  end;
  // A logical source with all columns hidden is a genuine empty wire body.
  if C=0 then begin Result.ValidateFor(H);Exit end;
  N:=0;
  for I:=0 to ROW_COUNT-1 do begin
    R:=(I*11) mod ROW_COUNT;
    if RowMatches(H,R) then begin RowOrder[N]:=R;Inc(N) end
  end;
  Require(N=Integer(H.SourceTotal),'exact filtered body row count');
  if Length(H.Sort)>0 then begin
    K:=H.ColumnIndex(H.Sort[0].Column);Require(K>=0,'unknown source sort');
    for I:=1 to N-1 do begin
      T:=RowOrder[I];J:=I-1;
      while (J>=0) and (CompareSampleRows(RowOrder[J],T,K,H.Sort[0].Descending)>0) do begin
        RowOrder[J+1]:=RowOrder[J];Dec(J)
      end;
      RowOrder[J+1]:=T
    end;
    if Result.Data.ColumnIndex(H.Sort[0].Column)>=0 then
      Result.Data.Sort:=TRuneTableSort.ByColumn(H.Sort[0].Column,H.Sort[0].Descending)
  end;
  SetLength(Result.Data.Rows,N);
  for I:=0 to N-1 do begin
    Result.Data.Rows[I].Key:=TRuneTableKey.Signed(RowOrder[I]+1);
    SetLength(Result.Data.Rows[I].Cells,C);
    for J:=0 to C-1 do begin
      K:=H.ColumnIndex(H.VisibleOrder[J]);
      Result.Data.Rows[I].Cells[J]:=DisplayValue(RowOrder[I],K)
    end
  end;
  Result.ValidateFor(H)
end;

function SameSort(const A,B:TRuneHeaderSortTerms):Boolean;
var I:Integer;
begin
  Result:=Length(A)=Length(B);
  if Result then for I:=0 to High(A) do
    if not A[I].Column.Matches(B[I].Column) or (A[I].Descending<>B[I].Descending) then Exit(False)
end;

constructor TGridDemoOwner.Create(AOwner:TComponent);
begin inherited;FState:=MakeHeader;FPolicyEpoch:=1;FSelectionEpoch:=1 end;

function TGridDemoOwner.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=FState.Stamp.Matches(Expected) end;

function TGridDemoOwner.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=FState.Clone;Result:=True end;

function TGridDemoOwner.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Body:=Default(TRuneIntegratedBodyValue);Result:=Current(Expected);if Result then Body:=MakeBody(FState) end;

function TGridDemoOwner.ReadInlineFilterProfile(const State:TRuneHeaderSnapshot;out Profile:TRuneIntegratedFilterProfile):Boolean;
begin
  Profile:=Default(TRuneIntegratedFilterProfile);Result:=FState.SameState(State);
  if Result then Profile:=MakeProfile(State)
end;

function TGridDemoOwner.ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
  const ParentBody:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;
var Actual:TRuneIntegratedBodyValue;Nodes:TRuneIntegratedPagedNodes;Node:TRuneIntegratedPagedNode;
  Policy:TRuneIntegratedPagedValues;Candidates:TRuneHeaderPagedFacetSelectors;
  I,N,Offset,Count:Integer;Caption:string;Finite:Boolean;
begin
  Result:=False;Page:=Default(TRuneIntegratedPagedPage);
  Finite:=Token.Catalogue.Column.Matches(DemoColumnKey(9));
  if Finite then Policy:=GroupedDatePolicy else Policy:=CategoryPolicy;
  if RuneHostCallbackActive or not Token.Valid or not Token.Catalogue.MatchesProfile(Policy)or
    (not Finite and (not Token.Catalogue.Column.Matches(DemoColumnKey(2))or Token.Query.HasParent))or
    (Token.Catalogue.Scope.Root<>GridDemoTableId)or not Token.Catalogue.Pair.Header.Matches(FState.Stamp)or
    not Parent.SameState(FState)or not ReadBody(FState.Stamp,Actual)or not Actual.SameContent(ParentBody)then Exit;
  if FLastAttempt.Valid then begin
    if not Token.Catalogue.Scope.Matches(FLastAttempt.Catalogue.Scope)or
      (Token.Catalogue.Session<FLastAttempt.Catalogue.Session)or
      ((Token.Catalogue.Session=FLastAttempt.Catalogue.Session)and
       (not Token.Catalogue.Matches(FLastAttempt.Catalogue)or(Token.Nonce<=FLastAttempt.Nonce)))then Exit
  end;
  FLastAttempt:=Token;Nodes:=nil;
  // Complete immutable owner domain, independent of the currently filtered rows.
  // Row counts intentionally omitted rather than pretending page counts are totals.
  if Finite then begin
    Candidates:=Policy.FiniteChildren(Token.Query.HasParent,Token.Query.Parent);
    if Token.Query.HasParent and(Length(Candidates)=0)then Exit;
    for I:=0 to High(Candidates)do begin
      Caption:=GroupedCaption(Candidates[I]);
      if (Token.Query.Search<>'')and(Pos(UpperCase(Token.Query.Search),UpperCase(Caption))=0)then Continue;
      Node:=Default(TRuneIntegratedPagedNode);Node.Key:=GroupedKey(Candidates[I]);
      Node.Selector:=Candidates[I];Node.Caption:=Caption;Node.Enabled:=True;
      Node.WholeSubtree:=Node.Selector.Branch;
      N:=Length(Nodes);SetLength(Nodes,N+1);Nodes[N]:=Node
    end
  end else for I:=1 to 4 do begin
    Caption:='Group '+IntToStr(I);
    if (Token.Query.Search<>'')and(Pos(UpperCase(Token.Query.Search),UpperCase(Caption))=0)then Continue;
    Node:=Default(TRuneIntegratedPagedNode);Node.Key:=TRuneTableKey.Text('category:'+IntToStr(I));
    Node.Selector:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Text(Caption));
    Node.Caption:=Caption;Node.Enabled:=True;
    N:=Length(Nodes);SetLength(Nodes,N+1);Nodes[N]:=Node
  end;
  Offset:=0;
  if Token.HasCursor then begin
    if (FNextCursor='')or(Token.Cursor<>FNextCursor)or not FLastPageToken.Valid or
      not FLastPageToken.Catalogue.Matches(Token.Catalogue)or not FLastPageToken.Query.Matches(Token.Query)then Exit;
    Offset:=FNextOffset
  end;
  if (Offset<0)or(Offset>Length(Nodes))or(Token.HasCursor and(Offset=Length(Nodes)))then Exit;
  Count:=Length(Nodes)-Offset;if Count>2 then Count:=2;if Count>Token.Limit then Count:=Token.Limit;
  SetLength(Page.Nodes,Count);for I:=0 to Count-1 do Page.Nodes[I]:=Nodes[Offset+I];
  Page.HasTotal:=True;Page.Total:=Length(Nodes);Page.Complete:=Offset+Count=Length(Nodes);Page.HasNext:=not Page.Complete;
  if Page.HasNext then Page.NextCursor:='demo-page:'+UIntToStr(Token.Catalogue.Session)+':'+UIntToStr(Token.Nonce);
  Page.ValidateFor(Token,Policy.ValueKinds);
  if Token.HasCursor then Page.ValidateContinuation(Token,Offset,True,Length(Nodes))
  else Page.ValidateContinuation(Token,0,False,0);
  FNextCursor:=Page.NextCursor;FNextOffset:=Offset+Count;FLastPageToken:=Token;Result:=True
end;

function CategoryRulesKnown(const S:TRuneHeaderPagedFacetSelection):Boolean;
var Rule:TRuneHeaderPagedFacetRule;I:Integer;Known:Boolean;
begin
  Result:=False;
  for Rule in S.Rules do begin
    Known:=False;
    for I:=1 to 4 do if Rule.Selector.Matches(TRuneHeaderPagedFacetSelector.FromValue(
      TRuneHeaderScalar.Text('Group '+IntToStr(I)))) then begin Known:=True;Break end;
    if not Known then Exit
  end;
  Result:=True
end;
function TGridDemoOwner.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
var FinitePolicy:TRuneIntegratedPagedValues;
begin
  Result:=False;if not FState.SameState(State) then Exit;
  try
    if Action.Kind in [rhaApplyFilter,rhaClearFilter] then begin
      ValidateRuneIntegratedFilterAction(Action,State,MakeProfile(State));
      if (Action.Kind=rhaApplyFilter)and Action.Column.Matches(DemoColumnKey(2))and
        not CategoryRulesKnown(Action.Criterion.PagedFacet)then Exit;
      if (Action.Kind=rhaApplyFilter)and Action.Column.Matches(DemoColumnKey(9))then begin
        FinitePolicy:=GroupedDatePolicy;
        if not FinitePolicy.SupportsApply(Action.Criterion.PagedFacet)then Exit
      end;
      if (Action.Kind=rhaApplyFilter) and (Length(Action.Criterion.Values)=1) and
        (Action.Criterion.Values[0].Kind=rhsText) and (Length(Action.Criterion.Values[0].TextValue)>128) then Exit
    end else ValidateRuneIntegratedAction(Action,State);
    Result:=True
  except on E:ERuneError do Result:=False end
end;

function TGridDemoOwner.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin
  // There is no extra source editor, transaction, timer or pending change in
  // this deterministic owner. The integrated controller owns native disarm.
  Result:=CanApply(Action,State)
end;

procedure TGridDemoOwner.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
var Next:TRuneHeaderSnapshot;Body,OldBody:TRuneIntegratedBodyValue;I,K:Integer;
    ColumnsChanged,OrderChanged,FilterChanged,IsFilter,IsWidth:Boolean;ActionText:string;
    OldP,NewP:TRuneIntegratedBodyActionProfile;NextSelection:TRuneIntegratedBodySelection;NextCopy:TRuneIntegratedCopySource;
    NewPolicyEpoch,NewSelectionEpoch:UInt64;
begin
  Inc(FApplyCalls);
  if not CanApply(Action,BeforeState) then begin Reply.MarkRejected;Inc(FRejects);Exit end;
  Next:=FState.Clone;IsFilter:=Action.Kind in [rhaApplyFilter,rhaClearFilter];IsWidth:=Action.Kind=rhaSetWidth;FilterChanged:=False;
  if IsFilter then begin
    ActionText:=IntToStr(Ord(Action.Kind))+':'+Action.Column.Wire;
    K:=CriterionIndex(FState,Action.Column);
    if (Action.Kind=rhaApplyFilter) and (K>=0) and FState.Criteria[K].Matches(Action.Criterion) then begin
      OldBody:=MakeBody(FState);ValidateRuneIntegratedFilterUnchangedContent(Action,FState,FState,MakeProfile(FState),MakeProfile(FState),OldBody,OldBody);
      Reply.MarkUnchanged;Inc(FUnchanged);FLastAction:=ActionText;Exit
    end;
    ChangeFilter(Next,Action);FilterChanged:=True
  end else begin
    ActionText:=RuneIntegratedActionJson(Action);
    case Action.Kind of
      rhaSetWidth:begin K:=Next.ColumnIndex(Action.Column);
        Require(ExactSyntheticPixelWidth(Next.Columns[K],Action.Width),'exact offered synthetic integer pixel width');
        Next.Columns[K].EffectiveWidth:=Action.Width;
        Next.Columns[K].HasAssignedWidth:=True;Next.Columns[K].AssignedWidth:=Action.Width end;
      rhaSetColumnVisible:begin K:=Next.ColumnIndex(Action.Column);Next.Columns[K].Visible:=Action.Flag end;
      rhaSetEligibleVisibility:
        for I:=0 to High(Next.Columns) do
          if Next.Columns[I].Eligible and not Next.Columns[I].Mandatory and
            (rhcVisibility in Next.Columns[I].Capabilities) then Next.Columns[I].Visible:=Action.Flag;
      rhaApplyPreset:begin
        Require(Action.Key.Matches(OwnerPresetKey),'unexpected preset');
        for I:=0 to High(Next.Columns) do Next.Columns[I].Visible:=I<VISIBLE_COUNT;
        SetLength(Next.Sort,0) // restore columns and sort only; keep applied filters
      end;
      rhaSetSort:Next.Sort:=Copy(Action.Sort)
    else Fail('unsupported owner action')
    end
  end;
  RebuildVisibleOrder(Next);ColumnsChanged:=False;
  for I:=0 to High(Next.Columns) do
    ColumnsChanged:=ColumnsChanged or (Next.Columns[I].Visible<>FState.Columns[I].Visible)or
      (Next.Columns[I].EffectiveWidth<>FState.Columns[I].EffectiveWidth)or
      (Next.Columns[I].HasAssignedWidth<>FState.Columns[I].HasAssignedWidth)or
      (Next.Columns[I].AssignedWidth<>FState.Columns[I].AssignedWidth);
  OrderChanged:=not SameSort(Next.Sort,FState.Sort);
  if not ColumnsChanged and not OrderChanged and not FilterChanged then begin
    Reply.MarkUnchanged;Inc(FUnchanged);FLastAction:=ActionText;Exit
  end;
  if ColumnsChanged then begin Require(Next.Stamp.Columns<High(UInt64),'columns stamp exhausted');Inc(Next.Stamp.Columns) end;
  if OrderChanged then begin Require(Next.Stamp.Order<High(UInt64),'sort stamp exhausted');Inc(Next.Stamp.Order) end;
  if FilterChanged then begin Require(Next.Stamp.Filters<High(UInt64),'filter stamp exhausted');Inc(Next.Stamp.Filters) end;
  Next.Validate;Body:=MakeBody(Next);Body.ValidateFor(Next);
  if IsFilter then ValidateRuneIntegratedFilterCommitContent(Action,FState,Next,MakeProfile(FState),MakeProfile(Next),Body)
  else if IsWidth then ValidateRuneIntegratedWidthCommitContent(Action,FState,Next,MakeProfile(FState),MakeProfile(Next),MakeBody(FState),Body)
  else ValidateRuneIntegratedB1HeaderTransition(FState,Next,MakeProfile(FState),MakeProfile(Next));
  OldP:=BuildBodyPolicy(MakeBody(FState));NewP:=BuildBodyPolicy(Body);
  NextSelection:=FSelection;NextCopy:=FCopySource;NewPolicyEpoch:=FPolicyEpoch;NewSelectionEpoch:=FSelectionEpoch;
  if NextSelection.Present and not NextSelection.Target.Displayed(Body)then begin NextSelection:=Default(TRuneIntegratedBodySelection);Inc(NewSelectionEpoch)end;
  if NextCopy.Present and (FilterChanged or not NextCopy.Target.Displayed(Body))then NextCopy:=Default(TRuneIntegratedCopySource);
  if not NewP.SamePolicy(OldP)then Inc(NewPolicyEpoch);
  FState:=Next;FSelection:=NextSelection;FCopySource:=NextCopy;FPolicyEpoch:=NewPolicyEpoch;FSelectionEpoch:=NewSelectionEpoch;
  Reply.MarkSourceCommitted; // one sole actual owner state assignment, immediately marked
  Inc(FCommits);if IsFilter then Inc(FFilterCommits);if IsWidth then Inc(FWidthCommits);FLastAction:=ActionText
end;

function TGridDemoOwner.SetExternalColumnWidth(const Column:TRuneTableKey;WidthDIP:Single):Boolean;
var A:TRuneHeaderAction;Next:TRuneHeaderSnapshot;OldBody,NewBody:TRuneIntegratedBodyValue;K:Integer;
begin
 Result:=False;A:=Default(TRuneHeaderAction);A.Kind:=rhaSetWidth;A.Column:=Column;
 K:=FState.ColumnIndex(Column);if K<0 then Exit;
 if (WidthDIP<FState.Columns[K].MinWidth)or(WidthDIP>FState.Columns[K].MaxWidth)then Exit;
 // The external synthetic integer store changes only an already canonical
 // width before RefreshFromOwner; no post-Apply adjustment is accepted.
 A.Width:=RuneIntegratedNormalizeColumnWidth(FState.Columns[K],WidthDIP);
 if (FState.Columns[K].EffectiveWidth=A.Width)or not CanApply(A,FState)then Exit;
 Require(ExactSyntheticPixelWidth(FState.Columns[K],A.Width),'external synthetic integer pixel width');
 OldBody:=MakeBody(FState);Next:=FState.Clone;
 Require(Next.Stamp.Columns<High(UInt64),'external owner columns epoch');Inc(Next.Stamp.Columns);
 Next.Columns[K].EffectiveWidth:=A.Width;Next.Columns[K].HasAssignedWidth:=True;Next.Columns[K].AssignedWidth:=A.Width;
 NewBody:=MakeBody(Next);
 ValidateRuneIntegratedWidthCommitContent(A,FState,Next,MakeProfile(FState),MakeProfile(Next),OldBody,NewBody);
 Require(BuildBodyPolicy(OldBody).Matches(BuildBodyPolicy(NewBody)),'external width preserves body action policy');
 FState:=Next;Inc(FExternalWidthChanges);Result:=True // existing authoritative owner changed; RefreshFromOwner publishes, never calls Apply
end;

function TGridDemoOwner.BuildBodyPolicy(const Body:TRuneIntegratedBodyValue):TRuneIntegratedBodyActionProfile;
var I,J,N,L:Integer;Bind:TRuneIntegratedBodyBinding;
begin
  Result:=Default(TRuneIntegratedBodyActionProfile);Result.Present:=True;
  Result.PolicyEpoch:=FPolicyEpoch;Result.SelectionEpoch:=FSelectionEpoch;Result.SelectionMode:=ribsmCell;
  Result.Selection:=FSelection;Result.CopySource:=FCopySource;
  SetLength(Result.Commands,1);Result.Commands[0].Key:=TRuneTableKey.FromWire('copy');
  Result.Commands[0].Kind:=ribckCopy;Result.Commands[0].Gesture:=ribgCopyChord;Result.Commands[0].SelectionEffect:=ribsePreserve;
  for I:=0 to High(Body.Data.Rows)do for J:=0 to High(Body.Data.Columns)do begin
    Bind:=Default(TRuneIntegratedBodyBinding);Bind.Command:=Result.Commands[0].Key;Bind.Target.Kind:=ribtCell;
    Bind.Target.Row:=Body.Data.Rows[I].Key;Bind.Target.Column:=Body.Data.Columns[J].Key;Bind.Anchor:=ribaFocusedCell;
    N:=Length(Result.Bindings);SetLength(Result.Bindings,N+1);L:=N;
    while(L>0)and(Result.Bindings[L-1].Target.Compare(Bind.Target)>0)do begin Result.Bindings[L]:=Result.Bindings[L-1];Dec(L)end;
    Result.Bindings[L]:=Bind
  end
end;
function TGridDemoOwner.ReadBodyActionProfile(const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;out Profile:TRuneIntegratedBodyActionProfile):Boolean;
var Actual:TRuneIntegratedBodyValue;
begin
  Profile:=Default(TRuneIntegratedBodyActionProfile);Result:=False;
  if not State.SameState(FState)or not ReadBody(FState.Stamp,Actual)or not Actual.SameContent(Body)then Exit;
  Profile:=BuildBodyPolicy(Body);Profile.ValidateFor(State,Body);Result:=True
end;
function TGridDemoOwner.CanApplyBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;
var Actual:TRuneIntegratedBodyActionProfile;
begin
  Result:=False;try if ReadBodyActionProfile(State,Body,Actual)and Actual.Matches(Profile)then begin Actual.ValidateAction(Action,Body);Result:=True end
  except on ERuneError do Result:=False end
end;
function TGridDemoOwner.SettleAndDisarmBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;
begin Result:=CanApplyBody(Action,State,Body,Profile)end;
procedure TGridDemoOwner.ApplyBody(const Action:TRuneIntegratedBodyAction;const BeforeState:TRuneHeaderSnapshot;const BeforeBody:TRuneIntegratedBodyValue;const BeforeProfile:TRuneIntegratedBodyActionProfile;out Reply:TRuneIntegratedBodyReply);
var S:TRuneIntegratedBodySelection;P:TRuneIntegratedCopySource;R,C:Integer;Changed:Boolean;
begin
  Inc(FBodyCalls);Reply.Effect:=rheRejected;Reply.Completion:=ribcCurrent;
  if not CanApplyBody(Action,BeforeState,BeforeBody,BeforeProfile)then Exit;
  S:=BeforeProfile.SelectionAfter(Action);P:=FCopySource;
  if Action.HasPressedCell then begin if FPressClock=High(UInt64)then Exit;P.Present:=True;P.Target:=Action.PressedCell;P.Epoch:=FPressClock+1 end;
  Changed:=not S.Matches(FSelection)or not P.Matches(FCopySource);
  if Action.Kind=ribakInvoke then begin
    if not Action.Command.Matches(TRuneTableKey.FromWire('copy'))or not FCopySource.Present then Exit;
    R:=BeforeBody.Data.RowIndex(FCopySource.Target.Row);C:=BeforeBody.Data.ColumnIndex(FCopySource.Target.Column);
    if(R<0)or(C<0)then Exit;
    // Actual clipboard only for a genuine admitted Ctrl+C, never a pure test or observer.
    Clipboard.AsText:=BeforeBody.Data.Rows[R].Cells[C];Inc(FCopyCalls)
  end;
  if not S.SameTarget(FSelection)then Inc(FSelectionEpoch);FSelection:=S;
  if Action.HasPressedCell then begin FPressClock:=P.Epoch;FCopySource:=P end;
  Reply.Effect:=rheCommitted;if Changed then Reply.Completion:=ribcPublish else Reply.Completion:=ribcCurrent
end;

function RunGridDemoOwnerSelfTest:Integer;
var Owner:TGridDemoOwner;H,H2,BeforeDenied:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;P:TRuneIntegratedFilterProfile;
  A:TRuneHeaderAction;Reply:TRuneHeaderReply;BP:TRuneIntegratedBodyActionProfile;
  Token:TRuneIntegratedPagedToken;Page:TRuneIntegratedPagedPage;Policy:TRuneIntegratedPagedValues;Checks,ChecksIndex:Integer;
  procedure Check(Value:Boolean;const Why:string);
  begin Require(Value,Why);Inc(Checks) end;
  procedure DoApply;
  begin
    Reply:=Default(TRuneHeaderReply);Owner.Apply(A,H,Reply);
    Require(Owner.ReadState(H2),'current owner state');
    H:=H2
  end;
begin
  Checks:=0;Owner:=nil;
  try
   try
    Owner:=TGridDemoOwner.Create(nil);
    Check(Owner.ReadState(H)and Owner.ReadBody(H.Stamp,B)and(Length(B.Data.Rows)=ROW_COUNT),'initial data');
    Check(Owner.ReadInlineFilterProfile(H,P)and P.Enabled and(Length(P.Columns)=5)and Owner.ReadBodyActionProfile(H,B,BP)and BP.Present,'typed profiles');
    // Detached provider protocol only; these are synthetic tokens, not native receipt claims.
    Policy:=CategoryPolicy;Token:=Default(TRuneIntegratedPagedToken);
    Token.Catalogue.Scope.Root:=GridDemoTableId;Token.Catalogue.Scope.Lease:=1;
    Token.Catalogue.Scope.OwnerIncarnation:=1;Token.Catalogue.Scope.Attachment:=1;Token.Catalogue.Scope.DocumentGeneration:=1;
    Token.Catalogue.Pair.Header:=H.Stamp;Token.Catalogue.Pair.Body.Version.Generation:=1;
    Token.Catalogue.Pair.Body.Version.Revision:=1;Token.Catalogue.Pair.Body.DataEpoch:=1;Token.Catalogue.Pair.Body.SourceEpoch:=1;
    Token.Catalogue.Column:=DemoColumnKey(2);Token.Catalogue.GroupingId:=Policy.GroupingId;Token.Catalogue.Grouping:=Policy.Grouping;
    Token.Catalogue.ChoicesRevision:=H.Stamp.Choices;Token.Catalogue.CatalogRevision:=Policy.CatalogRevision;
    Token.Catalogue.CatalogFingerprint:=Policy.CatalogFingerprint;Token.Catalogue.Session:=1;Token.Nonce:=1;Token.Limit:=128;
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and(Length(Page.Nodes)=2)and Page.HasNext and(Page.Total=4),'distinct first page');
    Token.HasCursor:=True;Token.Cursor:=Page.NextCursor;Inc(Token.Nonce);
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and(Length(Page.Nodes)=2)and Page.Complete,'distinct last page');
    Check(not Owner.ReadFilterFacetPage(Token,H,B,Page),'stale exact page token denied');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaSetWidth;A.Column:=DemoColumnKey(0);
    A.Width:=RuneIntegratedNormalizeColumnWidth(H.Columns[0],101);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.Columns[0].EffectiveWidth=A.Width),'actual paired width');
    Check(Owner.ReadBody(H.Stamp,B)and(B.Data.Columns[0].Width=A.Width),'body width matches');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaSetColumnVisible;A.Column:=DemoColumnKey(3);A.Flag:=False;DoApply;
    Check((Reply.Effect=rheCommitted)and not H.Columns[3].Visible,'column visibility');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=DemoColumnKey(4);
    A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoGreaterEqual;SetLength(A.Criterion.Values,1);
    A.Criterion.Values[0]:=TRuneHeaderScalar.Signed(90);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=8),'typed quantity filter');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaClearFilter;A.Column:=DemoColumnKey(4);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=ROW_COUNT),'clear only active filter');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=DemoColumnKey(5);
    A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoEqual;SetLength(A.Criterion.Values,1);
    A.Criterion.Values[0]:=TRuneHeaderScalar.Date('2026-12-01');DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=2),'typed date filter');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaClearFilter;A.Column:=DemoColumnKey(5);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=ROW_COUNT),'date clear');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=DemoColumnKey(2);
    A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoFacetSet;
    A.Criterion.PagedFacet.Present:=True;A.Criterion.PagedFacet.Mode:=rhfmInclude;
    A.Criterion.PagedFacet.GroupingId:=Policy.GroupingId;SetLength(A.Criterion.PagedFacet.Rules,1);
    A.Criterion.PagedFacet.Rules[0].Selector:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Text('Group 2'));
    A.Criterion.PagedFacet.Rules[0].Include:=True;
    // Absent means all selected: native permits initial Exclude or MatchNone,
    // not an invented Include. Prove the illegal direct action is rejected.
    BeforeDenied:=H.Clone;DoApply;
    Check((Reply.Effect=rheRejected)and H.SameState(BeforeDenied),'initial Include rejected without source change');
    // An explicit MatchNone is not Clear. It makes zero rows, and only then
    // may a new Include selection arise from the owner rules.
    A.Criterion.PagedFacet.Mode:=rhfmMatchNone;A.Criterion.PagedFacet.Rules:=nil;DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=0)and Owner.ReadBody(H.Stamp,B)and
      (Length(B.Data.Rows)=0),'MatchNone commits genuine zero rows');
    A.Criterion.PagedFacet.Mode:=rhfmInclude;SetLength(A.Criterion.PagedFacet.Rules,1);
    A.Criterion.PagedFacet.Rules[0].Selector:=TRuneHeaderPagedFacetSelector.FromValue(TRuneHeaderScalar.Text('Group 2'));
    A.Criterion.PagedFacet.Rules[0].Include:=True;DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=9),'durable distinct selection');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaClearFilter;A.Column:=DemoColumnKey(2);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=ROW_COUNT),'category clear');
    Check(Owner.SetExternalColumnWidth(DemoColumnKey(0),160)and Owner.ReadState(H)and
      (H.Columns[0].EffectiveWidth=160)and(Owner.ExternalWidthChanges=1),'external authoritative width');
    Check((Length(H.Columns)=10)and not H.Columns[9].Visible and (H.Columns[9].ValueKinds=[rhsNull,rhsDate]),'hidden typed grouped date column');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaSetColumnVisible;A.Column:=DemoColumnKey(9);A.Flag:=True;DoApply;
    Check((Reply.Effect=rheCommitted)and H.Columns[9].Visible and Owner.ReadBody(H.Stamp,B),'grouped date visible owner body');
    Policy:=GroupedDatePolicy;Token.HasCursor:=False;Token.Cursor:='';Inc(Token.Catalogue.Session);Token.Nonce:=1;
    Token.Catalogue.Pair.Header:=H.Stamp;Token.Catalogue.Column:=DemoColumnKey(9);Token.Catalogue.Grouping:=Policy.Grouping;
    Token.Catalogue.GroupingId:=Policy.GroupingId;Token.Catalogue.ChoicesRevision:=H.Stamp.Choices;
    Token.Catalogue.CatalogRevision:=Policy.CatalogRevision;Token.Catalogue.CatalogFingerprint:=Policy.CatalogFingerprint;
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and(Page.Total=4)and(Length(Page.Nodes)=2)and
      Page.Nodes[0].Selector.Matches(GroupedDate(0))and Page.Nodes[1].WholeSubtree,'finite root first page');
    Token.HasCursor:=True;Token.Cursor:=Page.NextCursor;Inc(Token.Nonce);
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and Page.Complete and(Length(Page.Nodes)=2),'finite root complete');
    Token.HasCursor:=False;Token.Cursor:='';Inc(Token.Nonce);Token.Query.HasParent:=True;
    Token.Query.Parent:=TRuneHeaderPagedFacetSelector.FromYear(2024);
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and Page.Complete and(Page.Total=2)and
      Page.Nodes[0].Selector.Matches(TRuneHeaderPagedFacetSelector.FromMonth(2024,2))and Page.Nodes[0].WholeSubtree,'finite year exact months');
    Token.Query.Parent:=TRuneHeaderPagedFacetSelector.FromMonth(2024,2);Inc(Token.Nonce);
    Check(Owner.ReadFilterFacetPage(Token,H,B,Page)and Page.Complete and(Page.Total=2)and
      Page.Nodes[1].Selector.Matches(GroupedDate(3))and not Page.Nodes[1].WholeSubtree,'finite February exact leap leaf');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaApplyFilter;A.Column:=DemoColumnKey(9);
    A.Criterion.Column:=A.Column;A.Criterion.OperatorKind:=rhoFacetSet;
    A.Criterion.PagedFacet.Present:=True;A.Criterion.PagedFacet.GroupingId:=Policy.GroupingId;
    A.Criterion.PagedFacet.Mode:=rhfmInclude;SetLength(A.Criterion.PagedFacet.Rules,Length(Policy.FiniteUniverse));
    for ChecksIndex:=0 to High(Policy.FiniteUniverse)do begin
      A.Criterion.PagedFacet.Rules[ChecksIndex].Selector:=Policy.FiniteUniverse[ChecksIndex];
      A.Criterion.PagedFacet.Rules[ChecksIndex].Include:=True
    end;
    DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=ROW_COUNT)and(CriterionIndex(H,A.Column)>=0),'finite entire universe durable not Clear');
    A.Criterion.PagedFacet.Mode:=rhfmMatchNone;A.Criterion.PagedFacet.Rules:=nil;DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=0),'finite MatchNone genuine zero');
    A.Criterion.PagedFacet.Mode:=rhfmInclude;SetLength(A.Criterion.PagedFacet.Rules,1);
    A.Criterion.PagedFacet.Rules[0].Selector:=GroupedDate(3);A.Criterion.PagedFacet.Rules[0].Include:=True;DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=5),'finite leap date only');
    A.Criterion.PagedFacet.Rules[0].Selector:=TRuneHeaderPagedFacetSelector.FromMonth(2024,2);
    BeforeDenied:=H.Clone;DoApply;
    Check((Reply.Effect=rheRejected)and H.SameState(BeforeDenied),'finite ancestor durable rule rejected');
    A:=Default(TRuneHeaderAction);A.Kind:=rhaClearFilter;A.Column:=DemoColumnKey(9);DoApply;
    Check((Reply.Effect=rheCommitted)and(H.SourceTotal=ROW_COUNT)and(CriterionIndex(H,A.Column)<0),'finite Clear removes target');
   except on E:Exception do
    raise Exception.CreateFmt('After %d of 28 checks: %s: %s',[Checks,E.ClassName,E.Message])
   end
  finally Owner.Free end;
  Result:=Checks
end;

end.
