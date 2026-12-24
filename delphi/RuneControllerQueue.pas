// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerQueue;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes;

type
  /// <summary>A cancelable, coalescing RAD Delphi main-thread delivery for toolkit bindings.</summary>
  /// <remarks>This object does not own the bound receiver. Register SignalHandler solely as a transport.
  /// Unregister it and call Cancel before the receiver is freed, even if a delivery was already posted.</remarks>
  IRuneQueuedDelivery = interface
    ['{3FD1D203-8F23-45E9-91BF-CC1B37C8D384}']
    /// <summary>Return a non-owning method that schedules, but never directly invokes, the receiver on the main thread.</summary>
    function SignalHandler: TNotifyEvent;
    /// <summary>Disable future and queued calls permanently, including calls already dequeued into a local RTL batch.</summary>
    procedure Cancel;
  end;

  /// <summary>Create a main-thread-only delivery ticket. Keep it alive until its non-owning signal hook is unregistered.</summary>
  /// <remarks>Does not install a TApplication delegate or poll for new work. The caller must not invoke a returned
  /// hook after releasing this interface and must cancel before destroying the receiver. Use the controller's
  /// deferred-error protocol to reject dispatch during a nested native callback.</remarks>
function CreateRuneQueuedDelivery(Delivery: TThreadMethod): IRuneQueuedDelivery;

implementation

uses System.SysUtils, RuneBridge, RuneErrors;

type
  IQueuedRunner = interface
    procedure Deliver;
  end;

  TQueuedDelivery = class(TInterfacedObject, IRuneQueuedDelivery, IQueuedRunner)
  private
    FTarget: TThreadMethod; // Non-owning; the UI thread unregisters and revokes this before receiver destruction.
    FQueued: Boolean;
    procedure Signal(Sender: TObject);
  public
    constructor Create(Target: TThreadMethod);
    function SignalHandler: TNotifyEvent;
    procedure Cancel;
    procedure Deliver;
  end;

function IsMainThread: Boolean;
begin
  Result := TThread.CurrentThread.ThreadID = MainThreadID;
end;

procedure CheckMainThread;
begin
  if not IsMainThread then
    raise ERuneBridgeThreadError.CreateStatus('Rune queued delivery', RUNE_WRONG_THREAD, 'Create and cancel GUI deliveries on the RAD main thread');
end;

function CreateRuneQueuedDelivery(Delivery: TThreadMethod): IRuneQueuedDelivery;
begin
  CheckMainThread;
  if not Assigned(Delivery) then
    raise EArgumentNilException.Create('Delivery');
  Result := TQueuedDelivery.Create(Delivery);
end;

constructor TQueuedDelivery.Create(Target: TThreadMethod);
begin
  inherited Create;
  FTarget := Target;
end;

function TQueuedDelivery.SignalHandler: TNotifyEvent;
begin
  CheckMainThread;
  Result := Signal;
end;

procedure TQueuedDelivery.Signal(Sender: TObject);
var
  Ticket: IQueuedRunner;
begin
  // No bound UI state is inspected off-thread. Rune retains an erroneous off-thread callback for its owner.
  if not IsMainThread then
    Exit;
  if not Assigned(FTarget) or FQueued then
    Exit;
  FQueued := True;
  Ticket := Self;
  try
    // CheckSynchronize takes an entire batch off the global queue. RemoveQueuedEvents cannot cancel that
    // local copy; this captured reference keeps only the revocable ticket alive, never the receiving component.
    TThread.ForceQueue(nil,
      procedure
      begin
        Ticket.Deliver
      end);
  except
    FQueued := False;
    raise;
  end;
end;

procedure TQueuedDelivery.Cancel;
begin
  CheckMainThread;
  FTarget := nil;
end;

procedure TQueuedDelivery.Deliver;
var
  Target: TThreadMethod;
begin
  FQueued := False;
  Target := FTarget;
  if Assigned(Target) then
    Target();
  // The target can close or destroy itself during delivery. Do not touch it again.
end;

end.
