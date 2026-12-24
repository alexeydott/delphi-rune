// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVisibilityFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
procedure TestRuneVisibleData;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.Types, System.Generics.Collections, System.IOUtils,
  FMX.Types, FMX.Forms, FMX.Controls, FMX.Layouts, FMX.StdCtrls, FMX.Grid,
  FMX.Grid.Style, FMX.ListBox, FMX.TreeView, FMX.TabControl,
  RuneBridge, FmxToRuneJson, RuneInputs, RuneDataNavigation, RuneEventDispatch;

procedure Check(Value: Boolean; const Reason: string);
begin
  if not Value then
    raise Exception.Create('FMX visibility: ' + Reason);
end;

function FindNode(O: TJSONObject; const ID: string): TJSONObject;
var
  A: TJSONArray;
  I: Integer;
begin
  if O.GetValue<string>('name', '') = ID then
    Exit(O);
  if O.TryGetValue<TJSONArray>('children', A) then
    for I := 0 to A.Count - 1 do
    begin
      Result := FindNode(A.Items[I] as TJSONObject, ID);
      if Result <> nil then
        Exit;
    end;
  Result := nil;
end;

procedure TestRuneVisibleData;
var
  F: TForm;
  T: TTreeView;
  G: TStringGrid;
  Tabs: TTabControl;
  P: TTreeViewItem;
  L: TListBox;
  C: TComboBox;
  RG: TLayout;
  H: PRuneHost;
  Doc: TJSONObject;
  S: UTF8String;
  I: Integer;
  A, Cells: TJSONArray;
  N: TJSONObject;
  Item: TListBoxItem;
  Col: TStringColumn;
  R: TRadioButton;
  Tab: TTabItem;
  TempFile: string;
  Dispatch: TRuneDispatcher;
  Selections: Integer;
  function AddTree(Owner: TFmxObject; const ID: string): TTreeViewItem;
  begin
    Result := TTreeViewItem.Create(F);
    Result.Name := ID;
    Result.Text := ID;
    Result.Parent := Owner;
  end;
  procedure Mount(Control: TControl; const ID: string; Top: Integer);
  begin
    Control.Name := ID;
    Control.Parent := F;
    Control.SetBounds(0, Top, 240, 56);
  end;
  procedure SaveState(const Context: string);
  begin
    FreeAndNil(Doc);
    S := UTF8String(SerializeFormToRuneJson(F, True));
    Doc := TJSONObject.ParseJSONValue(UTF8ToString(S)) as TJSONObject;
    CheckRune('load FMX visibility fixture ' + Context, rune_bridge_load_tree(H, PAnsiChar(S)));
  end;
  function Data(const ID: string): TJSONObject;
  begin
    Result := FindNode(Doc, ID);
    Check(Result <> nil, 'missing ' + ID);
    Result := Result.GetValue<TJSONObject>('data_nav');
  end;
  function Input(const ID: string): TJSONObject;
  begin
    Result := FindNode(Doc, ID).GetValue<TJSONObject>('input');
  end;

begin
  F := TForm.CreateNew(nil);
  Doc := nil;
  H := nil;
  Dispatch := nil;
  Selections := 0;
  try
    F.ClientWidth := 260;
    F.ClientHeight := 360;
    T := TTreeView.Create(F);
    Mount(T, 'VisibleTree', 0);
    P := AddTree(T, 'TreeHiddenBranch');
    AddTree(P, 'TreeHiddenChild');
    P.Visible := False;
    P := AddTree(T, 'TreeKeptBranch');
    AddTree(P, 'TreeKeptChild');
    P.IsExpanded := False;
    G := TStringGrid.Create(F);
    Mount(G, 'VisibleGrid', 60);
    for I := 0 to 2 do
    begin
      Col := TStringColumn.Create(F);
      Col.Name := 'Column' + IntToStr(I);
      Col.Header := Col.Name;
      Col.Width := 75;
      Col.Parent := G;
    end;
    G.RowCount := 2;
    for I := 0 to 2 do
    begin
      G.Cells[I, 0] := 'a' + IntToStr(I);
      G.Cells[I, 1] := 'b' + IntToStr(I);
    end;
    G.Columns[1].Visible := False;
    G.Row := 1;
    Tabs := TTabControl.Create(F);
    Mount(Tabs, 'VisibleTabs', 120);
    ConfigureRuneTabStrip(Tabs);
    for I := 0 to 2 do
    begin
      Tab := TTabItem.Create(F);
      Tab.Name := 'Header' + IntToStr(I);
      Tab.Text := Tab.Name;
      Tab.Parent := Tabs;
    end;
    Tabs.Tabs[1].Visible := False;
    Tabs.TabIndex := 2;
    L := TListBox.Create(F);
    Mount(L, 'VisibleList', 180);
    L.ItemHeight := 24;
    C := TComboBox.Create(F);
    Mount(C, 'VisibleCombo', 240);
    RG := TLayout.Create(F);
    Mount(RG, 'VisibleRadios', 300);
    ConfigureRuneRadio(RG);
    for I := 0 to 2 do
    begin
      Item := TListBoxItem.Create(F);
      Item.Parent := L;
      Item.Text := 'List' + IntToStr(I);
      Item := TListBoxItem.Create(F);
      Item.Parent := C;
      Item.Text := 'Choice' + IntToStr(I);
      R := TRadioButton.Create(F);
      R.Parent := RG;
      R.Text := 'Radio' + IntToStr(I);
      R.Visible := I <> 1;
      R.IsChecked := I = 2;
    end;
    L.ListItems[1].Visible := False;
    L.ItemIndex := 0;
    C.ListItems[1].Visible := False;
    C.ItemIndex := 2;
    Dispatch := TRuneDispatcher.Create(F);
    Dispatch.RegisterHandler('VisibleList', 'select',
      procedure(const Payload: string)
      var
        E: TJSONObject;
        SourceIndex: Integer;
      begin
        E := TJSONObject.ParseJSONValue(Payload) as TJSONObject;
        try
          Check((E.GetValue<Integer>('index') = 1) and (E.GetValue<string>('key') = '2'), 'callback must use visible index and stable source key');
          SourceIndex := FindRuneListItemIndex(L, E.GetValue<string>('key'));
          Check(SourceIndex >= 0, 'visible callback key resolved');
          L.ItemIndex := SourceIndex;
          Inc(Selections);
        finally
          E.Free
        end;
      end);
    H := rune_host_create(@RuneEventTrampoline, Dispatch);
    Check(H <> nil, 'failed to create host');
    SaveState('mixed');
    N := Data('VisibleTree');
    A := N.GetValue<TJSONArray>('entries');
    Check((A.Count = 2) and (A.Items[0].GetValue<string>('key') = 'TreeKeptBranch') and (A.Items[1].GetValue<string>('key') = 'TreeKeptChild') and not A.Items[0].GetValue<Boolean>('expanded'),
      'collapsed vs explicitly hidden branch');
    N := Data('VisibleGrid');
    A := N.GetValue<TJSONArray>('columns');
    Check((A.Count = 2) and (A.Items[1].GetValue<string>('key') = 'Column2'), 'grid hidden column');
    A := N.GetValue<TJSONArray>('rows');
    Cells := A.Items[1].GetValue<TJSONArray>('cells');
    Check((A.Count = 2) and (Cells.Count = 2) and (Cells.Items[0].Value = 'b0') and (Cells.Items[1].Value = 'b2') and (N.GetValue<string>('active') = 'row.1'), 'grid source-cell index or selection');
    N := Data('VisibleTabs');
    A := N.GetValue<TJSONArray>('entries');
    Check((A.Count = 2) and (A.Items[1].GetValue<string>('key') = 'Header2') and (N.GetValue<string>('active') = 'Header2'), 'tab projection');
    N := FindNode(Doc, 'VisibleList');
    A := N.GetValue<TJSONArray>('items');
    Check((A.Count = 2) and (A.Items[1].GetValue<string>('key') = '2') and (N.GetValue<Integer>('selected_index') = 0), 'list keys and initial primary selection');
    Check((FindRuneListItemIndex(L, '1') = -1) and (FindRuneListItemIndex(L, 'missing') = -1), 'a hidden or absent row cannot resolve to a visible source row');
    CheckRune('select visible row 1', rune_bridge_select_item(H, 'VisibleList', 1));
    Dispatch.CheckCallbackError;
    Check((Selections = 1) and (L.ItemIndex = 2), 'event updates authored source row 2, not hidden row 1');
    SaveState('after real list selection');
    N := FindNode(Doc, 'VisibleList');
    A := N.GetValue<TJSONArray>('items');
    Check((N.GetValue<Integer>('selected_index') = 1) and (A.Items[1].GetValue<string>('key') = '2') and A.Items[1].GetValue<Boolean>('selected') and not A.Items[0].GetValue<Boolean>('selected'),
      'resnapshot retains the correct primary row');
    N := Input('VisibleCombo');
    A := N.GetValue<TJSONArray>('options');
    Check((A.Count = 2) and (N.GetValue<string>('selected') = '2') and (A.Items[1].GetValue<string>('key') = '2'), 'combo selection or source keys');
    N := Input('VisibleRadios');
    A := N.GetValue<TJSONArray>('options');
    Check((A.Count = 2) and (N.GetValue<string>('selected') = '2') and (A.Items[1].GetValue<string>('key') = '2'), 'radio selection or source keys');
    // All visible again: the middle source column and source option 2 keep their positions.
    G.Columns[1].Visible := True;
    Tabs.Tabs[1].Visible := True;
    T.Items[0].Visible := True;
    L.ListItems[1].Visible := True;
    C.ListItems[1].Visible := True;
    TRadioButton(RG.Controls[1]).Visible := True;
    SaveState('all visible');
    N := Data('VisibleGrid');
    Check((N.GetValue<TJSONArray>('columns').Count = 3) and (N.GetValue<TJSONArray>('rows').Items[1].GetValue<TJSONArray>('cells').Items[1].Value = 'b1'), 'restored grid projection');
    Check(Data('VisibleTree').GetValue<TJSONArray>('entries').Count = 4, 'restored tree');
    Check(Data('VisibleTabs').GetValue<TJSONArray>('entries').Count = 3, 'restored tabs');
    Check(FindNode(Doc, 'VisibleList').GetValue<Integer>('selected_index') = 2, 'restored visible-list position');
    Check(Input('VisibleCombo').GetValue<TJSONArray>('options').Count = 3, 'restored combo');
    Check(Input('VisibleRadios').GetValue<TJSONArray>('options').Count = 3, 'restored radio');
    SortRuneGrid(H, 'VisibleGrid', 'Column2', False);
    SetRuneActiveTab(H, 'VisibleTabs', 'Header2');
    SetRuneTreeExpanded(H, 'VisibleTree', 'TreeKeptBranch', True);
    SetRuneInputChoice(H, 'VisibleCombo', '2');
    SetRuneInputChoice(H, 'VisibleRadios', '2');
    for I := 0 to 2 do
    begin
      G.Columns[I].Visible := False;
      Tabs.Tabs[I].Visible := False;
      L.ListItems[I].Visible := False;
      C.ListItems[I].Visible := False;
      TRadioButton(RG.Controls[I]).Visible := False;
    end;
    T.Items[0].Visible := False;
    T.Items[1].Visible := False;
    SaveState('all hidden');
    N := Data('VisibleGrid');
    Check(N.GetValue<Boolean>('empty_view') and (N.GetValue<TJSONArray>('rows').Count = 0), 'empty grid');
    N := Data('VisibleTabs');
    Check(N.GetValue<Boolean>('empty_view') and (N.GetValue<TJSONArray>('entries').Count = 0), 'empty tabs');
    Check(Data('VisibleTree').GetValue<TJSONArray>('entries').Count = 0, 'empty tree');
    N := FindNode(Doc, 'VisibleList');
    Check((N.GetValue<TJSONArray>('items').Count = 0) and (N.GetValue<Integer>('selected_index') = -1), 'empty list');
    N := Input('VisibleCombo');
    Check((N.GetValue<TJSONArray>('options').Count = 0) and (N.GetValue('selected') is TJSONNull), 'empty combo');
    N := Input('VisibleRadios');
    Check((N.GetValue<TJSONArray>('options').Count = 0) and (N.GetValue('selected') is TJSONNull), 'empty radio');
    // Exercise the real packaged renderer, not only serialization or schema checks.
    TempFile := TPath.GetTempFileName;
    try
      S := UTF8String(TempFile);
      CheckRune('paint empty FMX controls', rune_bridge_render_headless_png(H, 260, 360, PAnsiChar(S)));
      Check(TFile.GetSize(TempFile) > 32, 'empty PNG');
    finally
      TFile.Delete(TempFile);
    end;
  finally
    if H <> nil then
      rune_host_destroy(H);
    Dispatch.Free;
    Doc.Free;
    F.Free;
  end;
end;

end.
