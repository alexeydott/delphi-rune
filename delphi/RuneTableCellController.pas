// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableCellController;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel, RuneTableCellPresentation, RuneWireUtf8, RuneEmbedded;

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
    FHeaderWitness:TRuneHeaderFilterNativeWitness;
    FCommitted,FUncertain:Boolean;
    FReply:string;
    constructor Create(AController:TRuneTableCellController;const Proposal:TRuneTableCellProposal;ClaimId:UInt64);
  public
    /// <summary>Exact native action and stable cell identity, not a fake VCL Sender or dataset record index.</summary>
    property Proposal:TRuneTableCellProposal read FProposal;
    /// <summary>Exact actual claimed token, borrowed for this command lifetime only.</summary>
    property ClaimId:UInt64 read FClaimId;
    /// <summary>Borrowed native negative witness for the exact local header proposal.
    /// It must be reattested after terminal dispatch, never used as a source claim.</summary>
    property HeaderFilterWitness:TRuneHeaderFilterNativeWitness read FHeaderWitness;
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
    /// <summary>Finish only the exact column-only local view request, no source effect.
    /// After DispatchPending returns an exact terminal no-effect/synchronized
    /// outcome, the owner can independently reattest and queue local Settings.</summary>
    procedure AcknowledgeHeaderFilter;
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
    FBusy,FInputAllowed,FHeaderFilterAllowed,FHasPending,FInvalidated,FActiveInvalidated:Boolean;
    FPending:TRuneTableCellProposal;
    FHeaderReceiver,FHeaderWatch:TComponent;
    FHeaderAdmission:TRuneHeaderFilterAdmissionFence;
    FHeaderCapture:TRuneHeaderFilterCapture;
    FHeaderCurrent:TRuneHeaderFilterCurrent;
    FPendingHeaderWitness:TRuneHeaderFilterNativeWitness;
    procedure ClearHeaderFilterNativeGuard;
    procedure HeaderNativeReceiverLost(Receiver:TComponent);
    function CaptureHeaderFilterNative(out W:TRuneHeaderFilterNativeWitness):Boolean;
    procedure OwnerOnly;
    procedure Idle;
    function Attached:Boolean;
    procedure RequireAttached;
    procedure SetInputAllowed(Value:Boolean);
    procedure SetHeaderFilterAllowed(Value:Boolean);
    function ProposalAllowed(const P:TRuneTableCellProposal):Boolean;
    function HeaderTargetCurrent(const P:TRuneTableCellProposal;const S:TRuneTableCellState):Boolean;
    function SendReply(ClaimId:UInt64; const Json:string):TRuneTableCellOutcome;
    function NativePatch(const Json:string):TRuneTableVersion;
    function TryReadPassiveCandidateAt(Doc:TRuneHostController;const Expected:TRuneTableVersion;
      ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;out State:TRuneTableCellState):Boolean;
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
    /// <summary>Atomic complete row-capability mask with the page snapshot CAS.</summary>
    function ReplaceWithCapabilitiesAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
      const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Capabilities:TRuneTableCellCapabilities):TRuneTableVersion;
    /// <summary>Replace the source page, active cell, presentation and complete capability mask in one exact-version operation.</summary>
    function ReplacePresentedWithCapabilitiesAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
      const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Presentation:TRuneTableCellPresentation;
      const Capabilities:TRuneTableCellCapabilities):TRuneTableVersion;
    /// <summary>Change only the selected cell, preserving the data incarnation.</summary>
    function SelectAt(const Expected:TRuneTableVersion; const Active:TRuneTableActiveCell):TRuneTableVersion;
    /// <summary>Read the current detached authoritative state.</summary>
    function ReadState:TRuneTableCellState; reintroduce;
    /// <summary>Read only an exact current passive empty finite model of this borrowed document.</summary>
    /// <remarks>Disarm InputAllowed and settle every prior receipt first. Denies a stale attachment,
    /// source/data/version, active or pending owner work, nonempty cells, selection or presentation.
    /// The result is detached model evidence only, not native Drawn, Presented or input permission.
    /// Read errors still propagate; False supplies no state or authority.</remarks>
    function TryReadPassiveEmptyAt(Doc:TRuneHostController;const Expected:TRuneTableVersion;
      ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;out State:TRuneTableCellState):Boolean;
    /// <summary>Read exact passive zero-row finite model with a real complete visible schema.</summary>
    /// <remarks>Caller supplies its exact detached ordered body schema and sort; other owner
    /// settings remain separately authoritative. Same disarmed exact attachment and no-debt
    /// guards as TryReadPassiveEmptyAt. No Presented, native, selection or source authority.</remarks>
    function TryReadPassiveNoRowsAt(Doc:TRuneHostController;const Expected:TRuneTableVersion;
      ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;const ExpectedData:TRuneTableSnapshot;
      out State:TRuneTableCellState):Boolean;
    /// <summary>Current idle header-only model with actual Drawn glyphs and row caps off.
    /// Owner global InputAllowed and header opt-in remain independently required.</summary>
    function TryReadHeaderOnlyAt(Doc:TRuneHostController;const Expected:TRuneTableVersion;
      ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;const ExpectedData:TRuneTableSnapshot;out State:TRuneTableCellState):Boolean;
    /// <summary>Copy a native proposal exactly once. rpdHandled means queued, not accepted.</summary>
    function CaptureEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
    /// <summary>Claim and execute one queued action outside the Rune callback; never automatically retry.</summary>
    function DispatchPending(out Outcome:TRuneTableCellOutcome):TRuneTableCellDrainResult;
    /// <summary>Retire the local pending action on native deactivation/hide/modal/source change.</summary>
    /// <remarks>The next deferred dispatch consumes/declines the exact old receipt without owner behavior.</remarks>
    procedure InvalidateReceipts;
    /// <summary>Native owner gate. Update on toolkit visibility, activation, modal and source retirement.</summary>
    property InputAllowed:Boolean read FInputAllowed write SetInputAllowed;
    /// <summary>Independent default-off local header admission. Actual current
    /// owner, Drawn and provider validation still required; never enables row input.</summary>
    property HeaderFilterAllowed:Boolean read FHeaderFilterAllowed write SetHeaderFilterAllowed;
    /// <summary>Register the exact weak owner native adapter for this attached controller.
    /// Both methods must belong to the same receiver. Optional; absent denies action8.
    /// Global InputAllowed remains mandatory even on header-only zero-row pages.</summary>
    procedure ConfigureHeaderFilterNativeGuard(Receiver:TComponent;Capture:TRuneHeaderFilterCapture;Current:TRuneHeaderFilterCurrent);
    /// <summary>Pure local permission only, not a Drawn/native or actor claim.</summary>
    function HeaderFilterInputEnabled:Boolean;
    /// <summary>Negative readiness check: the exact current weak native receiver
    /// and both registered methods must match the supplied toolkit adapter.
    /// No callback is invoked and no new native or actor authority is granted.</summary>
    function HeaderFilterGuardMatches(Receiver:TComponent;Capture:TRuneHeaderFilterCapture;Current:TRuneHeaderFilterCurrent):Boolean;
    /// <summary>Read-only owner-local negative admission stamp, not authority.</summary>
    function HeaderFilterAdmissionEpoch:UInt64;
    /// <summary>Negative continuity check on the exact copied command witness, after
    /// terminal DispatchPending and before any later local Settings handoff.</summary>
    function HeaderFilterWitnessCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
    /// <summary>True only while the exact owned action is being processed.</summary>
    property Active:Boolean read FBusy;
  end;

/// <summary>Pure exact receiver/method identity comparator; never invokes a method.</summary>
function RuneHeaderFilterGuardMethodsMatch(Receiver,ExpectedReceiver:TComponent;
  Capture,ExpectedCapture:TRuneHeaderFilterCapture;Current,ExpectedCurrent:TRuneHeaderFilterCurrent):Boolean;

implementation

{$IF NOT DEFINED(FPC) AND DEFINED(MSWINDOWS)}uses Winapi.Windows;{$ENDIF}

type
  // Ownerless independent observer: TComponent skips direct FreeNotification
  // registration when both components share a nonnil owner. Never share the
  // document/provider reciprocal notification with this native guard.
  THeaderFilterWatch=class(TComponent)
  private
    FController:TRuneTableCellController;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  end;
procedure THeaderFilterWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin
  if (Operation=opRemove)and(FController<>nil)then FController.HeaderNativeReceiverLost(AComponent);
  inherited
end;

function RuneHeaderFilterGuardMethodsMatch(Receiver,ExpectedReceiver:TComponent;
  Capture,ExpectedCapture:TRuneHeaderFilterCapture;Current,ExpectedCurrent:TRuneHeaderFilterCurrent):Boolean;
begin
  Result:=(Receiver<>nil)and(Receiver=ExpectedReceiver)and
    Assigned(Capture)and Assigned(ExpectedCapture)and Assigned(Current)and Assigned(ExpectedCurrent)and
    (TMethod(Capture).Data=Pointer(Receiver))and(TMethod(ExpectedCapture).Data=Pointer(Receiver))and
    (TMethod(Current).Data=Pointer(Receiver))and(TMethod(ExpectedCurrent).Data=Pointer(Receiver))and
    (TMethod(Capture).Code=TMethod(ExpectedCapture).Code)and(TMethod(Current).Code=TMethod(ExpectedCurrent).Code)
end;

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
  if FProposal.Action=rtcOpenHeaderFilter then raise ERuneProtocolError.Create('Local header view cannot commit source');
  if FCommitted then Exit;
  // Preserve local source truth even if reporting the marker fails. Never retry
  // the business effect merely because its transport or view synchronization failed.
  FCommitted:=True;
  O:=FController.SendReply(FClaimId,'{"op":"mark_committed"}');
  if O.Terminal or (O.SourceStatus<>rtcsCommitted) then raise ERuneProtocolError.Create('Invalid source commit acknowledgement')
end;

procedure TRuneTableCellCommand.ReportIndeterminate;
begin
  if FProposal.Action=rtcOpenHeaderFilter then raise ERuneProtocolError.Create('Local header view cannot abandon source');
  FUncertain:=True;
  // Keep the native exact claim active until Deliver returns. A later
  // acknowledgement or local retirement must not erase an uncertain effect.
  FReply:='{"op":"abandon"}'
end;
procedure TRuneTableCellCommand.AcceptSelection;
begin if not FUncertain then FReply:=RuneTableCellAcceptJson(FProposal) end;
procedure TRuneTableCellCommand.AcknowledgeCommand;
begin
 if FProposal.Action=rtcOpenHeaderFilter then raise ERuneProtocolError.Create('Use exact local header acknowledgement');
 if not FUncertain then FReply:='{"op":"command"}'
end;
procedure TRuneTableCellCommand.AcknowledgeHeaderFilter;
begin
 if (FProposal.Action<>rtcOpenHeaderFilter) or not FProposal.HeaderColumn.Valid or FCommitted or FUncertain then
   raise ERuneProtocolError.Create('Exact local header view claim required');
 FReply:='{"op":"header_view"}'
end;
procedure TRuneTableCellCommand.Reject;
begin if not FUncertain then FReply:='{"op":"reject"}' end;

procedure TRuneTableCellProvider.BeforeDestruction;
begin
  if FActive then raise ERuneBridgeBusyError.CreateStatus('owner cell provider',RUNE_BUSY,'defer destruction until source command returns');
  inherited
end;

constructor TRuneTableCellController.Create(AOwner:TComponent);
begin inherited;FThread:=ThreadNow;FInputAllowed:=True;FHeaderAdmission.Cut end;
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
    if AComponent=FDoc then begin FDoc:=nil;FInvalidated:=True;FHasPending:=False;FHeaderFilterAllowed:=False;InvalidateReceipts end;
    if AComponent=FProvider then begin FProvider:=nil;FInvalidated:=True;FHeaderFilterAllowed:=False;InvalidateReceipts end;
    HeaderNativeReceiverLost(AComponent)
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
  FHasPending:=False;FInvalidated:=False;FHeaderFilterAllowed:=False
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
  ClearHeaderFilterNativeGuard;D:=FDoc;P:=FProvider;FDoc:=nil;FProvider:=nil;FHasPending:=False;FOwnerGeneration:=0;FTreeGeneration:=0;FHeaderFilterAllowed:=False;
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
function TRuneTableCellController.ReplaceWithCapabilitiesAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Capabilities:TRuneTableCellCapabilities):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellReplaceCapabilitiesJson(Expected,SourceEpoch,Data,Active,Capabilities));InvalidateReceipts end;
function TRuneTableCellController.ReplacePresentedWithCapabilitiesAt(const Expected:TRuneTableVersion;SourceEpoch:UInt64;
  const Data:TRuneTableSnapshot;const Active:TRuneTableActiveCell;const Presentation:TRuneTableCellPresentation;
  const Capabilities:TRuneTableCellCapabilities):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellReplacePresentedCapabilitiesJson(Expected,SourceEpoch,Data,Active,Presentation,Capabilities));InvalidateReceipts end;

function TRuneTableCellController.SelectAt(const Expected:TRuneTableVersion;const Active:TRuneTableActiveCell):TRuneTableVersion;
begin Idle;Result:=NativePatch(RuneTableCellSelectJson(Expected,Active));if not Result.Matches(Expected) then InvalidateReceipts end;
function TRuneTableCellController.ReadState:TRuneTableCellState;
begin
  RequireAttached;Result:=ReadRuneTableCellState(FDoc.ReadTableCellJson(FId));
  if (FOwnerGeneration<>0) and (Result.Stamp.Version.Generation<>FOwnerGeneration) then
    raise ERuneBridgeError.CreateStatus('read owner cell',RUNE_STALE,'table incarnation changed')
end;

function TRuneTableCellController.TryReadPassiveCandidateAt(Doc:TRuneHostController;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  out State:TRuneTableCellState):Boolean;
var Candidate:TRuneTableCellState;
  function CurrentLocal:Boolean;
  begin
    Result:=False;
    if (Doc=nil) or (Doc<>FDoc) or (csDestroying in ComponentState) or (FProvider=nil) then Exit;
    if not Attached or (csDestroying in FProvider.ComponentState) then Exit;
    if Doc.CallbackActive or FBusy or FInputAllowed or FHeaderFilterAllowed or FHasPending or FProvider.FActive then Exit;
    Result:=Expected.Valid and (FOwnerGeneration=Expected.Generation)
      and (ExpectedDataEpoch<>0) and (ExpectedSourceEpoch<>0)
  end;
begin
  OwnerOnly;State:=Default(TRuneTableCellState);Result:=False;
  if not CurrentLocal then Exit;
  Candidate:=ReadState;
  if not CurrentLocal then Exit;
  State:=Candidate;Result:=True
end;

function TRuneTableCellController.TryReadPassiveEmptyAt(Doc:TRuneHostController;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  out State:TRuneTableCellState):Boolean;
var Candidate:TRuneTableCellState;
begin
  State:=Default(TRuneTableCellState);Result:=False;
  if not TryReadPassiveCandidateAt(Doc,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,Candidate) then Exit;
  if not RuneTableCellPassiveEmptyMatches(Candidate,Expected,ExpectedDataEpoch,ExpectedSourceEpoch) then Exit;
  State:=Candidate;Result:=True
end;

function TRuneTableCellController.TryReadPassiveNoRowsAt(Doc:TRuneHostController;
  const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;
  const ExpectedData:TRuneTableSnapshot;out State:TRuneTableCellState):Boolean;
var Candidate:TRuneTableCellState;
begin
  State:=Default(TRuneTableCellState);Result:=False;
  if not TryReadPassiveCandidateAt(Doc,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,Candidate) then Exit;
  if not RuneTableCellPassiveNoRowsMatches(Candidate,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedData) then Exit;
  State:=Candidate;Result:=True
end;

function TRuneTableCellController.TryReadHeaderOnlyAt(Doc:TRuneHostController;const Expected:TRuneTableVersion;
  ExpectedDataEpoch,ExpectedSourceEpoch:UInt64;const ExpectedData:TRuneTableSnapshot;out State:TRuneTableCellState):Boolean;
var Candidate:TRuneTableCellState;Epoch:UInt64;
  function CurrentLocal:Boolean;
  begin
    Result:=(Doc<>nil)and(Doc=FDoc)and Attached and not(csDestroying in ComponentState)and(FProvider<>nil)and
      not(csDestroying in FProvider.ComponentState)and not Doc.CallbackActive and not FBusy and not FHasPending and not FProvider.FActive and
      HeaderFilterInputEnabled and(FHeaderReceiver<>nil)and not(csDestroying in FHeaderReceiver.ComponentState)and(FHeaderWatch<>nil)and FHeaderAdmission.Matches(Epoch)and
      Expected.Valid and(FOwnerGeneration=Expected.Generation);
  end;
begin
  OwnerOnly;State:=Default(TRuneTableCellState);Result:=False;Epoch:=FHeaderAdmission.Epoch;
  if not CurrentLocal then Exit;
  Candidate:=ReadState;
  if not CurrentLocal or not RuneTableCellHeaderOnlyMatches(Candidate,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedData)then Exit;
  State:=Candidate;Result:=True
end;

procedure TRuneTableCellController.InvalidateReceipts;
begin OwnerOnly;FHeaderAdmission.Cut;if FHasPending then FInvalidated:=True;if FBusy then FActiveInvalidated:=True end;
procedure TRuneTableCellController.SetInputAllowed(Value:Boolean);
begin OwnerOnly;if FInputAllowed<>Value then begin FInputAllowed:=Value;InvalidateReceipts end end;
procedure TRuneTableCellController.SetHeaderFilterAllowed(Value:Boolean);
begin OwnerOnly;if FHeaderFilterAllowed<>Value then begin FHeaderFilterAllowed:=Value;InvalidateReceipts end end;
function TRuneTableCellController.ProposalAllowed(const P:TRuneTableCellProposal):Boolean;
begin
 if P.Action=rtcOpenHeaderFilter then Result:=HeaderFilterInputEnabled
 else Result:=FInputAllowed
end;
function TRuneTableCellController.HeaderFilterInputEnabled:Boolean;
begin OwnerOnly;Result:=FInputAllowed and FHeaderFilterAllowed and(FHeaderAdmission.Epoch<>0) end;
function TRuneTableCellController.HeaderFilterGuardMatches(Receiver:TComponent;Capture:TRuneHeaderFilterCapture;Current:TRuneHeaderFilterCurrent):Boolean;
begin
  OwnerOnly;
  Result:=HeaderFilterInputEnabled and Attached and
    (Receiver<>nil)and(Receiver=FHeaderReceiver)and(Receiver<>Self)and(Receiver<>FDoc)and(Receiver<>FProvider)and
    not(csDestroying in Receiver.ComponentState)and(FHeaderWatch<>nil)and
    not(csDestroying in FHeaderWatch.ComponentState)and(THeaderFilterWatch(FHeaderWatch).FController=Self)and
    RuneHeaderFilterGuardMethodsMatch(FHeaderReceiver,Receiver,FHeaderCapture,Capture,FHeaderCurrent,Current)
end;
function TRuneTableCellController.HeaderFilterAdmissionEpoch:UInt64;
begin OwnerOnly;Result:=FHeaderAdmission.Epoch end;

procedure TRuneTableCellController.HeaderNativeReceiverLost(Receiver:TComponent);
begin
  if (Receiver=nil)or(Receiver<>FHeaderReceiver)then Exit;
  FHeaderReceiver:=nil;FHeaderCapture:=nil;FHeaderCurrent:=nil;FHeaderFilterAllowed:=False;InvalidateReceipts
end;

procedure TRuneTableCellController.ClearHeaderFilterNativeGuard;
var Old:TComponent;Watch:THeaderFilterWatch;
begin
  Old:=FHeaderReceiver;Watch:=THeaderFilterWatch(FHeaderWatch);
  FHeaderWatch:=nil;FHeaderReceiver:=nil;FHeaderCapture:=nil;FHeaderCurrent:=nil;
  FPendingHeaderWitness:=Default(TRuneHeaderFilterNativeWitness);
  FHeaderFilterAllowed:=False;InvalidateReceipts;
  if Watch<>nil then
  begin
    Watch.FController:=nil;
    if Old<>nil then Old.RemoveFreeNotification(Watch);
    Watch.Free
  end
end;

procedure TRuneTableCellController.ConfigureHeaderFilterNativeGuard(Receiver:TComponent;Capture:TRuneHeaderFilterCapture;Current:TRuneHeaderFilterCurrent);
var Watch:THeaderFilterWatch;
begin
  Idle;RequireAttached;
  if RuneHostCallbackActive or FDoc.CallbackActive then
    raise ERuneBridgeBusyError.CreateStatus('owner header filter guard',RUNE_BUSY,'defer registration until the native callback returns');
  if (Receiver=nil)or(Receiver=Self)or(Receiver=FDoc)or(Receiver=FProvider)or(csDestroying in Receiver.ComponentState)or not Assigned(Capture)or not Assigned(Current)or
    (TMethod(Capture).Data<>Pointer(Receiver))or(TMethod(Current).Data<>Pointer(Receiver))then
    raise ERuneProtocolError.Create('Exact native header witness receiver required');
  ClearHeaderFilterNativeGuard;
  Watch:=THeaderFilterWatch.Create(nil);
  try
    Watch.FController:=Self;Receiver.FreeNotification(Watch);
    FHeaderWatch:=Watch;FHeaderReceiver:=Receiver;FHeaderCapture:=Capture;FHeaderCurrent:=Current
  except Watch.Free;raise end
end;

function TRuneTableCellController.CaptureHeaderFilterNative(out W:TRuneHeaderFilterNativeWitness):Boolean;
var R:TComponent;D:TRuneHostController;E:UInt64;
begin
  W:=Default(TRuneHeaderFilterNativeWitness);R:=FHeaderReceiver;D:=FDoc;E:=FHeaderAdmission.Epoch;
  Result:=Attached and(R<>nil)and not(csDestroying in R.ComponentState)and Assigned(FHeaderCapture)and
    (E<>0)and FHeaderCapture(W)and(R=FHeaderReceiver)and(D=FDoc)and Attached and FHeaderAdmission.Matches(E)and
    (W.Epoch<>0)and(W.Attachment<>0)and(W.Session<>0)and(W.Generation<>0)and(W.Adapter<>0)and(W.Child<>0)and
    D.OwnerCellHostMatches(W.Host);
  if Result then W.AdmissionEpoch:=E else W:=Default(TRuneHeaderFilterNativeWitness)
end;

function TRuneTableCellController.HeaderFilterWitnessCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
var R:TComponent;D:TRuneHostController;
begin
  OwnerOnly;R:=FHeaderReceiver;D:=FDoc;
  Result:=HeaderFilterInputEnabled and Attached and(R<>nil)and
    not(csDestroying in R.ComponentState)and Assigned(FHeaderCurrent)and
    (W.Epoch<>0)and FHeaderAdmission.Matches(W.AdmissionEpoch)and D.OwnerCellHostMatches(W.Host)and FHeaderCurrent(W)and
    (R=FHeaderReceiver)and(D=FDoc)and FHeaderAdmission.Matches(W.AdmissionEpoch)and HeaderFilterInputEnabled and Attached
end;

function TRuneTableCellController.HeaderTargetCurrent(const P:TRuneTableCellProposal;const S:TRuneTableCellState):Boolean;
begin
 if P.Action<>rtcOpenHeaderFilter then Exit(True);
 Result:=False;
 if not P.HeaderColumn.Valid or P.Cell.RowKey.Valid or P.Cell.ColumnKey.Valid then Exit;
 Result:=RuneTableCellHasPresentedHeaderFilter(S,P.HeaderColumn)
end;

function TRuneTableCellController.CaptureEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
var P:TRuneTableCellProposal;W:TRuneHeaderFilterNativeWitness;Allowed:Boolean;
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
  W:=Default(TRuneHeaderFilterNativeWitness);
  Allowed:=ProposalAllowed(P) and(FProvider<>nil);
  if (P.Action=rtcOpenHeaderFilter)and Allowed then
    Allowed:=CaptureHeaderFilterNative(W) and ProposalAllowed(P);
  // The configured method is a pure local native reader; defensively reject
  // a reentered replacement/callback before publishing even an advisory.
  if not Attached or not FDoc.IsCurrentOwnerCellEvent(Event) or
    (FHasPending and(P.Serial<=FPending.Serial)) then Exit;
  FPending:=P;FPendingHeaderWitness:=W;FHasPending:=True;FInvalidated:=not Allowed;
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
  TurnDoc:TRuneHostController;TurnClaim:UInt64;HeaderWitness:TRuneHeaderFilterNativeWitness;
begin
  OwnerOnly;Outcome:=Default(TRuneTableCellOutcome);Result:=rtcdIdle;
  if not FHasPending then Exit;
  if FBusy or RuneHostCallbackActive or ((FDoc<>nil) and FDoc.CallbackActive) then Exit(rtcdBusy);
  P:=FPending;HeaderWitness:=FPendingHeaderWitness;FPendingHeaderWitness:=Default(TRuneHeaderFilterNativeWitness);
  Allowed:=not FInvalidated and ProposalAllowed(P);FHasPending:=False;FInvalidated:=False;
  if (P.Action=rtcOpenHeaderFilter)and Allowed then Allowed:=HeaderFilterWitnessCurrent(HeaderWitness);
  Result:=rtcdRejected;
  if not Attached then Exit;
  FBusy:=True;FActiveInvalidated:=False;ClaimActive:=False;Command:=nil;EffectMarked:=False;Delivered:=False;CleanupAttempted:=False;
  SourceTurn:=False;TurnDoc:=nil;TurnClaim:=0;
  try
    if not FDoc.ClaimTableCellRaw(FId,P.Serial,P.Stamp.Version.Generation,P.Stamp.Version.Revision,P.Stamp.SourceEpoch,Raw) then Exit;
    ClaimActive:=True;
    try
      VerifyRuneTableCellClaim(Raw,P);
      Command:=TRuneTableCellCommand.Create(Self,P,Raw.ClaimId);Command.FHeaderWitness:=HeaderWitness;
      Provider:=FProvider;
      if Allowed and (Provider<>nil) and not Provider.FActive and not (csDestroying in Provider.ComponentState) and Attached then
      begin
        Current:=ReadState;
        if Current.Interactive and Current.Presented and Current.Busy and Current.Stamp.Matches(P.Stamp) and HeaderTargetCurrent(P,Current) and
          ((P.Action<>rtcOpenHeaderFilter)or HeaderFilterWitnessCurrent(HeaderWitness)) then
        begin
          TurnDoc:=FDoc;TurnClaim:=Raw.ClaimId;
          SourceTurn:=(TurnDoc<>nil) and TurnDoc.BeginOwnerCellSourceTurn(FId,TurnClaim);
          if SourceTurn then
          begin
          Provider.FActive:=True;
          try
            if Provider.Accept(P,Current) and ProposalAllowed(P) and not FActiveInvalidated and (FProvider=Provider) and Attached then
            begin
              // A provider is specified as a pure predicate, but it can
              // still pump or alter native geometry/source via another path.
              // Re-read the exact actor view after that call and before any
              // business behavior. Local retirement remains sticky.
              Current:=ReadState;
              if Current.Interactive and Current.Presented and Current.Busy and Current.Stamp.Matches(P.Stamp) and HeaderTargetCurrent(P,Current) and
                ProposalAllowed(P) and not FActiveInvalidated and (FProvider=Provider) and Attached and
                not (csDestroying in Provider.ComponentState) and
                ((P.Action<>rtcOpenHeaderFilter)or HeaderFilterWitnessCurrent(HeaderWitness)) then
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
      if FActiveInvalidated or not Attached or (FProvider<>Provider)or
        ((P.Action=rtcOpenHeaderFilter)and not HeaderFilterWitnessCurrent(HeaderWitness)) then Command.Reject;
      Outcome:=SendReply(Raw.ClaimId,Command.FReply);ClaimActive:=False;
      if not Outcome.Terminal then raise ERuneProtocolError.Create('Owner cell terminal reply did not complete');
      if Command.FCommitted then Outcome.SourceStatus:=rtcsCommitted;
      if Command.FUncertain then
      begin
        if not Command.FCommitted and (Outcome.SourceStatus<>rtcsCommitted) then Outcome.SourceStatus:=rtcsIndeterminate;
        Outcome.ViewStatus:=rtcvRetired;
      end;
      if P.Action=rtcOpenHeaderFilter then begin
        if (Command.FReply='{"op":"header_view"}') and Outcome.Terminal and (Outcome.SourceStatus=rtcsNoEffect) and
          (Outcome.ViewStatus=rtcvSynchronized) and Outcome.Version.Matches(P.Stamp.Version) and
          HeaderFilterWitnessCurrent(HeaderWitness) then Result:=rtcdDelivered
      end else if (Command.FReply<>'{"op":"reject"}') or Command.FCommitted then Result:=rtcdDelivered;
    except
      on E:Exception do
      begin
        Detail:=string(E.ClassName)+': '+string(E.Message);
        if Command<>nil then EffectMarked:=EffectMarked or Command.FCommitted;
        if ClaimActive and (Raw.ClaimId<>0) and (FDoc<>nil) then
        begin
          CleanupAttempted:=True;
          if (P.Action<>rtcOpenHeaderFilter) and (Delivered or EffectMarked) then CleanupJson:='{"op":"abandon"}' else CleanupJson:='{"op":"reject"}';
          try Outcome:=SendReply(Raw.ClaimId,CleanupJson);ClaimActive:=False
          except { Keep the original source error; no operation is replayed. } end
        end;
        if EffectMarked then Outcome.SourceStatus:=rtcsCommitted
        else if (P.Action<>rtcOpenHeaderFilter) and Delivered and (Outcome.SourceStatus<>rtcsCommitted) then Outcome.SourceStatus:=rtcsIndeterminate;
        Outcome.ViewStatus:=rtcvRetired;
        raise ERuneTableCellCommandError.CreateOutcome(Detail,Outcome)
      end
    end
  finally
    // One best-effort terminal cleanup only if no earlier terminal response
    // completed. Never invoke Deliver again. Native host guards protect any
    // unresolved claim if communication itself has failed.
    if ClaimActive and not CleanupAttempted and (Raw.ClaimId<>0) and (FDoc<>nil) then
      try
        if P.Action=rtcOpenHeaderFilter then SendReply(Raw.ClaimId,'{"op":"reject"}')
        else SendReply(Raw.ClaimId,'{"op":"abandon"}')
      except end;
    try Command.Free
    finally
      FBusy:=False;
      if SourceTurn and(FDoc=TurnDoc) and(TurnDoc<>nil) then
        TurnDoc.EndOwnerCellSourceTurn(FId,TurnClaim)
    end
  end
end;
end.
