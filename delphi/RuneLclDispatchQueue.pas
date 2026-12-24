// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneLclDispatchQueue;
{$mode objfpc}{$H+}{$interfaces COM}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes;

type
  /// <summary>A per-binding ticket for one deferred GTK2 main-loop delivery, revocable before receiver disposal.</summary>
  IRuneLclQueuedDelivery = interface
    ['{C5C9830A-730B-430D-93E8-C6A48258CF6D}']
    /// <summary>Transport only: queue at most one delivery; never invoke the application inline.</summary>
    function SignalHandler: TNotifyEvent;
    /// <summary>On the GTK owner thread, invalidate queued and future calls before freeing the receiver.</summary>
    procedure Cancel;
  end;

  /// <summary>Create an owner-thread delivery ticket without replacing global application handlers.</summary>
function CreateRuneLclQueuedDelivery(ADelivery: TThreadMethod): IRuneLclQueuedDelivery;

implementation

uses SysUtils, ctypes, Forms, RuneErrors, RuneBridge;

type
  TQueueTicket = class(TInterfacedObject, IRuneLclQueuedDelivery)
  private
    FTarget: TThreadMethod;
    FSource: Cardinal;
    procedure Signal(Sender: TObject);
    procedure Deliver;
  public
    constructor Create(ADelivery: TThreadMethod);
    function SignalHandler: TNotifyEvent;
    procedure Cancel;
  end;

function glib_idle(priority: cint; fn, data, freeFn: Pointer): cuint; cdecl; external 'libglib-2.0.so.0' name 'g_idle_add_full';
function glib_remove(source: cuint): LongBool; cdecl; external 'libglib-2.0.so.0' name 'g_source_remove';

procedure OwnerThread;
begin
  if GetCurrentThreadId <> MainThreadID then
    raise ERuneBridgeThreadError.CreateStatus('LCL controller delivery', RUNE_WRONG_THREAD, 'Use the Lazarus GUI thread')
end;

function QueueRun(Data: Pointer): LongBool; cdecl;
begin
  Result := False;
  // The GLib source holds a strong reference to the ticket until its destroy notify.
  // The ticket never owns the receiver and Cancel clears that reference before teardown.
  try
    TQueueTicket(Data).Deliver
  except
    // Do not unwind FPC exceptions through GTK, or install/change Application.OnException.
    try
      Application.HandleException(nil)
    except
    end;
  end;
end;

procedure QueueFreed(Data: Pointer); cdecl;
begin
  TQueueTicket(Data)._Release
end;

constructor TQueueTicket.Create(ADelivery: TThreadMethod);
begin
  inherited Create;
  FTarget := ADelivery
end;

function TQueueTicket.SignalHandler: TNotifyEvent;
begin
  OwnerThread;
  Result := @Signal
end;

procedure TQueueTicket.Signal(Sender: TObject);
begin
  // The portable controller retains incorrect-thread notifications for its owner. Never
  // inspect a receiver or schedule GTK work from such a callback.
  if GetCurrentThreadId <> MainThreadID then
    Exit;
  if (FSource <> 0) or not Assigned(FTarget) then
    Exit;
  _AddRef;
  FSource := glib_idle(100, @QueueRun, Self, @QueueFreed);
  if FSource = 0 then
    _Release;
end;

procedure TQueueTicket.Deliver;
var
  Call: TThreadMethod;
begin
  OwnerThread;
  FSource := 0;
  Call := FTarget;
  if Assigned(Call) then
    Call();
  // The method may have closed the binding; do not dereference the old target.
end;

procedure TQueueTicket.Cancel;
var
  Id: Cardinal;
begin
  OwnerThread;
  FTarget := nil;
  Id := FSource;
  FSource := 0;
  if Id <> 0 then
    glib_remove(Id); // also releases the source's retained reference
end;

function CreateRuneLclQueuedDelivery(ADelivery: TThreadMethod): IRuneLclQueuedDelivery;
begin
  OwnerThread;
  if not Assigned(ADelivery) then
    raise EArgumentNilException.Create('ADelivery');
  Result := TQueueTicket.Create(ADelivery);
end;

end.
