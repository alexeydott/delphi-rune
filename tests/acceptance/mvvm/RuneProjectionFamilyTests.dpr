// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionFamilyTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, Math, {$ELSE}System.Classes, System.SysUtils, System.Math, {$ENDIF}
  RuneProjectionFamilies, RuneControls, RuneErrors, RuneWireUtf8, RuneBridge
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}, RuneFpcFloatEnv{$ENDIF};

const
  RedPngHex = '89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d24' +
    '0000001149444154789c63f8cfc0f01f8419600c0047ca07f967596eb70000000049454e44ae426082';

var Checks, Callbacks: Integer;

procedure Need(OK: Boolean; const Msg: UnicodeString);
begin
  Inc(Checks);
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

function RedPng: TBytes;
var I: Integer;
begin
  SetLength(Result, Length(RedPngHex) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt('$' + Copy(RedPngHex, I * 2 + 1, 2))
end;

function SampleChoices: TRuneControlChoices;
begin
  SetLength(Result, 3);
  Result[0] := TRuneControlChoice.Make('A', 'Same');
  Result[1] := TRuneControlChoice.Make('a', 'Same');
  Result[2] := TRuneControlChoice.Make('disabled', 'Not selectable', False)
end;

procedure RejectedEvent(const Source: TRuneProjectionFamilyState; const Kind, Payload: UnicodeString);
var P, Before: TRuneProjectionFamilyState;
begin
  Before := TRuneProjectionFamilyState.Progress(0.25);
  P := Before;
  Need(Source.DecodeChange(Kind, Payload, P) = pfeRejected, 'malformed or forbidden proposal rejected');
  Need(P.SameValue(Before), 'rejected proposal cannot modify caller state')
end;

procedure Passive;
var A, B, C: TRuneProjectionFamilyState;
  P, Copied: TBytes;
  Failed: Boolean;
begin
  A := Default(TRuneProjectionFamilyState);
  Need(not A.Valid and not A.SameShape(A) and (A.DifferenceFrom(A) = pfcReproject), 'default invalid');
  Failed := False;
  try A.ToNodeFieldsJson except on ERuneSerializationError do Failed := True end;
  Need(Failed, 'uninitialized state cannot publish fields');
  A := TRuneProjectionFamilyState.Progress(0.5);
  B := TRuneProjectionFamilyState.Progress(0.25);
  Need(A.Valid and (A.Kind = pfProgress) and A.SameShape(B), 'determinate fractions share shape');
  Need((A.DifferenceFrom(B) = pfcSetProgress) and (A.DifferenceFrom(A) = pfcNone), 'progress reconciliation');
  Need(A.ToNodeFieldsJson = '{"kind":"progress","value":0.5}', 'progress native field spelling');
  RejectedEvent(A, 'change', '{"value":0.2}');
  Failed := False;
  try A.ToInputOwnerJson except on ERuneSerializationError do Failed := True end;
  Need(Failed, 'passive progress is not input patch');
  P := RedPng;
  A := TRuneProjectionFamilyState.Image(P);
  B := A;
  P[0] := 0;
  Copied := A.ImagePng; Copied[1] := 0;
  Need(A.ImagePng[0] = $89, 'image factory copied caller bytes');
  Need(B.ImagePng[1] = $50, 'image getter and value copy cannot mutate private bytes');
  Need(A.ToNodeFieldsJson = '{"kind":"image","image_mode":"fit","image_png_hex":"' + RedPngHex + '"}', 'typed complete image hex');
  C := TRuneProjectionFamilyState.Image(nil);
  Need(C.SameShape(A) and (C.DifferenceFrom(A) = pfcSetImage) and (Length(C.ImagePng) = 0), 'explicit clear is a value change');
  Need(C.ToNodeFieldsJson = '{"kind":"image","image_mode":"fit"}', 'empty image omits the encoded payload');
  Need(TRuneProjectionFamilyState.Image(RedPng, pimStretch).DifferenceFrom(A) = pfcReproject, 'image placement is static');
  Need(A.SameValue(B), 'identical image bytes no patch');
  RejectedEvent(A, 'change', '{"value":0}')
end;

procedure Numbers;
var A, B, P: TRuneProjectionFamilyState;
  V, Exact: Double;
  S: Single;
begin
  A := TRuneProjectionFamilyState.Slider(-5, 5, 1, 0);
  B := TRuneProjectionFamilyState.Slider(-5, 5, 1, 4);
  Need(A.ToNodeFieldsJson = '{"kind":"input","input":{"type":"slider","min":-5,"max":5,"step":1,"value":0}}', 'slider authored shape');
  Need(A.DifferenceFrom(B) = pfcPatchInput, 'slider value can patch');
  Need(TRuneProjectionFamilyState.Slider(-6, 5, 1, 0).DifferenceFrom(A) = pfcReproject, 'slider domain cannot patch');
  Need(TRuneProjectionFamilyState.Slider(-5, 5, 0, 0).DifferenceFrom(A) = pfcReproject, 'slider step cannot patch');
  Need(A.DecodeChange('change', '{"value":4}', P) = pfeChanged, 'slider proposal');
  Need((P.NumberValue = 4) and P.SameValue(B) and (A.NumberValue = 0), 'typed slider state without source mutation');
  Need(P.DecodeChange('change', '{"value":4}', P) = pfeEqual, 'equal and aliased output safe');
  Need(P.NumberValue = 4, 'equal does not change snapshot');
  RejectedEvent(A, 'press', '{"value":4}');
  RejectedEvent(A, 'change', '{"value":"4"}');
  RejectedEvent(A, 'change', '{"value":4,"value":5}');
  RejectedEvent(A, 'change', '{"value":4,"other":0}');
  RejectedEvent(A, 'change', '{"value":6}');
  RejectedEvent(A, 'change', '{"value":1e999}');
  RejectedEvent(A, 'change', '{"value":0.1}'); // the decimal is not exact binary32
  Need(A.DecodeChange('change', '{"value":0.10000000149011612}', P) = pfeChanged,
    'native widened binary32 sample');
  S := 0.1;
  V := S;
  Need(P.NumberValue = V, 'typed slider value equals native f32 widened exactly');
  A := TRuneProjectionFamilyState.Number(-100, 100, 0.1, 0.5);
  B := TRuneProjectionFamilyState.Number(-100, 100, 0.1, 0.5, False, True);
  Need(B.DifferenceFrom(A) = pfcReproject, 'read-only is static');
  RejectedEvent(B, 'change', '{"value":2}');
  Need(B.ToInputOwnerJson = '{"value":0.5}', 'quiet owner number patch allowed when read-only');
  B := TRuneProjectionFamilyState.Number(-100, 100, 1, 2, True);
  Need(B.DifferenceFrom(A) = pfcReproject, 'integer and step are static');
  RejectedEvent(B, 'change', '{"value":2.5}');
  Need(B.DecodeChange('change', '{"value":3}', P) = pfeChanged, 'integer proposal');
  Need(P.NumberValue = 3, 'integer numeric projection');
  // A precision-sensitive binary64 round trip; expected values are independently fixed.
  V := 1.0000000000000002;
  A := TRuneProjectionFamilyState.Number(-10, 10, 0.1, V);
  B := TRuneProjectionFamilyState.Number(-10, 10, 0.1, 0);
  Need(B.DecodeChange('change', A.ToInputOwnerJson, P) = pfeChanged, 'binary64 owner numeric wire parse');
  Need(P.NumberValue = V, 'binary64 least significant bit not lost');
  Exact := 1.2345678901234567;
  A := TRuneProjectionFamilyState.Number(-10, 10, 0.1, Exact);
  Need(B.DecodeChange('change', A.ToInputOwnerJson, P) = pfeChanged, 'second precision-sensitive parse');
  Need(P.NumberValue = Exact, 'binary64 precision independently checked')
end;

procedure Dates;
var A, B, P: TRuneProjectionFamilyState;
begin
  A := TRuneProjectionFamilyState.Date(TRuneCivil.Empty);
  B := TRuneProjectionFamilyState.Date(TRuneCivil.Date(2024, 2, 29));
  Need(A.ToNodeFieldsJson = '{"kind":"input","input":{"type":"date","value":null}}', 'null is a true absent date');
  Need(B.ToInputOwnerJson = '{"value":"2024-02-29"}', 'leap civil date canonical');
  Need(B.SameShape(A) and (B.DifferenceFrom(A) = pfcPatchInput), 'date is mutable without changing shape');
  Need(A.DecodeChange('change', '{"value":"2024-02-29"}', P) = pfeChanged, 'valid leap date event');
  Need(P.SameValue(B), 'civil date proposal');
  Need(B.DecodeChange('change', '{"value":null}', P) = pfeChanged, 'clear date event');
  Need((P.DateValue.Kind = rckEmptyCivil) and P.SameValue(A), 'typed missing not zero date');
  RejectedEvent(A, 'change', '{"value":"2023-02-29"}');
  RejectedEvent(A, 'change', '{"value":"2024-2-29"}');
  RejectedEvent(A, 'change', '{"value":"0000-01-01"}');
  RejectedEvent(A, 'change', '{"value":""}');
  RejectedEvent(A, 'change', '{"value":"2024-02-29T00:00:00"}');
  RejectedEvent(TRuneProjectionFamilyState.Date(TRuneCivil.Empty, True), 'change', '{"value":"2024-02-29"}')
end;

procedure Selectors;
var Options, Copies: TRuneControlChoices;
  A, B, R, N, P: TRuneProjectionFamilyState;
  Key: UnicodeString;
begin
  Options := SampleChoices;
  A := TRuneProjectionFamilyState.Combo(Options, 'A');
  R := TRuneProjectionFamilyState.Radio(Options, 'A');
  Need(A.ToNodeFieldsJson = '{"kind":"input","input":{"type":"combo","options":[' +
    '{"key":"A","label":"Same","enabled":true},{"key":"a","label":"Same","enabled":true},' +
    '{"key":"disabled","label":"Not selectable","enabled":false}],"selected":"A"}}', 'exact keyed choice wire');
  N := TRuneProjectionFamilyState.Combo(Options, '', 'Choose', 'Find', 'Nothing');
  Need((Pos(',"placeholder":"Choose"', N.ToNodeFieldsJson)>0) and
    (Pos(',"input_search":"Find"',N.ToNodeFieldsJson)>0) and (Pos(',"input_empty":"Nothing"',N.ToNodeFieldsJson)>0) and
    (Pos('"selected":null',N.ToNodeFieldsJson)>0), 'closed unselected combo uses the native visible placeholder');
  Need(A.DecodeChange('change', '{"selected":"a"}', P) = pfeChanged, 'case-sensitive choice distinct even with same labels');
  Need((P.SelectedKey = 'a') and (P.DifferenceFrom(A) = pfcPatchInput), 'typed key not caption/index');
  Need(P.ToInputOwnerJson = '{"selected":"a"}', 'choice-only patch');
  Need(P.DecodeChange('change', '{"selected":"a"}', N) = pfeEqual, 'equal key no second accepted change');
  Need(A.DecodeChange('change', '{"selected":null}', N) = pfeChanged, 'null clears selection');
  Need(N.SelectedKey = '', 'typed empty selection');
  RejectedEvent(A, 'change', '{"selected":"disabled"}');
  RejectedEvent(A, 'change', '{"selected":"unknown"}');
  RejectedEvent(A, 'change', '{"selected":""}');
  RejectedEvent(A, 'change', '{"selected":1}');
  RejectedEvent(A, 'change', '{"options":[],"selected":null}');
  RejectedEvent(R, 'change', '{"selected":"disabled"}');
  Options[0].LabelText := 'New label';
  Copies := A.Choices; Copies[1].Key := 'altered';
  Need((A.Choices[0].LabelText = 'Same') and (A.Choices[1].Key = 'a'), 'factory/getter copy owned choices');
  B := TRuneProjectionFamilyState.Combo(Options, 'disabled');
  Need(B.SameShape(A) and (B.DifferenceFrom(A) = pfcPatchComboOptions), 'dynamic combo options and key in one owner patch');
  Need(B.ToInputOwnerJson(True) = '{"options":[{"key":"A","label":"New label","enabled":true},' +
    '{"key":"a","label":"Same","enabled":true},{"key":"disabled","label":"Not selectable","enabled":false}],' +
    '"selected":"disabled"}', 'exact complete owner patch preserves disabled selection');
  Need(TRuneProjectionFamilyState.Radio(Options, 'A').DifferenceFrom(R) = pfcReproject, 'radio options are static');
  Need(TRuneProjectionFamilyState.Combo(Options, 'A', 'Pick').DifferenceFrom(A) = pfcReproject, 'combo prompts static');
  Need(R.DifferenceFrom(A) = pfcReproject, 'family kind change requires reproject');
  SetLength(Options, 1);
  Key := WideChar($D83D); Key := Key + WideChar($DE80) + WideChar($0416);
  Options[0] := TRuneControlChoice.Make(Key, 'A' + #10 + 'B');
  A := TRuneProjectionFamilyState.Combo(Options);
  Need(A.DecodeChange('change', '{"selected":"\uD83D\uDE80\u0416"}', P) = pfeChanged, 'supplementary Unicode exact choice key');
  Need(P.SelectedKey = Key, 'decoded Unicode key preserved');
  RejectedEvent(A, 'change', '{"selected":"\uD83D"}');
  RejectedEvent(A, 'change', '{"selected":"\u0000"}')
end;

procedure FactoryRefusals;
var S: TRuneProjectionFamilyState;
  V: TRuneControlChoices;
  B: TBytes;
  I, J: Integer;
  Failed: Boolean;
  procedure BadChoice(Key, LabelText: UnicodeString; Visible: Boolean = True);
  begin
    SetLength(V, 1);
    V[0] := TRuneControlChoice.Make(Key, LabelText, True, Visible);
    S := TRuneProjectionFamilyState.Combo(V)
  end;
begin
  for I := 0 to 21 do
  begin
    Failed := False;
    try
      case I of
        0: S := TRuneProjectionFamilyState.Progress(-0.1);
        1: S := TRuneProjectionFamilyState.Progress(1.1);
        2: S := TRuneProjectionFamilyState.Progress(NaN);
        3: S := TRuneProjectionFamilyState.Slider(0, 100, 1, 16777217);
        4: S := TRuneProjectionFamilyState.Slider(0, 100, 1, 0.1);
        5: S := TRuneProjectionFamilyState.Slider(0, 16777217, 1, 1);
        6: S := TRuneProjectionFamilyState.Slider(0, 5, -1, 0);
        7: S := TRuneProjectionFamilyState.Number(0, 5, 0, 2);
        8: S := TRuneProjectionFamilyState.Number(-1.7e308, 1.7e308, 1, 2);
        9: S := TRuneProjectionFamilyState.Number(0, 5, 0.5, 2, True);
        10: S := TRuneProjectionFamilyState.Number(0, 5, 1, 2.5, True);
        11: S := TRuneProjectionFamilyState.Date(TRuneCivil.Time(12, 0, 0));
        12: BadChoice(WideChar($2003) + ' ', 'blank');
        13: BadChoice(UnicodeString(StringOfChar('a', 513)), 'key too long');
        14: BadChoice('a', UnicodeString(StringOfChar('z', 4097)));
        15: BadChoice('a', 'hidden', False);
        16:
          begin
            V := SampleChoices;
            V[1].Key := 'A';
            S := TRuneProjectionFamilyState.Combo(V)
          end;
        17: S := TRuneProjectionFamilyState.Combo(SampleChoices, 'missing');
        18:
          begin
            B := RedPng; B[0] := 0;
            S := TRuneProjectionFamilyState.Image(B)
          end;
        19:
          begin
            B := RedPng; B[16] := 1;
            S := TRuneProjectionFamilyState.Image(B)
          end;
        20:
          begin
            SetLength(B, 2 * 1024 * 1024 + 1);
            S := TRuneProjectionFamilyState.Image(B)
          end;
        21: BadChoice(WideChar($D83D), 'unpaired')
      end
    except
      on ERuneError do Failed := True
    end;
    Need(Failed, 'invalid factory case ' + UnicodeString(IntToStr(I)))
  end;
  SetLength(V, 4097);
  Failed := False;
  try S := TRuneProjectionFamilyState.Combo(V) except on ERuneSerializationError do Failed := True end;
  Need(Failed, 'option count checked before reading entries');
  SetLength(V, 4096);
  // A valid per-option bound still cannot bypass the encoded document budget.
  for J := 0 to High(V) do V[J] := TRuneControlChoice.Make(UnicodeString(IntToStr(J)), UnicodeString(StringOfChar('z', 4096)));
  Failed := False;
  try S := TRuneProjectionFamilyState.Combo(V) except on ERuneSerializationError do Failed := True end;
  Need(Failed, 'aggregate choice JSON budget enforced');
  SetLength(V, 1);
  V[0] := TRuneControlChoice.Make(UnicodeString(StringOfChar('x', 512)), UnicodeString(StringOfChar('y', 4096)));
  S := TRuneProjectionFamilyState.Combo(V, V[0].Key);
  Need(S.Valid and (Length(S.SelectedKey) = 512), 'exact per-option limits accepted')
end;

procedure EventSink(AUserData: Pointer; AName, AEvent, APayload: PAnsiChar); cdecl;
begin
  Inc(Callbacks)
end;

function Node(const Id: UnicodeString; X, Y: Integer; const S: TRuneProjectionFamilyState): UnicodeString;
var F: UnicodeString;
begin
  F := S.ToNodeFieldsJson;
  Result := '{"name":"' + Id + '","x":' + UnicodeString(IntToStr(X)) + ',"y":' + UnicodeString(IntToStr(Y)) +
    ',"w":180,"h":40,' + Copy(F, 2, Length(F) - 1)
end;

function ReadBytes(const FileName: UnicodeString): TBytes;
var F: TFileStream;
begin
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FileName){$ELSE}FileName{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  try
    Need((F.Size > 0) and (F.Size < 10 * 1024 * 1024), 'bounded native output PNG');
    SetLength(Result, F.Size);
    F.ReadBuffer(Result[0], Length(Result))
  finally F.Free end
end;

function SameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)))
end;

procedure Native(const LibPath, OutDir: UnicodeString);
var H: PRuneHost;
  Tree, Patch: UTF8String;
  A, B, C: TRuneProjectionFamilyState;
  V: TRuneControlChoices;
  Bytes, Before, After: TBytes;
  Path: UnicodeString;
  OutName: UTF8String;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  Env: TRuneFpcFloatEnvironment;
{$ENDIF}
  function Render: TBytes;
  begin
    Need(rune_bridge_render_headless_png(H, 400, 320, PAnsiChar(OutName)) = RUNE_OK, 'real headless render');
    Result := ReadBytes(Path)
  end;
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  Env := EnterRuneFpcFloatEnvironment;
  try
{$ENDIF}
  Need(LoadBridgeLib(LibPath) = 0, 'exact candidate loaded');
  Need(SameText(RuneBridgeLoadedPath, LibPath), 'loaded path matches explicit candidate');
  H := rune_host_create(EventSink, nil);
  Need(H <> nil, 'real host created');
  try
    Bytes := RedPng;
    Need(rune_bridge_validate_png(@Bytes[0], Length(Bytes)) = RUNE_OK, 'native full PNG decode');
    A := TRuneProjectionFamilyState.Combo(SampleChoices, 'A');
    Tree := WireEncode('{"kind":"form","name":"root","w":400,"h":320,"children":[' +
      Node('progress', 4, 4, TRuneProjectionFamilyState.Progress(0.25)) + ',' +
      Node('image', 4, 48, TRuneProjectionFamilyState.Image(Bytes)) + ',' +
      Node('slider', 4, 92, TRuneProjectionFamilyState.Slider(0, 10, 1, 2)) + ',' +
      Node('number', 4, 136, TRuneProjectionFamilyState.Number(0, 10, 1, 2, True, True)) + ',' +
      Node('date', 4, 180, TRuneProjectionFamilyState.Date(TRuneCivil.Empty)) + ',' +
      Node('combo', 4, 224, A) + ',' +
      Node('radio', 200, 4, TRuneProjectionFamilyState.Radio(SampleChoices, 'a')) + ']}');
    Need(rune_bridge_load_tree(H, PAnsiChar(Tree)) = RUNE_OK, 'generated family fields accepted together by exact native schema');
    Path := IncludeTrailingPathDelimiter(OutDir) + 'projection-families.png';
    OutName := WireEncode(Path);
    Before := Render;
    Need(rune_bridge_set_value(H, 'progress', 0.75) = RUNE_OK, 'normalized progress patch');
    Need(rune_bridge_set_image_png(H, 'image', nil, 0) = RUNE_OK, 'native explicit image clear');
    B := TRuneProjectionFamilyState.Slider(0, 10, 1, 6);
    Patch := WireEncode(B.ToInputOwnerJson);
    Need(rune_bridge_patch_input(H, 'slider', PAnsiChar(Patch)) = RUNE_OK, 'typed slider patch');
    B := TRuneProjectionFamilyState.Number(0, 10, 1, 8, True, True);
    Patch := WireEncode(B.ToInputOwnerJson);
    Need(rune_bridge_patch_input(H, 'number', PAnsiChar(Patch)) = RUNE_OK, 'typed read-only number owner patch');
    B := TRuneProjectionFamilyState.Date(TRuneCivil.Date(2024, 2, 29));
    Patch := WireEncode(B.ToInputOwnerJson);
    Need(rune_bridge_patch_input(H, 'date', PAnsiChar(Patch)) = RUNE_OK, 'typed date owner patch');
    V := SampleChoices;
    V[0].Key := 'new';
    B := TRuneProjectionFamilyState.Combo(V, 'disabled');
    Need(B.DifferenceFrom(A) = pfcPatchComboOptions, 'native combo operation chosen atomically');
    Patch := WireEncode(B.ToInputOwnerJson(True));
    Need(rune_bridge_patch_input(H, 'combo', PAnsiChar(Patch)) = RUNE_OK, 'typed full choice patch');
    C := TRuneProjectionFamilyState.Radio(SampleChoices, '');
    Patch := WireEncode(C.ToInputOwnerJson);
    Need(rune_bridge_patch_input(H, 'radio', PAnsiChar(Patch)) = RUNE_OK, 'typed radio clear patch');
    After := Render;
    Need(not SameBytes(Before, After), 'actual changed native frame');
    Patch := WireEncode(A.ToInputOwnerJson);
    Need(rune_bridge_patch_input(H, 'combo', PAnsiChar(Patch)) = RUNE_BAD_RANGE, 'retired key cannot be selected');
    Need(SameBytes(After, Render), 'invalid selection preserves full native rendering');
    // A structurally plausible but invalid encoded PNG is deliberately not decoded in Pascal.
    // The native PNG validator and atomic tree publisher must reject it without changing rendering.
    Bytes[29] := Bytes[29] xor 1;
    C := TRuneProjectionFamilyState.Image(Bytes);
    Need(C.Valid and (rune_bridge_validate_png(@Bytes[0], Length(Bytes)) <> RUNE_OK), 'candidate vs native full decoder authority');
    Tree := WireEncode('{"kind":"form","name":"root","w":400,"h":320,"children":[' + Node('image', 4, 48, C) + ']}');
    Need(rune_bridge_load_tree(H, PAnsiChar(Tree)) <> RUNE_OK, 'corrupt PNG cannot publish a new tree');
    Need(SameBytes(After, Render), 'failed tree load preserves previous complete frame');
    Need(Callbacks = 0, 'owner patches must not synthesize user callbacks')
  finally
    Need(rune_host_destroy(H) = RUNE_OK, 'host released')
  end
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  finally
    LeaveRuneFpcFloatEnvironment(Env)
  end
{$ENDIF}
end;

begin
  try
    Passive;
    Numbers;
    Dates;
    Selectors;
    FactoryRefusals;
    if ParamCount <> 0 then
    begin
      Need((ParamCount = 3) and (ParamStr(1) = '--native'), 'usage: --native <absolute candidate> <existing scratch directory>');
      Native(ParamStr(2), ParamStr(3))
    end;
    Writeln('PASS projection family tests checks=', Checks, ' native_callbacks=', Callbacks)
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end
end.
