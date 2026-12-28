// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneIntegratedGridController;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneErrors,RuneBridge,RuneHostController,RuneTableModel,RuneTableHeaderModel,
 RuneTableHeaderController,RuneIntegratedHeaderModel;
type
  /// <summary>Forward declaration of the single integrated grid owner controller.</summary>
  TRuneIntegratedGridController=class;
  /// <summary>Application-owned finite grid logic. Implement detached state and one typed owner mutation; the controller handles transport.</summary>
  /// <remarks>All methods run on the creating owner thread, never in a native callback. ReadState, ReadBody,
  /// Current, ReadInlineFilterProfile and CanApply are read-only; no pumping messages, destroying/rebinding the owner or issuing another SDK action.
  /// SettleAndDisarm must settle any additional source-owned edits before the single Apply. Mark the real effect on Reply
  /// immediately, before any operation that can fail. Body and header describe the same local filtered result, not a virtual page.</remarks>
  TRuneIntegratedGridProvider=class abstract(TComponent)
  private FBound:TRuneIntegratedGridController;FThread:NativeUInt;
  public
    /// <summary>Create a provider on the application owner thread; no native binding is installed yet.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Veto destruction while an exact grid controller still retains this provider.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Report whether the exact authoritative header stamp remains current; read-only.</summary>
    function Current(const Expected:TRuneHeaderStamp):Boolean;virtual;abstract;
    /// <summary>Return a detached current header snapshot without source mutation or message pumping.</summary>
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;reintroduce;virtual;abstract;
    /// <summary>Return the complete finite body for the exact expected owner stamp; read-only.</summary>
    function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;virtual;abstract;
    /// <summary>Explicit opt-in AttachInlineFilters or AttachFacetFilters. Detached policy for exact current owner state.</summary>
    /// <remarks>Default denies. This is not a filter operation, source query retry or another owner binding.</remarks>
    function ReadInlineFilterProfile(const State:TRuneHeaderSnapshot;out Profile:TRuneIntegratedFilterProfile):Boolean;virtual;
    /// <summary>Explicit C1 opt-in: complete read-only relation catalogue for the exact displayed parent snapshot.</summary>
    function ReadDetailRelations(const Parent:TRuneHeaderSnapshot;out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>One posted read-only child body/header for an exact delivered token. No Apply, write or retry.</summary>
    function ReadDetail(const Token:TRuneIntegratedDetailLoadToken;const Parent:TRuneHeaderSnapshot;
      out ChildHeader:TRuneHeaderSnapshot;out ChildBody:TRuneIntegratedBodyValue):Boolean;virtual;
    /// <summary>One detached complete read-only facet catalogue for the exact delivered token.</summary>
    /// <remarks>Owner thread, outside native callback, no message pump, source write, rebind, destruction
    /// or second owner call. The synchronous borrowed call must naturally return before cleanup.</remarks>
    function ReadFilterFacet(const Token:TRuneIntegratedFacetToken;const Parent:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedFacetPage):Boolean;virtual;
    /// <summary>Revalidate the typed action against the exact current owner state and permissions without effect.</summary>
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Settle the application's own editor before this one dispatch; false declines new source work.</summary>
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Perform the single authoritative mutation and mark the real outcome immediately on Reply.</summary>
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);virtual;abstract;
  end;
  /// <summary>Opaque internal adapter. Existing finite header controller remains the only dispatcher.</summary>
  TRuneIntegratedProviderAdapter=class(TRuneHeaderProvider)
  private FGrid:TRuneIntegratedGridController;
  public
    /// <summary>Internal adapter checks the same exact owner stamp through the controller.</summary>
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    /// <summary>Internal adapter reads the detached authoritative header for the current receipt path.</summary>
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Legacy companion option-page adapter; integrated facets use the separate exact ReadFilterFacet token.</summary>
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
      Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;override;
    /// <summary>Admit only the controller's current exact integrated receipt and dispatch witness.</summary>
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;override;
    /// <summary>Delegate read-only typed permission validation to the registered source owner.</summary>
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Delegate exact editor settlement before the sole owner Apply.</summary>
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Delegate one source effect; never construct a second writer.</summary>
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
    /// <summary>Publish the exact authoritative paired header and body after the owner outcome.</summary>
    function Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Retire the exact old projection without replaying the business effect.</summary>
    function Retire(const Previous:TRuneHeaderStamp):Boolean;override;
  end;
  /// <summary>Internal weak component notification watch for the registered document and owner.</summary>
  TRuneIntegratedGridWatch=class(TComponent)
  private FGrid:TRuneIntegratedGridController;
  protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  end;
  /// <summary>Result of one posted root receipt or read-only detail/facet drain; cleanup pending retains debt.</summary>
  TRuneIntegratedGridDrain=(rigIdle,rigBusy,rigRejected,rigDelivered,rigCleanupPending,rigDetailChanged,rigFacetChanged);
  /// <summary>Result of one posted child catalogue or read lifecycle; waiting is not authority to read again.</summary>
  TRuneIntegratedDetailDrain=(riddIdle,riddWaiting,riddMounted,riddTerminal,riddCleanupPending);
  /// <summary>Result of one posted facet read lifecycle; terminal is distinct from a root business effect.</summary>
  TRuneIntegratedFacetDrain=(rifdIdle,rifdWaiting,rifdTerminal,rifdCleanupPending);
  /// <summary>One owner-backed standalone chooser and optionally B1 inline filters; immutable read-only body.</summary>
  /// <remarks>Attach to a current raw cell table with all capabilities false, active null, and exact body stamp;
  /// no ordinary cell controller, external header companion, preview writer or second owner on that grid.
  /// OnWake must only post a later UI-loop call to Pump, never call Pump inline. Close explicitly before
  /// freeing this controller, closing its attached surface, document or provider. A lost reply is inspected, never blindly replayed.
  /// Attach defaults to the passive chooser. AttachInlineFilters explicitly requests B1 from the same provider.
  /// No body selection/editing or movement in B1. AttachFacetFilters explicitly adds one complete flat
  /// read-only catalogue and existing typed Apply/Clear, one owner and one writer.
  /// Explicit EnableDetails adds one read-only depth-one child.
  /// PumpDetails on ordinary posted/idle owner turns while DetailTracking is true (including a mounted child); native collapse
  /// may not generate a second load callback. No message pumping or second source writer.</remarks>
  TRuneIntegratedGridController=class(TComponent)
  private
    FThread:NativeUInt;FHost:TRuneHostController;FSource:TRuneIntegratedGridProvider;
    FWatch:TRuneIntegratedGridWatch;FHeader:TRuneTableHeaderController;FAdapter:TRuneIntegratedProviderAdapter;
    FId:string;FExpectedBody:TRuneIntegratedBodyStamp;FScope:TRuneIntegratedScope;
    FPair:TRuneIntegratedPairStamp;FBody:TRuneIntegratedBodyValue;
    FInlineB1:Boolean;FProfile:TRuneIntegratedFilterProfile;FBefore:TRuneHeaderSnapshot;
    FPublication:TRuneIntegratedPublicationId;FReceipt:TRuneIntegratedReceipt;
    FRegistered,FRegisterKnown,FInstallAttempted,FAbortAttempted,FHeaderAttached,FHavePair,FReady,FRetired,FNativeAbsent,FDebt,FBusy:Boolean;
    FHasReceipt,FDispatchStarted,FExecuting,FApplyStarted,FMarkAttempted,FMarked,
    FPublishAttempted,FAdoptAttempted,FAdopted,FFinishAttempted,FRetireAttempted:Boolean;
    FEffect:TRuneHeaderEffect;FLastResult:TRuneHeaderResult;FLastFailure:string;FLastStatus:Integer;
    FOnWake:TNotifyEvent;
    FDetailRegistered,FDetailEnabled,FDetailCatalogueAttempted,FDetailDisableAttempted,FDetailHasToken,FDetailReadAttempted,
      FDetailResolveAttempted,FDetailAdoptAttempted,FDetailCancelAttempted,FDetailDiscardAttempted,FDetailCollapseAttempted,
      FDetailAckAttempted,FDetailMounted,FDetailDebt,FDetailCloseRequested:Boolean;
    FDetailPair,FDetailProposedPair:TRuneIntegratedPairStamp;
    FDetailRegistry,FDetailObserved:UInt64;FDetailRelations,FDetailProposedRelations:TRuneIntegratedDetailRelations;
    FDetailToken:TRuneIntegratedDetailLoadToken;FDetailRawToken:string;
    FDetailChildHeader:TRuneHeaderSnapshot;FDetailChildBody:TRuneIntegratedBodyValue;
    FDetailPublication:TRuneIntegratedDetailPublicationId;FDetailTerminal:TRuneIntegratedDetailTerminal;
    FFacetOptIn,FFacetRegistered,FFacetHasToken,FFacetReadAttempted,FFacetReadInFlight,FFacetBeginAttempted,
      FFacetResolveAttempted,FFacetAdoptAttempted,FFacetCancelAttempted,FFacetRejectAttempted,FFacetAckAttempted,
      FFacetDebt,FFacetCloseRequested,FFacetPageKnown:Boolean;
    FFacetObserved:UInt64;FFacetRawToken:string;FFacetToken:TRuneIntegratedFacetToken;
    FFacetPage,FFacetCachedPage:TRuneIntegratedFacetPage;
    FFacetPublication,FFacetCachedPublication:TRuneIntegratedFacetPublicationId;
    FFacetTerminal:TRuneIntegratedFacetTerminal;
    procedure OwnerOnly;
    function Live:Boolean;
    procedure Lost(AComponent:TComponent);
    procedure CaptureEvent(Sender:TObject;const Event:TRuneHostEvent);
    procedure CaptureDetail(Sender:TObject;const Event:TRuneHostEvent);
    procedure CaptureFacet(Sender:TObject;const Event:TRuneHostEvent);
    procedure FlagFailure(const Where:string;E:TObject=nil);
    function StatusOnce(const Request,Where:string;Attempt:TRuneIntegratedStatusAttempt=risaOrdinary):Boolean;
    function TryRead(out State:TRuneIntegratedReadState):Boolean;
    function TryTransaction(out Tx:TRuneIntegratedTransaction):Boolean;
    function TryPublication(out Pub:TRuneIntegratedPublication):Boolean;
    function TryAbsent:Boolean;
    function OwnScope(const State:TRuneIntegratedReadState):Boolean;
    function CurrentOwner(const Expected:TRuneHeaderStamp):Boolean;
    function CurrentAdoptedHeader:Boolean;
    function ReadOwnerBody(const Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue):Boolean;
    function ReadOwnerProfile(const Header:TRuneHeaderSnapshot;out Profile:TRuneIntegratedFilterProfile):Boolean;
    procedure ValidateAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
    function CurrentB1Receipt(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
    function MarkEffectOnce(Effect:TRuneHeaderEffect):Boolean;
    function PublishPair(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
    function RetireTransaction(ExplicitRetry:Boolean):Boolean;
    function ConfirmRetired:Boolean;
    function RetireIdle:Boolean;
    function RetireOwner(const Previous:TRuneHeaderStamp):Boolean;
    function FinishPublished:Boolean;
    function ReleaseLocalReceipt:Boolean;
    function EndReceiptFromRead(out Outcome:TRuneHeaderResult):Boolean;
    function CloseRegistered:Boolean;
    procedure DetachLocal;
    procedure ResetReceipt;
    function AttachInternal(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp;InlineB1,FacetOptIn:Boolean):Boolean;
    function DetailLive:Boolean;
    function DetailStatusOnce(const Request,Where:string;var Attempted:Boolean):Boolean;
    function TryDetailState(out State:TRuneIntegratedDetailRegistryRead):Boolean;
    function TryDetailChild(out Child:TRuneIntegratedDetailChildRead):Boolean;
    function FreshDetailParent(out State:TRuneHeaderSnapshot):Boolean;
    function FreshDetailRelations(const Parent:TRuneHeaderSnapshot;out Relations:TRuneIntegratedDetailRelations):Boolean;
    function ReconcileDetailCatalogue(const State:TRuneIntegratedDetailRegistryRead):Boolean;
    function StartDetailCatalogue(Op:TRuneIntegratedDetailCatalogueOp):Boolean;
    function FinishDetailTerminal(const State:TRuneIntegratedDetailRegistryRead;ExplicitCleanup:Boolean):Boolean;
    function PumpDetailCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedDetailDrain;
    function CloseDetailCore:Boolean;
    procedure ResetDetailToken;
    function FacetLive:Boolean;
    function FacetStatusOnce(const Request,Where:string;var Attempted:Boolean):Boolean;
    function TryFacetState(out State:TRuneIntegratedFacetRegistryRead):Boolean;
    function TryFacetPage(const Id:TRuneIntegratedFacetPublicationId;out Page:TRuneIntegratedFacetPage):Boolean;
    function FreshFacetParent(out Parent:TRuneHeaderSnapshot):Boolean;
    function CurrentFacetWitness(const Parent:TRuneHeaderSnapshot):Boolean;
    function FinishFacetTerminal(const State:TRuneIntegratedFacetRegistryRead;ExplicitCleanup:Boolean):Boolean;
    function PumpFacetCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedFacetDrain;
    function CloseFacetCore:Boolean;
    procedure ResetFacetToken;
    procedure ClearFacetPage;
  public
    /// <summary>Create the owner-thread integrated grid controller; attach explicitly after native readiness.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Refuse destruction until the exact owner binding and all retained operations are settled.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Release controller-owned helpers after successful exact cleanup; never forcibly discard a live owner.</summary>
    destructor Destroy;override;
    /// <summary>Register, install the first paired owner projection, and adopt the actual native readback.</summary>
    function Attach(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Explicitly opt in to B1 inline Apply/Clear on the existing owner and native receipt lane.</summary>
    function AttachInlineFilters(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Explicit opt-in to inline filters and at least one complete flat facet profile at initial install.</summary>
    function AttachFacetFilters(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Posted/idle turn for one exact native facet read; ordinary Pump also drains it.</summary>
    function PumpFacets:TRuneIntegratedFacetDrain;
    /// <summary>Explicitly enable one complete read-only child relation catalogue after a current adopted root pair.</summary>
    function EnableDetails:Boolean;
    /// <summary>Posted/idle owner turn. Reads the provider at most once per actual delivered token; never Apply.</summary>
    function PumpDetails:TRuneIntegratedDetailDrain;
    /// <summary>Request exact existing child/pending cleanup, no new child read. False retains bounded cleanup debt.</summary>
    function CollapseDetail:Boolean;
    /// <summary>Explicitly settle/readback old child debt and disable the detail registry before root close.</summary>
    function DisableDetails:Boolean;
    /// <summary>Report an enabled or retained detail lifecycle that needs ordinary owner-turn observation.</summary>
    function DetailTracking:Boolean;
    /// <summary>Report whether a current exact depth-one child publication is mounted.</summary>
    function DetailMounted:Boolean;
    /// <summary>Return the detached authoritative header of the currently mounted passive child.</summary>
    function DetailChildHeader:TRuneHeaderSnapshot;
    /// <summary>Return the detached authoritative finite body of the currently mounted passive child.</summary>
    function DetailChildBody:TRuneIntegratedBodyValue;
    /// <summary>Process one native offer on a posted owner turn. Never retries an action; inspect Outcome.</summary>
    function Pump(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
    /// <summary>Retry only readback/retirement of an exact unresolved old scope. No new Apply or publication.</summary>
    function RetryCleanup:Boolean;
    /// <summary>Close and retire the exact binding before destruction. False retains cleanup debt.</summary>
    function Close:Boolean;
    /// <summary>Last adopted full detached owner snapshot, not a new source query or merely the native projection.</summary>
    function HeaderSnapshot:TRuneHeaderSnapshot;
    /// <summary>Last adopted detached profile; disabled for the original chooser path.</summary>
    function InlineFilterProfileSnapshot:TRuneIntegratedFilterProfile;
    /// <summary>Last adopted exact detached read-only body, only after a completed transaction.</summary>
    function BodySnapshot:TRuneIntegratedBodyValue;
    /// <summary>Exact native-issued version of the last adopted pair, never a predicted increment.</summary>
    function PairStamp:TRuneIntegratedPairStamp;
    /// <summary>Observe actual current Drawn and input readiness. This cannot authorize a command.</summary>
    function ReadNativeReadiness(out Presented,Enabled:Boolean):Boolean;
    /// <summary>True if the local pair is adopted and no unresolved old transaction is retained. Native Drawn is checked independently.</summary>
    function Active:Boolean;
    /// <summary>Report retained root, detail or facet operation work that must settle before conflicting actions.</summary>
    function Pending:Boolean;
    /// <summary>Report unresolved exact cleanup debt; retain owner and surface and do not retry Apply.</summary>
    function CleanupPending:Boolean;
    /// <summary>Last exact root business result; read-only detail or facet drain is not a business commit.</summary>
    property LastResult:TRuneHeaderResult read FLastResult;
    /// <summary>Operation context and original exception class only; no source values are copied into diagnostics.</summary>
    property LastFailure:string read FLastFailure;
    /// <summary>Last raw status from the matching native transport for diagnosis; not proof of an owner effect.</summary>
    property LastStatus:Integer read FLastStatus;
    /// <summary>Post Pump to a later owner UI turn; do not execute source code in this event.</summary>
    property OnWake:TNotifyEvent read FOnWake write FOnWake;
  end;
/// <summary>Pure local admission; controller still verifies fresh owner/native content and monotonic age.</summary>
function RuneIntegratedFacetMayReadProvider(const Token:TRuneIntegratedFacetToken;const Native:TRuneIntegratedFacetRegistryRead;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;BeginAttempted,AlreadyRead,ReadInFlight,CloseRequested:Boolean):Boolean;
/// <summary>Only an already dispatched exact root transaction may retain its old witness for terminal cleanup.
/// This is NOT current-page or provider Apply authority.</summary>
function RuneIntegratedFacetHeldPageForCleanup(const State:TRuneIntegratedFacetRegistryRead;
 const Cached:TRuneIntegratedFacetPublicationId;const Receipt:TRuneIntegratedReceipt;const Tx:TRuneIntegratedTransaction;
 DispatchStarted:Boolean):Boolean;
/// <summary>Pure cleanup identity gate; not a replacement for actual provider return and ACK.</summary>
function RuneIntegratedFacetMayAcceptTerminal(const Terminal:TRuneIntegratedFacetTerminal;const Token:TRuneIntegratedFacetToken;
 const KnownPublication:TRuneIntegratedFacetPublicationId;ReadAttempted,ReadInFlight,ResolveAttempted,AdoptAttempted,RejectAttempted:Boolean):Boolean;
implementation
{$IF DEFINED(MSWINDOWS)}uses {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};
{$ELSEIF NOT DEFINED(FPC)}uses System.Diagnostics;{$ENDIF}
function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;
function DetailClockStamp:UInt64;
{$IF NOT DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}var V:Int64;{$ENDIF}
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetTickCount64
{$ELSEIF DEFINED(FPC)}Result:=SysUtils.GetTickCount64
{$ELSE}V:=TStopwatch.GetTimeStamp;if V>0 then Result:=UInt64(V) else Result:=0{$ENDIF}
end;
function DetailClockFrequency:UInt64;
{$IF NOT DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}var V:Int64;{$ENDIF}
begin
{$IF DEFINED(MSWINDOWS) OR DEFINED(FPC)}Result:=1000
{$ELSE}V:=TStopwatch.Frequency;if V>0 then Result:=UInt64(V) else Result:=0{$ENDIF}
end;
procedure Bad(const Why:string);begin raise ERuneHeaderError.Create('Integrated owner grid: '+Why) end;
constructor TRuneIntegratedGridProvider.Create(AOwner:TComponent);
begin FThread:=ThreadNow;inherited Create(AOwner) end;
procedure TRuneIntegratedGridProvider.BeforeDestruction;
begin if (ThreadNow<>FThread) or (FBound<>nil) then Bad('close bound integrated grid before freeing provider');inherited end;
function TRuneIntegratedGridProvider.ReadInlineFilterProfile(const State:TRuneHeaderSnapshot;
 out Profile:TRuneIntegratedFilterProfile):Boolean;
begin Profile:=Default(TRuneIntegratedFilterProfile);Result:=False end;
function TRuneIntegratedGridProvider.ReadDetailRelations(const Parent:TRuneHeaderSnapshot;out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Relations:=nil;Result:=False end;
function TRuneIntegratedGridProvider.ReadDetail(const Token:TRuneIntegratedDetailLoadToken;const Parent:TRuneHeaderSnapshot;
 out ChildHeader:TRuneHeaderSnapshot;out ChildBody:TRuneIntegratedBodyValue):Boolean;
begin ChildHeader:=Default(TRuneHeaderSnapshot);ChildBody:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TRuneIntegratedGridProvider.ReadFilterFacet(const Token:TRuneIntegratedFacetToken;const Parent:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedFacetPage):Boolean;
begin Page:=Default(TRuneIntegratedFacetPage);Result:=False end;
procedure TRuneIntegratedGridWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin if (Operation=opRemove) and (FGrid<>nil) then FGrid.Lost(AComponent);inherited end;
constructor TRuneIntegratedGridController.Create(AOwner:TComponent);
begin FThread:=ThreadNow;inherited Create(AOwner);FWatch:=TRuneIntegratedGridWatch.Create(nil);FWatch.FGrid:=Self;
 FHeader:=TRuneTableHeaderController.Create(nil);FAdapter:=TRuneIntegratedProviderAdapter.Create(nil);FAdapter.FGrid:=Self end;
procedure TRuneIntegratedGridController.OwnerOnly;
begin if ThreadNow<>FThread then Bad('controller requires creating thread') end;
procedure TRuneIntegratedGridController.BeforeDestruction;
begin OwnerOnly;if FBusy or FRegistered or FHeaderAttached or FHasReceipt or FDebt or FDetailRegistered or FDetailHasToken or FDetailDebt or FFacetRegistered or FFacetHasToken or FFacetReadInFlight or FFacetDebt then Bad('close integrated grid and resolve exact cleanup before freeing');inherited end;
destructor TRuneIntegratedGridController.Destroy;
begin if FWatch<>nil then begin FWatch.FGrid:=nil;FWatch.Free end;FHeader.Free;FAdapter.Free;inherited end;
procedure TRuneIntegratedGridController.Lost(AComponent:TComponent);
begin if AComponent=FHost then FHost:=nil else if AComponent=FSource then FSource:=nil else Exit;FReady:=False;FDebt:=True;
 if FDetailRegistered then FDetailDebt:=True;if FFacetRegistered then FFacetDebt:=True end;
function TRuneIntegratedGridController.Live:Boolean;
begin Result:=(ThreadNow=FThread) and FRegistered and (FHost<>nil) and (FSource<>nil) and (FSource.FBound=Self) and
 not (csDestroying in ComponentState) and not (csDestroying in FHost.ComponentState) and not (csDestroying in FSource.ComponentState) and
 FHost.IntegratedHeaderTransportCurrent(Self) end;
procedure TRuneIntegratedGridController.FlagFailure(const Where:string;E:TObject);
begin FLastFailure:=Where;if E<>nil then begin FLastFailure:=Where+' ('+string(E.ClassName)+')';if E is ERuneBridgeError then FLastStatus:=ERuneBridgeError(E).Status end end;
function TRuneIntegratedGridController.StatusOnce(const Request,Where:string;Attempt:TRuneIntegratedStatusAttempt):Boolean;
begin Result:=False;if not RuneIntegratedRecordStatusAttempt(Live,RuneHostCallbackActive,Attempt,FInstallAttempted,FAbortAttempted) then begin FlagFailure(Where+' unavailable');Exit end;
 try FLastStatus:=FHost.IntegratedHeaderStatus(Self,Request);Result:=FLastStatus=RUNE_OK;if not Result then FlagFailure(Where+' status')
 except FlagFailure(Where,ExceptObject) end
end;
function TRuneIntegratedGridController.TryRead(out State:TRuneIntegratedReadState):Boolean;
begin Result:=False;State:=Default(TRuneIntegratedReadState);if not Live or RuneHostCallbackActive then Exit;
 try State:=ReadRuneIntegratedState(FHost.IntegratedHeaderRead(Self,RuneIntegratedGetJson(FId)),FInlineB1);Result:=(State.Scope.Root=FId)
 except FlagFailure('get',ExceptObject) end end;
function TRuneIntegratedGridController.TryTransaction(out Tx:TRuneIntegratedTransaction):Boolean;
begin Result:=False;Tx:=Default(TRuneIntegratedTransaction);if not Live or not FHasReceipt or RuneHostCallbackActive then Exit;
 try Tx:=ReadRuneIntegratedTransaction(FHost.IntegratedHeaderRead(Self,RuneIntegratedReceiptJson(riroGet,FReceipt)),FInlineB1);Result:=Tx.MatchesReceipt(FReceipt)
 except FlagFailure('get_transaction',ExceptObject) end end;
function TRuneIntegratedGridController.TryPublication(out Pub:TRuneIntegratedPublication):Boolean;
begin Result:=False;Pub:=Default(TRuneIntegratedPublication);if not Live or not FPublication.Valid or RuneHostCallbackActive then Exit;
 try Pub:=ReadRuneIntegratedPublication(FHost.IntegratedHeaderRead(Self,RuneIntegratedPublicationJson(ripoGet,FPublication)));
 Result:=(Pub.Phase<>rippNone) and Pub.Identity.Matches(FPublication)
 except FlagFailure('get_publication',ExceptObject) end end;
function TRuneIntegratedGridController.TryAbsent:Boolean;
var S:TRuneIntegratedReadState;
begin Result:=False;
 // Absence is a cleanup proof only before any pair was published/possibly installed,
 // or after a positively read empty provisional registration was explicitly aborted.
 if not RuneIntegratedMayAcceptRegistrationAbsence(FHavePair,FPublication.Valid,FInstallAttempted,FAbortAttempted) or not Live or RuneHostCallbackActive then Exit;
 try S:=ReadRuneIntegratedState(FHost.IntegratedHeaderRead(Self,RuneIntegratedGetJson(FId)),FInlineB1);if S.Scope.Root<>FId then FlagFailure('get unrelated root')
 except on E:ERuneBridgeInputError do begin FLastStatus:=E.Status;Result:=E.Status=RUNE_BAD_TARGET;if Result then begin FNativeAbsent:=True;FReady:=False end else FlagFailure('get absence',E) end;
 else FlagFailure('get absence',ExceptObject) end end;
function TRuneIntegratedGridController.OwnScope(const State:TRuneIntegratedReadState):Boolean;
begin Result:=FScope.Valid and State.Scope.Matches(FScope) end;
function TRuneIntegratedGridController.CurrentOwner(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=Live and FSource.Current(Expected) and Live end;
function TRuneIntegratedGridController.CurrentAdoptedHeader:Boolean;
var S:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;
begin
 Result:=False;if not FHavePair or not FHeader.Active then Exit;
 try
  S:=FHeader.Snapshot;Result:=S.Stamp.Matches(FPair.Header) and CurrentOwner(S.Stamp);
  if Result and FInlineB1 then Result:=ReadOwnerProfile(S,P) and
   (RuneIntegratedB1HeaderJson(S,P)=RuneIntegratedB1HeaderJson(S,FProfile))
 except FlagFailure('current adopted owner',ExceptObject) end
end;
function TRuneIntegratedGridController.ReadOwnerBody(const Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue):Boolean;
begin Body:=Default(TRuneIntegratedBodyValue);Result:=False;if not CurrentOwner(Header.Stamp) then Exit;
 if not FSource.ReadBody(Header.Stamp,Body) or not CurrentOwner(Header.Stamp) then Exit;
 Body.ValidateFor(Header);Body:=Body.Clone;Result:=True end;
function ProfileHasFacets(const Profile:TRuneIntegratedFilterProfile):Boolean;
var I:Integer;
begin Result:=False;for I:=0 to High(Profile.Columns) do if Profile.Columns[I].DistinctValues.Present then Exit(True) end;
function TRuneIntegratedGridController.ReadOwnerProfile(const Header:TRuneHeaderSnapshot;
 out Profile:TRuneIntegratedFilterProfile):Boolean;
begin
 Profile:=Default(TRuneIntegratedFilterProfile);Result:=False;
 if not FInlineB1 or not CurrentOwner(Header.Stamp) then Exit;
 if not FSource.ReadInlineFilterProfile(Header.Clone,Profile) or not CurrentOwner(Header.Stamp) then Exit;
 Profile.ValidateFor(Header);if not Profile.Enabled or (not FFacetOptIn and ProfileHasFacets(Profile)) then Exit;Profile:=Profile.Clone;Result:=True
end;
procedure TRuneIntegratedGridController.ValidateAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
begin
 if Action.Kind in [rhaApplyFilter,rhaClearFilter] then begin
  if not FInlineB1 then Bad('inline filter profile disabled');
  ValidateRuneIntegratedFilterAction(Action,State,FProfile)
 end else ValidateRuneIntegratedAction(Action,State)
end;
function TRuneIntegratedGridController.CurrentB1Receipt(const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot):Boolean;
var P:TRuneIntegratedFilterProfile;R:TRuneIntegratedReadState;Fresh:TRuneHeaderSnapshot;FreshBody:TRuneIntegratedBodyValue;
begin
 Result:=False;
 if not FInlineB1 or not Live or RuneHostCallbackActive or not FExecuting or not FHasReceipt or FApplyStarted or
  FMarked or not FHavePair or not (Action.Kind in [rhaApplyFilter,rhaClearFilter]) or
  not FReceipt.Expected.Matches(FPair) or not FBefore.SameState(State) or
  (RuneIntegratedB1ActionJson(Action)<>RuneIntegratedB1ActionJson(FReceipt.Action)) then Exit;
 ValidateAction(Action,State);
 // Header Current alone is not proof of owner rows or logical total: a
 // count/body refresh may keep this header revision. Re-read the actual
 // complete detached owner state and body on this same read-only owner turn.
 Fresh:=Default(TRuneHeaderSnapshot);if not CurrentOwner(State.Stamp) then Exit;
 if not FSource.ReadState(Fresh) or not CurrentOwner(State.Stamp) then Exit;
 Fresh.Validate;if not State.SameState(Fresh) then Exit;Fresh:=Fresh.Clone;
 if not ReadOwnerProfile(Fresh,P) or not ReadOwnerBody(Fresh,FreshBody) or
  not RuneIntegratedB1OwnerContentCurrent(State,Fresh,FProfile,P,FBody,FreshBody) then Exit;
 // Read actual executing pair/receipt, not an enabled or Drawn guess. The host callback has already returned.
 Result:=TryRead(R) and RuneIntegratedB1ExecutionMatches(R,FScope,FPair,FReceipt,State,FProfile,FBody) and CurrentOwner(State.Stamp);
 if Result and FReceipt.FacetWitness.Present then
  Result:=CurrentFacetWitness(Fresh) and CurrentOwner(State.Stamp)
end;
procedure TRuneIntegratedGridController.ResetReceipt;
begin FHasReceipt:=False;FReceipt:=Default(TRuneIntegratedReceipt);FBefore:=Default(TRuneHeaderSnapshot);FDispatchStarted:=False;FExecuting:=False;FApplyStarted:=False;
 FMarkAttempted:=False;FMarked:=False;FPublishAttempted:=False;FAdoptAttempted:=False;FAdopted:=False;FFinishAttempted:=False;FRetireAttempted:=False;FEffect:=rheIndeterminate end;
procedure TRuneIntegratedGridController.CaptureEvent(Sender:TObject;const Event:TRuneHostEvent);
var R:TRuneIntegratedReceipt;
begin
 OwnerOnly;if not RuneHostCallbackActive or not FReady or FBusy or FHasReceipt or FDebt or FDetailHasToken or FDetailDebt or FFacetReadInFlight or not Live or
 (Sender<>FHost) or (Event.ControlId<>FId) or (Event.Kind<>'table_header_offer') then Exit;
 try
  R:=ReadRuneIntegratedReceipt(Event.Payload,FInlineB1);
  if not R.Scope.Matches(FScope) or not R.Expected.Matches(FPair) then Exit;
  ResetReceipt;FReceipt:=R; // retain full detached identity before acquiring the host gate
  if not FHost.BeginIntegratedHeaderReceipt(Self,R.Serial) then begin ResetReceipt;Exit end;
  FHasReceipt:=True;FReady:=False;
  if Assigned(FOnWake) then FOnWake(Self) // post only; Pump rejects actual callback
 except FlagFailure('capture/wake',ExceptObject) end
end;
function TRuneIntegratedGridController.MarkEffectOnce(Effect:TRuneHeaderEffect):Boolean;
var Tx:TRuneIntegratedTransaction;
begin Result:=False;if not FHasReceipt or not FExecuting then Exit;
 if FMarkAttempted then Exit(FMarked and (FEffect=Effect));
 FMarkAttempted:=True;FEffect:=Effect;StatusOnce(RuneIntegratedMarkEffectJson(FReceipt,Effect),'mark_effect');
 FMarked:=TryTransaction(Tx) and (Tx.Phase=ritExecuting) and Tx.HasEffect and (Tx.Effect=Effect);Result:=FMarked
end;
function TRuneIntegratedGridController.PublishPair(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
var Body:TRuneIntegratedBodyValue;R:TRuneIntegratedReadState;Tx:TRuneIntegratedTransaction;Request:string;
 NewProfile:TRuneIntegratedFilterProfile;FilterAction:Boolean;
begin Result:=False;
 if not FExecuting or not FHasReceipt or not FMarked or (FEffect=rheIndeterminate) or FPublishAttempted or
 not FReceipt.Expected.Header.Matches(Previous) or not FPair.Matches(FReceipt.Expected) then Exit;
 if not ReadOwnerBody(State,Body) then Exit;
 if (FEffect in [rheRejected,rheUnchanged]) and not FBody.SameContent(Body) then Exit;
 FilterAction:=FReceipt.Action.Kind in [rhaApplyFilter,rhaClearFilter];
 if FInlineB1 then begin
  if not FBefore.Stamp.Matches(Previous) or not ReadOwnerProfile(State,NewProfile) then Exit;
  if FEffect in [rheRejected,rheUnchanged] then begin
   if not FBefore.SameState(State) or
    (RuneIntegratedB1HeaderJson(FBefore,FProfile)<>RuneIntegratedB1HeaderJson(State,NewProfile)) then Exit
  end else ValidateRuneIntegratedB1HeaderTransition(FBefore,State,FProfile,NewProfile);
  if FilterAction then case FEffect of
   rheCommitted:ValidateRuneIntegratedFilterCommitContent(FReceipt.Action,FBefore,State,FProfile,NewProfile,Body);
   rheUnchanged:ValidateRuneIntegratedFilterUnchangedContent(FReceipt.Action,FBefore,State,FProfile,NewProfile,FBody,Body)
  end;
  Request:=RuneIntegratedB1PublishJson(FReceipt,State,NewProfile,Body)
 end else begin
  if FilterAction then Exit;
  Request:=RuneIntegratedPublishJson(FReceipt,State,Body)
 end;
 FPublishAttempted:=True;StatusOnce(Request,'publish_pair');
 // Never replay the CAS; an ambiguous return can be recovered only from exact actual readback.
 if not TryRead(R) or not OwnScope(R) or
 not R.Actual.Body.SuccessorOf(FReceipt.Expected.Body) or not R.Transaction.MatchesReceipt(FReceipt) or
 (R.Transaction.Phase<>ritPublished) or not R.Transaction.HasEffect or (R.Transaction.Effect<>FEffect) or
 not R.Transaction.HasActual or not R.Transaction.Actual.Matches(R.Actual) then Exit;
 if FInlineB1 then begin
  if not RuneIntegratedB1MatchesPair(R,FScope,State,NewProfile,Body) then Exit;
  if FilterAction then case FEffect of
   rheCommitted:ValidateRuneIntegratedFilterCommit(FReceipt.Action,FBefore,State,FProfile,NewProfile,FReceipt.Expected.Body,R.Actual.Body,R.Body);
   rheUnchanged:ValidateRuneIntegratedFilterUnchanged(FReceipt.Action,FBefore,State,FProfile,NewProfile,FReceipt.Expected.Body,R.Actual.Body,FBody,R.Body)
  end;
  FProfile:=NewProfile.Clone
 end else if not R.MatchesPair(FScope,State,Body) then Exit;
 FPair:=R.Actual;FBody:=R.Body.Clone;FHavePair:=True; // local adoption of actual native value, no ordinary body writer
 FAdoptAttempted:=True;StatusOnce(RuneIntegratedAdoptedJson(FReceipt,R.Actual),'adopted');
 FAdopted:=TryTransaction(Tx) and (Tx.Phase=ritAdopted) and Tx.HasEffect and (Tx.Effect=FEffect) and Tx.HasActual and Tx.Actual.Matches(FPair);
 Result:=FAdopted and CurrentOwner(State.Stamp)
end;
function TRuneIntegratedProviderAdapter.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=FGrid.CurrentOwner(Expected) end;
function TRuneIntegratedProviderAdapter.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=Default(TRuneHeaderSnapshot);Result:=FGrid.Live and FGrid.FSource.ReadState(State) and FGrid.Live end;
function TRuneIntegratedProviderAdapter.ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
 Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
begin Page:=Default(TRuneHeaderOptionPage);Result:=False end;
function TRuneIntegratedProviderAdapter.AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;
begin
 Result:=FGrid.Live and FGrid.FExecuting and FGrid.FHasReceipt and not FGrid.FApplyStarted and
 (Witness.Origin=rhoPresentedNative) and (Witness.Attachment=FGrid.FHeader.Attachment) and (Witness.Scope=FGrid.FScope.Lease) and
 (Witness.Generation=FGrid.FScope.DocumentGeneration) and (Witness.Serial=FGrid.FReceipt.Serial) and
 State.Stamp.Matches(FGrid.FReceipt.Expected.Header) and (RuneIntegratedB1ActionJson(Action)=RuneIntegratedB1ActionJson(FGrid.FReceipt.Action));
 if Result then begin
  FGrid.ValidateAction(Action,State);
  if Action.Kind in [rhaApplyFilter,rhaClearFilter] then Result:=FGrid.CurrentB1Receipt(Action,State)
 end
end;
function TRuneIntegratedProviderAdapter.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin FGrid.ValidateAction(Action,State);Result:=FGrid.Live and FGrid.FSource.CanApply(Action,State) and FGrid.Live end;
function TRuneIntegratedProviderAdapter.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=FGrid.Live and FGrid.FExecuting and not FGrid.FApplyStarted and FGrid.FSource.SettleAndDisarm(Action,State) and FGrid.Live end;
procedure TRuneIntegratedProviderAdapter.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
var Marked:Boolean;
begin
 if not FGrid.Live or not FGrid.FExecuting or FGrid.FApplyStarted then Bad('one exact source action required');
 if (Action.Kind in [rhaApplyFilter,rhaClearFilter]) and not FGrid.CurrentB1Receipt(Action,BeforeState) then
  Bad('exact current inline filter receipt unavailable');
 FGrid.FApplyStarted:=True;
 try FGrid.FSource.Apply(Action,BeforeState,Reply) // sole owner side effect
 finally
  // Preserve even a committed mark followed by an owner exception.
  FGrid.FEffect:=Reply.Effect;Marked:=FGrid.MarkEffectOnce(Reply.Effect)
 end;
 if not Marked then Bad('source effect record unavailable; retire without replay')
end;
function TRuneIntegratedProviderAdapter.Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=FGrid.PublishPair(Previous,State) end;
function TRuneIntegratedProviderAdapter.Retire(const Previous:TRuneHeaderStamp):Boolean;
begin Result:=FGrid.RetireOwner(Previous) end;
function TRuneIntegratedGridController.RetireTransaction(ExplicitRetry:Boolean):Boolean;
var Tx:TRuneIntegratedTransaction;
begin Result:=False;if not TryTransaction(Tx) then Exit;
 if Tx.Phase=ritTerminal then Exit(True);
 if FRetireAttempted and not ExplicitRetry then Exit;
 // Unclaimed/claimed zero-effect offers may be declined without retiring the pair.
 if Tx.Phase in [ritOffered,ritClaimed] then begin
   if FApplyStarted then Exit;
   FRetireAttempted:=True;StatusOnce(RuneIntegratedReceiptJson(riroDecline,FReceipt),'decline')
 end else begin
   if Tx.Phase=ritExecuting then begin
     FExecuting:=True;
     if not FApplyStarted and not FMarkAttempted then MarkEffectOnce(rheRejected)
   end;
   FRetireAttempted:=True;StatusOnce(RuneIntegratedReceiptJson(riroRetire,FReceipt),'retire_transaction')
 end;
 Result:=TryTransaction(Tx) and (Tx.Phase=ritTerminal)
end;
function TRuneIntegratedGridController.ConfirmRetired:Boolean;
var R:TRuneIntegratedReadState;
begin
 Result:=TryRead(R) and OwnScope(R) and R.Retired;
 if Result then begin FRetired:=True;FReady:=False end
end;
function TRuneIntegratedGridController.RetireIdle:Boolean;
var R:TRuneIntegratedReadState;P:TRuneIntegratedPublication;
begin Result:=False;
 if FRetired or FNativeAbsent then Exit(True);
 if not FRegisterKnown then Exit(TryAbsent);
 if not TryRead(R) then Exit(TryAbsent); // registered scope may have been exactly aborted
 if not FScope.Valid then begin
   // A previously acknowledged register is the only authority to learn its lease.
   if R.HasPair or R.SourceUncertain or R.Retired or not R.BodyStamp.Matches(FExpectedBody) or
     (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippNone) then Exit;
   FScope:=R.Scope
 end;
 if not OwnScope(R) then Exit;
 if R.Retired then begin FRetired:=True;FReady:=False;Exit(True) end;
 if not R.HasPair then begin
   if FHavePair or FPublication.Valid or not R.BodyStamp.Matches(FExpectedBody) or (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippNone) then Exit;
   // Exact own scope, empty same old body actually observed. Mark only at the transport call boundary.
   StatusOnce(RuneIntegratedAbortRegistrationJson(FScope),'abort_registration',risaAbort);
   Result:=TryAbsent;Exit
 end;
 if not FPublication.Valid and (R.Publication.Phase<>rippNone) and
   RuneIntegratedMayLearnInstallPublication(FInstallAttempted,FScope,FExpectedBody,R.Actual,R.Publication.Identity) then
   FPublication:=R.Publication.Identity;
 if not FHavePair then begin
   // Lost initial CAS: retire only its linked issued publication, never an unrelated newer one.
   if not FPublication.Valid or not R.Publication.Identity.Matches(FPublication) or not R.Actual.Matches(FPublication.Actual) then Exit;
   if R.Publication.Phase<>rippPendingAdoption then Exit
 end;
 if FPublication.Valid and R.Publication.Identity.Matches(FPublication) and
   (R.Publication.Phase=rippPendingAdoption) then begin
   if not R.Actual.Matches(FPublication.Actual) then Exit;
   StatusOnce(RuneIntegratedPublicationJson(ripoRetire,FPublication),'retire_publication');
   if not TryPublication(P) or (P.Phase<>rippRetired) then Exit
 end else begin
   if not FHavePair or not R.Actual.Matches(FPair) then Exit;
   if (R.Transaction.Phase<>ritNone) and (R.Transaction.Phase<>ritTerminal) then Exit;
   StatusOnce(RuneIntegratedRetireAtJson(FScope,FPair),'retire_at')
 end;
 // Actual retired bit, not a missing Drawn or disabled input flag.
 Result:=ConfirmRetired
end;
function TRuneIntegratedGridController.RetireOwner(const Previous:TRuneHeaderStamp):Boolean;
var Tx:TRuneIntegratedTransaction;
begin
 FReady:=False;if FRetired or FNativeAbsent then Exit(True);
 if FHasReceipt then begin
   if not FReceipt.Expected.Header.Matches(Previous) and not (FHavePair and FPair.Header.Matches(Previous)) then Exit(False);
   if not RetireTransaction(False) or not TryTransaction(Tx) then Exit(False);
   if Tx.HasView and (Tx.View=rhvRetired) then Exit(ConfirmRetired);
   // If the exact offer was declined or an already adopted result was terminal,
   // the owner still requested retirement of the exact current paired view.
   Exit(RetireIdle)
 end;
 if FHavePair and not FPair.Header.Matches(Previous) then Exit(False);
 Result:=RetireIdle
end;
function TRuneIntegratedGridController.FinishPublished:Boolean;
var Tx:TRuneIntegratedTransaction;
begin Result:=False;
 if not FHasReceipt or not FAdopted or FFinishAttempted or not FHeader.Active then Exit;
 FFinishAttempted:=True;StatusOnce(RuneIntegratedFinishJson(FReceipt,FEffect,rhvPublished),'finish');
 Result:=TryTransaction(Tx) and (Tx.Phase=ritTerminal) and Tx.HasEffect and (Tx.Effect=FEffect) and Tx.HasView and
 (Tx.View=rhvPublished) and Tx.HasActual and Tx.Actual.Matches(FPair)
end;
function TRuneIntegratedGridController.ReleaseLocalReceipt:Boolean;
begin Result:=False;if not FHasReceipt or not Live or RuneHostCallbackActive then Exit;
 try if not FHost.EndIntegratedHeaderReceipt(Self,FReceipt.Serial) then begin FlagFailure('end local receipt mismatch');Exit end;
 ClearFacetPage;ResetReceipt;Result:=True
 except FlagFailure('end local receipt',ExceptObject) end end;
function TRuneIntegratedGridController.EndReceiptFromRead(out Outcome:TRuneHeaderResult):Boolean;
var Tx:TRuneIntegratedTransaction;ReadyAfter:Boolean;
begin Result:=False;Outcome.Effect:=FEffect;Outcome.View:=rhvCleanupPending;ReadyAfter:=False;
 if not TryTransaction(Tx) or (Tx.Phase<>ritTerminal) or not Tx.HasEffect or not Tx.HasView then Exit;
 if not FApplyStarted then Outcome.Effect:=rheRejected; // actual zero owner calls, even if native retirement records uncertainty
 case Tx.View of
 rhvPublished:begin
   if not FAdopted or not FHavePair or not Tx.HasActual or not Tx.Actual.Matches(FPair) or (Tx.Effect<>FEffect) then Exit;
   ReadyAfter:=CurrentAdoptedHeader;if not ReadyAfter then begin if not RetireIdle then Exit;Outcome.View:=rhvRetired end else Outcome.View:=rhvPublished
 end;
 rhvCurrent:begin
   if FApplyStarted or (Tx.Effect<>rheRejected) then Exit;
   ReadyAfter:=CurrentAdoptedHeader;
   if not ReadyAfter then begin if not RetireIdle then Exit;Outcome.View:=rhvRetired end else Outcome.View:=rhvCurrent
 end;
 rhvRetired:begin if not ConfirmRetired then Exit;Outcome.View:=rhvRetired end;
 else Exit
 end;
 // Settle the existing header controller only after its Dispatch stack unwound.
 if FRetired and FHeaderAttached then begin
   if FHeader.Active then begin if not FHeader.Retire then Exit end
   else if FHeader.CleanupPending then begin if not FHeader.RetryCleanup then Exit end
 end;
 if not ReleaseLocalReceipt then begin Outcome.View:=rhvCleanupPending;Exit end;
 FDebt:=False;FReady:=ReadyAfter and not FRetired;Result:=True
end;
procedure TRuneIntegratedGridController.DetachLocal;
begin
 if FHasReceipt or FHeaderAttached or FDetailRegistered or FDetailHasToken or FDetailDebt or FFacetRegistered or FFacetHasToken or FFacetReadInFlight or FFacetDebt then Bad('local owner still bound');
 if FHost<>nil then begin FHost.UnregisterIntegratedHeaderTransport(Self);FHost.RemoveFreeNotification(FWatch) end
 else if FRegistered then Bad('lost host requires explicit old scope recovery');
 if FSource<>nil then begin FSource.RemoveFreeNotification(FWatch);FSource.FBound:=nil end;
 FHost:=nil;FSource:=nil;FRegistered:=False;FRegisterKnown:=False;FInstallAttempted:=False;FAbortAttempted:=False;FHavePair:=False;FReady:=False;FRetired:=False;FNativeAbsent:=False;FDebt:=False;
 FId:='';FScope:=Default(TRuneIntegratedScope);FExpectedBody:=Default(TRuneIntegratedBodyStamp);FPair:=Default(TRuneIntegratedPairStamp);
 FBody:=Default(TRuneIntegratedBodyValue);FPublication:=Default(TRuneIntegratedPublicationId);
 FInlineB1:=False;FFacetOptIn:=False;FProfile:=Default(TRuneIntegratedFilterProfile);ClearFacetPage;ResetFacetToken;ResetReceipt
end;
function TRuneIntegratedGridController.CloseRegistered:Boolean;
begin Result:=False;
 if FHasReceipt or not CloseFacetCore or not CloseDetailCore then Exit;
 if FHeaderAttached then begin if not FHeader.Close then Exit;FHeaderAttached:=False end;
 if FRegistered and not (FRetired or FNativeAbsent) then begin if not RetireIdle then Exit end;
 DetachLocal;Result:=True
end;
function TRuneIntegratedGridController.Attach(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
 const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,False,False) end;
function TRuneIntegratedGridController.AttachInlineFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,False) end;
function TRuneIntegratedGridController.AttachFacetFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,True) end;
function TRuneIntegratedGridController.AttachInternal(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
 const ExistingBody:TRuneIntegratedBodyStamp;InlineB1,FacetOptIn:Boolean):Boolean;
var S:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;R:TRuneIntegratedReadState;P:TRuneIntegratedPublication;Request:string;
 Profile:TRuneIntegratedFilterProfile;
begin
 OwnerOnly;Result:=False;
 if FBusy or FRegistered or FDebt or RuneHostCallbackActive or (Doc=nil) or (Provider=nil) or
 (Provider.FBound<>nil) or (Provider.FThread<>FThread) or (csDestroying in ComponentState) or
 (csDestroying in Provider.ComponentState) or not ExistingBody.Valid or (Id='') then Bad('invalid integrated attachment');
 Request:=RuneIntegratedRegisterJson(Id,ExistingBody);FBusy:=True;FLastFailure:='';FLastStatus:=0;
 FInlineB1:=InlineB1;FFacetOptIn:=FacetOptIn;FProfile:=Default(TRuneIntegratedFilterProfile);
 try
   try
     Doc.RegisterIntegratedHeaderTransport(Self,Id,CaptureEvent);FRegistered:=True;FHost:=Doc;FSource:=Provider;FId:=Id;
     Provider.FBound:=Self;Doc.FreeNotification(FWatch);Provider.FreeNotification(FWatch);FExpectedBody:=ExistingBody;
     FRegisterKnown:=StatusOnce(Request,'register_at');
     // Even a rejected/ambiguous registration must prove absence before local unregister.
     // Never adopt another native scope solely from a failed register response.
     if not FRegisterKnown then Exit;
     if not TryRead(R) or R.HasPair or R.SourceUncertain or R.Retired or not R.BodyStamp.Matches(ExistingBody) or
       (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippNone) then Exit;
     FScope:=R.Scope;
     FHeader.Attach(FAdapter);FHeaderAttached:=True;S:=FHeader.Snapshot;
     if not ReadOwnerBody(S,Body) then Exit;
     if FInlineB1 then begin
      if not ReadOwnerProfile(S,Profile) then Exit;
      if FFacetOptIn then begin
       if not ProfileHasFacets(Profile) then Exit;
       // Reserve exact receiver before Install exposes native facet hits.
       FHost.RegisterIntegratedFacetTransport(Self,CaptureFacet);FFacetRegistered:=True
      end;
      Request:=RuneIntegratedB1InstallJson(FScope,ExistingBody,S,Profile,Body)
     end else Request:=RuneIntegratedInstallJson(FScope,ExistingBody,S,Body);
     StatusOnce(Request,'install_at',risaInstall);
     // One read of the issued exact publication and actual same-version values; never replay install.
     if not TryRead(R) or not OwnScope(R) or (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippPendingAdoption) or
       (R.Publication.Identity.Kind<>ripInstall) or not R.Publication.Identity.PriorBody.Matches(ExistingBody) or
       not R.Publication.Identity.Actual.Matches(R.Actual) then Exit;
     FPublication:=R.Publication.Identity;
     if not R.Actual.Body.SuccessorOf(ExistingBody) or not CurrentOwner(S.Stamp) then Exit;
     if FInlineB1 then begin
      if not RuneIntegratedB1MatchesPair(R,FScope,S,Profile,Body) then Exit;
      FProfile:=Profile.Clone
     end else if not R.MatchesPair(FScope,S,Body) then Exit;
     FPair:=R.Actual;FBody:=R.Body.Clone;FHavePair:=True;
     StatusOnce(RuneIntegratedPublicationJson(ripoAdopt,FPublication),'adopt_at');
     if not TryPublication(P) or (P.Phase<>rippAdopted) or not CurrentOwner(S.Stamp) then Exit;
     FReady:=True;FDebt:=False;Result:=True
   except FlagFailure('attach',ExceptObject) end
 finally
   if not Result and FRegistered then begin FReady:=False;FDebt:=True;
     try if CloseRegistered then FDebt:=False except FlagFailure('attach cleanup',ExceptObject) end
   end;
   if not FRegistered then begin FInlineB1:=False;FFacetOptIn:=False;FProfile:=Default(TRuneIntegratedFilterProfile) end;
   FBusy:=False
 end
end;
function TRuneIntegratedGridController.Pump(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
var Tx:TRuneIntegratedTransaction;W:TRuneHeaderIngress;R:TRuneHeaderReceipt;S:TRuneHeaderSnapshot;Delivered,WasMounted:Boolean;D:TRuneIntegratedDetailDrain;F:TRuneIntegratedFacetDrain;
begin
 OwnerOnly;Outcome.Effect:=rheRejected;Outcome.View:=rhvCurrent;Result:=rigIdle;
 if FBusy or RuneHostCallbackActive then Exit(rigBusy);
 if not FHasReceipt then begin
  if FDebt then Result:=rigCleanupPending
  else if FFacetHasToken or FFacetDebt then begin
   F:=PumpFacets;Outcome.Effect:=rheIndeterminate;
   if F=rifdCleanupPending then Result:=rigCleanupPending else if F=rifdTerminal then Result:=rigFacetChanged
  end
  else if FDetailRegistered then begin
   WasMounted:=FDetailMounted;D:=PumpDetails;Outcome.Effect:=rheIndeterminate; // no root business receipt
   if D=riddCleanupPending then Result:=rigCleanupPending else if (D=riddTerminal) or ((D=riddMounted) and not WasMounted) then Result:=rigDetailChanged
  end;Exit
 end;
 if FDetailHasToken or FDetailDebt then begin FDebt:=True;Exit(rigCleanupPending) end; // mutual exclusion, never root Apply while a detail token owns the lane
 if FDispatchStarted then begin Outcome:=FLastResult;Exit(rigCleanupPending) end;
 FBusy:=True;Delivered:=False;FLastFailure:='';FLastStatus:=0;
 try
   // An unrelated root offer may stale a facet read. Natural provider
   // lifetime and exact old read terminal must settle before root dispatch.
   if FFacetRegistered then begin
    try F:=PumpFacetCore(True,False) except FFacetDebt:=True;FlagFailure('settle facet before root',ExceptObject);F:=rifdCleanupPending end;
    if F=rifdCleanupPending then begin Outcome.View:=rhvCleanupPending;Exit(rigCleanupPending) end
   end;
   FDispatchStarted:=True;
   try
     if Live and TryTransaction(Tx) and (Tx.Phase=ritOffered) then begin
       StatusOnce(RuneIntegratedReceiptJson(riroClaim,FReceipt),'claim');
       if TryTransaction(Tx) and (Tx.Phase=ritClaimed) then begin
         StatusOnce(RuneIntegratedReceiptJson(riroBegin,FReceipt),'begin');
         if TryTransaction(Tx) and (Tx.Phase=ritExecuting) then begin
           FExecuting:=True;S:=FHeader.Snapshot;ValidateAction(FReceipt.Action,S);
           if FInlineB1 then FBefore:=S.Clone;
           W.Origin:=rhoPresentedNative;W.Attachment:=FHeader.Attachment;W.Scope:=FScope.Lease;
           W.Generation:=FScope.DocumentGeneration;W.Serial:=FReceipt.Serial;
           if FHeader.Capture(FReceipt.Action,W,R) then begin
             Delivered:=True;Outcome:=FHeader.Dispatch(R); // existing controller, one source Apply maximum
             if Outcome.View=rhvPublished then FinishPublished
           end
         end
       end
     end
   except FlagFailure('posted dispatch',ExceptObject) end;
   try
     if not EndReceiptFromRead(Outcome) then begin
       if RetireTransaction(False) then EndReceiptFromRead(Outcome)
     end
   except FlagFailure('terminal readback/cleanup',ExceptObject) end;
   if FHasReceipt then begin FDebt:=True;FReady:=False;Outcome.Effect:=FEffect;if not FApplyStarted then Outcome.Effect:=rheRejected;Outcome.View:=rhvCleanupPending end;
   FLastResult:=Outcome;
   if FHasReceipt then Result:=rigCleanupPending else if Delivered then Result:=rigDelivered else Result:=rigRejected
 finally FBusy:=False;
  if FDetailRegistered and FDetailEnabled and FReady and not FHasReceipt and not FDetailPair.Matches(FPair) and Assigned(FOnWake) then
   try FOnWake(Self) except FlagFailure('post detail rebind wake',ExceptObject) end
 end
end;
function TRuneIntegratedGridController.RetryCleanup:Boolean;
var O:TRuneHeaderResult;
begin OwnerOnly;if FBusy or RuneHostCallbackActive then Exit(False);
 if not FDebt and not FFacetDebt and not FFacetHasToken then begin if FDetailDebt then Exit(DisableDetails);Exit(not FHasReceipt) end;
 FBusy:=True;try Result:=False;
   try
     if FFacetRegistered and (FFacetDebt or FFacetHasToken or FHasReceipt) then
      if PumpFacetCore(True,True)=rifdCleanupPending then Exit;
     if FHasReceipt then begin
       if not EndReceiptFromRead(O) then begin if not RetireTransaction(True) or not EndReceiptFromRead(O) then Exit end;
       FLastResult:=O
     end;
     // If a published/current receipt was positively resolved, it can remain adopted.
     if FReady and not FRetired then begin if FDetailDebt then Exit(CloseDetailCore);Exit(True) end;
     Result:=CloseRegistered;if not Result then FDebt:=True
   except FDebt:=True;FlagFailure('retry cleanup',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.Close:Boolean;
var O:TRuneHeaderResult;
begin OwnerOnly;if FBusy or RuneHostCallbackActive then Exit(False);FBusy:=True;FReady:=False;
 try Result:=False;
   try
     if FFacetRegistered and (FFacetDebt or FFacetHasToken or FHasReceipt) then
      if PumpFacetCore(True,True)=rifdCleanupPending then begin FDebt:=True;Exit end;
     if FHasReceipt then begin FDispatchStarted:=True;
       if not EndReceiptFromRead(O) then begin if not RetireTransaction(True) or not EndReceiptFromRead(O) then begin FDebt:=True;Exit end end;
       FLastResult:=O;FReady:=False
     end;
     Result:=CloseRegistered;if not Result then FDebt:=True
   except FDebt:=True;FlagFailure('close',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.Active:Boolean;
begin OwnerOnly;Result:=not FBusy and FReady and not FDebt and not FDetailDebt and not FFacetDebt and not FFacetHasToken and not FFacetReadInFlight and not FHasReceipt and FHavePair and not FRetired and Live and FHeader.Active end;
function TRuneIntegratedGridController.Pending:Boolean;
begin OwnerOnly;Result:=FHasReceipt or FFacetHasToken or FFacetReadInFlight or FFacetDebt or (FDetailHasToken and (not FDetailMounted or FDetailCloseRequested)) or FDetailDebt or
 (FDetailRegistered and FDetailEnabled and not FDetailPair.Matches(FPair)) end;
function TRuneIntegratedGridController.CleanupPending:Boolean;
begin OwnerOnly;Result:=FDebt or FFacetDebt or FDetailDebt or (FHeaderAttached and FHeader.CleanupPending) end;
function TRuneIntegratedGridController.HeaderSnapshot:TRuneHeaderSnapshot;
begin if not Active then Bad('no adopted current header');Result:=FHeader.Snapshot end;
function TRuneIntegratedGridController.InlineFilterProfileSnapshot:TRuneIntegratedFilterProfile;
begin if not Active then Bad('no adopted current header profile');Result:=FProfile.Clone end;
function TRuneIntegratedGridController.BodySnapshot:TRuneIntegratedBodyValue;
begin if not Active then Bad('no adopted current body');Result:=FBody.Clone end;
function TRuneIntegratedGridController.PairStamp:TRuneIntegratedPairStamp;
begin if not Active then Bad('no adopted current pair');Result:=FPair end;
function TRuneIntegratedGridController.ReadNativeReadiness(out Presented,Enabled:Boolean):Boolean;
var R:TRuneIntegratedReadState;S:TRuneHeaderSnapshot;
begin OwnerOnly;Presented:=False;Enabled:=False;Result:=False;
 if RuneHostCallbackActive or not Active or not TryRead(R) or not OwnScope(R) or not R.HasPair or R.Retired or R.SourceUncertain or not R.Actual.Matches(FPair) then Exit;
 if FInlineB1 then begin S:=FHeader.Snapshot;if not RuneIntegratedB1MatchesPair(R,FScope,S,FProfile,FBody) then Exit end;
 Presented:=R.Presented;Enabled:=R.Enabled;Result:=True
end;

// Facet reads have their own exact native token, not a root mutation
// or second provider connection. No provider I/O runs in a callback.
function RuneIntegratedFacetMayReadProvider(const Token:TRuneIntegratedFacetToken;const Native:TRuneIntegratedFacetRegistryRead;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;BeginAttempted,AlreadyRead,ReadInFlight,CloseRequested:Boolean):Boolean;
begin
 Result:=BeginAttempted and not AlreadyRead and not ReadInFlight and not CloseRequested and Token.Valid and
  Token.Scope.Matches(Scope) and Token.Pair.Matches(Pair) and (Native.PendingPhase=rifppExecuting) and Native.MatchesPending(Token)
end;
function RuneIntegratedFacetMayAcceptTerminal(const Terminal:TRuneIntegratedFacetTerminal;const Token:TRuneIntegratedFacetToken;
 const KnownPublication:TRuneIntegratedFacetPublicationId;ReadAttempted,ReadInFlight,ResolveAttempted,AdoptAttempted,RejectAttempted:Boolean):Boolean;
begin
 Result:=False;if ReadInFlight or not Terminal.Valid or not Terminal.Token.Matches(Token) then Exit;
 case Terminal.Kind of
 riftermCancelled:Result:=not KnownPublication.Valid;
 riftermRejected:Result:=ReadAttempted and RejectAttempted and not KnownPublication.Valid;
 riftermDiscarded:Result:=ReadAttempted and ResolveAttempted and (not KnownPublication.Valid or KnownPublication.Matches(Terminal.Publication));
 riftermResolved:Result:=ReadAttempted and ResolveAttempted and AdoptAttempted and KnownPublication.Valid and KnownPublication.Matches(Terminal.Publication)
 end
end;
function RuneIntegratedFacetHeldPageForCleanup(const State:TRuneIntegratedFacetRegistryRead;
 const Cached:TRuneIntegratedFacetPublicationId;const Receipt:TRuneIntegratedReceipt;const Tx:TRuneIntegratedTransaction;
 DispatchStarted:Boolean):Boolean;
begin
 Result:=DispatchStarted and Receipt.Valid and Receipt.FacetWitness.Present and Cached.Valid and
  Cached.Matches(Receipt.FacetWitness.Publication) and State.Scope.Matches(Receipt.Scope) and
  (State.PendingPhase=rifppNone) and not State.HasTerminal and (State.PublicationPhase=rifpubAdopted) and
  State.Publication.Matches(Cached) and State.HasLastAck and (State.LastAck.Kind=riftermResolved) and
  State.LastAck.HasPublication and State.LastAck.Publication.Matches(Cached) and Tx.MatchesReceipt(Receipt) and
  (Tx.Phase in [ritExecuting,ritPublished,ritAdopted,ritTerminal,ritCleanupPending]) and
  ((not Tx.HasActual and State.Pair.Matches(Receipt.Expected)) or
   (Tx.HasActual and Tx.Actual.Valid and Tx.Actual.Body.SuccessorOf(Receipt.Expected.Body) and State.Pair.Matches(Tx.Actual)))
end;
function TRuneIntegratedGridController.FacetLive:Boolean;
begin Result:=FFacetRegistered and FFacetOptIn and Live and FHost.IntegratedFacetTransportCurrent(Self) end;
function TRuneIntegratedGridController.FacetStatusOnce(const Request,Where:string;var Attempted:Boolean):Boolean;
begin
 Result:=False;if Attempted or not FacetLive or RuneHostCallbackActive or FFacetReadInFlight then Exit;
 Attempted:=True; // only actual invocation
 try FLastStatus:=FHost.IntegratedFacetStatus(Self,Request);Result:=FLastStatus=RUNE_OK;if not Result then FlagFailure(Where+' status')
 except FlagFailure(Where,ExceptObject) end
end;
function TRuneIntegratedGridController.TryFacetState(out State:TRuneIntegratedFacetRegistryRead):Boolean;
begin
 Result:=False;State:=Default(TRuneIntegratedFacetRegistryRead);if not FacetLive or RuneHostCallbackActive or FFacetReadInFlight then Exit;
 try State:=ReadRuneIntegratedFacetState(FHost.IntegratedFacetRead(Self,RuneIntegratedFacetStateJson(FScope)));Result:=State.Scope.Matches(FScope)
 except FlagFailure('facet state read',ExceptObject) end
end;
function TRuneIntegratedGridController.TryFacetPage(const Id:TRuneIntegratedFacetPublicationId;out Page:TRuneIntegratedFacetPage):Boolean;
var R:TRuneIntegratedFacetPageReply;
begin
 Result:=False;Page:=Default(TRuneIntegratedFacetPage);
 if not Id.Valid or not Id.Token.Scope.Matches(FScope) or not FacetLive or RuneHostCallbackActive or FFacetReadInFlight then Exit;
 try
  R:=ReadRuneIntegratedFacetPage(FHost.IntegratedFacetRead(Self,RuneIntegratedFacetPublicationJson(rifpoPage,Id)));
  if not R.Publication.Matches(Id) then Exit;
  Page:=R.Page.Clone;Result:=True
 except FlagFailure('facet page read',ExceptObject) end
end;
function TRuneIntegratedGridController.FreshFacetParent(out Parent:TRuneHeaderSnapshot):Boolean;
var P:TRuneIntegratedFilterColumnProjection;I:Integer;
begin
 Parent:=Default(TRuneHeaderSnapshot);Result:=False;
 if not FFacetHasToken or not FacetLive or FFacetReadInFlight or not FFacetToken.Scope.Matches(FScope) or
  not FFacetToken.Pair.Matches(FPair) or not FreshDetailParent(Parent) then Exit;
 I:=Parent.ColumnIndex(FFacetToken.Column);if (I<0) or not Parent.Columns[I].Visible then Exit;
 P:=RuneIntegratedProjectFilter(Parent,FProfile,FFacetToken.Column);
 Result:=P.FacetAvailable and P.Profile.DistinctValues.Present and
  P.Profile.DistinctValues.GroupingId.Matches(FFacetToken.GroupingId) and
  (P.Profile.DistinctValues.CatalogRevision=FFacetToken.CatalogRevision) and
  (P.Profile.DistinctValues.CatalogFingerprint=FFacetToken.CatalogFingerprint) and CurrentOwner(Parent.Stamp)
end;
function TRuneIntegratedGridController.CurrentFacetWitness(const Parent:TRuneHeaderSnapshot):Boolean;
var S:TRuneIntegratedFacetRegistryRead;P:TRuneIntegratedFacetPage;R:TRuneIntegratedReadState;
begin
 Result:=False;
 if not FacetLive or FFacetHasToken or FFacetReadInFlight or FFacetDebt or not FFacetPageKnown or
  not FReceipt.FacetWitness.Present or not FFacetCachedPublication.Matches(FReceipt.FacetWitness.Publication) then Exit;
 if not TryFacetState(S) or not S.MatchesReadyPage(FFacetCachedPublication) or not S.Pair.Matches(FPair) or
  not TryFacetPage(FFacetCachedPublication,P) or not P.Matches(FFacetCachedPage) then Exit;
 ValidateRuneIntegratedFacetWitness(FReceipt,P,Parent,FProfile);
 // Both actual native current page and executing root receipt remain exact;
 // no invented positive witness or second provider read.
 Result:=TryFacetState(S) and S.MatchesReadyPage(FFacetCachedPublication) and S.Pair.Matches(FPair) and
  TryRead(R) and RuneIntegratedB1ExecutionMatches(R,FScope,FPair,FReceipt,Parent,FProfile,FBody)
end;
procedure TRuneIntegratedGridController.ClearFacetPage;
begin
 FFacetPageKnown:=False;FFacetCachedPage:=Default(TRuneIntegratedFacetPage);
 FFacetCachedPublication:=Default(TRuneIntegratedFacetPublicationId)
end;
procedure TRuneIntegratedGridController.ResetFacetToken;
begin
 if FFacetReadInFlight then Bad('borrowed facet read has not returned');
 FFacetHasToken:=False;FFacetRawToken:='';FFacetToken:=Default(TRuneIntegratedFacetToken);FFacetObserved:=0;
 FFacetBeginAttempted:=False;FFacetReadAttempted:=False;FFacetResolveAttempted:=False;FFacetAdoptAttempted:=False;
 FFacetCancelAttempted:=False;FFacetRejectAttempted:=False;FFacetAckAttempted:=False;FFacetCloseRequested:=False;
 FFacetPage:=Default(TRuneIntegratedFacetPage);FFacetPublication:=Default(TRuneIntegratedFacetPublicationId);
 FFacetTerminal:=Default(TRuneIntegratedFacetTerminal)
end;
procedure TRuneIntegratedGridController.CaptureFacet(Sender:TObject;const Event:TRuneHostEvent);
var T:TRuneIntegratedFacetToken;Observed:UInt64;
begin
 OwnerOnly;
 if not RuneHostCallbackActive or FBusy or not FReady or FHasReceipt or FDebt or FDetailHasToken or FDetailDebt or
  FFacetHasToken or FFacetReadInFlight or FFacetDebt or not FacetLive or
  (Sender<>FHost) or (Event.ControlId<>FId) or (Event.Kind<>'table_filter_choices_load') then Exit;
 try
  Observed:=DetailClockStamp;T:=ReadRuneIntegratedFacetToken(Event.Payload);if not T.Scope.Matches(FScope) then Exit;
  ResetFacetToken;FFacetRawToken:=Event.Payload;FFacetToken:=T;
  if not FHost.BeginIntegratedFacetReceipt(Self,FFacetRawToken) then begin ResetFacetToken;Exit end;
  FFacetHasToken:=True;FFacetObserved:=Observed;ClearFacetPage; // actual new offer cannot retain an older page
  FFacetCloseRequested:=not T.Pair.Matches(FPair);
  if Assigned(FOnWake) then FOnWake(Self)
 except FFacetDebt:=FFacetHasToken;FlagFailure('capture facet/wake',ExceptObject) end
end;
function TRuneIntegratedGridController.FinishFacetTerminal(const State:TRuneIntegratedFacetRegistryRead;ExplicitCleanup:Boolean):Boolean;
var S:TRuneIntegratedFacetRegistryRead;T:TRuneIntegratedFacetTerminal;P:TRuneIntegratedFacetPage;
begin
 Result:=False;if not FFacetHasToken or FFacetReadInFlight or not State.Scope.Matches(FScope) then Exit;
 S:=State;
 if S.HasTerminal and S.Terminal.Token.Matches(FFacetToken) then T:=S.Terminal
 else if S.HasLastAck and S.LastAck.Token.Matches(FFacetToken) then T:=S.LastAck else Exit;
 if not RuneIntegratedFacetMayAcceptTerminal(T,FFacetToken,FFacetPublication,FFacetReadAttempted,FFacetReadInFlight,
   FFacetResolveAttempted,FFacetAdoptAttempted,FFacetRejectAttempted) then Exit;
 if FFacetTerminal.Valid and not FFacetTerminal.Matches(T) then Exit;
 FFacetTerminal:=T;
 if T.Kind=riftermDiscarded then FFacetPublication:=T.Publication; // exact actual old issued identity, cleanup only
 if T.Kind=riftermResolved then begin
  if not FFacetPublication.Matches(T.Publication) then Exit;
  // If still stored require exact detached readback. An already retired
  // page can settle only via retained exact ACK and attempt history.
  if S.PublicationPhase<>rifpubNone then
   if not S.Publication.Matches(FFacetPublication) or not TryFacetPage(FFacetPublication,P) or not P.Matches(FFacetPage) then Exit
 end;
 if not S.HasLastAck or not S.LastAck.Matches(T) then begin
  if FFacetAckAttempted then begin if not ExplicitCleanup then Exit;FFacetAckAttempted:=False end;
  FacetStatusOnce(RuneIntegratedFacetAckJson(T),'facet terminal ACK',FFacetAckAttempted);
  if not TryFacetState(S) then Exit
 end;
 if not FFacetAckAttempted or not S.HasLastAck or not S.LastAck.Matches(T) then Exit;
 if not FHost.EndIntegratedFacetReceipt(Self,FFacetRawToken,T.ToJson) then Exit;
 // Known acknowledged page may remain until exact owner action/root
 // retirement or native popup close. It cannot authorize a new read.
 if (T.Kind=riftermResolved) and S.MatchesReadyPage(FFacetPublication) then begin
  FFacetCachedPage:=FFacetPage.Clone;FFacetCachedPublication:=FFacetPublication;FFacetPageKnown:=True
 end else ClearFacetPage;
 ResetFacetToken;FFacetDebt:=True;
 // Host End may retain a newer ignored token if its cleanup failed.
 // Do not authorize an unrelated root provider call until fresh exact
 // registry readback and that ignored debt are also settled.
 if not FHost.RetryIntegratedFacetIgnored(Self) or not TryFacetState(S) or
  (S.PendingPhase<>rifppNone) or S.HasTerminal then Exit;
 if S.PublicationPhase<>rifpubNone then begin
  if not FFacetPageKnown or not S.MatchesReadyPage(FFacetCachedPublication) then Exit
 end else ClearFacetPage;
 FFacetDebt:=False;Result:=True
end;

function TRuneIntegratedGridController.PumpFacetCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedFacetDrain;
var S:TRuneIntegratedFacetRegistryRead;Tx:TRuneIntegratedTransaction;Parent,Fresh,BorrowParent:TRuneHeaderSnapshot;BorrowBody:TRuneIntegratedBodyValue;
 Page:TRuneIntegratedFacetPage;Provider:TRuneIntegratedGridProvider;I:Integer;TriedCancel,ProviderRead:Boolean;
 function Debt:TRuneIntegratedFacetDrain;
 begin FFacetDebt:=True;Result:=rifdCleanupPending end;
begin
 Result:=rifdIdle;if not FFacetRegistered then Exit;
 if not FacetLive or RuneHostCallbackActive or FFacetReadInFlight then Exit(Debt);
 if not FFacetHasToken and not FHost.RetryIntegratedFacetIgnored(Self) then Exit(Debt);
 TriedCancel:=False;
 if (CloseRequested or FHasReceipt) and FFacetHasToken then FFacetCloseRequested:=True;
 // Bounded owner turn; no replay of Begin/Read/Resolve/Adopt. Only
 // exact negative cleanup may repeat on an explicit cleanup turn.
 for I:=1 to 8 do begin
  if not TryFacetState(S) then Exit(Debt);
  if not FFacetHasToken then begin
   if (S.PendingPhase<>rifppNone) or S.HasTerminal then Exit(Debt);
   if S.PublicationPhase<>rifpubNone then begin
    if not FFacetPageKnown then Exit(Debt);
    if not S.MatchesReadyPage(FFacetCachedPublication) then begin
     // A completed/uncertain root Apply may have advanced its pair while
     // native still pins the OLD witness until exact Finish ACK. Permit
     // only that same root terminal cleanup, not another provider call.
     if not CloseRequested or not FHasReceipt or not FDispatchStarted or not TryTransaction(Tx) or
      not RuneIntegratedFacetHeldPageForCleanup(S,FFacetCachedPublication,FReceipt,Tx,FDispatchStarted) then Exit(Debt)
    end
   end else ClearFacetPage;
   FFacetDebt:=False;Exit(rifdIdle)
  end;
  if (S.HasTerminal and S.Terminal.Token.Matches(FFacetToken)) or
   (S.HasLastAck and S.LastAck.Token.Matches(FFacetToken)) then begin
   if FinishFacetTerminal(S,ExplicitCleanup) then Exit(rifdTerminal) else Exit(Debt)
  end;
  if not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) then FFacetCloseRequested:=True;
  if S.MatchesPending(FFacetToken) then begin
   if FFacetCloseRequested or FFacetReadAttempted or ((S.PendingPhase=rifppOffered) and FFacetBeginAttempted) then begin
    if TriedCancel or (FFacetCancelAttempted and not ExplicitCleanup) then Exit(Debt);
    TriedCancel:=True;if ExplicitCleanup then FFacetCancelAttempted:=False;
    FacetStatusOnce(RuneIntegratedFacetTokenJson(riftoCancel,FFacetToken),'facet cancel',FFacetCancelAttempted);Continue
   end;
   if not FreshFacetParent(Parent) or not TryFacetState(S) or not S.MatchesPending(FFacetToken) then begin FFacetCloseRequested:=True;Continue end;
   if not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) then begin FFacetCloseRequested:=True;Continue end;
   if S.PendingPhase=rifppOffered then begin
    FacetStatusOnce(RuneIntegratedFacetTokenJson(riftoBegin,FFacetToken),'facet begin',FFacetBeginAttempted);Continue
   end;
   if not RuneIntegratedFacetMayReadProvider(FFacetToken,S,FScope,FPair,FFacetBeginAttempted,FFacetReadAttempted,FFacetReadInFlight,FFacetCloseRequested) then begin
    FFacetCloseRequested:=True;Continue
   end;
   // Exactly one synchronous read. Natural provider return is a separate
   // local condition from native Cancel/ACK. No message pumping permitted.
   Page:=Default(TRuneIntegratedFacetPage);BorrowParent:=Parent.Clone;BorrowBody:=FBody.Clone;Provider:=FSource;
   if not CurrentOwner(Parent.Stamp) or (Provider<>FSource) or
    not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) then begin FFacetCloseRequested:=True;Continue end;
   FFacetReadAttempted:=True;FFacetReadInFlight:=True;
   try
    try ProviderRead:=Provider.ReadFilterFacet(FFacetToken,BorrowParent,BorrowBody,Page)
    except ProviderRead:=False;FlagFailure('read facet provider',ExceptObject) end
   finally FFacetReadInFlight:=False end;
   if ProviderRead then begin
    try Page.ValidateFor(FFacetToken,Parent,FProfile);FFacetPage:=Page.Clone
    except ProviderRead:=False;FlagFailure('facet provider page',ExceptObject) end
   end;
   if (Provider<>FSource) or not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) or not FreshFacetParent(Fresh) or
    not Parent.SameState(Fresh) or not TryFacetState(S) or not S.MatchesPending(FFacetToken) or (S.PendingPhase<>rifppExecuting) then begin
    FFacetCloseRequested:=True;Continue
   end;
   if not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) then begin FFacetCloseRequested:=True;Continue end;
   if not ProviderRead then FacetStatusOnce(RuneIntegratedFacetTokenJson(riftoReject,FFacetToken),'facet reject',FFacetRejectAttempted)
   else FacetStatusOnce(RuneIntegratedFacetResolveJson(FFacetToken,FFacetPage),'facet resolve',FFacetResolveAttempted);
   Continue
  end;
  if (S.PublicationPhase=rifpubPendingAdoption) and S.Publication.Token.Matches(FFacetToken) then begin
   if not FFacetReadAttempted or not FFacetResolveAttempted or (FFacetPublication.Valid and not FFacetPublication.Matches(S.Publication)) then Exit(Debt);
   FFacetPublication:=S.Publication; // actual exact issued identity
   if not TryFacetPage(FFacetPublication,Page) or not Page.Matches(FFacetPage) then FFacetCloseRequested:=True;
   if FFacetAdoptAttempted then FFacetCloseRequested:=True;
   if not FFacetCloseRequested then
    if not FreshFacetParent(Parent) or not TryFacetState(S) or (S.PublicationPhase<>rifpubPendingAdoption) or
     not S.Publication.Matches(FFacetPublication) or not RuneIntegratedDetailReadWithinAge(FFacetObserved,DetailClockStamp,DetailClockFrequency) then FFacetCloseRequested:=True;
   if FFacetCloseRequested then begin
    // Inspect exact actual state again before a negative attempt.
    if not TryFacetState(S) then Exit(Debt);
    if S.HasTerminal then Continue;
    if (S.PublicationPhase<>rifpubPendingAdoption) or not S.Publication.Matches(FFacetPublication) or
      TriedCancel or (FFacetCancelAttempted and not ExplicitCleanup) then Exit(Debt);
    TriedCancel:=True;if ExplicitCleanup then FFacetCancelAttempted:=False;
    FacetStatusOnce(RuneIntegratedFacetTokenJson(riftoCancel,FFacetToken),'facet discard',FFacetCancelAttempted);Continue
   end;
   FacetStatusOnce(RuneIntegratedFacetPublicationJson(rifpoAdopt,FFacetPublication),'facet adopt',FFacetAdoptAttempted);Continue
  end;
  Exit(Debt) // disappearance is never exact terminal proof
 end;
 Result:=Debt
end;
function TRuneIntegratedGridController.CloseFacetCore:Boolean;
var S:TRuneIntegratedFacetRegistryRead;R:TRuneIntegratedReadState;
begin
 Result:=False;if not FFacetRegistered then Exit(not FFacetHasToken and not FFacetReadInFlight and not FFacetDebt);
 if not FacetLive or RuneHostCallbackActive or FFacetReadInFlight or FHasReceipt then Exit;
 if FFacetHasToken then begin if PumpFacetCore(True,True)=rifdCleanupPending then Exit;if FFacetHasToken then Exit end;
 if not FHost.RetryIntegratedFacetIgnored(Self) or not TryRead(R) or not OwnScope(R) then Exit;
 if R.HasPair then begin
  if not TryFacetState(S) or (S.PendingPhase<>rifppNone) or S.HasTerminal or
   ((S.PublicationPhase<>rifpubNone) and (not FFacetPageKnown or not S.MatchesReadyPage(FFacetCachedPublication))) then Exit
 end else if FHavePair or FPublication.Valid or R.SourceUncertain or R.Retired or
  not R.BodyStamp.Matches(FExpectedBody) or (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippNone) then Exit;
 // Host independently proves the native token/ACK cleanup; known adopted
 // idle page is retired atomically by the ensuing exact root retirement.
 FHost.UnregisterIntegratedFacetTransport(Self);FFacetRegistered:=False;FFacetDebt:=False;ClearFacetPage;ResetFacetToken;Result:=True
end;
function TRuneIntegratedGridController.PumpFacets:TRuneIntegratedFacetDrain;
begin
 OwnerOnly;if FBusy or FHasReceipt or FDetailHasToken or FDetailDebt or RuneHostCallbackActive then Exit(rifdWaiting);
 FBusy:=True;try
  try Result:=PumpFacetCore(False,False)
  except FFacetDebt:=FFacetRegistered;FlagFailure('posted facet',ExceptObject);Result:=rifdCleanupPending end
 finally FBusy:=False end
end;

// C1 local detail token is never a root header receipt. The provider supplies
// detached read-only values; one native worker owns install/adopt/retirement.
function SameDetailRelations(const A,B:TRuneIntegratedDetailRelations):Boolean;
var I:Integer;
begin Result:=Length(A)=Length(B);if Result then for I:=0 to High(A) do if not A[I].Matches(B[I]) then Exit(False) end;
function TRuneIntegratedGridController.DetailLive:Boolean;
begin Result:=FDetailRegistered and Live and FHost.IntegratedDetailTransportCurrent(Self) end;
function TRuneIntegratedGridController.DetailStatusOnce(const Request,Where:string;var Attempted:Boolean):Boolean;
begin
 Result:=False;if Attempted or not DetailLive or RuneHostCallbackActive then Exit;
 Attempted:=True; // actual transport attempt only, never before the local guard
 try FLastStatus:=FHost.IntegratedDetailStatus(Self,Request);Result:=FLastStatus=RUNE_OK;if not Result then FlagFailure(Where+' status')
 except FlagFailure(Where,ExceptObject) end
end;
function TRuneIntegratedGridController.TryDetailState(out State:TRuneIntegratedDetailRegistryRead):Boolean;
begin
 State:=Default(TRuneIntegratedDetailRegistryRead);Result:=False;if not DetailLive or RuneHostCallbackActive then Exit;
 try State:=ReadRuneIntegratedDetailRegistry(FHost.IntegratedDetailRead(Self,RuneIntegratedDetailStateJson(FScope)));Result:=State.Scope.Matches(FScope)
 except FlagFailure('detail state read',ExceptObject) end
end;
function TRuneIntegratedGridController.TryDetailChild(out Child:TRuneIntegratedDetailChildRead):Boolean;
begin
 Child:=Default(TRuneIntegratedDetailChildRead);Result:=False;
 if not FDetailHasToken or not DetailLive or RuneHostCallbackActive then Exit;
 try Child:=ReadRuneIntegratedDetailChild(FHost.IntegratedDetailRead(Self,RuneIntegratedDetailTokenJson(ridtoChild,FDetailToken)));
  Result:=Child.Scope.MatchesToken(FDetailToken)
 except FlagFailure('detail child read',ExceptObject) end
end;
function TRuneIntegratedGridController.FreshDetailParent(out State:TRuneHeaderSnapshot):Boolean;
var Held:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;P:TRuneIntegratedFilterProfile;R:TRuneIntegratedReadState;
begin
 State:=Default(TRuneHeaderSnapshot);Result:=False;
 if not Live or RuneHostCallbackActive or FHasReceipt or not FHavePair or FRetired or not FHeader.Active then Exit;
 Held:=FHeader.Snapshot;if not Held.Stamp.Matches(FPair.Header) or not CurrentOwner(Held.Stamp) then Exit;
 if not FSource.ReadState(State) or not CurrentOwner(Held.Stamp) then Exit;
 State.Validate;if not Held.SameState(State) then Exit;State:=State.Clone;P:=Default(TRuneIntegratedFilterProfile);
 if FInlineB1 and not ReadOwnerProfile(State,P) then Exit;
 if not ReadOwnerBody(State,Body) or not RuneIntegratedDetailParentContentCurrent(Held,State,FBody,Body,FInlineB1,FProfile,P) then Exit;
 if not TryRead(R) or not OwnScope(R) or not R.HasPair or R.Retired or R.SourceUncertain or not R.Actual.Matches(FPair) then Exit;
 if FInlineB1 then Result:=RuneIntegratedB1MatchesPair(R,FScope,State,FProfile,FBody)
 else Result:=R.MatchesPair(FScope,State,FBody);
 Result:=Result and CurrentOwner(State.Stamp)
end;
function TRuneIntegratedGridController.FreshDetailRelations(const Parent:TRuneHeaderSnapshot;out Relations:TRuneIntegratedDetailRelations):Boolean;
begin
 Relations:=nil;Result:=False;if not CurrentOwner(Parent.Stamp) then Exit;
 if not FSource.ReadDetailRelations(Parent.Clone,Relations) or not CurrentOwner(Parent.Stamp) then Exit;
 ValidateRuneIntegratedDetailRelations(Relations,FBody);Relations:=Copy(Relations);Result:=True
end;
function TRuneIntegratedGridController.ReconcileDetailCatalogue(const State:TRuneIntegratedDetailRegistryRead):Boolean;
begin
 Result:=False;if not FDetailCatalogueAttempted or not FDetailProposedPair.Valid or not State.MatchesBinding(FScope,FDetailProposedPair) or
  State.HasPending or State.HasMounted or (State.HasTerminal and not State.TerminalAcknowledged) or
  (FDetailEnabled and (State.RegistryIncarnation<>FDetailRegistry)) then Exit;
 // The prior exact empty registry was checked, the only owner attempted this
 // new Pair catalogue once, and the current native registry proves that Pair.
 FDetailEnabled:=True;FDetailPair:=FDetailProposedPair;FDetailRegistry:=State.RegistryIncarnation;FDetailRelations:=Copy(FDetailProposedRelations);
 FDetailCatalogueAttempted:=False;FDetailProposedPair:=Default(TRuneIntegratedPairStamp);FDetailProposedRelations:=nil;FDetailDebt:=False;Result:=True
end;
function TRuneIntegratedGridController.StartDetailCatalogue(Op:TRuneIntegratedDetailCatalogueOp):Boolean;
var State,Actual:TRuneIntegratedDetailRegistryRead;Parent,Fresh:TRuneHeaderSnapshot;Relations:TRuneIntegratedDetailRelations;
begin
 Result:=False;if not DetailLive or FHasReceipt or FDetailHasToken or FDetailCatalogueAttempted or FDetailDisableAttempted or not TryDetailState(State) then Exit;
 if State.HasPending or State.HasMounted or (State.HasTerminal and not State.TerminalAcknowledged) then Exit;
 if Op=ridcoEnable then begin if FDetailEnabled or State.Enabled then Exit end
 else if not FDetailEnabled or not State.MatchesBinding(FScope,FDetailPair) or (State.RegistryIncarnation<>FDetailRegistry) or FDetailPair.Matches(FPair) then Exit;
 if not FreshDetailParent(Parent) or not FreshDetailRelations(Parent,Relations) or not FreshDetailParent(Fresh) or not Parent.SameState(Fresh) then Exit;
 FDetailProposedPair:=FPair;FDetailProposedRelations:=Copy(Relations);
 DetailStatusOnce(RuneIntegratedDetailCatalogueJson(Op,FScope,FDetailProposedPair,Relations,FBody),'detail catalogue',FDetailCatalogueAttempted);
 if TryDetailState(Actual) then Result:=ReconcileDetailCatalogue(Actual);
 if not Result then FDetailDebt:=True
end;
procedure TRuneIntegratedGridController.ResetDetailToken;
begin
 FDetailHasToken:=False;FDetailRawToken:='';FDetailToken:=Default(TRuneIntegratedDetailLoadToken);FDetailReadAttempted:=False;FDetailResolveAttempted:=False;
 FDetailObserved:=0;
 FDetailAdoptAttempted:=False;FDetailCancelAttempted:=False;FDetailDiscardAttempted:=False;FDetailCollapseAttempted:=False;FDetailAckAttempted:=False;
 FDetailMounted:=False;FDetailCloseRequested:=False;FDetailChildHeader:=Default(TRuneHeaderSnapshot);FDetailChildBody:=Default(TRuneIntegratedBodyValue);
 FDetailPublication:=Default(TRuneIntegratedDetailPublicationId);FDetailTerminal:=Default(TRuneIntegratedDetailTerminal)
end;
procedure TRuneIntegratedGridController.CaptureDetail(Sender:TObject;const Event:TRuneHostEvent);
var T:TRuneIntegratedDetailLoadToken;Observed:UInt64;
begin
 OwnerOnly;if not RuneHostCallbackActive or FBusy or FHasReceipt or FDetailHasToken or FDetailDebt or FFacetHasToken or FFacetDebt or FFacetReadInFlight or not FDetailEnabled or not DetailLive or
  (Sender<>FHost) or (Event.ControlId<>FId) or (Event.Kind<>'table_detail_load') then Exit;
 try
  Observed:=DetailClockStamp;
  T:=ReadRuneIntegratedDetailToken(Event.Payload);if not T.Parent.Matches(FScope) then Exit;
  ResetDetailToken;FDetailToken:=T;FDetailRawToken:=Event.Payload;
  if not FHost.BeginIntegratedDetailReceipt(Self,FDetailRawToken) then begin ResetDetailToken;Exit end;
  FDetailHasToken:=True; // even stale relation must get exact cancellation/ACK; never call provider for it
  FDetailObserved:=Observed;
  FDetailCloseRequested:=not T.MatchesBinding(FScope,FDetailPair,FDetailRegistry,FDetailRelations) or not FDetailPair.Matches(FPair);
  if Assigned(FOnWake) then FOnWake(Self) // post only; no source work in native callback
 except FDetailDebt:=FDetailHasToken;FlagFailure('capture detail/wake',ExceptObject) end
end;
function TRuneIntegratedGridController.FinishDetailTerminal(const State:TRuneIntegratedDetailRegistryRead;ExplicitCleanup:Boolean):Boolean;
var S:TRuneIntegratedDetailRegistryRead;T:TRuneIntegratedDetailTerminal;
begin
 Result:=False;if not FDetailHasToken or not State.MatchesTerminal(FDetailToken) then Exit;T:=State.Terminal;
 if not RuneIntegratedDetailMayAcceptTerminal(T,FDetailToken,FDetailPublication,FDetailResolveAttempted,FDetailAdoptAttempted,FDetailCollapseAttempted) then Exit;
 if FDetailTerminal.Valid and not FDetailTerminal.Matches(T) then Exit;
 FDetailTerminal:=T;S:=State;
 if not S.TerminalAcknowledged then begin
  if FDetailAckAttempted then begin if not ExplicitCleanup then Exit;FDetailAckAttempted:=False end;
  DetailStatusOnce(RuneIntegratedDetailAckJson(FDetailTerminal),'detail terminal ACK',FDetailAckAttempted);
  if not TryDetailState(S) then Exit
 end;
 if not RuneIntegratedDetailTerminalAcknowledged(S,FDetailTerminal,FDetailAckAttempted) then Exit;
 // Host independently checks the exact native ACK; never release a root
 // receipt or infer retirement from an empty/missing child readback.
 if not FHost.EndIntegratedDetailReceipt(Self,FDetailRawToken,FDetailTerminal.ToJson) then Exit;
 ResetDetailToken;FDetailDebt:=False;Result:=True
end;
function TRuneIntegratedGridController.PumpDetailCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedDetailDrain;
var S:TRuneIntegratedDetailRegistryRead;C:TRuneIntegratedDetailChildRead;Parent,Fresh,AfterRelations,ChildHeader:TRuneHeaderSnapshot;
 ChildBody:TRuneIntegratedBodyValue;Relations:TRuneIntegratedDetailRelations;I:Integer;
 TriedCancel,TriedDiscard,TriedCollapse,ExactContent,ProviderRead:Boolean;
 function Debt:TRuneIntegratedDetailDrain;
 begin FDetailDebt:=True;Result:=riddCleanupPending end;
begin
 Result:=riddIdle;if not FDetailRegistered then Exit;
 if not DetailLive or RuneHostCallbackActive or FHasReceipt then Exit(Debt);
 if not FDetailHasToken and not FHost.RetryIntegratedDetailIgnored(Self) then Exit(Debt); // exact existing ignored cleanup only, then fresh registry state
 TriedCancel:=False;TriedDiscard:=False;TriedCollapse:=False;
 if CloseRequested and FDetailHasToken then FDetailCloseRequested:=True;
 // Bounded owner turn. Each issued effect-free transport action is once;
 // only an explicit cleanup turn may retry an exact still-unresolved cleanup.
 for I:=1 to 6 do begin
  if not TryDetailState(S) then Exit(Debt);
  if FDetailCatalogueAttempted then begin
   if not ReconcileDetailCatalogue(S) then Exit(Debt);
  end;
  if not FDetailHasToken then begin
   if S.HasPending or S.HasMounted or (S.HasTerminal and not S.TerminalAcknowledged) then Exit(Debt);
   if CloseRequested then Exit(riddIdle);
   if not FDetailEnabled or not S.MatchesBinding(FScope,FDetailPair) or (S.RegistryIncarnation<>FDetailRegistry) then Exit(Debt);
   if not FDetailPair.Matches(FPair) then begin if not StartDetailCatalogue(ridcoRebind) then Exit(Debt) end;
   FDetailDebt:=False;Exit(riddIdle)
  end;
  if S.MatchesTerminal(FDetailToken) then begin
   if FinishDetailTerminal(S,ExplicitCleanup) then Exit(riddTerminal) else Exit(Debt)
  end;
  if S.MatchesPending(FDetailToken) then begin
   if not RuneIntegratedDetailReadWithinAge(FDetailObserved,DetailClockStamp,DetailClockFrequency) then FDetailCloseRequested:=True;
   if FDetailCloseRequested or FDetailReadAttempted then begin
    if TriedCancel or (FDetailCancelAttempted and not ExplicitCleanup) then Exit(Debt);
    TriedCancel:=True;if ExplicitCleanup then FDetailCancelAttempted:=False;
    DetailStatusOnce(RuneIntegratedDetailTokenJson(ridtoCancel,FDetailToken),'detail cancel',FDetailCancelAttempted);Continue
   end;
   // A real delivered token alone is insufficient. Verify exact current
   // complete parent projection, owner relation revision and native pending.
   if not RuneIntegratedDetailMayReadProvider(FDetailToken,S,FScope,FDetailPair,FDetailRegistry,FDetailRelations,FDetailReadAttempted,FDetailCloseRequested) or not FPair.Matches(FDetailPair) or
     not FreshDetailParent(Parent) or not FreshDetailRelations(Parent,Relations) or not SameDetailRelations(Relations,FDetailRelations) or
     not FreshDetailParent(AfterRelations) or not Parent.SameState(AfterRelations) or
     not TryDetailState(S) or not S.MatchesPending(FDetailToken) then begin FDetailCloseRequested:=True;Continue end;
   ChildHeader:=Default(TRuneHeaderSnapshot);ChildBody:=Default(TRuneIntegratedBodyValue);
   if not RuneIntegratedDetailReadWithinAge(FDetailObserved,DetailClockStamp,DetailClockFrequency) then begin FDetailCloseRequested:=True;Continue end;
   FDetailReadAttempted:=True; // sole provider read per exact native token, before any exception
   try
    ProviderRead:=FSource.ReadDetail(FDetailToken,Parent.Clone,ChildHeader,ChildBody);
    if ProviderRead then begin
     ValidateRuneIntegratedDetailBody(ChildHeader,ChildBody);FDetailChildHeader:=ChildHeader.Clone;FDetailChildBody:=ChildBody.Clone
    end
   except ProviderRead:=False;FlagFailure('read detail provider',ExceptObject) end;
   if not ProviderRead or not RuneIntegratedDetailReadWithinAge(FDetailObserved,DetailClockStamp,DetailClockFrequency) or not FreshDetailParent(Fresh) or not Parent.SameState(Fresh) or not FreshDetailRelations(Fresh,Relations) or
     not SameDetailRelations(Relations,FDetailRelations) or not FreshDetailParent(AfterRelations) or not Parent.SameState(AfterRelations) or
     not TryDetailState(S) or not S.MatchesPending(FDetailToken) then begin
    FDetailCloseRequested:=True;Continue
   end;
   if not RuneIntegratedDetailReadWithinAge(FDetailObserved,DetailClockStamp,DetailClockFrequency) then begin FDetailCloseRequested:=True;Continue end;
   DetailStatusOnce(RuneIntegratedDetailResolveJson(FDetailToken,FDetailChildHeader,FDetailChildBody),'detail resolve',FDetailResolveAttempted);
   Continue // lost Resolve is inspected, never re-read/replayed
  end;
  if S.MatchesMounted(FDetailToken) then begin
   if not FDetailReadAttempted or not FDetailResolveAttempted or not TryDetailChild(C) or not C.HasPair or not C.Publication.MatchesToken(FDetailToken) or
    not C.Publication.Scope.Matches(C.Scope) or not C.Publication.Actual.Matches(C.Actual) or C.SourceUncertain then Exit(Debt);
   if FDetailPublication.Valid and not FDetailPublication.Matches(C.Publication) then Exit(Debt);
   FDetailPublication:=C.Publication; // exact actual issued install can be learned after a lost Resolve reply
   ExactContent:=C.MatchesResolved(FDetailToken,FDetailChildHeader,FDetailChildBody);
   if not ExactContent then FDetailCloseRequested:=True;
   if FDetailCloseRequested then begin
    case C.PublicationPhase of
     rippPendingAdoption:begin
      if TriedDiscard or (FDetailDiscardAttempted and not ExplicitCleanup) then Exit(Debt);
      TriedDiscard:=True;if ExplicitCleanup then FDetailDiscardAttempted:=False;
      DetailStatusOnce(RuneIntegratedDetailPublicationJson(ridpoDiscard,FDetailToken,FDetailPublication),'detail discard',FDetailDiscardAttempted)
     end;
     rippAdopted,rippRetired:begin
      if (C.PublicationPhase=rippAdopted) and not FDetailAdoptAttempted then Exit(Debt);
      if TriedCollapse or (FDetailCollapseAttempted and not ExplicitCleanup) then Exit(Debt);
      TriedCollapse:=True;if ExplicitCleanup then FDetailCollapseAttempted:=False;
      DetailStatusOnce(RuneIntegratedDetailCollapseJson(FDetailToken,C.Scope,C.Actual),'detail collapse',FDetailCollapseAttempted)
     end;
    else Exit(Debt) end;Continue
   end;
   if C.PublicationPhase=rippPendingAdoption then begin
    if FDetailAdoptAttempted then Exit(Debt);
    if not FreshDetailParent(Parent) or not FreshDetailRelations(Parent,Relations) or not SameDetailRelations(Relations,FDetailRelations) or
      not FreshDetailParent(AfterRelations) or not Parent.SameState(AfterRelations) or
      not TryDetailState(S) or not S.MatchesMounted(FDetailToken) then begin FDetailCloseRequested:=True;Continue end;
    DetailStatusOnce(RuneIntegratedDetailPublicationJson(ridpoAdopt,FDetailToken,FDetailPublication),'detail adopt',FDetailAdoptAttempted);Continue
   end;
   if (C.PublicationPhase<>rippAdopted) or not FDetailAdoptAttempted or not ExactContent then Exit(Debt);
   FDetailMounted:=True;FDetailDebt:=False;Exit(riddMounted)
  end;
  Exit(Debt) // no disappearance or unrelated terminal is a cleanup proof
 end;
 Result:=Debt
end;
function TRuneIntegratedGridController.CloseDetailCore:Boolean;
var S:TRuneIntegratedDetailRegistryRead;
begin
 Result:=False;if not FDetailRegistered then Exit(not FDetailHasToken and not FDetailDebt);
 if not DetailLive or RuneHostCallbackActive or FHasReceipt then Exit;
 if FDetailHasToken then begin PumpDetailCore(True,True);if FDetailHasToken then Exit end;
 if not FHost.RetryIntegratedDetailIgnored(Self) then Exit; // exact ignored delivered token cleanup only, no provider read
 if not TryDetailState(S) or S.HasPending or S.HasMounted or (S.HasTerminal and not S.TerminalAcknowledged) then Exit;
 if S.Enabled then begin
  if FDetailCatalogueAttempted then begin
   // Unknown Enable/Rebind is inspected before cleanup. Exact old registered
   // idle Pair is sufficient for a requested Disable, not to claim Rebind.
   if not ReconcileDetailCatalogue(S) and not (FDetailEnabled and S.MatchesBinding(FScope,FDetailPair) and (S.RegistryIncarnation=FDetailRegistry)) then Exit
  end;
  if not FDetailEnabled or not S.MatchesBinding(FScope,FDetailPair) or (S.RegistryIncarnation<>FDetailRegistry) then Exit;
  // Explicit cleanup may retry only after positively reading the exact live
  // idle registry. No source read, new catalogue or child publication.
  FDetailDisableAttempted:=False;DetailStatusOnce(RuneIntegratedDetailDisableJson(FScope),'detail disable',FDetailDisableAttempted);
  if not TryDetailState(S) or S.Enabled then Exit
 end else if FDetailEnabled and not FDetailDisableAttempted then Exit; // never infer a formerly enabled registry disappeared
 // Known exact disabled root is a positive local registration release gate.
 // The Host rechecks before dropping its sticky detail receiver registration.
 FHost.UnregisterIntegratedDetailTransport(Self);FDetailRegistered:=False;FDetailEnabled:=False;FDetailCatalogueAttempted:=False;FDetailDisableAttempted:=False;
 FDetailPair:=Default(TRuneIntegratedPairStamp);FDetailProposedPair:=Default(TRuneIntegratedPairStamp);FDetailRelations:=nil;FDetailProposedRelations:=nil;
 FDetailRegistry:=0;FDetailDebt:=False;ResetDetailToken;Result:=True
end;
function TRuneIntegratedGridController.EnableDetails:Boolean;
begin
 OwnerOnly;Result:=False;if not Active or FDetailRegistered or RuneHostCallbackActive then Exit;
 FBusy:=True;try
  try
   FHost.RegisterIntegratedDetailTransport(Self,CaptureDetail);FDetailRegistered:=True;
   Result:=StartDetailCatalogue(ridcoEnable);
   if not Result then FDetailDebt:=not CloseDetailCore
  except FDetailDebt:=FDetailRegistered;FlagFailure('enable detail',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.PumpDetails:TRuneIntegratedDetailDrain;
begin
 OwnerOnly;if FBusy or FHasReceipt or FFacetHasToken or FFacetDebt or FFacetReadInFlight or RuneHostCallbackActive then Exit(riddWaiting);
 FBusy:=True;try
  try Result:=PumpDetailCore(False,False)
  except FDetailDebt:=FDetailRegistered;FlagFailure('posted detail',ExceptObject);Result:=riddCleanupPending end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.CollapseDetail:Boolean;
var S:TRuneIntegratedDetailRegistryRead;
begin
 OwnerOnly;Result:=False;if FBusy or FHasReceipt or RuneHostCallbackActive or not FDetailRegistered then Exit;
 FBusy:=True;try
  try
   if FDetailHasToken then begin PumpDetailCore(True,True);Result:=not FDetailHasToken end
   else Result:=FHost.RetryIntegratedDetailIgnored(Self) and TryDetailState(S) and not S.HasPending and not S.HasMounted and (not S.HasTerminal or S.TerminalAcknowledged);
   if not Result then FDetailDebt:=True
  except FDetailDebt:=True;FlagFailure('collapse detail',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.DisableDetails:Boolean;
begin
 OwnerOnly;Result:=False;if FBusy or FHasReceipt or RuneHostCallbackActive then Exit;
 FBusy:=True;try
  try Result:=CloseDetailCore;if not Result then FDetailDebt:=True
  except FDetailDebt:=True;FlagFailure('disable detail',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.DetailTracking:Boolean;
begin OwnerOnly;Result:=FDetailRegistered end;
function TRuneIntegratedGridController.DetailMounted:Boolean;
begin OwnerOnly;Result:=not FBusy and FDetailHasToken and FDetailMounted and not FDetailDebt and not FDetailCloseRequested and DetailLive end;
function TRuneIntegratedGridController.DetailChildHeader:TRuneHeaderSnapshot;
begin if not DetailMounted then Bad('no exact adopted detail header');Result:=FDetailChildHeader.Clone end;
function TRuneIntegratedGridController.DetailChildBody:TRuneIntegratedBodyValue;
begin if not DetailMounted then Bad('no exact adopted detail body');Result:=FDetailChildBody.Clone end;
end.
