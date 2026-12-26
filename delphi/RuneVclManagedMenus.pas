// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVclManagedMenus;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, RuneBridge, RuneErrors,
  RuneManagedMenus, RuneHostController, RuneVclRibbonOverlay, RuneControllerQueue;

type
  /// <summary>Deferred main-thread managed menu delivery for a real bounded VCL Ribbon island.</summary>
  /// <remarks>The presenter and controller remain borrowed. This binding installs one post-only transport
  /// and checks the applied HWND region before acknowledging Opened. BeginRelease on the owner thread
  /// while the original presenter can still draw. Wait for ReleaseReady before replacing either endpoint.</remarks>
  TRuneVclManagedMenuBinding = class(TComponent)
  private
    FOverlay: TRuneVclRibbonOverlay;
    FController: TRuneHostController;
    FMenus: TRuneManagedMenus;
    FWatchedProvider: TRuneManagedMenuProvider;
    FDelivery: IRuneQueuedDelivery;
    FDraining, FAwaiting, FRearm, FInstalled: Boolean;
    FRetiring, FReady, FGuardInstalled, FEndpointLost, FEndpointClosed: Boolean;
    FReleaseSession, FReleaseAttachment: UInt64;
    function SourceGone: Boolean;
    function SameReleaseSession: Boolean;
    function CanRelease: Boolean;
    procedure EndpointLost;
    procedure EndpointClosed;
    procedure CompleteRelease;
    function Attest(const Offer: TRuneManagedMenuOffer): Boolean;
    procedure AfterFrame(Sender: TObject);
    procedure DisconnectTransport;
    procedure Drain;
    procedure Post;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Associate the controller-owned dispatcher with its existing, real VCL overlay.</summary>
    constructor Create(AOwner: TComponent; AController: TRuneHostController;
      AOverlay: TRuneVclRibbonOverlay; const Mount: string; Provider: TRuneManagedMenuProvider); reintroduce;
    /// <summary>Veto destruction during delivery, a pending native offer, or an outstanding original close.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Disarm managed input and asynchronously settle original native close tickets.</summary>
    /// <remarks>Call on the owner thread before reparenting or disposing either endpoint. A request from
    /// an active owner turn fences new work immediately. Completion runs after that turn returns.</remarks>
    procedure BeginRelease;
    /// <summary>True after exact terminal settlement and detachment of this transport.</summary>
    property ReleaseReady: Boolean read FReady;
    /// <summary>Cancel queued transport and detach the witness without destroying the host.</summary>
    destructor Destroy; override;
    /// <summary>Borrow the controller-owned dispatcher and register current declarations with RegisterAt.</summary>
    property Menus: TRuneManagedMenus read FMenus;
  end;

/// <summary>Bind managed Ribbon menus to the existing VCL overlay and its controller.</summary>
function BindRuneVclManagedMenus(AOwner: TComponent; AController: TRuneHostController;
  AOverlay: TRuneVclRibbonOverlay; const Mount: string; Provider: TRuneManagedMenuProvider): TRuneVclManagedMenuBinding;

implementation

function SameMethod(const A,B: TMethod): Boolean;
begin
  Result:=(A.Code=B.Code) and (A.Data=B.Data)
end;

constructor TRuneVclManagedMenuBinding.Create(AOwner: TComponent; AController: TRuneHostController;
  AOverlay: TRuneVclRibbonOverlay; const Mount: string; Provider: TRuneManagedMenuProvider);
begin
  inherited Create(AOwner);
  if (AController=nil) or (AOverlay=nil) or (Provider=nil) or (csDestroying in Provider.ComponentState) or AOverlay.Failed or
    (AOverlay.Controller<>AController) or not AOverlay.ManagedMenuTopologyCurrent or
    (csDestroying in AOverlay.ComponentState) or (csDestroying in AController.ComponentState) then
    raise ERuneProtocolError.Create('Managed VCL menus require a live controller and presenter');
  if Assigned(AOverlay.OnFrameSettled) then
    raise ERuneProtocolError.Create('The VCL presenter already has a frame transport');
  FMenus:=AController.ManagedMenus(Mount,Provider);
  FOverlay:=AOverlay;
  FController:=AController;
  if Assigned(FMenus.OnWake) or Assigned(FMenus.PresentationCheck) then
    raise ERuneProtocolError.Create('Managed menu delivery is already bound');
  FMenus.StartTransport;
  FDelivery:=CreateRuneQueuedDelivery(Drain);
  FWatchedProvider := Provider;
  FWatchedProvider.FreeNotification(Self);
  FMenus.FreeNotification(Self);
  FOverlay.FreeNotification(Self);
  FController.FreeNotification(Self);
  FInstalled:=True;
  try
    FOverlay.InstallMenuReleaseGuard(CanRelease, EndpointClosed, AfterFrame);
    FGuardInstalled := True;
    FMenus.PresentationCheck:=Attest;
    FMenus.OnWake:=FDelivery.SignalHandler;
    FOverlay.OnFrameSettled:=AfterFrame;
  except
    if FGuardInstalled then FOverlay.RemoveMenuReleaseGuard(CanRelease);
    FGuardInstalled := False;
    FMenus.OnWake:=nil;
    FMenus.PresentationCheck:=nil;
    if FDelivery<>nil then FDelivery.Cancel;
    FInstalled:=False;
    raise;
  end;
end;

function TRuneVclManagedMenuBinding.SourceGone: Boolean;
begin
  // Only actual weak removal of the original provider permits abandonment.
  // A lost dispatcher/controller while that provider survives is retained debt.
  Result := (FWatchedProvider=nil) or ((FMenus<>nil)and(FMenus.Provider=nil));
end;

function TRuneVclManagedMenuBinding.SameReleaseSession: Boolean;
begin
  Result := (FMenus<>nil)and(FWatchedProvider<>nil)and(FMenus.Provider=FWatchedProvider)and
    not(csDestroying in FWatchedProvider.ComponentState)and
    (FController<>nil)and not(csDestroying in FController.ComponentState)and
    not(csDestroying in FMenus.ComponentState)and
    (FOverlay <> nil) and (FOverlay.Controller = FController) and
    FOverlay.ManagedMenuTopologyCurrent and (FOverlay.Surface <> nil) and
    (FOverlay.Surface.Session <> nil) and (FOverlay.Surface.Session.Generation <> 0) and
    (FReleaseSession <> 0) and
    (FOverlay.Surface.Session.SessionId = FReleaseSession) and
    (FOverlay.Surface.AttachmentSerial = FReleaseAttachment);
end;

function TRuneVclManagedMenuBinding.CanRelease: Boolean;
begin
  if not FInstalled or FReady or SourceGone then Exit(True);
  if (FMenus=nil)or(FController=nil)or(FMenus.Provider<>FWatchedProvider)or
    (csDestroying in FMenus.ComponentState)or(csDestroying in FController.ComponentState)or
    (csDestroying in FWatchedProvider.ComponentState)then Exit(False);
  if FRetiring or FDraining or FMenus.Active or (FMenus.OutstandingCloses <> 0) then Exit(False);
  // Preserve direct Free for an unused or actually settled, idle transport.
  Result := FMenus.NoPendingOffer and (not FMenus.HasServedRequest or
    ((FOverlay <> nil) and FOverlay.HasCurrentClosedMenuFrame));
end;

procedure TRuneVclManagedMenuBinding.EndpointLost;
var Witness: TRuneMenuPresentationCheck;
begin
  if not FInstalled then Exit;
  FEndpointLost := True;
  FRetiring := True;
  FAwaiting := False;
  Witness := Attest;
  // Field-only cancellation on the exact dispatcher. No native poll or provider method here.
  if (FMenus <> nil) and not (csDestroying in FMenus.ComponentState) and
    SameMethod(TMethod(FMenus.PresentationCheck), TMethod(Witness)) then
    FMenus.BeginTerminalDrain(Witness, nil);
  Post;
end;

procedure TRuneVclManagedMenuBinding.EndpointClosed;
begin
  // Only the original presenter's success callback after an admitted native
  // close may record this. Ordinary opRemove never upgrades an unknown loss.
  if not FInstalled then Exit;
  FEndpointClosed:=True;
  EndpointLost;
end;

procedure TRuneVclManagedMenuBinding.CompleteRelease;
begin
  DisconnectTransport;
  FReady := True;
end;

procedure TRuneVclManagedMenuBinding.BeginRelease;
begin
  if FReady then Exit;
  if SourceGone then
  begin
    EndpointLost;
    Exit;
  end;
  if (FMenus=nil)or(FController=nil)then
    raise ERuneProtocolError.Create('Original managed dispatcher or controller lost while its provider survives');
  if FEndpointLost then
  begin
    if not FEndpointClosed then
      raise ERuneProtocolError.Create('Original managed endpoint lost without an admitted terminal close');
    if FMenus.OutstandingCloses <> 0 then
      raise ERuneProtocolError.Create('Original managed session was lost with outstanding close obligations');
    Post;
    Exit;
  end;
  if FRetiring then
  begin
    if SameReleaseSession then FOverlay.BeginMenuDisarm(CanRelease);
    Post;
    Exit;
  end;
  if (FOverlay = nil) or (FOverlay.Surface = nil) or (FOverlay.Surface.Session = nil) then
  begin
    if not FMenus.HasServedRequest and FMenus.NoPendingOffer then CompleteRelease
    else raise ERuneProtocolError.Create('Original presenter session unavailable for managed close');
    Exit;
  end;
  if not FOverlay.ManagedMenuTopologyCurrent or FOverlay.Failed then
    raise ERuneProtocolError.Create('Restore the original managed presenter topology before retirement');
  FReleaseSession := FOverlay.Surface.Session.SessionId;
  FReleaseAttachment := FOverlay.Surface.AttachmentSerial;
  FMenus.BeginTerminalDrain(Attest, SameReleaseSession);
  FRetiring := True;
  FOverlay.BeginMenuDisarm(CanRelease);
  Post;
end;

procedure TRuneVclManagedMenuBinding.BeforeDestruction;
begin
  if FDraining or ((FMenus<>nil) and FMenus.Active) then
    raise ERuneBridgeBusyError.CreateStatus('managed VCL menu binding destruction',RUNE_BUSY);
  if not CanRelease then
    raise ERuneBridgeBusyError.CreateStatus('release managed binding', RUNE_BUSY,
      'Call BeginRelease and wait for ReleaseReady before Free');
  inherited;
end;

procedure TRuneVclManagedMenuBinding.DisconnectTransport;
var Signal, Frame: TNotifyEvent; Witness: TRuneMenuPresentationCheck;
begin
  if not FInstalled then Exit;
  Witness := Attest;
  if (FMenus <> nil) and SameMethod(TMethod(FMenus.PresentationCheck), TMethod(Witness)) then
    FMenus.BeginTerminalDrain(Witness, nil);
  if FGuardInstalled and (FOverlay <> nil) then
  begin
    if (not FRetiring or SourceGone) and not (csDestroying in FOverlay.ComponentState) and
      FOverlay.ManagedMenuTopologyCurrent then
      FOverlay.BeginMenuDisarm(CanRelease);
    FOverlay.RemoveMenuReleaseGuard(CanRelease);
  end;
  FGuardInstalled := False;
  FInstalled := False;
  FAwaiting := False;
  FRearm := False;
  Frame := AfterFrame;
  if (FOverlay <> nil) and SameMethod(TMethod(FOverlay.OnFrameSettled), TMethod(Frame)) then
    FOverlay.OnFrameSettled := nil;
  if FDelivery <> nil then
  begin
    Signal := FDelivery.SignalHandler;
    FDelivery.Cancel;
    Witness := Attest;
    if FMenus <> nil then FMenus.ReleaseTransport(Signal, Witness);
  end;
  // TComponent uses reciprocal weak notifications. Drop both borrowed endpoints before a successor can run.
  if FOverlay <> nil then FOverlay.RemoveFreeNotification(Self);
  if FMenus <> nil then FMenus.RemoveFreeNotification(Self);
  if FWatchedProvider <> nil then FWatchedProvider.RemoveFreeNotification(Self);
  FWatchedProvider := nil;
  FOverlay := nil;
  FMenus := nil;
end;

destructor TRuneVclManagedMenuBinding.Destroy;
begin
  DisconnectTransport;
  FDelivery:=nil;
  if FMenus<>nil then FMenus.RemoveFreeNotification(Self);
  if FOverlay<>nil then FOverlay.RemoveFreeNotification(Self);
  if FController<>nil then FController.RemoveFreeNotification(Self);
  if FWatchedProvider <> nil then FWatchedProvider.RemoveFreeNotification(Self);
  FWatchedProvider := nil;
  FController:=nil;
  FMenus:=nil;
  FOverlay:=nil;
  inherited;
end;

procedure TRuneVclManagedMenuBinding.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation<>opRemove then Exit;
  if AComponent = FMenus then FMenus := nil
  else if (AComponent<>nil)and(AComponent = FOverlay) then
  begin
    // opRemove also denotes owner-list removal of a still-live component.
    // Forget the exact original hooks before losing the only pointer. This
    // uses the live notification parameter, never a retained stale alias.
    TRuneVclRibbonOverlay(AComponent).ForgetRemovedMenuTransport(CanRelease,AfterFrame);
    FOverlay:=nil
  end
  else if AComponent = FController then FController := nil
  else if AComponent = FWatchedProvider then FWatchedProvider := nil
  else Exit;
  EndpointLost;
end;

function TRuneVclManagedMenuBinding.Attest(const Offer: TRuneManagedMenuOffer): Boolean;
var W: TRuneEmbedPopupSnapshotV1;
begin
  Result:=FInstalled and not FRetiring and (FController<>nil) and (FMenus<>nil) and (FOverlay<>nil) and Offer.HasNativeWitness and
    FOverlay.TryGetAppliedPopupWitness(W) and
    (W.Session=Offer.NativeSession) and (W.Generation=Offer.NativeBinding) and
    (W.Viewport=Offer.NativeViewport) and (W.Popup=Offer.NativePopup) and
    (W.Frame>=Offer.NativeFrame);
end;

procedure TRuneVclManagedMenuBinding.Post;
var Signal: TNotifyEvent;
begin
  if not FInstalled or (FDelivery=nil) then Exit;
  Signal:=FDelivery.SignalHandler;
  if Assigned(Signal) then Signal(Self);
end;

procedure TRuneVclManagedMenuBinding.AfterFrame(Sender: TObject);
begin
  if (FRetiring or FAwaiting) and (Sender=FOverlay) then
    Post; // no provider or native callback from frame delivery
end;

procedure TRuneVclManagedMenuBinding.Drain;
var I: Integer; R: TRuneMenuDrainResult;
begin
  if not FInstalled then Exit;
  if FDraining then
  begin
    FRearm:=True;
    Exit;
  end;
  FDraining:=True;
  FRearm:=False;
  try
    FAwaiting:=False;
    for I:=1 to 8 do
    begin
      if FRetiring and (FMenus <> nil) and FMenus.Active then
      begin
        FMenus.Wake; // one post at the outermost dispatch unwind, including direct DrainOne callers
        Exit;
      end;
      if SourceGone then
      begin
        CompleteRelease;
        Exit;
      end;
      if (FMenus=nil)or(FController=nil)then
        Exit; // original provider still lives; unknown dispatcher debt is not readiness
      if FEndpointLost or (FOverlay = nil) then
      begin
        // Only the exact successful guarded native close can retire an
        // endpoint while the original source still lives. Zero credits alone
        // do not prove that an unknown pending offer was settled before loss.
        if FEndpointClosed and (FMenus.OutstandingCloses = 0) then CompleteRelease;
        Exit;
      end;
      if FRetiring and not SameReleaseSession then Exit;
      R:=FMenus.DrainOne;
      case R of
        rmdIdle:
          begin
            if FRetiring and (FMenus.OutstandingCloses = 0) and SameReleaseSession and
              FOverlay.HasCurrentClosedMenuFrame then CompleteRelease;
            Exit;
          end;
        rmdBusy:
          begin
            FAwaiting:=True;
            if FController<>nil then FController.DeferManagedMenuWake(FMenus);
            Exit;
          end;
        rmdAwaitingPresentation:
          begin
            FAwaiting:=True;
            Exit;
          end;
      end;
    end;
    // Only a full batch of actual processed offers may schedule another
    // owner turn here. No permanent polling if the source is idle.
    FRearm:=True;
  finally
    FDraining:=False;
    try
      if FRearm and (not FAwaiting or FEndpointLost) then Post
    finally
      if FController<>nil then FController.ManagedDeliverySettled // post-only, independent source cleanup
    end;
  end;
end;

function BindRuneVclManagedMenus(AOwner: TComponent; AController: TRuneHostController;
  AOverlay: TRuneVclRibbonOverlay; const Mount: string; Provider: TRuneManagedMenuProvider): TRuneVclManagedMenuBinding;
begin
  Result:=TRuneVclManagedMenuBinding.Create(AOwner,AController,AOverlay,Mount,Provider);
end;

end.
