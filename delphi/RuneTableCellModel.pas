// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableCellModel;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}SysUtils, Math, {$ELSE}System.SysUtils, System.Math, {$ENDIF}
  RuneBridge, RuneErrors, RuneBindingJson, RuneTableModel, RuneTableCellPresentation, RuneWireUtf8;

type
  /// <summary>One stable source row and column, never a row ordinal or display string.</summary>
  TRuneTableCellAddress = record
    RowKey, ColumnKey: TRuneTableKey;
    /// <summary>Construct an exact, validated cell identity.</summary>
    class function Make(const ARow, AColumn: TRuneTableKey): TRuneTableCellAddress; static;
    /// <summary>True only when both stable keys were supplied.</summary>
    function Valid: Boolean;
    /// <summary>Compare both identities without numeric coercion.</summary>
    function Matches(const Other: TRuneTableCellAddress): Boolean;
  end;

  /// <summary>Explicit nullable active cell. Default means no selection.</summary>
  TRuneTableActiveCell = record
    Present: Boolean;
    Cell: TRuneTableCellAddress;
    /// <summary>Clear cell selection.</summary>
    class function None: TRuneTableActiveCell; static;
    /// <summary>Select one exact cell in the current authoritative page.</summary>
    class function Select(const Value: TRuneTableCellAddress): TRuneTableActiveCell; static;
  end;

  /// <summary>Opt in to distinct release actions, double activation, Enter and owner copy.</summary>
  /// <remarks>Initial mode is read-only. Owner copy writes the clipboard explicitly;
  /// Rune never copies cached display strings or treats selection as an activation.</remarks>
  TRuneTableCellCapabilities = record
    Press, DoubleClick, Enter, CopyCell: Boolean;
    /// <summary>Start with ordinary single cell presses, all extra operations disabled.</summary>
    class function ReadOnlyPress: TRuneTableCellCapabilities; static;
  end;

  /// <summary>Exact owner data, rendered geometry, native attachment, focus and source incarnation.</summary>
  TRuneTableCellStamp = record
    Version: TRuneTableVersion;
    DataEpoch, ScopeEpoch, GeometryEpoch, Attachment, FocusEpoch, SourceEpoch: UInt64;
    /// <summary>Compare every identity, including selection revision.</summary>
    function Matches(const Other: TRuneTableCellStamp): Boolean;
    /// <summary>True for a live rendered native receipt, not a headless snapshot.</summary>
    function NativeValid: Boolean;
  end;

  /// <summary>Distinct owner actions. Icon and leading-band releases are pointer-only, never body press/double.</summary>
  TRuneTableCellAction = (rtcSelectCell, rtcPress, rtcActivateDouble, rtcActivateEnter, rtcCopy, rtcPressIcon, rtcPressRegion, rtcOpenHeaderFilter);

  /// <summary>Immutable value copied from a bounded native proposal event.</summary>
  TRuneTableCellProposal = record
    Serial: UInt64;
    Stamp: TRuneTableCellStamp;
    Action: TRuneTableCellAction;
    /// <summary>Valid only for body actions 1..7.</summary>
    Cell: TRuneTableCellAddress;
    /// <summary>Column-only local view action 8; no row key or source data.</summary>
    HeaderColumn:TRuneTableKey;
  end;

  /// <summary>Stable column keys for local header filter affordances, independent of body rows.</summary>
  TRuneTableCellHeaderColumns=array of TRuneTableKey;

  /// <summary>Authoritative cell state, input eligibility, and detached display data.</summary>
  TRuneTableCellState = record
    Stamp: TRuneTableCellStamp;
    Active: TRuneTableActiveCell;
    Capabilities: TRuneTableCellCapabilities;
    Interactive, Presented, Busy: Boolean;
    PendingSerial, AcceptedFirst: UInt64;
    Data: TRuneTableSnapshot;
    /// <summary>Detached optional artwork, sparse decoration and explicit row heights.</summary>
    Presentation: TRuneTableCellPresentation;
    /// <summary>Actual current fully contained header glyphs, in body column
    /// order. Empty is no actual header Drawn proof, even with authored metadata.</summary>
    HeaderFilterPresented:TRuneTableCellHeaderColumns;
  end;

  /// <summary>Result of a claimed source command, independent of transport errors.</summary>
  TRuneTableCellSourceStatus = (rtcsNoEffect, rtcsCommitted, rtcsIndeterminate);
  /// <summary>Publication result, including stale/retired view and a nonterminal commit marker.</summary>
  TRuneTableCellViewStatus = (rtcvUnchanged, rtcvSynchronized, rtcvRetired, rtcvPending);
  /// <summary>Typed claim completion. Committed or indeterminate commands must never be replayed.</summary>
  TRuneTableCellOutcome = record
    Terminal: Boolean;
    SourceStatus: TRuneTableCellSourceStatus;
    ViewStatus: TRuneTableCellViewStatus;
    Version: TRuneTableVersion;
    ClaimId: UInt64;
  end;

/// <summary>Enable exact read-only cell mode on an already-installed owner table.</summary>
function RuneTableCellEnableJson(const Expected: TRuneTableVersion; SourceEpoch: UInt64;
  const Capabilities: TRuneTableCellCapabilities; const Active: TRuneTableActiveCell): string;
/// <summary>Replace the complete finite page, with a separately owned active cell.</summary>
function RuneTableCellReplaceJson(const Expected: TRuneTableVersion; SourceEpoch: UInt64;
  const Data: TRuneTableSnapshot; const Active: TRuneTableActiveCell): string;
/// <summary>Enable owner cell mode with optional immutable presentation, validated against the current page natively.</summary>
function RuneTableCellEnablePresentedJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Capabilities:TRuneTableCellCapabilities;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):string;
/// <summary>Replace the complete page and immutable presentation; omission clears old artwork.</summary>
function RuneTableCellReplacePresentedJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):string;
/// <summary>Optional complete row-capability mask within the same snapshot CAS.</summary>
function RuneTableCellReplaceCapabilitiesJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Capabilities:TRuneTableCellCapabilities):string;
/// <summary>Build one exact-version replacement of the source page, active cell, presentation and complete capability mask.</summary>
function RuneTableCellReplacePresentedCapabilitiesJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Presentation:TRuneTableCellPresentation;
  const Capabilities:TRuneTableCellCapabilities):string;
/// <summary>Change only authoritative cell selection at an exact revision.</summary>
function RuneTableCellSelectJson(const Expected: TRuneTableVersion; const Active: TRuneTableActiveCell): string;
/// <summary>Decode a strict, exact source proposal without floating-point conversions.</summary>
function ReadRuneTableCellProposal(const Json: string): TRuneTableCellProposal;
/// <summary>Decode detached state; source data stays separately owned by the application.</summary>
function ReadRuneTableCellState(const Json: string): TRuneTableCellState;
/// <summary>Test a detached exact, disarmed empty finite owner-cell model; no native or rendering authority.</summary>
/// <remarks>Zero columns and rows, no active cell, sort, artwork or outstanding action. Expected data
/// and source epochs are the owner's exact current publication, not ordinals or inferred selection.
/// The result alone says nothing about whether a native surface has drawn.</remarks>
function RuneTableCellPassiveEmptyMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64):Boolean;
/// <summary>Test exact detached no-row model with a nonempty complete visible body schema and exact sort.</summary>
/// <remarks>ExpectedData is the owner's actual independently captured body snapshot, with zero rows,
/// complete ordered noneditable columns and the same optional body sort indicator. Model evidence only;
/// owner keeps any additional hidden/multi-sort criteria in its independent authoritative state.</remarks>
function RuneTableCellPassiveNoRowsMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  const ExpectedData:TRuneTableSnapshot):Boolean;
/// <summary>Check exact named actual glyph membership, not authored metadata alone.</summary>
function RuneTableCellHasPresentedHeaderFilter(const State:TRuneTableCellState;const Column:TRuneTableKey):Boolean;
/// <summary>Exact current idle header-only model, zero body rows and all four
/// row capabilities false; complete owner schema and actual Drawn glyphs.
/// No adapter/source/physical input authority from the model alone.</summary>
function RuneTableCellHeaderOnlyMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  const ExpectedData:TRuneTableSnapshot):Boolean;
/// <summary>Decode the same exact cell fields plus one separately validated window header.</summary>
function ReadRuneTableCellWindowStateNode(Node:TRuneJsonValue):TRuneTableCellState;
/// <summary>Check the fixed native claim against the exact captured proposal.</summary>
procedure VerifyRuneTableCellClaim(const Raw: TRuneTableCellClaimV1; const Expected: TRuneTableCellProposal);
/// <summary>Decode the exact fixed native terminal/nonterminal outcome.</summary>
function ReadRuneTableCellOutcome(const Raw: TRuneTableCellReplyV1; ClaimId: UInt64): TRuneTableCellOutcome;
/// <summary>Encode an exact selection acknowledgement for a claimed action.</summary>
function RuneTableCellAcceptJson(const Proposal: TRuneTableCellProposal): string;

implementation

procedure Bad(const Why: string);
begin
  raise ERuneProtocolError.Create('Owner cell: ' + Why)
end;

function BoolWire(Value: Boolean): string;
begin
  if Value then Result := 'true' else Result := 'false'
end;

class function TRuneTableCellAddress.Make(const ARow, AColumn: TRuneTableKey): TRuneTableCellAddress;
begin
  if not ARow.Valid or not AColumn.Valid then Bad('invalid stable cell identity');
  Result.RowKey := ARow; Result.ColumnKey := AColumn
end;

function TRuneTableCellAddress.Valid: Boolean;
begin Result := RowKey.Valid and ColumnKey.Valid end;

function TRuneTableCellAddress.Matches(const Other: TRuneTableCellAddress): Boolean;
begin Result := RowKey.Matches(Other.RowKey) and ColumnKey.Matches(Other.ColumnKey) end;

class function TRuneTableActiveCell.None: TRuneTableActiveCell;
begin Result := Default(TRuneTableActiveCell) end;

class function TRuneTableActiveCell.Select(const Value: TRuneTableCellAddress): TRuneTableActiveCell;
begin
  if not Value.Valid then Bad('invalid active cell');
  Result.Present := True; Result.Cell := Value
end;

class function TRuneTableCellCapabilities.ReadOnlyPress: TRuneTableCellCapabilities;
begin Result := Default(TRuneTableCellCapabilities); Result.Press := True end;

function TRuneTableCellStamp.Matches(const Other: TRuneTableCellStamp): Boolean;
begin
  Result := Version.Matches(Other.Version) and (DataEpoch=Other.DataEpoch) and
    (ScopeEpoch=Other.ScopeEpoch) and (GeometryEpoch=Other.GeometryEpoch) and
    (Attachment=Other.Attachment) and (FocusEpoch=Other.FocusEpoch) and (SourceEpoch=Other.SourceEpoch)
end;

function TRuneTableCellStamp.NativeValid: Boolean;
begin
  Result := Version.Valid and (DataEpoch<>0) and (ScopeEpoch<>0) and
    (GeometryEpoch<>0) and (Attachment<>0) and (FocusEpoch<>0) and (SourceEpoch<>0)
end;

function VersionWire(const Version: TRuneTableVersion): string;
begin
  if not Version.Valid then Bad('invalid version');
  Result := '{"generation":'+string(UIntToStr(Version.Generation))+',"revision":'+string(UIntToStr(Version.Revision))+'}'
end;

function CellWire(const Cell: TRuneTableCellAddress): string;
begin
  if not Cell.Valid then Bad('invalid cell');
  Result := '{"row":'+RuneBindingQuote(Cell.RowKey.Wire)+',"column":'+RuneBindingQuote(Cell.ColumnKey.Wire)+'}'
end;

function ActiveWire(const Active: TRuneTableActiveCell): string;
begin
  if Active.Present then Result := CellWire(Active.Cell) else Result := 'null'
end;

function RuneTableCellEnableJson(const Expected: TRuneTableVersion; SourceEpoch: UInt64;
  const Capabilities: TRuneTableCellCapabilities; const Active: TRuneTableActiveCell): string;
begin
  if (SourceEpoch=0) or (Capabilities.DoubleClick and not Capabilities.Press) then Bad('invalid source incarnation or capability');
  Result := '{"op":"enable","expected":'+VersionWire(Expected)+',"source_epoch":'+string(UIntToStr(SourceEpoch))+
    ',"capabilities":{"press":'+BoolWire(Capabilities.Press)+',"double":'+BoolWire(Capabilities.DoubleClick)+
    ',"enter":'+BoolWire(Capabilities.Enter)+',"copy":'+BoolWire(Capabilities.CopyCell)+'},"active":'+ActiveWire(Active)+'}'
end;

function RuneTableCellReplaceJson(const Expected: TRuneTableVersion; SourceEpoch: UInt64;
  const Data: TRuneTableSnapshot; const Active: TRuneTableActiveCell): string;
begin
  if SourceEpoch=0 then Bad('source incarnation must be nonzero');
  Result := '{"op":"replace_data","expected":'+VersionWire(Expected)+',"source_epoch":'+string(UIntToStr(SourceEpoch))+
    ',"snapshot":'+RuneTableCellDataJson(Data, Active.Cell.RowKey, Active.Cell.ColumnKey, Active.Present)+'}'
end;

function AddPresentation(const Plain:string;const Presentation:TRuneTableCellPresentation;Nested:Boolean):string;
const MaxWire=16*1024*1024;
var P: string;Cut,Bytes,Extra:Integer;
begin
  if not Presentation.Present then Exit(Plain);
  P:=Presentation.ToJson;
  Bytes:=Length(WireEncode(Plain)); Extra:=Length(WireEncode(P))+Length(',"presentation":');
  if (Bytes>=MaxWire) or (Extra>=MaxWire-Bytes) then Bad('combined presentation exceeds the bounded UTF-8 envelope');
  Cut:=1;if Nested then Cut:=2;
  Result:=Copy(Plain,1,Length(Plain)-Cut)+',"presentation":'+P+Copy(Plain,Length(Plain)-Cut+1,Cut)
end;

function RuneTableCellEnablePresentedJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Capabilities:TRuneTableCellCapabilities;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):string;
var C:TRuneTableCellDecoration;
begin
  if not Capabilities.Press then
    for C in Presentation.Cells do if C.IconAction or C.BandAction then Bad('source action requires press capability');
  Result:=AddPresentation(RuneTableCellEnableJson(Expected,SourceEpoch,Capabilities,Active),Presentation,False)
end;

function RuneTableCellReplacePresentedJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):string;
begin
  // Membership and accessible names are checked locally; actual enabled
  // capabilities and the combined retained assets are authoritative natively.
  Presentation.ValidateFor(Data,True);
  Result:=AddPresentation(RuneTableCellReplaceJson(Expected,SourceEpoch,Data,Active),Presentation,True)
end;

function AddReplaceCapabilities(const Plain:string;const Capabilities:TRuneTableCellCapabilities):string;
const MaxWire=16*1024*1024;
begin
  if Capabilities.DoubleClick and not Capabilities.Press then Bad('invalid row capabilities');
  Result:=Copy(Plain,1,Length(Plain)-1)+',"capabilities":{"press":'+BoolWire(Capabilities.Press)+
    ',"double":'+BoolWire(Capabilities.DoubleClick)+',"enter":'+BoolWire(Capabilities.Enter)+
    ',"copy":'+BoolWire(Capabilities.CopyCell)+'}}';
  if Length(WireEncode(Result))>=MaxWire then Bad('row capability replacement wire limit')
end;
function RuneTableCellReplaceCapabilitiesJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Capabilities:TRuneTableCellCapabilities):string;
begin Result:=AddReplaceCapabilities(RuneTableCellReplaceJson(Expected,SourceEpoch,Data,Active),Capabilities)end;
function RuneTableCellReplacePresentedCapabilitiesJson(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Presentation:TRuneTableCellPresentation;
  const Capabilities:TRuneTableCellCapabilities):string;
begin
  Presentation.ValidateFor(Data,Capabilities.Press);
  Result:=AddReplaceCapabilities(AddPresentation(RuneTableCellReplaceJson(Expected,SourceEpoch,Data,Active),Presentation,True),Capabilities)
end;

function RuneTableCellSelectJson(const Expected: TRuneTableVersion; const Active: TRuneTableActiveCell): string;
begin Result := '{"op":"select","expected":'+VersionWire(Expected)+',"active":'+ActiveWire(Active)+'}' end;

procedure Shape(N: TRuneJsonValue; Kind: TRuneJsonKind; Count: Integer = -1);
begin if (N=nil) or (N.Kind<>Kind) or ((Count>=0) and (N.Count<>Count)) then Bad('unexpected JSON shape') end;
function Field(N: TRuneJsonValue; const Name: string; Kind: TRuneJsonKind): TRuneJsonValue;
begin if N=nil then Bad('missing object'); Result:=N.Field(Name);Shape(Result,Kind) end;
function UIntField(N: TRuneJsonValue; const Name: string): UInt64;
begin Result:=RuneBindingUInt(Field(N,Name,jkNumber)) end;
function BoolField(N: TRuneJsonValue; const Name: string): Boolean;
begin Result:=Field(N,Name,jkBoolean).Text='true' end;
function OptionalUInt(N: TRuneJsonValue; const Name: string): UInt64;
var V:TRuneJsonValue;
begin V:=N.Field(Name);if V=nil then Bad('missing '+Name);if V.Kind=jkNull then Exit(0);Result:=RuneBindingUInt(V);if Result=0 then Bad('zero optional identity') end;
function ReadKey(N:TRuneJsonValue;const Name:string):TRuneTableKey;
begin
  try Result:=TRuneTableKey.FromWire(Field(N,Name,jkString).Text)
  except on E:ERuneTableModelError do Bad(string(E.Message)) end
end;
function ReadCell(N: TRuneJsonValue): TRuneTableCellAddress;
begin Shape(N,jkObject,2);Result:=TRuneTableCellAddress.Make(ReadKey(N,'row'),ReadKey(N,'column')) end;
function ReadActive(N: TRuneJsonValue): TRuneTableActiveCell;
begin if N=nil then Bad('missing active cell');if N.Kind=jkNull then Exit(TRuneTableActiveCell.None);Result:=TRuneTableActiveCell.Select(ReadCell(N)) end;
function ReadStamp(N: TRuneJsonValue): TRuneTableCellStamp;
begin
  Result.Version.Generation:=UIntField(N,'generation');Result.Version.Revision:=UIntField(N,'revision');
  Result.DataEpoch:=UIntField(N,'data_epoch');Result.ScopeEpoch:=UIntField(N,'scope_epoch');
  Result.GeometryEpoch:=UIntField(N,'geometry_epoch');Result.Attachment:=UIntField(N,'attachment');
  Result.FocusEpoch:=UIntField(N,'focus_epoch');Result.SourceEpoch:=UIntField(N,'source_epoch');
  if not Result.Version.Valid or (Result.DataEpoch=0) or (Result.SourceEpoch=0) then Bad('invalid source stamp');
  if (Result.ScopeEpoch<>0) or (Result.GeometryEpoch<>0) or (Result.Attachment<>0) or (Result.FocusEpoch<>0) then
    if not Result.NativeValid then Bad('partial native scope identity')
end;
function ReadAction(const Value: string): TRuneTableCellAction;
begin
  if Value='select_cell' then Exit(rtcSelectCell);
  if Value='press' then Exit(rtcPress);
  if Value='activate_double' then Exit(rtcActivateDouble);
  if Value='activate_enter' then Exit(rtcActivateEnter);
  if Value='copy' then Exit(rtcCopy);
  if Value='press_icon' then Exit(rtcPressIcon);
  if Value='press_region' then Exit(rtcPressRegion);
  if Value='open_header_filter' then Exit(rtcOpenHeaderFilter);
  Bad('unknown cell action');Result:=rtcSelectCell
end;

function ReadRuneTableCellProposal(const Json: string): TRuneTableCellProposal;
var D:TRuneBindingJson;N,R,A:TRuneJsonValue;
begin
  D:=TRuneBindingJson.Create(Json);
  try
    Result:=Default(TRuneTableCellProposal);
    N:=D.Root;Shape(N,jkObject,2);R:=N.Field('receipt');Shape(R,jkObject,9);A:=N.Field('action');Shape(A,jkObject);
    Result.Serial:=UIntField(R,'serial');Result.Stamp:=ReadStamp(R);
    if (Result.Serial=0) or not Result.Stamp.NativeValid then Bad('invalid rendered receipt identity');
    Result.Action:=ReadAction(Field(A,'op',jkString).Text);
    if Result.Action=rtcOpenHeaderFilter then begin Shape(A,jkObject,2);Result.HeaderColumn:=ReadKey(A,'column');
      if A.Field('row')<>nil then Bad('header filter has no row')
    end else begin Shape(A,jkObject,3);Result.Cell:=TRuneTableCellAddress.Make(ReadKey(A,'row'),ReadKey(A,'column')) end
  finally D.Free end
end;

function DecodeTableCellStateNode(N:TRuneJsonValue;WindowMode:Boolean):TRuneTableCellState;
var V,C,H:TRuneJsonValue;Selection:TRuneTableSelection;Column:TRuneTableColumn;Extra,I,Idx,Last:Integer;
    Key:TRuneTableKey;F:TRuneTableCellHeaderFilter;Found:Boolean;
begin
    Result:=Default(TRuneTableCellState);Shape(N,jkObject);Extra:=Ord(WindowMode);
    if WindowMode then Shape(N.Field('window'),jkObject,4);
    H:=N.Field('header_filter_presented');
    if H<>nil then begin if WindowMode then Bad('header Drawn in unsupported owner window');Inc(Extra) end;
    if N.Field('presentation')=nil then Shape(N,jkObject,11+Extra) else Shape(N,jkObject,12+Extra);
    V:=N.Field('stamp');Shape(V,jkObject,8);Result.Stamp:=ReadStamp(V);
    Result.Active:=ReadActive(N.Field('active'));C:=N.Field('capabilities');Shape(C,jkObject,4);
    Result.Capabilities.Press:=BoolField(C,'press');Result.Capabilities.DoubleClick:=BoolField(C,'double');
    Result.Capabilities.Enter:=BoolField(C,'enter');Result.Capabilities.CopyCell:=BoolField(C,'copy');
    if Result.Capabilities.DoubleClick and not Result.Capabilities.Press then Bad('invalid capabilities');
    Result.Interactive:=BoolField(N,'interactive');Result.Presented:=BoolField(N,'presented');Result.Busy:=BoolField(N,'busy');
    Result.PendingSerial:=OptionalUInt(N,'pending');Result.AcceptedFirst:=OptionalUInt(N,'accepted_first');
    if (Result.Interactive or Result.Presented) and not Result.Stamp.NativeValid then Bad('invalid native state');
    if Result.Active.Present then Selection:=TRuneTableSelection.Select(Result.Active.Cell.RowKey)
    else Selection:=TRuneTableSelection.Clear;
    if Result.Presented and not Result.Interactive then Bad('presented state is not interactive');
    try Result.Data:=ReadRuneTableData(N,Selection)
    except on E:ERuneTableModelError do Bad(string(E.Message)) end;
    for Column in Result.Data.Columns do if Column.Editable then Bad('owner cell mode is read-only');
    if Result.Active.Present and (Result.Data.ColumnIndex(Result.Active.Cell.ColumnKey)<0) then Bad('active column absent from page');
    V:=N.Field('presentation');
    if V=nil then Result.Presentation:=TRuneTableCellPresentation.None
    else begin
      Result.Presentation:=ReadRuneTableCellPresentation(V);
      Result.Presentation.ValidateFor(Result.Data,Result.Capabilities.Press)
    end;
    if H<>nil then
    begin
      Shape(H,jkArray);if (H.Count=0)or(H.Count>64)or not Result.Interactive or not Result.Presented then Bad('invalid header Drawn membership');
      SetLength(Result.HeaderFilterPresented,H.Count);Last:=-1;
      for I:=0 to H.Count-1 do
      begin
        V:=H.Child(I);Shape(V,jkString);
        try Key:=TRuneTableKey.FromWire(V.Text) except on E:ERuneTableModelError do Bad(string(E.Message))end;
        Idx:=Result.Data.ColumnIndex(Key);Found:=False;
        for F in Result.Presentation.HeaderFilters do if F.ColumnKey.Matches(Key)then Found:=True;
        if not Found or(Idx<=Last)then Bad('unknown duplicate or out-of-order header Drawn key');
        Result.HeaderFilterPresented[I]:=Key;Last:=Idx
      end
    end
end;
function ReadRuneTableCellState(const Json:string):TRuneTableCellState;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Json);try Result:=DecodeTableCellStateNode(D.Root,False) finally D.Free end end;
function ReadRuneTableCellWindowStateNode(Node:TRuneJsonValue):TRuneTableCellState;
begin Result:=DecodeTableCellStateNode(Node,True)end;

function PassiveNoRowsBaseMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64):Boolean;
begin
  Result:=Expected.Valid and (ExpectedDataEpoch<>0) and (ExpectedSourceEpoch<>0)
    and State.Stamp.Version.Matches(Expected)
    and (State.Stamp.DataEpoch=ExpectedDataEpoch) and (State.Stamp.SourceEpoch=ExpectedSourceEpoch)
    and not State.Interactive and not State.Presented and not State.Busy
    and (State.PendingSerial=0) and (State.AcceptedFirst=0)
    and not State.Active.Present and not State.Active.Cell.RowKey.Valid and not State.Active.Cell.ColumnKey.Valid
    and (Length(State.Data.Rows)=0)
    and (State.Data.Selection.Kind=rtsClear) and not State.Data.Selection.Key.Valid
    and (Length(State.Presentation.Assets)=0) and (Length(State.Presentation.RowHeights)=0)
    and (Length(State.Presentation.Cells)=0) and (Length(State.Presentation.HeaderFilters)=0) and (Length(State.HeaderFilterPresented)=0)
end;

function RuneTableCellPassiveEmptyMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64):Boolean;
begin
  Result:=PassiveNoRowsBaseMatches(State,Expected,ExpectedDataEpoch,ExpectedSourceEpoch)
    and (Length(State.Data.Columns)=0) and not State.Data.Sort.Present
    and not State.Data.Sort.Key.Valid and not State.Data.Sort.Descending
end;

function ExactNoRowsSchemaMatches(const Data,ExpectedData:TRuneTableSnapshot):Boolean;
var I,J:Integer;Actual,Desired:TRuneTableColumn;
begin
  Result:=False;
  if Length(Data.Rows)<>0 then Exit;
  if (Length(ExpectedData.Rows)<>0) or (Length(ExpectedData.Columns)=0)
    or (Length(ExpectedData.Columns)>64) or (Length(Data.Columns)<>Length(ExpectedData.Columns))
    or (ExpectedData.Selection.Kind<>rtsClear) or ExpectedData.Selection.Key.Valid then Exit;
  for I:=0 to High(ExpectedData.Columns) do begin
    Actual:=Data.Columns[I];Desired:=ExpectedData.Columns[I];
    if not Actual.Key.Valid or not Desired.Key.Valid or not Actual.Key.Matches(Desired.Key)
      or (Actual.Caption<>Desired.Caption) or IsNan(Actual.Width) or IsInfinite(Actual.Width)
      or IsNan(Desired.Width) or IsInfinite(Desired.Width) or (Actual.Width<28) or (Actual.Width>4096)
      or (Actual.Width<>Desired.Width) or Actual.Editable or Desired.Editable then Exit;
    for J:=0 to I-1 do if Desired.Key.Matches(ExpectedData.Columns[J].Key) then Exit
  end;
  if Data.Sort.Present<>ExpectedData.Sort.Present then Exit;
  if ExpectedData.Sort.Present then begin
    if not ExpectedData.Sort.Key.Valid or (ExpectedData.ColumnIndex(ExpectedData.Sort.Key)<0)
      or not Data.Sort.Key.Matches(ExpectedData.Sort.Key)
      or (Data.Sort.Descending<>ExpectedData.Sort.Descending) then Exit
  end else if ExpectedData.Sort.Key.Valid or ExpectedData.Sort.Descending
    or Data.Sort.Key.Valid or Data.Sort.Descending then Exit;
  Result:=True
end;

function RuneTableCellPassiveNoRowsMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  const ExpectedData:TRuneTableSnapshot):Boolean;
begin
  Result:=PassiveNoRowsBaseMatches(State,Expected,ExpectedDataEpoch,ExpectedSourceEpoch) and ExactNoRowsSchemaMatches(State.Data,ExpectedData)
end;

function RuneTableCellHasPresentedHeaderFilter(const State:TRuneTableCellState;const Column:TRuneTableKey):Boolean;
var K:TRuneTableKey;F:TRuneTableCellHeaderFilter;Drawn,Eligible:Boolean;
begin
  Drawn:=False;Eligible:=False;
  if not Column.Valid or not State.Interactive or not State.Presented or not State.Stamp.NativeValid or (State.Data.ColumnIndex(Column)<0)then Exit(False);
  for K in State.HeaderFilterPresented do if K.Matches(Column)then Drawn:=True;
  for F in State.Presentation.HeaderFilters do if F.ColumnKey.Matches(Column)then Eligible:=True;
  Result:=Drawn and Eligible
end;

function RuneTableCellHeaderOnlyMatches(const State:TRuneTableCellState;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  const ExpectedData:TRuneTableSnapshot):Boolean;
var K:TRuneTableKey;Last,Idx:Integer;
begin
  Result:=False;
  if not Expected.Valid or(ExpectedDataEpoch=0)or(ExpectedSourceEpoch=0)or
    not State.Stamp.Version.Matches(Expected)or(State.Stamp.DataEpoch<>ExpectedDataEpoch)or(State.Stamp.SourceEpoch<>ExpectedSourceEpoch)or
    not State.Stamp.NativeValid or not State.Interactive or not State.Presented or State.Busy or
    (State.PendingSerial<>0)or(State.AcceptedFirst<>0)or State.Active.Present or State.Active.Cell.RowKey.Valid or State.Active.Cell.ColumnKey.Valid or
    State.Capabilities.Press or State.Capabilities.DoubleClick or State.Capabilities.Enter or State.Capabilities.CopyCell or
    (State.Data.Selection.Kind<>rtsClear)or State.Data.Selection.Key.Valid or
    (Length(State.Presentation.Assets)<>0)or(Length(State.Presentation.RowHeights)<>0)or(Length(State.Presentation.Cells)<>0)or
    (Length(State.HeaderFilterPresented)=0)or(Length(State.HeaderFilterPresented)>64)or not ExactNoRowsSchemaMatches(State.Data,ExpectedData)then Exit;
  Last:=-1;
  for K in State.HeaderFilterPresented do
  begin
    Idx:=State.Data.ColumnIndex(K);
    if (Idx<=Last)or not RuneTableCellHasPresentedHeaderFilter(State,K)then Exit;
    Last:=Idx
  end;
  Result:=True
end;

procedure VerifyRuneTableCellClaim(const Raw: TRuneTableCellClaimV1; const Expected: TRuneTableCellProposal);
var RowBytes,ColumnBytes:UTF8String;I:Integer;S:TRuneTableCellStamp;
begin
  if (Raw.Size<>608) or (Raw.ClaimId=0) or (Raw.Serial<>Expected.Serial) or
    (Raw.Action<>Cardinal(Ord(Expected.Action)+1)) or (Raw.RowLen>256) or
    (Raw.ColumnLen=0) or (Raw.ColumnLen>256) then Bad('invalid fixed claim');
  if Expected.Action=rtcOpenHeaderFilter then begin
    if (Raw.RowLen<>0) or not Expected.HeaderColumn.Valid or Expected.Cell.RowKey.Valid or Expected.Cell.ColumnKey.Valid then Bad('invalid header-only claim')
  end else if (Raw.RowLen=0) or not Expected.Cell.Valid or Expected.HeaderColumn.Valid then Bad('invalid body claim');
  S.Version.Generation:=Raw.Generation;S.Version.Revision:=Raw.Revision;S.DataEpoch:=Raw.DataEpoch;
  S.ScopeEpoch:=Raw.ScopeEpoch;S.GeometryEpoch:=Raw.GeometryEpoch;S.Attachment:=Raw.Attachment;
  S.FocusEpoch:=Raw.FocusEpoch;S.SourceEpoch:=Raw.SourceEpoch;
  if not S.Matches(Expected.Stamp) then Bad('claim stamp differs from captured receipt');
  for I:=Integer(Raw.RowLen) to 255 do if Raw.Row[I]<>0 then Bad('nonzero row padding');
  for I:=Integer(Raw.ColumnLen) to 255 do if Raw.Column[I]<>0 then Bad('nonzero column padding');
  // Compare the validated captured UTF-8 bytes directly. No replacement-character
  // decoding, locale conversion, normalization or NUL-terminated truncation.
  if Expected.Action=rtcOpenHeaderFilter then begin RowBytes:='';ColumnBytes:=WireEncode(Expected.HeaderColumn.Wire) end
  else begin RowBytes:=WireEncode(Expected.Cell.RowKey.Wire);ColumnBytes:=WireEncode(Expected.Cell.ColumnKey.Wire) end;
  if (Cardinal(Length(RowBytes))<>Raw.RowLen) or (Cardinal(Length(ColumnBytes))<>Raw.ColumnLen) then Bad('claim key length differs');
  for I:=0 to Integer(Raw.RowLen)-1 do if Raw.Row[I]<>Byte(RowBytes[I+1]) then Bad('claim row differs');
  for I:=0 to Integer(Raw.ColumnLen)-1 do if Raw.Column[I]<>Byte(ColumnBytes[I+1]) then Bad('claim column differs')
end;

function ReadRuneTableCellOutcome(const Raw: TRuneTableCellReplyV1; ClaimId: UInt64): TRuneTableCellOutcome;
begin
  if (Raw.Size<>40) or (ClaimId=0) or (Raw.ClaimId<>ClaimId) or (Raw.Terminal>1) or
    (Raw.SourceStatus>2) or (Raw.ViewStatus>3) or (Raw.Generation=0) or (Raw.Revision=0) then Bad('invalid fixed reply');
  Result.Terminal:=Raw.Terminal<>0;Result.SourceStatus:=TRuneTableCellSourceStatus(Raw.SourceStatus);
  Result.ViewStatus:=TRuneTableCellViewStatus(Raw.ViewStatus);Result.Version.Generation:=Raw.Generation;
  Result.Version.Revision:=Raw.Revision;Result.ClaimId:=Raw.ClaimId;
  if Result.Terminal then begin if Result.ViewStatus=rtcvPending then Bad('terminal reply cannot remain pending') end
  else if (Result.SourceStatus<>rtcsCommitted) or (Result.ViewStatus<>rtcvPending) then Bad('invalid nonterminal commit marker')
end;

function RuneTableCellAcceptJson(const Proposal: TRuneTableCellProposal): string;
begin
  if not (Proposal.Action in [rtcSelectCell,rtcPress,rtcPressIcon,rtcPressRegion]) then Bad('selection acknowledgement requires select or an exact pointer press');
  Result:='{"op":"accept_selection","expected":'+VersionWire(Proposal.Stamp.Version)+',"active":'+CellWire(Proposal.Cell)+'}'
end;
end.
