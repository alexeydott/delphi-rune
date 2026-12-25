// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableModel;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils, Math, Generics.Collections,
{$ELSE}
  System.SysUtils, System.Math, System.Generics.Collections,
{$ENDIF}
  RuneErrors, RuneBindingJson, RuneWireUtf8;

type
  /// <summary>A source-owned table snapshot or stable key is invalid.</summary>
  ERuneTableModelError = class(ERuneError);

  /// <summary>Opaque generation and revision of one installed owner table.</summary>
  TRuneTableVersion = record
    Generation, Revision: UInt64;
    /// <summary>Compare both version fields exactly, without numeric coercion.</summary>
    function Matches(const Other: TRuneTableVersion): Boolean;
    /// <summary>True only for a nonzero generation and revision.</summary>
    function Valid: Boolean;
  end;

  /// <summary>An exact stable row or column ID; never a row ordinal or display caption.</summary>
  /// <remarks>Signed and unsigned keys occupy separate canonical decimal namespaces.
  /// Text uses canonical unpadded base64url of validated UTF-8. FromWire also
  /// preserves ordinary opaque IDs from other SDK clients. The wire key is bounded
  /// to 256 UTF-8 bytes. The default record is invalid, not an empty text key.</remarks>
  TRuneTableKey = record
  private
    FWire: string;
  public
    /// <summary>Encode an exact signed 64-bit value, including Low(Int64).</summary>
    class function Signed(Value: Int64): TRuneTableKey; static;
    /// <summary>Encode an exact unsigned 64-bit value, including High(UInt64).</summary>
    class function Unsigned(Value: UInt64): TRuneTableKey; static;
    /// <summary>Encode a Unicode text identity, including a legitimate empty text value.</summary>
    class function Text(const Value: string): TRuneTableKey; static;
    /// <summary>Preserve an already canonical opaque wire identity from another client.</summary>
    class function FromWire(const Value: string): TRuneTableKey; static;
    /// <summary>Decode a canonical signed key. Other namespaces return False.</summary>
    function TrySigned(out Value: Int64): Boolean;
    /// <summary>Decode a canonical unsigned key. Other namespaces return False.</summary>
    function TryUnsigned(out Value: UInt64): Boolean;
    /// <summary>Decode a canonical text key, without accepting malformed base64 or Unicode.</summary>
    function TryText(out Value: string): Boolean;
    /// <summary>Compare exact wire bytes, including the type namespace.</summary>
    function Matches(const Other: TRuneTableKey): Boolean;
    /// <summary>True if a factory supplied a nonempty, validated wire identity.</summary>
    function Valid: Boolean;
    /// <summary>Exact stable ID understood by the native table protocol.</summary>
    property Wire: string read FWire;
  end;

  /// <summary>Declared label, DIP width, and per-column editability.</summary>
  TRuneTableColumn = record
    Key: TRuneTableKey;
    Caption: string;
    Width: Single;
    Editable: Boolean;
    /// <summary>Construct one column. Width must be finite and between 28 and 4096 DIP.</summary>
    class function Make(const AKey: TRuneTableKey; const ACaption: string;
      AWidth: Single; AEditable: Boolean = False): TRuneTableColumn; static;
  end;
  /// <summary>Columns in authoritative display order.</summary>
  TRuneTableColumns = array of TRuneTableColumn;
  /// <summary>Owned row identity and display text cells in column order.</summary>
  TRuneTableRow = record
    Key: TRuneTableKey;
    Cells: TArray<string>;
    /// <summary>Copy the display cells. Cells are text, not typed DB values or null sentinels.</summary>
    class function Make(const AKey: TRuneTableKey; const ACells: array of string): TRuneTableRow; static;
  end;
  /// <summary>Rows in source-owned presentation order; Rune does not sort them.</summary>
  TRuneTableRows = array of TRuneTableRow;

  /// <summary>Explicit selection policy when publishing a replacement snapshot.</summary>
  TRuneTableSelectionKind = (rtsKeep, rtsClear, rtsKey);
  /// <summary>Keep an existing stable key if still present, clear it, or select one exact row.</summary>
  TRuneTableSelection = record
    Kind: TRuneTableSelectionKind;
    Key: TRuneTableKey;
    /// <summary>Preserve the prior row identity if the replacement contains it.</summary>
    class function Keep: TRuneTableSelection; static;
    /// <summary>Publish no selected row.</summary>
    class function Clear: TRuneTableSelection; static;
    /// <summary>Select an explicitly supplied stable row key.</summary>
    class function Select(const AKey: TRuneTableKey): TRuneTableSelection; static;
  end;

  /// <summary>Optional indication of the source's already applied collation.</summary>
  TRuneTableSort = record
    Present: Boolean;
    Key: TRuneTableKey;
    Descending: Boolean;
    /// <summary>No sort indicator.</summary>
    class function None: TRuneTableSort; static;
    /// <summary>Identify the sorted column; the owner must order the rows itself.</summary>
    class function ByColumn(const AKey: TRuneTableKey; ADescending: Boolean): TRuneTableSort; static;
  end;

  /// <summary>Complete bounded source-owned table snapshot; no dataset or native cursor is stored.</summary>
  TRuneTableSnapshot = record
    Columns: TRuneTableColumns;
    Rows: TRuneTableRows;
    Selection: TRuneTableSelection;
    Sort: TRuneTableSort;
    /// <summary>Detach dynamic arrays, including each row's cells, for independent editing.</summary>
    function Clone: TRuneTableSnapshot;
    /// <summary>Find a row by exact stable identity, or return -1.</summary>
    function RowIndex(const Key: TRuneTableKey): Integer;
    /// <summary>Find a column by exact stable identity, or return -1.</summary>
    function ColumnIndex(const Key: TRuneTableKey): Integer;
  end;

  /// <summary>Readback of one published snapshot and its current input eligibility interval.</summary>
  TRuneTableState = record
    Version: TRuneTableVersion;
    Scope: UInt64;
    Interactive: Boolean;
    Snapshot: TRuneTableSnapshot;
  end;

  /// <summary>One user proposal; none of these operations implicitly changes the source.</summary>
  TRuneTableProposalKind = (rtpSelect, rtpSort, rtpColumns, rtpEdit);
  /// <summary>One stable column width in DIP proposed by the user.</summary>
  TRuneTableColumnWidth = record
    Key: TRuneTableKey;
    Width: Single;
  end;
  /// <summary>Bounded proposed widths, keyed by column identity.</summary>
  TRuneTableColumnWidths = array of TRuneTableColumnWidth;
  /// <summary>Copied proposal against the rendered version and eligibility interval.</summary>
  TRuneTableProposal = record
    Version: TRuneTableVersion;
    Scope: UInt64;
    Kind: TRuneTableProposalKind;
    Key: TRuneTableKey;
    Descending: Boolean;
    Widths: TRuneTableColumnWidths;
    RowKey, ColumnKey: TRuneTableKey;
    PreviousValue, Value: string;
    /// <summary>Reject stale versions/scopes, hidden nodes, nonexistent keys,
    /// duplicate widths, non-editable columns or mismatched previous cell text.</summary>
    function Eligible(const Current: TRuneTableState): Boolean;
  end;

/// <summary>Encode an install request for an existing, not yet source-owned table.</summary>
function RuneTableInstallJson(const Snapshot: TRuneTableSnapshot): string;
/// <summary>Encode a complete exact-version replacement, without a DB operation or local sort.</summary>
function RuneTableReplaceJson(const Expected: TRuneTableVersion; const Snapshot: TRuneTableSnapshot): string;
/// <summary>Decode one bounded owner readback, rejecting duplicate fields, invalid keys and shape.</summary>
function ReadRuneTableState(const Json: string): TRuneTableState;
/// <summary>Encode a validated read-only cell page with exact nullable active cell; no row-selection policy.</summary>
function RuneTableCellDataJson(const Snapshot:TRuneTableSnapshot;const ActiveRow,ActiveColumn:TRuneTableKey;HasActive:Boolean):string;
/// <summary>Read common bounded columns, rows and sort from a named object with an explicit row selection.</summary>
function ReadRuneTableData(Node:TRuneJsonValue;const Selection:TRuneTableSelection):TRuneTableSnapshot;
/// <summary>Decode one strict typed proposal. No source or view mutation occurs.</summary>
function ReadRuneTableProposal(const Json: string): TRuneTableProposal;

implementation

const
  MaxRows = 4096;
  MaxColumns = 64;
  MaxKeyBytes = 256;
  MaxLabelBytes = 4096;
  MaxPatchBytes = 16 * 1024 * 1024;
  MaxSnapshotBytes = MaxPatchBytes - 1024;
  Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

procedure Bad(const Why: string);
begin
  raise ERuneTableModelError.Create(Why)
end;

procedure Protocol(const Why: string);
begin
  raise ERuneProtocolError.Create('Owner table: ' + Why)
end;

function SpaceScalar(C: Integer): Boolean;
begin
  Result := ((C >= 9) and (C <= 13)) or (C = 32) or (C = $85) or (C = $A0) or (C = $1680) or
    ((C >= $2000) and (C <= $200A)) or (C = $2028) or (C = $2029) or
    (C = $202F) or (C = $205F) or (C = $3000)
end;

procedure ValidateKey(const S: string);
var I, N: Integer;
  NonSpace: Boolean;
begin
  // Avoid allocating for any obviously oversized input.
  if (Length(S) = 0) or (Length(S) > MaxKeyBytes) or
     (Length(WireEncode(S)) > MaxKeyBytes) then
    Bad('Table key must contain 1..256 UTF-8 bytes');
  NonSpace := False;
  for I := 1 to Length(S) do
  begin
    N := Ord(S[I]);
    if (N < 32) or ((N >= 127) and (N <= 159)) then
      Bad('Table key cannot contain control characters');
    NonSpace := NonSpace or not SpaceScalar(N)
  end;
  if not NonSpace then
    Bad('Table key cannot be blank')
end;

procedure ValidateLabel(const S: string; CellEdit: Boolean = False);
begin
  if (Length(S) > MaxLabelBytes) or (Length(WireEncode(S)) > MaxLabelBytes) then
    Bad('Table display text exceeds 4096 UTF-8 bytes');
  if CellEdit and ((Pos(#10, S) <> 0) or (Pos(#13, S) <> 0)) then
    Bad('An edited cell must be a single line')
end;

function ValidWidth(W: Single): Boolean;
begin
  Result := not IsNan(W) and not IsInfinite(W) and (W >= 28) and (W <= 4096)
end;

procedure RequireWidth(W: Single);
begin
  if not ValidWidth(W) then
    Bad('Table column width must be finite and in 28..4096 DIP')
end;

function ParseDigits(const Text: string; out Value: UInt64): Boolean;
var I, D: Integer;
begin
  Value := 0;
  Result := False;
  if (Length(Text) = 0) or (Length(Text) > 20) or
     ((Length(Text) > 1) and (Text[1] = '0')) then Exit;
  for I := 1 to Length(Text) do
  begin
    D := Ord(Text[I]) - Ord('0');
    if (D < 0) or (D > 9) or (Value > (High(UInt64) - UInt64(D)) div 10) then
    begin
      Value := 0;
      Exit
    end;
    Value := Value * 10 + UInt64(D)
  end;
  Result := True
end;

function EncodeText(const Value: string): string;
var B: UTF8String;
  I, N, Bits: Integer;
  Acc: Cardinal;
begin
  if Length(Value) > 190 then
    Bad('Text key exceeds the bounded UTF-8 representation');
  B := WireEncode(Value);
  if Length(B) > 190 then
    Bad('Text key exceeds the bounded UTF-8 representation');
  SetLength(Result, (Length(B) * 8 + 5) div 6);
  Bits := 0;
  Acc := 0;
  N := 0;
  for I := 1 to Length(B) do
  begin
    Acc := (Acc shl 8) or Byte(B[I]);
    Inc(Bits, 8);
    while Bits >= 6 do
    begin
      Dec(Bits, 6);
      Inc(N);
      Result[N] := Alphabet[Integer((Acc shr Bits) and 63) + 1]
    end;
    Acc := Acc and ((Cardinal(1) shl Bits) - 1)
  end;
  if Bits <> 0 then
  begin
    Inc(N);
    Result[N] := Alphabet[Integer((Acc shl (6 - Bits)) and 63) + 1]
  end
end;

function DecodeText(const S: string; out Value: string): Boolean;
var B: UTF8String;
  I, D, Bits, N: Integer;
  Acc: Cardinal;
  Decoded: string;
begin
  Value := '';
  Result := False;
  if Length(S) > MaxKeyBytes - 2 then Exit;
  SetLength(B, Length(S) * 6 div 8);
  N := 0;
  Bits := 0;
  Acc := 0;
  for I := 1 to Length(S) do
  begin
    D := Pos(S[I], Alphabet) - 1;
    if D < 0 then Exit;
    Acc := (Acc shl 6) or Cardinal(D);
    Inc(Bits, 6);
    if Bits >= 8 then
    begin
      Dec(Bits, 8);
      Inc(N);
      B[N] := AnsiChar((Acc shr Bits) and 255);
      Acc := Acc and ((Cardinal(1) shl Bits) - 1)
    end
  end;
  if (Bits >= 6) or (Acc <> 0) then Exit;
  try
    Decoded := {$IFDEF FPC}UTF8Decode(B){$ELSE}UTF8ToString(B){$ENDIF};
    // Reject invalid, replaced, noncanonical UTF-8 and non-scalar values.
    if (WireEncode(Decoded) <> B) or (EncodeText(Decoded) <> S) then Exit;
    Value := Decoded;
    Result := True
  except
    on ERuneError do Result := False
  end
end;

function TRuneTableVersion.Matches(const Other: TRuneTableVersion): Boolean;
begin
  Result := (Generation = Other.Generation) and (Revision = Other.Revision)
end;

function TRuneTableVersion.Valid: Boolean;
begin
  Result := (Generation <> 0) and (Revision <> 0)
end;

class function TRuneTableKey.FromWire(const Value: string): TRuneTableKey;
begin
  ValidateKey(Value);
  Result.FWire := Value
end;

class function TRuneTableKey.Signed(Value: Int64): TRuneTableKey;
begin
  Result := FromWire('i:' + string(IntToStr(Value)))
end;

class function TRuneTableKey.Unsigned(Value: UInt64): TRuneTableKey;
begin
  Result := FromWire('u:' + string(UIntToStr(Value)))
end;

class function TRuneTableKey.Text(const Value: string): TRuneTableKey;
begin
  Result := FromWire('s:' + EncodeText(Value))
end;

function TRuneTableKey.TrySigned(out Value: Int64): Boolean;
var S: string;
  N: UInt64;
  Neg: Boolean;
begin
  Result := False;
  Value := 0;
  if Copy(FWire, 1, 2) <> 'i:' then Exit;
  S := Copy(FWire, 3, MaxInt);
  Neg := (S <> '') and (S[1] = '-');
  if Neg then Delete(S, 1, 1);
  if not ParseDigits(S, N) then Exit;
  if Neg then
  begin
    if (N = 0) or (N > UInt64(High(Int64)) + 1) then Exit;
    if N = UInt64(High(Int64)) + 1 then
      Value := Low(Int64)
    else
      Value := -Int64(N)
  end
  else
  begin
    if N > UInt64(High(Int64)) then Exit;
    Value := Int64(N)
  end;
  Result := True
end;

function TRuneTableKey.TryUnsigned(out Value: UInt64): Boolean;
begin
  Value := 0;
  Result := (Copy(FWire, 1, 2) = 'u:') and ParseDigits(Copy(FWire, 3, MaxInt), Value)
end;

function TRuneTableKey.TryText(out Value: string): Boolean;
begin
  Value := '';
  Result := (Copy(FWire, 1, 2) = 's:') and DecodeText(Copy(FWire, 3, MaxInt), Value)
end;

function TRuneTableKey.Valid: Boolean;
begin
  Result := FWire <> ''
end;

function TRuneTableKey.Matches(const Other: TRuneTableKey): Boolean;
begin
  Result := FWire = Other.FWire
end;

class function TRuneTableColumn.Make(const AKey: TRuneTableKey; const ACaption: string;
  AWidth: Single; AEditable: Boolean): TRuneTableColumn;
begin
  ValidateKey(AKey.Wire);
  ValidateLabel(ACaption);
  RequireWidth(AWidth);
  Result.Key := AKey;
  Result.Caption := ACaption;
  Result.Width := AWidth;
  Result.Editable := AEditable
end;

class function TRuneTableRow.Make(const AKey: TRuneTableKey; const ACells: array of string): TRuneTableRow;
var I: Integer;
begin
  ValidateKey(AKey.Wire);
  if Length(ACells) > MaxColumns then Bad('Too many table cells');
  Result.Key := AKey;
  SetLength(Result.Cells, Length(ACells));
  for I := 0 to High(ACells) do
  begin
    ValidateLabel(ACells[I]);
    Result.Cells[I] := ACells[I]
  end
end;

class function TRuneTableSelection.Keep: TRuneTableSelection;
begin
  Result := Default(TRuneTableSelection);
  Result.Kind := rtsKeep
end;

class function TRuneTableSelection.Clear: TRuneTableSelection;
begin
  Result := Default(TRuneTableSelection);
  Result.Kind := rtsClear
end;

class function TRuneTableSelection.Select(const AKey: TRuneTableKey): TRuneTableSelection;
begin
  ValidateKey(AKey.Wire);
  Result.Kind := rtsKey;
  Result.Key := AKey
end;

class function TRuneTableSort.None: TRuneTableSort;
begin
  Result := Default(TRuneTableSort)
end;

class function TRuneTableSort.ByColumn(const AKey: TRuneTableKey; ADescending: Boolean): TRuneTableSort;
begin
  ValidateKey(AKey.Wire);
  Result.Present := True;
  Result.Key := AKey;
  Result.Descending := ADescending
end;

function TRuneTableSnapshot.Clone: TRuneTableSnapshot;
var I: Integer;
begin
  Result := Self;
  Result.Columns := Copy(Columns, 0, Length(Columns));
  Result.Rows := Copy(Rows, 0, Length(Rows));
  for I := 0 to High(Result.Rows) do
    Result.Rows[I].Cells := Copy(Rows[I].Cells, 0, Length(Rows[I].Cells))
end;

function TRuneTableSnapshot.RowIndex(const Key: TRuneTableKey): Integer;
var I: Integer;
begin
  for I := 0 to High(Rows) do
    if Rows[I].Key.Matches(Key) then Exit(I);
  Result := -1
end;

function TRuneTableSnapshot.ColumnIndex(const Key: TRuneTableKey): Integer;
var I: Integer;
begin
  for I := 0 to High(Columns) do
    if Columns[I].Key.Matches(Key) then Exit(I);
  Result := -1
end;

function TRuneTableProposal.Eligible(const Current: TRuneTableState): Boolean;
var I, J, R, C: Integer;
begin
  Result := False;
  if not Current.Interactive or not Version.Valid or not Version.Matches(Current.Version) or
     (Scope <> Current.Scope) then Exit;
  case Kind of
    rtpSelect: Result := Current.Snapshot.RowIndex(Key) >= 0;
    rtpSort: Result := Current.Snapshot.ColumnIndex(Key) >= 0;
    rtpColumns:
      begin
        if (Length(Widths) = 0) or (Length(Widths) > Length(Current.Snapshot.Columns)) then Exit;
        for I := 0 to High(Widths) do
        begin
          if not ValidWidth(Widths[I].Width) or (Current.Snapshot.ColumnIndex(Widths[I].Key) < 0) then Exit;
          for J := 0 to I - 1 do
            if Widths[I].Key.Matches(Widths[J].Key) then Exit
        end;
        Result := True
      end;
    rtpEdit:
      begin
        C := Current.Snapshot.ColumnIndex(ColumnKey);
        R := Current.Snapshot.RowIndex(RowKey);
        if (C < 0) or (R < 0) or (C >= Length(Current.Snapshot.Rows[R].Cells)) or
           not Current.Snapshot.Columns[C].Editable or
           (Current.Snapshot.Rows[R].Cells[C] <> PreviousValue) then Exit;
        try
          ValidateLabel(PreviousValue, True);
          ValidateLabel(Value, True);
          Result := True
        except
          on ERuneError do Result := False
        end
      end
  end
end;

type
  TTableWriter = class
  private
    B: TRuneJsonBuilder;
    FBytes: Integer;
    procedure Reserve(N: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const Ascii: string);
    procedure Quote(const Value: string);
    function Finish: string;
  end;

constructor TTableWriter.Create;
begin
  inherited;
  B := TRuneJsonBuilder.Create
end;

destructor TTableWriter.Destroy;
begin
  B.Free;
  inherited
end;

procedure TTableWriter.Reserve(N: Integer);
begin
  if (N < 0) or (N > MaxPatchBytes - FBytes) then
    Bad('Table snapshot exceeds the bounded UTF-8 envelope');
  Inc(FBytes, N)
end;

procedure TTableWriter.Add(const Ascii: string);
begin
  Reserve(Length(Ascii));
  B.Append(Ascii)
end;

procedure TTableWriter.Quote(const Value: string);
begin
  Reserve(RuneBindingQuotedBytes(Value));
  B.Append(RuneBindingQuote(Value))
end;

function TTableWriter.Finish: string;
begin
  Result := B.Value
end;

function BoolText(Value: Boolean): string;
begin
  if Value then Result := 'true' else Result := 'false'
end;

function WidthText(Value: Single): string;
var F: TFormatSettings;
begin
  RequireWidth(Value);
{$IFDEF FPC}F := DefaultFormatSettings;{$ELSE}F := TFormatSettings.Invariant;{$ENDIF}
  F.DecimalSeparator := '.';
  Result := string(FloatToStrF(Value, ffGeneral, 9, 0, F))
end;

procedure ValidateSnapshot(const S: TRuneTableSnapshot);
var
  Cols, Rows: TDictionary<string, Boolean>;
  Col: TRuneTableColumn;
  Row: TRuneTableRow;
  Cell: string;
  Bytes: Integer;
  procedure Cost(const Text: string);
  var N: Integer;
  begin
    N := RuneBindingQuotedBytes(Text);
    if N > MaxSnapshotBytes - Bytes then
      Bad('Table snapshot exceeds the bounded UTF-8 envelope');
    Inc(Bytes, N)
  end;
begin
  Bytes := 0;
  if (Length(S.Columns) > MaxColumns) or (Length(S.Rows) > MaxRows) then
    Bad('Owner table allows at most 64 columns and 4096 rows');
  if (Length(S.Columns) = 0) and (Length(S.Rows) <> 0) then
    Bad('An empty table cannot contain rows');
  Cols := TDictionary<string, Boolean>.Create;
  try
    Rows := TDictionary<string, Boolean>.Create;
    try
      for Col in S.Columns do
      begin
        ValidateKey(Col.Key.Wire);
        Cost(Col.Key.Wire); Cost(Col.Caption);
        if Cols.ContainsKey(Col.Key.Wire) then Bad('Duplicate table column key');
        Cols.Add(Col.Key.Wire, True);
        ValidateLabel(Col.Caption);
        RequireWidth(Col.Width)
      end;
      for Row in S.Rows do
      begin
        ValidateKey(Row.Key.Wire);
        Cost(Row.Key.Wire);
        if Rows.ContainsKey(Row.Key.Wire) then Bad('Duplicate table row key');
        Rows.Add(Row.Key.Wire, True);
        if Length(Row.Cells) <> Length(S.Columns) then Bad('Table row does not match its columns');
        for Cell in Row.Cells do
        begin
          ValidateLabel(Cell);
          Cost(Cell)
        end
      end;
      if (S.Selection.Kind = rtsKey) and not Rows.ContainsKey(S.Selection.Key.Wire) then
        Bad('Selected row key is absent');
      if S.Sort.Present and not Cols.ContainsKey(S.Sort.Key.Wire) then
        Bad('Sorted column key is absent')
    finally
      Rows.Free
    end
  finally
    Cols.Free
  end
end;

procedure WriteSnapshotMode(W:TTableWriter;const S:TRuneTableSnapshot;CellMode,HasActive:Boolean;const ActiveRow,ActiveColumn:TRuneTableKey);
var I, J, StartBytes: Integer;
begin
  ValidateSnapshot(S);
  StartBytes := W.FBytes;
  W.Add('{"columns":[');
  for I := 0 to High(S.Columns) do
  begin
    if I <> 0 then W.Add(',');
    W.Add('{"key":'); W.Quote(S.Columns[I].Key.Wire);
    W.Add(',"label":'); W.Quote(S.Columns[I].Caption);
    W.Add(',"width":' + WidthText(S.Columns[I].Width));
    W.Add(',"editable":' + BoolText(S.Columns[I].Editable) + '}')
  end;
  W.Add('],"rows":[');
  for I := 0 to High(S.Rows) do
  begin
    if I <> 0 then W.Add(',');
    W.Add('{"key":'); W.Quote(S.Rows[I].Key.Wire); W.Add(',"cells":[');
    for J := 0 to High(S.Rows[I].Cells) do
    begin
      if J <> 0 then W.Add(',');
      W.Quote(S.Rows[I].Cells[J])
    end;
    W.Add(']}')
  end;
  if CellMode then
  begin
    W.Add('],"active":');
    if HasActive then begin W.Add('{"row":');W.Quote(ActiveRow.Wire);W.Add(',"column":');W.Quote(ActiveColumn.Wire);W.Add('}') end
    else W.Add('null')
  end else
  begin
  W.Add('],"selection":');
  case S.Selection.Kind of
    rtsKeep: W.Add('"keep"');
    rtsClear: W.Add('"clear"');
    rtsKey: begin W.Add('{"key":'); W.Quote(S.Selection.Key.Wire); W.Add('}') end
  else
    Bad('Unknown selection policy')
  end;
  end;
  W.Add(',"sort":');
  if S.Sort.Present then
  begin
    W.Add('{"key":'); W.Quote(S.Sort.Key.Wire);
    W.Add(',"descending":' + BoolText(S.Sort.Descending) + '}')
  end
  else
    W.Add('null');
  W.Add('}');
  if W.FBytes - StartBytes > MaxSnapshotBytes then
    Bad('Table snapshot exceeds the bounded UTF-8 envelope')
end;

procedure WriteSnapshot(W:TTableWriter;const S:TRuneTableSnapshot);
begin WriteSnapshotMode(W,S,False,False,Default(TRuneTableKey),Default(TRuneTableKey)) end;

function RuneTableCellDataJson(const Snapshot:TRuneTableSnapshot;const ActiveRow,ActiveColumn:TRuneTableKey;HasActive:Boolean):string;
var S:TRuneTableSnapshot; W:TTableWriter; C:TRuneTableColumn;
begin
  S:=Snapshot;S.Selection:=TRuneTableSelection.Clear;
  for C in S.Columns do if C.Editable then Bad('Owner cell mode is read-only');
  if HasActive then
  begin
    if not ActiveRow.Valid or not ActiveColumn.Valid or (S.RowIndex(ActiveRow)<0) or (S.ColumnIndex(ActiveColumn)<0) then Bad('Active cell is absent from page');
    S.Selection:=TRuneTableSelection.Select(ActiveRow)
  end;
  W:=TTableWriter.Create;
  try WriteSnapshotMode(W,S,True,HasActive,ActiveRow,ActiveColumn);Result:=W.Finish finally W.Free end
end;

function RuneTableInstallJson(const Snapshot: TRuneTableSnapshot): string;
var W: TTableWriter;
begin
  W := TTableWriter.Create;
  try
    W.Add('{"op":"install","snapshot":');
    WriteSnapshot(W, Snapshot);
    W.Add('}');
    Result := W.Finish
  finally
    W.Free
  end
end;

function RuneTableReplaceJson(const Expected: TRuneTableVersion; const Snapshot: TRuneTableSnapshot): string;
var W: TTableWriter;
begin
  if not Expected.Valid then Bad('Expected table version is invalid');
  W := TTableWriter.Create;
  try
    W.Add('{"op":"replace","expected":{"generation":' + string(UIntToStr(Expected.Generation)) +
      ',"revision":' + string(UIntToStr(Expected.Revision)) + '},"snapshot":');
    WriteSnapshot(W, Snapshot);
    W.Add('}');
    Result := W.Finish
  finally
    W.Free
  end
end;

procedure RequireShape(N: TRuneJsonValue; Kind: TRuneJsonKind; Count: Integer = -1);
begin
  if (N = nil) or (N.Kind <> Kind) or ((Count >= 0) and (N.Count <> Count)) then
    Protocol('unexpected JSON shape')
end;

function Required(N: TRuneJsonValue; const Name: string; Kind: TRuneJsonKind): TRuneJsonValue;
begin
  Result := N.Field(Name);
  RequireShape(Result, Kind)
end;

function ReadString(N: TRuneJsonValue; const Name: string): string;
begin
  Result := Required(N, Name, jkString).Text
end;

function ReadBool(N: TRuneJsonValue; const Name: string): Boolean;
begin
  Result := Required(N, Name, jkBoolean).Text = 'true'
end;

function ReadKey(N: TRuneJsonValue; const Name: string): TRuneTableKey;
begin
  Result := TRuneTableKey.FromWire(ReadString(N, Name))
end;

function GetVersion(N: TRuneJsonValue): TRuneTableVersion;
begin
  RequireShape(N, jkObject, 2);
  Result.Generation := RuneBindingUInt(Required(N, 'generation', jkNumber));
  Result.Revision := RuneBindingUInt(Required(N, 'revision', jkNumber));
  if not Result.Valid then Protocol('invalid version')
end;

function ReadWidth(N: TRuneJsonValue): Single;
var D: Double;
  F: TFormatSettings;
begin
  RequireShape(N, jkNumber);
{$IFDEF FPC}F := DefaultFormatSettings;{$ELSE}F := TFormatSettings.Invariant;{$ENDIF}
  F.DecimalSeparator := '.';
  if not TryStrToFloat({$IFDEF FPC}UTF8Encode(N.Text){$ELSE}N.Text{$ENDIF}, D, F) or
    IsNan(D) or IsInfinite(D) or (D < 28) or (D > 4096) then Protocol('invalid width');
  Result := D
end;

function ReadRuneTableData(Node:TRuneJsonValue;const Selection:TRuneTableSelection):TRuneTableSnapshot;
var N,A,V,Cells,C:TRuneJsonValue;I,J:Integer;
begin
  Result:=Default(TRuneTableSnapshot);N:=Node;Result.Selection:=Selection;
  A := Required(N, 'columns', jkArray);
  if A.Count > MaxColumns then Protocol('too many columns');
  SetLength(Result.Columns, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    V := A.Child(I);
    RequireShape(V, jkObject, 4);
    Result.Columns[I] := TRuneTableColumn.Make(ReadKey(V, 'key'), ReadString(V, 'label'),
      ReadWidth(V.Field('width')), ReadBool(V, 'editable'))
  end;
  A := Required(N, 'rows', jkArray);
  if A.Count > MaxRows then Protocol('too many rows');
  SetLength(Result.Rows, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    V := A.Child(I);
    RequireShape(V, jkObject, 2);
    Result.Rows[I].Key := ReadKey(V, 'key');
    Cells := Required(V, 'cells', jkArray);
    if Cells.Count <> Length(Result.Columns) then Protocol('invalid row shape');
    SetLength(Result.Rows[I].Cells, Cells.Count);
    for J := 0 to Cells.Count - 1 do
    begin
      C := Cells.Child(J);
      RequireShape(C, jkString);
      Result.Rows[I].Cells[J] := C.Text
    end
  end;
  V := N.Field('sort');
  if V = nil then Protocol('missing sort state');
  if V.Kind <> jkNull then
  begin
    RequireShape(V, jkObject, 2);
    Result.Sort := TRuneTableSort.ByColumn(ReadKey(V, 'key'), ReadBool(V, 'descending'))
  end;
  ValidateSnapshot(Result)
end;

function ReadRuneTableState(const Json:string):TRuneTableState;
var D:TRuneBindingJson;N,V:TRuneJsonValue;Selection:TRuneTableSelection;
begin
  Result:=Default(TRuneTableState);D:=TRuneBindingJson.Create(Json);
  try
    try
      N:=D.Root;RequireShape(N,jkObject,7);
      Result.Version:=GetVersion(N.Field('version'));
      Result.Scope:=RuneBindingUInt(N.Field('scope'));
      Result.Interactive:=ReadBool(N,'interactive');
      V := N.Field('selected');
      if V = nil then Protocol('missing selection');
      if V.Kind = jkNull then
        Selection := TRuneTableSelection.Clear
      else
      begin
        RequireShape(V, jkString);
        Selection := TRuneTableSelection.Select(TRuneTableKey.FromWire(V.Text))
      end;
      Result.Snapshot:=ReadRuneTableData(N,Selection)
    except on E:ERuneTableModelError do Protocol(string(E.Message)) end
  finally D.Free end
end;

function ReadRuneTableProposal(const Json: string): TRuneTableProposal;
var D: TRuneBindingJson;
  N, A, V, W: TRuneJsonValue;
  Op: string;
  I, J: Integer;
begin
  Result := Default(TRuneTableProposal);
  D := TRuneBindingJson.Create(Json);
  try
    try
      N := D.Root;
      RequireShape(N, jkObject, 3);
      Result.Version := GetVersion(N.Field('version'));
      Result.Scope := RuneBindingUInt(N.Field('scope'));
      A := Required(N, 'action', jkObject);
      Op := ReadString(A, 'op');
      if Op = 'select' then
      begin
        RequireShape(A, jkObject, 2);
        Result.Kind := rtpSelect;
        Result.Key := ReadKey(A, 'key')
      end
      else if Op = 'sort' then
      begin
        RequireShape(A, jkObject, 3);
        Result.Kind := rtpSort;
        Result.Key := ReadKey(A, 'key');
        Result.Descending := ReadBool(A, 'descending')
      end
      else if Op = 'columns' then
      begin
        RequireShape(A, jkObject, 2);
        Result.Kind := rtpColumns;
        V := Required(A, 'widths', jkArray);
        if (V.Count = 0) or (V.Count > MaxColumns) then Protocol('invalid width count');
        SetLength(Result.Widths, V.Count);
        for I := 0 to V.Count - 1 do
        begin
          W := V.Child(I);
          RequireShape(W, jkArray, 2);
          RequireShape(W.Child(0), jkString);
          Result.Widths[I].Key := TRuneTableKey.FromWire(W.Child(0).Text);
          Result.Widths[I].Width := ReadWidth(W.Child(1));
          for J := 0 to I - 1 do
            if Result.Widths[I].Key.Matches(Result.Widths[J].Key) then Protocol('duplicate width key')
        end
      end
      else if Op = 'edit_cells' then
      begin
        RequireShape(A, jkObject, 2);
        Result.Kind := rtpEdit;
        V := Required(A, 'edits', jkArray);
        RequireShape(V, jkArray, 1);
        W := V.Child(0);
        RequireShape(W, jkObject, 4);
        Result.RowKey := ReadKey(W, 'row');
        Result.ColumnKey := ReadKey(W, 'column');
        Result.PreviousValue := ReadString(W, 'previous');
        Result.Value := ReadString(W, 'value');
        ValidateLabel(Result.PreviousValue, True);
        ValidateLabel(Result.Value, True)
      end
      else
        Protocol('unknown proposal action')
    except
      on E: ERuneTableModelError do Protocol(string(E.Message))
    end
  finally
    D.Free
  end
end;

end.
