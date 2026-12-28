// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerLcl;

{$mode objfpc}{$H+}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$if not (defined(LINUX) and defined(CPU64) and defined(LCLgtk2))}
{$fatal RuneControllerLcl requires 64-bit Linux Lazarus GTK2/X11}
{$ENDIF}

uses Classes, SysUtils, RuneHostController, RuneEmbeddedLcl, RuneLclDispatchQueue;

type
  /// <summary>Reports a retained Pascal handler error on the LCL UI thread, outside controller-managed callback frames.</summary>
  /// <remarks>The exception is borrowed only during this call. With no local receiver, the existing application's
  /// exception policy handles it. None of the global Application delegates is replaced.</remarks>
  TRuneLclControllerError = procedure(Sender: TObject; E: Exception) of object;

  /// <summary>A slot-owned lease from one portable controller to one real LCL Rune presentation.</summary>
  /// <remarks>The controller is not owned. Normal destruction of either endpoint releases the native session first;
  /// closing explicitly inside a synchronous Rune callback is rejected. Defer destruction to the owning UI thread.
  /// No global application hook, timer, idle polling or hidden windows is installed.</remarks>
  TRuneLclBinding = class(TComponent)
  private
    FSlot: TRuneEmbeddedLclControl;
    FController: TRuneHostController;
    FErrorOwner: TComponent;
    FOnError: TRuneLclControllerError;
    FLease: TRuneHostLease;
    FNativeSerial: UInt64;
    FLeased: Boolean;
    FThreadId: TThreadID;
    FDelivery: IRuneLclQueuedDelivery;
    procedure CheckThread;
    procedure DeliverPendingError;
    procedure ControllerClosing(Sender: TObject);
    procedure RemoveObservers;
  protected
    /// <summary>Clear the weak error receiver or release this binding when an observed component is removed.</summary>
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Bind a previously loaded controller to a free LCL slot on the main thread.</summary>
    constructor Create(AController: TRuneHostController; ASlot: TRuneEmbeddedLclControl); reintroduce;
    /// <summary>Refuse unsafe synchronous destruction before component teardown starts.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release the attachment and controller lease, never the external controller.</summary>
    destructor Destroy; override;
    /// <summary>Idempotently close the native session before returning the lease. Failures preserve the lease for retry.</summary>
    procedure Close;
    /// <summary>Assign a component-owned error receiver; pass nil/nil to restore Application.HandleException.</summary>
    /// <remarks>The method must belong to Recipient. FreeNotification automatically removes it when Recipient is destroyed.</remarks>
    procedure WatchErrors(Recipient: TComponent; Handler: TRuneLclControllerError);
    /// <summary>True while this binding still holds a controller lease, even if its presentation is hidden or unrealized.</summary>
    property Active: Boolean read FLeased;
  end;

  /// <summary>Attach a prepared controller to a toolkit-owned LCL slot. The slot owns the returned binding component.</summary>
function BindRuneLcl(AController: TRuneHostController; ASlot: TRuneEmbeddedLclControl): TRuneLclBinding;

implementation

uses Forms, RuneBridge, RuneErrors;

function BindRuneLcl(AController: TRuneHostController; ASlot: TRuneEmbeddedLclControl): TRuneLclBinding;
begin
  Result := TRuneLclBinding.Create(AController, ASlot)
end;

constructor TRuneLclBinding.Create(AController: TRuneHostController; ASlot: TRuneEmbeddedLclControl);
var
  Borrowed: PRuneHost;
begin
  // No component field access or insertion into the owner's component list from a wrong thread.
  if GetCurrentThreadId <> MainThreadID then
    raise ERuneBridgeThreadError.CreateStatus('BindRuneLcl', RUNE_WRONG_THREAD, 'The LCL control belongs to the main UI thread');
  if AController = nil then
    raise EArgumentNilException.Create('AController');
  if ASlot = nil then
    raise EArgumentNilException.Create('ASlot');
  if (csDestroying in AController.ComponentState) or (csDestroying in ASlot.ComponentState) then
    raise ERuneBridgeBusyError.CreateStatus('BindRuneLcl', RUNE_BUSY, 'A component is being destroyed');
  if ASlot.HostAttached then
    raise ERuneBridgeBusyError.CreateStatus('BindRuneLcl', RUNE_BUSY, 'The LCL slot already hosts a Rune session');
  inherited Create(ASlot);
  FThreadId := GetCurrentThreadId;
  FSlot := ASlot;
  FController := AController;
  Borrowed := FController.BeginAttach(FLease);
  FLeased := True;
  try
    FSlot.AttachHost(Borrowed);
    FNativeSerial := FSlot.AttachmentSerial;
    FSlot.FreeNotification(Self);
    FController.FreeNotification(Self);
    FDelivery := CreateRuneLclQueuedDelivery(@DeliverPendingError);
    FController.SetDetachHandler(FLease, @ControllerClosing);
    FController.SetDeferredErrorSignal(FLease, FDelivery.SignalHandler);
  except
    Close;
    raise;
  end;
end;

procedure TRuneLclBinding.CheckThread;
begin
  if (FThreadId <> 0) and (FThreadId <> GetCurrentThreadId) then
    raise ERuneBridgeThreadError.CreateStatus('Rune LCL binding', RUNE_WRONG_THREAD, 'Use the LCL owner thread');
end;

procedure TRuneLclBinding.DeliverPendingError;
var
  Handler: TRuneLclControllerError;
begin
  if not FLeased then
    Exit;
  if FController.CallbackActive then
  begin
    FController.DeferErrorSignal(FLease);
    Exit;
  end;
  Handler := FOnError;
  try
    FController.CheckCallbackError;
  except
    on E: Exception do
      if Assigned(Handler) then
        Handler(Self, E)
      else
        Application.HandleException(Self);
  end;
  // Handler may have closed/freed the binding or form. Never touch Self here.
end;

procedure TRuneLclBinding.WatchErrors(Recipient: TComponent; Handler: TRuneLclControllerError);
begin
  CheckThread;
  if Assigned(Handler) <> (Recipient <> nil) then
    raise EArgumentException.Create('Supply the error recipient and its method together');
  if Assigned(Handler) and (TMethod(Handler).Data <> Pointer(Recipient)) then
    raise EArgumentException.Create('The error method must belong to its recipient component');
  if (Recipient <> nil) and (csDestroying in Recipient.ComponentState) then
    raise EArgumentException.Create('The error recipient is being destroyed');
  if (FErrorOwner <> nil) and (FErrorOwner <> FSlot) and (FErrorOwner <> FController) then
    FErrorOwner.RemoveFreeNotification(Self);
  FErrorOwner := Recipient;
  FOnError := Handler;
  if (Recipient <> nil) and (Recipient <> FSlot) and (Recipient <> FController) then
    Recipient.FreeNotification(Self);
end;

procedure TRuneLclBinding.ControllerClosing(Sender: TObject);
begin
  Close
end;

procedure TRuneLclBinding.RemoveObservers;
begin
  if FErrorOwner <> nil then
    WatchErrors(nil, nil);
  if FController <> nil then
    FController.RemoveFreeNotification(Self);
  if FSlot <> nil then
    FSlot.RemoveFreeNotification(Self);
  FSlot := nil;
  FController := nil;
end;

procedure TRuneLclBinding.Close;
begin
  CheckThread;
  if FLeased then
  begin
    if FController.CallbackActive then
      raise ERuneBridgeBusyError.CreateStatus('Close Rune LCL binding', RUNE_BUSY, 'Defer closing until the Rune callback returns');
    FController.CheckCanEndAttach(FLease); // veto before any native surface close
    // A user may have detached the raw slot. Even reuse of the same heap address cannot match a later attachment serial.
    if (FNativeSerial <> 0) and (FSlot <> nil) and FSlot.HostAttached and (FSlot.AttachmentSerial = FNativeSerial) then
      FSlot.DetachHost;
    FNativeSerial := 0;
    FController.SetDeferredErrorSignal(FLease, nil);
    if FDelivery <> nil then
      FDelivery.Cancel;
    FDelivery := nil;
    FController.EndAttach(FLease);
    FLeased := False;
  end;
  RemoveObservers;
end;

procedure TRuneLclBinding.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if Operation = opRemove then
  begin
    if AComponent = FErrorOwner then
    begin
      FErrorOwner := nil;
      FOnError := nil
    end;
    if FLeased and ((AComponent = FSlot) or (AComponent = FController)) then
      Close;
  end;
  inherited;
end;

procedure TRuneLclBinding.BeforeDestruction;
begin
  Close;
  inherited
end;

destructor TRuneLclBinding.Destroy;
begin
  if FLeased then
    Close;
  inherited
end;

end.
