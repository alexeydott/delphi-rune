// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAnimationFmxScene;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects, FMX.Graphics, FMX.Ani, FMX.StdCtrls, FMX.Layouts,
  Winapi.Windows, {$IFDEF RUNE_FMX_SKIA}Winapi.OpenGL, {$ENDIF}RuneAnimationFmxTrace;

type
  /// <summary>A scalable, independent N by N scene of retained FireMonkey rectangles. TFloatAnimation, not the HUD timer, changes position and opacity.</summary>
  TAnimationFmxForm = class(TForm)
  private type
    TPhase = record
      Time: Single;
      Inverse: Boolean end;
    private
      FTrace: TAnimTrace;
      FPrevError: FMX.Forms.TExceptionEvent;
      FErrorText: string;
      FErrorTick: Int64;
      FWnd: HWND;
      FSuspended: Boolean;
      FMovePhase, FFadePhase: TArray<TPhase>;

      FGrid, FTotal, FCount, FRun, FNextRun, FLeg, FProof: Integer;
      FCellScale: Single;
      FRatioNum, FRatioDen: Integer;
      FScene: TLayout;
      FGridLabel: TLabel;
      FConfigButtons: array [0 .. 4] of TButton;
      FFrameSeq: Int64;
      FReady, FInSubmit, FPending, FPendingButton, FLastInverse, FHook: Boolean;
      FRect: TArray<TRectangle>;
      FMove, FFade: TArray<TFloatAnimation>;
      FHud: TTimer;
      FTimes: TQueue<Int64>;
      FBackClass: TClass;
      FDevice: Pointer;
      FGeneration, FWidth, FHeight, FDpi: Integer;
      FHardware: Boolean;
      FBackend, FTitle: string;
{$IFDEF RUNE_FMX_SKIA}
      FSkiaContext: HGLRC;
      FSkiaKind, FSkiaApi, FSkiaAdapter: string;
{$ENDIF}
      function BaseX(Index: Integer): Single; inline;
      procedure ApplySize(const NewSize: TAnimationFmxSize);
      procedure RefreshConfiguration;
      procedure ChangeConfiguration(Sender: TObject);
      procedure SetWindowSuspended(Value: Boolean);
      procedure StartLoad(Sender: TObject);
      procedure StopLoad(Sender: TObject);
      procedure NativeTick(Sender: TObject);
      procedure ObserveScene(Sender: TObject; ACanvas: TCanvas; const Rect: TRectF);
      procedure UpdateHud(Sender: TObject);
      procedure ObserveFrame(Tick: Int64);
      procedure FrameworkError(Sender: TObject; E: Exception);
    protected
      procedure PaintRects(const UpdateRects: array of TRectF); override;
    public
      /// <summary>Build the complete grid from the trace manifest. Only the first Active rectangles receive two native tracks. Grid and density controls are locked during runs and for every recorded trace.</summary>
      constructor CreateStand(ATrace: TAnimTrace; AutoStart: Boolean);
      destructor Destroy; override;
      /// <summary>First exception raised asynchronously by FMX. Reported once after window teardown.</summary>
      property FirstError: string read FErrorText;
      /// <summary>QPC for the first framework exception; captured before the message loop terminates.</summary>
      property FirstErrorTick: Int64 read FErrorTick;
    end;

implementation

uses System.UITypes, System.SyncObjs, Winapi.DXGI, Winapi.D3D10, Winapi.CommCtrl, Winapi.Messages, FMX.Canvas.D2D, FMX.Platform.Win{$IFDEF RUNE_FMX_SKIA}, FMX.Skia.Canvas, FMX.Skia.Canvas.GL,
  System.Skia{$ENDIF};
{$IFDEF RUNE_FMX_SKIA}

const
  BaseTitle = 'Rune Animation - FMX Skia';
{$ELSE}

const
  BaseTitle = 'Rune Animation - FMX';
{$ENDIF}

type
  TWindowCanvasAccess = class(TCanvas);
  TDpiFunc = function(Wnd: HWND): UINT; stdcall;

var
  GetDpi: TDpiFunc;
  PrevRemove: TD2DDeviceRemoveEvent;
  DeviceGeneration: Integer;

  // The FMX app has no common-controls initialization; the lazy RTL wrapper
  // returns False until unrelated UI has initialized its private module handle.
function InstallVisibilityWatch(Wnd: HWND; Proc: TSubclassProc; Id: UINT_PTR; Ref: DWORD_PTR): BOOL; stdcall; external 'comctl32.dll' name 'SetWindowSubclass';
function RemoveVisibilityWatch(Wnd: HWND; Proc: TSubclassProc; Id: UINT_PTR): BOOL; stdcall; external 'comctl32.dll' name 'RemoveWindowSubclass';
function ForwardVisibilityMessage(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM): LRESULT; stdcall; external 'comctl32.dll' name 'DefSubclassProc';

function WatchVisibility(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Ref: DWORD_PTR): LRESULT; stdcall;
var
  F: TAnimationFmxForm;
begin
  F := TAnimationFmxForm(Ref);
  try
    case Msg of
      WM_SHOWWINDOW:
        F.SetWindowSuspended((W = 0) or IsIconic(Wnd));
      WM_SIZE:
        F.SetWindowSuspended((W = SIZE_MINIMIZED) or not IsWindowVisible(Wnd));
      WM_WINDOWPOSCHANGED:
        F.SetWindowSuspended(not IsWindowVisible(Wnd) or IsIconic(Wnd));
      WM_NCDESTROY:
        begin
          RemoveVisibilityWatch(Wnd, WatchVisibility, Id);
          F.FWnd := 0
        end;
    end;
  except
    on E: Exception do
      F.FrameworkError(F, E)
  end;
  Result := ForwardVisibilityMessage(Wnd, Msg, W, L);
end;

procedure TAnimationFmxForm.SetWindowSuspended(Value: Boolean);
var
  I: Integer;
  procedure Suspend(A: TFloatAnimation; var Phase: TPhase);
  begin
    Phase.Time := A.CurrentTime;
    Phase.Inverse := A.Inverse;
    // Pause=True still leaves this track in FMX's continuously running timer.
    A.StopAtCurrent;
  end;
  procedure Resume(A: TFloatAnimation; const Phase: TPhase);
  var
    Offset: Single;
  begin
    A.Inverse := Phase.Inverse;
    A.Start;
    if Phase.Inverse then
      Offset := A.Duration - Phase.Time
    else
      Offset := Phase.Time;
    // Restore the position within the same leg before the first visible paint.
    if Offset > 0 then
      A.ProcessTick(0, Offset);
  end;

begin
  if not FReady or (FSuspended = Value) then
    Exit;
  // Timestamp the actual HWND state edge before detaching or restarting tracks.
  FTrace.Add(arVisibility, AnimTick, Ord(not Value));
  FSuspended := Value;
  FHud.Enabled := not Value;
  FTimes.Clear;
  if FRun <> 0 then
  begin
    FInSubmit := True;
    try
      for I := 0 to FCount - 1 do
        if Value then
        begin
          Suspend(FMove[I], FMovePhase[I]);
          Suspend(FFade[I], FFadePhase[I])
        end
        else
        begin
          Resume(FMove[I], FMovePhase[I]);
          Resume(FFade[I], FFadePhase[I])
        end;
    finally
      FInSubmit := False
    end;
  end;
  if Value then
  begin
    FTitle := Format('%s | %s | %d' + #$00D7 + '%d | %d/%d | suspended | 0 FPS painted (1 s)', [BaseTitle, FBackend, FGrid, FGrid, FCount, FTotal]);
    if FWnd <> 0 then
      SetWindowTextW(FWnd, PWideChar(FTitle));
  end;
end;

procedure DeviceRemoved(Sender: TObject; const ARes: HResult);
begin
  TInterlocked.Increment(DeviceGeneration);
  if Assigned(PrevRemove) then
    PrevRemove(Sender, ARes)
end;

function TAnimationFmxForm.BaseX(Index: Integer): Single;
begin
  Result := 30 + 44 * FCellScale * (Index mod FGrid)
end;

function MakeAnimation(R: TRectangle; const Prop: string; FromValue, ToValue: Single): TFloatAnimation;
begin
  Result := TFloatAnimation.Create(R);
  Result.Parent := R;
  Result.PropertyName := Prop;
  Result.StartFromCurrent := False;
  Result.StartValue := FromValue;
  Result.StopValue := ToValue;
  Result.Interpolation := TInterpolationType.Linear;
  Result.Duration := 1.0;
  Result.Delay := 0;
  Result.Loop := True;
  Result.AutoReverse := True;
  Result.Inverse := False;
end;

procedure TAnimationFmxForm.ApplySize(const NewSize: TAnimationFmxSize);
var
  I, Previous: Integer;
  R: TRectangle;
begin
  if (FGrid = NewSize.Grid) and (FCount = NewSize.Active) then
    Exit;
  BeginUpdate;
  try
    if NewSize.Grid <> FGrid then
    begin
      // The FMX parent frees all rectangles and their child animations in reverse
      // order without a repeated sibling search. Arrays only borrow references.
      FScene.DeleteChildren;
      FRect := nil;
      FMove := nil;
      FFade := nil;
      FCount := 0;
      FGrid := NewSize.Grid;
      FTotal := NewSize.Total;
      FCellScale := 20.0 / FGrid;
      SetLength(FRect, FTotal);
      for I := 0 to High(FRect) do
      begin
        R := TRectangle.Create(nil);
        try
          R.Name := 'Tile' + IntToStr(I);
          R.Parent := FScene
        except
          R.Free;
          raise
        end;
        FRect[I] := R;
        R.HitTest := False;
        R.Stroke.Kind := TBrushKind.None;
        R.XRadius := 0;
        R.YRadius := 0;
        R.Fill.Color := $FF58B6C7;
        R.SetBounds(BaseX(I), 90 + 24 * FCellScale * (I div FGrid), 18 * FCellScale, 12 * FCellScale);
        R.Opacity := 1;
      end;
    end;
    Previous := FCount;
    for I := Previous - 1 downto NewSize.Active do
    begin
      FMove[I].Free;
      FFade[I].Free
    end;
    SetLength(FMove, NewSize.Active);
    SetLength(FFade, NewSize.Active);
    SetLength(FMovePhase, NewSize.Active);
    SetLength(FFadePhase, NewSize.Active);
    for I := Previous to NewSize.Active - 1 do
    begin
      FMove[I] := MakeAnimation(FRect[I], 'Position.X', BaseX(I), BaseX(I) + 20 * FCellScale);
      FFade[I] := MakeAnimation(FRect[I], 'Opacity', 1, 0.35);
    end;
    FCount := NewSize.Active;
    FMove[0].OnProcess := NativeTick;
  finally
    EndUpdate
  end;
  RefreshConfiguration;
end;

procedure TAnimationFmxForm.RefreshConfiguration;
var
  I: Integer;
  Available: Boolean;
begin
  Available := (FRun = 0) and not FTrace.Recording;
  FGridLabel.Text := Format('%d' + #$00D7 + '%d', [FGrid, FGrid]);
  for I := 0 to High(FConfigButtons) do
    FConfigButtons[I].Enabled := Available and ((I <> 0) or (FGrid > 20)) and ((I <> 1) or (FGrid < 160));
end;

procedure TAnimationFmxForm.ChangeConfiguration(Sender: TObject);
const
  Presets: array [0 .. 3] of Integer = (20, 40, 80, 160);
var
  ButtonId, I, NewGrid, NewActive: Integer;
  Total: Int64;
begin
  if not FReady or FSuspended or (FRun <> 0) or FTrace.Recording then
    Exit;
  ButtonId := Integer((Sender as TButton).Tag);
  NewGrid := FGrid;
  case ButtonId of
    - 1:
      for I := High(Presets) downto 0 do
        if Presets[I] < FGrid then
        begin
          NewGrid := Presets[I];
          Break
        end;
    -2:
      for I := 0 to High(Presets) do
        if Presets[I] > FGrid then
        begin
          NewGrid := Presets[I];
          Break
        end;
    1, 10, 100:
      begin
        FRatioNum := ButtonId;
        FRatioDen := 100
      end;
  else
    Exit
  end;
  Total := Int64(NewGrid) * NewGrid;
  // Retain original CLI/preset fraction; never compound rounding when switching grids.
  NewActive := Integer((Int64(FRatioNum) * Total + FRatioDen div 2) div FRatioDen);
  if NewActive < 1 then
    NewActive := 1;
  ApplySize(TAnimationFmxSize.Checked(NewGrid, NewActive, False));
  UpdateHud(nil);
end;

constructor TAnimationFmxForm.CreateStand(ATrace: TAnimTrace; AutoStart: Boolean);
var
  A, B: Int64;
  function Button(const Name, Title: string; X, W, Tag: Integer; Callback: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := Self;
    Result.Name := Name + 'Button';
    Result.Text := Title;
    Result.Tag := Tag;
    Result.SetBounds(X, 16, W, 40);
    Result.OnClick := Callback;
  end;

begin
  A := AnimTick;
  inherited CreateNew(nil);
  if ATrace = nil then
    raise EArgumentNilException.Create('ATrace');
  FTrace := ATrace;
  FRatioNum := ATrace.Size.Active;
  FRatioDen := ATrace.Size.Total;
  FPending := AutoStart;
  FTimes := TQueue<Int64>.Create;
  FBackend := 'waiting for first paint';
  Caption := BaseTitle;
  ClientWidth := 960;
  ClientHeight := 600;
  Position := TFormPosition.ScreenCenter;
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := $FF151A22;
  BeginUpdate;
  try
    FScene := TLayout.Create(Self);
    FScene.Parent := Self;
    FScene.Align := TAlignLayout.Client;
    FScene.HitTest := False;
    Button('Start', 'Start', 20, 112, 0, StartLoad);
    Button('Stop', 'Stop', 148, 112, 0, StopLoad);
    FConfigButtons[0] := Button('GridMinus', #$2212, 280, 40, -1, ChangeConfiguration);
    FGridLabel := TLabel.Create(Self);
    FGridLabel.Parent := Self;
    FGridLabel.Name := 'GridLabel';
    FGridLabel.SetBounds(326, 16, 108, 40);
    FGridLabel.TextSettings.HorzAlign := TTextAlign.Center;
    FGridLabel.StyledSettings := FGridLabel.StyledSettings - [TStyledSetting.FontColor];
    FGridLabel.TextSettings.FontColor := $FFF1F5F9;
    FConfigButtons[1] := Button('GridPlus', '+', 440, 40, -2, ChangeConfiguration);
    FConfigButtons[2] := Button('Active1', '1%', 500, 60, 1, ChangeConfiguration);
    FConfigButtons[3] := Button('Active10', '10%', 566, 60, 10, ChangeConfiguration);
    FConfigButtons[4] := Button('Active100', '100%', 632, 70, 100, ChangeConfiguration);
    ApplySize(ATrace.Size);
  finally
    EndUpdate
  end;
  B := AnimTick;
  FTrace.Add(arBuild, A, B, FTotal);
  OnPaint := ObserveScene;
  PrevRemove := TCustomCanvasD2D.OnDeviceRemoved;
  TCustomCanvasD2D.OnDeviceRemoved := DeviceRemoved;
  FHook := True;
  FPrevError := Application.OnException;
  Application.OnException := FrameworkError;
  FHud := TTimer.Create(Self);
  FHud.Enabled := False;
  FHud.Interval := 250;
  FHud.OnTimer := UpdateHud;
  HandleNeeded;
  FWnd := FmxHandleToHWND(Handle);
  if not InstallVisibilityWatch(FWnd, WatchVisibility, UINT_PTR(Self), DWORD_PTR(Self)) then
    raise EInvalidOpException.CreateFmt('Cannot observe animation window visibility (HWND %x)', [FWnd]);
  FSuspended := not IsWindowVisible(FWnd) or IsIconic(FWnd);
  FTrace.Add(arVisibility, AnimTick, Ord(not FSuspended));
  FReady := True;
  FHud.Enabled := not FSuspended;
end;

destructor TAnimationFmxForm.Destroy;
begin
  if FWnd <> 0 then
  begin
    RemoveVisibilityWatch(FWnd, WatchVisibility, UINT_PTR(Self));
    FWnd := 0
  end;
  FPending := False;
  if Assigned(FHud) then
    FHud.Enabled := False;
  try
    if FRun <> 0 then
      StopLoad(nil);
  finally
    FReady := False;
    if FHook then
    begin
      TCustomCanvasD2D.OnDeviceRemoved := PrevRemove;
      Application.OnException := FPrevError
    end;
    FTimes.Free;
    inherited;
  end;
end;

procedure TAnimationFmxForm.StartLoad(Sender: TObject);
var
  I: Integer;
  A, B: Int64;
  Origin: string;
begin
  if not FReady or (FRun <> 0) then
    Exit;
  if FSuspended then
  begin
    FPending := True;
    FPendingButton := FPendingButton or (Sender is TButton);
    Exit
  end;
  if (Sender is TButton) or FPendingButton then
    Origin := 'button'
  else
    Origin := 'auto';
  FPending := False;
  FPendingButton := False;
  Inc(FNextRun);
  FRun := FNextRun;
  FLeg := 0;
  FLastInverse := False;
  A := AnimTick;
  FTrace.Add(arStart, A, FRun, 0, 0, Origin);
  FInSubmit := True;
  try
    for I := 0 to FCount - 1 do
    begin
      FMove[I].Inverse := False;
      FFade[I].Inverse := False;
      FMove[I].Start;
      FFade[I].Start;
      if not(FMove[I].Running and FFade[I].Running) then
        raise EInvalidOpException.Create('FMX animation failed to start (animation service absent or disabled)');
    end;
  finally
    FInSubmit := False
  end;
  B := AnimTick;
  FTrace.Add(arSubmit, FRun, A, B, FCount);
  RefreshConfiguration;
end;

procedure TAnimationFmxForm.StopLoad(Sender: TObject);
var
  I, Old: Integer;
  A, B: Int64;
  Origin: string;
begin
  FPending := False;
  FPendingButton := False;
  if FRun = 0 then
    Exit;
  if Sender is TButton then
    Origin := 'button'
  else
    Origin := 'close';
  Old := FRun;
  A := AnimTick;
  FTrace.Add(arStop, A, Old, 0, 0, Origin);
  FRun := 0;
  for I := 0 to FCount - 1 do
  begin
    FMove[I].StopAtCurrent;
    FFade[I].StopAtCurrent;
    FRect[I].Position.X := BaseX(I);
    FRect[I].Opacity := 1;
  end;
  B := AnimTick;
  FTrace.Add(arStopSubmit, Old, A, B, FCount);
  RefreshConfiguration;
end;

procedure TAnimationFmxForm.NativeTick(Sender: TObject);
var
  Dir: string;
  X: Boolean;
begin
  if FInSubmit or (FRun = 0) then
    Exit;
  X := FMove[0].Inverse;
  if X <> FLastInverse then
  begin
    FLastInverse := X;
    Inc(FLeg);
    if X then
      Dir := 'reverse'
    else
      Dir := 'forward';
    FTrace.Add(arTurn, FRun, FLeg, AnimTick, 0, Dir);
  end;
end;

procedure TAnimationFmxForm.ObserveScene(Sender: TObject; ACanvas: TCanvas; const Rect: TRectF);
{$IFDEF RUNE_FMX_SKIA}
var
  Context: HGLRC;
  DC: HDC;
  PF: Integer;
  PFD: TPixelFormatDescriptor;
  Vendor, Adapter: PAnsiChar;
  V: string;
{$ENDIF}
begin
{$IFDEF RUNE_FMX_SKIA}
  if (ACanvas is TGrCanvas) and SameText(ACanvas.ClassName, 'TGlCanvas') then
  begin
    Context := wglGetCurrentContext;
    if (Context <> FSkiaContext) or (FSkiaKind = '') then
    begin
      FSkiaContext := Context;
      FSkiaKind := 'Unknown';
      FSkiaApi := 'Skia OpenGL';
      FSkiaAdapter := '';
      DC := wglGetCurrentDC;
      PF := GetPixelFormat(DC);
      if (Context <> 0) and (DC <> 0) and (PF > 0) then
      begin
        FillChar(PFD, SizeOf(PFD), 0);
        Vendor := PAnsiChar(glGetString(GL_VENDOR));
        Adapter := PAnsiChar(glGetString(GL_RENDERER));
        if DescribePixelFormat(DC, PF, SizeOf(PFD), PFD) and (Vendor <> nil) and (Adapter <> nil) then
        begin
          V := string(AnsiString(Vendor));
          FSkiaAdapter := string(AnsiString(Adapter));
          if ((PFD.dwFlags and PFD_GENERIC_FORMAT) = 0) and (V.StartsWith('NVIDIA', True) or V.StartsWith('Intel', True) or V.StartsWith('ATI', True) or V.StartsWith('AMD', True)) then
            FSkiaKind := 'HardwareGpu'
          else
            FSkiaKind := 'SoftwareGpu';
        end;
      end;
    end;
  end
  else
  begin
    FSkiaContext := 0;
    FSkiaAdapter := '';
    FSkiaApi := ACanvas.ClassName;
    FSkiaKind := 'Unknown';
    if (ACanvas is TSkCanvasBase) and SameText(ACanvas.ClassName, 'TSkRasterCanvas') then
    begin
      FSkiaApi := 'Skia Raster';
      FSkiaKind := 'SoftwareCpu';
    end;
  end;
{$ENDIF}
  Inc(FProof)
end;

procedure TAnimationFmxForm.PaintRects(const UpdateRects: array of TRectF);
var
  Old: Integer;
begin
  Old := FProof;
  inherited;
  // FMX calls form OnPaint only inside a successful BeginScene. Count once after
  // PaintRects/EndScene completes even if several damage rectangles were painted.
  if FReady and (FProof <> Old) and (Canvas <> nil) and (TWindowCanvasAccess(Canvas).Parent = Handle) then
    ObserveFrame(AnimTick);
end;

procedure TAnimationFmxForm.ObserveFrame(Tick: Int64);
var
  D: Pointer;
  HW: Boolean;
  Generation: Integer;
{$IFNDEF RUNE_FMX_SKIA}
  Dev: ID3D10Device;
  DX: IDXGIDevice;
  Ad: IDXGIAdapter;
  Desc: TDXGIAdapterDesc;
{$ENDIF}
  Kind, API, Adapter: string;
  RC: TRect;
  Wnd: HWND;
  Ppi: Integer;
begin
  if not FReady then
    Exit;
  Generation := 0;
{$IFDEF RUNE_FMX_SKIA}
  D := Pointer(FSkiaContext);
  HW := FSkiaKind = 'HardwareGpu';
{$ELSE}
  Dev := nil;
  D := nil;
  HW := False;
  if Canvas is TCustomCanvasD2D then
  begin
    Dev := TCustomCanvasD2D.SharedDevice;
    D := Pointer(Dev);
    Generation := TInterlocked.CompareExchange(DeviceGeneration, 0, 0);
    HW := TCustomCanvasD2D.Direct3DHardware;
  end;
{$ENDIF}
  if (FBackClass <> Canvas.ClassType) or (D <> FDevice) or (Generation <> FGeneration) or (HW <> FHardware) then
  begin
    if FBackClass <> nil then
      FTrace.Add(arError, Tick, 0, 0, 0, 'Canvas or Direct3D device changed; mixed-backend run');
    FBackClass := Canvas.ClassType;
    FDevice := D;
    FGeneration := Generation;
    FHardware := HW;
    Adapter := '';
    API := Canvas.ClassName;
    Kind := 'Unknown';
{$IFDEF RUNE_FMX_SKIA}
    Kind := FSkiaKind;
    API := FSkiaApi;
    Adapter := FSkiaAdapter;
{$ELSE}
    if Canvas is TCustomCanvasD2D then
    begin
      API := 'Direct2D';
      if Dev <> nil then
      begin
        if HW then
          Kind := 'HardwareGpu'
        else
          Kind := 'SoftwareGpu';
        if Supports(Dev, IDXGIDevice, DX) and Succeeded(DX.GetAdapter(Ad)) and Succeeded(Ad.GetDesc(Desc)) then
          Adapter := string(PWideChar(@Desc.Description[0]));
      end;
    end
    else if Canvas.ClassName.ToLower.Contains('gdip') then
    begin
      Kind := 'SoftwareCpu';
      API := 'GDI+'
    end;
{$ENDIF}
    FBackend := Kind + ' ' + API;
    if Adapter <> '' then
      FBackend := FBackend + ' ' + Adapter;
    FTrace.Add(arBackend, Tick, 0, 0, 0, Kind, API, Adapter);
  end;
  Wnd := FmxHandleToHWND(Handle);
  if not GetClientRect(Wnd, RC) then
    RaiseLastOSError;
  Ppi := 0;
  if Assigned(GetDpi) then
    Ppi := GetDpi(Wnd);
  if (FWidth <> RC.Width) or (FHeight <> RC.Height) or (FDpi <> Ppi) then
  begin
    FWidth := RC.Width;
    FHeight := RC.Height;
    FDpi := Ppi;
    FTrace.Add(arGeometry, Tick, FWidth, FHeight, FDpi);
  end;
  Inc(FFrameSeq);
  FTrace.Add(arFrame, Tick, FFrameSeq, FRun);
  while (FTimes.Count <> 0) and (FTimes.Peek <= Tick - FTrace.Frequency) do
    FTimes.Dequeue;
  FTimes.Enqueue(Tick);
end;

procedure TAnimationFmxForm.UpdateHud(Sender: TObject);
var
  T: Int64;
  S, State: string;
  H: HWND;
begin
  if not FReady or FSuspended then
    Exit;
  T := AnimTick;
  while (FTimes.Count <> 0) and (FTimes.Peek <= T - FTrace.Frequency) do
    FTimes.Dequeue;
  if FRun = 0 then
    State := 'idle'
  else
    State := 'running';
  S := Format('%s | %s | %d' + #$00D7 + '%d | %d/%d | %s | %d FPS painted (1 s)', [BaseTitle, FBackend, FGrid, FGrid, FCount, FTotal, State, FTimes.Count]);
  if (S <> FTitle) and Visible then
  begin
    H := FmxHandleToHWND(Handle);
    if H <> 0 then
    begin
      FTitle := S;
      SetWindowTextW(H, PWideChar(S))
    end
  end;
  if FPending and (FFrameSeq > 0) and Visible then
    StartLoad(nil);
end;

procedure TAnimationFmxForm.FrameworkError(Sender: TObject; E: Exception);
begin
  if FErrorText = '' then
  begin
    FErrorText := E.ClassName + ': ' + E.Message;
    QueryPerformanceCounter(FErrorTick); // Diagnostics must not raise from a WndProc.
  end;
  ExitCode := 1;
  Application.Terminate;
end;

initialization

GetDpi := TDpiFunc(GetProcAddress(GetModuleHandle('user32.dll'), 'GetDpiForWindow'));

end.
