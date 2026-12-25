// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableCellModel;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF}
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
  TRuneTableCellAction = (rtcSelectCell, rtcPress, rtcActivateDouble, rtcActivateEnter, rtcCopy, rtcPressIcon, rtcPressRegion);

  /// <summary>Immutable value copied from a bounded native proposal event.</summary>
  TRuneTableCellProposal = record
    Serial: UInt64;
    Stamp: TRuneTableCellStamp;
    Action: TRuneTableCellAction;
    Cell: TRuneTableCellAddress;
  end;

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
/// <summary>Change only authoritative cell selection at an exact revision.</summary>
function RuneTableCellSelectJson(const Expected: TRuneTableVersion; const Active: TRuneTableActiveCell): string;
/// <summary>Decode a strict, exact source proposal without floating-point conversions.</summary>
function ReadRuneTableCellProposal(const Json: string): TRuneTableCellProposal;
/// <summary>Decode detached state; source data stays separately owned by the application.</summary>
function ReadRuneTableCellState(const Json: string): TRuneTableCellState;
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
  Bad('unknown cell action');Result:=rtcSelectCell
end;

function ReadRuneTableCellProposal(const Json: string): TRuneTableCellProposal;
var D:TRuneBindingJson;N,R,A:TRuneJsonValue;
begin
  D:=TRuneBindingJson.Create(Json);
  try
    N:=D.Root;Shape(N,jkObject,2);R:=N.Field('receipt');Shape(R,jkObject,9);A:=N.Field('action');Shape(A,jkObject,3);
    Result.Serial:=UIntField(R,'serial');Result.Stamp:=ReadStamp(R);
    if (Result.Serial=0) or not Result.Stamp.NativeValid then Bad('invalid rendered receipt identity');
    Result.Action:=ReadAction(Field(A,'op',jkString).Text);
    Result.Cell:=TRuneTableCellAddress.Make(ReadKey(A,'row'),ReadKey(A,'column'))
  finally D.Free end
end;

function DecodeTableCellStateNode(N:TRuneJsonValue;WindowMode:Boolean):TRuneTableCellState;
var V,C:TRuneJsonValue;Selection:TRuneTableSelection;Column:TRuneTableColumn;Extra:Integer;
begin
    Result:=Default(TRuneTableCellState);Shape(N,jkObject);Extra:=Ord(WindowMode);
    if WindowMode then Shape(N.Field('window'),jkObject,4);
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
    end
end;
function ReadRuneTableCellState(const Json:string):TRuneTableCellState;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Json);try Result:=DecodeTableCellStateNode(D.Root,False) finally D.Free end end;
function ReadRuneTableCellWindowStateNode(Node:TRuneJsonValue):TRuneTableCellState;
begin Result:=DecodeTableCellStateNode(Node,True)end;

procedure VerifyRuneTableCellClaim(const Raw: TRuneTableCellClaimV1; const Expected: TRuneTableCellProposal);
var RowBytes,ColumnBytes:UTF8String;I:Integer;S:TRuneTableCellStamp;
begin
  if (Raw.Size<>608) or (Raw.ClaimId=0) or (Raw.Serial<>Expected.Serial) or
    (Raw.Action<>Cardinal(Ord(Expected.Action)+1)) or (Raw.RowLen=0) or (Raw.RowLen>256) or
    (Raw.ColumnLen=0) or (Raw.ColumnLen>256) then Bad('invalid fixed claim');
  S.Version.Generation:=Raw.Generation;S.Version.Revision:=Raw.Revision;S.DataEpoch:=Raw.DataEpoch;
  S.ScopeEpoch:=Raw.ScopeEpoch;S.GeometryEpoch:=Raw.GeometryEpoch;S.Attachment:=Raw.Attachment;
  S.FocusEpoch:=Raw.FocusEpoch;S.SourceEpoch:=Raw.SourceEpoch;
  if not S.Matches(Expected.Stamp) then Bad('claim stamp differs from captured receipt');
  for I:=Integer(Raw.RowLen) to 255 do if Raw.Row[I]<>0 then Bad('nonzero row padding');
  for I:=Integer(Raw.ColumnLen) to 255 do if Raw.Column[I]<>0 then Bad('nonzero column padding');
  // Compare the validated captured UTF-8 bytes directly. No replacement-character
  // decoding, locale conversion, normalization or NUL-terminated truncation.
  RowBytes:=WireEncode(Expected.Cell.RowKey.Wire);
  ColumnBytes:=WireEncode(Expected.Cell.ColumnKey.Wire);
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
