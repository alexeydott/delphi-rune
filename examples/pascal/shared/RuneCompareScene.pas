// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneCompareScene;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Types, System.UITypes, FMX.Types, FMX.Controls, FMX.Forms,
  FMX.Graphics, FMX.StdCtrls, FMX.Layouts, FMX.Objects, System.Generics.Collections, RuneCompareTrace;

const
  CompareRows = 40;
  CompareCols = 20;
  CompareCells = CompareRows * CompareCols;
  CompareWidth = 960;
  CompareHeight = 600;

type
  /// <summary>Publish one changed Delphi value across the actual bridge. Index -1 denotes BenchSeq.</summary>
  TComparePublish = procedure(Index: Integer; const NewText: string) of object;

  /// <summary>Publish each changed rectangle's fill, returning the number of successful ABI calls.</summary>
  TComparePublishTiles = function(Count: Integer): Integer of object;

  /// <summary>One retained FireMonkey form: native FMX controls or the blueprint for normal Rune projection.</summary>
  TCompareForm = class(TForm)
  private
    FTrace: TCompareTrace;
    FInteractive, FLoading: Boolean;
    FLoadButton: TButton;
    FLoadTimer, FSampleTimer: TTimer;
    FFrameTimes: TQueue<Int64>;
    FFrequency: Int64;
    FBaseTitle, FBackendLabel, FLastTitle: string;
    FCells: array [0 .. CompareCells - 1] of TLabel;
    FSuffix: array [0 .. CompareCells - 1] of string;
    FTiles: array [0 .. CompareCells - 1] of TRectangle;
    FTilesMode: Boolean;
    FTilePublisher: TComparePublishTiles;
    FPaintedSeq: Integer;
    FFlips: array [0 .. CompareCells - 1] of Boolean;
    FMarker: TLabel;
    FScroll: TVertScrollBox;
    FSeq, FProof, FLastWidth, FLastHeight, FLastDpi: Integer;
    FLastY: Single;
    FBackClass: TClass;
    FBackDevice: Pointer;
    FBackGeneration: Integer;
    FBackHardware: Boolean;
    FDeviceHookInstalled: Boolean;
    FWheelWnd: NativeUInt;
    FOriginalWndProc: Pointer;
    FNative, FReady, FStepFailed: Boolean;
    FPublisher: TComparePublish;
    procedure ToggleLoad(Sender: TObject);
    procedure LoadTick(Sender: TObject);
    procedure SampleTick(Sender: TObject);
    procedure Step(Sender: TObject);
    procedure RecordPaint(Time: Int64);
    procedure MarkerPaint(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
    procedure CompletedPaint(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
    procedure FrameworkError(Sender: TObject; E: Exception);
  protected
    procedure PaintRects(const UpdateRects: array of TRectF); override;
  public
    /// <summary>Build precisely 800 real labels, a scroll viewport, a Step button and an in-scene sequence marker.</summary>
    constructor CreateFixture(ATrace: TCompareTrace; IsNative, UseTiles: Boolean; Interactive, StartLoad: Boolean);
    /// <summary>Attach the public ABI rectangle-fill patcher for the alternate profile.</summary>
    property TilePublisher: TComparePublishTiles read FTilePublisher write FTilePublisher;
    /// <summary>Whether this retained rectangle shows the alternate fill.</summary>
    function TileShowsB(Index: Integer): Boolean;
    /// <summary>Get the stable name of the one real rectangle for this logical tile.</summary>
    function TileId(Index: Integer): string;
    destructor Destroy; override;
    /// <summary>Attach the caller which sends cell updates; nil selects the real FMX label properties.</summary>
    property Publisher: TComparePublish read FPublisher write FPublisher;
    /// <summary>Stable name matching the authored and exported control. -1 is the marker.</summary>
    function ControlId(Index: Integer): string;
    /// <summary>For automation only: preserve addressed Win32 wheel and button-release coordinates for normal FMX input handling.</summary>
    procedure InstallPostedWheel;
    /// <summary>Route only a WM_MOUSEWHEEL addressed to this form over its actual scroll viewport.</summary>
    function AddressedWheel(ScreenX, ScreenY, Delta: Integer; Keys: Word): Boolean;
    /// <summary>Mark native output as invalid when a GUI event raised.</summary>
    property StepFailed: Boolean read FStepFailed;
  end;

implementation

uses System.Math, Winapi.Windows, Winapi.Messages, Winapi.DXGI, Winapi.D3D10, System.SyncObjs, FMX.Canvas.D2D, FMX.Platform.Win;

type
  TDpiFunc = function(Wnd: HWND): UINT; stdcall;

var
  DpiFunc: TDpiFunc;
  PreviousRemove: TD2DDeviceRemoveEvent;
  DeviceGeneration: Integer;

procedure WitnessDeviceLoss(Sender: TObject; const ARes: HResult);
begin
  TInterlocked.Increment(DeviceGeneration);
  if Assigned(PreviousRemove) then
    PreviousRemove(Sender, ARes);
end;

type
  // A real TButton (focus, tab, mouse and Click semantics). Replace the light
  // Windows bitmap skin, not the control, so Step remains readable in the
  // common dark scene. This private style is not an extra authored tree node.
  TCompareButton = class(TButton)
  private
    FTemplate: TLayout;
  protected
    function GetStyleObject(const Clone: Boolean): TFmxObject; override;
  public
    destructor Destroy; override;
  end;

function TCompareButton.GetStyleObject(const Clone: Boolean): TFmxObject;
var
  BG: TRectangle;
  Caption: TText;
begin
  if FTemplate = nil then
  begin
    FTemplate := TLayout.Create(nil);
    FTemplate.SetBounds(0, 0, 112, 40);
    BG := TRectangle.Create(FTemplate);
    BG.Parent := FTemplate;
    BG.Align := TAlignLayout.Contents;
    BG.HitTest := False;
    BG.Fill.Color := $FF315EAB;
    BG.Stroke.Kind := TBrushKind.None;
    BG.XRadius := 6;
    BG.YRadius := 6;
    Caption := TText.Create(FTemplate);
    Caption.Parent := FTemplate;
    Caption.Align := TAlignLayout.Client;
    Caption.StyleName := 'text';
    Caption.HitTest := False;
    Caption.TextSettings.Font.Size := 13;
    Caption.TextSettings.Font.Family := 'Inter';
    Caption.TextSettings.FontColor := $FFE9EFF8;
    Caption.TextSettings.HorzAlign := TTextAlign.Center;
    Caption.TextSettings.VertAlign := TTextAlign.Center;
  end;
  if Clone then
    Result := FTemplate.Clone(nil)
  else
    Result := FTemplate;
end;

destructor TCompareButton.Destroy;
begin
  inherited;
  FTemplate.Free
end;

procedure ConfigureLabel(L: TLabel);
begin
  L.StyledSettings := [];
  L.TextSettings.Font.Size := 13;
  L.TextSettings.Font.Family := 'Inter';
  L.TextSettings.FontColor := $FFE9EFF8;
  L.TextSettings.HorzAlign := TTextAlign.Leading;
  L.TextSettings.VertAlign := TTextAlign.Center;
  L.TextSettings.WordWrap := False;
  L.TextSettings.Trimming := TTextTrimming.None;
  L.HitTest := False;
end;

type
  TWheelScroll = class(TVertScrollBox);

const
  WheelFormProp = 'RuneCompare.FMX.AddressedWheel.Owner.v1';

function CompareWndProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM): LRESULT; stdcall;
var
  Form: TCompareForm;
  Previous: Pointer;
  S: TShiftState;
  Scale: Single;
begin
  Form := TCompareForm(Pointer(GetProp(Wnd, WheelFormProp)));
  if Form = nil then
    Exit(DefWindowProc(Wnd, Msg, W, L));
  Previous := Form.FOriginalWndProc;
  try
    if Msg = WM_MOUSEWHEEL then
    begin
      if Form.AddressedWheel(SmallInt(LOWORD(NativeUInt(L))), SmallInt(HIWORD(NativeUInt(L))), SmallInt(HIWORD(W)), LOWORD(W)) then
        Exit(0);
    end
    else if (Msg = WM_LBUTTONUP) and Form.FReady then
    begin
      // The FMX form uses its cached MousePos for MouseClick, not the
      // coordinates supplied to MouseUp. An inactive/posted input can leave
      // this cache at the real desktop cursor. Replay only the addressed
      // release location through the normal FMX MouseMove before letting
      // Windows/FMX handle the real MouseUp and hit-test/click normally.
      Scale := Form.Handle.Scale;
      if Scale > 0 then
      begin
        S := [ssLeft];
        if W and MK_CONTROL <> 0 then
          Include(S, ssCtrl);
        if W and MK_SHIFT <> 0 then
          Include(S, ssShift);
        if W and MK_RBUTTON <> 0 then
          Include(S, ssRight);
        if W and MK_MBUTTON <> 0 then
          Include(S, ssMiddle);
        Form.MouseMove(S, SmallInt(LOWORD(NativeUInt(L))) / Scale, SmallInt(HIWORD(NativeUInt(L))) / Scale);
      end;
    end
    else if Msg = WM_NCDESTROY then
    begin
      SetWindowLongPtr(Wnd, GWLP_WNDPROC, LONG_PTR(Previous));
      RemoveProp(Wnd, WheelFormProp);
      Form.FWheelWnd := 0;
      Form.FOriginalWndProc := nil;
    end;
  except
    on E: Exception do
    begin
      Form.FrameworkError(Form, E);
      Exit(0)
    end;
  end;
  Result := CallWindowProc(TFNWndProc(Previous), Wnd, Msg, W, L);
end;

procedure TCompareForm.InstallPostedWheel;
var
  W: HWND;
  P: LONG_PTR;
begin
  if not FNative then
    raise EInvalidOpException.Create('Posted-wheel bridge applies only to native FMX');
  if FWheelWnd <> 0 then
    Exit;
  // A local, opt-in subclass of this form HWND. No global hook, thread
  // hook, external process or global cursor is touched.
  W := WindowHandleToPlatform(Handle).Wnd;
  if W = 0 then
    raise EInvalidOpException.Create('Missing FMX form HWND');
  if not SetProp(W, WheelFormProp, THandle(Pointer(Self))) then
    RaiseLastOSError;
  SetLastError(0);
  P := SetWindowLongPtr(W, GWLP_WNDPROC, LONG_PTR(@CompareWndProc));
  if P = 0 then
  begin
    RemoveProp(W, WheelFormProp);
    raise EInvalidOpException.Create('Cannot subclass the local FMX HWND')
  end;
  FOriginalWndProc := Pointer(P);
  FWheelWnd := W;
end;

function TCompareForm.AddressedWheel(ScreenX, ScreenY, Delta: Integer; Keys: Word): Boolean;
var
  P: TPoint;
  D: Integer;
  Local: TPointF;
  S: TShiftState;
begin
  Result := False;
  if (FWheelWnd = 0) or not FReady or not Assigned(DpiFunc) then
    Exit;
  P := Point(ScreenX, ScreenY);
  if not Winapi.Windows.ScreenToClient(FWheelWnd, P) then
    Exit;
  D := DpiFunc(FWheelWnd);
  if D <= 0 then
    Exit;
  Local := FScroll.AbsoluteToLocal(PointF(P.X * 96 / D, P.Y * 96 / D));
  if not FScroll.LocalRect.Contains(Local) then
    Exit;
  S := [];
  if (Keys and MK_CONTROL) <> 0 then
    Include(S, ssCtrl);
  if (Keys and MK_SHIFT) <> 0 then
    Include(S, ssShift);
  if (Keys and MK_LBUTTON) <> 0 then
    Include(S, ssLeft);
  if (Keys and MK_RBUTTON) <> 0 then
    Include(S, ssRight);
  if (Keys and MK_MBUTTON) <> 0 then
    Include(S, ssMiddle);
  // FMX's platform MouseWheel handler ordinarily throws away message lParam
  // and hit-tests the global cursor. On an inactive automation desktop this
  // would target the user's cursor, not the HWND/message point. Preserve the
  // actual FMX scroll implementation, clamp, invalidation and painting.
  TWheelScroll(FScroll).MouseWheel(S, Delta, Result);
end;

constructor TCompareForm.CreateFixture(ATrace: TCompareTrace; IsNative, UseTiles: Boolean; Interactive, StartLoad: Boolean);
var
  I: Integer;
  B: TButton;
  L: TLabel;
  R: TRectangle;
begin
  inherited CreateNew(nil);
  FTrace := ATrace;
  FNative := IsNative;
  FTilesMode := UseTiles;
  FLastY := -1;
  FPaintedSeq := -1;
  FInteractive := Interactive;
  FLoading := StartLoad;
  Name := 'BenchForm';
  if FNative then
    Caption := 'Rune Compare - FMX'
  else
    Caption := 'Rune Compare - Bridge';
  FBaseTitle := Caption;
  FBackendLabel := 'Starting';
  Position := TFormPosition.Designed;
  ClientWidth := CompareWidth;
  ClientHeight := CompareHeight;
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := $FF151A22;

  BeginUpdate;
  try
    B := TCompareButton.Create(Self);
    B.Name := 'BenchStep';
    B.StyleLookup := 'comparestepskin';
    B.Parent := Self;
    B.StyledSettings := [];
    B.TextSettings.Font.Family := 'Inter';
    B.TextSettings.Font.Size := 13;
    B.TextSettings.FontColor := $FFE9EFF8;
    B.Text := 'Step';
    B.SetBounds(20, 16, 112, 40);
    B.OnClick := Step;

    FMarker := TLabel.Create(Self);
    FMarker.Name := 'BenchSeq';
    FMarker.Parent := Self;
    ConfigureLabel(FMarker);
    FMarker.Text := '0';
    FMarker.SetBounds(150, 16, 220, 30);

    if FInteractive then
    begin
      FLoadButton := TCompareButton.Create(Self);
      FLoadButton.Name := 'BenchLoad';
      FLoadButton.StyleLookup := 'comparestepskin';
      FLoadButton.Parent := Self;
      FLoadButton.StyledSettings := [];
      FLoadButton.TextSettings.Font.Size := 13;
      FLoadButton.TextSettings.Font.Family := 'Inter';
      FLoadButton.TextSettings.FontColor := $FFE9EFF8;
      if FLoading then
        FLoadButton.Text := 'Stop load'
      else
        FLoadButton.Text := 'Start load';
      FLoadButton.SetBounds(384, 16, 150, 40);
      FLoadButton.OnClick := ToggleLoad;
      L := TLabel.Create(Self);
      L.Name := 'BenchInfo';
      L.Parent := Self;
      ConfigureLabel(L);
      L.Text := 'Cycle: 1 / 4 / 40 / 400 cells | FPS in title';
      L.SetBounds(552, 16, 380, 30);
    end;

    FScroll := TVertScrollBox.Create(Self);
    FScroll.Name := 'BenchScroll';
    FScroll.Parent := Self;
    FScroll.SetBounds(20, 80, 920, 480);
    FScroll.Anchors := [TAnchorKind.akLeft, TAnchorKind.akTop, TAnchorKind.akRight, TAnchorKind.akBottom];
    FScroll.AniCalculations.Animation := False;
    FScroll.BeginUpdate;
    try
      for I := 0 to CompareCells - 1 do
      begin
        FSuffix[I] := Format('%.4d', [I]);
        if FTilesMode then
        begin
          R := TRectangle.Create(Self);
          FTiles[I] := R;
          R.Name := TileId(I);
          R.Parent := FScroll;
          R.HitTest := False;
          R.Stroke.Kind := TBrushKind.None;
          R.XRadius := 0;
          R.YRadius := 0;
          R.Fill.Color := $FF294562;
          R.SetBounds(10 + 44 * (I mod CompareCols), 24 * (I div CompareCols), 44, 24);
          Continue;
        end;
        L := TLabel.Create(Self);
        FCells[I] := L;
        L.Name := 'BenchCell' + FSuffix[I];
        L.Parent := FScroll;
        ConfigureLabel(L);
        L.TextSettings.Font.Size := 11;
        L.Text := 'A' + FSuffix[I];
        L.SetBounds(10 + 44 * (I mod CompareCols), 24 * (I div CompareCols), 40, 20);
      end;
    finally
      FScroll.EndUpdate
    end;
  finally
    EndUpdate
  end;
  if FNative then
  begin
    OnPaint := CompletedPaint;
    FMarker.OnPaint := MarkerPaint;
    PreviousRemove := TCustomCanvasD2D.OnDeviceRemoved;
    TCustomCanvasD2D.OnDeviceRemoved := WitnessDeviceLoss;
    FDeviceHookInstalled := True;
    Application.OnException := FrameworkError;
  end;
  FReady := True;
  if FInteractive and FNative then
  begin
    if not QueryPerformanceFrequency(FFrequency) then
      RaiseLastOSError;
    FFrameTimes := TQueue<Int64>.Create;
    FLoadTimer := TTimer.Create(Self);
    FLoadTimer.Enabled := False;
    FLoadTimer.Interval := 7;
    FLoadTimer.OnTimer := LoadTick;
    FSampleTimer := TTimer.Create(Self);
    FSampleTimer.Enabled := False;
    FSampleTimer.Interval := 250;
    FSampleTimer.OnTimer := SampleTick;
    FLoadTimer.Enabled := FLoading;
    FSampleTimer.Enabled := True;
    SampleTick(nil);
  end;
end;

destructor TCompareForm.Destroy;
begin
  FReady := False;
  if Assigned(FLoadTimer) then
    FLoadTimer.Enabled := False;
  if Assigned(FSampleTimer) then
    FSampleTimer.Enabled := False;
  FreeAndNil(FFrameTimes);
  if FWheelWnd <> 0 then
  begin
    SetWindowLongPtr(FWheelWnd, GWLP_WNDPROC, LONG_PTR(FOriginalWndProc));
    RemoveProp(FWheelWnd, WheelFormProp);
    FWheelWnd := 0;
    FOriginalWndProc := nil;
  end;
  if FDeviceHookInstalled then
  begin
    TCustomCanvasD2D.OnDeviceRemoved := PreviousRemove;
    PreviousRemove := nil;
  end;
  if FNative then
    Application.OnException := nil;
  inherited;
end;

procedure TCompareForm.FrameworkError(Sender: TObject; E: Exception);
begin
  if FTrace <> nil then
    FTrace.Error(E.ClassName + ': ' + E.Message);
  FStepFailed := True;
  Application.Terminate;
end;

function TCompareForm.ControlId(Index: Integer): string;
begin
  if Index = -1 then
    Result := 'BenchSeq'
  else
    Result := FCells[Index].Name;
end;

function TCompareForm.TileShowsB(Index: Integer): Boolean;
begin
  Result := FFlips[Index]
end;

function TCompareForm.TileId(Index: Integer): string;
begin
  Result := 'BenchTile' + FSuffix[Index]
end;

procedure TCompareForm.Step(Sender: TObject);
const
  Counts: array [0 .. 3] of Integer = (1, 4, 40, 400);
var
  I, Phase, N, Calls, Next: Integer;
  S: string;
  A, Z: Int64;
begin
  if FStepFailed then
    Exit;
  try
    A := CompareClock;
    Next := FSeq + 1;
    Phase := (Next - 1) mod 4;
    N := Counts[Phase];
    Calls := 0;
    for I := 0 to N - 1 do
    begin
      FFlips[I] := not FFlips[I];
      if FTilesMode then
      begin
        if not Assigned(FTilePublisher) then
        begin
          if FFlips[I] then
            FTiles[I].Fill.Color := $FF39516C
          else
            FTiles[I].Fill.Color := $FF294562;
        end;
        Continue;
      end;
      if FFlips[I] then
        S := 'B' + FSuffix[I]
      else
        S := 'A' + FSuffix[I];
      if Assigned(FPublisher) then
      begin
        FPublisher(I, S);
        Inc(Calls)
      end
      else
        FCells[I].Text := S;
    end;
    if FTilesMode and Assigned(FTilePublisher) then
      Calls := FTilePublisher(N);
    S := IntToStr(Next);
    if Assigned(FPublisher) then
    begin
      FPublisher(-1, S);
      Inc(Calls)
    end
    else
      FMarker.Text := S;
    FSeq := Next;
    Z := CompareClock;
    FTrace.Op(FSeq, Phase, N, A, Z, Calls);
  except
    on E: Exception do
    begin
      FStepFailed := True;
      FTrace.Error(E.ClassName + ': ' + E.Message);
      raise
    end;
  end;
end;

procedure TCompareForm.ToggleLoad(Sender: TObject);
begin
  FLoading := not FLoading;
  if FLoading then
    FLoadButton.Text := 'Stop load'
  else
    FLoadButton.Text := 'Start load';
  if Assigned(FLoadTimer) then
    FLoadTimer.Enabled := FLoading;
  if FNative then
    SampleTick(nil);
end;

procedure TCompareForm.LoadTick(Sender: TObject);
begin
  if FReady and FLoading and Visible and (WindowState <> TWindowState.wsMinimized) then
    Step(nil);
end;

procedure TCompareForm.SampleTick(Sender: TObject);
var
  Now: Int64;
  Samples: TArray<Int64>;
  Gaps: TArray<Double>;
  I: Integer;
  P95, S, State: string;
begin
  if not FReady or not Assigned(FFrameTimes) then
    Exit;
  Now := CompareClock;
  while (FFrameTimes.Count > 0) and (FFrameTimes.Peek <= Now - FFrequency) do
    FFrameTimes.Dequeue;
  Samples := FFrameTimes.ToArray;
  SetLength(Gaps, Max(0, Length(Samples) - 1));
  for I := 0 to High(Gaps) do
    Gaps[I] := (Samples[I + 1] - Samples[I]) * 1000 / FFrequency;
  TArray.Sort<Double>(Gaps);
  if Length(Gaps) = 0 then
    P95 := '--'
  else
    P95 := FormatFloat('0.0', Gaps[Ceil(Length(Gaps) * 0.95) - 1], TFormatSettings.Invariant) + ' ms';
  if FLoading then
    State := 'LOAD'
  else
    State := 'IDLE';
  S := Format('%s | %s | %s | %d FPS painted | p95 gap %s', [FBaseTitle, FBackendLabel, State, FFrameTimes.Count, P95]);
  if FLastTitle <> S then
  begin
    FLastTitle := S;
    if Visible and (FmxHandleToHWND(Handle) <> 0) then
      SetWindowText(FmxHandleToHWND(Handle), PChar(S))
    else
      Caption := S;
  end;
end;

procedure TCompareForm.MarkerPaint(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
begin
  // TControl.PaintInternal calls DoPaint after PaintChildren. A dirty region
  // elsewhere must not acknowledge an applied-but-unpainted marker.
  FPaintedSeq := StrToInt(FMarker.Text);
end;

procedure TCompareForm.CompletedPaint(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
begin
  // Only called by inherited PaintRects after BeginScene succeeded.
  Inc(FProof);
end;

procedure TCompareForm.PaintRects(const UpdateRects: array of TRectF);
var
  Proof: Integer;
begin
  Proof := FProof;
  inherited;
  if FReady and FNative and (FProof <> Proof) then
    RecordPaint(CompareClock);
end;

function ActualCanvas(C: TCanvas): string;
var
  Dx: IDXGIDevice;
  Adapter: IDXGIAdapter;
  Desc: TDXGIAdapterDesc;
begin
  Result := C.ClassName;
  if C is TCustomCanvasD2D then
  begin
    if TCustomCanvasD2D.Direct3DHardware then
      Result := 'GPU hardware Direct2D ' + Result
    else
      Result := 'SoftwareGpu WARP Direct2D ' + Result;
    if Supports(TCustomCanvasD2D.SharedDevice, IDXGIDevice, Dx) and Succeeded(Dx.GetAdapter(Adapter)) and Succeeded(Adapter.GetDesc(Desc)) then
      Result := Result + ' ' + string(PWideChar(@Desc.Description[0]));
  end
  else if C.ClassName.ToLower.Contains('gdip') then
    Result := 'CPU GDI+ ' + Result
  else
    Result := 'unknown ' + Result;
end;

procedure TCompareForm.RecordPaint(Time: Int64);
var
  H: HWND;
  R: TRect;
  W, Ht, D: Integer;
  Y: Single;
  DX: ID3D10Device;
  Device: Pointer;
  Gen: Integer;
  Hardware: Boolean;
begin
  if Assigned(FFrameTimes) then
  begin
    while (FFrameTimes.Count > 0) and (FFrameTimes.Peek <= Time - FFrequency) do
      FFrameTimes.Dequeue;
    FFrameTimes.Enqueue(Time);
  end;
  H := WindowHandleToPlatform(Handle).Wnd;
  if not GetClientRect(H, R) then
    RaiseLastOSError;
  W := R.Right - R.Left;
  Ht := R.Bottom - R.Top;
  if Assigned(DpiFunc) then
    D := DpiFunc(H)
  else
    D := 0;
  Y := FScroll.ViewportPosition.Y;
  // Probe only COM identity and cached driver choice per frame. Query costly
  // DXGI adapter metadata only initially or on a real canvas/device change.
  // Never retain an old device across frames; a removal generation detects
  // a replacement even if the driver allocates it at the same address.
  Device := nil;
  Gen := 0;
  Hardware := False;
  if Canvas is TCustomCanvasD2D then
  begin
    DX := TCustomCanvasD2D.SharedDevice;
    Device := Pointer(DX);
    if not Assigned(DX) then
      raise EInvalidOpException.Create('A D2D frame has no device');
    Gen := TInterlocked.CompareExchange(DeviceGeneration, 0, 0);
    Hardware := TCustomCanvasD2D.Direct3DHardware;
  end;
  if (Canvas.ClassType <> FBackClass) or (Device <> FBackDevice) or (Gen <> FBackGeneration) or (Hardware <> FBackHardware) then
  begin
    // A hardware change, even to another instance of the same adapter, makes
    // the uninterrupted, single-backend measurement contract invalid.
    if FBackClass <> nil then
      FTrace.Error('FMX graphics device or canvas changed during this run');
    FBackClass := Canvas.ClassType;
    FBackDevice := Device;
    FBackGeneration := Gen;
    FBackHardware := Hardware;
    if Canvas is TCustomCanvasD2D then
    begin
      if Hardware then
        FBackendLabel := 'GPU D2D'
      else
        FBackendLabel := 'Software GPU WARP';
    end
    else if Canvas.ClassName.ToLower.Contains('gdip') then
      FBackendLabel := 'CPU GDI+'
    else
      FBackendLabel := Canvas.ClassName;
    FTrace.Backend(ActualCanvas(Canvas), Time)
  end;
  if (W <> FLastWidth) or (Ht <> FLastHeight) or (D <> FLastDpi) then
  begin
    FTrace.Geometry(Time, W, Ht, D);
    FLastWidth := W;
    FLastHeight := Ht;
    FLastDpi := D
  end;
  if Y <> FLastY then
  begin
    FTrace.Scroll(Time, Y);
    FLastY := Y
  end;
  if FPaintedSeq >= 0 then
    FTrace.Frame(FPaintedSeq, Time, W, Ht, D, Y);
end;

initialization

DpiFunc := TDpiFunc(GetProcAddress(GetModuleHandle('user32.dll'), 'GetDpiForWindow'));

end.
