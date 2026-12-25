// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbeddedWin;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$B-}
{$IF NOT (DEFINED(MSWINDOWS) AND DEFINED(CPUX64))}
{$MESSAGE FATAL 'RuneEmbeddedWin requires Delphi for Windows x64'}
{$ENDIF}

uses System.Classes, System.SysUtils, Winapi.Windows, Winapi.Messages,
  RuneBridge, RuneEmbedded;

type
  /// <summary>Reports a rendering/input failure on the host UI thread, after the original message returned.</summary>
  TRuneEmbeddedWinError = procedure(Sender: TObject; const AMessage: string) of object;

  /// <summary>Binds a Rune session to an existing, toolkit-owned Win64 child HWND. Does not create a window or run an event loop.</summary>
  /// <remarks>Use only on the HWND owner thread. Keep the borrowed bridge host alive until Close. Unbind before destroying the child.
  /// Do not destroy the window, control or adapter from an immediate Ribbon callback: post the close operation to its owner instead.
  /// A native child occupies a separate rectangular drawing area; overlapping or transformed toolkit visuals are not composited.</remarks>
  TRuneEmbeddedWin = class sealed
  strict private
    FHost: PRuneHost;
    FSession: TRuneEmbeddedSession;
    FChild, FRoot: HWND;
    FAncestors: TArray<HWND>;
    FNeedAncestors: Boolean;
    FThread: DWORD;
    FWidth, FHeight, FDpi: Cardinal;
    FFrameCalls, FDrawnFrames, FDrawnSessionId: UInt64;
    FDrawnGeneration: Cardinal;
    FTimerArmed: Boolean;
    FBound, FClosed, FVisible, FFocused, FTracking, FFaulted, FInRust, FPosted: Boolean;
    FPublicClosePosted, FFramePosted, FFrameObserver, FNeedTheme, FThemeKnown, FDark, FPendingCancel: Boolean;
    FHigh: WideChar;
    FInputRetired, FNativePrimaryHeld,FStrictOwnerCellInput,FStrictRejectedPrimary: Boolean;
    FLastError: string;
    FOnError: TRuneEmbeddedWinError;
    FOnCloseRequested, FOnFrameReady: TNotifyEvent;
    procedure CheckThread;
    procedure SetStrictOwnerCellInput(Value:Boolean);
    procedure QueueSync;
    procedure UpdateAncestorHooks;
    procedure StopTimer;
    procedure Synchronize;
    procedure PaintFrame;
    procedure QueueFrameReady;
    function GetHasDrawnCurrentSurface: Boolean;
    procedure CancelInput;
    function SamePrimaryAttachment(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
    function StrictPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
    procedure RejectStrictPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal);
    procedure Fault(const AMessage: string);
    function InputMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
    function ChildMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
    function TextUnit(C: WideChar; ObservedTimeMs: UInt64): Boolean;
    function ImeComposition(Bits: LPARAM; ObservedTimeMs: UInt64): Boolean;
    function Interactive: Boolean;
    class function ChildProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT; stdcall; static;
    class function RootProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT; stdcall; static;
  public
    /// <summary>Retains but does not own the existing Rune bridge host. The GPU surface is created only for a visible, nonzero child.</summary>
    constructor Create(AHost: PRuneHost);
    /// <summary>Detaches and closes the session on the owner thread.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release the native adapter after the owner-thread Close check has completed.</summary>
    destructor Destroy; override;
    /// <summary>Bind a child HWND owned by this process/thread. Rebinding after Unbind preserves the session model.</summary>
    procedure Bind(AChild: HWND);
    /// <summary>Remove native message hooks and detach the GPU surface before the child is destroyed; keep the model reusable.</summary>
    procedure Unbind;
    /// <summary>Terminal, idempotent release. After this, the external Rune host can be destroyed.</summary>
    procedure Close;
    /// <summary>Queue a coalesced recheck after layout, DPI, visibility or parent changes.</summary>
    procedure Refresh;
    /// <summary>Request one paint; not a continuous animation timer.</summary>
    procedure RequestFrame;
    /// <summary>Permanently suppress input for this native adapter before a deferred terminal retirement.</summary>
    /// <remarks>Owner-thread only. This only changes local fields; no HWND, renderer, owner callback or message pump.
    /// Normal native hosts never call it. A later safe hide or detach retires any outstanding capture/composition.</remarks>
    procedure RetireInput;
    /// <summary>Offer an intercepted framework dialog key to a focused Rune child. If false, the toolkit must perform its usual traversal.</summary>
    function ForwardDialogKey(AVirtualKey: Word): Boolean;
    /// <summary>Forward an actually intercepted native dialog-key edge once, preserving its observed time and repeat flag.</summary>
    /// <remarks>Toolkit message ingress only. A stale native observation must not be replayed as a manual dialog key.</remarks>
    function ForwardNativeDialogKey(AVirtualKey: Word; ARepeat: Boolean; AObservedTimeMs: UInt64): Boolean;
    /// <summary>Currently hooked HWND or zero when unbound. It remains owned by the toolkit.</summary>
    property Child: HWND read FChild;
    /// <summary>Strict native capture gate for an explicitly opted-in owner-cell host. Set before binding.</summary>
    property StrictOwnerCellInput:Boolean read FStrictOwnerCellInput write SetStrictOwnerCellInput;
    /// <summary>Borrowed session for diagnostics; nil before the first positive visible surface. Do not mutate, close, free or rebind it directly.</summary>
    property Session: TRuneEmbeddedSession read FSession;
    /// <summary>Last asynchronous failure. A fault suspends rendering until explicit unbind and rebind.</summary>
    property LastError: string read FLastError;
    /// <summary>UI-thread count of attempted Frame calls, not rendered images or monitor FPS.</summary>
    property FrameCalls: UInt64 read FFrameCalls;
    /// <summary>Owner-thread count of successful Frame calls reporting RUNE_EMBED_DREW. Kept across HWND recreation.</summary>
    /// <remarks>Scoped to this adapter, not a surface generation or monitor presentation count.</remarks>
    property DrawnFrames: UInt64 read FDrawnFrames;
    /// <summary>True after an explicit successful draw for the currently bound, visible surface and its physical size and DPI.</summary>
    /// <remarks>Read on the owner thread. False while unbound, faulted, suspended, resized pending a new draw, or inside a native call.
    /// This is a renderer witness, not a compositor visibility or pixel correctness test.</remarks>
    property HasDrawnCurrentSurface: Boolean read GetHasDrawnCurrentSurface;
    /// <summary>True while an embedded native call or frame observer is on the owner-thread stack.</summary>
    /// <remarks>Defer close, unbind and HWND destruction; read only on that owner thread.</remarks>
    property CallbackActive: Boolean read FInRust;
    /// <summary>True only while this adapter has a one-shot frame timer on the native child.</summary>
    property TimerArmed: Boolean read FTimerArmed;
    /// <summary>Deferred close request; the host decides whether to close its document or form.</summary>
    property OnCloseRequested: TNotifyEvent read FOnCloseRequested write FOnCloseRequested;
    /// <summary>Optional coalesced owner-thread notification after frame scheduling completes.</summary>
    /// <remarks>Posted with session and binding generation, including a successful no-draw
    /// call (an earlier immediate keyboard frame may have drawn). The callback may read
    /// the session's popup witness and HasDrawnCurrentSurface, but must not destroy/rebind the native adapter or pump
    /// messages. Ordinary hosts leave this nil and post no additional messages.</remarks>
    property OnFrameReady: TNotifyEvent read FOnFrameReady write FOnFrameReady;
    /// <summary>Deferred diagnostic notification on the UI thread. Exceptions never cross a Win32 callback boundary.</summary>
    property OnError: TRuneEmbeddedWinError read FOnError write FOnError;
  end;

implementation

uses System.Math, System.Types, System.Win.Registry, Winapi.CommCtrl, Winapi.Imm, RuneErrors;

var
  MsgWake, MsgSync, MsgFault, MsgClose, MsgFrameReady: UINT;

procedure Wake(AContext: Pointer; ASession: UInt64; AGeneration: Cardinal); cdecl;
begin
  // The context is just the HWND value, never a Delphi object or pointer into its storage.
  // Reused handles cannot accept another session's wake: verify both tokens on the UI thread.
  PostMessage(HWND(NativeUInt(AContext)), MsgWake, WPARAM(ASession), LPARAM(AGeneration));
end;

function ReadWindowsDark(out Value: Boolean): Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_QUERY_VALUE);
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') and (R.GetDataType('AppsUseLightTheme') = rdInteger) then
    begin
      Value := R.ReadInteger('AppsUseLightTheme') = 0;
      Result := True
    end;
  finally
    R.Free
  end;
end;

function Mods(const RepeatKey: Boolean = False): Cardinal;
begin
  Result := 0;
  if GetKeyState(VK_SHIFT) < 0 then
    Result := 1;
  if GetKeyState(VK_CONTROL) < 0 then
    Result := Result or 2;
  if GetKeyState(VK_MENU) < 0 then
    Result := Result or 4;
  if (GetKeyState(VK_LWIN) < 0) or (GetKeyState(VK_RWIN) < 0) then
    Result := Result or 8;
  if RepeatKey then
    Result := Result or 16;
end;

function KeyName(K: Word): string;
var
  V: UINT;
begin
  case K of
    VK_TAB:
      Exit('Tab');
    VK_RETURN:
      Exit('Enter');
    VK_ESCAPE:
      Exit('Escape');
    VK_BACK:
      Exit('Backspace');
    VK_DELETE:
      Exit('Delete');
    VK_INSERT:
      Exit('Insert');
    VK_LEFT:
      Exit('ArrowLeft');
    VK_RIGHT:
      Exit('ArrowRight');
    VK_UP:
      Exit('ArrowUp');
    VK_DOWN:
      Exit('ArrowDown');
    VK_HOME:
      Exit('Home');
    VK_END:
      Exit('End');
    VK_PRIOR:
      Exit('PageUp');
    VK_NEXT:
      Exit('PageDown');
    VK_SPACE:
      Exit(' ');
    VK_SHIFT, VK_LSHIFT, VK_RSHIFT:
      Exit('Shift');
    VK_CONTROL, VK_LCONTROL, VK_RCONTROL:
      Exit('Control');
    VK_MENU, VK_LMENU, VK_RMENU:
      Exit('Alt');
    VK_LWIN, VK_RWIN:
      Exit('Meta');
    VK_F1 .. VK_F24:
      Exit('F' + IntToStr(K - VK_F1 + 1));
  end;
  if (K >= Ord('A')) and (K <= Ord('Z')) then
    Exit(Char(K + 32));
  V := MapVirtualKeyEx(K, MAPVK_VK_TO_CHAR, GetKeyboardLayout(0));
  if (V >= 32) and (V <= $FFFF) and not((V >= $D800) and (V <= $DFFF)) then
    Exit(WideChar(V));
  Result := '';
end;

constructor TRuneEmbeddedWin.Create(AHost: PRuneHost);
begin
  inherited Create;
  if AHost = nil then
    raise EArgumentNilException.Create('AHost');
  FHost := AHost;
  FThread := GetCurrentThreadId;
end;

procedure TRuneEmbeddedWin.BeforeDestruction;
begin
  if (FThread <> 0) and not FClosed then
    Close;
  inherited;
end;

destructor TRuneEmbeddedWin.Destroy;
begin
  if (FThread <> 0) and not FClosed then
    Close;
  inherited;
end;

procedure TRuneEmbeddedWin.CheckThread;
begin
  if GetCurrentThreadId <> FThread then
    raise ERuneError.Create('The embedded window must be used on its owner UI thread');
end;

procedure TRuneEmbeddedWin.QueueSync;
begin
  if (FChild <> 0) and not FPosted and not FFaulted then
    FPosted := PostMessage(FChild, MsgSync, 0, 0);
end;

procedure RequireWindowApi(Ok: BOOL; const Operation: string; Wnd: HWND);
var
  Code: DWORD;
begin
  if Ok then
    Exit;
  Code := GetLastError;
  if Code <> 0 then
    raise ERuneError.CreateFmt('%s failed for HWND %p: %s (%d)', [Operation, Pointer(Wnd), SysErrorMessage(Code), Code])
  else
    raise ERuneError.CreateFmt('%s returned false for HWND %p (no Win32 error code)', [Operation, Pointer(Wnd)]);
end;

procedure TRuneEmbeddedWin.UpdateAncestorHooks;
var
  Chain: TArray<HWND>;
  H: HWND;
  Count, I: Integer;
  Pid: DWORD;
  Same: Boolean;
begin
  if FChild = 0 then
    Exit;
  H := GetParent(FChild);
  Count := 0;
  while H <> 0 do
  begin
    if (GetWindowThreadProcessId(H, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) then
      raise ERuneError.Create('Native embedded ancestors must share the child UI thread');
    SetLength(Chain, Count + 1);
    Chain[Count] := H;
    Inc(Count);
    if (GetWindowLongPtr(H, GWL_STYLE) and WS_CHILD) = 0 then
      Break;
    H := GetParent(H);
  end;
  if Count = 0 then
    raise ERuneError.Create('The embedded child has lost its native parent');
  Same := Length(FAncestors) = Count;
  if Same then
    for I := 0 to Count - 1 do
      if FAncestors[I] <> Chain[I] then
      begin
        Same := False;
        Break
      end;
  if not Same then
  begin
    for H in FAncestors do
      if IsWindow(H) then
        RemoveWindowSubclass(H, @RootProc, UINT_PTR(Self));
    FAncestors := nil;
    for H in Chain do
    begin
      SetLastError(ERROR_SUCCESS);
      RequireWindowApi(SetWindowSubclass(H, @RootProc, UINT_PTR(Self), DWORD_PTR(Self)), 'Installing embedded ancestor subclass', H);
      SetLength(FAncestors, Length(FAncestors) + 1);
      FAncestors[High(FAncestors)] := H;
    end;
  end;
  FRoot := Chain[High(Chain)];
  FNeedAncestors := False;
end;

procedure TRuneEmbeddedWin.Bind(AChild: HWND);
var
  Pid: DWORD;
  Root: HWND;
  ICC: TInitCommonControlsEx;
begin
  CheckThread;
  if FClosed then
    raise ERuneError.Create('Cannot bind a closed embedded window');
  if (AChild = 0) or not IsWindow(AChild) or (GetWindowLongPtr(AChild, GWL_STYLE) and WS_CHILD = 0) then
    raise ERuneError.Create('An existing WS_CHILD window is required');
  if (GetWindowThreadProcessId(AChild, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) then
    raise ERuneError.Create('The child HWND must belong to this process and UI thread');
  Root := GetAncestor(AChild, GA_ROOT);
  if (Root = 0) or (Root = AChild) then
    raise ERuneError.Create('The child HWND must already have a native parent');
  if (FChild = AChild) and (FRoot = Root) then
  begin
    Refresh;
    Exit
  end;
  Unbind;
  FChild := AChild;
  FRoot := Root;
  FNeedTheme := True;
  FFaulted := False;
  FLastError := '';
  try
    // RAD 23's SetWindowSubclass wrapper does not initialize its private ComCtl32 module handle.
    ICC := Default (TInitCommonControlsEx);
    ICC.dwSize := SizeOf(ICC);
    ICC.dwICC := ICC_STANDARD_CLASSES;
    SetLastError(ERROR_SUCCESS);
    RequireWindowApi(InitCommonControlsEx(ICC), 'Initializing common-controls subclass support', FChild);
    SetLastError(ERROR_SUCCESS);
    RequireWindowApi(SetWindowSubclass(FChild, @ChildProc, UINT_PTR(Self), DWORD_PTR(Self)), 'Installing embedded child subclass', FChild);
    SetLastError(ERROR_SUCCESS);
    FNeedAncestors := True;
    UpdateAncestorHooks;
    Synchronize;
  except
    Unbind;
    raise;
  end;
end;

procedure TRuneEmbeddedWin.StopTimer;
begin
  if (FChild <> 0) and FTimerArmed then
    KillTimer(FChild, UINT_PTR(Self));
  FTimerArmed := False;
end;

procedure TRuneEmbeddedWin.Unbind;
var
  Ancestor: HWND;
begin
  CheckThread;
  if FChild = 0 then
    Exit;
  if FInRust then
    raise ERuneError.Create('Defer native HWND destruction until the current embedded event returns');
  StopTimer;
  if FBound then
  begin
    FSession.Unbind;
    FDrawnGeneration := 0;
    FBound := False
  end;
  if IsWindow(FChild) then
    RemoveWindowSubclass(FChild, @ChildProc, UINT_PTR(Self));
  for Ancestor in FAncestors do
    if IsWindow(Ancestor) then
      RemoveWindowSubclass(Ancestor, @RootProc, UINT_PTR(Self));
  FAncestors := nil;
  FNeedAncestors := False;
  FChild := 0;
  FRoot := 0;
  FWidth := 0;
  FHeight := 0;
  FDpi := 0;
  FHigh := #0;
  FVisible := False;
  FFocused := False;
  FTracking := False;
  FPosted := False;
  FPublicClosePosted := False;
  FFramePosted := False;
  FThemeKnown := False;
  FPendingCancel := False;
  FNativePrimaryHeld := False;
  FStrictRejectedPrimary:=False;
end;

procedure TRuneEmbeddedWin.SetStrictOwnerCellInput(Value:Boolean);
begin
  CheckThread;
  if ((FChild<>0) or (FSession<>nil)) and (Value<>FStrictOwnerCellInput) then raise ERuneError.Create('Set strict owner-cell input before opening the native session');
  FStrictOwnerCellInput:=Value
end;

procedure TRuneEmbeddedWin.Close;
begin
  CheckThread;
  if FClosed then
    Exit;
  Unbind;
  if FSession <> nil then
    FSession.Close;
  FreeAndNil(FSession);
  FHost := nil;
  FClosed := True;
end;

procedure TRuneEmbeddedWin.RetireInput;
begin
  FInputRetired := True;
  FHigh := #0;
  // No native or renderer call is allowed here: this can run from a component
  // removal notification. Normal synchronization or detach owns cancellation.
  if FBound then FPendingCancel := True;
end;

function TRuneEmbeddedWin.Interactive: Boolean;
var
  H: HWND;
begin
  Result := not FInputRetired and FBound and FVisible and not FFaulted and (FChild <> 0) and IsWindowVisible(FChild) and not IsIconic(FRoot);
  H := FChild;
  while Result and (H <> 0) do
  begin
    if not IsWindowEnabled(H) then
      Exit(False);
    if H = FRoot then
      Break;
    H := GetParent(H);
  end;
end;

procedure TRuneEmbeddedWin.Synchronize;
var
  R: TRect;
  W, H, D: Cardinal;
  S: Single;
  V, Focused, Created, Dark: Boolean;
  Surface:TRuneEmbedSurfaceV1;
begin
  if (FChild = 0) or FFaulted then
    Exit;
  if FInRust then
  begin
    QueueSync;
    Exit
  end;
  if FNeedAncestors then
    UpdateAncestorHooks;
  if not GetClientRect(FChild, R) then
    Exit;
  W := Max(0, R.Right - R.Left);
  H := Max(0, R.Bottom - R.Top);
  V := (W > 0) and (H > 0) and IsWindowVisible(FChild) and IsWindowVisible(FRoot) and not IsIconic(FRoot);
  if not V and not FBound then
    Exit;
  D := GetDpiForWindow(FChild);
  if D = 0 then
    D := 96;
  S := D / 96;
  Focused := V and not FInputRetired and (GetFocus = FChild);
  FInRust := True;
  try
    Created := False;
    if FBound and FPendingCancel then
    begin
      FPendingCancel := False;
      CancelInput;
      if GetCapture = FChild then
        ReleaseCapture
    end;
    if not FBound then
    begin
      Surface:=RuneEmbedWin32(FChild,W,H,S);
      if FStrictOwnerCellInput then Surface.Kind:=RUNE_EMBED_WIN32_OWNER_CELL; // explicit Win64 trusted owner-cell adapter
      if FSession = nil then
        FSession := TRuneEmbeddedSession.Create(FHost, Surface, Wake, Pointer(FChild))
      else
        FSession.Bind(Surface, Wake, Pointer(FChild));
      FDrawnGeneration := 0;
      FBound := True;
      Created := True;
      FWidth := W;
      FHeight := H;
      FDpi := D;
    end;
    if not V then
    begin
      StopTimer;
      if FVisible then
      begin
        CancelInput;
        if GetCapture = FChild then
          ReleaseCapture;
        FDrawnGeneration := 0;
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 13, 0)
      end;
      FVisible := False;
      FFocused := False;
      Exit;
    end;
    if Created or not FVisible then
    begin
      FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 13, 1);
      InvalidateRect(FChild, nil, False)
    end;
    FVisible := True;
    if (FWidth <> W) or (FHeight <> H) or (FDpi <> D) then
    begin
      FDrawnGeneration := 0;
      FSession.Resize(W, H, S);
      FWidth := W;
      FHeight := H;
      FDpi := D;
      InvalidateRect(FChild, nil, False);
    end;
    if Created or (Focused <> FFocused) then
    begin
      if FFocused and not Focused then
      begin
        CancelInput;
        if GetCapture = FChild then
          ReleaseCapture
      end
      else
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 12, Ord(Focused));
      FFocused := Focused;
    end;
    if FNeedTheme or Created then
    begin
      FNeedTheme := False;
      if ReadWindowsDark(Dark) and (Created or not FThemeKnown or (Dark <> FDark)) then
      begin
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 14, Ord(Dark));
        FDark := Dark;
        FThemeKnown := True;
        InvalidateRect(FChild, nil, False);
      end;
    end;
  finally
    FInRust := False
  end;
end;

procedure TRuneEmbeddedWin.Refresh;
begin
  CheckThread;
  FNeedAncestors := True;
  QueueSync
end;

procedure TRuneEmbeddedWin.RequestFrame;
begin
  CheckThread;
  if (FChild <> 0) and not FFaulted and IsWindowVisible(FChild) and not IsIconic(FRoot) then
    InvalidateRect(FChild, nil, False);
end;

procedure TRuneEmbeddedWin.CancelInput;
var ObservedTimeMs: UInt64;
begin
  ObservedTimeMs := GetTickCount64;
  FNativePrimaryHeld := False;
  FHigh := #0;
  FTracking := False;
  if FBound then
  begin
    FSession.NativePointerEvent(FSession.CaptureNativeInput(ObservedTimeMs), 5, 0, 0, 0, 0, 0, False);
    FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
    FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 12, 0);
  end;
  FFocused := False;
end;

procedure TRuneEmbeddedWin.QueueFrameReady;
begin
  if Assigned(FOnFrameReady) and not FFramePosted and FBound and FVisible
    and not FFaulted and (FChild <> 0) then
  begin
    FFramePosted := PostMessage(FChild, MsgFrameReady, WPARAM(FSession.SessionId),
      LPARAM(FSession.Generation));
    if not FFramePosted then
      raise ERuneError.Create('Cannot queue embedded frame notification');
  end;
end;

procedure TRuneEmbeddedWin.PaintFrame;
var
  R: TRuneEmbedFrameResult;
  Delay: Cardinal;
begin
  if FInRust then
  begin
    QueueSync;
    Exit
  end;
  Synchronize;
  if not FBound or not FVisible or FFaulted then
    Exit;
  StopTimer;
  FInRust := True;
  try
    Inc(FFrameCalls);
    R := FSession.Frame;
    if (R.Flags and RUNE_EMBED_DREW) <> 0 then
    begin
      Inc(FDrawnFrames);
      FDrawnSessionId := FSession.SessionId;
      FDrawnGeneration := FSession.Generation;
    end;
  finally
    FInRust := False
  end;
  if (R.Flags and RUNE_EMBED_HOST_CLOSE) <> 0 then
  begin
    if not FPublicClosePosted then
      FPublicClosePosted := PostMessage(FChild, MsgClose, WPARAM(FSession.SessionId), LPARAM(FSession.Generation));
    Exit;
  end;
  Delay := R.NextMs;
  if Delay <> RUNE_EMBED_IDLE then
  begin
    // 0 means another animation frame is already due. A timer yields to input and coalesces wakeups.
    FTimerArmed := SetTimer(FChild, UINT_PTR(Self), Max(Cardinal(1), Delay), nil) <> 0;
    if not FTimerArmed then
      raise ERuneError.Create('Cannot schedule the next Rune frame');
  end;
  QueueFrameReady;
end;

function TRuneEmbeddedWin.GetHasDrawnCurrentSurface: Boolean;
var
  R: TRect;
  D: Cardinal;
  Root: HWND;
begin
  CheckThread;
  Result := False;
  if not FBound or not FVisible or FFaulted or (FInRust and not FFrameObserver) or (FChild = 0) or
    (FDrawnGeneration = 0) or (FSession = nil) then
    Exit;
  if (FSession.SessionId <> FDrawnSessionId) or (FSession.Generation <> FDrawnGeneration) then
    Exit;
  Root := GetAncestor(FChild, GA_ROOT);
  // Check native geometry as well as the last synchronized state: a native
  // layout/visibility message can arrive before our coalesced synchronization.
  if (Root = 0) or (Root = FChild) or not IsWindowVisible(FChild) or
    not IsWindowVisible(Root) or IsIconic(Root) or not GetClientRect(FChild, R) then
    Exit;
  D := GetDpiForWindow(FChild);
  if D = 0 then
    D := 96;
  Result := (R.Width > 0) and (R.Height > 0) and (Cardinal(R.Width) = FWidth) and
    (Cardinal(R.Height) = FHeight) and (D = FDpi);
end;

procedure TRuneEmbeddedWin.Fault(const AMessage: string);
begin
  if FFaulted then
    Exit;
  FFaulted := True;
  FDrawnGeneration := 0;
  FLastError := AMessage;
  StopTimer;
  if FChild <> 0 then
    PostMessage(FChild, MsgFault, 0, 0);
end;

function TRuneEmbeddedWin.TextUnit(C: WideChar; ObservedTimeMs: UInt64): Boolean;
var
  S: UnicodeString;
begin
  if (Ord(C) >= $D800) and (Ord(C) <= $DBFF) then
  begin
    FHigh := C;
    Exit(True)
  end;
  if (Ord(C) >= $DC00) and (Ord(C) <= $DFFF) then
  begin
    if FHigh = #0 then
      Exit(True);
    S := FHigh + C;
    FHigh := #0;
  end
  else
  begin
    FHigh := #0;
    if (C < ' ') or (Ord(C) = $7F) then
      Exit(False);
    S := C
  end;
  Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), S);
end;

function TRuneEmbeddedWin.ImeComposition(Bits: LPARAM; ObservedTimeMs: UInt64): Boolean;
var
  Ctx: HIMC;
  S: string;
  N: Integer;
  function ReadText(Kind: Cardinal): UnicodeString;
  var
    Bytes, Got: Longint;
  begin
    Result := '';
    Bytes := ImmGetCompositionStringW(Ctx, Kind, nil, 0);
    if (Bytes <= 0) or Odd(Bytes) then
      Exit;
    SetLength(Result, Bytes div SizeOf(WideChar));
    Got := ImmGetCompositionStringW(Ctx, Kind, PWideChar(Result), Bytes);
    if Got < 0 then
      Result := ''
    else
      SetLength(Result, Got div SizeOf(WideChar));
  end;

begin
  Result := False;
  Ctx := ImmGetContext(FChild);
  if Ctx = 0 then
    Exit;
  try
    if (Bits and GCS_RESULTSTR) <> 0 then
    begin
      S := ReadText(GCS_RESULTSTR);
      if FInputRetired then Exit(True);
      FHigh := #0;
      if S <> '' then
        Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), S, True)
      else
        Result := FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
    end;
    if not FInputRetired and ((Bits and (GCS_COMPSTR or GCS_CURSORPOS)) <> 0) then
    begin
      S := ReadText(GCS_COMPSTR);
      N := ImmGetCompositionStringW(Ctx, GCS_CURSORPOS, nil, 0);
      if N >= 0 then
      begin
        N := Min(N, Length(S));
        if (N > 0) and (N < Length(S)) and (Ord(S[N]) >= $D800) and (Ord(S[N]) <= $DBFF) then
          Dec(N);
        N := Length(UTF8String(Copy(S, 1, N)));
      end;
      if FInputRetired then Exit(True);
      Result := FSession.NativeIMEPreedit(FSession.CaptureNativeInput(ObservedTimeMs), S, N) or Result;
    end;
  finally
    ImmReleaseContext(FChild, Ctx)
  end;
end;

function TRuneEmbeddedWin.ForwardDialogKey(AVirtualKey: Word): Boolean;
var
  Name: string;
begin
  CheckThread;
  Result := False;
  if not Interactive or (GetFocus <> FChild) or FInRust then
    Exit;
  Name := KeyName(AVirtualKey);
  if Name = '' then
    Exit;
  FInRust := True;
  try
    Result := FSession.KeyDown(Name, Mods)
  finally
    FInRust := False
  end;
  if Result and not FInputRetired then
    RequestFrame;
end;

function TRuneEmbeddedWin.ForwardNativeDialogKey(AVirtualKey: Word; ARepeat: Boolean; AObservedTimeMs: UInt64): Boolean;
var
  Name: string;
  Stamp: TRuneNativeInputStamp;
begin
  CheckThread;
  Result := False;
  if not Interactive or (GetFocus <> FChild) then
    Exit;
  if FInRust then
    Exit(True); // targeted reentrant toolkit key never falls back to VCL
  if FPendingCancel then
  begin
    QueueSync;
    Exit(True);
  end;
  Name := KeyName(AVirtualKey);
  if Name = '' then
    Exit;
  FInRust := True;
  try
    Stamp := FSession.CaptureNativeInput(AObservedTimeMs);
    Result := FSession.NativeKeyEvent(Stamp, True, Name, Mods(ARepeat))
  finally
    FInRust := False
  end;
  if Result and not FInputRetired then
    RequestFrame;
end;

function TargetedInputMessage(Msg: UINT): Boolean;
begin
  Result := ((Msg >= WM_MOUSEFIRST) and (Msg <= WM_MOUSELAST)) or
    ((Msg >= WM_KEYFIRST) and (Msg <= WM_KEYLAST)) or (Msg = WM_MOUSELEAVE) or
    (Msg = WM_UNICHAR) or (Msg = WM_IME_STARTCOMPOSITION) or
    (Msg = WM_IME_COMPOSITION) or (Msg = WM_IME_ENDCOMPOSITION) or
    (Msg = WM_IME_CHAR) or (Msg = WM_IME_KEYDOWN) or (Msg = WM_IME_KEYUP);
end;

function TRuneEmbeddedWin.SamePrimaryAttachment(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
begin
  Result:=FBound and (FChild=Child) and (Child<>0) and (FSession<>nil) and
    (FSession.SessionId=SessionId) and (FSession.Generation=Generation)
end;

function TRuneEmbeddedWin.StrictPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
begin
  Result:=SamePrimaryAttachment(Child,SessionId,Generation) and not FInputRetired and
    not FFaulted and not FPendingCancel and IsWindow(Child) and (GetFocus=Child) and
    ((GetCapture=0) or (GetCapture=Child))
end;

procedure TRuneEmbeddedWin.RejectStrictPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal);
begin
  // Alien/stale old native stacks may consume their own message, never alter
  // flags, capture or authority of a replacement session sharing the HWND.
  if not SamePrimaryAttachment(Child,SessionId,Generation) then Exit;
  FNativePrimaryHeld:=False;FStrictRejectedPrimary:=True;
  if FInputRetired or FFaulted then begin FPendingCancel:=FBound;QueueSync end
  else FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64),5,0,0,0,0,0,False)
end;

function TRuneEmbeddedWin.InputMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
var
  X, Y, S, DX, DY: Single;
  P: TPoint;
  Tracker: TTrackMouseEvent;
  K: string;
  WasCaptured, HadCapture: Boolean;
  Code: Cardinal;
  ObservedTimeMs: UInt64;
  ObservedChild:HWND;
  ObservedGeneration:Cardinal;
  ObservedSession:UInt64;
  Stamp: TRuneNativeInputStamp;
begin
  AResult := 0;
  Result := False;
  if FInputRetired then
  begin
    // Already targeted input is stale. Do not replay it through another
    // toolkit, and do not enter the renderer before deferred native concealment.
    Result := TargetedInputMessage(Msg);
    Exit;
  end;
  if FInRust then
    Exit(TargetedInputMessage(Msg));
  if not Interactive then
    Exit;
  // Stamp ingress before SetFocus, model callbacks or any synchronous draw.
  // GetTickCount64 is monotonic and does not wrap at the 32-bit message clock.
  ObservedTimeMs := GetTickCount64;
  if FPendingCancel then
  begin
    // Do not admit a new gesture while a prior native loss is still deferred.
    QueueSync;
    Exit(TargetedInputMessage(Msg));
  end;
  S := FDpi / 96;
  if S <= 0 then
    Exit;
  X := SmallInt(LOWORD(NativeUInt(L))) / S;
  Y := SmallInt(HIWORD(NativeUInt(L))) / S;
  FInRust := True;
  try
    case Msg of
      WM_MOUSEMOVE:
        begin
          if not FTracking then
          begin
            Tracker := Default (TTrackMouseEvent);
            Tracker.cbSize := SizeOf(Tracker);
            Tracker.dwFlags := TME_LEAVE;
            Tracker.hwndTrack := FChild;
            FTracking := TrackMouseEvent(Tracker);
          end;
          if FInputRetired then Exit(True);
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          FSession.NativePointerEvent(Stamp, 1, X, Y, 0, 0, Mods, GetCapture = FChild);
          Result := True;
        end;
      WM_MOUSELEAVE:
        begin
          FTracking := False;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          FSession.NativePointerEvent(Stamp, 4, 0, 0, 0, 0, 0, False);
          Result := True
        end;
      WM_LBUTTONDOWN, WM_LBUTTONDBLCLK:
        begin
          ObservedChild:=FChild;ObservedSession:=FSession.SessionId;ObservedGeneration:=FSession.Generation;
          if FStrictOwnerCellInput then
          begin
            if (GetCapture<>0) and (GetCapture<>ObservedChild) then
            begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          end;
          FStrictRejectedPrimary:=False;
          Winapi.Windows.SetFocus(FChild);
          if FStrictOwnerCellInput and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          if FInputRetired then Exit(True);
          if GetFocus = FChild then
          begin
            if not FFocused then
              FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 12, 1);
            if FStrictOwnerCellInput and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
            begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
            FFocused := True
          end;
          if FInputRetired then Exit(True);
          if FStrictOwnerCellInput and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 2, X, Y, 0, 0, Mods, GetCapture = FChild, FStrictOwnerCellInput and (Msg=WM_LBUTTONDBLCLK));
          if FStrictOwnerCellInput and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          if Result and not FInputRetired then
          begin
            Winapi.Windows.SetCapture(FChild);
            if FStrictOwnerCellInput and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
            begin
              RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);
              if (GetCapture=ObservedChild) and SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) then ReleaseCapture;
              Exit(True)
            end;
            FNativePrimaryHeld := GetCapture = FChild;
            if not FNativePrimaryHeld then
              // Native capture failed; explicitly cancel, never synthesize a release.
              FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64), 5, 0, 0, 0, 0, 0, False);
          end;
          Result := True;
        end;
      WM_LBUTTONUP:
        begin
          if FStrictRejectedPrimary then
          begin
            FStrictRejectedPrimary:=False;
            Exit(True)
          end;
          HadCapture := GetCapture = FChild;
          WasCaptured := FNativePrimaryHeld and HadCapture;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          FSession.NativePointerEvent(Stamp, 3, X, Y, 0, 0, Mods, WasCaptured);
          FNativePrimaryHeld := False;
          if HadCapture and (GetCapture = FChild) then
            ReleaseCapture;
          Result := True;
        end;
      WM_MOUSEWHEEL, WM_MOUSEHWHEEL:
        begin
          P := Point(SmallInt(LOWORD(NativeUInt(L))), SmallInt(HIWORD(NativeUInt(L))));
          if not ScreenToClient(FChild, P) then
            Exit;
          DX := 0;
          DY := 0;
          if Msg = WM_MOUSEWHEEL then
            DY := SmallInt(HIWORD(W)) * 48.0 / WHEEL_DELTA
          else
            DX := -SmallInt(HIWORD(W)) * 48.0 / WHEEL_DELTA;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 6, P.X / S, P.Y / S, DX, DY, Mods, False);
        end;
      WM_KEYDOWN, WM_SYSKEYDOWN, WM_KEYUP, WM_SYSKEYUP:
        begin
          K := KeyName(Word(W));
          if K = '' then
            Exit;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          if (Msg = WM_KEYDOWN) or (Msg = WM_SYSKEYDOWN) then
            Result := FSession.NativeKeyEvent(Stamp, True, K, Mods((L and $40000000) <> 0))
          else
            Result := FSession.NativeKeyEvent(Stamp, False, K, Mods);
        end;
      WM_CHAR:
        Result := TextUnit(WideChar(W), ObservedTimeMs);
      WM_UNICHAR:
        begin
          Code := Cardinal(W);
          if Code = $FFFF then
          begin
            AResult := 1;
            Exit(True)
          end;
          FHigh := #0;
          if (Code < $20) or (Code = $7F) or (Code > $10FFFF) or ((Code >= $D800) and (Code <= $DFFF)) then
            Exit;
          if Code <= $FFFF then
            Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), WideChar(Code))
          else
          begin
            Dec(Code, $10000);
            Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), WideChar($D800 + (Code shr 10)) + WideChar($DC00 + (Code and $3FF)))
          end;
        end;
      WM_IME_COMPOSITION:
        Result := ImeComposition(L, ObservedTimeMs);
      WM_IME_ENDCOMPOSITION:
        begin
          FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
          FHigh := #0
        end;
    end;
  finally
    FInRust := False
  end;
  // Do not force every pointer move to draw: the Rune Waker and scheduling result own dirty work.
end;

function TRuneEmbeddedWin.ChildMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
var
  Ps: TPaintStruct;
  Cb: TNotifyEvent;
  Eb: TRuneEmbeddedWinError;
begin
  Result := False;
  AResult := 0;
  if Msg = MsgSync then
  begin
    FPosted := False;
    Synchronize;
    Exit(True)
  end;
  if Msg = MsgWake then
  begin
    if FBound and not FFaulted and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
      RequestFrame;
    Exit(True);
  end;
  if Msg = MsgFrameReady then
  begin
    if FBound and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
    begin
      FFramePosted := False;
      Cb := FOnFrameReady;
      if FVisible and not FFaulted and not FInRust and Assigned(Cb) then
      begin
        // Native code is no longer on the stack, so a read-only session call
        // is safe. Keep the adapter lifecycle busy across synchronous HWND
        // updates made by the observer.
        FInRust := True;
        FFrameObserver := True;
        try
          Cb(Self);
        finally
          FFrameObserver := False;
          FInRust := False;
        end;
      end;
    end;
    Exit(True);
  end;
  if Msg = MsgFault then
  begin
    Eb := FOnError;
    if FFaulted and Assigned(Eb) then
      Eb(Self, FLastError);
    Exit(True);
  end;
  if Msg = MsgClose then
  begin
    if FBound and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
    begin
      FPublicClosePosted := False;
      Cb := FOnCloseRequested;
      if Assigned(Cb) then
        Cb(Self);
    end;
    Exit(True);
  end;
  case Msg of
    WM_PAINT:
      begin
        BeginPaint(FChild, Ps);
        EndPaint(FChild, Ps);
        if not FFaulted then
          PaintFrame;
        Exit(True)
      end;
    WM_ERASEBKGND:
      begin
        AResult := 1;
        Exit(True)
      end;
    WM_TIMER:
      if W = UINT_PTR(Self) then
      begin
        StopTimer;
        RequestFrame;
        Exit(True)
      end;
    WM_WINDOWPOSCHANGED:
      begin
        FNeedAncestors := True;
        QueueSync
      end;
    WM_SIZE, WM_SHOWWINDOW, WM_ENABLE, WM_DPICHANGED_AFTERPARENT:
      QueueSync;
    WM_THEMECHANGED, WM_SETTINGCHANGE:
      begin
        FNeedTheme := True;
        QueueSync
      end;
    WM_SETFOCUS:
      if FBound and not FInputRetired then
        QueueSync;
    WM_KILLFOCUS, WM_CANCELMODE:
      if FInputRetired then
        FPendingCancel := FBound
      else if FBound and not FFaulted and FInRust then
      begin
        FPendingCancel := True;
        QueueSync
      end
      else if FBound and not FFaulted then
      begin
        FInRust := True;
        try
          CancelInput
        finally
          FInRust := False
        end;
        if GetCapture = FChild then
          ReleaseCapture;
      end;
    WM_CAPTURECHANGED:
      begin
        // A normal release clears FNativePrimaryHeld before ReleaseCapture.
        // A reentrant external loss must be reconciled before another input.
        if FInputRetired then
          FPendingCancel := FBound
        else if FBound and not FFaulted and FInRust and FNativePrimaryHeld then
        begin
          FNativePrimaryHeld := False;
          FPendingCancel := True;
          QueueSync;
        end
        else if FBound and not FInRust and not FFaulted then
        begin
          FNativePrimaryHeld := False;
          FInRust := True;
          try
            FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64), 5, 0, 0, 0, 0, 0, False)
          finally
            FInRust := False
          end;
        end;
      end;
    WM_DESTROY:
      begin
        Unbind;
        Exit(False)
      end;
  else
    Result := InputMessage(Msg, W, L, AResult)
  end;
end;

class function TRuneEmbeddedWin.ChildProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT;
var
  A: TRuneEmbeddedWin;
begin
  A := TRuneEmbeddedWin(Pointer(Data));
  try
    if A.ChildMessage(Msg, W, L, Result) then
      Exit
  except
    on E: Exception do
    begin
      A.Fault(E.ClassName + ': ' + E.Message);
      if (Msg = WM_PAINT) or TargetedInputMessage(Msg) then
        Exit(0)
    end
  end;
  Result := DefSubclassProc(Wnd, Msg, W, L);
end;

class function TRuneEmbeddedWin.RootProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT;
var
  A: TRuneEmbeddedWin;
begin
  A := TRuneEmbeddedWin(Pointer(Data));
  try
    case Msg of
      WM_DESTROY:
        if (A.FChild <> 0) and IsChild(Wnd, A.FChild) then
          A.Unbind
        else
        begin
          A.FNeedAncestors := True;
          A.QueueSync
        end;
      WM_WINDOWPOSCHANGED:
        begin
          A.FNeedAncestors := True;
          A.QueueSync
        end;
      WM_SHOWWINDOW, WM_SIZE, WM_DPICHANGED, WM_ENABLE:
        A.QueueSync;
      WM_THEMECHANGED, WM_SETTINGCHANGE:
        begin
          A.FNeedTheme := True;
          A.QueueSync
        end;
    end;
  except
    on E: Exception do
      A.Fault(E.ClassName + ': ' + E.Message)
  end;
  Result := DefSubclassProc(Wnd, Msg, W, L);
end;

initialization

MsgWake := RegisterWindowMessage('delphi-rune.embed.wake.v1');
MsgSync := RegisterWindowMessage('delphi-rune.embed.sync.v1');
MsgFault := RegisterWindowMessage('delphi-rune.embed.fault.v1');
MsgClose := RegisterWindowMessage('delphi-rune.embed.close.v1');
MsgFrameReady := RegisterWindowMessage('delphi-rune.embed.frame-ready.v1');
if (MsgWake = 0) or (MsgSync = 0) or (MsgFault = 0) or (MsgClose = 0) or (MsgFrameReady = 0) then
  RaiseLastOSError;

end.