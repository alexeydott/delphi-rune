// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVclRibbonSources;
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, Vcl.Forms, RuneBridge, RuneErrors,
  RuneEmbedded, RuneRibbonSources, RuneHostController, RuneVclRibbonOverlay, RuneControllerQueue;

type
  /// <summary>Cancelable queued source delivery on the main thread for one actual bounded VCL Ribbon overlay.</summary>
  /// <remarks>Caller owns this binding and frees it before replacing its borrowed presenter or controller.
  /// It interoperates with the existing managed-menu frame transport, without replacing that callback.</remarks>
  TRuneVclRibbonSourceBinding = class(TComponent)
  private
    FController:TRuneHostController;
    FOverlay:TRuneVclRibbonOverlay;
    FSources:TRuneRibbonSources;
    FDelivery:IRuneQueuedDelivery;
    FDraining,FWaitingNative,FInstalled:Boolean;
    procedure Post(Sender:TObject);
    procedure Drain;
    procedure AfterSettled(Sender:TObject);
    function Capture(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean;
    function Current(Token:UInt64;const Witness:TRuneAppliedRibbonMask):Boolean;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Attach the controller's typed source dispatcher to its real VCL native presentation.</summary>
    constructor Create(AController:TRuneHostController;AOverlay:TRuneVclRibbonOverlay;const Mount:string;Provider:TRuneRibbonSourceProvider);reintroduce;
    /// <summary>Reject destruction while native callback or owner delivery is in progress.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Cancel queued delivery and retire exact hooks without owning the host or provider.</summary>
    destructor Destroy;override;
    /// <summary>Borrow the controller-owned source dispatcher; register exact current dates with RegisterDateAt.</summary>
    property Sources:TRuneRibbonSources read FSources;
  end;

/// <summary>Bind one actual native Ribbon presenter to the controller's shared typed source receipt dispatcher.</summary>
function BindRuneVclRibbonSources(AController:TRuneHostController;AOverlay:TRuneVclRibbonOverlay;const Mount:string;Provider:TRuneRibbonSourceProvider):TRuneVclRibbonSourceBinding;

implementation

function SameMethod(const A,B:TMethod):Boolean;
begin Result:=(A.Code=B.Code) and(A.Data=B.Data) end;

constructor TRuneVclRibbonSourceBinding.Create(AController:TRuneHostController;AOverlay:TRuneVclRibbonOverlay;const Mount:string;Provider:TRuneRibbonSourceProvider);
begin
  // Ownerless: weak FreeNotification must also work when the caller's
  // provider/presenter/controller share a nonnil component owner.
  inherited Create(nil);
  if (AController=nil) or(AOverlay=nil) or AOverlay.Failed or(AOverlay.Controller<>AController) or
    (csDestroying in AOverlay.ComponentState) or(csDestroying in AController.ComponentState) or Assigned(AOverlay.OnSourceWorkSettled) then
    raise ERuneProtocolError.Create('Ribbon source binding requires one live VCL overlay');
  FController:=AController;FOverlay:=AOverlay;FSources:=AController.RibbonSources(Mount,Provider);
  FDelivery:=CreateRuneQueuedDelivery(Drain);
  FController.FreeNotification(Self);FOverlay.FreeNotification(Self);FSources.FreeNotification(Self);
  FSources.AttachTransport(Self,Post,Capture,Current);
  FInstalled:=True;
  FOverlay.OnSourceWorkSettled:=AfterSettled
end;

procedure TRuneVclRibbonSourceBinding.BeforeDestruction;
begin
  if FDraining or((FSources<>nil) and FSources.Active) or
    ((FController<>nil) and FController.RibbonSourceClaimBlocked) or
    ((FOverlay<>nil) and(FOverlay.Surface<>nil) and FOverlay.Surface.CallbackActive) then
      raise ERuneBridgeBusyError.CreateStatus('VCL Ribbon source binding destruction',RUNE_BUSY);
  inherited
end;

destructor TRuneVclRibbonSourceBinding.Destroy;
var M:TNotifyEvent;
begin
  if FInstalled then begin
    M:=AfterSettled;
    if (FOverlay<>nil) and SameMethod(TMethod(FOverlay.OnSourceWorkSettled),TMethod(M)) then FOverlay.OnSourceWorkSettled:=nil;
    if FSources<>nil then
      try FSources.DetachTransport(Self) except
        // Native worker owns terminal retirement; never leave the queued
        // transport referencing a destroyed binding on a failed cancel.
      end
  end;
  if FDelivery<>nil then FDelivery.Cancel;FDelivery:=nil;
  if FSources<>nil then FSources.RemoveFreeNotification(Self);
  if FController<>nil then FController.RemoveFreeNotification(Self);
  if FOverlay<>nil then FOverlay.RemoveFreeNotification(Self);
  FSources:=nil;FController:=nil;FOverlay:=nil;
  inherited
end;

procedure TRuneVclRibbonSourceBinding.Notification(AComponent:TComponent;Operation:TOperation);
begin
  inherited;if Operation<>opRemove then Exit;
  if AComponent=FSources then FSources:=nil;
  if AComponent=FController then FController:=nil;
  if AComponent=FOverlay then
  begin
    FOverlay:=nil;FWaitingNative:=False;
    if (FSources<>nil) and(FController<>nil) then
    begin
      // Destruction may be inside native stack: revoke only local business
      // authority, then post exact cleanup without needing another frame.
      try FSources.RetireTransportAuthority(Self);Post(Self) except end
    end
  end;
  if (FSources=nil) or(FController=nil) then
  begin
    if FDelivery<>nil then FDelivery.Cancel;
    FWaitingNative:=False
  end
end;

function TRuneVclRibbonSourceBinding.Capture(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean;
begin
  Token:=0;Witness:=Default(TRuneAppliedRibbonMask);
  Result:=(FOverlay<>nil) and(FController<>nil) and(FOverlay.Controller=FController) and
    FOverlay.CaptureSourceInputAuthority(Token,Witness)
end;

function TRuneVclRibbonSourceBinding.Current(Token:UInt64;const Witness:TRuneAppliedRibbonMask):Boolean;
begin
  Result:=(FOverlay<>nil) and(FController<>nil) and(FOverlay.Controller=FController) and
    FOverlay.SourceInputAuthorityCurrent(Token,Witness)
end;

procedure TRuneVclRibbonSourceBinding.Post(Sender:TObject);
var Signal:TNotifyEvent;
begin
  if (FSources=nil) or(FController=nil) or(FDelivery=nil) then Exit;
  Signal:=FDelivery.SignalHandler;if Assigned(Signal) then Signal(Self)
end;

procedure TRuneVclRibbonSourceBinding.AfterSettled(Sender:TObject);
begin if FWaitingNative and(Sender=FOverlay) then Post(Self) end;

procedure TRuneVclRibbonSourceBinding.Drain;
var R:TRuneRibbonSourceDrain;
begin
  if (FSources=nil) or(FController=nil) or FDraining then Exit;
  FDraining:=True;FWaitingNative:=False;
  try
    try
      // Do not enter a raw claim while the toolkit itself is on a native
      // message stack. Native C callback unwind uses the controller's
      // exact post. Other native stack unwind has a specialized post-only
      // wake even if the presenter hides/faults before any future Drawn.
      if (FOverlay<>nil) and(FOverlay.Surface<>nil) and FOverlay.Surface.CallbackActive then
      begin
        if RuneHostCallbackActive then FController.DeferRibbonSourceWake(FSources)
        else begin FWaitingNative:=True;FOverlay.RequestSourceNativeSettled end;
        Exit
      end;
      R:=FSources.DrainOne;
      if R=rsdBusy then
      begin
        if RuneHostCallbackActive then FController.DeferRibbonSourceWake(FSources)
        else if not FController.RibbonSourceClaimBlocked and not FSources.Active then
          FSources.DeclinePending
        // Actual other owner turn settles via reciprocal post-only wake.
        // Unexplained BUSY outside all callbacks declines nonexecuting work.
      end
    except
      Application.HandleException(Self) // original owner exception, exactly once
    end
  finally
    FDraining:=False;
    if (FSources<>nil) and(FController<>nil) and FSources.HasFinishDebt and not FWaitingNative and
      not FController.RibbonSourceClaimBlocked and
      ((FOverlay=nil) or(FOverlay.Surface=nil) or not FOverlay.Surface.CallbackActive) then
      try FSources.Wake except Application.HandleException(Self) end; // bounded exact cleanup, never another action
    if (FController<>nil) and not RuneHostCallbackActive then
      try FController.SourceDeliverySettled except Application.HandleException(Self) end
  end
end;

function BindRuneVclRibbonSources(AController:TRuneHostController;AOverlay:TRuneVclRibbonOverlay;const Mount:string;Provider:TRuneRibbonSourceProvider):TRuneVclRibbonSourceBinding;
begin Result:=TRuneVclRibbonSourceBinding.Create(AController,AOverlay,Mount,Provider) end;

end.
