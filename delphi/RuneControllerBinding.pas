// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerBinding;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, RuneBridge, RuneHostController, RuneControllerQueue;

type
  /// <summary>Handles a borrowed Pascal event error on the main thread, outside controller-managed Rune callbacks.</summary>
  TRuneBindingError = procedure(Sender: TObject; E: Exception) of object;

  /// <summary>Shared RAD VCL/FMX lease, lifetime and deferred error protocol for one native Rune slot.</summary>
  /// <remarks>The slot owns the binding, not the controller. Perform teardown on the UI thread, outside a Rune
  /// callback. A native presentation must attach atomically, and issue a new nonzero serial on every fresh
  /// attachment. No application delegate, message hook, idle handler or exception handler is replaced.</remarks>
  TRuneControllerBinding = class abstract(TComponent)
  private
    FSlot, FErrorOwner: TComponent;
    FController: TRuneHostController;
    FOnError: TRuneBindingError;
    FLease: TRuneHostLease;
    FSerial: UInt64;
    FLeased: Boolean;
    FThreadId: NativeUInt;
    FDelivery: IRuneQueuedDelivery;
    procedure CheckThread;
    procedure DeliverPendingError;
    procedure ControllerClosing(Sender: TObject);
    procedure RemoveObservers;
  protected
    /// <summary>Validate both endpoints and acquire the native presentation and controller lease as a unit.</summary>
    constructor CreateBinding(AController: TRuneHostController; ASlot: TComponent);
    /// <summary>True if the toolkit slot currently has any native attachment, including raw SDK attachments.</summary>
    function SlotAttached(ASlot: TComponent): Boolean; virtual; abstract;
    /// <summary>Return the currently published monotonic attachment serial; it does not change when an HWND is recreated.</summary>
    function SlotSerial(ASlot: TComponent): UInt64; virtual; abstract;
    /// <summary>Check this exact borrowed controller and live toolkit attachment without exposing its lease.</summary>
    /// <remarks>Owner-thread, local identity only; neither rendering nor input authority.</remarks>
    function OwnsCurrentAttachment(AController:TRuneHostController;ASlot:TComponent;
      ExpectedSerial:UInt64):Boolean;
    /// <summary>Attach a borrowed host. Failure must leave the toolkit slot unbound.</summary>
    procedure AttachSlot(ASlot: TComponent; AHost: PRuneHost); virtual; abstract;
    /// <summary>Close the native session; a failure must be reported without pretending it detached.</summary>
    procedure DetachSlot(ASlot: TComponent); virtual; abstract;
    /// <summary>Delegate a retained exception to this toolkit's existing exception policy in the current except block.</summary>
    procedure DefaultError(E: Exception); virtual; abstract;
    /// <summary>Retire when an endpoint goes away and clear weak error receivers before their destruction.</summary>
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Reject destructive in-callback calls before component teardown starts.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Close the attachment first. Neither the native slot nor the portable controller is owned here.</summary>
    destructor Destroy; override;
    /// <summary>Idempotently detach only this exact native attachment, then return its controller lease.</summary>
    /// <remarks>For an enclosing application owner, guard and disarm its own queued/source work first. Close this binding before
    /// the controller's CheckCanClose or Close, even if the toolkit slot is hidden. Allow enclosing destruction only after both
    /// closes succeed; on failure keep the remaining owned cleanup and retry cleanup alone, not an admitted business action.</remarks>
    procedure Close;
    /// <summary>Register a weak component-owned error method; nil/nil restores the application's existing policy.</summary>
    procedure WatchErrors(Recipient: TComponent; Handler: TRuneBindingError);
    /// <summary>True while the controller lease is held, even when the native presentation is hidden.</summary>
    property Active: Boolean read FLeased;
  end;

implementation

uses RuneErrors;

function CurrentThread: NativeUInt; inline;
begin
  Result := TThread.CurrentThread.ThreadID
end;

constructor TRuneControllerBinding.CreateBinding(AController: TRuneHostController; ASlot: TComponent);
var
  Host: PRuneHost;
begin
  // Do not touch a toolkit object or insert anything in an owner list on a worker thread.
  if CurrentThread <> MainThreadID then
    raise ERuneBridgeThreadError.CreateStatus('Bind native Rune', RUNE_WRONG_THREAD, 'Use the main UI thread');
  if AController = nil then
    raise EArgumentNilException.Create('AController');
  if ASlot = nil then
    raise EArgumentNilException.Create('ASlot');
  if (csDestroying in AController.ComponentState) or (csDestroying in ASlot.ComponentState) then
    raise ERuneBridgeBusyError.CreateStatus('Bind native Rune', RUNE_BUSY, 'An endpoint is being destroyed');
  if SlotAttached(ASlot) then
    raise ERuneBridgeBusyError.CreateStatus('Bind native Rune', RUNE_BUSY, 'The slot already hosts a Rune session');
  inherited Create(ASlot);
  FThreadId := CurrentThread;
  FSlot := ASlot;
  FController := AController;
  Host := FController.BeginAttach(FLease);
  FLeased := True;
  try
    AttachSlot(FSlot, Host);
    FSerial := SlotSerial(FSlot);
    FSlot.FreeNotification(Self);
    FController.FreeNotification(Self);
    FDelivery := CreateRuneQueuedDelivery(DeliverPendingError);
    FController.SetDetachHandler(FLease, ControllerClosing);
    FController.SetDeferredErrorSignal(FLease, FDelivery.SignalHandler);
  except
    Close;
    raise;
  end;
end;

procedure TRuneControllerBinding.CheckThread;
begin
  if (FThreadId <> 0) and (FThreadId <> CurrentThread) then
    raise ERuneBridgeThreadError.CreateStatus('Native Rune binding', RUNE_WRONG_THREAD, 'Use the slot owner thread');
end;

function TRuneControllerBinding.OwnsCurrentAttachment(AController:TRuneHostController;
  ASlot:TComponent;ExpectedSerial:UInt64):Boolean;
begin
  CheckThread;Result:=False;
  if not FLeased or (csDestroying in ComponentState) or (AController=nil)
    or (ASlot=nil) or (FController<>AController) or (FSlot<>ASlot)
    or (ExpectedSerial=0) or (FSerial<>ExpectedSerial) then Exit;
  if (csDestroying in AController.ComponentState) or (csDestroying in ASlot.ComponentState)
    or not AController.Attached or not SlotAttached(ASlot) then Exit;
  Result:=SlotSerial(ASlot)=ExpectedSerial
end;

procedure TRuneControllerBinding.DeliverPendingError;
var
  Handler: TRuneBindingError;
begin
  if not FLeased then
    Exit;
  // Another controller can have entered a nested native event loop before the queued message is inspected.
  if FController.CallbackActive then
  begin
    FController.DeferErrorSignal(FLease);
    Exit
  end;
  Handler := FOnError;
  try
    FController.CheckCallbackError
  except
    on E: Exception do
      if Assigned(Handler) then
        Handler(Self, E)
      else
        DefaultError(E)
  end;
  // A handler may synchronously release this binding now. Do not dereference Self afterwards.
end;

procedure TRuneControllerBinding.WatchErrors(Recipient: TComponent; Handler: TRuneBindingError);
begin
  CheckThread;
  if Assigned(Handler) <> (Recipient <> nil) then
    raise EArgumentException.Create('Supply a recipient and its method together');
  if Assigned(Handler) and (TMethod(Handler).Data <> Pointer(Recipient)) then
    raise EArgumentException.Create('The error method must belong to its recipient');
  if (Recipient <> nil) and (csDestroying in Recipient.ComponentState) then
    raise EArgumentException.Create('The error recipient is being destroyed');
  if (FErrorOwner <> nil) and (FErrorOwner <> FSlot) and (FErrorOwner <> FController) then
    FErrorOwner.RemoveFreeNotification(Self);
  FErrorOwner := Recipient;
  FOnError := Handler;
  if (Recipient <> nil) and (Recipient <> FSlot) and (Recipient <> FController) then
    Recipient.FreeNotification(Self);
end;

procedure TRuneControllerBinding.ControllerClosing(Sender: TObject);
begin
  Close
end;

procedure TRuneControllerBinding.RemoveObservers;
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

procedure TRuneControllerBinding.Close;
begin
  CheckThread;
  if FLeased then
  begin
    if FController.CallbackActive then
      raise ERuneBridgeBusyError.CreateStatus('Close native Rune binding', RUNE_BUSY, 'Defer closing until the Rune callback returns');
    FController.CheckCanEndAttach(FLease); // veto before any native surface close
    // Raw callers can already have replaced the session (including at the very same heap address).
    if (FSerial <> 0) and (FSlot <> nil) and SlotAttached(FSlot) and (SlotSerial(FSlot) = FSerial) then
      DetachSlot(FSlot);
    FSerial := 0;
    FController.SetDeferredErrorSignal(FLease, nil);
    if FDelivery <> nil then
      FDelivery.Cancel;
    FDelivery := nil;
    FController.EndAttach(FLease);
    FLeased := False;
  end;
  RemoveObservers;
end;

procedure TRuneControllerBinding.Notification(AComponent: TComponent; Operation: TOperation);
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

procedure TRuneControllerBinding.BeforeDestruction;
begin
  Close;
  inherited
end;

destructor TRuneControllerBinding.Destroy;
begin
  if FLeased then
    Close;
  inherited
end;

end.
