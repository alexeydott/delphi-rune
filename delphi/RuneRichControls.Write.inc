// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
procedure ValidateChart(const S: TRuneRichSpec);
var
  Cats, Ser: TRichMap;
  I, J, X: Integer;
begin
  CountMax(Length(S.Categories), MaxItems, 'categories');
  CountMax(Length(S.Series), MaxItems, 'series');
  if Int64(Length(S.Categories)) * Length(S.Series) > MaxSamples then
    Bad('chart sample budget exceeded');
  if S.Horizontal and (S.ChartKind <> rchartBar) then
    Bad('horizontal orientation requires a bar chart');
  if (S.ChartKind = rchartBar) and ((Length(S.Series) > 1) or ((Length(S.Categories) > 0) and (Length(S.Series) <> 1))) then
    Bad('a populated native bar chart requires exactly one series');
  Cats.Init(Length(S.Categories));
  Ser.Init(Length(S.Series));
  for I := 0 to High(S.Categories) do
  begin
    KeyText(S.Categories[I].Key);
    LabelText(S.Categories[I].LabelText);
    Cats.Add(S.Categories[I].Key, I)
  end;
  for I := 0 to High(S.Series) do
  begin
    KeyText(S.Series[I].Key);
    LabelText(S.Series[I].LabelText);
    FractionColor(S.Series[I].Color);
    Ser.Add(S.Series[I].Key, I);
    if Length(S.Series[I].Values) <> Length(S.Categories) then
      Bad('each series must cover every category');
    for J := 0 to High(S.Series[I].Values) do
      Finite(S.Series[I].Values[J])
  end;
  if (S.SelectedKey <> '') and not Cats.Find(S.SelectedKey, X) then
    Bad('selected chart key is not a category');
end;

procedure ValidateGraph(const S: TRuneRichSpec);
var
  NId, EId, Inputs, Outputs, Ends, Ports: TRichMap;
  K, InN, OutN, I, J, A, B, Idx, Tail, At, Seen: Integer;
  InType, OutType: array of string;
  Head, Next, Dest, InDeg, Queue: array of Integer;
  E: TRuneGraphEdge;
  procedure AddPort(const N: string; const P: TRuneGraphPort; IsInput: Boolean);
  var
    Pk: string;
  begin
    KeyText(P.Key);
    LabelText(P.LabelText);
    if P.DataType <> '' then
      KeyText(P.DataType);
    Pk := PairKey(N, P.Key);
    Ports.Add(Pk, 0);
    if IsInput then
    begin
      Inputs.Add(Pk, InN);
      InType[InN] := P.DataType;
      Inc(InN)
    end
    else
    begin
      Outputs.Add(Pk, OutN);
      OutType[OutN] := P.DataType;
      Inc(OutN)
    end
  end;
  procedure Selected(const Ids: TRuneRichStrings; const Catalogue: TRichMap);
  var
    Used: TRichMap;
    L, M: Integer;
  begin
    CountMax(Length(Ids), MaxItems, 'selection');
    Used.Init(Length(Ids));
    for L := 0 to High(Ids) do
    begin
      KeyText(Ids[L]);
      if not Catalogue.Find(Ids[L], M) then
        Bad('unknown selected graph key: ' + Ids[L]);
      Used.Add(Ids[L], L)
    end
  end;

begin
  CountMax(Length(S.Nodes), MaxItems, 'nodes');
  CountMax(Length(S.Edges), MaxItems, 'edges');
  InN := 0;
  OutN := 0;
  for I := 0 to High(S.Nodes) do
  begin
    PortBudget(InN + OutN, Length(S.Nodes[I].Inputs), Length(S.Nodes[I].Outputs));
    Inc(InN, Length(S.Nodes[I].Inputs));
    Inc(OutN, Length(S.Nodes[I].Outputs))
  end;
  NId.Init(Length(S.Nodes));
  EId.Init(Length(S.Edges));
  Ends.Init(Length(S.Edges));
  Ports.Init(InN + OutN);
  Inputs.Init(InN);
  Outputs.Init(OutN);
  SetLength(InType, InN);
  SetLength(OutType, OutN);
  InN := 0;
  OutN := 0;
  SetLength(Head, Length(S.Nodes));
  SetLength(InDeg, Length(S.Nodes));
  SetLength(Queue, Length(S.Nodes));
  SetLength(Next, Length(S.Edges));
  SetLength(Dest, Length(S.Edges));
  for I := 0 to High(S.Nodes) do
  begin
    KeyText(S.Nodes[I].Key);
    LabelText(S.Nodes[I].LabelText);
    Finite(S.Nodes[I].X);
    Finite(S.Nodes[I].Y);
    NId.Add(S.Nodes[I].Key, I);
    Head[I] := -1;
    for J := 0 to High(S.Nodes[I].Inputs) do
      AddPort(S.Nodes[I].Key, S.Nodes[I].Inputs[J], True);
    for J := 0 to High(S.Nodes[I].Outputs) do
      AddPort(S.Nodes[I].Key, S.Nodes[I].Outputs[J], False)
  end;
  for I := 0 to High(S.Edges) do
  begin
    E := S.Edges[I];
    KeyText(E.Key);
    KeyText(E.FromNode);
    KeyText(E.FromPort);
    KeyText(E.ToNode);
    KeyText(E.ToPort);
    EId.Add(E.Key, I);
    if not NId.Find(E.FromNode, A) or not NId.Find(E.ToNode, B) then
      Bad('edge references an unknown node');
    if not Outputs.Find(PairKey(E.FromNode, E.FromPort), Idx) or not Inputs.Find(PairKey(E.ToNode, E.ToPort), K) then
      Bad('edge must link an existing output and input');
    if (OutType[Idx] <> '') and (InType[K] <> '') and (OutType[Idx] <> InType[K]) then
      Bad('edge data types do not match');
    if not S.AllowParallelEdges then
      Ends.Add(PairKey(PairKey(E.FromNode, E.FromPort), PairKey(E.ToNode, E.ToPort)), I);
    if A = B then
    begin
      if not S.AllowSelfLoops then
        Bad('self-loop is disabled')
    end
    else
    begin
      Dest[I] := B;
      Next[I] := Head[A];
      Head[A] := I;
      Inc(InDeg[B])
    end
  end;
  if not S.AllowCycles then
  begin
    At := 0;
    Tail := 0;
    Seen := 0;
    for I := 0 to High(S.Nodes) do
      if InDeg[I] = 0 then
      begin
        Queue[Tail] := I;
        Inc(Tail)
      end;
    while At < Tail do
    begin
      A := Queue[At];
      Inc(At);
      Inc(Seen);
      J := Head[A];
      while J <> -1 do
      begin
        B := Dest[J];
        Dec(InDeg[B]);
        if InDeg[B] = 0 then
        begin
          Queue[Tail] := B;
          Inc(Tail)
        end;
        J := Next[J]
      end
    end;
    if Seen <> Length(S.Nodes) then
      Bad('directed graph cycle is disabled')
  end;
  Selected(S.SelectedNodes, NId);
  Selected(S.SelectedEdges, EId)
end;

procedure Validate(const S: TRuneRichSpec; Authored: Boolean);
begin
  LabelText(S.LabelText);
  case S.Kind of
    rrkChart:
      ValidateChart(S);
    rrkCodeEditor:
      begin
        ShortText(S.Language, 'language', 512);
        DocText(S.Text);
        CheckSelection(S.Text, S.Selection)
      end;
    rrkMarkdown:
      DocText(S.Source);
    rrkNodeGraph:
      ValidateGraph(S);
    rrkMedia:
      begin
        CountMax(S.MediaSource.ByteCount, MaxMediaBytes, 'media');
        if Authored and ((S.Transport <> rmtStopped) or (S.PositionMs <> 0)) then
          Bad('initial media must be stopped at zero');
        if (not Authored) and S.HasDuration and (S.PositionMs > S.DurationMs) then
          Bad('seek is beyond the duration')
      end;
  else
    Bad('unknown rich widget kind')
  end
end;

procedure Comma(var B: TWireBuilder; Index: Integer);
begin
  if Index <> 0 then
    B.Put(',')
end;

function StringsJson(const V: TRuneRichStrings): string;
var
  B: TWireBuilder;
  I: Integer;
begin
  CountMax(Length(V), MaxItems, 'selection');
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    Comma(B, I);
    KeyText(V[I]);
    B.Put(Quoted(V[I], 512))
  end;
  B.Put(']');
  Result := B.Done
end;

function CategoriesJson(const V: TRuneChartCategories): string;
var
  B: TWireBuilder;
  I: Integer;
begin
  CountMax(Length(V), MaxItems, 'categories');
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    KeyText(V[I].Key);
    LabelText(V[I].LabelText);
    Comma(B, I);
    B.Put('{"key":' + Quoted(V[I].Key, 512) + ',"label":' + Quoted(V[I].LabelText, 4096) + '}')
  end;
  B.Put(']');
  Result := B.Done
end;

function SeriesJson(const V: TRuneChartSeriesList): string;
var
  B: TWireBuilder;
  I, J, Count: Integer;
begin
  CountMax(Length(V), MaxItems, 'series');
  Count := 0;
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    CountMax(Length(V[I].Values), MaxItems, 'series values');
    Inc(Count, Length(V[I].Values));
    CountMax(Count, MaxSamples, 'samples');
    KeyText(V[I].Key);
    LabelText(V[I].LabelText);
    FractionColor(V[I].Color);
    Comma(B, I);
    B.Put('{"key":' + Quoted(V[I].Key, 512) + ',"label":' + Quoted(V[I].LabelText, 4096) + ',"color":' + Nullable(V[I].Color) + ',"values":[');
    for J := 0 to High(V[I].Values) do
    begin
      Comma(B, J);
      B.Put(Number(V[I].Values[J]))
    end;
    B.Put(']}')
  end;
  B.Put(']');
  Result := B.Done
end;

function PortsJson(const V: TRuneGraphPorts): string;
var
  B: TWireBuilder;
  I: Integer;
begin
  PortBudget(0, Length(V), 0);
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    KeyText(V[I].Key);
    LabelText(V[I].LabelText);
    if V[I].DataType <> '' then
      KeyText(V[I].DataType);
    Comma(B, I);
    B.Put('{"key":' + Quoted(V[I].Key, 512) + ',"label":' + Quoted(V[I].LabelText, 4096) + ',"data_type":' + Nullable(V[I].DataType) + '}')
  end;
  B.Put(']');
  Result := B.Done
end;

function NodesJson(const V: TRuneGraphNodes): string;
var
  B: TWireBuilder;
  I, Count: Integer;
begin
  CountMax(Length(V), MaxItems, 'nodes');
  Count := 0;
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    KeyText(V[I].Key);
    LabelText(V[I].LabelText);
    Count := PortBudget(Count, Length(V[I].Inputs), Length(V[I].Outputs));
    Comma(B, I);
    B.Put('{"key":' + Quoted(V[I].Key, 512) + ',"label":' + Quoted(V[I].LabelText, 4096) + ',"x":' + Number(V[I].X) + ',"y":' + Number(V[I].Y) + ',"inputs":' + PortsJson(V[I].Inputs) + ',"outputs":' +
      PortsJson(V[I].Outputs) + '}')
  end;
  B.Put(']');
  Result := B.Done
end;

function EdgeJson(const E: TRuneGraphEdge): string;
begin
  KeyText(E.Key);
  KeyText(E.FromNode);
  KeyText(E.FromPort);
  KeyText(E.ToNode);
  KeyText(E.ToPort);
  Result := '{"key":' + Quoted(E.Key, 512) + ',"from_node":' + Quoted(E.FromNode, 512) + ',"from_port":' + Quoted(E.FromPort, 512) + ',"to_node":' + Quoted(E.ToNode, 512) + ',"to_port":' +
    Quoted(E.ToPort, 512) + '}'
end;

function EdgesJson(const V: TRuneGraphEdges): string;
var
  B: TWireBuilder;
  I: Integer;
begin
  CountMax(Length(V), MaxItems, 'edges');
  B := Default (TWireBuilder);
  B.Put('[');
  for I := 0 to High(V) do
  begin
    Comma(B, I);
    B.Put(EdgeJson(V[I]))
  end;
  B.Put(']');
  Result := B.Done
end;

function SelectionJson(const V: TRuneCodeSelection): string;
begin
  Result := '{"anchor":' + string(UIntToStr(V.Anchor)) + ',"focus":' + string(UIntToStr(V.Focus)) + '}'
end;

function RichJson(const S: TRuneRichSpec; Fields: TRuneRichFields; Authored: Boolean): string;
const
  Names: array [TRuneRichField] of string = ('label', 'chart_kind', 'categories', 'series', 'horizontal', 'selected_key', 'text', 'language', 'read_only', 'wrap', 'selection', 'source', 'source',
    'transport', 'position_ms', 'nodes', 'edges', 'selected_nodes', 'selected_edges', 'allow_cycles', 'allow_parallel_edges', 'allow_self_loops');
var
  B: TWireBuilder;
  F: TRuneRichField;
  V: string;
  Has: Boolean;
begin
  if Ord(S.Kind) > Ord(High(TRuneRichKind)) then
    Bad('unknown rich kind');
  if (Fields - Applicable[S.Kind]) <> [] then
    Bad('owner patch contains property unrelated to ' + RichNames[S.Kind]);
  if Authored then
    Validate(S, True);
  B := Default (TWireBuilder);
  B.Put('{');
  Has := Authored;
  if Authored then
    B.Put('"type":' + Quoted(RichNames[S.Kind]));
  for F := Low(F) to High(F) do
    if F in Fields then
    begin
      case F of
        rrfLabel:
          begin
            LabelText(S.LabelText);
            V := Quoted(S.LabelText, 4096)
          end;
        rrfChartKind:
          begin
            if Ord(S.ChartKind) > Ord(High(ChartNames)) then
              Bad('unknown chart kind');
            V := Quoted(ChartNames[S.ChartKind])
          end;
        rrfCategories:
          V := CategoriesJson(S.Categories);
        rrfSeries:
          V := SeriesJson(S.Series);
        rrfHorizontal:
          V := Flag(S.Horizontal);
        rrfSelectedKey:
          if S.SelectedKey = '' then
            V := 'null'
          else
          begin
            KeyText(S.SelectedKey);
            V := Quoted(S.SelectedKey, 512)
          end;
        rrfText:
          V := Quoted(S.Text, MaxDocument);
        rrfLanguage:
          begin
            ShortText(S.Language, 'language', 512);
            V := Quoted(S.Language, 512)
          end;
        rrfReadOnly:
          V := Flag(S.ReadOnly);
        rrfWrap:
          V := Flag(S.Wrap);
        rrfSelection:
          V := SelectionJson(S.Selection);
        rrfSource:
          V := Quoted(S.Source, MaxDocument);
        rrfMediaSource:
          if S.MediaSource.IsEmpty then
            V := 'null'
          else
            V := '{"mime":"video/mp4","data_base64":"' + Encode64(S.MediaSource.FData) + '"}';
        rrfTransport:
          begin
            if Ord(S.Transport) > Ord(High(TransportNames)) then
              Bad('unknown media transport');
            V := Quoted(TransportNames[S.Transport])
          end;
        rrfPositionMs:
          V := string(UIntToStr(S.PositionMs));
        rrfNodes:
          V := NodesJson(S.Nodes);
        rrfEdges:
          V := EdgesJson(S.Edges);
        rrfSelectedNodes:
          V := StringsJson(S.SelectedNodes);
        rrfSelectedEdges:
          V := StringsJson(S.SelectedEdges);
        rrfAllowCycles:
          V := Flag(S.AllowCycles);
        rrfAllowParallelEdges:
          V := Flag(S.AllowParallelEdges);
        rrfAllowSelfLoops:
          V := Flag(S.AllowSelfLoops);
      else
        Bad('unknown property')
      end;
      if Has then
        B.Put(',');
      Has := True;
      B.Put('"' + Names[F] + '":');
      B.Put(V)
    end;
  B.Put('}');
  Result := B.Done
end;

function TRuneRichSpec.ToWidgetJson: string;
begin
  if Ord(Kind) > Ord(High(Applicable)) then
    Bad('unknown kind');
  Result := RichJson(Self, Applicable[Kind], True)
end;

function TRuneRichSpec.ToNodeJson(const Name: string; X, Y, Width, Height: Double): string;
begin
  NeedLine(Name, 'node name');
  if (Width < 0) or (Height < 0) then
    Bad('negative node size');
  Result := '{"name":' + Quoted(Name) + ',"kind":"widget","x":' + Number(X) + ',"y":' + Number(Y) + ',"w":' + Number(Width) + ',"h":' + Number(Height) + ',"widget":' + ToWidgetJson + '}'
end;

class procedure TRuneRichControl.ApplyAt(Host: PRuneHost; const Desired: TRuneRichState; Fields: TRuneRichFields);
var
  Name, U: UTF8String;
  Code: Integer;
  Op: string;
begin
  NeedLine(Desired.Id, 'target');
  if (Desired.Version.Generation = 0) or (Desired.Version.Revision = 0) then
    Bad('missing compare-and-set tokens');
  Name := InputUtf8(Desired.Id);
  U := InputUtf8('{"generation":' + string(UIntToStr(Desired.Version.Generation)) + ',"revision":' + string(UIntToStr(Desired.Version.Revision)) + ',"set":' + RichJson(Desired.Widget, Fields,
    False) + '}');
  Op := 'patch rich control ' + Desired.Id;
  Code := rune_bridge_control_patch_v1(Host, PAnsiChar(Name), PAnsiChar(U));
  if Code = RUNE_STALE then
    raise ERuneControlStaleError.CreateStatus(Op, Code, 'Re-read the current snapshot before retrying');
  CheckRune(Op, Code)
end;
