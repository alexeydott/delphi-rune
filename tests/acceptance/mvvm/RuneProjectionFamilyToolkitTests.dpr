// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionFamilyToolkitTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}cthreads, Interfaces, Forms, Classes, Controls, ExtCtrls, StdCtrls, SysUtils, LclToRuneJson, {$ELSE}
  Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls, System.Classes, System.SysUtils, VclToRuneJson, {$ENDIF}
  RuneProjection, RuneProjectionFamilies, RuneProjectionAdapters, RuneControls,
  RuneBridge, RuneErrors, RuneHostController;

type
{$IFDEF FPC}
  TProjection = TLclRuneProjection;
{$ELSE}
  TProjection = TVclRuneProjection;
{$ENDIF}

  TFamilyControl = class(TCustomControl)
  public
    State: TRuneProjectionFamilyState;
    Calls: Integer;
    DenyCapture, DenyApply, Normalize, RaiseAfter: Boolean;
    OnApplied, OnVeto: TNotifyEvent;
    function Apply(const Proposed: TRuneProjectionFamilyState): Boolean;
  end;

  TUnregisteredFamily = class(TFamilyControl);
  TCompoundFamily = class(TFamilyControl)
{$IFDEF FPC}
  protected
    function ChildClassAllowed(ChildClass: TClass): Boolean; override;
{$ENDIF}
  public
    Internal: TLabel;
    procedure MakeInternal;
  end;

  TFamilyAdapter = class(TRuneProjectionFamilyLeafAdapter)
  public
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean; override;
    destructor Destroy; override;
  end;

  TCompoundAdapter = class(TRuneProjectionCompoundFamilyLeafAdapter)
  public
    function AcceptInternalChild(Source, Child: TComponent): Boolean; override;
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean; override;
  end;

  TSource = class(TComponent)
  public
    F: TForm;
    Panel: TPanel;
    Summary: TLabel;
    Slider, Combo, Number, Progress, Image, Date: TFamilyControl;
    Compound: TCompoundFamily;
    Recipe: TRuneProjectionAdapters;
    Fallbacks: Integer;
    MakeBadImage, TryReentrantLoad, ReentrantBlocked, RemoveCompoundOnApply, RemoveCompoundOnVeto: Boolean;
    HostDoc: TRuneHostController;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Applied(Sender: TObject);
    procedure Vetoed(Sender: TObject);
    procedure Fallback(Sender: TObject; const Event: TRuneHostEvent);
    procedure Load(Doc: TRuneHostController);
    function Serialize: UnicodeString;
  end;

var Checks, LegacyCaptures, FamilyCaptures, CompoundCaptures, FamilyDestroyed: Integer;

procedure Need(OK: Boolean; const Msg: UnicodeString);
begin
  Inc(Checks);
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

function Choices(NewOptions: Boolean): TRuneControlChoices;
begin
  Result := nil;
  SetLength(Result, 3);
  if NewOptions then Result[0] := TRuneControlChoice.Make('new', 'Same')
  else Result[0] := TRuneControlChoice.Make('old', 'Same');
  Result[1] := TRuneControlChoice.Make('other', 'Same');
  Result[2] := TRuneControlChoice.Make('disabled', 'Disabled', False)
end;

function CorruptImage: TBytes;
const Png = '89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d24' +
  '0000001149444154789c63f8cfc0f01f8419600c0047ca07f967596eb70000000049454e44ae426082';
var I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Png) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt('$' + Copy(Png, I*2+1, 2));
  Result[29] := Result[29] xor 1
end;

function TFamilyControl.Apply(const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  if DenyApply then
  begin
    if Assigned(OnVeto) then OnVeto(Self);
    Exit(False)
  end;
  Inc(Calls);
  if Normalize and (Proposed.Kind = pfSlider) then
    State := TRuneProjectionFamilyState.Slider(Proposed.Minimum, Proposed.Maximum, Proposed.Step, (Trunc(Proposed.NumberValue) div 2)*2)
  else State := Proposed;
  if Assigned(OnApplied) then OnApplied(Self);
  if RaiseAfter then raise ERuneSerializationError.Create('Test source already committed');
  Result := True
end;

procedure TCompoundFamily.MakeInternal;
begin
  ControlStyle := ControlStyle + [csAcceptsControls];
  Internal := TLabel.Create(Self);
  Internal.Parent := Self;
  Internal.Name := 'ImplementationOnly';
  Internal.Caption := 'not a projected source';
  Internal.SetBounds(0, 0, 20, 16)
end;

{$IFDEF FPC}
function TCompoundFamily.ChildClassAllowed(ChildClass: TClass): Boolean;
begin
  Result := ChildClass.InheritsFrom(TControl)
end;
{$ENDIF}

function CaptureCommon(Source: TComponent; out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
var C: TFamilyControl;
begin
  C := Source as TFamilyControl;
  State := C.State;
  Prop := '';
  Reason := '';
  Result := not C.DenyCapture;
  if not Result then
  begin
    Prop := 'Family';
    Reason := 'Test semantic rejection'
  end
end;

function TFamilyAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  Inc(LegacyCaptures);
  Result := inherited Capture(Source, State, UnsupportedProperty, Reason)
end;

function TFamilyAdapter.CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  Inc(FamilyCaptures);
  Result := CaptureCommon(Source, State, UnsupportedProperty, Reason)
end;

function TFamilyAdapter.ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  Result := TFamilyControl(Source).Apply(Proposed)
end;

destructor TFamilyAdapter.Destroy;
begin
  Inc(FamilyDestroyed);
  inherited
end;

function TCompoundAdapter.AcceptInternalChild(Source, Child: TComponent): Boolean;
begin
  Result := (Source is TCompoundFamily) and (Child = TCompoundFamily(Source).Internal)
end;

function TCompoundAdapter.CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  Inc(CompoundCaptures);
  Result := CaptureCommon(Source, State, UnsupportedProperty, Reason)
end;

function TCompoundAdapter.ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  Result := TCompoundFamily(Source).Apply(Proposed)
end;

constructor TSource.Create(AOwner: TComponent);
  function NewControl(const Name: string; Pos: Integer; const State: TRuneProjectionFamilyState; Focusable: Boolean): TFamilyControl;
  begin
    Result := TFamilyControl.Create(F);
    Result.Parent := Panel;
    Result.Name := Name;
    Result.SetBounds(8, Pos, 220, 34);
    Result.TabStop := Focusable;
    Result.State := State;
    Result.OnApplied := Applied;
    Result.OnVeto := Vetoed
  end;
begin
  inherited Create(AOwner);
  F := TForm.CreateNew(nil);
  F.Name := 'Blueprint';
  F.ClientWidth := 500;
  F.ClientHeight := 330;
  Panel := TPanel.Create(F);
  Panel.Parent := F; Panel.Name := 'panel'; Panel.Caption := '';
  Panel.BevelInner := bvNone; Panel.BevelOuter := bvNone; Panel.BorderStyle := bsNone; Panel.BorderWidth := 0;
  Panel.SetBounds(0, 0, 500, 330); Panel.TabStop := False;
  Summary := TLabel.Create(F); Summary.Parent := Panel;
  Summary.Name := 'summary'; Summary.AutoSize := False;
  Summary.SetBounds(8, 0, 380, 28); Summary.Caption := 'unchanged';
  Slider := NewControl('slider', 34, TRuneProjectionFamilyState.Slider(0,10,1,2), True);
  Combo := NewControl('combo', 72, TRuneProjectionFamilyState.Combo(Choices(False), 'old'), True);
  Number := NewControl('number', 110, TRuneProjectionFamilyState.Number(0,10,1,3,True,True), True);
  Date := NewControl('date', 148, TRuneProjectionFamilyState.Date(TRuneCivil.Empty), True);
  Progress := NewControl('progress', 186, TRuneProjectionFamilyState.Progress(0.2), False);
  Image := NewControl('image', 224, TRuneProjectionFamilyState.Image(nil), False);
  Compound := TCompoundFamily.Create(F);
  Compound.Parent := Panel;
  Compound.Name := 'compound';
  Compound.SetBounds(250, 34, 230, 80);
  Compound.TabStop := True;
  Compound.State := TRuneProjectionFamilyState.Radio(Choices(False), 'old');
  Compound.MakeInternal;
  Recipe := TRuneProjectionAdapters.Create;
  Recipe.RegisterAdapter(TFamilyControl, TFamilyAdapter.Create);
  Recipe.RegisterAdapter(TCompoundFamily, TCompoundAdapter.Create)
end;

destructor TSource.Destroy;
begin
  Recipe.Free;
  F.Free;
  inherited
end;

procedure TSource.Applied(Sender: TObject);
begin
  if Sender = Slider then
  begin
    Progress.State := TRuneProjectionFamilyState.Progress(Slider.State.NumberValue / 10);
    Summary.Caption := 'source accepted ' + IntToStr(Slider.Calls);
    if MakeBadImage then Image.State := TRuneProjectionFamilyState.Image(CorruptImage);
    if TryReentrantLoad then
      try
        HostDoc.LoadTree('{"kind":"form","name":"unexpected","w":10,"h":10}')
      except on ERuneBridgeBusyError do ReentrantBlocked := True end;
    if RemoveCompoundOnApply then FreeAndNil(Compound)
  end
end;

procedure TSource.Vetoed(Sender: TObject);
begin
  if TryReentrantLoad then
    try HostDoc.LoadTree('{"kind":"form","name":"unexpected-veto","w":10,"h":10}')
    except on ERuneBridgeBusyError do ReentrantBlocked := True end;
  // Deliberately violate the trusted adapter's no-source-change-on-veto promise to prove
  // independent topology/lifetime guards still prevent unsafe readback and stale replay.
  if RemoveCompoundOnVeto then FreeAndNil(Compound)
end;

procedure TSource.Fallback(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(Fallbacks)
end;

procedure TSource.Load(Doc: TRuneHostController);
begin
  HostDoc := Doc;
{$IFDEF FPC}
  LoadLclForm(Doc, F, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ELSE}
  LoadVclForm(Doc, F, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ENDIF}
end;

function TSource.Serialize: UnicodeString;
begin
{$IFDEF FPC}
  Result := SerializeLclFormToRuneJson(F, '', rpmFixed, Recipe)
{$ELSE}
  Result := SerializeVclFormToRuneJson(F, '', rpmFixed, Recipe)
{$ENDIF}
end;

procedure Direct;
var S: TSource;
  P: TProjection;
  J: UnicodeString;
  Before, Calls: Integer;
  Unknown: TUnregisteredFamily;
  Failed: Boolean;
begin
  S := TSource.Create(nil);
  try
    P := TProjection.CreateProjection(S.F, '', rpmFixed, S.Recipe);
    try
      J := P.ToJson;
      Need((P.DiagnosticCount=0) and (P.FindWireId('slider')>=0) and
        (Pos('"kind":"input","input":{"type":"slider"',J)>0), 'generic exact family projected as actual slider');
      Need((Pos('ImplementationOnly',J)=0) and (Pos('not a projected source',J)=0), 'compound implementation child never projected');
      Need(LegacyCaptures=0, 'versioned family path never called legacy capture');
      Need(P.DispatchRuneEvent('slider','change','{"value":4}') and (S.Slider.Calls=1) and (S.Slider.State.NumberValue=4), 'typed source callback once');
      Need(P.DispatchRuneEvent('slider','change','{"value":4}') and (S.Slider.Calls=1), 'equal typed change is source-idempotent');
      Need(not P.DispatchRuneEvent('slider','change','{"value":4,"value":5}'), 'strict duplicate payload');
      Need(not P.DispatchRuneEvent('number','change','{"value":5}') and (S.Number.Calls=0), 'readonly rejects actual apply');
      Need(not P.DispatchRuneEvent('progress','change','{"value":0.9}') and (S.Progress.Calls=0), 'passive rejects actual apply');
      Need(not P.DispatchRuneEvent('combo','change','{"selected":"disabled"}') and (S.Combo.Calls=0), 'disabled choice rejected');
      S.Combo.State := TRuneProjectionFamilyState.Combo(Choices(True), 'new');
      Need(not P.DispatchRuneEvent('combo','change','{"selected":"other"}') and (S.Combo.Calls=0), 'old unsynchronized choice options cannot route');
      S.Combo.State := TRuneProjectionFamilyState.Combo(Choices(False), 'old');
      Need(P.DispatchRuneEvent('combo','change','{"selected":"other"}') and (S.Combo.Calls=1), 'fresh matching choice keys accepted');
      S.Panel.Enabled := False;
      Need(not P.DispatchRuneEvent('slider','change','{"value":5}') and (S.Slider.Calls=1), 'disabled ancestor blocks exact claim');
      S.Panel.Enabled := True; S.Slider.Visible := False;
      Need(not P.DispatchRuneEvent('slider','change','{"value":5}'), 'hidden leaf blocks');
      S.Slider.Visible := True;
      Need(P.DispatchRuneEvent('compound','change','{"selected":"other"}') and (S.Compound.Calls=1), 'compound typed family callback once');
      FreeAndNil(S.Compound.Internal); S.Compound.MakeInternal;
      Before := CompoundCaptures;
      Need(not P.DispatchRuneEvent('compound','change','{"selected":"old"}') and
        (CompoundCaptures=Before) and (S.Compound.Calls=1), 'replacement implementation child retires family route before capture');
      Calls := S.Slider.Calls;
      S.Slider.Name := 'renamed';
      Need(not P.DispatchRuneEvent('slider','change','{"value":5}') and (S.Slider.Calls=Calls), 'renamed original cannot inherit claim');
      S.Slider.Name := 'slider'
    finally P.Free end;
    S.Slider.DenyCapture := True;
    Failed := False;
    try S.Serialize except on ERuneSerializationError do Failed := True end;
    Need(Failed and (LegacyCaptures=0), 'family refusal cannot fall back to legacy adapter');
    S.Slider.DenyCapture := False;
    Unknown := TUnregisteredFamily.Create(S.F);
    Unknown.Parent := S.Panel; Unknown.Name := 'unknown';
    Unknown.State := TRuneProjectionFamilyState.Progress(0.2);
    Failed := False;
    try S.Serialize except on ERuneSerializationError do Failed := True end;
    Need(Failed, 'unregistered subclass fails closed');
    Unknown.Free;
    Need(RuneBridgeLoadedPath='', 'pure toolkit family fixture did not load DLL')
  finally S.Free end
end;

procedure Inject(Doc: TRuneHostController; const Id, Kind, Payload: UTF8String);
var Lease: TRuneHostLease;
  H: PRuneHost;
begin
  H := Doc.BeginAttach(Lease);
  try
    CheckRune('test family event', rune_bridge_emit_test_event(H, PAnsiChar(Id), PAnsiChar(Kind), PAnsiChar(Payload)));
    Doc.CheckCallbackError
  finally Doc.EndAttach(Lease) end
end;

procedure Commit(Doc: TRuneHostController; const Id, Payload: UTF8String);
begin
  // Unlike emit_test_event alone, actually commit the test native model first.
  // This is a synthetic route test; genuine GUI input is checked independently.
  Doc.PatchInputJson(UnicodeString(Id), UnicodeString(Payload));
  Inject(Doc, Id, 'change', Payload)
end;

function EqualBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A)))
end;

function RenderFrame(D: TRuneHostController; const Path: UnicodeString): TBytes;
var Stream: TFileStream;
begin
  Result := nil;
  D.RenderHeadlessPng(Path, 500, 330);
  Stream := TFileStream.Create({$IFDEF FPC}UTF8Encode(Path){$ELSE}Path{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  try
    Need((Stream.Size > 0) and (Stream.Size < 10*1024*1024), 'bounded actual headless frame');
    SetLength(Result, Stream.Size);
    Stream.ReadBuffer(Result[0], Length(Result))
  finally Stream.Free end
end;

procedure Attached(const Lib, Directory: UnicodeString);
var S: TSource;
  D: TRuneHostController;
  Gen: UInt64;
  Before, Calls, DestroyedBefore: Integer;
  Failed: Boolean;
  Original: TRuneProjectionFamilyState;
  Path: UnicodeString;
  BeforeFrame: TBytes;
  function Frame: TBytes;
  begin
    Result := RenderFrame(D,Path)
  end;
begin
  Need(LoadBridgeLib(Lib)=0, 'explicit exact native candidate');
  S := TSource.Create(nil); D := TRuneHostController.Create(nil);
  try
    D.OnControlEvent := S.Fallback;
    S.Load(D); Gen := D.Generation;
    Path := IncludeTrailingPathDelimiter(Directory) + 'projection-family-toolkit.png';
    DestroyedBefore := FamilyDestroyed;
    FreeAndNil(S.Recipe); // active generation retains its exact adapter recipe
    Need(FamilyDestroyed=DestroyedBefore, 'generation owns independent adapter reference');
    S.Slider.Normalize := True;
    Commit(D, 'slider', '{"value":5}');
    Need((S.Slider.State.NumberValue=4) and (S.Slider.Calls=1) and (S.Progress.State.ProgressValue>0.39),
      'source normalization and family progress refresh occurred once');
    Need((D.Generation=Gen) and (Pos('source accepted 1', S.Summary.Caption)>0), 'source label updated without replacement');
    Commit(D, 'slider', '{"value":4}');
    Need(S.Slider.Calls=1, 'duplicate accepted source value idempotent');
    Before := FamilyCaptures;
    Inject(D,'number','change','{"value":8}');
    Inject(D,'progress','change','{"value":0.9}');
    Inject(D,'combo','change','{"selected":"other","selected":"old"}');
    Need((S.Number.Calls=0) and (S.Progress.Calls=0) and (S.Combo.Calls=0) and (S.Fallbacks=0),
      'read-only, passive and malformed family lane all consumed, no raw fallback');
    Need(FamilyCaptures=Before+3, 'malformed and forbidden input did not trigger whole-source refresh');
    BeforeFrame := Frame;
    S.Combo.State := TRuneProjectionFamilyState.Combo(Choices(True), 'new');
    Commit(D,'combo','{"selected":"other"}');
    Need((S.Combo.Calls=0) and (S.Combo.State.SelectedKey='new') and EqualBytes(BeforeFrame,Frame),
      'stale committed choice neither remaps changed source options nor stays incorrectly presented');
    D.RefreshProjection;
    Failed := False;
    try D.PatchInputJson('combo','{"selected":"old"}') except on ERuneBridgeInputError do Failed := True end;
    Need(Failed and (D.Generation=Gen), 'dynamic owner sync actually retires old native key without reload');
    Commit(D,'combo','{"selected":"other"}');
    Need((S.Combo.Calls=1) and (S.Combo.State.SelectedKey='other'), 'new native keyed input routes exactly once');
    S.Panel.Enabled := False;
    D.RefreshProjection;
    BeforeFrame := Frame;
    Commit(D,'slider','{"value":6}');
    Need((S.Slider.Calls=1) and EqualBytes(BeforeFrame,Frame), 'disabled source ancestor rejects and restores cached native input');
    S.Panel.Enabled := True; D.RefreshProjection;
    S.Slider.DenyApply := True;
    BeforeFrame := Frame;
    D.PatchInputJson('slider','{"value":6}');
    Need(not EqualBytes(BeforeFrame, Frame), 'simulated real native committed value visibly differs before veto');
    Inject(D,'slider','change','{"value":6}');
    Need((S.Slider.Calls=1) and EqualBytes(BeforeFrame, Frame),
      'live source veto immediately restored authoritative source frame, no application action');
    S.Slider.DenyApply := False;
    S.TryReentrantLoad := True;
    Commit(D,'slider','{"value":6}');
    S.TryReentrantLoad := False;
    Need((S.Slider.Calls=2) and (S.Slider.State.NumberValue=6) and S.ReentrantBlocked and (D.Generation=Gen),
      'same next step accepted once; reentrant owner replacement rejected during callback');
    Original := S.Slider.State;
    S.Slider.State := TRuneProjectionFamilyState.Slider(0,12,1,4);
    Failed := False;
    try D.RefreshProjection except on ERuneSerializationError do Failed := True end;
    Need(Failed and (D.Generation=Gen), 'changed family shape cannot mutate old tree');
    S.Slider.State := Original; D.RefreshProjection;
    S.MakeBadImage := True;
    Calls := S.Slider.Calls;
    Failed := False;
    try Commit(D,'slider','{"value":8}')
    except on E: ERuneDispatchError do
      Failed := E.HasBridgeStatus and (Pos('Source event completed', E.CauseMessage)>0)
    end;
    Need(Failed and (S.Slider.Calls=Calls+1) and (D.Generation=Gen),
      'source-committed native preflight error preserves typed cause and never replays');
    S.MakeBadImage := False; S.Image.State := TRuneProjectionFamilyState.Image(nil);
    D.RefreshProjection;
    Need(S.Slider.Calls=Calls+1, 'explicit recovery did not replay source event');
    S.Slider.RaiseAfter := True; S.TryReentrantLoad := True; S.ReentrantBlocked := False;
    Calls := S.Slider.Calls; Failed := False;
    try Commit(D,'slider','{"value":10}')
    except on E: ERuneDispatchError do Failed := Pos('Test source already committed',E.CauseMessage)>0 end;
    Need(Failed and (S.Slider.Calls=Calls+1) and (S.Slider.State.NumberValue=10) and S.ReentrantBlocked and (D.Generation=Gen),
      'source callback exception keeps typed cause/source effect; reentrant owner replacement blocked');
    S.Slider.RaiseAfter := False; S.TryReentrantLoad := False; D.RefreshProjection;
    Need(S.Slider.Calls=Calls+1, 'source-throw recovery did not invoke source again');
    S.RemoveCompoundOnApply := True;
    Calls := S.Slider.Calls; Before := CompoundCaptures; Failed := False;
    try Commit(D,'slider','{"value":8}')
    except on E: ERuneDispatchError do Failed := Pos('Source event completed',E.CauseMessage)>0 end;
    Need(Failed and (S.Compound=nil) and (S.Slider.Calls=Calls+1) and (CompoundCaptures=Before),
      'accepted source retires sibling; topology guard rejects refresh before stale component capture');
    BeforeFrame := Frame;
    Commit(D,'compound','{"selected":"other"}');
    Need((CompoundCaptures=Before) and (S.Fallbacks=0) and EqualBytes(BeforeFrame,Frame),
      'retired family source claim remains consumed and cached native caption/selection restored');
    D.LoadTree('{"name":"replacement","kind":"form","w":100,"h":100}');
    Need(D.Generation<>Gen, 'replacement generation accepted');
    Need(FamilyDestroyed=DestroyedBefore+1, 'family adapter lifetime ended exactly once on generation retirement')
  finally D.Free; S.Free end
end;

procedure RejectedRetirement(const Lib, Directory: UnicodeString);
var S: TSource;
  D: TRuneHostController;
  Gen: UInt64;
  Before, ChildrenBefore: Integer;
  Failed: Boolean;
  Path: UnicodeString;
  BeforeFrame: TBytes;
begin
  Need(RuneBridgeLoadedPath=Lib, 'same verified exact native candidate');
  S := TSource.Create(nil); D := TRuneHostController.Create(nil);
  try
    D.OnControlEvent := S.Fallback;
    S.Load(D); Gen := D.Generation;
    Path := IncludeTrailingPathDelimiter(Directory) + 'projection-family-veto.png';
    BeforeFrame := RenderFrame(D,Path);
    S.Slider.DenyApply := True;
    S.TryReentrantLoad := True;
    S.RemoveCompoundOnVeto := True;
    Before := FamilyCaptures; ChildrenBefore := CompoundCaptures; Failed := False;
    try Commit(D,'slider','{"value":6}')
    except on E: ERuneDispatchError do Failed := Pos('Source input rejected; projection reconciliation failed', E.CauseMessage)>0 end;
    Need(Failed and S.ReentrantBlocked and (S.Compound=nil) and (S.Slider.Calls=0) and (S.Slider.State.NumberValue=2) and
      (D.Generation=Gen), 'live veto with retired sibling fails reconciliation separately, source value not accepted, owner reentry blocked');
    Need((FamilyCaptures=Before+1) and (CompoundCaptures=ChildrenBefore), 'retired topology rejected before any stale whole-source capture');
    Need(EqualBytes(BeforeFrame,RenderFrame(D,Path)), 'failed true veto recapture preserves original error and restores cached native frame');
    Commit(D,'slider','{"value":8}');
    Commit(D,'compound','{"selected":"other"}');
    Need((FamilyCaptures=Before+1) and (CompoundCaptures=ChildrenBefore) and (S.Fallbacks=0) and (S.Slider.Calls=0) and
      EqualBytes(BeforeFrame,RenderFrame(D,Path)), 'invalid stale claims rollback without source retry or raw fallback')
  finally D.Free; S.Free end
end;

begin
  try
    Application.Initialize;
    Direct;
    if ParamCount <> 0 then
    begin
      Need((ParamCount=3) and (ParamStr(1)='--native'), 'usage --native <absolute bridge> <existing scratch directory>');
      Attached(ParamStr(2), ParamStr(3));
      RejectedRetirement(ParamStr(2), ParamStr(3))
    end;
    Writeln('PASS typed toolkit family adapters checks=', Checks)
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message); Halt(1)
    end
  end
end.
