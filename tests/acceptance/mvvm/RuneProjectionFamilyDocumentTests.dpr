// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionFamilyDocumentTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneProjection, RuneProjectionFamilies, RuneProjectionSync, RuneControls, RuneErrors,
  RuneBridge, RuneHostController, RuneBindingJson;

const
  // Independently constructed 2048x1024, one-bit grayscale PNG of zero pixels.
  // Four of these exactly consume the native per-tree raster-area budget.
  FullPng = '89504e470d0a1a0a0000000d49484452000008000000040001000000005d7c84e900' +
    '0001154944415478daedc13101000000c2a0f54fed610da000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '00000000000000000000000000000000000000000000000000000000000000000000' +
    '000000000000006e043c0001b88987030000000049454e44ae426082';

var Checks: Integer;

procedure Need(OK: Boolean; const Msg: UnicodeString);
begin
  Inc(Checks);
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

function ImageData: TBytes;
var I: Integer;
  S: UnicodeString;
begin
  S := FullPng;
  Result := nil;
  SetLength(Result, Length(S) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt({$IFDEF FPC}UTF8Encode('$' + Copy(S, I * 2 + 1, 2)){$ELSE}'$' + Copy(S, I * 2 + 1, 2){$ENDIF})
end;

function Choices(const Caption: UnicodeString): TRuneControlChoices;
var K: UnicodeString;
begin
  K := WideChar($0416); K := K + WideChar($D83D) + WideChar($DE80);
  Result := nil;
  SetLength(Result, 2);
  Result[0] := TRuneControlChoice.Make(K, Caption);
  Result[1] := TRuneControlChoice.Make('second', 'Same', False)
end;

function BasicDoc: TRuneProjectionDocument;
begin
  Result := TRuneProjectionDocument.Create;
  try
    Result.AddNode(-1, rpkForm, 'root', 0, 0, 400, 300)
  except
    Result.Free;
    raise
  end
end;

procedure Legacy;
const Expected = '{"name":"root","kind":"form","x":0,"y":0,"w":400,"h":300,"visible":true,"enabled":true,"children":[' +
  '{"name":"title","kind":"label","x":1,"y":2,"w":10,"h":20,"visible":true,"enabled":false,"text":"\u0416\u000A"},' +
  '{"name":"check","kind":"checkbox","x":2,"y":3,"w":10,"h":20,"visible":false,"enabled":true,"text":"checked","value":1},' +
  '{"name":"edit","kind":"edit","x":3,"y":4,"w":50,"h":20,"visible":true,"enabled":true,"text":"abc","placeholder":"hint","read_only":true,"max_length":5}]}';
var D: TRuneProjectionDocument;
  I: Integer;
begin
  Need((Ord(rpkForm)=0) and (Ord(rpkPanel)=1) and (Ord(rpkLabel)=2) and (Ord(rpkButton)=3) and
    (Ord(rpkEdit)=4) and (Ord(rpkCheckBox)=5), 'legacy six ordinals unchanged');
  D := BasicDoc;
  try
    I := D.AddNode(0, rpkLabel, 'title', 1, 2, 10, 20, True, False);
    D.SetCaption(I, WideChar($0416) + #10);
    I := D.AddNode(0, rpkCheckBox, 'check', 2, 3, 10, 20, False, True);
    D.SetCaption(I, 'checked'); D.SetChecked(I, True);
    I := D.AddNode(0, rpkEdit, 'edit', 3, 4, 50, 20);
    D.SetEdit(I, 'abc', 'hint', True, 5);
    Need(D.ToJson = Expected, 'complete independent legacy fixed JSON byte oracle');
    Need((Length(D.CopyFamilyValues) = 0) and (D.FamilyIndex(1) = -1), 'legacy tree has no family sidecar')
  finally D.Free end
end;

function Mixed(const Caption: UnicodeString; Radio, ReadOnly: Boolean): TRuneProjectionDocument;
var N: Integer; O: TRuneControlChoices;
  S: TRuneProjectionFamilyState;
begin
  Result := BasicDoc;
  try
    Result.EnableResponsiveLayout;
    N := Result.AddNode(0, rpkLabel, 'caption', 0, 0, 400, 28);
    Result.SetNodeLayout(N, rpaTop, RuneProjectionDockAnchors(rpaTop));
    Result.SetCaption(N, 'Legacy');
    N := Result.AddFamilyNode(0, TRuneProjectionFamilyState.Progress(0.5), 'progress', 0, 28, 400, 35);
    Result.SetNodeLayout(N, rpaTop, RuneProjectionDockAnchors(rpaTop));
    O := Choices(Caption);
    if Radio then S := TRuneProjectionFamilyState.Radio(O, O[0].Key)
    else S := TRuneProjectionFamilyState.Combo(O, O[0].Key, 'Choose');
    N := Result.AddFamilyNode(0, S, 'selection', 10, 70, 180, 80);
    Result.SetNodeLayout(N, rpaNone, [rpaLeftEdge, rpaTopEdge]);
    N := Result.AddFamilyNode(0, TRuneProjectionFamilyState.Date(TRuneCivil.Empty, ReadOnly),
      'date', 10, 160, 180, 32);
    Result.SetNodeLayout(N, rpaNone, [rpaLeftEdge, rpaTopEdge])
  except
    Result.Free;
    raise
  end
end;

procedure MixedAndShape;
var D, Other, R, R2: TRuneProjectionDocument;
  S: UnicodeString;
  J: TRuneBindingJson;
  V, N: TRuneJsonValue;
  F: TRuneProjectionFamilyValues;
  I: Integer;
  Failed, AsciiOnly: Boolean;
begin
  D := Mixed('Name ' + WideChar($03B1), False, False);
  try
    S := D.ToJson;
    AsciiOnly := True;
    for I := 1 to Length(S) do if Ord(S[I]) >= 127 then AsciiOnly := False;
    Need(AsciiOnly, 'complete projection is ASCII');
    Need(Pos('\u0416\uD83D\uDE80', S)>0, 'supplementary key serialized as canonical ASCII escapes');
    Need((D.FamilyIndex(0) = -1) and (D.FamilyIndex(1) = -1) and (D.FamilyIndex(2) = 0) and
      (D.FamilyIndex(3) = 1) and (D.FamilyIndex(4) = 2) and (D.FamilyIndex(5) = -1),
      'sparse family order maps precisely to mixed original node indices');
    J := TRuneBindingJson.Create(S);
    try
      V := J.Root.Field('children');
      Need((V.Count = 4) and (V.Child(0).Field('kind').Text = 'label'), 'mixed tree retains legacy node');
      N := V.Child(1);
      Need((N.Field('kind').Text = 'progress') and (N.Field('align').Text = 'top') and (N.Field('value').Text = '0.5'),
        'typed progress has native kind and ordinary responsive geometry');
      N := V.Child(2);
      Need((N.Field('kind').Text = 'input') and (N.Field('input').Field('type').Text = 'combo') and
        (N.Field('input').Field('options').Child(0).Field('label').Text = 'Name ' + WideChar($03B1)),
        'family UTF-16 content survives ASCII serialization exactly');
      Need((N.Field('placeholder')<>nil) and (N.Field('placeholder').Text='Choose'), 'visible combo prompt survives typed projection');
      Need(N.Field('children') = nil, 'family is terminal')
    finally J.Free end;
    F := D.CopyFamilyValues;
    Need((Length(F)=3) and (F[0].NodeIndex=2) and (F[1].Id='selection') and (F[2].State.Kind=pfDate), 'sparse copied typed snapshots');
    F[1].Id := 'mutated';
    Need(D.CopyFamilyValues[1].Id = 'selection', 'copy does not alter document family metadata');
    Other := Mixed('Changed', False, False);
    try
      D.ValidateRefreshShape(Other);
      Need(Other.CopyFamilyValues[1].State.DifferenceFrom(D.CopyFamilyValues[1].State) = pfcPatchComboOptions,
        'dynamic combo changes accepted by static document preflight')
    finally Other.Free end;
    Other := Mixed('Name ' + WideChar($03B1), False, True);
    try
      Failed := False;
      try D.ValidateRefreshShape(Other) except on ERuneSerializationError do Failed := True end;
      Need(Failed, 'date readonly shape change cannot use old generation')
    finally Other.Free end;
    R := Mixed('Original', True, False);
    try
      R2 := Mixed('Altered', True, False);
      try
        Failed := False;
        try R.ValidateRefreshShape(R2) except on ERuneSerializationError do Failed := True end;
        Need(Failed, 'radio option topology cannot silently change under old generation')
      finally R2.Free end
    finally R.Free end
  finally D.Free end
end;

procedure InvalidAndBudgets;
var D: TRuneProjectionDocument;
  N, I, Before: Integer;
  F: TRuneProjectionFamilyState;
  O: TRuneControlChoices;
  S: UnicodeString;
  Failed: Boolean;
begin
  for I := 0 to 2 do
  begin
    D := BasicDoc;
    try
      Failed := False;
      try
        case I of
          0: D.AddNode(0, rpkFamily, 'fake', 0, 0, 20, 20);
          1: D.AddFamilyNode(0, Default(TRuneProjectionFamilyState), 'invalid', 0, 0, 20, 20);
          2:
            begin
              N := D.AddFamilyNode(0, TRuneProjectionFamilyState.Progress(0), 'leaf', 0, 0, 20, 20);
              D.AddNode(N, rpkPanel, 'not-allowed', 0, 0, 10, 10)
            end
        end
      except on ERuneSerializationError do Failed := True end;
      Need(Failed and (D.DiagnosticCount > 0), 'invalid raw/default/child family node poisons its document')
    finally D.Free end
  end;
  D := BasicDoc;
  try
    F := TRuneProjectionFamilyState.Image(ImageData);
    Need(F.ImagePixels = 2097152, 'bounded IHDR pixel count');
    for I := 0 to 3 do D.AddFamilyNode(0, F, 'image' + UnicodeString(IntToStr(I)), 0, 0, 100, 100);
    Need(D.NodeCount = 5, 'exact aggregate permitted');
    Failed := False; Before := D.NodeCount;
    try D.AddFamilyNode(0, F, 'overflow', 0, 0, 100, 100)
    except on ERuneSerializationError do Failed := True end;
    Need(Failed and (D.NodeCount = Before) and (D.Diagnostics[0].Code = 'image-limit'), 'aggregate candidate rejection before partial insertion')
  finally D.Free end;
  // Raw UTF-8 options fit the family limit, but this Unicode-heavy projection's required ASCII
  // escape expansion exceeds the whole-tree bound. Rejection must happen before adding a node.
  SetLength(S, 2048);
  for I := 1 to Length(S) do S[I] := WideChar($00E9);
  SetLength(O, 2500);
  for I := 0 to High(O) do O[I] := TRuneControlChoice.Make(UnicodeString(IntToStr(I)), S);
  F := TRuneProjectionFamilyState.Combo(O);
  Need(F.Valid, 'raw UTF-8 candidate valid within its own budget');
  D := BasicDoc;
  try
    Failed := False;
    try D.AddFamilyNode(0, F, 'wide', 0, 0, 100, 100)
    except on ERuneSerializationError do Failed := True end;
    Need(Failed and (D.NodeCount = 1) and (D.Diagnostics[0].Code = 'byte-limit'), 'ASCII-expanded family rejected before document insertion')
  finally D.Free end
end;

function SwapDoc(Reverse, Corrupt: Boolean; Progress: Single; Slider: Double): TRuneProjectionDocument;
var I: Integer;
  P, Bad: TBytes;
  State: TRuneProjectionFamilyState;
begin
  Result := BasicDoc;
  try
    P := ImageData;
    Bad := Copy(P); Bad[29] := Bad[29] xor 1; // invalid IHDR CRC, still plausible shape
    for I := 0 to 7 do
    begin
      if (I < 4) = Reverse then
      begin
        if Corrupt and (I = 0) then State := TRuneProjectionFamilyState.Image(Bad)
        else State := TRuneProjectionFamilyState.Image(P)
      end
      else State := TRuneProjectionFamilyState.Image(nil);
      Result.AddFamilyNode(0, State, 'image' + UnicodeString(IntToStr(I)), (I mod 4)*98, (I div 4)*85, 95, 80)
    end;
    Result.AddFamilyNode(0, TRuneProjectionFamilyState.Progress(Progress), 'progress', 5, 175, 380, 35);
    Result.AddFamilyNode(0, TRuneProjectionFamilyState.Slider(0, 10, 1, Slider), 'slider', 5, 220, 380, 35)
  except
    Result.Free;
    raise
  end
end;

function ReadBytes(const FileName: UnicodeString): TBytes;
var F: TFileStream;
begin
  Result := nil;
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FileName){$ELSE}FileName{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  try
    Need((F.Size > 0) and (F.Size < 10 * 1024 * 1024), 'bounded rendered PNG bytes');
    SetLength(Result, F.Size);
    F.ReadBuffer(Result[0], Length(Result))
  finally F.Free end
end;

function SameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)))
end;

procedure Native(const LibPath, Directory: UnicodeString);
var D, Target, BadDoc, WitnessDoc: TRuneProjectionDocument;
  C: TRuneHostController;
  Last, Desired: TRuneProjectionValues;
  LastFamilies, DesiredFamilies, Invalid: TRuneProjectionFamilyValues;
  Dirty: TRuneProjectionDirty;
  Witnesses: TRuneProjectionFamilyWitnesses;
  Before, After, P: TBytes;
  Gen: UInt64;
  Event: TRuneHostEvent;
  I, N, Slot: Integer;
  Failed: Boolean;
  Path: UnicodeString;
  function Render: TBytes;
  begin
    C.RenderHeadlessPng(Path, 400, 300);
    Result := ReadBytes(Path)
  end;
begin
  Need(LoadBridgeLib(LibPath)=0, 'exact native bridge explicitly loaded');
  Need(RuneBridgeLoadedPath=LibPath, 'explicit path confirmed');
  P := ImageData;
  Need(rune_bridge_validate_png(@P[0], Length(P))=RUNE_OK, 'real full area PNG independently decoded');
  C := TRuneHostController.Create(nil); D := nil; Target := nil; BadDoc := nil; WitnessDoc := nil;
  try
    D := SwapDoc(False, False, 0.25, 2);
    Target := SwapDoc(True, False, 0.25, 2);
    D.ValidateRefreshShape(Target);
    C.LoadTree(D.ToJson);
    Gen := C.Generation;
    Path := IncludeTrailingPathDelimiter(Directory) + 'projection-family-document.png';
    Last := D.CopyValues; LastFamilies := D.CopyFamilyValues;
    Desired := Target.CopyValues; DesiredFamilies := Target.CopyFamilyValues;
    SetLength(Dirty, Length(Last)); SetLength(Witnesses, Length(LastFamilies));
    Before := Render;
    SyncRuneProjectionValues(C, Last, Desired, Dirty, LastFamilies, DesiredFamilies, Witnesses, False);
    Need(C.Generation=Gen, 'full-capacity image exchange without tree reload');
    for I := 0 to High(LastFamilies) do Need(LastFamilies[I].State.SameValue(DesiredFamilies[I].State), 'successful cache entry');
    After := Render;
    Need(not SameBytes(Before, After), 'native full-capacity exchange visibly changed image positions');
    BadDoc := SwapDoc(True, True, 0.75, 2);
    Target.ValidateRefreshShape(BadDoc);
    Failed := False;
    try
      SyncRuneProjectionValues(C, Last, BadDoc.CopyValues, Dirty, LastFamilies, BadDoc.CopyFamilyValues, Witnesses, False)
    except on ERuneBridgeError do Failed := True end;
    Need(Failed and SameBytes(After, Render), 'invalid native PNG preflight leaves all other desired values untouched');
    for I := 0 to High(LastFamilies) do Need(LastFamilies[I].State.SameValue(DesiredFamilies[I].State), 'rejected preflight preserved source value cache');
    Invalid := Copy(DesiredFamilies); Invalid[0].NodeIndex := 99;
    Failed := False;
    try
      SyncRuneProjectionValues(C, Last, Desired, Dirty, LastFamilies, Invalid, Witnesses, True)
    except on ERuneSerializationError do Failed := True end;
    Need(Failed and SameBytes(After, Render), 'invalid sparse source identity failed before mutation');
    N := Target.FindWireId('slider');
    Slot := Target.FamilyIndex(N);
    C.PatchInputJson('slider', '{"value":9}'); // isolated test simulation, not competing production owner
    Need(not SameBytes(After, Render), 'simulated optimistic native slider value changed frame');
    Dirty[N] := True;
    SyncRuneProjectionValues(C, Last, Desired, Dirty, LastFamilies, DesiredFamilies, Witnesses, False);
    Need(SameBytes(After, Render) and not Dirty[N], 'rejection/no witness restores authoritative source even when its cached value was unchanged');
    // Construct a genuinely committed native value by a quiet test patch before supplying the source witness.
    // This checks reconciliation, not event provenance or a physical input frame.
    C.PatchInputJson('slider', '{"value":6}');
    Before := Render;
    WitnessDoc := SwapDoc(True, False, 0.25, 6);
    Dirty[N] := True;
    Witnesses[Slot].Valid := True;
    Witnesses[Slot].Value := WitnessDoc.CopyFamilyValues[Slot].State;
    SyncRuneProjectionValues(C, Last, WitnessDoc.CopyValues, Dirty, LastFamilies, WitnessDoc.CopyFamilyValues, Witnesses, False);
    Need(SameBytes(Before, Render) and not Dirty[N] and not Witnesses[Slot].Valid and
      (LastFamilies[Slot].State.NumberValue=6), 'committed source witness reconciled and retired');
    C.SetValue('progress', 0.75);
    Need(not SameBytes(Before, Render), 'explicit test owner override changed progress frame');
    SyncRuneProjectionValues(C, Last, WitnessDoc.CopyValues, Dirty, LastFamilies, WitnessDoc.CopyFamilyValues, Witnesses, True);
    Need(SameBytes(Before, Render) and (C.Generation=Gen), 'explicit owner refresh restores all family values');
    Event := Default(TRuneHostEvent);
    Event.ControlId := 'slider'; Event.Kind := 'change'; Event.Payload := '{"value":2,"value":3}';
    ReconcileRejectedRuneProjectionFamily(C, Gen, WitnessDoc, LastFamilies, Dirty, Witnesses, Event);
    Need(SameBytes(Before,Render), 'malformed cached rejection does not write native state');
    Invalid := Copy(LastFamilies);
    Invalid[Slot].State := TRuneProjectionFamilyState.Number(0,10,1,6);
    Event.Payload := '{"value":2}';
    Failed := False;
    try ReconcileRejectedRuneProjectionFamily(C, Gen, WitnessDoc, Invalid, Dirty, Witnesses, Event)
    except on ERuneSerializationError do Failed := True end;
    After := Render;
    Need(Failed and not SameBytes(Before,After), 'uncertain cached shape disables only the still-owned native node');
    C.SetEnabled('slider',False);
    Need(SameBytes(After,Render), 'same node already explicitly disabled');
    C.SetEnabled('slider',True);
    Need(SameBytes(Before,Render), 'reenable restores exactly the original accepted scene');
    C.LoadTree('{"name":"replacement","kind":"form","w":400,"h":300,"children":[' +
      '{"name":"slider","kind":"input","x":5,"y":10,"w":380,"h":35,"input":{"type":"slider","min":0,"max":10,"step":1,"value":9}}]}');
    Need(C.Generation<>Gen, 'native replacement generation');
    Before := Render;
    ReconcileRejectedRuneProjectionFamily(C, Gen, WitnessDoc, LastFamilies, Dirty, Witnesses, Event);
    Need(SameBytes(Before,Render), 'old cache cannot modify replacement generation with identical target ID')
  finally
    C.Free; D.Free; Target.Free; BadDoc.Free; WitnessDoc.Free
  end
end;

begin
  try
    Legacy;
    MixedAndShape;
    InvalidAndBudgets;
    Need(RuneBridgeLoadedPath='', 'pure document/model path did not load native bridge');
    if ParamCount <> 0 then
    begin
      Need((ParamCount=3) and (ParamStr(1)='--native'), 'usage: --native <absolute candidate> <existing scratch directory>');
      Native(ParamStr(2), ParamStr(3))
    end;
    Writeln('PASS projection family document and reconciliation checks=', Checks)
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message); Halt(1)
    end
  end
end.
