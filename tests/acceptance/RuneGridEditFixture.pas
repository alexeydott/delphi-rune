// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneGridEditFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Exercise stock-grid serialization and acknowledged edits against a real DLL, including rollback on a stale bridge value.</summary>
procedure TestRuneGridEdit;

implementation

uses System.SysUtils, System.JSON, FMX.Types, FMX.Forms, FMX.Grid, FMX.Grid.Style,
  RuneBridge, RuneDataNavigation, RuneErrors, FmxToRuneJson;

procedure TestRuneGridEdit;
const
  Good = '{"op":"edit_cells","edits":[{"row":"row.0","column":"NameCol","previous":"old","value":"地图"}]}';
  Bad = '{"op":"edit_cells","edits":[{"row":"row.0","column":"NameCol","previous":"地图","value":"NEW"},' + '{"row":"row.0","column":"GuardCol","previous":"","value":"BAD"}]}';
var
  F: TForm;
  G: TStringGrid;
  Col, Hidden, Guard: TStringColumn;
  H: PRuneHost;
  T: UTF8String;
  Rejected: Boolean;
begin
  F := TForm.CreateNew(nil);
  try
    F.Name := 'Root';
    G := TStringGrid.Create(F);
    G.Name := 'Grid';
    G.Parent := F;
    Hidden := TStringColumn.Create(F);
    Hidden.Name := 'SkipCol';
    G.AddObject(Hidden);
    Hidden.Visible := False;
    Col := TStringColumn.Create(F);
    Col.Name := 'NameCol';
    G.AddObject(Col);
    Guard := TStringColumn.Create(F);
    Guard.Name := 'GuardCol';
    G.AddObject(Guard);
    Guard.ReadOnly := True;
    G.RowCount := 2;
    G.Cells[1, 0] := 'old';
    G.Cells[1, 1] := 'aaa';
    if Pos('"editable":true', SerializeFormToRuneJson(F, True)) <> 0 then
      raise Exception.Create('Legacy data became writable.');
    G.TagString := 'author tag';
    ConfigureRuneEditableGrid(G);
    G.ReadOnly := True;
    if Pos('"editable":true', SerializeFormToRuneJson(F, True)) <> 0 then
      raise Exception.Create('Grid.ReadOnly lost.');
    G.ReadOnly := False;
    T := UTF8String(SerializeFormToRuneJson(F, True));
    if (G.TagString <> 'author tag') or (Pos('"editable":true', string(T)) = 0) or (Pos('SkipCol', string(T)) <> 0) then
      raise Exception.Create('Incorrect editable-grid projection.');
    H := rune_host_create(nil, nil);
    if H = nil then
      raise Exception.Create('Missing host.');
    try
      CheckRune('load grid fixture', rune_bridge_load_tree(H, PAnsiChar(T)));
      SortRuneGrid(H, 'Grid', 'NameCol', False);
      ApplyRuneGridEdits(H, G, 'Grid', Good);
      if (G.Cells[1, 0] <> '地图') or (G.Cells[1, 1] <> 'aaa') or (G.Cells[0, 0] <> '') then
        raise Exception.Create('Wrong source cell.');
      Rejected := False;
      try
        ApplyRuneGridEdits(H, G, 'Grid', Bad);
      except
        on ERuneProtocolError do
          Rejected := True
      end;
      if not Rejected or (G.Cells[1, 0] <> '地图') then
        raise Exception.Create('Invalid batch modified source.');
      SetRuneGridCell(H, 'Grid', 'row.0', 'NameCol', '地图', 'external');
      Rejected := False;
      try
        ApplyRuneGridEdits(H, G, 'Grid', StringReplace(StringReplace(Good, '地图', 'should rollback', []), 'old', '地图', []));
      except
        on ERuneBridgeError do
          Rejected := True
      end;
      if not Rejected or (G.Cells[1, 0] <> '地图') then
        raise Exception.Create('Stale bridge accepted; source was not restored.');
      SetRuneGridCell(H, 'Grid', 'row.0', 'NameCol', 'external', 'restored');
    finally
      rune_host_destroy(H)
    end;
  finally
    F.Free
  end;
end;

end.
