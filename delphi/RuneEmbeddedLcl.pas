// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbeddedLcl;

{$mode objfpc}{$H+}
{$if not (defined(LINUX) and defined(CPU64) and defined(LCLgtk2))}
{$fatal RuneEmbeddedLcl requires 64-bit Linux and the Lazarus GTK2/X11 widgetset.}
{$endif}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes, SysUtils, Controls, LCLType, LMessages, LazUTF8, RuneBridge, RuneEmbedded;

type
  /// <summary>A deferred error from an embedded surface on the LCL owner thread.</summary>
  TRuneLclSurfaceError = procedure(Sender: TObject; const Detail: string) of object;

  /// <summary>Owns a native GTK2 drawing area in an LCL control, with Rune managing its contents.</summary>
  /// <remarks>Call AttachHost on the LCL thread after preparing the borrowed host's tree.
  /// One LCL event loop owns all native controls. No top-level Rune window is created.
  /// Destroy on the LCL thread; call DetachHost before freeing the host.
  /// Hiding this control or an ancestor, or iconifying its top-level window, suspends rendering and input;
  /// it does not close the document. An unrealized X11 drawable is unbound until a new one is available.
  /// This adapter requires GTK2 on X11; it does not accept a Wayland surface. Sibling controls, their Z order,
  /// and their native themes still belong to LCL. Use BindRuneLcl for a controller-managed attachment.</remarks>
  TRuneEmbeddedLclControl = class(TCustomControl)
  private
    FHost: PRuneHost;
    FAttachmentSerial: UInt64;
    FSession: TRuneEmbeddedSession;
    FArea, FTopWidget, FThemeSettings, FWake, FIMContext: Pointer;
    FAncestors: array of record Widget: Pointer;
    VisibilitySignal, ParentSignal: NativeUInt;
  end;

FWatchingHierarchy:
Boolean;
FTopSignals:
array [0 .. 2] of NativeUInt;
FPreeditSignal, FPreeditEndSignal, FCommitSignal: NativeUInt;
FPendingCommit:
UnicodeString;
FCommitTime, FCommitKeyval: Cardinal;
FComposing:
Boolean;
FSignals:
array [0 .. 12] of NativeUInt;
FThemeSignal:
NativeUInt;
FIdle, FDelay, FCloseIdle, FVisibilityRetry: Cardinal;
FVisibilityBackoff:
Cardinal;
FTopUnmapped, FTopIconified, FVisibilityKnown, FVisibleOnRune: Boolean;
FCloseLatched:
Boolean;
FLastW, FLastH: Cardinal;
FKeysDown:
array [0 .. 255] of Boolean;
FScale:
Single;
FOwnerThread:
TThreadID;
FBound, FMapped, FDestroyingWidget, FDrawing, FEnabledOnRune: Boolean;
FNativeThemeSet, FNativeDark, FPrimaryDown: Boolean;
FFrameCount:
QWord;
FLastError:
string;
FOnError:
TRuneLclSurfaceError;
FOnFrame, FOnCloseRequested: TNotifyEvent;
function GetHostAttached: Boolean;
procedure CheckThread;
procedure Report(const Detail: string);
procedure CancelFrames;
procedure CancelVisibilityRetry;
function EffectivelyVisible: Boolean;
function ReconcileVisibility: Boolean;
procedure ReleaseHierarchy;
procedure WatchHierarchy;
procedure ReadTopMapState;
procedure Schedule;
procedure RenderOnce;
procedure BindOrResize;
procedure DropBinding;
procedure DetachArea;
procedure ThemeChanged;
procedure ReadPreedit(Ended: Boolean);
procedure RememberCommit(const S: UTF8String);
function ConsumeComposition(const Physical: UnicodeString): Boolean;
function RouteNativeWheel(Event: Pointer): Boolean;
procedure ConfigureVisibility(Value: Boolean);
function RoutePointer(Event: Pointer; Kind: Integer): Boolean;
procedure QueueAfter(Milliseconds: Cardinal);
function CanSend: Boolean;
function GetSessionId: QWord;
function GetGeneration: Cardinal;
protected
  /// <summary>Create an owned GtkDrawingArea in the native LCL client container.</summary>
  procedure CreateWnd;
  override;
  /// <summary>Release the bound surface before destroying its borrowed GTK/X11 handles.</summary>
  procedure DestroyWnd;
  override;
  /// <summary>Keep the inner native allocation synchronized with the LCL client size.</summary>
  procedure Resize;
  override;
  /// <summary>Suspend the existing Rune session when this control becomes hidden.</summary>
  procedure VisibleChanged;
  override;
  /// <summary>Reconcile native showing state when the toolkit changes the control hierarchy.</summary>
  procedure CMShowingChanged(var Message: TLMessage);
  message CM_SHOWINGCHANGED;
  /// <summary>Reconcile enabled state, capture and keyboard focus on the next owner-thread frame.</summary>
  procedure EnabledChanged;
  override;
  /// <summary>Notify Rune of keyboard focus; the native LCL control is the only tab stop.</summary>
  procedure DoEnter;
  override;
  /// <summary>End keyboard focus and transient input before LCL moves to a sibling.</summary>
  procedure DoExit;
  override;
  /// <summary>Map physical shortcuts and navigation; ordinary committed text flows separately.</summary>
  procedure KeyDown(var Key: Word; Shift: TShiftState);
  override;
  /// <summary>Forward physical key release without duplicating text or traversal.</summary>
  procedure KeyUp(var Key: Word; Shift: TShiftState);
  override;
  /// <summary>Forward GTK/LCL committed UTF-8 characters, not C0/DEL key messages.</summary>
  procedure UTF8KeyPress(var UTF8Key: TUTF8Char);
  override;
public
  /// <summary>Create an unbound focusable control on the native GUI thread.</summary>
  constructor Create(AOwner: TComponent);
  override;
  /// <summary>Close a live session before native object teardown begins; rejection preserves the control.</summary>
  procedure BeforeDestruction;
  override;
  /// <summary>Close the embedded session before native widget teardown.</summary>
  destructor Destroy;
  override;
  /// <summary>Borrow a prepared Rune host. The surface opens after a nonzero mapped allocation.</summary>
  procedure AttachHost(AHost: PRuneHost);
  /// <summary>Close any active session; only then may the caller free the borrowed host.</summary>
  procedure DetachHost;
  /// <summary>Schedule a redraw after a native application event, on the LCL owner thread.</summary>
  /// <remarks>Equivalent to RequestFrame: it does not synchronously paint, wake a hidden viewport or clear an existing surface error.</remarks>
  procedure RefreshRune;
  /// <summary>Request an on-demand frame on the GUI thread, coalesced with existing paint work.</summary>
  procedure RequestFrame;
  /// <summary>True while a raw host is borrowed, including before realization and during temporary unmap.</summary>
  property HostAttached: Boolean read GetHostAttached;
  /// <summary>Lifetime-local identity of the last successful raw attachment, separate from XID generation.</summary>
  property AttachmentSerial: UInt64 read FAttachmentSerial;
  /// <summary>Cumulative number of frames actually drawn in this control's lifetime; not frame attempts or monitor presents.</summary>
  property DrawnFrames: QWord read FFrameCount;
  /// <summary>Whether a native X11 drawable is bound. This may remain True while it is hidden and drawing no frames.</summary>
  property SurfaceBound: Boolean read FBound;
  /// <summary>Identity of the open session, zero until the first eligible frame opens it and again after DetachHost.</summary>
  property SessionId: QWord read GetSessionId;
  /// <summary>Native surface generation within the session; zero without a session. A new binding after widget recreation changes this value.</summary>
  property Generation: Cardinal read GetGeneration;
  /// <summary>Latched surface error. An empty string means no error has been reported for this attachment, not proof of a first frame.</summary>
  /// <remarks>After correcting the cause, detach and attach again to retry; requesting a frame or reattaching the same live host does not clear the error.</remarks>
  property LastError: string read FLastError;
  /// <summary>Standard LCL notification when the native focus stop is entered.</summary>
  property OnEnter;
  /// <summary>Standard LCL notification when the native focus stop is left.</summary>
  property OnExit;
  /// <summary>Owner-thread notification after an eligible frame call completes. A no-change frame may fire OnFrame without increasing DrawnFrames.</summary>
  property OnFrame: TNotifyEvent read FOnFrame write FOnFrame;
  /// <summary>Posted once on the LCL thread when Rune requests closure. The application chooses whether to close the form.</summary>
  property OnCloseRequested: TNotifyEvent read FOnCloseRequested write FOnCloseRequested;
  /// <summary>Reports native creation, input or painting errors on the LCL thread.</summary>
  property OnSurfaceError: TRuneLclSurfaceError read FOnError write FOnError;
  end;

implementation

uses ctypes, x, xlib, Forms, Graphics, Gtk2Proc, Gtk2Globals, gdk2, RuneErrors;

const
  Gtk = 'libgtk-x11-2.0.so.0';
  Gdk = 'libgdk-x11-2.0.so.0';
  Glib = 'libglib-2.0.so.0';
  GObj = 'libgobject-2.0.so.0';
  PtrMotion = 1;
  PtrDown = 2;
  PtrUp = 3;
  PtrLeave = 4;
  PtrScroll = 5;
  PtrGrabLost = 6;

function gtk_get_current_event: Pointer; cdecl; external Gtk;
function phys_key_unicode(k: cuint): cuint; cdecl; external Gdk name 'gdk_keyval_to_unicode';
procedure drop_gdk_event(E: Pointer); cdecl; external Gdk name 'gdk_event_free';
function gtk_drawing_area_new: Pointer; cdecl; external Gtk;
function gtk_fixed_get_type: NativeUInt; cdecl; external Gtk;
function g_type_check_instance_is_a(obj: Pointer; typ: NativeUInt): LongBool; cdecl; external GObj;
procedure gtk_fixed_put(f, w: Pointer; x, y: cint); cdecl; external Gtk;
procedure gtk_widget_show(w: Pointer); cdecl; external Gtk;
procedure gtk_widget_destroy(w: Pointer); cdecl; external Gtk;
procedure gtk_widget_set_size_request(w: Pointer; sx, sy: cint); cdecl; external Gtk;
procedure gtk_widget_set_app_paintable(w: Pointer; b: LongBool); cdecl; external Gtk;
procedure gtk_widget_set_double_buffered(w: Pointer; b: LongBool); cdecl; external Gtk;
procedure gtk_widget_add_events(w: Pointer; mask: cint); cdecl; external Gtk;
function gtk_widget_get_realized(w: Pointer): LongBool; cdecl; external Gtk;
function parent_widget(w: Pointer): Pointer; cdecl; external Gtk name 'gtk_widget_get_parent';
function gtk_widget_is_toplevel(w: Pointer): LongBool; cdecl; external Gtk;
procedure native_error_push; cdecl; external Gdk name 'gdk_error_trap_push';
function native_error_pop: cint; cdecl; external Gdk name 'gdk_error_trap_pop';
function native_window_state(w: Pointer): cint; cdecl; external Gdk name 'gdk_window_get_state';
function native_viewable(w: Pointer): LongBool; cdecl; external Gdk name 'gdk_window_is_viewable';
function gtk_widget_get_mapped(w: Pointer): LongBool; cdecl; external Gtk;
function gtk_widget_get_has_window(w: Pointer): LongBool; cdecl; external Gtk;
function gtk_widget_get_window(w: Pointer): Pointer; cdecl; external Gtk;
function gtk_widget_get_display(w: Pointer): Pointer; cdecl; external Gtk;
function gtk_widget_get_settings(w: Pointer): Pointer; cdecl; external Gtk;
function gdk_x11_drawable_get_xid(dr: Pointer): culong; cdecl; external Gdk;
function gdk_x11_display_get_xdisplay(d: Pointer): Pointer; cdecl; external Gdk;
function rune_ensure_native(w: Pointer): LongBool; cdecl; external Gdk name 'gdk_window_ensure_native';
procedure rune_drawable_size(w: Pointer; x, y: Pcint); cdecl; external Gdk name 'gdk_drawable_get_size';
function rune_coords(ev: Pointer; x, y: PDouble): LongBool; cdecl; external Gdk name 'gdk_event_get_coords';
function rune_state(ev: Pointer; mask: Pcuint): LongBool; cdecl; external Gdk name 'gdk_event_get_state';
function strong_ref(obj: Pointer): Pointer; cdecl; external GObj name 'g_object_ref';
procedure weak_release(obj: Pointer); cdecl; external GObj name 'g_object_unref';
procedure read_im_preedit(ctx: Pointer; s: PPChar; attr: PPointer; pos: Pcint); cdecl; external Gtk name 'gtk_im_context_get_preedit_string';
procedure free_glib(P: Pointer); cdecl; external Glib name 'g_free';
procedure free_attr(P: Pointer); cdecl; external 'libpango-1.0.so.0' name 'pango_attr_list_unref';
function g_signal_connect_data(obj: Pointer; name: PChar; cb, data, destructorFn: Pointer; flags: cint): culong; cdecl; external GObj;
procedure g_signal_handler_disconnect(obj: Pointer; id: culong); cdecl; external GObj;
function g_idle_add_full(priority: cint; cb, data, destroyFn: Pointer): cuint; cdecl; external Glib;
function g_timeout_add_full(priority: cint; ms: cuint; cb, data, destroyFn: Pointer): cuint; cdecl; external Glib;
function g_source_remove(id: cuint): LongBool; cdecl; external Glib;

type
  PWakeContext = ^TWakeContext;

  TWakeContext = record
    Lock: TRTLCriticalSection;
    Owner: TRuneEmbeddedLclControl;
    Source, Generation: Cardinal;
    Session: QWord;
  end;

function WakeIdle(Data: Pointer): LongBool; cdecl;
var
  C: PWakeContext;
  O: TRuneEmbeddedLclControl;
  S: QWord;
  G: Cardinal;
begin
  Result := False;
  C := PWakeContext(Data);
  EnterCriticalSection(C^.Lock);
  O := C^.Owner;
  S := C^.Session;
  G := C^.Generation;
  C^.Source := 0;
  LeaveCriticalSection(C^.Lock);
  if (O <> nil) and O.FBound and (O.SessionId = S) and (O.Generation = G) then
    O.Schedule;
end;

procedure BridgeWake(Data: Pointer; S: UInt64; G: Cardinal); cdecl;
var
  C: PWakeContext;
begin
  // May run on a foreign worker. Do not access LCL or call back into Rune here.
  C := PWakeContext(Data);
  if C = nil then
    Exit;
  EnterCriticalSection(C^.Lock);
  try
    if C^.Owner = nil then
      Exit;
    C^.Session := S;
    C^.Generation := G;
    if C^.Source = 0 then
      C^.Source := g_idle_add_full(100, @WakeIdle, C, nil);
  finally
    LeaveCriticalSection(C^.Lock)
  end;
end;

function NewWake(O: TRuneEmbeddedLclControl): PWakeContext;
begin
  New(Result);
  FillChar(Result^, SizeOf(Result^), 0);
  InitCriticalSection(Result^.Lock);
  Result^.Owner := O;
end;

procedure ReleaseWake(var Data: Pointer);
var
  C: PWakeContext;
  Id: Cardinal;
begin
  C := PWakeContext(Data);
  if C = nil then
    Exit;
  // Rune has already quiesced all callbacks before unbind/close returns.
  EnterCriticalSection(C^.Lock);
  C^.Owner := nil;
  Id := C^.Source;
  C^.Source := 0;
  LeaveCriticalSection(C^.Lock);
  if Id <> 0 then
    g_source_remove(Id);
  DoneCriticalSection(C^.Lock);
  Dispose(C);
  Data := nil;
end;

function UiIdle(Data: Pointer): LongBool; cdecl;
var
  O: TRuneEmbeddedLclControl;
begin
  Result := False;
  O := TRuneEmbeddedLclControl(Data);
  O.FIdle := 0;
  try
    O.RenderOnce
  except
    on E: Exception do
      O.Report(E.Message)
  end;
end;

function UiTimer(Data: Pointer): LongBool; cdecl;
var
  O: TRuneEmbeddedLclControl;
begin
  Result := False;
  O := TRuneEmbeddedLclControl(Data);
  O.FDelay := 0;
  O.Schedule;
end;

function CloseIdle(Data: Pointer): LongBool; cdecl;
var
  O: TRuneEmbeddedLclControl;
begin
  Result := False;
  O := TRuneEmbeddedLclControl(Data);
  O.FCloseIdle := 0;
  if Assigned(O.FOnCloseRequested) then
  begin
    try
      O.FOnCloseRequested(O)
    except { do not unwind across the GLib callback } end
  end;
end;

procedure TRuneEmbeddedLclControl.CheckThread;
begin
  if GetCurrentThreadID <> FOwnerThread then
    raise ERuneBridgeThreadError.CreateStatus('LCL surface', RUNE_WRONG_THREAD, 'use the LCL GUI thread');
end;

procedure TRuneEmbeddedLclControl.Report(const Detail: string);
begin
  FLastError := Detail;
  CancelFrames;
  if Assigned(FOnError) then
  begin
    try
      FOnError(Self, Detail)
    except { never unwind into GTK } end
  end;
end;

constructor TRuneEmbeddedLclControl.Create(AOwner: TComponent);
begin
  FOwnerThread := GetCurrentThreadId;
  inherited Create(AOwner);
  TabStop := True;
  FScale := 1.0;
end;

function TRuneEmbeddedLclControl.GetHostAttached: Boolean;
begin
  Result := FHost <> nil
end;

procedure TRuneEmbeddedLclControl.BeforeDestruction;
begin
  if FHost <> nil then
    DetachHost;
  inherited
end;

destructor TRuneEmbeddedLclControl.Destroy;
begin
  DetachHost;
  inherited Destroy;
end;

function TRuneEmbeddedLclControl.GetSessionId: QWord;
begin
  if FSession = nil then
    Exit(0);
  Result := FSession.SessionId
end;

function TRuneEmbeddedLclControl.GetGeneration: Cardinal;
begin
  if FSession = nil then
    Exit(0);
  Result := FSession.Generation
end;

procedure TRuneEmbeddedLclControl.CancelFrames;
begin
  if FIdle <> 0 then
  begin
    g_source_remove(FIdle);
    FIdle := 0
  end;
  if FDelay <> 0 then
  begin
    g_source_remove(FDelay);
    FDelay := 0
  end;
end;

function VisibilityRetry(Data: Pointer): LongBool; cdecl;
var
  O: TRuneEmbeddedLclControl;
begin
  Result := False;
  O := TRuneEmbeddedLclControl(Data);
  O.FVisibilityRetry := 0;
  // The desired state may still be hidden: Schedule always reconciles before painting.
  O.Schedule;
end;

procedure TRuneEmbeddedLclControl.CancelVisibilityRetry;
begin
  if FVisibilityRetry <> 0 then
  begin
    g_source_remove(FVisibilityRetry);
    FVisibilityRetry := 0
  end;
  FVisibilityBackoff := 0;
end;

function TRuneEmbeddedLclControl.EffectivelyVisible: Boolean;
var
  W: Pointer;
begin
  Result := False;
  // A nested GtkDrawingArea can remain internally mapped while its LCL parent
  // or native top-level is hidden. GDK's viewable check is cached, not an X round trip.
  if (FArea = nil) or not FMapped or FTopUnmapped or FTopIconified or FDestroyingWidget or (csDestroying in ComponentState) or not IsVisible or not gtk_widget_get_mapped(FArea) then
    Exit;
  W := gtk_widget_get_window(FArea);
  Result := (W <> nil) and native_viewable(W);
end;

function TRuneEmbeddedLclControl.ReconcileVisibility: Boolean;
begin
  Result := EffectivelyVisible;
  if not Result then
  begin
    CancelFrames;
    FPrimaryDown := False;
    FComposing := False;
    FPendingCommit := '';
    FillChar(FKeysDown, SizeOf(FKeysDown), 0);
  end;
  if not FBound or (FVisibilityKnown and (FVisibleOnRune = Result)) then
  begin
    CancelVisibilityRetry;
    Exit
  end;
  if FVisibilityRetry <> 0 then
    Exit(False);
  try
    FSession.SetVisible(Result);
    if Result then
      FSession.SetFocused(Focused and IsEnabled);
    FVisibleOnRune := Result;
    FVisibilityKnown := True;
    FVisibilityBackoff := 0;
  except
    on E: ERuneBridgeBusyError do
    begin
      // Hiding from a Rune event is legal. Stop local input/frames immediately;
      // reconcile on a separate owner-thread source even though redraw is suspended.
      // A nested toolkit loop can run more than once before the native event returns.
      // Keep at most one retry, with a bounded delay; this is not a frame timer.
      FVisibilityKnown := False;
      if FVisibilityBackoff = 0 then
        FVisibilityBackoff := 1
      else if FVisibilityBackoff < 128 then
        FVisibilityBackoff := FVisibilityBackoff * 2;
      FVisibilityRetry := g_timeout_add_full(0, FVisibilityBackoff, @VisibilityRetry, Self, nil);
      Result := False
    end;
    on E: Exception do
    begin
      Report(E.Message);
      Result := False
    end
  end;
end;

procedure TRuneEmbeddedLclControl.Schedule;
begin
  if (FHost = nil) or FDestroyingWidget or (FLastError <> '') then
    Exit;
  // All GTK/GLib wake, expose and timer entry points pass through here.
  // In particular, a custom LCL ancestor can override its visibility calculation.
  try
    if ReconcileVisibility and (FIdle = 0) then
      FIdle := g_idle_add_full(100, @UiIdle, Self, nil);
  except
    on E: Exception do
      Report(E.Message)
  end;
end;

procedure TRuneEmbeddedLclControl.QueueAfter(Milliseconds: Cardinal);
begin
  if FDelay <> 0 then
  begin
    g_source_remove(FDelay);
    FDelay := 0
  end;
  if (Milliseconds = High(Cardinal)) or not EffectivelyVisible then
    Exit;
  if Milliseconds = 0 then
    Milliseconds := 1;
  FDelay := g_timeout_add_full(0, Milliseconds, @UiTimer, Self, nil);
end;

procedure TRuneEmbeddedLclControl.AttachHost(AHost: PRuneHost);
begin
  CheckThread;
  if AHost = nil then
    raise ERuneBridgeInputError.CreateStatus('LCL AttachHost', RUNE_BAD_ARGUMENT, 'a live, prepared Rune host is required');
  if FHost = AHost then
    Exit;
  if FAttachmentSerial = High(UInt64) then
    raise ERuneError.Create('LCL attachment identity exhausted');
  DetachHost;
  FHost := AHost;
  FLastError := '';
  Inc(FAttachmentSerial);
  Schedule;
end;

procedure TRuneEmbeddedLclControl.DetachHost;
begin
  CheckThread;
  CancelFrames;
  CancelVisibilityRetry;
  if Assigned(FSession) then
  begin
    FSession.Close;
    FreeAndNil(FSession)
  end;
  if FCloseIdle <> 0 then
  begin
    g_source_remove(FCloseIdle);
    FCloseIdle := 0
  end;
  FCloseLatched := False;
  FBound := False;
  FVisibilityKnown := False;
  FHost := nil;
  ReleaseWake(FWake);
end;

procedure TRuneEmbeddedLclControl.DropBinding;
begin
  CancelFrames;
  CancelVisibilityRetry;
  if FBound and Assigned(FSession) then
    FSession.Unbind;
  FBound := False;
  FVisibilityKnown := False;
  FPrimaryDown := False;
  FComposing := False;
  FPendingCommit := '';
  FNativeThemeSet := False;
  ReleaseWake(FWake);
end;

procedure TRuneEmbeddedLclControl.RefreshRune;
begin
  CheckThread;
  Schedule
end;

procedure TRuneEmbeddedLclControl.RequestFrame;
begin
  RefreshRune
end;

function TRuneEmbeddedLclControl.CanSend: Boolean;
begin
  Result := FBound and FVisibilityKnown and FVisibleOnRune and (FLastError = '') and EffectivelyVisible and IsEnabled;
end;

procedure TRuneEmbeddedLclControl.BindOrResize;
var
  D, W: Pointer;
  X: culong;
  SX, SY: cint;
  NewScale: Single;
  Native: TRuneEmbedSurfaceV1;
begin
  if (FArea = nil) or (FHost = nil) or not gtk_widget_get_realized(FArea) or not gtk_widget_get_mapped(FArea) then
    Exit;
  W := gtk_widget_get_window(FArea);
  if W = nil then
    Exit;
  rune_drawable_size(W, @SX, @SY);
  if (SX <= 0) or (SY <= 0) or (ClientWidth <= 0) or (ClientHeight <= 0) then
    Exit;
  NewScale := Screen.PixelsPerInch / 96.0;
  if NewScale < 1 then
    NewScale := 1;
  if not FBound then
  begin
    if not gtk_widget_get_has_window(FArea) or not rune_ensure_native(W) then
      raise ERuneError.Create('LCL cannot supply a dedicated native X11 drawable');
    D := gdk_x11_display_get_xdisplay(gtk_widget_get_display(FArea));
    if D = nil then
      raise ERuneError.Create('GTK2 has no live Xlib display connection');
    // The core resolves the drawable's actual X screen from its root on this borrowed connection.
    X := gdk_x11_drawable_get_xid(W);
    Native := RuneEmbedXlib(NativeUInt(D), NativeUInt(X), SX, SY, NewScale);
    FWake := NewWake(Self);
    try
      if FSession = nil then
        FSession := TRuneEmbeddedSession.Create(FHost, Native, @BridgeWake, FWake)
      else
        FSession.Bind(Native, @BridgeWake, FWake);
    except
      ReleaseWake(FWake);
      raise
    end;
    FBound := True;
    FNativeThemeSet := False;
    FEnabledOnRune := IsEnabled;
    FVisibilityKnown := False; // Reconcile the actual state after the native Bind returns.
  end
  else if (FLastW <> Cardinal(SX)) or (FLastH <> Cardinal(SY)) or (FScale <> NewScale) then
    FSession.Resize(SX, SY, NewScale);
  FLastW := SX;
  FLastH := SY;
  FScale := NewScale;
end;

procedure TRuneEmbeddedLclControl.ThemeChanged;
var
  Col: LongWord;
  Dark: Boolean;
begin
  if not FBound then
    Exit;
  Col := LongWord(ColorToRGB(clWindow));
  Dark := (299 * (Col and $ff) + 587 * ((Col shr 8) and $ff) + 114 * ((Col shr 16) and $ff) < 128000);
  if not FNativeThemeSet or (Dark <> FNativeDark) then
  begin
    FSession.SystemThemeChanged(Dark);
    FNativeThemeSet := True;
    FNativeDark := Dark;
  end;
end;

procedure TRuneEmbeddedLclControl.ReadPreedit(Ended: Boolean);
var
  PreeditText: PChar;
  Attrs: Pointer;
  Caret, Offset: cint;
  U: UTF8String;
begin
  if not CanSend or not Focused or (FIMContext = nil) then
    Exit;
  // The LCL input context is shared. Never observe or forward composition from
  // a sibling editor: the user can switch focus while an IM request is pending.
  if (Gtk2Globals.im_context_widget = nil) or (Gtk2Proc.GetNearestLCLObject(Gtk2Globals.im_context_widget) <> Self) then
    Exit;
  if Ended then
  begin
    if FComposing then
    begin
      FComposing := False;
      FSession.IMECancel;
      Schedule
    end;
    Exit
  end;
  PreeditText := nil;
  Attrs := nil;
  Caret := -1;
  try
    read_im_preedit(FIMContext, @PreeditText, @Attrs, @Caret);
    if PreeditText = nil then
      U := ''
    else
      U := UTF8String(PreeditText);
    Offset := -1;
    if (Caret >= 0) and (Caret <= LazUTF8.UTF8Length(U)) then
      Offset := Length(LazUTF8.UTF8Copy(U, 1, Caret));
    if U = '' then
    begin
      if FComposing then
        FSession.IMECancel;
      FComposing := False
    end
    else
    begin
      FComposing := FSession.IMEPreedit(UTF8Decode(U), Offset)
    end;
    Schedule;
  finally
    if Attrs <> nil then
      free_attr(Attrs);
    if PreeditText <> nil then
      free_glib(PreeditText)
  end;
end;

function CurrentGtkKey(out Stamp, Keyval: Cardinal): Boolean;
var
  Event: Pointer;
begin
  Result := False;
  Stamp := 0;
  Keyval := 0;
  Event := gtk_get_current_event;
  if Event = nil then
    Exit;
  try
    if PGdkEvent(Event)^._type <> GDK_KEY_PRESS then
      Exit;
    Stamp := PGdkEventKey(Event)^.time;
    Keyval := PGdkEventKey(Event)^.keyval;
    Result := True;
  finally
    drop_gdk_event(Event)
  end;
end;

procedure TRuneEmbeddedLclControl.RememberCommit(const S: UTF8String);
var
  T: UnicodeString;
  Stamp, Sym: Cardinal;
begin
  if not CanSend or not Focused or (S = '') or (Gtk2Globals.im_context_widget = nil) or (Gtk2Proc.GetNearestLCLObject(Gtk2Globals.im_context_widget) <> Self) then
    Exit;
  T := UTF8Decode(S);
  if (T = '') or (Ord(T[1]) < 32) or (Ord(T[1]) = 127) then
    Exit;
  if CurrentGtkKey(Stamp, Sym) then
  begin
    if (Stamp <> FCommitTime) or (Sym <> FCommitKeyval) then
      FPendingCommit := '';
    FCommitTime := Stamp;
    FCommitKeyval := Sym;
    FPendingCommit := FPendingCommit + T
  end
  else if FSession.CommitText(T) then
    Schedule; // an asynchronous IM commit, not a hardware key
end;

function TRuneEmbeddedLclControl.ConsumeComposition(const Physical: UnicodeString): Boolean;
var
  T: UnicodeString;
  Stamp, Sym: Cardinal;
begin
  Result := False;
  T := FPendingCommit;
  FPendingCommit := '';
  if (T = '') or (T = Physical) or ((Physical = 'Space') and (T = ' ')) then
    Exit;
  // GTK emits 'commit' before LCL KeyDown. A finishing Enter (or other key)
  // can be consumed by Rune, in which case GTK never synthesizes UTF8KeyPress.
  // Deliver only a distinct composed result, with the same native key identity.
  if CurrentGtkKey(Stamp, Sym) and (Stamp = FCommitTime) and (Sym = FCommitKeyval) then
    Result := FSession.CommitText(T);
end;

procedure TRuneEmbeddedLclControl.ConfigureVisibility(Value: Boolean);
begin
  FMapped := Value;
  Schedule
end;

procedure TRuneEmbeddedLclControl.VisibleChanged;
begin
  inherited VisibleChanged;
  if FArea <> nil then
    Schedule
end;

procedure TRuneEmbeddedLclControl.CMShowingChanged(var Message: TLMessage);
begin
  inherited;
  if FArea <> nil then
    Schedule
end;

procedure TRuneEmbeddedLclControl.RenderOnce;
var
  R: TRuneEmbedFrameResult;
begin
  if FDrawing or FDestroyingWidget or (FLastError <> '') or not ReconcileVisibility then
    Exit;
  FDrawing := True;
  try
    BindOrResize;
    if not FBound or not ReconcileVisibility then
      Exit;
    if IsEnabled <> FEnabledOnRune then
    begin
      FEnabledOnRune := IsEnabled;
      if not FEnabledOnRune then
      begin
        FSession.CaptureLost;
        FPrimaryDown := False
      end;
      FSession.SetFocused(Focused and FEnabledOnRune);
    end;
    ThemeChanged;
    R := FSession.Frame;
    if (R.Flags and RUNE_EMBED_DREW) <> 0 then
      Inc(FFrameCount);
    if (R.Flags and RUNE_EMBED_HOST_CLOSE <> 0) and not FCloseLatched then
    begin
      FCloseLatched := True;
      if Assigned(FOnCloseRequested) then
        FCloseIdle := g_idle_add_full(100, @CloseIdle, Self, nil);
    end;
    QueueAfter(R.NextMs);
  finally
    FDrawing := False
  end;
  if Assigned(FOnFrame) then
    FOnFrame(Self);
end;

procedure TRuneEmbeddedLclControl.Resize;
begin
  inherited Resize;
  if Assigned(FArea) then
  begin
    gtk_widget_set_size_request(FArea, ClientWidth, ClientHeight);
    Schedule
  end;
end;

procedure TRuneEmbeddedLclControl.EnabledChanged;
begin
  inherited EnabledChanged;
  Schedule
end;

procedure TRuneEmbeddedLclControl.DoEnter;
begin
  inherited DoEnter;
  if CanSend then
  begin
    FSession.SetFocused(True);
    Schedule
  end
end;

procedure TRuneEmbeddedLclControl.DoExit;
begin
  if FBound and FVisibilityKnown and FVisibleOnRune and EffectivelyVisible then
  begin
    FComposing := False;
    FPendingCommit := '';
    FSession.IMECancel;
    FSession.SetFocused(False);
    FPrimaryDown := False;
    FillChar(FKeysDown, SizeOf(FKeysDown), 0);
    Schedule
  end;
  inherited DoExit
end;

function ShiftFlags(S: TShiftState): Cardinal;
begin
  Result := 0;
  if ssShift in S then
    Result := Result or 1;
  if ssCtrl in S then
    Result := Result or 2;
  if ssAlt in S then
    Result := Result or 4;
  if ssMeta in S then
    Result := Result or 8;
end;

function RuneKey(K: Word): UnicodeString;
var
  E: Pointer;
  U: Cardinal;
  Utf8: TUTF8Char;
begin
  case K of
    VK_TAB:
      Result := 'Tab';
    VK_RETURN:
      Result := 'Enter';
    VK_ESCAPE:
      Result := 'Escape';
    VK_BACK:
      Result := 'Backspace';
    VK_DELETE:
      Result := 'Delete';
    VK_INSERT:
      Result := 'Insert';
    VK_LEFT:
      Result := 'ArrowLeft';
    VK_RIGHT:
      Result := 'ArrowRight';
    VK_UP:
      Result := 'ArrowUp';
    VK_DOWN:
      Result := 'ArrowDown';
    VK_HOME:
      Result := 'Home';
    VK_END:
      Result := 'End';
    VK_PRIOR:
      Result := 'PageUp';
    VK_NEXT:
      Result := 'PageDown';
    VK_SHIFT, VK_LSHIFT, VK_RSHIFT:
      Result := 'Shift';
    VK_CONTROL, VK_LCONTROL, VK_RCONTROL:
      Result := 'Control';
    VK_MENU, VK_LMENU, VK_RMENU:
      Result := 'Alt';
    VK_LWIN, VK_RWIN:
      Result := 'Meta';
    VK_APPS:
      Result := 'ContextMenu';
    VK_PAUSE:
      Result := 'Pause';
    VK_SNAPSHOT:
      Result := 'PrintScreen';
    VK_NUMLOCK:
      Result := 'NumLock';
    VK_SCROLL:
      Result := 'ScrollLock';
    VK_CAPITAL:
      Result := 'CapsLock';
    VK_SPACE:
      Result := 'Space';
    VK_F1 .. VK_F24:
      Result := 'F' + UnicodeString(IntToStr(K - VK_F1 + 1));
  else
    begin
      Result := '';
      E := gtk_get_current_event;
      if E <> nil then
        try
          if PGdkEvent(E)^._type in [GDK_KEY_PRESS, GDK_KEY_RELEASE] then
          begin
            U := phys_key_unicode(PGdkEventKey(E)^.keyval);
            if (U >= 32) and (U <> 127) and (U <= $10ffff) then
            begin
              Utf8 := UnicodeToUTF8(U);
              Result := UTF8Decode(Utf8)
            end
          end
        finally
          drop_gdk_event(E)
        end;
      if (Result = '') and (((K >= $30) and (K <= $39)) or ((K >= $41) and (K <= $5a))) then
        Result := WideChar(K)
    end;
  end
end;

procedure TRuneEmbeddedLclControl.KeyDown(var Key: Word; Shift: TShiftState);
var
  K: UnicodeString;
  M: Cardinal;
  Original: Word;
begin
  inherited KeyDown(Key, Shift);
  if not CanSend or (Key = 0) then
    Exit;
  // Rune handles internal traversal first; an unhandled Tab goes back to LCL.
  // Printable text arrives separately through the GTK/LCL IM path.
  K := RuneKey(Key);
  if ConsumeComposition(K) then
  begin
    Key := 0;
    Schedule;
    Exit
  end;
  if K <> '' then
  begin
    Original := Key;
    M := ShiftFlags(Shift);
    if Original <= 255 then
    begin
      if FKeysDown[Original] then
        M := M or RUNE_EMBED_REPEAT;
      FKeysDown[Original] := True
    end;
    if FSession.KeyDown(K, M) then
      Key := 0;
    Schedule
  end;
end;

procedure TRuneEmbeddedLclControl.KeyUp(var Key: Word; Shift: TShiftState);
var
  K: UnicodeString;
begin
  inherited KeyUp(Key, Shift);
  if not CanSend or (Key = 0) then
    Exit;
  K := RuneKey(Key);
  if Key <= 255 then
    FKeysDown[Key] := False;
  if K <> '' then
  begin
    if FSession.KeyUp(K, ShiftFlags(Shift)) then
      Key := 0;
    Schedule
  end
end;

procedure TRuneEmbeddedLclControl.UTF8KeyPress(var UTF8Key: TUTF8Char);
var
  Txt: UnicodeString;
begin
  inherited UTF8KeyPress(UTF8Key);
  if CanSend and (UTF8Key <> '') then
  begin
    Txt := UTF8Decode(UTF8Key);
    if (Txt <> '') and (Ord(Txt[1]) >= 32) and (Ord(Txt[1]) <> 127) then
    begin
      if FSession.CommitText(Txt) then
        UTF8Key := '';
      Schedule
    end;
  end
end;

{$I RuneEmbeddedLcl.Gtk2.inc}

end.
