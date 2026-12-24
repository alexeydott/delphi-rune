// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVclPopupRegion;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

{$IF NOT (DEFINED(MSWINDOWS) AND DEFINED(CPUX64))}
  {$MESSAGE FATAL 'The bounded VCL popup region presenter requires Win64'}
{$IFEND}

uses
  Winapi.Windows, Winapi.Messages, System.Classes, System.Types, Vcl.Controls,
  RuneErrors;

const
  /// <summary>The largest root plus nested-menu rectangle count supported by the bounded presenter.</summary>
  RuneVclPopupMaximumRects = 33;

type
  /// <summary>The bounded region cannot be installed or managed safely on the specified child window.</summary>
  ERunePopupRegionError = class(ERuneError);

  /// <summary>Physical child client geometry captured on its native GUI thread, before a region update.</summary>
  /// <remarks>Do not substitute VCL logical coordinates or a cached HWND from a previous attachment.</remarks>
  TRuneVclPopupExtent = record
    Window, ParentWindow: HWND;
    Width, Height: Integer;
    Dpi: Cardinal;
  end;

  /// <summary>Low-level, opt-in rectangular window-region guard for a borderless Rune island.</summary>
  /// <remarks>The caller owns the child, its layout slot, its embedded session and its current
  /// popup/version fence. Create the island as a direct child of the shared native client parent
  /// before attaching Rune. Never reparent a live island. Apply the strip-only region before
  /// showing or expanding the child; the bounded mode never covers a native sibling outside
  /// the strip and supplied popup rectangles. This guard does not open a window, hook global
  /// application events, route Rune clicks, or move focus.</remarks>
  TRuneVclPopupRegion = class(TComponent)
  private
    FChild, FParentControl: TWinControl;
    FThread: Cardinal;
    FExtent: TRuneVclPopupExtent;
    FRects: TArray<TRect>;
    FProofRegion: HRGN;
    FInstalled, FPopupOpen, FApplying, FClosing: Boolean;
    procedure CheckThread;
    function Capture(out Extent: TRuneVclPopupExtent): Boolean;
    procedure ForgetRegion;
    procedure ConcealWindow;
    function NativeRegionMatches(W: HWND): Boolean;
    function SameRects(const Rects: TArray<TRect>): Boolean;
    procedure KeepAboveSiblings(const W: HWND);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Observe a child and its existing direct VCL parent without taking ownership.</summary>
    constructor Create(AOwner: TComponent; AChild: TWinControl); reintroduce;
    /// <summary>Release the guard; an island with an installed region is concealed, never left full-sized and unmasked.</summary>
    destructor Destroy; override;
    /// <summary>Prevent destruction from a synchronous Win32 region-update callback.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Read exact current physical geometry. False means not ready or unsupported.</summary>
    function ReadExtent(out Extent: TRuneVclPopupExtent): Boolean;
    /// <summary>Check that the applied HRGN still matches the current physical HWND and DPI.</summary>
    function IsCurrent: Boolean;
    /// <summary>Apply a strip plus zero to 33 clipped, nonempty popup rectangles to the exact captured child.</summary>
    /// <remarks>All coordinates are physical pixels relative to the borderless child client.
    /// For a pending logical popup pass PopupOpen=True and an empty rectangle list.
    /// False means stale/reentrant geometry; a stale child is concealed and must be recovered
    /// by its owner before it is shown again. Invalid rectangles or Win32 failures raise
    /// ERunePopupRegionError after concealing the guarded child. Identical regions do not
    /// incur another SetWindowRgn. Shadows and rounded/transparent corners are not included:
    /// this path requires rectangular opaque surfaces.</remarks>
    function Apply(const Expected: TRuneVclPopupExtent; const Strip: TRect;
      const PopupRects: array of TRect; PopupOpen: Boolean): Boolean;
    /// <summary>Conceal the guarded native child and invalidate the applied region metadata before layout/DPI changes.</summary>
    /// <remarks>Does not clear the native region or destroy the session. Synchronize the VCL
    /// Visible property in the owner and show again only after installing a valid new strip.</remarks>
    procedure Conceal;
    /// <summary>Whether a real queued pointer-down was delivered to a native sibling outside the current island region.</summary>
    /// <remarks>Call from an existing application message observer, not a synthetic SendMessage
    /// event. Never modifies Msg or consumes/reposts input. A capture owned by Rune or a child
    /// of its HWND prevents this outside-dismiss classification. The owner must check its
    /// current popup token/fence and dismiss that logical gesture separately.</remarks>
    function ObserveOutsideDown(const Msg: TMsg): Boolean;
    /// <summary>True only when the guard has installed a region on the captured child.</summary>
    property Installed: Boolean read FInstalled;
    /// <summary>True when the owner identified a pending or presented menu for that region.</summary>
    property PopupOpen: Boolean read FPopupOpen;
  end;

implementation

uses System.SysUtils;

function SameExtent(const A, B: TRuneVclPopupExtent): Boolean;
begin
  Result := (A.Window = B.Window) and (A.ParentWindow = B.ParentWindow) and
    (A.Width = B.Width) and (A.Height = B.Height) and (A.Dpi = B.Dpi);
end;

function ValidRect(const R: TRect; const E: TRuneVclPopupExtent): Boolean;
begin
  Result := (R.Left >= 0) and (R.Top >= 0) and (R.Right <= E.Width) and
    (R.Bottom <= E.Height) and (R.Left < R.Right) and (R.Top < R.Bottom);
end;

function SameRect(const A, B: TRect): Boolean;
begin
  Result := (A.Left = B.Left) and (A.Top = B.Top) and
    (A.Right = B.Right) and (A.Bottom = B.Bottom);
end;

constructor TRuneVclPopupRegion.Create(AOwner: TComponent; AChild: TWinControl);
begin
  inherited Create(AOwner);
  FThread := GetCurrentThreadId;
  if (AChild = nil) or (AChild.Parent = nil) then
    raise ERunePopupRegionError.Create('A parented embedded child is required');
  if (csDestroying in AChild.ComponentState) or
    (csDestroying in AChild.Parent.ComponentState) then
    raise ERunePopupRegionError.Create('The embedded child or its parent is being destroyed');
  FChild := AChild;
  FParentControl := AChild.Parent;
  FChild.FreeNotification(Self);
  FParentControl.FreeNotification(Self);
end;

procedure TRuneVclPopupRegion.BeforeDestruction;
begin
  CheckThread;
  if FApplying then
    raise ERunePopupRegionError.Create('Defer popup region destruction until the native update finishes');
  inherited;
end;

destructor TRuneVclPopupRegion.Destroy;
begin
  FClosing := True;
  FApplying := True;
  if FInstalled then
    ConcealWindow
  else
    ForgetRegion;
  if FChild <> nil then
    FChild.RemoveFreeNotification(Self);
  if FParentControl <> nil then
    FParentControl.RemoveFreeNotification(Self);
  inherited;
end;

procedure TRuneVclPopupRegion.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation <> opRemove then
    Exit;
  if AComponent = FChild then
    FChild := nil;
  if AComponent = FParentControl then
    FParentControl := nil;
  if (FChild = nil) or (FParentControl = nil) then
    ForgetRegion;
end;

procedure TRuneVclPopupRegion.CheckThread;
begin
  if GetCurrentThreadId <> FThread then
    raise ERunePopupRegionError.Create('Popup regions are owned by their native GUI thread');
end;

function TRuneVclPopupRegion.Capture(out Extent: TRuneVclPopupExtent): Boolean;
var
  W, P: HWND;
  Cli, Win: TRect;
  Origin: TPoint;
  Pid: Cardinal;
begin
  Extent := Default(TRuneVclPopupExtent);
  Result := False;
  if FClosing or (FChild = nil) or (FParentControl = nil) or
    (FChild.Parent <> FParentControl) or
    not FChild.HandleAllocated or not FParentControl.HandleAllocated then
    Exit;
  W := FChild.Handle;
  P := FParentControl.Handle;
  if (GetParent(W) <> P) or
    (GetWindowThreadProcessId(W, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) or
    (GetWindowThreadProcessId(P, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) or
    ((GetWindowLongPtr(W, GWL_STYLE) and WS_CHILD) = 0) or
    ((GetWindowLongPtr(W, GWL_EXSTYLE) and WS_EX_LAYOUTRTL) <> 0) then
    Exit;
  if not GetClientRect(W, Cli) or not GetWindowRect(W, Win) then
    Exit;
  Origin := Point(0, 0);
  if not ClientToScreen(W, Origin) then
    Exit;
  // SetWindowRgn is window-relative. A border or mirrored window needs a
  // different transform and is deliberately unsupported in the first mode.
  if (Origin.X <> Win.Left) or (Origin.Y <> Win.Top) or
    (Cli.Left <> 0) or (Cli.Top <> 0) or
    (Cli.Right <> Win.Right - Win.Left) or (Cli.Bottom <> Win.Bottom - Win.Top) or
    (Cli.Right <= 0) or (Cli.Bottom <= 0) then
    Exit;
  Extent.Window := W;
  Extent.ParentWindow := P;
  Extent.Width := Cli.Right;
  Extent.Height := Cli.Bottom;
  Extent.Dpi := GetDpiForWindow(W);
  Result := Extent.Dpi <> 0;
end;

function TRuneVclPopupRegion.ReadExtent(out Extent: TRuneVclPopupExtent): Boolean;
begin
  CheckThread;
  Result := Capture(Extent);
end;

function TRuneVclPopupRegion.IsCurrent: Boolean;
var
  E: TRuneVclPopupExtent;
begin
  CheckThread;
  Result := FInstalled and not FApplying and Capture(E) and SameExtent(FExtent, E)
    and NativeRegionMatches(E.Window);
end;

procedure TRuneVclPopupRegion.ForgetRegion;
begin
  FInstalled := False;
  FPopupOpen := False;
  FExtent := Default(TRuneVclPopupExtent);
  FRects := nil;
  if FProofRegion <> 0 then
  begin
    DeleteObject(FProofRegion);
    FProofRegion := 0;
  end;
end;

procedure TRuneVclPopupRegion.ConcealWindow;
var
  W: HWND;
  Pid: Cardinal;
begin
  ForgetRegion;
  if (FChild = nil) or not FChild.HandleAllocated then
    Exit;
  W := FChild.Handle;
  if (GetWindowThreadProcessId(W, @Pid) = FThread) and (Pid = GetCurrentProcessId) then
    ShowWindow(W, SW_HIDE);
  // Never SetWindowRgn(W, 0, ...): a full-client HWND would intercept native input.
end;

procedure TRuneVclPopupRegion.Conceal;
begin
  CheckThread;
  if FApplying then
    raise ERunePopupRegionError.Create('Defer conceal until the native region update finishes');
  FApplying := True;
  try
    ConcealWindow;
  finally
    FApplying := False;
  end;
end;

function TRuneVclPopupRegion.SameRects(const Rects: TArray<TRect>): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(FRects) <> Length(Rects) then
    Exit;
  for I := 0 to High(Rects) do
    if not SameRect(FRects[I], Rects[I]) then
      Exit;
  Result := True;
end;

function TRuneVclPopupRegion.NativeRegionMatches(W: HWND): Boolean;
var
  Actual: HRGN;
begin
  Result := False;
  if FProofRegion = 0 then
    Exit;
  Actual := CreateRectRgn(0, 0, 0, 0);
  if Actual = 0 then
    Exit;
  try
    if GetWindowRgn(W, Actual) = ERROR then
      Exit;
    Result := EqualRgn(FProofRegion, Actual);
  finally
    DeleteObject(Actual);
  end;
end;

procedure TRuneVclPopupRegion.KeepAboveSiblings(const W: HWND);
begin
  if GetWindow(W, GW_HWNDPREV) <> 0 then
    if not SetWindowPos(W, HWND_TOP, 0, 0, 0, 0,
      SWP_NOSIZE or SWP_NOMOVE or SWP_NOACTIVATE or SWP_NOOWNERZORDER) then
      raise ERunePopupRegionError.Create('Cannot order the masked embedded child');
end;

function TRuneVclPopupRegion.Apply(const Expected: TRuneVclPopupExtent; const Strip: TRect;
  const PopupRects: array of TRect; PopupOpen: Boolean): Boolean;
var
  Actual: TRuneVclPopupExtent;
  Rects: TArray<TRect>;
  I: Integer;
  R: TRect;
  Region, Extra, Proof: HRGN;
begin
  CheckThread;
  Result := False;
  if FClosing or FApplying then
    Exit;
  FApplying := True;
  try
    try
      if not Capture(Actual) or not SameExtent(Expected, Actual) then
      begin
        ConcealWindow;
        Exit;
      end;
      if (Length(PopupRects) > RuneVclPopupMaximumRects) or
        ((not PopupOpen) and (Length(PopupRects) <> 0)) or not ValidRect(Strip, Actual) then
        raise ERunePopupRegionError.Create('Invalid strip or popup rectangle count');
      SetLength(Rects, Length(PopupRects) + 1);
      Rects[0] := Strip;
      for I := 0 to High(PopupRects) do
      begin
        R := PopupRects[I];
        if not ValidRect(R, Actual) then
          raise ERunePopupRegionError.Create('Popup rectangle exceeds the current physical client');
        Rects[I + 1] := R;
      end;
      if not (FInstalled and SameExtent(FExtent, Actual) and SameRects(Rects)
        and NativeRegionMatches(Actual.Window)) then
      begin
        Region := CreateRectRgn(Strip.Left, Strip.Top, Strip.Right, Strip.Bottom);
        if Region = 0 then
          raise ERunePopupRegionError.Create('Cannot allocate the embedded window region');
        Proof := 0;
        try
          for I := 1 to High(Rects) do
          begin
            R := Rects[I];
            Extra := CreateRectRgn(R.Left, R.Top, R.Right, R.Bottom);
            if Extra = 0 then
              raise ERunePopupRegionError.Create('Cannot allocate a popup rectangle region');
            try
              if CombineRgn(Region, Region, Extra, RGN_OR) = ERROR then
                raise ERunePopupRegionError.Create('Cannot combine popup rectangle regions');
            finally
              DeleteObject(Extra);
            end;
          end;
          // Retain a separate owned proof; Windows owns the transferred HRGN.
          // A re-created or externally changed child must not skip the mask
          // merely because its numeric handle and dimensions happen to match.
          Proof := CreateRectRgn(0, 0, 0, 0);
          if (Proof = 0) or (CombineRgn(Proof, Region, 0, RGN_COPY) = ERROR) then
            raise ERunePopupRegionError.Create('Cannot copy the popup region proof');
          if SetWindowRgn(Actual.Window, Region, True) = 0 then
            raise ERunePopupRegionError.Create('Cannot install the masked embedded region');
          Region := 0; // Windows now owns this HRGN, not the caller.
          if FProofRegion <> 0 then
            DeleteObject(FProofRegion);
          FProofRegion := Proof;
          Proof := 0;
        finally
          if Proof <> 0 then
            DeleteObject(Proof);
          if Region <> 0 then
            DeleteObject(Region);
        end;
      end;
      // SetWindowRgn/SetWindowPos can synchronously deliver size/layout messages.
      // Do not advertise old geometry if the host changed during either call.
      if not Capture(Actual) or not SameExtent(Expected, Actual) then
      begin
        ConcealWindow;
        Exit;
      end;
      KeepAboveSiblings(Actual.Window);
      if not Capture(Actual) or not SameExtent(Expected, Actual) or
        not NativeRegionMatches(Actual.Window) then
      begin
        ConcealWindow;
        Exit;
      end;
      FExtent := Actual;
      FRects := Rects;
      FPopupOpen := PopupOpen;
      FInstalled := True;
      Result := True;
    except
      ConcealWindow;
      raise;
    end;
  finally
    FApplying := False;
  end;
end;

function TRuneVclPopupRegion.ObserveOutsideDown(const Msg: TMsg): Boolean;
var
  Actual: TRuneVclPopupExtent;
  Held: HWND;
  P: TPoint;
  R: TRect;
begin
  CheckThread;
  Result := False;
  if FClosing or FApplying or not FInstalled or not FPopupOpen then
    Exit;
  case Msg.message of
    WM_LBUTTONDOWN, WM_LBUTTONDBLCLK, WM_RBUTTONDOWN, WM_RBUTTONDBLCLK,
    WM_MBUTTONDOWN, WM_MBUTTONDBLCLK, WM_XBUTTONDOWN, WM_XBUTTONDBLCLK,
    WM_NCLBUTTONDOWN, WM_NCLBUTTONDBLCLK, WM_NCRBUTTONDOWN, WM_NCRBUTTONDBLCLK,
    WM_NCMBUTTONDOWN, WM_NCMBUTTONDBLCLK, WM_NCXBUTTONDOWN, WM_NCXBUTTONDBLCLK:
      ;
  else
    Exit;
  end;
  if not Capture(Actual) or not SameExtent(FExtent, Actual) or
    not NativeRegionMatches(Actual.Window) then
  begin
    Conceal;
    Exit;
  end;
  Held := GetCapture;
  // Preserve an in-progress Rune drag even after its pointer leaves the mask.
  if (Held = Actual.Window) or ((Held <> 0) and IsChild(Actual.Window, Held)) then
    Exit;
  if (Msg.hwnd = 0) or (Msg.hwnd = Actual.Window) or
    IsChild(Actual.Window, Msg.hwnd) or
    ((Msg.hwnd <> Actual.ParentWindow) and not IsChild(Actual.ParentWindow, Msg.hwnd)) then
    Exit;
  P := Msg.pt; // the queued Win32 message already carries physical screen coordinates
  if not ScreenToClient(Actual.Window, P) then
    Exit;
  for R in FRects do
    if PtInRect(R, P) then
      Exit;
  Result := True;
end;

end.
