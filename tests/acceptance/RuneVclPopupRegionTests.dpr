// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneVclPopupRegionTests;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  Winapi.Windows, Winapi.Messages, Winapi.Imm, System.Classes, System.SysUtils, System.Types,
  Vcl.Forms, Vcl.Controls, Vcl.Graphics, Vcl.ExtCtrls, Vcl.StdCtrls,
  RuneBridge, RuneEmbedded, RuneEmbeddedVcl, RuneRibbon, RuneHostController, RuneVclPopupRegion, RuneVclRibbonOverlay
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

type
  TProbeControl = class(TCustomControl)
  public
    Downs, Ups, Clicks: Integer;
    Ink: TColor;
    constructor Create(AOwner: TComponent); override;
    procedure RecreateForTest;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Click; override;
  end;

  TRegionFixture = class(TForm)
  private
    FBody, FBar: TPanel;
    FNative, FOverlay: TProbeControl;
    FEdit: TEdit;
    FRun, FExit: TButton;
    FResult: TLabel;
    FGuard: TRuneVclPopupRegion;
    FExtent: TRuneVclPopupExtent;
    FChecks, FDismiss: Integer;
    FFocusProof, FCaptureProof: Boolean;
    function Strip: TRect;
    function Menus: TArray<TRect>;
    procedure Check(Condition: Boolean; const Reason: string);
    procedure SetRegion(Open: Boolean);
    procedure ShowMasked;
    procedure VerifyActualRegion;
    function NativeAt(X, Y: Integer): HWND;
    function PointerMsg(X, Y: Integer; Target: HWND): TMsg;
    procedure RunChecks(Sender: TObject);
    procedure ExitClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

  TRuneActualFixture = class(TForm)
  private
    FBar, FBody, FSlot: TPanel;
    FNative: TProbeControl;
    FRun, FExit: TButton;
    FResult: TLabel;
    FController: TRuneHostController;
    FPresenter: TRuneVclRibbonOverlay;
    FSelfTestTimer: TTimer;
    FFallbackCalls: Integer;
    FBusyWitness, FDestructionRefused: Boolean;
    FChecks, FActions, FNativeDefaultHits: Integer;
    FLastAction: string;
    procedure Check(Condition: Boolean; const Reason: string);
    procedure FormShow(Sender: TObject);
    procedure SelfTestTimer(Sender: TObject);
    procedure ObserveFallback(Sender: TObject);
    procedure RunCallbackGuard;
    procedure RunLifecycleGuard;
    procedure NativeDefault(Sender: TObject);
    procedure RunChecks(Sender: TObject);
    procedure ExitClick(Sender: TObject);
    procedure Action(const Event: TRuneRibbonEvent);
    procedure Pump;
    function Snapshot: TRuneEmbedPopupSnapshotV1;
    function WaitPopup(Count: Integer): TRuneEmbedPopupSnapshotV1;
    procedure WaitReady;
    procedure WaitDisarmedDraw;
    procedure RuneClick(X, Y: Integer);
    procedure OpenRoot;
    procedure VerifyHit(const R: TRuneEmbedPopupRectV1);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Fixture: TRegionFixture;
  Actual: TRuneActualFixture;
  ActualTest, CallbackGuardTest: Boolean;
  LifecycleCase: string;
  SelfTest: Boolean;
  I: Integer;

constructor TProbeControl.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := ControlStyle + [csCaptureMouse, csClickEvents];
  TabStop := False;
end;

procedure TProbeControl.Paint;
begin
  Canvas.Brush.Color := Ink;
  Canvas.FillRect(ClientRect);
end;

procedure TProbeControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  Inc(Downs);
  inherited;
end;

procedure TProbeControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  Inc(Ups);
  inherited;
end;

procedure TProbeControl.Click;
begin
  Inc(Clicks);
  inherited;
end;

procedure TProbeControl.RecreateForTest;
begin
  RecreateWnd;
end;

constructor TRegionFixture.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Name := 'RegionFixture';
  Caption := 'Rune bounded popup region - synthetic fixture';
  Position := poScreenCenter;
  ClientWidth := 610;
  ClientHeight := 420;
  FBar := TPanel.Create(Self);
  FBar.Name := 'ResultBar';
  FBar.Parent := Self;
  FBar.Align := alBottom;
  FBar.Height := 100;
  FBar.Caption := '';
  FRun := TButton.Create(Self);
  FRun.Name := 'RunChecks';
  FRun.Parent := FBar;
  FRun.SetBounds(10, 6, 160, 30);
  FRun.Caption := 'Run native checks';
  FRun.OnClick := RunChecks;
  FExit := TButton.Create(Self);
  FExit.Name := 'ExitFixture';
  FExit.Parent := FBar;
  FExit.SetBounds(180, 6, 120, 30);
  FExit.Caption := 'Close';
  FExit.OnClick := ExitClick;
  FResult := TLabel.Create(Self);
  FResult.Name := 'Result';
  FResult.Parent := FBar;
  FResult.SetBounds(10, 46, 570, 40);
  FResult.AutoSize := False;
  FResult.WordWrap := True;
  FResult.Caption := 'Ready';
  FBody := TPanel.Create(Self);
  FBody.Name := 'NativeClient';
  FBody.Parent := Self;
  FBody.Align := alClient;
  FBody.BevelOuter := bvNone;
  FBody.Caption := '';
  FNative := TProbeControl.Create(Self);
  FNative.Name := 'NativeProbe';
  FNative.Parent := FBody;
  FNative.Align := alClient;
  FNative.Ink := clGreen;
  FEdit := TEdit.Create(Self);
  FEdit.Name := 'NativeEdit';
  FEdit.Parent := FBody;
  FEdit.SetBounds(300, 100, 180, 25);
  FEdit.Text := 'Native editor';
  FOverlay := TProbeControl.Create(Self);
  FOverlay.Name := 'EmbeddedProbe';
  FOverlay.Parent := FBody;
  FOverlay.Align := alNone;
  FOverlay.Ink := clBlue;
  FOverlay.Visible := False;
  FGuard := TRuneVclPopupRegion.Create(Self, FOverlay);
end;

destructor TRegionFixture.Destroy;
begin
  FreeAndNil(FGuard);
  inherited;
end;

function TRegionFixture.Strip: TRect;
begin
  Result := Rect(0, 0, FExtent.Width, 60);
end;

function TRegionFixture.Menus: TArray<TRect>;
begin
  SetLength(Result, 2);
  Result[0] := Rect(25, 65, 160, 180);
  Result[1] := Rect(165, 100, 260, 205);
end;

procedure TRegionFixture.Check(Condition: Boolean; const Reason: string);
begin
  if not Condition then raise Exception.Create(Reason);
  Inc(FChecks);
end;

procedure TRegionFixture.SetRegion(Open: Boolean);
begin
  Check(FGuard.ReadExtent(FExtent), 'Current physical extent unavailable');
  if Open then
    Check(FGuard.Apply(FExtent, Strip, Menus, True), 'Cannot apply popup region')
  else
    Check(FGuard.Apply(FExtent, Strip, [], False), 'Cannot apply strip');
end;

procedure TRegionFixture.ShowMasked;
begin
  FOverlay.Visible := False;
  FOverlay.Visible := True;
end;

procedure TRegionFixture.VerifyActualRegion;
var R: HRGN;
begin
  R := CreateRectRgn(0, 0, 0, 0);
  Check(R <> 0, 'Cannot inspect native HRGN');
  try
    Check(GetWindowRgn(FOverlay.Handle, R) <> ERROR, 'Missing native region');
    Check(PtInRegion(R, 5, 5), 'Strip was not included');
    Check(PtInRegion(R, 25, 65), 'Top-left menu pixel was not included');
    Check(PtInRegion(R, 159, 179), 'Last right/bottom menu pixel was not included');
    Check(not PtInRegion(R, 160, 179), 'Right-exclusive boundary leaks');
    Check(not PtInRegion(R, 159, 180), 'Bottom-exclusive boundary leaks');
    Check(PtInRegion(R, 165, 100), 'Nested rectangle absent');
    Check(not PtInRegion(R, 162, 120), 'Gap between menu rectangles is masked');
    Check(not PtInRegion(R, 310, 150), 'Native control area masked');
  finally
    DeleteObject(R);
  end;
end;

function TRegionFixture.NativeAt(X, Y: Integer): HWND;
var P: TPoint;
begin
  P := Point(X, Y);
  if not Winapi.Windows.ClientToScreen(FOverlay.Handle, P) then
    raise Exception.Create('Cannot transform fixture point');
  Result := WindowFromPoint(P);
end;

function TRegionFixture.PointerMsg(X, Y: Integer; Target: HWND): TMsg;
var P: TPoint;
begin
  Result := Default(TMsg);
  Result.hwnd := Target;
  Result.message := WM_LBUTTONDOWN;
  Result.wParam := MK_LBUTTON;
  P := Point(X, Y);
  if not Winapi.Windows.ClientToScreen(FOverlay.Handle, P) then
    raise Exception.Create('Cannot transform pointer point');
  Result.pt := P;
  if not Winapi.Windows.ScreenToClient(Target, P) then
    raise Exception.Create('Cannot transform target point');
  Result.lParam := LPARAM((Cardinal(P.X) and $FFFF) or ((Cardinal(P.Y) and $FFFF) shl 16));
end;

procedure TRegionFixture.RunChecks(Sender: TObject);
var
  M, Before: TMsg;
  Target, FocusBefore: HWND;
  E: TRuneVclPopupExtent;
  Bad: Boolean;
  Child, ParentPanel: TPanel;
  Temporary: TRuneVclPopupRegion;
  W, H: Integer;
begin
  FChecks := 0;
  FDismiss := 0;
  FFocusProof := False;
  FCaptureProof := False;
  FNative.Downs := 0; FNative.Ups := 0; FNative.Clicks := 0;
  FOverlay.Downs := 0; FOverlay.Ups := 0; FOverlay.Clicks := 0;
  try
    FGuard.Conceal;
    FOverlay.Visible := False;
    W := FBody.ClientWidth;
    H := FBody.ClientHeight;
    Check((W > 500) and (H > 230), 'Fixture client unexpectedly small');
    FOverlay.SetBounds(0, 0, W, H);
    FOverlay.HandleNeeded;
    SetRegion(True);
    ShowMasked;
    VerifyActualRegion;
    Check(NativeAt(30, 70) = FOverlay.Handle, 'Root menu not topmost at its real point');
    Check(NativeAt(170, 110) = FOverlay.Handle, 'Nested menu not topmost at its real point');
    Check(NativeAt(162, 120) = FNative.Handle, 'Menu gap does not hit native sibling');
    Check(NativeAt(310, 110) = FEdit.Handle, 'Native editor hit is intercepted');
    // Verify the real native target, not a click routed by a synthetic label.
    Target := NativeAt(310, 150);
    Check(Target = FNative.Handle, 'Outside native point not delivered to native sibling');
    M := PointerMsg(310, 150, Target);
    Before := M;
    if FGuard.ObserveOutsideDown(M) then
    begin
      Inc(FDismiss);
      SetRegion(False);
    end;
    Check(CompareMem(@Before, @M, SizeOf(M)), 'Outside observer altered the original message');
    Check(FDismiss = 1, 'Outside gesture was not dismissed exactly once');
    Check(not FGuard.ObserveOutsideDown(M), 'Dismiss was repeated');
    // Isolated inactive desktop: dispatch only to the HWND already hit-tested.
    // Unlike actual physical SendInput this never touches a user window.
    DispatchMessage(M);
    M.message := WM_LBUTTONUP;
    M.wParam := 0;
    DispatchMessage(M);
    Check((FNative.Downs = 1) and (FNative.Ups = 1) and (FNative.Clicks = 1),
      Format('Native counts mismatch: %d/%d/%d',[FNative.Downs,FNative.Ups,FNative.Clicks]));
    Check((FOverlay.Downs = 0) and (FOverlay.Ups = 0) and (FOverlay.Clicks = 0),
      'Native outside gesture was replayed into overlay');
    if GetCapture = FNative.Handle then ReleaseCapture;
    SetRegion(True);
    // Capture may not be obtainable on an inactive desktop; record proof only
    // when Windows actually grants this child capture.
    Winapi.Windows.SetCapture(FOverlay.Handle);
    if GetCapture = FOverlay.Handle then
    begin
      FCaptureProof := True;
      M := PointerMsg(310, 150, FNative.Handle);
      Check(not FGuard.ObserveOutsideDown(M), 'Rune-owned capture dismissed the menu');
      ReleaseCapture;
    end;
    if FEdit.CanFocus then
      FEdit.SetFocus;
    FocusBefore := GetFocus;
    SetRegion(True);
    Check(GetFocus = FocusBefore, 'Applying region stole keyboard focus');
    FFocusProof := FocusBefore = FEdit.Handle;
    // Native z-order changes must not grow the island's hit region.
    FNative.BringToFront;
    SetRegion(True);
    VerifyActualRegion;
    // An external mask change cannot authorize a cached unchanged region.
    FOverlay.Visible := False;
    Check(SetWindowRgn(FOverlay.Handle, 0, True) <> 0, 'Fixture could not remove hidden native mask');
    SetRegion(True);
    ShowMasked;
    VerifyActualRegion;
    // Recreated window never relies on previous HWND geometry proof.
    FGuard.Conceal;
    FOverlay.Visible := False;
    FOverlay.RecreateForTest;
    FOverlay.HandleNeeded; // VCL recreates a hidden HWND lazily
    Check(FGuard.ReadExtent(FExtent), 'Recreated window extent unavailable');
    SetRegion(True);
    ShowMasked;
    VerifyActualRegion;
    // Interleaving DPI/geometry invalidates an older extent and conceals.
    E := FExtent;
    Inc(E.Dpi);
    Check(not FGuard.Apply(E, Strip, Menus, True), 'Stale DPI extent accepted');
    Check(not IsWindowVisible(FOverlay.Handle) and not FGuard.Installed, 'Stale extent left overlay exposed');
    SetRegion(True); ShowMasked;
    E := FExtent;
    FOverlay.Width := E.Width - 1;
    Check(not FGuard.Apply(E, Strip, Menus, True), 'Stale width extent accepted');
    Check(not IsWindowVisible(FOverlay.Handle), 'Stale width left overlay exposed');
    FOverlay.Width := W;
    SetRegion(True); ShowMasked;
    Bad := False;
    try
      FGuard.Apply(FExtent, Strip, [Rect(0, 0, FExtent.Width+1, 20)], True);
    except
      on ERunePopupRegionError do Bad := True;
    end;
    Check(Bad and not IsWindowVisible(FOverlay.Handle), 'Invalid region did not fail concealed');
    SetRegion(True); ShowMasked; VerifyActualRegion;
    // Weak lifetime observation: removing the parent and child never leaves
    // an actionable stale window or dereferences a dead VCL control.
    ParentPanel := TPanel.Create(Self);
    ParentPanel.Parent := FBody;
    ParentPanel.Visible := False;
    Child := TPanel.Create(ParentPanel);
    Child.Parent := ParentPanel;
    Temporary := TRuneVclPopupRegion.Create(Self, Child);
    try
      ParentPanel.Free;
      Check(not Temporary.ReadExtent(E), 'Dead native parent/child accepted');
    finally
      Temporary.Free;
    end;
    FGuard.Conceal;
    Check(not IsWindowVisible(FOverlay.Handle), 'Conceal left child visible');
    FResult.Caption := Format('PASS checks=%d down/up/click=%d/%d/%d dismiss=%d focus=%s capture=%s DPI=%d',
      [FChecks,FNative.Downs,FNative.Ups,FNative.Clicks,FDismiss,
       BoolToStr(FFocusProof,True),BoolToStr(FCaptureProof,True),FExtent.Dpi]);
  except
    on E: Exception do
    begin
      FGuard.Conceal;
      FResult.Caption := 'FAIL ' + IntToStr(FChecks) + ': ' + E.Message;
    end;
  end;
end;

procedure TRegionFixture.ExitClick(Sender: TObject);
begin
  Close;
end;

const
  TestRibbonHeight = 132;
  TestRibbonXml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">'+
    '<ribbon><tabs><tab id="t" label="Tab"><group id="g" label="Tools">'+
    '<menu id="outer" label="Outer" size="large">'+
    '<button id="a" label="One" onAction="doOne"/><button id="b" label="Two"/>'+
    '<button id="c" label="Three"/><button id="d" label="Four"/>'+
    '<button id="e" label="Five"/><menu id="nested" label="Nested">'+
    '<button id="leaf" label="Leaf" onAction="doLeaf"/></menu></menu>'+
    '</group></tab></tabs></ribbon></customUI>';

constructor TRuneActualFixture.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Name := 'RuneActualFixture';
  Caption := 'Rune bounded popup region - actual Ribbon fixture';
  Position := poScreenCenter;
  ClientWidth := 760;
  ClientHeight := 610;
  FBar := TPanel.Create(Self);
  FBar.Parent := Self;
  FBar.Align := alBottom;
  FBar.Height := 84;
  FBar.Caption := '';
  FRun := TButton.Create(Self);
  FRun.Name := 'RunChecks';
  FRun.Parent := FBar;
  FRun.Caption := 'Run actual Rune checks';
  FRun.SetBounds(8, 8, 210, 32);
  FRun.OnClick := RunChecks;
  FExit := TButton.Create(Self);
  FExit.Name := 'ExitFixture';
  FExit.Parent := FBar;
  FExit.Caption := 'Close';
  FExit.SetBounds(230, 8, 90, 32);
  FExit.OnClick := ExitClick;
  FResult := TLabel.Create(Self);
  FResult.Name := 'Result';
  FResult.Parent := FBar;
  FResult.SetBounds(8, 48, 700, 28);
  FResult.Caption := 'Ready';
  FBody := TPanel.Create(Self);
  FBody.Parent := Self;
  FBody.Align := alClient;
  FBody.BevelOuter := bvNone;
  FBody.Caption := '';
  FSlot := TPanel.Create(Self);
  FSlot.Parent := FBody;
  FSlot.Align := alTop;
  FSlot.Caption := '';
  FSlot.Height := MulDiv(TestRibbonHeight, CurrentPPI, 96);
  FNative := TProbeControl.Create(Self);
  FNative.Name := 'NativeProbe';
  FNative.Parent := FBody;
  FNative.Align := alClient;
  FNative.Ink := clLime;
  FController := TRuneHostController.Create(Self);
  FController.LoadTree(RuneRibbonOverlayTree('Ribbon', TestRibbonHeight));
  FController.Ribbon('Ribbon').LoadXml(TestRibbonXml);
  FController.Ribbon('Ribbon').OnAction := Action;
  FPresenter := TRuneVclRibbonOverlay.Create(Self,FSlot,FController,TestRibbonHeight,False);
  OnShow := FormShow;
end;

destructor TRuneActualFixture.Destroy;
begin
  FreeAndNil(FPresenter);
  FreeAndNil(FController);
  inherited;
end;

procedure TRuneActualFixture.FormShow(Sender: TObject);
begin
  FPresenter.SyncLayout;
end;

procedure TRuneActualFixture.Check(Condition: Boolean; const Reason: string);
begin
  Inc(FChecks);
  if not Condition then raise Exception.Create(Reason);
end;

procedure TRuneActualFixture.Pump;
begin
  Application.ProcessMessages;
  Sleep(8);
  if FPresenter.Failed then raise Exception.Create(FPresenter.Failure);
end;

function TRuneActualFixture.Snapshot: TRuneEmbedPopupSnapshotV1;
begin
  Result := Default(TRuneEmbedPopupSnapshotV1);
  if FPresenter.Surface.Session <> nil then
    Result := FPresenter.Surface.Session.ReadPopupGeometry;
end;

procedure TRuneActualFixture.WaitReady;
var Stop: UInt64;
begin
  Stop := GetTickCount64 + 4000;
  repeat
    Pump;
    if FPresenter.Surface.Enabled and FPresenter.Surface.HasDrawnCurrentSurface then Exit;
  until GetTickCount64 >= Stop;
  raise Exception.Create('Current masked Rune draw did not become interactive');
end;

procedure TRuneActualFixture.WaitDisarmedDraw;
var Stop: UInt64;
begin
  Stop := GetTickCount64 + 4000;
  repeat
    Pump;
    if FPresenter.Surface.HasDrawnCurrentSurface and
      (FPresenter.Surface.Session <> nil) then
    begin
      Check(not FPresenter.Surface.Enabled,'Owner-disarmed current draw enabled native input');
      Exit;
    end;
  until GetTickCount64 >= Stop;
  raise Exception.Create('Owner-disarmed Rune did not draw its staging strip');
end;

function TRuneActualFixture.WaitPopup(Count: Integer): TRuneEmbedPopupSnapshotV1;
var Stop: UInt64;
begin
  Stop := GetTickCount64 + 2500;
  repeat
    Pump;
    Result := Snapshot;
    if (Count = 0) and (Result.Status = RUNE_EMBED_POPUP_CLOSED) then Exit;
    if (Count > 0) and (Result.Status = RUNE_EMBED_POPUP_PRESENTED) and
      (Result.RectCount = Cardinal(Count)) then Exit;
  until GetTickCount64 >= Stop;
  raise Exception.CreateFmt('Expected popup rectangle count %d, found status=%d rects=%d',
    [Count,Result.Status,Result.RectCount]);
end;

procedure TRuneActualFixture.RuneClick(X, Y: Integer);
var W: HWND; L: LPARAM;
begin
  W := FPresenter.Surface.Handle;
  L := MakeLParam(X,Y);
  SendMessage(W,WM_MOUSEMOVE,0,L);
  SendMessage(W,WM_LBUTTONDOWN,MK_LBUTTON,L);
  SendMessage(W,WM_LBUTTONUP,0,L);
end;

procedure TRuneActualFixture.OpenRoot;
var X,Y: Integer; S: TRuneEmbedPopupSnapshotV1; Stop: UInt64;
begin
  // A deliberately single-menu strip: use bounded physical pointer probes,
  // not raw DLL state injection or private test-ID navigation.
  for Y := 0 to 2 do
    for X := 0 to 3 do
    begin
      RuneClick(MulDiv(18+X*24,CurrentPPI,96),MulDiv(54+Y*24,CurrentPPI,96));
      Stop := GetTickCount64+180;
      repeat
        Pump;
        S := Snapshot;
        if S.Status = RUNE_EMBED_POPUP_PRESENTED then Exit;
      until GetTickCount64 >= Stop;
    end;
  raise Exception.Create('The actual menu trigger did not open a presented popup');
end;

procedure TRuneActualFixture.VerifyHit(const R: TRuneEmbedPopupRectV1);
var P: TPoint;
begin
  P := Point((R.Left+R.Right) div 2,(R.Top+R.Bottom) div 2);
  Winapi.Windows.ClientToScreen(FPresenter.Surface.Handle,P);
  Check(WindowFromPoint(P)=FPresenter.Surface.Handle,'Presented menu is not the actual native hit target');
end;

procedure TRuneActualFixture.Action(const Event: TRuneRibbonEvent);
begin
  Inc(FActions);
  FLastAction := Event.Id;
end;

procedure TRuneActualFixture.RunChecks(Sender: TObject);
var S,N,Applied: TRuneEmbedPopupSnapshotV1; R: TRuneEmbedPopupRectV1;
  P: TPoint; M: TMsg; B: UInt64; W: HWND; X,Y: Integer;
begin
  FRun.Enabled := False;
  try
    FPresenter.BeginLayoutChange;
    FPresenter.SyncLayout;
    Check(not FPresenter.Surface.Enabled,'Surface is interactive before a current layout draw');
    RuneClick(MulDiv(42,CurrentPPI,96),MulDiv(78,CurrentPPI,96));
    Check(FActions=0,'Disabled startup dispatched a command');
    Check(not FPresenter.InputAllowed,'Staging permission unexpectedly enabled');
    WaitDisarmedDraw;
    Check(not FPresenter.TryGetAppliedPopupWitness(Applied) and (Applied.Size=0),
      'Disarmed staging strip returned a presented popup witness');
    RuneClick(MulDiv(42,CurrentPPI,96),MulDiv(78,CurrentPPI,96));
    Pump;
    Check(Snapshot.Status=RUNE_EMBED_POPUP_CLOSED,'Disarmed drawn surface processed a click');
    Check(FActions=0,'Disarmed drawn surface dispatched an action');
    P := Point(FNative.ClientWidth-15,FNative.ClientHeight-15);
    Winapi.Windows.ClientToScreen(FNative.Handle,P);
    Check(WindowFromPoint(P)=FNative.Handle,'Disarmed staging strip intercepted outside native sibling');
    FPresenter.InputAllowed := True;
    Check(not FPresenter.Surface.Enabled,'Owner permission bypassed the current draw/region gate');
    WaitReady;
    Check(Snapshot.Status=RUNE_EMBED_POPUP_CLOSED,'Disabled startup created a popup');
    Check(not FPresenter.TryGetAppliedPopupWitness(Applied) and (Applied.Size=0),
      'Closed strip returned an applied popup witness');
    OpenRoot;
    S := WaitPopup(1);
    R := S.Rects[0];
    Check(R.Bottom>Cardinal(FSlot.Height),'Actual root menu does not extend over native sibling');
    VerifyHit(R);
    Check(FPresenter.TryGetAppliedPopupWitness(Applied) and
      (Applied.Session=S.Session) and (Applied.Generation=S.Generation) and
      (Applied.Viewport=S.Viewport) and (Applied.Popup=S.Popup) and
      (Applied.Frame<=S.Frame) and (Applied.RectCount=1),
      'Actual root region did not yield its exact applied popup witness');
    // The only submenu is the last row; point at the centre of its last
    // 26-DIP row, in the actual presented popup rectangle.
    X := (R.Left+R.Right) div 2;
    Y := Integer(R.Bottom)-MulDiv(15,CurrentPPI,96);
    RuneClick(X,Y);
    N := WaitPopup(2);
    Check(N.Popup=S.Popup,'Nested popup did not retain the same gesture token');
    Check(N.Frame>S.Frame,'Nested geometry is not a later actual draw');
    VerifyHit(N.Rects[1]);
    Check(FPresenter.TryGetAppliedPopupWitness(Applied) and
      (Applied.Popup=N.Popup) and (Applied.Viewport=N.Viewport) and
      (Applied.Frame>S.Frame) and (Applied.Frame<=N.Frame) and (Applied.RectCount=2),
      'Nested applied witness did not follow the actual nested region');
    R := N.Rects[1];
    RuneClick((R.Left+R.Right) div 2,(R.Top+R.Bottom) div 2);
    WaitPopup(0);
    Pump;
    Check((FActions=1) and (FLastAction='leaf'),'Nested command was not dispatched exactly once');
    Check(not FPresenter.TryGetAppliedPopupWitness(Applied) and (Applied.Size=0),
      'Closed leaf gesture retained a stale applied popup witness');
    OpenRoot;
    S := WaitPopup(1);
    P := Point(Integer((S.Rects[0].Left+S.Rects[0].Right) div 2),Integer(S.Rects[0].Bottom)-3);
    Winapi.Windows.ClientToScreen(FPresenter.Surface.Handle,P);
    Check(WindowFromPoint(P)=FPresenter.Surface.Handle,'Open menu did not own its native region');
    FPresenter.InputAllowed := False;
    Check(not FPresenter.Surface.Enabled,'Disarming open menu was not immediate');
    Check(not FPresenter.TryGetAppliedPopupWitness(Applied) and (Applied.Size=0),
      'Disarmed popup retained authority for an Opened acknowledgement');
    Check(WindowFromPoint(P)=FNative.Handle,'Disarmed open menu still intercepted native sibling');
    // Reallow immediately, before delivery of the deferred native cancel/frame.
    // Permission must not resurrect an old menu or let that surface receive input.
    FPresenter.InputAllowed := True;
    Check(not FPresenter.Surface.Enabled,'Immediate reallow bypassed latched dismissal');
    WaitReady;
    Check(Snapshot.Status=RUNE_EMBED_POPUP_CLOSED,'Immediate reallow resurrected disarmed popup');
    Check(FActions=1,'Disarming menu dispatched an unintended action');
    OpenRoot;
    S := WaitPopup(1);
    // Real hit testing, followed by the exact original native message; the
    // passive observer must not replay or consume that native click.
    W := FNative.Handle;
    P := Point(FNative.ClientWidth-15,FNative.ClientHeight-15);
    Winapi.Windows.ClientToScreen(W,P);
    Check(WindowFromPoint(P)=W,'Outside point did not hit the original native sibling');
    M := Default(TMsg);
    M.hwnd := W;
    M.message := WM_LBUTTONDOWN;
    M.pt := P;
    Winapi.Windows.ScreenToClient(W,P);
    M.lParam := MakeLParam(P.X,P.Y);
    FPresenter.ObserveMessage(M);
    SendMessage(W,WM_LBUTTONDOWN,MK_LBUTTON,M.lParam);
    SendMessage(W,WM_LBUTTONUP,0,M.lParam);
    FPresenter.ObserveMessage(M);
    WaitPopup(0);
    Check((FNative.Downs=1) and (FNative.Ups=1) and (FNative.Clicks=1),'Original native click was lost or replayed');
    Check(FActions=1,'Dismiss replayed a Rune action');
    B := FPresenter.Surface.DrawnFrames;
    FPresenter.InputAllowed := False;
    FPresenter.BeginLayoutChange;
    ClientWidth := ClientWidth+40;
    FPresenter.SyncLayout;
    Check(not FPresenter.Surface.Enabled,'Resized surface was interactive with a stale draw');
    RuneClick(MulDiv(42,CurrentPPI,96),MulDiv(78,CurrentPPI,96));
    WaitDisarmedDraw;
    Check(FPresenter.Surface.DrawnFrames>B,'Disarmed resize did not obtain a current draw');
    FPresenter.InputAllowed := True;
    Check(not FPresenter.Surface.Enabled,'Reallow after resize bypassed gate');
    WaitReady;
    Check(FPresenter.Surface.DrawnFrames>B,'Resize did not yield a new actual draw');
    Check(Snapshot.Status=RUNE_EMBED_POPUP_CLOSED,'Stale resized surface processed input');
    OpenRoot;
    S := WaitPopup(1);
    VerifyHit(S.Rects[0]);
    FPresenter.NotifyDeactivate;
    WaitPopup(0);
    Check(FActions=1,'Deactivation dispatched a command');
    FResult.Caption := Format('PASS actual checks=%d action=%s/%d native=%d/%d/%d DPI=%d',
      [FChecks,FLastAction,FActions,FNative.Downs,FNative.Ups,FNative.Clicks,CurrentPPI]);
  except
    on E: Exception do FResult.Caption := Format('FAIL actual %d: %s',[FChecks,E.Message]);
  end;
end;

procedure TRuneActualFixture.ObserveFallback(Sender: TObject);
begin
  Inc(FFallbackCalls);
  FBusyWitness := FPresenter.CallbackActive;
  if FBusyWitness then
    try
      FPresenter.BeforeDestruction;
    except
      on E: ERunePopupRegionError do FDestructionRefused := True;
    end;
end;

procedure TRuneActualFixture.RunCallbackGuard;
begin
  try
    WaitDisarmedDraw;
    Check(not FPresenter.CallbackActive,'Presenter stays busy outside native/frame callbacks');
    FPresenter.OnFallback := ObserveFallback;
    FPresenter.BeginLayoutChange;
    FSlot.Height := FSlot.Height + MulDiv(24,CurrentPPI,96);
    FPresenter.SyncLayout;
    Check(FPresenter.Failed,'Invalid owner slot did not enter explicit fallback');
    Check(FFallbackCalls=1,'Fallback did not notify exactly once');
    Check(FBusyWitness,'Overlay callback-active witness was false inside fallback');
    Check(FDestructionRefused,'Busy BeforeDestruction did not refuse synchronous disposal');
    Check(not FPresenter.CallbackActive,'Presenter busy flag did not retire after callback');
    FResult.Caption := Format('PASS callback guard checks=%d fallback=%d blocked=%s',
      [FChecks,FFallbackCalls,BoolToStr(FDestructionRefused,True)]);
  except
    on E: Exception do FResult.Caption := Format('FAIL callback guard %d: %s',[FChecks,E.Message]);
  end;
end;

procedure TRuneActualFixture.NativeDefault(Sender: TObject);
begin
  Inc(FNativeDefaultHits);
end;

procedure TRuneActualFixture.RunLifecycleGuard;
var
  Child: TRuneVclHost;
  Resource: TComponent;
  W: HWND;
  I, X, Y: Integer;
  Msg: TMsg;
  S: TRuneEmbedPopupSnapshotV1;
  L: LPARAM;
begin
  try
    WaitDisarmedDraw;
    FPresenter.InputAllowed := True;
    WaitReady;
    OpenRoot;
    S := WaitPopup(1);
    Check(S.Popup <> 0,'Missing real popup witness before retirement');
    X := (S.Rects[0].Left + S.Rects[0].Right) div 2;
    Y := Integer(S.Rects[0].Top) + MulDiv(15,CurrentPPI,96);
    L := MakeLParam(X,Y);
    // A retired dialog key must not become the original form's default
    // action. This harmless counter is the exact native default witness.
    FRun.Default := True;
    FRun.OnClick := NativeDefault;
    Check(FActions=0,'Unexpected action before endpoint removal');
    FPresenter.OnFallback := ObserveFallback;
    Child := FPresenter.Surface;
    W := Child.Handle;
    if LifecycleCase = 'surface' then
      Child.Free
    else if LifecycleCase = 'parent' then
    begin
      FreeAndNil(FBody);
      FSlot := nil;
      FNative := nil;
    end
    else if LifecycleCase = 'slot' then
      FreeAndNil(FSlot)
    else if (LifecycleCase = 'region') or (LifecycleCase = 'binding') or (LifecycleCase = 'observer') then
    begin
      Resource := nil;
      if (LifecycleCase = 'region') or (LifecycleCase = 'observer') then
      begin
        for I := 0 to FPresenter.ComponentCount-1 do
          if ((LifecycleCase = 'region') and (FPresenter.Components[I] is TRuneVclPopupRegion)) or
             ((LifecycleCase = 'observer') and (FPresenter.Components[I].ClassName = 'TBindingRetirementObserver')) then
            Resource := FPresenter.Components[I];
      end
      else
      begin
        for I := 0 to Child.ComponentCount-1 do
          if Child.Components[I].ClassName = 'TRuneVclBinding' then Resource := Child.Components[I];
      end;
      Check(Resource <> nil,'Missing live owned resource to retire');
      Resource.Free;
    end
    else if LifecycleCase = 'controller' then
      FreeAndNil(FController)
    else raise Exception.Create('Unknown lifecycle case');

    Check(FPresenter.Failed,'Resource retirement did not enter terminal fallback');
    Check(not FPresenter.InputAllowed,'Resource retirement left input permitted');
    Check(FFallbackCalls=0,'Component removal invoked owner fallback inside destruction');
    if (LifecycleCase = 'surface') or (LifecycleCase = 'parent') then
    begin
      Check(FPresenter.Surface=nil,'Destroyed surface reference was retained');
      Check(not IsWindow(W),'Retired native surface HWND survived destruction');
    end
    else
    begin
      Check(FPresenter.Surface=Child,'Unrelated still-live child was lost');
      Check(SendMessage(W,WM_NCHITTEST,0,0)=HTTRANSPARENT,'Retired mask still claimed native sibling hits');
      if (LifecycleCase = 'slot') or (LifecycleCase = 'observer') then
        Check(IsWindowVisible(W) and IsWindowEnabled(W) and (Child.Session<>nil),
          'Retirement test did not preserve the still-enabled native subclass before deferred concealment');
      // Deliver genuine synchronous messages to the already-targeted HWND
      // BEFORE processing any posted conceal. The native subclass runs
      // ahead of the VCL WndProc, so a WndProc-only deny would not suffice.
      SendMessage(W,WM_MOUSEMOVE,0,L);
      SendMessage(W,WM_LBUTTONDOWN,MK_LBUTTON,L);
      SendMessage(W,WM_LBUTTONUP,0,L);
      SendMessage(W,WM_KEYDOWN,VK_HOME,0);
      SendMessage(W,WM_KEYUP,VK_HOME,0);
      SendMessage(W,WM_KEYDOWN,VK_RETURN,0);
      SendMessage(W,WM_KEYUP,VK_RETURN,0);
      Check(SendMessage(W,CN_KEYDOWN,VK_RETURN,0)=1,'Stale dialog key was not consumed before native form default');
      SendMessage(W,WM_CHAR,Ord('A'),0);
      Check(SendMessage(W,WM_UNICHAR,$FFFF,0)=0,'Retired native adapter still accepted Unicode input');
      SendMessage(W,WM_IME_STARTCOMPOSITION,0,0);
      SendMessage(W,WM_IME_COMPOSITION,0,GCS_RESULTSTR or GCS_COMPSTR);
      SendMessage(W,WM_IME_ENDCOMPOSITION,0,0);
      Check((FActions=0) and (FNativeDefaultHits=0),'Synchronous stale mouse/keyboard/IME reached an owner action');
      Check(GetCapture<>W,'Retired input reacquired native capture');
      // This test intentionally entered terminal Failed; the regular Pump
      // helper is a healthy-surface oracle and would reject that expected state.
      // Exercise real owner messages and assert actual HWND visibility instead.
      for I := 1 to 20 do
      begin
        Application.ProcessMessages;
        if not IsWindowVisible(W) then Break;
        Sleep(8);
      end;
      Check(not IsWindowVisible(W),'Retired surviving child was not concealed');
      Check((FActions=0) and (FNativeDefaultHits=0),'Deferred retirement replayed an input action');
    end;
    FPresenter.InputAllowed := True;
    FPresenter.BeginLayoutChange;
    FPresenter.SyncLayout;
    FPresenter.NotifyDeactivate;
    Msg := Default(TMsg);
    FPresenter.ObserveMessage(Msg);
    Check(FPresenter.Failed and not FPresenter.InputAllowed,'Terminal presenter reopened');
    Check(not FPresenter.CallbackActive,'Retirement left a busy callback scope');
    FreeAndNil(FPresenter);
    Check(not IsWindow(W),'Presenter disposal did not close the actual HWND');
    Check(FFallbackCalls=0,'Ordinary final disposal invoked fallback callback');
    FResult.Caption := Format('PASS lifecycle %s checks=%d',[LifecycleCase,FChecks]);
  except
    on E: Exception do FResult.Caption := Format('FAIL lifecycle %s %d: %s',[LifecycleCase,FChecks,E.Message]);
  end;
end;

procedure TRuneActualFixture.SelfTestTimer(Sender: TObject);
begin
  FSelfTestTimer.Enabled := False;
  if LifecycleCase<>'' then RunLifecycleGuard
  else if CallbackGuardTest then RunCallbackGuard else RunChecks(nil);
  Writeln(FResult.Caption);
  if Pos('PASS', FResult.Caption) <> 1 then ExitCode := 1;
  Close;
end;

procedure TRuneActualFixture.ExitClick(Sender: TObject);
begin
  Close;
end;

begin
  SelfTest := False;
  ActualTest := False;
  CallbackGuardTest := False;
  LifecycleCase := '';
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--self-test') then
      SelfTest := True
    else if SameText(ParamStr(I), '--actual-rune') then
      ActualTest := True
    else if SameText(ParamStr(I), '--callback-guard') then
      begin ActualTest := True; SelfTest := True; CallbackGuardTest := True end
    else if SameText(Copy(ParamStr(I),1,12), '--lifecycle=') then
      begin ActualTest := True; SelfTest := True; LifecycleCase := Copy(ParamStr(I),13,MaxInt) end;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  if ActualTest then Application.CreateForm(TRuneActualFixture, Actual)
  else Application.CreateForm(TRegionFixture, Fixture);
  if SelfTest then
  begin
    if ActualTest then
    begin
      try
        // Exercise ordinary Application.Run/OnShow and a genuine owner-loop
        // timer so a startup paint/message-loop hang cannot pass self-test.
        Actual.FSelfTestTimer := TTimer.Create(Actual);
        Actual.FSelfTestTimer.Enabled := False;
        Actual.FSelfTestTimer.Interval := 250;
        Actual.FSelfTestTimer.OnTimer := Actual.SelfTestTimer;
        Actual.FSelfTestTimer.Enabled := True;
        Application.Run;
      finally
        Actual.Free;
      end;
    end
    else try
      Fixture.Show;
      Fixture.Update;
      Application.ProcessMessages;
      Fixture.RunChecks(nil);
      Writeln(Fixture.FResult.Caption);
      if Pos('PASS', Fixture.FResult.Caption) <> 1 then
        ExitCode := 1;
    finally
      Fixture.Free;
    end;
  end
  else
  begin
{$IFDEF AUTOPILOT}
  Autopilot.Bridge.Vcl.StartBridge;
  try
{$ENDIF}
    Application.Run;
{$IFDEF AUTOPILOT}
  finally
    Autopilot.Bridge.Vcl.StopBridge;
  end;
{$ENDIF}
  end;
end.
