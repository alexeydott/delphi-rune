// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbeddedFmx;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$IF NOT (DEFINED(MSWINDOWS) AND DEFINED(CPUX64))}
{$MESSAGE FATAL 'RuneEmbeddedFmx requires Delphi FireMonkey for Windows x64'}
{$ENDIF}

uses System.Classes, Winapi.Windows, FMX.Types, FMX.Controls, FMX.Forms,
  FMX.Controls.Presentation, RuneBridge, RuneEmbeddedWin;

type
  /// <summary>FMX control that hosts a real embedded Rune surface in a toolkit-owned child HWND.</summary>
  /// <remarks>Use Align or Anchors to reserve an opaque, non-overlapping rectangular region. This is not the
  /// TRuneRibbonLayout blueprint: all sibling controls remain actual FMX controls. Clipped/rotated or translucent
  /// FMX overlays are not supported by native child-window airspace. One owner UI thread; keep the supplied Rune
  /// host alive until DetachHost returns. Defer destruction from a synchronous Ribbon callback.</remarks>
  TRuneFmxHost = class(TPresentedControl)
  private
    FAdapter: TRuneEmbeddedWin;
    FAttachmentSerial, FDetachedDraws: UInt64;
    FOnError: TRuneEmbeddedWinError;
    FOnCloseRequested: TNotifyEvent;
    function GetDrawnFrames: UInt64;
    function GetHasDrawnCurrentSurface: Boolean;
    procedure ViewChanged;
    procedure ViewDestroying(AWindow: HWND);
    procedure SetOnError(Value: TRuneEmbeddedWinError);
    procedure SetOnCloseRequested(Value: TNotifyEvent);
  protected
    function DefinePresentationName: string; override;
    procedure DoRootChanged; override;
    procedure Loaded; override;
  public
    /// <summary>Create a native presentation rather than a styled duplicate. No bridge is loaded until AttachHost.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Release the Rune session before FMX starts tearing down the child presentation.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release the adapter after its native surface has detached, then allow FMX to destroy the presentation.</summary>
    destructor Destroy; override;
    /// <summary>Attach an externally owned Rune host containing the tree/Ribbon; attach may wait until the form is visible.</summary>
    procedure AttachHost(AHost: PRuneHost);
    /// <summary>Close and free the embedded session. The caller can now safely free its Rune host.</summary>
    procedure DetachHost;
    /// <summary>Invalidate once after an external owner-side mutation, without polling a hidden or idle form.</summary>
    procedure RequestFrame;
    /// <summary>Current framework-neutral Windows adapter, owned by this component; nil before AttachHost.</summary>
    property Adapter: TRuneEmbeddedWin read FAdapter;
    /// <summary>Lifetime count of explicit Frame calls that actually drew; never a monitor FPS counter.</summary>
    /// <remarks>Read on the UI thread. Retained across native window recreation, detach and reattach.
    /// Compare against a baseline from before (re)binding to detect a draw on the new attachment.</remarks>
    property DrawnFrames: UInt64 read GetDrawnFrames;
    /// <summary>True only after an explicit successful draw for the currently bound, visible native surface at its current physical size and DPI.</summary>
    /// <remarks>Read on the UI thread; this is not a monitor visibility test. Unlike DrawnFrames, readiness is lost on detach,
    /// surface recreation, geometry changes or a rendering fault until the current surface has actually drawn.</remarks>
    property HasDrawnCurrentSurface: Boolean read GetHasDrawnCurrentSurface;
    /// <summary>Monotonic identity of the last successful host attachment; HWND recreation retains it.</summary>
    property AttachmentSerial: UInt64 read FAttachmentSerial;
    /// <summary>Reports asynchronous bridge errors on the form thread without opening a modal exception dialog.</summary>
    property OnHostError: TRuneEmbeddedWinError read FOnError write SetOnError;
    /// <summary>Called when Rune asks the owning application to close; the component never closes the form itself.</summary>
    property OnCloseRequested: TNotifyEvent read FOnCloseRequested write SetOnCloseRequested;
  end;

  /// <summary>Opt in to a GDI+ FireMonkey parent before Application.Initialize, leaving the Rune child GPU-rendered.</summary>
  /// <remarks>This intentionally changes global FMX canvas policy for this process. Call it only from the application's
  /// startup code. The default legacy Direct2D parent can lose its scene-painted controls beside an active Rune child.</remarks>
procedure ConfigureRuneFmxHostCanvas;

implementation

uses System.SysUtils, Winapi.Messages, FMX.Platform.Win, FMX.Presentation.Win,
  FMX.Presentation.Factory, FMX.Graphics, RuneErrors;

type
  TRuneFmxPresentation = class(TWinPresentation)
  private
    procedure WMWindowPosChanged(var M: TWMWindowPosChanged); message WM_WINDOWPOSCHANGED;
    procedure WMShow(var M: TWMShowWindow); message WM_SHOWWINDOW;
    procedure WMPaint(var M: TWMPaint); message WM_PAINT;
    procedure WMErase(var M: TMessage); message WM_ERASEBKGND;
  protected
    procedure DestroyHandle; override;
  end;

procedure ConfigureRuneFmxHostCanvas;
begin
  GlobalUseDirect2D := False;
  GlobalUseGPUCanvas := False;
end;

procedure TRuneFmxPresentation.WMWindowPosChanged(var M: TWMWindowPosChanged);
begin
  inherited;
  if HandleAllocated and (Control is TRuneFmxHost) then
    TRuneFmxHost(Control).ViewChanged;
end;

procedure TRuneFmxPresentation.WMShow(var M: TWMShowWindow);
begin
  inherited;
  if HandleAllocated and (Control is TRuneFmxHost) then
    TRuneFmxHost(Control).ViewChanged;
end;

procedure TRuneFmxPresentation.WMPaint(var M: TWMPaint);
var
  P: TPaintStruct;
begin
  // If bound, RuneEmbeddedWin's subclass already intercepted this paint.
  // Before binding there is deliberately no synthetic renderer or GDI background.
  BeginPaint(Handle, P);
  EndPaint(Handle, P);
  M.Result := 0;
  if Control is TRuneFmxHost then
    TRuneFmxHost(Control).ViewChanged;
end;

procedure TRuneFmxPresentation.WMErase(var M: TMessage);
begin
  M.Result := 1
end;

procedure TRuneFmxPresentation.DestroyHandle;
begin
  if HandleAllocated and (Control is TRuneFmxHost) then
    TRuneFmxHost(Control).ViewDestroying(Handle);
  inherited;
end;

constructor TRuneFmxHost.Create(AOwner: TComponent);
begin
  inherited;
  ControlType := FMX.Controls.TControlType.Platform;
  CanFocus := True;
  TabStop := True;
end;

procedure TRuneFmxHost.BeforeDestruction;
begin
  if FAdapter <> nil then
    FAdapter.Close;
  inherited;
end;

destructor TRuneFmxHost.Destroy;
begin
  FreeAndNil(FAdapter);
  inherited;
end;

function TRuneFmxHost.DefinePresentationName: string;
begin
  Result := TPresentationProxyFactory.GeneratePresentationName(TRuneFmxHost, FMX.Controls.TControlType.Platform);
end;

procedure TRuneFmxHost.ViewChanged;
var
  P: TRuneFmxPresentation;
  Wnd, ParentWnd: HWND;
begin
  if (FAdapter = nil) or (csDestroying in ComponentState) or (csDesigning in ComponentState) or not(Presentation is TRuneFmxPresentation) then
    Exit;
  P := TRuneFmxPresentation(Presentation);
  if (P.Form = nil) or not P.HandleAllocated then
    Exit;
  Wnd := P.Handle;
  ParentWnd := WindowHandleToPlatform(P.Form.Handle).Wnd;
  // Stock FMX may temporarily park an HWND under an invisible container. Never attach Rune to it.
  if (ParentWnd = 0) or not Winapi.Windows.IsChild(ParentWnd, Wnd) then
    Exit;
  if (FAdapter.Child <> Wnd) then
    FAdapter.Bind(Wnd);
end;

procedure TRuneFmxHost.ViewDestroying(AWindow: HWND);
begin
  if (FAdapter <> nil) and (FAdapter.Child = AWindow) then
    FAdapter.Unbind;
end;

procedure TRuneFmxHost.DoRootChanged;
begin
  if FAdapter <> nil then
    FAdapter.Unbind;
  inherited;
  ViewChanged;
end;

procedure TRuneFmxHost.Loaded;
begin
  inherited;
  ViewChanged
end;

procedure TRuneFmxHost.AttachHost(AHost: PRuneHost);
var
  Actual: TCanvas;
  Kind, Original: TClass;
begin
  if AHost = nil then
    raise EArgumentNilException.Create('AHost');
  if FAdapter <> nil then
    raise ERuneError.Create('Call DetachHost before attaching another Rune host');
  Actual := Canvas;
  if Actual <> nil then
    Kind := TCanvasClass(Actual.ClassType)
  else
    Kind := TCanvasManager.DefaultCanvas;
  Original := Kind;
  // RAD 23 hides TCanvasGdiPlus in an implementation section; accept derived canvases via the class chain.
  while (Kind <> nil) and not Kind.ClassNameIs('TCanvasGdiPlus') do
    Kind := Kind.ClassParent;
  if (Original <> nil) and (Kind = nil) then
    raise ERuneError.CreateFmt('Unsupported FireMonkey parent canvas %s for an embedded Rune surface. ' + 'Call ConfigureRuneFmxHostCanvas before Application.Initialize to select GDI+.',
      [Original.ClassName]);
  if FAttachmentSerial = High(UInt64) then
    raise ERuneError.Create('No more FMX attachment identities are available');
  FAdapter := TRuneEmbeddedWin.Create(AHost);
  try
    FAdapter.OnError := FOnError;
    FAdapter.OnCloseRequested := FOnCloseRequested;
    ViewChanged;
    Inc(FAttachmentSerial);
  except
    FreeAndNil(FAdapter);
    raise
  end;
end;

procedure TRuneFmxHost.DetachHost;
begin
  if FAdapter = nil then
    Exit;
  FAdapter.Close;
  FDetachedDraws := FDetachedDraws + FAdapter.DrawnFrames;
  FreeAndNil(FAdapter);
end;

function TRuneFmxHost.GetHasDrawnCurrentSurface: Boolean;
begin
  Result := (FAdapter <> nil) and FAdapter.HasDrawnCurrentSurface;
end;

function TRuneFmxHost.GetDrawnFrames: UInt64;
begin
  Result := FDetachedDraws;
  if FAdapter <> nil then
    Result := Result + FAdapter.DrawnFrames;
end;

procedure TRuneFmxHost.RequestFrame;
begin
  if FAdapter <> nil then
    FAdapter.RequestFrame
end;

procedure TRuneFmxHost.SetOnError(Value: TRuneEmbeddedWinError);
begin
  FOnError := Value;
  if FAdapter <> nil then
    FAdapter.OnError := Value
end;

procedure TRuneFmxHost.SetOnCloseRequested(Value: TNotifyEvent);
begin
  FOnCloseRequested := Value;
  if FAdapter <> nil then
    FAdapter.OnCloseRequested := Value
end;

initialization

TPresentationProxyFactory.Current.Register(TRuneFmxHost, FMX.Controls.TControlType.Platform, TWinPresentationProxy<TRuneFmxPresentation>);
RegisterFmxClasses([TRuneFmxHost]);

finalization

TPresentationProxyFactory.Current.Unregister(TRuneFmxHost, FMX.Controls.TControlType.Platform, TWinPresentationProxy<TRuneFmxPresentation>);

end.
