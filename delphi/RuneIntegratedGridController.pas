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
 RuneTableHeaderController,RuneIntegratedHeaderModel,RuneBindingJson,RuneIntegratedDetailTreeLane,RuneIntegratedDetailTreeV2Selection;
type
  TRuneIntegratedGridController=class;
  /// <summary>Internal passive C2 port for the existing integrated root controller and its registered receiver.</summary>
  TRuneIntegratedDetailTreePort=class(TRuneDetailTreeOwnerPort)
  private FGrid:TRuneIntegratedGridController;
  public
    /// <summary>Check exact creating owner thread; this is not a current receipt proof.</summary>
    function OwnerThread:Boolean;override;
    /// <summary>Check existing owner turn is current and outside native callback.</summary>
    function OwnerTurn:Boolean;override;
    /// <summary>Check exact local captured token or receipt custody without invoking the owner.</summary>
    function CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
    /// <summary>Check exact ignored token or receipt custody on owner turn.</summary>
    function IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
    /// <summary>Read complete authoritative root header/body and declared relation catalogue for supplied pair.</summary>
    function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
      out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Reattest exact root pair and detached expected header/body/relations.</summary>
    function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Reattest supplied exact mounted branch and detached owner payload.</summary>
    function BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Read child through current authorized parent and load token.</summary>
    function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
      out Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Read exact receipt or scope-specific native state without performing a source effect.</summary>
    function NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;override;
    /// <summary>Read exact native child observation for supplied token or receipt.</summary>
    function NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;override;
    /// <summary>Submit one typed status operation to the existing registered receiver.</summary>
    function NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;override;
    /// <summary>Complete exact local receipt custody after acknowledged native terminal readback.</summary>
    function FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;override;
  end;
  /// <summary>Application-owned finite grid logic. Implement detached state and one typed owner mutation; the controller handles transport.</summary>
  /// <remarks>All methods run on the creating owner thread, never in a native callback. ReadState, ReadBody,
  /// Current, ReadInlineFilterProfile and CanApply are read-only; no pumping messages, destroying/rebinding the owner or issuing another SDK action.
  /// SettleAndDisarm must settle any additional source-owned edits before the single Apply. Mark the real effect on Reply
  /// immediately, before any operation that can fail. Body and header describe the same local filtered result, not a virtual page.</remarks>
  TRuneIntegratedGridProvider=class abstract(TComponent)
  private FBound:TRuneIntegratedGridController;FThread:NativeUInt;
  public
    /// <summary>Create component and initialize local state; attachment is explicit.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Check supplied expected owner header stamp against actual current source.</summary>
    function Current(const Expected:TRuneHeaderStamp):Boolean;virtual;abstract;
    /// <summary>Return complete detached authoritative header snapshot.</summary>
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;reintroduce;virtual;abstract;
    /// <summary>Return detached authoritative body snapshot for supplied header stamp.</summary>
    function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;virtual;abstract;
    /// <summary>Explicit opt-in AttachInlineFilters or AttachFacetFilters. Detached policy for exact current owner state.</summary>
    /// <remarks>Default denies. This is not a filter operation, source query retry or another owner binding.</remarks>
    function ReadInlineFilterProfile(const State:TRuneHeaderSnapshot;out Profile:TRuneIntegratedFilterProfile):Boolean;virtual;
    /// <summary>Explicit C1 opt-in: complete read-only relation catalogue for the exact displayed parent snapshot.</summary>
    function ReadDetailRelations(const Parent:TRuneHeaderSnapshot;out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>One posted read-only child body/header for an exact delivered token. No Apply, write or retry.</summary>
    function ReadDetail(const Token:TRuneIntegratedDetailLoadToken;const Parent:TRuneHeaderSnapshot;
      out ChildHeader:TRuneHeaderSnapshot;out ChildBody:TRuneIntegratedBodyValue):Boolean;virtual;
    /// <summary>Explicit C2 passive tree opt-in, exact root catalogue. Default denies.</summary>
    function ReadDetailTreeRelations(const Parent:TRuneHeaderSnapshot;const ParentBody:TRuneIntegratedBodyValue;
      out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>One posted passive child read for the exact actor-issued full path. Default denies.</summary>
    function ReadDetailTreeChild(const Token:TRuneIntegratedDetailTreeToken;const Parent:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out ChildHeader:TRuneHeaderSnapshot;out ChildBody:TRuneIntegratedBodyValue;
      out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Read-only current independent branch source attestation for a nested read. Default denies.</summary>
    function DetailTreeBranchCurrent(const Branch:TRuneIntegratedDetailTreeBranchScope;const Parent:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Explicit selection-only C2 V2 provider opt-in; no fallback to V1 passive read.</summary>
    function SupportsDetailTreeV2:Boolean;virtual;
    /// <summary>Explicit V2 root relations from the actual already-adopted owner, no passive V1 fallback.</summary>
    function ReadDetailTreeV2Relations(const Parent:TRuneHeaderSnapshot;const ParentBody:TRuneIntegratedBodyValue;
      out Relations:TRuneIntegratedDetailRelations):Boolean;virtual;
    /// <summary>Current actual source/provider witness while only actor Token exists (prepublication); no payload reread.</summary>
    function ObserveDetailTreeV2LoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;virtual;


    /// <summary>One actual posted initial child load; return full detached passive body/header/relations, typed selection, actual provider witness.</summary>
    function ReadDetailTreeV2Child(const Token:TRuneIntegratedDetailTreeToken;const Parent:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;virtual;
    /// <summary>Independent current actual provider/source lifetime and revision observation only; no payload re-read.</summary>
    function ObserveDetailTreeV2Witness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;virtual;
    /// <summary>Check current owner permission for exact leaf receipt and detached prior selection snapshot.</summary>
    function CanApplyDetailTreeV2Selection(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot):Boolean;virtual;
    /// <summary>Actual owner-local natural synchronous borrow; non-reused IDs issued by provider, not native Pair.</summary>
    function BeginDetailTreeV2SelectionBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot;
      out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;virtual;
    /// <summary>Exactly one actual existing typed Select/Clear source callback. No other mutation or replay.</summary>
    procedure ApplyDetailTreeV2Selection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);virtual;
    /// <summary>One independent complete actual source readback under same local borrow, effect already marked externally.</summary>
    function ReadDetailTreeV2SelectionAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;virtual;
    /// <summary>Release matching actual provider borrow after natural return; false retains custody.</summary>
    function EndDetailTreeV2SelectionBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;virtual;

    /// <summary>One detached complete read-only facet catalogue for the exact delivered token.</summary>
    /// <remarks>Owner thread, outside native callback, no message pump, source write, rebind, destruction
    /// or second owner call. The synchronous borrowed call must naturally return before cleanup.</remarks>
    function ReadFilterFacet(const Token:TRuneIntegratedFacetToken;const Parent:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedFacetPage):Boolean;virtual;
    /// <summary>Explicit grouped/paged facet page provider API. Default denies; invoked for an exact delivered token.</summary>
    /// <remarks>Answer the exact actor-issued query/cursor on the posted owner turn. Return one detached page.
    /// No message pump, source mutation, owner rebind, or second provider call; cancellation does not replace natural return.</remarks>
    function ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;virtual;
    /// <summary>Explicit D1 policy; current detached source only, default denies.</summary>
    function ReadBodyActionProfile(const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;
      out Profile:TRuneIntegratedBodyActionProfile):Boolean;virtual;
    /// <summary>Check current owner permission for supplied exact typed body action.</summary>
    function CanApplyBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;virtual;
    /// <summary>Settle competing body input before beginning the one admitted owner action.</summary>
    function SettleAndDisarmBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;virtual;
    /// <summary>One existing owner action on posted turn. Report effect and completion; wrapper independently re-reads whole source.</summary>
    procedure ApplyBody(const Action:TRuneIntegratedBodyAction;const BeforeState:TRuneHeaderSnapshot;
      const BeforeBody:TRuneIntegratedBodyValue;const BeforeProfile:TRuneIntegratedBodyActionProfile;out Reply:TRuneIntegratedBodyReply);virtual;
    /// <summary>Explicit optional custodial paged receipt mode; default denies before registration.</summary>
    function SupportsPagedReceiptCustody:Boolean;virtual;
    /// <summary>Bind local owner custody once after the actual claimed receipt, before Begin/Apply. No source effect.</summary>
    /// <remarks>Inputs are detached retained prior state. Unknown or exception is held, never a denial with no hold.</remarks>
    function BeginPagedReceiptCustody(const Receipt:TRuneIntegratedReceipt;const State:TRuneHeaderSnapshot;
      const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):TRunePagedOwnerAdmission;virtual;
    /// <summary>Local custody completion once after actual native terminal ACK and natural owner return.</summary>
    /// <remarks>No source Apply, native call, message pump, or acknowledgement replay. False/exception retains custody.</remarks>
    function CompletePagedReceiptCustody(const Acked:TRuneIntegratedTransaction):Boolean;virtual;
    /// <summary>Check current owner permission for supplied header action and snapshot.</summary>
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Settle competing input before admitted owner header action.</summary>
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Perform admitted owner header action once and report its actual effect.</summary>
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);virtual;abstract;
  end;
  /// <summary>Internal matched V2 leaf and family port for the same existing root owner, controller and registered host; activation is explicit through the controller.</summary>
  TRuneIntegratedDetailTreeV2LeafPort=class(TRuneDetailTreeV2FamilyPort)
  private
    FGrid:TRuneIntegratedGridController;
    FBorrowProvider:TRuneIntegratedGridProvider;
    FBorrowId,FReadTokenFloor:UInt64;
    FBorrowReceipt:TRuneDetailTreeV2Receipt;
    FBorrowWitness:TRuneDetailTreeV2Witness;
    FBorrowApplyAttempted,FBorrowReadAttempted,FBorrowEndAttempted:Boolean;
    function SameBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;
  public
    /// <summary>Create internal adapter bound to supplied existing root controller.</summary>
    constructor Create(Grid:TRuneIntegratedGridController);
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Check exact creating owner thread; this is not a current receipt proof.</summary>
    function OwnerThread:Boolean;override;
    /// <summary>Check existing owner turn is current and outside native callback.</summary>
    function OwnerTurn:Boolean;override;
    /// <summary>Check exact local captured token or receipt custody without invoking the owner.</summary>
    function CaptureCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;override;
    /// <summary>Check exact ignored token or receipt custody on owner turn.</summary>
    function IgnoredCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;override;
    /// <summary>Reattest exact mounted publication, current pair and expected detached state.</summary>
    function StableMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
      const State:TRuneDetailTreeV2Snapshot):Boolean;override;
    /// <summary>Verify exact formerly mounted publication and pair have an observed collapsed disposition.</summary>
    function CollapsedMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp):Boolean;override;
    /// <summary>Observe actual provider instance, lifetime and revision without rereading payload.</summary>
    function ObserveWitness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;override;
    /// <summary>Verify current owner authorization for this exact leaf action and detached prior state.</summary>
    function EffectCurrent(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot):Boolean;override;
    /// <summary>Acquire exact local provider borrow for admitted leaf action, without making effect.</summary>
    function BeginBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot;
      out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;override;
    /// <summary>Perform one admitted owner selection action under matching borrow.</summary>
    procedure ApplySelection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);override;
    /// <summary>Read detached actual post-action state under same live borrow.</summary>
    function ReadAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;override;
    /// <summary>Release exact borrowed owner scope after natural return; false retains custody.</summary>
    function EndBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;override;
    /// <summary>Read exact receipt or scope-specific native state without performing a source effect.</summary>
    function NativeState(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;override;
    /// <summary>Read exact native child observation for supplied token or receipt.</summary>
    function NativeChild(const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;override;
    /// <summary>Submit one typed status operation to the existing registered receiver.</summary>
    procedure NativeStatus(const Request:TRuneDetailTreeV2LeafRequest);override;
    /// <summary>Complete exact local receipt custody after acknowledged native terminal readback.</summary>
    function FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;override;
    /// <summary>Check exact callback-local captured load token.</summary>
    function CaptureLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
    /// <summary>Check exact ignored load-token custody on posted owner turn.</summary>
    function IgnoredLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;override;
    /// <summary>Read complete authoritative root header/body and declared relation catalogue for supplied pair.</summary>
    function ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
      out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Reattest exact root pair and detached expected header/body/relations.</summary>
    function RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
      const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;override;
    /// <summary>Read child through current authorized parent and load token.</summary>
    function ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
      const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;override;
    /// <summary>Observe actual provider witness bound to issued load token.</summary>
    function ObserveLoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;override;
    /// <summary>Observe exact native family state including debt, mounts and terminal identity.</summary>
    function NativeFamilyState(const Scope:TRuneIntegratedScope;out State:TRuneDetailTreeV2FamilyState):Boolean;override;
    /// <summary>Read exact native detached child associated with issued load token.</summary>
    function NativeReadChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;override;
    /// <summary>Submit one typed family read/lifecycle status to existing receiver.</summary>
    function NativeReadStatus(const Request:TRuneDetailTreeV2ReadRequest):TRuneDetailTreeV2FamilyStatus;override;
    /// <summary>Complete host local read custody only after matching terminal acknowledgement.</summary>
    function FinishReadTerminal(const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;override;


  end;

  /// <summary>Opaque internal adapter. Existing finite header controller remains the only dispatcher.</summary>
  TRuneIntegratedProviderAdapter=class(TRuneHeaderProvider)
  private FGrid:TRuneIntegratedGridController;
  public
    /// <summary>Check supplied expected owner header stamp against actual current source.</summary>
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    /// <summary>Return complete detached authoritative header snapshot.</summary>
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Read requested typed choice page for exact column and header stamp.</summary>
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
      Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;override;
    /// <summary>Check ingress matches retained receipt and expected action.</summary>
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;override;
    /// <summary>Check independently authoritative external refresh against prior owner stamp.</summary>
    function AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
      const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Check current owner permission for supplied header action and snapshot.</summary>
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Settle competing input before admitted owner header action.</summary>
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Perform admitted owner header action once and report its actual effect.</summary>
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
    /// <summary>Publish actual owner snapshot successor bound to previous stamp.</summary>
    function Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;override;
    /// <summary>Retire exact owner state through its currentness and cleanup contract.</summary>
    function Retire(const Previous:TRuneHeaderStamp):Boolean;override;
  end;
  /// <summary>Internal component lifetime observer used by the integrated controller.</summary>
  TRuneIntegratedGridWatch=class(TComponent)
  private FGrid:TRuneIntegratedGridController;
  protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  end;
  /// <summary>Posted root drain result, including distinct detail and facet changes.</summary>
  TRuneIntegratedGridDrain=(rigIdle,rigBusy,rigRejected,rigDelivered,rigCleanupPending,rigDetailChanged,rigFacetChanged);
  /// <summary>Depth-one read-only child drain result and retained cleanup state.</summary>
  TRuneIntegratedDetailDrain=(riddIdle,riddWaiting,riddMounted,riddTerminal,riddCleanupPending);
  /// <summary>Facet read drain outcome, separate from the owner filtering effect.</summary>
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
    FBodyOptIn,FBodyHasReceipt,FBodyDispatchStarted,FBodyApplyStarted,FBodyReturned,FBodyMarkAttempted,FBodyMarked,
      FBodyCompletionAttempted,FBodyPublishAttempted,FBodyAdoptAttempted,FBodyAdopted,FBodyFinishAttempted,FBodyRetireAttempted,FBodyHoldAttempted:Boolean;
    FBodyProfile:TRuneIntegratedBodyActionProfile;FBodyReceipt:TRuneIntegratedBodyReceipt;
    FBodyEffect:TRuneHeaderEffect;FLastBodyResult:TRuneIntegratedBodyTransaction;
    FPublication:TRuneIntegratedPublicationId;FReceipt:TRuneIntegratedReceipt;
    FRegistered,FRegisterKnown,FInstallAttempted,FAbortAttempted,FHeaderAttached,FHavePair,FReady,FRetired,FNativeAbsent,FDebt,FBusy:Boolean;
    FFiniteReceiptExtra:Int64;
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
    FDetailTreePort:TRuneIntegratedDetailTreePort;FDetailTreeLane:TRuneIntegratedDetailTreeLane;
    FDetailTreeV2LeafPort:TRuneIntegratedDetailTreeV2LeafPort;FDetailTreeV2Selection:TRuneDetailTreeV2Selection;FDetailTreeV2Family:TRuneDetailTreeV2Family;
    FDetailTreeV2Registered,FDetailTreeV2Changed,FDetailTreeV2UnregisterAttempted:Boolean;
    FDetailTreeRegistered,FDetailTreeStarting,FDetailTreeCloseRequested:Boolean;
    FFacetOptIn,FFacetRegistered,FFacetHasToken,FFacetReadAttempted,FFacetReadInFlight,FFacetBeginAttempted,
      FFacetResolveAttempted,FFacetAdoptAttempted,FFacetCancelAttempted,FFacetRejectAttempted,FFacetAckAttempted,
      FFacetDebt,FFacetCloseRequested,FFacetPageKnown:Boolean;
    FFacetObserved:UInt64;FFacetRawToken:string;FFacetToken:TRuneIntegratedFacetToken;
    FFacetPage,FFacetCachedPage:TRuneIntegratedFacetPage;
    FFacetPublication,FFacetCachedPublication:TRuneIntegratedFacetPublicationId;
    FFacetTerminal:TRuneIntegratedFacetTerminal;
    FPagedOptIn,FPagedRegistered,FPagedDebt,FPagedCloseRequested,FPagedCancelAttempted,FPagedRejectAttempted,FPagedAckAttempted,FPagedPageKnown:Boolean;
    FPagedLease:TRuneIntegratedPagedReadLease;
    FPagedRawToken:string;FPagedObserved:UInt64;
    FPagedPolicy:TRuneIntegratedPagedValues;
    FPagedPublication:TRuneIntegratedPagedPublication;FPagedPage:TRuneIntegratedPagedPage;
    FPagedAckTerminal:TRuneIntegratedPagedTerminal;
    FPagedChain:TRuneIntegratedPagedChain;FPagedChainCatalogue:TRuneIntegratedPagedCatalogue;
    FPagedCustodyOptIn,FPagedCustodyTransportOpened,FPagedCustodyAckAttempted,FPagedCustodyLocalReleaseStarted,FPagedCustodyNoCallUnbound:Boolean;
    FPagedOwnerCustody:TRuneIntegratedPagedOwnerCustody;
    FPagedCustodyExpectedAck:TRuneIntegratedTransaction;
    FRefreshAttempted,FRefreshAdoptAttempted,FProgrammaticAwait:Boolean;
    FRefreshPrior,FProgrammaticPrior:TRuneIntegratedPairStamp;
    FRefreshHeader:TRuneHeaderSnapshot;FRefreshBody:TRuneIntegratedBodyValue;
    FRefreshProfile:TRuneIntegratedFilterProfile;FRefreshBodyProfile:TRuneIntegratedBodyActionProfile;
    FRefreshPublication:TRuneIntegratedPublicationId;FProgrammaticAction:TRuneHeaderAction;
    function IsCustodialPagedReceipt:Boolean;
    function CustodialNativeBlocked:Boolean;
    function BeginCustodialPagedReceipt:Boolean;
    function CustodialOwnerProofAllowed:Boolean;
    function RetainedCustodialNoCall(const Tx:TRuneIntegratedTransaction):Boolean;
    function PrepareCustodialNoCallReceipt:Boolean;
    procedure HoldCustodialDispatch;
    procedure HoldUnboundCustodialNoCall;
    function ReleaseCustodialPagedReceipt(const Terminal:TRuneIntegratedTransaction;ExplicitRetry:Boolean):Boolean;
    procedure ResetExternalRefresh;
    procedure ResetProgrammaticWidth;
    function NativeProjectionMatches(const R:TRuneIntegratedReadState;const H:TRuneHeaderSnapshot;
      const P:TRuneIntegratedFilterProfile;const B:TRuneIntegratedBodyValue;const BP:TRuneIntegratedBodyActionProfile;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    function ReadCompleteOwner(out H:TRuneHeaderSnapshot;out P:TRuneIntegratedFilterProfile;
      out B:TRuneIntegratedBodyValue;out BP:TRuneIntegratedBodyActionProfile):Boolean;
    function CurrentFullOwnerPair:Boolean;
    function OwnerMutationIdle(const H:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    function RefreshCandidateCurrent(AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    function ExactRefreshPublication(const R:TRuneIntegratedReadState):Boolean;
    function AcceptExternalRefresh(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
    function FinishExternalRefresh:Boolean;
    function AcceptProgrammaticWidthReceipt(const ReceiptJson:string):Boolean;
    function RecoverProgrammaticWidth:Boolean;
    function CurrentWidthReceipt(const State:TRuneHeaderSnapshot):Boolean;
    procedure ResetBodyReceipt;
    function ReadOwnerBodyActionProfile(const H:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;out P:TRuneIntegratedBodyActionProfile):Boolean;
    function TryBodyTransaction(out Tx:TRuneIntegratedBodyTransaction):Boolean;
    function CurrentBodyExecution(out H:TRuneHeaderSnapshot):Boolean;
    function CurrentD1HeaderReceipt(const H:TRuneHeaderSnapshot):Boolean;
    function ReadBodyAfter(const Before:TRuneHeaderSnapshot;out Profile:TRuneIntegratedBodyActionProfile):Boolean;
    function MarkBodyEffectOnce(Effect:TRuneHeaderEffect):Boolean;
    function CompleteBodyOnce(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedBodyActionProfile):Boolean;
    function PublishBodyOnce(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedBodyActionProfile):Boolean;
    function FinishBodyTerminal(out Outcome:TRuneHeaderResult):Boolean;
    function RetireBodyReceipt(ExplicitCleanup:Boolean):Boolean;
    function PumpBody(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
    function DetailIdleForPagedOrBody:Boolean;
    function PagedIdleForDetailOrBody:Boolean;
    procedure CapturePagedFacet(Sender:TObject;const Event:TRuneHostEvent);
    function PagedFacetLive:Boolean;
    function TryPagedFacetState(out State:TRuneIntegratedPagedState):Boolean;
    function TryPagedFacetPage(const Publication:TRuneIntegratedPagedPublication;out Page:TRuneIntegratedPagedPage):Boolean;
    function PagedFacetStatus(const Request,Where:string):Boolean;
    function FreshPagedFacetParent(out Parent:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    function FinishPagedFacetTerminal(const State:TRuneIntegratedPagedState;ExplicitCleanup:Boolean):Boolean;
    function RecoverReplacedPagedFacetAck(const State:TRuneIntegratedPagedState;ExplicitCleanup:Boolean):Boolean;
    function PumpPagedFacetCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedFacetDrain;
    function ClosePagedFacetCore:Boolean;
    procedure ResetPagedFacetToken;
    procedure ResetPagedFacetChain;
    procedure OwnerOnly;
    function Live:Boolean;
    procedure Lost(AComponent:TComponent);
    procedure CaptureEvent(Sender:TObject;const Event:TRuneHostEvent);
    procedure CaptureDetail(Sender:TObject;const Event:TRuneHostEvent);
    procedure CaptureDetailTree(Sender:TObject;const Event:TRuneHostEvent);
    procedure PrepareDetailTreeV2LeafPort;
    procedure CaptureDetailTreeV2(Sender:TObject;const Event:TRuneHostEvent);
    function PumpDetailTreeV2Core:TRuneDetailTreeDrain;
    procedure RequestDetailTreeClose;
    function FinishDetailTreeV2Registration:Boolean;
    function PumpDetailTreeCore:TRuneDetailTreeDrain;
    function CloseDetailTreeCore:Boolean;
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
    function FiniteRetainedProfileBytes:Int64;
    function FiniteOtherProfileBytes(RefreshInput:Boolean=False):Int64;
    function FiniteAdditionalReadbackBytes(const State:TRuneIntegratedReadState):Int64;
    function FinitePairOtherBytes(const State:TRuneIntegratedReadState;RefreshInput:Boolean=False):Int64;
    procedure ValidateAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
    function CurrentB1Receipt(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
    function CurrentPagedWitness(const Parent:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    function MarkEffectOnce(Effect:TRuneHeaderEffect):Boolean;
    function PublishPair(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
    function RetireTransaction(ExplicitRetry:Boolean):Boolean;
    function ConfirmRetired:Boolean;
    function RetireIdle:Boolean;
    function RetireOwner(const Previous:TRuneHeaderStamp):Boolean;
    function FinishPublished:Boolean;
    function ReleaseLocalReceipt(const Terminal:TRuneIntegratedTransaction;ExplicitRetry:Boolean):Boolean;
    function EndReceiptFromRead(out Outcome:TRuneHeaderResult;ExplicitRetry:Boolean=False):Boolean;
    function CloseRegistered:Boolean;
    procedure DetachLocal;
    procedure ResetReceipt;
    function AttachInternal(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp;InlineB1,FacetOptIn,PagedOptIn,BodyOptIn:Boolean;CustodialPaged:Boolean=False):Boolean;
    function DetailLive:Boolean;
    function DetailStatusOnce(const Request,Where:string;var Attempted:Boolean):Boolean;
    function TryDetailState(out State:TRuneIntegratedDetailRegistryRead):Boolean;
    function TryDetailChild(out Child:TRuneIntegratedDetailChildRead):Boolean;
    function FreshDetailParent(out State:TRuneHeaderSnapshot;AccountPagedFinite:Boolean=False;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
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
    /// <summary>Create component and initialize local state; attachment is explicit.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Check retained local custody can be released before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Destroy controller only after ordinary cleanup of retained native and provider custody.</summary>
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
    /// <summary>Explicit grouped/paged root opt-in, optional body actions; no flat-facet mode. C1 is separately enabled only while the page lane is idle.</summary>
    function AttachPagedFacetFilters(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp;BodyActions:Boolean=False):Boolean;
    /// <summary>Explicit custodial paged owner mode. Requires provider opt-in; ordinary paged Attach is unchanged.</summary>
    function AttachCustodialPagedFacetFilters(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp;BodyActions:Boolean=False):Boolean;
    /// <summary>Explicit D1 policy on same integrated owner; InlineFilters is optional B1.</summary>
    function AttachBodyActions(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
      const ExistingBody:TRuneIntegratedBodyStamp;InlineFilters:Boolean=False):Boolean;
    /// <summary>Return detached snapshot of currently retained typed body-action profile.</summary>
    function BodyActionProfileSnapshot:TRuneIntegratedBodyActionProfile;
    /// <summary>Return last observed typed body transaction result.</summary>
    property LastBodyResult:TRuneIntegratedBodyTransaction read FLastBodyResult;
    /// <summary>Posted/idle exact paged read/ACK. Does not mint native requests or dispatch source Apply.</summary>
    function PumpPagedFacets:TRuneIntegratedFacetDrain;
    /// <summary>Posted/idle turn for one exact native facet read; ordinary Pump also drains it.</summary>
    function PumpFacets:TRuneIntegratedFacetDrain;
    /// <summary>Explicitly enable one complete read-only child relation catalogue after a current adopted root pair.</summary>
    function EnableDetails:Boolean;
    /// <summary>Explicit passive V1 depth-two family, exclusive while tracked; default provider denies. No child mutation.</summary>
    function EnableDetailTree:Boolean;
    /// <summary>Explicit V2 family opt-in using the same root owner and a typed child selection lane. EnableDetailTree remains passive V1.</summary>
    function EnableDetailTreeV2:Boolean;
    /// <summary>Request ordinary detail-family disable and settle exact outstanding debt before release.</summary>
    function DisableDetailTree:Boolean;
    /// <summary>Drain current passive V1 or explicitly selected V2 family on posted owner turn.</summary>
    function PumpDetailTree:TRuneDetailTreeDrain;
    /// <summary>Return whether active detail family still tracks registration or retained custody.</summary>
    function DetailTreeTracking:Boolean;
    /// <summary>Return count of currently tracked nested mounted branches.</summary>
    function DetailTreeMountedCount:Integer;
    /// <summary>Return whether detail family has unresolved cleanup custody.</summary>
    function DetailTreeCleanupPending:Boolean;
    /// <summary>Posted/idle owner turn. Reads the provider at most once per actual delivered token; never Apply.</summary>
    function PumpDetails:TRuneIntegratedDetailDrain;
    /// <summary>Request exact existing child/pending cleanup, no new child read. False retains bounded cleanup debt.</summary>
    function CollapseDetail:Boolean;
    /// <summary>Explicitly settle/readback old child debt and disable the detail registry before root close.</summary>
    function DisableDetails:Boolean;
    /// <summary>Return whether depth-one detail lane still tracks native or local custody.</summary>
    function DetailTracking:Boolean;
    /// <summary>Return whether depth-one detail child is mounted.</summary>
    function DetailMounted:Boolean;
    /// <summary>Return retained detached mounted child header snapshot.</summary>
    function DetailChildHeader:TRuneHeaderSnapshot;
    /// <summary>Return retained detached mounted child body snapshot.</summary>
    function DetailChildBody:TRuneIntegratedBodyValue;
    /// <summary>Process one native offer on a posted owner turn. Never retries an action; inspect Outcome.</summary>
    function Pump(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
    /// <summary>Publish a complete already-authoritative fresh owner snapshot on a clean owner turn.
    /// No owner Apply, simulated native ingress or ordinary body writer. False retains exact unknown
    /// publication cleanup where necessary; inspect CleanupPending/RetryCleanup, never replay blindly.</summary>
    /// <remarks>Call only after the existing owner has lawfully changed its authoritative state, not as a second Apply. True is exact adopted readback or an exact unchanged pair; a fresh Drawn frame is independent.</remarks>
    function RefreshFromOwner:Boolean;
    /// <summary>Explicit owner-origin column width request on an idle owner turn. Actual native
    /// reservation then the existing single owner Apply and paired publication; no native hit or focus claim.
    /// Width is DIP, not physical pixels. Optional owner pixel policy normalizes before reservation.
    /// A proven exact normalized no-op performs no Apply.</summary>
    /// <remarks>Check raw DIP within owner bounds before lattice normalization. True is committed/published active, or a proven unchanged current pair. False is not proof of no effect; retain endpoints, inspect LastResult/CleanupPending, and never replay the setter to repair a lost reply. An early busy/callback denial may retain the prior LastResult.</remarks>
    function SetColumnWidth(const Column:TRuneTableKey;WidthDIP:Single):Boolean;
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
    /// <remarks>A successful width/refresh publication adopts the new pair; request/observe a real fresh frame separately. Do not fabricate focus or Drawn.</remarks>
    function ReadNativeReadiness(out Presented,Enabled:Boolean):Boolean;
    /// <summary>True if the local pair is adopted and no unresolved old transaction is retained. Native Drawn is checked independently.</summary>
    function Active:Boolean;
    /// <summary>Return whether an admitted receipt, external refresh or other retained lane is pending.</summary>
    function Pending:Boolean;
    /// <summary>Return whether unresolved local or native custody still needs settlement.</summary>
    function CleanupPending:Boolean;
    /// <summary>Return last observed root header effect and view disposition.</summary>
    property LastResult:TRuneHeaderResult read FLastResult;
    /// <summary>Operation context and original exception class only; no source values are copied into diagnostics.</summary>
    property LastFailure:string read FLastFailure;
    /// <summary>Return last transport status code, which alone is not owner effect proof.</summary>
    property LastStatus:Integer read FLastStatus;
    /// <summary>Post Pump to a later owner UI turn; do not execute source code in this event.</summary>
    property OnWake:TNotifyEvent read FOnWake write FOnWake;
  end;
/// <summary>Observational exact local C2 transport loss. Does not create native or owner authority.</summary>
function RuneIntegratedDetailTreeTransportLost(Registered,TransportCurrent:Boolean):Boolean;
/// <summary>Prepare a detached explicit owner-width proposal; optional owner pixel lattice
/// normalizes the raw DIP before validation, no-op comparison or receipt construction.
/// This helper creates no native reservation, input eligibility or source Apply authority.</summary>
function RuneIntegratedPrepareProgrammaticWidth(const State:TRuneHeaderSnapshot;
 const Column:TRuneTableKey;RawWidthDIP:Single;out Action:TRuneHeaderAction;out NoChange:Boolean):Boolean;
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
/// <summary>Checks the ordinary action route; paged Apply and Clear require the separate exact custodial paged receipt.</summary>
function RuneIntegratedHeldPagedMutationAllowed(const Action:TRuneHeaderAction;const Profile:TRuneIntegratedFilterProfile):Boolean;
/// <summary>Borrow the provider once after the caller's exact native/current owner proof. No callback, no Pump.
/// Actual natural return is latched in finally, even on provider exception. This helper is not transport authority.</summary>
function RuneIntegratedReadPagedProviderOnce(Provider:TRuneIntegratedGridProvider;var Lease:TRuneIntegratedPagedReadLease;
 const Native:TRuneIntegratedPagedState;const Parent:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;
 Observed:UInt64;out Page:TRuneIntegratedPagedPage):Boolean;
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
function TRuneIntegratedGridProvider.ReadFilterFacetPage(const Token:TRuneIntegratedPagedToken;const Parent:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;out Page:TRuneIntegratedPagedPage):Boolean;
begin Page:=Default(TRuneIntegratedPagedPage);Result:=False end;
function TRuneIntegratedGridProvider.SupportsPagedReceiptCustody:Boolean;
begin Result:=False end;
function TRuneIntegratedGridProvider.BeginPagedReceiptCustody(const Receipt:TRuneIntegratedReceipt;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):TRunePagedOwnerAdmission;
begin Result:=rpoDeniedNoHold end;
function TRuneIntegratedGridProvider.CompletePagedReceiptCustody(const Acked:TRuneIntegratedTransaction):Boolean;
begin Result:=False end;
procedure TRuneIntegratedGridWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin if (Operation=opRemove) and (FGrid<>nil) then FGrid.Lost(AComponent);inherited end;
function RuneIntegratedReadPagedProviderOnce(Provider:TRuneIntegratedGridProvider;var Lease:TRuneIntegratedPagedReadLease;
 const Native:TRuneIntegratedPagedState;const Parent:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;
 Observed:UInt64;out Page:TRuneIntegratedPagedPage):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;
begin
 Page:=Default(TRuneIntegratedPagedPage);Result:=False;
 if (Provider=nil)or(Provider.FThread<>ThreadNow)or(csDestroying in Provider.ComponentState)or RuneHostCallbackActive or not Lease.CanRead(Native)then Exit;
 // Clone before recording actual borrowed-call entry. Failed clone is not a provider invocation.
 H:=Parent.Clone;B:=Body.Clone;
 if not Provider.Current(Parent.Stamp)or not RuneIntegratedDetailReadWithinAge(Observed,DetailClockStamp,DetailClockFrequency)then Exit;
 if not Lease.BeforeRead(Native)then Exit;
 try Result:=Provider.ReadFilterFacetPage(Lease.Token,H,B,Page)
 finally Lease.AfterRead end
end;
constructor TRuneIntegratedGridController.Create(AOwner:TComponent);
begin FThread:=ThreadNow;inherited Create(AOwner);FWatch:=TRuneIntegratedGridWatch.Create(nil);FWatch.FGrid:=Self;
 FHeader:=TRuneTableHeaderController.Create(nil);FAdapter:=TRuneIntegratedProviderAdapter.Create(nil);FAdapter.FGrid:=Self;
 FDetailTreePort:=TRuneIntegratedDetailTreePort.Create;FDetailTreePort.FGrid:=Self;FDetailTreeLane:=TRuneIntegratedDetailTreeLane.Create(FDetailTreePort) end;
procedure TRuneIntegratedGridController.OwnerOnly;
begin if ThreadNow<>FThread then Bad('controller requires creating thread') end;
procedure TRuneIntegratedGridController.BeforeDestruction;
begin OwnerOnly;if FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or FBusy or FRegistered or FHeaderAttached or FHasReceipt or FRefreshAttempted or FProgrammaticAwait or FDebt or FDetailRegistered or FDetailHasToken or FDetailDebt or FFacetRegistered or FFacetHasToken or FFacetReadInFlight or FFacetDebt or FPagedRegistered or FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt or FDetailTreeRegistered or FDetailTreeStarting or((FDetailTreeLane<>nil)and FDetailTreeLane.Tracking)or((FDetailTreeV2Selection<>nil)and(FDetailTreeV2Selection.Tracking or(FDetailTreeV2Selection.MountCount<>0)))or((FDetailTreeV2Family<>nil)and FDetailTreeV2Family.Tracking)then Bad('close integrated grid and resolve exact cleanup before freeing');inherited end;
destructor TRuneIntegratedGridController.Destroy;
begin FDetailTreeV2Family.Free;FDetailTreeV2Family:=nil;FDetailTreeV2Selection.Free;FDetailTreeV2Selection:=nil;FDetailTreeV2LeafPort.Free;FDetailTreeV2LeafPort:=nil;FDetailTreeLane.Free;FDetailTreeLane:=nil;FDetailTreePort.Free;FDetailTreePort:=nil;FPagedChain.Free;FPagedChain:=nil; if FWatch<>nil then begin FWatch.FGrid:=nil;FWatch.Free end;FHeader.Free;FAdapter.Free;inherited end;
procedure TRuneIntegratedGridController.Lost(AComponent:TComponent);
begin if AComponent=FHost then FHost:=nil else if AComponent=FSource then FSource:=nil else Exit;FReady:=False;FDebt:=True;
 if FDetailRegistered then FDetailDebt:=True;if FFacetRegistered then FFacetDebt:=True;if FPagedRegistered then FPagedDebt:=True end;
function TRuneIntegratedGridController.Live:Boolean;
begin Result:=(ThreadNow=FThread) and FRegistered and (FHost<>nil) and (FSource<>nil) and (FSource.FBound=Self) and
 not (csDestroying in ComponentState) and not (csDestroying in FHost.ComponentState) and not (csDestroying in FSource.ComponentState) and
 FHost.IntegratedHeaderTransportCurrent(Self) end;
procedure TRuneIntegratedGridController.FlagFailure(const Where:string;E:TObject);
begin FLastFailure:=Where;if E<>nil then begin FLastFailure:=Where+' ('+string(E.ClassName)+')';if E is ERuneBridgeError then FLastStatus:=ERuneBridgeError(E).Status end end;
function TRuneIntegratedGridController.StatusOnce(const Request,Where:string;Attempt:TRuneIntegratedStatusAttempt):Boolean;
begin Result:=False;if CustodialNativeBlocked or not RuneIntegratedRecordStatusAttempt(Live,RuneHostCallbackActive,Attempt,FInstallAttempted,FAbortAttempted) then begin FlagFailure(Where+' unavailable');Exit end;
 try FLastStatus:=FHost.IntegratedHeaderStatus(Self,Request);Result:=FLastStatus=RUNE_OK;if not Result then FlagFailure(Where+' status')
 except FlagFailure(Where,ExceptObject) end
end;
function TRuneIntegratedGridController.TryRead(out State:TRuneIntegratedReadState):Boolean;
begin Result:=False;State:=Default(TRuneIntegratedReadState);if CustodialNativeBlocked or not Live or RuneHostCallbackActive then Exit;
 try State:=ReadRuneIntegratedState(FHost.IntegratedHeaderRead(Self,RuneIntegratedGetJson(FId)),FInlineB1);Result:=(State.Scope.Root=FId)
 except FlagFailure('get',ExceptObject) end end;
function TRuneIntegratedGridController.TryTransaction(out Tx:TRuneIntegratedTransaction):Boolean;
begin Result:=False;Tx:=Default(TRuneIntegratedTransaction);if CustodialNativeBlocked or not Live or not FHasReceipt or RuneHostCallbackActive then Exit;
 try Tx:=ReadRuneIntegratedTransaction(FHost.IntegratedHeaderRead(Self,RuneIntegratedReceiptJson(riroGet,FReceipt)),FInlineB1);Result:=Tx.MatchesReceipt(FReceipt)
 except FlagFailure('get_transaction',ExceptObject) end end;
function TRuneIntegratedGridController.TryPublication(out Pub:TRuneIntegratedPublication):Boolean;
begin Result:=False;Pub:=Default(TRuneIntegratedPublication);if CustodialNativeBlocked or not Live or not FPublication.Valid or RuneHostCallbackActive then Exit;
 try Pub:=ReadRuneIntegratedPublication(FHost.IntegratedHeaderRead(Self,RuneIntegratedPublicationJson(ripoGet,FPublication)));
 Result:=(Pub.Phase<>rippNone) and Pub.Identity.Matches(FPublication)
 except FlagFailure('get_publication',ExceptObject) end end;
function TRuneIntegratedGridController.TryAbsent:Boolean;
var S:TRuneIntegratedReadState;
begin Result:=False;
 // Absence is a cleanup proof only before any pair was published/possibly installed,
 // or after a positively read empty provisional registration was explicitly aborted.
 if CustodialNativeBlocked or not RuneIntegratedMayAcceptRegistrationAbsence(FHavePair,FPublication.Valid,FInstallAttempted,FAbortAttempted) or not Live or RuneHostCallbackActive then Exit;
 try S:=ReadRuneIntegratedState(FHost.IntegratedHeaderRead(Self,RuneIntegratedGetJson(FId)),FInlineB1);if S.Scope.Root<>FId then FlagFailure('get unrelated root')
 except on E:ERuneBridgeInputError do begin FLastStatus:=E.Status;Result:=E.Status=RUNE_BAD_TARGET;if Result then begin FNativeAbsent:=True;FReady:=False end else FlagFailure('get absence',E) end;
 else FlagFailure('get absence',ExceptObject) end end;
function TRuneIntegratedGridController.OwnScope(const State:TRuneIntegratedReadState):Boolean;
begin Result:=FScope.Valid and State.Scope.Matches(FScope) end;
function TRuneIntegratedGridController.CurrentOwner(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=CustodialOwnerProofAllowed and Live and FSource.Current(Expected) and Live end;
function TRuneIntegratedGridController.CurrentAdoptedHeader:Boolean;
var S,Fresh:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;Body:TRuneIntegratedBodyValue;BP:TRuneIntegratedBodyActionProfile;
begin
 Result:=False;if not CustodialOwnerProofAllowed or not FHavePair or not FHeader.Active then Exit;
 try
  S:=FHeader.Snapshot;Result:=S.Stamp.Matches(FPair.Header) and CurrentOwner(S.Stamp);
  if Result and FInlineB1 then Result:=ReadOwnerProfile(S,P) and
   RuneIntegratedB1HeaderMatches(S,S,P,FProfile,FiniteOtherProfileBytes);
  if Result and FBodyOptIn then Result:=FSource.ReadState(Fresh)and S.SameState(Fresh)and ReadOwnerBody(Fresh,Body)and
   FBody.SameContent(Body)and ReadOwnerBodyActionProfile(Fresh,Body,BP)and BP.Matches(FBodyProfile)
 except FlagFailure('current adopted owner',ExceptObject) end
end;
function TRuneIntegratedGridController.ReadOwnerBody(const Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue):Boolean;
begin Body:=Default(TRuneIntegratedBodyValue);Result:=False;if not CurrentOwner(Header.Stamp) then Exit;
 if not FSource.ReadBody(Header.Stamp,Body) or not CurrentOwner(Header.Stamp) then Exit;
 Body.ValidateFor(Header);Body:=Body.Clone;Result:=True end;
function ProfileHasFacets(const Profile:TRuneIntegratedFilterProfile):Boolean;
var I:Integer;
begin Result:=False;for I:=0 to High(Profile.Columns) do if Profile.Columns[I].DistinctValues.Present then Exit(True) end;
function ProfileHasPagedFacets(const Profile:TRuneIntegratedFilterProfile):Boolean;
var I:Integer;
begin Result:=False;for I:=0 to High(Profile.Columns) do if Profile.Columns[I].PagedValues.Present then Exit(True) end;
function TRuneIntegratedGridController.FiniteRetainedProfileBytes:Int64;
begin
 Result:=FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes+FPagedPolicy.FiniteAllocatedBytes;
 if FPagedChain<>nil then Inc(Result,FPagedChain.FinitePolicyAllocatedBytes)
end;
function TRuneIntegratedGridController.FiniteOtherProfileBytes(RefreshInput:Boolean):Int64;
begin
 // One of the live controller profiles is already the actual comparison argument.
 Result:=FPagedPolicy.FiniteAllocatedBytes+FFiniteReceiptExtra+RuneIntegratedFiniteReceiptBytes(FReceipt);
 if RefreshInput then Inc(Result,FProfile.FiniteAllocatedBytes)else Inc(Result,RuneIntegratedFiniteHeaderBytes(FRefreshHeader,FRefreshProfile));
 if FPagedChain<>nil then Inc(Result,FPagedChain.FinitePolicyAllocatedBytes)
end;
function TRuneIntegratedGridController.FiniteAdditionalReadbackBytes(const State:TRuneIntegratedReadState):Int64;
begin
 // The reserved receipt phases include the exact matching independently parsed
 // receipt in readback; not its separately re-encoded projected header string.
 if (FFiniteReceiptExtra>0)and State.Transaction.MatchesReceipt(FReceipt)then begin
  Result:=0;if State.ProjectedHeader<>''then Result:=Int64(Length(State.ProjectedHeader)+1)*SizeOf(Char)
 end else Result:=RuneIntegratedFiniteReadbackBytes(State)
end;
function TRuneIntegratedGridController.FinitePairOtherBytes(const State:TRuneIntegratedReadState;RefreshInput:Boolean):Int64;
begin
 Result:=FiniteOtherProfileBytes(RefreshInput);
 // The exact readback receipt was one named reserve slot. MatchesPair measures
 // its independently decoded actual bytes itself; replace that slot, never
 // discount the receipt or a differently identified live record.
 if (FFiniteReceiptExtra>0)and State.Transaction.MatchesReceipt(FReceipt)then
  Dec(Result,RuneIntegratedFiniteReceiptBytes(State.Transaction.Receipt))
end;
function TRuneIntegratedGridController.ReadOwnerProfile(const Header:TRuneHeaderSnapshot;
 out Profile:TRuneIntegratedFilterProfile):Boolean;
var FiniteBytes:Int64;
begin
 Profile:=Default(TRuneIntegratedFilterProfile);Result:=False;
 if not FInlineB1 or not CurrentOwner(Header.Stamp) then Exit;
 if not FSource.ReadInlineFilterProfile(Header.Clone,Profile) or not CurrentOwner(Header.Stamp) then Exit;
 Profile.ValidateFor(Header);
  // Existing active flat/B1 transport must never admit the held paged profile.
  if not Profile.Enabled or (not FPagedOptIn and ProfileHasPagedFacets(Profile)) or
   (not FFacetOptIn and ProfileHasFacets(Profile)) or (FPagedOptIn and ProfileHasFacets(Profile)) then Exit;
 FiniteBytes:=FiniteRetainedProfileBytes+FFiniteReceiptExtra+RuneIntegratedFiniteReceiptBytes(FReceipt)+Profile.FiniteAllocatedBytes+Profile.FiniteAllocatedBytes;
 if FiniteBytes>16*1024*1024 then Bad('finite civil borrowed/profile copy bound');
 Profile:=Profile.Clone;Result:=True
end;
function RuneIntegratedHeldPagedMutationAllowed(const Action:TRuneHeaderAction;const Profile:TRuneIntegratedFilterProfile):Boolean;
var P:TRuneIntegratedFilterColumnProfile;
begin
 Result:=True;if not (Action.Kind in [rhaApplyFilter,rhaClearFilter])then Exit;
 P:=Profile.ForColumn(Action.Column);Result:=not P.PagedValues.Present
end;
procedure TRuneIntegratedGridController.ValidateAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
begin
 if Action.Kind in [rhaApplyFilter,rhaClearFilter] then begin
  if not FInlineB1 then Bad('inline filter profile disabled');
  if not RuneIntegratedHeldPagedMutationAllowed(Action,FProfile)then begin
   // The matched native root receipt is mandatory even for Clear; never
   // accept a plain action or a detached witness as an independent writer.
   if not FPagedOptIn or not FPagedRegistered or not FHasReceipt or not FReceipt.HasPagedWitness or
    (RuneIntegratedB1ActionJson(Action)<>RuneIntegratedB1ActionJson(FReceipt.Action))then Bad('exact paged facet mutation witness required');
   ValidateRuneIntegratedPagedActionWitness(FReceipt.PagedWitness,Action,State,FProfile,FPagedChain,
    FRefreshProfile.FiniteAllocatedBytes+FPagedPolicy.FiniteAllocatedBytes+FFiniteReceiptExtra+
    RuneIntegratedFiniteHeaderRuleBytes(State,FProfile)+RuneIntegratedFiniteHeaderRuleBytes(FBefore,FProfile))
  end else if FHasReceipt and FReceipt.HasPagedWitness then Bad('paged witness on nonpaged column');
  ValidateRuneIntegratedFilterAction(Action,State,FProfile)
 end else ValidateRuneIntegratedAction(Action,State)
end;
function TRuneIntegratedGridController.CurrentB1Receipt(const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot):Boolean;
var P:TRuneIntegratedFilterProfile;R:TRuneIntegratedReadState;Fresh:TRuneHeaderSnapshot;FreshBody:TRuneIntegratedBodyValue;BP:TRuneIntegratedBodyActionProfile;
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
  not RuneIntegratedB1OwnerContentCurrent(State,Fresh,FProfile,P,FBody,FreshBody,FiniteOtherProfileBytes) then Exit;
 if FBodyOptIn and(not ReadOwnerBodyActionProfile(Fresh,FreshBody,BP)or not BP.Matches(FBodyProfile))then Exit;
 // Read actual executing pair/receipt, not an enabled or Drawn guess. The host callback has already returned.
 Result:=TryRead(R) and RuneIntegratedB1ExecutionMatches(R,FScope,FPair,FReceipt,State,FProfile,FBody,
  FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderBytes(Fresh,P)+RuneIntegratedFiniteHeaderRuleBytes(State,FProfile)+
  RuneIntegratedFiniteHeaderRuleBytes(FBefore,FProfile)) and CurrentOwner(State.Stamp);
 if Result and FBodyOptIn then Result:=R.BodyActionProfile.Matches(FBodyProfile);
 if Result and FReceipt.FacetWitness.Present then
  Result:=CurrentFacetWitness(Fresh) and CurrentOwner(State.Stamp);
 if Result and FReceipt.HasPagedWitness then
  Result:=CurrentPagedWitness(Fresh,P.FiniteAllocatedBytes+FiniteAdditionalReadbackBytes(R)+
   RuneIntegratedFiniteHeaderRuleBytes(State,FProfile)+RuneIntegratedFiniteHeaderRuleBytes(FBefore,FProfile)+
   RuneIntegratedFiniteHeaderRuleBytes(Fresh,FProfile)) and CurrentOwner(State.Stamp)
end;
function TRuneIntegratedGridController.CurrentPagedWitness(const Parent:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64):Boolean;
var S:TRuneIntegratedPagedState;R:TRuneIntegratedReadState;
begin
 Result:=False;
 if not PagedFacetLive or FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt or
  not FHasReceipt or not FReceipt.HasPagedWitness or(FPagedChain=nil)or
  not FPagedChainCatalogue.Matches(FReceipt.PagedWitness.Catalogue)or
  not FReceipt.PagedWitness.Catalogue.Scope.Matches(FScope)or
  not FReceipt.PagedWitness.Catalogue.Pair.Matches(FPair)then Exit;
 // Actual root actor pins its exact original acknowledged catalogue through
 // Finish ACK. No new provider read or visual-cache assumption.
 if not TryPagedFacetState(S)or not FPagedChain.AcknowledgedMatches(S)or
  not S.Catalogue.Matches(FReceipt.PagedWitness.Catalogue)then Exit;
 ValidateRuneIntegratedPagedActionWitness(FReceipt.PagedWitness,FReceipt.Action,Parent,FProfile,FPagedChain,FRefreshProfile.FiniteAllocatedBytes+FPagedPolicy.FiniteAllocatedBytes+FFiniteReceiptExtra+AdditionalFiniteOwnedBytes);
 Result:=TryPagedFacetState(S)and FPagedChain.AcknowledgedMatches(S)and
  S.Catalogue.Matches(FReceipt.PagedWitness.Catalogue)and TryRead(R)and
  RuneIntegratedB1ExecutionMatches(R,FScope,FPair,FReceipt,Parent,FProfile,FBody,FinitePairOtherBytes(R)+AdditionalFiniteOwnedBytes);
 if Result and FBodyOptIn then Result:=R.BodyActionProfile.Matches(FBodyProfile)
end;
function TRuneIntegratedGridController.IsCustodialPagedReceipt:Boolean;
begin Result:=FPagedCustodyOptIn and FHasReceipt and FReceipt.HasPagedWitness end;
function TRuneIntegratedGridController.CustodialNativeBlocked:Boolean;
begin
 Result:=FPagedCustodyLocalReleaseStarted or FPagedCustodyNoCallUnbound;if Result or not FPagedOwnerCustody.Active then Exit;
 Result:=FPagedOwnerCustody.LocalOnly or not FPagedCustodyTransportOpened or(FHost=nil);
 if not Result then Result:=FHost.IntegratedPagedOwnerAckKnown(Self,FReceipt.Serial)
end;
function TRuneIntegratedGridController.CustodialOwnerProofAllowed:Boolean;
begin
 Result:=FPagedOwnerCustody.OwnerProofAllowed(IsCustodialPagedReceipt,FPagedCustodyTransportOpened,
  FPagedCustodyAckAttempted or CustodialNativeBlocked,FPagedCustodyLocalReleaseStarted or FPagedCustodyNoCallUnbound)
end;
function TRuneIntegratedGridController.RetainedCustodialNoCall(const Tx:TRuneIntegratedTransaction):Boolean;
var R:TRuneIntegratedReadState;S:TRuneHeaderSnapshot;
begin
 Result:=False;
 if not IsCustodialPagedReceipt or not Live or not FHavePair or FApplyStarted or
  not FReceipt.Scope.Matches(FScope)or not FReceipt.Expected.Matches(FPair)or
  not RuneIntegratedPagedOwnerNoCallTransactionValid(Tx,FReceipt)then Exit;
 // Retained generic snapshot is detached and local-only; never ask the
 // external owner for Current/Profile/Body before a positive binding/settlement.
 S:=FHeader.Snapshot;
 if not S.Stamp.Matches(FPair.Header)or not TryRead(R)or not OwnScope(R)or
  not R.HasPair or R.Retired or R.SourceUncertain or not R.Actual.Matches(FPair)or
  not RuneIntegratedPagedOwnerNoCallTransactionValid(R.Transaction,FReceipt)or
  (R.Transaction.Phase<>Tx.Phase)or not RuneIntegratedB1MatchesPair(R,FScope,S,FProfile,FBody)then Exit;
 if Tx.Phase=ritTerminal then
  if not RuneIntegratedPagedOwnerTerminalMatches(Tx,R.Transaction)then Exit;
 Result:=not FBodyOptIn or R.BodyActionProfile.Matches(FBodyProfile)
end;
function TRuneIntegratedGridController.PrepareCustodialNoCallReceipt:Boolean;
var Tx:TRuneIntegratedTransaction;
begin
 Result:=False;
 if not IsCustodialPagedReceipt or FPagedOwnerCustody.Active or FPagedCustodyNoCallUnbound then Exit;
 FDispatchStarted:=True;
 try
  // No external admission hook was invoked (it requires an active local
  // model), no native Begin or source Apply, and no borrowed page/detail.
  if not Live or RuneHostCallbackActive or not FBusy or FExecuting or FApplyStarted or FMarked or
   FMarkAttempted or FPublishAttempted or FAdoptAttempted or FFinishAttempted or
   FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt or FDetailHasToken or FDetailDebt or FBodyHasReceipt or
   not TryTransaction(Tx)or not RetainedCustodialNoCall(Tx)then Exit;
  if not FPagedOwnerCustody.BeginAttempt(FReceipt)or not FHost.ArmIntegratedPagedOwnerReceipt(Self,FReceipt)then Exit;
  // Explicit known no-call admission only. No provider hook has been called.
  if not FPagedOwnerCustody.AdmissionReturned(rpoDeniedNoHold)or
   not FHost.ConfirmIntegratedPagedOwnerAdmission(Self,FReceipt,rpoDeniedNoHold)then Exit;
  FPagedCustodyTransportOpened:=True;FPagedOwnerCustody.DispatchReturned;Result:=True
 finally
  if not Result then HoldUnboundCustodialNoCall
 end
end;
procedure TRuneIntegratedGridController.HoldUnboundCustodialNoCall;
begin
 if FPagedCustodyNoCallUnbound then Exit;
 FPagedCustodyNoCallUnbound:=True; // sticky before any further call
 if FHost<>nil then FHost.HoldIntegratedPagedOwnerUnbound(Self,FReceipt.Serial)
end;
procedure TRuneIntegratedGridController.HoldCustodialDispatch;
var Held:Boolean;
begin
 if not FPagedOwnerCustody.Active then Exit;
 // Latch before any failure reporting or further read/status. Receipt and
 // owner borrow remain retained; no exceptional unwind is a natural return.
 FPagedOwnerCustody.DispatchUncertain;Held:=False;
 try
  if FHost<>nil then Held:=FHost.HoldIntegratedPagedOwnerDispatch(Self,FReceipt.Serial)
 finally
  // A failed/exceptional Host Arm cannot be inferred Armed from local Active.
  if not Held then HoldUnboundCustodialNoCall
 end
end;
function TRuneIntegratedGridController.BeginCustodialPagedReceipt:Boolean;
var Tx:TRuneIntegratedTransaction;R:TRuneIntegratedReadState;S:TRuneHeaderSnapshot;
 P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;A:TRunePagedOwnerAdmission;
 Native:TRuneIntegratedPagedState;Receipt:TRuneIntegratedReceipt;Armed:Boolean;
begin
 Result:=False;if not IsCustodialPagedReceipt then Exit(True);
 if FPagedOwnerCustody.Active or not Live or RuneHostCallbackActive or not FBusy or not FDispatchStarted or
  FExecuting or FApplyStarted or FMarked or not FHavePair or not PagedFacetLive or FPagedLease.HasToken or
  FPagedLease.InFlight or FPagedDebt or FDetailHasToken or FDetailDebt or FBodyHasReceipt or
  not FReceipt.Expected.Matches(FPair)or not FReceipt.Scope.Matches(FScope)or(FPagedChain=nil)or
  not FPagedChainCatalogue.Matches(FReceipt.PagedWitness.Catalogue)then Exit;
 // Exact claimed proof consumes only retained prior controller snapshots
 // and actual native state. No fresh external owner/provider call before hook.
 S:=FHeader.Snapshot;P:=FProfile.Clone;B:=FBody.Clone;Receipt:=ReadRuneIntegratedReceipt(FReceipt.ToJson,True);
 if not Receipt.Matches(FReceipt)then Exit;
 ValidateAction(Receipt.Action,S);
 if not TryTransaction(Tx)or(Tx.Phase<>ritClaimed)or Tx.HasEffect or Tx.HasActual or Tx.HasView or
  not TryRead(R)or not OwnScope(R)or not R.HasPair or R.Retired or R.SourceUncertain or
  not R.Actual.Matches(FPair)or not R.Transaction.MatchesReceipt(Receipt)or(R.Transaction.Phase<>ritClaimed)or
  not RuneIntegratedB1MatchesPair(R,FScope,S,P,B,FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderBytes(S,FProfile))or
  (FBodyOptIn and not R.BodyActionProfile.Matches(FBodyProfile))or
  not TryPagedFacetState(Native)or not FPagedChain.AcknowledgedMatches(Native)or
  not Native.Catalogue.Matches(Receipt.PagedWitness.Catalogue) then Exit;
 ValidateRuneIntegratedPagedActionWitness(Receipt.PagedWitness,Receipt.Action,S,P,FPagedChain,
  FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes+FPagedPolicy.FiniteAllocatedBytes+FFiniteReceiptExtra+
  FiniteAdditionalReadbackBytes(R)+RuneIntegratedFiniteHeaderRuleBytes(S,FProfile));
 if not FPagedOwnerCustody.BeginAttempt(Receipt)then begin HoldUnboundCustodialNoCall;Exit end;
 // Before any provider hook, actual Host Arm must positively succeed.
 // A false or exceptional Arm is not a native/local binding proof.
 Armed:=False;
 try
  Armed:=FHost.ArmIntegratedPagedOwnerReceipt(Self,Receipt)
 finally
  if not Armed then HoldUnboundCustodialNoCall
 end;
 if not Armed then Exit;
 A:=FSource.BeginPagedReceiptCustody(Receipt,S,P,B);
 if not FPagedOwnerCustody.AdmissionReturned(A)or(A=rpoUnknown)then Exit;
 if not Live or not FHost.ConfirmIntegratedPagedOwnerAdmission(Self,FReceipt,A)then Exit;
 FPagedCustodyTransportOpened:=True;Result:=A=rpoRetained
end;
function TRuneIntegratedGridController.ReleaseCustodialPagedReceipt(const Terminal:TRuneIntegratedTransaction;ExplicitRetry:Boolean):Boolean;
var Actual,ForProvider:TRuneIntegratedTransaction;Confirmed:Boolean;
begin
 Result:=False;
 if not IsCustodialPagedReceipt or not FPagedOwnerCustody.Active or CustodialNativeBlocked or
  not Live or RuneHostCallbackActive or not FPagedOwnerCustody.MatchesReceipt(Terminal.Receipt)then Exit;
 if FPagedCustodyAckAttempted then begin
  if not ExplicitRetry or not RuneIntegratedPagedOwnerTerminalMatches(FPagedCustodyExpectedAck,Terminal)then Exit
 end else begin
  // Retain typed expected terminal before ACK; lost response recovery never substitutes a new terminal.
  FPagedCustodyExpectedAck:=Terminal;FPagedCustodyAckAttempted:=True
 end;
 if not FHost.AckIntegratedPagedOwnerReceipt(Self,FPagedCustodyExpectedAck)then Exit;
 // Host independently latched positive status before any fallible copy.
 // Any exception here sees known host ACK, and no native fallback.
 if not FHost.ObserveIntegratedPagedOwnerAck(Self,FReceipt.Serial,Actual)or
  not RuneIntegratedPagedOwnerTerminalMatches(FPagedCustodyExpectedAck,Actual)or
  not FPagedOwnerCustody.ObserveAck(Actual)then Exit;
 if not Live then Exit;
 if FPagedOwnerCustody.BeginComplete(ForProvider)then begin
  Confirmed:=FSource.CompletePagedReceiptCustody(ForProvider);
  if not FPagedOwnerCustody.CompleteReturned(Confirmed)then Exit
 end;
 if not FPagedOwnerCustody.CanRelease or not Live then Exit;
 // Retain the local-only fence until all local receipt/chain reset has completed.
 // Even a local cleanup exception after Host clears its own latch cannot replay native ACK.
 FPagedCustodyLocalReleaseStarted:=True;
 if not FHost.ReleaseIntegratedPagedOwnerAck(Self,Actual)then Exit;
 if not FPagedOwnerCustody.Release then Bad('custodial paged local release changed');
 FPagedCustodyTransportOpened:=False;FPagedCustodyAckAttempted:=False;FPagedCustodyExpectedAck:=Default(TRuneIntegratedTransaction);
 Result:=True
end;
procedure TRuneIntegratedGridController.ResetReceipt;
begin if FPagedOwnerCustody.Active then Bad('custodial paged receipt still held');FHasReceipt:=False;FFiniteReceiptExtra:=0;FReceipt:=Default(TRuneIntegratedReceipt);FBefore:=Default(TRuneHeaderSnapshot);FDispatchStarted:=False;FExecuting:=False;FApplyStarted:=False;
 FMarkAttempted:=False;FMarked:=False;FPublishAttempted:=False;FAdoptAttempted:=False;FAdopted:=False;FFinishAttempted:=False;FRetireAttempted:=False;FEffect:=rheIndeterminate;FPagedCustodyLocalReleaseStarted:=False;FPagedCustodyNoCallUnbound:=False end;
procedure TRuneIntegratedGridController.CaptureEvent(Sender:TObject;const Event:TRuneHostEvent);
var R:TRuneIntegratedReceipt;BR:TRuneIntegratedBodyReceipt;D:TRuneBindingJson;IsBody:Boolean;ReceiptExtra:Int64;
begin
 OwnerOnly;if not RuneHostCallbackActive or not FReady or FBusy or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or FHasReceipt or FBodyHasReceipt or FDebt or FDetailTreeRegistered or FDetailTreeStarting or FDetailHasToken or FDetailDebt or FFacetReadInFlight or FPagedLease.InFlight or not Live or
 (Sender<>FHost) or (Event.ControlId<>FId) or (Event.Kind<>'table_header_offer') then Exit;
 try
  D:=TRuneBindingJson.Create(Event.Payload);try IsBody:=IsRuneIntegratedBodyReceiptValue(D.Root)finally D.Free end;
  if IsBody then begin
   if not FBodyOptIn then Exit;BR:=ReadRuneIntegratedBodyReceipt(Event.Payload);
   if not BR.Scope.Matches(FScope)or not BR.Expected.Matches(FPair)then Exit;
   ResetBodyReceipt;FBodyReceipt:=BR;
   if not FHost.BeginIntegratedHeaderReceipt(Self,BR.Serial)then begin ResetBodyReceipt;Exit end;
   FBodyHasReceipt:=True;FReady:=False;if Assigned(FOnWake)then FOnWake(Self);Exit
  end;
  R:=ReadRuneIntegratedReceipt(Event.Payload,FInlineB1);
  if (R.Origin<>rihroNative) or not R.Scope.Matches(FScope) or not R.Expected.Matches(FPair) then Exit;
  ReceiptExtra:=RuneIntegratedFiniteCustodyReserve(R,FPagedCustodyOptIn);
  if (ReceiptExtra>0)and(FiniteRetainedProfileBytes+RuneIntegratedFiniteReceiptBytes(R)+ReceiptExtra>4194304)then Exit;
  ResetReceipt;FReceipt:=R;FFiniteReceiptExtra:=ReceiptExtra; // reserve before exact host gate; cleanup does not requalify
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
 NewProfile:TRuneIntegratedFilterProfile;NewBodyProfile:TRuneIntegratedBodyActionProfile;FilterAction,WidthAction:Boolean;
begin Result:=False;
 if not FExecuting or not FHasReceipt or not FMarked or (FEffect=rheIndeterminate) or FPublishAttempted or
 not FReceipt.Expected.Header.Matches(Previous) or not FPair.Matches(FReceipt.Expected) then Exit;
 if not ReadOwnerBody(State,Body) then Exit;
 if (FEffect in [rheRejected,rheUnchanged]) and not FBody.SameContent(Body) then Exit;
 NewProfile:=Default(TRuneIntegratedFilterProfile);
 FilterAction:=FReceipt.Action.Kind in [rhaApplyFilter,rhaClearFilter];WidthAction:=FReceipt.Action.Kind=rhaSetWidth;
 if FInlineB1 then begin
  if not FBefore.Stamp.Matches(Previous) or not ReadOwnerProfile(State,NewProfile) then Exit;
  if FEffect in [rheRejected,rheUnchanged] then begin
   if not FBefore.SameState(State) or
    not RuneIntegratedB1HeaderMatches(FBefore,State,FProfile,NewProfile,FiniteOtherProfileBytes) then Exit
  end else ValidateRuneIntegratedB1HeaderTransition(FBefore,State,FProfile,NewProfile);
  if FilterAction then case FEffect of
   rheCommitted:ValidateRuneIntegratedFilterCommitContent(FReceipt.Action,FBefore,State,FProfile,NewProfile,Body);
   rheUnchanged:ValidateRuneIntegratedFilterUnchangedContent(FReceipt.Action,FBefore,State,FProfile,NewProfile,FBody,Body)
  end;
  Request:=RuneIntegratedB1PublishJson(FReceipt,State,NewProfile,Body,FiniteOtherProfileBytes+RuneIntegratedFiniteHeaderBytes(FBefore,FProfile))
 end else begin
  if FilterAction then Exit;
  Request:=RuneIntegratedPublishJson(FReceipt,State,Body)
 end;
 if WidthAction and(FEffect=rheCommitted)then begin
  if not FBefore.Stamp.Matches(Previous)then Exit;
  ValidateRuneIntegratedWidthCommitContent(FReceipt.Action,FBefore,State,FProfile,NewProfile,FBody,Body)
 end;
 if FBodyOptIn then begin
  if not ReadOwnerBodyActionProfile(State,Body,NewBodyProfile)then Exit;
  NewBodyProfile.ValidateTransition(FBodyProfile);
  if WidthAction and not NewBodyProfile.Matches(FBodyProfile)then Exit;
  if(FEffect in [rheRejected,rheUnchanged])and not NewBodyProfile.Matches(FBodyProfile)then Exit;
  Request:=RuneIntegratedD1PublishHeaderJson(FReceipt,State,NewProfile,NewBodyProfile,Body,FiniteOtherProfileBytes+RuneIntegratedFiniteHeaderBytes(FBefore,FProfile))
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
  if FiniteRetainedProfileBytes+NewProfile.FiniteAllocatedBytes+NewProfile.FiniteAllocatedBytes>16*1024*1024 then Bad('finite civil adopted profile copy bound');
  FProfile:=NewProfile.Clone
 end else if not R.MatchesPair(FScope,State,Body) then Exit;
 if FBodyOptIn then begin if not R.BodyActionProfile.Matches(NewBodyProfile)then Exit;FBodyProfile:=NewBodyProfile.Clone end
 else if R.BodyActionProfile.Present then Exit;
 FPair:=R.Actual;FBody:=R.Body.Clone;FHavePair:=True; // local adoption of actual native value, no ordinary body writer
 FAdoptAttempted:=True;StatusOnce(RuneIntegratedAdoptedJson(FReceipt,R.Actual),'adopted');
 FAdopted:=TryTransaction(Tx) and (Tx.Phase=ritAdopted) and Tx.HasEffect and (Tx.Effect=FEffect) and Tx.HasActual and Tx.Actual.Matches(FPair);
 Result:=FAdopted and CurrentOwner(State.Stamp)
end;
function TRuneIntegratedProviderAdapter.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=FGrid.CurrentOwner(Expected) end;
function TRuneIntegratedProviderAdapter.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=Default(TRuneHeaderSnapshot);Result:=FGrid.CustodialOwnerProofAllowed and FGrid.Live and FGrid.FSource.ReadState(State) and FGrid.Live end;
function TRuneIntegratedProviderAdapter.ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
 Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
begin Page:=Default(TRuneHeaderOptionPage);Result:=False end;
function TRuneIntegratedProviderAdapter.AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;
begin
 Result:=FGrid.Live and FGrid.FExecuting and FGrid.FHasReceipt and not FGrid.FApplyStarted and
 (((FGrid.FReceipt.Origin=rihroNative)and(Witness.Origin=rhoPresentedNative))or
  ((FGrid.FReceipt.Origin=rihroProgrammaticWidth)and(Witness.Origin=rhoExplicitProgrammatic)and(Action.Kind=rhaSetWidth))) and
 (Witness.Attachment=FGrid.FHeader.Attachment) and (Witness.Scope=FGrid.FScope.Lease) and
 (Witness.Generation=FGrid.FScope.DocumentGeneration) and (Witness.Serial=FGrid.FReceipt.Serial) and
 State.Stamp.Matches(FGrid.FReceipt.Expected.Header) and (RuneIntegratedB1ActionJson(Action)=RuneIntegratedB1ActionJson(FGrid.FReceipt.Action))and
 (not FGrid.IsCustodialPagedReceipt or FGrid.FPagedOwnerCustody.CanApply);
 if Result then begin
  FGrid.ValidateAction(Action,State);
  if Action.Kind in [rhaApplyFilter,rhaClearFilter] then Result:=FGrid.CurrentB1Receipt(Action,State)
  else if Action.Kind=rhaSetWidth then Result:=FGrid.CurrentWidthReceipt(State)
 end
end;
function TRuneIntegratedProviderAdapter.AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
 const State:TRuneHeaderSnapshot):Boolean;
begin Result:=FGrid.AcceptExternalRefresh(Previous,State) end;
function TRuneIntegratedProviderAdapter.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin FGrid.ValidateAction(Action,State);Result:=FGrid.Live and
 (not FGrid.IsCustodialPagedReceipt or FGrid.FPagedOwnerCustody.CanApply)and FGrid.FSource.CanApply(Action,State) and FGrid.Live end;
function TRuneIntegratedProviderAdapter.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=FGrid.Live and FGrid.FExecuting and not FGrid.FApplyStarted and
 (not FGrid.IsCustodialPagedReceipt or FGrid.FPagedOwnerCustody.CanApply)and FGrid.FSource.SettleAndDisarm(Action,State) and FGrid.Live end;
procedure TRuneIntegratedProviderAdapter.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
var Marked:Boolean;
begin
 if not FGrid.Live or not FGrid.FExecuting or FGrid.FApplyStarted then Bad('one exact source action required');
 if not FGrid.CurrentD1HeaderReceipt(BeforeState)then Bad('D1 body action profile changed before header Apply');
 if (Action.Kind in [rhaApplyFilter,rhaClearFilter]) and not FGrid.CurrentB1Receipt(Action,BeforeState) then
  Bad('exact current inline filter receipt unavailable');
 if (Action.Kind=rhaSetWidth)and not FGrid.CurrentWidthReceipt(BeforeState)then
  Bad('exact current width receipt unavailable');
 if FGrid.IsCustodialPagedReceipt and not FGrid.FPagedOwnerCustody.BeginApply then Bad('custodial paged owner receipt unavailable');
 FGrid.FApplyStarted:=True;
 try
  FGrid.FSource.Apply(Action,BeforeState,Reply); // sole owner side effect
  if FGrid.IsCustodialPagedReceipt and not FGrid.FPagedOwnerCustody.ApplyReturned then Bad('custodial paged owner return changed')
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
begin Result:=False;
 if CustodialNativeBlocked or(IsCustodialPagedReceipt and not FPagedOwnerCustody.Active)or(FPagedOwnerCustody.Active and FPagedCustodyAckAttempted)then Exit;
 if not TryTransaction(Tx) then Exit;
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
 if CustodialNativeBlocked or FPagedOwnerCustody.Active then Exit;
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
 if CustodialNativeBlocked or(FPagedOwnerCustody.Active and FPagedCustodyAckAttempted)then Exit(False);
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
function TRuneIntegratedGridController.ReleaseLocalReceipt(const Terminal:TRuneIntegratedTransaction;ExplicitRetry:Boolean):Boolean;
begin Result:=False;if not FHasReceipt or not Live or RuneHostCallbackActive or CustodialNativeBlocked then Exit;
 try
  if IsCustodialPagedReceipt and not FPagedOwnerCustody.Active then Exit;
  if FPagedOwnerCustody.Active then begin
   if not ReleaseCustodialPagedReceipt(Terminal,ExplicitRetry)then begin FlagFailure('custodial paged local completion held');Exit end
  end else if not FHost.EndIntegratedHeaderReceipt(Self,FReceipt.Serial) then begin FlagFailure('end local receipt mismatch');Exit end;
  ClearFacetPage;
  if FPagedRegistered then ResetPagedFacetChain; // exact native ACK and local custody, if any, succeeded first
  ResetReceipt;Result:=True
 except FlagFailure('end local receipt',ExceptObject) end
end;
function TRuneIntegratedGridController.EndReceiptFromRead(out Outcome:TRuneHeaderResult;ExplicitRetry:Boolean):Boolean;
var Tx:TRuneIntegratedTransaction;ReadyAfter,Custodial:Boolean;
begin Result:=False;Outcome.Effect:=FEffect;Outcome.View:=rhvCleanupPending;ReadyAfter:=False;
 if CustodialNativeBlocked then begin FDebt:=True;FReady:=False;Exit end;
 Custodial:=IsCustodialPagedReceipt;
 if Custodial and not FPagedOwnerCustody.Active then Exit;
 if Custodial and FPagedCustodyAckAttempted then begin
  // Exact lost native ACK cleanup only; do not obtain another provider proof,
  // RetireTransaction, substitute a different terminal, or replay source.
  if not ExplicitRetry then Exit;
  Tx:=FPagedCustodyExpectedAck;
  if not ReleaseLocalReceipt(Tx,True)then Exit;
  Outcome.Effect:=Tx.Effect;Outcome.View:=Tx.View;
  if Tx.View<>rhvRetired then ReadyAfter:=CurrentAdoptedHeader;
  FReady:=ReadyAfter and not FRetired;FDebt:=(Tx.View<>rhvRetired)and not FReady;
  if FDebt then Outcome.View:=rhvCleanupPending;
  Exit(True)
 end;
 if not TryTransaction(Tx) or (Tx.Phase<>ritTerminal) or not Tx.HasEffect or not Tx.HasView then Exit;
 if not FApplyStarted then Outcome.Effect:=rheRejected; // actual zero owner calls, even if native retirement records uncertainty
 case Tx.View of
 rhvPublished:begin
   if not FAdopted or not FHavePair or not Tx.HasActual or not Tx.Actual.Matches(FPair) or (Tx.Effect<>FEffect) then Exit;
   ReadyAfter:=CurrentAdoptedHeader;
   if not ReadyAfter then begin
    // Custodial exact terminal must not be acknowledged by the legacy RetireAt helper.
    // If current proof is lost, hold rather than infer native retirement.
    if Custodial or not RetireIdle then Exit;Outcome.View:=rhvRetired
   end else Outcome.View:=rhvPublished
 end;
 rhvCurrent:begin
   if FApplyStarted or (Tx.Effect<>rheRejected) then Exit;
   if Custodial then begin
    // No external owner proof before known negative ACK/local settlement.
    ReadyAfter:=RetainedCustodialNoCall(Tx);if not ReadyAfter then Exit;Outcome.View:=rhvCurrent
   end else begin
    ReadyAfter:=CurrentAdoptedHeader;
    if not ReadyAfter then begin if not RetireIdle then Exit;Outcome.View:=rhvRetired end else Outcome.View:=rhvCurrent
   end
 end;
 rhvRetired:begin if not ConfirmRetired then Exit;Outcome.View:=rhvRetired end;
 else Exit
 end;
 // Settle the existing header controller only after its Dispatch stack unwound.
 if FRetired and FHeaderAttached then begin
   if FHeader.Active then begin if not FHeader.Retire then Exit end
   else if FHeader.CleanupPending then begin if not FHeader.RetryCleanup then Exit end
 end;
 if not ReleaseLocalReceipt(Tx,ExplicitRetry) then begin Outcome.View:=rhvCleanupPending;Exit end;
 if Custodial and ReadyAfter then ReadyAfter:=CurrentAdoptedHeader; // local custody now positively released
 FReady:=ReadyAfter and not FRetired;FDebt:=Custodial and not FRetired and not FReady;
 if FDebt then Outcome.View:=rhvCleanupPending;
 Result:=True
end;
procedure TRuneIntegratedGridController.DetachLocal;
begin
 if FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or FHasReceipt or FBodyHasReceipt or FRefreshAttempted or FProgrammaticAwait or FHeaderAttached or FDetailRegistered or FDetailHasToken or FDetailDebt or FFacetRegistered or FFacetHasToken or FFacetReadInFlight or FFacetDebt or FPagedRegistered or FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt or FDetailTreeRegistered or FDetailTreeStarting or FDetailTreeLane.Tracking then Bad('local owner still bound');
 if FHost<>nil then begin FHost.UnregisterIntegratedHeaderTransport(Self);FHost.RemoveFreeNotification(FWatch) end
 else if FRegistered then Bad('lost host requires explicit old scope recovery');
 if FSource<>nil then begin FSource.RemoveFreeNotification(FWatch);FSource.FBound:=nil end;
 FHost:=nil;FSource:=nil;FRegistered:=False;FRegisterKnown:=False;FInstallAttempted:=False;FAbortAttempted:=False;FHavePair:=False;FReady:=False;FRetired:=False;FNativeAbsent:=False;FDebt:=False;
 FId:='';FScope:=Default(TRuneIntegratedScope);FExpectedBody:=Default(TRuneIntegratedBodyStamp);FPair:=Default(TRuneIntegratedPairStamp);
 FBody:=Default(TRuneIntegratedBodyValue);FPublication:=Default(TRuneIntegratedPublicationId);
 FInlineB1:=False;FFacetOptIn:=False;FPagedOptIn:=False;FBodyOptIn:=False;FPagedCustodyOptIn:=False;FBodyProfile:=Default(TRuneIntegratedBodyActionProfile);ResetBodyReceipt;FProfile:=Default(TRuneIntegratedFilterProfile);ClearFacetPage;ResetFacetToken;ResetPagedFacetToken;ResetPagedFacetChain;ResetReceipt;ResetExternalRefresh;ResetProgrammaticWidth
end;
function TRuneIntegratedGridController.CloseRegistered:Boolean;
begin Result:=False;
 if FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or FHasReceipt or FBodyHasReceipt or FRefreshAttempted or FProgrammaticAwait or not CloseDetailTreeCore or not ClosePagedFacetCore or not CloseFacetCore or not CloseDetailCore then Exit;
 if FHeaderAttached then begin if not FHeader.Close then Exit;FHeaderAttached:=False end;
 if FRegistered and not (FRetired or FNativeAbsent) then begin if not RetireIdle then Exit end;
 DetachLocal;Result:=True
end;
function TRuneIntegratedGridController.Attach(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
 const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,False,False,False,False) end;
function TRuneIntegratedGridController.AttachInlineFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,False,False,False) end;
function TRuneIntegratedGridController.AttachFacetFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,True,False,False) end;
function TRuneIntegratedGridController.AttachPagedFacetFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp;BodyActions:Boolean):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,False,True,BodyActions) end;
function TRuneIntegratedGridController.AttachCustodialPagedFacetFilters(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp;BodyActions:Boolean):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,True,False,True,BodyActions,True)end;
function TRuneIntegratedGridController.AttachBodyActions(Doc:TRuneHostController;const Id:string;
 Provider:TRuneIntegratedGridProvider;const ExistingBody:TRuneIntegratedBodyStamp;InlineFilters:Boolean):Boolean;
begin Result:=AttachInternal(Doc,Id,Provider,ExistingBody,InlineFilters,False,False,True)end;
function TRuneIntegratedGridController.BodyActionProfileSnapshot:TRuneIntegratedBodyActionProfile;
begin OwnerOnly;Result:=FBodyProfile.Clone end;
function TRuneIntegratedGridController.AttachInternal(Doc:TRuneHostController;const Id:string;Provider:TRuneIntegratedGridProvider;
 const ExistingBody:TRuneIntegratedBodyStamp;InlineB1,FacetOptIn,PagedOptIn,BodyOptIn:Boolean;CustodialPaged:Boolean):Boolean;
var S:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;R:TRuneIntegratedReadState;P:TRuneIntegratedPublication;Request:string;
 Profile:TRuneIntegratedFilterProfile;BodyProfile:TRuneIntegratedBodyActionProfile;
begin
 OwnerOnly;Result:=False;
 if FBusy or FRegistered or FDebt or RuneHostCallbackActive or (Doc=nil) or (Provider=nil) or
 (Provider.FBound<>nil) or (Provider.FThread<>FThread) or (csDestroying in ComponentState) or
 (csDestroying in Provider.ComponentState) or not ExistingBody.Valid or (Id='') then Bad('invalid integrated attachment');
 Request:=RuneIntegratedRegisterJson(Id,ExistingBody);FBusy:=True;FLastFailure:='';FLastStatus:=0;
 FInlineB1:=InlineB1;FFacetOptIn:=FacetOptIn;FPagedOptIn:=PagedOptIn;FBodyOptIn:=BodyOptIn;FPagedCustodyOptIn:=CustodialPaged;FProfile:=Default(TRuneIntegratedFilterProfile);
 FBodyProfile:=Default(TRuneIntegratedBodyActionProfile);Profile:=Default(TRuneIntegratedFilterProfile);ResetBodyReceipt;
 try
   try
     if FPagedCustodyOptIn then begin
      // Hold the local provider lifetime before the optional capability query.
      // Default deny before native registration; no source effect.
      FSource:=Provider;Provider.FBound:=Self;Provider.FreeNotification(FWatch);
      if not Provider.SupportsPagedReceiptCustody then Exit;
      if(FSource<>Provider)or(Provider.FBound<>Self)or(csDestroying in Provider.ComponentState)then Exit
     end;
     Doc.RegisterIntegratedHeaderTransport(Self,Id,CaptureEvent);FRegistered:=True;FHost:=Doc;FSource:=Provider;FId:=Id;
     Provider.FBound:=Self;Doc.FreeNotification(FWatch);if not FPagedCustodyOptIn then Provider.FreeNotification(FWatch);FExpectedBody:=ExistingBody;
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
      if FPagedOptIn then begin
       if not ProfileHasPagedFacets(Profile) or ProfileHasFacets(Profile) then Exit;
       // Reserve the exact same root receiver before installing a live pair.
       FHost.RegisterIntegratedPagedFacetTransport(Self,CapturePagedFacet);FPagedRegistered:=True
      end;
      Request:=RuneIntegratedB1InstallJson(FScope,ExistingBody,S,Profile,Body)
     end else Request:=RuneIntegratedInstallJson(FScope,ExistingBody,S,Body);
     if FBodyOptIn then begin
      if not ReadOwnerBodyActionProfile(S,Body,BodyProfile)then Exit;
      Request:=RuneIntegratedD1InstallJson(FScope,ExistingBody,S,Profile,BodyProfile,Body)
     end;
     StatusOnce(Request,'install_at',risaInstall);
     // One read of the issued exact publication and actual same-version values; never replay install.
     if not TryRead(R) or not OwnScope(R) or (R.Transaction.Phase<>ritNone) or (R.Publication.Phase<>rippPendingAdoption) or
       (R.Publication.Identity.Kind<>ripInstall) or not R.Publication.Identity.PriorBody.Matches(ExistingBody) or
       not R.Publication.Identity.Actual.Matches(R.Actual) then Exit;
     FPublication:=R.Publication.Identity;
     if not R.Actual.Body.SuccessorOf(ExistingBody) or not CurrentOwner(S.Stamp) then Exit;
     if FInlineB1 then begin
      if not RuneIntegratedB1MatchesPair(R,FScope,S,Profile,Body) then Exit;
      if FiniteRetainedProfileBytes+Profile.FiniteAllocatedBytes+Profile.FiniteAllocatedBytes>16*1024*1024 then Bad('finite civil install profile copy bound');
      FProfile:=Profile.Clone
     end else if not R.MatchesPair(FScope,S,Body) then Exit;
     if FBodyOptIn then begin if not R.BodyActionProfile.Matches(BodyProfile)then Exit;FBodyProfile:=BodyProfile.Clone end
     else if R.BodyActionProfile.Present then Exit;
     FPair:=R.Actual;FBody:=R.Body.Clone;FHavePair:=True;
     StatusOnce(RuneIntegratedPublicationJson(ripoAdopt,FPublication),'adopt_at');
     if not TryPublication(P) or (P.Phase<>rippAdopted) or not CurrentOwner(S.Stamp) then Exit;
     FReady:=True;FDebt:=False;Result:=True
   except FlagFailure('attach',ExceptObject) end
 finally
   if not Result and FRegistered then begin FReady:=False;FDebt:=True;
     try if CloseRegistered then FDebt:=False except FlagFailure('attach cleanup',ExceptObject) end
   end;
   if not FRegistered then begin
    if FPagedCustodyOptIn and(FSource<>nil)and(FSource.FBound=Self)then begin FSource.RemoveFreeNotification(FWatch);FSource.FBound:=nil;FSource:=nil end;
    FInlineB1:=False;FFacetOptIn:=False;FPagedOptIn:=False;FBodyOptIn:=False;FPagedCustodyOptIn:=False;FProfile:=Default(TRuneIntegratedFilterProfile);FBodyProfile:=Default(TRuneIntegratedBodyActionProfile)
   end;
   FBusy:=False
 end
end;
function TRuneIntegratedGridProvider.ReadBodyActionProfile(const State:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;
 out Profile:TRuneIntegratedBodyActionProfile):Boolean;
begin Profile:=Default(TRuneIntegratedBodyActionProfile);Result:=False end;
function TRuneIntegratedGridProvider.CanApplyBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;
begin Result:=False end;
function TRuneIntegratedGridProvider.SettleAndDisarmBody(const Action:TRuneIntegratedBodyAction;const State:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Profile:TRuneIntegratedBodyActionProfile):Boolean;
begin Result:=False end;
procedure TRuneIntegratedGridProvider.ApplyBody(const Action:TRuneIntegratedBodyAction;const BeforeState:TRuneHeaderSnapshot;
 const BeforeBody:TRuneIntegratedBodyValue;const BeforeProfile:TRuneIntegratedBodyActionProfile;out Reply:TRuneIntegratedBodyReply);
begin Reply.Effect:=rheRejected;Reply.Completion:=ribcCurrent end;

procedure TRuneIntegratedGridController.ResetBodyReceipt;
begin
 FBodyHasReceipt:=False;FBodyReceipt:=Default(TRuneIntegratedBodyReceipt);FBodyDispatchStarted:=False;
 FBodyApplyStarted:=False;FBodyReturned:=False;FBodyMarkAttempted:=False;FBodyMarked:=False;FBodyCompletionAttempted:=False;
 FBodyPublishAttempted:=False;FBodyAdoptAttempted:=False;FBodyAdopted:=False;FBodyFinishAttempted:=False;FBodyRetireAttempted:=False;
 FBodyEffect:=rheIndeterminate;FBodyHoldAttempted:=False
end;
function TRuneIntegratedGridController.ReadOwnerBodyActionProfile(const H:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue;
 out P:TRuneIntegratedBodyActionProfile):Boolean;
begin
 P:=Default(TRuneIntegratedBodyActionProfile);Result:=False;if not FBodyOptIn or not CurrentOwner(H.Stamp)then Exit;
 if not FSource.ReadBodyActionProfile(H.Clone,Body.Clone,P)or not CurrentOwner(H.Stamp)or not P.Present then Exit;
 P.ValidateFor(H,Body);P:=P.Clone;Result:=True
end;
function TRuneIntegratedGridController.TryBodyTransaction(out Tx:TRuneIntegratedBodyTransaction):Boolean;
begin
 Tx:=Default(TRuneIntegratedBodyTransaction);Result:=False;
 if not FBodyHasReceipt or not Live or RuneHostCallbackActive then Exit;
 try Tx:=ReadRuneIntegratedBodyTransaction(FHost.IntegratedHeaderRead(Self,RuneIntegratedBodyReceiptJson(ribroGet,FBodyReceipt)));
  Result:=(Tx.Phase<>ritNone)and Tx.Receipt.Matches(FBodyReceipt)
 except FlagFailure('D1 get body transaction',ExceptObject)end
end;
function TRuneIntegratedGridController.ReadBodyAfter(const Before:TRuneHeaderSnapshot;out Profile:TRuneIntegratedBodyActionProfile):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;P:TRuneIntegratedFilterProfile;
begin
 Result:=False;Profile:=Default(TRuneIntegratedBodyActionProfile);
 if not CurrentOwner(Before.Stamp)or not FSource.ReadState(H)or not H.SameState(Before)or
  not ReadOwnerBody(H,B)or not FBody.SameContent(B)then Exit;
 if FInlineB1 then begin
  if not ReadOwnerProfile(H,P) or not RuneIntegratedB1HeaderMatches(H,Before,P,FProfile,FiniteOtherProfileBytes)then Exit
 end;
 Result:=ReadOwnerBodyActionProfile(H,B,Profile)and CurrentOwner(H.Stamp)
end;
function TRuneIntegratedGridController.CurrentBodyExecution(out H:TRuneHeaderSnapshot):Boolean;
var P:TRuneIntegratedBodyActionProfile;R:TRuneIntegratedReadState;
begin
 Result:=False;H:=Default(TRuneHeaderSnapshot);
 if not FBodyHasReceipt or FHasReceipt or FBodyApplyStarted or not FBodyOptIn or not FHavePair or
  not FBodyReceipt.Expected.Matches(FPair)or not FBodyReceipt.Scope.Matches(FScope)or
  not DetailIdleForPagedOrBody or not PagedIdleForDetailOrBody then Exit;
 H:=FHeader.Snapshot;
 if not H.Stamp.Matches(FPair.Header)or not ReadBodyAfter(H,P)or not P.Matches(FBodyProfile)then Exit;
 FBodyProfile.ValidateAction(FBodyReceipt.Action,FBody);
 if not TryRead(R)or not OwnScope(R)or not R.Actual.Matches(FPair)or not R.BodyActionProfile.Matches(FBodyProfile)or
  not R.BodyTransaction.Receipt.Matches(FBodyReceipt)or(R.BodyTransaction.Phase<>ritExecuting)or
  R.BodyTransaction.HasEffect then Exit;
 if FInlineB1 then Result:=RuneIntegratedB1MatchesPair(R,FScope,H,FProfile,FBody,FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderRuleBytes(H,FProfile))
 else Result:=R.MatchesPair(FScope,H,FBody);
 Result:=Result and CurrentOwner(H.Stamp)
end;
function TRuneIntegratedGridController.CurrentD1HeaderReceipt(const H:TRuneHeaderSnapshot):Boolean;
var P:TRuneIntegratedBodyActionProfile;R:TRuneIntegratedReadState;
begin
 Result:=not FBodyOptIn;if Result then Exit;
 Result:=FHasReceipt and ReadBodyAfter(H,P)and P.Matches(FBodyProfile)and TryRead(R)and OwnScope(R)and
  R.Actual.Matches(FPair)and R.BodyActionProfile.Matches(FBodyProfile)and R.Transaction.MatchesReceipt(FReceipt)and
  (R.Transaction.Phase=ritExecuting)and not R.Transaction.HasEffect and CurrentOwner(H.Stamp);
 if Result then begin if FInlineB1 then Result:=RuneIntegratedB1MatchesPair(R,FScope,H,FProfile,FBody,
  FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderRuleBytes(H,FProfile)+RuneIntegratedFiniteHeaderRuleBytes(FBefore,FProfile))
  else Result:=R.MatchesPair(FScope,H,FBody)end
end;
function TRuneIntegratedGridController.MarkBodyEffectOnce(Effect:TRuneHeaderEffect):Boolean;
var Tx:TRuneIntegratedBodyTransaction;Request:string;
begin
 Result:=False;if FBodyMarkAttempted or not FBodyHasReceipt or not Live or RuneHostCallbackActive then Exit;
 if Effect=rheUnchanged then Effect:=rheIndeterminate;
 Request:=RuneIntegratedBodyMarkJson(FBodyReceipt,Effect);FBodyEffect:=Effect;FBodyMarkAttempted:=True;
 StatusOnce(Request,'D1 mark body effect');
 FBodyMarked:=TryBodyTransaction(Tx)and(Tx.Phase=ritExecuting)and Tx.HasEffect and(Tx.Effect=Effect);Result:=FBodyMarked
end;
function TRuneIntegratedGridController.CompleteBodyOnce(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedBodyActionProfile):Boolean;
var Tx:TRuneIntegratedBodyTransaction;Request:string;
begin
 Result:=False;if FBodyCompletionAttempted or not FBodyMarked or not P.Matches(FBodyProfile)or not Live then Exit;
 P.ValidateCurrent(FBodyReceipt.Action,FBodyEffect,FBody);
 Request:=RuneIntegratedD1CompleteCurrentJson(FBodyReceipt,FBodyEffect,H,FProfile,P,FBody);
 FBodyCompletionAttempted:=True;StatusOnce(Request,'D1 complete current');
 Result:=TryBodyTransaction(Tx)and Tx.Definite and(Tx.View=ribvCompletedCurrent)and(Tx.Effect=FBodyEffect)and Tx.Actual.Matches(FPair)
end;
function TRuneIntegratedGridController.PublishBodyOnce(const H:TRuneHeaderSnapshot;const P:TRuneIntegratedBodyActionProfile):Boolean;
var R:TRuneIntegratedReadState;Tx:TRuneIntegratedBodyTransaction;Request:string;Exact:Boolean;
begin
 Result:=False;if FBodyPublishAttempted or not FBodyMarked or(FBodyEffect<>rheCommitted)or not Live then Exit;
 FBodyProfile.ValidateSelectionCommit(FBodyReceipt.Action,P,FBody);
 Request:=RuneIntegratedD1PublishBodyJson(FBodyReceipt,H,FProfile,P,FBody);
 FBodyPublishAttempted:=True;StatusOnce(Request,'D1 publish body pair');
 // No predicted revision or replay. Actual native receipt, pair and detached source must agree.
 if not TryRead(R)or not OwnScope(R)or not R.Actual.Body.SuccessorOf(FBodyReceipt.Expected.Body)or
  not R.Actual.Header.Matches(FBodyReceipt.Expected.Header)or not R.BodyActionProfile.Matches(P)or
  not R.BodyTransaction.Receipt.Matches(FBodyReceipt)or(R.BodyTransaction.Phase<>ritPublished)or
  not R.BodyTransaction.HasActual or not R.BodyTransaction.Actual.Matches(R.Actual)or
  not R.BodyTransaction.HasEffect or(R.BodyTransaction.Effect<>rheCommitted)then Exit;
 if FInlineB1 then Exact:=RuneIntegratedB1MatchesPair(R,FScope,H,FProfile,FBody)else Exact:=R.MatchesPair(FScope,H,FBody);
 if not Exact or not CurrentOwner(H.Stamp)then Exit;
 FPair:=R.Actual;FBody:=R.Body.Clone;FBodyProfile:=P.Clone;
 Request:=RuneIntegratedBodyAdoptJson(FBodyReceipt,FPair);FBodyAdoptAttempted:=True;StatusOnce(Request,'D1 adopt body');
 FBodyAdopted:=TryBodyTransaction(Tx)and(Tx.Phase=ritAdopted)and Tx.HasActual and Tx.Actual.Matches(FPair);
 if not FBodyAdopted then Exit;
 FBodyFinishAttempted:=True;StatusOnce(RuneIntegratedBodyReceiptJson(ribroFinish,FBodyReceipt),'D1 finish body');
 Result:=TryBodyTransaction(Tx)and Tx.Definite and(Tx.View=ribvPublished)and Tx.Actual.Matches(FPair)
end;
function TRuneIntegratedGridController.FinishBodyTerminal(out Outcome:TRuneHeaderResult):Boolean;
var Tx:TRuneIntegratedBodyTransaction;R:TRuneIntegratedReadState;ReadyAfter:Boolean;
begin
 Result:=False;Outcome.Effect:=FBodyEffect;Outcome.View:=rhvCleanupPending;ReadyAfter:=False;
 if not TryBodyTransaction(Tx)or not Tx.Definite then Exit;
 case Tx.View of
 ribvCurrent:begin if FBodyApplyStarted or(Tx.Effect<>rheRejected)then Exit;ReadyAfter:=CurrentAdoptedHeader;Outcome.View:=rhvCurrent end;
 ribvCompletedCurrent:begin
  if not FBodyMarked or not FBodyCompletionAttempted or(Tx.Effect<>FBodyEffect)or
   not Tx.Actual.Matches(FPair)or(FBodyApplyStarted and not FBodyReturned)then Exit;
  ReadyAfter:=CurrentAdoptedHeader;Outcome.View:=rhvCurrent
 end;
 ribvPublished:begin
  if not FBodyAdopted or not FBodyMarked or(Tx.Effect<>rheCommitted)or not Tx.Actual.Matches(FPair)then Exit;
  ReadyAfter:=CurrentAdoptedHeader;Outcome.View:=rhvPublished
 end;
 ribvRetired:begin if not ConfirmRetired then Exit;Outcome.View:=rhvRetired end;
 else Exit
 end;
 if ReadyAfter then begin
  ReadyAfter:=TryRead(R)and OwnScope(R)and R.Actual.Matches(FPair)and R.BodyActionProfile.Matches(FBodyProfile)and R.Body.SameContent(FBody);
  if ReadyAfter then begin if FInlineB1 then ReadyAfter:=RuneIntegratedB1MatchesPair(R,FScope,FHeader.Snapshot,FProfile,FBody)
   else ReadyAfter:=R.MatchesPair(FScope,FHeader.Snapshot,FBody)end
 end;
 // Same root reservation. Host independently exact typed get/ACK; only then release local owner custody.
 if not FHost.EndIntegratedHeaderReceipt(Self,FBodyReceipt.Serial)then Exit;
 FLastBodyResult:=Tx;Outcome.Effect:=Tx.Effect;ResetBodyReceipt;
 if FPagedRegistered then ResetPagedFacetChain;
 FReady:=ReadyAfter and not FRetired;FDebt:=not FReady and not FRetired;Result:=True
end;
function TRuneIntegratedGridController.RetireBodyReceipt(ExplicitCleanup:Boolean):Boolean;
var Tx:TRuneIntegratedBodyTransaction;H:TRuneHeaderSnapshot;P:TRuneIntegratedBodyActionProfile;
begin
 Result:=False;if not TryBodyTransaction(Tx)then Exit;
 if Tx.Definite then Exit(True);
 if Tx.Phase in [ritOffered,ritClaimed]then begin
  if not FBodyRetireAttempted then begin FBodyRetireAttempted:=True;StatusOnce(RuneIntegratedBodyReceiptJson(ribroDecline,FBodyReceipt),'D1 decline body')end;
  Exit(TryBodyTransaction(Tx)and Tx.Definite)
 end;
 if (Tx.Phase=ritExecuting)and not FBodyApplyStarted then begin
  if not FBodyMarkAttempted then MarkBodyEffectOnce(rheRejected);
  H:=FHeader.Snapshot;
  if FBodyMarked and not FBodyCompletionAttempted and ReadBodyAfter(H,P)and P.Matches(FBodyProfile)then
    if CompleteBodyOnce(H,P)then Exit(True)
 end;
 if not ExplicitCleanup then begin
  if not FBodyHoldAttempted and(Tx.Phase in [ritExecuting,ritPublished,ritAdopted])then begin
   FBodyHoldAttempted:=True;StatusOnce(RuneIntegratedBodyReceiptJson(ribroHoldCleanup,FBodyReceipt),'D1 hold cleanup')
  end;Exit
 end;
 if Tx.Phase=ritTerminal then Exit(False); // indefinite terminal is never acknowledged/silently freed
 if not FBodyRetireAttempted then begin
  FBodyRetireAttempted:=True;StatusOnce(RuneIntegratedBodyReceiptJson(ribroRetire,FBodyReceipt),'D1 retire body')
 end;
 Result:=TryBodyTransaction(Tx)and Tx.Definite
end;
function TRuneIntegratedGridController.PumpBody(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
var Tx:TRuneIntegratedBodyTransaction;H,Fresh:TRuneHeaderSnapshot;P:TRuneIntegratedBodyActionProfile;Reply:TRuneIntegratedBodyReply;Owner:TRuneIntegratedGridProvider;Applied:Boolean;
begin
 Outcome.Effect:=rheIndeterminate;Outcome.View:=rhvCleanupPending;Result:=rigCleanupPending;
 if FBusy or RuneHostCallbackActive or not FBodyHasReceipt then Exit;
 FBusy:=True;
 try
  try
   if FBodyDispatchStarted then begin
    Applied:=FBodyApplyStarted;if FinishBodyTerminal(Outcome)then begin if Applied or(Outcome.Effect=rheCommitted)then Result:=rigDelivered else Result:=rigRejected end
    else begin FDebt:=True;FReady:=False end;Exit
   end;
   // Native old page ACK debt cannot be overtaken by body source effect.
   if FPagedRegistered and(FPagedLease.HasToken or FPagedDebt)then if PumpPagedFacetCore(True,False)=rifdCleanupPending then begin FDebt:=True;FReady:=False;Exit end;
   if FDetailHasToken or FDetailDebt or FFacetHasToken or FFacetDebt or FFacetReadInFlight or
    not DetailIdleForPagedOrBody or not PagedIdleForDetailOrBody then begin FBodyDispatchStarted:=True;RetireBodyReceipt(False)end
   else begin FBodyDispatchStarted:=True;
   if TryBodyTransaction(Tx)and(Tx.Phase=ritOffered)then begin
    StatusOnce(RuneIntegratedBodyReceiptJson(ribroClaim,FBodyReceipt),'D1 claim');
    if TryBodyTransaction(Tx)and(Tx.Phase=ritClaimed)then begin
     StatusOnce(RuneIntegratedBodyReceiptJson(ribroBegin,FBodyReceipt),'D1 begin');
     if CurrentBodyExecution(H)then begin
      Owner:=FSource;
      if Owner.CanApplyBody(FBodyReceipt.Action,H.Clone,FBody.Clone,FBodyProfile.Clone)and Live and(Owner=FSource)and
       Owner.SettleAndDisarmBody(FBodyReceipt.Action,H.Clone,FBody.Clone,FBodyProfile.Clone)and Live and(Owner=FSource)and
       CurrentBodyExecution(Fresh)and H.SameState(Fresh)then begin
       // Only actual owner side effect. Actual return latched even on exception; no replay.
       Reply.Effect:=rheIndeterminate;Reply.Completion:=ribcUnknown;FBodyApplyStarted:=True;
       try
        try Owner.ApplyBody(FBodyReceipt.Action,Fresh.Clone,FBody.Clone,FBodyProfile.Clone,Reply)
        except Reply.Effect:=rheIndeterminate;Reply.Completion:=ribcUnknown;FlagFailure('D1 actual owner exception',ExceptObject)end
       finally FBodyReturned:=True end;
       if Live and(Owner=FSource)and MarkBodyEffectOnce(Reply.Effect)and
        (Reply.Effect in [rheCommitted,rheRejected])and ReadBodyAfter(Fresh,P)then
        case Reply.Completion of
        ribcCurrent:CompleteBodyOnce(Fresh,P);
        ribcPublish:if Reply.Effect=rheCommitted then PublishBodyOnce(Fresh,P)
        end
      end
     end
    end
   end end
  except FlagFailure('D1 posted owner',ExceptObject)end;
  Applied:=FBodyApplyStarted;try
   if not FinishBodyTerminal(Outcome)then begin if RetireBodyReceipt(False)then FinishBodyTerminal(Outcome)end
  except FlagFailure('D1 terminal cleanup',ExceptObject)end;
  if FBodyHasReceipt then begin FDebt:=True;FReady:=False end
  else begin if Applied or(Outcome.Effect=rheCommitted)then Result:=rigDelivered else Result:=rigRejected end;
  FLastResult:=Outcome
 finally
  FBusy:=False;
  if FDetailRegistered and FDetailEnabled and FReady and not FHasReceipt and not FBodyHasReceipt and
    not FDetailPair.Matches(FPair)and Assigned(FOnWake)then try FOnWake(Self)except FlagFailure('D1 detail rebind wake',ExceptObject)end
 end
end;
function TRuneIntegratedGridController.DetailIdleForPagedOrBody:Boolean;
var S:TRuneIntegratedDetailRegistryRead;
begin
 Result:=False;
 if FDetailTreeRegistered or FDetailTreeStarting or FDetailTreeLane.Tracking or FDetailHasToken or FDetailDebt or FDetailMounted then Exit;
 if not FDetailRegistered then Exit(True);
 Result:=FDetailEnabled and FDetailPair.Matches(FPair)and(FDetailRegistry<>0)and TryDetailState(S)and
  S.MatchesBinding(FScope,FPair)and(S.RegistryIncarnation=FDetailRegistry)and
  not S.HasPending and not S.HasMounted and(not S.HasTerminal or S.TerminalAcknowledged)
end;
function TRuneIntegratedGridController.PagedIdleForDetailOrBody:Boolean;
var S:TRuneIntegratedPagedState;
begin
 Result:=False;
 if FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt then Exit;
 if not FPagedRegistered then Exit(True);
 Result:=TryPagedFacetState(S)and((not S.HasCatalogue)or S.Retired)and
  (S.PendingPhase=rippgNone)and(S.PublicationPhase=rippgpNone)and not S.HasTerminal
end;

function TRuneIntegratedGridController.Pump(out Outcome:TRuneHeaderResult):TRuneIntegratedGridDrain;
var Tx:TRuneIntegratedTransaction;W:TRuneHeaderIngress;R:TRuneHeaderReceipt;S:TRuneHeaderSnapshot;Delivered,WasMounted,Captured,Custodial,PostedNatural,DispatchInvoked,DispatchNatural:Boolean;D:TRuneIntegratedDetailDrain;F:TRuneIntegratedFacetDrain;
 C2:TRuneDetailTreeDrain;BeforeCount:Integer;
begin
 OwnerOnly;Outcome.Effect:=rheRejected;Outcome.View:=rhvCurrent;Result:=rigIdle;
 if FBusy or RuneHostCallbackActive then Exit(rigBusy);
 if CustodialNativeBlocked then begin FDebt:=True;FReady:=False;Outcome:=FLastResult;Outcome.View:=rhvCleanupPending;Exit(rigCleanupPending)end;
 if FDetailTreeRegistered or FDetailTreeLane.Tracking then begin
  if FHasReceipt or FBodyHasReceipt then begin FDebt:=True;Exit(rigCleanupPending)end;
  BeforeCount:=DetailTreeMountedCount;C2:=PumpDetailTree;Outcome.Effect:=rheIndeterminate;
  if C2=rdtdCleanupPending then Exit(rigCleanupPending);if C2=rdtdBusy then Exit(rigBusy);
  if(C2=rdtdDisabled)or FDetailTreeV2Changed or(BeforeCount<>DetailTreeMountedCount)then Exit(rigDetailChanged);Exit(rigIdle)
 end;
 if DetailTreeCleanupPending then begin Outcome.Effect:=rheIndeterminate;Exit(rigCleanupPending)end;
 if FBodyHasReceipt then Exit(PumpBody(Outcome));
 if not FHasReceipt then begin
  if FDebt or FRefreshAttempted or FProgrammaticAwait then Result:=rigCleanupPending
  else if FFacetHasToken or FFacetDebt then begin
   F:=PumpFacets;Outcome.Effect:=rheIndeterminate;
   if F=rifdCleanupPending then Result:=rigCleanupPending else if F=rifdTerminal then Result:=rigFacetChanged
  end
  else if FPagedRegistered then begin
   F:=PumpPagedFacets;Outcome.Effect:=rheIndeterminate;
   if F=rifdCleanupPending then Result:=rigCleanupPending else if F=rifdTerminal then Result:=rigFacetChanged;
   if(F<>rifdIdle)or not FDetailRegistered or not PagedIdleForDetailOrBody then Exit;
   WasMounted:=FDetailMounted;D:=PumpDetails;
   if D=riddCleanupPending then Result:=rigCleanupPending else if(D=riddTerminal)or((D=riddMounted)and not WasMounted)then Result:=rigDetailChanged
  end
  else if FDetailRegistered then begin
   WasMounted:=FDetailMounted;D:=PumpDetails;Outcome.Effect:=rheIndeterminate; // no root business receipt
   if D=riddCleanupPending then Result:=rigCleanupPending else if (D=riddTerminal) or ((D=riddMounted) and not WasMounted) then Result:=rigDetailChanged
  end;Exit
 end;
 if FDetailHasToken or FDetailDebt then begin FDebt:=True;Exit(rigCleanupPending) end; // mutual exclusion, never root Apply while a detail token owns the lane
 if FDispatchStarted then begin Outcome:=FLastResult;Exit(rigCleanupPending) end;
 FBusy:=True;Delivered:=False;Custodial:=IsCustodialPagedReceipt;PostedNatural:=False;DispatchInvoked:=False;DispatchNatural:=False;FLastFailure:='';FLastStatus:=0;
 try
   // An unrelated root offer may stale a facet read. Natural provider
   // lifetime and exact old read terminal must settle before root dispatch.
   if FFacetRegistered then begin
    try F:=PumpFacetCore(True,False) except FFacetDebt:=True;FlagFailure('settle facet before root',ExceptObject);F:=rifdCleanupPending end;
    if F=rifdCleanupPending then begin Outcome.View:=rhvCleanupPending;Exit(rigCleanupPending) end
   end;
   if FPagedRegistered and not Custodial then begin
    try F:=PumpPagedFacetCore(True,False) except FPagedDebt:=True;FlagFailure('settle paged facet before root',ExceptObject);F:=rifdCleanupPending end;
    if F=rifdCleanupPending then begin Outcome.View:=rhvCleanupPending;Exit(rigCleanupPending) end
   end;
   FDispatchStarted:=True;
   try
     if Live and TryTransaction(Tx) and (Tx.Phase=ritOffered) then begin
       StatusOnce(RuneIntegratedReceiptJson(riroClaim,FReceipt),'claim');
       if TryTransaction(Tx) and (Tx.Phase=ritClaimed) and BeginCustodialPagedReceipt then begin
         StatusOnce(RuneIntegratedReceiptJson(riroBegin,FReceipt),'begin');
         if TryTransaction(Tx) and (Tx.Phase=ritExecuting) then begin
           FExecuting:=True;S:=FHeader.Snapshot;ValidateAction(FReceipt.Action,S);
           if FInlineB1 or(FReceipt.Action.Kind=rhaSetWidth)then FBefore:=S.Clone;
           W.Origin:=rhoPresentedNative;
           if FReceipt.Origin=rihroProgrammaticWidth then W.Origin:=rhoExplicitProgrammatic;
           W.Attachment:=FHeader.Attachment;W.Scope:=FScope.Lease;
           W.Generation:=FScope.DocumentGeneration;W.Serial:=FReceipt.Serial;
           if W.Origin=rhoExplicitProgrammatic then Captured:=FHeader.CaptureProgrammatic(FReceipt.Action,W,R)
           else Captured:=FHeader.Capture(FReceipt.Action,W,R);
           if Captured then begin
             Delivered:=True;DispatchInvoked:=True;Outcome:=FHeader.Dispatch(R); // existing controller, one source Apply maximum
             DispatchNatural:=True;
             if Outcome.View=rhvPublished then FinishPublished
           end
         end
       end
     end;
     PostedNatural:=True
   except
     if Custodial then begin
      if FPagedOwnerCustody.Active then HoldCustodialDispatch
      else HoldUnboundCustodialNoCall
     end;
     FlagFailure('posted dispatch',ExceptObject)
   end;
   if Custodial then begin
    if FPagedOwnerCustody.Active then begin
     if PostedNatural and((DispatchInvoked and DispatchNatural)or(not DispatchInvoked and not FApplyStarted))then
      FPagedOwnerCustody.DispatchReturned
     else if not FPagedOwnerCustody.LocalOnly then HoldCustodialDispatch
    end else if not FPagedCustodyNoCallUnbound then begin
     // Known false pre-admission without external hook or dispatch. Learn only
     // the exact native no-call/old-pair proof or hold; never use old End.
     if DispatchInvoked or FExecuting or FApplyStarted then HoldUnboundCustodialNoCall
     else try PrepareCustodialNoCallReceipt except if not FPagedCustodyNoCallUnbound then HoldUnboundCustodialNoCall;FlagFailure('custodial no-call proof',ExceptObject)end
    end
   end;
   if not CustodialNativeBlocked then begin
    try
     if not EndReceiptFromRead(Outcome) then begin
      if not CustodialNativeBlocked and not(FPagedOwnerCustody.Active and FPagedCustodyAckAttempted)then
       if RetireTransaction(False) then EndReceiptFromRead(Outcome)
     end
    except FlagFailure('terminal readback/cleanup',ExceptObject) end
   end;
   if FHasReceipt then begin FDebt:=True;FReady:=False;Outcome.Effect:=FEffect;if not FApplyStarted then Outcome.Effect:=rheRejected;Outcome.View:=rhvCleanupPending end;
   FLastResult:=Outcome;
   if FHasReceipt or(Custodial and FDebt)then Result:=rigCleanupPending else if Delivered then Result:=rigDelivered else Result:=rigRejected
 finally FBusy:=False;
  if FDetailRegistered and FDetailEnabled and FReady and not FHasReceipt and not FDetailPair.Matches(FPair) and Assigned(FOnWake) then
   try FOnWake(Self) except FlagFailure('post detail rebind wake',ExceptObject) end
 end
end;
procedure TRuneIntegratedGridController.ResetExternalRefresh;
begin
 FRefreshAttempted:=False;FRefreshAdoptAttempted:=False;FRefreshPrior:=Default(TRuneIntegratedPairStamp);
 FRefreshPublication:=Default(TRuneIntegratedPublicationId);FRefreshHeader:=Default(TRuneHeaderSnapshot);
 FRefreshProfile:=Default(TRuneIntegratedFilterProfile);FRefreshBody:=Default(TRuneIntegratedBodyValue);
 FRefreshBodyProfile:=Default(TRuneIntegratedBodyActionProfile)
end;
procedure TRuneIntegratedGridController.ResetProgrammaticWidth;
begin FProgrammaticAwait:=False;FProgrammaticPrior:=Default(TRuneIntegratedPairStamp);
 FProgrammaticAction:=Default(TRuneHeaderAction)
end;
function TRuneIntegratedGridController.NativeProjectionMatches(const R:TRuneIntegratedReadState;
 const H:TRuneHeaderSnapshot;const P:TRuneIntegratedFilterProfile;const B:TRuneIntegratedBodyValue;
 const BP:TRuneIntegratedBodyActionProfile;AdditionalFiniteOwnedBytes:Int64):Boolean;
begin
 Result:=OwnScope(R)and R.HasPair and not R.Retired and not R.SourceUncertain;
 if Result then begin
  if FInlineB1 then Result:=RuneIntegratedB1MatchesPair(R,FScope,H,P,B,AdditionalFiniteOwnedBytes)
  else Result:=R.MatchesPair(FScope,H,B);
  if Result then begin
   if FBodyOptIn then Result:=R.BodyActionProfile.Matches(BP)
   else Result:=not R.BodyActionProfile.Present
  end
 end
end;
function TRuneIntegratedGridController.ReadCompleteOwner(out H:TRuneHeaderSnapshot;
 out P:TRuneIntegratedFilterProfile;out B:TRuneIntegratedBodyValue;out BP:TRuneIntegratedBodyActionProfile):Boolean;
var Fresh:TRuneHeaderSnapshot;
begin
 Result:=False;H:=Default(TRuneHeaderSnapshot);P:=Default(TRuneIntegratedFilterProfile);
 B:=Default(TRuneIntegratedBodyValue);BP:=Default(TRuneIntegratedBodyActionProfile);
 if not Live or RuneHostCallbackActive or not FSource.ReadState(H)or not Live then Exit;
 H.Validate;H:=H.Clone;
 if not CurrentOwner(H.Stamp)or not ReadOwnerBody(H,B)then Exit;
 if FInlineB1 and not ReadOwnerProfile(H,P)then Exit;
 if FBodyOptIn and not ReadOwnerBodyActionProfile(H,B,BP)then Exit;
 if not Live or not FSource.ReadState(Fresh)or not Live then Exit;
 Fresh.Validate;Result:=Fresh.SameState(H)and CurrentOwner(H.Stamp)
end;
function TRuneIntegratedGridController.CurrentFullOwnerPair:Boolean;
var H,S:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;
 BP:TRuneIntegratedBodyActionProfile;R:TRuneIntegratedReadState;
begin
 Result:=False;if not FHavePair or not FHeader.Active then Exit;S:=FHeader.Snapshot;
 Result:=ReadCompleteOwner(H,P,B,BP)and H.SameState(S)and B.SameContent(FBody)and
  TryRead(R)and R.Actual.Matches(FPair)and NativeProjectionMatches(R,H,P,B,BP,FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderBytes(S,FProfile));
 if Result and FInlineB1 then Result:=RuneIntegratedB1HeaderMatches(H,S,P,FProfile,FiniteOtherProfileBytes+FiniteAdditionalReadbackBytes(R));
 if Result and FBodyOptIn then Result:=BP.Matches(FBodyProfile)
end;
function TRuneIntegratedGridController.OwnerMutationIdle(const H:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64):Boolean;
var R:TRuneIntegratedReadState;FS:TRuneIntegratedFacetRegistryRead;
begin
 Result:=False;
 if not FReady or FDebt or FRefreshAttempted or FProgrammaticAwait or FHasReceipt or FBodyHasReceipt or
  FFacetHasToken or FFacetReadInFlight or FFacetDebt or not DetailIdleForPagedOrBody or not PagedIdleForDetailOrBody then Exit;
 if FFacetRegistered then begin
  if not TryFacetState(FS)or not FS.Scope.Matches(FScope)or not FS.Pair.Matches(FPair)or
    (FS.PendingPhase<>rifppNone)or(FS.PublicationPhase<>rifpubNone)or FS.HasTerminal then Exit
 end;
 Result:=TryRead(R)and R.Actual.Matches(FPair)and NativeProjectionMatches(R,H,FProfile,FBody,FBodyProfile,
  FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderRuleBytes(H,FProfile)+AdditionalFiniteOwnedBytes)and
  (R.Transaction.Phase in [ritNone,ritTerminal])and(R.BodyTransaction.Phase in [ritNone,ritTerminal])and
  (R.Publication.Phase<>rippPendingAdoption)
end;
function TRuneIntegratedGridController.RefreshCandidateCurrent(AdditionalFiniteOwnedBytes:Int64):Boolean;
var H:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;BP:TRuneIntegratedBodyActionProfile;
begin
 Result:=ReadCompleteOwner(H,P,B,BP)and H.SameState(FRefreshHeader)and B.SameContent(FRefreshBody);
 if Result and FInlineB1 then Result:=RuneIntegratedB1HeaderMatches(H,FRefreshHeader,P,FRefreshProfile,FiniteOtherProfileBytes(True)+AdditionalFiniteOwnedBytes);
 if Result and FBodyOptIn then Result:=BP.Matches(FRefreshBodyProfile)
end;
function TRuneIntegratedGridController.ExactRefreshPublication(const R:TRuneIntegratedReadState):Boolean;
var I:TRuneIntegratedPublicationId;
begin
 I:=R.Publication.Identity;
 Result:=FRefreshAttempted and I.Valid and(I.Kind=ripRefresh)and I.Scope.Matches(FScope)and
  I.PriorHasHeader and I.PriorHeader.Matches(FRefreshPrior.Header)and I.PriorBody.Matches(FRefreshPrior.Body)and
  I.Actual.Matches(R.Actual)and R.Actual.Body.SuccessorOf(FRefreshPrior.Body)and
  (R.Publication.Phase in [rippPendingAdoption,rippAdopted])and
  NativeProjectionMatches(R,FRefreshHeader,FRefreshProfile,FRefreshBody,FRefreshBodyProfile);
 if Result and FRefreshPublication.Valid then Result:=I.Matches(FRefreshPublication)
end;
function TRuneIntegratedGridController.AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
 const State:TRuneHeaderSnapshot):Boolean;
var R:TRuneIntegratedReadState;
begin
 // Called only inside the generic controller's bounded provider-read turn.
 // No FHeader observation/reentry, no native mutation, no source Apply.
 Result:=FBusy and FRefreshAttempted and FRefreshPublication.Valid and Previous.Matches(FRefreshPrior.Header)and
  State.SameState(FRefreshHeader)and TryRead(R)and ExactRefreshPublication(R)and
  (R.Publication.Phase=rippAdopted)and RefreshCandidateCurrent
end;
function TRuneIntegratedGridController.FinishExternalRefresh:Boolean;
var R:TRuneIntegratedReadState;Old:TRuneHeaderSnapshot;Actual:TRuneIntegratedPairStamp;
begin
 Result:=False;if not FRefreshAttempted or not Live or RuneHostCallbackActive or not TryRead(R)or not OwnScope(R)then Exit;
 Old:=FHeader.Snapshot;
 if not FRefreshPublication.Valid and not FRefreshAdoptAttempted and R.Actual.Matches(FRefreshPrior)and(R.Publication.Phase<>rippPendingAdoption)and
  NativeProjectionMatches(R,Old,FProfile,FBody,FBodyProfile)then begin
  // Actual old pair observed after the one synchronous refresh status; no new publication was issued.
  ResetExternalRefresh;FReady:=CurrentFullOwnerPair;FDebt:=not FReady;Exit
 end;
 if not ExactRefreshPublication(R)or not RefreshCandidateCurrent then Exit; // retain exact old debt, no guess
 FRefreshPublication:=R.Publication.Identity;Actual:=R.Actual;
 if R.Publication.Phase=rippPendingAdoption then begin
  if FRefreshAdoptAttempted then Exit;
  FRefreshAdoptAttempted:=True;StatusOnce(RuneIntegratedPublicationJson(ripoAdopt,FRefreshPublication),'adopt external refresh');
  if not TryRead(R)or not ExactRefreshPublication(R)or(R.Publication.Phase<>rippAdopted)then Exit
 end;
 if not FHeader.AdoptExternalRefresh(FHeader.Attachment,FRefreshPrior.Header,FRefreshHeader)then Exit;
 // Exact current native adopted readback and generic local authoritative snapshot are now both positive.
 FPair:=Actual;FBody:=FRefreshBody;FProfile:=FRefreshProfile;FBodyProfile:=FRefreshBodyProfile;
 FPublication:=FRefreshPublication;FHavePair:=True;ResetExternalRefresh;ClearFacetPage;
 if FPagedRegistered then ResetPagedFacetChain;
 FReady:=True;FDebt:=False;Result:=True
end;
function TRuneIntegratedGridController.RefreshFromOwner:Boolean;
var Old,H:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;
 BP:TRuneIntegratedBodyActionProfile;Request:string;RefreshOwned,OldRuleBytes,NewOwned:Int64;
begin
 OwnerOnly;Result:=False;if RuneHostCallbackActive or not Active then Exit;
 FBusy:=True;FLastFailure:='';FLastStatus:=0;
 try
  try
   Old:=FHeader.Snapshot;if not OwnerMutationIdle(Old)or not ReadCompleteOwner(H,P,B,BP)then Exit;
   if (H.Stamp.Source<>Old.Stamp.Source)or(H.Stamp.Columns<Old.Stamp.Columns)or
      (H.Stamp.Filters<Old.Stamp.Filters)or(H.Stamp.Order<Old.Stamp.Order)or(H.Stamp.Choices<Old.Stamp.Choices)then Exit;
   if FInlineB1 then ValidateRuneIntegratedB1HeaderTransition(Old,H,FProfile,P)
   else if H.Stamp.Matches(Old.Stamp)and not H.SameState(Old)then Exit;
   if FBodyOptIn then BP.ValidateTransition(FBodyProfile);
   if H.SameState(Old)and B.SameContent(FBody)and
      (not FInlineB1 or RuneIntegratedB1HeaderMatches(H,Old,P,FProfile,FiniteOtherProfileBytes))and
      (not FBodyOptIn or BP.Matches(FBodyProfile))then Exit(CurrentFullOwnerPair);
   OldRuleBytes:=RuneIntegratedFiniteHeaderRuleBytes(Old,FProfile);NewOwned:=RuneIntegratedFiniteHeaderBytes(H,P);
   // Old is a detached snapshot of the still-retained controller header; both
   // old rule vectors and all other retained profiles survive request encoding.
   if FBodyOptIn then Request:=RuneIntegratedD1RefreshJson(FScope,FPair,H,P,BP,B,FiniteRetainedProfileBytes+OldRuleBytes+OldRuleBytes)
   else if FInlineB1 then Request:=RuneIntegratedB1RefreshJson(FScope,FPair,H,P,B,FiniteRetainedProfileBytes+OldRuleBytes+OldRuleBytes)
   else Request:=RuneIntegratedRefreshJson(FScope,FPair,H,B);
   RefreshOwned:=0;
   if (FiniteRetainedProfileBytes>0)or(NewOwned>0)then begin
    // Actual UTF-16 Request and original H/P survive the detached refresh clone.
    RefreshOwned:=NewOwned+Int64(Length(Request)+1)*SizeOf(Char);
    if FiniteRetainedProfileBytes+OldRuleBytes+OldRuleBytes+RefreshOwned+NewOwned>16*1024*1024 then Bad('finite civil external refresh copy/request bound')
   end;
   FRefreshPrior:=FPair;FRefreshHeader:=H.Clone;FRefreshProfile:=P.Clone;FRefreshBody:=B.Clone;FRefreshBodyProfile:=BP.Clone;
   if not RefreshCandidateCurrent(RefreshOwned+OldRuleBytes+OldRuleBytes)or not OwnerMutationIdle(Old,RefreshOwned)then begin ResetExternalRefresh;Exit end;
   FReady:=False;FDebt:=True;FRefreshAttempted:=True;
   StatusOnce(Request,'external refresh_at'); // one CAS; only readback and exact adoption may follow
   // No later use of these independent source/request locals. FRefresh* owns the
   // detached candidate needed for terminal readback, not another source effect.
   Request:='';H:=Default(TRuneHeaderSnapshot);Old:=Default(TRuneHeaderSnapshot);P:=Default(TRuneIntegratedFilterProfile);
   B:=Default(TRuneIntegratedBodyValue);BP:=Default(TRuneIntegratedBodyActionProfile);
   Result:=FinishExternalRefresh
  except if not FRefreshAttempted then ResetExternalRefresh;FlagFailure('external owner refresh',ExceptObject)end
 finally
  FBusy:=False;
  if FDetailRegistered and FDetailEnabled and FReady and not FDetailPair.Matches(FPair)and Assigned(FOnWake)then
   try FOnWake(Self)except FlagFailure('external refresh detail rebind wake',ExceptObject)end
 end
end;
function TRuneIntegratedGridController.AcceptProgrammaticWidthReceipt(const ReceiptJson:string):Boolean;
var R:TRuneIntegratedReceipt;
begin
 Result:=False;if not FProgrammaticAwait or FHasReceipt then Exit;
 R:=ReadRuneIntegratedReceipt(ReceiptJson,FInlineB1);
 if (R.Origin<>rihroProgrammaticWidth)or not R.Scope.Matches(FScope)or
  not R.Expected.Matches(FProgrammaticPrior)or not R.Expected.Matches(FPair)or
  (RuneIntegratedB1ActionJson(R.Action)<>RuneIntegratedB1ActionJson(FProgrammaticAction))then Exit;
 ResetReceipt;FReceipt:=R;FHasReceipt:=True;FReady:=False;FDebt:=False;ResetProgrammaticWidth;Result:=True
end;
function TRuneIntegratedGridController.RecoverProgrammaticWidth:Boolean;
var ReceiptJson:string;
begin
 Result:=False;if not FProgrammaticAwait then Exit(True);
 if not Live or RuneHostCallbackActive then Exit;
 if FHost.RetryIntegratedHeaderProgrammaticReceipt(Self,ReceiptJson)then begin
  // Lost initial admission is cleanup-only; never later Apply an unobserved initial request.
  if not AcceptProgrammaticWidthReceipt(ReceiptJson)then Exit;
  FDispatchStarted:=True;FDebt:=True;Exit(True)
 end;
 if FHost.IntegratedHeaderProgrammaticPending(Self)then Exit;
 ResetProgrammaticWidth;FReady:=CurrentFullOwnerPair;FDebt:=not FReady;Result:=True
end;
function TRuneIntegratedGridController.CurrentWidthReceipt(const State:TRuneHeaderSnapshot):Boolean;
var H:TRuneHeaderSnapshot;P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;
 BP:TRuneIntegratedBodyActionProfile;R:TRuneIntegratedReadState;
begin
 Result:=FHasReceipt and FExecuting and(FReceipt.Action.Kind=rhaSetWidth)and
  FReceipt.Expected.Matches(FPair)and FBefore.SameState(State)and ReadCompleteOwner(H,P,B,BP)and
  H.SameState(State)and B.SameContent(FBody)and TryRead(R)and R.Actual.Matches(FPair)and
  R.Transaction.MatchesReceipt(FReceipt)and(R.Transaction.Phase=ritExecuting)and not R.Transaction.HasEffect and
  NativeProjectionMatches(R,H,P,B,BP,FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderBytes(State,FProfile));
 if Result and FInlineB1 then Result:=RuneIntegratedB1HeaderMatches(H,State,P,FProfile,FiniteOtherProfileBytes+FiniteAdditionalReadbackBytes(R));
 if Result and FBodyOptIn then Result:=BP.Matches(FBodyProfile)
end;
function RuneIntegratedPrepareProgrammaticWidth(const State:TRuneHeaderSnapshot;
 const Column:TRuneTableKey;RawWidthDIP:Single;out Action:TRuneHeaderAction;out NoChange:Boolean):Boolean;
var K:Integer;A:TRuneHeaderAction;
begin
 Result:=False;Action:=Default(TRuneHeaderAction);NoChange:=False;
 K:=State.ColumnIndex(Column);if K<0 then Exit;
 // The explicit external caller cannot use pixel clamping to cross the
 // authoritative raw DIP bounds; the shared helper supplies canonical lattice rounding.
 if (RawWidthDIP<State.Columns[K].MinWidth)or(RawWidthDIP>State.Columns[K].MaxWidth)then
  Bad('requested width outside owner bounds');
 A:=Default(TRuneHeaderAction);A.Kind:=rhaSetWidth;A.Column:=Column;
 A.Width:=RuneIntegratedNormalizeColumnWidth(State.Columns[K],RawWidthDIP);
 A.ValidateFor(State,Default(TRuneHeaderOptionPage));
 NoChange:=State.Columns[K].EffectiveWidth=A.Width;
 if not NoChange then ValidateRuneIntegratedAction(A,State);
 Action:=A;Result:=True
end;
function TRuneIntegratedGridController.SetColumnWidth(const Column:TRuneTableKey;WidthDIP:Single):Boolean;
var S,H:TRuneHeaderSnapshot;A:TRuneHeaderAction;P:TRuneIntegratedFilterProfile;B:TRuneIntegratedBodyValue;
 BP:TRuneIntegratedBodyActionProfile;R:TRuneIntegratedReadState;Request,ReceiptJson:string;Outcome:TRuneHeaderResult;
 Admitted,NoChange:Boolean;
begin
 OwnerOnly;Result:=False;if RuneHostCallbackActive or not Active then Exit;
 FBusy:=True;Admitted:=False;FLastFailure:='';FLastStatus:=0;
 FLastResult.Effect:=rheRejected;FLastResult.View:=rhvCurrent;
 try
  try
   S:=FHeader.Snapshot;if not OwnerMutationIdle(S)or not ReadCompleteOwner(H,P,B,BP)or
    not S.SameState(H)or not TryRead(R)or not R.Actual.Matches(FPair)or not NativeProjectionMatches(R,H,P,B,BP,
     FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderBytes(S,FProfile))then Exit;
   if FInlineB1 and not RuneIntegratedB1HeaderMatches(H,S,P,FProfile,FiniteOtherProfileBytes+FiniteAdditionalReadbackBytes(R))then Exit;
   if FBodyOptIn and not BP.Matches(FBodyProfile)then Exit;
   if not RuneIntegratedPrepareProgrammaticWidth(S,Column,WidthDIP,A,NoChange)then Exit;
   if NoChange then begin
    if CurrentFullOwnerPair then begin FLastResult.Effect:=rheUnchanged;Exit(True)end;
    Exit
   end;
   // A.Width is already exact canonical owner DIP; the entire receipt and source effect use that value.
   Request:=RuneIntegratedProgrammaticWidthJson(FScope,FPair,A);
   FProgrammaticPrior:=FPair;FProgrammaticAction:=A.Clone;FProgrammaticAwait:=True;FReady:=False;FDebt:=True;
   if FHost.BeginIntegratedHeaderProgrammaticReceipt(Self,Request,ReceiptJson)then
    Admitted:=AcceptProgrammaticWidthReceipt(ReceiptJson)
   else if not FHost.IntegratedHeaderProgrammaticPending(Self)then begin
    ResetProgrammaticWidth;FReady:=CurrentFullOwnerPair;FDebt:=not FReady
   end
  except FlagFailure('programmatic width reservation',ExceptObject)end;
  if FProgrammaticAwait then FLastResult.View:=rhvCleanupPending
 finally FBusy:=False end;
 if Admitted then begin
  Pump(Outcome);Result:=(Outcome.Effect=rheCommitted)and(Outcome.View=rhvPublished)and Active
 end
end;
function TRuneIntegratedGridController.RetryCleanup:Boolean;
var O:TRuneHeaderResult;
begin OwnerOnly;if FBusy or RuneHostCallbackActive then Exit(False);
 if CustodialNativeBlocked then begin FDebt:=True;FReady:=False;Exit(False)end;
 if FDetailTreeRegistered or FDetailTreeLane.Tracking then Exit(DisableDetailTree);
 if DetailTreeCleanupPending then Exit(False);
 if not IsCustodialPagedReceipt and not FRefreshAttempted and not FProgrammaticAwait and not FBodyHasReceipt and not FDebt and not FFacetDebt and not FFacetHasToken and not FPagedDebt and not FPagedLease.HasToken then begin if FDetailDebt then Exit(DisableDetails);Exit(not FHasReceipt) end;
 FBusy:=True;try Result:=False;
   try
     if IsCustodialPagedReceipt and not FPagedOwnerCustody.Active then
      if not PrepareCustodialNoCallReceipt then begin FDebt:=True;FReady:=False;Exit end;
     if FPagedOwnerCustody.Active and FPagedCustodyAckAttempted then begin
       if not EndReceiptFromRead(O,True)then Exit;
       FLastResult:=O;
       if FReady and not FRetired then Exit(True);
       Result:=CloseRegistered;if not Result then FDebt:=True;Exit
     end;
     if FProgrammaticAwait and not RecoverProgrammaticWidth then Exit;
     if FRefreshAttempted then begin
      FinishExternalRefresh;if FRefreshAttempted then Exit
     end;
     if FBodyHasReceipt and not FinishBodyTerminal(O)then begin if not RetireBodyReceipt(True)or not FinishBodyTerminal(O)then Exit end;
     if FPagedRegistered and not FPagedOwnerCustody.Active and (FPagedDebt or FPagedLease.HasToken or FHasReceipt) then
      if PumpPagedFacetCore(True,True)=rifdCleanupPending then Exit;
     if FFacetRegistered and not FPagedOwnerCustody.Active and (FFacetDebt or FFacetHasToken or FHasReceipt) then
      if PumpFacetCore(True,True)=rifdCleanupPending then Exit;
     if FHasReceipt then begin
       if not EndReceiptFromRead(O,True) then begin
         if CustodialNativeBlocked or(FPagedOwnerCustody.Active and FPagedCustodyAckAttempted)or
          not RetireTransaction(True)or not EndReceiptFromRead(O,True)then Exit
       end;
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
begin OwnerOnly;if RuneHostCallbackActive then Exit(False);
 if FBusy then begin
  if FDetailTreeStarting or FDetailTreeRegistered or FDetailTreeLane.Tracking then begin FDetailTreeCloseRequested:=True;FReady:=False;RequestDetailTreeClose end;
  Exit(False)
 end;
 if CustodialNativeBlocked then begin FDebt:=True;FReady:=False;Exit(False)end;
 FBusy:=True;FReady:=False;
 try Result:=False;
   try
     if IsCustodialPagedReceipt and not FPagedOwnerCustody.Active then
      if not PrepareCustodialNoCallReceipt then begin FDebt:=True;FReady:=False;Exit end;
     if FPagedOwnerCustody.Active and FPagedCustodyAckAttempted then begin
       if not EndReceiptFromRead(O,True)then Exit;
       FLastResult:=O;
       FReady:=False;
       Result:=CloseRegistered;if not Result then FDebt:=True;Exit
     end;
     if FProgrammaticAwait and not RecoverProgrammaticWidth then Exit;
     if FRefreshAttempted then begin
      FinishExternalRefresh;if FRefreshAttempted then Exit
     end;FReady:=False;
     if FBodyHasReceipt and not FinishBodyTerminal(O)then begin if not RetireBodyReceipt(True)or not FinishBodyTerminal(O)then begin FDebt:=True;Exit end end;FReady:=False;
     if FPagedRegistered and not FPagedOwnerCustody.Active and (FPagedDebt or FPagedLease.HasToken or FHasReceipt) then
      if PumpPagedFacetCore(True,True)=rifdCleanupPending then begin FDebt:=True;Exit end;
     if FFacetRegistered and not FPagedOwnerCustody.Active and (FFacetDebt or FFacetHasToken or FHasReceipt) then
      if PumpFacetCore(True,True)=rifdCleanupPending then begin FDebt:=True;Exit end;
     if FHasReceipt then begin FDispatchStarted:=True;
       if not EndReceiptFromRead(O,True) then begin
         if CustodialNativeBlocked or(FPagedOwnerCustody.Active and FPagedCustodyAckAttempted)or
          not RetireTransaction(True)or not EndReceiptFromRead(O,True)then begin FDebt:=True;Exit end
       end;
       FLastResult:=O;FReady:=False
     end;
     Result:=CloseRegistered;if not Result then FDebt:=True
   except FDebt:=True;FlagFailure('close',ExceptObject) end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.Active:Boolean;
begin OwnerOnly;Result:=not FPagedCustodyNoCallUnbound and not FPagedCustodyLocalReleaseStarted and not FPagedOwnerCustody.Active and not FBusy and not FDetailTreeRegistered and not FDetailTreeStarting and not FDetailTreeLane.Tracking and not DetailTreeCleanupPending and FReady and not FDebt and not FRefreshAttempted and not FProgrammaticAwait and not FDetailDebt and not FFacetDebt and not FFacetHasToken and not FFacetReadInFlight and not FPagedDebt and not FPagedLease.HasToken and not FPagedLease.InFlight and not FHasReceipt and not FBodyHasReceipt and FHavePair and not FRetired and Live and FHeader.Active end;
function TRuneIntegratedGridController.Pending:Boolean;
begin OwnerOnly;Result:=FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or DetailTreeCleanupPending or FRefreshAttempted or FProgrammaticAwait or FHasReceipt or FBodyHasReceipt or FFacetHasToken or FFacetReadInFlight or FFacetDebt or FPagedLease.HasToken or FPagedLease.InFlight or FPagedDebt or (FDetailHasToken and (not FDetailMounted or FDetailCloseRequested)) or FDetailDebt or
 (FDetailRegistered and FDetailEnabled and not FDetailPair.Matches(FPair)) end;
function TRuneIntegratedGridController.CleanupPending:Boolean;
begin OwnerOnly;Result:=FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active or FDebt or DetailTreeCleanupPending or FRefreshAttempted or FProgrammaticAwait or FFacetDebt or FPagedDebt or FDetailDebt or (FHeaderAttached and FHeader.CleanupPending) end;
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
 if FBodyOptIn then begin if not R.BodyActionProfile.Matches(FBodyProfile)then Exit end else if R.BodyActionProfile.Present then Exit;
 Presented:=R.Presented;Enabled:=R.Enabled;Result:=True
end;

// Facet reads have their own exact native token, not a root mutation
// or second provider connection. No provider I/O runs in a callback.
function TRuneIntegratedGridController.PagedFacetLive:Boolean;
begin Result:=not CustodialNativeBlocked and FPagedRegistered and FPagedOptIn and Live and FHost.IntegratedPagedFacetTransportCurrent(Self) end;
function TRuneIntegratedGridController.TryPagedFacetState(out State:TRuneIntegratedPagedState):Boolean;
begin
 Result:=False;State:=Default(TRuneIntegratedPagedState);
 if not PagedFacetLive or RuneHostCallbackActive or FPagedLease.InFlight then Exit;
 try State:=ReadRuneIntegratedPagedState(FHost.IntegratedPagedFacetRead(Self,RuneIntegratedPagedStateJson(FScope)));Result:=State.Scope.Matches(FScope)
 except FlagFailure('paged facet state',ExceptObject) end
end;
function TRuneIntegratedGridController.TryPagedFacetPage(const Publication:TRuneIntegratedPagedPublication;out Page:TRuneIntegratedPagedPage):Boolean;
var R:TRuneIntegratedPagedPageReply;
begin
 Result:=False;Page:=Default(TRuneIntegratedPagedPage);
 if not PagedFacetLive or RuneHostCallbackActive or FPagedLease.InFlight or not Publication.Valid then Exit;
 try
  R:=ReadRuneIntegratedPagedPage(FHost.IntegratedPagedFacetRead(Self,RuneIntegratedPagedPublicationJson(ripgPage,Publication)));
  if R.Publication.Matches(Publication)then begin Page:=R.Page.Clone;Result:=True end
 except FlagFailure('paged facet page',ExceptObject) end
end;
function TRuneIntegratedGridController.PagedFacetStatus(const Request,Where:string):Boolean;
begin
 Result:=False;
 if not PagedFacetLive or RuneHostCallbackActive or FPagedLease.InFlight then Exit;
 try FLastStatus:=FHost.IntegratedPagedFacetStatus(Self,Request);Result:=FLastStatus=RUNE_OK;if not Result then FlagFailure(Where+' status')
 except FlagFailure(Where,ExceptObject) end
end;
procedure TRuneIntegratedGridController.ResetPagedFacetToken;
begin
 if FPagedLease.HasToken or FPagedLease.InFlight then Bad('paged facet read not acknowledged');
 FPagedRawToken:='';FPagedObserved:=0;FPagedPolicy:=Default(TRuneIntegratedPagedValues);
 FPagedPublication:=Default(TRuneIntegratedPagedPublication);FPagedPage:=Default(TRuneIntegratedPagedPage);
 FPagedAckTerminal:=Default(TRuneIntegratedPagedTerminal);
 FPagedPageKnown:=False;FPagedCloseRequested:=False;FPagedCancelAttempted:=False;FPagedRejectAttempted:=False;FPagedAckAttempted:=False
end;
procedure TRuneIntegratedGridController.ResetPagedFacetChain;
begin
 if FPagedLease.InFlight then Bad('paged facet provider has not returned');
 FreeAndNil(FPagedChain);FPagedChainCatalogue:=Default(TRuneIntegratedPagedCatalogue)
end;
procedure TRuneIntegratedGridController.CapturePagedFacet(Sender:TObject;const Event:TRuneHostEvent);
var T:TRuneIntegratedPagedToken;P:TRuneIntegratedFilterColumnProfile;Captured:TRuneIntegratedPagedValues;Observed:UInt64;
begin
 OwnerOnly;
 if not RuneHostCallbackActive or FBusy or not FReady or FHasReceipt or FBodyHasReceipt or FDebt or FPagedDebt or FPagedLease.HasToken or
  FDetailHasToken or FDetailDebt or FFacetHasToken or FFacetDebt or not PagedFacetLive or
  (Sender<>FHost)or(Event.ControlId<>FId)or(Event.Kind<>'table_paged_filter_choices_load')then Exit;
 try
  Observed:=DetailClockStamp;T:=ReadRuneIntegratedPagedToken(Event.Payload);
  if not T.Catalogue.Scope.Matches(FScope)or not T.Catalogue.Pair.Matches(FPair)then Exit;
  P:=FProfile.ForColumn(T.Catalogue.Column);if not T.Catalogue.MatchesProfile(P.PagedValues)then Exit;
  if (P.PagedValues.Grouping=rhpgCivilDateYmdFinite)and
   (FiniteRetainedProfileBytes+P.PagedValues.FiniteAllocatedBytes+P.PagedValues.FiniteAllocatedBytes+P.PagedValues.FiniteEncodedBytes>4194304)then Exit;
  Captured:=P.PagedValues.Clone;
  ResetPagedFacetToken;FPagedRawToken:=Event.Payload;FPagedObserved:=Observed;FPagedPolicy:=Captured;
  if not FPagedLease.Capture(T)then begin ResetPagedFacetToken;Exit end;
  // Only the exact native callback may reserve this token; no Begin/provider work here.
  if not FHost.BeginIntegratedPagedFacetReceipt(Self,FPagedRawToken)then begin
   FPagedLease:=Default(TRuneIntegratedPagedReadLease);ResetPagedFacetToken;Exit
  end;
  if Assigned(FOnWake)then FOnWake(Self)
 except FPagedDebt:=FPagedLease.HasToken;FlagFailure('capture paged facet',ExceptObject) end
end;
function TRuneIntegratedGridController.FreshPagedFacetParent(out Parent:TRuneHeaderSnapshot;AdditionalFiniteOwnedBytes:Int64):Boolean;
var T:TRuneIntegratedPagedToken;I:Integer;P:TRuneIntegratedFilterColumnProjection;
begin
 Result:=False;Parent:=Default(TRuneHeaderSnapshot);
 if not FPagedLease.HasToken or FPagedLease.InFlight or not PagedFacetLive or not DetailIdleForPagedOrBody then Exit;
 T:=FPagedLease.Token;
 if not T.Catalogue.Scope.Matches(FScope)or not T.Catalogue.Pair.Matches(FPair)or not FreshDetailParent(Parent,True,AdditionalFiniteOwnedBytes)then Exit;
 I:=Parent.ColumnIndex(T.Catalogue.Column);if(I<0)or not Parent.Columns[I].Visible then Exit;
 P:=RuneIntegratedProjectFilter(Parent,FProfile,T.Catalogue.Column);
 Result:=P.PagedFacetAvailable and T.Catalogue.MatchesProfile(P.Profile.PagedValues)and
  FPagedPolicy.MatchesPolicy(P.Profile.PagedValues)and FPagedPolicy.MatchesChoices(P.Profile.PagedValues)and CurrentOwner(Parent.Stamp)
end;
function TRuneIntegratedGridController.FinishPagedFacetTerminal(const State:TRuneIntegratedPagedState;ExplicitCleanup:Boolean):Boolean;
var S:TRuneIntegratedPagedState;T:TRuneIntegratedPagedTerminal;LocalToken:TRuneIntegratedPagedToken;Request:string;
begin
 Result:=False;S:=State;if not FPagedLease.HasToken or FPagedLease.InFlight then Exit;LocalToken:=FPagedLease.Token;
 if S.HasTerminal and S.Terminal.Token.Matches(LocalToken)then T:=S.Terminal
 else if S.HasLastAck and S.LastAck.Token.Matches(LocalToken)then T:=S.LastAck else Exit;
 if not FPagedLease.CanAcceptTerminal(T)then Exit;
 if not S.Acknowledged(T)then begin
  // Exact terminal ACK is the sole repeatable readback on explicit cleanup; no Begin, Resolve or Adopt replay.
  if FPagedAckAttempted and not ExplicitCleanup then Exit;
  Request:=RuneIntegratedPagedAckJson(T);
  if not PagedFacetLive or RuneHostCallbackActive then Exit;
  FPagedAckTerminal:=T;FPagedAckAttempted:=True;PagedFacetStatus(Request,'paged facet ack');
  if not TryPagedFacetState(S)or not S.Acknowledged(T)then Exit
 end;
 // Positive cache history never counts as native Drawn or source authority.
 // Retired/closing catalogue is no new page admission; exact positive old ACK may settle the local borrow.
 if (FPagedChain<>nil)and FPagedChainCatalogue.Matches(LocalToken.Catalogue)then begin
  if T.Kind=rippgtResolved then begin
   if not S.Retired and not FPagedCloseRequested then begin
    if not FPagedPageKnown or not T.Publication.Matches(FPagedPublication)or
     not FPagedChain.AcceptAfterAck(S,T,FPagedPage,FPagedPolicy,FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes)then Exit
   end else ResetPagedFacetChain
  end else if not FPagedChain.AcceptNegativeAfterAck(S,T,FPagedPolicy,FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes)then begin
   if not (S.Retired or FPagedCloseRequested)then Exit;ResetPagedFacetChain
  end
 end;
 // Host independently verifies exact native ACK. Local lease is released only after the natural provider return, never from native status alone.
 if not FHost.EndIntegratedPagedFacetReceipt(Self,FPagedRawToken,T.ToJson)then Exit;
 if not FPagedLease.EndAfterAck(S,T)then Bad('paged facet local ACK changed');
 ResetPagedFacetToken;FPagedDebt:=False;Result:=True
end;
function TRuneIntegratedGridController.RecoverReplacedPagedFacetAck(const State:TRuneIntegratedPagedState;ExplicitCleanup:Boolean):Boolean;
begin
 Result:=False;
 if not ExplicitCleanup or not FPagedAckAttempted or not FPagedLease.CanAcceptTerminal(FPagedAckTerminal)or
  not RuneIntegratedPagedReplacementAckCandidate(State,FPagedAckTerminal)then Exit;
 // Old ACK is independent of the newly observed catalogue. Never adopt its page into this new session.
 // Host independently verifies the previously issued exact ACK against the bounded native tombstone.
 if not FHost.EndIntegratedPagedFacetReceipt(Self,FPagedRawToken,FPagedAckTerminal.ToJson,True)then Exit;
 FPagedLease:=Default(TRuneIntegratedPagedReadLease);ResetPagedFacetChain;ResetPagedFacetToken;FPagedDebt:=False;Result:=True
end;
function TRuneIntegratedGridController.PumpPagedFacetCore(CloseRequested,ExplicitCleanup:Boolean):TRuneIntegratedFacetDrain;
var S:TRuneIntegratedPagedState;T:TRuneIntegratedPagedToken;Parent,Fresh:TRuneHeaderSnapshot;
 Page,Actual:TRuneIntegratedPagedPage;Provider:TRuneIntegratedGridProvider;
 I:Integer;ReadOK,CancelThisTurn:Boolean;Request:string;
 function Debt:TRuneIntegratedFacetDrain;
 begin FPagedDebt:=True;Result:=rifdCleanupPending end;
 function CancelCurrent:Boolean;
 begin
  Result:=False;if CancelThisTurn or (FPagedCancelAttempted and not ExplicitCleanup)or FPagedLease.InFlight then Exit;
  Request:=RuneIntegratedPagedTokenJson(ripgCancel,T);
  if not PagedFacetLive or RuneHostCallbackActive then Exit;
  CancelThisTurn:=True;FPagedCancelAttempted:=True;
  PagedFacetStatus(Request,'paged facet cancel');Result:=True
 end;
begin
 Result:=rifdIdle;if not FPagedRegistered then Exit;
 if not PagedFacetLive or RuneHostCallbackActive or FPagedLease.InFlight then Exit(Debt);
 if not FPagedLease.HasToken and not FHost.RetryIntegratedPagedFacetIgnored(Self,ExplicitCleanup)then Exit(Debt);
 if (CloseRequested or FHasReceipt)and FPagedLease.HasToken then FPagedCloseRequested:=True;
 CancelThisTurn:=False;
 for I:=1 to 12 do begin
  if not TryPagedFacetState(S)then Exit(Debt);
  if not FPagedLease.HasToken then begin
   if(S.PendingPhase<>rippgNone)or(S.PublicationPhase<>rippgpNone)or S.HasTerminal then Exit(Debt);
   if S.Retired or (not S.HasCatalogue)then ResetPagedFacetChain;
   FPagedDebt:=False;Exit(rifdIdle)
  end;
  T:=FPagedLease.Token;
  if (S.HasTerminal and S.Terminal.Token.Matches(T))or(S.HasLastAck and S.LastAck.Token.Matches(T))then begin
   if FinishPagedFacetTerminal(S,ExplicitCleanup)then Exit(rifdTerminal)else Exit(Debt)
  end;
  if S.Retired or not RuneIntegratedDetailReadWithinAge(FPagedObserved,DetailClockStamp,DetailClockFrequency)then FPagedCloseRequested:=True;
  if S.MatchesPending(T)then begin
   if FPagedCloseRequested or (S.PendingPhase=rippgRetiring)then begin if not CancelCurrent then Exit(Debt);Continue end;
   // Earlier turn-local recheck/request is finished; neither is used in the
   // next exact parent proof, which obtains a new Parent through an out argument.
   Fresh:=Default(TRuneHeaderSnapshot);Request:='';
   if not FreshPagedFacetParent(Parent)or not TryPagedFacetState(S)or not S.MatchesPending(T)or S.Retired then begin FPagedCloseRequested:=True;Continue end;
   if S.PendingPhase=rippgIssued then begin
    Request:=RuneIntegratedPagedTokenJson(ripgBegin,T);
    if not PagedFacetLive or RuneHostCallbackActive then Exit(Debt);
    if not FPagedLease.BeforeBegin(S)then begin FPagedCloseRequested:=True;Continue end;
    PagedFacetStatus(Request,'paged facet begin');Continue
   end;
   if S.PendingPhase<>rippgBegun then Exit(Debt);
   if FPagedLease.ReadAttempted then begin
    // A failed/lost status cannot replay a provider or Resolve. Terminate the exact read.
    if not CancelCurrent then Exit(Debt);Continue
   end;
   if not RuneIntegratedDetailReadWithinAge(FPagedObserved,DetailClockStamp,DetailClockFrequency)then begin FPagedCloseRequested:=True;Continue end;
   if (FPagedChain=nil)or not FPagedChainCatalogue.Matches(T.Catalogue)then begin
    ResetPagedFacetChain;FPagedChain:=TRuneIntegratedPagedChain.Create;FPagedChainCatalogue:=T.Catalogue
   end;
   try FPagedChain.ValidateRequest(T,FPagedPolicy,FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes)
   except FPagedCloseRequested:=True;FlagFailure('paged facet request before provider',ExceptObject);Continue end;
   Provider:=FSource;Page:=Default(TRuneIntegratedPagedPage);ReadOK:=False;
   try ReadOK:=RuneIntegratedReadPagedProviderOnce(Provider,FPagedLease,S,Parent,FBody,FPagedObserved,Page)
   except FlagFailure('paged facet provider',ExceptObject) end;
   if not FPagedLease.ReadAttempted then begin FPagedCloseRequested:=True;Continue end;
   if not FPagedLease.Returned or FPagedLease.InFlight then Exit(Debt);
   if not Live or (Provider<>FSource)or not FreshPagedFacetParent(Fresh,RuneIntegratedFiniteHeaderRuleBytes(Parent,FProfile))or not Parent.SameState(Fresh)or
    not TryPagedFacetState(S)or not S.MatchesPending(T)or(S.PendingPhase<>rippgBegun)or S.Retired then begin FPagedCloseRequested:=True;Continue end;
   if not RuneIntegratedDetailReadWithinAge(FPagedObserved,DetailClockStamp,DetailClockFrequency)then begin FPagedCloseRequested:=True;Continue end;
   if ReadOK then try FPagedChain.ValidatePage(T,Page,FPagedPolicy,FProfile.FiniteAllocatedBytes+FRefreshProfile.FiniteAllocatedBytes);FPagedPage:=Page.Clone;FPagedPageKnown:=True
    except ReadOK:=False;FlagFailure('paged facet invalid provider page',ExceptObject) end;
   if not ReadOK then begin
    if FPagedRejectAttempted then Exit(Debt);
    Request:=RuneIntegratedPagedTokenJson(ripgReject,T);if not PagedFacetLive or RuneHostCallbackActive then Exit(Debt);
    FPagedRejectAttempted:=True;PagedFacetStatus(Request,'paged facet reject');Continue
   end;
   Request:=RuneIntegratedPagedResolveJson(T,FPagedPage,FPagedPolicy);if not PagedFacetLive or RuneHostCallbackActive then Exit(Debt);
   if not FPagedLease.BeforeResolve(S)then Exit(Debt);
   PagedFacetStatus(Request,'paged facet resolve');Continue
  end;
  if(S.PublicationPhase=rippgpPendingAdoption)and S.Publication.Token.Matches(T)then begin
   if FPagedCloseRequested or not FPagedPageKnown then begin if not CancelCurrent then Exit(Debt);Continue end;
   if not FPagedLease.LearnPublication(S)then Exit(Debt);FPagedPublication:=S.Publication;
   Fresh:=Default(TRuneHeaderSnapshot);Request:='';
   if not TryPagedFacetPage(FPagedPublication,Actual)or not Actual.Matches(FPagedPage)or
    not FreshPagedFacetParent(Parent)or not TryPagedFacetState(S)or(S.PublicationPhase<>rippgpPendingAdoption)or
    not S.Publication.Matches(FPagedPublication)or not RuneIntegratedDetailReadWithinAge(FPagedObserved,DetailClockStamp,DetailClockFrequency)then begin
     FPagedCloseRequested:=True;Continue
    end;
   Request:=RuneIntegratedPagedPublicationJson(ripgAdopt,FPagedPublication);
   if not PagedFacetLive or RuneHostCallbackActive then Exit(Debt);
   if not FPagedLease.BeforeAdopt(S)then begin FPagedCloseRequested:=True;Continue end;
   PagedFacetStatus(Request,'paged facet adopt');Continue
  end;
  if RecoverReplacedPagedFacetAck(S,ExplicitCleanup)then Exit(rifdTerminal);
  // No exact pending/publication/terminal proof: never infer undelivered or settled.
  Exit(Debt)
 end;
 Result:=Debt
end;
function TRuneIntegratedGridController.ClosePagedFacetCore:Boolean;
var S:TRuneIntegratedPagedState;R:TRuneIntegratedReadState;
begin
 Result:=False;if not FPagedRegistered then Exit(not FPagedLease.HasToken and not FPagedDebt);
 if not PagedFacetLive or RuneHostCallbackActive or FPagedLease.InFlight or FHasReceipt or FBodyHasReceipt then Exit;
 if FPagedLease.HasToken then begin if PumpPagedFacetCore(True,True)=rifdCleanupPending then Exit;if FPagedLease.HasToken then Exit end;
 if not FHost.RetryIntegratedPagedFacetIgnored(Self,True)or not TryRead(R)or not OwnScope(R)then Exit;
 if R.HasPair then begin
  if not TryPagedFacetState(S)or(S.PendingPhase<>rippgNone)or(S.PublicationPhase<>rippgpNone)or S.HasTerminal or
   (FDetailRegistered and S.HasCatalogue and not S.Retired)then Exit
 end else if FHavePair or FPublication.Valid or R.SourceUncertain or R.Retired or not R.BodyStamp.Matches(FExpectedBody)or
  (R.Transaction.Phase<>ritNone)or(R.Publication.Phase<>rippNone)then Exit;
 FHost.UnregisterIntegratedPagedFacetTransport(Self);FPagedRegistered:=False;FPagedDebt:=False;
 ResetPagedFacetChain;ResetPagedFacetToken;Result:=True
end;
function TRuneIntegratedGridController.PumpPagedFacets:TRuneIntegratedFacetDrain;
begin
 OwnerOnly;if FBusy or FHasReceipt or FBodyHasReceipt or RuneHostCallbackActive then Exit(rifdWaiting);
 FBusy:=True;try
  try Result:=PumpPagedFacetCore(False,False)
  except FPagedDebt:=True;FlagFailure('paged facet pump',ExceptObject);Result:=rifdCleanupPending end
 finally FBusy:=False end
end;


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
begin Result:=not CustodialNativeBlocked and FFacetRegistered and FFacetOptIn and Live and FHost.IntegratedFacetTransportCurrent(Self) end;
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
 if not RuneHostCallbackActive or FBusy or not FReady or FHasReceipt or FBodyHasReceipt or FDebt or FDetailHasToken or FDetailDebt or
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
 OwnerOnly;if FBusy or FHasReceipt or FBodyHasReceipt or FDetailHasToken or FDetailDebt or RuneHostCallbackActive then Exit(rifdWaiting);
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
begin Result:=not CustodialNativeBlocked and FDetailRegistered and Live and FHost.IntegratedDetailTransportCurrent(Self) end;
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
function TRuneIntegratedGridController.FreshDetailParent(out State:TRuneHeaderSnapshot;AccountPagedFinite:Boolean;AdditionalFiniteOwnedBytes:Int64):Boolean;
var Held:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;P:TRuneIntegratedFilterProfile;R:TRuneIntegratedReadState;BP:TRuneIntegratedBodyActionProfile;
 OtherOwned:Int64;
begin
 State:=Default(TRuneHeaderSnapshot);Result:=False;
 if not Live or RuneHostCallbackActive or FHasReceipt or not FHavePair or FRetired or not FHeader.Active then Exit;
 Held:=FHeader.Snapshot;if not Held.Stamp.Matches(FPair.Header) or not CurrentOwner(Held.Stamp) then Exit;
 if not FSource.ReadState(State) or not CurrentOwner(Held.Stamp) then Exit;
 State.Validate;if not Held.SameState(State) then Exit;State:=State.Clone;P:=Default(TRuneIntegratedFilterProfile);
 if FInlineB1 and not ReadOwnerProfile(State,P) then Exit;
 OtherOwned:=0;
 if AccountPagedFinite and FInlineB1 then
  // Both Held/FProfile and State/P are the comparison's own arguments. The
  // original FHeader state, captured read policy, acknowledged chain and any
  // caller-owned earlier parent remain distinct owners across the comparison.
  OtherOwned:=FiniteOtherProfileBytes+RuneIntegratedFiniteHeaderRuleBytes(Held,FProfile)+AdditionalFiniteOwnedBytes;
 if not ReadOwnerBody(State,Body) or not RuneIntegratedDetailParentContentCurrent(Held,State,FBody,Body,FInlineB1,FProfile,P,OtherOwned) then Exit;
 if AccountPagedFinite then begin
  // The fresh profile and earlier detached snapshot have completed their exact
  // comparison. Neither is used again; release before the actual native read.
  P:=Default(TRuneIntegratedFilterProfile);Held:=Default(TRuneHeaderSnapshot)
 end;
 if FBodyOptIn and(not ReadOwnerBodyActionProfile(State,Body,BP)or not BP.Matches(FBodyProfile))then Exit;
 if not TryRead(R) or not OwnScope(R) or not R.HasPair or R.Retired or R.SourceUncertain or not R.Actual.Matches(FPair) then Exit;
 if AccountPagedFinite and FInlineB1 then
  OtherOwned:=FinitePairOtherBytes(R)+RuneIntegratedFiniteHeaderRuleBytes(State,FProfile)+AdditionalFiniteOwnedBytes;
 if FInlineB1 then Result:=RuneIntegratedB1MatchesPair(R,FScope,State,FProfile,FBody,OtherOwned)
 else Result:=R.MatchesPair(FScope,State,FBody);
 if Result and FBodyOptIn then Result:=R.BodyActionProfile.Matches(FBodyProfile);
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
 OwnerOnly;if not RuneHostCallbackActive or FBusy or FHasReceipt or FBodyHasReceipt or FPagedLease.HasToken or FPagedDebt or FDetailHasToken or FDetailDebt or FFacetHasToken or FFacetDebt or FFacetReadInFlight or not FDetailEnabled or not DetailLive or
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
 OwnerOnly;Result:=False;if not Active or FDetailRegistered or RuneHostCallbackActive or not PagedIdleForDetailOrBody then Exit;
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
 OwnerOnly;if FBusy or FHasReceipt or FBodyHasReceipt or FFacetHasToken or FFacetDebt or FFacetReadInFlight or RuneHostCallbackActive or not PagedIdleForDetailOrBody then Exit(riddWaiting);
 FBusy:=True;try
  try Result:=PumpDetailCore(False,False)
  except FDetailDebt:=FDetailRegistered;FlagFailure('posted detail',ExceptObject);Result:=riddCleanupPending end
 finally FBusy:=False end
end;
function TRuneIntegratedGridController.CollapseDetail:Boolean;
var S:TRuneIntegratedDetailRegistryRead;
begin
 OwnerOnly;Result:=False;if FBusy or FHasReceipt or FBodyHasReceipt or RuneHostCallbackActive or not FDetailRegistered or not PagedIdleForDetailOrBody then Exit;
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
 OwnerOnly;Result:=False;if FBusy or FHasReceipt or FBodyHasReceipt or RuneHostCallbackActive or not PagedIdleForDetailOrBody then Exit;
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
function TRuneIntegratedGridProvider.ReadDetailTreeRelations(const Parent:TRuneHeaderSnapshot;const ParentBody:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Relations:=nil;Result:=False end;
function TRuneIntegratedGridProvider.ReadDetailTreeChild(const Token:TRuneIntegratedDetailTreeToken;const Parent:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out ChildHeader:TRuneHeaderSnapshot;out ChildBody:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
begin ChildHeader:=Default(TRuneHeaderSnapshot);ChildBody:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False end;
function TRuneIntegratedGridProvider.DetailTreeBranchCurrent(const Branch:TRuneIntegratedDetailTreeBranchScope;const Parent:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
begin Result:=False end;
function TRuneIntegratedGridProvider.SupportsDetailTreeV2:Boolean;
begin Result:=False end;
function TRuneIntegratedGridProvider.ReadDetailTreeV2Child(const Token:TRuneIntegratedDetailTreeToken;const Parent:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;
begin State:=Default(TRuneDetailTreeV2Snapshot);Result:=False end;
function TRuneIntegratedGridProvider.ObserveDetailTreeV2Witness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;
begin Witness:=Default(TRuneDetailTreeV2Witness);Result:=False end;
function TRuneIntegratedGridProvider.CanApplyDetailTreeV2Selection(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot):Boolean;
begin Result:=False end;
function TRuneIntegratedGridProvider.BeginDetailTreeV2SelectionBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot;
 out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;
begin BorrowId:=0;Result:=rdv2baDeniedNoBorrow end;
procedure TRuneIntegratedGridProvider.ApplyDetailTreeV2Selection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);
begin Effect:=rdv2eUnknown end;
function TRuneIntegratedGridProvider.ReadDetailTreeV2SelectionAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;
begin State:=Default(TRuneDetailTreeV2Snapshot);Result:=False end;
function TRuneIntegratedGridProvider.EndDetailTreeV2SelectionBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;
begin Result:=False end;
constructor TRuneIntegratedDetailTreeV2LeafPort.Create(Grid:TRuneIntegratedGridController);
begin inherited Create;if Grid=nil then Bad('C2 V2 root controller required');FGrid:=Grid end;
procedure TRuneIntegratedDetailTreeV2LeafPort.BeforeDestruction;
begin if FBorrowProvider<>nil then Bad('C2 V2 provider borrow remains');inherited end;
function TRuneIntegratedGridProvider.ReadDetailTreeV2Relations(const Parent:TRuneHeaderSnapshot;const ParentBody:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
begin Relations:=nil;Result:=False end;
function TRuneIntegratedGridProvider.ObserveDetailTreeV2LoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;
begin Witness:=Default(TRuneDetailTreeV2Witness);Result:=False end;
function TRuneIntegratedDetailTreeV2LeafPort.CaptureLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=OwnerThread and RuneHostCallbackActive and FGrid.Live and FGrid.FDetailTreeRegistered and FGrid.FDetailTreeV2Registered and
 not FGrid.FPagedCustodyNoCallUnbound and not FGrid.FPagedCustodyLocalReleaseStarted and not FGrid.FPagedOwnerCustody.Active and
 Token.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeV2LoadCapture(FGrid,Token)end;
function TRuneIntegratedDetailTreeV2LeafPort.IgnoredLoadCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=OwnerTurn and Token.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeV2IgnoredLoad(FGrid,Token)end;
function TRuneIntegratedDetailTreeV2LeafPort.ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
 out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;
var Fresh:TRuneHeaderSnapshot;P:TRuneIntegratedGridProvider;
begin
 Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False;
 if not OwnerTurn or not Scope.Matches(FGrid.FScope)or not Pair.Matches(FGrid.FPair)or not FGrid.FreshDetailParent(Header)then Exit;
 P:=FGrid.FSource;Body:=FGrid.FBody.Clone;
 if not P.ReadDetailTreeV2Relations(Header.Clone,Body.Clone,Relations)or(P<>FGrid.FSource)or not OwnerTurn then Exit;
 ValidateRuneIntegratedDetailRelations(Relations,Body);
 if not FGrid.FreshDetailParent(Fresh)or not Fresh.SameState(Header)or not Body.SameContent(FGrid.FBody)or not Pair.Matches(FGrid.FPair)or
  (P<>FGrid.FSource)or not OwnerTurn then Exit;
 Header:=Fresh.Clone;Body:=FGrid.FBody.Clone;Relations:=Copy(Relations);Result:=True
end;
function TRuneIntegratedDetailTreeV2LeafPort.RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;R:TRuneIntegratedDetailRelations;I:Integer;
begin
 Result:=False;if not ReadRoot(Scope,Pair,H,B,R)or not H.SameState(Header)or not B.SameContent(Body)or(Length(R)<>Length(Relations))then Exit;
 for I:=0 to High(R)do if not R[I].Matches(Relations[I])then Exit;Result:=True
end;
function TRuneIntegratedDetailTreeV2LeafPort.ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out State:TRuneDetailTreeV2Snapshot):Boolean;
var S:TRuneDetailTreeV2FamilyState;P:TRuneIntegratedGridProvider;
begin
 State:=Default(TRuneDetailTreeV2Snapshot);Result:=False;
 if not OwnerTurn or(FGrid.FDetailTreeV2Family=nil)or not FGrid.FDetailTreeV2Family.LocalReadActive or FGrid.FDetailTreeCloseRequested or
  not Token.Root.Matches(FGrid.FScope)or(Token.Nonce<=FReadTokenFloor)or not NativeFamilyState(Token.Root,S)or
  (S.Debt.Kind<>rdv2fuRead)or not S.Debt.Read.Token.Matches(Token)or(S.Debt.Read.Phase<>ridtrpBorrowed)or S.Debt.Read.Cancel or
  not OwnerTurn or FGrid.FDetailTreeCloseRequested then Exit;
 FReadTokenFloor:=Token.Nonce;P:=FGrid.FSource;
 // Only actual original read provider, once under the family natural local read scope.
 Result:=P.ReadDetailTreeV2Child(Token,ParentHeader.Clone,ParentBody.Clone,State)and(P=FGrid.FSource)and OwnerTurn
end;
function TRuneIntegratedDetailTreeV2LeafPort.ObserveLoadWitness(const Token:TRuneIntegratedDetailTreeToken;out Witness:TRuneDetailTreeV2Witness):Boolean;
var P:TRuneIntegratedGridProvider;
begin
 Witness:=Default(TRuneDetailTreeV2Witness);Result:=False;if not OwnerTurn or not Token.Valid or not Token.Root.Matches(FGrid.FScope)then Exit;
 P:=FGrid.FSource;Result:=P.ObserveDetailTreeV2LoadWitness(Token,Witness)and(P=FGrid.FSource)and OwnerTurn and Witness.Valid
end;
function TRuneIntegratedDetailTreeV2LeafPort.NativeFamilyState(const Scope:TRuneIntegratedScope;out State:TRuneDetailTreeV2FamilyState):Boolean;
begin State:=Default(TRuneDetailTreeV2FamilyState);Result:=OwnerTurn and Scope.Matches(FGrid.FScope)and FGrid.FHost.IntegratedDetailTreeV2FamilyState(FGrid,State)and OwnerTurn end;
function TRuneIntegratedDetailTreeV2LeafPort.NativeReadChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;
begin Child:=Default(TRuneDetailTreeV2MountedChild);Result:=OwnerTurn and Token.Root.Matches(FGrid.FScope)and FGrid.FHost.IntegratedDetailTreeV2ReadChild(FGrid,Token,Child)and OwnerTurn end;
function TRuneIntegratedDetailTreeV2LeafPort.NativeReadStatus(const Request:TRuneDetailTreeV2ReadRequest):TRuneDetailTreeV2FamilyStatus;
var Code:Integer;
begin
 Result:=rdv2fsUnknown;if not OwnerTurn or Request.ReadOnly or not Request.RootScope.Matches(FGrid.FScope)then Exit;
 try Code:=FGrid.FHost.IntegratedDetailTreeV2ReadStatus(FGrid,Request);FGrid.FLastStatus:=Code;
  case Code of RUNE_OK:Result:=rdv2fsOK;
   RUNE_STALE,RUNE_BAD_ARGUMENT,RUNE_BAD_TARGET,RUNE_BUSY,RUNE_UNSUPPORTED:Result:=rdv2fsDenied
  else Result:=rdv2fsUnknown end
 except Result:=rdv2fsUnknown end
end;
function TRuneIntegratedDetailTreeV2LeafPort.FinishReadTerminal(const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;
begin Result:=OwnerTurn and(FBorrowProvider=nil)and FGrid.FHost.EndIntegratedDetailTreeV2ReadTerminal(FGrid,Terminal,CapturedLoad)end;

function TRuneIntegratedDetailTreeV2LeafPort.OwnerThread:Boolean;
begin Result:=(FGrid<>nil)and(ThreadNow=FGrid.FThread)end;
function TRuneIntegratedDetailTreeV2LeafPort.OwnerTurn:Boolean;
begin Result:=OwnerThread and not RuneHostCallbackActive and FGrid.Live and FGrid.FDetailTreeRegistered and FGrid.FDetailTreeV2Registered and
 not FGrid.FPagedCustodyNoCallUnbound and not FGrid.FPagedCustodyLocalReleaseStarted and not FGrid.FPagedOwnerCustody.Active and
 FGrid.FHost.IntegratedDetailTreeV2TransportCurrent(FGrid)end;
function TRuneIntegratedDetailTreeV2LeafPort.CaptureCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin Result:=OwnerThread and RuneHostCallbackActive and FGrid.Live and FGrid.FDetailTreeRegistered and FGrid.FDetailTreeV2Registered and
 not FGrid.FPagedCustodyNoCallUnbound and not FGrid.FPagedCustodyLocalReleaseStarted and not FGrid.FPagedOwnerCustody.Active and
 Receipt.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeV2LeafCapture(FGrid,Receipt)end;
function TRuneIntegratedDetailTreeV2LeafPort.IgnoredCurrent(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin Result:=OwnerTurn and Receipt.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeV2IgnoredLeaf(FGrid,Receipt)end;
function TRuneIntegratedDetailTreeV2LeafPort.StableMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
 const State:TRuneDetailTreeV2Snapshot):Boolean;
begin Result:=OwnerTurn and Mount.Scope.Root.Matches(FGrid.FScope)and FGrid.FHost.IntegratedDetailTreeV2StableMount(FGrid,Mount,Pair,State)and OwnerTurn end;
function TRuneIntegratedDetailTreeV2LeafPort.CollapsedMountCurrent(const Mount:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp):Boolean;
begin Result:=OwnerTurn and Mount.Scope.Root.Matches(FGrid.FScope)and FGrid.FHost.IntegratedDetailTreeV2CollapsedMount(FGrid,Mount,Pair)and OwnerTurn end;
function TRuneIntegratedDetailTreeV2LeafPort.ObserveWitness(const Branch:TRuneIntegratedDetailTreeBranchScope;out Witness:TRuneDetailTreeV2Witness):Boolean;
var P:TRuneIntegratedGridProvider;
begin
 Witness:=Default(TRuneDetailTreeV2Witness);Result:=False;if not OwnerTurn or not Branch.Root.Matches(FGrid.FScope)then Exit;
 P:=FGrid.FSource;Result:=P.ObserveDetailTreeV2Witness(Branch,Witness)and(P=FGrid.FSource)and OwnerTurn and Witness.Valid
end;
function TRuneIntegratedDetailTreeV2LeafPort.EffectCurrent(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot):Boolean;
var P:TRuneIntegratedGridProvider;
begin
 Result:=False;if not OwnerTurn or FGrid.FDetailTreeCloseRequested or not Receipt.Root.Matches(FGrid.FScope)then Exit;
 P:=FGrid.FSource;Result:=P.CanApplyDetailTreeV2Selection(Receipt,Prior.Clone)and(P=FGrid.FSource)and OwnerTurn and not FGrid.FDetailTreeCloseRequested
end;
function TRuneIntegratedDetailTreeV2LeafPort.BeginBorrow(const Receipt:TRuneDetailTreeV2Receipt;const Prior:TRuneDetailTreeV2Snapshot;
 out BorrowId:UInt64):TRuneDetailTreeV2BorrowAdmission;
var P:TRuneIntegratedGridProvider;S:TRuneDetailTreeV2LeafState;W:TRuneDetailTreeV2Witness;
begin
 BorrowId:=0;Result:=rdv2baUnknown;
 if not OwnerTurn or(FBorrowProvider<>nil)or not Receipt.Root.Matches(FGrid.FScope)or not Prior.Accepts(Receipt)or
  not NativeState(Receipt,S)or not S.DebtMatches(Receipt,rdv2pDelivered,False,rdv2eUnknown,False,Prior.Witness,0)or
  not ObserveWitness(Receipt.Branch,W)or not W.Matches(Prior.Witness)then Exit;
 // Last owner observation may reenter and latch close; exact zero local borrow/no provider call.
 if FGrid.FDetailTreeCloseRequested then Exit(rdv2baDeniedNoBorrow);
 P:=FGrid.FSource;FBorrowProvider:=P;FBorrowReceipt:=Receipt;FBorrowWitness:=Prior.Witness;
 FBorrowApplyAttempted:=False;FBorrowReadAttempted:=False;FBorrowEndAttempted:=False;
 Result:=P.BeginDetailTreeV2SelectionBorrow(Receipt,Prior.Clone,BorrowId);
 FBorrowId:=BorrowId;
 if(P<>FGrid.FSource)or not OwnerTurn then begin Result:=rdv2baUnknown;Exit end;
 if Result=rdv2baDeniedNoBorrow then begin
  if BorrowId<>0 then Result:=rdv2baUnknown else begin FBorrowProvider:=nil;FBorrowReceipt:=Default(TRuneDetailTreeV2Receipt);FBorrowWitness:=Default(TRuneDetailTreeV2Witness)end
 end
 else if(Result=rdv2baAcquired)and(BorrowId=0)then Result:=rdv2baUnknown
end;
function TRuneIntegratedDetailTreeV2LeafPort.SameBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;
begin Result:=OwnerTurn and(FBorrowProvider<>nil)and(FBorrowProvider=FGrid.FSource)and(BorrowId<>0)and(FBorrowId=BorrowId)and FBorrowReceipt.Matches(Receipt)end;
procedure TRuneIntegratedDetailTreeV2LeafPort.ApplySelection(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out Effect:TRuneDetailTreeV2Effect);
var S:TRuneDetailTreeV2LeafState;W:TRuneDetailTreeV2Witness;
begin
 Effect:=rdv2eUnknown;if FBorrowApplyAttempted or FBorrowEndAttempted or not SameBorrow(Receipt,BorrowId)or FGrid.FDetailTreeCloseRequested or
  not NativeState(Receipt,S)or not S.DebtMatches(Receipt,rdv2pBorrowed,False,rdv2eUnknown,False,FBorrowWitness,BorrowId)or
  not ObserveWitness(Receipt.Branch,W)or not W.Matches(FBorrowWitness)or not SameBorrow(Receipt,BorrowId)or FGrid.FDetailTreeCloseRequested then Exit;
 // Independent actual native borrow and current owner witness before single original selection callback.
 FBorrowApplyAttempted:=True;FBorrowProvider.ApplyDetailTreeV2Selection(Receipt,BorrowId,Effect)
end;
function TRuneIntegratedDetailTreeV2LeafPort.ReadAfter(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64;out State:TRuneDetailTreeV2Snapshot):Boolean;
var S:TRuneDetailTreeV2LeafState;
begin
 State:=Default(TRuneDetailTreeV2Snapshot);Result:=False;
 if FBorrowReadAttempted or FBorrowEndAttempted or not SameBorrow(Receipt,BorrowId)or not NativeState(Receipt,S)or
  not S.HasEffect or(S.Effect=rdv2eUnknown)or not S.DebtMatches(Receipt,rdv2pBorrowed,True,S.Effect,False,FBorrowWitness,BorrowId)or
  not SameBorrow(Receipt,BorrowId)then Exit;
 FBorrowReadAttempted:=True;Result:=FBorrowProvider.ReadDetailTreeV2SelectionAfter(Receipt,BorrowId,State)and SameBorrow(Receipt,BorrowId)
end;
function TRuneIntegratedDetailTreeV2LeafPort.EndBorrow(const Receipt:TRuneDetailTreeV2Receipt;BorrowId:UInt64):Boolean;
begin
 Result:=False;if FBorrowEndAttempted or not SameBorrow(Receipt,BorrowId)then Exit;FBorrowEndAttempted:=True;
 Result:=FBorrowProvider.EndDetailTreeV2SelectionBorrow(Receipt,BorrowId)and SameBorrow(Receipt,BorrowId);
 if Result then begin FBorrowProvider:=nil;FBorrowId:=0;FBorrowReceipt:=Default(TRuneDetailTreeV2Receipt);FBorrowWitness:=Default(TRuneDetailTreeV2Witness)end
end;
function TRuneIntegratedDetailTreeV2LeafPort.NativeState(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;
begin State:=Default(TRuneDetailTreeV2LeafState);Result:=OwnerTurn and FGrid.FHost.IntegratedDetailTreeV2LeafState(FGrid,Receipt,State)and OwnerTurn end;
function TRuneIntegratedDetailTreeV2LeafPort.NativeChild(const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;
begin Child:=Default(TRuneDetailTreeV2LeafChild);Result:=OwnerTurn and FGrid.FHost.IntegratedDetailTreeV2LeafChild(FGrid,Receipt,Child)and OwnerTurn end;
procedure TRuneIntegratedDetailTreeV2LeafPort.NativeStatus(const Request:TRuneDetailTreeV2LeafRequest);
begin
 if not OwnerTurn then Bad('C2 V2 exact owner turn');
 FGrid.FLastStatus:=FGrid.FHost.IntegratedDetailTreeV2LeafStatus(FGrid,Request);
 if FGrid.FLastStatus<>RUNE_OK then raise ERuneBridgeError.CreateStatus('C2 V2 leaf status',FGrid.FLastStatus)
end;
function TRuneIntegratedDetailTreeV2LeafPort.FinishTerminal(const Terminal:TRuneDetailTreeV2Terminal):Boolean;
begin Result:=OwnerTurn and(FBorrowProvider=nil)and FGrid.FHost.EndIntegratedDetailTreeV2LeafTerminal(FGrid,Terminal)end;

function TRuneIntegratedDetailTreePort.OwnerThread:Boolean;
begin Result:=(FGrid<>nil)and(ThreadNow=FGrid.FThread)end;
function TRuneIntegratedDetailTreePort.OwnerTurn:Boolean;
begin Result:=OwnerThread and not RuneHostCallbackActive and FGrid.Live and FGrid.FDetailTreeRegistered and
 not FGrid.FPagedCustodyNoCallUnbound and not FGrid.FPagedCustodyLocalReleaseStarted and not FGrid.FPagedOwnerCustody.Active and
 FGrid.FHost.IntegratedDetailTreeTransportCurrent(FGrid)end;
function TRuneIntegratedDetailTreePort.CaptureCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=OwnerThread and RuneHostCallbackActive and FGrid.Live and FGrid.FDetailTreeRegistered and
 not FGrid.FPagedCustodyNoCallUnbound and not FGrid.FPagedCustodyLocalReleaseStarted and not FGrid.FPagedOwnerCustody.Active and
 Token.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeCapture(FGrid,Token.ToJson)end;
function TRuneIntegratedDetailTreePort.IgnoredCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=OwnerTurn and Token.Root.Matches(FGrid.FScope)and FGrid.FHost.BeginIntegratedDetailTreeIgnored(FGrid,Token.ToJson)end;
function TRuneIntegratedDetailTreePort.ReadRoot(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;out Header:TRuneHeaderSnapshot;
 out Body:TRuneIntegratedBodyValue;out Relations:TRuneIntegratedDetailRelations):Boolean;
var Fresh:TRuneHeaderSnapshot;Provider:TRuneIntegratedGridProvider;
begin
 Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False;
 if not OwnerTurn or not Scope.Matches(FGrid.FScope)or not Pair.Matches(FGrid.FPair)or not FGrid.FreshDetailParent(Header)then Exit;
 Provider:=FGrid.FSource;Body:=FGrid.FBody.Clone;
 if not Provider.ReadDetailTreeRelations(Header.Clone,Body.Clone,Relations)or(Provider<>FGrid.FSource)or not OwnerTurn then Exit;
 ValidateRuneIntegratedDetailRelations(Relations,Body);
 if not FGrid.FreshDetailParent(Fresh)or not Fresh.SameState(Header)or not Body.SameContent(FGrid.FBody)or not Pair.Matches(FGrid.FPair)then Exit;
 Header:=Fresh.Clone;Body:=FGrid.FBody.Clone;Relations:=Copy(Relations);Result:=True
end;
function TRuneIntegratedDetailTreePort.RootCurrent(const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;R:TRuneIntegratedDetailRelations;I:Integer;
begin
 Result:=False;if not ReadRoot(Scope,Pair,H,B,R)or not H.SameState(Header)or not B.SameContent(Body)or(Length(R)<>Length(Relations))then Exit;
 for I:=0 to High(R)do if not R[I].Matches(Relations[I])then Exit;Result:=True
end;
function TRuneIntegratedDetailTreePort.BranchCurrent(const Scope:TRuneIntegratedDetailTreeBranchScope;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations):Boolean;
var P:TRuneIntegratedGridProvider;
begin
 Result:=False;if not OwnerTurn or not Scope.Valid or not Scope.Root.Matches(FGrid.FScope)then Exit;
 P:=FGrid.FSource;ValidateRuneIntegratedDetailBody(Header,Body);ValidateRuneIntegratedDetailRelations(Relations,Body);
 Result:=P.DetailTreeBranchCurrent(Scope,Header.Clone,Body.Clone,Copy(Relations))and(P=FGrid.FSource)and OwnerTurn
end;
function TRuneIntegratedDetailTreePort.ReadChild(const Token:TRuneIntegratedDetailTreeToken;const ParentHeader:TRuneHeaderSnapshot;
 const ParentBody:TRuneIntegratedBodyValue;out Header:TRuneHeaderSnapshot;out Body:TRuneIntegratedBodyValue;
 out Relations:TRuneIntegratedDetailRelations):Boolean;
var P:TRuneIntegratedGridProvider;
begin
 Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Relations:=nil;Result:=False;
 if not OwnerTurn or not FGrid.FDetailTreeLane.LocalBorrowActive or not Token.Valid or not Token.Root.Matches(FGrid.FScope)or
  not Token.ParentPair.Header.Matches(ParentHeader.Stamp)then Exit;
 P:=FGrid.FSource;Result:=P.ReadDetailTreeChild(Token,ParentHeader.Clone,ParentBody.Clone,Header,Body,Relations)and(P=FGrid.FSource)and OwnerTurn
 // The lane owns the only local natural-return guard and immutable validation.
end;
function TRuneIntegratedDetailTreePort.NativeState(const Scope:TRuneIntegratedScope;out State:TRuneIntegratedDetailTreeState):Boolean;
var R:TRuneIntegratedDetailTreeRequest;
begin
 State:=Default(TRuneIntegratedDetailTreeState);Result:=False;if not OwnerTurn or not Scope.Matches(FGrid.FScope)then Exit;
 R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokState;R.Scope:=Scope;
 State:=ReadRuneIntegratedDetailTreeState(FGrid.FHost.IntegratedDetailTreeRead(FGrid,R.ToJson));Result:=State.Scope.Matches(Scope)
end;
function TRuneIntegratedDetailTreePort.NativeChild(const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneIntegratedDetailTreeChild):Boolean;
var R:TRuneIntegratedDetailTreeRequest;
begin
 Child:=Default(TRuneIntegratedDetailTreeChild);Result:=False;if not OwnerTurn or not Token.Root.Matches(FGrid.FScope)then Exit;
 R:=Default(TRuneIntegratedDetailTreeRequest);R.Kind:=ridtrokChild;R.Token:=Token;
 Child:=ReadRuneIntegratedDetailTreeChild(FGrid.FHost.IntegratedDetailTreeRead(FGrid,R.ToJson));Result:=Child.Publication.Token.Matches(Token)
end;
function TRuneIntegratedDetailTreePort.NativeStatus(const Request:TRuneIntegratedDetailTreeRequest):TRuneDetailTreeStatus;
var Code:Integer;
begin
 Result:=rdtsUnknown;if not OwnerTurn or Request.ReadOnly or not Request.RootScope.Matches(FGrid.FScope)then Exit;
 try Code:=FGrid.FHost.IntegratedDetailTreeStatus(FGrid,Request.ToJson);FGrid.FLastStatus:=Code;
  case Code of RUNE_OK:Result:=rdtsOK;
   RUNE_STALE,RUNE_BAD_ARGUMENT,RUNE_BAD_TARGET,RUNE_BUSY,RUNE_UNSUPPORTED:Result:=rdtsDenied
  else Result:=rdtsUnknown end;
  if Code<>RUNE_OK then FGrid.FlagFailure('detail tree status')
 except FGrid.FlagFailure('detail tree status',ExceptObject);Result:=rdtsUnknown end
end;
function TRuneIntegratedDetailTreePort.FinishTerminal(const Terminal:TRuneIntegratedDetailTreeTerminal;CapturedLoad:Boolean):Boolean;
begin Result:=OwnerTurn and FGrid.FHost.EndIntegratedDetailTreeTerminal(FGrid,Terminal.ToJson,CapturedLoad)end;
procedure TRuneIntegratedGridController.PrepareDetailTreeV2LeafPort;
var P:TRuneIntegratedGridProvider;
begin
 OwnerOnly;if not FBusy or not FDetailTreeStarting or not FReady or not Live or RuneHostCallbackActive or FDetailTreeRegistered or FDetailTreeLane.Tracking then
  Bad('C2 V2 preparation requires exact idle root');
 P:=FSource;if not P.SupportsDetailTreeV2 or(P<>FSource)or not Live or FDetailTreeCloseRequested then Bad('C2 V2 owner did not opt in');
 if FDetailTreeV2Family<>nil then begin
  if FDetailTreeV2Family.Tracking or(FDetailTreeV2Family.MountedCount<>0)then Bad('C2 V2 prior custody remains');
  Exit // same root-lifetime borrow and read floors retained across explicit disable/re-enable
 end;
 if(FDetailTreeV2Selection<>nil)or(FDetailTreeV2LeafPort<>nil)then Bad('C2 V2 partial local preparation');
 FDetailTreeV2LeafPort:=TRuneIntegratedDetailTreeV2LeafPort.Create(Self);
 try
  FDetailTreeV2Selection:=TRuneDetailTreeV2Selection.Create(FDetailTreeV2LeafPort);
  try FDetailTreeV2Family:=TRuneDetailTreeV2Family.Create(FDetailTreeV2LeafPort,FDetailTreeV2Selection)
  except FreeAndNil(FDetailTreeV2Selection);raise end
 except FreeAndNil(FDetailTreeV2LeafPort);raise end
end;
procedure TRuneIntegratedGridController.CaptureDetailTreeV2(Sender:TObject;const Event:TRuneHostEvent);
var R:TRuneDetailTreeV2Receipt;T:TRuneIntegratedDetailTreeToken;
begin
 OwnerOnly;if not FDetailTreeRegistered or not FDetailTreeV2Registered or not RuneHostCallbackActive or not Live or(Sender<>FHost)or(Event.ControlId<>FId)or
  (FDetailTreeV2Family=nil)or not FHost.IntegratedDetailTreeV2TransportCurrent(Self)then Exit;
 try
  if Event.Kind='table_detail_tree_leaf_offer'then begin R:=ReadRuneDetailTreeV2LeafEvent(Event.Payload);FDetailTreeV2Family.CaptureLeaf(R)end
  else if Event.Kind='table_detail_tree_v2_load'then begin T:=ReadRuneDetailTreeV2LoadEvent(Event.Payload);FDetailTreeV2Family.CaptureLoad(T)end;
  // Actual registered receiver retains unaccepted event as ignored. Only post, no provider/native work.
  if Assigned(FOnWake)then FOnWake(Self)
 except FlagFailure('capture C2 V2',ExceptObject)end
end;
procedure TRuneIntegratedGridController.RequestDetailTreeClose;
begin
 if FDetailTreeV2Registered then begin if FDetailTreeV2Family<>nil then FDetailTreeV2Family.RequestClose end
 else FDetailTreeLane.RequestClose
end;
function TRuneIntegratedGridController.FinishDetailTreeV2Registration:Boolean;
begin
 Result:=False;if not FDetailTreeV2Registered or(FDetailTreeV2Family=nil)or FDetailTreeV2Family.Tracking or FDetailTreeV2UnregisterAttempted or not Live then Exit;
 FDetailTreeV2UnregisterAttempted:=True;
 FHost.UnregisterIntegratedDetailTreeV2Transport(Self);
 FDetailTreeRegistered:=False;FDetailTreeV2Registered:=False;FDetailTreeV2UnregisterAttempted:=False;FDetailTreeCloseRequested:=False;Result:=True
end;
function TRuneIntegratedGridController.PumpDetailTreeV2Core:TRuneDetailTreeDrain;
var R:TRuneDetailTreeV2Receipt;T:TRuneIntegratedDetailTreeToken;D:TRuneDetailTreeV2FamilyDrain;
begin
 OwnerOnly;Result:=rdtdCleanupPending;FDetailTreeV2Changed:=False;
 if not FDetailTreeRegistered or not FDetailTreeV2Registered or(FDetailTreeV2Family=nil)or RuneHostCallbackActive or not Live or not FBusy or
  not FHost.IntegratedDetailTreeV2TransportCurrent(Self)then Exit;
 try
  if FDetailTreeCloseRequested then FDetailTreeV2Family.RequestClose;
  if FHost.PeekIntegratedDetailTreeV2IgnoredLoad(Self,T)then FDetailTreeV2Family.CaptureIgnoredLoad(T);
  if FHost.PeekIntegratedDetailTreeV2IgnoredLeaf(Self,R)then FDetailTreeV2Family.CaptureIgnoredLeaf(R);
  D:=FDetailTreeV2Family.Pump;
  case D of
   rdv2fdHeld:Result:=rdtdCleanupPending;
   rdv2fdBusy:Result:=rdtdBusy;
   rdv2fdWaiting:Result:=rdtdWaiting;
   rdv2fdChanged:begin FDetailTreeV2Changed:=True;Result:=rdtdMounted end;
   rdv2fdIdle:if FDetailTreeV2Family.MountedCount>0 then Result:=rdtdMounted else Result:=rdtdIdle;
   rdv2fdDisabled:if FinishDetailTreeV2Registration then Result:=rdtdDisabled
  end
 except FlagFailure('pump C2 V2 family',ExceptObject);Result:=rdtdCleanupPending end
end;
procedure TRuneIntegratedGridController.CaptureDetailTree(Sender:TObject;const Event:TRuneHostEvent);
var T:TRuneIntegratedDetailTreeToken;Accepted:Boolean;
begin
 OwnerOnly;if not FDetailTreeRegistered or not RuneHostCallbackActive or not Live or(Sender<>FHost)or(Event.ControlId<>FId)or(Event.Kind<>'table_detail_tree_load')then Exit;
 try T:=ReadRuneIntegratedDetailTreeToken(Event.Payload);Accepted:=FDetailTreeLane.Capture(T);
  if not Accepted then FHost.AbandonIntegratedDetailTreeCapture(Self,Event.Payload);
  if Assigned(FOnWake)then FOnWake(Self) // post only, even if actual event waits as ignored
 except FlagFailure('capture detail tree',ExceptObject)end
end;
function TRuneIntegratedGridController.DetailTreeTracking:Boolean;
begin OwnerOnly;Result:=FDetailTreeRegistered or FDetailTreeStarting or FDetailTreeLane.Tracking or((FDetailTreeV2Family<>nil)and FDetailTreeV2Family.Tracking)end;
function TRuneIntegratedGridController.DetailTreeMountedCount:Integer;
begin OwnerOnly;if FDetailTreeV2Registered and(FDetailTreeV2Family<>nil)then Result:=FDetailTreeV2Family.MountedCount else Result:=FDetailTreeLane.MountedCount end;
function RuneIntegratedDetailTreeTransportLost(Registered,TransportCurrent:Boolean):Boolean;
begin Result:=Registered and not TransportCurrent end;
function TRuneIntegratedGridController.DetailTreeCleanupPending:Boolean;
begin
 OwnerOnly;
 if FDetailTreeV2Registered then Exit(FDetailTreeStarting or(FDetailTreeV2Family=nil)or FDetailTreeV2Family.CleanupPending or
  (FDetailTreeRegistered<>FDetailTreeV2Family.Tracking)or RuneIntegratedDetailTreeTransportLost(FDetailTreeRegistered,Live and FHost.IntegratedDetailTreeV2TransportCurrent(Self))or
  (Live and FHost.IntegratedDetailTreeLocalDebt(Self)));
 Result:=FDetailTreeStarting or FDetailTreeLane.CleanupPending or(FDetailTreeRegistered<>FDetailTreeLane.Tracking)or
  RuneIntegratedDetailTreeTransportLost(FDetailTreeRegistered,FDetailTreeRegistered and Live and FHost.IntegratedDetailTreeTransportCurrent(Self))or
  (Live and FHost.IntegratedDetailTreeLocalDebt(Self))
end;
function TRuneIntegratedGridController.EnableDetailTree:Boolean;
begin
 OwnerOnly;Result:=False;if not Active or RuneHostCallbackActive or FDetailRegistered or FFacetRegistered or FPagedRegistered or FDetailTreeRegistered or
  FDetailTreeStarting or FDetailTreeLane.Tracking then Exit;
 FBusy:=True;FDetailTreeStarting:=True;FDetailTreeCloseRequested:=False;try
  try
   FHost.RegisterIntegratedDetailTreeTransport(Self,FPair.ToJson,CaptureDetailTree);FDetailTreeRegistered:=True;
   if not FDetailTreeCloseRequested then Result:=FDetailTreeLane.Enable(FScope,FPair);
   if FDetailTreeCloseRequested then begin FDetailTreeLane.RequestClose;Result:=False end;
   if not FDetailTreeLane.Tracking then begin FHost.UnregisterIntegratedDetailTreeTransport(Self);FDetailTreeRegistered:=False end
  except FlagFailure('enable detail tree',ExceptObject);Result:=False end
 finally FDetailTreeStarting:=False;FBusy:=False end
end;
function TRuneIntegratedGridController.EnableDetailTreeV2:Boolean;
begin
 OwnerOnly;Result:=False;if not Active or RuneHostCallbackActive or FDetailRegistered or FFacetRegistered or FPagedRegistered or FDetailTreeRegistered or
  FDetailTreeStarting or FDetailTreeLane.Tracking then Exit;
 FBusy:=True;FDetailTreeStarting:=True;FDetailTreeCloseRequested:=False;FDetailTreeV2Changed:=False;try
  try
   PrepareDetailTreeV2LeafPort;
   if FDetailTreeCloseRequested then Exit;
   FHost.RegisterIntegratedDetailTreeV2Transport(Self,FPair.ToJson,CaptureDetailTreeV2);
   FDetailTreeRegistered:=True;FDetailTreeV2Registered:=True;FDetailTreeV2UnregisterAttempted:=False;
   if not FDetailTreeCloseRequested then Result:=FDetailTreeV2Family.Enable(FScope,FPair);
   if FDetailTreeCloseRequested then begin FDetailTreeV2Family.RequestClose;Result:=False end;
   if not FDetailTreeV2Family.Tracking then begin if not FinishDetailTreeV2Registration then Result:=False end
  except FlagFailure('enable C2 V2 family',ExceptObject);Result:=False end
 finally FDetailTreeStarting:=False;FBusy:=False end
end;
function TRuneIntegratedGridController.PumpDetailTreeCore:TRuneDetailTreeDrain;
var J:string;T:TRuneIntegratedDetailTreeToken;
begin
 FDetailTreeV2Changed:=False;if FDetailTreeV2Registered then Exit(PumpDetailTreeV2Core);
 if not FDetailTreeRegistered then begin
  if DetailTreeCleanupPending then Exit(rdtdCleanupPending);Exit(rdtdDisabled)
 end;
 if FPagedCustodyNoCallUnbound or FPagedCustodyLocalReleaseStarted or FPagedOwnerCustody.Active then Exit(rdtdCleanupPending);
 if RuneHostCallbackActive or RuneIntegratedDetailTreeTransportLost(FDetailTreeRegistered,Live and FHost.IntegratedDetailTreeTransportCurrent(Self))then Exit(rdtdCleanupPending);
 if FDetailTreeCloseRequested then FDetailTreeLane.RequestClose;
 try
  // Only real retained Host ignored event can acquire negative custody.
  if FHost.PeekIntegratedDetailTreeIgnored(Self,J)then begin T:=ReadRuneIntegratedDetailTreeToken(J);FDetailTreeLane.CaptureNegative(T)end;
  Result:=FDetailTreeLane.Pump;
  // Lost old ACK may settle during the first turn while a newer event waits.
  // One bounded extra turn on exact local ignored custody, no replay or read.
  if(Result=rdtdCleanupPending)and FHost.PeekIntegratedDetailTreeIgnored(Self,J)then begin
   T:=ReadRuneIntegratedDetailTreeToken(J);if FDetailTreeLane.CaptureNegative(T)then Result:=FDetailTreeLane.Pump
  end;
  if not FDetailTreeLane.Tracking then begin
   FHost.UnregisterIntegratedDetailTreeTransport(Self);FDetailTreeRegistered:=False;FDetailTreeCloseRequested:=False;Result:=rdtdDisabled
  end
 except FlagFailure('pump detail tree',ExceptObject);Result:=rdtdCleanupPending end
end;
function TRuneIntegratedGridController.PumpDetailTree:TRuneDetailTreeDrain;
begin
 OwnerOnly;if FBusy or RuneHostCallbackActive then Exit(rdtdBusy);
 FBusy:=True;try Result:=PumpDetailTreeCore finally FBusy:=False end
end;
function TRuneIntegratedGridController.CloseDetailTreeCore:Boolean;
begin
 if not FDetailTreeRegistered then Exit(not FDetailTreeLane.Tracking and not DetailTreeCleanupPending);
 FDetailTreeCloseRequested:=True;RequestDetailTreeClose;PumpDetailTreeCore;
 Result:=not FDetailTreeRegistered and not FDetailTreeLane.Tracking and((FDetailTreeV2Family=nil)or not FDetailTreeV2Family.Tracking);
 if Result then FDetailTreeCloseRequested:=False
end;
function TRuneIntegratedGridController.DisableDetailTree:Boolean;
begin
 OwnerOnly;if RuneHostCallbackActive then Exit(False);if FBusy then begin
  if FDetailTreeStarting or FDetailTreeRegistered then begin FDetailTreeCloseRequested:=True;RequestDetailTreeClose end;Exit(False)
 end;
 FBusy:=True;try Result:=CloseDetailTreeCore finally FBusy:=False end
end;
end.
