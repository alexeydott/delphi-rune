// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVclRibbonOverlay;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  Winapi.Windows, Winapi.Messages, System.Classes, System.Types, System.SysUtils, Vcl.Controls,
  RuneBridge, RuneEmbedded, RuneEmbeddedVcl, RuneControllerVcl, RuneHostController,
  RuneVclPopupRegion;

type
  /// <summary>Opt-in bounded Win64 Ribbon island with real menu rectangles over native siblings.</summary>
  /// <remarks>Use an empty, full-width top-aligned native layout slot. The presenter owns a
  /// separate borderless sibling HWND, one existing controller binding and its window mask.
  /// The loaded Rune document must contain a Ribbon of the same fixed logical strip height,
  /// top-aligned in a client-sized root (use RuneRibbonOverlayTree). Only plain rectangular
  /// opaque menu portals are supported. Compound/editor collections, Backstage, popovers and
  /// portals beyond the client are not represented by this mode. OnFallback must
  /// be handled by the owner through its explicit alternate UI policy.</remarks>
  TRuneVclRibbonOverlay = class(TComponent)
  private
    FSlot, FClient: TWinControl;
    FController: TRuneHostController;
    FSurface: TRuneVclHost;
    FRegion: TRuneVclPopupRegion;
    FBinding: TRuneVclBinding;
    FStripHeight: Cardinal;
    FModeSession: UInt64;
    FModeGeneration: Cardinal;
    FWitness: TRuneEmbedPopupSnapshotV1;
    FBusy, FClosing, FFailed, FInputAllowed, FDisarmPending: Boolean;
    FFailure: string;
    FOnFallback: TNotifyEvent;
    procedure ClearWitness;
    procedure SetInputAllowed(Value: Boolean);
    procedure FrameReady(Sender: TObject);
    procedure SurfaceError(Sender: TObject; const Text: string);
    procedure BindingError(Sender: TObject; E: Exception);
    procedure SurfaceClose(Sender: TObject);
    procedure Fail(const Text: string);
    function LayoutValid(out Bounds, Strip: TRect): Boolean;
    function ApplyStrip(PopupOpen: Boolean): Boolean;
    procedure HandleCreated;
    procedure HandleDestroying;
    procedure CloseCurrentPopup;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Bind a previously loaded controller to the full-width slot's common native parent.</summary>
    /// <remarks>The controller and layout slot are borrowed. Create before entering the GUI
    /// loop or while the slot is idle; call SyncLayout after form show/resize/DPI changes.
    /// The slot must not contain native interactive controls or be reparented.</remarks>
    constructor Create(AOwner: TComponent; ASlot: TWinControl;
      AController: TRuneHostController; AStripHeightDips: Cardinal; AInputAllowed: Boolean = True); reintroduce;
    /// <summary>Defer destruction if the native region/frame update is active.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Conceal and release the masked surface and its lease before the borrowed controller.</summary>
    destructor Destroy; override;
    /// <summary>Conceal the stale HWND mask before an owner-controlled layout or DPI transition.</summary>
    procedure BeginLayoutChange;
    /// <summary>Recalculate physical client bounds and install a safe strip before showing the island.</summary>
    /// <remarks>Call after the owner's layout settles (e.g. form OnShow, OnResize or DPI
    /// change). Hidden or zero-size slots remain concealed. Input stays disabled until a current
    /// draw and region proof agree. This method does not run the event loop.</remarks>
    procedure SyncLayout;
    /// <summary>From the owner's existing passive message observer, offer queued mouse-down messages.</summary>
    /// <remarks>Does not consume the original message, replay a click, acquire capture or set
    /// focus. Supply real TMsg values before DispatchMessage. The owner retains its existing
    /// Application.OnMessage and should call NotifyDeactivate on host deactivation.</remarks>
    procedure ObserveMessage(const Msg: TMsg);
    /// <summary>Close the current supported menu without focus transfer on native deactivation.</summary>
    procedure NotifyDeactivate;
    /// <summary>Owner permission for input, independent of current renderer readiness.</summary>
    /// <remarks>True by default. False immediately disables native input and retracts the
    /// mask to the strip; any logical popup is canceled in the next safe frame callback.
    /// True requests revalidation, not immediate activation. A current actual draw,
    /// matching binding/physical geometry/region and settled dismissal are required.
    /// Use False at construction while staging a replacement UI; all calls are on the GUI thread.</remarks>
    property InputAllowed: Boolean read FInputAllowed write SetInputAllowed;
    /// <summary>Borrowed native Rune surface. Do not reparent, free or attach another host.</summary>
    property Surface: TRuneVclHost read FSurface;
    /// <summary>True after an unsupported or unsafe presentation; the child is concealed.</summary>
    property Failed: Boolean read FFailed;
    /// <summary>Diagnostic for the explicit fallback policy.</summary>
    property Failure: string read FFailure;
    /// <summary>Owner notification on the GUI thread after the surface is concealed.</summary>
    /// <remarks>Do not destroy the presenter, controller or form from this callback.
    /// Defer the alternate UI transition and teardown to a later owner message.</remarks>
    property OnFallback: TNotifyEvent read FOnFallback write FOnFallback;
  end;

/// <summary>Create a client-sized Rune root with a top-aligned Ribbon of a fixed logical DIP height.</summary>
/// <remarks>Use with a matching VCL layout slot, then import the Ribbon XML into ANodeName.</remarks>
function RuneRibbonOverlayTree(const ANodeName: string; AStripHeightDips: Cardinal): string;

implementation

uses System.Math, RuneErrors, RuneBindingJson;

type
  TMaskedRuneVclHost = class(TRuneVclHost)
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
  end;

procedure TMaskedRuneVclHost.CreateParams(var Params: TCreateParams);
begin
  inherited;
  // Native recreation must never expose an unmasked full-client HWND, even
  // if VCL's Visible property still describes the old, masked control.
  Params.Style := Params.Style and not WS_VISIBLE;
end;

procedure TMaskedRuneVclHost.CreateWnd;
begin
  inherited;
  if Owner is TRuneVclRibbonOverlay then
    TRuneVclRibbonOverlay(Owner).HandleCreated;
end;

procedure TMaskedRuneVclHost.DestroyWnd;
begin
  if Owner is TRuneVclRibbonOverlay then
    TRuneVclRibbonOverlay(Owner).HandleDestroying;
  inherited;
end;

function RuneRibbonOverlayTree(const ANodeName: string; AStripHeightDips: Cardinal): string;
var
  H: string;
begin
  if (ANodeName = '') or (ANodeName = 'RuneRibbonOverlayRoot') or
    (AStripHeightDips = 0) or (AStripHeightDips > 32768) then
    raise ERunePopupRegionError.Create('Invalid Ribbon overlay name or strip height');
  H := UIntToStr(AStripHeightDips);
  Result := '{"kind":"form","name":"RuneRibbonOverlayRoot","w":900,"h":' + H +
    ',"fmx_layout":true,"children":[{"kind":"ribbon","name":' +
    RuneBindingQuote(ANodeName) + ',"align":"top","x":0,"y":0,"w":900,"h":' + H + '}]}';
end;

constructor TRuneVclRibbonOverlay.Create(AOwner: TComponent; ASlot: TWinControl;
  AController: TRuneHostController; AStripHeightDips: Cardinal; AInputAllowed: Boolean);
begin
  inherited Create(AOwner);
  FInputAllowed := AInputAllowed;
  FDisarmPending := not AInputAllowed;
  if (ASlot = nil) or (ASlot.Parent = nil) or (AController = nil) or
    (AStripHeightDips = 0) or (AStripHeightDips > 32768) then
    raise ERunePopupRegionError.Create('A parented slot, controller and positive logical strip height are required');
  if (csDestroying in ASlot.ComponentState) or (csDestroying in ASlot.Parent.ComponentState) or
    (csDestroying in AController.ComponentState) then
    raise ERunePopupRegionError.Create('The slot, parent or controller is being destroyed');
  FSlot := ASlot;
  FClient := ASlot.Parent;
  FController := AController;
  FStripHeight := AStripHeightDips;
  FSlot.FreeNotification(Self);
  FClient.FreeNotification(Self);
  FController.FreeNotification(Self);
  FSurface := TMaskedRuneVclHost.Create(Self);
  FSurface.Parent := FClient;
  FSurface.Align := alNone;
  FSurface.Anchors := [akLeft, akTop];
  FSurface.Visible := False;
  FSurface.Enabled := False;
  FSurface.OnFrameReady := FrameReady;
  FSurface.OnSurfaceError := SurfaceError;
  FSurface.OnCloseRequested := SurfaceClose;
  FRegion := TRuneVclPopupRegion.Create(Self, FSurface);
  SyncLayout;
  if FFailed then
    Exit;
  FBinding := BindRuneVcl(FController, FSurface);
  FBinding.FreeNotification(Self);
  FBinding.WatchErrors(Self, BindingError);
  FSurface.RequestFrame;
end;

procedure TRuneVclRibbonOverlay.BeforeDestruction;
begin
  if FBusy then
    raise ERunePopupRegionError.Create('Defer Ribbon overlay destruction until the current callback returns');
  inherited;
end;

destructor TRuneVclRibbonOverlay.Destroy;
begin
  FClosing := True;
  if FSurface <> nil then
  begin
    FSurface.OnFrameReady := nil;
    FSurface.OnSurfaceError := nil;
    FSurface.OnCloseRequested := nil;
  end;
  if FRegion <> nil then FRegion.Conceal;
  FreeAndNil(FBinding);
  FreeAndNil(FRegion);
  FreeAndNil(FSurface);
  if FSlot <> nil then FSlot.RemoveFreeNotification(Self);
  if FClient <> nil then FClient.RemoveFreeNotification(Self);
  if FController <> nil then FController.RemoveFreeNotification(Self);
  inherited;
end;

procedure TRuneVclRibbonOverlay.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation <> opRemove then Exit;
  if AComponent = FSlot then FSlot := nil;
  if AComponent = FClient then FClient := nil;
  if AComponent = FController then FController := nil;
  if AComponent = FBinding then FBinding := nil;
  if AComponent = FSurface then FSurface := nil;
  if AComponent = FRegion then FRegion := nil;
  if (not FClosing) and ((FSlot = nil) or (FClient = nil) or (FController = nil)) then
  begin
    FFailed := True;
    FFailure := 'The Ribbon overlay owner or controller was removed';
    ClearWitness;
    if (FRegion <> nil) and not FBusy then FRegion.Conceal;
  end;
end;

procedure TRuneVclRibbonOverlay.ClearWitness;
begin
  FWitness := Default(TRuneEmbedPopupSnapshotV1);
end;

procedure TRuneVclRibbonOverlay.SetInputAllowed(Value: Boolean);
begin
  if FClosing or (Value = FInputAllowed) then Exit;
  FInputAllowed := Value;
  if FSurface = nil then Exit;
  // Permission is never an alternate route through the current-surface gate.
  // Disabling must be synchronous, even if a region callback is in progress.
  FSurface.Enabled := False;
  if not Value then
  begin
    FDisarmPending := True;
    if not FBusy and not FFailed and (FRegion <> nil) then
    begin
      FBusy := True;
      try
        try
          ClearWitness;
          if not ApplyStrip(False) then FRegion.Conceal;
        except
          on E: Exception do Fail(E.Message);
        end;
      finally
        FBusy := False;
      end;
    end;
  end
  else if not FBusy and not FFailed then
    SyncLayout;
  // Never enter Rune synchronously from a permission setter: native/controller
  // callbacks can be active. FrameReady will consume the latched dismissal even
  // when the owner immediately allows input again before that frame arrives.
  if not FFailed then FSurface.RequestFrame;
end;

function TRuneVclRibbonOverlay.LayoutValid(out Bounds, Strip: TRect): Boolean;
var
  Dpi: Cardinal;
  H: Integer;
begin
  Bounds := Default(TRect);
  Strip := Default(TRect);
  Result := False;
  if (FSlot = nil) or (FClient = nil) or (FSlot.Parent <> FClient) or
    not FSlot.Showing or not FClient.HandleAllocated then Exit;
  Dpi := GetDpiForWindow(FClient.Handle);
  if Dpi = 0 then Exit;
  H := FClient.ClientHeight - FSlot.Top;
  if (FSlot.Left <> 0) or (FSlot.Width <> FClient.ClientWidth) or
    (FSlot.Top < 0) or (FSlot.Width <= 0) or (H < FSlot.Height) or
    (FSlot.Height <= 0) or (Abs(FSlot.Height - MulDiv(FStripHeight, Dpi, 96)) > 1) then
    Exit;
  Bounds := Rect(0, FSlot.Top, FSlot.Width, FClient.ClientHeight);
  Strip := Rect(0, 0, FSlot.Width, FSlot.Height);
  Result := True;
end;

procedure TRuneVclRibbonOverlay.BeginLayoutChange;
begin
  if FClosing or FFailed or FBusy then Exit;
  FBusy := True;
  try
    ClearWitness;
    if FRegion <> nil then FRegion.Conceal;
    if FSurface <> nil then
    begin
      FSurface.Enabled := False;
      FSurface.Visible := False;
    end;
  finally
    FBusy := False;
  end;
end;

function TRuneVclRibbonOverlay.ApplyStrip(PopupOpen: Boolean): Boolean;
var
  Bounds, Strip: TRect;
  E: TRuneVclPopupExtent;
begin
  Result := (FRegion <> nil) and LayoutValid(Bounds, Strip) and FRegion.ReadExtent(E) and
    (E.Width = Bounds.Width) and (E.Height = Bounds.Height);
  if Result then Result := FRegion.Apply(E, Strip, [], PopupOpen);
end;

procedure TRuneVclRibbonOverlay.SyncLayout;
var
  Bounds, Strip: TRect;
begin
  if FClosing or FFailed or FBusy then Exit;
  if not LayoutValid(Bounds, Strip) then
  begin
    BeginLayoutChange;
    if (FSlot <> nil) and FSlot.Showing then
      Fail('A visible Ribbon overlay slot must fill its parent width and match the logical strip height');
    Exit;
  end;
  if (FSurface.Left = Bounds.Left) and (FSurface.Top = Bounds.Top) and
    (FSurface.Width = Bounds.Width) and (FSurface.Height = Bounds.Height) and
    FRegion.IsCurrent and FSurface.Visible then Exit;
  FBusy := True;
  try
    try
      ClearWitness;
      FSurface.Enabled := False;
      FRegion.Conceal;
      FSurface.Visible := False;
      FSurface.SetBounds(Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height);
      FSurface.HandleNeeded;
      if not ApplyStrip(False) then
      begin
        Fail('The current slot cannot safely fit a masked Ribbon surface');
        Exit;
      end;
      FSurface.Visible := True;
      FSurface.RequestFrame;
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.HandleCreated;
var
  Bounds, Strip: TRect;
begin
  if FClosing or FFailed or FBusy or (FRegion = nil) then Exit;
  FBusy := True;
  try
    ClearWitness;
    FSurface.Enabled := False;
    try
      // Hidden forms/slots obtain native handles lazily before their layout
      // is available; keep the subclass hidden until SyncLayout can mask it.
      if not LayoutValid(Bounds, Strip) then Exit;
      if not ApplyStrip(False) then
      begin
        Fail('Cannot restore a strip-only mask on the recreated HWND');
        Exit;
      end;
      if FSurface.Visible then ShowWindow(FSurface.Handle, SW_SHOWNOACTIVATE);
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.HandleDestroying;
begin
  if not FClosing then FSurface.Enabled := False;
  ClearWitness;
  FModeSession := 0;
  FModeGeneration := 0;
  if (FRegion <> nil) and not FBusy then FRegion.Conceal;
end;

procedure TRuneVclRibbonOverlay.FrameReady(Sender: TObject);
var
  S: TRuneEmbeddedSession;
  Bounds, Strip: TRect;
  E: TRuneVclPopupExtent;
  Snapshot: TRuneEmbedPopupSnapshotV1;
  Rects: TArray<TRect>;
  I: Integer;
begin
  if FClosing or FFailed or FBusy then Exit;
  FBusy := True;
  try
    try
      S := FSurface.Session;
      if S = nil then Exit;
      if not FSurface.HasDrawnCurrentSurface then
      begin
        FSurface.Enabled := False;
        ClearWitness;
        if not ApplyStrip(False) then FRegion.Conceal;
        Exit;
      end;
      if (FModeSession <> S.SessionId) or (FModeGeneration <> S.Generation) then
      begin
        S.EnablePopupGeometry(True);
        FModeSession := S.SessionId;
        FModeGeneration := S.Generation;
      end;
      Snapshot := S.ReadPopupGeometry;
      if Snapshot.Status = RUNE_EMBED_POPUP_UNSUPPORTED then
      begin
        Fail('This Ribbon popup requires a different presentation mode');
        Exit;
      end;
      if not LayoutValid(Bounds, Strip) or not FRegion.ReadExtent(E) or
        (E.Width <> Bounds.Width) or (E.Height <> Bounds.Height) then
      begin
        ClearWitness;
        FSurface.Enabled := False;
        FRegion.Conceal;
        if (FSlot <> nil) and FSlot.Showing then
          Fail('The visible Ribbon slot changed while a frame was being presented');
        Exit;
      end;
      // Paint completion can precede the newest native resize/DPI command.
      // Retain only the strip until the matching physical witness arrives.
      if (Snapshot.WidthPx <> Cardinal(E.Width)) or
        (Snapshot.HeightPx <> Cardinal(E.Height)) or
        (Abs(Snapshot.Scale - E.Dpi / 96.0) > 0.0001) then
      begin
        ClearWitness;
        FSurface.Enabled := False;
        if not FRegion.Apply(E, Strip, [], False) then
          Fail('The Ribbon geometry changed during a region update');
        Exit;
      end;
      if FDisarmPending or not FInputAllowed then
      begin
        FSurface.Enabled := False;
        ClearWitness;
        if not FRegion.Apply(E, Strip, [], False) then
        begin
          Fail('Cannot retract the disarmed Ribbon to its strip');
          Exit;
        end;
        if Snapshot.Popup <> 0 then
        begin
          FDisarmPending := True;
          try
            S.DismissPopup(Snapshot);
          except
            on E: ERuneBridgeError do
              if E.Status <> RUNE_STALE then raise;
          end;
          FSurface.RequestFrame;
          Exit;
        end;
        FDisarmPending := False;
        if not FInputAllowed then Exit;
      end;
      SetLength(Rects, Snapshot.RectCount);
      for I := 0 to High(Rects) do
        Rects[I] := Rect(Snapshot.Rects[I].Left, Snapshot.Rects[I].Top,
          Snapshot.Rects[I].Right, Snapshot.Rects[I].Bottom);
      if not FRegion.Apply(E, Strip, Rects, Snapshot.Popup <> 0) then
      begin
        Fail('The Ribbon region changed while applying a presented snapshot');
        Exit;
      end;
      if not FRegion.IsCurrent or not FSurface.HasDrawnCurrentSurface then
      begin
        FSurface.Enabled := False;
        ClearWitness;
        if not ApplyStrip(False) then FRegion.Conceal;
        Exit;
      end;
      if not FInputAllowed or FDisarmPending then
      begin
        // The owner may disarm in a synchronous native region update.
        FSurface.Enabled := False;
        ClearWitness;
        if not ApplyStrip(False) then FRegion.Conceal;
        FSurface.RequestFrame;
        Exit;
      end;
      FWitness := Snapshot;
      FSurface.Enabled := True;
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.CloseCurrentPopup;
var
  S: TRuneEmbeddedSession;
begin
  if FWitness.Popup <> 0 then
  begin
    S := FSurface.Session;
    if S <> nil then
      try
        S.DismissPopup(FWitness);
      except
        on E: ERuneBridgeError do
          if E.Status <> RUNE_STALE then raise;
      end;
    ClearWitness;
    if not ApplyStrip(False) then FRegion.Conceal;
    FSurface.RequestFrame;
  end;
end;

procedure TRuneVclRibbonOverlay.ObserveMessage(const Msg: TMsg);
begin
  if FClosing or FFailed or FBusy then Exit;
  FBusy := True;
  try
    try
      if FRegion.ObserveOutsideDown(Msg) then CloseCurrentPopup;
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.NotifyDeactivate;
begin
  if FClosing or FFailed or FBusy then Exit;
  FBusy := True;
  try
    try
      CloseCurrentPopup;
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.Fail(const Text: string);
var
  WasBusy: Boolean;
begin
  if FFailed or FClosing then Exit;
  WasBusy := FBusy;
  FBusy := True;
  try
    FFailed := True;
    FFailure := Text;
    ClearWitness;
    if FRegion <> nil then FRegion.Conceal;
    if FSurface <> nil then
    begin
      FSurface.Enabled := False;
      FSurface.Visible := False;
    end;
    if Assigned(FOnFallback) then FOnFallback(Self);
  finally
    FBusy := WasBusy;
  end;
end;

procedure TRuneVclRibbonOverlay.SurfaceError(Sender: TObject; const Text: string);
begin
  Fail(Text);
end;

procedure TRuneVclRibbonOverlay.BindingError(Sender: TObject; E: Exception);
begin
  Fail(E.Message);
end;

procedure TRuneVclRibbonOverlay.SurfaceClose(Sender: TObject);
begin
  Fail('The embedded Ribbon requested close');
end;

end.
