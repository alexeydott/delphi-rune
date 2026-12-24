// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDataNavigation;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, System.JSON, FMX.Types, FMX.Controls, FMX.Layouts, FMX.TabControl, FMX.Grid, RuneBridge;

type
  /// <summary>Orientation of two Designer-authored Rune panes; horizontal places them side by side.</summary>
  TRuneSplitDirection = (sdHorizontal, sdVertical);

  /// <summary>A Designer blueprint with exactly two stored direct children, in FMX child order.</summary>
  /// <remarks>Rune fills each pane, lays out its descendants and owns the divider's mouse and keyboard interaction.
  /// The split event reports ratio in the inclusive range 0..1; it never mutates the hidden FMX blueprint.</remarks>
  TRuneSplitPane = class(TLayout)
  private
    FRatio: Single;
    FDirection: TRuneSplitDirection;
    FCaption: string;
    procedure SetRatio(Value: Single);
  public
    /// <summary>Create a split pane with an even initial division.</summary>
    constructor Create(AOwner: TComponent); override;
  published
    /// <summary>Initial share of the leading pane, from zero to one.</summary>
    property SplitRatio: Single read FRatio write SetRatio;
    /// <summary>Whether the two panes are placed side by side or stacked.</summary>
    property Direction: TRuneSplitDirection read FDirection write FDirection default sdHorizontal;
    /// <summary>Accessible label for the Rune separator or section header.</summary>
    property Caption: string read FCaption write FCaption;
  end;

  /// <summary>A collapsible Rune section containing ordinary Designer-authored FMX children.</summary>
  /// <remarks>Children are positioned from the top of the body, below the Rune header. Closed contents cannot receive input.</remarks>
  TRuneDisclosure = class(TLayout)
  private
    FExpanded: Boolean;
    FCaption: string;
  published
    /// <summary>Accessible label for the Rune separator or section header.</summary>
    property Caption: string read FCaption write FCaption;
    /// <summary>Whether to show the section body when the snapshot first opens.</summary>
    property Expanded: Boolean read FExpanded write FExpanded default False;
  end;

  /// <summary>Mark a Designer TTabControl for Rune. Design page controls directly under each TTabItem. Empty header-only strips keep their existing behavior. Leaves TagString and TagObject unchanged.</summary>
procedure ConfigureRuneTabStrip(Tabs: TTabControl);
/// <summary>Enable inline Rune editing for visible writable TStringColumn cells in this stock grid. Grid.ReadOnly disables it. Existing tags and other columns are untouched.</summary>
procedure ConfigureRuneEditableGrid(Grid: TStringGrid);
/// <summary>Accept a Rune edit_cells proposal into the source TStringGrid and live host as one validated batch, or raise without accepting it. Call only on the owning UI thread.</summary>
/// <remarks>ControlName is the exact serialized Rune ID. Rows use source row.N and columns use their Name or col.N; reload the tree after changing the source row or column structure. Returning without calling this helper declines the proposal.</remarks>
procedure ApplyRuneGridEdits(Host: PRuneHost; Grid: TStringGrid; const ControlName, Payload: string);
/// <summary>Compare and set one writable cell in the Rune snapshot without emitting callbacks. Maintain the author's data yourself or use ApplyRuneGridEdits.</summary>
procedure SetRuneGridCell(Host: PRuneHost; const ControlName, RowKey, ColumnKey, Previous, Value: string);
/// <summary>Make a stock FMX layout into a Rune split pane, without installing components in the Delphi IDE.</summary>
procedure ConfigureRuneSplitPane(Layout: TLayout; Ratio: Single; Direction: TRuneSplitDirection; const Caption: string);
/// <summary>Make a stock FMX layout and its existing children a Rune disclosure, without a design-time package.</summary>
procedure ConfigureRuneDisclosure(Layout: TLayout; Expanded: Boolean; const Caption: string);

/// <summary>Whether this FMX control exports named Rune tab headers and their authored pages.</summary>
function IsRuneTabControl(C: TFmxObject): Boolean;
/// <summary>True for tree/table content and explicitly tagged tab strips whose data items are not standalone bridge controls.</summary>
function RuneDataOwnsItems(AObject: TFmxObject): Boolean;
/// <summary>Export a data/navigation control into its existing named JSON node. False leaves unknown controls unchanged.</summary>
/// <remarks>Only locally visible entries, tabs and columns are exported. Collapsed descendants remain available for expansion.
/// A grid or strip with no visible headers retains its ID as an empty noninteractive view.</remarks>
function TryWriteRuneDataControl(C: TControl; O: TJSONObject): Boolean;
/// <summary>Select a tab by its TTabItem.Name without emitting a select callback. ConfigureRuneTabStrip opts in without changing any existing TagString.</summary>
procedure SetRuneActiveTab(Host: PRuneHost; const ControlName, Key: string);
/// <summary>Select a tree item or grid row by stable snapshot key; no user callback is emitted.</summary>
procedure SelectRuneDataItem(Host: PRuneHost; const ControlName, Key: string);
/// <summary>Expand or close an existing tree branch by key, without changing its descendants' independent flags.</summary>
procedure SetRuneTreeExpanded(Host: PRuneHost; const ControlName, Key: string; Expanded: Boolean);
/// <summary>Sort by a named grid column in numeric-aware lexical order, preserving stable row IDs and selection.</summary>
procedure SortRuneGrid(Host: PRuneHost; const ControlName, ColumnKey: string; Descending: Boolean);
/// <summary>Set the column width to 28..4096 device-independent pixels without reloading the document.</summary>
procedure SetRuneColumnWidth(Host: PRuneHost; const ControlName, ColumnKey: string; Width: Single);
/// <summary>Set the fraction occupied by the leading pane, excluding the divider. Value must be finite and in 0..1.</summary>
procedure SetRuneSplitRatio(Host: PRuneHost; const ControlName: string; Ratio: Single);
/// <summary>Open or close a section. Child state is retained while its contents are hidden.</summary>
procedure SetRuneDisclosureOpen(Host: PRuneHost; const ControlName: string; Open: Boolean);

implementation

uses
  System.SysUtils, System.Math, System.Generics.Collections, FMX.TreeView, RuneErrors;

constructor TRuneSplitPane.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRatio := 0.5;
end;

procedure TRuneSplitPane.SetRatio(Value: Single);
begin
  if IsNan(Value) or IsInfinite(Value) or (Value < 0) or (Value > 1) then
    raise ERuneProtocolError.Create('SplitRatio must be finite and in 0..1.');
  FRatio := Value;
end;

type
  TNavRole = (nrNone, nrTabs, nrSplit, nrDisclosure);

  // An unnamed nonvisual component owned by the blueprint, not a child of its layout.
  TNavMetadata = class(TComponent)
  public
    Role: TNavRole;
    EditableGrid: Boolean;
    Ratio: Single;
    Vertical, Expanded: Boolean;
    Caption: string;
  end;

const
  SplitTag = 'rune-fmx/split:';
  DisclosureTag = 'rune-fmx/disclosure:';

function Metadata(Owner: TComponent; CreateWhenMissing: Boolean = False): TNavMetadata;
var
  I: Integer;
begin
  if Owner <> nil then
  begin
    for I := 0 to Owner.ComponentCount - 1 do
      if Owner.Components[I] is TNavMetadata then
        Exit(TNavMetadata(Owner.Components[I]));
    if CreateWhenMissing then
      Exit(TNavMetadata.Create(Owner));
  end;
  Result := nil;
end;

procedure ConfigureRuneEditableGrid(Grid: TStringGrid);
begin
  if Grid = nil then
    raise ERuneProtocolError.Create('Missing editable grid.');
  Metadata(Grid, True).EditableGrid := True;
end;

function CanEditGrid(Grid: TStringGrid): Boolean;
var
  M: TNavMetadata;
begin
  M := Metadata(Grid);
  Result := (M <> nil) and M.EditableGrid and not Grid.ReadOnly;
end;

function CanEditColumn(C: TColumn): Boolean;
begin
  Result := (C is TStringColumn) and C.Visible and C.Enabled and not C.ReadOnly;
end;

procedure ConfigureRuneTabStrip(Tabs: TTabControl);
begin
  if Tabs = nil then
    raise ERuneProtocolError.Create('Missing tab layout.');
  Metadata(Tabs, True).Role := nrTabs;
end;

procedure ConfigureRuneSplitPane(Layout: TLayout; Ratio: Single; Direction: TRuneSplitDirection; const Caption: string);
var
  M: TNavMetadata;
begin
  if (Layout = nil) or IsNan(Ratio) or IsInfinite(Ratio) or (Ratio < 0) or (Ratio > 1) then
    raise ERuneProtocolError.Create('Invalid split layout or ratio.');
  M := Metadata(Layout, True);
  M.Role := nrSplit;
  M.Ratio := Ratio;
  M.Vertical := Direction = sdVertical;
  M.Caption := Caption;
end;

procedure ConfigureRuneDisclosure(Layout: TLayout; Expanded: Boolean; const Caption: string);
var
  M: TNavMetadata;
begin
  if Layout = nil then
    raise ERuneProtocolError.Create('Missing disclosure layout.');
  M := Metadata(Layout, True);
  M.Role := nrDisclosure;
  M.Expanded := Expanded;
  M.Caption := Caption;
end;

function StockLayout(C: TControl; O: TJSONObject; const Prefix, Kind: string): Boolean;
var
  M: TNavMetadata;
  J: TJSONObject;
  V: TJSONValue;
begin
  if not(C is TLayout) then
    Exit(False);
  M := Metadata(C);
  if M <> nil then
  begin
    if not(((M.Role = nrSplit) and (Kind = 'split')) or ((M.Role = nrDisclosure) and (Kind = 'disclosure'))) then
      Exit(False);
    J := TJSONObject.Create;
    O.AddPair('kind', Kind);
    O.AddPair('data_nav', J);
    J.AddPair('title', M.Caption);
    if M.Role = nrSplit then
    begin
      J.AddPair('ratio', TJSONNumber.Create(M.Ratio));
      J.AddPair('vertical', TJSONBool.Create(M.Vertical));
    end
    else
      J.AddPair('open', TJSONBool.Create(M.Expanded));
    Exit(True);
  end;
  // Retain compatibility with explicitly authored legacy tags. Configure* never changes a tag.
  Result := C.TagString.StartsWith(Prefix);
  if not Result then
    Exit;
  V := TJSONObject.ParseJSONValue(C.TagString.Substring(Length(Prefix)));
  if not(V is TJSONObject) then
  begin
    V.Free;
    raise ERuneSerializationError.Create('Invalid Rune layout options.');
  end;
  O.AddPair('kind', Kind);
  O.AddPair('data_nav', V);
end;

function IsRuneTabControl(C: TFmxObject): Boolean;
var
  M: TNavMetadata;
begin
  if not(C is TTabControl) then
    Exit(False);
  M := Metadata(C);
  Result := ((M <> nil) and (M.Role = nrTabs)) or ((M = nil) and SameText(TTabControl(C).TagString, 'rune-fmx/tab-strip'));
end;

function RuneDataOwnsItems(AObject: TFmxObject): Boolean;
begin
  Result := (AObject is TTreeView) or (AObject is TStringGrid) or IsRuneTabControl(AObject);
end;

function StableName(C: TComponent; const Fallback: string): string;
begin
  Result := C.Name;
  if Result = '' then
    Result := Fallback;
end;

function Ary(O: TJSONObject; const K: string): TJSONArray;
begin
  Result := TJSONArray.Create;
  O.AddPair(K, Result);
end;

function TryWriteRuneDataControl(C: TControl; O: TJSONObject): Boolean;
var
  Kind: string;
  J, E: TJSONObject;
  Els, Cols, Rows, Cells: TJSONArray;
  T: TTreeView;
  G: TStringGrid;
  Tabs: TTabControl;
  Key: string;
  I, R: Integer;
  procedure AddTree(Item: TTreeViewItem; const ParentKey, Path: string; Depth: Integer; ParentEnabled: Boolean);
  var
    N: TJSONObject;
    K: string;
    Idx: Integer;
  begin
    // Collapse changes presentation only; keep descendants for later expansion.
    // Explicitly hiding an item, however, removes its whole branch from Rune.
    if not Item.Visible then
      Exit;
    if (Depth > 64) or (Els.Count >= 4096) then
      raise ERuneSerializationError.Create('Rune tree exceeds 64 levels or 4096 entries.');
    K := StableName(Item, Path);
    N := TJSONObject.Create;
    Els.AddElement(N);
    N.AddPair('key', K);
    N.AddPair('label', Item.Text);
    if ParentKey <> '' then
      N.AddPair('parent', ParentKey);
    N.AddPair('expanded', TJSONBool.Create(Item.IsExpanded));
    if not(ParentEnabled and Item.Enabled) then
      N.AddPair('enabled', TJSONBool.Create(False));
    if Item = T.Selected then
      J.AddPair('active', K);
    for Idx := 0 to Item.Count - 1 do
      AddTree(Item.Items[Idx], K, Path + '.' + IntToStr(Idx), Depth + 1, ParentEnabled and Item.Enabled);
  end;

begin
  if StockLayout(C, O, SplitTag, 'split') or StockLayout(C, O, DisclosureTag, 'disclosure') then
    Exit(True);
  if C is TTreeView then
    Kind := 'tree'
  else if C is TStringGrid then
    Kind := 'table'
  else if IsRuneTabControl(C) then
    Kind := 'tabs'
  else if C is TRuneSplitPane then
    Kind := 'split'
  else if C is TRuneDisclosure then
    Kind := 'disclosure'
  else
    Exit(False);
  O.AddPair('kind', Kind);
  J := TJSONObject.Create;
  O.AddPair('data_nav', J);
  Result := True;
  if C is TTreeView then
  begin
    T := TTreeView(C);
    J.AddPair('title', C.Name);
    Els := Ary(J, 'entries');
    for I := 0 to T.Count - 1 do
      AddTree(T.Items[I], '', 'node.' + IntToStr(I), 0, True);
  end
  else if C is TStringGrid then
  begin
    G := TStringGrid(C);
    if G.RowCount > 4096 then
      raise ERuneSerializationError.Create('Rune grid exceeds 4096 rows.');
    J.AddPair('title', C.Name);
    Cols := Ary(J, 'columns');
    Rows := Ary(J, 'rows');
    for I := 0 to G.ColumnCount - 1 do
    begin
      // TColumn.Visible is the grid model flag, not inherited control visibility.
      if not G.Columns[I].Visible then
        Continue;
      if Cols.Count >= 64 then
        raise ERuneSerializationError.Create('Rune grid exceeds 64 visible columns.');
      E := TJSONObject.Create;
      Cols.AddElement(E);
      E.AddPair('key', StableName(G.Columns[I], 'col.' + IntToStr(I)));
      if CanEditGrid(G) and CanEditColumn(G.Columns[I]) then
        E.AddPair('editable', TJSONBool.Create(True));
      E.AddPair('label', G.Columns[I].Header);
      E.AddPair('width', TJSONNumber.Create(G.Columns[I].Width));
    end;
    if Cols.Count = 0 then
    begin
      J.AddPair('empty_view', TJSONBool.Create(True));
      Exit;
    end;
    for R := 0 to G.RowCount - 1 do
    begin
      E := TJSONObject.Create;
      Rows.AddElement(E);
      Key := 'row.' + IntToStr(R);
      E.AddPair('key', Key);
      if G.Row = R then
        J.AddPair('active', Key);
      Cells := Ary(E, 'cells');
      for I := 0 to G.ColumnCount - 1 do
        if G.Columns[I].Visible then
          Cells.Add(G.Cells[I, R]);
    end;
  end
  else if IsRuneTabControl(C) then
  begin
    Tabs := TTabControl(C);
    Els := Ary(J, 'entries');
    for I := 0 to Tabs.TabCount - 1 do
    begin
      if not Tabs.Tabs[I].Visible then
        Continue;
      if Els.Count >= 128 then
        raise ERuneSerializationError.Create('Rune strip exceeds 128 visible tabs.');
      Key := StableName(Tabs.Tabs[I], 'tab.' + IntToStr(I));
      E := TJSONObject.Create;
      Els.AddElement(E);
      E.AddPair('key', Key);
      E.AddPair('label', Tabs.Tabs[I].Text);
      if not Tabs.Tabs[I].Enabled then
        E.AddPair('enabled', TJSONBool.Create(False));
      if I = Tabs.TabIndex then
        J.AddPair('active', Key);
    end;
    if Els.Count = 0 then
      J.AddPair('empty_view', TJSONBool.Create(True));
  end
  else if C is TRuneSplitPane then
  begin
    J.AddPair('title', TRuneSplitPane(C).Caption);
    J.AddPair('vertical', TJSONBool.Create(TRuneSplitPane(C).Direction = sdVertical));
    J.AddPair('ratio', TJSONNumber.Create(TRuneSplitPane(C).SplitRatio));
  end
  else
  begin
    J.AddPair('title', TRuneDisclosure(C).Caption);
    J.AddPair('open', TJSONBool.Create(TRuneDisclosure(C).Expanded));
  end;
end;

procedure Apply(Host: PRuneHost; const Name: string; A: TJSONObject);
var
  Id, Body: UTF8String;
begin
  try
    if (Name = '') or (Pos(#0, Name) > 0) then
      raise ERuneProtocolError.Create('Invalid Rune control name.');
    Id := UTF8String(Name);
    Body := UTF8String(A.ToJSON);
    CheckRune('data_nav', rune_bridge_data_nav(Host, PAnsiChar(Id), PAnsiChar(Body)));
  finally
    A.Free
  end;
end;

function Op(const Name: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('op', Name);
end;

procedure SelectRuneDataItem(Host: PRuneHost; const ControlName, Key: string);
begin
  Apply(Host, ControlName, Op('select').AddPair('key', Key));
end;

procedure SetRuneActiveTab(Host: PRuneHost; const ControlName, Key: string);
begin
  SelectRuneDataItem(Host, ControlName, Key);
end;

procedure SetRuneTreeExpanded(Host: PRuneHost; const ControlName, Key: string; Expanded: Boolean);
begin
  Apply(Host, ControlName, Op('expand').AddPair('key', Key).AddPair('open', TJSONBool.Create(Expanded)));
end;

procedure SortRuneGrid(Host: PRuneHost; const ControlName, ColumnKey: string; Descending: Boolean);
begin
  Apply(Host, ControlName, Op('sort').AddPair('key', ColumnKey).AddPair('descending', TJSONBool.Create(Descending)));
end;

procedure SetRuneGridCell(Host: PRuneHost; const ControlName, RowKey, ColumnKey, Previous, Value: string);
var
  J, E: TJSONObject;
begin
  J := Op('edit_cells');
  E := TJSONObject.Create;
  Ary(J, 'edits').AddElement(E);
  E.AddPair('row', RowKey);
  E.AddPair('column', ColumnKey);
  E.AddPair('previous', Previous);
  E.AddPair('value', Value);
  Apply(Host, ControlName, J);
end;

procedure ApplyRuneGridEdits(Host: PRuneHost; Grid: TStringGrid; const ControlName, Payload: string);
type
  TChange = record
    R, C: Integer;
    Previous, Value: string;
  end;
var
  V: TJSONValue;
  J, E: TJSONObject;
  A: TJSONArray;
  Items: TArray<TChange>;
  Seen: TDictionary<Int64, Byte>;
  K: Int64;
  R, C, I, N: Integer;
  RowKey, ColKey, OpName, RollbackError: string;
  Id, Wire: UTF8String;
  function Str(O: TJSONObject; const Key: string): string;
  var
    Field: TJSONValue;
  begin
    Field := O.GetValue(Key);
    if not(Field is TJSONString) then
      raise ERuneProtocolError.Create('Missing string field in Rune grid edit: ' + Key);
    Result := Field.Value;
  end;

begin
  if (Host = nil) or (Grid = nil) or (ControlName = '') or (Pos(#0, ControlName) > 0) then
    raise ERuneProtocolError.Create('Missing Rune grid host, grid or ID.');
  if not CanEditGrid(Grid) then
    raise ERuneProtocolError.Create('This grid is not editable.');
  V := TJSONObject.ParseJSONValue(Payload);
  try
    if not(V is TJSONObject) then
      raise ERuneProtocolError.Create('Expected a grid proposal.');
    J := TJSONObject(V);
    OpName := Str(J, 'op');
    if (OpName <> 'edit_cells') or not(J.GetValue('edits') is TJSONArray) then
      raise ERuneProtocolError.Create('Expected edit_cells with an edits array.');
    A := J.GetValue('edits') as TJSONArray;
    if (A.Count < 1) or (A.Count > 4096) then
      raise ERuneProtocolError.Create('Invalid grid edit count.');
    SetLength(Items, A.Count);
    Seen := TDictionary<Int64, Byte>.Create;
    try
      for I := 0 to A.Count - 1 do
      begin
        if not(A.Items[I] is TJSONObject) then
          raise ERuneProtocolError.Create('Invalid grid edit.');
        E := TJSONObject(A.Items[I]);
        RowKey := Str(E, 'row');
        ColKey := Str(E, 'column');
        if not RowKey.StartsWith('row.') or not TryStrToInt(RowKey.Substring(4), R) or (R < 0) or (R >= Grid.RowCount) or (RowKey <> 'row.' + IntToStr(R)) then
          raise ERuneProtocolError.Create('Unknown grid row: ' + RowKey);
        C := 0;
        while (C < Grid.ColumnCount) and (StableName(Grid.Columns[C], 'col.' + IntToStr(C)) <> ColKey) do
          Inc(C);
        if (C >= Grid.ColumnCount) or not CanEditColumn(Grid.Columns[C]) then
          raise ERuneProtocolError.Create('Unknown or read-only grid column: ' + ColKey);
        Items[I].R := R;
        Items[I].C := C;
        Items[I].Previous := Str(E, 'previous');
        Items[I].Value := Str(E, 'value');
        if Grid.Cells[C, R] <> Items[I].Previous then
          raise ERuneProtocolError.Create('Stale source cell: ' + RowKey + '/' + ColKey);
        if (Pos(#0, Items[I].Value) > 0) or (Pos(#10, Items[I].Value) > 0) or (Pos(#13, Items[I].Value) > 0) or (Length(UTF8String(Items[I].Value)) > 4096) then
          raise ERuneProtocolError.Create('Invalid grid cell text.');
        K := (Int64(R) shl 32) or Cardinal(C);
        if Seen.ContainsKey(K) then
          raise ERuneProtocolError.Create('Duplicate source cell.');
        Seen.Add(K, 0);
      end;
    finally
      Seen.Free
    end;
    Id := UTF8String(ControlName);
    Wire := UTF8String(Payload);
    N := 0;
    try
      for I := 0 to High(Items) do
      begin
        Inc(N);
        Grid.Cells[Items[I].C, Items[I].R] := Items[I].Value;
        if Grid.Cells[Items[I].C, Items[I].R] <> Items[I].Value then
          raise ERuneProtocolError.Create('The source grid did not retain the exact proposed text.');
      end;
      // The serialized payload is revalidated by Rune, including expected old values.
      CheckRune('accept grid cells', rune_bridge_data_nav(Host, PAnsiChar(Id), PAnsiChar(Wire)));
    except
      on Cause: Exception do
      begin
        RollbackError := '';
        for I := N - 1 downto 0 do
          try
            Grid.Cells[Items[I].C, Items[I].R] := Items[I].Previous;
            if Grid.Cells[Items[I].C, Items[I].R] <> Items[I].Previous then
              raise ERuneProtocolError.Create('Value did not round-trip.');
          except
            on ResetError: Exception do
              if RollbackError = '' then
                RollbackError := Format('cell (%d,%d): %s', [Items[I].C, Items[I].R, ResetError.Message]);
          end;
        if RollbackError <> '' then
          raise ERuneProtocolError.CreateFmt('Rune grid update failed: %s. Could not restore %s. Reload the grid snapshot.', [Cause.Message, RollbackError]);
        raise;
      end;
    end;
  finally
    V.Free
  end;
end;

procedure SetRuneColumnWidth(Host: PRuneHost; const ControlName, ColumnKey: string; Width: Single);
var
  J: TJSONObject;
  P, W: TJSONArray;
begin
  if IsNan(Width) or IsInfinite(Width) or (Width < 28) or (Width > 4096) then
    raise ERuneProtocolError.Create('Column width outside 28..4096 DIP.');
  J := Op('columns');
  W := Ary(J, 'widths');
  P := TJSONArray.Create;
  W.AddElement(P);
  P.Add(ColumnKey);
  P.Add(Width);
  Apply(Host, ControlName, J);
end;

procedure SetRuneSplitRatio(Host: PRuneHost; const ControlName: string; Ratio: Single);
begin
  if IsNan(Ratio) or IsInfinite(Ratio) or (Ratio < 0) or (Ratio > 1) then
    raise ERuneProtocolError.Create('Split ratio outside 0..1.');
  Apply(Host, ControlName, Op('split').AddPair('ratio', TJSONNumber.Create(Ratio)));
end;

procedure SetRuneDisclosureOpen(Host: PRuneHost; const ControlName: string; Open: Boolean);
begin
  Apply(Host, ControlName, Op('disclosure').AddPair('open', TJSONBool.Create(Open)));
end;

initialization

RegisterFmxClasses([TRuneSplitPane, TRuneDisclosure]);

end.
