// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableHeaderModel;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}SysUtils,Math,{$ELSE}System.SysUtils,System.Math,{$ENDIF}
  RuneErrors,RuneTableModel,RuneBindingJson;

type
  /// <summary>Invalid owner-header data, permission, ordering or lifecycle operation.</summary>
  ERuneHeaderError=class(ERuneError);
  /// <summary>Ordered detached stable typed keys.</summary>
  TRuneHeaderKeys=array of TRuneTableKey;
  /// <summary>Exact owner source incarnation and independent catalog, filter, order and choice revisions.</summary>
  TRuneHeaderStamp=record
    Source,Columns,Filters,Order,Choices:UInt64;
    /// <summary>True only when all owner identity and revision fields are nonzero.</summary>
    function Valid:Boolean;
    /// <summary>Compare the complete authoritative owner stamp, not display state.</summary>
    function Matches(const Other:TRuneHeaderStamp):Boolean;
  end;
  /// <summary>Disjoint exact typed owner criterion values; display text is not a value key.</summary>
  TRuneHeaderScalarKind=(rhsNull,rhsText,rhsBoolean,rhsSigned,rhsUnsigned,
    rhsDecimal,rhsBinary64,rhsDate,rhsOwnerToken);
  /// <summary>Allowed owner scalar kinds for a column criterion.</summary>
  TRuneHeaderScalarKinds=set of TRuneHeaderScalarKind;
  /// <summary>Detached typed filter data. Caption strings never identify values.</summary>
  TRuneHeaderScalar=record
    Kind:TRuneHeaderScalarKind;
    TextValue:string;
    SignedValue:Int64;
    UnsignedValue:UInt64;
    BoolValue:Boolean;
    /// <summary>Create an explicit null operand, distinct from empty text.</summary>
    class function Null:TRuneHeaderScalar;static;
    /// <summary>Create and validate one exact Unicode text operand.</summary>
    class function Text(const Value:string):TRuneHeaderScalar;static;
    /// <summary>Create a typed Boolean operand.</summary>
    class function BooleanValue(Value:Boolean):TRuneHeaderScalar;static;
    /// <summary>Create an exact signed 64-bit operand.</summary>
    class function Signed(Value:Int64):TRuneHeaderScalar;static;
    /// <summary>Create an exact unsigned 64-bit operand.</summary>
    class function Unsigned(Value:UInt64):TRuneHeaderScalar;static;
    /// <summary>Create a validated exact decimal lexical operand without floating-point conversion.</summary>
    class function Decimal(const ExactValue:string):TRuneHeaderScalar;static;
    /// <summary>Create an exact finite IEEE binary64 operand using its bits.</summary>
    class function Binary64(Bits:UInt64):TRuneHeaderScalar;static;
    /// <summary>Create a validated Gregorian date using canonical YYYY-MM-DD text.</summary>
    class function Date(const ISODate:string):TRuneHeaderScalar;static;
    /// <summary>Create an exact opaque owner token, not a parsed display caption.</summary>
    class function OwnerToken(const Value:string):TRuneHeaderScalar;static;
    /// <summary>Reject a malformed or noncanonical typed operand before source admission.</summary>
    procedure Validate;
    /// <summary>Compare exact value kind and representation.</summary>
    function Matches(const Other:TRuneHeaderScalar):Boolean;
  end;
  /// <summary>Detached ordered typed criterion values.</summary>
  TRuneHeaderScalars=array of TRuneHeaderScalar;
  /// <summary>Owner-declared typed criterion operators; Rune does not evaluate source filters.</summary>
  TRuneHeaderOperator=(rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,
    rhoGreaterEqual,rhoBetween,rhoStarts,rhoContains,rhoLike,rhoIn,
    rhoBlanks,rhoNonBlanks,rhoOwnerRaw,rhoOwnerToken,rhoFacetSet);
  /// <summary>Allowed owner criterion operators for a column.</summary>
  TRuneHeaderOperators=set of TRuneHeaderOperator;
  /// <summary>Owner-declared explicit, delayed or immediate filter entry policy.</summary>
  TRuneHeaderEntryMode=(rheExplicit,rheOwnerDelayed,rheImmediate);
  /// <summary>Individual permissions for a source-owned column metadata or value operation.</summary>
  TRuneHeaderCapability=(rhcVisibility,rhcMove,rhcResize,rhcAutoFit,rhcSort,
    rhcFilter,rhcReadChoices);
  /// <summary>Independent source-owner column operation permissions.</summary>
  TRuneHeaderCapabilities=set of TRuneHeaderCapability;
  /// <summary>Catalog contains only metadata explicitly exposed by its owner.</summary>
  TRuneHeaderColumn=record
    Key:TRuneTableKey;
    Caption:string;
    Visible,Mandatory,Eligible:Boolean;
    FilterActive:Boolean;FilterSummary:string; // read-only display independent of permission
    Capabilities:TRuneHeaderCapabilities;
    HasAssignedWidth:Boolean;
    AssignedWidth,EffectiveWidth,MinWidth,MaxWidth:Single;
    /// <summary>Optional physical pixel grid: 0 keeps continuous DIP; otherwise exact owner PPI 48..768.</summary>
    /// <remarks>Owner storage scale, not renderer/monitor DPI. Nonzero requires rhcResize and a canonical effective width in the declared DIP bounds.</remarks>
    PixelPPI:Cardinal;
    Operators:TRuneHeaderOperators;
    ValueKinds:TRuneHeaderScalarKinds;
    EntryMode:TRuneHeaderEntryMode;
    DelayMs:Cardinal;
    ChoiceImmediate:Boolean;
    /// <summary>Validate stable identity, settings, widths, permissions and operand policy.</summary>
    procedure Validate;
  end;
  /// <summary>Complete ordered detached owner-authorized column catalog.</summary>
  TRuneHeaderColumns=array of TRuneHeaderColumn;
  /// <summary>One stable column key and exact source sorting direction.</summary>
  TRuneHeaderSortTerm=record
    Column:TRuneTableKey;
    Descending:Boolean;
    /// <summary>Create one typed source sort term for an exact column key.</summary>
    class function Make(const Key:TRuneTableKey;Descending:Boolean):TRuneHeaderSortTerm;static;
  end;
  /// <summary>Ordered source sort vector in priority order.</summary>
  TRuneHeaderSortTerms=array of TRuneHeaderSortTerm;
  /// <summary>Explicit flat facet predicate. None is only the absent record sentinel.</summary>
  TRuneHeaderFacetMode=(rhfmNone,rhfmInclude,rhfmExclude,rhfmMatchNone);
  /// <summary>One exact typed flat facet value and its inclusion or exclusion flag.</summary>
  TRuneHeaderFacetRule=record
    Value:TRuneHeaderScalar;
    Include:Boolean;
  end;
  /// <summary>Detached ordered flat facet rule array; validation enforces canonical unique values.</summary>
  TRuneHeaderFacetRules=array of TRuneHeaderFacetRule;
  /// <summary>Detached complete-flat predicate with explicit mode, grouping identity and typed rules; not a page or current owner permission.</summary>
  TRuneHeaderFacetSelection=record
    Present:Boolean;
    Mode:TRuneHeaderFacetMode;
    GroupingId:TRuneTableKey;
    Rules:TRuneHeaderFacetRules;
    /// <summary>True only when presence is false, mode is none, grouping identity is invalid and the rule array is empty.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Copy the predicate and detach its mutable rule array.</summary>
    function Clone:TRuneHeaderFacetSelection;
    /// <summary>Compare exact presence, mode, grouping identity and ordered typed rules with their flags.</summary>
    function Matches(const Other:TRuneHeaderFacetSelection):Boolean;
    /// <summary>Count grouping wire text and canonical scalar payload text in UTF-16 code units.</summary>
    function TextUnits:Int64;
    /// <summary>Validate presence, grouping, mode, allowed scalar kinds, canonical ordered unique rules, rule flags and text bounds.</summary>
    procedure Validate(AllowedKinds:TRuneHeaderScalarKinds;MaxRules:Cardinal);
  end;
  /// <summary>Grouped facet selectors are typed civil periods or exact values, never captions.</summary>
  TRuneHeaderPagedFacetGrouping=(rhpgNone,rhpgPagedFlat,rhpgCivilDateYmd,rhpgCivilDateYmdFinite);
  /// <summary>Typed selector kind: absent sentinel, exact scalar value, or civil year, month or day.</summary>
  TRuneHeaderPagedFacetSelectorKind=(rhpsNone,rhpsValue,rhpsYear,rhpsMonth,rhpsDay);
  /// <summary>Detached typed exact value or civil period selector, independent of page position, caption or owner permission.</summary>
  TRuneHeaderPagedFacetSelector=record
    Kind:TRuneHeaderPagedFacetSelectorKind;
    Value:TRuneHeaderScalar;
    Year,Month,Day:Word;
    /// <summary>Construct and validate one exact typed value selector without assuming current grouping permission.</summary>
    class function FromValue(const AValue:TRuneHeaderScalar):TRuneHeaderPagedFacetSelector;static;
    /// <summary>Construct a validated civil year selector in the supported 1 through 9999 range.</summary>
    class function FromYear(AYear:Word):TRuneHeaderPagedFacetSelector;static;
    /// <summary>Construct a validated civil month selector for the specified year and month.</summary>
    class function FromMonth(AYear,AMonth:Word):TRuneHeaderPagedFacetSelector;static;
    /// <summary>Construct a validated civil day selector for the specified calendar date.</summary>
    class function FromDay(AYear,AMonth,ADay:Word):TRuneHeaderPagedFacetSelector;static;
    /// <summary>Validate selector kind, payload shape and civil date or grouping compatibility; not an owner authorization check.</summary>
    procedure Validate(Grouping:TRuneHeaderPagedFacetGrouping);
    /// <summary>Return the exact scalar kind, or the date kind for a civil period; reject an unsupported selector kind.</summary>
    function ValueKind:TRuneHeaderScalarKind;
    /// <summary>Compare exact selector kind, civil fields and typed scalar value without normalizing them.</summary>
    function Matches(const Other:TRuneHeaderPagedFacetSelector):Boolean;
    /// <summary>Validate both selectors and compare by kind, canonical scalar ordering or ordered civil date fields.</summary>
    function Compare(const Other:TRuneHeaderPagedFacetSelector):Integer;
    /// <summary>Return the containing month for a day or year for a month; otherwise return the absent selector sentinel.</summary>
    function Parent:TRuneHeaderPagedFacetSelector;
    /// <summary>True only for a civil year or month selector that can contain descendants.</summary>
    function Branch:Boolean;
    /// <summary>True only when the supplied selector is a strict ancestor in this selector parent chain, not this selector itself.</summary>
    function Under(const Ancestor:TRuneHeaderPagedFacetSelector):Boolean;
    /// <summary>Validate the selector and count its scalar payload text in UTF-16 code units; civil period fields contribute zero.</summary>
    function TextUnits:Integer;
  end;
  /// <summary>Canonical detached array of typed selectors; finite profiles admit only day or null leaves.</summary>
  TRuneHeaderPagedFacetSelectors=array of TRuneHeaderPagedFacetSelector;
  /// <summary>One exact typed selector with a durable include or exclude decision relative to the inherited predicate.</summary>
  TRuneHeaderPagedFacetRule=record
    Selector:TRuneHeaderPagedFacetSelector;
    Include:Boolean;
  end;
  /// <summary>Detached ordered paged facet rule array; validation rejects duplicates and redundant inherited rules.</summary>
  TRuneHeaderPagedFacetRules=array of TRuneHeaderPagedFacetRule;
  /// <summary>Predicate-derived excluded, included or mixed branch state; not an observation of page or row counts.</summary>
  TRuneHeaderPagedFacetRuleState=(rhprsExcluded,rhprsIncluded,rhprsMixed);
  /// <summary>Durable owner predicate. No page, cursor or GUI authority is encoded in it.</summary>
  TRuneHeaderPagedFacetSelection=record
    Present:Boolean;
    Mode:TRuneHeaderFacetMode;
    GroupingId:TRuneTableKey;
    Rules:TRuneHeaderPagedFacetRules;
    /// <summary>True only when presence is false, mode is none, grouping identity is invalid and the rule array is empty.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Copy the durable predicate and detach its mutable selector-rule array.</summary>
    function Clone:TRuneHeaderPagedFacetSelection;
    /// <summary>Compare exact presence, mode, grouping wire identity and ordered selector rules with their flags.</summary>
    function Matches(const Other:TRuneHeaderPagedFacetSelection):Boolean;
    /// <summary>Count grouping wire text and validated selector payload text in UTF-16 code units.</summary>
    function TextUnits:Int64;
    /// <summary>Validate present predicate identity, grouping, mode, allowed selector kinds, ordered unique nonredundant rules and text bounds.</summary>
    procedure Validate(Grouping:TRuneHeaderPagedFacetGrouping;AllowedKinds:TRuneHeaderScalarKinds;MaxRules:Cardinal);
    /// <summary>Evaluate match-none, an exact rule, the nearest ancestor rule, or the mode default; no page or data-source access.</summary>
    function Selected(const Selector:TRuneHeaderPagedFacetSelector):Boolean;
    /// <summary>Evaluate the predicate and report a mixed year or month when a descendant rule has the opposite decision; no row-count query.</summary>
    function StateOf(const Selector:TRuneHeaderPagedFacetSelector):TRuneHeaderPagedFacetRuleState;
    /// <summary>Evaluate the current finite leaf or branch intersection, preserving any historical absent rule unchanged; also accepts an empty provisional include draft.</summary>
    function FiniteStateOf(const Selector:TRuneHeaderPagedFacetSelector;const Universe:TRuneHeaderPagedFacetSelectors):TRuneHeaderPagedFacetRuleState;
  end;
  /// <summary>Detached typed criterion for one exact owner-authorized column.</summary>
  TRuneHeaderCriterion=record
    Column:TRuneTableKey;
    OperatorKind:TRuneHeaderOperator;
    Values:TRuneHeaderScalars;
    Facet:TRuneHeaderFacetSelection; // existing complete-flat facet
    PagedFacet:TRuneHeaderPagedFacetSelection; // exclusive durable paged/grouped facet
    /// <summary>Detach the criterion value array from the original copy.</summary>
    function Clone:TRuneHeaderCriterion;
    /// <summary>Compare exact column, operator and typed ordered operands.</summary>
    function Matches(const Other:TRuneHeaderCriterion):Boolean;
    /// <summary>Validate the criterion against the exact owner column capability and operand policy.</summary>
    procedure ValidateFor(const Col:TRuneHeaderColumn);
    /// <summary>Validate the historical stored facet shape, exclusive flat or paged payload and bounds without granting current owner permission.</summary>
    procedure ValidateStoredFacet; // historical authoritative predicate, no new permission
    /// <summary>Count stored facet rules for a facet-set criterion or scalar value entries for other operators.</summary>
    function OperandCount:Integer;
    /// <summary>Count stored facet text units for a facet-set criterion or the scalar TextValue field lengths for other operators.</summary>
    function OperandTextUnits:Int64;
  end;
  /// <summary>Current detached committed criteria by exact column key.</summary>
  TRuneHeaderCriteria=array of TRuneHeaderCriterion;
  /// <summary>Owner-defined composite settings action identity and readable label.</summary>
  TRuneHeaderPreset=record
    Key:TRuneTableKey;
    Caption:string;
    Enabled:Boolean;
  end;
  /// <summary>Detached owner-authorized composite settings choices.</summary>
  TRuneHeaderPresets=array of TRuneHeaderPreset;
  /// <summary>One stable typed value-choice identity and actual global checked state.</summary>
  TRuneHeaderChoice=record
    Key:TRuneTableKey;
    Value:TRuneHeaderScalar;
    Caption:string;
    Enabled,Checked:Boolean;
  end;
  /// <summary>Bounded detached option-page entries, not the entire criterion.</summary>
  TRuneHeaderChoices=array of TRuneHeaderChoice;
  /// <summary>Complete authoritative settings, independent of visible body rows.</summary>
  TRuneHeaderSnapshot=record
    Stamp:TRuneHeaderStamp;
    Columns:TRuneHeaderColumns;
    VisibleOrder:TRuneHeaderKeys;
    Sort:TRuneHeaderSortTerms;
    Criteria:TRuneHeaderCriteria;
    Presets:TRuneHeaderPresets;
    SourceTotal:UInt64;
    AllowZeroVisible,AllowMultiSort:Boolean;
    OpaqueOwnerSummary:string;
    /// <summary>Detach all mutable catalog, order, criteria, sort and preset arrays.</summary>
    function Clone:TRuneHeaderSnapshot;
    /// <summary>Compare complete committed owner settings and exact source stamp.</summary>
    function SameState(const Other:TRuneHeaderSnapshot):Boolean;
    /// <summary>Find the catalog index for a stable typed column key, or minus one.</summary>
    function ColumnIndex(const Key:TRuneTableKey):Integer;
    /// <summary>Validate the complete bounded detached owner catalog and committed settings.</summary>
    procedure Validate;
    /// <summary>Count owner-eligible visibility-capable columns, optionally currently visible only.</summary>
    function EligibleCount(OnlyVisible:Boolean):Integer;
    /// <summary>True if the committed visible body order is nonempty.</summary>
    function HasVisibleBody:Boolean;
  end;
  /// <summary>A detached exact current choice page. Checked state is global owner state, not just this page.</summary>
  TRuneHeaderOptionPage=record
    Stamp:TRuneHeaderStamp;
    Column:TRuneTableKey;
    SearchText:string;
    Offset,Total:UInt64;
    PageToken:UInt64; // controller-issued only; detached provider page starts at 0
    Complete:Boolean;
    Choices:TRuneHeaderChoices;
    CommittedKeys:TRuneHeaderKeys;
    /// <summary>Detach the option page and complete global committed-key set.</summary>
    function Clone:TRuneHeaderOptionPage;
    /// <summary>Find the exact option key on this page, or minus one.</summary>
    function ChoiceIndex(const Key:TRuneTableKey):Integer;
    /// <summary>Validate exact owner state, option page bounds and complete committed checked keys.</summary>
    procedure ValidateFor(const Snapshot:TRuneHeaderSnapshot);
  end;
  /// <summary>One proposed owner header operation. Local pane layout is deliberately separate.</summary>
  TRuneHeaderActionKind=(rhaSetColumnVisible,rhaSetEligibleVisibility,rhaMoveColumn,
    rhaSetWidth,rhaAutoFit,rhaApplyPreset,rhaSetSort,rhaApplyFilter,rhaClearFilter,
    rhaChoiceDelta);
  /// <summary>One typed proposal. It cannot mutate the data source by itself.</summary>
  TRuneHeaderAction=record
    Kind:TRuneHeaderActionKind;
    Column,Key:TRuneTableKey;
    Flag:Boolean;
    ChoicePageToken:UInt64;
    Width:Single;
    Order:TRuneHeaderKeys;
    Sort:TRuneHeaderSortTerms;
    Criterion:TRuneHeaderCriterion;
    /// <summary>Detach the action value, order and criterion arrays.</summary>
    function Clone:TRuneHeaderAction;
    /// <summary>Validate this typed action against the exact committed catalog and option-page token before mutation.</summary>
    procedure ValidateFor(const Snapshot:TRuneHeaderSnapshot;const Options:TRuneHeaderOptionPage);
  end;

const
  /// <summary>Maximum exposed column catalog size.</summary>
  RuneHeaderMaxColumns=256;
  /// <summary>Maximum visible body column count.</summary>
  RuneHeaderMaxVisible=64;
  /// <summary>Maximum individual detached value-choice page count.</summary>
  RuneHeaderMaxChoices=512;
  /// <summary>Maximum complete committed choice-key set or criterion-value count.</summary>
  RuneHeaderMaxSelection=4096;
  RuneHeaderMaxFacetRules=512;
  /// <summary>Absolute finite civil-date leaf bound, not a claim of packet or allocation fit.</summary>
  RuneHeaderMaxFiniteFacetLeaves=256;
  RuneHeaderMaxFacetTextUnits=262144;
  /// <summary>Scalar kinds supported by detached facet selectors; owner grammar tokens are excluded.</summary>
  RuneHeaderFacetKinds:TRuneHeaderScalarKinds=[rhsNull,rhsText,rhsBoolean,rhsSigned,rhsUnsigned,rhsDecimal,rhsDate];
  /// <summary>Maximum exposed settings presets.</summary>
  RuneHeaderMaxPresets=128;
  /// <summary>Maximum UTF-16 units of one owner header text value.</summary>
  RuneHeaderMaxText=4096;
  /// <summary>Maximum total bounded text units in detached header state.</summary>
  RuneHeaderMaxTextUnits=1048576;

/// <summary>Exact scalar rank and canonical raw UTF-8 payload ordering for flat facet selectors.</summary>
function RuneHeaderFacetScalarCompare(const A,B:TRuneHeaderScalar):Integer;
/// <summary>Validate a supported facet scalar and count its canonical payload text in UTF-16 code units.</summary>
function RuneHeaderFacetScalarTextUnits(const Value:TRuneHeaderScalar):Integer;

/// <summary>Normalize one finite requested width to the owner physical pixel lattice when opted in. Continuous DIP is unchanged; existing width limits still apply.</summary>
/// <remarks>Positive half-up rounding uses Double then canonical Single DIP, bounded to the available integer lattice. This detached helper is not a receipt or source permission; explicit callers must check raw DIP against owner bounds first.</remarks>
function RuneHeaderNormalizeColumnWidth(const Column:TRuneHeaderColumn;RawWidthDIP:Single):Single;
/// <summary>Convert an exact canonical opted-in width back to the physical integer pixels; reject absent or noncanonical policy/width.</summary>
/// <remarks>Use this exact integer for a pixel-backed owner, not another independent rounding of adopted DIP.</remarks>
function RuneHeaderColumnWidthPixels(const Column:TRuneHeaderColumn;WidthDIP:Single):Integer;

implementation
uses RuneWireUtf8;
procedure Bad(const Why:string);begin raise ERuneHeaderError.Create('Owner header: '+Why) end;
procedure BoundText(const S:string);
begin
  if Length(S)>RuneHeaderMaxText then Bad('text bound');
  if RuneBindingQuotedBytes(S)>RuneHeaderMaxText*6+2 then Bad('text encoding bound')
end;
function KeyIndex(const A:TRuneHeaderKeys;const Key:TRuneTableKey):Integer;
var I:Integer;
begin for I:=0 to High(A) do if A[I].Matches(Key) then Exit(I);Result:=-1 end;
procedure ValidateKeys(const A:TRuneHeaderKeys;MaxCount:Integer);
var I,J:Integer;
begin
  if Length(A)>MaxCount then Bad('key count');
  for I:=0 to High(A) do begin
    if not A[I].Valid then Bad('invalid key');
    for J:=0 to I-1 do if A[I].Matches(A[J]) then Bad('duplicate key')
  end
end;
function TRuneHeaderStamp.Valid:Boolean;
begin Result:=(Source<>0) and (Columns<>0) and (Filters<>0) and (Order<>0) and (Choices<>0) end;
function TRuneHeaderStamp.Matches(const Other:TRuneHeaderStamp):Boolean;
begin Result:=(Source=Other.Source) and (Columns=Other.Columns) and (Filters=Other.Filters) and
  (Order=Other.Order) and (Choices=Other.Choices) end;
class function TRuneHeaderScalar.Null:TRuneHeaderScalar;
begin Result:=Default(TRuneHeaderScalar) end;
class function TRuneHeaderScalar.Text(const Value:string):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsText;Result.TextValue:=Value;Result.Validate end;
class function TRuneHeaderScalar.BooleanValue(Value:Boolean):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsBoolean;Result.BoolValue:=Value end;
class function TRuneHeaderScalar.Signed(Value:Int64):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsSigned;Result.SignedValue:=Value end;
class function TRuneHeaderScalar.Unsigned(Value:UInt64):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsUnsigned;Result.UnsignedValue:=Value end;
class function TRuneHeaderScalar.Decimal(const ExactValue:string):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsDecimal;Result.TextValue:=ExactValue;Result.Validate end;
class function TRuneHeaderScalar.Binary64(Bits:UInt64):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsBinary64;Result.UnsignedValue:=Bits;Result.Validate end;
class function TRuneHeaderScalar.Date(const ISODate:string):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsDate;Result.TextValue:=ISODate;Result.Validate end;
class function TRuneHeaderScalar.OwnerToken(const Value:string):TRuneHeaderScalar;
begin Result:=Null;Result.Kind:=rhsOwnerToken;Result.TextValue:=Value;Result.Validate end;
procedure TRuneHeaderScalar.Validate;
var I,Start,Dot,Digits,Year,Month,Day:Integer; D:TDateTime;
begin
  if (Ord(Kind)<Ord(Low(TRuneHeaderScalarKind))) or (Ord(Kind)>Ord(High(TRuneHeaderScalarKind))) then Bad('invalid scalar ordinal');
  BoundText(TextValue);
  if not (Kind in [rhsText,rhsDecimal,rhsDate,rhsOwnerToken]) and (TextValue<>'') then Bad('unexpected scalar text');
  if (Kind<>rhsSigned) and (SignedValue<>0) then Bad('unexpected signed value');
  if not (Kind in [rhsUnsigned,rhsBinary64]) and (UnsignedValue<>0) then Bad('unexpected unsigned value');
  if (Kind<>rhsBoolean) and BoolValue then Bad('unexpected Boolean value');
  case Kind of
    rhsDecimal:begin
      if (Length(TextValue)=0) or (Length(TextValue)>130) then Bad('decimal bound');
      Start:=1;if TextValue[1]='-' then Start:=2;
      if Start>Length(TextValue) then Bad('decimal sign');
      Dot:=0;Digits:=0;
      for I:=Start to Length(TextValue) do
        if TextValue[I]='.' then begin
          if (Dot<>0) or (I=Start) or (I=Length(TextValue)) then Bad('decimal point');
          Dot:=I
        end else begin
          if ((TextValue[I]<'0') or (TextValue[I]>'9')) then Bad('decimal digit');
          Inc(Digits)
        end;
      if Digits>128 then Bad('decimal precision bound');
      if (TextValue[Start]='0') and (Start<Length(TextValue)) and (TextValue[Start+1]<>'.') then Bad('decimal leading zero');
    end;
    rhsBinary64:if (UnsignedValue and UInt64($7FF0000000000000))=UInt64($7FF0000000000000) then Bad('nonfinite binary64');
    rhsDate:begin
      if (Length(TextValue)<>10) or (TextValue[5]<>'-') or (TextValue[8]<>'-') then Bad('date format');
      for I:=1 to 10 do if (I<>5) and (I<>8) and ((TextValue[I]<'0') or (TextValue[I]>'9')) then Bad('date digit');
      // All ten positions were already checked against exact ASCII digits and separators.
      Year:=(Ord(TextValue[1])-Ord('0'))*1000+(Ord(TextValue[2])-Ord('0'))*100+
        (Ord(TextValue[3])-Ord('0'))*10+Ord(TextValue[4])-Ord('0');
      Month:=(Ord(TextValue[6])-Ord('0'))*10+Ord(TextValue[7])-Ord('0');
      Day:=(Ord(TextValue[9])-Ord('0'))*10+Ord(TextValue[10])-Ord('0');
      if not TryEncodeDate(Year,Month,Day,D) then Bad('invalid date')
    end;
    rhsOwnerToken:if TextValue='' then Bad('empty owner token')
  end
end;
function TRuneHeaderScalar.Matches(const Other:TRuneHeaderScalar):Boolean;
begin Result:=(Kind=Other.Kind) and (TextValue=Other.TextValue) and (SignedValue=Other.SignedValue) and
  (UnsignedValue=Other.UnsignedValue) and (BoolValue=Other.BoolValue) end;
function ValidWidth(W:Single):Boolean;
begin Result:=not IsNan(W) and not IsInfinite(W) and (W>=28) and (W<=4096) end;
// Arithmetic is explicit Double -> Single, identical to the native canonical width atom.
function PixelWidth(Pixels:Integer;PPI:Cardinal):Single;
var PixelValue,PPIValue,WidthValue:Double;
begin
  PixelValue:=Pixels;PPIValue:=PPI;
  WidthValue:=PixelValue*96.0/PPIValue;
  Result:=WidthValue
end;

procedure PixelBounds(const Column:TRuneHeaderColumn;out First,Last:Integer);
var L,R,M:Integer;
begin
  if (Column.PixelPPI<48) or (Column.PixelPPI>768) or not (rhcResize in Column.Capabilities) or
    not ValidWidth(Column.MinWidth) or not ValidWidth(Column.MaxWidth) or (Column.MinWidth>Column.MaxWidth) then Bad('pixel width policy');
  // Search the canonical Single lattice, not ceil/floor of scaled Single bounds.
  // In particular px101 at PPI144 is 67.333336 DIP, slightly above its exact rational.
  L:=0;R:=32769;
  while L<R do begin M:=L+(R-L) div 2;
    if PixelWidth(M,Column.PixelPPI)<Column.MinWidth then L:=M+1 else R:=M
  end;
  First:=L;L:=0;R:=32769;
  while L<R do begin M:=L+(R-L) div 2;
    if PixelWidth(M,Column.PixelPPI)<=Column.MaxWidth then L:=M+1 else R:=M
  end;
  Last:=L-1;
  if (First>Last) or (First>32768) then Bad('empty pixel width policy')
end;

function NormalizedPixels(const Column:TRuneHeaderColumn;RawWidthDIP:Single):Integer;
var First,Last:Integer;Scaled,WidthValue,PPIValue:Double;
begin
  if not ValidWidth(RawWidthDIP) then Bad('invalid requested width');
  PixelBounds(Column,First,Last);
  WidthValue:=RawWidthDIP;PPIValue:=Column.PixelPPI;
  Scaled:=WidthValue*PPIValue/96.0;
  Result:=Floor(Scaled+0.5); // deterministic positive half-up
  if Result<First then Result:=First else if Result>Last then Result:=Last
end;

function RuneHeaderNormalizeColumnWidth(const Column:TRuneHeaderColumn;RawWidthDIP:Single):Single;
begin
  if not ValidWidth(RawWidthDIP) then Bad('invalid requested width');
  if Column.PixelPPI=0 then Exit(RawWidthDIP);
  Result:=PixelWidth(NormalizedPixels(Column,RawWidthDIP),Column.PixelPPI)
end;

function RuneHeaderColumnWidthPixels(const Column:TRuneHeaderColumn;WidthDIP:Single):Integer;
begin
  Result:=NormalizedPixels(Column,WidthDIP);
  if PixelWidth(Result,Column.PixelPPI)<>WidthDIP then Bad('noncanonical pixel width')
end;

procedure TRuneHeaderColumn.Validate;
begin
  if not Key.Valid then Bad('invalid column');BoundText(Caption);BoundText(FilterSummary);
  if (Ord(EntryMode)<Ord(Low(TRuneHeaderEntryMode))) or (Ord(EntryMode)>Ord(High(TRuneHeaderEntryMode))) then Bad('invalid entry mode');
  if not ValidWidth(MinWidth) or not ValidWidth(MaxWidth) or (MinWidth>MaxWidth) then Bad('width limits');
  if not ValidWidth(EffectiveWidth) or (EffectiveWidth<MinWidth) or (EffectiveWidth>MaxWidth) then Bad('effective width');
  if PixelPPI<>0 then RuneHeaderColumnWidthPixels(Self,EffectiveWidth);
  if HasAssignedWidth then begin
    // Native persisted width may be narrower than effective visual minimum.
    if IsNan(AssignedWidth) or IsInfinite(AssignedWidth) or (AssignedWidth<=0) or (AssignedWidth>4096) then Bad('assigned width')
  end else if AssignedWidth<>0 then Bad('unassigned width');
  if Mandatory and not Visible then Bad('mandatory hidden column');
  if (rhcVisibility in Capabilities) and not Eligible then Bad('ineligible visibility capability');
  if (rhcFilter in Capabilities) then begin
    if Operators=[] then Bad('no filter operator');
  end else if (Operators<>[]) or (ValueKinds<>[]) or (rhcReadChoices in Capabilities) then Bad('unauthorized filter capability');
  if EntryMode=rheOwnerDelayed then begin if (DelayMs=0) or (DelayMs>10000) then Bad('delay bound') end
  else if DelayMs<>0 then Bad('unexpected delay');
  if ChoiceImmediate and not (rhcReadChoices in Capabilities) then Bad('immediate choice unavailable')
end;
class function TRuneHeaderSortTerm.Make(const Key:TRuneTableKey;Descending:Boolean):TRuneHeaderSortTerm;
begin Result.Column:=Key;Result.Descending:=Descending end;
function FacetScalarPayload(const V:TRuneHeaderScalar):string;
begin
  V.Validate;if not (V.Kind in RuneHeaderFacetKinds) then Bad('facet scalar kind');
  case V.Kind of
    rhsNull:Result:='';
    rhsBoolean:if V.BoolValue then Result:='1' else Result:='0';
    rhsSigned:Result:=string(IntToStr(V.SignedValue));
    rhsUnsigned:Result:=string(UIntToStr(V.UnsignedValue));
  else Result:=V.TextValue end
end;
function RuneHeaderFacetScalarTextUnits(const Value:TRuneHeaderScalar):Integer;
begin Result:=Length(FacetScalarPayload(Value)) end;
function RuneHeaderFacetScalarCompare(const A,B:TRuneHeaderScalar):Integer;
var X,Y:UTF8String;I,N:Integer;
begin
  X:=WireEncode(FacetScalarPayload(A));Y:=WireEncode(FacetScalarPayload(B));
  if Ord(A.Kind)<Ord(B.Kind) then Exit(-1);
  if Ord(A.Kind)>Ord(B.Kind) then Exit(1);
  N:=Length(X);if Length(Y)<N then N:=Length(Y);
  for I:=1 to N do begin
    if Ord(X[I])<Ord(Y[I]) then Exit(-1);
    if Ord(X[I])>Ord(Y[I]) then Exit(1)
  end;
  if Length(X)<Length(Y) then Exit(-1);
  if Length(X)>Length(Y) then Exit(1);Result:=0
end;
function TRuneHeaderFacetSelection.EmptyPayload:Boolean;
begin Result:=not Present and (Mode=rhfmNone) and not GroupingId.Valid and (Length(Rules)=0) end;
function TRuneHeaderFacetSelection.Clone:TRuneHeaderFacetSelection;
begin Result:=Self;Result.Rules:=Copy(Rules) end;
function TRuneHeaderFacetSelection.Matches(const Other:TRuneHeaderFacetSelection):Boolean;
var I:Integer;
begin
  Result:=(Present=Other.Present) and (Mode=Other.Mode) and
    (GroupingId.Valid=Other.GroupingId.Valid) and (GroupingId.Wire=Other.GroupingId.Wire) and (Length(Rules)=Length(Other.Rules));
  if Result then for I:=0 to High(Rules) do if (Rules[I].Include<>Other.Rules[I].Include) or
    not Rules[I].Value.Matches(Other.Rules[I].Value) then Exit(False)
end;
function TRuneHeaderFacetSelection.TextUnits:Int64;
var I:Integer;
begin
  Result:=Length(GroupingId.Wire);
  for I:=0 to High(Rules) do Inc(Result,Length(FacetScalarPayload(Rules[I].Value)))
end;
procedure TRuneHeaderFacetSelection.Validate(AllowedKinds:TRuneHeaderScalarKinds;MaxRules:Cardinal);
var I:Integer;Wanted:Boolean;
begin
  if not Present or not GroupingId.Valid or (MaxRules=0) or (MaxRules>RuneHeaderMaxFacetRules) or
    (Length(Rules)>Integer(MaxRules)) then Bad('facet selection identity/bound');
  case Mode of
    rhfmInclude,rhfmExclude:if Length(Rules)=0 then Bad('empty facet rules');
    rhfmMatchNone:if Length(Rules)<>0 then Bad('match-none rules');
  else Bad('facet mode') end;
  Wanted:=Mode=rhfmInclude;
  for I:=0 to High(Rules) do begin
    Rules[I].Value.Validate;
    if not (Rules[I].Value.Kind in (AllowedKinds*RuneHeaderFacetKinds)) or (Rules[I].Include<>Wanted) then Bad('facet rule permission');
    if (I>0) and (RuneHeaderFacetScalarCompare(Rules[I-1].Value,Rules[I].Value)>=0) then Bad('facet selector order/duplicate')
  end;
  if TextUnits>RuneHeaderMaxFacetTextUnits then Bad('facet text bound')
end;
class function TRuneHeaderPagedFacetSelector.FromValue(const AValue:TRuneHeaderScalar):TRuneHeaderPagedFacetSelector;
begin Result:=Default(TRuneHeaderPagedFacetSelector);Result.Kind:=rhpsValue;Result.Value:=AValue;Result.Validate(rhpgNone) end;
class function TRuneHeaderPagedFacetSelector.FromYear(AYear:Word):TRuneHeaderPagedFacetSelector;
begin Result:=Default(TRuneHeaderPagedFacetSelector);Result.Kind:=rhpsYear;Result.Year:=AYear;Result.Validate(rhpgCivilDateYmd) end;
class function TRuneHeaderPagedFacetSelector.FromMonth(AYear,AMonth:Word):TRuneHeaderPagedFacetSelector;
begin Result:=Default(TRuneHeaderPagedFacetSelector);Result.Kind:=rhpsMonth;Result.Year:=AYear;Result.Month:=AMonth;Result.Validate(rhpgCivilDateYmd) end;
class function TRuneHeaderPagedFacetSelector.FromDay(AYear,AMonth,ADay:Word):TRuneHeaderPagedFacetSelector;
begin Result:=Default(TRuneHeaderPagedFacetSelector);Result.Kind:=rhpsDay;Result.Year:=AYear;Result.Month:=AMonth;Result.Day:=ADay;Result.Validate(rhpgCivilDateYmd) end;
procedure TRuneHeaderPagedFacetSelector.Validate(Grouping:TRuneHeaderPagedFacetGrouping);
var D:TDateTime;
begin
  if not (Grouping in [rhpgNone,rhpgPagedFlat,rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) then Bad('paged facet grouping');
  if Kind=rhpsValue then begin
    if (Year<>0) or (Month<>0) or (Day<>0) or not (Value.Kind in RuneHeaderFacetKinds) then Bad('paged facet value selector');
    Value.Validate;
    if Pos(#0,Value.TextValue)>0 then Bad('paged facet value NUL');
    if (Grouping in [rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) and (Value.Kind<>rhsNull) then Bad('civil facet requires typed date periods or null');
    Exit
  end;
  if not (Kind in [rhpsYear,rhpsMonth,rhpsDay]) or (Grouping=rhpgPagedFlat) or not Value.Matches(TRuneHeaderScalar.Null) or (Year<1) or (Year>9999) then Bad('paged facet period selector');
  case Kind of
    rhpsYear:if (Month<>0) or (Day<>0) then Bad('year selector shape');
    rhpsMonth:if (Month<1) or (Month>12) or (Day<>0) then Bad('month selector shape');
    rhpsDay:if not TryEncodeDate(Year,Month,Day,D) then Bad('day selector date')
  end
end;
function TRuneHeaderPagedFacetSelector.ValueKind:TRuneHeaderScalarKind;
begin if Kind=rhpsValue then Result:=Value.Kind else if Kind in [rhpsYear,rhpsMonth,rhpsDay] then Result:=rhsDate else begin Bad('paged facet selector kind');Result:=rhsNull end end;
function TRuneHeaderPagedFacetSelector.Matches(const Other:TRuneHeaderPagedFacetSelector):Boolean;
begin Result:=(Kind=Other.Kind) and (Year=Other.Year) and (Month=Other.Month) and (Day=Other.Day) and Value.Matches(Other.Value) end;
function TRuneHeaderPagedFacetSelector.Compare(const Other:TRuneHeaderPagedFacetSelector):Integer;
begin
  Validate(rhpgNone);Other.Validate(rhpgNone);
  if Kind<>Other.Kind then Exit(Ord(Kind)-Ord(Other.Kind));
  if Kind=rhpsValue then Exit(RuneHeaderFacetScalarCompare(Value,Other.Value));
  if Year<>Other.Year then Exit(Integer(Year)-Integer(Other.Year));
  if Month<>Other.Month then Exit(Integer(Month)-Integer(Other.Month));
  Result:=Integer(Day)-Integer(Other.Day)
end;
function TRuneHeaderPagedFacetSelector.Parent:TRuneHeaderPagedFacetSelector;
begin
  Result:=Default(TRuneHeaderPagedFacetSelector);
  case Kind of rhpsMonth:Result:=FromYear(Year);rhpsDay:Result:=FromMonth(Year,Month) end
end;
function TRuneHeaderPagedFacetSelector.Branch:Boolean;
begin Result:=Kind in [rhpsYear,rhpsMonth] end;
function TRuneHeaderPagedFacetSelector.Under(const Ancestor:TRuneHeaderPagedFacetSelector):Boolean;
var P:TRuneHeaderPagedFacetSelector;
begin
  P:=Parent;
  while P.Kind<>rhpsNone do begin if P.Matches(Ancestor) then Exit(True);P:=P.Parent end;
  Result:=False
end;
function TRuneHeaderPagedFacetSelector.TextUnits:Integer;
begin
  Validate(rhpgNone);
  // Fixed numeric period fields do not carry owner text payload.
  if Kind=rhpsValue then Result:=RuneHeaderFacetScalarTextUnits(Value) else Result:=0
end;
function PagedInherited(const Rules:TRuneHeaderPagedFacetRules;Mode:TRuneHeaderFacetMode;const Selector:TRuneHeaderPagedFacetSelector):Boolean;
var I:Integer;P:TRuneHeaderPagedFacetSelector;
begin
  P:=Selector.Parent;
  while P.Kind<>rhpsNone do begin
    for I:=0 to High(Rules) do if Rules[I].Selector.Matches(P) then Exit(Rules[I].Include);
    P:=P.Parent
  end;
  Result:=Mode=rhfmExclude
end;
function TRuneHeaderPagedFacetSelection.EmptyPayload:Boolean;
begin Result:=not Present and (Mode=rhfmNone) and not GroupingId.Valid and (Length(Rules)=0) end;
function TRuneHeaderPagedFacetSelection.Clone:TRuneHeaderPagedFacetSelection;
begin Result:=Self;Result.Rules:=Copy(Rules) end;
function TRuneHeaderPagedFacetSelection.Matches(const Other:TRuneHeaderPagedFacetSelection):Boolean;
var I:Integer;
begin
  Result:=(Present=Other.Present) and (Mode=Other.Mode) and (GroupingId.Wire=Other.GroupingId.Wire) and (Length(Rules)=Length(Other.Rules));
  if Result then for I:=0 to High(Rules) do if (Rules[I].Include<>Other.Rules[I].Include) or not Rules[I].Selector.Matches(Other.Rules[I].Selector) then Exit(False)
end;
function TRuneHeaderPagedFacetSelection.TextUnits:Int64;
var I:Integer;
begin Result:=Length(GroupingId.Wire);for I:=0 to High(Rules) do Inc(Result,Rules[I].Selector.TextUnits) end;
procedure TRuneHeaderPagedFacetSelection.Validate(Grouping:TRuneHeaderPagedFacetGrouping;AllowedKinds:TRuneHeaderScalarKinds;MaxRules:Cardinal);
var I:Integer;HasPeriod,HasNonNullValue:Boolean;
begin
  if not Present or not GroupingId.Valid or (MaxRules=0) or (MaxRules>RuneHeaderMaxFacetRules) or (Length(Rules)>Integer(MaxRules)) then Bad('paged facet identity/rule bound');
  if not (Grouping in [rhpgNone,rhpgPagedFlat,rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) then Bad('paged facet grouping');
  case Mode of
    rhfmInclude,rhfmExclude:if Length(Rules)=0 then Bad('empty paged facet rules');
    rhfmMatchNone:if Length(Rules)<>0 then Bad('paged match-none rules');
  else Bad('paged facet mode') end;
  if (Grouping=rhpgCivilDateYmdFinite) and ((Mode=rhfmExclude) or (Length(Rules)>RuneHeaderMaxFiniteFacetLeaves)) then Bad('finite civil durable mode/rule bound');
  HasPeriod:=False;HasNonNullValue:=False;
  for I:=0 to High(Rules) do begin
    Rules[I].Selector.Validate(Grouping);
    if (Grouping=rhpgCivilDateYmdFinite) and (Rules[I].Selector.Branch or not Rules[I].Include) then Bad('finite civil durable leaf include only');
    if not (Rules[I].Selector.ValueKind in (AllowedKinds*RuneHeaderFacetKinds)) then Bad('paged facet selector permission');
    if Rules[I].Selector.Kind=rhpsValue then HasNonNullValue:=HasNonNullValue or (Rules[I].Selector.Value.Kind<>rhsNull)
    else HasPeriod:=True;
    if (I>0) and (Rules[I-1].Selector.Compare(Rules[I].Selector)>=0) then Bad('paged facet selector order/duplicate')
  end;
  // A historical predicate can be parsed without current grouping metadata, but
  // it cannot mix civil periods with non-null value selectors.
  if HasPeriod and HasNonNullValue then Bad('mixed paged facet grouping');
  for I:=0 to High(Rules) do
    if Rules[I].Include=PagedInherited(Rules,Mode,Rules[I].Selector) then Bad('redundant paged facet rule');
  if TextUnits>RuneHeaderMaxTextUnits then Bad('paged facet text bound')
end;
function TRuneHeaderPagedFacetSelection.Selected(const Selector:TRuneHeaderPagedFacetSelector):Boolean;
var I:Integer;
begin
  Selector.Validate(rhpgNone);
  if Mode=rhfmMatchNone then Exit(False);
  for I:=0 to High(Rules) do if Rules[I].Selector.Matches(Selector) then Exit(Rules[I].Include);
  Result:=PagedInherited(Rules,Mode,Selector)
end;
function TRuneHeaderPagedFacetSelection.StateOf(const Selector:TRuneHeaderPagedFacetSelector):TRuneHeaderPagedFacetRuleState;
var I:Integer;V:Boolean;
begin
  V:=Selected(Selector);
  if Selector.Branch then
    for I:=0 to High(Rules) do if Rules[I].Selector.Under(Selector) and (Rules[I].Include<>V) then Exit(rhprsMixed);
  if V then Result:=rhprsIncluded else Result:=rhprsExcluded
end;
function TRuneHeaderPagedFacetSelection.FiniteStateOf(const Selector:TRuneHeaderPagedFacetSelector;
 const Universe:TRuneHeaderPagedFacetSelectors):TRuneHeaderPagedFacetRuleState;
var I,J,Eligible,Chosen:Integer;HasRule:Boolean;
begin
  Selector.Validate(rhpgCivilDateYmdFinite);
  if (Length(Universe)>RuneHeaderMaxFiniteFacetLeaves) or (Length(Rules)>RuneHeaderMaxFiniteFacetLeaves) or
     not (Mode in [rhfmInclude,rhfmMatchNone]) or ((Mode=rhfmMatchNone) and (Length(Rules)<>0)) then Bad('finite civil state bound/mode');
  for I:=0 to High(Universe) do begin
    Universe[I].Validate(rhpgCivilDateYmdFinite);
    if Universe[I].Branch or ((I>0) and (Universe[I-1].Compare(Universe[I])>=0)) then Bad('finite civil universe canonical leaf order')
  end;
  for I:=0 to High(Rules) do begin
    Rules[I].Selector.Validate(rhpgCivilDateYmdFinite);
    if Rules[I].Selector.Branch or not Rules[I].Include or ((I>0) and (Rules[I-1].Selector.Compare(Rules[I].Selector)>=0)) then Bad('finite civil state rule')
    // Historical selected leaves outside the current universe remain in Rules.
    // Only the displayed current intersection is evaluated; SupportsApply is separate.
  end;
  Eligible:=0;Chosen:=0;
  for I:=0 to High(Universe) do if Universe[I].Matches(Selector) or (Selector.Branch and Universe[I].Under(Selector)) then begin
    Inc(Eligible);HasRule:=False;
    for J:=0 to High(Rules) do if Rules[J].Selector.Matches(Universe[I]) then begin HasRule:=True;Break end;
    if HasRule then Inc(Chosen)
  end;
  if Eligible=0 then Bad('finite civil selector outside universe');
  if Chosen=0 then Exit(rhprsExcluded);
  if Chosen=Eligible then Exit(rhprsIncluded);
  Result:=rhprsMixed
end;
function TRuneHeaderCriterion.Clone:TRuneHeaderCriterion;
begin Result:=Self;Result.Values:=Copy(Values);Result.Facet:=Facet.Clone;Result.PagedFacet:=PagedFacet.Clone end;
procedure TRuneHeaderCriterion.ValidateStoredFacet;
begin
  if not Column.Valid or (OperatorKind<>rhoFacetSet) or (Length(Values)<>0) then Bad('facet criterion shape');
  if Facet.Present=PagedFacet.Present then Bad('exclusive facet criterion');
  if Facet.Present then begin if not PagedFacet.EmptyPayload then Bad('unexpected paged facet payload');Facet.Validate(RuneHeaderFacetKinds,RuneHeaderMaxFacetRules) end
  else begin if not Facet.EmptyPayload then Bad('unexpected flat facet payload');PagedFacet.Validate(rhpgNone,RuneHeaderFacetKinds,RuneHeaderMaxFacetRules) end
end;
function TRuneHeaderCriterion.OperandCount:Integer;
begin if OperatorKind=rhoFacetSet then begin if PagedFacet.Present then Result:=Length(PagedFacet.Rules) else Result:=Length(Facet.Rules) end else Result:=Length(Values) end;
function TRuneHeaderCriterion.OperandTextUnits:Int64;
var I:Integer;
begin
  Result:=0;if OperatorKind=rhoFacetSet then begin if PagedFacet.Present then Exit(PagedFacet.TextUnits);Exit(Facet.TextUnits) end;
  for I:=0 to High(Values) do Inc(Result,Length(Values[I].TextValue))
end;
function TRuneHeaderCriterion.Matches(const Other:TRuneHeaderCriterion):Boolean;
var I:Integer;
begin
  Result:=Column.Matches(Other.Column) and (OperatorKind=Other.OperatorKind) and (Length(Values)=Length(Other.Values)) and Facet.Matches(Other.Facet) and PagedFacet.Matches(Other.PagedFacet);
  if Result then for I:=0 to High(Values) do if not Values[I].Matches(Other.Values[I]) then Exit(False)
end;
procedure TRuneHeaderCriterion.ValidateFor(const Col:TRuneHeaderColumn);
var I,N:Integer;
begin
  if (Ord(OperatorKind)<Ord(Low(TRuneHeaderOperator))) or (Ord(OperatorKind)>Ord(High(TRuneHeaderOperator))) then Bad('invalid filter operator');
  if not Column.Matches(Col.Key) or not (rhcFilter in Col.Capabilities) or not (OperatorKind in Col.Operators) then Bad('filter permission');
  if OperatorKind=rhoFacetSet then begin
    ValidateStoredFacet;
    if not (rhcReadChoices in Col.Capabilities) or Col.ChoiceImmediate or (Col.EntryMode<>rheExplicit) then Bad('facet explicit owner permission');
    if PagedFacet.Present then PagedFacet.Validate(rhpgNone,Col.ValueKinds,RuneHeaderMaxFacetRules) else Facet.Validate(Col.ValueKinds,RuneHeaderMaxFacetRules);Exit
  end;
  if not Facet.EmptyPayload or not PagedFacet.EmptyPayload then Bad('unexpected facet payload');
  N:=Length(Values);
  case OperatorKind of
    rhoBlanks,rhoNonBlanks:if N<>0 then Bad('no operand expected');
    rhoBetween:if N<>2 then Bad('range operand count');
    rhoIn:if (N<1) or (N>RuneHeaderMaxSelection) then Bad('set operand count');
  else if N<>1 then Bad('one operand expected') end;
  for I:=0 to High(Values) do begin
    Values[I].Validate;
    if not (Values[I].Kind in Col.ValueKinds) then Bad('operand kind');
    if (OperatorKind=rhoOwnerRaw) and (Values[I].Kind<>rhsText) then Bad('raw owner grammar requires text');
    if (OperatorKind=rhoOwnerToken) and (Values[I].Kind<>rhsOwnerToken) then Bad('owner token required')
  end
end;
function TRuneHeaderSnapshot.Clone:TRuneHeaderSnapshot;
var I:Integer;
begin
  Result:=Self;Result.Columns:=Copy(Columns);Result.VisibleOrder:=Copy(VisibleOrder);
  Result.Sort:=Copy(Sort);Result.Criteria:=Copy(Criteria);Result.Presets:=Copy(Presets);
  for I:=0 to High(Result.Criteria) do Result.Criteria[I]:=Criteria[I].Clone
end;
function SameColumn(const A,B:TRuneHeaderColumn):Boolean;
begin
  Result:=A.Key.Matches(B.Key) and (A.Caption=B.Caption) and (A.Visible=B.Visible) and
    (A.Mandatory=B.Mandatory) and (A.Eligible=B.Eligible) and (A.FilterActive=B.FilterActive) and
    (A.FilterSummary=B.FilterSummary) and (A.Capabilities=B.Capabilities) and
    (A.HasAssignedWidth=B.HasAssignedWidth) and (A.AssignedWidth=B.AssignedWidth) and
    (A.EffectiveWidth=B.EffectiveWidth) and (A.MinWidth=B.MinWidth) and (A.MaxWidth=B.MaxWidth) and (A.PixelPPI=B.PixelPPI) and
    (A.Operators=B.Operators) and (A.ValueKinds=B.ValueKinds) and (A.EntryMode=B.EntryMode) and
    (A.DelayMs=B.DelayMs) and (A.ChoiceImmediate=B.ChoiceImmediate)
end;
function TRuneHeaderSnapshot.SameState(const Other:TRuneHeaderSnapshot):Boolean;
var I:Integer;
begin
  Result:=Stamp.Matches(Other.Stamp) and (SourceTotal=Other.SourceTotal) and
    (AllowZeroVisible=Other.AllowZeroVisible) and (AllowMultiSort=Other.AllowMultiSort) and
    (OpaqueOwnerSummary=Other.OpaqueOwnerSummary) and (Length(Columns)=Length(Other.Columns)) and
    (Length(VisibleOrder)=Length(Other.VisibleOrder)) and (Length(Sort)=Length(Other.Sort)) and
    (Length(Criteria)=Length(Other.Criteria)) and (Length(Presets)=Length(Other.Presets));
  if not Result then Exit;
  for I:=0 to High(Columns) do if not SameColumn(Columns[I],Other.Columns[I]) then Exit(False);
  for I:=0 to High(VisibleOrder) do if not VisibleOrder[I].Matches(Other.VisibleOrder[I]) then Exit(False);
  for I:=0 to High(Sort) do if not Sort[I].Column.Matches(Other.Sort[I].Column) or (Sort[I].Descending<>Other.Sort[I].Descending) then Exit(False);
  for I:=0 to High(Criteria) do if not Criteria[I].Matches(Other.Criteria[I]) then Exit(False);
  for I:=0 to High(Presets) do if not Presets[I].Key.Matches(Other.Presets[I].Key) or
    (Presets[I].Caption<>Other.Presets[I].Caption) or (Presets[I].Enabled<>Other.Presets[I].Enabled) then Exit(False)
end;
function TRuneHeaderSnapshot.ColumnIndex(const Key:TRuneTableKey):Integer;
var I:Integer;
begin for I:=0 to High(Columns) do if Columns[I].Key.Matches(Key) then Exit(I);Result:=-1 end;
procedure TRuneHeaderSnapshot.Validate;
var I,J,K,TotalOperands:Integer;TextUnits:Int64;
begin
  TotalOperands:=0;TextUnits:=Length(OpaqueOwnerSummary);
  if not Stamp.Valid then Bad('invalid state stamp');
  if (Length(Columns)>RuneHeaderMaxColumns) or (Length(Presets)>RuneHeaderMaxPresets) then Bad('catalog bound');
  ValidateKeys(VisibleOrder,RuneHeaderMaxVisible);BoundText(OpaqueOwnerSummary);
  if (Length(VisibleOrder)=0) and not AllowZeroVisible then Bad('empty visible order');
  for I:=0 to High(Columns) do begin
    Columns[I].Validate;Inc(TextUnits,Length(Columns[I].Caption));Inc(TextUnits,Length(Columns[I].FilterSummary));
    for J:=0 to I-1 do if Columns[I].Key.Matches(Columns[J].Key) then Bad('duplicate column');
    if Columns[I].Visible<>(KeyIndex(VisibleOrder,Columns[I].Key)>=0) then Bad('visible catalog mismatch')
  end;
  for I:=0 to High(VisibleOrder) do if ColumnIndex(VisibleOrder[I])<0 then Bad('unknown visible column');
  if (Length(Sort)>RuneHeaderMaxColumns) or ((Length(Sort)>1) and not AllowMultiSort) or
    (Length(Criteria)>RuneHeaderMaxColumns) then Bad('sort or filter count');
  for I:=0 to High(Sort) do begin
    K:=ColumnIndex(Sort[I].Column);if K<0 then Bad('unknown sort column');
    // Existing authorized read-only sort may be exposed; changing it requires capability.
    for J:=0 to I-1 do if Sort[I].Column.Matches(Sort[J].Column) then Bad('duplicate sort column')
  end;
  for I:=0 to High(Criteria) do begin
    K:=ColumnIndex(Criteria[I].Column);if K<0 then Bad('unknown criterion column');
    if Criteria[I].OperandCount>RuneHeaderMaxSelection-TotalOperands then Bad('aggregate operand bound');
    Inc(TotalOperands,Criteria[I].OperandCount);
    if Criteria[I].OperatorKind=rhoFacetSet then Criteria[I].ValidateStoredFacet
    else Criteria[I].ValidateFor(Columns[K]);
    if not Columns[K].FilterActive then Bad('criterion not marked active');
    Inc(TextUnits,Criteria[I].OperandTextUnits);
    for J:=0 to I-1 do if Criteria[I].Column.Matches(Criteria[J].Column) then Bad('duplicate criterion column')
  end;
  for I:=0 to High(Presets) do begin
    if not Presets[I].Key.Valid then Bad('invalid preset');BoundText(Presets[I].Caption);Inc(TextUnits,Length(Presets[I].Caption));
    for J:=0 to I-1 do if Presets[I].Key.Matches(Presets[J].Key) then Bad('duplicate preset')
  end;
  if TextUnits>RuneHeaderMaxTextUnits then Bad('aggregate text bound')
end;
function TRuneHeaderSnapshot.EligibleCount(OnlyVisible:Boolean):Integer;
var I:Integer;
begin Result:=0;for I:=0 to High(Columns) do if Columns[I].Eligible and
  (rhcVisibility in Columns[I].Capabilities) and (not OnlyVisible or Columns[I].Visible) then Inc(Result) end;
function TRuneHeaderSnapshot.HasVisibleBody:Boolean;
begin Result:=Length(VisibleOrder)>0 end;
function TRuneHeaderOptionPage.Clone:TRuneHeaderOptionPage;
begin Result:=Self;Result.Choices:=Copy(Choices);Result.CommittedKeys:=Copy(CommittedKeys) end;
function TRuneHeaderOptionPage.ChoiceIndex(const Key:TRuneTableKey):Integer;
var I:Integer;
begin for I:=0 to High(Choices) do if Choices[I].Key.Matches(Key) then Exit(I);Result:=-1 end;
procedure TRuneHeaderOptionPage.ValidateFor(const Snapshot:TRuneHeaderSnapshot);
var I,J,K:Integer;TextUnits:Int64;
begin
  TextUnits:=Length(SearchText);
  if not Stamp.Matches(Snapshot.Stamp) then Bad('stale choice page');
  K:=Snapshot.ColumnIndex(Column);if K<0 then Bad('unknown choice column');
  if not (rhcReadChoices in Snapshot.Columns[K].Capabilities) then Bad('choice read denied');
  BoundText(SearchText);ValidateKeys(CommittedKeys,RuneHeaderMaxSelection);
  if (Length(Choices)>RuneHeaderMaxChoices) or (Offset>Total) or (UInt64(Length(Choices))>Total-Offset) then Bad('choice page bounds');
  if Complete and ((Offset<>0) or (UInt64(Length(Choices))<>Total) or (SearchText<>'')) then Bad('incomplete global choice page');
  for I:=0 to High(Choices) do begin
    if not Choices[I].Key.Valid then Bad('choice identity');Choices[I].Value.Validate;BoundText(Choices[I].Caption);
    Inc(TextUnits,Length(Choices[I].Caption));Inc(TextUnits,Length(Choices[I].Value.TextValue));
    if not (Choices[I].Value.Kind in Snapshot.Columns[K].ValueKinds) then Bad('choice value permission');
    if Choices[I].Checked<>(KeyIndex(CommittedKeys,Choices[I].Key)>=0) then Bad('choice checked state mismatch');
    for J:=0 to I-1 do if Choices[I].Key.Matches(Choices[J].Key) then Bad('duplicate choice identity')
  end;
  if TextUnits>RuneHeaderMaxTextUnits then Bad('aggregate choice text bound');
  if Complete then for I:=0 to High(CommittedKeys) do if ChoiceIndex(CommittedKeys[I])<0 then Bad('incomplete selected membership')
end;
function TRuneHeaderAction.Clone:TRuneHeaderAction;
begin Result:=Self;Result.Order:=Copy(Order);Result.Sort:=Copy(Sort);Result.Criterion:=Criterion.Clone end;
procedure TRuneHeaderAction.ValidateFor(const Snapshot:TRuneHeaderSnapshot;const Options:TRuneHeaderOptionPage);
var I,J,K,N:Integer;C:TRuneHeaderColumn;Found:Boolean;TextUnits:Int64;
begin
  if (Ord(Kind)<Ord(Low(TRuneHeaderActionKind))) or (Ord(Kind)>Ord(High(TRuneHeaderActionKind))) then Bad('invalid action ordinal');
  if (Kind<>rhaChoiceDelta) and (ChoicePageToken<>0) then Bad('unexpected option token');
  // Only the selected action payload is legal. Prevent cloning unrelated unbounded arrays.
  if (Kind<>rhaMoveColumn) and (Length(Order)<>0) then Bad('unexpected order');
  if (Kind<>rhaSetSort) and (Length(Sort)<>0) then Bad('unexpected sort');
  if (Kind<>rhaApplyFilter) and ((Length(Criterion.Values)<>0) or Criterion.Column.Valid or not Criterion.Facet.EmptyPayload or not Criterion.PagedFacet.EmptyPayload or (Criterion.OperatorKind=rhoFacetSet)) then Bad('unexpected criterion');
  if (Kind<>rhaSetWidth) and (Width<>0) then Bad('unexpected width');
  if not (Kind in [rhaApplyPreset,rhaChoiceDelta]) and Key.Valid then Bad('unexpected action key');
  if (Kind in [rhaSetEligibleVisibility,rhaMoveColumn,rhaApplyPreset,rhaSetSort]) and Column.Valid then Bad('unexpected column');
  if not (Kind in [rhaSetColumnVisible,rhaSetEligibleVisibility,rhaChoiceDelta]) and Flag then Bad('unexpected flag');
  K:=Snapshot.ColumnIndex(Column);C:=Default(TRuneHeaderColumn);
  if K>=0 then C:=Snapshot.Columns[K];
  case Kind of
    rhaSetColumnVisible:begin
      if (K<0) or not C.Eligible or not (rhcVisibility in C.Capabilities) or (C.Mandatory and not Flag) then Bad('visibility denied');
      if (not Flag) and C.Visible and (Length(Snapshot.VisibleOrder)=1) and not Snapshot.AllowZeroVisible then Bad('last visible column');
      if Flag and not C.Visible and (Length(Snapshot.VisibleOrder)>=RuneHeaderMaxVisible) then Bad('visible column cap')
    end;
    rhaSetEligibleVisibility:begin
      if Snapshot.EligibleCount(False)=0 then Bad('no eligible visibility columns');
      N:=0;
      for I:=0 to High(Snapshot.Columns) do begin
        C:=Snapshot.Columns[I];
        if C.Eligible and (rhcVisibility in C.Capabilities) and not C.Mandatory then begin if Flag then Inc(N) end
        else if C.Visible then Inc(N)
      end;
      if N>RuneHeaderMaxVisible then Bad('visible column cap');
      if (N=0) and not Snapshot.AllowZeroVisible then Bad('last visible column')
    end;
    rhaMoveColumn:begin
      ValidateKeys(Order,RuneHeaderMaxVisible);
      if Length(Order)<>Length(Snapshot.VisibleOrder) then Bad('invalid order size');
      for I:=0 to High(Order) do begin
        K:=Snapshot.ColumnIndex(Order[I]);if K<0 then Bad('unknown reorder key');
        if not Snapshot.Columns[K].Visible then Bad('hidden reorder key');
        if not Order[I].Matches(Snapshot.VisibleOrder[I]) and not (rhcMove in Snapshot.Columns[K].Capabilities) then Bad('fixed order key')
      end
    end;
    rhaSetWidth:begin
      if (K<0) or not (rhcResize in C.Capabilities) or not ValidWidth(Width) or
        (Width<C.MinWidth) or (Width>C.MaxWidth) then Bad('resize denied');
      if C.PixelPPI<>0 then RuneHeaderColumnWidthPixels(C,Width)
    end;
    rhaAutoFit:if (K<0) or not (rhcAutoFit in C.Capabilities) then Bad('autofit denied');
    rhaApplyPreset:begin
      Found:=False;for I:=0 to High(Snapshot.Presets) do if Snapshot.Presets[I].Key.Matches(Key) and Snapshot.Presets[I].Enabled then Found:=True;
      if not Found then Bad('preset denied')
    end;
    rhaSetSort:begin
      if (Length(Sort)>RuneHeaderMaxColumns) or ((Length(Sort)>1) and not Snapshot.AllowMultiSort) then Bad('sort count');
      for I:=0 to High(Sort) do begin
        K:=Snapshot.ColumnIndex(Sort[I].Column);if K<0 then Bad('unknown sort target');
        if not (rhcSort in Snapshot.Columns[K].Capabilities) then begin
          if (I>High(Snapshot.Sort)) or not Sort[I].Column.Matches(Snapshot.Sort[I].Column) or
             (Sort[I].Descending<>Snapshot.Sort[I].Descending) then Bad('sort permission')
        end;
        for J:=0 to I-1 do if Sort[I].Column.Matches(Sort[J].Column) then Bad('duplicate sort target')
      end;
      for I:=0 to High(Snapshot.Sort) do begin
        K:=Snapshot.ColumnIndex(Snapshot.Sort[I].Column);
        if (K<0) or not (rhcSort in Snapshot.Columns[K].Capabilities) then
          if (I>High(Sort)) or not Sort[I].Column.Matches(Snapshot.Sort[I].Column) or
            (Sort[I].Descending<>Snapshot.Sort[I].Descending) then Bad('protected sort term')
      end
    end;
    rhaApplyFilter:begin
      if K<0 then Bad('unknown filter target');Criterion.ValidateFor(C);
      TextUnits:=Criterion.OperandTextUnits;
      if TextUnits>RuneHeaderMaxTextUnits then Bad('aggregate criterion text bound')
    end;
    rhaClearFilter:if (K<0) or not (rhcFilter in C.Capabilities) then Bad('clear denied');
    rhaChoiceDelta:begin
      if (K<0) or not (rhcReadChoices in C.Capabilities) or (rhoFacetSet in C.Operators) or not Options.Column.Matches(Column) then Bad('choice target denied');
      Options.ValidateFor(Snapshot);
      if (ChoicePageToken=0) or (Options.PageToken<>ChoicePageToken) then Bad('stale choice page token');
      if Flag and (Length(Options.CommittedKeys)>=RuneHeaderMaxSelection) then Bad('choice selection cap');
      N:=Options.ChoiceIndex(Key);
      if (N<0) or not Options.Choices[N].Enabled or (Options.Choices[N].Checked=Flag) then Bad('choice delta denied')
    end
  end
end;
end.
