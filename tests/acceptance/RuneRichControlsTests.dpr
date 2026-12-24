// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRichControlsTests;
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneControls, RuneRichControls, RuneErrors, RuneWireUtf8;

procedure Check(B: Boolean; const S: string);
begin
  if not B then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF})
end;

function WideSample: string;
begin
  Result := 'A' + WideChar($03C2) + WideChar($D83D) + WideChar($DE42) + #13#10 + 'Z'
end;

function Line: TRuneRichSpec;
begin
  Result := TRuneRichSpec.Chart('Reading', rchartLine, [TRuneChartCategory.Make('a', 'Same'), TRuneChartCategory.Make('b', 'Same')], [TRuneChartSeries.Make('s', 'Data', [-2.5, 4.0], '#123456')])
end;

function Graph: TRuneRichSpec;
var
  A, B: TRuneGraphNode;
  P, Q: TRuneGraphPort;
begin
  P := TRuneGraphPort.Make('in', 'Port', 'n');
  Q := TRuneGraphPort.Make('out', 'Port', 'n');
  A := TRuneGraphNode.Make('a', 'Node', 10, 20, [P], [Q]);
  B := TRuneGraphNode.Make('b', 'Node', 100, 20, [P], [Q]);
  Result := TRuneRichSpec.NodeGraph('Graph', [A, B], [TRuneGraphEdge.Make('one', 'a', 'out', 'b', 'in')])
end;

function PortsNode(N: Integer): TRuneGraphNode;
var
  P: TRuneGraphPorts;
  I: Integer;
begin
  SetLength(P, N);
  for I := 0 to N - 1 do
    P[I] := TRuneGraphPort.Make('p' + string(IntToStr(I)), 'Port', 'num');
  Result := TRuneGraphNode.Make('dense', 'Dense', 0, 0, P, [])
end;

procedure InvalidSpec(const S: TRuneRichSpec);
var
  B: Boolean;
begin
  B := False;
  try
    S.ToWidgetJson
  except
    on ERuneBridgeInputError do
      B := True
  end;
  Check(B, 'invalid authored ' + RuneRichKindName(S.Kind))
end;

procedure CheckUtf16Input;
var
  I, J: Integer;
  BadText, Good, Json: string;
  Rejected: Boolean;
  Basic: TRuneControlSpec;
  Rich: TRuneRichSpec;
begin
  Good := 'Sigma ' + WideChar($03C2) + ' ' + WideChar($D83D) + WideChar($DE42);
  Basic := TRuneControlSpec.Badge(Good);
  Rich := TRuneRichSpec.CodeEditor('Code', Good);
  Check((Pos(Good, Basic.ToWidgetJson) > 0) and (Pos(Good, Rich.ToWidgetJson) > 0), 'valid Unicode scalar pair not preserved');
  for I := 0 to 1 do
    for J := 0 to 1 do
    begin
      if I = 0 then
        BadText := WideChar($D800)
      else
        BadText := WideChar($DC01);
      Rejected := False;
      try
        if J = 0 then
        begin
          Basic := TRuneControlSpec.Badge(BadText);
          Json := Basic.ToWidgetJson
        end
        else
        begin
          Rich := TRuneRichSpec.CodeEditor('Code', BadText);
          Json := Rich.ToWidgetJson
        end;
      except
        on E: ERuneBridgeInputError do
        begin
          Check(E.Status = RUNE_BAD_UTF8, 'unpaired UTF-16 must report -2, received ' + string(IntToStr(E.Status)));
          Check(E.Operation <> '', 'encoding error must name the operation');
          Rejected := True
        end
      end;
      Check(Rejected, 'unpaired UTF-16 accepted: ' + Json);
    end;
  for I := 0 to 1 do
  begin
    if I = 0 then
      BadText := WideChar($D800)
    else
      BadText := WideChar($DC01);
    Rejected := False;
    { Bind is deliberately native-free; the opaque, never-dereferenced token suffices. }
    try
      TRuneAnimation.Bind(PRuneHost(@I), BadText)
    except
      on E: ERuneAnimationError do
        Rejected := E.Status = RUNE_BAD_UTF8
    end;
    Check(Rejected, 'animation name with a lone UTF-16 surrogate must report -2');
  end;
  TRuneAnimation.Bind(PRuneHost(@I), Good);
  Rejected := False;
  try
    Rich := TRuneRichSpec.CodeEditor('Code', 'A' + #0 + 'B');
    Json := Rich.ToWidgetJson
  except
    on E: ERuneBridgeInputError do
      Rejected := E.Status = RUNE_BAD_ARGUMENT
  end;
  Check(Rejected, 'embedded NUL must be rejected as an input argument, not silently truncated');

end;

procedure Wire;
const
  H = '{"version":1,"id":"x","generation":1,"revision":3,"phase":"commit",';
var
  S, T: TRuneRichSpec;
  E: TRuneRichEvent;
  I: Integer;
  U: string;
  Bits: TBytes;
  B: Boolean;
  M: TMemoryStream;
  procedure BadEvent(const Family, J: string);
  var
    Rejected: Boolean;
  begin
    Rejected := False;
    try
      TRuneRichControl.TryDecodeEvent('x', Family, H + J + '}', E)
    except
      on ERuneProtocolError do
        Rejected := True
    end;
    Check(Rejected, J)
  end;

begin
  CheckUtf16Input;
  S := Line;
  T := S.Clone;
  S.Series[0].Values[0] := 60;
  Check(T.Series[0].Values[0] = -2.5, 'deep sample copy');
  S.Horizontal := True;
  InvalidSpec(S);
  S := Line;
  S.Categories[1].Key := 'a';
  InvalidSpec(S);
  S := Line;
  S.ChartKind := rchartBar;
  S.Series := nil;
  InvalidSpec(S);
  S := Line;
  S.Series[0].Values[0] := 1e100;
  InvalidSpec(S);
  S := TRuneRichSpec.CodeEditor('Code', WideSample, 'plain');
  S.Selection := TRuneCodeSelection.Make(6, 2);
  Check(Pos('"focus":2', S.ToWidgetJson) > 0, 'backward UTF16');
  S.Selection.Focus := 3;
  InvalidSpec(S);
  S := TRuneRichSpec.NodeGraph('Dense', [PortsNode(4097)], []);
  Check(Pos('"p4096"', S.ToWidgetJson) > 0, 'more than 4096 inputs on one node are valid');
  SetLength(S.Nodes[0].Outputs, 12288);
  B := False;
  try
    S.ToWidgetJson
  except
    on X: ERuneBridgeInputError do
      B := X.Status = RUNE_BAD_RANGE
  end;
  Check(B, '16385 aggregate ports must fail with range status');
  S := Graph;
  T := S.Clone;
  S.Nodes[0].Inputs[0].Key := 'collision';
  Check(T.Nodes[0].Inputs[0].Key = 'in', 'deep port');
  S := Graph;
  S.Edges[0].FromPort := 'in';
  InvalidSpec(S);
  S := Graph;
  S.Nodes[1].Inputs[0].DataType := 'other';
  InvalidSpec(S);
  S := Graph;
  S.Nodes[0].Inputs[0].Key := 'out';
  InvalidSpec(S);
  S := Graph;
  SetLength(S.Edges, 2);
  S.Edges[1] := TRuneGraphEdge.Make('two', 'b', 'out', 'a', 'in');
  InvalidSpec(S);
  S.AllowCycles := True;
  S.ToWidgetJson;
  S.Edges[1] := TRuneGraphEdge.Make('two', 'a', 'out', 'b', 'in');
  InvalidSpec(S);
  S.AllowParallelEdges := True;
  S.ToWidgetJson;
  S := Graph;
  S.Edges[0].ToNode := 'a';
  InvalidSpec(S);
  S.AllowSelfLoops := True;
  S.ToWidgetJson;
  Check(not TRuneRichControl.TryDecodeEvent('x', 'ribbon_action', 'not json', E), 'unrelated family');
  Check(not TRuneRichControl.TryDecodeEvent('x', 'control_change', H + '"type":"segmented","action":"select","key":"y"}', E), 'ordinary widget routing');
  Check(TRuneRichControl.TryDecodeEvent('x', 'control_change', H + '"type":"code_editor","action":"commit","text":"A\u03c2\uD83D\uDE42\r\nZ","selection":{"anchor":6,"focus":2}}', E) and
    (E.Text = WideSample) and (E.Selection.Focus = 2), 'escaped locale neutral payload');
  BadEvent('control_change', '"type":"code_editor","action":"commit","text":"\uD83D\uDE42","selection":{"anchor":1,"focus":0}');
  BadEvent('control_action', '"type":"markdown","action":"link","href":"javascript:wrong"');
  BadEvent('control_action', '"type":"markdown","action":"link","href":"https://user@example.com"');
  BadEvent('control_change', '"type":"media","action":"play","transport":"paused","position_ms":0');
  BadEvent('control_action', '"type":"node_graph","action":"viewport","pan_x":0,"pan_y":2,"zoom":0');
  Check(TRuneRichControl.TryDecodeEvent('x', 'control_action', H + '"type":"node_graph","action":"viewport","pan_x":-3,"pan_y":2,"zoom":1.5}', E) and (E.Zoom = 1.5) and (E.PanX = -3),
    'native camera');
  Check(TRuneRichControl.TryDecodeEvent('x', 'control_status',
    '{"version":1,"id":"x","generation":1,"revision":2,"phase":"status","type":"media","action":"status","status":"error","error":"decoder unavailable","duration_ms":null,"position_ms":0}', E) and
    (E.MediaStatus = rmsError) and not E.HasDuration and (E.MediaError = 'decoder unavailable'), 'actual status distinct from gesture');
  for I := 0 to 11 do
  begin
    case I of
      0:
        U := 'https://:443/path';
      1:
        U := 'https://bad-.invalid';
      2:
        U := 'https://[::1';
      3:
        U := 'https://[aa:::11]/';
      4:
        U := 'https://x:77777';
      5:
        U := 'https://example.invalid/%0A';
      6:
        U := 'app://wrong';
      7:
        U := 'mailto:notanaddress';
      8:
        U := 'https://u@x.test';
      9:
        U := 'https://example.invalid/%xx';
      10:
        U := 'https://[::ffff:01.2.3.4]';
      11:
        U := 'app:has' + WideChar($2003) + 'space'
    end;
    BadEvent('control_action', '"type":"markdown","action":"link","href":"' + U + '"')
  end;
  for I := 0 to 5 do
  begin
    case I of
      0:
        U := 'https://[::1]:443/';
      1:
        U := 'https://[::ffff:192.0.2.1]/';
      2:
        U := 'https://[2001:0db8:0:0:0:0:0:1]/';
      3:
        U := 'https://example.invalid.:65535/q%20s';
      4:
        U := 'mailto:owner@example.invalid?subject=info';
      5:
        U := 'APP:sample/x'
    end;
    Check(TRuneRichControl.TryDecodeEvent('x', 'control_action', H + '"type":"markdown","action":"link","href":"' + U + '"}', E) and (E.Href = U), 'valid inert link: ' + U)
  end;
  BadEvent('control_change', '"type":"chart","action":"select","key":"a","text":"unrelated"');
  BadEvent('control_change', '"type":"media","action":"seek","transport":"paused","position_ms":9223372036855');
  Check(TRuneRichControl.TryDecodeEvent('x', 'control_change', H + '"type":"chart","action":"select","key":"a","future_metadata":"ok"}', E), 'tolerate unrelated additive metadata');
  SetLength(Bits, 24);
  B := False;
  try
    TRuneMediaSource.Mp4Bytes(Bits)
  except
    on ERuneBridgeInputError do
      B := True
  end;
  Check(B, 'invalid MP4 prefix rejected before native');
  M := TMemoryStream.Create;
  try
    B := False;
    try
      TRuneMediaSource.Mp4Stream(M)
    except
      on ERuneBridgeInputError do
        B := True
    end;
    Check(B, 'empty stream rejected');
  finally
    M.Free
  end;
  Writeln('PASS rich wire: charts, deep arrays, UTF-16, Unicode/CRLF, topology, camera, media status, routing and malformed events.')
end;

var
  Host: PRuneHost;
  Calls: Integer;
  HandlerError: string;

function Decode(P: PAnsiChar): string;
begin
  if P = nil then
    Exit(''); {$IFDEF FPC}Result := UTF8Decode(UTF8String(P)); {$ELSE}Result := UTF8ToString(UTF8String(P)); {$ENDIF} end;

procedure OnEvent(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  E: TRuneRichEvent;
  S: TRuneRichState;
begin
  try
    if not TRuneRichControl.TryDecodeEvent(Decode(Name), Decode(Kind), Decode(Payload), E) then
      Exit;
    Inc(Calls);
    if E.Action = rraLink then
    begin
      Check(E.Href = 'app:sample/x', 'href identity');
      S := TRuneRichControl.ReadState(Host, 'editor');
      S.Widget.Language := 'plain';
      TRuneRichControl.ApplyAt(Host, S, [rrfLanguage])
    end;
  except
    on X: Exception do
      HandlerError := string(X.Message)
  end
end;

procedure Native(const Film: string);
const
  Ids: array [TRuneRichKind] of string = ('chart', 'editor', 'doc', 'video', 'graph');
var
  K: TRuneRichKind;
  Specs: array [TRuneRichKind] of TRuneRichSpec;
  U: UTF8String;
  J, Head: string;
  S, T, Old: TRuneRichState;
  B: Boolean;
  D, Original: TBytes;
  F: TFileStream;
  M: TMemoryStream;
  Clip: TRuneMediaSource;
  Prefix: Byte;
begin
  Specs[rrkChart] := Line;
  Specs[rrkCodeEditor] := TRuneRichSpec.CodeEditor('Code', WideSample, 'rust');
  Specs[rrkCodeEditor].Selection := TRuneCodeSelection.Make(6, 2);
  Specs[rrkMarkdown] := TRuneRichSpec.Markdown('Doc', '[Details](app:sample/x)');
  Specs[rrkMedia] := TRuneRichSpec.Media('Player');
  Specs[rrkNodeGraph] := Graph;
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(Film){$ELSE}Film{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  M := TMemoryStream.Create;
  try
    Prefix := 42;
    M.WriteBuffer(Prefix, 1);
    M.CopyFrom(F, 0);
    M.Position := 1;
    Clip := TRuneMediaSource.Mp4Stream(M);
    Check((M.Position = M.Size) and (Clip.ByteCount = F.Size), 'stream current position to EOF');
    D := Clip.Bytes;
    D[0] := D[0] xor 255;
    Check(Clip.Bytes[0] <> D[0], 'immutable clip');
    Specs[rrkMedia].MediaSource := Clip;
  finally
    M.Free;
    F.Free
  end;
  J := '';
  for K := Low(K) to High(K) do
  begin
    if J <> '' then
      J := J + ',';
    J := J + Specs[K].ToNodeJson(Ids[K], 0, 0, 320, 100)
  end;
  J := '{"kind":"form","name":"Root","w":900,"h":400,"children":[' + J + ']}';
  Host := rune_host_create(OnEvent, nil);
  Check(Host <> nil, 'real host');
  try
    U := WireEncode(J);
    CheckRune('mount actual five', rune_bridge_load_tree(Host, PAnsiChar(U)));
    for K := Low(K) to High(K) do
    begin
      S := TRuneRichControl.ReadState(Host, Ids[K]);
      Check((S.Widget.Kind = K) and (S.Version.Revision = 1), 'snapshot ' + Ids[K])
    end;
    S := TRuneRichControl.ReadState(Host, 'video');
    Check((S.Widget.MediaSource.ByteCount = Clip.ByteCount) and (S.Widget.Transport = rmtStopped) and (S.Widget.MediaStatus = rmsUnloaded) and not S.Widget.HasDuration,
      'local source is not autoplay or fake duration');
    D := S.Widget.MediaSource.Bytes;
    Original := Clip.Bytes;
    Check(CompareMem(@D[0], @Original[0], Length(D)), 'exact video bytes');
    S := TRuneRichControl.ReadState(Host, 'editor');
    Check((S.Widget.Text = WideSample) and (S.Widget.Selection.Anchor = 6) and (S.Widget.Selection.Focus = 2), 'actual unicode/editor selection');
    Old := S;
    S.Widget.Text := 'next' + WideSample;
    S.Widget.Selection := TRuneCodeSelection.Make(10, 6);
    TRuneRichControl.ApplyAt(Host, S, [rrfText, rrfSelection]);
    T := TRuneRichControl.ReadState(Host, 'editor');
    Check((T.Version.Revision = S.Version.Revision + 1) and (T.Widget.Text = S.Widget.Text), 'single owner CAS');
    TRuneRichControl.ApplyAt(Host, T, [rrfText, rrfSelection]);
    Check(TRuneRichControl.ReadState(Host, 'editor').Version.Revision = T.Version.Revision, 'no-op');
    B := False;
    try
      TRuneRichControl.ApplyAt(Host, Old, [rrfText])
    except
      on ERuneControlStaleError do
        B := True
    end;
    Check(B, 'stale read rejected');
    S := TRuneRichControl.ReadState(Host, 'graph');
    SetLength(S.Widget.SelectedNodes, 1);
    S.Widget.SelectedNodes[0] := 'a';
    TRuneRichControl.ApplyAt(Host, S, [rrfSelectedNodes]);
    S := TRuneRichControl.ReadState(Host, 'graph');
    Check(S.Widget.SelectedNodes[0] = 'a', 'exact node');
    S.Widget.SelectedNodes[0] := 'ghost';
    S.Widget.LabelText := 'must roll back';
    B := False;
    try
      TRuneRichControl.ApplyAt(Host, S, [rrfSelectedNodes, rrfLabel])
    except
      on ERuneBridgeInputError do
        B := True
    end;
    T := TRuneRichControl.ReadState(Host, 'graph');
    Check(B and (S.Version.Revision = T.Version.Revision) and (T.Widget.SelectedNodes[0] = 'a') and (T.Widget.LabelText = 'Graph'), 'invalid patch atomic');
    S.Widget := TRuneRichSpec.NodeGraph('Dense', [PortsNode(4097)], []);
    TRuneRichControl.ApplyAt(Host, S, [rrfNodes, rrfEdges, rrfSelectedNodes, rrfSelectedEdges]);
    T := TRuneRichControl.ReadState(Host, 'graph');
    Check((Length(T.Widget.Nodes[0].Inputs) = 4097) and (T.Widget.Nodes[0].Inputs[4096].Key = 'p4096'), 'real native read/write of 4097 inputs on one node');
    S := T;
    SetLength(S.Widget.Nodes[0].Outputs, 12288);
    B := False;
    try
      TRuneRichControl.ApplyAt(Host, S, [rrfNodes])
    except
      on X: ERuneBridgeInputError do
        B := X.Status = RUNE_BAD_RANGE
    end;
    T := TRuneRichControl.ReadState(Host, 'graph');
    Check(B and (T.Version.Revision = S.Version.Revision) and (Length(T.Widget.Nodes[0].Outputs) = 0), 'reject 16385 total without a partial mutation');
    Check((Calls = 0) and (HandlerError = ''), 'owner edits do not echo');
    S := TRuneRichControl.ReadState(Host, 'doc');
    Head := '{"version":1,"id":"doc","generation":' + string(UIntToStr(S.Version.Generation)) + ',"revision":' + string(UIntToStr(S.Version.Revision)) + ',"phase":"commit",';
    U := WireEncode(Head + '"type":"markdown","action":"link","href":"app:sample/x"}');
    CheckRune('callback-boundary injection, not a physical click', rune_bridge_emit_test_event(Host, 'doc', 'control_action', PAnsiChar(U)));
    Check((HandlerError = '') and (Calls = 1) and (TRuneRichControl.ReadState(Host, 'editor').Widget.Language = 'plain'), 'reentrant owner once, no echo ' + HandlerError);
    U := WireEncode(J);
    CheckRune('replace', rune_bridge_load_tree(Host, PAnsiChar(U)));
    B := False;
    try
      TRuneRichControl.ApplyAt(Host, S, [rrfLabel])
    except
      on ERuneControlStaleError do
        B := True
    end;
    Check(B, 'stale generation');
  finally
    rune_host_destroy(Host);
    Host := nil
  end;
  Writeln('PASS actual five typed v1: media stream bytes, state/Unicode CAS, stale revision/generation, rollback, no echo and reentrant source.');
end;

begin
  try
    Wire;
    if (ParamCount = 1) and (ParamStr(1) = '--wire') then
    else if (ParamCount = 3) and (ParamStr(1) = '--native') then
    begin
      LoadBridgeLib(ParamStr(2));
      Native(ParamStr(3))
    end
    else
      raise Exception.Create('Usage: --wire | --native WAVE5_LIB LOCAL_FIXTURE.mp4');
  except
    on X: Exception do
    begin
      Writeln(X.ClassName, ': ', X.Message);
      Halt(1)
    end
  end;

end.