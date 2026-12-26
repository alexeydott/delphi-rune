// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneVclOwnerEditorSources;
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$B-}
uses System.Classes,System.SysUtils,Vcl.Forms,RuneBridge,RuneErrors,RuneEmbeddedWin,
  RuneEmbeddedVcl,RuneOwnerEditors,RuneRibbonSources,RuneHostController,RuneControllerQueue;

type
  /// <summary>Forward declaration of the exact ordinary VCL owner-editor source binding.</summary>
  TRuneVclOwnerEditorBinding=class;
  /// <summary>Rectangular Win64 VCL child for the exact ordinary focused editor path.</summary>
  /// <remarks>No popup mask or extra input handler.</remarks>
  TRuneVclOwnerEditorHost=class sealed(TRuneVclHost)
  private
    FSourceBinding:TRuneVclOwnerEditorBinding;
    procedure NativeSourceSettled;
    procedure RequestSourceSettled;
    function CaptureSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
    function CurrentSource(const W:TRuneOwnerEditorNativeWitness):Boolean;
  protected
    function CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;override;
  end;
  /// <summary>Bind the exact current VCL editor to the existing shared owner source dispatcher.</summary>
  /// <remarks>Not a second scheduler or application source queue.</remarks>
  TRuneVclOwnerEditorBinding=class(TComponent)
  private
    FController:TRuneHostController;
    FSurface:TRuneVclOwnerEditorHost;
    FSources:TRuneRibbonSources;
    FDelivery:IRuneQueuedDelivery;
    FControllerGeneration,FAttachment:UInt64;
    FOwnerEstablished,FDraining,FWaitingNative,FInstalled:Boolean;
    procedure OwnerOnly;
    function ExactAttachment:Boolean;
    procedure Post(Sender:TObject);
    procedure Drain;
    procedure AfterSettled;
    function Capture(out W:TRuneOwnerEditorNativeWitness):Boolean;
    function Current(const W:TRuneOwnerEditorNativeWitness):Boolean;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Register an exact current typed provider after the normal BindRuneVcl lease.</summary>
    constructor Create(Controller:TRuneHostController;Surface:TRuneVclOwnerEditorHost;
      const Target:string;Provider:TRuneOwnerEditorProvider);reintroduce;
    /// <summary>Reject foreign-thread or in-flight dispatcher, controller or native callback disposal.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Retire the owned transport, cancel deferred delivery and release exact weak registration references.</summary>
    destructor Destroy;override;
    /// <summary>Current shared owner-source dispatcher for this binding; borrowed, not a separate actor or caller-owned queue.</summary>
    property Sources:TRuneRibbonSources read FSources;
  end;

implementation
type
  TRuneOwnerEditorNativeAdapter=class(TRuneEmbeddedWin)
  private FSurface:TRuneVclOwnerEditorHost;
  protected procedure DoSourceNativeSettled;override;
  public constructor Create(AHost:PRuneHost;Surface:TRuneVclOwnerEditorHost);
  end;
constructor TRuneOwnerEditorNativeAdapter.Create(AHost:PRuneHost;Surface:TRuneVclOwnerEditorHost);
begin inherited Create(AHost);FSurface:=Surface;EnableEditorSourceTracking end;
procedure TRuneOwnerEditorNativeAdapter.DoSourceNativeSettled;
begin if FSurface<>nil then FSurface.NativeSourceSettled end;
function TRuneVclOwnerEditorHost.CreateNativeAdapter(AHost:PRuneHost):TRuneEmbeddedWin;
begin Result:=TRuneOwnerEditorNativeAdapter.Create(AHost,Self)end;
procedure TRuneVclOwnerEditorHost.NativeSourceSettled;
begin if FSourceBinding<>nil then FSourceBinding.AfterSettled end;
procedure TRuneVclOwnerEditorHost.RequestSourceSettled;
begin RequestNativeSourceSettled end;
function TRuneVclOwnerEditorHost.CaptureSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
begin Result:=CaptureNativeEditorSource(W) end;
function TRuneVclOwnerEditorHost.CurrentSource(const W:TRuneOwnerEditorNativeWitness):Boolean;
begin Result:=NativeEditorSourceCurrent(W)end;

procedure TRuneVclOwnerEditorBinding.OwnerOnly;
begin if TThread.CurrentThread.ThreadID<>MainThreadID then raise ERuneBridgeThreadError.CreateStatus('VCL owner editor binding',RUNE_WRONG_THREAD)end;
function TRuneVclOwnerEditorBinding.ExactAttachment:Boolean;
begin
  Result:=(FController<>nil)and(FSurface<>nil)and(FSources<>nil)and not(csDestroying in FController.ComponentState)and
    not(csDestroying in FSurface.ComponentState)and(FSurface.FSourceBinding=Self)and
    (FControllerGeneration=FController.Generation)and(FAttachment<>0)and(FAttachment=FSurface.AttachmentSerial)and
    FController.OwnerEditorHostMatches(FSurface.Host)
end;
constructor TRuneVclOwnerEditorBinding.Create(Controller:TRuneHostController;Surface:TRuneVclOwnerEditorHost;
  const Target:string;Provider:TRuneOwnerEditorProvider);
begin
  inherited Create(nil);OwnerOnly;FOwnerEstablished:=True;
  if(Controller=nil)or(Surface=nil)or(Surface.FSourceBinding<>nil)or not Controller.OwnerEditorHostMatches(Surface.Host)or
    (csDestroying in Controller.ComponentState)or(csDestroying in Surface.ComponentState)then
    raise ERuneProtocolError.Create('One exact already-bound rectangular owner editor host required');
  FController:=Controller;FSurface:=Surface;
  FControllerGeneration:=Controller.Generation;FAttachment:=Surface.AttachmentSerial;
  FSources:=Controller.OwnerEditorSources(Target,Provider);
  FDelivery:=CreateRuneQueuedDelivery(Drain);
  FController.FreeNotification(Self);FSurface.FreeNotification(Self);FSources.FreeNotification(Self);
  FSources.AttachEditorTransport(Self,Post,Capture,Current);
  FInstalled:=True;FSurface.FSourceBinding:=Self
end;
procedure TRuneVclOwnerEditorBinding.BeforeDestruction;
begin
  if FOwnerEstablished then OwnerOnly;
  if FDraining or((FSources<>nil)and FSources.Active)or
    ((FController<>nil)and FController.RibbonSourceClaimBlocked)or((FSurface<>nil)and FSurface.CallbackActive)then
    raise ERuneBridgeBusyError.CreateStatus('VCL owner editor source binding destruction',RUNE_BUSY);
  inherited
end;
destructor TRuneVclOwnerEditorBinding.Destroy;
begin
  if FInstalled then begin
    if(FSurface<>nil)and(FSurface.FSourceBinding=Self)then FSurface.FSourceBinding:=nil;
    if FSources<>nil then try FSources.DetachTransport(Self)except end
  end;
  if FDelivery<>nil then FDelivery.Cancel;FDelivery:=nil;
  if FSources<>nil then FSources.RemoveFreeNotification(Self);
  if FController<>nil then FController.RemoveFreeNotification(Self);
  if FSurface<>nil then FSurface.RemoveFreeNotification(Self);
  FSources:=nil;FController:=nil;FSurface:=nil;inherited
end;
procedure TRuneVclOwnerEditorBinding.Notification(AComponent:TComponent;Operation:TOperation);
begin
  inherited;if Operation<>opRemove then Exit;
  if AComponent=FSources then FSources:=nil;
  if AComponent=FController then FController:=nil;
  if AComponent=FSurface then begin
    FSurface:=nil;FWaitingNative:=False;
    if(FSources<>nil)and(FController<>nil)then
      try FSources.RetireTransportAuthority(Self);Post(Self)except end
  end;
  if(FSources=nil)or(FController=nil)then begin if FDelivery<>nil then FDelivery.Cancel;FWaitingNative:=False end
end;
function TRuneVclOwnerEditorBinding.Capture(out W:TRuneOwnerEditorNativeWitness):Boolean;
begin
  W:=Default(TRuneOwnerEditorNativeWitness);Result:=ExactAttachment and FSurface.CaptureSource(W)
end;
function TRuneVclOwnerEditorBinding.Current(const W:TRuneOwnerEditorNativeWitness):Boolean;
begin Result:=ExactAttachment and FSurface.CurrentSource(W)end;
procedure TRuneVclOwnerEditorBinding.Post(Sender:TObject);
var Signal:TNotifyEvent;
begin
  if(FSources=nil)or(FController=nil)or(FDelivery=nil)then Exit;
  Signal:=FDelivery.SignalHandler;if Assigned(Signal)then Signal(Self)
end;
procedure TRuneVclOwnerEditorBinding.AfterSettled;
begin if FWaitingNative then Post(Self)end;
procedure TRuneVclOwnerEditorBinding.Drain;
var R:TRuneRibbonSourceDrain;
begin
  OwnerOnly;
  if(FSources=nil)or(FController=nil)or FDraining then Exit;
  FDraining:=True;FWaitingNative:=False;
  try
    try
      if(FSurface<>nil)and FSurface.CallbackActive then begin
        if RuneHostCallbackActive then FController.DeferRibbonSourceWake(FSources)
        else begin FWaitingNative:=True;FSurface.RequestSourceSettled end;Exit
      end;
      if not ExactAttachment then FSources.RetireTransportAuthority(Self);
      R:=FSources.DrainOne;
      if R=rsdBusy then begin
        if RuneHostCallbackActive then FController.DeferRibbonSourceWake(FSources)
        else if not FController.RibbonSourceClaimBlocked and not FSources.Active then FSources.DeclinePending
        // Actual other owner turn wakes the one shared dispatcher on settle.
      end
    except Application.HandleException(Self)end
  finally
    FDraining:=False;
    if(FSources<>nil)and(FController<>nil)and FSources.HasFinishDebt and not FWaitingNative and
      not FController.RibbonSourceClaimBlocked and((FSurface=nil)or not FSurface.CallbackActive)then
      try FSources.Wake except Application.HandleException(Self)end;
    if(FController<>nil)and not RuneHostCallbackActive then try FController.SourceDeliverySettled except Application.HandleException(Self)end
  end
end;
end.
