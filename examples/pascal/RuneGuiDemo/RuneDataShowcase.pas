// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDataShowcase;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.StdCtrls, FMX.Objects,
  FMX.TabControl, FMX.TreeView, FMX.Grid, FMX.Grid.Style, FMX.Controls.Presentation,
  FMX.ScrollBox, RuneBridge, RuneEventDispatch, RuneDataNavigation;

type
  /// <summary>A Designer-authored Rune Kit library browser: data, split panes, disclosure and tabs.</summary>
  TDataShowcaseFrame = class(TFrame)
    DataHeader, DataFeedback, DataNoteTitle: TLabel;
    DataTabStrip: TTabControl;
    DataTabCatalogue, DataTabNotes: TTabItem;
    DataSplit: TLayout;
    DataTree: TTreeView;
    DataCity, DataCityA, DataCityB, DataNature, DataNatureA: TTreeViewItem;
    DataGrid: TStringGrid;
    DataNameCol, DataTypeCol, DataCountCol: TStringColumn;
    DataDetails: TLayout;
    DataNotes: TLayout;
    DataDetailsText, DataNotesText: TLabel;
    DataReset: TButton;
  private
    FHost: PRuneHost;
    procedure ReportEvent(const AKind, Payload: string);
    procedure SwitchTab(const Payload: string);
  public
    /// <summary>Reset this worksheet using the same owner path as its in-page control.</summary>
    procedure ResetView;
    /// <summary>Load the unmodified stock FMX resource, mark the Rune roles and seed the catalog.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Bind the visible window's events after loading its tree. Dispatcher and host outlive this frame.</summary>
    procedure Bind(Host: PRuneHost; Dispatch: TRuneDispatcher);
  end;

implementation

uses System.SysUtils, System.JSON, System.Generics.Collections, RuneErrors;
{$R *.fmx}

constructor TDataShowcaseFrame.Create(AOwner: TComponent);
const
  Names: array [0 .. 4] of string = ('Harbor', 'Station', 'Museum', 'Shore', 'Grove');
  Groups: array [0 .. 4] of string = ('City', 'City', 'City', 'Nature', 'Nature');
  Counts: array [0 .. 4] of string = ('8', '21', '3', '12', '2');
var
  I: Integer;
begin
  inherited;
  ConfigureRuneTabStrip(DataTabStrip);
  ConfigureRuneSplitPane(DataSplit, 0.35, sdHorizontal, 'Tree width');
  ConfigureRuneDisclosure(DataDetails, True, 'Details');
  ConfigureRuneEditableGrid(DataGrid);
  DataCountCol.ReadOnly := True;
  DataDetailsText.Text := 'F2 or double-click to edit. Enter saves; Esc cancels. Sheets is read-only.';
  DataGrid.RowCount := Length(Names);
  for I := 0 to High(Names) do
  begin
    DataGrid.Cells[0, I] := Names[I];
    DataGrid.Cells[1, I] := Groups[I];
    DataGrid.Cells[2, I] := Counts[I];
  end;
  DataGrid.Row := 0;
  DataTree.Selected := DataCity;
  DataCity.IsExpanded := True;
  DataTabStrip.TabIndex := 0;
end;

procedure TDataShowcaseFrame.ReportEvent(const AKind, Payload: string);
var
  Value: TJSONValue;
  Event: TJSONObject;
  Key, Info, Op: string;
  Flag: Boolean;
  Ratio: Double;
  Bytes: UTF8String;
  Columns, Pair: TJSONArray;
  function CaptionOf(const Id: string): string;
  var
    Component: TComponent;
    Row: Integer;
  begin
    Component := FindComponent(Id);
    if Component is TTabItem then
      Exit(TTabItem(Component).Text);
    if Component is TTreeViewItem then
      Exit(TTreeViewItem(Component).Text);
    if Component is TColumn then
      Exit(TColumn(Component).Header);
    if Id.StartsWith('row.') and TryStrToInt(Id.Substring(4), Row) and (Row >= 0) and (Row < DataGrid.RowCount) then
      Exit(DataGrid.Cells[0, Row]);
    Result := Id;
  end;

begin
  Value := TJSONObject.ParseJSONValue(Payload);
  try
    if not(Value is TJSONObject) then
      raise ERuneProtocolError.Create('Expected a data control event.');
    Event := TJSONObject(Value);
    Info := AKind;
    Event.TryGetValue<string>('op', Op);
    if Event.TryGetValue<string>('key', Key) then
      Info := Info + ': ' + CaptionOf(Key);
    if Event.TryGetValue<Boolean>('descending', Flag) then
      if Flag then
        Info := Info + ' (descending)'
      else
        Info := Info + ' (ascending)';
    if Event.TryGetValue<Boolean>('open', Flag) then
      if Flag then
        Info := Info + ' (expanded)'
      else
        Info := Info + ' (collapsed)';
    if Event.TryGetValue<Double>('ratio', Ratio) then
      Info := Info + ': ' + IntToStr(Round(Ratio * 100)) + '%';
    if (Op = 'columns') and Event.TryGetValue<TJSONArray>('widths', Columns) and (Columns.Count > 0) and (Columns.Items[0] is TJSONArray) then
    begin
      Pair := TJSONArray(Columns.Items[0]);
      if (Pair.Count = 2) and (Pair.Items[1] is TJSONNumber) then
        Info := CaptionOf(Pair.Items[0].Value) + ': ' + IntToStr(Round(TJSONNumber(Pair.Items[1]).AsDouble)) + ' DIP';
    end;
    Bytes := UTF8String(Info);
    CheckRune('Data feedback', rune_bridge_push_text(FHost, 'DataFeedback', PAnsiChar(Bytes)));
  finally
    Value.Free;
  end;
end;

procedure TDataShowcaseFrame.SwitchTab(const Payload: string);
var
  V: TJSONValue;
  Id: string;
begin
  V := TJSONObject.ParseJSONValue(Payload);
  try
    if not(V is TJSONObject) or not TJSONObject(V).TryGetValue<string>('key', Id) then
      raise ERuneProtocolError.Create('Missing tab key.');
    if (Id <> 'DataTabCatalogue') and (Id <> 'DataTabNotes') then
      Exit;
    if Id = 'DataTabNotes' then
      DataTabStrip.ActiveTab := DataTabNotes
    else
      DataTabStrip.ActiveTab := DataTabCatalogue;
    ReportEvent('Tab', Payload);
  finally
    V.Free
  end;
end;

procedure TDataShowcaseFrame.ResetView;
begin
  SortRuneGrid(FHost, 'DataGrid', 'DataNameCol', False);
  SetRuneColumnWidth(FHost, 'DataGrid', 'DataNameCol', 158);
  SetRuneSplitRatio(FHost, 'DataSplit', 0.35);
  SetRuneTreeExpanded(FHost, 'DataTree', 'DataCity', True);
  SetRuneActiveTab(FHost, 'DataTabStrip', 'DataTabCatalogue');
  SwitchTab('{"key":"DataTabCatalogue"}');
end;

procedure TDataShowcaseFrame.Bind(Host: PRuneHost; Dispatch: TRuneDispatcher);
begin
  FHost := Host;
  Dispatch.RegisterHandler('DataTabStrip', 'select',
    procedure(const P: string)
    begin
      SwitchTab(P)
    end);
  Dispatch.RegisterHandler('DataTree', 'select',
    procedure(const P: string)
    begin
      ReportEvent('Node', P)
    end);
  Dispatch.RegisterHandler('DataTree', 'expand',
    procedure(const P: string)
    begin
      ReportEvent('Branch', P)
    end);
  Dispatch.RegisterHandler('DataGrid', 'select',
    procedure(const P: string)
    begin
      ReportEvent('Row', P)
    end);
  Dispatch.RegisterHandler('DataGrid', 'edit_cells',
    procedure(const P: string)
    begin
      ApplyRuneGridEdits(FHost, DataGrid, 'DataGrid', P);
      ReportEvent('Cell edits saved', P);
    end);
  Dispatch.RegisterHandler('DataGrid', 'sort',
    procedure(const P: string)
    begin
      ReportEvent('Sort', P)
    end);
  Dispatch.RegisterHandler('DataGrid', 'columns',
    procedure(const P: string)
    begin
      ReportEvent('Column widths changed', P)
    end);
  Dispatch.RegisterHandler('DataSplit', 'split',
    procedure(const P: string)
    begin
      ReportEvent('Divider', P)
    end);
  Dispatch.RegisterHandler('DataDetails', 'disclosure',
    procedure(const P: string)
    begin
      ReportEvent('Details', P)
    end);
  Dispatch.RegisterHandler('DataReset', 'press',
    procedure(const P: string)
    begin
      ResetView
    end);
end;

end.
