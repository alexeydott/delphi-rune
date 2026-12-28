// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOwnerWindowScope;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses {$IFDEF FPC}Classes,SysUtils,SyncObjs,{$ELSE}System.Classes,System.SysUtils,System.SyncObjs,{$ENDIF}
  RuneBridge,RuneErrors,RuneOwnerWindowModel;
type
  /// <summary>Internal raw transport phase for claim, begin, publish, finish, decline or end.</summary>
  TRuneWindowRawKind=(rwrkClaim,rwrkBegin,rwrkPublish,rwrkFinish,rwrkDecline,rwrkEnd);
  // One opaque internal transport permit, never a public source receipt.
  /// <summary>Opaque single-use transport permit for one exact registered scope and receipt; never a public source-action receipt.</summary>
  TRuneWindowRawPermit=record
  private FScopeIdentity,FRegistration,FGeneration,FSerial:UInt64;FKind:TRuneWindowRawKind;FReceipt:TRuneWindowReceipt;
  end;
  // One exact registered weak host scope. No worker actor/callback/queue.
  /// <summary>Weak host-registration scope for exact raw window transport; owns no source provider queue or worker actor.</summary>
  TRuneOwnerWindowScope=class(TComponent)
  private
    FThread:NativeUInt;FScopeIdentity,FRegistration,FGeneration,FSerial:UInt64;
    FBoundOnce,FInProvider:Boolean;FPending:TRuneWindowRawPermit;
    procedure OwnerOnly;
  protected
    function ReserveRawCall(Kind:TRuneWindowRawKind;const Receipt:TRuneWindowReceipt):TRuneWindowRawPermit;
    procedure DiscardRawCall(const Permit:TRuneWindowRawPermit);
    procedure BeginPureProvider;
    procedure EndPureProvider;
  public
    /// <summary>Capture the creator thread and allocate a nonrecycled process-local scope identity.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Reject disposal during a pure provider turn or while an exact raw permit is outstanding.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Bind one nonzero registration and generation exactly once for this scope.</summary>
    procedure BindWindowRegistration(Registration,Generation:UInt64);
    /// <summary>Retire only the matching registration and generation; reject an active provider or pending raw permit.</summary>
    procedure RetireWindowRegistration(Registration,Generation:UInt64);
    // Host only: same current exact opaque receipt+operation, consumed once
    // before any raw/FFI call. Provider receives no permit during callbacks.
    /// <summary>Host-only single-use consumption of the exact pending permit before raw transport; never available during provider callbacks.</summary>
    function ConsumeRawCall(Registration,Generation:UInt64;Kind:TRuneWindowRawKind;const Receipt:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
  end;
/// <summary>Actual provider stacks block attachment teardown; unresolved raw read debt alone does not.</summary>
function RuneOwnerActualTurnBlocksDetach(WindowTurn,CellTurn,ManagedTurn,RibbonTurn:Boolean):Boolean;
implementation
{$IF DEFINED(MSWINDOWS)}uses {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};{$ENDIF}
var ScopeLock:{$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF};LastScopeIdentity:UInt64;
function RuneOwnerActualTurnBlocksDetach(WindowTurn,CellTurn,ManagedTurn,RibbonTurn:Boolean):Boolean;
begin Result:=WindowTurn or CellTurn or ManagedTurn or RibbonTurn end;
function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;
procedure Bad(const S:string);begin raise ERuneProtocolError.Create('Owner window scope: '+S)end;
constructor TRuneOwnerWindowScope.Create(AOwner:TComponent);
begin
 FThread:=ThreadNow;inherited Create(AOwner);
 // Process-local, nonrecycled even when a scope/host or its local registration
 // numbers are destroyed and recreated. No native pointer/ABI authority.
 ScopeLock.Acquire;
 try
  if LastScopeIdentity=High(UInt64)then Bad('scope identity exhausted');
  Inc(LastScopeIdentity);FScopeIdentity:=LastScopeIdentity
 finally ScopeLock.Release end
end;
procedure TRuneOwnerWindowScope.OwnerOnly;
begin if FThread<>ThreadNow then raise ERuneBridgeThreadError.CreateStatus('owner window scope',RUNE_WRONG_THREAD)end;
procedure TRuneOwnerWindowScope.BeforeDestruction;
begin OwnerOnly;if FInProvider or(FPending.FSerial<>0)then raise ERuneBridgeBusyError.CreateStatus('owner window scope disposal',RUNE_BUSY);inherited end;
procedure TRuneOwnerWindowScope.BindWindowRegistration(Registration,Generation:UInt64);
begin OwnerOnly;if FBoundOnce or(Registration=0)or(Generation=0)then Bad('one registration required');FBoundOnce:=True;FRegistration:=Registration;FGeneration:=Generation end;
procedure TRuneOwnerWindowScope.RetireWindowRegistration(Registration,Generation:UInt64);
begin OwnerOnly;if(FRegistration<>Registration)or(FGeneration<>Generation)then Exit;if FInProvider or(FPending.FSerial<>0)then Bad('registration busy');FRegistration:=0;FGeneration:=0 end;
function TRuneOwnerWindowScope.ReserveRawCall(Kind:TRuneWindowRawKind;const Receipt:TRuneWindowReceipt):TRuneWindowRawPermit;
begin OwnerOnly;if FInProvider or(FPending.FSerial<>0)or(FScopeIdentity=0)or(FRegistration=0)or(FGeneration=0)or not Receipt.Valid then Bad('no exact native phase');
 if FSerial=High(UInt64)then Bad('permit exhaustion');Inc(FSerial);FPending.FScopeIdentity:=FScopeIdentity;FPending.FRegistration:=FRegistration;FPending.FGeneration:=FGeneration;FPending.FSerial:=FSerial;FPending.FKind:=Kind;FPending.FReceipt:=Receipt;Result:=FPending
end;
procedure TRuneOwnerWindowScope.DiscardRawCall(const Permit:TRuneWindowRawPermit);
begin OwnerOnly;if(FScopeIdentity<>0)and(Permit.FScopeIdentity=FScopeIdentity)and(FPending.FScopeIdentity=FScopeIdentity)and
 (FPending.FSerial<>0)and(Permit.FSerial=FPending.FSerial)and(Permit.FRegistration=FPending.FRegistration)and(Permit.FGeneration=FPending.FGeneration)and(Permit.FKind=FPending.FKind)and Permit.FReceipt.Matches(FPending.FReceipt)then FPending:=Default(TRuneWindowRawPermit)end;
function TRuneOwnerWindowScope.ConsumeRawCall(Registration,Generation:UInt64;Kind:TRuneWindowRawKind;const Receipt:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
begin OwnerOnly;Result:=not FInProvider and(FScopeIdentity<>0)and(Permit.FScopeIdentity=FScopeIdentity)and(FPending.FScopeIdentity=FScopeIdentity)and
 (FRegistration<>0)and(FGeneration<>0)and(FRegistration=Registration)and(FGeneration=Generation)and(FPending.FSerial<>0)and
 (Permit.FRegistration=Registration)and(Permit.FGeneration=Generation)and(Permit.FSerial=FPending.FSerial)and(Permit.FKind=Kind)and(FPending.FKind=Kind)and Receipt.Matches(Permit.FReceipt)and Receipt.Matches(FPending.FReceipt);
 if Result then FPending:=Default(TRuneWindowRawPermit)
end;
procedure TRuneOwnerWindowScope.BeginPureProvider;
begin OwnerOnly;if FInProvider or(FPending.FSerial<>0)or(FRegistration=0)then Bad('unexpected provider phase');FInProvider:=True end;
procedure TRuneOwnerWindowScope.EndPureProvider;
begin OwnerOnly;FInProvider:=False end;
initialization
 ScopeLock:={$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF}.Create;
finalization
 ScopeLock.Free;
end.
