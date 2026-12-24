// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionStandardScalarTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}
  cthreads, Interfaces, Classes, SysUtils, Forms, Controls, ComCtrls,
  LclToRuneJson, RuneProjectionStandardLcl,
{$ELSE}
  System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.ComCtrls,
  Vcl.Graphics, VclToRuneJson, RuneProjectionStandardVcl,
{$ENDIF}
  RuneProjection, RuneProjectionStandard, RuneProjectionFamilies, RuneProjectionAdapters,
  RuneBridge, RuneErrors, RuneHostController;

type
{$IFDEF FPC}
  TProjection = TLclRuneProjection;
{$ELSE}
  TProjection = TVclRuneProjection;
{$ENDIF}
  TProgressSubclass = class(TProgressBar);
  TControlAccess = class(TWinControl);

  TSource = class(TComponent)
  public
    Blueprint: TForm;
    Bar: TProgressBar;
    Recipe: TRuneProjectionAdapters;
    Changes, WrongSender, Fallbacks: Integer;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Changed(Sender: TObject);
    procedure Fallback(Sender: TObject; const Event: TRuneHostEvent);
    function Capture(out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
    function Project: TProjection;
    procedure Load(Doc: TRuneHostController);
  end;

var
  Checks: Integer;

procedure Need(OK: Boolean; const Msg: UnicodeString);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF});
end;

procedure RegisterStock(Recipe: TRuneProjectionAdapters; Kinds: TRuneProjectionStandardKinds = [rpsProgressBar]);
begin
{$IFDEF FPC}
  RegisterRuneLclStandardScalarAdapters(Recipe, Kinds);
{$ELSE}
  RegisterRuneVclStandardScalarAdapters(Recipe, Kinds);
{$ENDIF}
end;

constructor TSource.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'Blueprint';
  Blueprint.ClientWidth := 300;
  Blueprint.ClientHeight := 120;
  Bar := TProgressBar.Create(Blueprint);
  Bar.Name := 'meter';
  Bar.Parent := Blueprint;
  Bar.SetBounds(10, 10, 280, 30);
  Bar.TabStop := False;
  Bar.Min := -20;
  Bar.Max := 20;
  Bar.Position := -10;
{$IFNDEF FPC}
  Bar.OnChange := Changed;
{$ENDIF}
  Recipe := TRuneProjectionAdapters.Create;
  RegisterStock(Recipe);
end;

destructor TSource.Destroy;
begin
  Recipe.Free;
  Blueprint.Free;
  inherited;
end;

procedure TSource.Changed(Sender: TObject);
begin
  Inc(Changes);
  if Sender <> Bar then Inc(WrongSender);
end;

procedure TSource.Fallback(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(Fallbacks);
end;

function TSource.Capture(out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
var
  Adapter: IRuneProjectionFamilyAdapterV1;
begin
  Need(Supports(Recipe.Find(TProgressBar), IRuneProjectionFamilyAdapterV1, Adapter), 'stock recipe contains typed family adapter');
  Result := Adapter.CaptureFamily(Bar, State, Prop, Reason);
end;

function TSource.Project: TProjection;
begin
  Result := TProjection.CreateProjection(Blueprint, '', rpmFixed, Recipe);
end;

procedure TSource.Load(Doc: TRuneHostController);
begin
{$IFDEF FPC}
  LoadLclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe);
{$ELSE}
  LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe);
{$ENDIF}
end;

procedure Portable;
var
  State: TRuneProjectionFamilyState;
  Prop, Reason: UnicodeString;
begin
  Need(CaptureRuneStandardProgress(-4, 4, -2, State, Prop, Reason) and
    (State.Kind = pfProgress) and (State.ProgressValue = 0.25), 'negative range fraction');
  Need(CaptureRuneStandardProgress(Low(Integer), -1, Low(Integer), State, Prop, Reason) and
    (State.ProgressValue = 0), 'widened lower endpoint');
  Need(CaptureRuneStandardProgress(0, High(Integer), High(Integer), State, Prop, Reason) and
    (State.ProgressValue = 1), 'widened upper endpoint');
  Need(not CaptureRuneStandardProgress(Low(Integer), 0, 0, State, Prop, Reason) and
    not State.Valid and (Prop = 'Min/Max') and (Reason <> ''), 'signed span overflow rejected');
  Need(not CaptureRuneStandardProgress(1, 1, 1, State, Prop, Reason) and
    not State.Valid and (Prop = 'Min/Max'), 'zero span rejected');
  Need(not CaptureRuneStandardProgress(2, 1, 1, State, Prop, Reason) and
    not State.Valid and (Prop = 'Min/Max'), 'inverted range rejected');
  Need(not CaptureRuneStandardProgress(-2, 2, -3, State, Prop, Reason) and
    not State.Valid and (Prop = 'Position'), 'lower out of range');
  Need(not CaptureRuneStandardProgress(-2, 2, 3, State, Prop, Reason) and
    not State.Valid and (Prop = 'Position'), 'upper out of range');
end;

procedure Direct;
var
  S: TSource;
  P: TProjection;
  State: TRuneProjectionFamilyState;
  Prop, Reason, J: UnicodeString;
  A: IRuneProjectionFamilyAdapterV1;
  EmptyRecipe: TRuneProjectionAdapters;
  Sub: TProgressSubclass;
  Standalone: TProgressBar;
  StockTrack: TTrackBar;
  Failed, FormAllocated, BarAllocated: Boolean;
  Before: Integer;
  procedure Reject(const ExpectedProperty: UnicodeString);
  begin
    Need(not S.Capture(State, Prop, Reason) and not State.Valid and
      (Pos(ExpectedProperty, Prop) > 0) and (Reason <> ''), 'reject metadata ' + ExpectedProperty);
  end;
begin
  Failed := False;
  try RegisterStock(nil); except on ERuneSerializationError do Failed := True; end;
  Need(Failed, 'nil recipe fails explicitly');
  EmptyRecipe := TRuneProjectionAdapters.Create;
  try
    RegisterStock(EmptyRecipe, []);
    Need(EmptyRecipe.Find(TProgressBar) = nil, 'empty selection does not register');
  finally EmptyRecipe.Free; end;
  S := TSource.Create(nil);
  try
    Need(not S.Blueprint.Visible, 'hidden blueprint at start');
    FormAllocated := S.Blueprint.HandleAllocated;
    BarAllocated := S.Bar.HandleAllocated;
    Before := S.Changes;
    Need(S.Capture(State, Prop, Reason) and (State.ProgressValue=0.25), 'standard negative progress capture');
    Need((S.Blueprint.HandleAllocated=FormAllocated) and (S.Bar.HandleAllocated=BarAllocated) and
      (S.Changes=Before), 'hidden blueprint capture creates no handle and invokes no change event');
    Need(S.Recipe.Find(TProgressSubclass)=nil, 'no inheritance fallback');
    Need(Supports(S.Recipe.Find(TProgressBar), IRuneProjectionFamilyAdapterV1, A), 'typed family contract present');
    Standalone := TProgressBar.Create(nil);
    try
      Standalone.TabStop := False;
      Standalone.Min := -20;
      Standalone.Max := 20;
      Standalone.Position := -10;
      Need(not Standalone.HandleAllocated, 'unrealized stock progress independent of toolkit form creation');
      Need(A.CaptureFamily(Standalone, State, Prop, Reason) and (State.ProgressValue=0.25) and
        not Standalone.HandleAllocated, 'unrealized exact stock capture remains unrealized');
    finally Standalone.Free; end;
    Need(S.Recipe.Find(TTrackBar)=nil, 'trackbar deliberately not registered without native key parity');
    Sub := TProgressSubclass.Create(nil);
    try
      Need(not A.CaptureFamily(Sub, State, Prop, Reason) and (Prop='ClassType'), 'direct subclass rejected');
    finally Sub.Free; end;
    Need(not A.ApplyFamilyChange(S.Bar, TRuneProjectionFamilyState.Progress(1)) and
      (S.Bar.Position=-10) and (S.Changes=Before), 'passive adapter rejects input');
    Failed := False;
    try RegisterStock(S.Recipe); except on ERuneSerializationError do Failed := True; end;
    Need(Failed and (S.Recipe.Find(TProgressBar)<>nil), 'duplicate registration preserves existing adapter');
    S.Bar.Orientation := pbVertical; Reject('Orientation'); S.Bar.Orientation := pbHorizontal;
    S.Bar.Style := pbstMarquee; Reject('Style'); S.Bar.Style := pbstNormal;
    S.Bar.TabStop := True; Reject('TabStop'); S.Bar.TabStop := False;
    S.Bar.ShowHint := True; Reject('ShowHint'); S.Bar.ShowHint := False;
    S.Bar.BorderWidth := 1; Reject('BorderWidth'); S.Bar.BorderWidth := 0;
    S.Bar.BiDiMode := bdRightToLeft; Reject('BiDiMode'); S.Bar.BiDiMode := bdLeftToRight;
    TControlAccess(TWinControl(S.Bar)).AutoSize := True; Reject('AutoSize'); TControlAccess(TWinControl(S.Bar)).AutoSize := False;
    S.Bar.Constraints.MinWidth := 100; Reject('Constraints'); S.Bar.Constraints.MinWidth := 0;
    S.Bar.DragMode := dmAutomatic; Reject('DragMode'); S.Bar.DragMode := dmManual;
    TControlAccess(TWinControl(S.Bar)).OnResize := S.Changed; Reject('OnResize'); TControlAccess(TWinControl(S.Bar)).OnResize := nil;
{$IFDEF FPC}
    S.Bar.BarShowText := True; Reject('BarShowText'); S.Bar.BarShowText := False;
    S.Bar.ParentColor := False; Reject('ParentColor'); S.Bar.ParentColor := True;
    TControlAccess(TWinControl(S.Bar)).OnEditingDone := S.Changed; Reject('OnEditingDone'); TControlAccess(TWinControl(S.Bar)).OnEditingDone := nil;
{$ELSE}
    S.Bar.State := pbsError; Reject('State'); S.Bar.State := pbsNormal;
    S.Bar.BarColor := clRed; Reject('BarColor'); S.Bar.BarColor := clDefault;
    S.Bar.BackgroundColor := clBlue; Reject('BackgroundColor'); S.Bar.BackgroundColor := clDefault;
    S.Bar.SmoothReverse := True; Reject('SmoothReverse'); S.Bar.SmoothReverse := False;
    S.Bar.StyleElements := [seBorder]; Reject('StyleElements'); S.Bar.StyleElements := [seFont, seClient, seBorder];
{$ENDIF}
    S.Bar.SetBounds(10, 10, 280, 30);
    BarAllocated := S.Bar.HandleAllocated;
    P := S.Project;
    try
      J := P.ToJson;
      Need((P.DiagnosticCount=0) and (P.FindWireId('meter')>=0) and
        (Pos('"kind":"progress"', J)>0) and (Pos('"value":0.25',J)>0),
        'actual stock projection serializes typed progress');
      Before := S.Changes;
      Need(not P.DispatchRuneEvent('meter', 'change', '{"value":0.9}') and
        (S.Bar.Position=-10) and (S.Changes=Before), 'passive projected event rejected');
      Need((S.Bar.HandleAllocated=BarAllocated) and not S.Blueprint.Visible, 'fixed projection creates no stock progress window');
    finally P.Free; end;
    StockTrack := TTrackBar.Create(S.Blueprint);
    try
      StockTrack.Parent := S.Blueprint;
      StockTrack.Name := 'track';
      StockTrack.SetBounds(10, 50, 280, 30);
      P := S.Project;
      try
        Need((P.DiagnosticCount>0) and (P.FindWireId('track')<0), 'stock trackbar remains unsupported in actual projection');
      finally P.Free; end;
    finally StockTrack.Free; end;
    // Deliberately allocate a hidden source peer, then verify capture still reads
    // without displaying it or invoking any handlers.
    Need(S.Bar.Handle<>0, 'explicit hidden native peer realization');
    Before := S.Changes;
    Need(S.Capture(State, Prop, Reason) and (State.ProgressValue=0.25) and
      (S.Changes=Before) and not S.Blueprint.Visible, 'allocated hidden source capture');
    S.Bar.Position := 10;
    Need(S.Capture(State, Prop, Reason) and (State.ProgressValue=0.75), 'stock owner position update');
{$IFNDEF FPC}
    Need((S.Changes=Before+1) and (S.WrongSender=0), 'VCL real owner position setter invoked native OnChange once');
{$ENDIF}
  finally S.Free; end;
end;

function RenderFrame(D: TRuneHostController; const Path: UnicodeString): TBytes;
var
  Stream: TFileStream;
begin
  Result := nil;
  D.RenderHeadlessPng(Path, 300, 120);
  Stream := TFileStream.Create({$IFDEF FPC}UTF8Encode(Path){$ELSE}Path{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  try
    Need((Stream.Size>0) and (Stream.Size<1024*1024), 'bounded native headless PNG');
    SetLength(Result, Stream.Size);
    Stream.ReadBuffer(Result[0], Length(Result));
  finally Stream.Free; end;
end;

function EqualBytes(const A,B: TBytes): Boolean;
begin
  Result := (Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A)));
end;

procedure Native(const Lib, Dir: UnicodeString);
var
  S: TSource;
  D: TRuneHostController;
  A, B: TBytes;
  Gen: UInt64;
  Path: UnicodeString;
  BarAllocated: Boolean;
begin
  Need(LoadBridgeLib(Lib)=0, 'explicit exact native candidate');
  S := TSource.Create(nil);
  D := TRuneHostController.Create(nil);
  try
    D.OnControlEvent := S.Fallback;
    BarAllocated := S.Bar.HandleAllocated;
    S.Load(D);
    Gen := D.Generation;
    FreeAndNil(S.Recipe);
    Path := IncludeTrailingPathDelimiter(Dir) + 'standard-progress.png';
    A := RenderFrame(D, Path);
    S.Bar.Position := 10;
    D.RefreshProjection;
    B := RenderFrame(D, Path);
    Need(not EqualBytes(A, B) and (D.Generation=Gen), 'native progress fill changed without generation replacement');
    D.RefreshProjection;
    Need(EqualBytes(B, RenderFrame(D, Path)), 'equal owner progress is visually stable');
    S.Bar.Position := -10;
    D.RefreshProjection;
    Need(EqualBytes(A, RenderFrame(D, Path)), 'owner restores first actual rendered progress frame');
    Need(not S.Blueprint.Visible and (S.Bar.HandleAllocated=BarAllocated) and
      (S.Fallbacks=0), 'native projection creates no progress window or synthetic events');
  finally D.Free; S.Free; end;
end;

begin
  try
    Application.Initialize;
    Portable;
    Direct;
    if ParamCount <> 0 then
    begin
      Need((ParamCount=3) and (ParamStr(1)='--native'), 'usage --native <absolute bridge> <existing scratch directory>');
      Native(ParamStr(2), ParamStr(3));
    end;
    Writeln('PASS standard stock scalar adapters checks=',Checks);
  except
    on E: Exception do begin Writeln(E.ClassName, ': ', E.Message); Halt(1); end;
  end;
end.
