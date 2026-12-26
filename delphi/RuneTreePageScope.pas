// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTreePageScope;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneErrors,RuneTreePages;

type
  /// <summary>Native tree transport operation associated with a one-use internal permit: read or publication patch.</summary>
  TRuneTreeRawKind=(rtrkGet,rtrkPatch);
  /// <summary>Exact one-use internal transport permit. Not a source-action receipt.</summary>
  TRuneTreeRawPermit=record
  private
    FRegistry,FAttachment,FSerial:UInt64;
    FKind:TRuneTreeRawKind;
  end;
  /// <summary>Internal ownerless exact document page-scope witness.</summary>
  /// <remarks>Owns one page registry. The document holds only a weak component
  /// registration, and explicitly retires it after a successful native replacement,
  /// detach or host destruction. No virtual source callback or second scheduler.</remarks>
  TRuneTreePageScope=class(TComponent)
  private
    FRegistry:TRuneTreePageRegistry;
    FThread:NativeUInt;
    FAttachment,FRetiringAttachment:UInt64;
    FRawSerial:UInt64;
    FRawPermit:TRuneTreeRawPermit;
    FWasBound,FOperation:Boolean;
    FTerminalRetirements:TRuneTreePageRetirements;
    function GetBusy:Boolean;
    function GetRetirementDebt:Boolean;
    function RawPhase(Kind:TRuneTreeRawKind):Boolean;
    procedure OwnerOnly;
  protected
    procedure CheckOwnerThread;
    procedure BeginOperation;
    procedure EndOperation;
    /// <summary>Issue the exact next one-use native transport permit without entering Rust.</summary>
    function ReserveRawCall(Kind:TRuneTreeRawKind):TRuneTreeRawPermit;
    /// <summary>Retire only an unconsumed matching permit after a preflight refusal/exception.</summary>
    procedure DiscardRawCall(const Permit:TRuneTreeRawPermit);
    property PageRegistry:TRuneTreePageRegistry read FRegistry;
  public
    /// <summary>Create an ownerless page scope and registry bound to the creating UI thread.</summary>
    constructor Create;reintroduce;
    /// <summary>Reject destruction while an owner operation, document attachment or incomplete retirement remains live.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Destroy the retired page registry after owner-thread destruction checks have succeeded.</summary>
    destructor Destroy;override;
    /// <summary>Internal document registration, once per ownerless scope.</summary>
    procedure BindNativeAttachment(Attachment:UInt64);
    /// <summary>Retire matching actual document attachment, once, outside native callback.</summary>
    /// <remarks>Exact detached cancellation outcomes are retained in this witness;
    /// no native call, borrowed callback or implicit user action.</remarks>
    procedure RetireNativeAttachment(Attachment:UInt64);
    /// <summary>Internal document transport: spend the same exact pending raw permit, once.</summary>
    function ConsumeRawCall(Attachment:UInt64;Kind:TRuneTreeRawKind;const Permit:TRuneTreeRawPermit):Boolean;
    /// <summary>Take the exact lifecycle cancellation report once, including failures.</summary>
    function TakeRetiredPages:TRuneTreePageRetirements;
    /// <summary>Current exact native document attachment, or zero before binding or after retirement.</summary>
    property Attachment:UInt64 read FAttachment;
    /// <summary>True during an owner operation or registry callback settlement; do not enter another owner turn.</summary>
    property Busy:Boolean read GetBusy;
    /// <summary>True while exact attachment retirement itself remains incomplete; distinct from a completed cancellation report.</summary>
    property HasRetirementDebt:Boolean read GetRetirementDebt;
  end;

implementation
{$IF DEFINED(MSWINDOWS)}uses {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};{$ENDIF}

function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;

procedure Bad(const Detail:string);
begin raise ERuneError.Create('Owner tree scope: '+Detail) end;

constructor TRuneTreePageScope.Create;
begin
  // Avoid same-owner FreeNotification elision. Document and caller manage
  // exact lifetime; this scope owns no source component or native host.
  inherited Create(nil);
  FThread:=ThreadNow;
  FRegistry:=TRuneTreePageRegistry.Create
end;

procedure TRuneTreePageScope.OwnerOnly;
begin if FThread<>ThreadNow then Bad('owner thread required') end;
procedure TRuneTreePageScope.CheckOwnerThread;
begin OwnerOnly end;

function TRuneTreePageScope.GetBusy:Boolean;
begin Result:=FOperation or ((FRegistry<>nil) and FRegistry.Busy) end;
function TRuneTreePageScope.GetRetirementDebt:Boolean;
begin Result:=FRetiringAttachment<>0 end;

procedure TRuneTreePageScope.BeginOperation;
begin
  OwnerOnly;
  if Busy or (FAttachment=0) then Bad('operation is busy or detached');
  FOperation:=True
end;

procedure TRuneTreePageScope.EndOperation;
begin
  OwnerOnly;FRawPermit:=Default(TRuneTreeRawPermit); FOperation:=False
end;

function TRuneTreePageScope.RawPhase(Kind:TRuneTreeRawKind):Boolean;
begin
  Result:=FOperation and(FAttachment<>0)and(FRegistry.Attachment=FAttachment);
  if Result then case Kind of
    rtrkPatch:Result:=FRegistry.NativeTurnActive;
    rtrkGet:Result:=not FRegistry.Busy;
  else Result:=False end
end;

function TRuneTreePageScope.ReserveRawCall(Kind:TRuneTreeRawKind):TRuneTreeRawPermit;
begin
  OwnerOnly;
  if not RawPhase(Kind)or(FRawPermit.FSerial<>0)then Bad('raw operation has no exact prepared phase');
  if FRawSerial=High(UInt64)then Bad('raw permit identity exhausted');
  Inc(FRawSerial);FRawPermit.FRegistry:=FRegistry.Identity;FRawPermit.FAttachment:=FAttachment;
  FRawPermit.FSerial:=FRawSerial;FRawPermit.FKind:=Kind;
  Result:=FRawPermit
end;

procedure TRuneTreePageScope.DiscardRawCall(const Permit:TRuneTreeRawPermit);
begin
  OwnerOnly;
  if(FRawPermit.FSerial<>0)and(Permit.FSerial=FRawPermit.FSerial)and
    (Permit.FRegistry=FRegistry.Identity)and(Permit.FRegistry=FRawPermit.FRegistry)and
    (Permit.FAttachment=FRawPermit.FAttachment)and(Permit.FKind=FRawPermit.FKind)then
    FRawPermit:=Default(TRuneTreeRawPermit)
end;

function TRuneTreePageScope.ConsumeRawCall(Attachment:UInt64;Kind:TRuneTreeRawKind;
  const Permit:TRuneTreeRawPermit):Boolean;
begin
  OwnerOnly;
  Result:=RawPhase(Kind)and(Attachment=FAttachment)and(FRawPermit.FSerial<>0)and
    (FRawPermit.FRegistry=FRegistry.Identity)and(FRawPermit.FAttachment=Attachment)and(FRawPermit.FKind=Kind)and
    (Permit.FRegistry=FRawPermit.FRegistry)and(Permit.FAttachment=Attachment)and(Permit.FSerial=FRawPermit.FSerial)and(Permit.FKind=Kind);
  if Result then FRawPermit:=Default(TRuneTreeRawPermit)
end;

procedure TRuneTreePageScope.BeforeDestruction;
begin
  OwnerOnly;
  if Busy or(FAttachment<>0) or HasRetirementDebt then Bad('retire the exact document attachment before destroy');
  inherited
end;

destructor TRuneTreePageScope.Destroy;
begin FreeAndNil(FRegistry); inherited end;

procedure TRuneTreePageScope.BindNativeAttachment(Attachment:UInt64);
begin
  OwnerOnly;
  if Busy or FWasBound or (Attachment=0) or (FAttachment<>0) then Bad('scope is already bound or retired');
  FRegistry.Attach(Attachment);
  FAttachment:=Attachment;FWasBound:=True
end;

procedure TRuneTreePageScope.RetireNativeAttachment(Attachment:UInt64);
begin
  OwnerOnly;
  if (Attachment=0) or((Attachment<>FAttachment) and(Attachment<>FRetiringAttachment)) then Exit;
  if Busy then Bad('retire only outside the exact owner turn');
  // One-use local revocation BEFORE actual work cancellation. The registry
  // has already reserved every exact prior receipt's terminal report slot.
  FOperation:=True;
  try
    FAttachment:=0;FRetiringAttachment:=Attachment;FRawPermit:=Default(TRuneTreeRawPermit);
    if FRegistry.Attachment=Attachment then
      FRegistry.Retire(Attachment,FTerminalRetirements)
    // If an earlier typed uncertain publication already retired the
    // registry, that result retains its own debt, never cancel it again.
  finally
    // A failure BEFORE registry retirement leaves exact owed ownership;
    // an already consumed retirement cannot be replayed.
    if FRegistry.Attachment=0 then FRetiringAttachment:=0;
    FOperation:=False
  end
end;

function TRuneTreePageScope.TakeRetiredPages:TRuneTreePageRetirements;
begin
  OwnerOnly;
  if Busy or(FAttachment<>0) or HasRetirementDebt then Bad('lifecycle report is not terminal');
  Result:=FTerminalRetirements;FTerminalRetirements:=nil
end;
end.
