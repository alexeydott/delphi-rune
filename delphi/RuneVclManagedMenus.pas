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
  /// and checks the actual applied HWND region before acknowledging Opened. Destroy it before replacing
  /// the controller or presenter; never free it from a managed provider's active callback.</remarks>
  TRuneVclManagedMenuBinding = class(TComponent)
  private
    FOverlay: TRuneVclRibbonOverlay;
    FController: TRuneHostController;
    FMenus: TRuneManagedMenus;
    FDelivery: IRuneQueuedDelivery;
    FDraining, FAwaiting, FRearm, FInstalled: Boolean;
    function Attest(const Offer: TRuneManagedMenuOffer): Boolean;
    procedure AfterFrame(Sender: TObject);
    procedure Drain;
    procedure Post;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Associate the controller-owned dispatcher with its existing, real VCL overlay.</summary>
    constructor Create(AOwner: TComponent; AController: TRuneHostController;
      AOverlay: TRuneVclRibbonOverlay; const Mount: string; Provider: TRuneManagedMenuProvider); reintroduce;
    /// <summary>Reject destruction while a delivery or provider callback is active.</summary>
    procedure BeforeDestruction; override;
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
  if (AController=nil) or (AOverlay=nil) or AOverlay.Failed or
    (AOverlay.Controller<>AController) or
    (csDestroying in AOverlay.ComponentState) or (csDestroying in AController.ComponentState) then
    raise ERuneProtocolError.Create('Managed VCL menus require a live controller and presenter');
  if Assigned(AOverlay.OnFrameSettled) then
    raise ERuneProtocolError.Create('The VCL presenter already has a frame transport');
  FMenus:=AController.ManagedMenus(Mount,Provider);
  FOverlay:=AOverlay;
  FController:=AController;
  if Assigned(FMenus.OnWake) or Assigned(FMenus.PresentationCheck) then
    raise ERuneProtocolError.Create('Managed menu delivery is already bound');
  FDelivery:=CreateRuneQueuedDelivery(Drain);
  FMenus.FreeNotification(Self);
  FOverlay.FreeNotification(Self);
  FController.FreeNotification(Self);
  FInstalled:=True;
  try
    FMenus.PresentationCheck:=Attest;
    FMenus.OnWake:=FDelivery.SignalHandler;
    FOverlay.OnFrameSettled:=AfterFrame;
  except
    FMenus.OnWake:=nil;
    FMenus.PresentationCheck:=nil;
    if FDelivery<>nil then FDelivery.Cancel;
    FInstalled:=False;
    raise;
  end;
end;

procedure TRuneVclManagedMenuBinding.BeforeDestruction;
begin
  if FDraining or ((FMenus<>nil) and FMenus.Active) then
    raise ERuneBridgeBusyError.CreateStatus('managed VCL menu binding destruction',RUNE_BUSY);
  inherited;
end;

destructor TRuneVclManagedMenuBinding.Destroy;
var Signal, Frame: TNotifyEvent; Witness: TRuneMenuPresentationCheck;
begin
  if FInstalled then
  begin
    Frame:=AfterFrame;
    if (FOverlay<>nil) and SameMethod(TMethod(FOverlay.OnFrameSettled),TMethod(Frame)) then
      FOverlay.OnFrameSettled:=nil;
    if FMenus<>nil then
    begin
      if FDelivery<>nil then
      begin
        Signal:=FDelivery.SignalHandler;
        if SameMethod(TMethod(FMenus.OnWake),TMethod(Signal)) then FMenus.OnWake:=nil;
      end;
      Witness:=Attest;
      if SameMethod(TMethod(FMenus.PresentationCheck),TMethod(Witness)) then FMenus.PresentationCheck:=nil;
    end;
  end;
  if FDelivery<>nil then FDelivery.Cancel;
  FDelivery:=nil;
  if FMenus<>nil then FMenus.RemoveFreeNotification(Self);
  if FOverlay<>nil then FOverlay.RemoveFreeNotification(Self);
  if FController<>nil then FController.RemoveFreeNotification(Self);
  FController:=nil;
  FMenus:=nil;
  FOverlay:=nil;
  inherited;
end;

procedure TRuneVclManagedMenuBinding.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation<>opRemove then Exit;
  if AComponent=FMenus then FMenus:=nil;
  if AComponent=FOverlay then FOverlay:=nil;
  if AComponent=FController then FController:=nil;
  if FMenus=nil then
  begin
    if FDelivery<>nil then FDelivery.Cancel;
    FAwaiting:=False;
  end;
end;

function TRuneVclManagedMenuBinding.Attest(const Offer: TRuneManagedMenuOffer): Boolean;
var W: TRuneEmbedPopupSnapshotV1;
begin
  Result:=(FOverlay<>nil) and Offer.HasNativeWitness and
    FOverlay.TryGetAppliedPopupWitness(W) and
    (W.Session=Offer.NativeSession) and (W.Generation=Offer.NativeBinding) and
    (W.Viewport=Offer.NativeViewport) and (W.Popup=Offer.NativePopup) and
    (W.Frame>=Offer.NativeFrame);
end;

procedure TRuneVclManagedMenuBinding.Post;
var Signal: TNotifyEvent;
begin
  if (FDelivery=nil) or (FMenus=nil) then Exit;
  Signal:=FDelivery.SignalHandler;
  if Assigned(Signal) then Signal(Self);
end;

procedure TRuneVclManagedMenuBinding.AfterFrame(Sender: TObject);
begin
  if FAwaiting and (Sender=FOverlay) then
    Post; // no provider or native callback from frame delivery
end;

procedure TRuneVclManagedMenuBinding.Drain;
var I: Integer; R: TRuneMenuDrainResult;
begin
  if FMenus=nil then Exit;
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
      if FMenus=nil then Exit;
      R:=FMenus.DrainOne;
      case R of
        rmdIdle: Exit;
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
      if FRearm and not FAwaiting then Post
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
