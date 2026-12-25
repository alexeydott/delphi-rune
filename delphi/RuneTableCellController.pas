// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableCellController;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel, RuneTableCellPresentation, RuneWireUtf8;

type
  TRuneTableCellController = class;
  /// <summary>A source callback raised or its transport failed; inspect Outcome before any new operation.</summary>
  ERuneTableCellCommandError = class(ERuneError)
  private FOutcome:TRuneTableCellOutcome;
  public
    /// <summary>Capture the original source failure and whether its effect is known.</summary>
    constructor CreateOutcome(const Detail: string; const Value: TRuneTableCellOutcome);
    /// <summary>Committed and indeterminate effects must never be replayed.</summary>
    property Outcome:TRuneTableCellOutcome read FOutcome;
  end;

  /// <summary>Borrowed scoped claim for exactly one source callback. Never retain this object.</summary>
  TRuneTableCellCommand = class sealed
  private
    FController:TRuneTableCellController;
    FProposal:TRuneTableCellProposal;
    FClaimId:UInt64;
    FCommitted,FUncertain:Boolean;
    FReply:string;
    constructor Create(AController:TRuneTableCellController;const Proposal:TRuneTableCellProposal;ClaimId:UInt64);
  public
    /// <summary>Exact native action and stable cell identity, not a fake VCL Sender or dataset record index.</summary>
    property Proposal:TRuneTableCellProposal read FProposal;
    /// <summary>Record irreversible owner effect immediately, before any further work or modal message pump.</summary>
    procedure MarkSourceCommitted;
    /// <summary>Retire this claim when an attempted source effect cannot be verified.</summary>
    /// <remarks>Sticky until terminal cleanup after the callback returns. A known committed
    /// effect remains committed; the view is retired. Never replay the operation.
    /// Replace the affected source page with an independently verified newer epoch.</remarks>
    procedure ReportIndeterminate;
    /// <summary>Accept the exact proposed cell at its captured revision; only valid for select, press or icon press.</summary>
    procedure AcceptSelection;
    /// <summary>Acknowledge a command without publishing a selection or modifying display data.</summary>
    procedure AcknowledgeCommand;
    /// <summary>Decline only a verified no-effect proposal. A prior committed or unknown effect is never erased.</summary>
    procedure Reject;
  end;

  /// <summary>Application-defined owner source; all business actions run outside native callbacks.</summary>
  /// <remarks>Accept checks exact live source incarnation and authorization without effects. Deliver may
  /// show a modal form or pump legitimate UI; the claimed receipt cannot reenter. Do not destroy the
  /// borrowed provider/controller/document while active; defer normal close until this call returns.</remarks>
  TRuneTableCellProvider = class abstract(TComponent)
  private FActive:Boolean;
  public
    /// <summary>Prevent destructive disposal while a source command remains active.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Pure source and native owner eligibility check for this exact claimed proposal.</summary>
    function Accept(const Proposal:TRuneTableCellProposal; const Current:TRuneTableCellState):Boolean; virtual; abstract;
    /// <summary>Execute the original typed owner behavior once; default response is rejection.</summary>
    procedure Deliver(Command:TRuneTableCellCommand; const Current:TRuneTableCellState); virtual; abstract;
  end;

  /// <summary>Deferred dispatch outcome; busy means no claim or source action was attempted. Delivered reports a source attempt, not necessarily success; inspect the typed outcome.</summary>
  TRuneTableCellDrainResult = (rtcdIdle, rtcdBusy, rtcdRejected, rtcdDelivered);

  /// <summary>One finite source-owned read-only cell table, attached to an existing Rune document.</summary>
  /// <remarks>No automatic dataset movement, sort, edit, cursor walk or clipboard access. CaptureEvent
  /// claims only this event route and copies one pending proposal; post DispatchPending to the owner UI loop.
  /// Never invoke DispatchPending from the synchronous Rune callback. A stale or rejected captured event
  /// must not fall through to a legacy control handler. Mode must be enabled before the real GUI is used.</remarks>
  TRuneTableCellController = class(TComponent)
  private
    FDoc:TRuneHostController;
    FProvider:TRuneTableCellProvider;
    FId:string;
    FThread:NativeUInt;
    FTreeGeneration,FOwnerGeneration:UInt64;
    FBusy,FInputAllowed,FHasPending,FInvalidated,FActiveInvalidated:Boolean;
    FPending:TRuneTableCellProposal;
    procedure OwnerOnly;
    procedure Idle;
    function Attached:Boolean;
    procedure RequireAttached;
    procedure SetInputAllowed(Value:Boolean);
    function SendReply(ClaimId:UInt64; const Json:string):TRuneTableCellOutcome;
    function NativePatch(const Json:string):TRuneTableVersion;
  protected
    procedure Notification(AComponent:TComponent; Operation:TOperation); override;
  public
    /// <summary>Create on the UI owner thread.</summary>
    constructor Create(AOwner:TComponent); override;
    /// <summary>Reject active destruction; decline an outstanding pending receipt before detaching.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release borrowed source/document notifications.</summary>
    destructor Destroy; override;
    /// <summary>Attach to the named current table and its explicitly supplied typed owner source.</summary>
    procedure Attach(Doc:TRuneHostController; const Id:string; Provider:TRuneTableCellProvider);
    /// <summary>Attach to a previously enabled read-only cell table.</summary>
    procedure AttachExisting(Doc:TRuneHostController; const Id:string; Provider:TRuneTableCellProvider);
    /// <summary>Detach only when inactive; decline any still-pending exact receipt first.</summary>
    procedure Detach;
    /// <summary>Explicitly enable read-only cell mode on the existing owner table version.</summary>
    function Enable(const Expected:TRuneTableVersion; SourceEpoch:UInt64;
      const Capabilities:TRuneTableCellCapabilities; const Active:TRuneTableActiveCell):TRuneTableVersion;
    /// <summary>Publish a bounded complete source page and exact active cell at the expected revision.</summary>
    function ReplaceAt(const Expected:TRuneTableVersion; SourceEpoch:UInt64;
      const Data:TRuneTableSnapshot; const Active:TRuneTableActiveCell):TRuneTableVersion;
    /// <summary>Enable read-only cell mode with immutable optional artwork and explicit row heights.</summary>
    function EnablePresented(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
      const Capabilities:TRuneTableCellCapabilities;const Active:TRuneTableActiveCell;
      const Presentation:TRuneTableCellPresentation):TRuneTableVersion;
    /// <summary>Replace the complete bounded page and its immutable presentation, retiring earlier drawn receipts.</summary>
    function ReplacePresentedAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
      const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;
      const Presentation:TRuneTableCellPresentation):TRuneTableVersion;
    /// <summary>Change only the selected cell, preserving the data incarnation.</summary>
    function SelectAt(const Expected:TRuneTableVersion; const Active:TRuneTableActiveCell):TRuneTableVersion;
    /// <summary>Read the current detached authoritative state.</summary>
    function ReadState:TRuneTableCellState; reintroduce;
    /// <summary>Copy a native proposal exactly once. rpdHandled means queued, not accepted.</summary>
    function CaptureEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
    /// <summary>Claim and execute one queued action outside the Rune callback; never automatically retry.</summary>
    function DispatchPending(out Outcome:TRuneTableCellOutcome):TRuneTableCellDrainResult;
    /// <summary>Retire the local pending action on native deactivation/hide/modal/source change.</summary>
    /// <remarks>The next deferred dispatch consumes/declines the exact old receipt without owner behavior.</remarks>
    procedure InvalidateReceipts;
    /// <summary>Native owner gate. Update on toolkit visibility, activation, modal and source retirement.</summary>
    property InputAllowed:Boolean read FInputAllowed write SetInputAllowed;
    /// <summary>True only while the exact owned action is being processed.</summary>
    property Active:Boolean read FBusy;
  end;

implementation

{$IF NOT DEFINED(FPC) AND DEFINED(MSWINDOWS)}uses Winapi.Windows;{$ENDIF}

function ThreadNow:NativeUInt;
begin
{$IFDEF FPC}Result:=System.GetCurrentThreadID;{$ELSE}
{$IFDEF MSWINDOWS}Result:=GetCurrentThreadId;{$ELSE}Result:=TThread.CurrentThread.ThreadID;{$ENDIF}{$ENDIF}
end;

constructor ERuneTableCellCommandError.CreateOutcome(const Detail:string;const Value:TRuneTableCellOutcome);
begin inherited Create(Detail);FOutcome:=Value end;

constructor TRuneTableCellCommand.Create(AController:TRuneTableCellController;
  const Proposal:TRuneTableCellProposal;ClaimId:UInt64);
begin inherited Create;FController:=AController;FProposal:=Proposal;FClaimId:=ClaimId;FReply:='{"op":"reject"}' end;

procedure TRuneTableCellCommand.MarkSourceCommitted;
var O:TRuneTableCellOutcome;
begin
  if FCommitted then Exit;
  // Preserve local source truth even if reporting the marker fails. Never retry
  // the business effect merely because its transport or view synchronization failed.
  FCommitted:=True;
  O:=FController.SendReply(FClaimId,'{"op":"mark_committed"}');
  if O.Terminal or (O.SourceStatus<>rtcsCommitted) then raise ERuneProtocolError.Create('Invalid source commit acknowledgement')
end;

procedure TRuneTableCellCommand.ReportIndeterminate;
begin
  FUncertain:=True;
  // Keep the native exact claim active until Deliver returns. A later
  // acknowledgement or local retirement must not erase an uncertain effect.
  FReply:='{"op":"abandon"}'
end;
procedure TRuneTableCellCommand.AcceptSelection;
begin if not FUncertain then FReply:=RuneTableCellAcceptJson(FProposal) end;
procedure TRuneTableCellCommand.AcknowledgeCommand;
begin if not FUncertain then FReply:='{"op":"command"}' end;
procedure TRuneTableCellCommand.Reject;
begin if not FUncertain then FReply:='{"op":"reject"}' end;

procedure TRuneTableCellProvider.BeforeDestruction;
begin
  if FActive then raise ERuneBridgeBusyError.CreateStatus('owner cell provider',RUNE_BUSY,'defer destruction until source command returns');
  inherited
end;

constructor TRuneTableCellController.Create(AOwner:TComponent);
begin inherited;FThread:=ThreadNow;FInputAllowed:=True end;
procedure TRuneTableCellController.OwnerOnly;
begin if FThread<>ThreadNow then raise ERuneBridgeThreadError.CreateStatus('owner cell',RUNE_WRONG_THREAD,'use the owner UI thread') end;
procedure TRuneTableCellController.Idle;
begin OwnerOnly;if FBusy then raise ERuneBridgeBusyError.CreateStatus('owner cell',RUNE_BUSY,'defer controller changes while the claimed source command is active') end;
procedure TRuneTableCellController.BeforeDestruction;
begin Idle;Detach;inherited end;
destructor TRuneTableCellController.Destroy;
begin Detach;inherited end;

procedure TRuneTableCellController.Notification(AComponent:TComponent;Operation:TOperation);
begin
  if Operation=opRemove then
  begin
    if AComponent=FDoc then begin FDoc:=nil;FInvalidated:=True;FHasPending:=False end;
    if AComponent=FProvider then begin FProvider:=nil;FInvalidated:=True end
  end;
  inherited
end;

function TRuneTableCellController.Attached:Boolean;
begin Result:=(FDoc<>nil) and not (csDestroying in FDoc.ComponentState) and FDoc.HasTree and (FDoc.Generation=FTreeGeneration) end;
procedure TRuneTableCellController.RequireAttached;
begin OwnerOnly;if not Attached then raise ERuneBridgeError.CreateStatus('owner cell',RUNE_STALE,'attach to the current tree') end;

procedure TRuneTableCellController.Attach(Doc:TRuneHostController;const Id:string;Provider:TRuneTableCellProvider);
begin
  Idle;if FDoc<>nil then raise ERuneError.Create('Detach the previous owner cell table first');
  if (Doc=nil) or (csDestroying in Doc.ComponentState) or not Doc.HasTree or
     (Provider=nil) or (csDestroying in Provider.ComponentState) or (Length(WireEncode(Id))=0) then
    raise ERuneError.Create('A live document, provider and exact owner cell table ID are required');
  Doc.FreeNotification(Self);
  try Provider.FreeNotification(Self) except Doc.RemoveFreeNotification(Self);raise end;
  FDoc:=Doc;FProvider:=Provider;FId:=Id;FTreeGeneration:=Doc.Generation;FOwnerGeneration:=0;
  FHasPending:=False;FInvalidated:=False
end;

procedure TRuneTableCellController.AttachExisting(Doc:TRuneHostController;const Id:string;Provider:TRuneTableCellProvider);
var S:TRuneTableCellState;
begin
  Attach(Doc,Id,Provider);
  try S:=ReadRuneTableCellState(FDoc.ReadTableCellJson(FId));FOwnerGeneration:=S.Stamp.Version.Generation
  except Detach;raise end
end;

procedure TRuneTableCellController.Detach;
var C:TRuneTableCellDrainResult;O:TRuneTableCellOutcome;D:TRuneHostController;P:TRuneTableCellProvider;
begin
  Idle;
  if FHasPending then
  begin
    InvalidateReceipts;
    C:=DispatchPending(O);
    if C=rtcdBusy then raise ERuneBridgeBusyError.CreateStatus('detach owner cell',RUNE_BUSY,'defer detachment until the pending receipt can be declined')
  end;
  D:=FDoc;P:=FProvider;FDoc:=nil;FProvider:=nil;FHasPending:=False;FOwnerGeneration:=0;FTreeGeneration:=0;
  if D<>nil then D.RemoveFreeNotification(Self);
  if P<>nil then P.RemoveFreeNotification(Self)
end;

function TRuneTableCellController.NativePatch(const Json:string):TRuneTableVersion;
begin
  RequireAttached;FDoc.PatchTableCellJson(FId,Json,Result.Generation,Result.Revision);
  if not Result.Valid then raise ERuneProtocolError.Create('Invalid committed table cell version')
end;

function TRuneTableCellController.Enable(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Capabilities:TRuneTableCellCapabilities;const Active:TRuneTableActiveCell):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellEnableJson(Expected,SourceEpoch,Capabilities,Active));FOwnerGeneration:=Result.Generation end;
function TRuneTableCellController.ReplaceAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellReplaceJson(Expected,SourceEpoch,Data,Active));InvalidateReceipts end;
function TRuneTableCellController.EnablePresented(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Capabilities:TRuneTableCellCapabilities;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellEnablePresentedJson(Expected,SourceEpoch,Capabilities,Active,Presentation));FOwnerGeneration:=Result.Generation end;
function TRuneTableCellController.ReplacePresentedAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;
  const Presentation:TRuneTableCellPresentation):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellReplacePresentedJson(Expected,SourceEpoch,Data,Active,Presentation));InvalidateReceipts end;
function TRuneTableCellController.SelectAt(const Expected:TRuneTableVersion;const Active:TRuneTableActiveCell):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellSelectJson(Expected,Active));if not Result.Matches(Expected) then InvalidateReceipts end;
function TRuneTableCellController.ReadState:TRuneTableCellState;
begin
  RequireAttached;Result:=ReadRuneTableCellState(FDoc.ReadTableCellJson(FId));
  if (FOwnerGeneration<>0) and (Result.Stamp.Version.Generation<>FOwnerGeneration) then
    raise ERuneBridgeError.CreateStatus('read owner cell',RUNE_STALE,'table incarnation changed')
end;

procedure TRuneTableCellController.InvalidateReceipts;
begin OwnerOnly;if FHasPending then FInvalidated:=True;if FBusy then FActiveInvalidated:=True end;
procedure TRuneTableCellController.SetInputAllowed(Value:Boolean);
begin OwnerOnly;if FInputAllowed<>Value then begin FInputAllowed:=Value;InvalidateReceipts end end;

function TRuneTableCellController.CaptureEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
var P:TRuneTableCellProposal;
begin
  OwnerOnly;Result:=rpdUnclaimed;
  if (FId='') or (Event.ControlId<>FId) or (Event.Kind<>'table_cell_proposal') then Exit;
  Result:=rpdRejected;
  if not Attached or (FOwnerGeneration=0) or not FDoc.IsCurrentOwnerCellEvent(Event) then Exit;
  try P:=ReadRuneTableCellProposal(Event.Payload) except on ERuneProtocolError do Exit end;
  if P.Stamp.Version.Generation<>FOwnerGeneration then Exit;
  // A newer actual native edge retires the previous unclaimed receipt in
  // the actor. Keep only the newest copied proposal; only the exact raw
  // native claim can authorize execution, never this local serial ordering.
  // Native callback provenance is checked above. A newer actual callback can
  // queue during an older terminal cleanup; DispatchPending still fences Busy.
  if FHasPending and (P.Serial<=FPending.Serial) then Exit;
  FPending:=P;FHasPending:=True;FInvalidated:=not FInputAllowed or (FProvider=nil);
  Result:=rpdHandled
end;

function TRuneTableCellController.SendReply(ClaimId:UInt64;const Json:string):TRuneTableCellOutcome;
var Raw:TRuneTableCellReplyV1;
begin
  if FDoc=nil then raise ERuneBridgeError.CreateStatus('owner cell reply',RUNE_STALE,'document retired during source action');
  // Do not require the current tree here: an old exact claimed tombstone survives
  // a tree replacement, so source completion can still receive its diagnostic.
  FDoc.ReplyTableCellRaw(FId,ClaimId,Json,Raw);
  Result:=ReadRuneTableCellOutcome(Raw,ClaimId)
end;

function TRuneTableCellController.DispatchPending(out Outcome:TRuneTableCellOutcome):TRuneTableCellDrainResult;
var P:TRuneTableCellProposal;Raw:TRuneTableCellClaimV1;Current:TRuneTableCellState;Command:TRuneTableCellCommand;
  Provider:TRuneTableCellProvider;Allowed,ClaimActive,EffectMarked,Delivered,CleanupAttempted,SourceTurn:Boolean;Detail,CleanupJson:string;
  TurnDoc:TRuneHostController;TurnClaim:UInt64;
begin
  OwnerOnly;Outcome:=Default(TRuneTableCellOutcome);Result:=rtcdIdle;
  if not FHasPending then Exit;
  if FBusy or RuneHostCallbackActive or ((FDoc<>nil) and FDoc.CallbackActive) then Exit(rtcdBusy);
  P:=FPending;Allowed:=not FInvalidated and FInputAllowed;FHasPending:=False;FInvalidated:=False;
  Result:=rtcdRejected;
  if not Attached then Exit;
  FBusy:=True;FActiveInvalidated:=False;ClaimActive:=False;Command:=nil;EffectMarked:=False;Delivered:=False;CleanupAttempted:=False;
  SourceTurn:=False;TurnDoc:=nil;TurnClaim:=0;
  try
    if not FDoc.ClaimTableCellRaw(FId,P.Serial,P.Stamp.Version.Generation,P.Stamp.Version.Revision,P.Stamp.SourceEpoch,Raw) then Exit;
    ClaimActive:=True;
    try
      VerifyRuneTableCellClaim(Raw,P);
      Command:=TRuneTableCellCommand.Create(Self,P,Raw.ClaimId);
      Provider:=FProvider;
      if Allowed and (Provider<>nil) and not Provider.FActive and not (csDestroying in Provider.ComponentState) and Attached then
      begin
        Current:=ReadState;
        if Current.Interactive and Current.Presented and Current.Busy and Current.Stamp.Matches(P.Stamp) then
        begin
          TurnDoc:=FDoc;TurnClaim:=Raw.ClaimId;
          SourceTurn:=(TurnDoc<>nil) and TurnDoc.BeginOwnerCellSourceTurn(FId,TurnClaim);
          if SourceTurn then
          begin
          Provider.FActive:=True;
          try
            if Provider.Accept(P,Current) and FInputAllowed and not FActiveInvalidated and (FProvider=Provider) and Attached then
            begin
              // A provider is specified as a pure predicate, but it can
              // still pump or alter native geometry/source via another path.
              // Re-read the exact actor view after that call and before any
              // business behavior. Local retirement remains sticky.
              Current:=ReadState;
              if Current.Interactive and Current.Presented and Current.Busy and Current.Stamp.Matches(P.Stamp) and
                FInputAllowed and not FActiveInvalidated and (FProvider=Provider) and Attached and
                not (csDestroying in Provider.ComponentState) then
              begin Delivered:=True;Provider.Deliver(Command,Current) end
            end
          finally Provider.FActive:=False end
          end
        end
      end;
      EffectMarked:=Command.FCommitted;
      // A native owner may disappear and return during a legitimate modal pump.
      // Its local invalidation remains sticky for this claim even when the native
      // worker receives the coalesced lifecycle update later.
      if FActiveInvalidated or not Attached or (FProvider<>Provider) then Command.Reject;
      Outcome:=SendReply(Raw.ClaimId,Command.FReply);ClaimActive:=False;
      if not Outcome.Terminal then raise ERuneProtocolError.Create('Owner cell terminal reply did not complete');
      if Command.FCommitted then Outcome.SourceStatus:=rtcsCommitted;
      if Command.FUncertain then
      begin
        if not Command.FCommitted and (Outcome.SourceStatus<>rtcsCommitted) then Outcome.SourceStatus:=rtcsIndeterminate;
        Outcome.ViewStatus:=rtcvRetired;
      end;
      if (Command.FReply<>'{"op":"reject"}') or Command.FCommitted then Result:=rtcdDelivered;
    except
      on E:Exception do
      begin
        Detail:=string(E.ClassName)+': '+string(E.Message);
        if Command<>nil then EffectMarked:=EffectMarked or Command.FCommitted;
        if ClaimActive and (Raw.ClaimId<>0) and (FDoc<>nil) then
        begin
          CleanupAttempted:=True;
          if Delivered or EffectMarked then CleanupJson:='{"op":"abandon"}' else CleanupJson:='{"op":"reject"}';
          try Outcome:=SendReply(Raw.ClaimId,CleanupJson);ClaimActive:=False
          except { Keep the original source error; no operation is replayed. } end
        end;
        if EffectMarked then Outcome.SourceStatus:=rtcsCommitted
        else if Delivered and (Outcome.SourceStatus<>rtcsCommitted) then Outcome.SourceStatus:=rtcsIndeterminate;
        Outcome.ViewStatus:=rtcvRetired;
        raise ERuneTableCellCommandError.CreateOutcome(Detail,Outcome)
      end
    end
  finally
    // One best-effort terminal cleanup only if no earlier terminal response
    // completed. Never invoke Deliver again. Native host guards protect any
    // unresolved claim if communication itself has failed.
    if ClaimActive and not CleanupAttempted and (Raw.ClaimId<>0) and (FDoc<>nil) then
      try SendReply(Raw.ClaimId,'{"op":"abandon"}') except end;
    try Command.Free
    finally
      FBusy:=False;
      if SourceTurn and(FDoc=TurnDoc) and(TurnDoc<>nil) then
        TurnDoc.EndOwnerCellSourceTurn(FId,TurnClaim)
    end
  end
end;
end.
