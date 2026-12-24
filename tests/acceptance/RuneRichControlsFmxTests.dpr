// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRichControlsFmxTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, System.Classes, System.JSON, System.Generics.Collections, System.Types, System.UITypes, FMX.Forms, FMX.Controls, FMX.Types, FMX.Layouts, FMX.Memo,
  RuneBridge, RuneControls, RuneRichControls, RuneControlsFmx, FmxToRuneJson, RuneErrors, RuneWireUtf8;

procedure Check(B: Boolean; const S: string);
begin
  if not B then
    raise Exception.Create(S)
end;

function ByName(O: TJSONObject; const N: string): TJSONObject;
var
  A: TJSONArray;
  I: Integer;
begin
  if O.GetValue<string>('name', '') = N then
    Exit(O);
  Result := nil;
  A := O.GetValue('children') as TJSONArray;
  if A <> nil then
    for I := 0 to A.Count - 1 do
    begin
      Result := ByName(A.Items[I] as TJSONObject, N);
      if Result <> nil then
        Exit
    end
end;

procedure Run(UseNative: Boolean);
var
  F: TForm;
  Code, Doc: TMemo;
  Chart, Graph, Video, Authored: TLayout;
  W: TJSONObject;
  V: TJSONValue;
  J: string;
  H: PRuneHost;
  U: UTF8String;
  R, S: TRuneRichSpec;
  T: TRuneRichState;
  Rejected: Boolean;
  function Mount(const Id: string): TLayout;
  begin
    Result := TLayout.Create(F);
    Result.Name := Id;
    Result.Parent := F;
    Result.SetBounds(18, 20, 280, 130)
  end;

begin
  Application.Initialize;
  F := TForm.CreateNew(nil);
  try
    F.Name := 'Root';
    F.ClientWidth := 900;
    F.ClientHeight := 620;
    Chart := Mount('Chart');
    Chart.Anchors := [TAnchorKind.akTop, TAnchorKind.akRight];
    Chart.Enabled := False;
    Chart.Tag := 42;
    S := TRuneRichSpec.Chart('Readings', rchartBar, [TRuneChartCategory.Make('a', 'North')], [TRuneChartSeries.Make('s', 'Series', [-2])]);
    ConfigureRuneRichControl(Chart, S);
    S.Series[0].Values[0] := 91;
    Graph := Mount('Graph');
    Graph.Visible := False;
    R := TRuneRichSpec.NodeGraph('Nodes', [], []);
    ConfigureRuneRichControl(Graph, R);
    Video := Mount('Video');
    ConfigureRuneRichControl(Video, TRuneRichSpec.Media('Player'));
    Code := TMemo.Create(F);
    Code.Name := 'Editor';
    Code.Parent := F;
    Code.Text := 'Initial';
    Code.SetBounds(5, 15, 320, 140);
    ConfigureRuneCodeMemo(Code, TRuneRichSpec.CodeEditor('Code', 'seed', 'plain'));
    Code.Text := 'X' + WideChar($D83D) + WideChar($DE42) + '!';
    Code.WordWrap := True;
    Code.ReadOnly := True;
    Code.SelStart := 1;
    Code.SelLength := 2;
    Doc := TMemo.Create(F);
    Doc.Parent := F;
    Doc.Name := 'Documentation';
    Doc.Text := 'Initial';
    ConfigureRuneMarkdownMemo(Doc, TRuneRichSpec.Markdown('Document', 'seed'));
    Doc.Text := '[Open](app:internal)';
    J := SerializeFormToRuneJson(F, True);
    V := TJSONObject.ParseJSONValue(J);
    try
      W := ByName(V as TJSONObject, 'Chart');
      Check((Chart.Tag = 42) and not W.GetValue<Boolean>('enabled') and W.GetValue<TJSONObject>('anchors').GetValue<Boolean>('right'), 'external generic FMX state');
      Check(not ByName(V as TJSONObject, 'Graph').GetValue<Boolean>('visible'), 'hidden source retained');
      W := ByName(V as TJSONObject, 'Editor').GetValue<TJSONObject>('widget');
      Check((W.GetValue<string>('text') = Code.Text) and W.GetValue<Boolean>('read_only') and W.GetValue<Boolean>('wrap'), 'live TMemo');
      Check((W.GetValue<TJSONObject>('selection').GetValue<Integer>('anchor') = 1) and (W.GetValue<TJSONObject>('selection').GetValue<Integer>('focus') = 3), 'true Unicode selection');
      Check(ByName(V as TJSONObject, 'Documentation').GetValue<TJSONObject>('widget').GetValue<string>('source') = Doc.Text, 'live markdown source');
    finally
      V.Free
    end;
    if UseNative then
    begin
      H := rune_host_create(nil, nil);
      Check(H <> nil, 'real host');
      try
        U := WireEncode(J);
        CheckRune('real projected tree', rune_bridge_load_tree(H, PAnsiChar(U)));
        T := TRuneRichControl.ReadState(H, 'Chart');
        Check(T.Widget.Series[0].Values[0] = -2, 'real copied chart array');
        T := TRuneRichControl.ReadState(H, 'Editor');
        Check((T.Widget.Selection.Focus = 3) and (T.Widget.Text = Code.Text) and T.Widget.ReadOnly, 'actual TMemo input');
        Check(TRuneRichControl.ReadState(H, 'Video').Widget.MediaSource.IsEmpty, 'actual media');
        Check(TRuneRichControl.ReadState(H, 'Graph').Widget.Kind = rrkNodeGraph, 'actual graph');
        Check(TRuneRichControl.ReadState(H, 'Documentation').Widget.Source = Doc.Text, 'actual markdown');
      finally
        rune_host_destroy(H)
      end
    end;
    Authored := TLayout.Create(F);
    Authored.Name := 'Undiscarded';
    Authored.Parent := Graph;
    Rejected := False;
    try
      SerializeFormToRuneJson(F, True)
    except
      on ERuneSerializationError do
        Rejected := True
    end;
    Check(Rejected, 'never discard an authored child of rich leaf');
  finally
    F.Free
  end;
  Writeln('PASS actual FMX TLayout/TMemo, visibility/anchors, live Unicode selection, deep copy, all 5 native projections and leaf protection; native=', UseNative)
end;

begin
  try
    if (ParamCount = 1) and (ParamStr(1) = '--wire') then
      Run(False)
    else if (ParamCount = 2) and (ParamStr(1) = '--native') then
    begin
      LoadBridgeLib(ParamStr(2));
      Run(True)
    end
    else
      raise Exception.Create('Usage: --wire | --native EXACT_LIB');
  except
    on X: Exception do
    begin
      Writeln(X.ClassName, ': ', X.Message);
      Halt(1)
    end
  end

end.