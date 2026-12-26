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
  /// <summary>Owner-thread preflight before the original managed presenter session can close.</summary>
  TRuneVclMenuReleaseCheck = function: Boolean of object;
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
    FBindingObserver: TComponent;
    FStripHeight: Cardinal;
    FOwnerThread: Cardinal;
    FModeSession: UInt64;
    FModeGeneration: Cardinal;
    FWitness, FObservedOutsideFence: TRuneEmbedPopupSnapshotV1;
    FAppliedSourceMask: TRuneAppliedRibbonMask;
    FMaskIncarnation, FSourceAuthorityEpoch: UInt64;
    FBusy, FClosing, FFailed, FInputAllowed, FDisarmPending: Boolean;
    FFailure: string;
    FBindingRequired, FResourcesRetired: Boolean;
    FOnFallback: TNotifyEvent;
    FOnFrameSettled: TNotifyEvent;
    FOnSourceWorkSettled:TNotifyEvent;
    FMenuGuardOwner, FMenuGuardWatch: TComponent;
    FMenuFrameSettled: TNotifyEvent;
    FMenuGuard: TRuneVclMenuReleaseCheck;
    FMenuDisarming, FMenuSurfaceClosed, FMenuCloseAdmitted: Boolean;
    FAfterMenuSurfaceClose: TThreadMethod;
    FClosedMenuFrame: TRuneEmbedPopupSnapshotV1;
    FClosedMenuAttachment, FClosedMenuDraw, FMenuDismissDraw: UInt64;
    function GetManagedMenuTopologyCurrent: Boolean;
    function SameMenuGuard(const Check: TRuneVclMenuReleaseCheck): Boolean;
    procedure ClearMenuGuardFields;
    procedure ForgetRemovedMenuReceiver(Receiver:TComponent);
    procedure RememberClosedMenuFrame(const Snapshot: TRuneEmbedPopupSnapshotV1; Draw: UInt64);
    procedure ClearWitness;
    procedure RetireAppliedSourceMask;
    procedure AdvanceSourceAuthority;
    procedure RecordAppliedSourceMask(const Snapshot: TRuneEmbedPopupSnapshotV1; const Strip: TRect; Window: HWND);
    function TryGetNativeAppliedWitness(out Witness:TRuneEmbedPopupSnapshotV1):Boolean;
    procedure SetInputAllowed(Value: Boolean);
    function GetCallbackActive: Boolean;
    procedure FrameReady(Sender: TObject);
    procedure SurfaceError(Sender: TObject; const Text: string);
    procedure BindingError(Sender: TObject; E: Exception);
    procedure SurfaceClose(Sender: TObject);
    procedure Fail(const Text: string);
    function ResourcesCurrent: Boolean;
    procedure RetirePresentation;
    procedure RetireResource(AComponent: TComponent);
    procedure PostRetirement;
    procedure ConcealRetiredSurface;
    function LayoutValid(out Bounds, Strip: TRect): Boolean;
    function ApplyStrip(PopupOpen: Boolean): Boolean;
    procedure HandleCreated;
    procedure HandleDestroying;
    procedure CloseCurrentPopup(Cause:TRunePopupDismissCause);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Bind a previously loaded controller to the full-width slot's common native parent.</summary>
    /// <remarks>The controller and layout slot are borrowed. Create before entering the GUI
    /// loop or while the slot is idle; call SyncLayout after form show/resize/DPI changes.
    /// The slot must not contain native interactive controls or be reparented.</remarks>
    constructor Create(AOwner: TComponent; ASlot: TWinControl;
      AController: TRuneHostController; AStripHeightDips: Cardinal; AInputAllowed: Boolean = True); reintroduce;
    /// <summary>Refuse synchronous destruction during an overlay, native or controller callback.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Install or remove the exact weak guard for the managed menu transport.</summary>
    procedure InstallMenuReleaseGuard(const Check: TRuneVclMenuReleaseCheck;
      const AfterSurfaceClose: TThreadMethod; const FrameSettled:TNotifyEvent=nil);
    /// <summary>Remove only the guard installed by this exact transport receiver and method.</summary>
    procedure RemoveMenuReleaseGuard(const Check: TRuneVclMenuReleaseCheck);
    /// <summary>Forget only the exact removed managed transport during its actual weak endpoint notification.</summary>
    /// <remarks>Field-only hook revocation and existing local terminal input fence. Never invokes provider code or a synchronous native callback.</remarks>
    procedure ForgetRemovedMenuTransport(const Check:TRuneVclMenuReleaseCheck;
      const FrameSettled:TNotifyEvent);
    /// <summary>Revoke input and request real Drawn settlement for this exact presenter.</summary>
    procedure BeginMenuDisarm(const Check: TRuneVclMenuReleaseCheck);
    /// <summary>Validate a closed popup observed by FrameReady against the current session and bounds.</summary>
    function HasCurrentClosedMenuFrame: Boolean;
    /// <summary>True while the original presentation owns its live slot and controller lease.</summary>
    property ManagedMenuTopologyCurrent: Boolean read GetManagedMenuTopologyCurrent;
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
    /// <summary>True while an overlay update, native embedded call or bound controller callback is active.</summary>
    /// <remarks>Inspect on the owner GUI thread. Do not close, reparent or free the presenter in
    /// this state; schedule the owner transition after the current call returns. A false result is
    /// a preflight, not a disposal lease across message pumping or later callbacks.</remarks>
    property CallbackActive: Boolean read GetCallbackActive;
    /// <summary>Return the last fully applied popup region only while that exact physical witness is still current.</summary>
    /// <remarks>On the owner GUI thread outside a native callback, this rechecks the live HWND, region,
    /// attachment, viewport, token and identical presented rectangles. It never expands a region, enters
    /// the event loop, or treats a pending/hidden popup as presented. A False result must not authorize
    /// a managed menu's Opened acknowledgement.</remarks>
    function TryGetAppliedPopupWitness(out Witness: TRuneEmbedPopupSnapshotV1): Boolean;
    /// <summary>Return the actual acknowledged native strip and any applied popup rectangles.</summary>
    /// <remarks>Outside the native callback on the owning GUI thread only. Popup zero is a genuinely applied contracted strip,
    /// not a pending or merely logical close. Does not move focus, replay input, or grant a source command.</remarks>
    function TryGetAppliedMaskWitness(out Witness: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Recheck a captured applied mask using only local owner/native facts while a known native input step is on stack.</summary>
    /// <remarks>Does not read Rust, run callbacks, or pump. The caller must also retain and recheck its own exact input and target identity.</remarks>
    function MatchesCachedAppliedMask(const Witness: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Capture ordinary source-input permission while the actual native mask is still current.</summary>
    /// <remarks>Internal source-owned adapters only. The later worker claim and exact native input epoch are still required.</remarks>
    function CaptureSourceInputAuthority(out Token: UInt64; out Witness: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Check ordinary source permission after an expected logical portal close, without re-authorizing a different binding.</summary>
    /// <remarks>Does not grant owed close authority after deactivation. A true result is only a local permission preflight.</remarks>
    function SourceInputAuthorityCurrent(Token: UInt64; const Witness: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Borrowed native Rune surface; nil if its native parent has destroyed it.</summary>
    /// <remarks>Do not reparent, free or attach another host. Observe Failure if an endpoint retires.</remarks>
    property Surface: TRuneVclHost read FSurface;
    /// <summary>Borrowed document controller for this exact overlay; nil after retirement.</summary>
    property Controller: TRuneHostController read FController;
    /// <summary>True after an unsupported or unsafe presentation; the child is concealed.</summary>
    property Failed: Boolean read FFailed;
    /// <summary>Diagnostic for the explicit fallback policy.</summary>
    property Failure: string read FFailure;
    /// <summary>Owner notification on the GUI thread after the surface is concealed.</summary>
    /// <remarks>Component-removal notifications mark Failed synchronously and do not invoke this callback.
    /// The owner must inspect Failed after endpoint teardown. Do not destroy the presenter, controller or form from this callback.
    /// Defer the alternate UI transition and teardown to a later owner message.</remarks>
    property OnFallback: TNotifyEvent read FOnFallback write FOnFallback;
    /// <summary>Optional post-only transport after a native frame/region update unwinds.</summary>
    /// <remarks>Use to retry deferred managed-menu presentation checks. Do not claim an offer,
    /// enter Rune, destroy controls, or pump messages from this notification.</remarks>
    property OnFrameSettled: TNotifyEvent read FOnFrameSettled write FOnFrameSettled;
    /// <summary>Internal post-only source receipt cleanup notification, independent of managed menus.</summary>
    /// <remarks>Either an actual frame or actual native stack unwind may post this; never a presentation or action witness.</remarks>
    property OnSourceWorkSettled:TNotifyEvent read FOnSourceWorkSettled write FOnSourceWorkSettled;
    /// <summary>Request exact native stack unwind cleanup even without a subsequent Drawn frame.</summary>
    procedure RequestSourceNativeSettled;
  end;

/// <summary>Create a client-sized Rune root with a top-aligned Ribbon of a fixed logical DIP height.</summary>
/// <remarks>Use with a matching VCL layout slot, then import the Ribbon XML into ANodeName.</remarks>
function RuneRibbonOverlayTree(const ANodeName: string; AStripHeightDips: Cardinal): string;

implementation

uses System.Math, RuneErrors, RuneBindingJson, RuneEmbeddedWin;

const
  WM_RUNE_OVERLAY_RETIRE = WM_APP + $35E;

type
  TBindingRetirementObserver = class(TComponent)
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

  // Ownerless so RTL same-owner notification elision can never erase this
  // independent actual-destruction watch. The overlay owns its disposal
  // explicitly; this observer never frees itself inside Notification.
  TMenuReceiverLifetimeWatch=class(TComponent)
  private
    FOverlay:TRuneVclRibbonOverlay;
    FReceiver:TComponent;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    constructor CreateFor(AOverlay:TRuneVclRibbonOverlay;AReceiver:TComponent);
    destructor Destroy;override;
  end;

  TMaskedRuneVclHost = class(TRuneVclHost)
  protected
    function LocalizesPlainTextKeys:Boolean; override;
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
    procedure WndProc(var Message: TMessage); override;
    function ReadNativeModalMask(const Expected:TRuneAppliedRibbonMask;Full:Boolean;
      out Actual:TRuneAppliedRibbonMask):Boolean;override;
  public
    procedure RetireInput;
    function AckSourceMask(const Mask: TRuneAppliedRibbonMask): Boolean;
    procedure RevokeSourceMask(const Mask: TRuneAppliedRibbonMask);
    function SourceNativeInputEpoch:UInt64;
    function CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;override;
    procedure Close; override;
    procedure RequestSourceSettled;
    procedure PostSourceSettled;
    destructor Destroy; override;
  end;

  TMaskedRuneEmbeddedWin=class(TRuneEmbeddedWin)
  private
    FPresenter:TMaskedRuneVclHost; // exact borrowing owner; destroys adapter first
  protected
    procedure DoSourceNativeSettled;override;
  public
    constructor Create(AHost:PRuneHost;Presenter:TMaskedRuneVclHost);
  end;

constructor TMenuReceiverLifetimeWatch.CreateFor(AOverlay:TRuneVclRibbonOverlay;AReceiver:TComponent);
begin
  inherited Create(nil);
  FOverlay:=AOverlay;FReceiver:=AReceiver;
  FOverlay.FreeNotification(Self);
  FReceiver.FreeNotification(Self)
end;
destructor TMenuReceiverLifetimeWatch.Destroy;
begin
  if FReceiver<>nil then FReceiver.RemoveFreeNotification(Self);
  if FOverlay<>nil then FOverlay.RemoveFreeNotification(Self);
  FReceiver:=nil;FOverlay:=nil;
  inherited
end;
procedure TMenuReceiverLifetimeWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin
  inherited;
  if Operation<>opRemove then Exit;
  if AComponent=FOverlay then FOverlay:=nil
  else if AComponent=FReceiver then
  begin
    FReceiver:=nil;
    if FOverlay<>nil then FOverlay.ForgetRemovedMenuReceiver(AComponent);
  end
end;

constructor TMaskedRuneEmbeddedWin.Create(AHost:PRuneHost;Presenter:TMaskedRuneVclHost);
begin inherited Create(AHost);FPresenter:=Presenter end;

procedure TMaskedRuneEmbeddedWin.DoSourceNativeSettled;
begin if FPresenter<>nil then FPresenter.PostSourceSettled end;

function TMaskedRuneVclHost.CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;
begin Result:=TMaskedRuneEmbeddedWin.Create(AHost,Self) end;

procedure TMaskedRuneVclHost.Close;
var Presenter: TRuneVclRibbonOverlay;
begin
  Presenter := nil;
  if (Owner is TRuneVclRibbonOverlay) and (Session <> nil) then
    Presenter := TRuneVclRibbonOverlay(Owner);
  if (Presenter = nil) or Presenter.FClosing or not Assigned(Presenter.FMenuGuard) then
  begin
    inherited Close;
    Exit;
  end;
  if Presenter.CallbackActive or not Presenter.FMenuGuard() then
    raise ERuneBridgeBusyError.CreateStatus('release managed Ribbon surface', RUNE_BUSY,
      'Call the managed binding BeginRelease and wait for ReleaseReady before closing its surface');
  inherited Close;
  // The exact session is now detached. The binding only retires fields and posts its cleanup.
  Presenter.FMenuSurfaceClosed := True;
  Presenter.RetirePresentation;
  if Assigned(Presenter.FAfterMenuSurfaceClose) then Presenter.FAfterMenuSurfaceClose();
end;

procedure TMaskedRuneVclHost.RequestSourceSettled;
begin RequestNativeSourceSettled end;

procedure TMaskedRuneVclHost.PostSourceSettled;
var Presenter:TRuneVclRibbonOverlay;
begin
  if not (Owner is TRuneVclRibbonOverlay) then Exit;
  Presenter:=TRuneVclRibbonOverlay(Owner);
  if (Presenter.FSurface=Self) and not Presenter.FClosing and Assigned(Presenter.FOnSourceWorkSettled) then
    Presenter.FOnSourceWorkSettled(Presenter)
  // post-only; no native geometry or claim. Even hidden/disarmed/faulted
  // same presenter may settle one exact pending/Finish receipt.
end;

procedure TRuneVclRibbonOverlay.RequestSourceNativeSettled;
begin
  if (FSurface<>nil) and not FClosing then TMaskedRuneVclHost(FSurface).RequestSourceSettled
end;

procedure TBindingRetirementObserver.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (Operation = opRemove) and (Owner is TRuneVclRibbonOverlay) then
    TRuneVclRibbonOverlay(Owner).RetireResource(AComponent);
  inherited;
end;

function TMaskedRuneVclHost.LocalizesPlainTextKeys:Boolean;
begin Result:=True end;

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

procedure TMaskedRuneVclHost.RetireInput;
begin
  RetireNativeInput;
end;

function TMaskedRuneVclHost.ReadNativeModalMask(const Expected:TRuneAppliedRibbonMask;Full:Boolean;
  out Actual:TRuneAppliedRibbonMask):Boolean;
var Presenter:TRuneVclRibbonOverlay;
begin
  Actual:=Default(TRuneAppliedRibbonMask);Result:=False;
  if not (Owner is TRuneVclRibbonOverlay) then Exit;
  Presenter:=TRuneVclRibbonOverlay(Owner);
  if Presenter.FSurface<>Self then Exit;
  if Full then Result:=Presenter.TryGetAppliedMaskWitness(Actual)
  else if Presenter.MatchesCachedAppliedMask(Expected) then begin Actual:=Expected;Result:=True end
end;

function TMaskedRuneVclHost.AckSourceMask(const Mask: TRuneAppliedRibbonMask): Boolean;
begin
  Result:=AcknowledgeNativeRibbonMask(Mask)
end;

procedure TMaskedRuneVclHost.RevokeSourceMask(const Mask: TRuneAppliedRibbonMask);
begin
  QueueNativeRibbonMaskRevoke(Mask)
end;

function TMaskedRuneVclHost.SourceNativeInputEpoch:UInt64;
begin
  Result:=NativeRibbonInputEpoch
end;

destructor TMaskedRuneVclHost.Destroy;
begin
  // Inherited BeforeDestruction has already closed the embedded lease. In
  // VCL a native visual parent destroys child controls even if their Owner
  // is another component. Retire the reference before any inherited teardown.
  if Owner is TRuneVclRibbonOverlay then
    TRuneVclRibbonOverlay(Owner).RetireResource(Self);
  inherited;
end;

procedure TMaskedRuneVclHost.WndProc(var Message: TMessage);
var
  Presenter: TRuneVclRibbonOverlay;
begin
  if Owner is TRuneVclRibbonOverlay then
  begin
    Presenter := TRuneVclRibbonOverlay(Owner);
    if Message.Msg = WM_RUNE_OVERLAY_RETIRE then
    begin
      Presenter.ConcealRetiredSurface;
      Message.Result := 0;
      Exit;
    end;
    // Removal is terminal before the deferred hide can run. Do not route
    // old queued input or allow the stale native mask to claim sibling hits.
    if Presenter.FResourcesRetired then
    begin
      if Message.Msg = WM_NCHITTEST then
      begin
        Message.Result := HTTRANSPARENT;
        Exit;
      end;
      if ((Message.Msg >= WM_MOUSEFIRST) and (Message.Msg <= WM_MOUSELAST)) or
         ((Message.Msg >= WM_KEYFIRST) and (Message.Msg <= WM_KEYLAST)) or
         (Message.Msg = WM_UNICHAR) or (Message.Msg = WM_IME_STARTCOMPOSITION) or
         (Message.Msg = WM_IME_COMPOSITION) or (Message.Msg = WM_IME_ENDCOMPOSITION) or
         (Message.Msg = WM_IME_CHAR) then
      begin
        Message.Result := 0;
        Exit;
      end;
    end;
  end;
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
  FOwnerThread := GetCurrentThreadId;
  FSourceAuthorityEpoch:=1;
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
  // WatchErrors removes its recipient's notification when Close clears the
  // callback. Do not reuse that same notification pair as lifetime evidence.
  FBindingObserver := TBindingRetirementObserver.Create(Self);
  FBinding.FreeNotification(FBindingObserver);
  FBindingRequired := True;
  FBinding.WatchErrors(Self, BindingError);
  FSurface.RequestFrame;
end;

function TRuneVclRibbonOverlay.GetCallbackActive: Boolean;
begin
  Result := FBusy or ((FSurface <> nil) and FSurface.CallbackActive) or
    ((FController <> nil) and FController.CallbackActive);
end;

function TRuneVclRibbonOverlay.GetManagedMenuTopologyCurrent: Boolean;
begin
  Result := not FMenuSurfaceClosed and ResourcesCurrent and (FBinding <> nil) and FBinding.Active;
end;

function TRuneVclRibbonOverlay.SameMenuGuard(const Check: TRuneVclMenuReleaseCheck): Boolean;
begin
  Result := Assigned(Check) and (TMethod(Check).Code = TMethod(FMenuGuard).Code) and
    (TMethod(Check).Data = TMethod(FMenuGuard).Data);
end;

procedure TRuneVclRibbonOverlay.InstallMenuReleaseGuard(const Check: TRuneVclMenuReleaseCheck;
      const AfterSurfaceClose: TThreadMethod;const FrameSettled:TNotifyEvent);
var Receiver: TObject;
begin
  if Assigned(FMenuGuard) or not Assigned(Check) or not Assigned(AfterSurfaceClose) or FMenuSurfaceClosed then
    raise ERuneProtocolError.Create('Managed presenter release guard unavailable');
  Receiver := TObject(TMethod(Check).Data);
  if not (Receiver is TComponent) or (TMethod(AfterSurfaceClose).Data <> Pointer(Receiver)) or
    (Assigned(FrameSettled)and(TMethod(FrameSettled).Data<>Pointer(Receiver)))or
    (csDestroying in TComponent(Receiver).ComponentState) then
    raise ERuneProtocolError.Create('Managed presenter release guard requires a live component');
  // Any old observer is no longer a live guard. Never rely on the owner's
  // component notification list, since renderer and transport may share it.
  FreeAndNil(FMenuGuardWatch);
  FMenuGuardWatch:=TMenuReceiverLifetimeWatch.CreateFor(Self,TComponent(Receiver));
  FMenuGuardOwner := TComponent(Receiver);
  FMenuGuardOwner.FreeNotification(Self);
  FMenuGuard := Check;
  FAfterMenuSurfaceClose := AfterSurfaceClose;
  FMenuFrameSettled:=FrameSettled;
  FMenuDisarming := False;
  FMenuDismissDraw := 0;
  TMaskedRuneVclHost(FSurface).WatchClosedPopupDraws(True);
  FSurface.RequestFrame;
end;

procedure TRuneVclRibbonOverlay.ClearMenuGuardFields;
begin
  // A replacement callback, even on the same component, is not ours.
  if Assigned(FMenuFrameSettled) and
    (TMethod(FOnFrameSettled).Code=TMethod(FMenuFrameSettled).Code)and
    (TMethod(FOnFrameSettled).Data=TMethod(FMenuFrameSettled).Data)then
    FOnFrameSettled:=nil;
  FMenuFrameSettled:=nil;
  FMenuGuard:=nil;FAfterMenuSurfaceClose:=nil;FMenuGuardOwner:=nil
end;

procedure TRuneVclRibbonOverlay.ForgetRemovedMenuReceiver(Receiver:TComponent);
begin
  if (Receiver=nil)or(Receiver<>FMenuGuardOwner)then Exit;
  ClearMenuGuardFields;
  // No weak watch is destroyed while its own notification is on the stack.
  // This also fences the old still-live surface against interim native input.
  RetirePresentation
end;

procedure TRuneVclRibbonOverlay.ForgetRemovedMenuTransport(const Check:TRuneVclMenuReleaseCheck;
  const FrameSettled:TNotifyEvent);
begin
  if not SameMenuGuard(Check)or
    (TMethod(FrameSettled).Code<>TMethod(FMenuFrameSettled).Code)or
    (TMethod(FrameSettled).Data<>TMethod(FMenuFrameSettled).Data)then Exit;
  ForgetRemovedMenuReceiver(FMenuGuardOwner)
end;

procedure TRuneVclRibbonOverlay.RemoveMenuReleaseGuard(const Check: TRuneVclMenuReleaseCheck);
var Receiver:TComponent;
begin
  if not SameMenuGuard(Check) then Exit;
  Receiver:=FMenuGuardOwner;
  ClearMenuGuardFields;
  if Receiver<>nil then Receiver.RemoveFreeNotification(Self);
  FreeAndNil(FMenuGuardWatch);
end;

procedure TRuneVclRibbonOverlay.BeginMenuDisarm(const Check: TRuneVclMenuReleaseCheck);
begin
  if not SameMenuGuard(Check) then
    raise ERuneProtocolError.Create('Managed retirement requires its original presenter');
  if not FMenuDisarming then
  begin
    FMenuDisarming := True;
    if (FWitness.Popup <> 0) or ((FRegion <> nil) and FRegion.PopupOpen) then
    begin
      FClosedMenuAttachment := 0;
      if FSurface <> nil then FMenuDismissDraw := FSurface.DrawnFrames;
    end;
    FDisarmPending := True;
  end;
  SetInputAllowed(False);
  if FSurface <> nil then FSurface.RequestFrame;
end;

procedure TRuneVclRibbonOverlay.RememberClosedMenuFrame(const Snapshot: TRuneEmbedPopupSnapshotV1; Draw: UInt64);
begin
  if (Draw = 0) or (Draw <= FMenuDismissDraw) or (Draw <> FSurface.DrawnFrames) or
    not TMaskedRuneVclHost(FSurface).MatchesClosedPopupDraw(Snapshot) or
    (Snapshot.Status <> RUNE_EMBED_POPUP_CLOSED) or (Snapshot.Popup <> 0) or
    (Snapshot.RectCount <> 0) then Exit;
  FClosedMenuDraw := Draw;
  FClosedMenuFrame := Snapshot;
  FClosedMenuAttachment := FSurface.AttachmentSerial;
end;

function TRuneVclRibbonOverlay.HasCurrentClosedMenuFrame: Boolean;
var S: TRuneEmbeddedSession; Now: TRuneEmbedPopupSnapshotV1; E: TRuneVclPopupExtent;
begin
  Result := False;
  if FClosing or FFailed or FBusy or RuneHostCallbackActive or (FClosedMenuAttachment = 0) or
    not ResourcesCurrent or FSurface.CallbackActive or not FSurface.HasDrawnCurrentSurface or
    (FClosedMenuAttachment <> FSurface.AttachmentSerial) or
    (FClosedMenuDraw <> FSurface.DrawnFrames) or FDisarmPending or
    not FRegion.IsCurrent or FRegion.PopupOpen or not FRegion.ReadExtent(E) then Exit;
  S := FSurface.Session;
  if (S = nil) or (S.SessionId <> FClosedMenuFrame.Session) or
    (S.Generation <> FClosedMenuFrame.Generation) then Exit;
  try
    Now := S.ReadPopupGeometry;
  except
    on X: ERuneBridgeError do
      if (X.Status = RUNE_STALE) or (X.Status = RUNE_BUSY) then Exit else raise;
  end;
  Result := (Now.Status = RUNE_EMBED_POPUP_CLOSED) and (Now.Popup = 0) and (Now.RectCount = 0) and
    (Now.Session = FClosedMenuFrame.Session) and (Now.Generation = FClosedMenuFrame.Generation) and
    (Now.Viewport = FClosedMenuFrame.Viewport) and (Now.Frame = FClosedMenuFrame.Frame) and
    (Now.WidthPx = Cardinal(E.Width)) and (Now.HeightPx = Cardinal(E.Height)) and
    (Abs(Now.Scale - E.Dpi / 96.0) <= 0.0001);
end;

procedure TRuneVclRibbonOverlay.BeforeDestruction;
begin
  FMenuCloseAdmitted:=False;
  if CallbackActive then
    raise ERunePopupRegionError.Create('Defer Ribbon overlay destruction until the current callback returns');
  if Assigned(FMenuGuard) then
  begin
    if not FMenuGuard() then
      raise ERuneBridgeBusyError.CreateStatus('release Ribbon presenter', RUNE_BUSY,
        'Call the managed binding BeginRelease and wait for ReleaseReady before Free');
    FMenuCloseAdmitted:=True;
  end;
  inherited;
end;

destructor TRuneVclRibbonOverlay.Destroy;
begin
  RetireAppliedSourceMask;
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
  // Binding/region/surface teardown actually returned after the exact guard
  // accepted. This is not an arbitrary weak endpoint removal or concealment.
  if FMenuCloseAdmitted and Assigned(FAfterMenuSurfaceClose) then
    FAfterMenuSurfaceClose();
  ClearMenuGuardFields;
  FreeAndNil(FMenuGuardWatch);
  if FSlot <> nil then FSlot.RemoveFreeNotification(Self);
  if FClient <> nil then FClient.RemoveFreeNotification(Self);
  if FController <> nil then FController.RemoveFreeNotification(Self);
  inherited;
end;

procedure TRuneVclRibbonOverlay.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (Operation=opRemove)and(AComponent=FMenuGuardOwner)then
    ForgetRemovedMenuReceiver(AComponent);
  if Operation = opRemove then RetireResource(AComponent);
  inherited;
end;

procedure TRuneVclRibbonOverlay.RetireResource(AComponent: TComponent);
var
  Removed: Boolean;
begin
  if AComponent = nil then Exit;
  Removed := True;
  if AComponent = FSlot then FSlot := nil
  else if AComponent = FClient then FClient := nil
  else if AComponent = FController then FController := nil
  else if AComponent = FBinding then FBinding := nil
  else if AComponent = FBindingObserver then
  begin
    FBindingObserver := nil;
    FBinding := nil; // the surface still owns any surviving native binding
  end
  else if AComponent = FSurface then
  begin
    FSurface := nil;
    FBinding := nil; // the dying child owns and destroys this binding
  end
  else if AComponent = FRegion then FRegion := nil
  else Removed := False;
  if Removed then RetirePresentation;
end;

procedure TRuneVclRibbonOverlay.RetirePresentation;
begin
  if FClosing or FResourcesRetired then Exit;
  FClosedMenuAttachment := 0;
  FResourcesRetired := True;
  RetireAppliedSourceMask;
  FObservedOutsideFence:=Default(TRuneEmbedPopupSnapshotV1);
  // Native Win32 subclass input is intercepted BEFORE the VCL WndProc.
  // Suppress that current adapter synchronously through local fields only.
  if (FSurface <> nil) and not (csDestroying in FSurface.ComponentState) then
    TMaskedRuneVclHost(FSurface).RetireInput;
  FInputAllowed := False;
  FDisarmPending := True;
  if not FFailed then
  begin
    FFailed := True;
    FFailure := 'A Ribbon overlay endpoint was removed';
  end;
  ClearWitness;
  FModeSession := 0;
  FModeGeneration := 0;
  // FreeNotification is inside a component destructor. Do not enter Rune,
  // perform native setters or notify owner code here. A surviving child
  // hides on its next owner-thread message and rejects intervening input.
  PostRetirement;
end;

procedure TRuneVclRibbonOverlay.PostRetirement;
begin
  if (FSurface <> nil) and not (csDestroying in FSurface.ComponentState) and
    FSurface.HandleAllocated then
    PostMessage(FSurface.Handle, WM_RUNE_OVERLAY_RETIRE, 0, 0);
end;

procedure TRuneVclRibbonOverlay.ConcealRetiredSurface;
var
  WasBusy: Boolean;
  Slot: TRuneVclHost;
begin
  if FClosing or not FResourcesRetired or (FSurface = nil) or
    (csDestroying in FSurface.ComponentState) then Exit;
  Slot := FSurface;
  WasBusy := FBusy;
  FBusy := True;
  try
    // Hide the exact still-live HWND even if the owner pumped this message
    // in an outer operation. Never touch a retired child or binding.
    try
      if Slot.HandleAllocated then ShowWindow(Slot.Handle, SW_HIDE);
      if not WasBusy and (FSurface = Slot) and not (csDestroying in Slot.ComponentState) then
      begin
        Slot.Enabled := False;
        if FSurface = Slot then Slot.Visible := False;
      end;
    except
      // Endpoint retirement is already terminal; do not invoke an owner
      // callback or send a secondary failure through the native WndProc.
    end;
  finally
    FBusy := WasBusy;
  end;
end;

function TRuneVclRibbonOverlay.ResourcesCurrent: Boolean;
begin
  Result := False;
  if (FSlot = nil) or (FClient = nil) or (FController = nil) or
    (FSurface = nil) or (FRegion = nil) then Exit;
  if (csDestroying in FSlot.ComponentState) or (csDestroying in FClient.ComponentState) or
    (csDestroying in FController.ComponentState) or (csDestroying in FSurface.ComponentState) or
    (csDestroying in FRegion.ComponentState) then Exit;
  if FBindingRequired then
  begin
    if (FBinding = nil) or (FBindingObserver = nil) then Exit;
    if (csDestroying in FBinding.ComponentState) or (FBinding.Owner <> FSurface) or
      (csDestroying in FBindingObserver.ComponentState) or (FBindingObserver.Owner <> Self) then Exit;
  end;
  Result := (FSlot.Parent = FClient) and (FSurface.Parent = FClient) and
    (FSurface.Owner = Self) and (FRegion.Owner = Self) and not FResourcesRetired;
end;

procedure TRuneVclRibbonOverlay.ClearWitness;
begin
  // A renderer-owned terminal close may still owe a source receipt. Local
  // mask no longer authorizes new physical input, but do not revoke that
  // worker continuation just because its own portal was retracted.
  FWitness := Default(TRuneEmbedPopupSnapshotV1);
  FAppliedSourceMask:=Default(TRuneAppliedRibbonMask);
end;

procedure TRuneVclRibbonOverlay.RetireAppliedSourceMask;
var Old:TRuneAppliedRibbonMask;
begin
  // External invalidation revokes local authority first, even during native
  // reentry or a component destructor. No synchronous Rune call.
  Old:=FAppliedSourceMask;
  FAppliedSourceMask:=Default(TRuneAppliedRibbonMask);
  AdvanceSourceAuthority;
  if (Old.Incarnation<>0) and (FSurface<>nil) and not (csDestroying in FSurface.ComponentState) then
    TMaskedRuneVclHost(FSurface).RevokeSourceMask(Old)
end;

procedure TRuneVclRibbonOverlay.AdvanceSourceAuthority;
begin
  if FSourceAuthorityEpoch<>0 then
  begin
    if FSourceAuthorityEpoch=High(UInt64) then FSourceAuthorityEpoch:=0
    else Inc(FSourceAuthorityEpoch)
  end
end;

function SameAppliedPopupGeometry(const A,B:TRuneEmbedPopupSnapshotV1):Boolean;
var I:Integer;
begin
  Result:=False;
  if (A.Size<>SizeOf(A)) or (B.Size<>SizeOf(B)) or (A.Status<>B.Status) or
    (A.Session<>B.Session) or (A.Generation<>B.Generation) or (A.Viewport<>B.Viewport) or
    (A.Popup<>B.Popup) or (A.WidthPx<>B.WidthPx) or (A.HeightPx<>B.HeightPx) or (A.Scale<>B.Scale) or
    (A.RectCount<>B.RectCount) or (A.RectCount>33) then Exit;
  if not (((A.Status=RUNE_EMBED_POPUP_CLOSED) and (A.Popup=0) and (A.RectCount=0)) or
    ((A.Status=RUNE_EMBED_POPUP_PRESENTED) and (A.Popup<>0) and (A.RectCount>0))) then Exit;
  for I:=0 to Integer(A.RectCount)-1 do
    if not CompareMem(@A.Rects[I],@B.Rects[I],SizeOf(A.Rects[I])) then Exit;
  Result:=True
end;

procedure TRuneVclRibbonOverlay.RecordAppliedSourceMask(const Snapshot:TRuneEmbedPopupSnapshotV1;
  const Strip:TRect;Window:HWND);
var Mask,Old:TRuneAppliedRibbonMask; AuthorityEpoch:UInt64;Accepted:Boolean;
  CurrentBounds,CurrentStrip:TRect;CurrentExtent:TRuneVclPopupExtent;S:TRuneEmbeddedSession;
begin
  AuthorityEpoch:=FSourceAuthorityEpoch;Accepted:=False;
  Old:=FAppliedSourceMask;FAppliedSourceMask:=Default(TRuneAppliedRibbonMask);
  try
  if (FSourceAuthorityEpoch=0) or not ResourcesCurrent or (FSurface.Host=nil) or not FSurface.HandleAllocated or
    (Window=0) or (Window<>FSurface.Handle) or (Snapshot.Frame=0) or
    (Strip.Left<0) or (Strip.Top<0) or (Strip.Right<=Strip.Left) or (Strip.Bottom<=Strip.Top) or
    not SameAppliedPopupGeometry(Snapshot,Snapshot) then Exit;
  Mask:=Default(TRuneAppliedRibbonMask);Mask.Snapshot:=Snapshot;
  Mask.Strip.Left:=Cardinal(Strip.Left);Mask.Strip.Top:=Cardinal(Strip.Top);
  Mask.Strip.Right:=Cardinal(Strip.Right);Mask.Strip.Bottom:=Cardinal(Strip.Bottom);
  Mask.Window:=NativeUInt(Window);Mask.Attachment:=FSurface.AttachmentSerial;
  Mask.InputEpoch:=TMaskedRuneVclHost(FSurface).SourceNativeInputEpoch;
  if Mask.InputEpoch=0 then Exit;
  // Native focus-away/back may preserve all physical coordinates. Do not
  // reauthorize the same prior frame after the changed native input epoch.
  if (Old.Incarnation<>0) and (Old.InputEpoch<>Mask.InputEpoch) and
    (Old.Snapshot.Frame>=Snapshot.Frame) then Exit;
  if (Old.Incarnation<>0) and (Old.Window=Mask.Window) and (Old.Attachment=Mask.Attachment) and
    (Old.InputEpoch=Mask.InputEpoch) and (Old.Snapshot.Frame=Snapshot.Frame) and SameAppliedPopupGeometry(Old.Snapshot,Snapshot) and
    CompareMem(@Old.Strip,@Mask.Strip,SizeOf(Mask.Strip)) then Mask.Incarnation:=Old.Incarnation
  else
  begin
    if FMaskIncarnation=High(UInt64) then Exit;
    Inc(FMaskIncarnation);Mask.Incarnation:=FMaskIncarnation
  end;
  // Only the successful actual HRGN Apply/current Drawn caller gets here.
  // The raw ACK is inert: it never invokes a source owner or pumps messages.
  if not TMaskedRuneVclHost(FSurface).AckSourceMask(Mask) then Exit;
  // ACK is inert, but independently reattest the exact owner and native
  // physical facts after the call. An away/back, disable/enable or native
  // reentrant lifetime transition must not republish its old permission.
  S:=nil;
  if (FSurface<>nil) and not (csDestroying in FSurface.ComponentState) then S:=FSurface.Session;
  if (AuthorityEpoch<>FSourceAuthorityEpoch) or not ResourcesCurrent or not FInputAllowed or FDisarmPending or
    not FSurface.HandleAllocated or (NativeUInt(FSurface.Handle)<>Mask.Window) or
    (FSurface.AttachmentSerial<>Mask.Attachment) or (S=nil) or
    (S.SessionId<>Mask.Snapshot.Session) or (S.Generation<>Mask.Snapshot.Generation) or
    (TMaskedRuneVclHost(FSurface).SourceNativeInputEpoch<>Mask.InputEpoch) or
    not FSurface.HasDrawnCurrentSurface or not LayoutValid(CurrentBounds,CurrentStrip) or
    not FRegion.IsCurrent or not FRegion.ReadExtent(CurrentExtent) or (CurrentExtent.Window<>Window) or
    (CurrentExtent.Width<>CurrentBounds.Width) or (CurrentExtent.Height<>CurrentBounds.Height) or
    (CurrentExtent.Width<>Integer(Mask.Snapshot.WidthPx)) or (CurrentExtent.Height<>Integer(Mask.Snapshot.HeightPx)) or
    (Abs(Mask.Snapshot.Scale-CurrentExtent.Dpi/96.0)>0.0001) or
    (FRegion.PopupOpen<>(Mask.Snapshot.Popup<>0)) or
    (CurrentStrip.Left<>Integer(Mask.Strip.Left)) or (CurrentStrip.Top<>Integer(Mask.Strip.Top)) or
    (CurrentStrip.Right<>Integer(Mask.Strip.Right)) or (CurrentStrip.Bottom<>Integer(Mask.Strip.Bottom)) then
  begin
    if (FSurface<>nil) and not (csDestroying in FSurface.ComponentState) then
      TMaskedRuneVclHost(FSurface).RevokeSourceMask(Mask);
    Exit
  end;
  FAppliedSourceMask:=Mask;
  Accepted:=True;
  finally
    // A genuinely attempted actual physical publication that could not be
    // acknowledged/reverified must not leave an ordinary source permission
    // usable with a stale worker view. The separate owed-close protocol
    // retains only its own exact terminal authority (not this permission).
    if not Accepted then AdvanceSourceAuthority
  end
end;

function TRuneVclRibbonOverlay.MatchesCachedAppliedMask(const Witness:TRuneAppliedRibbonMask):Boolean;
var E:TRuneVclPopupExtent;Bounds,Strip:TRect;S:TRuneEmbeddedSession;
begin
  Result:=False;
  if GetCurrentThreadId<>FOwnerThread then
    raise ERunePopupRegionError.Create('Applied Ribbon mask is owned by its native GUI thread');
  if FClosing or FFailed or FBusy or FDisarmPending or not FInputAllowed or not ResourcesCurrent or
    (FSourceAuthorityEpoch=0) or (Witness.Incarnation=0) or (Witness.Incarnation<>FAppliedSourceMask.Incarnation) or
    (Witness.Window<>FAppliedSourceMask.Window) or (Witness.Attachment<>FAppliedSourceMask.Attachment) or
    (Witness.InputEpoch=0) or (Witness.InputEpoch<>FAppliedSourceMask.InputEpoch) or
    (Witness.InputEpoch<>TMaskedRuneVclHost(FSurface).SourceNativeInputEpoch) or
    (Witness.Snapshot.Frame<>FAppliedSourceMask.Snapshot.Frame) or
    not SameAppliedPopupGeometry(Witness.Snapshot,FAppliedSourceMask.Snapshot) or
    not CompareMem(@Witness.Strip,@FAppliedSourceMask.Strip,SizeOf(Witness.Strip)) then Exit;
  if not FSurface.HandleAllocated or not FSurface.Enabled or not FSurface.Showing or
    not IsWindowVisible(FSurface.Handle) or not IsWindowEnabled(FSurface.Handle) or
    IsIconic(GetAncestor(FSurface.Handle,GA_ROOT)) or (NativeUInt(FSurface.Handle)<>Witness.Window) or
    (FSurface.AttachmentSerial<>Witness.Attachment) then Exit;
  S:=FSurface.Session;
  if (S=nil) or (S.SessionId<>Witness.Snapshot.Session) or (S.Generation<>Witness.Snapshot.Generation) then Exit;
  if not LayoutValid(Bounds,Strip) or not FRegion.IsCurrent or not FRegion.ReadExtent(E) or
    (E.Window<>FSurface.Handle) or (E.Width<>Bounds.Width) or (E.Height<>Bounds.Height) or
    (Witness.Snapshot.WidthPx<>Cardinal(E.Width)) or (Witness.Snapshot.HeightPx<>Cardinal(E.Height)) or
    (Abs(Witness.Snapshot.Scale-E.Dpi/96.0)>0.0001) or
    (FRegion.PopupOpen<>(Witness.Snapshot.Popup<>0)) or
    (Strip.Left<>Integer(Witness.Strip.Left)) or (Strip.Top<>Integer(Witness.Strip.Top)) or
    (Strip.Right<>Integer(Witness.Strip.Right)) or (Strip.Bottom<>Integer(Witness.Strip.Bottom)) then Exit;
  Result:=True
end;

function TRuneVclRibbonOverlay.TryGetAppliedMaskWitness(out Witness:TRuneAppliedRibbonMask):Boolean;
var Captured:TRuneAppliedRibbonMask;Live:TRuneEmbedPopupSnapshotV1;S:TRuneEmbeddedSession;
begin
  Witness:=Default(TRuneAppliedRibbonMask);Result:=False;
  Captured:=FAppliedSourceMask;
  if RuneHostCallbackActive or not MatchesCachedAppliedMask(Captured) or
    FSurface.CallbackActive or not FSurface.HasDrawnCurrentSurface then Exit;
  S:=FSurface.Session;
  try Live:=S.ReadPopupGeometry
  except on X:ERuneBridgeError do
    if (X.Status=RUNE_STALE) or (X.Status=RUNE_BUSY) then Exit else raise
  end;
  if (Live.Frame<Captured.Snapshot.Frame) or not SameAppliedPopupGeometry(Live,Captured.Snapshot) or
    not MatchesCachedAppliedMask(Captured) then Exit;
  // Never promote a newer logical/unapplied frame number to a native witness.
  Witness:=Captured;Result:=True
end;

function TRuneVclRibbonOverlay.CaptureSourceInputAuthority(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean;
var Actual:TRuneAppliedRibbonMask;
begin
  Token:=0;Witness:=Default(TRuneAppliedRibbonMask);Result:=False;
  Actual:=FAppliedSourceMask;
  // Actual source callback may be on the native stack. This is native-only,
  // not a reentrant call to ReadPopupGeometry or HasDrawnCurrentSurface.
  if not MatchesCachedAppliedMask(Actual) or (GetFocus<>FSurface.Handle) then Exit;
  Token:=FSourceAuthorityEpoch;Witness:=Actual;Result:=True
end;

function TRuneVclRibbonOverlay.SourceInputAuthorityCurrent(Token:UInt64;
  const Witness:TRuneAppliedRibbonMask):Boolean;
var S:TRuneEmbeddedSession;E:TRuneVclPopupExtent;Bounds,Strip:TRect;
begin
  Result:=False;
  if GetCurrentThreadId<>FOwnerThread then
    raise ERunePopupRegionError.Create('Source input permission is owned by its native GUI thread');
  if (Token=0) or (Token<>FSourceAuthorityEpoch) or (Witness.Incarnation=0) or FClosing or FFailed or
    FBusy or FDisarmPending or not FInputAllowed or not ResourcesCurrent or RuneHostCallbackActive or FSurface.CallbackActive or
    FController.RibbonSourceNewBusinessBlocked or
    not FSurface.HandleAllocated or not FSurface.Enabled or not FSurface.Showing or
    not IsWindowVisible(FSurface.Handle) or not IsWindowEnabled(FSurface.Handle) or
    (GetFocus<>FSurface.Handle) or (NativeUInt(FSurface.Handle)<>Witness.Window) or
    (FSurface.AttachmentSerial<>Witness.Attachment) or (Witness.InputEpoch=0) or
    (Witness.InputEpoch<>TMaskedRuneVclHost(FSurface).SourceNativeInputEpoch) or
    IsIconic(GetAncestor(FSurface.Handle,GA_ROOT)) then Exit;
  if not LayoutValid(Bounds,Strip) or not FRegion.IsCurrent or not FRegion.ReadExtent(E) or
    (E.Window<>FSurface.Handle) or (E.Width<>Bounds.Width) or (E.Height<>Bounds.Height) or
    (E.Width<>Integer(Witness.Snapshot.WidthPx)) or (E.Height<>Integer(Witness.Snapshot.HeightPx)) or
    (Abs(Witness.Snapshot.Scale-E.Dpi/96.0)>0.0001) or
    not ((Strip.Left=Integer(Witness.Strip.Left)) and (Strip.Top=Integer(Witness.Strip.Top)) and
      (Strip.Right=Integer(Witness.Strip.Right)) and (Strip.Bottom=Integer(Witness.Strip.Bottom))) then Exit;
  S:=FSurface.Session;
  Result:=(S<>nil) and (S.SessionId=Witness.Snapshot.Session) and (S.Generation=Witness.Snapshot.Generation)
  // The worker separately validates exact source/mount/input lineage. A
  // permitted expected portal close may have changed the physical mask.
end;

procedure TRuneVclRibbonOverlay.SetInputAllowed(Value: Boolean);
begin
  if Value and FMenuDisarming then
    raise ERuneBridgeBusyError.CreateStatus('enable retiring Ribbon presenter', RUNE_BUSY);
  if FClosing or FFailed or (Value = FInputAllowed) then Exit;
  FInputAllowed := Value;
  if not Value then RetireAppliedSourceMask;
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
  if not FFailed and (FSurface <> nil) then FSurface.RequestFrame;
end;

function TRuneVclRibbonOverlay.LayoutValid(out Bounds, Strip: TRect): Boolean;
var
  Dpi: Cardinal;
  H: Integer;
begin
  Bounds := Default(TRect);
  Strip := Default(TRect);
  Result := False;
  if not ResourcesCurrent then Exit;
  if not FSlot.Showing or not FClient.HandleAllocated then Exit;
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
  RetireAppliedSourceMask;
  FObservedOutsideFence:=Default(TRuneEmbedPopupSnapshotV1);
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
  if FClosing or FBusy then Exit;
  if FResourcesRetired then begin ConcealRetiredSurface; Exit end;
  if FFailed then Exit;
  if not LayoutValid(Bounds, Strip) then
  begin
    BeginLayoutChange;
    if (FSlot <> nil) and (FClient <> nil) and
      not (csDestroying in FSlot.ComponentState) and not (csDestroying in FClient.ComponentState) and
      FSlot.Showing then
      Fail('A visible Ribbon overlay slot must fill its parent width and match the logical strip height');
    Exit;
  end;
  if (FSurface.Left = Bounds.Left) and (FSurface.Top = Bounds.Top) and
    (FSurface.Width = Bounds.Width) and (FSurface.Height = Bounds.Height) and
    FRegion.IsCurrent and FSurface.Visible then Exit;
  FBusy := True;
  try
    try
      RetireAppliedSourceMask;
      ClearWitness;
      FSurface.Enabled := False;
      FRegion.Conceal;
      FSurface.Visible := False;
      FSurface.SetBounds(Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height);
      if FFailed or not ResourcesCurrent then Exit;
      FSurface.HandleNeeded;
      if FFailed or not ResourcesCurrent then Exit;
      if not ApplyStrip(False) then
      begin
        Fail('The current slot cannot safely fit a masked Ribbon surface');
        Exit;
      end;
      if FFailed or not ResourcesCurrent then Exit;
      FSurface.Visible := True;
      if not FFailed and ResourcesCurrent then FSurface.RequestFrame;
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
  if FClosing or FFailed or FBusy or not ResourcesCurrent then Exit;
  FBusy := True;
  try
    RetireAppliedSourceMask;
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
      if not FFailed and ResourcesCurrent and FSurface.Visible then ShowWindow(FSurface.Handle, SW_SHOWNOACTIVATE);
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
  end;
end;

procedure TRuneVclRibbonOverlay.HandleDestroying;
begin
  FClosedMenuAttachment := 0;
  RetireAppliedSourceMask;
  if not FClosing and (FSurface <> nil) and
    not (csDestroying in FSurface.ComponentState) then FSurface.Enabled := False;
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
  Draw: UInt64;
begin
  if FClosing or FFailed or FBusy or not ResourcesCurrent or (Sender <> FSurface) then Exit;
  FBusy := True;
  try
    try
      S := FSurface.Session;
      if S = nil then Exit;
      if not FSurface.HasDrawnCurrentSurface then
      begin
        RetireAppliedSourceMask;
        FSurface.Enabled := False;
        ClearWitness;
        if not ApplyStrip(False) then FRegion.Conceal;
        Exit;
      end;
      // FrameReady also follows idle native frame calls. Only a real DREW advances this counter.
      Draw := FSurface.DrawnFrames;
      if FClosedMenuDraw <> Draw then FClosedMenuAttachment := 0;
      if (FModeSession <> S.SessionId) or (FModeGeneration <> S.Generation) then
      begin
        S.EnablePopupGeometry(True);
        FModeSession := S.SessionId;
        FModeGeneration := S.Generation;
      end;
      Snapshot := S.ReadPopupGeometry;
      if (Snapshot.Status <> RUNE_EMBED_POPUP_CLOSED) or (Snapshot.Popup <> 0) then
        FClosedMenuAttachment := 0;
      if Snapshot.Status = RUNE_EMBED_POPUP_UNSUPPORTED then
      begin
        Fail('This Ribbon popup requires a different presentation mode');
        Exit;
      end;
      if not LayoutValid(Bounds, Strip) or not FRegion.ReadExtent(E) or
        (E.Width <> Bounds.Width) or (E.Height <> Bounds.Height) then
      begin
        RetireAppliedSourceMask;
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
        RetireAppliedSourceMask;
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
          FMenuDismissDraw := FSurface.DrawnFrames;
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
        RememberClosedMenuFrame(Snapshot, Draw);
        if not FInputAllowed then Exit;
      end;
      SetLength(Rects, Snapshot.RectCount);
      for I := 0 to High(Rects) do
        Rects[I] := Rect(Snapshot.Rects[I].Left, Snapshot.Rects[I].Top,
          Snapshot.Rects[I].Right, Snapshot.Rects[I].Bottom);
      // Detect an externally replaced/invalid HRGN before repairing it.
      // An old already-exposed frame must never be re-ACKed after concealment.
      if (FAppliedSourceMask.Incarnation<>0) and not FRegion.IsCurrent then
        RetireAppliedSourceMask;
      if not FRegion.Apply(E, Strip, Rects, Snapshot.Popup <> 0) then
      begin
        Fail('The Ribbon region changed while applying a presented snapshot');
        Exit;
      end;
      if FFailed or not ResourcesCurrent then Exit;
      if not FRegion.IsCurrent or not FSurface.HasDrawnCurrentSurface then
      begin
        RetireAppliedSourceMask;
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
      if (FObservedOutsideFence.Popup<>0) and (FObservedOutsideFence.Popup<>Snapshot.Popup) then
        FObservedOutsideFence:=Default(TRuneEmbedPopupSnapshotV1);
      RecordAppliedSourceMask(Snapshot,Strip,E.Window);
      FWitness := Snapshot;
      RememberClosedMenuFrame(Snapshot, Draw);
      FSurface.Enabled := True;
    except
      on E: Exception do Fail(E.Message);
    end;
  finally
    FBusy := False;
    if Assigned(FOnFrameSettled) and not FClosing and not FFailed and ResourcesCurrent then
      FOnFrameSettled(Self); // transport only; still inside native frame notification
    if Assigned(FOnSourceWorkSettled) and not FClosing and not FFailed and ResourcesCurrent then
      FOnSourceWorkSettled(Self); // independently post source receipt; no owner business
  end;
end;

function TRuneVclRibbonOverlay.TryGetNativeAppliedWitness(
  out Witness: TRuneEmbedPopupSnapshotV1): Boolean;
var
  S: TRuneEmbeddedSession;
  E: TRuneVclPopupExtent;
begin
  Witness := Default(TRuneEmbedPopupSnapshotV1);
  Result := False;
  if GetCurrentThreadId <> FOwnerThread then
    raise ERunePopupRegionError.Create('Popup witness is owned by its native GUI thread');
  if FClosing or FFailed or FDisarmPending or not FInputAllowed or
    FBusy or RuneHostCallbackActive or not ResourcesCurrent then Exit;
  if FSurface.CallbackActive then Exit;
  if (FWitness.Status <> RUNE_EMBED_POPUP_PRESENTED) or
    (FWitness.Size <> SizeOf(FWitness)) or (FWitness.Popup = 0) or
    (FWitness.RectCount = 0) or (FWitness.RectCount > 33) then Exit;
  if not FSurface.HandleAllocated or not FSurface.Enabled or
    not FSurface.Showing or not IsWindowVisible(FSurface.Handle) or
    not IsWindowEnabled(FSurface.Handle) or not FSurface.HasDrawnCurrentSurface then Exit;
  S := FSurface.Session;
  if (S = nil) or (S.SessionId <> FModeSession) or
    (S.Generation <> FModeGeneration) or
    (FWitness.Session <> S.SessionId) or (FWitness.Generation <> S.Generation) then Exit;
  if not FRegion.IsCurrent or not FRegion.PopupOpen or
    not FRegion.ReadExtent(E) or (E.Window <> FSurface.Handle) or
    (FWitness.WidthPx <> Cardinal(E.Width)) or
    (FWitness.HeightPx <> Cardinal(E.Height)) or
    (Abs(FWitness.Scale - E.Dpi / 96.0) > 0.0001) then Exit;
  Witness:=FWitness;
  Result:=True;
end;

function TRuneVclRibbonOverlay.TryGetAppliedPopupWitness(out Witness:TRuneEmbedPopupSnapshotV1):Boolean;
var S:TRuneEmbeddedSession; Live:TRuneEmbedPopupSnapshotV1; I:Integer; Applied:TRuneEmbedPopupSnapshotV1;
begin
  Witness:=Default(TRuneEmbedPopupSnapshotV1);Result:=False;
  if not TryGetNativeAppliedWitness(Applied) then Exit;
  S:=FSurface.Session;
  // This is a read-only native query. The application must not infer an
  // applied mask from the result when FrameReady has not installed it yet.
  try
    Live := S.ReadPopupGeometry;
  except
    on X: ERuneBridgeError do
      if (X.Status = RUNE_STALE) or (X.Status = RUNE_BUSY) then Exit
      else raise;
  end;
  if (Live.Status <> RUNE_EMBED_POPUP_PRESENTED) or
    (Live.Size <> SizeOf(Live)) or
    (Live.Generation <> Applied.Generation) or (Live.Session <> Applied.Session) or
    (Live.Viewport <> Applied.Viewport) or (Live.Popup <> Applied.Popup) or
    (Live.Frame < Applied.Frame) or (Live.RectCount <> Applied.RectCount) or
    (Live.WidthPx <> Applied.WidthPx) or (Live.HeightPx <> Applied.HeightPx) or
    (Live.Scale <> Applied.Scale) then Exit;
  for I := 0 to Integer(Applied.RectCount) - 1 do
    if not CompareMem(@Live.Rects[I], @Applied.Rects[I], SizeOf(Live.Rects[I])) then Exit;
  // Return only the frame actually applied to the native region. The live
  // renderer may have advanced, but identical rectangles alone don't certify
  // that an unapplied newer frame is visible.
  Witness := Applied;
  Result := True;
end;

procedure TRuneVclRibbonOverlay.CloseCurrentPopup(Cause:TRunePopupDismissCause);
var
  S: TRuneEmbeddedSession;
  Observed:Boolean;
begin
  if FWitness.Popup <> 0 then
  begin
    S := FSurface.Session;
    Observed:=False;
    if S <> nil then
      try
        if Cause=rpcInvalidated then
        begin
          RetireAppliedSourceMask;
          S.DismissPopup(FWitness)
        end
        else begin
          Observed:=S.DismissPopupObserved(FWitness,Cause);
          if not Observed then
          begin
            RetireAppliedSourceMask;
            S.DismissPopup(FWitness)
          end;
        end;
      except
        on E: ERuneBridgeError do
          if E.Status <> RUNE_STALE then raise;
      end;
    if Observed and (Cause=rpcOutsideObserved) then FObservedOutsideFence:=FWitness
    else FObservedOutsideFence:=Default(TRuneEmbedPopupSnapshotV1);
    ClearWitness;
    if not ApplyStrip(False) then FRegion.Conceal;
    FSurface.RequestFrame;
  end;
end;

procedure TRuneVclRibbonOverlay.ObserveMessage(const Msg: TMsg);
var Observed:Boolean; W:TRuneEmbedPopupSnapshotV1; Cause:TRunePopupDismissCause;
begin
  if FClosing or FFailed or FBusy or not ResourcesCurrent then Exit;
  Observed:=False;
  FBusy:=True;
  try
    try
      Observed:=FRegion.ObserveOutsideDown(Msg);
    except on E:Exception do Fail(E.Message) end;
  finally FBusy:=False end;
  if not Observed or FClosing or FFailed or not ResourcesCurrent then Exit;
  Cause:=rpcInvalidated;
  // Exact physical mask/viewport check outside the presenter busy turn; no
  // native business callback occurs during this read-only attestation.
  try
    if TryGetNativeAppliedWitness(W) then Cause:=rpcOutsideObserved;
    FBusy:=True;
    try CloseCurrentPopup(Cause)
    finally FBusy:=False end;
  except on E:Exception do Fail(E.Message) end;
end;

procedure TRuneVclRibbonOverlay.NotifyDeactivate;
var W:TRuneEmbedPopupSnapshotV1; Cause:TRunePopupDismissCause; S:TRuneEmbeddedSession;
begin
  if FClosing or FFailed or FBusy or not ResourcesCurrent then Exit;
  Cause:=rpcInvalidated;
  // Actual deactivation can follow child WM_KILLFOCUS. The HWND/mask proof
  // remains exact, while Rust requires its one-shot same-terminal gesture
  // retirement witness. Never use this for disable/hide/rebind/layout/fault.
  try
    if TryGetNativeAppliedWitness(W) then Cause:=rpcOwnerDeactivated;
    FBusy:=True;
    try
      if (FWitness.Popup=0) and (FObservedOutsideFence.Popup<>0) then
      begin
        // A later genuine owner deactivation cancels a consumed but not
        // yet claimed outside-close toggle; the earlier dirty close stays owed.
        W:=FObservedOutsideFence;FObservedOutsideFence:=Default(TRuneEmbedPopupSnapshotV1);
        S:=FSurface.Session;
        if (S<>nil) and (S.SessionId=W.Session) and (S.Generation=W.Generation) then
          S.DismissPopupObserved(W,rpcOwnerDeactivated);
      end
      else CloseCurrentPopup(Cause);
    finally FBusy:=False end;
  except on E:Exception do Fail(E.Message) end;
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
    RetireAppliedSourceMask;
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
