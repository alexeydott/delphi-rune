// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
function StringNode(V: TWireNode; const What: string): string;
begin
  if not(V is TJSONString) then
    Protocol(What + ' must be text');
{$IFDEF FPC}Result := WireJsonString(UTF8String(V.AsString)); {$ELSE}Result := V.Value; {$ENDIF}
  if Length(WireEncode(Result)) > JsonLimit then
    Protocol('oversized text')
end;

function RealNode(V: TWireNode): Double;
begin
{$IFDEF FPC} if (V = nil) or (V.JSONType <> jtNumber) then
    Protocol('chart sample requires a number');
  Result := V.AsFloat;
{$ELSE} if not(V is TJSONNumber) then
    Protocol('chart sample requires a number');
  Result := TJSONNumber(V).AsDouble; {$ENDIF}
  if IsNan(Result) or IsInfinite(Result) then
    Protocol('non-finite sample')
end;

function Arr(N: TWireNode; const Key: string; Limit: Integer): TJSONArray;
var
  V: TWireNode;
begin
  V := Field(N, Key);
  if not(V is TJSONArray) then
    Protocol(Key + ' requires an array');
  Result := TJSONArray(V);
  if Result.Count > Limit then
    Protocol(Key + ' exceeds its size limit')
end;

function ReadStrings(N: TWireNode; const Key: string): TRuneRichStrings;
var
  A: TJSONArray;
  I: Integer;
  Used: TRichMap;
begin
  Result := nil;
  A := Arr(N, Key, MaxItems);
  Used.Init(A.Count);
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    Result[I] := StringNode(A.Items[I], Key);
    KeyText(Result[I]);
    Used.Add(Result[I], I)
  end
end;

function SelectedValue(N: TWireNode; const Key: string): Cardinal;
var
  U: UInt64;
begin
  U := UIntField(N, Key);
  if U > High(Cardinal) then
    Protocol('out-of-range selection');
  Result := Cardinal(U)
end;

function ReadSelection(N: TWireNode): TRuneCodeSelection;
var
  O: TWireNode;
begin
  O := Field(N, 'selection');
  Result := TRuneCodeSelection.Make(SelectedValue(O, 'anchor'), SelectedValue(O, 'focus'))
end;

function ReadCategories(N: TWireNode): TRuneChartCategories;
var
  A: TJSONArray;
  I: Integer;
begin
  Result := nil;
  A := Arr(N, 'categories', MaxItems);
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
    Result[I] := TRuneChartCategory.Make(SValue(A.Items[I], 'key'), SValue(A.Items[I], 'label'))
end;

function ReadSeries(N: TWireNode): TRuneChartSeriesList;
var
  A, V: TJSONArray;
  E: TWireNode;
  I, J, Count: Integer;
begin
  Result := nil;
  A := Arr(N, 'series', MaxItems);
  Count := 0;
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    E := A.Items[I];
    Result[I].Key := SValue(E, 'key');
    Result[I].LabelText := SValue(E, 'label');
    Result[I].Color := NullText(E, 'color', True);
    V := Arr(E, 'values', MaxItems);
    Inc(Count, V.Count);
    CountMax(Count, MaxSamples, 'samples');
    SetLength(Result[I].Values, V.Count);
    for J := 0 to V.Count - 1 do
      Result[I].Values[J] := RealNode(V.Items[J])
  end
end;

function ReadPorts(N: TWireNode; const Key: string; var Count: Integer): TRuneGraphPorts;
var
  A: TJSONArray;
  I: Integer;
begin
  Result := nil;
  A := Arr(N, Key, MaxPorts - Count);
  Inc(Count, A.Count);
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
    Result[I] := TRuneGraphPort.Make(SValue(A.Items[I], 'key'), SValue(A.Items[I], 'label'), NullText(A.Items[I], 'data_type', True))
end;

function ReadNodes(N: TWireNode): TRuneGraphNodes;
var
  A: TJSONArray;
  E: TWireNode;
  I, Count: Integer;
begin
  Result := nil;
  A := Arr(N, 'nodes', MaxItems);
  Count := 0;
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    E := A.Items[I];
    Result[I].Key := SValue(E, 'key');
    Result[I].LabelText := SValue(E, 'label');
    Result[I].X := RealField(E, 'x');
    Result[I].Y := RealField(E, 'y');
    Result[I].Inputs := ReadPorts(E, 'inputs', Count);
    Result[I].Outputs := ReadPorts(E, 'outputs', Count)
  end
end;

function ReadEdge(N: TWireNode): TRuneGraphEdge;
begin
  Result := TRuneGraphEdge.Make(SValue(N, 'key'), SValue(N, 'from_node'), SValue(N, 'from_port'), SValue(N, 'to_node'), SValue(N, 'to_port'));
  KeyText(Result.Key);
  KeyText(Result.FromNode);
  KeyText(Result.FromPort);
  KeyText(Result.ToNode);
  KeyText(Result.ToPort)
end;

function ReadEdges(N: TWireNode): TRuneGraphEdges;
var
  A: TJSONArray;
  I: Integer;
begin
  Result := nil;
  A := Arr(N, 'edges', MaxItems);
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
    Result[I] := ReadEdge(A.Items[I])
end;

function ReadMoves(N: TWireNode): TRuneGraphMoves;
var
  A: TJSONArray;
  I: Integer;
  O: TWireNode;
  Used: TRichMap;
begin
  Result := nil;
  A := Arr(N, 'moves', MaxItems);
  if A.Count = 0 then
    Protocol('empty graph move');
  Used.Init(A.Count);
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    O := A.Items[I];
    Result[I].Key := SValue(O, 'key');
    KeyText(Result[I].Key);
    Used.Add(Result[I].Key, I);
    Result[I].X := RealField(O, 'x');
    Result[I].Y := RealField(O, 'y')
  end
end;

procedure MediaDetails(N: TWireNode; out Status: TRuneMediaStatus; out Known: Boolean; out Duration: UInt64; out Error: string);
var
  U: TWireNode;
begin
  Status := TRuneMediaStatus(EnumOf(StatusNames, SValue(N, 'status'), 'media status'));
  U := Field(N, 'duration_ms');
  if U = nil then
    Protocol('missing duration_ms');
  Known := not NullNode(U);
  Duration := 0;
  if Known then
    Duration := UIntField(N, 'duration_ms');
  Error := NullText(N, 'error', False);
  if (Status = rmsError) <> (Error <> '') then
    Protocol('media status and error disagree');
  if Known and (Duration > UInt64(High(Int64)) div 1000000) then
    Protocol('duration exceeds the backend clock');
end;

function MediaFromNode(N: TWireNode): TRuneMediaSource;
var
  V: TWireNode;
  D: TBytes;
begin
  V := Field(N, 'source');
  if NullNode(V) then
    Exit(TRuneMediaSource.Empty);
  if (V = nil) or (SValue(V, 'mime') <> 'video/mp4') then
    Protocol('expected an explicit local video/mp4 source');
  D := Decode64(SValue(V, 'data_base64'));
  Result.FData := D
end;

function KnownKind(const S: string; out K: TRuneRichKind): Boolean;
var
  I: TRuneRichKind;
begin
  for I := Low(I) to High(I) do
    if RichNames[I] = S then
    begin
      K := I;
      Exit(True)
    end;
  K := Low(I);
  Result := False
end;

function ReadSpec(O: TWireNode): TRuneRichSpec;
var
  S: TRuneRichSpec;
  K: TRuneRichKind;
begin
  if not KnownKind(SValue(O, 'type'), K) then
    Protocol('not a rich widget');
  S := Initial(K, SValue(O, 'label'));
  case K of
    rrkChart:
      begin
        S.ChartKind := TRuneChartKind(EnumOf(ChartNames, SValue(O, 'chart_kind'), 'chart kind'));
        S.Categories := ReadCategories(O);
        S.Series := ReadSeries(O);
        S.Horizontal := BoolValue(O, 'horizontal', False, False);
        S.SelectedKey := NullText(O, 'selected_key', False)
      end;
    rrkCodeEditor:
      begin
        S.Text := SValue(O, 'text');
        S.Language := SValue(O, 'language');
        S.ReadOnly := BoolValue(O, 'read_only', False, False);
        S.Wrap := BoolValue(O, 'wrap', False, False);
        S.Selection := ReadSelection(O)
      end;
    rrkMarkdown:
      S.Source := SValue(O, 'source');
    rrkMedia:
      begin
        S.MediaSource := MediaFromNode(O);
        S.Transport := TRuneMediaTransport(EnumOf(TransportNames, SValue(O, 'transport'), 'transport'));
        S.PositionMs := UIntField(O, 'position_ms');
        MediaDetails(O, S.MediaStatus, S.HasDuration, S.DurationMs, S.MediaError)
      end;
    rrkNodeGraph:
      begin
        S.Nodes := ReadNodes(O);
        S.Edges := ReadEdges(O);
        S.SelectedNodes := ReadStrings(O, 'selected_nodes');
        S.SelectedEdges := ReadStrings(O, 'selected_edges');
        S.ReadOnly := BoolValue(O, 'read_only', False, False);
        S.AllowCycles := BoolValue(O, 'allow_cycles', False, False);
        S.AllowParallelEdges := BoolValue(O, 'allow_parallel_edges', False, False);
        S.AllowSelfLoops := BoolValue(O, 'allow_self_loops', False, False)
      end
  end;
  Validate(S, False);
  Result := S;
end;

class function TRuneRichControl.ReadState(Host: PRuneHost; const TargetId: string): TRuneRichState;
var
  O: TWireNode;
  S: TRuneRichState;
begin
  NeedLine(TargetId, 'target');
  O := ParseObject(ReadRuneControlJson(Host, InputUtf8(TargetId)));
  try
    try
      S.Id := SValue(O, 'id');
      if S.Id <> TargetId then
        Protocol('snapshot target mismatch');
      ReadVersion(O, S.Version);
      S.Widget := ReadSpec(Field(O, 'widget'));
      Result := S
    except
      on E: ERuneBridgeInputError do
        raise ERuneProtocolError.Create('Invalid rich snapshot: ' + string(E.Message))
    end
  finally
    O.Free
  end
end;

function HexDigit(C: Char): Integer;
begin
  case C of
    '0' .. '9':
      Exit(Ord(C) - 48);
    'a' .. 'f':
      Exit(Ord(C) - 87);
    'A' .. 'F':
      Exit(Ord(C) - 55)
  end;
  Result := -1
end;

function BoundedDigits(const S: string; Max: Integer; LeadingZero: Boolean): Boolean;
var
  I, N: Integer;
begin
  Result := False;
  if (S = '') or ((not LeadingZero) and (Length(S) > 1) and (S[1] = '0')) then
    Exit;
  N := 0;
  for I := 1 to Length(S) do
  begin
    if (S[I] < '0') or (S[I] > '9') then
      Exit;
    N := N * 10 + Ord(S[I]) - 48;
    if N > Max then
      Exit
  end;
  Result := True
end;

function IpV4Tail(const S: string): Boolean;
var
  P, I, N: Integer;
begin
  Result := False;
  P := 1;
  N := 0;
  for I := 1 to Length(S) + 1 do
    if (I > Length(S)) or (S[I] = '.') then
    begin
      if not BoundedDigits(Copy(S, P, I - P), 255, False) then
        Exit;
      Inc(N);
      P := I + 1
    end;
  Result := N = 4
end;

function IpV6(const S: string): Boolean;
var
  DoubleAt, G: Integer;
  function Groups(const Part: string; LastPart: Boolean): Boolean;
  var
    P, I, J: Integer;
    Token: string;
  begin
    Result := False;
    if Part = '' then
      Exit(True);
    P := 1;
    for I := 1 to Length(Part) + 1 do
      if (I > Length(Part)) or (Part[I] = ':') then
      begin
        Token := Copy(Part, P, I - P);
        if Token = '' then
          Exit;
        if Pos('.', Token) > 0 then
        begin
          if not LastPart or (I <= Length(Part)) or not IpV4Tail(Token) then
            Exit;
          Inc(G, 2)
        end
        else
        begin
          if Length(Token) > 4 then
            Exit;
          for J := 1 to Length(Token) do
            if HexDigit(Token[J]) < 0 then
              Exit;
          Inc(G)
        end;
        if G > 8 then
          Exit;
        P := I + 1
      end;
    Result := True
  end;

begin
  G := 0;
  DoubleAt := Pos('::', S);
  if DoubleAt = 0 then
    Exit(Groups(S, True) and (G = 8));
  Result := Groups(Copy(S, 1, DoubleAt - 1), False) and Groups(Copy(S, DoubleAt + 2, MaxInt), True) and (G < 8)
end;

function Authority(const A: string): Boolean;
var
  I, P, K, At: Integer;
  Host, Port: string;
begin
  Result := False;
  if (A = '') or (Pos('@', A) > 0) then
    Exit;
  if A[1] = '[' then
  begin
    At := Pos(']', A);
    if (At < 3) or not IpV6(Copy(A, 2, At - 2)) then
      Exit;
    if At = Length(A) then
      Exit(True);
    Exit((A[At + 1] = ':') and BoundedDigits(Copy(A, At + 2, MaxInt), 65535, True))
  end;
  At := Pos(':', A);
  if At > 0 then
  begin
    Host := Copy(A, 1, At - 1);
    Port := Copy(A, At + 1, MaxInt);
    if not BoundedDigits(Port, 65535, True) then
      Exit
  end
  else
    Host := A;
  if (Host <> '') and (Host[Length(Host)] = '.') then
    Delete(Host, Length(Host), 1);
  if (Host = '') or (Length(Host) > 253) then
    Exit;
  P := 1;
  for I := 1 to Length(Host) + 1 do
    if (I > Length(Host)) or (Host[I] = '.') then
    begin
      if (I = P) or (I - P > 63) or (Host[P] = '-') or (Host[I - 1] = '-') then
        Exit;
      for K := P to I - 1 do
        if not(((Host[K] >= 'A') and (Host[K] <= 'Z')) or ((Host[K] >= 'a') and (Host[K] <= 'z')) or ((Host[K] >= '0') and (Host[K] <= '9')) or (Host[K] = '-')) then
          Exit;
      P := I + 1
    end;
  Result := True
end;

function OwnerHref(const S: string): Boolean;
var
  I, At, EndAt, C, H, L: Integer;
  Scheme, Body, A: string;
begin
  Result := False;
  if (S = '') or (Length(InputUtf8(S)) > 4096) then
    Exit;
  for I := 1 to Length(S) do
  begin
    C := Ord(S[I]);
    if (C <= 32) or ((C >= 127) and (C <= 160)) or (C = $1680) or ((C >= $2000) and (C <= $200A)) or (C = $2028) or (C = $2029) or (C = $202F) or (C = $205F) or (C = $3000) or (S[I] = '\') or
      (S[I] = '<') or (S[I] = '>') or (S[I] = '"') or (C = 39) then
      Exit;
    if S[I] = '%' then
    begin
      if I + 2 > Length(S) then
        Exit;
      H := HexDigit(S[I + 1]);
      L := HexDigit(S[I + 2]);
      if (H < 0) or (L < 0) then
        Exit;
      C := H * 16 + L;
      if (C < 32) or (C = 127) or (C = 92) then
        Exit
    end
  end;
  At := Pos(':', S);
  if At < 2 then
    Exit;
  Scheme := '';
  for I := 1 to At - 1 do
  begin
    if (S[I] >= 'A') and (S[I] <= 'Z') then
      Scheme := Scheme + Char(Ord(S[I]) + 32)
    else
      Scheme := Scheme + S[I]
  end;
  Body := Copy(S, At + 1, MaxInt);
  if Body = '' then
    Exit;
  if Scheme = 'app' then
    Exit((Body[1] <> '/') and (Body[1] <> '#') and (Body[1] <> '?'));
  if Scheme = 'mailto' then
  begin
    EndAt := Pos('?', Body);
    if EndAt > 0 then
      A := Copy(Body, 1, EndAt - 1)
    else
      A := Body;
    At := Pos('@', A);
    Exit((At > 1) and (At < Length(A)) and (Pos('@', Copy(A, At + 1, MaxInt)) = 0) and (Pos('/', A) = 0) and (Pos('#', A) = 0) and (Pos(':', A) = 0))
  end;
  if (Scheme <> 'https') or (Copy(Body, 1, 2) <> '//') then
    Exit;
  EndAt := 3;
  while (EndAt <= Length(Body)) and (Body[EndAt] <> '/') and (Body[EndAt] <> '?') and (Body[EndAt] <> '#') do
    Inc(EndAt);
  Result := Authority(Copy(Body, 3, EndAt - 3))
end;

procedure EventFieldsOK(N: TWireNode; const Allowed: string);
const
  Data: array [0 .. 18] of string = ('key', 'href', 'text', 'selection', 'selected_nodes', 'selected_edges', 'moves', 'edge', 'node_keys', 'edge_keys', 'transport', 'position_ms', 'status',
    'duration_ms', 'error', 'pan_x', 'pan_y', 'zoom', 'source');
var
  I: Integer;
begin
  for I := Low(Data) to High(Data) do
    if (Field(N, Data[I]) <> nil) and (Pos('|' + Data[I] + '|', Allowed) = 0) then
      Protocol('irrelevant event field ' + Data[I]);
end;

class function TRuneRichControl.TryDecodeEvent(const RoutedName, EventName, Payload: string; out Event: TRuneRichEvent): Boolean;
var
  O: TWireNode;
  E: TRuneRichEvent;
  TypeName, Action, Phase: string;
  K: TRuneRichKind;
  Basic: TRuneControlKind;
begin
  Event := Default (TRuneRichEvent);
  if not((EventName = 'control_action') or (EventName = 'control_change') or (EventName = 'control_status')) then
    Exit(False);
  O := ParseObject(Payload);
  try
    try
      TypeName := SValue(O, 'type');
      if not KnownKind(TypeName, K) then
      begin
        for Basic := Low(Basic) to High(Basic) do
          if RuneControlKindName(Basic) = TypeName then
          begin
            if EventName = 'control_status' then
              Protocol('unexpected status from ordinary widget');
            Exit(False)
          end;
        Protocol('unknown rich/ordinary widget ' + TypeName)
      end;
      E := Default (TRuneRichEvent);
      E.Kind := K;
      E.TargetId := SValue(O, 'id');
      NeedLine(E.TargetId, 'target');
      if E.TargetId <> RoutedName then
        Protocol('event target mismatch');
      ReadVersion(O, E.Version);
      Phase := SValue(O, 'phase');
      Action := SValue(O, 'action');
      E.Action := TRuneRichAction(EnumOf(ActionNames, Action, 'action'));
      if EventName = 'control_status' then
      begin
        if (K <> rrkMedia) or (E.Action <> rraStatus) or (Phase <> 'status') then
          Protocol('invalid backend status envelope');
        EventFieldsOK(O, '|status|duration_ms|error|position_ms|');
        MediaDetails(O, E.MediaStatus, E.HasDuration, E.DurationMs, E.MediaError);
        E.PositionMs := UIntField(O, 'position_ms');
        if (E.PositionMs > UInt64(High(Int64)) div 1000000) or (E.HasDuration and (E.PositionMs > E.DurationMs)) then
          Protocol('invalid status position')
      end
      else
      begin
        if (Phase <> 'commit') or ((EventName = 'control_action') <> ((K = rrkMarkdown) or ((K = rrkNodeGraph) and (E.Action = rraViewport)))) then
          Protocol('invalid user event envelope');
        case K of
          rrkChart:
            begin
              if E.Action <> rraSelect then
                Protocol('chart selection action required');
              EventFieldsOK(O, '|key|');
              E.Key := SValue(O, 'key');
              KeyText(E.Key)
            end;
          rrkCodeEditor:
            begin
              if E.Action <> rraCommit then
                Protocol('editor commit action required');
              EventFieldsOK(O, '|text|selection|');
              E.Text := SValue(O, 'text');
              DocText(E.Text);
              E.Selection := ReadSelection(O);
              CheckSelection(E.Text, E.Selection)
            end;
          rrkMarkdown:
            begin
              if E.Action <> rraLink then
                Protocol('link action required');
              EventFieldsOK(O, '|href|');
              E.Href := SValue(O, 'href');
              if not OwnerHref(E.Href) then
                Protocol('unsupported link request')
            end;
          rrkMedia:
            begin
              if not(E.Action in [rraPlay, rraPause, rraStop, rraSeek]) then
                Protocol('media transport action required');
              EventFieldsOK(O, '|transport|position_ms|');
              E.Transport := TRuneMediaTransport(EnumOf(TransportNames, SValue(O, 'transport'), 'transport'));
              E.PositionMs := UIntField(O, 'position_ms');
              if (E.PositionMs > UInt64(High(Int64)) div 1000000) or ((E.Action = rraPlay) and (E.Transport <> rmtPlaying)) or ((E.Action = rraPause) and (E.Transport <> rmtPaused)) or
                ((E.Action = rraStop) and ((E.Transport <> rmtStopped) or (E.PositionMs <> 0))) then
                Protocol('contradictory transport')
            end;
          rrkNodeGraph:
            case E.Action of
              rraSelect:
                begin
                  EventFieldsOK(O, '|selected_nodes|selected_edges|');
                  E.SelectedNodes := ReadStrings(O, 'selected_nodes');
                  E.SelectedEdges := ReadStrings(O, 'selected_edges')
                end;
              rraViewport:
                begin
                  EventFieldsOK(O, '|pan_x|pan_y|zoom|');
                  E.PanX := RealField(O, 'pan_x');
                  E.PanY := RealField(O, 'pan_y');
                  E.Zoom := RealField(O, 'zoom');
                  Finite(E.PanX);
                  Finite(E.PanY);
                  Finite(E.Zoom);
                  if E.Zoom <= 0 then
                    Protocol('positive camera zoom required')
                end;
              rraMove:
                begin
                  EventFieldsOK(O, '|moves|');
                  E.Moves := ReadMoves(O)
                end;
              rraConnect:
                begin
                  EventFieldsOK(O, '|edge|');
                  E.Edge := ReadEdge(Field(O, 'edge'))
                end;
              rraDelete:
                begin
                  EventFieldsOK(O, '|node_keys|edge_keys|');
                  E.NodeKeys := ReadStrings(O, 'node_keys');
                  E.EdgeKeys := ReadStrings(O, 'edge_keys');
                  if (Length(E.NodeKeys) = 0) and (Length(E.EdgeKeys) = 0) then
                    Protocol('empty delete')
                end;
            else
              Protocol('unknown graph action')
            end;
        end
      end;
      Event := E;
      Result := True
    except
      on X: ERuneBridgeInputError do
        raise ERuneProtocolError.Create('Invalid rich event: ' + string(X.Message))
    end
  finally
    O.Free
  end
end;
