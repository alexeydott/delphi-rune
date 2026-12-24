// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
const
  MaxItems = 4096;
  MaxPorts = 16384;
  MaxSamples = 262144;
  MaxDocument = 1024 * 1024;
  MaxMediaBytes = 6 * 1024 * 1024;
  Base64Chars: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

procedure CountMax(N, Max: Integer; const What: string);
begin
  if (N < 0) or (N > Max) then
    Bad(What + ' exceeds its size limit')
end;

{ One graph-wide budget. A dense node may use every port in one direction. }
function PortBudget(Used: Integer; Inputs, Outputs: NativeInt): Integer;
begin
  if (Used < 0) or (Used > MaxPorts) or (Inputs < 0) or (Inputs > MaxPorts - Used) or (Outputs < 0) or (Outputs > MaxPorts - Used - Inputs) then
    raise ERuneBridgeInputError.CreateStatus('rich graph ports', RUNE_BAD_RANGE, 'Graph exceeds 16384 total input/output ports');
  Result := Used + Integer(Inputs) + Integer(Outputs)
end;

procedure ShortText(const S, Name: string; Max: Integer);
begin
  NeedLine(S, Name);
  if (Length(S) > Max) or (Length(InputUtf8(S)) > Max) then
    Bad(Name + ' exceeds its UTF-8 byte limit')
end;

procedure KeyText(const S: string);
begin
  ShortText(S, 'key', 512)
end;

procedure LabelText(const S: string);
begin
  ShortText(S, 'label', 4096)
end;

procedure FractionColor(const C: string);
var
  I: Integer;
begin
  if C = '' then
    Exit;
  if (Length(C) <> 7) or (C[1] <> '#') then
    Bad('expected #RRGGBB');
  for I := 2 to 7 do
    if not(((C[I] >= '0') and (C[I] <= '9')) or ((C[I] >= 'A') and (C[I] <= 'F')) or ((C[I] >= 'a') and (C[I] <= 'f'))) then
      Bad('expected #RRGGBB');
end;

procedure DocText(const S: string);
begin
  if (Length(S) > MaxDocument) or (Length(InputUtf8(S)) > MaxDocument) then
    Bad('document exceeds one MiB of UTF-8')
end;

procedure CheckSelection(const S: string; const V: TRuneCodeSelection);
  procedure Boundary(P: Cardinal);
  begin
    if UInt64(P) > UInt64(Length(S)) then
      Bad('selection is outside the text');
    if (P > 0) and (P < Cardinal(Length(S))) and (Ord(S[P]) >= $D800) and (Ord(S[P]) <= $DBFF) and (Ord(S[P + 1]) >= $DC00) and (Ord(S[P + 1]) <= $DFFF) then
      Bad('selection splits a UTF-16 surrogate pair');
  end;

begin
  Boundary(V.Anchor);
  Boundary(V.Focus)
end;

procedure Finite(D: Double);
begin
  if IsNan(D) or IsInfinite(D) or (Abs(D) > 3.4028234663852886e38) then
    Bad('finite native f32 required')
end;

function Number(D: Double): string;
var
  F: TFormatSettings;
begin
  Finite(D); {$IFDEF FPC}F := DefaultFormatSettings; {$ELSE}F := TFormatSettings.Invariant; {$ENDIF}
  F.DecimalSeparator := '.';
  Result := string(FloatToStrF(D, ffGeneral, 17, 0, F))
end;

class function TRuneChartCategory.Make(const Key, LabelText: string): TRuneChartCategory;
begin
  Result.Key := Key;
  Result.LabelText := LabelText
end;

class function TRuneChartSeries.Make(const Key, LabelText: string; const Values: array of Double; const Color: string): TRuneChartSeries;
var
  I: Integer;
begin
  CountMax(Length(Values), MaxItems, 'series values');
  Result.Key := Key;
  Result.LabelText := LabelText;
  Result.Color := Color;
  SetLength(Result.Values, Length(Values));
  for I := 0 to High(Values) do
    Result.Values[I] := Values[I]
end;

class function TRuneCodeSelection.Make(Anchor, Focus: Cardinal): TRuneCodeSelection;
begin
  Result.Anchor := Anchor;
  Result.Focus := Focus
end;

class function TRuneGraphPort.Make(const Key, LabelText: string; const DataType: string): TRuneGraphPort;
begin
  Result.Key := Key;
  Result.LabelText := LabelText;
  Result.DataType := DataType
end;

class function TRuneGraphNode.Make(const Key, LabelText: string; X, Y: Double; const Inputs, Outputs: array of TRuneGraphPort): TRuneGraphNode;
var
  I: Integer;
begin
  PortBudget(0, Length(Inputs), Length(Outputs));
  Result.Key := Key;
  Result.LabelText := LabelText;
  Result.X := X;
  Result.Y := Y;
  SetLength(Result.Inputs, Length(Inputs));
  for I := 0 to High(Inputs) do
    Result.Inputs[I] := Inputs[I];
  SetLength(Result.Outputs, Length(Outputs));
  for I := 0 to High(Outputs) do
    Result.Outputs[I] := Outputs[I]
end;

class function TRuneGraphEdge.Make(const Key, FromNode, FromPort, ToNode, ToPort: string): TRuneGraphEdge;
begin
  Result.Key := Key;
  Result.FromNode := FromNode;
  Result.FromPort := FromPort;
  Result.ToNode := ToNode;
  Result.ToPort := ToPort
end;

class function TRuneMediaSource.Empty: TRuneMediaSource;
begin
  Result.FData := nil
end;

procedure CheckMp4Prefix(const D: TBytes);
var
  BoxSize: UInt64;
  I, Header: Integer;
begin
  if Length(D) < 16 then
    Bad('expected a local MP4 ftyp box');
  if not((D[4] = Ord('f')) and (D[5] = Ord('t')) and (D[6] = Ord('y')) and (D[7] = Ord('p'))) then
    Bad('expected a local MP4 ftyp box');
  BoxSize := 0;
  for I := 0 to 3 do
    BoxSize := BoxSize * 256 + D[I];
  Header := 8;
  if BoxSize = 1 then
  begin
    Header := 16;
    if Length(D) < 24 then
      Bad('truncated MP4 extended box');
    for I := 8 to 11 do
      if D[I] <> 0 then
        Bad('oversized MP4 header');
    BoxSize := 0;
    for I := 12 to 15 do
      BoxSize := BoxSize * 256 + D[I]
  end;
  if BoxSize = 0 then
    BoxSize := UInt64(Length(D));
  if (BoxSize < UInt64(Header + 8)) or (BoxSize > UInt64(Length(D))) or ((BoxSize - UInt64(Header + 8)) mod 4 <> 0) then
    Bad('invalid MP4 ftyp size');
  { Native validates the entire container, local tracks, AVC and dref. Never launch a decoder here. }
end;

class function TRuneMediaSource.Mp4Bytes(const Bytes: TBytes): TRuneMediaSource;
begin
  if (Length(Bytes) = 0) or (Length(Bytes) > MaxMediaBytes) then
    Bad('MP4 source must contain 1..6291456 bytes');
  CheckMp4Prefix(Bytes);
  Result.FData := Copy(Bytes, 0, Length(Bytes))
end;

class function TRuneMediaSource.Mp4Stream(Stream: TStream): TRuneMediaSource;
var
  B: array [0 .. 8191] of Byte;
  N, Used, Cap: Integer;
  D: TBytes;
begin
  if Stream = nil then
    Bad('missing local MP4 stream');
  Used := 0;
  D := nil;
  repeat
    N := Stream.Read(B[0], SizeOf(B));
    if (N < 0) or (N > SizeOf(B)) then
      Bad('stream returned an invalid byte count');
    if N = 0 then
      Break;
    if Used > MaxMediaBytes - N then
      Bad('MP4 stream exceeds 6 MiB');
    if (Used + N) > Length(D) then
    begin
      Cap := Length(D) * 2;
      if Cap < Used + N then
        Cap := Used + N;
      if Cap > MaxMediaBytes then
        Cap := MaxMediaBytes;
      SetLength(D, Cap)
    end;
    Move(B[0], D[Used], N);
    Inc(Used, N);
  until False;
  if Used = 0 then
    Bad('empty MP4 stream');
  SetLength(D, Used);
  CheckMp4Prefix(D);
  Result.FData := D;
end;

function TRuneMediaSource.IsEmpty: Boolean;
begin
  Result := Length(FData) = 0
end;

function TRuneMediaSource.Bytes: TBytes;
begin
  Result := Copy(FData, 0, Length(FData))
end;

function TRuneMediaSource.ByteCount: Integer;
begin
  Result := Length(FData)
end;

function Encode64(const D: TBytes): string;
var
  I, J, N, A, B, C: Integer;
begin
  N := Length(D);
  CountMax(N, MaxMediaBytes, 'media');
  SetLength(Result, ((N + 2) div 3) * 4);
  I := 0;
  J := 1;
  while I < N do
  begin
    A := D[I];
    B := 0;
    C := 0;
    if I + 1 < N then
      B := D[I + 1];
    if I + 2 < N then
      C := D[I + 2];
    Result[J] := Base64Chars[(A shr 2) + 1];
    Result[J + 1] := Base64Chars[(((A and 3) shl 4) or (B shr 4)) + 1];
    if I + 1 < N then
      Result[J + 2] := Base64Chars[(((B and 15) shl 2) or (C shr 6)) + 1]
    else
      Result[J + 2] := '=';
    if I + 2 < N then
      Result[J + 3] := Base64Chars[(C and 63) + 1]
    else
      Result[J + 3] := '=';
    Inc(I, 3);
    Inc(J, 4)
  end;
end;

function Decode64(const S: string): TBytes;
var
  I, J, N, Padding, A, B, C, D: Integer;
  function Digit(C: Char): Integer;
  begin
    if (C >= 'A') and (C <= 'Z') then
      Exit(Ord(C) - 65);
    if (C >= 'a') and (C <= 'z') then
      Exit(Ord(C) - 97 + 26);
    if (C >= '0') and (C <= '9') then
      Exit(Ord(C) - 48 + 52);
    if C = '+' then
      Exit(62);
    if C = '/' then
      Exit(63);
    Protocol('noncanonical base64');
    Result := 0
  end;

begin
  Result := nil;
  N := Length(S);
  if (N = 0) or (N > 8 * 1024 * 1024) or (N mod 4 <> 0) then
    Protocol('invalid media size/base64 length');
  Padding := Ord(S[N] = '=');
  if S[N - 1] = '=' then
  begin
    if Padding = 0 then
      Protocol('misplaced base64 padding');
    Inc(Padding)
  end;
  SetLength(Result, (N div 4) * 3 - Padding);
  I := 1;
  J := 0;
  while I <= N do
  begin
    A := Digit(S[I]);
    B := Digit(S[I + 1]);
    C := 0;
    D := 0;
    if (I + 3 <> N) or (Padding < 2) then
      C := Digit(S[I + 2]);
    if (I + 3 <> N) or (Padding = 0) then
      D := Digit(S[I + 3]);
    if (I + 3 = N) and (((Padding = 2) and ((B and 15) <> 0)) or ((Padding = 1) and ((C and 3) <> 0))) then
      Protocol('nonzero unused base64 bits');
    Result[J] := Byte((A shl 2) or (B shr 4));
    if J + 1 < Length(Result) then
      Result[J + 1] := Byte(((B and 15) shl 4) or (C shr 2));
    if J + 2 < Length(Result) then
      Result[J + 2] := Byte(((C and 3) shl 6) or D);
    Inc(I, 4);
    Inc(J, 3)
  end;
end;

function Initial(K: TRuneRichKind; const L: string): TRuneRichSpec;
begin
  Result := Default (TRuneRichSpec);
  Result.Kind := K;
  Result.LabelText := L;
  if K = rrkCodeEditor then
    Result.Language := 'plain'
end;

class function TRuneRichSpec.Chart(const LabelText: string; ChartKind: TRuneChartKind; const Categories: array of TRuneChartCategory; const Series: array of TRuneChartSeries): TRuneRichSpec;
var
  I: Integer;
begin
  CountMax(Length(Categories), MaxItems, 'categories');
  CountMax(Length(Series), MaxItems, 'series');
  if Int64(Length(Categories)) * Length(Series) > MaxSamples then
    Bad('too many chart samples');
  Result := Initial(rrkChart, LabelText);
  Result.ChartKind := ChartKind;
  SetLength(Result.Categories, Length(Categories));
  for I := 0 to High(Categories) do
    Result.Categories[I] := Categories[I];
  SetLength(Result.Series, Length(Series));
  for I := 0 to High(Series) do
  begin
    if Length(Series[I].Values) <> Length(Categories) then
      Bad('each series must cover every category');
    Result.Series[I] := Series[I];
    Result.Series[I].Values := Copy(Series[I].Values, 0, Length(Series[I].Values))
  end
end;

class function TRuneRichSpec.CodeEditor(const LabelText, Text: string; const Language: string): TRuneRichSpec;
begin
  Result := Initial(rrkCodeEditor, LabelText);
  Result.Text := Text;
  Result.Language := Language
end;

class function TRuneRichSpec.Markdown(const LabelText, Source: string): TRuneRichSpec;
begin
  Result := Initial(rrkMarkdown, LabelText);
  Result.Source := Source
end;

class function TRuneRichSpec.Media(const LabelText: string): TRuneRichSpec;
begin
  Result := Initial(rrkMedia, LabelText)
end;

class function TRuneRichSpec.NodeGraph(const LabelText: string; const Nodes: array of TRuneGraphNode; const Edges: array of TRuneGraphEdge): TRuneRichSpec;
var
  I, Total: Integer;
begin
  CountMax(Length(Nodes), MaxItems, 'nodes');
  CountMax(Length(Edges), MaxItems, 'edges');
  Total := 0;
  for I := 0 to High(Nodes) do
    Total := PortBudget(Total, Length(Nodes[I].Inputs), Length(Nodes[I].Outputs));
  Result := Initial(rrkNodeGraph, LabelText);
  SetLength(Result.Nodes, Length(Nodes));
  for I := 0 to High(Nodes) do
  begin
    Result.Nodes[I] := Nodes[I];
    Result.Nodes[I].Inputs := Copy(Nodes[I].Inputs, 0, Length(Nodes[I].Inputs));
    Result.Nodes[I].Outputs := Copy(Nodes[I].Outputs, 0, Length(Nodes[I].Outputs))
  end;
  SetLength(Result.Edges, Length(Edges));
  for I := 0 to High(Edges) do
    Result.Edges[I] := Edges[I]
end;

function TRuneRichSpec.Clone: TRuneRichSpec;
var
  I: Integer;
begin
  Result := Self;
  Result.Categories := Copy(Categories, 0, Length(Categories));
  Result.Series := Copy(Series, 0, Length(Series));
  for I := 0 to High(Series) do
    Result.Series[I].Values := Copy(Series[I].Values, 0, Length(Series[I].Values));
  Result.Nodes := Copy(Nodes, 0, Length(Nodes));
  for I := 0 to High(Nodes) do
  begin
    Result.Nodes[I].Inputs := Copy(Nodes[I].Inputs, 0, Length(Nodes[I].Inputs));
    Result.Nodes[I].Outputs := Copy(Nodes[I].Outputs, 0, Length(Nodes[I].Outputs))
  end;
  Result.Edges := Copy(Edges, 0, Length(Edges));
  Result.SelectedNodes := Copy(SelectedNodes, 0, Length(SelectedNodes));
  Result.SelectedEdges := Copy(SelectedEdges, 0, Length(SelectedEdges))
end;

type
  TRichMap = record
    Keys: array of string;
    Values: array of Integer;
    procedure Init(N: Integer);
    function Find(const Key: string; out V: Integer): Boolean;
    procedure Add(const Key: string; V: Integer);
  end;

procedure TRichMap.Init(N: Integer);
var
  Cap: Integer;
begin
  if (N < 0) or (N > MaxPorts * 2) then
    Bad('index budget');
  Cap := 4;
  while Cap < N * 2 do
    Cap := Cap * 2;
  SetLength(Keys, Cap);
  SetLength(Values, Cap)
end;

function Slot(const Key: string; Mask: Integer): Integer;
var
  J: Integer;
  H: Cardinal;
begin
  H := 2166136261;
  for J := 1 to Length(Key) do
    H := Cardinal((UInt64(H xor Ord(Key[J])) * 16777619) and UInt64($FFFFFFFF));
  Result := Integer(H and Cardinal(Mask))
end;

function TRichMap.Find(const Key: string; out V: Integer): Boolean;
var
  I, Mask: Integer;
begin
  V := -1;
  if Key = '' then
    Exit(False);
  Mask := Length(Keys) - 1;
  I := Slot(Key, Mask);
  while Keys[I] <> '' do
  begin
    if Keys[I] = Key then
    begin
      V := Values[I];
      Exit(True)
    end;
    I := (I + 1) and Mask
  end;
  Result := False
end;

procedure TRichMap.Add(const Key: string; V: Integer);
var
  I, Mask: Integer;
begin
  if Key = '' then
    Bad('empty identity');
  Mask := Length(Keys) - 1;
  I := Slot(Key, Mask);
  while Keys[I] <> '' do
  begin
    if Keys[I] = Key then
      Bad('duplicate identity ' + Key);
    I := (I + 1) and Mask
  end;
  Keys[I] := Key;
  Values[I] := V
end;

function PairKey(const A, B: string): string;
begin
  Result := A + #0 + B
end;
