// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbeddedVcl;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  Winapi.Windows, Winapi.Messages, System.Classes, Vcl.Controls,
  RuneBridge, RuneEmbedded, RuneEmbeddedWin, RuneOwnerEditors;

type
  /// <summary>A VCL child window in which Rune renders part of a native form.</summary>
  /// <remarks>The form and its message loop belong to VCL. Only this rectangular window
  /// belongs to the Rune renderer; sibling edits, menus and other controls remain VCL.
  /// Call all methods on the owning GUI thread. The application retains ownership of
  /// the Rune host and must close this control's session before destroying the host.
  /// Do not free it from inside a Rune callback; post a form-level close instead.</remarks>
  TRuneVclHost = class(TCustomControl)
  private
    FHost: PRuneHost;
    FAttachmentSerial, FDetachedDraws: UInt64;
    FWin: TRuneEmbeddedWin;
    FInputRetired,FStrictOwnerCellInput: Boolean;
    FOnCloseRequested, FOnFrameReady: TNotifyEvent;
    FOnError: TRuneEmbeddedWinError;
    function GetSession: TRuneEmbeddedSession;
    procedure SetStrictOwnerCellInput(Value:Boolean);
    function GetDrawnFrames: UInt64;
    function GetHasDrawnCurrentSurface: Boolean;
    function GetCallbackActive: Boolean;
    function GetFrameCalls: UInt64;
    function GetTimerArmed: Boolean;
    procedure HandleClose(Sender: TObject);
    procedure HandleFrameReady(Sender: TObject);
    procedure SetOnFrameReady(Value: TNotifyEvent);
    procedure HandleError(Sender: TObject; const AMessage: string);
    procedure CNKeyDown(var M: TWMKeyDown); message CN_KEYDOWN;
  protected
    /// <summary>Enable actual closed-popup draw observations for this specialized presenter.</summary>
    procedure WatchClosedPopupDraws(Value: Boolean);
    /// <summary>Compare live closed geometry to the original adapter's latest drawn popup state.</summary>
    function MatchesClosedPopupDraw(const Live: TRuneEmbedPopupSnapshotV1): Boolean;
    /// <summary>Field-only terminal input fence for specialized native presenters during component retirement.</summary>
    /// <remarks>Not a temporary enabled state. A retired control cannot attach again. Owner GUI thread only.</remarks>
    procedure RetireNativeInput;
    /// <summary>Opt-in physically paired Win32 printable keys for specialized Ribbon hosts.</summary>
    function LocalizesPlainTextKeys:Boolean; virtual;
    /// <summary>Transport one actual native mask acknowledgement from a specialized presenter.</summary>
    function AcknowledgeNativeRibbonMask(const Mask: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Queue an external applied-mask revocation without native reentry.</summary>
    procedure QueueNativeRibbonMaskRevoke(const Mask: TRuneAppliedRibbonMask);
    /// <summary>Pure owner-native local input epoch, including in-stack focus/capture invalidation.</summary>
    function NativeRibbonInputEpoch: UInt64;
    /// <summary>Create the ordinary adapter; specialized presenters may supply their own exact post-only native adapter.</summary>
    function CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;virtual;
    /// <summary>Internal opt-in owner cleanup request at exact native callback unwind.</summary>
    procedure RequestNativeSourceSettled;
    function CaptureNativeEditorSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
    function NativeEditorSourceCurrent(const W:TRuneOwnerEditorNativeWitness):Boolean;
    /// <summary>Internal specialized presenter native mask reader; ordinary rectangular hosts have no mask.</summary>
    function ReadNativeModalMask(const Expected:TRuneAppliedRibbonMask;Full:Boolean;
      out Actual:TRuneAppliedRibbonMask):Boolean;virtual;
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
  public
    /// <summary>Create an unbound tab-stop control. Assign Parent and a nonzero size before attaching.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Close the embedded session; never destroys the borrowed Rune host.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Attach a borrowed host to this child window; repeated attachment to the same host is a no-op.</summary>
    /// <remarks>Changing hosts requires Close first. Binding errors are synchronous
    /// and leave the control unbound. The first visible nonzero surface opens lazily; rendering errors go to OnSurfaceError. There is no silent fallback to a top-level Rune window.</remarks>
    procedure AttachHost(AHost: PRuneHost);
    /// <summary>Terminate the embedded session. If the backend reports busy, retry later outside the callback.</summary>
    procedure Close; virtual;
    /// <summary>Toolkit-neutral spelling of Close: detach the borrowed host and terminate its session.</summary>
    procedure DetachHost;
    /// <summary>Recreate the VCL HWND while preserving the attached Rune runtime and its document.</summary>
    procedure RecreateSurface;
    /// <summary>Request a coalesced frame after an external state change. No polling timer is needed.</summary>
    procedure RequestFrame;
    /// <summary>The borrowed host; nil until attached or after successful Close.</summary>
    property Host: PRuneHost read FHost;
    /// <summary>Monotonic identity of the last successful host attachment; native HWND recreation retains it.</summary>
    property AttachmentSerial: UInt64 read FAttachmentSerial;
    /// <summary>Borrowed session for diagnostics; nil before native binding. Do not mutate, close, free or rebind it directly.</summary>
    property Session: TRuneEmbeddedSession read GetSession;
    /// <summary>Number of explicit frame calls made by this UI scheduler, not presented or scanned frames.</summary>
    property FrameCalls: UInt64 read GetFrameCalls;
    /// <summary>Lifetime count of explicit Frame calls that actually drew; never a monitor FPS counter.</summary>
    /// <remarks>Read on the UI thread. Retained across native window recreation, detach and reattach.
    /// Compare against a baseline from before (re)binding to detect a draw on the new attachment.</remarks>
    property DrawnFrames: UInt64 read GetDrawnFrames;
    /// <summary>True only after an explicit successful draw for the currently bound, visible native surface at its current physical size and DPI.</summary>
    /// <remarks>Read on the UI thread; this is not a monitor visibility test. Unlike DrawnFrames, readiness is lost on detach,
    /// surface recreation, geometry changes or a rendering fault until the current surface has actually drawn.</remarks>
    property HasDrawnCurrentSurface: Boolean read GetHasDrawnCurrentSurface;
    /// <summary>True while the native embedded adapter is in a call or frame observer.</summary>
    /// <remarks>Owner-thread lifecycle code must defer close and destruction until it returns.</remarks>
    property CallbackActive: Boolean read GetCallbackActive;
    /// <summary>Whether the adapter currently has a one-shot Rune animation deadline.</summary>
    property TimerArmed: Boolean read GetTimerArmed;
  published
    /// <summary>Align the native window within its VCL parent; Rune receives the resulting client size.</summary>
    property Align;
    /// <summary>Pin edges of this VCL child to the chosen edges of its parent during resizing.</summary>
    property Anchors;
    /// <summary>Set limits on the size that the parent VCL layout can assign to this control.</summary>
    property Constraints;
    /// <summary>Allow input in the Rune island only when this control and its ancestors are enabled.</summary>
    property Enabled;
    /// <summary>Set the island's place among its native siblings in the VCL dialog traversal order.</summary>
    property TabOrder;
    /// <summary>Participate in VCL dialog traversal by default; unhandled Tab returns to native sibling controls.</summary>
    property TabStop default True;
    /// <summary>Show or hide the island; rendering is suspended while its native window is not visible.</summary>
    property Visible;
    /// <summary>Rune requested that its owner close the document. Defer actual destruction.</summary>
    property OnCloseRequested: TNotifyEvent read FOnCloseRequested write FOnCloseRequested;
    /// <summary>Opt-in posted notification for an embedded popup presentation owner.</summary>
    /// <remarks>After the native frame call and scheduler have returned; may read
    /// Session.ReadPopupGeometry and update its HWND mask. Never close/rebind the
    /// surface or pump messages in this callback. Nil is the no-overhead default.</remarks>
    property OnFrameReady: TNotifyEvent read FOnFrameReady write SetOnFrameReady;
    /// <summary>Explicit strict native owner-cell input policy; set before AttachHost.</summary>
    property StrictOwnerCellInput:Boolean read FStrictOwnerCellInput write SetStrictOwnerCellInput;
    /// <summary>Exact original strict owner-cell raw Up callback negative witness (not a claim).</summary>
    function CaptureNativeHeaderFilter(out W:TRuneHeaderFilterNativeWitness):Boolean;
    /// <summary>Check exact post-outer native pair and current, visible Drawn surface.</summary>
    function NativeHeaderFilterCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
    /// <summary>Reports an asynchronous surface/input failure on the GUI thread, outside the C callback.</summary>
    property OnSurfaceError: TRuneEmbeddedWinError read FOnError write FOnError;
  end;

implementation

uses System.SysUtils, Vcl.Forms, RuneErrors;

constructor TRuneVclHost.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := (ControlStyle + [csOpaque]) - [csAcceptsControls];
  TabStop := True;
  ParentDoubleBuffered := False;
  DoubleBuffered := False;
end;

function TRuneVclHost.CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;
begin Result:=TRuneEmbeddedWin.Create(AHost) end;

procedure TRuneVclHost.WatchClosedPopupDraws(Value: Boolean);
begin
  if FWin <> nil then FWin.WatchClosedPopupDraws(Value);
end;

function TRuneVclHost.MatchesClosedPopupDraw(const Live: TRuneEmbedPopupSnapshotV1): Boolean;
begin
  Result := (FWin <> nil) and FWin.MatchesClosedPopupDraw(Live);
end;

procedure TRuneVclHost.RequestNativeSourceSettled;
begin if FWin<>nil then FWin.RequestSourceNativeSettled end;

function TRuneVclHost.CaptureNativeEditorSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
begin W:=Default(TRuneOwnerEditorNativeWitness);if FWin=nil then Exit(False);Result:=FWin.CaptureEditorSource(W)end;
function TRuneVclHost.NativeEditorSourceCurrent(const W:TRuneOwnerEditorNativeWitness):Boolean;
begin if FWin=nil then Exit(False);Result:=FWin.EditorSourceCurrent(W)end;

procedure TRuneVclHost.CreateParams(var Params: TCreateParams);
begin
  inherited;
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.hbrBackground := 0;
end;

procedure TRuneVclHost.CreateWnd;
begin
  inherited;
  if FWin <> nil then
    FWin.Bind(Handle);
end;

procedure TRuneVclHost.DestroyWnd;
begin
  if (FWin <> nil) and (FWin.Child <> 0) then
    FWin.Unbind;
  inherited;
end;

procedure TRuneVclHost.AttachHost(AHost: PRuneHost);
var
  W: HWND;
  Candidate: TRuneEmbeddedWin;
begin
  if AHost = nil then
    raise EArgumentNilException.Create('Rune host');
  if FInputRetired then
    raise ERuneError.Create('A retired native surface cannot attach another host');
  if FHost = AHost then
    Exit;
  if FWin <> nil then
    raise ERuneError.Create('Close the current embedded session before replacing its host');
  if (Parent = nil) and (ParentWindow = 0) then
    raise ERuneError.Create('Set a parent before attaching the Rune host');
  if FAttachmentSerial = High(UInt64) then
    raise ERuneError.Create('VCL host attachment serial exhausted');
  HandleNeeded;
  if FInputRetired then
    raise ERuneError.Create('A retired native surface cannot attach another host');
  W := Handle;
  Candidate := CreateNativeAdapter(AHost);
  try
    Candidate.StrictOwnerCellInput:=FStrictOwnerCellInput;
    Candidate.LocalizePlainTextKeys:=LocalizesPlainTextKeys;
    Candidate.SetModalMaskReader(ReadNativeModalMask);
    Candidate.OnCloseRequested := HandleClose;
    Candidate.OnError := HandleError;
    if Assigned(FOnFrameReady) then Candidate.OnFrameReady := HandleFrameReady;
    Candidate.Bind(W);
    if FInputRetired then
    begin
      Candidate.RetireInput;
      raise ERuneError.Create('Native input retired while attaching');
    end;
  except
    Candidate.Free;
    raise;
  end;
  FWin := Candidate;
  FHost := AHost;
  Inc(FAttachmentSerial);
end;

function TRuneVclHost.LocalizesPlainTextKeys:Boolean;
begin Result:=False end;

procedure TRuneVclHost.SetStrictOwnerCellInput(Value:Boolean);
begin
  if (FWin<>nil) and (Value<>FStrictOwnerCellInput) then raise ERuneError.Create('Set strict owner-cell policy before attaching the host');
  FStrictOwnerCellInput:=Value
end;

procedure TRuneVclHost.Close;
begin
  if FWin = nil then
    Exit;
  FWin.Close;
  FDetachedDraws := FDetachedDraws + FWin.DrawnFrames;
  FreeAndNil(FWin);
  FHost := nil;
end;

procedure TRuneVclHost.DetachHost;
begin
  Close;
end;

procedure TRuneVclHost.BeforeDestruction;
begin
  Close;
  inherited;
end;

procedure TRuneVclHost.RecreateSurface;
begin
  if HandleAllocated then
    RecreateWnd;
end;

function TRuneVclHost.GetSession: TRuneEmbeddedSession;
begin
  if FWin = nil then
    Result := nil
  else
    Result := FWin.Session;
end;

procedure TRuneVclHost.RequestFrame;
begin
  if FWin <> nil then
    FWin.RequestFrame;
end;

function TRuneVclHost.GetFrameCalls: UInt64;
begin
  if FWin = nil then
    Result := 0
  else
    Result := FWin.FrameCalls;
end;

function TRuneVclHost.GetHasDrawnCurrentSurface: Boolean;
begin
  Result := (FWin <> nil) and FWin.HasDrawnCurrentSurface;
end;

function TRuneVclHost.GetCallbackActive: Boolean;
begin
  Result := (FWin <> nil) and FWin.CallbackActive;
end;

function TRuneVclHost.GetDrawnFrames: UInt64;
begin
  Result := FDetachedDraws;
  if FWin <> nil then
    Result := Result + FWin.DrawnFrames;
end;

function TRuneVclHost.GetTimerArmed: Boolean;
begin
  Result := (FWin <> nil) and FWin.TimerArmed;
end;

procedure TRuneVclHost.SetOnFrameReady(Value: TNotifyEvent);
begin
  FOnFrameReady := Value;
  if FWin <> nil then
    if Assigned(Value) then
    begin
      FWin.OnFrameReady := HandleFrameReady;
      FWin.RequestFrame;
    end
    else
      FWin.OnFrameReady := nil;
end;

procedure TRuneVclHost.HandleFrameReady(Sender: TObject);
begin
  if Assigned(FOnFrameReady) then
    FOnFrameReady(Self);
end;

procedure TRuneVclHost.HandleClose(Sender: TObject);
begin
  if Assigned(FOnCloseRequested) then
    FOnCloseRequested(Self);
end;

procedure TRuneVclHost.HandleError(Sender: TObject; const AMessage: string);
begin
  if Assigned(FOnError) then
    FOnError(Self, AMessage)
  else
    try
      raise ERuneError.Create(AMessage)
    except
      Application.HandleException(Self)
    end;
end;

function TRuneVclHost.ReadNativeModalMask(const Expected:TRuneAppliedRibbonMask;Full:Boolean;
  out Actual:TRuneAppliedRibbonMask):Boolean;
begin
  Actual:=Default(TRuneAppliedRibbonMask);Result:=False
end;

function TRuneVclHost.AcknowledgeNativeRibbonMask(const Mask: TRuneAppliedRibbonMask): Boolean;
begin
  Result:=(FWin<>nil) and (Mask.Attachment=FAttachmentSerial) and FWin.AcknowledgeRibbonMask(Mask)
end;

procedure TRuneVclHost.QueueNativeRibbonMaskRevoke(const Mask: TRuneAppliedRibbonMask);
begin
  if (FWin<>nil) and (Mask.Attachment=FAttachmentSerial) then FWin.QueueRibbonMaskRevoke(Mask)
end;

function TRuneVclHost.NativeRibbonInputEpoch:UInt64;
begin
  if FWin=nil then Exit(0);
  Result:=FWin.NativeInputEpoch
end;

function TRuneVclHost.CaptureNativeHeaderFilter(out W:TRuneHeaderFilterNativeWitness):Boolean;
begin
  W:=Default(TRuneHeaderFilterNativeWitness);
  Result:=(FWin<>nil)and not FInputRetired and(FAttachmentSerial<>0)and
    FWin.CaptureHeaderFilterNative(W)and(W.Host=FHost);
  if Result then W.Attachment:=FAttachmentSerial else W:=Default(TRuneHeaderFilterNativeWitness)
end;

function TRuneVclHost.NativeHeaderFilterCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
begin
  Result:=(FWin<>nil)and not FInputRetired and(W.Attachment<>0)and
    (W.Attachment=FAttachmentSerial)and(W.Host=FHost)and FWin.HeaderFilterNativeCurrent(W)
end;

procedure TRuneVclHost.RetireNativeInput;
begin
  FInputRetired := True;
  if FWin <> nil then FWin.RetireInput;
end;

procedure TRuneVclHost.CNKeyDown(var M: TWMKeyDown);
var
  Form: TCustomForm;
begin
  if FInputRetired then
  begin
    M.Result := 1; // do not replay a stale dialog key to the native form
    Exit;
  end;
  // VCL normally moves focus BEFORE DispatchMessage reaches the subclassed HWND.
  // Give the focused Rune island one chance, then invoke native traversal/default
  // actions. Do not forward the same physical keydown again to a second dispatcher.
  if (FWin <> nil) and Focused and (M.CharCode in [VK_TAB, VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN, VK_RETURN, VK_ESCAPE]) and (GetKeyState(VK_CONTROL) >= 0) and (GetKeyState(VK_MENU) >= 0) then
  begin
    if not FWin.ForwardNativeDialogKey(M.CharCode, (M.KeyData and $40000000) <> 0, GetTickCount64) and not FInputRetired then
    begin
      Form := GetParentForm(Self);
      if Form <> nil then
        Form.Perform(CM_DIALOGKEY, M.CharCode, M.KeyData);
    end;
    M.Result := 1;
  end
  else
    inherited;
end;

end.