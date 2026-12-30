// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneHostController;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils, SyncObjs,
{$ELSE}
  System.Classes, System.SysUtils, System.SyncObjs,
{$ENDIF}
  RuneBridge, RuneErrors, RuneRibbon, RuneControls, RuneRichControls, RuneTheme, RuneManagedMenus, RuneButtonFaces, RuneRibbonSources, RuneOwnerWindowModel, RuneOwnerWindowScope, RuneTableModel, RuneTableCellPresentation, RuneOwnerEditors, RuneTreePageScope,RuneIntegratedHeaderModel;

type
  /// <summary>Copied event fields from one host callback; identifiers and kind are case-sensitive wire strings.</summary>
  TRuneHostEvent = record
    /// <summary>Exact name of the originating tree node; not a translated label.</summary>
    ControlId: string;
    /// <summary>Event name as emitted by the native SDK, for example press or control_change.</summary>
    Kind: string;
    /// <summary>Copied UTF-8 payload decoded to Unicode; use a typed handler to validate widget events.</summary>
    Payload: string;
  end;

  /// <summary>Exact, case-sensitive event subscription owned by one claimed tree generation.</summary>
  TRuneRouteKey = record
    /// <summary>Wire node identifier, not its visible caption.</summary>
    ControlId: string;
    /// <summary>Wire event kind, excluding the reserved ribbon_ namespace.</summary>
    Kind: string;
  end;

  /// <summary>List of exact event keys; LoadClaimedTree copies this list before publishing it.</summary>
  TRuneRouteKeys = array of TRuneRouteKey;

  /// <summary>One exact named node visibility assignment for a transactional batch.</summary>
  TRuneNodeVisibility = record
    /// <summary>Case-sensitive wire identifier.</summary>
    Id: string;
    /// <summary>Authored visible state; hidden descendants retain model data.</summary>
    Visible: Boolean;
  end;

  /// <summary>List of node visibility assignments.</summary>
  TRuneNodeVisibilities = array of TRuneNodeVisibility;
  /// <summary>Outcome of the trusted projection adapter for an event not claimed by an explicit controller route.</summary>
  /// <remarks>Unclaimed passes to OnControlEvent. Handled and rejected both consume the event; rejected means
  /// a recognized projected event was invalid, stale or blocked and must not reach fallback application code.</remarks>
  TRuneProjectionDecision = (rpdUnclaimed, rpdHandled, rpdRejected);
  /// <summary>Typed projection dispatch for one copied Rune event. The receiving component belongs to the current document generation.</summary>
  TRuneProjectionEventHandler = function(const Event: TRuneHostEvent): TRuneProjectionDecision of object;
  /// <summary>Receives one copied application event on the host's owning thread.</summary>
  TRuneHostEventHandler = procedure(Sender: TObject; const Event: TRuneHostEvent) of object;
  /// <summary>Receives a validated ordinary Rune widget event for its registered node and kind.</summary>
  TRuneOrdinaryEventHandler = procedure(Sender: TObject; const Event: TRuneControlEvent) of object;
  /// <summary>Receives a validated rich Rune widget event for its registered node and kind.</summary>
  TRuneRichEventHandler = procedure(Sender: TObject; const Event: TRuneRichEvent) of object;
  /// <summary>Allow or veto an operating-system close request on the standalone window's owner thread.</summary>
  TRuneHostCloseQuery = procedure(Sender: TObject; var AllowClose: Boolean) of object;
  /// <summary>Which of the Ribbon's public application callbacks to register through a lifetime-aware controller.</summary>
  TRuneHostRibbonHandlerKind = (rhAction, rhPreview, rhChange, rhNavigation);

  /// <summary>Opaque nonowning token for one native embedding; a copied or foreign token cannot end a newer attachment.</summary>
  TRuneHostLease = record
  private
    FOwner: Pointer;
    FTicket: UInt64;
  end;

  /// <summary>Own one lazily created Rune host, its tree and exact event routes; no native GUI toolkit is required.</summary>
  /// <remarks>Confined to its creating thread. Use one controller per native form or standalone window.
  /// Model patches are allowed from a Rune handler. Never destroy a form/component owner or synchronously
  /// change the native window, tree or attachment from inside its own or another Rune callback.
  /// Post that work back to the toolkit. This rule includes legacy, non-controller native callbacks and raw ABI consumers.
  /// The controller also rejects lifecycle transitions during its borrowed Ribbon's caller-stream I/O or synchronous Refresh.
  /// A component cannot undo its owner's partially executed destructor. Standalone runs block; they are not concurrent child windows.</remarks>
  TRuneHostController = class(TComponent)
  private type
    TProjectionSlot = class(TComponent)
    private
      FReceiver: TComponent;
      FHandler: TRuneProjectionEventHandler;
      FCloseQuery: TRuneHostCloseQuery;
      FRefresh: TNotifyEvent;
      FClaimed: Boolean;
      FClaims: TRuneRouteKeys;
      FRequiresCloseQuery: Boolean; // A lost close policy is not permission to close.
    protected
      procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    public
      Generation: UInt64;
      procedure Reserve(AReceiver: TComponent; Handler: TRuneProjectionEventHandler; CloseQuery: TRuneHostCloseQuery; Refresh: TNotifyEvent);
      procedure CopyClaims(const Claims: array of TRuneRouteKey);
      function ClaimsEvent(const Id, Kind: string): Boolean;
      function ResolveRefresh(out Refresh: TNotifyEvent): Boolean;
      function ResolveCloseQuery(out Query: TRuneHostCloseQuery): Boolean;
      procedure Rollback;
      function TryProjectedEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
    end;

    TRouteType = (rtRaw, rtOrdinary, rtRich);

    TRoute = record
      Id, Kind: string;
      RouteType: TRouteType;
      Target: TMethod end;
      TRibbonBinding = record Id: string;
      Instance: TRuneRibbon;
      Provider: TRuneRibbonProvider end;
      TTreePageBinding=record
        Name:string;
        Generation,Attachment:UInt64;
        Scope:TRuneTreePageScope; // weak, exact ownerless scope
      end;
      TTreePageBindings=array of TTreePageBinding;
    private
      FOwnerThread: NativeUInt;
      FHost: PRuneHost;
      FHasTree, FRunning, FTransition: Boolean;
      FGeneration, FTicket: UInt64;
      FRoutes: array of TRoute;
      FProjection, FRetiredProjection: TProjectionSlot;
      FProjectionComponentBusy: Boolean;
      FRibbons: array of TRibbonBinding;
      FManagedMenus: TRuneManagedMenus;
      FManagedWakeDeferred: Boolean;
      FRibbonSources:TRuneRibbonSources;
      FSourceWakeDeferred:Boolean;
      FTreePageScopes,FRetiringTreePageScopes:TTreePageBindings;
      FTreePageRetiring:Boolean;
      FHasOwnerCells,FCellClaimBlocked:Boolean;
      FCellClaimId,FCellSourceTurnId:UInt64;
      FCellSourceTurnNode:string;
      FCellClaimNode:string;
      FCellEventActive:Boolean;
      FCellEvent:TRuneHostEvent;
      FWindowReadReceiver:TRuneOwnerWindowScope;
      // Dedicated integrated-header lane, never the ordinary raw cell busy bit.
      FIntegratedHeaderReceiver:TComponent;
      FIntegratedHeaderCapture:TRuneHostEventHandler;
      FIntegratedHeaderNode:string;
      FIntegratedHeaderGeneration,FIntegratedHeaderSerial,FIntegratedHeaderEventSerial:UInt64;
      FIntegratedHeaderRegistered,FIntegratedHeaderNativeBound,FIntegratedHeaderPairPossible,FIntegratedHeaderPairObserved,FIntegratedHeaderProvisionalProof,FIntegratedHeaderAbortAttempted:Boolean;
      FIntegratedHeaderNativeLease,FIntegratedHeaderNativeIncarnation,FIntegratedHeaderNativeAttachment,FIntegratedHeaderNativeDocument:UInt64;
      FIntegratedHeaderEventJson,FIntegratedHeaderReceiptJson:string;
      // Explicit custodial paged mode only; local serial remains held after positive native ACK.
      FIntegratedPagedOwnerAck:TRuneIntegratedPagedOwnerAckLatch;
      FIntegratedPagedOwnerAdmissionKnown,FIntegratedPagedOwnerAckInFlight,FIntegratedPagedOwnerDispatchUnknown,FIntegratedPagedOwnerUnboundUnknown:Boolean;
      FIntegratedPagedOwnerAdmission:TRunePagedOwnerAdmission;
      // One explicit owner-origin reservation attempt. Before positive exact
      // native readback there is no fabricated serial; this still fences the
      // shared source lane and lifecycle until exact reconciliation.
      FIntegratedHeaderProgrammaticRequestJson,FIntegratedHeaderProgrammaticBeforeJson:string;
      FIntegratedHeaderProgrammaticStatusKnown:Boolean;
      FIntegratedHeaderProgrammaticStatus:Integer;
      FIntegratedHeaderIgnored:array of string; // exact delivered, never owner-admitted receipts (bounded by native 16)
      FIntegratedHeaderDraining:Boolean;
      // C1 borrows the same registered root receiver. Its read-only detail
      // token is not a root header receipt or an ordinary cell source turn.
      FIntegratedDetailRegistered,FIntegratedDetailUnknown,FIntegratedDetailDraining:Boolean;
      // Separate C2 passive family, still the exact existing root receiver.
      FIntegratedDetailTreeRegistered,FIntegratedDetailTreeUnknown,FIntegratedDetailTreeNegative:Boolean;
      FIntegratedDetailTreeV2Mode,FIntegratedDetailTreeV2Negative:Boolean;
      FIntegratedDetailTreeV2EventJson,FIntegratedDetailTreeV2EventKind,FIntegratedDetailTreeV2LeafJson,FIntegratedDetailTreeV2LoadJson,
        FIntegratedDetailTreeV2IgnoredJson,FIntegratedDetailTreeV2IgnoredKind,FIntegratedDetailTreeV2AckJson:string;
      FIntegratedDetailTreeCapture:TRuneHostEventHandler;
      FIntegratedDetailTreePairJson,FIntegratedDetailTreeEventJson,FIntegratedDetailTreeTokenJson,FIntegratedDetailTreeAckJson:string;
      FIntegratedDetailTreeRegistry:UInt64;
      FIntegratedDetailTreeIgnored:array of string;
      FIntegratedDetailCapture:TRuneHostEventHandler;
      FIntegratedDetailEventJson,FIntegratedDetailTokenJson:string;
      FIntegratedDetailIgnored:array of string; // delivered, never owner-read tokens; bounded
      FIntegratedFacetRegistered,FIntegratedFacetUnknown,FIntegratedFacetDraining:Boolean;
      FIntegratedFacetCapture:TRuneHostEventHandler;
      FIntegratedFacetEventJson,FIntegratedFacetTokenJson:string;
      FIntegratedFacetIgnored:array of string; // one exact delivered, never-read token
      // Separate grouped/paged read lifetime, not a root mutation receipt.
      FIntegratedPagedFacetRegistered,FIntegratedPagedFacetUnknown,FIntegratedPagedFacetDraining:Boolean;
      FIntegratedPagedFacetCapture:TRuneHostEventHandler;
      FIntegratedPagedFacetEventJson,FIntegratedPagedFacetTokenJson,FIntegratedPagedFacetAckJson,FIntegratedPagedFacetIgnoredAckJson:string;
      FIntegratedPagedFacetIgnored:array of string; // one exact delivered never-read token
      FIntegratedPagedFacetIgnoredCancelAttempted,FIntegratedPagedFacetIgnoredAckAttempted:Boolean;
      FWindowReadCapture:TRuneHostEventHandler;
      FWindowReadWake:TNotifyEvent;
      FWindowReadNode:string;
      FWindowReadGeneration,FWindowReadDebt,FWindowReadTurn,FWindowRegistrationSerial:UInt64;
      FWindowReadReceipt:TRuneWindowReceipt;
      FWindowReadFinishJson:string;
      FWindowWakeDeferred:Boolean;
      FGuard: {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF};
      FPending: ERuneDispatchError;
      FFatalPending: Boolean;
      FOnControlEvent: TRuneHostEventHandler;
      FOnCloseQuery: TRuneHostCloseQuery;
      FCloseQueryTarget: TComponent; // weak; never call a component already in its destruction sequence
      FCloseQueryRevision: UInt64;
      FAskingClose: Boolean;
      FErrorSignal, FDetachHandler: TNotifyEvent;
      FRefreshing: Boolean;
      FRefreshIndex: Integer;
      FQueuedDeferred: Boolean;
      FDeferredNext: TRuneHostController;
      procedure OwnerOnly(const Op: string);
      procedure Lifecycle(const Op: string);
      procedure RequireTree;
      function TreePageBusy:Boolean;
      function FindTreePageScope(Scope:TRuneTreePageScope;Attachment:UInt64):Integer;
      procedure RetireTreePageScopes;
      procedure ClearRibbons;
      procedure ClearWindowReadTransport;
      function ReadIntegratedHeaderRaw(const Request:string;out Reply:string):Integer;
      function MatchIntegratedHeaderScope(const Reply:string;Capture:Boolean;out Retired:Boolean;AbortRequest:Boolean=False):Boolean;
      function IntegratedHeaderTerminal(Serial:UInt64):Boolean;
      function IntegratedPagedOwnerNativeBlocked:Boolean;
      function CustodialPagedDeniedNoHold:Boolean;
      function CustodialNoHoldReadAllowed(const Request:string):Boolean;
      function CustodialNoHoldDeclineAllowed(const Request:string):Boolean;
      function CustodialPagedInitialFinishAllowed(const Request:string):Boolean;
      function D1RequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
      function IntegratedHeaderProgrammaticHeld:Boolean;
      procedure ClearIntegratedHeaderProgrammatic;
      function ResolveIntegratedHeaderProgrammatic(Receiver:TComponent;Initial:Boolean;out ReceiptJson:string):Boolean;
      function DetailIdleForPaged:Boolean;
      function PagedIdleForDetail:Boolean;
      function HeaderStatusRaw(const Request:string):Integer;
      procedure RememberIgnoredHeader(const Receipt:string);
      function DrainIgnoredHeaders:Boolean;
      function IntegratedDetailHeld:Boolean;
      function IntegratedDetailDebt:Boolean;
      function ReadIntegratedDetailTreeV2FamilyRaw(out State:TRuneDetailTreeV2FamilyState):Integer;
      function IntegratedDetailTreeV2LocalLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;

      function IntegratedDetailTreeTransportModeCurrent(Receiver:TComponent;V2:Boolean):Boolean;
      function ReadIntegratedDetailTreeV2StableRaw(out State:TRuneDetailTreeV2StableFamily):Integer;
      procedure RouteIntegratedDetailTreeV2(const Event:TRuneHostEvent);
      function ReadIntegratedDetailTreeV2LeafStateRaw(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Integer;
      function IntegratedDetailTreeV2LocalLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;

      function ReadIntegratedDetailTreeStateRaw(out Reply:string):Integer;
      function DetailTreeRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
      procedure RememberIgnoredDetailTree(const TokenJson:string);
      function IntegratedDetailScopeJson:string;
      function ReadIntegratedDetailState(out Reply:string):Integer;
      function DetailRequestAdmission(const Request:string;ReadOnly:Boolean;BeforeDrain:Boolean=False):Integer;
      procedure RememberIgnoredDetail(const TokenJson:string);
      function DrainIgnoredDetails:Boolean;
      function IntegratedFacetHeld:Boolean;
      function IntegratedFacetDebt:Boolean;
      function ReadIntegratedFacetState(out Reply:string):Integer;
      function FacetTerminalRetireAllowed(const Request:string):Boolean;
      function FacetRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
      procedure RememberIgnoredFacet(const TokenJson:string);
      function DrainIgnoredFacets:Boolean;
      function IntegratedPagedFacetHeld:Boolean;
      function IntegratedPagedFacetDebt:Boolean;
      function ReadIntegratedPagedFacetState(out Reply:string):Integer;
      function PagedFacetTerminalRetireAllowed(const Request:string):Boolean;
      function PagedFacetRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
      procedure RememberIgnoredPagedFacet(const TokenJson:string);
      function DrainIgnoredPagedFacets(ExplicitRetry:Boolean=False):Boolean;
      function SpendWindowPermit(Receiver:TRuneOwnerWindowScope;Kind:TRuneWindowRawKind;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
      procedure ClearHost;
      function NeedHost: PRuneHost;
      procedure ValidateLease(const Op: string; const Lease: TRuneHostLease);
      function FindRoute(const Id, Kind: string; out Index: Integer): Boolean;
      procedure ChangeRoute(const Id, Kind: string; R: TRouteType; const Target: TMethod);
      procedure RemoveAt(Index: Integer);
      procedure Watch(const Target: TMethod);
      procedure SetOnEvent(Value: TRuneHostEventHandler);
      procedure SetOnQuery(Value: TRuneHostCloseQuery);
      function AllowsStandaloneClose: Boolean;
      procedure ValidateResult(const Op: string; Code: Integer);
      procedure Route(const Event: TRuneHostEvent);
      procedure Capture(const Node, Kind: string; Cause: TObject);
      procedure ForwardProvider(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
      procedure UnlinkDeferred;
      procedure FlagFailure;
      procedure LoadBytes(const Bytes: UTF8String; Receiver: TComponent; Handler: TRuneProjectionEventHandler; CloseQuery: TRuneHostCloseQuery; Refresh: TNotifyEvent; Claimed: Boolean;
        const Claims: array of TRuneRouteKey);
      procedure ReleaseRetiredProjection(Strict: Boolean);
      function GetAttached: Boolean;
      function ManagedMenuCallbackBlocked: Boolean;
    function ManagedMenuHostClosed: Boolean;
    protected
      /// <summary>Remove routes targeting destroyed components; non-component method targets must unregister before destruction.</summary>
      procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    public
      /// <summary>Create a lightweight component. No DLL, host, toolkit or window is initialized here.</summary>
      constructor Create(AOwner: TComponent); override;
      /// <summary>Reject unsafe destruction before the object is dismantled; optionally detach via the toolkit's registered lease handler.</summary>
      procedure BeforeDestruction; override;
      /// <summary>Release the tree, borrowed Ribbon wrappers and callback registry after owner-thread teardown.</summary>
      destructor Destroy; override;
      /// <summary>Release the native host for reuse. Idempotent before creation; refuses active binding, callback or window.</summary>
      procedure Close;
      /// <summary>Check the controller's local owner-thread, lease and callback/transition/standalone/Ribbon-operation guards without creating or changing the native host.</summary>
      /// <remarks>An outstanding toolkit attachment lease is rejected, even for a hidden slot. This is not an attached-surface preflight:
      /// after the application accepts and disarms teardown, close its toolkit binding first to return the lease, then close this controller.
      /// A third-party raw callback may still make the final native Close return BUSY. Only a successful Close consumes the host.</remarks>
      procedure CheckCanClose;
      /// <summary>Atomically replace the tree. The previous tree, generation and Ribbon references survive any rejected native load.</summary>
      /// <remarks>At most 16 MiB strictly encoded UTF-8. Exact handler subscriptions persist by node ID/kind after reload.</remarks>
      procedure LoadTree(const Json: string); overload;
      /// <summary>Read bounded, strict UTF-8 JSON (optional BOM) from the current position, including nonseekable streams.</summary>
      /// <remarks>No seek, close or rewind; at most 16 MiB excluding the optional three-byte BOM. Failed loads leave the old tree intact.</remarks>
      procedure LoadTree(Stream: TStream); overload;
      /// <summary>Atomically load a projected Unicode tree and adopt its previously unowned component as this generation's typed event receiver.</summary>
      /// <remarks>Prefer LoadVclForm or LoadLclForm. Handler must be a method of Receiver. On failure the caller keeps
      /// Receiver and the previous tree and routes survive. On success the controller owns Receiver until replacement,
      /// Close or destruction; do not transfer or free it. If unexpectedly removed, remaining non-explicit events fail
      /// closed until reload. Ribbon and explicit exact routes retain precedence; OnControlEvent is never reassigned.
      /// Do not run application logic in ownership notifications or a destructor. A custom receiver that vetoes
      /// BeforeDestruction remains owned (at most one retired receiver) and blocks subsequent replacement or close
      /// until its teardown is permitted. A post-commit disposal exception is available via CheckCallbackError.
      /// Optional ProjectionCloseQuery must belong to the same receiver. Only an OS close request in RunStandalone
      /// consults it, before OnCloseQuery; either may veto. It does not replace the ordinary handler.
      /// Optional ProjectionRefresh must likewise belong to Receiver. It is invoked only by RefreshProjection.</remarks>
      procedure LoadProjectedTree(const Json: string; Receiver: TComponent; Handler: TRuneProjectionEventHandler; ProjectionCloseQuery: TRuneHostCloseQuery = nil;
        ProjectionRefresh: TNotifyEvent = nil);
      /// <summary>Atomically replace the tree and adopt a receiver exclusively for a copied list of exact event keys.</summary>
      /// <remarks>Ownership and generation rules are as for LoadProjectedTree. Unlike a projected adapter, this receiver
      /// only sees its declared keys, and even rejection or an unexpected receiver removal consumes those events.
      /// Duplicate keys, existing exact routes, invalid wire names and the reserved ribbon_ namespace are rejected before
      /// native load. Other routes and fallback are unchanged. A successful replacement or Close releases the claims.
      /// No existing registration is silently replaced. The caller must declare keys appropriate to the loaded tree.</remarks>
      procedure LoadClaimedTree(const Json: string; Receiver: TComponent; Handler: TRuneProjectionEventHandler; const Claims: array of TRuneRouteKey);
      /// <summary>Explicitly synchronize the current source projection via its registered refresh method.</summary>
      /// <remarks>Owner-thread only. Requires a live source projection with a refresh method. Quiet model patches are allowed;
      /// nested projection refresh, controller lifecycle transitions and synthetic Press are prohibited on this thread.
      /// A handler exception propagates to the caller (or is retained by native dispatch if invoked inside an event).
      /// Refresh is not a native multi-widget atomic patch; already completed source/model changes are not rolled back.</remarks>
      procedure RefreshProjection;
      /// <summary>Register or replace the single handler for one exact ID/kind pair. A nil method removes it.</summary>
      /// <remarks>Registering over a current LoadClaimedTree key is an error, including a lost receiver's reserved keys.</remarks>
      procedure RegisterHandler(const Id, Kind: string; Handler: TRuneHostEventHandler);
      /// <summary>Install a typed, validated ordinary handler for control_action or control_change, replacing any prior route.</summary>
      procedure RegisterOrdinary(const Id, Kind: string; Handler: TRuneOrdinaryEventHandler);
      /// <summary>Install a typed rich handler for control_action, control_change or control_status, replacing any prior route.</summary>
      procedure RegisterRich(const Id, Kind: string; Handler: TRuneRichEventHandler);
      /// <summary>Remove the exact ID/kind subscription if present. A matching Ribbon or projection still has precedence over OnControlEvent.</summary>
      procedure Unregister(const Id, Kind: string);
      /// <summary>Return a borrowed name-bound Ribbon wrapper for the current tree generation. Never free the result.</summary>
      /// <remarks>After any successful LoadTree, Close or controller destruction the reference is invalid.
      /// Fetch Ribbon again before using it. Cache Generation only if external code must retain a reference.
      /// Install Ribbon handlers on this object. A matching installed Ribbon handler takes precedence over exact/fallback dispatch.</remarks>
      function Ribbon(const NodeName: string): TRuneRibbon;
      /// <summary>Return the controller-owned dispatcher for one opted-in managed Ribbon mount.</summary>
      /// <remarks>Install a toolkit deferred delivery and actual presentation check before registering
      /// declarations. Keep the same weak provider receiver for outstanding cleanup; never free the
      /// returned object. Reimport requires registration at the new native generation and revision.</remarks>
      function ManagedMenus(const NodeName: string; Provider: TRuneManagedMenuProvider): TRuneManagedMenus;
      /// <summary>Rearm the exact managed transport when a queued delivery finds a nested native callback.</summary>
      procedure DeferManagedMenuWake(Dispatcher: TRuneManagedMenus);
      /// <summary>Bind one source-owned Ribbon mount and typed Date/Search provider for this live controller.</summary>
      /// <remarks>Register the exact native generation and source on the returned dispatcher. Local Search draft/Clear is deferred presentation only; explicit Submit uses the existing native source receipt. Do not free the borrowed controller-owned dispatcher.</remarks>
      function RibbonSources(const NodeName:string;Provider:TRuneRibbonSourceProvider):TRuneRibbonSources;
      /// <summary>Check the exact already attached owner-editor host on its creator thread; no input or business action.</summary>
      function OwnerEditorHostMatches(Host:PRuneHost):Boolean;
      /// <summary>Internal registration for the existing source dispatcher and exact editor provider.</summary>
      function OwnerEditorSources(const NodeName:string;Provider:TRuneOwnerEditorProvider):TRuneRibbonSources;
      /// <summary>Read the exact portable two-field model and optional actual focused presentation.</summary>
      /// <remarks>DocumentEpoch zero discovers the current epoch before initial installation. No input or source action.</remarks>
      function OwnerEditorModel(const NodeName:string;ExpectedControllerGeneration,DocumentEpoch:UInt64):TRuneOwnerEditorSnapshot;
      /// <summary>Install the initial typed cohort at the exact current controller generation and document epoch.</summary>
      /// <remarks>Initial group generation and field occurrences are zero. This does not synthesize focus, keyboard input or callbacks.</remarks>
      procedure InstallOwnerEditorAt(const NodeName:string;ExpectedControllerGeneration,DocumentEpoch:UInt64;const Group:TRuneOwnerEditorGroup);
      /// <summary>Post exact pending source delivery after native callback unwind, never source business.</summary>
      procedure DeferRibbonSourceWake(Dispatcher:TRuneRibbonSources);
      /// <summary>Internal preflight guard, excluding the currently executing source dispatcher itself.</summary>
      function RibbonSourceClaimBlocked:Boolean;
      /// <summary>New source business only: also reject unresolved owner-cell raw claim/fault, never terminal cleanup.</summary>
      function RibbonSourceNewBusinessBlocked:Boolean;
      /// <summary>Post exact owed source work after a managed owner turn settles.</summary>
      procedure ManagedDeliverySettled;
      /// <summary>Post existing managed work after a source owner turn settles.</summary>
      procedure SourceDeliverySettled;
      /// <summary>Internal exact owner-cell actual provider turn, distinct from unresolved raw claim debt.</summary>
      function BeginOwnerCellSourceTurn(const Id:string;ClaimId:UInt64):Boolean;
      /// <summary>End only the matching actual owner-cell turn and post existing deferred work, without business.</summary>
      procedure EndOwnerCellSourceTurn(const Id:string;ClaimId:UInt64);
      /// <summary>Internal exact weak owner-tree scope registration for one current named node.</summary>
      function RegisterTreePageScope(const NodeName:string;Scope:TRuneTreePageScope):UInt64;
      /// <summary>Retire only the matching registration and all its actual bound old page work.</summary>
      procedure ReleaseTreePageScope(Scope:TRuneTreePageScope;Attachment:UInt64);
      /// <summary>Read only the exact current document/registration identity.</summary>
      function TreePageScopeLive(Scope:TRuneTreePageScope;Attachment:UInt64):Boolean;
      /// <summary>Internal raw publication transport inside the exact prepared owner-tree turn.</summary>
      /// <remarks>Return status directly before any post-return error conversion; caller settles native outcome.</remarks>
      function OwnerTreeRawPatch(Scope:TRuneTreePageScope;Attachment:UInt64;const Permit:TRuneTreeRawPermit;const Patch:UTF8String;
        Buffer:PAnsiChar;Capacity:Cardinal;out Required:Cardinal;out EnteredNative:Boolean):Integer;
      /// <summary>Internal detached raw read for the exact current owner-tree scope.</summary>
      function OwnerTreeRawGet(Scope:TRuneTreePageScope;Attachment:UInt64;const Permit:TRuneTreeRawPermit;
        Buffer:PAnsiChar;Capacity:Cardinal;out Required:Cardinal):Integer;
      /// <summary>Post-only reciprocal owner delivery wake after exact tree page work leaves its guard.</summary>
      procedure TreePageDeliverySettled;
      /// <summary>Install a Ribbon handler whose component receiver is weakly observed. Nil clears the selected handler.</summary>
      /// <remarks>Prefer this over directly assigning a raw TRuneRibbon event. Raw method targets must otherwise outlive the wrapper or unregister in their own teardown.</remarks>
      procedure SetRibbonHandler(const NodeName: string; Kind: TRuneHostRibbonHandlerKind; Handler: TRuneRibbonAction);
      /// <summary>Install a weakly observed Ribbon property provider; controller will clear the method when its receiving component is removed.</summary>
      procedure SetRibbonProvider(const NodeName: string; Provider: TRuneRibbonProvider);
      /// <summary>Run the registered Ribbon property provider. Prevent tree or host teardown while polling; recheck the weak receiver for each item.</summary>
      procedure RefreshRibbon(const NodeName: string);
      /// <summary>Read an ordinary widget through its existing versioned control API.</summary>
      function ReadControl(const Id: string): TRuneControlState;
      /// <summary>Apply selected ordinary fields with the native snapshot's generation and revision checks.</summary>
      procedure ApplyControl(const Desired: TRuneControlState; Fields: TRuneControlFields);
      /// <summary>Read a rich widget through its existing versioned control API.</summary>
      function ReadRich(const Id: string): TRuneRichState;
      /// <summary>Apply selected rich fields against the supplied snapshot; no second shadow state is maintained.</summary>
      procedure ApplyRich(const Desired: TRuneRichState; Fields: TRuneRichFields);
      /// <summary>Read the authoritative classic edit snapshot, including text, revision and Unicode scalar caret.</summary>
      /// <remarks>Owner-thread only, current loaded generation. This is the native JSON, not a projected control value.</remarks>
      function ReadEditJson(const Id: string): string;
      /// <summary>Read one explicit owner table's native snapshot, including its current version and eligibility.</summary>
      function ReadTableJson(const Id: string): string;
      /// <summary>Install or atomically replace a complete owner table using strict JSON.
      /// Returns the version committed by the patch itself, not a later readback.</summary>
      procedure PatchTableJson(const Id, Patch: string; out Generation, Revision: UInt64);
      /// <summary>Read the detached opt-in owner-cell state.</summary>
      function ReadTableCellJson(const Id:string):string;
      /// <summary>Verify the exact borrowed current C owner-cell callback; never a synthetic/manual copied event.</summary>
      function IsCurrentOwnerCellEvent(const Event:TRuneHostEvent):Boolean;
      /// <summary>Exact borrowed native host still belongs to this attached document.</summary>
      function OwnerCellHostMatches(Host:PRuneHost):Boolean;
      /// <summary>Internal exact borrowed current window offer, never a manually copied event.</summary>
      function IsCurrentOwnerWindowEvent(const Event:TRuneHostEvent):Boolean;
      /// <summary>Internal weak exact window callback registration for the single owner read lane.</summary>
      procedure RegisterOwnerWindowTransport(Receiver:TRuneOwnerWindowScope;const Id:string;Capture:TRuneHostEventHandler;Wake:TNotifyEvent);
      /// <summary>Internal retirement of the matching weak transport registration only.</summary>
      procedure UnregisterOwnerWindowTransport(Receiver:TRuneOwnerWindowScope);
      /// <summary>Post-only wake of previously captured exact window work; no inline provider call.</summary>
      procedure DeferOwnerWindowWake(Receiver:TComponent);
      /// <summary>Internal exclusive native integrated header event transport.</summary>
      procedure RegisterIntegratedHeaderTransport(Receiver:TComponent;const Id:string;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact header transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedHeaderTransport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current header transport registration.</summary>
      function IntegratedHeaderTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Locally reserve only the exact receipt from the current native callback.</summary>
      function BeginIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Reserve one exact programmatic width on the owner turn; true means actual issued Offered receipt, not source effect.</summary>
      function BeginIntegratedHeaderProgrammaticReceipt(Receiver:TComponent;const Request:string;out ReceiptJson:string):Boolean;
      /// <summary>Read-only recovery of a failed initial reservation, for exact decline/terminal cleanup only; never repeat status or Apply.</summary>
      function RetryIntegratedHeaderProgrammaticReceipt(Receiver:TComponent;out ReceiptJson:string):Boolean;
      /// <summary>True while exact outcome remains unresolved; normal source/close gates remain held.</summary>
      function IntegratedHeaderProgrammaticPending(Receiver:TComponent):Boolean;
      /// <summary>Release only after the controller observed exact terminal or no-effect decline.</summary>
      function EndIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Internal explicit custodial paged receipt: arm only the exact retained root receipt.</summary>
      function ArmIntegratedPagedOwnerReceipt(Receiver:TComponent;const Receipt:TRuneIntegratedReceipt):Boolean;
      /// <summary>Local guard opens only after the exact admission hook has returned a definite disposition.</summary>
      function ConfirmIntegratedPagedOwnerAdmission(Receiver:TComponent;const Receipt:TRuneIntegratedReceipt;Admission:TRunePagedOwnerAdmission):Boolean;
      /// <summary>Latch exceptional posted dispatch uncertainty on the exact retained receiver/serial; no native operation.</summary>
      function HoldIntegratedPagedOwnerDispatch(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Fail-closed local hold of an already retained receiver/serial when no-call proof cannot bind.</summary>
      function HoldIntegratedPagedOwnerUnbound(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Verify the same actual terminal and latch positive native ACK before any callback or local release.</summary>
      function AckIntegratedPagedOwnerReceipt(Receiver:TComponent;const Terminal:TRuneIntegratedTransaction):Boolean;
      /// <summary>Local-only known ACK observation. Never performs a native read or repeats ACK.</summary>
      function IntegratedPagedOwnerAckKnown(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Observe the exact known terminal ACK for the retained paged owner receipt, without replaying Finish.</summary>
      function ObserveIntegratedPagedOwnerAck(Receiver:TComponent;Serial:UInt64;out Terminal:TRuneIntegratedTransaction):Boolean;
      /// <summary>Local-only release after independently confirmed owner custody completion. Ignored work stays deferred.</summary>
      function ReleaseIntegratedPagedOwnerAck(Receiver:TComponent;const Terminal:TRuneIntegratedTransaction):Boolean;
      /// <summary>Send the typed read-only header request through its exact registered receiver.</summary>
      function IntegratedHeaderRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Send one permitted header request through the exact registered receiver.</summary>
      function IntegratedHeaderStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Internal opt-in detail receiver on the already registered exact root owner.</summary>
      procedure RegisterIntegratedDetailTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact detail transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedDetailTransport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current detail transport registration.</summary>
      function IntegratedDetailTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Reserve only this current native callback token; no root claim or inline provider read.</summary>
      function BeginIntegratedDetailReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Release only after actual same terminal identity and its explicit native acknowledgement.</summary>
      function EndIntegratedDetailReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
      /// <summary>Send the typed read-only detail request through its exact registered receiver.</summary>
      function IntegratedDetailRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Send one permitted detail request through the exact registered receiver.</summary>
      function IntegratedDetailStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Explicit owner-turn retry of exact never-read ignored detail tokens before disable/close.</summary>
      function RetryIntegratedDetailIgnored(Receiver:TComponent):Boolean;
      /// <remarks>Uses the same root receiver; does not create a separate child source writer or public Load route.</remarks>
      /// <summary>Register the dedicated V2 detail-family receiver at its expected root pair without native enable; never falls back to V1.</summary>
      procedure RegisterIntegratedDetailTreeV2Transport(Receiver:TComponent;const ExpectedPairJson:string;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact detail tree V2 transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedDetailTreeV2Transport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current detail tree V2 transport registration.</summary>
      function IntegratedDetailTreeV2TransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Capture exact native load token for registered V2 receiver before posted work.</summary>
      function BeginIntegratedDetailTreeV2LoadCapture(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken):Boolean;
      /// <summary>Observe receiver-owned ignored V2 load token without claiming or invoking provider.</summary>
      function PeekIntegratedDetailTreeV2IgnoredLoad(Receiver:TComponent;out Token:TRuneIntegratedDetailTreeToken):Boolean;
      /// <summary>Acquire exact ignored V2 load-token custody for no-call settlement.</summary>
      function BeginIntegratedDetailTreeV2IgnoredLoad(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken):Boolean;
      /// <summary>Observe exact registered V2 family state including native debt and terminal identities.</summary>
      function IntegratedDetailTreeV2FamilyState(Receiver:TComponent;out State:TRuneDetailTreeV2FamilyState):Boolean;
      /// <summary>Read exact native detached child for registered receiver and load token.</summary>
      function IntegratedDetailTreeV2ReadChild(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;
      /// <summary>Submit one typed V2 family lifecycle status through exact receiver.</summary>
      function IntegratedDetailTreeV2ReadStatus(Receiver:TComponent;const Request:TRuneDetailTreeV2ReadRequest):Integer;
      /// <summary>Complete local V2 load custody only after matching family read terminal ACK is observed.</summary>
      function EndIntegratedDetailTreeV2ReadTerminal(Receiver:TComponent;const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;

      /// <summary>Capture exact issued leaf receipt for registered V2 receiver.</summary>
      function BeginIntegratedDetailTreeV2LeafCapture(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt):Boolean;
      /// <summary>Acquire exact ignored leaf-receipt custody for no-call settlement.</summary>
      function BeginIntegratedDetailTreeV2IgnoredLeaf(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt):Boolean;
      /// <summary>Observe receiver-owned ignored leaf receipt without provider call.</summary>
      function PeekIntegratedDetailTreeV2IgnoredLeaf(Receiver:TComponent;out Receipt:TRuneDetailTreeV2Receipt):Boolean;
      /// <summary>Observe exact receipt-specific native leaf debt and terminal state.</summary>
      function IntegratedDetailTreeV2LeafState(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;
      /// <summary>Read exact native leaf child payload for registered receipt.</summary>
      function IntegratedDetailTreeV2LeafChild(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;
      /// <summary>Submit one typed leaf lifecycle status under exact registered receiver.</summary>
      function IntegratedDetailTreeV2LeafStatus(Receiver:TComponent;const Request:TRuneDetailTreeV2LeafRequest):Integer;
      /// <summary>Verify exact stable mounted child publication, pair and observed witness.</summary>
      function IntegratedDetailTreeV2StableMount(Receiver:TComponent;const Publication:TRuneIntegratedDetailTreePublication;
        const Pair:TRuneIntegratedPairStamp;const Expected:TRuneDetailTreeV2Snapshot):Boolean;
      /// <summary>Verify exact observed collapse of supplied publication and pair.</summary>
      function IntegratedDetailTreeV2CollapsedMount(Receiver:TComponent;const Publication:TRuneIntegratedDetailTreePublication;
        const Pair:TRuneIntegratedPairStamp):Boolean;
      /// <summary>Complete local leaf custody after exact receipt-specific terminal ACK readback; the caller separately proves the stable mount and current source witness.</summary>
      function EndIntegratedDetailTreeV2LeafTerminal(Receiver:TComponent;const Terminal:TRuneDetailTreeV2Terminal):Boolean;

      /// <summary>Register dedicated passive V1 receiver at expected current root pair, without enabling family.</summary>
      procedure RegisterIntegratedDetailTreeTransport(Receiver:TComponent;const ExpectedPairJson:string;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact detail tree transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedDetailTreeTransport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current detail tree transport registration.</summary>
      function IntegratedDetailTreeTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Observational retained C2 local custody/lost receiver, no native operation or source authority.</summary>
      function IntegratedDetailTreeLocalDebt(Receiver:TComponent):Boolean;
      /// <summary>Capture exact issued passive family token before posted read.</summary>
      function BeginIntegratedDetailTreeCapture(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Release local failed capture custody according to exact token contract, without granting source authority.</summary>
      procedure AbandonIntegratedDetailTreeCapture(Receiver:TComponent;const TokenJson:string);
      /// <summary>Observe exact ignored passive detail token without invoking provider.</summary>
      function PeekIntegratedDetailTreeIgnored(Receiver:TComponent;out TokenJson:string):Boolean;
      /// <summary>Acquire exact ignored passive load-token custody for no-call settlement.</summary>
      function BeginIntegratedDetailTreeIgnored(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Send the typed read-only detail tree request through its exact registered receiver.</summary>
      function IntegratedDetailTreeRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Send one permitted detail tree request through the exact registered receiver.</summary>
      function IntegratedDetailTreeStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Complete exact local passive family custody after matching terminal ACK.</summary>
      function EndIntegratedDetailTreeTerminal(Receiver:TComponent;const TerminalJson:string;CapturedLoad:Boolean):Boolean;
      /// <summary>Same root receiver, before first facet-enabled pair is installed. Separate read lane, no root source claim.</summary>
      procedure RegisterIntegratedFacetTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact facet transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedFacetTransport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current facet transport registration.</summary>
      function IntegratedFacetTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Capture exact facet read token for registered receiver.</summary>
      function BeginIntegratedFacetReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Complete exact local facet read custody after matching terminal acknowledgement.</summary>
      function EndIntegratedFacetReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
      /// <summary>Send the typed read-only facet request through its exact registered receiver.</summary>
      function IntegratedFacetRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Send one permitted facet request through the exact registered receiver.</summary>
      function IntegratedFacetStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Root-scoped grouped/paged read receiver. Explicit registration before the first live pair.</summary>
      procedure RegisterIntegratedPagedFacetTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact paged facet transport receiver only under its settled custody contract.</summary>
      procedure UnregisterIntegratedPagedFacetTransport(Receiver:TComponent);
      /// <summary>Check that supplied receiver owns current paged facet transport registration.</summary>
      function IntegratedPagedFacetTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Capture exact issued paged facet read token for registered receiver.</summary>
      function BeginIntegratedPagedFacetReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Complete exact local paged read custody after matching terminal identity and acknowledgement.</summary>
      function EndIntegratedPagedFacetReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string;RecoverReplacedAck:Boolean=False):Boolean;
      /// <summary>Send the typed read-only paged facet request through its exact registered receiver.</summary>
      function IntegratedPagedFacetRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Send one permitted paged facet request through the exact registered receiver.</summary>
      function IntegratedPagedFacetStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Retry exact ignored paged read cleanup on owner turn, not source Apply.</summary>
      function RetryIntegratedPagedFacetIgnored(Receiver:TComponent;ExplicitCleanup:Boolean=False):Boolean;
      /// <summary>Retry exact ignored facet read cleanup on owner turn, not source Apply.</summary>
      function RetryIntegratedFacetIgnored(Receiver:TComponent):Boolean;
      /// <summary>Internal new-read admission guard, distinct from exact owed cleanup.</summary>
      function OwnerWindowNewBusinessBlocked:Boolean;
      /// <summary>Stage an exact read-only ordered window over the already installed owner-cell page.</summary>
      /// <remarks>Win64 only. Prefer TRuneOwnerWindowController.StageNew on a fresh unattached document.</remarks>
      procedure InstallOwnerWindow(const Id:string;ExpectedGeneration:UInt64;const Expected:TRuneWindowVersion;const Order:TRuneWindowOrder;const Range:TRuneWindowRange;const Anchor:TRuneWindowAnchor);
      /// <summary>Read canonical bounded page and distinct source anchor, without granting any source action.</summary>
      function ReadOwnerWindow(const Id:string;ExpectedGeneration:UInt64):TRuneWindowState;
      /// <summary>Internal exact single-use claim transport; application providers cannot mint a permit.</summary>
      function ClaimOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
      /// <summary>Internal begin of the matching actual owner read turn.</summary>
      function BeginOwnerWindowReadTurn(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
      /// <summary>Internal end of that exact actual read turn; post existing deferred work only.</summary>
      procedure EndOwnerWindowReadTurn(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit);
      /// <summary>Internal one-use publication of the exact detached read result after provider return.</summary>
      function PublishOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit;const Data:TRuneTableSnapshot;const Presentation:TRuneTableCellPresentation):Integer;
      /// <summary>Internal settlement of the exact old read debt; does not repeat source work.</summary>
      function FinishOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
      /// <summary>Internal decline of the exact prior offer without a provider call.</summary>
      function DeclineOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
      /// <summary>Retire the exact read cache and old publication authority before source changes.</summary>
      procedure RetireOwnerWindow(const Id:string;ExpectedGeneration:UInt64;const Expected:TRuneWindowVersion);
      /// <summary>Publish one exact owner-cell mutation before starting its VCL binding.</summary>
      procedure PatchTableCellJson(const Id,Patch:string;out Generation,Revision:UInt64);
      /// <summary>Internal typed controller operation: consume one exact proposal outside native callbacks.</summary>
      function ClaimTableCellRaw(const Id:string;Serial,ExpectedGeneration,ExpectedRevision,ExpectedSource:UInt64;out Claim:TRuneTableCellClaimV1):Boolean;
      /// <summary>Internal typed controller operation: finish or mark the current exact claim.</summary>
      procedure ReplyTableCellRaw(const Id:string;ClaimId:UInt64;const Json:string;out Reply:TRuneTableCellReplyV1);
      /// <summary>True after an explicit cell mode was enabled in this tree, before binding.</summary>
      property HasOwnerCellMode:Boolean read FHasOwnerCells;
      /// <summary>Apply a native revision-aware edit JSON patch without generating a synthetic change event.</summary>
      /// <remarks>Use the current edit snapshot or accepted native event revision. A stale ignored patch raises a bridge
      /// error with Status=RUNE_STALE. Force explicitly overrides revision protection. Caret offsets are Unicode scalars.</remarks>
      procedure PatchEditJson(const Id, Patch: string);
      /// <summary>Atomically replace stock button artwork and optional captions in the current tree.
      /// No user event, source component mutation, or tree remount is generated.</summary>
      procedure PatchButtonFaces(const Patches: TRuneButtonFacePatches);
      /// <summary>Apply a face batch only to the exact current controller generation. A retired queued source
      /// update cannot modify a replacement tree even when its button IDs are identical.</summary>
      procedure PatchButtonFacesAt(ExpectedGeneration: UInt64; const Patches: TRuneButtonFacePatches);
      /// <summary>Replace one stock button face without replacing its semantic control.</summary>
      procedure SetButtonFace(const Id: string; const Face: TRuneButtonFace);
      /// <summary>Quietly replace all items and selection flags on a stock list, without emitting select events.</summary>
      /// <remarks>As with any raw patch, do not write facets owned by a binding session.</remarks>
      procedure PatchListItemsJson(const Id, Json: string);
      /// <summary>Quietly patch an authored input. ComboBox accepts an atomic options plus selected snapshot.</summary>
      /// <remarks>Use typed bindings for model-owned fields; raw writes must not compete with a binding.</remarks>
      procedure PatchInputJson(const Id, Json: string);
      /// <summary>Patch the authoritative text of a supported node without generating a synthetic application event.</summary>
      procedure SetText(const Id, Value: string);
      /// <summary>Atomically replace the named image using encoded in-memory PNG bytes (2 MiB maximum).
      /// Empty bytes clear the image. Validation failure preserves the current image; no file is opened.</summary>
      procedure SetImagePng(const Id: string; const Bytes: TBytes);
      /// <summary>Clear the named image without changing layout or issuing a user event.</summary>
      procedure ClearImage(const Id: string);
      /// <summary>Silently set a finite normalized value in [0,1] on progress or an authored motion node; a checkbox accepts only 0 or 1.</summary>
      /// <remarks>The native SDK checks the target and range. Setting an authored motion value takes control back from its managed animation.
      /// No user event is emitted. This updates Rune; it does not set the projected source component's property.</remarks>
      procedure SetValue(const Id: string; Value: Single);
      /// <summary>Silently mirror a Boolean checkbox state into Rune. Supply the ID of the checkbox to update.</summary>
      /// <remarks>This convenience writes 0 or 1 through the same normalized-value API as SetValue. It does not independently
      /// verify that the target is a checkbox. It emits no event and never changes the source toolkit control.</remarks>
      procedure SetChecked(const Id: string; Value: Boolean);
      /// <summary>Enable or disable interaction with the named node.</summary>
      procedure SetEnabled(const Id: string; Value: Boolean);
      /// <summary>Show or hide the named subtree without replacing the tree or invalidating its handles.</summary>
      procedure SetVisible(const Id: string; Value: Boolean);
      /// <summary>Validate and apply up to 32,768 named visibility flags together without replacing the tree.</summary>
      /// <remarks>Owner-thread only. Empty batches are a no-op. The native owner rejects unknown or duplicate
      /// names before touching any target. Responsive docks release or reclaim their reference layout space;
      /// the native tree generation, unaffected focus and edit history are not reset.</remarks>
      procedure SetVisibilityBatch(const Patch: array of TRuneNodeVisibility);
      /// <summary>Set the Rune host's System/Light/Dark policy. Does not recolor a native VCL, FMX or LCL sibling.</summary>
      /// <remarks>May be set before LoadTree; this creates the native host on first use without creating a window.</remarks>
      procedure SetTheme(Value: TRuneThemeMode);
      /// <summary>Read the requested policy, effective Rune palette and source of the decision. Reading creates the native host on first use.</summary>
      function Theme: TRuneThemeState;
      /// <summary>Render the current tree into a local PNG using Rune's headless CPU renderer. This is not an OS/compositor screenshot.</summary>
      procedure RenderHeadlessPng(const FileName: string; Width, Height: Cardinal);
      /// <summary>Invoke the native press command and report any synchronous callback error after returning from the ABI.</summary>
      procedure Press(const Id: string);
      /// <summary>Start one borrowing native attachment. The returned host is valid only through the matching EndAttach.</summary>
      function BeginAttach(out Lease: TRuneHostLease): PRuneHost;
      /// <summary>Release after the native session has closed successfully; never use this to mask failed shutdown.</summary>
      procedure EndAttach(var Lease: TRuneHostLease);
      /// <summary>Veto toolkit close before any raw unbind while an integrated owner is registered.</summary>
      procedure CheckCanEndAttach(const Lease:TRuneHostLease);
      /// <summary>Associate a transport-only post/wake with a lease, once per pending failure. Nil clears the signal.</summary>
      /// <remarks>Do not run application logic, destroy objects or call back into Rune here. CheckCallbackError on the queued owner-thread turn.</remarks>
      procedure SetDeferredErrorSignal(const Lease: TRuneHostLease; Signal: TNotifyEvent);
      /// <summary>For a posted error delivery that finds a nested native callback, rearm one notification after the outermost callback unwinds.</summary>
      procedure DeferErrorSignal(const Lease: TRuneHostLease);
      /// <summary>Optionally detach the real toolkit surface synchronously on normal controller destruction; it must call EndAttach on success.</summary>
      procedure SetDetachHandler(const Lease: TRuneHostLease; Detach: TNotifyEvent);
      /// <summary>Run the native blocking window on the owner thread. The active projection and OnCloseQuery can each veto OS close.</summary>
      /// <remarks>Callbacks are evaluated in that order, each initially allowed. A lost projected receiver with a registered
      /// close policy, an exception or a nested close request vetoes the attempt. Replacing or removing the ordinary
      /// close handler during either vote invalidates consent to that attempt. Errors are reported after the window loop exits.
      /// Explicit Close, replacement, detach, destruction and embedded toolkit windows do not invoke these queries.</remarks>
      procedure RunStandalone(const Title: string; Width, Height: Cardinal);
      /// <summary>Raise and clear the first retained callback error on the owner thread, never across a foreign callback frame.</summary>
      procedure CheckCallbackError;
      /// <summary>Whether this thread is inside controller dispatch or a guarded projection refresh; destructive work must be deferred.</summary>
      function CallbackActive: Boolean;
      /// <summary>Whether this controller has accepted a tree that is still live.</summary>
      property HasTree: Boolean read FHasTree;
      /// <summary>This Pascal controller's local lifecycle serial. A successful replacement or closing a live host invalidates old Ribbon references.</summary>
      /// <remarks>This is not a native widget or Ribbon version. Do not pass it to ApplyAt or UpdateAt; obtain the expected version from the corresponding native snapshot.</remarks>
      property Generation: UInt64 read FGeneration;
      /// <summary>True while the toolkit has an outstanding native host lease.</summary>
      property Attached: Boolean read GetAttached;
      /// <summary>True only while this controller's native blocking window is running.</summary>
      property RunningStandalone: Boolean read FRunning;
      /// <summary>Fallback if no Ribbon handler, explicit exact route or current projected event consumer claimed the event.</summary>
      property OnControlEvent: TRuneHostEventHandler read FOnControlEvent write SetOnEvent;
      /// <summary>Optional ordinary standalone close query. It cannot undo a projection veto. An exception is retained and vetoes that close request.</summary>
      property OnCloseQuery: TRuneHostCloseQuery read FOnCloseQuery write SetOnQuery;
    end;

    /// <summary>True on this thread during native event/close-query dispatch, deferred notifications or guarded projection refresh.</summary>
  function RuneHostCallbackActive: Boolean;
  /// <summary>Pure local C2 custody predicate; does not establish transport or native authority.</summary>
  function RuneIntegratedDetailTreeLocalCustody(Registered,Unknown,TransportCurrent,HasEvent,HasToken,HasAck,HasIgnored:Boolean):Boolean;

implementation

uses RuneWireUtf8, RuneBindingJson, RuneTableHeaderController, RuneTableHeaderModel
{$IF DEFINED(MSWINDOWS)}
    , {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    , RuneFpcFloatEnv
{$ENDIF}
    ;

const
  MaxBytes = 16 * 1024 * 1024;
threadvar NativeCallbackDepth, StandaloneDepth, ProjectionRefreshDepth: Integer;
DeferredHead:
TRuneHostController;

var
  TicketLock: {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF};
  LastTicket: UInt64;

function RuneHostCallbackActive: Boolean;
begin
  Result := (NativeCallbackDepth <> 0) or (ProjectionRefreshDepth <> 0)
end;

function ThreadIdNow: NativeUInt; inline;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetCurrentThreadId;
{$ELSEIF DEFINED(FPC)}
  Result := System.GetCurrentThreadID;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
end;

procedure Busy(const Op, Why: string);
begin
  raise ERuneBridgeBusyError.CreateStatus(Op, RUNE_BUSY, Why)
end;

function WireName(const Name: string): UTF8String;
begin
  if Name = '' then
    raise ERuneProtocolError.Create('A nonempty wire identifier is required');
  Result := WireEncode(Name);
  if Length(Result) > MaxBytes then
    raise ERuneProtocolError.Create('Identifier exceeds the native UTF-8 limit');
end;

function TextOrEmpty(const S: UTF8String): PAnsiChar; inline;
const
  Empty: AnsiChar = #0;
begin
  if Length(S) = 0 then
    Result := @Empty
  else
    Result := PAnsiChar(S)
end;

function CompareExact(const A, B: string): Integer;
var
  I, N: Integer;
begin
  N := Length(A);
  if Length(B) < N then
    N := Length(B);
  for I := 1 to N do
    if A[I] <> B[I] then
      Exit(Ord(A[I]) - Ord(B[I]));
  if Length(A) < Length(B) then
    Exit(-1);
  if Length(A) > Length(B) then
    Exit(1);
  Result := 0;
end;

function OwnedUtf8(P: PAnsiChar): string;
var
  Bytes: UTF8String;
  Tail: PAnsiChar;
begin
  if P = nil then
    Exit('');
  Tail := P;
  while Tail^ <> #0 do
    Inc(Tail);
  SetString(Bytes, P, Tail - P);
  Result := {$IFDEF FPC}UTF8Decode(Bytes){$ELSE}UTF8ToString(Bytes){$ENDIF};
end;

procedure LeaveCallback; forward;
procedure NotifyNative(Ctx: Pointer; Name, Kind, Payload: PAnsiChar); cdecl; forward;
function QueryNative(Ctx: Pointer): Integer; cdecl; forward;

constructor TRuneHostController.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FOwnerThread := ThreadIdNow;
  FGuard := {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF}.Create;
end;

procedure TRuneHostController.OwnerOnly(const Op: string);
begin
  if ThreadIdNow <> FOwnerThread then
    raise ERuneBridgeThreadError.CreateStatus(Op, RUNE_WRONG_THREAD, 'controller owner thread required');
  if FProjectionComponentBusy then
    Busy(Op, 'do not use the controller from projection ownership notifications or disposal');
end;

procedure TRuneHostController.Lifecycle(const Op: string);
var
  I: Integer;
begin
  OwnerOnly(Op);
  if (NativeCallbackDepth <> 0) or (ProjectionRefreshDepth <> 0) or FTransition or FRunning or
    ((FManagedMenus <> nil) and FManagedMenus.Active) or ((FRibbonSources<>nil) and FRibbonSources.Active) or(FWindowReadDebt<>0)or(FWindowReadTurn<>0)or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or TreePageBusy then
    Busy(Op, 'defer until the current callback, refresh, transition or window run has returned');
  for I := 0 to High(FRibbons) do
    if FRibbons[I].Instance.OperationActive then
      Busy(Op, 'defer until the active Ribbon stream or property provider has returned');
end;

function TRuneHostController.GetAttached: Boolean;
begin
  Result := FTicket <> 0
end;

function TRuneHostController.CallbackActive: Boolean;
begin
  OwnerOnly('callback state');
  Result := RuneHostCallbackActive or ((FManagedMenus<>nil) and FManagedMenus.Active) or ((FRibbonSources<>nil) and FRibbonSources.Active) or (FCellClaimId<>0) or FCellClaimBlocked or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailHeld or IntegratedFacetHeld or IntegratedPagedFacetHeld or TreePageBusy
end;

function TRuneHostController.ManagedMenuCallbackBlocked: Boolean;
begin
  OwnerOnly('managed menu callback state');
  // The dispatcher's own Active guard is separate; validation/claim may read
  // the applied toolkit witness, but native callback and transition reentry is forbidden.
  Result := RuneHostCallbackActive or FTransition or FRunning or ((FRibbonSources<>nil) and FRibbonSources.Active) or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or TreePageBusy
end;

function TRuneHostController.ManagedMenuHostClosed:Boolean;
begin
  OwnerOnly('managed menu host terminal state');
  Result:=FHost=nil
end;

function TRuneHostController.RibbonSourceClaimBlocked:Boolean;
begin
  OwnerOnly('Ribbon source claim state');
  // Its own Active guard blocks lifecycle elsewhere, not exact source preflight.
  Result:=RuneHostCallbackActive or FTransition or FRunning or
    ((FManagedMenus<>nil) and FManagedMenus.Active) or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or TreePageBusy
  // An unresolved old cell receipt is not a live application callback.
  // Do not suppress another lane's exact terminal cleanup indefinitely.
end;

function TRuneHostController.RibbonSourceNewBusinessBlocked:Boolean;
begin
  Result:=RibbonSourceClaimBlocked or(FCellClaimId<>0) or FCellClaimBlocked or(FWindowReadDebt<>0)
end;

procedure TRuneHostController.ClearRibbons;
var
  I: Integer;
begin
  ClearWindowReadTransport;FSourceWakeDeferred:=False;
  if FRibbonSources<>nil then begin
    FRibbonSources.Retire(FHost=nil);
    FreeAndNil(FRibbonSources)
  end;
  for I := 0 to High(FRibbons) do
    FRibbons[I].Instance.Free;
  SetLength(FRibbons, 0);
end;

procedure TRuneHostController.TProjectionSlot.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (AComponent <> nil) and ((AComponent = FReceiver) or (AComponent.Owner = Self)) then
  begin
    // TComponent normally broadcasts its own insertion/removal to all children, including
    // the child being transferred. None of the private slot's ownership notifications are
    // application events. On rollback, a throwing receiver must never prevent RTL detachment.
    if Operation = opRemove then
    begin
      RemoveFreeNotification(AComponent);
      if AComponent = FReceiver then
      begin
        FReceiver := nil;
        FHandler := nil;
        FCloseQuery := nil;
        FRefresh := nil
      end;
    end;
    Exit;
  end;
  inherited;
end;

procedure TRuneHostController.TProjectionSlot.Reserve(AReceiver: TComponent; Handler: TRuneProjectionEventHandler; CloseQuery: TRuneHostCloseQuery; Refresh: TNotifyEvent);
begin
  // A private component owner is a unique reservation, including across unrelated controllers.
  // It also delivers opRemove before an externally freed or reparented receiver could be called again.
  FReceiver := AReceiver;
  FHandler := Handler;
  FCloseQuery := CloseQuery;
  FRefresh := Refresh;
  FRequiresCloseQuery := Assigned(CloseQuery);
  InsertComponent(AReceiver);
  if (FReceiver = nil) or (FReceiver.Owner <> Self) then
    raise ERuneProtocolError.Create('The projected event receiver did not remain in its owning slot');
end;

procedure TRuneHostController.TProjectionSlot.Rollback;
var
  R: TComponent;
begin
  R := FReceiver;
  FHandler := nil;
  FCloseQuery := nil;
  FRefresh := nil;
  if (R <> nil) and (R.Owner = Self) then
    RemoveComponent(R);
  FReceiver := nil;
end;

function TRuneHostController.TProjectionSlot.ResolveCloseQuery(out Query: TRuneHostCloseQuery): Boolean;
begin
  Query := nil;
  if not FRequiresCloseQuery then
    Exit(True);
  if (FReceiver = nil) or (csDestroying in FReceiver.ComponentState) or not Assigned(FCloseQuery) then
    Exit(False);
  Query := FCloseQuery;
  Result := True;
end;

function CompareRouteKeys(const A, B: TRuneRouteKey): Integer;
begin
  Result := CompareExact(A.ControlId, B.ControlId);
  if Result = 0 then
    Result := CompareExact(A.Kind, B.Kind);
end;

procedure SortRouteKeys(var Keys: TRuneRouteKeys; L, R: Integer);
var
  I, J: Integer;
  Pivot, Temp: TRuneRouteKey;
begin
  // Recurse on the smaller partition, keeping stack depth bounded even for hostile key ordering.
  while L < R do
  begin
    I := L;
    J := R;
    Pivot := Keys[L + (R - L) div 2];
    repeat
      while CompareRouteKeys(Keys[I], Pivot) < 0 do
        Inc(I);
      while CompareRouteKeys(Keys[J], Pivot) > 0 do
        Dec(J);
      if I <= J then
      begin
        Temp := Keys[I];
        Keys[I] := Keys[J];
        Keys[J] := Temp;
        Inc(I);
        Dec(J)
      end;
    until I > J;
    if J - L < R - I then
    begin
      if L < J then
        SortRouteKeys(Keys, L, J);
      L := I
    end
    else
    begin
      if I < R then
        SortRouteKeys(Keys, I, R);
      R := J
    end;
  end;
end;

procedure TRuneHostController.TProjectionSlot.CopyClaims(const Claims: array of TRuneRouteKey);
var
  I: Integer;
begin
  FClaimed := True;
  SetLength(FClaims, Length(Claims));
  for I := 0 to High(Claims) do
  begin
    WireName(Claims[I].ControlId);
    WireName(Claims[I].Kind);
    if Pos('ribbon_', Claims[I].Kind) = 1 then
      raise ERuneProtocolError.Create('Claimed routes cannot reserve ribbon_ event kinds');
    FClaims[I] := Claims[I];
  end;
  SortRouteKeys(FClaims, 0, High(FClaims));
  for I := 1 to High(FClaims) do
    if CompareRouteKeys(FClaims[I - 1], FClaims[I]) = 0 then
      raise ERuneProtocolError.Create('Duplicate claimed event key: ' + FClaims[I].ControlId + ' / ' + FClaims[I].Kind);
end;

function TRuneHostController.TProjectionSlot.ClaimsEvent(const Id, Kind: string): Boolean;
var
  L, H, M, C: Integer;
  Key: TRuneRouteKey;
begin
  if not FClaimed then
    Exit(False);
  Key.ControlId := Id;
  Key.Kind := Kind;
  L := 0;
  H := Length(FClaims);
  while L < H do
  begin
    M := L + (H - L) div 2;
    C := CompareRouteKeys(FClaims[M], Key);
    if C < 0 then
      L := M + 1
    else
      H := M;
  end;
  Result := (L < Length(FClaims)) and (CompareRouteKeys(FClaims[L], Key) = 0);
end;

function TRuneHostController.TProjectionSlot.ResolveRefresh(out Refresh: TNotifyEvent): Boolean;
begin
  Refresh := nil;
  Result := (FReceiver <> nil) and not(csDestroying in FReceiver.ComponentState) and Assigned(FRefresh);
  if Result then
    Refresh := FRefresh;
end;

function TRuneHostController.TProjectionSlot.TryProjectedEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
var
  H: TRuneProjectionEventHandler;
begin
  if FClaimed and not ClaimsEvent(Event.ControlId, Event.Kind) then
    Exit(rpdUnclaimed);
  H := FHandler;
  if not Assigned(H) or (FReceiver = nil) or (csDestroying in FReceiver.ComponentState) then
    Exit(rpdRejected);
  Result := H(Event);
  // A declared key is exclusive; a handler defect must not turn it into a second application action.
  if FClaimed and (Result = rpdUnclaimed) then
    Result := rpdRejected;
end;

procedure TRuneHostController.ReleaseRetiredProjection(Strict: Boolean);
var
  Slot: TProjectionSlot;
begin
  Slot := FRetiredProjection;
  if Slot = nil then
    Exit;
  FProjectionComponentBusy := True;
  try
    // Explicitly call Free WHILE the private slot owns the receiver. TComponent.DestroyComponents
    // otherwise removes a child before calling Free, orphaning a receiver that legitimately vetoes
    // BeforeDestruction. opRemove clears the weak receiver once actual destruction completes.
    try
      Slot.FReceiver.Free
    except
      if Strict and (Slot.FReceiver <> nil) then
        raise;
      try
        Capture('', 'projection_dispose', ExceptObject)
      except
        FlagFailure
      end;
    end;
    if Slot.FReceiver = nil then
    begin
      FRetiredProjection := nil;
      Slot.Free
    end
    else if Strict then
      Busy('release retired projection', 'custom receiver refused disposal; allow teardown and retry');
  finally
    FProjectionComponentBusy := False
  end;
end;

procedure TRuneHostController.ClearHost;
begin
  if FManagedMenus<>nil then FManagedMenus.CheckCanRetire;
  ReleaseRetiredProjection(True); // at most one retired receiver; never dismantle another generation while it vetoes
  if FHost <> nil then
  begin
    if FManagedMenus<>nil then FManagedMenus.CheckCanRetire;
    CheckRune('destroy host', rune_host_destroy(FHost)); // BUSY preserves the handle, callbacks, Ribbon wrappers and error transport
    FHost := nil;
    FHasTree := False;
    FHasOwnerCells:=False;
    Inc(FGeneration);
  end;
  RetireTreePageScopes; // only after actual native host terminal success (or already closed)
  FManagedWakeDeferred:=False;
  if FManagedMenus<>nil then
  begin
    FManagedMenus.Retire;
    FreeAndNil(FManagedMenus);
  end;
  UnlinkDeferred;
  ClearRibbons;
  FRetiredProjection := FProjection;
  FProjection := nil;
  ReleaseRetiredProjection(False);
  if Length(FRetiringTreePageScopes)<>0 then
    Busy('close owner tree pages','native host closed; exact page retirement still owed');
  if FRetiredProjection <> nil then
    Busy('close projection', 'native host closed; custom receiver is still owned: allow disposal and retry Close');
end;

procedure TRuneHostController.BeforeDestruction;
var
  D: TNotifyEvent;
begin
  if FOwnerThread <> 0 then
  begin
    Lifecycle('destroy controller');
    if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('destroy controller','close the integrated detail owner before the host');
    if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('destroy controller','close the integrated facet owner before this operation');
    if FIntegratedHeaderRegistered then Busy('destroy controller','close the integrated header owner before the host');
    if FManagedMenus<>nil then FManagedMenus.CheckCanRetire;
    if (FCellClaimId<>0) or FCellClaimBlocked or(FCellSourceTurnId<>0) then Busy('destroy controller','defer until claimed owner cell source returns');
    if FTicket <> 0 then
    begin
      D := FDetachHandler;
      if Assigned(D) then
      begin
        FTransition := True;
        try
          D(Self)
        finally
          FTransition := False
        end;
      end;
      if FTicket <> 0 then
        Busy('destroy controller', 'detach the toolkit session before destroying its controller');
    end;
    // A legacy/raw callback can be invisible to Pascal's threadvar. Ask the native
    // owner before Delphi enters the destructor, which may otherwise free Self on an exception.
    ClearHost;
  end;
  inherited BeforeDestruction;
end;

destructor TRuneHostController.Destroy;
begin
  ClearHost;
  FPending.Free;
  FreeAndNil(FGuard);
  inherited Destroy;
end;

procedure TRuneHostController.CheckCanClose;
begin
  Lifecycle('close controller');
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('close controller','close the integrated detail owner before the host');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('close controller','close the integrated facet owner before this operation');
    if FIntegratedHeaderRegistered then Busy('close controller','close the integrated header owner before the host');
  if (FCellClaimId<>0) or FCellClaimBlocked or(FCellSourceTurnId<>0) then Busy('close controller','defer until claimed owner cell source returns');
  if FTicket <> 0 then
    Busy('close controller', 'a toolkit surface still borrows this host');
  if FManagedMenus<>nil then FManagedMenus.CheckCanRetire;
end;

procedure TRuneHostController.Close;
begin
  CheckCanClose;
  ClearHost;
end;

function TRuneHostController.NeedHost: PRuneHost;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}var
  Env: TRuneFpcFloatEnvironment; {$ENDIF}
begin
  OwnerOnly('access host');
  if FHost = nil then
  begin
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    Env := EnterRuneFpcFloatEnvironment;
    try
{$ENDIF}
      FHost := rune_host_create(@NotifyNative, Self);
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    finally
      LeaveRuneFpcFloatEnvironment(Env)
    end;
{$ENDIF}
    if FHost = nil then
      raise ERuneBridgeError.CreateStatus('create host', RUNE_RUNTIME_ERROR);
  end;
  Result := FHost;
end;

procedure TRuneHostController.RequireTree;
begin
  OwnerOnly('access tree');
  if TreePageBusy then Busy('access tree','defer until the exact owner-tree page turn has settled');
  if not FHasTree then
    raise ERuneBridgeInputError.CreateStatus('access tree', RUNE_BAD_TARGET, 'load a tree first');
end;

procedure TRuneHostController.ValidateResult(const Op: string; Code: Integer);
begin
  if NativeCallbackDepth = 0 then
    CheckCallbackError;
  CheckRune(Op, Code);
end;

procedure TRuneHostController.LoadBytes(const Bytes: UTF8String; Receiver: TComponent; Handler: TRuneProjectionEventHandler; CloseQuery: TRuneHostCloseQuery; Refresh: TNotifyEvent; Claimed: Boolean;
  const Claims: array of TRuneRouteKey);
var
  Code, I, RouteIndex: Integer;
  Candidate: TProjectionSlot;
  Ancestor: TComponent;
begin
  Lifecycle('load tree');
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
  if FIntegratedHeaderRegistered then Busy('load tree','close the integrated header owner before replacing the document');
  if (FRibbonSources<>nil) and FRibbonSources.HasFinishDebt then
    Busy('load tree','finish the exact consumed Ribbon source receipt or close its native host');
  if Attached then
    Busy('load tree', 'detach before replacing the tree');
  if (Length(Bytes) = 0) or (Length(Bytes) > MaxBytes) then
    raise ERuneProtocolError.Create('Tree UTF-8 length is outside 1..16777216 bytes');
  if Pos(AnsiChar(#0), Bytes) <> 0 then
    raise ERuneProtocolError.Create('Tree contains an embedded NUL');
  CheckCallbackError;
  ReleaseRetiredProjection(True);
  Candidate := nil;
  FTransition := True;
  try
    if Receiver <> nil then
    begin
      if not Assigned(Handler) or (TMethod(Handler).Data <> Pointer(Receiver)) then
        raise ERuneProtocolError.Create('The projected event method must belong to its receiver');
      if Assigned(CloseQuery) and (TMethod(CloseQuery).Data <> Pointer(Receiver)) then
        raise ERuneProtocolError.Create('The projected close-query method must belong to its receiver');
      if Assigned(Refresh) and (TMethod(Refresh).Data <> Pointer(Receiver)) then
        raise ERuneProtocolError.Create('The projected refresh method must belong to its receiver');
      if (Receiver.Owner <> nil) or (csDestroying in Receiver.ComponentState) then
        raise ERuneProtocolError.Create('The projected event receiver must be live and unowned');
      Ancestor := Self;
      while Ancestor <> nil do
      begin
        if Ancestor = Receiver then
          raise ERuneProtocolError.Create('A controller or component owner cannot be its own projection');
        Ancestor := Ancestor.Owner
      end;
      Candidate := TProjectionSlot.Create(nil);
      if Claimed then
      begin
        Candidate.CopyClaims(Claims);
        for I := 0 to High(Candidate.FClaims) do
          if FindRoute(Candidate.FClaims[I].ControlId, Candidate.FClaims[I].Kind, RouteIndex) then
            raise ERuneProtocolError.Create('An explicit route already owns claimed event key: ' + Candidate.FClaims[I].ControlId + ' / ' + Candidate.FClaims[I].Kind);
      end;
      FProjectionComponentBusy := True;
      try
        Candidate.Reserve(Receiver, Handler, CloseQuery, Refresh)
      finally
        FProjectionComponentBusy := False
      end;
    end;
    Code := rune_bridge_load_tree(NeedHost, PAnsiChar(Bytes));
    CheckRune('load tree', Code);
    RetireTreePageScopes; // failed native LoadTree keeps the prior page registry
    ClearRibbons;
    FHasTree := True;
    FHasOwnerCells:=False;
    Inc(FGeneration);
    FRetiredProjection := FProjection;
    FProjection := Candidate;
    Candidate := nil;
    if FProjection <> nil then
      FProjection.Generation := FGeneration;
    ReleaseRetiredProjection(False);
  finally
    try
      if Candidate <> nil then
      begin
        FProjectionComponentBusy := True;
        try
          try
            Candidate.Rollback
          finally
            Candidate.Free
          end
        finally
          FProjectionComponentBusy := False
        end
      end
    finally
      FTransition := False
    end;
  end;
end;

procedure TRuneHostController.LoadTree(const Json: string);
var
  Bytes: UTF8String;
begin
  Lifecycle('load tree');
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
  if FIntegratedHeaderRegistered then Busy('load tree','close the integrated header owner before replacing the document');
  if (FRibbonSources<>nil) and FRibbonSources.HasFinishDebt then
    Busy('load tree','finish the exact consumed Ribbon source receipt or close its native host');
  if Attached then
    Busy('load tree', 'detach before replacing the tree');
  if Length(Json) > MaxBytes then
    raise ERuneProtocolError.Create('Tree text exceeds the UTF-8 byte limit');
  Bytes := WireEncode(Json);
  LoadBytes(Bytes, nil, nil, nil, nil, False, []);
end;

procedure TRuneHostController.LoadProjectedTree(const Json: string; Receiver: TComponent; Handler: TRuneProjectionEventHandler; ProjectionCloseQuery: TRuneHostCloseQuery;
  ProjectionRefresh: TNotifyEvent);
begin
  Lifecycle('load projected tree');
  if Attached then
    Busy('load projected tree', 'detach before replacing the tree');
  if Receiver = nil then
    raise ERuneProtocolError.Create('A projected event receiver is required');
  if Length(Json) > MaxBytes then
    raise ERuneProtocolError.Create('Tree text exceeds the UTF-8 byte limit');
  LoadBytes(WireEncode(Json), Receiver, Handler, ProjectionCloseQuery, ProjectionRefresh, False, []);
end;

procedure TRuneHostController.LoadClaimedTree(const Json: string; Receiver: TComponent; Handler: TRuneProjectionEventHandler; const Claims: array of TRuneRouteKey);
begin
  Lifecycle('load claimed tree');
  if Attached then
    Busy('load claimed tree', 'detach before replacing the tree');
  if Receiver = nil then
    raise ERuneProtocolError.Create('A claimed event receiver is required');
  if Length(Json) > MaxBytes then
    raise ERuneProtocolError.Create('Tree text exceeds the UTF-8 byte limit');
  LoadBytes(WireEncode(Json), Receiver, Handler, nil, nil, True, Claims);
end;

procedure TRuneHostController.RefreshProjection;
var
  Slot: TProjectionSlot;
  H: TNotifyEvent;
begin
  RequireTree;
  if FTransition or (ProjectionRefreshDepth <> 0) then
    Busy('refresh projection', 'defer nested projection refresh or active transition');
  Slot := FProjection;
  if (Slot = nil) or (Slot.Generation <> FGeneration) or not Slot.ResolveRefresh(H) then
    raise ERuneProtocolError.Create('The current tree has no live source projection refresh method');
  Inc(ProjectionRefreshDepth);
  try
    H(Self);
    if not Slot.ResolveRefresh(H) then
      raise ERuneProtocolError.Create('The projection receiver was removed during refresh');
  finally
    Dec(ProjectionRefreshDepth);
    // A toolkit error transport can be requeued by a nested GUI loop while refresh
    // protects the document. Drain it only when both native dispatch and refresh return.
    if (ProjectionRefreshDepth = 0) and (NativeCallbackDepth = 0) and (DeferredHead <> nil) then
    begin
      Inc(NativeCallbackDepth);
      LeaveCallback
    end;
  end;
end;

procedure TRuneHostController.LoadTree(Stream: TStream);
const
  Chunk = 8192;
var
  Bytes: UTF8String;
  Buf: array [0 .. Chunk - 1] of Byte;
  N, Used, Cap, NewCap: Integer;
begin
  Lifecycle('load tree');
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
  if FIntegratedHeaderRegistered then Busy('load tree','close the integrated header owner before replacing the document');
  if (FRibbonSources<>nil) and FRibbonSources.HasFinishDebt then
    Busy('load tree','finish the exact consumed Ribbon source receipt or close its native host');
  if Attached then
    Busy('load tree', 'detach before replacing the tree');
  if Stream = nil then
    raise ERuneProtocolError.Create('A readable UTF-8 stream is required');
  Used := 0;
  Cap := 0;
  FTransition := True;
  try
    repeat
      N := Stream.Read(Buf, Chunk);
      if (N < 0) or (N > Chunk) then
        raise EReadError.Create('Invalid byte count from stream');
      if N = 0 then
        Break;
      if Used > MaxBytes + 3 - N then
        raise ERuneProtocolError.Create('Tree stream exceeds the UTF-8 byte limit');
      if Used + N > Cap then
      begin
        NewCap := Cap * 2;
        if NewCap < Used + N then
          NewCap := Used + N;
        if NewCap > MaxBytes + 3 then
          NewCap := MaxBytes + 3;
        SetLength(Bytes, NewCap);
        Cap := NewCap
      end;
      Move(Buf[0], Bytes[Used + 1], N);
      Inc(Used, N);
    until False;
  finally
    FTransition := False
  end;
  SetLength(Bytes, Used);
  if (Used >= 3) and (Ord(Bytes[1]) = $EF) and (Ord(Bytes[2]) = $BB) and (Ord(Bytes[3]) = $BF) then
    Delete(Bytes, 1, 3);
  LoadBytes(Bytes, nil, nil, nil, nil, False, []); // the native transactional decoder rejects non-UTF8, schema errors and invalid node names
end;

function TRuneHostController.FindRoute(const Id, Kind: string; out Index: Integer): Boolean;
var
  L, H, M, C: Integer;
begin
  L := 0;
  H := Length(FRoutes);
  while L < H do
  begin
    M := L + (H - L) div 2;
    C := CompareExact(FRoutes[M].Id, Id);
    if C = 0 then
      C := CompareExact(FRoutes[M].Kind, Kind);
    if C < 0 then
      L := M + 1
    else
      H := M;
  end;
  Index := L;
  Result := (L < Length(FRoutes)) and (CompareExact(FRoutes[L].Id, Id) = 0) and (CompareExact(FRoutes[L].Kind, Kind) = 0);
end;

procedure TRuneHostController.RemoveAt(Index: Integer);
var
  J: Integer;
begin
  for J := Index to High(FRoutes) - 1 do
    FRoutes[J] := FRoutes[J + 1];
  SetLength(FRoutes, Length(FRoutes) - 1)
end;

procedure TRuneHostController.Watch(const Target: TMethod);
var
  O: TObject;
begin
  if (Target.Code = nil) or (Target.Data = nil) then
    Exit;
  O := TObject(Target.Data);
  if (O <> Self) and (O is TComponent) then
  begin
    if csDestroying in TComponent(O).ComponentState then
      raise ERuneProtocolError.Create('Cannot register an event receiver being destroyed');
    TComponent(O).FreeNotification(Self)
  end;
end;

procedure TRuneHostController.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
  R: TRuneRibbon;
begin
  inherited Notification(AComponent, Operation);
  if Operation <> opRemove then
    Exit;
  if AComponent=FManagedMenus then FManagedMenus:=nil;
  if AComponent=FRibbonSources then FRibbonSources:=nil;
  if AComponent=FWindowReadReceiver then begin FWindowReadReceiver:=nil;FWindowReadCapture:=nil;FWindowReadWake:=nil;FWindowWakeDeferred:=False end;
  if AComponent=FIntegratedHeaderReceiver then
  begin
    if FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then begin
      FIntegratedDetailTreeCapture:=nil;FIntegratedDetailTreeEventJson:='';FIntegratedDetailTreeUnknown:=True
    end;
    if FIntegratedDetailRegistered then
    begin
      FIntegratedDetailCapture:=nil;FIntegratedDetailEventJson:='';FIntegratedDetailUnknown:=True;
      // Do not erase exact token/debt or infer that the native registry closed.
    end;
    if FIntegratedFacetRegistered or IntegratedFacetDebt then
    begin
      FIntegratedFacetCapture:=nil;FIntegratedFacetEventJson:='';FIntegratedFacetUnknown:=True
      // Exact native read/terminal debt remains sticky. Never infer closure
      // or clear an accepted token merely because its weak receiver is lost.
    end;
    if FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then
    begin
      FIntegratedPagedFacetCapture:=nil;FIntegratedPagedFacetEventJson:='';FIntegratedPagedFacetUnknown:=True;
      // Retain exact accepted/ignored token on weak receiver loss.
    end;
    FIntegratedHeaderReceiver:=nil;FIntegratedHeaderCapture:=nil;
    FIntegratedHeaderEventSerial:=0;FIntegratedHeaderEventJson:=''
    // Keep FIntegratedHeaderRegistered sticky and do not erase an unresolved receipt serial. Native source debt still
    // blocks new business; the exact owner controller must close first.
  end;
  for I:=0 to High(FTreePageScopes) do
    if FTreePageScopes[I].Scope=AComponent then FTreePageScopes[I].Scope:=nil;
  for I:=0 to High(FRetiringTreePageScopes) do
    if FRetiringTreePageScopes[I].Scope=AComponent then FRetiringTreePageScopes[I].Scope:=nil;
  for I := High(FRoutes) downto 0 do
    if FRoutes[I].Target.Data = Pointer(AComponent) then
      RemoveAt(I);
  for I := 0 to High(FRibbons) do
  begin
    R := FRibbons[I].Instance;
    if TMethod(R.OnAction).Data = Pointer(AComponent) then
      R.OnAction := nil;
    if TMethod(R.OnPreview).Data = Pointer(AComponent) then
      R.OnPreview := nil;
    if TMethod(R.OnChange).Data = Pointer(AComponent) then
      R.OnChange := nil;
    if TMethod(R.OnNavigation).Data = Pointer(AComponent) then
      R.OnNavigation := nil;
    if TMethod(FRibbons[I].Provider).Data = Pointer(AComponent) then
      FRibbons[I].Provider := nil;
    if TMethod(R.OnResolve).Data = Pointer(AComponent) then
      R.OnResolve := nil;
  end;
  if TMethod(FOnControlEvent).Data = Pointer(AComponent) then
    FOnControlEvent := nil;
  if Assigned(FOnCloseQuery) and (TMethod(FOnCloseQuery).Data = Pointer(AComponent)) then
  begin
    FOnCloseQuery := nil;
    FCloseQueryTarget := nil;
    Inc(FCloseQueryRevision);
  end;
  if TMethod(FDetachHandler).Data = Pointer(AComponent) then
    FDetachHandler := nil;
  if (FGuard <> nil) then
  begin
    FGuard.Acquire;
    try
      if TMethod(FErrorSignal).Data = Pointer(AComponent) then
        FErrorSignal := nil
    finally
      FGuard.Release
    end;
  end;
end;

procedure TRuneHostController.ChangeRoute(const Id, Kind: string; R: TRouteType; const Target: TMethod);
var
  I, J: Integer;
  Found: Boolean;
begin
  OwnerOnly('register event');
  WireName(Id);
  WireName(Kind);
  Found := FindRoute(Id, Kind, I);
  if Target.Code = nil then
  begin
    if Found then
      RemoveAt(I);
    Exit
  end;
  if (FProjection <> nil) and (FProjection.Generation = FGeneration) and FProjection.ClaimsEvent(Id, Kind) then
    raise ERuneProtocolError.Create('The current claimed tree exclusively owns this event key: ' + Id + ' / ' + Kind);
  if (R = rtOrdinary) and not TRuneControl.IsEvent(Kind) then
    raise ERuneProtocolError.Create('Ordinary routes require control_action or control_change');
  if (R = rtRich) and not(TRuneControl.IsEvent(Kind) or (Kind = 'control_status')) then
    raise ERuneProtocolError.Create('Rich routes require control_action, control_change or control_status');
  Watch(Target);
  if not Found then
  begin
    SetLength(FRoutes, Length(FRoutes) + 1);
    for J := High(FRoutes) downto I + 1 do
      FRoutes[J] := FRoutes[J - 1];
    FRoutes[I].Id := Id;
    FRoutes[I].Kind := Kind
  end;
  FRoutes[I].RouteType := R;
  FRoutes[I].Target := Target;
end;

procedure TRuneHostController.RegisterHandler(const Id, Kind: string; Handler: TRuneHostEventHandler);
begin
  ChangeRoute(Id, Kind, rtRaw, TMethod(Handler))
end;

procedure TRuneHostController.RegisterOrdinary(const Id, Kind: string; Handler: TRuneOrdinaryEventHandler);
begin
  ChangeRoute(Id, Kind, rtOrdinary, TMethod(Handler))
end;

procedure TRuneHostController.RegisterRich(const Id, Kind: string; Handler: TRuneRichEventHandler);
begin
  ChangeRoute(Id, Kind, rtRich, TMethod(Handler))
end;

procedure TRuneHostController.Unregister(const Id, Kind: string);
var
  M: TMethod;
begin
  M.Code := nil;
  M.Data := nil;
  ChangeRoute(Id, Kind, rtRaw, M)
end;

procedure TRuneHostController.SetOnEvent(Value: TRuneHostEventHandler);
begin
  OwnerOnly('set event fallback');
  Watch(TMethod(Value));
  FOnControlEvent := Value
end;

procedure TRuneHostController.SetOnQuery(Value: TRuneHostCloseQuery);
begin
  OwnerOnly('set close query');
  if (TMethod(FOnCloseQuery).Code = TMethod(Value).Code) and (TMethod(FOnCloseQuery).Data = TMethod(Value).Data) then
    Exit;
  Watch(TMethod(Value));
  FCloseQueryTarget := nil;
  if Assigned(Value) and (TObject(TMethod(Value).Data) is TComponent) then
    FCloseQueryTarget := TComponent(TMethod(Value).Data);
  FOnCloseQuery := Value;
  Inc(FCloseQueryRevision);
end;

procedure TRuneHostController.Route(const Event: TRuneHostEvent);
var
  I: Integer;
  R: TRuneRibbon;
  T: TRoute;
  Raw: TRuneHostEventHandler;
  Ordinary: TRuneOrdinaryEventHandler;
  Rich: TRuneRichEventHandler;
  E: TRuneRichEvent;
  HeaderReceipt:TRuneBindingJson;
  PriorHeaderEvent:UInt64;
  PriorHeaderJson,PriorDetailJson,PriorFacetJson,PriorPagedFacetJson,PriorDetailTreeJson:string;
  DetailToken:TRuneIntegratedDetailLoadToken;
  DetailTreeToken:TRuneIntegratedDetailTreeToken;
  FacetToken:TRuneIntegratedFacetToken;
  PagedFacetToken:TRuneIntegratedPagedToken;
  TypedHeaderReceipt:TRuneIntegratedReceipt;
  TypedBodyReceipt:TRuneIntegratedBodyReceipt;
  BodyEvent:Boolean;
begin
  OwnerOnly('dispatch event');
  // Explicit disjoint versioned C2 V2 callbacks. No ordinary/legacy receiver fallback.
  if(Event.Kind='table_detail_tree_v2_load')or(Event.Kind='table_detail_tree_leaf_offer')then begin RouteIntegratedDetailTreeV2(Event);Exit end;
  // Reserved C2 actor callback: exact typed copy and posted wake only.
  if Event.Kind='table_detail_tree_load' then begin
    if not IntegratedDetailTreeTransportCurrent(FIntegratedHeaderReceiver)or(Event.ControlId<>FIntegratedHeaderNode)or not RuneHostCallbackActive then begin
      FIntegratedDetailTreeUnknown:=True;raise ERuneProtocolError.Create('Lost or foreign C2 callback receiver')
    end;
    try DetailTreeToken:=ReadRuneIntegratedDetailTreeToken(Event.Payload);
      if DetailTreeToken.Root.ToJson<>IntegratedDetailScopeJson then raise ERuneProtocolError.Create('Foreign C2 callback scope')
    except FIntegratedDetailTreeUnknown:=True;raise end;
    PriorDetailTreeJson:=FIntegratedDetailTreeEventJson;FIntegratedDetailTreeEventJson:=Event.Payload;
    try
      try
        if PriorDetailTreeJson<>''then FIntegratedDetailTreeUnknown:=True
        else FIntegratedDetailTreeCapture(Self,Event)
      finally
        if(FIntegratedDetailTreeTokenJson='')or not DetailTreeToken.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeTokenJson))then
          RememberIgnoredDetailTree(Event.Payload)
      end
    finally FIntegratedDetailTreeEventJson:=PriorDetailTreeJson end;
    Exit
  end;
  // The one reserved actor-minted grouped/paged read callback. Copy token
  // only: no provider execution, no native Begin, no second root writer here.
  if Event.Kind='table_paged_filter_choices_load' then
  begin
    if not IntegratedPagedFacetTransportCurrent(FIntegratedHeaderReceiver)or
      (Event.ControlId<>FIntegratedHeaderNode)or not RuneHostCallbackActive then
    begin
      FIntegratedPagedFacetUnknown:=True;
      raise ERuneProtocolError.Create('Lost or foreign integrated paged facet callback receiver')
    end;
    try
      PagedFacetToken:=ReadRuneIntegratedPagedToken(Event.Payload);
      if PagedFacetToken.Catalogue.Scope.ToJson<>IntegratedDetailScopeJson then
        raise ERuneProtocolError.Create('Foreign native integrated paged facet token');
    except FIntegratedPagedFacetUnknown:=True;raise end;
    PriorPagedFacetJson:=FIntegratedPagedFacetEventJson;FIntegratedPagedFacetEventJson:=Event.Payload;
    try
      try
        if not IntegratedPagedFacetDebt and not IntegratedFacetDebt and not IntegratedDetailDebt and
           (FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)=0)and(PriorPagedFacetJson='')then
          FIntegratedPagedFacetCapture(Self,Event)
      finally
        if FIntegratedPagedFacetTokenJson<>Event.Payload then RememberIgnoredPagedFacet(Event.Payload)
      end
    finally FIntegratedPagedFacetEventJson:=PriorPagedFacetJson end;
    Exit
  end;
  // Dedicated native complete facet read offer. It never dispatches a
  // provider in this callback or takes the unrelated root mutation serial.
  if Event.Kind='table_filter_choices_load' then
  begin
    if not IntegratedFacetTransportCurrent(FIntegratedHeaderReceiver)or
      (Event.ControlId<>FIntegratedHeaderNode)or not RuneHostCallbackActive then
    begin
      FIntegratedFacetUnknown:=True;
      raise ERuneProtocolError.Create('Lost or foreign integrated facet callback receiver')
    end;
    try
      FacetToken:=ReadRuneIntegratedFacetToken(Event.Payload);
      if FacetToken.Scope.ToJson<>IntegratedDetailScopeJson then
        raise ERuneProtocolError.Create('Foreign native integrated facet token');
    except FIntegratedFacetUnknown:=True;raise end;
    PriorFacetJson:=FIntegratedFacetEventJson;FIntegratedFacetEventJson:=Event.Payload;
    try
      try
        if not IntegratedFacetDebt and not IntegratedDetailDebt and not IntegratedPagedFacetDebt and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and
           (Length(FIntegratedHeaderIgnored)=0)and(PriorFacetJson='')then FIntegratedFacetCapture(Self,Event)
      finally
        if FIntegratedFacetTokenJson<>Event.Payload then RememberIgnoredFacet(Event.Payload)
      end
    finally FIntegratedFacetEventJson:=PriorFacetJson end;
    Exit
  end;
  // Dedicated real detail offer; never generic action/projection/fallback.
  if Event.Kind='table_detail_load' then
  begin
    if FIntegratedDetailRegistered then
    begin
      if not IntegratedDetailTransportCurrent(FIntegratedHeaderReceiver)or
        (Event.ControlId<>FIntegratedHeaderNode)or not RuneHostCallbackActive then
      begin
        FIntegratedDetailUnknown:=True;
        raise ERuneProtocolError.Create('Lost or foreign integrated detail callback receiver');
      end;
      try
        DetailToken:=ReadRuneIntegratedDetailToken(Event.Payload);
        if DetailToken.Parent.ToJson<>IntegratedDetailScopeJson then
          raise ERuneProtocolError.Create('Foreign native integrated detail token');
      except FIntegratedDetailUnknown:=True;raise end;
      PriorDetailJson:=FIntegratedDetailEventJson;FIntegratedDetailEventJson:=Event.Payload;
      try
        try
          if not IntegratedDetailDebt and not IntegratedPagedFacetDebt and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and
             (Length(FIntegratedHeaderIgnored)=0)and(PriorDetailJson='')then
            FIntegratedDetailCapture(Self,Event)
        finally
          if FIntegratedDetailTokenJson<>Event.Payload then RememberIgnoredDetail(Event.Payload)
        end
      finally FIntegratedDetailEventJson:=PriorDetailJson end;
    end;
    Exit
  end;
  // Reserved transport event, never a generic action, explicit ordinary
  // route, projection event or application fallback.
  if Event.Kind='table_header_offer' then
  begin
    if (FIntegratedHeaderReceiver<>nil)and IntegratedHeaderTransportCurrent(FIntegratedHeaderReceiver)
      and(Event.ControlId=FIntegratedHeaderNode)and RuneHostCallbackActive and Assigned(FIntegratedHeaderCapture) then
    begin
      HeaderReceipt:=TRuneBindingJson.Create(Event.Payload);
      PriorHeaderEvent:=FIntegratedHeaderEventSerial;PriorHeaderJson:=FIntegratedHeaderEventJson;
      try
        if(HeaderReceipt.Root.Kind<>jkObject)or not(HeaderReceipt.Root.Count in [4,5])then
          raise ERuneProtocolError.Create('Invalid native integrated header offer');
        if HeaderReceipt.Root.Field('origin')<>nil then
          raise ERuneProtocolError.Create('Programmatic width receipt is not a native callback');
        BodyEvent:=IsRuneIntegratedBodyReceiptValue(HeaderReceipt.Root);
        if BodyEvent then
        begin
          // D1 shares this exact genuine root event/serial and receiver; no
          // second callback or ordinary raw owner-cell source reservation.
          TypedBodyReceipt:=ReadRuneIntegratedBodyReceiptValue(HeaderReceipt.Root);
          if TypedBodyReceipt.Scope.ToJson<>IntegratedDetailScopeJson then
            raise ERuneProtocolError.Create('Foreign native integrated body receipt')
        end
        else if HeaderReceipt.Root.Count=5 then
        begin
          // A fifth member is exactly one typed native witness. The reserved
          // root receipt and same receiver/serial gate remain the sole writer.
          TypedHeaderReceipt:=ReadRuneIntegratedReceipt(Event.Payload,True);
          if TypedHeaderReceipt.HasPagedWitness then begin
            if not FIntegratedPagedFacetRegistered or FIntegratedPagedFacetUnknown then
              raise ERuneProtocolError.Create('Unregistered or invalid integrated paged source receipt')
          end else if not TypedHeaderReceipt.FacetWitness.Present or not FIntegratedFacetRegistered or FIntegratedFacetUnknown then
            raise ERuneProtocolError.Create('Unregistered or invalid integrated facet source receipt')
        end;
        FIntegratedHeaderEventSerial:=RuneBindingUInt(HeaderReceipt.Root.Field('serial'));
        if FIntegratedHeaderEventSerial=0 then raise ERuneProtocolError.Create('Invalid native header serial');
        FIntegratedHeaderEventJson:=Event.Payload;
        try
          if(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt and
            (not BodyEvent or(not IntegratedFacetDebt and not IntegratedPagedFacetDebt))then FIntegratedHeaderCapture(Self,Event)
        finally
          if FIntegratedHeaderSerial<>FIntegratedHeaderEventSerial then RememberIgnoredHeader(Event.Payload)
        end
      finally FIntegratedHeaderEventSerial:=PriorHeaderEvent;FIntegratedHeaderEventJson:=PriorHeaderJson;HeaderReceipt.Free end
    end;
    Exit // reserved native transport: no ordinary or projected fallback
  end;
  if Event.Kind='table_window_offer' then
  begin
    if (FWindowReadReceiver<>nil)and(FWindowReadGeneration=Generation)and(Event.ControlId=FWindowReadNode)and
       IsCurrentOwnerWindowEvent(Event)and Assigned(FWindowReadCapture)then FWindowReadCapture(Self,Event);
    Exit
  end;
  if(Event.Kind='ribbon_search_draft')or(Event.Kind='ribbon_search_clear')then begin
    if(FRibbonSources<>nil)and(Event.ControlId=FRibbonSources.Mount)then FRibbonSources.CaptureSearchLocal(Event.Kind,Event.Payload);
    Exit // never generic action/change or projection fallback
  end;
  if Event.Kind='ribbon_source_offer' then
  begin
    if (FRibbonSources<>nil) and (Event.ControlId=FRibbonSources.Mount) then
      FRibbonSources.CaptureOffer(Event.Payload);
    Exit
  end;
  if (Event.Kind='ribbon_menu_wake') and (FManagedMenus<>nil) then
  begin
    if Event.ControlId<>FManagedMenus.Mount then
      raise ERuneProtocolError.Create('Managed menu wake for a different mount');
    FManagedMenus.Wake; // transport only; never claims or delivers from the native event callback
    Exit;
  end;
  for I := 0 to High(FRibbons) do
    if FRibbons[I].Id = Event.ControlId then
    begin
      R := FRibbons[I].Instance;
      if (((Event.Kind = 'ribbon_action') or (Event.Kind = 'ribbon_select_tab')) and Assigned(R.OnAction)) or ((Event.Kind = 'ribbon_preview') and Assigned(R.OnPreview)) or
        ((Event.Kind = 'ribbon_change') and Assigned(R.OnChange)) or ((Event.Kind = 'ribbon_navigation') and Assigned(R.OnNavigation)) then
      begin
        if R.HandleEvent(FRibbons[I].Id, Event.Kind, Event.Payload) then
          Exit
      end;
      Break
    end;
  if FindRoute(Event.ControlId, Event.Kind, I) then
  begin
    T := FRoutes[I]; // handlers may change subscriptions; never retain a pointer into the live array
    case T.RouteType of
      rtRaw:
        begin
          TMethod(Raw) := T.Target;
          Raw(Self, Event)
        end;
      rtOrdinary:
        begin
          TMethod(Ordinary) := T.Target;
          Ordinary(Self, TRuneControl.DecodeEvent(Event.ControlId, Event.Kind, Event.Payload))
        end;
      rtRich:
        begin
          if not TRuneRichControl.TryDecodeEvent(Event.ControlId, Event.Kind, Event.Payload, E) then
            raise ERuneProtocolError.Create('The registered rich route received a non-rich event');
          TMethod(Rich) := T.Target;
          Rich(Self, E)
        end;
    end;
    Exit
  end;
  if (FProjection <> nil) and (FProjection.Generation = FGeneration) then
    if FProjection.TryProjectedEvent(Event) <> rpdUnclaimed then
      Exit;
  Raw := FOnControlEvent;
  if Assigned(Raw) then
    Raw(Self, Event);
end;

procedure TRuneHostController.UnlinkDeferred;
var
  C, Prior: TRuneHostController;
begin
  if not FQueuedDeferred then
    Exit;
  C := DeferredHead;
  Prior := nil;
  while C <> nil do
  begin
    if C = Self then
    begin
      if Prior = nil then
        DeferredHead := FDeferredNext
      else
        Prior.FDeferredNext := FDeferredNext;
      Break
    end;
    Prior := C;
    C := C.FDeferredNext
  end;
  FDeferredNext := nil;
  FQueuedDeferred := False
end;

procedure TRuneHostController.FlagFailure;
begin
  if FGuard <> nil then
  begin
    FGuard.Acquire;
    try
      FFatalPending := True
    finally
      FGuard.Release
    end
  end;
end;

procedure TRuneHostController.Capture(const Node, Kind: string; Cause: TObject);
var
  E: ERuneDispatchError;
  Signal: TNotifyEvent;
begin
  Signal := nil;
  E := nil;
  try
    E := ERuneDispatchError.CreateCause(Node, Kind, Cause);
    FGuard.Acquire;
    try
      if (FPending = nil) and not FFatalPending then
      begin
        FPending := E;
        E := nil;
        if ThreadIdNow = FOwnerThread then
          Signal := FErrorSignal
      end;
    finally
      FGuard.Release
    end;
  finally
    E.Free
  end;
  if Assigned(Signal) then
  begin
    try
      Signal(Self)
    except
    end
  end; // transport only; never replace the original error
end;

procedure LeaveCallback;
var
  C, Next: TRuneHostController;
  S: TNotifyEvent;
begin
  Dec(NativeCallbackDepth);
  if RuneHostCallbackActive then
    Exit;
  // No app code here. Each transport may only post an owner-thread notification.
  C := DeferredHead;
  DeferredHead := nil;
  // We are still on the C stack. A transport's OS-post hook cannot destroy either host.
  // Only drain the detached snapshot; deferred notifications raised by a nested OS loop
  // must await a later unwind, not spin within this one.
  Inc(NativeCallbackDepth);
  try
    while C <> nil do
    begin
      Next := C.FDeferredNext;
      C.FDeferredNext := nil;
      C.FQueuedDeferred := False;
      if C.FManagedWakeDeferred then
      begin
        C.FManagedWakeDeferred:=False;
        try
          if C.FManagedMenus<>nil then C.FManagedMenus.Wake;
        except
          // Ordinary error delivery below remains independent of a failed post.
        end
      end;
      if C.FWindowWakeDeferred then
      begin
        C.FWindowWakeDeferred:=False;
        try if Assigned(C.FWindowReadWake) then C.FWindowReadWake(C) except end
      end;
      if C.FSourceWakeDeferred then
      begin
        C.FSourceWakeDeferred:=False;
        try
          if C.FRibbonSources<>nil then C.FRibbonSources.Wake
        except
          // A failed post cannot invoke business here or mask the error signal.
        end
      end;
      try
        S := nil;
        C.FGuard.Acquire;
        try
          if not C.IntegratedPagedOwnerNativeBlocked and not C.CustodialPagedDeniedNoHold and ((C.FPending <> nil) or C.FFatalPending or
            ((C.FIntegratedHeaderSerial=0)and not C.IntegratedHeaderProgrammaticHeld and(Length(C.FIntegratedHeaderIgnored)<>0))or
            ((C.FIntegratedDetailTokenJson='')and(Length(C.FIntegratedDetailIgnored)<>0))or
            ((C.FIntegratedFacetTokenJson='')and(Length(C.FIntegratedFacetIgnored)<>0))or
            ((C.FIntegratedPagedFacetTokenJson='')and(Length(C.FIntegratedPagedFacetIgnored)<>0))) then
            S := C.FErrorSignal
        finally
          C.FGuard.Release
        end;
        if Assigned(S) then
          S(C);
      except
      end;
      C := Next
    end
  finally
    Dec(NativeCallbackDepth)
  end;
end;

procedure NotifyNative(Ctx: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  C: TRuneHostController;
  E,PreviousCellEvent: TRuneHostEvent;
  PreviousCellActive:Boolean;
begin
  if Ctx = nil then
    Exit;
  C := TRuneHostController(Ctx);
  Inc(NativeCallbackDepth);
  try
    try
      C.OwnerOnly('native event');
      E.ControlId := OwnedUtf8(Name);
      E.Kind := OwnedUtf8(Kind);
      E.Payload := OwnedUtf8(Payload);
      PreviousCellActive:=C.FCellEventActive;PreviousCellEvent:=C.FCellEvent;
      C.FCellEventActive:=(E.Kind='table_cell_proposal')or(E.Kind='table_window_offer');
      if C.FCellEventActive then C.FCellEvent:=E else C.FCellEvent:=Default(TRuneHostEvent);
      try C.Route(E)
      finally C.FCellEvent:=PreviousCellEvent;C.FCellEventActive:=PreviousCellActive end
    except
      try
        C.Capture(E.ControlId, E.Kind, ExceptObject)
      except
        try
          C.FlagFailure
        except
        end
      end
    end;
  finally
    LeaveCallback
  end;
end;

function TRuneHostController.AllowsStandaloneClose: Boolean;
var
  Projected, Ordinary: TRuneHostCloseQuery;
  Revision, VoteRevision: UInt64;
  HadOrdinary, Voted, Allowed: Boolean;
  function Ask(const Query: TRuneHostCloseQuery; const Kind: string): Boolean;
  var
    Allow: Boolean;
  begin
    Allow := True;
    try
      Query(Self, Allow);
      Result := Allow
    except
      Result := False;
      try
        Capture('', Kind, ExceptObject)
      except
        try
          FlagFailure
        except
        end
      end;
    end;
  end;

begin
  OwnerOnly('native close query');
  if FAskingClose then
    Exit(False); // A native modal loop must not recursively query the same document.
  FAskingClose := True;
  try
    Revision := FCloseQueryRevision;
    HadOrdinary := Assigned(FOnCloseQuery);
    Allowed := True;
    Projected := nil;
    if FProjection <> nil then
      Allowed := (FProjection.Generation = FGeneration) and FProjection.ResolveCloseQuery(Projected);
    if Assigned(Projected) then
      Allowed := Ask(Projected, 'projection_close_query');
    // Read the live ordinary handler *after* application code. A removed/replaced
    // policy must not turn a pending veto into silent consent, including pointer reuse.
    if HadOrdinary and (Revision <> FCloseQueryRevision) then
      Allowed := False;
    Ordinary := FOnCloseQuery;
    if (FCloseQueryTarget <> nil) and (csDestroying in FCloseQueryTarget.ComponentState) then
      Allowed := False
    else if Assigned(Ordinary) and ((TMethod(Ordinary).Code <> TMethod(Projected).Code) or (TMethod(Ordinary).Data <> TMethod(Projected).Data)) then
    begin
      VoteRevision := FCloseQueryRevision;
      Voted := Ask(Ordinary, 'close_query');
      // Consent belongs to the method that was consulted. Do not close under a
      // new policy installed (or removed) while that method was answering.
      // Let the next OS request query the then-current registration once.
      Allowed := Allowed and Voted and (VoteRevision = FCloseQueryRevision);
    end;
    // Either vote can retire the required adapter. Recheck its lifetime, not its vote:
    // this must never invoke user code twice or treat a disappeared policy as consent.
    if Allowed and (FProjection <> nil) then
      Allowed := (FProjection.Generation = FGeneration) and FProjection.ResolveCloseQuery(Projected);
    Result := Allowed;
  finally
    FAskingClose := False
  end;
end;

function QueryNative(Ctx: Pointer): Integer; cdecl;
var
  C: TRuneHostController;
begin
  Result := 0;
  if Ctx = nil then
    Exit;
  C := TRuneHostController(Ctx);
  Inc(NativeCallbackDepth);
  try
    try
      Result := Ord(C.AllowsStandaloneClose)
    except
      try
        C.Capture('', 'close_query', ExceptObject)
      except
        try
          C.FlagFailure
        except
        end
      end
    end;
  finally
    LeaveCallback
  end;
end;

procedure TRuneHostController.CheckCallbackError;
var
  E: ERuneDispatchError;
  Fatal: Boolean;
begin
  OwnerOnly('check callback error');
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold then Busy('custodial paged owner cleanup','local completion is still owed');
  if NativeCallbackDepth <> 0 then
    Busy('check callback error', 'check on the next owner-thread turn');
  FGuard.Acquire;
  try
    E := FPending;
    FPending := nil;
    Fatal := FFatalPending;
    FFatalPending := False;
  finally
    FGuard.Release
  end;
  if E <> nil then
    raise E;
  if Fatal then
    raise ERuneDispatchError.CreateEvent('', '', 'could not retain the original callback exception');
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)and not FIntegratedDetailDraining then
    if not DrainIgnoredDetails then Busy('integrated detail cleanup','exact ignored detail token settlement is still owed');
  if(FIntegratedFacetTokenJson='')and(Length(FIntegratedFacetIgnored)<>0)and not FIntegratedFacetDraining then
    if not DrainIgnoredFacets then Busy('integrated facet cleanup','exact ignored facet token settlement is still owed');
  if(FIntegratedPagedFacetTokenJson='')and(Length(FIntegratedPagedFacetIgnored)<>0)and not FIntegratedPagedFacetDraining then
    if not DrainIgnoredPagedFacets then Busy('integrated paged facet cleanup','exact ignored token settlement owed');
  if(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)<>0)and not FIntegratedHeaderDraining then
    if not DrainIgnoredHeaders then Busy('integrated header cleanup','exact ignored receipt settlement is still owed');
end;

function TRuneHostController.Ribbon(const NodeName: string): TRuneRibbon;
var
  I: Integer;
  R: TRuneRibbon;
begin
  RequireTree;
  WireName(NodeName);
  for I := 0 to High(FRibbons) do
    if FRibbons[I].Id = NodeName then
      Exit(FRibbons[I].Instance);
  R := TRuneRibbon.Create(FHost, NodeName);
  try
    I := Length(FRibbons);
    SetLength(FRibbons, I + 1);
    FRibbons[I].Id := NodeName;
    FRibbons[I].Instance := R;
    Result := R;
    R := nil
  finally
    R.Free
  end;
end;

function TRuneHostController.ManagedMenus(const NodeName: string; Provider: TRuneManagedMenuProvider): TRuneManagedMenus;
begin
  RequireTree;
  Lifecycle('create managed menu dispatcher');
  WireName(NodeName);
  if FManagedMenus=nil then
    FManagedMenus:=TRuneManagedMenus.Create(Self,FHost,NodeName,Provider,ManagedMenuCallbackBlocked,ManagedMenuHostClosed)
  else if (FManagedMenus.Mount<>NodeName) or (FManagedMenus.Provider<>Provider) then
    raise ERuneProtocolError.Create('One managed menu mount and provider per live controller; close the host before changing either');
  Result:=FManagedMenus;
end;

procedure TRuneHostController.DeferManagedMenuWake(Dispatcher: TRuneManagedMenus);
begin
  OwnerOnly('defer managed menu wake');
  if (Dispatcher=nil) or (Dispatcher<>FManagedMenus) or not RuneHostCallbackActive then Exit;
  FManagedWakeDeferred:=True;
  if not FQueuedDeferred then
  begin
    FDeferredNext:=DeferredHead;
    DeferredHead:=Self;
    FQueuedDeferred:=True;
  end;
end;

function TRuneHostController.RibbonSources(const NodeName:string;Provider:TRuneRibbonSourceProvider):TRuneRibbonSources;
begin
  RequireTree;Lifecycle('create Ribbon source dispatcher');WireName(NodeName);
  if Provider=nil then raise ERuneProtocolError.Create('Live Date source provider required');
  if FRibbonSources=nil then
  begin
    FRibbonSources:=TRuneRibbonSources.Create(Self,FHost,NodeName,Provider,RibbonSourceClaimBlocked,RibbonSourceNewBusinessBlocked);
    FRibbonSources.FreeNotification(Self)
  end
  else if (FRibbonSources.Mount<>NodeName) or (FRibbonSources.Provider<>Provider) then
    raise ERuneProtocolError.Create('One source-owned Ribbon mount/provider per live controller; replace the tree or close before rebinding');
  Result:=FRibbonSources
end;

function TRuneHostController.OwnerEditorHostMatches(Host:PRuneHost):Boolean;
begin OwnerOnly('owner editor attachment');Result:=(Host<>nil)and(Host=FHost)and Attached end;
function TRuneHostController.OwnerEditorSources(const NodeName:string;Provider:TRuneOwnerEditorProvider):TRuneRibbonSources;
begin
  RequireTree;Lifecycle('create owner editor source dispatcher');WireName(NodeName);
  if Provider=nil then raise ERuneProtocolError.Create('Live editor source provider required');
  if FRibbonSources=nil then begin
    FRibbonSources:=TRuneRibbonSources.CreateEditor(Self,FHost,NodeName,Provider,RibbonSourceClaimBlocked,RibbonSourceNewBusinessBlocked);
    FRibbonSources.FreeNotification(Self)
  end else if(FRibbonSources.Mount<>NodeName)or(FRibbonSources.EditorProvider<>Provider)or(Provider=nil)then
    raise ERuneProtocolError.Create('One shared source dispatcher and exact provider per live controller');
  Result:=FRibbonSources
end;
function TRuneHostController.OwnerEditorModel(const NodeName:string;ExpectedControllerGeneration,DocumentEpoch:UInt64):TRuneOwnerEditorSnapshot;
begin
  RequireTree;Lifecycle('read owner editor model');WireName(NodeName);
  if(ExpectedControllerGeneration=0)or(ExpectedControllerGeneration<>Generation)then
    raise ERuneBridgeInputError.CreateStatus('owner editor document',RUNE_STALE,'retired tree generation');
  Result:=RuneOwnerEditorGet(FHost,NodeName,DocumentEpoch)
end;
procedure TRuneHostController.InstallOwnerEditorAt(const NodeName:string;ExpectedControllerGeneration,DocumentEpoch:UInt64;const Group:TRuneOwnerEditorGroup);
begin
  RequireTree;Lifecycle('install owner editor model');WireName(NodeName);
  if(ExpectedControllerGeneration=0)or(ExpectedControllerGeneration<>Generation)then
    raise ERuneBridgeInputError.CreateStatus('owner editor document',RUNE_STALE,'retired tree generation');
  if NativeCallbackDepth=0 then CheckCallbackError;
  RuneOwnerEditorInstallAt(FHost,NodeName,DocumentEpoch,Group)
end;

procedure TRuneHostController.DeferRibbonSourceWake(Dispatcher:TRuneRibbonSources);
begin
  OwnerOnly('defer Ribbon source wake');
  if (Dispatcher=nil) or (Dispatcher<>FRibbonSources) or not RuneHostCallbackActive then Exit;
  FSourceWakeDeferred:=True;
  if not FQueuedDeferred then
  begin
    FDeferredNext:=DeferredHead;DeferredHead:=Self;FQueuedDeferred:=True
  end
end;


procedure TRuneHostController.ManagedDeliverySettled;
begin
  OwnerOnly('settle managed Ribbon delivery');
  if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except end;
  if (FRibbonSources<>nil) and not FRibbonSources.Active and not RibbonSourceClaimBlocked then
    try FRibbonSources.Wake
    except try Capture(FRibbonSources.Mount,'Ribbon source deferred wake',ExceptObject) except FlagFailure end end
end;

procedure TRuneHostController.SourceDeliverySettled;
begin
  OwnerOnly('settle Ribbon source delivery');
  if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except end;
  // Bounded post only for existing managed work after the guarded owner turn.
  if (FManagedMenus<>nil) and not RuneHostCallbackActive then FManagedMenus.Wake
end;

function TRuneHostController.BeginOwnerCellSourceTurn(const Id:string;ClaimId:UInt64):Boolean;
begin
  OwnerOnly('begin owner-cell source turn');
  Result:=(ClaimId<>0) and(FCellClaimId=ClaimId) and(FCellClaimNode=Id) and(FCellSourceTurnId=0) and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and not IntegratedDetailDebt and not IntegratedFacetDebt and not IntegratedPagedFacetDebt and
    ((not FIntegratedHeaderRegistered)or(Id<>FIntegratedHeaderNode)) and
    not RuneHostCallbackActive and not FTransition and not FRunning and
    ((FManagedMenus=nil) or not FManagedMenus.Active) and
    ((FRibbonSources=nil) or not FRibbonSources.Active)and(FWindowReadTurn=0)and(FWindowReadDebt=0) and not TreePageBusy;
  if Result then begin FCellSourceTurnId:=ClaimId;FCellSourceTurnNode:=Id end
end;

procedure TRuneHostController.EndOwnerCellSourceTurn(const Id:string;ClaimId:UInt64);
begin
  OwnerOnly('end owner-cell source turn');
  if (ClaimId=0) or(FCellSourceTurnId<>ClaimId) or(FCellSourceTurnNode<>Id) then Exit;
  FCellSourceTurnId:=0;FCellSourceTurnNode:='';
  if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except end;
  // Transport only; preserve the cell outcome even if a post fails. The
  // native durable menu/source cleanup is not canceled or relabeled.
  if FManagedMenus<>nil then
    try FManagedMenus.Wake
    except try Capture(FManagedMenus.Mount,'managed menu deferred wake',ExceptObject) except FlagFailure end end;
  if FRibbonSources<>nil then
    try FRibbonSources.Wake
    except try Capture(FRibbonSources.Mount,'Ribbon source deferred wake',ExceptObject) except FlagFailure end end
end;

function TRuneHostController.TreePageBusy:Boolean;
var I:Integer;
begin
  if FTreePageRetiring then Exit(True);
  for I:=0 to High(FTreePageScopes) do
    if (FTreePageScopes[I].Scope<>nil) and FTreePageScopes[I].Scope.Busy then Exit(True);
  for I:=0 to High(FRetiringTreePageScopes) do
    if (FRetiringTreePageScopes[I].Scope<>nil) and FRetiringTreePageScopes[I].Scope.Busy then Exit(True);
  Result:=False
end;

function TRuneHostController.FindTreePageScope(Scope:TRuneTreePageScope;Attachment:UInt64):Integer;
var I:Integer;
begin
  Result:=-1;
  if(Scope=nil)or(Attachment=0)then Exit;
  for I:=0 to High(FTreePageScopes)do
    if(FTreePageScopes[I].Scope=Scope)and(FTreePageScopes[I].Attachment=Attachment)and
      (FTreePageScopes[I].Generation=FGeneration)then Exit(I)
end;

function TRuneHostController.TreePageScopeLive(Scope:TRuneTreePageScope;Attachment:UInt64):Boolean;
var I:Integer;
begin
  OwnerOnly('owner tree scope state');
  Result:=(FHost<>nil)and FHasTree and not FTreePageRetiring and not FTransition and not FRunning and
    not RuneHostCallbackActive and ((FManagedMenus=nil)or not FManagedMenus.Active)and
    ((FRibbonSources=nil)or not FRibbonSources.Active)and(FCellSourceTurnId=0)and
    (FWindowReadTurn=0)and(FWindowReadDebt=0)and
    (FCellClaimId=0)and not FCellClaimBlocked and (FindTreePageScope(Scope,Attachment)>=0)and
    not(csDestroying in Scope.ComponentState)and(Scope.Attachment=Attachment);
  if Result then for I:=0 to High(FTreePageScopes)do
    if(FTreePageScopes[I].Scope<>nil)and(FTreePageScopes[I].Scope<>Scope)and FTreePageScopes[I].Scope.Busy then Exit(False)
end;

function TRuneHostController.RegisterTreePageScope(const NodeName:string;Scope:TRuneTreePageScope):UInt64;
var I,N:Integer;
begin
  Lifecycle('register owner tree scope');RequireTree;WireName(NodeName);
  if(Scope=nil)or(Scope.Owner<>nil)or(csDestroying in Scope.ComponentState)or(Scope.Attachment<>0)then
    raise ERuneProtocolError.Create('One ownerless fresh owner-tree scope required');
  if Length(FRetiringTreePageScopes)<>0 then Busy('register owner tree scope','retire exact old page debt first');
  for I:=0 to High(FTreePageScopes)do
    if(FTreePageScopes[I].Scope<>nil)and((FTreePageScopes[I].Name=NodeName)or(FTreePageScopes[I].Scope=Scope))then
      raise ERuneProtocolError.Create('Owner tree already has an exact live scope');
  N:=Length(FTreePageScopes);if N>=4096 then raise ERuneProtocolError.Create('Owner tree scope capacity');
  TicketLock.Acquire;
  try
    if LastTicket=High(UInt64)then raise ERuneError.Create('Owner tree attachment identity exhausted');
    Inc(LastTicket);Result:=LastTicket
  finally TicketLock.Release end;
  // Allocate/observe before exposing the exact owner registration. No native
  // publication or provider callback occurs in this registration path.
  SetLength(FTreePageScopes,N+1);
  try
    FTreePageScopes[N].Name:=NodeName;FTreePageScopes[N].Generation:=FGeneration;
    FTreePageScopes[N].Attachment:=Result;
    try Scope.FreeNotification(Self); Scope.BindNativeAttachment(Result)
    except Scope.RemoveFreeNotification(Self);raise end;
    FTreePageScopes[N].Scope:=Scope
  except SetLength(FTreePageScopes,N);raise end
end;

procedure TRuneHostController.RetireTreePageScopes;
var I:Integer;Scope:TRuneTreePageScope;Pending:Boolean;
begin
  if(Length(FTreePageScopes)=0)and(Length(FRetiringTreePageScopes)=0)then Exit;
  // Native document/surface terminal is already known. Revoke exact routes
  // before cancellation; weak notification clears either current or detached
  // slot. The registry's preallocated report stays with each scope.
  if Length(FRetiringTreePageScopes)=0 then begin
    FRetiringTreePageScopes:=FTreePageScopes;FTreePageScopes:=nil
  end;
  FTreePageRetiring:=True;
  try
    Pending:=False;
    for I:=0 to High(FRetiringTreePageScopes)do
    begin
      Scope:=FRetiringTreePageScopes[I].Scope;
      if Scope=nil then Continue;
      try
        Scope.RetireNativeAttachment(FRetiringTreePageScopes[I].Attachment);
        if(FRetiringTreePageScopes[I].Scope=Scope)and not Scope.HasRetirementDebt then begin
          Scope.RemoveFreeNotification(Self);FRetiringTreePageScopes[I].Scope:=nil
        end
      except
        // Accepted native terminal cannot be recast as a known no-effect
        // failure. Record copied diagnostics, retain only exact still-owed
        // pre-cancellation debt; never replay a consumed job.
        try Capture(FRetiringTreePageScopes[I].Name,'owner tree page retirement',ExceptObject)except FlagFailure end
      end;
      if FRetiringTreePageScopes[I].Scope<>nil then Pending:=True
    end;
    if not Pending then FRetiringTreePageScopes:=nil
  finally FTreePageRetiring:=False end
end;

procedure TRuneHostController.ReleaseTreePageScope(Scope:TRuneTreePageScope;Attachment:UInt64);
var I,J:Integer;DidRetire:Boolean;
begin
  // Exact older cancellation may not be suppressed solely by unrelated
  // unresolved Window read cleanup. Still forbid all actual source/GUI
  // turns, reentry and lifecycle transitions before any cancellation.
  OwnerOnly('release owner tree scope');
  if(NativeCallbackDepth<>0)or(ProjectionRefreshDepth<>0)or FTransition or FRunning or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or
    (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or TreePageBusy then
    Busy('release owner tree scope','actual source turn active');
  for I:=0 to High(FRibbons)do if FRibbons[I].Instance.OperationActive then Busy('release owner tree scope','Ribbon operation active');
  DidRetire:=False;
  try
    I:=FindTreePageScope(Scope,Attachment);
    if I<0 then begin
      // Exact prior terminal cleanup may have been blocked before cancellation;
      // no stale/alien source identity is ever re-bound or retried.
      for J:=0 to High(FRetiringTreePageScopes)do
        if(Scope<>nil)and(Attachment<>0)and(FRetiringTreePageScopes[J].Scope=Scope)and
          (FRetiringTreePageScopes[J].Attachment=Attachment)then begin
          DidRetire:=True;RetireTreePageScopes;Exit
        end;
      Exit
    end;
    DidRetire:=True;FTreePageRetiring:=True;
    try
      Scope.RetireNativeAttachment(Attachment);
      if Scope.HasRetirementDebt then Busy('release owner tree scope','exact page retirement is still owed');
      Scope.RemoveFreeNotification(Self);
      for J:=I to High(FTreePageScopes)-1 do FTreePageScopes[J]:=FTreePageScopes[J+1];
      SetLength(FTreePageScopes,Length(FTreePageScopes)-1)
    finally FTreePageRetiring:=False end
  finally
    // Even a fault during real cancellation or exact retained cleanup may
    // have delayed previously queued Date/managed terminal work. Wake only
    // after the actual guard unwinds, including exception paths; alien/no-op
    // retirement posts nothing. Never mask the original source error.
    if DidRetire then try TreePageDeliverySettled except try FlagFailure except end end
  end
end;

function TRuneHostController.OwnerTreeRawPatch(Scope:TRuneTreePageScope;Attachment:UInt64;const Permit:TRuneTreeRawPermit;const Patch:UTF8String;
  Buffer:PAnsiChar;Capacity:Cardinal;out Required:Cardinal;out EnteredNative:Boolean):Integer;
var I:Integer;Name:UTF8String;
begin
  Required:=0;EnteredNative:=False;OwnerOnly('owner tree publication');
  if not TreePageScopeLive(Scope,Attachment)then Exit(RUNE_STALE);
  if not Scope.ConsumeRawCall(Attachment,rtrkPatch,Permit)then Exit(RUNE_STALE);
  I:=FindTreePageScope(Scope,Attachment);Name:=WireName(FTreePageScopes[I].Name);
  EnteredNative:=True;
  Result:=rune_bridge_owner_tree_patch_v1(FHost,PAnsiChar(Name),PAnsiChar(Patch),Buffer,Capacity,@Required)
  // Do not ValidateResult here: status and output acceptance must settle the
  // exact preallocated owner turn before raising any post-return diagnostic.
end;

function TRuneHostController.OwnerTreeRawGet(Scope:TRuneTreePageScope;Attachment:UInt64;const Permit:TRuneTreeRawPermit;
  Buffer:PAnsiChar;Capacity:Cardinal;out Required:Cardinal):Integer;
var I:Integer;Name:UTF8String;
begin
  Required:=0;OwnerOnly('owner tree readback');
  if not TreePageScopeLive(Scope,Attachment)then Exit(RUNE_STALE);
  if not Scope.ConsumeRawCall(Attachment,rtrkGet,Permit)then Exit(RUNE_STALE);
  I:=FindTreePageScope(Scope,Attachment);Name:=WireName(FTreePageScopes[I].Name);
  Result:=rune_bridge_owner_tree_get_v1(FHost,PAnsiChar(Name),Buffer,Capacity,@Required)
end;

procedure TRuneHostController.TreePageDeliverySettled;
begin
  OwnerOnly('settle owner tree page delivery');
  if TreePageBusy or FTransition or FRunning or RuneHostCallbackActive then Exit;
  if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except try FlagFailure except end end;
  // Same reciprocal post-only transport as a settled actual cell/source turn.
  if FManagedMenus<>nil then
    try FManagedMenus.Wake except try Capture(FManagedMenus.Mount,'managed menu deferred wake',ExceptObject)except FlagFailure end end;
  if FRibbonSources<>nil then
    try FRibbonSources.Wake except try Capture(FRibbonSources.Mount,'Ribbon source deferred wake',ExceptObject)except FlagFailure end end
end;

procedure TRuneHostController.SetRibbonHandler(const NodeName: string; Kind: TRuneHostRibbonHandlerKind; Handler: TRuneRibbonAction);
var
  R: TRuneRibbon;
begin
  R := Ribbon(NodeName);
  Watch(TMethod(Handler));
  case Kind of
    rhAction:
      R.OnAction := Handler;
    rhPreview:
      R.OnPreview := Handler;
    rhChange:
      R.OnChange := Handler;
    rhNavigation:
      R.OnNavigation := Handler;
  end
end;

procedure TRuneHostController.SetRibbonProvider(const NodeName: string; Provider: TRuneRibbonProvider);
var
  R: TRuneRibbon;
  I: Integer;
begin
  R := Ribbon(NodeName);
  Watch(TMethod(Provider));
  for I := 0 to High(FRibbons) do
    if FRibbons[I].Instance = R then
    begin
      FRibbons[I].Provider := Provider;
      if Assigned(Provider) then
        R.OnResolve := ForwardProvider
      else
        R.OnResolve := nil;
      Exit
    end
end;

procedure TRuneHostController.ForwardProvider(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
var
  H: TRuneRibbonProvider;
begin
  if not FRefreshing then
    raise ERuneProtocolError.Create('Use RefreshRibbon for a controller-managed provider');
  H := FRibbons[FRefreshIndex].Provider;
  if Assigned(H) then
    H(Current, Delta)
end;

procedure TRuneHostController.RefreshRibbon(const NodeName: string);
var
  R: TRuneRibbon;
  I: Integer;
begin
  OwnerOnly('refresh ribbon');
  if FTransition or FRefreshing or (ProjectionRefreshDepth <> 0) then
    Busy('refresh ribbon', 'defer nested Ribbon or projection refresh');
  R := Ribbon(NodeName);
  for I := 0 to High(FRibbons) do
    if FRibbons[I].Instance = R then
    begin
      FTransition := True;
      FRefreshing := True;
      FRefreshIndex := I;
      try
        R.Refresh
      finally
        FRefreshing := False;
        FTransition := False
      end;
      Exit
    end
end;

function TRuneHostController.ReadControl(const Id: string): TRuneControlState;
begin
  RequireTree;
  Result := TRuneControl.ReadState(FHost, Id);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

procedure TRuneHostController.ApplyControl(const Desired: TRuneControlState; Fields: TRuneControlFields);
begin
  RequireTree;
  TRuneControl.ApplyAt(FHost, Desired, Fields);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

function TRuneHostController.ReadRich(const Id: string): TRuneRichState;
begin
  RequireTree;
  Result := TRuneRichControl.ReadState(FHost, Id);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

procedure TRuneHostController.ApplyRich(const Desired: TRuneRichState; Fields: TRuneRichFields);
begin
  RequireTree;
  TRuneRichControl.ApplyAt(FHost, Desired, Fields);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

function TRuneHostController.ReadEditJson(const Id: string): string;
var
  N: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  Result := ReadRuneEditJson(FHost, N);
  if NativeCallbackDepth = 0 then
    CheckCallbackError;
end;

function TRuneHostController.ReadTableJson(const Id: string): string;
var
  N: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  if NativeCallbackDepth = 0 then
    CheckCallbackError;
  Result := ReadRuneTableJson(FHost, N)
end;

procedure TRuneHostController.PatchTableJson(const Id, Patch: string; out Generation, Revision: UInt64);
var
  N, P: UTF8String;
  G, R: UInt64;
begin
  Generation := 0;
  Revision := 0;
  if @Generation = @Revision then
    raise ERuneBridgeInputError.CreateStatus('patch owner table', RUNE_BAD_ARGUMENT, 'distinct version outputs are required');
  RequireTree;
  N := WireName(Id);
  P := WireEncode(Patch);
  if (Length(P) = 0) or (Length(P) > MaxBytes) then
    raise ERuneProtocolError.Create('Owner table patch UTF-8 length is outside 1..16777216 bytes');
  // Surface an earlier callback failure before submitting a mutation, never
  // disguise successful publication as a failure detected after the call.
  if NativeCallbackDepth = 0 then
    CheckCallbackError;
  G := 0;
  R := 0;
  CheckRune('patch owner table', rune_bridge_table_patch_v1(FHost, PAnsiChar(N), PAnsiChar(P), @G, @R));
  Generation := G;
  Revision := R
end;

function TRuneHostController.ReadTableCellJson(const Id:string):string;
begin
  OwnerOnly('read owner cell');RequireTree;
  Result:=ReadRuneTableCellJson(FHost,WireName(Id))
end;

function TRuneHostController.OwnerCellHostMatches(Host:PRuneHost):Boolean;
begin OwnerOnly('owner cell native witness');Result:=(Host<>nil)and(Host=FHost)and Attached end;

function TRuneHostController.IsCurrentOwnerCellEvent(const Event:TRuneHostEvent):Boolean;
begin
  OwnerOnly('owner cell event provenance');
  Result:=RuneHostCallbackActive and FCellEventActive and (Event.Kind='table_cell_proposal')and(Event.Kind=FCellEvent.Kind) and
    (Event.ControlId=FCellEvent.ControlId) and (Event.Payload=FCellEvent.Payload)
end;

function TRuneHostController.IsCurrentOwnerWindowEvent(const Event:TRuneHostEvent):Boolean;
begin OwnerOnly('owner window event');Result:=RuneHostCallbackActive and FCellEventActive and(Event.Kind='table_window_offer')and(Event.Kind=FCellEvent.Kind)and
 (Event.ControlId=FCellEvent.ControlId)and(Event.Payload=FCellEvent.Payload)end;
procedure TRuneHostController.ClearWindowReadTransport;
var Old:TRuneOwnerWindowScope;G:UInt64;
begin Old:=FWindowReadReceiver;G:=FWindowReadGeneration;FWindowReadReceiver:=nil;FWindowReadCapture:=nil;FWindowReadWake:=nil;FWindowWakeDeferred:=False;FWindowReadGeneration:=0;FWindowReadNode:='';
 if Old<>nil then begin Old.RetireWindowRegistration(FWindowRegistrationSerial,G);Old.RemoveFreeNotification(Self)end
end;
function TRuneHostController.IntegratedPagedFacetHeld:Boolean;
begin Result:=FIntegratedPagedFacetUnknown or(FIntegratedPagedFacetTokenJson<>'') end;
function TRuneHostController.IntegratedPagedFacetDebt:Boolean;
begin Result:=IntegratedPagedFacetHeld or(Length(FIntegratedPagedFacetIgnored)<>0) end;
function TRuneHostController.ReadIntegratedPagedFacetState(out Reply:string):Integer;
var State:TRuneIntegratedPagedState;
begin
 Result:=ReadIntegratedHeaderRaw('{"op":"paged_facet","paged_facet":{"kind":"state","scope":'+IntegratedDetailScopeJson+'}}',Reply);
 if Result<>RUNE_OK then Exit;
 State:=ReadRuneIntegratedPagedState(Reply);
 if State.Scope.ToJson<>IntegratedDetailScopeJson then raise ERuneProtocolError.Create('Integrated paged facet root scope changed')
end;
function TRuneHostController.DetailIdleForPaged:Boolean;
var Reply:string;S:TRuneIntegratedDetailRegistryRead;R:TRuneIntegratedReadState;
begin
  Result:=False;
  if IntegratedDetailDebt or RuneHostCallbackActive then Exit;
  if not FIntegratedDetailRegistered then Exit(True);
  if not IntegratedDetailTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  if ReadIntegratedDetailState(Reply)<>RUNE_OK then Exit;
  S:=ReadRuneIntegratedDetailRegistry(Reply);
  if not S.Enabled then Exit(True); // exact native disabled reply, never absence
  if S.HasPending or S.HasMounted or(S.HasTerminal and not S.TerminalAcknowledged)then Exit;
  if ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply)<>RUNE_OK then Exit;
  R:=ReadRuneIntegratedState(Reply,True);
  Result:=R.HasPair and not R.Retired and not R.SourceUncertain and
    (R.Scope.ToJson=IntegratedDetailScopeJson)and S.MatchesBinding(R.Scope,R.Actual)
end;

function TRuneHostController.PagedIdleForDetail:Boolean;
var Reply:string;S:TRuneIntegratedPagedState;
begin
  Result:=False;
  if IntegratedPagedFacetDebt or RuneHostCallbackActive then Exit;
  if not FIntegratedPagedFacetRegistered then Exit(True);
  if not IntegratedPagedFacetTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  if ReadIntegratedPagedFacetState(Reply)<>RUNE_OK then Exit;
  S:=ReadRuneIntegratedPagedState(Reply);
  Result:=(not S.HasCatalogue or S.Retired)and(S.PendingPhase=rippgNone)and
    (S.PublicationPhase=rippgpNone)and not S.HasTerminal
end;

function TRuneHostController.PagedFacetTerminalRetireAllowed(const Request:string):Boolean;
var Reply:string;S:TRuneIntegratedPagedState;R:TRuneIntegratedReadState;
 function IdleRead:Boolean;
 begin
  Result:=ReadIntegratedPagedFacetState(Reply)=RUNE_OK;if not Result then Exit;S:=ReadRuneIntegratedPagedState(Reply);
  Result:=(S.PendingPhase=rippgNone)and(S.PublicationPhase=rippgpNone)and not S.HasTerminal and not IntegratedPagedFacetDebt
 end;
 function ExactPair:Boolean;
 begin
  Result:=ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply)=RUNE_OK;
  if not Result then Exit;R:=ReadRuneIntegratedState(Reply,True);
  Result:=R.HasPair and not R.Retired and (R.Scope.ToJson=IntegratedDetailScopeJson)and(Request=RuneIntegratedRetireAtJson(R.Scope,R.Actual))
 end;
begin
 Result:=False;
 if FIntegratedPagedOwnerAck.Armed or not FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt or(FIntegratedHeaderSerial=0)or
  (FIntegratedHeaderReceiptJson='')or RuneHostCallbackActive then Exit;
 if not IdleRead or not ExactPair then Exit;
 // Positive current root native terminal ACK first; never idle wrong-order retirement.
 if not IntegratedHeaderTerminal(FIntegratedHeaderSerial)then Exit;
 Result:=IdleRead and ExactPair
end;
procedure TRuneHostController.RegisterIntegratedPagedFacetTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
var Reply:string;State:TRuneIntegratedPagedState;
begin
 OwnerOnly('register integrated paged facet');
 if not IntegratedHeaderTransportCurrent(Receiver)or not Assigned(Capture)or
  (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt or
  IntegratedDetailDebt or FIntegratedFacetRegistered or IntegratedFacetDebt or
  not FIntegratedHeaderNativeBound or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or(Length(FIntegratedHeaderIgnored)<>0)or
  (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or
  RuneHostCallbackActive or FTransition or FRunning or
  ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
  raise ERuneProtocolError.Create('Exact same idle root receiver required for integrated paged facet');
 if not DetailIdleForPaged then Busy('register integrated paged facet','exact enabled idle detail registry required');
 if FIntegratedHeaderPairObserved then begin
  CheckRune('read idle paged facet registry',ReadIntegratedPagedFacetState(Reply));State:=ReadRuneIntegratedPagedState(Reply);
  if State.HasCatalogue or State.HasTerminal or(State.PendingPhase<>rippgNone)or(State.PublicationPhase<>rippgpNone)then
   Busy('register integrated paged facet','foreign or outstanding native catalogue')
 end else if not FIntegratedHeaderProvisionalProof then Busy('register integrated paged facet','exact provisional root required');
 FIntegratedPagedFacetCapture:=Capture;FIntegratedPagedFacetRegistered:=True
end;
function TRuneHostController.IntegratedPagedFacetTransportCurrent(Receiver:TComponent):Boolean;
begin OwnerOnly('integrated paged facet transport');
 Result:=FIntegratedPagedFacetRegistered and IntegratedHeaderTransportCurrent(Receiver)and FIntegratedHeaderNativeBound and
  Assigned(FIntegratedPagedFacetCapture)and(TMethod(FIntegratedPagedFacetCapture).Data=Pointer(Receiver))
end;
procedure TRuneHostController.UnregisterIntegratedPagedFacetTransport(Receiver:TComponent);
var Reply:string;State:TRuneIntegratedPagedState;
begin
 OwnerOnly('unregister integrated paged facet');
 if not IntegratedPagedFacetTransportCurrent(Receiver)then raise ERuneProtocolError.Create('Wrong or lost integrated paged facet receiver');
 if RuneHostCallbackActive or IntegratedPagedFacetHeld or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)then Busy('unregister integrated paged facet','exact read/root receipt cleanup owed');
 if not DrainIgnoredPagedFacets(True)then Busy('unregister integrated paged facet','exact ignored token cleanup owed');
 if FIntegratedHeaderPairObserved then begin
  CheckRune('read idle paged facet registry',ReadIntegratedPagedFacetState(Reply));State:=ReadRuneIntegratedPagedState(Reply);
  if(State.PendingPhase<>rippgNone)or(State.PublicationPhase<>rippgpNone)or State.HasTerminal then
   Busy('unregister integrated paged facet','exact positive native read ACK required')
  // ACKed cache is presentation only; following exact root RetireAt retires it.
 end else begin
  Reply:=IntegratedHeaderRead(Receiver,'{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}');
  if FIntegratedHeaderPairObserved or not FIntegratedHeaderProvisionalProof then Busy('unregister integrated paged facet','exact pre-publication root required')
 end;
 FIntegratedPagedFacetRegistered:=False;FIntegratedPagedFacetCapture:=nil;FIntegratedPagedFacetEventJson:=''
end;
function TRuneHostController.BeginIntegratedPagedFacetReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
begin
 OwnerOnly('reserve integrated paged facet token');
 Result:=IntegratedPagedFacetTransportCurrent(Receiver)and RuneHostCallbackActive and(TokenJson<>'')and
  (TokenJson=FIntegratedPagedFacetEventJson)and not IntegratedPagedFacetDebt and not IntegratedFacetDebt and not IntegratedDetailDebt and
  (FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)=0)and(FCellClaimId=0)and not FCellClaimBlocked and
  (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not FTransition and not FRunning and
  ((FManagedMenus=nil)or not FManagedMenus.Active)and((FRibbonSources=nil)or not FRibbonSources.Active)and not TreePageBusy;
 if Result then begin FIntegratedPagedFacetTokenJson:=TokenJson;FIntegratedPagedFacetAckJson:='' end
end;
function TRuneHostController.PagedFacetRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
var D:TRuneBindingJson;Op,F,K:TRuneJsonValue;Kind:string;Token,Current:TRuneIntegratedPagedToken;
 Publication:TRuneIntegratedPagedPublication;Terminal:TRuneIntegratedPagedTerminal;Scope:TRuneIntegratedScope;
begin
 Result:=RUNE_BAD_ARGUMENT;D:=TRuneBindingJson.Create(Request);try
  if(D.Root.Kind<>jkObject)or(D.Root.Count<>2)then Exit;
  Op:=D.Root.Field('op');F:=D.Root.Field('paged_facet');
  if(Op=nil)or(Op.Kind<>jkString)or(Op.Text<>'paged_facet')or(F=nil)or(F.Kind<>jkObject)then Exit;
  K:=F.Field('kind');if(K=nil)or(K.Kind<>jkString)then Exit;Kind:=K.Text;
  if Kind='state' then begin
   if not ReadOnly or(F.Count<>2)then Exit;
   Scope:=ReadRuneIntegratedRootScopeValue(F.Field('scope'));if Scope.ToJson=IntegratedDetailScopeJson then Result:=RUNE_OK;Exit
  end;
  if ReadOnly<>(Kind='page')then Exit;
  // Exact read/cancel/reject/ACK retain their own token authority; positive
  // native read mutation additionally requires current idle C1 binding.
  if((Kind='begin')or(Kind='resolve')or(Kind='adopt'))and
    (((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or not DetailIdleForPaged)then Exit(RUNE_BUSY);
  if FIntegratedPagedFacetUnknown or(FIntegratedPagedFacetTokenJson='')then Exit(RUNE_BUSY);
  Current:=ReadRuneIntegratedPagedToken(FIntegratedPagedFacetTokenJson);
  // The live read receiver never uses cached historical page markers as a
  // second mutation writer. A later source receipt requires matched witness activation.
  if Kind='ack' then begin
   if F.Count<>2 then Exit;Terminal:=ReadRuneIntegratedPagedTerminalValue(F.Field('terminal'));
   if Terminal.Token.Matches(Current)then Result:=RUNE_OK;Exit
  end;
  if(Kind='page')or(Kind='adopt')then begin
   if F.Count<>2 then Exit;Publication:=ReadRuneIntegratedPagedPublicationValue(F.Field('publication'));
   if Publication.Token.Matches(Current)then Result:=RUNE_OK;Exit
  end;
  if(Kind='begin')or(Kind='cancel')or(Kind='reject')then begin if F.Count<>2 then Exit end
  else if Kind='resolve' then begin if(F.Count<>3)or(F.Field('page')=nil)then Exit end else Exit;
  Token:=ReadRuneIntegratedPagedTokenValue(F.Field('token'));if Token.Matches(Current)then Result:=RUNE_OK
 finally D.Free end
end;
function TRuneHostController.IntegratedPagedFacetRead(Receiver:TComponent;const Request:string):string;
begin OwnerOnly('read integrated paged facet');
 if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedPagedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated paged facet','owner turn required');
 CheckRune('integrated paged facet read admission',PagedFacetRequestAdmission(Request,True));
 CheckRune('read integrated paged facet',ReadIntegratedHeaderRaw(Request,Result))
end;
function TRuneHostController.IntegratedPagedFacetStatus(Receiver:TComponent;const Request:string):Integer;
const AckPrefix='{"op":"paged_facet","paged_facet":{"kind":"ack",';
begin OwnerOnly('integrated paged facet status');
 if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedPagedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
 Result:=PagedFacetRequestAdmission(Request,False);if Result<>RUNE_OK then Exit;
 if Copy(Request,1,Length(AckPrefix))=AckPrefix then begin
  if (FIntegratedPagedFacetAckJson<>'')and(FIntegratedPagedFacetAckJson<>Request)then Exit(RUNE_BUSY);
  FIntegratedPagedFacetAckJson:=Request // actual exact ACK attempt, immediately before native call
 end;
 Result:=HeaderStatusRaw(Request)
end;
procedure TRuneHostController.RememberIgnoredPagedFacet(const TokenJson:string);
var Token:TRuneIntegratedPagedToken;
begin
 Token:=ReadRuneIntegratedPagedToken(TokenJson);
 if(FIntegratedPagedFacetTokenJson<>'')and Token.Matches(ReadRuneIntegratedPagedToken(FIntegratedPagedFacetTokenJson))then Exit;
 if Length(FIntegratedPagedFacetIgnored)<>0 then begin
  if Token.Matches(ReadRuneIntegratedPagedToken(FIntegratedPagedFacetIgnored[0]))then Exit;
  FIntegratedPagedFacetUnknown:=True;raise ERuneProtocolError.Create('Integrated paged facet ignored token bound')
 end;
 SetLength(FIntegratedPagedFacetIgnored,1);FIntegratedPagedFacetIgnored[0]:=TokenJson;
 FIntegratedPagedFacetIgnoredCancelAttempted:=False;FIntegratedPagedFacetIgnoredAckAttempted:=False;FIntegratedPagedFacetIgnoredAckJson:='';
 if not FQueuedDeferred then begin FQueuedDeferred:=True;FDeferredNext:=DeferredHead;DeferredHead:=Self end
end;
function TRuneHostController.DrainIgnoredPagedFacets(ExplicitRetry:Boolean):Boolean;
var Reply:string;S:TRuneIntegratedPagedState;Token:TRuneIntegratedPagedToken;Terminal:TRuneIntegratedPagedTerminal;
 function ReadState:Boolean;
 begin Result:=ReadIntegratedPagedFacetState(Reply)=RUNE_OK;if Result then S:=ReadRuneIntegratedPagedState(Reply) end;
begin
 Result:=Length(FIntegratedPagedFacetIgnored)=0;if Result then Exit;
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold then Exit;
 if FIntegratedPagedFacetDraining or IntegratedPagedFacetHeld or RuneHostCallbackActive or
  not IntegratedPagedFacetTransportCurrent(FIntegratedHeaderReceiver)then Exit;
 FIntegratedPagedFacetDraining:=True;try
  Token:=ReadRuneIntegratedPagedToken(FIntegratedPagedFacetIgnored[0]);if not ReadState then Exit;
  if S.MatchesPending(Token)then begin
   // Ignored local delivery never acquired Begin or entered provider.
   if not(S.PendingPhase in [rippgIssued,rippgRetiring])or(FIntegratedPagedFacetIgnoredCancelAttempted and not ExplicitRetry)then Exit;
   FIntegratedPagedFacetIgnoredCancelAttempted:=True;HeaderStatusRaw(RuneIntegratedPagedTokenJson(ripgCancel,Token));if not ReadState then Exit
  end;
  if S.HasTerminal and S.Terminal.Token.Matches(Token)then begin
   Terminal:=S.Terminal;if(Terminal.Kind=rippgtResolved)or(FIntegratedPagedFacetIgnoredAckAttempted and not ExplicitRetry)then Exit;
   FIntegratedPagedFacetIgnoredAckAttempted:=True;FIntegratedPagedFacetIgnoredAckJson:=Terminal.ToJson;
   HeaderStatusRaw(RuneIntegratedPagedAckJson(Terminal));if not ReadState or not S.Acknowledged(Terminal)then Exit
  end else if not S.HasLastAck or not S.LastAck.Token.Matches(Token)or(S.LastAck.Kind=rippgtResolved)then begin
   if not ExplicitRetry or not FIntegratedPagedFacetIgnoredAckAttempted or(FIntegratedPagedFacetIgnoredAckJson='')then Exit;
   Terminal:=ReadRuneIntegratedPagedTerminal(FIntegratedPagedFacetIgnoredAckJson);
   if not Terminal.Token.Matches(Token)or(Terminal.Kind=rippgtResolved)or
    not RuneIntegratedPagedReplacementAckCandidate(S,Terminal)then Exit;
   if HeaderStatusRaw(RuneIntegratedPagedAckJson(Terminal))<>RUNE_OK then Exit
  end;
  SetLength(FIntegratedPagedFacetIgnored,0);FIntegratedPagedFacetIgnoredCancelAttempted:=False;FIntegratedPagedFacetIgnoredAckAttempted:=False;FIntegratedPagedFacetIgnoredAckJson:='';Result:=True
 finally FIntegratedPagedFacetDraining:=False end
end;
function TRuneHostController.RetryIntegratedPagedFacetIgnored(Receiver:TComponent;ExplicitCleanup:Boolean):Boolean;
begin OwnerOnly('retry ignored integrated paged facet token');
 Result:=IntegratedPagedFacetTransportCurrent(Receiver)and not RuneHostCallbackActive and not IntegratedPagedFacetHeld;
 if Result then Result:=DrainIgnoredPagedFacets(ExplicitCleanup)
end;
function TRuneHostController.EndIntegratedPagedFacetReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string;RecoverReplacedAck:Boolean):Boolean;
var Token:TRuneIntegratedPagedToken;Terminal:TRuneIntegratedPagedTerminal;S:TRuneIntegratedPagedState;Reply:string;
begin OwnerOnly('release integrated paged facet token');Result:=False;
 if not IntegratedPagedFacetTransportCurrent(Receiver)or RuneHostCallbackActive or FIntegratedPagedFacetUnknown or
  (TokenJson='')or(TokenJson<>FIntegratedPagedFacetTokenJson)then Exit;
 Token:=ReadRuneIntegratedPagedToken(TokenJson);Terminal:=ReadRuneIntegratedPagedTerminal(TerminalIdentityJson);
 if not Terminal.Token.Matches(Token)or(ReadIntegratedPagedFacetState(Reply)<>RUNE_OK)then Exit;
 S:=ReadRuneIntegratedPagedState(Reply);if not S.Acknowledged(Terminal)then begin
  // Only explicit recovery of the same previously attempted exact ACK, in the same scope
  // with a newly observed catalogue. A native positive idempotent status is required.
  if not RecoverReplacedAck or not RuneIntegratedPagedReplacementAckCandidate(S,Terminal)or
   (FIntegratedPagedFacetAckJson<>RuneIntegratedPagedAckJson(Terminal))then Exit;
  if HeaderStatusRaw(FIntegratedPagedFacetAckJson)<>RUNE_OK then Exit
 end;
 // Native ACK proves presentation settlement only. Controller independently proves provider natural return before calling this.
 FIntegratedPagedFacetTokenJson:='';FIntegratedPagedFacetAckJson:='';Result:=True;
 try if not DrainIgnoredPagedFacets then if Assigned(FErrorSignal)then FErrorSignal(Self)
 except try Capture(FIntegratedHeaderNode,'ignored integrated paged facet settlement',ExceptObject)except FlagFailure end end
end;


function TRuneHostController.SpendWindowPermit(Receiver:TRuneOwnerWindowScope;Kind:TRuneWindowRawKind;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
begin Result:=(Receiver<>nil)and(Receiver=FWindowReadReceiver)and(FWindowReadGeneration=Generation)and
 Receiver.ConsumeRawCall(FWindowRegistrationSerial,FWindowReadGeneration,Kind,R,Permit)end;

procedure TRuneHostController.RegisterIntegratedHeaderTransport(Receiver:TComponent;const Id:string;Capture:TRuneHostEventHandler);
begin
  OwnerOnly('register integrated header');RequireTree;
  if(Receiver=nil)or(csDestroying in Receiver.ComponentState)or(Id='')or not Assigned(Capture)or
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedHeaderRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or
    (FWindowReadReceiver<>nil)or(FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or
    (FWindowReadTurn<>0)or(FWindowReadDebt<>0)or RuneHostCallbackActive or FTransition or FRunning or not Attached or not FHasOwnerCells or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
    raise ERuneProtocolError.Create('An exact idle attached owner is required for integrated headers');
  Receiver.FreeNotification(Self);FIntegratedHeaderReceiver:=Receiver;FIntegratedHeaderNode:=Id;
  FIntegratedHeaderGeneration:=Generation;FIntegratedHeaderCapture:=Capture;FIntegratedHeaderRegistered:=True;
  FIntegratedHeaderNativeBound:=False;FIntegratedHeaderNativeLease:=0;FIntegratedHeaderNativeIncarnation:=0;
  FIntegratedHeaderNativeAttachment:=0;FIntegratedHeaderNativeDocument:=0;FIntegratedHeaderReceiptJson:='';ClearIntegratedHeaderProgrammatic;
  FIntegratedHeaderPairPossible:=False;FIntegratedHeaderPairObserved:=False;FIntegratedHeaderProvisionalProof:=False;FIntegratedHeaderAbortAttempted:=False
end;

function TRuneHostController.IntegratedHeaderTransportCurrent(Receiver:TComponent):Boolean;
begin
  OwnerOnly('integrated header transport');
  Result:=FIntegratedHeaderRegistered and(Receiver<>nil)and(Receiver=FIntegratedHeaderReceiver)and not(csDestroying in Receiver.ComponentState)and
    (FIntegratedHeaderGeneration=Generation)and(FHost<>nil)and Attached
end;

procedure TRuneHostController.UnregisterIntegratedHeaderTransport(Receiver:TComponent);
var Reply:string;Code:Integer;Retired:Boolean;
begin
  OwnerOnly('unregister integrated header');
  if not IntegratedHeaderTransportCurrent(Receiver)then
    raise ERuneProtocolError.Create('Wrong or lost integrated header receiver');
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('unregister integrated header','close the integrated detail owner first');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('unregister integrated header','close the integrated facet owner before this operation');
  if((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or RuneHostCallbackActive then Busy('unregister integrated header','exact header receipt cleanup owed');
  if not DrainIgnoredHeaders then Busy('unregister integrated header','exact ignored receipt cleanup owed');
  Code:=ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply);
  if Code=RUNE_BAD_TARGET then
  begin
    if FIntegratedHeaderPairObserved or(FIntegratedHeaderPairPossible and not(FIntegratedHeaderProvisionalProof and FIntegratedHeaderAbortAttempted))or
       (FIntegratedHeaderNativeBound and not FIntegratedHeaderAbortAttempted)then
      Busy('unregister integrated header','published or unresolved native scope cannot be inferred retired from absence')
  end
  else
  begin
    if(Code<>RUNE_OK)or not MatchIntegratedHeaderScope(Reply,False,Retired)or not Retired then
      Busy('unregister integrated header','exact native retirement or registration abort required')
  end;
  Receiver.RemoveFreeNotification(Self);
  FIntegratedHeaderReceiver:=nil;FIntegratedHeaderCapture:=nil;FIntegratedHeaderNode:='';
  FIntegratedHeaderGeneration:=0;FIntegratedHeaderEventSerial:=0;FIntegratedHeaderEventJson:='';
  FIntegratedHeaderRegistered:=False;FIntegratedHeaderNativeBound:=False;FIntegratedHeaderReceiptJson:=''
end;

function TRuneHostController.BeginIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
begin
  OwnerOnly('reserve integrated header receipt');
  Result:=IntegratedHeaderTransportCurrent(Receiver)and RuneHostCallbackActive and(Serial<>0)and
    (Serial=FIntegratedHeaderEventSerial)and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt and(FCellClaimId=0)and not FCellClaimBlocked and
    (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not FTransition and not FRunning and
    ((FManagedMenus=nil)or not FManagedMenus.Active)and((FRibbonSources=nil)or not FRibbonSources.Active)and not TreePageBusy;
  if Result then begin FIntegratedHeaderSerial:=Serial;FIntegratedHeaderReceiptJson:=FIntegratedHeaderEventJson end
end;

function TRuneHostController.IntegratedHeaderProgrammaticHeld:Boolean;
begin Result:=FIntegratedHeaderProgrammaticRequestJson<>'' end;

procedure TRuneHostController.ClearIntegratedHeaderProgrammatic;
begin
 FIntegratedHeaderProgrammaticRequestJson:='';FIntegratedHeaderProgrammaticBeforeJson:='';
 FIntegratedHeaderProgrammaticStatusKnown:=False;FIntegratedHeaderProgrammaticStatus:=RUNE_BUSY
end;

function LocalProgrammaticWidthReceipt(const Json:string;out R:TRuneIntegratedReceipt):Boolean;
var D:TRuneBindingJson;V:TRuneJsonValue;
begin
 R:=Default(TRuneIntegratedReceipt);Result:=False;if Json='' then Exit;
 D:=TRuneBindingJson.Create(Json);try
  V:=D.Root.Field('origin');if V=nil then Exit;
  // An explicit origin is always validated by the shared strict parser.
  R:=ReadRuneIntegratedReceipt(Json,True);Result:=R.Origin=rihroProgrammaticWidth
 finally D.Free end
end;

function TRuneHostController.IntegratedHeaderProgrammaticPending(Receiver:TComponent):Boolean;
var R:TRuneIntegratedReceipt;
begin
 OwnerOnly('programmatic width receipt state');
 Result:=False;if not FIntegratedHeaderRegistered or(Receiver=nil)or(Receiver<>FIntegratedHeaderReceiver)then Exit;
 if IntegratedHeaderProgrammaticHeld then Exit(True);
 // Host may have admitted the exact receipt but its caller failed before
 // locally copying it. It remains a real serial, not proof of absence.
 if FIntegratedHeaderSerial<>0 then
  try Result:=LocalProgrammaticWidthReceipt(FIntegratedHeaderReceiptJson,R)
  except Result:=True end
end;

function ReadProgrammaticWidthState(const Json:string):TRuneIntegratedReadState;
var D:TRuneBindingJson;H:TRuneJsonValue;InlineB1:Boolean;
begin
 D:=TRuneBindingJson.Create(Json,'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
 try
  H:=D.Root.Field('header');InlineB1:=(H<>nil)and(H.Kind=jkObject)and(H.Field('inline_filter_profile')<>nil)
 finally D.Free end;
 Result:=ReadRuneIntegratedState(Json,InlineB1)
end;

function SameProgrammaticWidthTransaction(const A,B:TRuneIntegratedTransaction):Boolean;
begin
 Result:=A.Phase=B.Phase;
 if not Result or(A.Phase=ritNone)then Exit;
 Result:=A.Receipt.Matches(B.Receipt)and(A.HasEffect=B.HasEffect)and(not A.HasEffect or(A.Effect=B.Effect))and
  (A.HasView=B.HasView)and(not A.HasView or(A.View=B.View))and(A.HasActual=B.HasActual)and(not A.HasActual or A.Actual.Matches(B.Actual))
end;

function SameProgrammaticWidthBodyTransaction(const A,B:TRuneIntegratedBodyTransaction):Boolean;
begin
 Result:=A.Phase=B.Phase;
 if not Result or(A.Phase=ritNone)then Exit;
 Result:=A.Matches(B)
end;

function SameProgrammaticWidthPublication(const A,B:TRuneIntegratedPublication):Boolean;
begin
 Result:=(A.Phase=B.Phase)and((A.Phase=rippNone)or A.Identity.Matches(B.Identity))
end;

function TRuneHostController.ResolveIntegratedHeaderProgrammatic(Receiver:TComponent;Initial:Boolean;out ReceiptJson:string):Boolean;
var BeforeState,Current:TRuneIntegratedReadState;Scope:TRuneIntegratedScope;Expected:TRuneIntegratedPairStamp;
 Action:TRuneHeaderAction;Reply:string;OldSerial:UInt64;Tx:TRuneIntegratedTransaction;R:TRuneIntegratedReceipt;
begin
 Result:=False;ReceiptJson:='';
 if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive or not IntegratedHeaderProgrammaticHeld or(FIntegratedHeaderSerial<>0)then Exit;
 if not ReadRuneIntegratedProgrammaticWidthRequest(FIntegratedHeaderProgrammaticRequestJson,Scope,Expected,Action)then Exit;
 BeforeState:=ReadProgrammaticWidthState(FIntegratedHeaderProgrammaticBeforeJson);
 if ReadIntegratedHeaderRaw(RuneIntegratedGetJson(FIntegratedHeaderNode),Reply)<>RUNE_OK then Exit;
 Current:=ReadProgrammaticWidthState(Reply);
 if not Current.HasPair or Current.Retired or Current.SourceUncertain or not Current.Scope.Matches(Scope)or
   (Scope.ToJson<>IntegratedDetailScopeJson)or not Current.Actual.Matches(Expected)or not BeforeState.Actual.Matches(Expected)then Exit;
 // No effect was dispatched by this Host. Establish exact root content,
 // not just a width or an absent callback/native transaction guess.
 if (Current.ProjectedHeader<>BeforeState.ProjectedHeader)or not Current.Body.SameContent(BeforeState.Body)or
  (Current.BodyActionProfile.Present<>BeforeState.BodyActionProfile.Present)or
  (Current.BodyActionProfile.Present and not Current.BodyActionProfile.Matches(BeforeState.BodyActionProfile))or
  not SameProgrammaticWidthPublication(Current.Publication,BeforeState.Publication)then Exit;
 OldSerial:=0;
 if BeforeState.Transaction.Phase<>ritNone then OldSerial:=BeforeState.Transaction.Receipt.Serial;
 if(BeforeState.BodyTransaction.Phase<>ritNone)and(BeforeState.BodyTransaction.Receipt.Serial>OldSerial)then OldSerial:=BeforeState.BodyTransaction.Receipt.Serial;
 Tx:=Current.Transaction;R:=Tx.Receipt;
 // The native root has ONE shared transaction slot. A prior body terminal
 // may be replaced only after the worker's exact zero-unacknowledged gate
 // and the new genuine higher programmatic receipt. Never accept a second
 // current body transaction alongside that new Header receipt.
 if(Current.BodyTransaction.Phase=ritNone)and(BeforeState.BodyTransaction.Phase in [ritNone,ritTerminal])and
   (Tx.Phase<>ritNone)and(R.Origin=rihroProgrammaticWidth)and(R.Serial>OldSerial)and R.Scope.Matches(Scope)and
   R.Expected.Matches(Expected)and(RuneIntegratedActionJson(R.Action)=RuneIntegratedActionJson(Action))then
 begin
  // An initial successful status plus exact new unspent receipt may Apply.
  // A later recovery never grants Apply; caller may only decline/ack this
  // exact learned receipt. No executing/foreign/source-effect proof assumed.
  if Initial then begin
    if not FIntegratedHeaderProgrammaticStatusKnown or(FIntegratedHeaderProgrammaticStatus<>RUNE_OK)or
      (Tx.Phase<>ritOffered)or Tx.HasEffect or Tx.HasActual or Tx.HasView then Exit
  end else if Tx.Phase in [ritOffered,ritClaimed]then begin
    if Tx.HasEffect or Tx.HasActual or Tx.HasView then Exit
  end else if not((Tx.Phase=ritTerminal)and Tx.HasEffect and(Tx.Effect=rheRejected)and Tx.HasView and
      (Tx.View=rhvCurrent)and not Tx.HasActual)then Exit;
  ReceiptJson:=R.ToJson;FIntegratedHeaderSerial:=R.Serial;FIntegratedHeaderReceiptJson:=ReceiptJson;
  ClearIntegratedHeaderProgrammatic;Exit(True)
 end;
 // Known non-success from status plus exact positive unchanged previous
 // state is proof no reservation was issued. Ambiguous transport outcome or
 // a different current transaction remains held, never inferred absent.
 if FIntegratedHeaderProgrammaticStatusKnown and(FIntegratedHeaderProgrammaticStatus<>RUNE_OK)and
  SameProgrammaticWidthTransaction(BeforeState.Transaction,Current.Transaction)and
  SameProgrammaticWidthBodyTransaction(BeforeState.BodyTransaction,Current.BodyTransaction)then
  ClearIntegratedHeaderProgrammatic
end;

function TRuneHostController.BeginIntegratedHeaderProgrammaticReceipt(Receiver:TComponent;const Request:string;out ReceiptJson:string):Boolean;
var Scope:TRuneIntegratedScope;Expected:TRuneIntegratedPairStamp;Action:TRuneHeaderAction;BeforeState:TRuneIntegratedReadState;
 Reply,Canonical:string;DS:TRuneIntegratedDetailRegistryRead;FS:TRuneIntegratedFacetRegistryRead;
begin
 OwnerOnly('reserve owner-origin programmatic width');Result:=False;ReceiptJson:='';
 if not IntegratedHeaderTransportCurrent(Receiver)or not FIntegratedHeaderNativeBound or not FIntegratedHeaderPairObserved or
   IntegratedHeaderProgrammaticHeld or(FIntegratedHeaderSerial<>0)or(Length(FIntegratedHeaderIgnored)<>0)or
   IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or RuneHostCallbackActive or FTransition or FRunning or
   (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or TreePageBusy or
   ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)then Exit;
 if not ReadRuneIntegratedProgrammaticWidthRequest(Request,Scope,Expected,Action)or(Scope.ToJson<>IntegratedDetailScopeJson)then Exit;
 Canonical:=RuneIntegratedProgrammaticWidthJson(Scope,Expected,Action);
 if ReadIntegratedHeaderRaw(RuneIntegratedGetJson(FIntegratedHeaderNode),Reply)<>RUNE_OK then Exit;
 BeforeState:=ReadProgrammaticWidthState(Reply);
 if not BeforeState.HasPair or BeforeState.Retired or BeforeState.SourceUncertain or not BeforeState.Scope.Matches(Scope)or
  not BeforeState.Actual.Matches(Expected)or not(BeforeState.Transaction.Phase in [ritNone,ritTerminal])or
  not(BeforeState.BodyTransaction.Phase in [ritNone,ritTerminal])or not(BeforeState.Publication.Phase in [rippNone,rippAdopted])then Exit;
 // A caller must normalize before reserving. Never change the retained request
 // or mint an alternate receipt for an off-lattice or unchanged width.
 try ValidateRuneIntegratedProgrammaticWidthFor(Action,BeforeState) except Exit end;
 // Exact same-root secondary owner gates; live pending/page/detail debt
 // cannot be bypassed merely because the explicit owner owns the thread.
 if FIntegratedDetailRegistered then begin
   if ReadIntegratedDetailState(ReceiptJson)<>RUNE_OK then begin ReceiptJson:='';Exit end;
   DS:=ReadRuneIntegratedDetailRegistry(ReceiptJson);ReceiptJson:='';
   if DS.Enabled and(not DS.MatchesBinding(Scope,Expected)or DS.HasPending or DS.HasMounted or
     (DS.HasTerminal and not DS.TerminalAcknowledged))then Exit
 end;
 if FIntegratedFacetRegistered then begin
   if ReadIntegratedFacetState(ReceiptJson)<>RUNE_OK then begin ReceiptJson:='';Exit end;
   FS:=ReadRuneIntegratedFacetState(ReceiptJson);ReceiptJson:='';
   if(FS.PendingPhase<>rifppNone)or(FS.PublicationPhase<>rifpubNone)or FS.HasTerminal then Exit
 end;
 if not PagedIdleForDetail then Exit;
 // Set sticky attempt before the single status call. A lost or exceptional
 // result never retries status; later recovery only reads the actual actor.
 FIntegratedHeaderProgrammaticRequestJson:=Canonical;FIntegratedHeaderProgrammaticBeforeJson:=Reply;
 FIntegratedHeaderProgrammaticStatusKnown:=False;FIntegratedHeaderProgrammaticStatus:=RUNE_BUSY;
 try
   FIntegratedHeaderProgrammaticStatus:=HeaderStatusRaw(Canonical);FIntegratedHeaderProgrammaticStatusKnown:=True
 except
   Exit
 end;
 try Result:=ResolveIntegratedHeaderProgrammatic(Receiver,True,ReceiptJson)
 except Result:=False;ReceiptJson:='' end
end;

function TRuneHostController.RetryIntegratedHeaderProgrammaticReceipt(Receiver:TComponent;out ReceiptJson:string):Boolean;
var R:TRuneIntegratedReceipt;T:TRuneIntegratedTransaction;Reply:string;
begin
 OwnerOnly('read exact programmatic width reservation');ReceiptJson:='';Result:=False;
 try
  if IntegratedHeaderProgrammaticHeld then Exit(ResolveIntegratedHeaderProgrammatic(Receiver,False,ReceiptJson));
  // Positive Host handoff may have been lost before the controller copied
  // its exact receipt. Read only the already retained identity; no new
  // status, mint, native callback or source effect.
  if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedHeaderSerial=0)or
     not LocalProgrammaticWidthReceipt(FIntegratedHeaderReceiptJson,R)or(R.Serial<>FIntegratedHeaderSerial)or
     (R.Scope.ToJson<>IntegratedDetailScopeJson)then Exit;
  if ReadIntegratedHeaderRaw(RuneIntegratedReceiptJson(riroGet,R),Reply)<>RUNE_OK then Exit;
  T:=ReadRuneIntegratedTransaction(Reply,True);if not T.MatchesReceipt(R)then Exit;
  if T.Phase in [ritOffered,ritClaimed]then begin
    if T.HasEffect or T.HasActual or T.HasView then Exit
  end else if not((T.Phase=ritTerminal)and T.HasEffect and(T.Effect=rheRejected)and T.HasView and
      (T.View=rhvCurrent)and not T.HasActual)then Exit;
  ReceiptJson:=R.ToJson;Result:=True
 except Result:=False;ReceiptJson:='' end
end;

function TRuneHostController.ReadIntegratedHeaderRaw(const Request:string;out Reply:string):Integer;
var P,B:UTF8String;N,A:Cardinal;
begin
  Reply:='';if IntegratedPagedOwnerNativeBlocked or(CustodialPagedDeniedNoHold and not CustodialNoHoldReadAllowed(Request))then Exit(RUNE_BUSY);P:=WireEncode(Request);
  if(Length(P)=0)or(Length(P)>MaxBytes)then Exit(RUNE_BAD_ARGUMENT);
  N:=0;Result:=rune_bridge_owner_table_header_v1(FHost,PByte(PAnsiChar(P)),Cardinal(Length(P)),nil,0,@N);
  if Result<>RUNE_OK then Exit;
  if(N=0)or(N>MaxBytes)then raise ERuneProtocolError.Create('Integrated header readback bound');
  SetLength(B,N);A:=0;
  Result:=rune_bridge_owner_table_header_v1(FHost,PByte(PAnsiChar(P)),Cardinal(Length(P)),PByte(PAnsiChar(B)),N,@A);
  if Result<>RUNE_OK then Exit;
  if A<>N then raise ERuneProtocolError.Create('Integrated header readback size changed');
  {$IFDEF FPC}Reply:=UTF8Decode(B);{$ELSE}Reply:=UTF8ToString(B);{$ENDIF}
  if WireEncode(Reply)<>B then raise ERuneProtocolError.Create('Integrated header readback UTF-8')
end;

function TRuneHostController.MatchIntegratedHeaderScope(const Reply:string;Capture:Boolean;out Retired:Boolean;AbortRequest:Boolean):Boolean;
var D:TRuneBindingJson;S,I,V:TRuneJsonValue;L,C,A,G:UInt64;
begin
  Result:=False;Retired:=False;D:=TRuneBindingJson.Create(Reply,'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
  try
    S:=D.Root.Field('scope');
    if(S=nil)or(S.Kind<>jkObject)or(S.Count<>5)then Exit;
    if not AbortRequest then
    begin
      V:=D.Root.Field('retired');if(V=nil)or(V.Kind<>jkBoolean)then Exit;
      Retired:=V.Text='true'
    end;
    I:=S.Field('instance');
    if(I=nil)or(I.Kind<>jkObject)or(I.Count<>2)then Exit;
    V:=I.Field('root');if(V=nil)or(V.Kind<>jkString)or(V.Text<>FIntegratedHeaderNode)then Exit;
    V:=I.Field('path');if(V=nil)or(V.Kind<>jkArray)or(V.Count<>0)then Exit;
    L:=RuneBindingUInt(S.Field('lease'));C:=RuneBindingUInt(S.Field('owner_incarnation'));
    A:=RuneBindingUInt(S.Field('attachment'));G:=RuneBindingUInt(S.Field('document_generation'));
    if(L=0)or(C=0)or(A=0)or(G=0)then Exit;
    if not FIntegratedHeaderNativeBound then
    begin
      if not Capture then Exit;
      FIntegratedHeaderNativeLease:=L;FIntegratedHeaderNativeIncarnation:=C;
      FIntegratedHeaderNativeAttachment:=A;FIntegratedHeaderNativeDocument:=G;FIntegratedHeaderNativeBound:=True
    end;
    Result:=(L=FIntegratedHeaderNativeLease)and(C=FIntegratedHeaderNativeIncarnation)and
      (A=FIntegratedHeaderNativeAttachment)and(G=FIntegratedHeaderNativeDocument)
  finally D.Free end
end;

function TRuneHostController.HeaderStatusRaw(const Request:string):Integer;
var P:UTF8String;
begin
  if IntegratedPagedOwnerNativeBlocked or(CustodialPagedDeniedNoHold and not CustodialNoHoldDeclineAllowed(Request))then Exit(RUNE_BUSY);
  P:=WireEncode(Request);if(Length(P)=0)or(Length(P)>MaxBytes)then Exit(RUNE_BAD_ARGUMENT);
  Result:=rune_bridge_owner_table_header_v1(FHost,PByte(PAnsiChar(P)),Cardinal(Length(P)),nil,0,nil)
end;

procedure TRuneHostController.RememberIgnoredHeader(const Receipt:string);
var I:Integer;
begin
  // Called only from the exact reserved native event route. Never call into
  // Rune, Apply, or post business from this callback.
  for I:=0 to High(FIntegratedHeaderIgnored)do if FIntegratedHeaderIgnored[I]=Receipt then Exit;
  I:=Length(FIntegratedHeaderIgnored);
  if I>=16 then raise ERuneProtocolError.Create('Integrated header ignored receipt bound');
  SetLength(FIntegratedHeaderIgnored,I+1);FIntegratedHeaderIgnored[I]:=Receipt;
  if not FQueuedDeferred then begin FQueuedDeferred:=True;FDeferredNext:=DeferredHead;DeferredHead:=Self end
end;

function LocalIntegratedBodyReceipt(const Json:string;out R:TRuneIntegratedBodyReceipt):Boolean;
var D:TRuneBindingJson;
begin
  R:=Default(TRuneIntegratedBodyReceipt);Result:=False;
  if Json='' then Exit;
  D:=TRuneBindingJson.Create(Json);
  try
    if not IsRuneIntegratedBodyReceiptValue(D.Root)then Exit;
    R:=ReadRuneIntegratedBodyReceiptValue(D.Root);Result:=True
  finally D.Free end
end;

function TRuneHostController.DrainIgnoredHeaders:Boolean;
var Receipt,Reply,Phase:string;D:TRuneBindingJson;T,V:TRuneJsonValue;I:Integer;
  BodyReceipt:TRuneIntegratedBodyReceipt;BodyTerminal:TRuneIntegratedBodyTransaction;
  function ReadBody:Boolean;
  begin
    Result:=ReadIntegratedHeaderRaw(RuneIntegratedBodyReceiptJson(ribroGet,BodyReceipt),Reply)=RUNE_OK;
    if Result then begin
      BodyTerminal:=ReadRuneIntegratedBodyTransaction(Reply);
      Result:=BodyTerminal.Receipt.Matches(BodyReceipt)
    end
  end;
  function ReadPhase:Boolean;
  begin
    Result:=False;
    if ReadIntegratedHeaderRaw('{"op":"get_transaction","receipt":'+Receipt+'}',Reply)<>RUNE_OK then Exit;
    D:=TRuneBindingJson.Create(Reply);
    try
      T:=D.Root.Field('transaction');if(T=nil)or(T.Kind<>jkObject)or(T.Count<>5)then Exit;
      V:=T.Field('phase');if(V=nil)or(V.Kind<>jkString)then Exit;Phase:=V.Text;
      if Phase='terminal' then
      begin
        V:=T.Field('effect');if(V=nil)or(V.Kind<>jkString)or(V.Text<>'rejected')then Exit;
        V:=T.Field('view');if(V=nil)or(V.Kind<>jkString)or(V.Text<>'current')then Exit
      end;
      Result:=(Phase='offered')or(Phase='claimed')or(Phase='terminal')
    finally D.Free end
  end;
begin
  Result:=Length(FIntegratedHeaderIgnored)=0;if Result then Exit;
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold then Exit;
  if(FIntegratedPagedFacetTokenJson='')and(Length(FIntegratedPagedFacetIgnored)<>0)then
    if not DrainIgnoredPagedFacets then Exit(False);
  if IntegratedPagedFacetDebt then Exit(False);
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)then
    if not DrainIgnoredDetails then begin Result:=False;Exit end;
  if IntegratedDetailDebt then begin Result:=False;Exit end;
  if FIntegratedHeaderDraining or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or RuneHostCallbackActive or
     not IntegratedHeaderTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  FIntegratedHeaderDraining:=True;
  try
    while Length(FIntegratedHeaderIgnored)<>0 do
    begin
      Receipt:=FIntegratedHeaderIgnored[0];
      if LocalIntegratedBodyReceipt(Receipt,BodyReceipt)then
      begin
        // This genuine delivered body receipt was never owner-admitted.
        // Only its unspent exact negative terminal can be acknowledged.
        if(BodyReceipt.Scope.ToJson<>IntegratedDetailScopeJson)or not ReadBody then Exit;
        if BodyTerminal.Phase in [ritOffered,ritClaimed]then
        begin
          HeaderStatusRaw(RuneIntegratedBodyReceiptJson(ribroDecline,BodyReceipt));
          if not ReadBody then Exit
        end;
        if not BodyTerminal.Definite or(BodyTerminal.Effect<>rheRejected)or
          (BodyTerminal.View<>ribvCurrent)or BodyTerminal.HasActual then Exit;
        if HeaderStatusRaw(RuneIntegratedBodyAckJson(BodyTerminal))<>RUNE_OK then Exit
      end
      else
      begin
        if not ReadPhase then Exit;
        if Phase<>'terminal' then
        begin
          // Only unspent exact receipt. Read back even if its status was lost;
          // never treat a failed decline as proof, nor retry a source operation.
          HeaderStatusRaw('{"op":"decline","receipt":'+Receipt+'}');
          if not ReadPhase or(Phase<>'terminal')then Exit
        end;
        if HeaderStatusRaw('{"op":"finish","receipt":'+Receipt+',"effect":"rejected","view":"current"}')<>RUNE_OK then Exit
      end;
      for I:=0 to High(FIntegratedHeaderIgnored)-1 do FIntegratedHeaderIgnored[I]:=FIntegratedHeaderIgnored[I+1];
      SetLength(FIntegratedHeaderIgnored,Length(FIntegratedHeaderIgnored)-1)
    end;
    Result:=True
  finally FIntegratedHeaderDraining:=False end
end;

function TRuneHostController.IntegratedHeaderTerminal(Serial:UInt64):Boolean;
var Reply,Effect,View:string;D:TRuneBindingJson;T,R,V:TRuneJsonValue;Retired:Boolean;
  BodyReceipt:TRuneIntegratedBodyReceipt;BodyTerminal:TRuneIntegratedBodyTransaction;
begin
  Result:=False;
  if FIntegratedPagedOwnerAck.Armed or(FIntegratedHeaderReceiptJson='')or(Serial=0)or not FIntegratedHeaderNativeBound then Exit;
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)then
    if not DrainIgnoredDetails then Exit;
  if IntegratedDetailDebt then Exit;
  if LocalIntegratedBodyReceipt(FIntegratedHeaderReceiptJson,BodyReceipt)then
  begin
    // Exact old body ACK can coexist with a newer never-read ignored paged
    // delivery after a lost status. Settle only that negative read debt.
    if(FIntegratedPagedFacetTokenJson='')and(Length(FIntegratedPagedFacetIgnored)<>0)then
      if not DrainIgnoredPagedFacets then Exit;
    if IntegratedPagedFacetDebt then Exit;
    if(BodyReceipt.Serial<>Serial)or(BodyReceipt.Scope.ToJson<>IntegratedDetailScopeJson)then Exit;
    if ReadIntegratedHeaderRaw(RuneIntegratedBodyReceiptJson(ribroGet,BodyReceipt),Reply)<>RUNE_OK then Exit;
    BodyTerminal:=ReadRuneIntegratedBodyTransaction(Reply);
    if not BodyTerminal.Receipt.Matches(BodyReceipt)or not BodyTerminal.Definite then Exit;
    if BodyTerminal.View=ribvRetired then
    begin
      if ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply)<>RUNE_OK then Exit;
      if not MatchIntegratedHeaderScope(Reply,False,Retired)or not Retired then Exit
    end;
    Result:=HeaderStatusRaw(RuneIntegratedBodyAckJson(BodyTerminal))=RUNE_OK;
    Exit
  end;
  if ReadIntegratedHeaderRaw('{"op":"get_transaction","receipt":'+FIntegratedHeaderReceiptJson+'}',Reply)<>RUNE_OK then Exit;
  D:=TRuneBindingJson.Create(Reply);
  try
    T:=D.Root.Field('transaction');if(T=nil)or(T.Kind<>jkObject)or(T.Count<>5)then Exit;
    R:=T.Field('receipt');if(R=nil)or(R.Kind<>jkObject)or(RuneBindingUInt(R.Field('serial'))<>Serial)then Exit;
    V:=T.Field('phase');if(V=nil)or(V.Kind<>jkString)or(V.Text<>'terminal')then Exit;
    V:=T.Field('effect');if(V=nil)or(V.Kind<>jkString)then Exit;Effect:=V.Text;
    V:=T.Field('view');if(V=nil)or(V.Kind<>jkString)then Exit;View:=V.Text;
    if not((Effect='committed')or(Effect='unchanged')or(Effect='rejected'))then Exit;
    if View='current' then Result:=Effect='rejected'
    else if View='published' then Result:=True
    else if View='retired' then
    begin
      if ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply)<>RUNE_OK then Exit;
      Result:=MatchIntegratedHeaderScope(Reply,False,Retired)and Retired
    end
  finally D.Free end;
  // A positive exact terminal acknowledgement is required before dropping
  // the local reservation. A lost reply retains it and is safe to read/ack
  // again; neither call can execute/publish an owner action.
  if Result then Result:=HeaderStatusRaw('{"op":"finish","receipt":'+FIntegratedHeaderReceiptJson+
    ',"effect":'+RuneBindingQuote(Effect)+',"view":'+RuneBindingQuote(View)+'}')=RUNE_OK
end;

function TRuneHostController.EndIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
begin
  OwnerOnly('release integrated header receipt');
  Result:=IntegratedHeaderTransportCurrent(Receiver)and(Serial<>0)and
    (FIntegratedHeaderSerial=Serial)and not RuneHostCallbackActive;
  if not Result then Exit;
  Result:=IntegratedHeaderTerminal(Serial);
  if Result then
  begin
    FIntegratedHeaderSerial:=0;FIntegratedHeaderReceiptJson:='';
    // Never turn the positively acknowledged local receipt into a false
    // failure because a different ignored receipt still owes cleanup.
    try
      if not DrainIgnoredHeaders or not DrainIgnoredFacets or not DrainIgnoredPagedFacets then
        if Assigned(FErrorSignal)then FErrorSignal(Self)
    except
      try Capture(FIntegratedHeaderNode,'ignored integrated header/facet settlement',ExceptObject)except FlagFailure end
    end
  end
end;

function TRuneHostController.ArmIntegratedPagedOwnerReceipt(Receiver:TComponent;const Receipt:TRuneIntegratedReceipt):Boolean;
var Current:TRuneIntegratedReceipt;
begin
 OwnerOnly('arm custodial paged owner receipt');Result:=False;
 if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive or not FIntegratedPagedFacetRegistered or
  FIntegratedPagedOwnerAck.Armed or FIntegratedPagedOwnerUnboundUnknown or not RuneIntegratedPagedOwnerReceiptValid(Receipt)or
  (FIntegratedHeaderSerial<>Receipt.Serial)or(FIntegratedHeaderReceiptJson='')or
  (Receipt.Scope.ToJson<>IntegratedDetailScopeJson)then Exit;
 Current:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
 if not Current.Matches(Receipt)then Exit;
 Result:=FIntegratedPagedOwnerAck.Arm(Current);if Result then begin FIntegratedPagedOwnerAdmissionKnown:=False;FIntegratedPagedOwnerAdmission:=rpoUnknown;FIntegratedPagedOwnerDispatchUnknown:=False end
end;
function TRuneHostController.IntegratedPagedOwnerNativeBlocked:Boolean;
begin Result:=FIntegratedPagedOwnerUnboundUnknown or(FIntegratedPagedOwnerAck.Armed and(not FIntegratedPagedOwnerAdmissionKnown or FIntegratedPagedOwnerAckInFlight or FIntegratedPagedOwnerDispatchUnknown or FIntegratedPagedOwnerAck.Positive))end;
function TRuneHostController.CustodialPagedDeniedNoHold:Boolean;
begin
 Result:=FIntegratedPagedOwnerAck.Armed and FIntegratedPagedOwnerAdmissionKnown and(FIntegratedPagedOwnerAdmission=rpoDeniedNoHold)
end;
function TRuneHostController.CustodialNoHoldReadAllowed(const Request:string):Boolean;
var R:TRuneIntegratedReceipt;
begin
 Result:=False;if not CustodialPagedDeniedNoHold or(FIntegratedHeaderSerial=0)or(FIntegratedHeaderReceiptJson='')then Exit;
 R:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
 Result:=(R.Serial=FIntegratedHeaderSerial)and FIntegratedPagedOwnerAck.MatchesReceipt(R)and
  (R.Scope.ToJson=IntegratedDetailScopeJson)and RuneIntegratedPagedOwnerNoHoldReadAllowed(R,Request)
end;
function TRuneHostController.CustodialNoHoldDeclineAllowed(const Request:string):Boolean;
var R:TRuneIntegratedReceipt;Tx:TRuneIntegratedTransaction;Reply:string;
begin
 Result:=False;if not CustodialPagedDeniedNoHold or(FIntegratedHeaderSerial=0)or(FIntegratedHeaderReceiptJson='')then Exit;
 R:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
 if(R.Serial<>FIntegratedHeaderSerial)or not FIntegratedPagedOwnerAck.MatchesReceipt(R)or
  (R.Scope.ToJson<>IntegratedDetailScopeJson)or(Request<>RuneIntegratedReceiptJson(riroDecline,R))then Exit;
 if ReadIntegratedHeaderRaw(RuneIntegratedReceiptJson(riroGet,R),Reply)<>RUNE_OK then Exit;
 Tx:=ReadRuneIntegratedTransaction(Reply,True);
 Result:=RuneIntegratedPagedOwnerNoHoldDeclineAllowed(Tx,R,Request)
end;
function TRuneHostController.CustodialPagedInitialFinishAllowed(const Request:string):Boolean;
var Current:TRuneIntegratedReceipt;Tx:TRuneIntegratedTransaction;R:TRuneIntegratedReadState;Reply:string;
begin
 Result:=False;
 if not FIntegratedPagedOwnerAck.Armed or IntegratedPagedOwnerNativeBlocked or
  not FIntegratedHeaderNativeBound or(FIntegratedHeaderSerial=0)or(FIntegratedHeaderReceiptJson='')then Exit;
 Current:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
 if(Current.Serial<>FIntegratedHeaderSerial)or not FIntegratedPagedOwnerAck.MatchesReceipt(Current)or
  (Current.Scope.ToJson<>IntegratedDetailScopeJson)then Exit;
 if ReadIntegratedHeaderRaw('{"op":"get_transaction","receipt":'+FIntegratedHeaderReceiptJson+'}',Reply)<>RUNE_OK then Exit;
 Tx:=ReadRuneIntegratedTransaction(Reply,True);
 if not RuneIntegratedPagedOwnerInitialFinishAllowed(Tx,Current,Request)then Exit;
 if ReadIntegratedHeaderRaw('{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}',Reply)<>RUNE_OK then Exit;
 R:=ReadRuneIntegratedState(Reply,True);
 // A live pair with the exact current adopted receipt only. The terminal
 // second Finish (including old tombstone replay) belongs solely to the latch.
 Result:=R.HasPair and not R.Retired and not R.SourceUncertain and R.Scope.Matches(Current.Scope)and
  R.Actual.Matches(Tx.Actual)and R.Transaction.HasActual and R.Transaction.Actual.Matches(Tx.Actual)and
  RuneIntegratedPagedOwnerInitialFinishAllowed(R.Transaction,Current,Request)
end;
function TRuneHostController.ConfirmIntegratedPagedOwnerAdmission(Receiver:TComponent;const Receipt:TRuneIntegratedReceipt;Admission:TRunePagedOwnerAdmission):Boolean;
begin
 OwnerOnly('confirm custodial paged admission');
 Result:=IntegratedHeaderTransportCurrent(Receiver)and not RuneHostCallbackActive and not FIntegratedPagedOwnerAdmissionKnown and
  not FIntegratedPagedOwnerUnboundUnknown and not FIntegratedPagedOwnerDispatchUnknown and
  FIntegratedPagedOwnerAck.Armed and not FIntegratedPagedOwnerAck.Positive and
  (FIntegratedHeaderSerial=Receipt.Serial)and FIntegratedPagedOwnerAck.MatchesReceipt(Receipt)and
  (Admission in [rpoDeniedNoHold,rpoRetained]);
 if Result then begin FIntegratedPagedOwnerAdmission:=Admission;FIntegratedPagedOwnerAdmissionKnown:=True end
end;
function TRuneHostController.HoldIntegratedPagedOwnerDispatch(Receiver:TComponent;Serial:UInt64):Boolean;
begin
 OwnerOnly('hold uncertain custodial paged dispatch');
 Result:=(Receiver<>nil)and(Receiver=FIntegratedHeaderReceiver)and(Serial<>0)and
  (Serial=FIntegratedHeaderSerial)and FIntegratedPagedOwnerAck.Armed;
 if Result then FIntegratedPagedOwnerDispatchUnknown:=True
end;
function TRuneHostController.HoldIntegratedPagedOwnerUnbound(Receiver:TComponent;Serial:UInt64):Boolean;
begin
 OwnerOnly('hold unbound custodial paged receipt');
 // Exact already retained local receiver/serial, only a denial latch.
 // It never establishes a binding or authorizes native ACK/release.
 Result:=(Receiver<>nil)and(Receiver=FIntegratedHeaderReceiver)and(Serial<>0)and
  (Serial=FIntegratedHeaderSerial)and FIntegratedPagedFacetRegistered and(FIntegratedHeaderReceiptJson<>'');
 if Result then FIntegratedPagedOwnerUnboundUnknown:=True
end;
function TRuneHostController.AckIntegratedPagedOwnerReceipt(Receiver:TComponent;const Terminal:TRuneIntegratedTransaction):Boolean;
var Reply,Request:string;R:TRuneIntegratedReadState;Tx:TRuneIntegratedTransaction;Retired:Boolean;P:UTF8String;Status:Integer;
begin
 OwnerOnly('ack custodial paged owner receipt');Result:=False;
 if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive or not FIntegratedHeaderNativeBound or
  not FIntegratedPagedOwnerAck.Armed or IntegratedPagedOwnerNativeBlocked or
  (FIntegratedHeaderSerial<>Terminal.Receipt.Serial)or(FIntegratedHeaderReceiptJson='')or
  not FIntegratedPagedOwnerAck.MatchesReceipt(Terminal.Receipt)or
  not RuneIntegratedPagedOwnerTerminalValid(Terminal,Terminal.Receipt)or IntegratedDetailDebt or IntegratedPagedFacetDebt then Exit;
 if CustodialPagedDeniedNoHold and not RuneIntegratedPagedOwnerNoCallTransactionValid(Terminal,Terminal.Receipt)then Exit;
 if ReadIntegratedHeaderRaw(RuneIntegratedReceiptJson(riroGet,Terminal.Receipt),Reply)<>RUNE_OK then Exit;
 Tx:=ReadRuneIntegratedTransaction(Reply,True);
 if not RuneIntegratedPagedOwnerTerminalMatches(Tx,Terminal)then Exit;
 if ReadIntegratedHeaderRaw(RuneIntegratedGetJson(Terminal.Receipt.Scope.Root),Reply)<>RUNE_OK then Exit;
 if not MatchIntegratedHeaderScope(Reply,False,Retired)then Exit;
 if Tx.View=rhvRetired then begin if not Retired then Exit end
 else begin
  R:=ReadRuneIntegratedState(Reply,True);
  if Retired or not R.HasPair or not R.Scope.Matches(Tx.Receipt.Scope)or
   not RuneIntegratedPagedOwnerTerminalMatches(R.Transaction,Tx)then Exit;
  if Tx.View=rhvPublished then begin if not R.Actual.Matches(Tx.Actual)then Exit end
  else if not R.Actual.Matches(Tx.Receipt.Expected)then Exit
 end;
 // Fully prepare every fallible copy/encoding before the actual native ACK.
 // The only action after RUNE_OK is an allocation-free Boolean latch.
 Request:=RuneIntegratedFinishJson(Tx.Receipt,Tx.Effect,Tx.View);P:=WireEncode(Request);
 if(Length(P)=0)or(Length(P)>MaxBytes)or not FIntegratedPagedOwnerAck.Prepare(Tx)then Exit;
 FIntegratedPagedOwnerAckInFlight:=True;
 Status:=rune_bridge_owner_table_header_v1(FHost,PByte(PAnsiChar(P)),Cardinal(Length(P)),nil,0,nil);
 if Status=RUNE_OK then Result:=FIntegratedPagedOwnerAck.RecordPositive;
 FIntegratedPagedOwnerAckInFlight:=False
 // Slot/latch retained. No ignored drain, notification, or other native call.
end;
function TRuneHostController.IntegratedPagedOwnerAckKnown(Receiver:TComponent;Serial:UInt64):Boolean;
begin
 OwnerOnly('observe custodial paged ACK latch');
 Result:=(Receiver<>nil)and(Receiver=FIntegratedHeaderReceiver)and(Serial<>0)and
  (Serial=FIntegratedHeaderSerial)and FIntegratedPagedOwnerAck.Positive
end;
function TRuneHostController.ObserveIntegratedPagedOwnerAck(Receiver:TComponent;Serial:UInt64;out Terminal:TRuneIntegratedTransaction):Boolean;
begin
 Terminal:=Default(TRuneIntegratedTransaction);Result:=IntegratedPagedOwnerAckKnown(Receiver,Serial)and
  FIntegratedPagedOwnerAck.Observe(Terminal)
end;
function TRuneHostController.ReleaseIntegratedPagedOwnerAck(Receiver:TComponent;const Terminal:TRuneIntegratedTransaction):Boolean;
begin
 OwnerOnly('release custodial paged local ACK');Result:=False;
 if RuneHostCallbackActive or FIntegratedPagedOwnerUnboundUnknown or FIntegratedPagedOwnerDispatchUnknown or
  not IntegratedPagedOwnerAckKnown(Receiver,Terminal.Receipt.Serial)or
  not FIntegratedPagedOwnerAck.Release(Terminal)then Exit;
 // Local-only release, after matching Grid independently confirmed custody.
 FIntegratedHeaderSerial:=0;FIntegratedHeaderReceiptJson:='';FIntegratedPagedOwnerAdmissionKnown:=False;FIntegratedPagedOwnerAdmission:=rpoUnknown;FIntegratedPagedOwnerDispatchUnknown:=False;Result:=True;
 // Ignored exact tokens remain queued for ordinary later owner cleanup;
 // never drain or signal an external callback here.
end;

function TRuneHostController.D1RequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
var D:TRuneBindingJson;Op,N,K,V:TRuneJsonValue;Kind:string;
  Scope:TRuneIntegratedScope;BR,CurrentBody:TRuneIntegratedBodyReceipt;
  HR,CurrentHeader:TRuneIntegratedReceipt;
begin
  Result:=RUNE_BAD_ARGUMENT;D:=TRuneBindingJson.Create(Request,'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
  try
    if(D.Root.Kind<>jkObject)or(D.Root.Count<>2)then Exit;
    Op:=D.Root.Field('op');N:=D.Root.Field('d1');
    if(Op=nil)or(Op.Kind<>jkString)or(Op.Text<>'d1')or(N=nil)or(N.Kind<>jkObject)then Exit;
    K:=N.Field('op');if(K=nil)or(K.Kind<>jkString)then Exit;Kind:=K.Text;
    if ReadOnly<>(Kind='get_body_transaction')then Exit;
    if(Kind='install_at')or(Kind='refresh_at')then
    begin
      if N.Count<>6 then Exit;
      if((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or(Length(FIntegratedHeaderIgnored)<>0)then Exit(RUNE_BUSY);
      Scope:=ReadRuneIntegratedRootScopeValue(N.Field('scope'));
      if Scope.ToJson=IntegratedDetailScopeJson then Result:=RUNE_OK;
      Exit
    end;
    if(FIntegratedHeaderSerial=0)or(FIntegratedHeaderReceiptJson='')then Exit(RUNE_BUSY);
    if Kind='publish_header_pair' then
    begin
      if(N.Count<>5)or LocalIntegratedBodyReceipt(FIntegratedHeaderReceiptJson,CurrentBody)then Exit;
      CurrentHeader:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
      { Native strict parser independently validates full publication and current
        exact receipt; compare canonical typed identity before passing it. }
      V:=N.Field('receipt');if(V=nil)or(V.Kind<>jkObject)then Exit;
      HR:=ReadRuneIntegratedReceiptValue(V,True);
      if(CurrentHeader.Serial=FIntegratedHeaderSerial)and(CurrentHeader.Scope.ToJson=IntegratedDetailScopeJson)and CurrentHeader.Matches(HR)then Result:=RUNE_OK;
      Exit
    end;
    if not LocalIntegratedBodyReceipt(FIntegratedHeaderReceiptJson,CurrentBody)or
       (CurrentBody.Serial<>FIntegratedHeaderSerial)or(CurrentBody.Scope.ToJson<>IntegratedDetailScopeJson)then Exit(RUNE_BUSY);
    if Kind='ack_body_transaction' then
    begin
      // The current root End helper owns the definite typed terminal ACK.
      // Do not let an ordinary status call bypass the local receipt lifecycle.
      Exit(RUNE_BAD_ARGUMENT)
    end;
    if(Kind='get_body_transaction')or(Kind='claim_body')or(Kind='begin_body')or(Kind='decline_body')or
      (Kind='finish_body')or(Kind='hold_body_cleanup')or(Kind='retire_body_transaction')then
    begin if N.Count<>2 then Exit end
    else if(Kind='mark_body_effect')or(Kind='adopted_body')then begin if N.Count<>3 then Exit end
    else if Kind='publish_body_pair' then begin if N.Count<>5 then Exit end
    else if Kind='complete_body_current' then begin if N.Count<>6 then Exit end
    else Exit;
    BR:=ReadRuneIntegratedBodyReceiptValue(N.Field('receipt'));
    if BR.Matches(CurrentBody)then Result:=RUNE_OK
  finally D.Free end
end;

function TRuneHostController.IntegratedHeaderRead(Receiver:TComponent;const Request:string):string;
var D:TRuneBindingJson;V:TRuneJsonValue;Retired,HasScope,PairObserved,ProvisionalFields:Boolean;
  function NullField(const Name:string):Boolean;
  var N:TRuneJsonValue;
  begin N:=D.Root.Field(Name);Result:=(N<>nil)and(N.Kind=jkNull) end;
  function FalseField(const Name:string):Boolean;
  var N:TRuneJsonValue;
  begin N:=D.Root.Field(Name);Result:=(N<>nil)and(N.Kind=jkBoolean)and(N.Text='false') end;
begin
  OwnerOnly('read integrated header');
  if IntegratedPagedOwnerNativeBlocked or not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated header','owner turn required');
  if CustodialPagedDeniedNoHold and not CustodialNoHoldReadAllowed(Request)then Busy('read custodial no-hold receipt','exact root or receipt read only');
  D:=TRuneBindingJson.Create(Request);
  try
    V:=D.Root.Field('op');
    if(V<>nil)and(V.Kind=jkString)and((V.Text='detail')or(V.Text='detail_tree')or(V.Text='detail_tree_v2')or(V.Text='facet')or(V.Text='paged_facet')or(V.Text='programmatic_width_at'))then
      raise ERuneProtocolError.Create('Use the dedicated registered integrated read transport');
    if(V<>nil)and(V.Kind=jkString)and(V.Text='d1')then
      CheckRune('D1 root read admission',D1RequestAdmission(Request,True));
  finally D.Free end;
  CheckRune('read integrated header',ReadIntegratedHeaderRaw(Request,Result));
  D:=TRuneBindingJson.Create(Result,'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
  // Copy only observational scalars while the bounded tree is borrowed. Result
  // remains the same immutable text for MatchIntegratedHeaderScope; no node survives.
  PairObserved:=False;ProvisionalFields:=False;
  try
    HasScope:=D.Root.Field('scope')<>nil;
    if HasScope then begin
      V:=D.Root.Field('actual');
      PairObserved:=((V<>nil)and(V.Kind<>jkNull))or
        ((D.Root.Field('publication')<>nil)and(D.Root.Field('publication').Kind<>jkNull));
      ProvisionalFields:=NullField('actual')and NullField('publication')and NullField('transaction')and
        NullField('header')and NullField('body_value')and FalseField('source_uncertain')and
        FalseField('presented')and FalseField('enabled')
    end
  finally D.Free end;
  if HasScope then begin
    if not MatchIntegratedHeaderScope(Result,True,Retired)then raise ERuneProtocolError.Create('Integrated header native scope changed');
    // Only exact observed native readback can prove an attempted install
    // did not publish. Once any pair/publication was observed, never learn
    // provisional status again or infer retirement from missing get.
    if PairObserved then FIntegratedHeaderPairObserved:=True;
    FIntegratedHeaderProvisionalProof:=not FIntegratedHeaderPairObserved and not Retired and ProvisionalFields;
    if not FIntegratedHeaderProvisionalProof then FIntegratedHeaderAbortAttempted:=False;
    if FIntegratedHeaderPairObserved or not FIntegratedHeaderProvisionalProof then FIntegratedHeaderPairPossible:=True
  end
end;

function TRuneHostController.IntegratedHeaderStatus(Receiver:TComponent;const Request:string):Integer;
var D:TRuneBindingJson;V,N,K:TRuneJsonValue;Retired,HasOp:Boolean;OpText,D1OpText:string;
begin
  OwnerOnly('integrated header status');
  if IntegratedPagedOwnerNativeBlocked or not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive or IntegratedHeaderProgrammaticHeld then Exit(RUNE_BUSY);
  if CustodialPagedDeniedNoHold then Exit(HeaderStatusRaw(Request)); // exact decline only; do not drain other receipts
  D:=TRuneBindingJson.Create(Request,'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
  OpText:='';D1OpText:='';
  // Only immutable operation names survive the first decode. Detailed D1
  // admission below still validates the same exact Request, after this tree is freed.
  try
    V:=D.Root.Field('op');HasOp:=(V<>nil)and(V.Kind=jkString);
    if HasOp then begin
      OpText:=V.Text;
      if OpText='d1' then begin
        N:=D.Root.Field('d1');
        if(N<>nil)and(N.Kind=jkObject)then begin K:=N.Field('op');if(K<>nil)and(K.Kind=jkString)then D1OpText:=K.Text end
      end
    end
  finally D.Free end;
  if HasOp and((OpText='detail')or(OpText='detail_tree')or(OpText='detail_tree_v2')or(OpText='facet')or(OpText='paged_facet')or(OpText='programmatic_width_at'))then Exit(RUNE_BAD_ARGUMENT);
  if HasOp and(OpText='d1')then begin Result:=D1RequestAdmission(Request,False);if Result<>RUNE_OK then Exit end;
    if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)and not DrainIgnoredDetails then Exit(RUNE_BUSY);
    if IntegratedDetailDebt then Exit(RUNE_BUSY);
    if(FIntegratedPagedFacetTokenJson='')and(Length(FIntegratedPagedFacetIgnored)<>0)and not DrainIgnoredPagedFacets then Exit(RUNE_BUSY);
    if IntegratedPagedFacetDebt then Exit(RUNE_BUSY);
    if(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)<>0)and not DrainIgnoredHeaders then Exit(RUNE_BUSY);
    if HasOp then
    begin
      if FIntegratedDetailRegistered and((OpText='retire_at')or(OpText='retire_publication')or(OpText='abort_registration'))then Exit(RUNE_BUSY);
      if (FIntegratedFacetRegistered or FIntegratedFacetUnknown)and
        ((OpText='retire_at')or(OpText='retire_publication')or(OpText='abort_registration'))then
      begin
        // Exact root terminal cleanup may need RetireAt before local End.
        // Positive native terminal ACK first; no idle wrong-order retirement.
        if(OpText<>'retire_at')or not FacetTerminalRetireAllowed(Request)then Exit(RUNE_BUSY)
      end;
      if(FIntegratedPagedFacetRegistered or FIntegratedPagedFacetUnknown)and
        ((OpText='retire_at')or(OpText='retire_publication')or(OpText='abort_registration'))then
        if(OpText<>'retire_at')or not PagedFacetTerminalRetireAllowed(Request)then Exit(RUNE_BUSY);
      if OpText='d1' then
      begin
        if(D1OpText='install_at')or(D1OpText='refresh_at')or(D1OpText='publish_header_pair')or(D1OpText='publish_body_pair')then
        begin FIntegratedHeaderPairPossible:=True;FIntegratedHeaderProvisionalProof:=False;FIntegratedHeaderAbortAttempted:=False end
      end
      else if(OpText='install_at')or(OpText='refresh_at')or(OpText='publish_pair')then
      begin
        FIntegratedHeaderPairPossible:=True;FIntegratedHeaderProvisionalProof:=False;FIntegratedHeaderAbortAttempted:=False
      end
      else if(OpText='abort_registration')and not FIntegratedHeaderPairObserved and
          FIntegratedHeaderProvisionalProof and MatchIntegratedHeaderScope(Request,False,Retired,True)then
        FIntegratedHeaderAbortAttempted:=True
    end;
    // Ordinary Finish may only create this exact adopted terminal. A second
    // Finish on a terminal is its ACK, and must never bypass the custodial latch.
    if FIntegratedPagedOwnerAck.Armed and HasOp and(OpText='finish')and
      not CustodialPagedInitialFinishAllowed(Request)then Exit(RUNE_BUSY);
  Result:=HeaderStatusRaw(Request)
end;

function TRuneHostController.IntegratedDetailHeld:Boolean;
begin
  Result:=FIntegratedDetailUnknown or(FIntegratedDetailTokenJson<>'')or FIntegratedDetailTreeUnknown or
    (FIntegratedDetailTreeTokenJson<>'')or(FIntegratedDetailTreeAckJson<>'')or(Length(FIntegratedDetailTreeIgnored)<>0)or
    (FIntegratedDetailTreeV2EventJson<>'')or(FIntegratedDetailTreeV2LoadJson<>'')or(FIntegratedDetailTreeV2LeafJson<>'')or(FIntegratedDetailTreeV2IgnoredJson<>'')or(FIntegratedDetailTreeV2AckJson<>'')
end;

function TRuneHostController.IntegratedDetailDebt:Boolean;
begin
  Result:=IntegratedDetailHeld or(Length(FIntegratedDetailIgnored)<>0) or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown
end;

function TRuneHostController.IntegratedDetailScopeJson:string;
var Scope:TRuneIntegratedScope;
begin
  Scope.Root:=FIntegratedHeaderNode;Scope.Lease:=FIntegratedHeaderNativeLease;
  Scope.OwnerIncarnation:=FIntegratedHeaderNativeIncarnation;
  Scope.Attachment:=FIntegratedHeaderNativeAttachment;Scope.DocumentGeneration:=FIntegratedHeaderNativeDocument;
  if not FIntegratedHeaderNativeBound or not Scope.Valid then
    raise ERuneProtocolError.Create('Exact root scope required for integrated detail');
  Result:=Scope.ToJson
end;

function TRuneHostController.ReadIntegratedDetailState(out Reply:string):Integer;
var State:TRuneIntegratedDetailRegistryRead;
begin
  // Existing matched root scope; disabled is an exact native value, never an
  // absent target, status failure, or locally inferred retirement.
  Result:=ReadIntegratedHeaderRaw('{"op":"detail","detail":{"kind":"state","scope":'+IntegratedDetailScopeJson+'}}',Reply);
  if Result<>RUNE_OK then Exit;
  State:=ReadRuneIntegratedDetailRegistry(Reply);
  if State.Scope.ToJson<>IntegratedDetailScopeJson then
    raise ERuneProtocolError.Create('Integrated detail native root scope changed')
end;

procedure TRuneHostController.RegisterIntegratedDetailTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
var Reply:string;State:TRuneIntegratedDetailRegistryRead;
begin
  OwnerOnly('register integrated detail');
  if not IntegratedHeaderTransportCurrent(Receiver)or not Assigned(Capture)or
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedDetailRegistered or IntegratedDetailDebt or IntegratedPagedFacetDebt or
    not FIntegratedHeaderNativeBound or not FIntegratedHeaderPairObserved or
    ((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or(Length(FIntegratedHeaderIgnored)<>0)or
    (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or
    (FWindowReadTurn<>0)or(FWindowReadDebt<>0)or RuneHostCallbackActive or FTransition or FRunning or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
    raise ERuneProtocolError.Create('An exact idle registered root owner is required for integrated detail');
  if not PagedIdleForDetail then Busy('register integrated detail','exact idle paged facet registry required');
  CheckRune('read disabled detail registry',ReadIntegratedDetailState(Reply));
  State:=ReadRuneIntegratedDetailRegistry(Reply);
  if State.Enabled then Busy('register integrated detail','foreign or already enabled detail registry');
  // The exact same root receiver already owes the weak FreeNotification.
  FIntegratedDetailCapture:=Capture;FIntegratedDetailRegistered:=True
end;

function TRuneHostController.IntegratedDetailTransportCurrent(Receiver:TComponent):Boolean;
begin
  OwnerOnly('integrated detail transport');
  Result:=FIntegratedDetailRegistered and IntegratedHeaderTransportCurrent(Receiver)and
    FIntegratedHeaderNativeBound and Assigned(FIntegratedDetailCapture)and
    (TMethod(FIntegratedDetailCapture).Data=Pointer(Receiver))
end;

procedure TRuneHostController.UnregisterIntegratedDetailTransport(Receiver:TComponent);
var Reply:string;State:TRuneIntegratedDetailRegistryRead;
begin
  OwnerOnly('unregister integrated detail');
  if not IntegratedDetailTransportCurrent(Receiver)then
    raise ERuneProtocolError.Create('Wrong or lost integrated detail receiver');
  if RuneHostCallbackActive or IntegratedDetailHeld then Busy('unregister integrated detail','exact detail terminal cleanup owed');
  if not DrainIgnoredDetails then Busy('unregister integrated detail','ignored exact detail token cleanup owed');
  CheckRune('read disabled detail registry',ReadIntegratedDetailState(Reply));
  State:=ReadRuneIntegratedDetailRegistry(Reply);
  // Strict parser also requires all five optional values null when disabled.
  if State.Enabled then Busy('unregister integrated detail','exact native detail disable required');
  FIntegratedDetailRegistered:=False;FIntegratedDetailCapture:=nil;FIntegratedDetailEventJson:=''
end;

function TRuneHostController.BeginIntegratedDetailReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
begin
  OwnerOnly('reserve integrated detail token');
  Result:=IntegratedDetailTransportCurrent(Receiver)and RuneHostCallbackActive and(TokenJson<>'')and
    (TokenJson=FIntegratedDetailEventJson)and not IntegratedDetailDebt and not IntegratedPagedFacetDebt and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and
    (Length(FIntegratedHeaderIgnored)=0)and(FCellClaimId=0)and not FCellClaimBlocked and
    (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not FTransition and not FRunning and
    ((FManagedMenus=nil)or not FManagedMenus.Active)and((FRibbonSources=nil)or not FRibbonSources.Active)and not TreePageBusy;
  if Result then FIntegratedDetailTokenJson:=TokenJson
end;

function TRuneHostController.DetailRequestAdmission(const Request:string;ReadOnly:Boolean;BeforeDrain:Boolean):Integer;
var D:TRuneBindingJson;Op,Detail,K,N:TRuneJsonValue;Kind:string;Token,Current:TRuneIntegratedDetailLoadToken;
  Terminal:TRuneIntegratedDetailTerminal;Scope:TRuneIntegratedScope;
begin
  Result:=RUNE_BAD_ARGUMENT;D:=TRuneBindingJson.Create(Request);
  try
    if(D.Root.Kind<>jkObject)or(D.Root.Count<>2)then Exit;
    Op:=D.Root.Field('op');Detail:=D.Root.Field('detail');
    if(Op=nil)or(Op.Kind<>jkString)or(Op.Text<>'detail')or(Detail=nil)or(Detail.Kind<>jkObject)then Exit;
    K:=Detail.Field('kind');if(K=nil)or(K.Kind<>jkString)then Exit;Kind:=K.Text;
    if(Kind='state')or(Kind='enable')or(Kind='rebind')or(Kind='disable')then
    begin
      if ReadOnly<>(Kind='state')then Exit;
      if(Kind='enable')or(Kind='rebind')then
      begin
        if(Detail.Count<>4)or(Detail.Field('expected')=nil)or(Detail.Field('relations')=nil)then Exit
      end else if Detail.Count<>2 then Exit;
      Scope:=ReadRuneIntegratedRootScopeValue(Detail.Field('scope'));
      if Scope.ToJson<>IntegratedDetailScopeJson then Exit;
      // State is pure exact readback even during an unresolved token. Only
      // this exact registered root can request catalogue/disable operations.
      if ReadOnly then Result:=RUNE_OK
      else if IntegratedDetailHeld or((Length(FIntegratedDetailIgnored)<>0)and not BeforeDrain)or
        ((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or(Length(FIntegratedHeaderIgnored)<>0)or not PagedIdleForDetail then Result:=RUNE_BUSY
      else Result:=RUNE_OK;
      Exit
    end;
    if ReadOnly<>(Kind='child')then Exit;
    if((Kind='resolve')or(Kind='adopt'))and not PagedIdleForDetail then Exit(RUNE_BUSY);
    if(FIntegratedDetailTokenJson='')or FIntegratedDetailUnknown then begin Result:=RUNE_BUSY;Exit end;
    Current:=ReadRuneIntegratedDetailToken(FIntegratedDetailTokenJson);
    if Kind='ack' then
    begin
      if ReadOnly or(Detail.Count<>2)then Exit;
      Terminal:=ReadRuneIntegratedDetailTerminalValue(Detail.Field('terminal'));
      if Terminal.Token.Matches(Current)then Result:=RUNE_OK;
      Exit
    end;
    if(Kind='child')or(Kind='cancel')then begin if Detail.Count<>2 then Exit end
    else if Kind='resolve' then
    begin if(Detail.Count<>4)or(Detail.Field('header')=nil)or(Detail.Field('snapshot')=nil)then Exit end
    else if(Kind='adopt')or(Kind='discard')then
    begin if(Detail.Count<>3)or(Detail.Field('publication')=nil)then Exit end
    else if Kind='collapse' then
    begin if(Detail.Count<>4)or(Detail.Field('scope')=nil)or(Detail.Field('expected')=nil)then Exit end
    else Exit;
    N:=Detail.Field('token');Token:=ReadRuneIntegratedDetailTokenValue(N);
    if Token.Matches(Current)then Result:=RUNE_OK
    // The actual native worker still validates every exact operation field,
    // child publication, scope, expected pair and current source authority.
  finally D.Free end
end;

function TRuneHostController.IntegratedDetailRead(Receiver:TComponent;const Request:string):string;
begin
  OwnerOnly('read integrated detail');
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedDetailTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated detail','owner turn required');
  CheckRune('integrated detail read admission',DetailRequestAdmission(Request,True));
  CheckRune('read integrated detail',ReadIntegratedHeaderRaw(Request,Result))
end;

function TRuneHostController.IntegratedDetailStatus(Receiver:TComponent;const Request:string):Integer;
begin
  OwnerOnly('integrated detail status');
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedDetailTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
  // Reject a foreign namespace/root or token before any exact no-effect
  // cleanup. Old accepted local terminal must be verified before touching
  // a newer ignored token; otherwise its cancellation could replace the tombstone.
  Result:=DetailRequestAdmission(Request,False,True);if Result<>RUNE_OK then Exit;
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)and not DrainIgnoredDetails then Exit(RUNE_BUSY);
  Result:=DetailRequestAdmission(Request,False);if Result<>RUNE_OK then Exit;
  Result:=HeaderStatusRaw(Request)
end;

procedure TRuneHostController.RememberIgnoredDetail(const TokenJson:string);
var I:Integer;Token:TRuneIntegratedDetailLoadToken;
begin
  // Called only from the reserved exact actual callback, never provider read
  // or native mutation here. Keep the original token for no-effect settlement.
  Token:=ReadRuneIntegratedDetailToken(TokenJson);
  if(FIntegratedDetailTokenJson<>'')and Token.Matches(ReadRuneIntegratedDetailToken(FIntegratedDetailTokenJson))then Exit;
  for I:=0 to High(FIntegratedDetailIgnored)do
    if Token.Matches(ReadRuneIntegratedDetailToken(FIntegratedDetailIgnored[I]))then Exit;
  I:=Length(FIntegratedDetailIgnored);
  if I>=16 then begin FIntegratedDetailUnknown:=True;raise ERuneProtocolError.Create('Integrated detail ignored token bound')end;
  SetLength(FIntegratedDetailIgnored,I+1);FIntegratedDetailIgnored[I]:=TokenJson;
  if not FQueuedDeferred then begin FQueuedDeferred:=True;FDeferredNext:=DeferredHead;DeferredHead:=Self end
end;

function TRuneHostController.DrainIgnoredDetails:Boolean;
var Reply:string;State:TRuneIntegratedDetailRegistryRead;Token:TRuneIntegratedDetailLoadToken;
  Terminal:TRuneIntegratedDetailTerminal;I:Integer;
  function ReadState:Boolean;
  begin
    Result:=ReadIntegratedDetailState(Reply)=RUNE_OK;
    if Result then State:=ReadRuneIntegratedDetailRegistry(Reply)
  end;
begin
  Result:=Length(FIntegratedDetailIgnored)=0;if Result then Exit;
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold then Exit;
  if FIntegratedDetailDraining or IntegratedDetailHeld or RuneHostCallbackActive or
     not IntegratedDetailTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  FIntegratedDetailDraining:=True;
  try
    while Length(FIntegratedDetailIgnored)<>0 do
    begin
      Token:=ReadRuneIntegratedDetailToken(FIntegratedDetailIgnored[0]);
      if not ReadState then Exit;
      if State.MatchesPending(Token)then
      begin
        // Only the exact never-read pending load; no resolve/owner effect,
        // no guessed success. Read the native terminal even on status loss.
        HeaderStatusRaw(RuneIntegratedDetailTokenJson(ridtoCancel,Token));
        if not ReadState then Exit
      end;
      if not State.MatchesTerminal(Token)then Exit;
      Terminal:=State.Terminal;
      if not(Terminal.Kind in [ridtCancelled,ridtRejected])or Terminal.HasPublication then Exit;
      if not State.TerminalAcknowledged then
      begin
        HeaderStatusRaw(RuneIntegratedDetailAckJson(Terminal));
        if not ReadState or not State.MatchesTerminal(Token)or not State.Terminal.Matches(Terminal)or
          not State.TerminalAcknowledged then Exit
      end;
      for I:=0 to High(FIntegratedDetailIgnored)-1 do FIntegratedDetailIgnored[I]:=FIntegratedDetailIgnored[I+1];
      SetLength(FIntegratedDetailIgnored,Length(FIntegratedDetailIgnored)-1)
    end;
    Result:=True
  finally FIntegratedDetailDraining:=False end
end;

function TRuneHostController.RetryIntegratedDetailIgnored(Receiver:TComponent):Boolean;
begin
  OwnerOnly('retry ignored integrated detail token');
  Result:=IntegratedDetailTransportCurrent(Receiver)and not RuneHostCallbackActive and not IntegratedDetailHeld;
  if Result then Result:=DrainIgnoredDetails
  // No active accepted/unknown token is touched. No foreign pending token
  // is inferred owned: an empty local queue is simply no ignored work.
end;

function TRuneHostController.EndIntegratedDetailReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
var Token:TRuneIntegratedDetailLoadToken;Terminal:TRuneIntegratedDetailTerminal;State:TRuneIntegratedDetailRegistryRead;Reply:string;
begin
  OwnerOnly('release integrated detail token');
  Result:=False;
  if not IntegratedDetailTransportCurrent(Receiver)or RuneHostCallbackActive or FIntegratedDetailUnknown or
     (TokenJson='')or(TokenJson<>FIntegratedDetailTokenJson)then Exit;
  Token:=ReadRuneIntegratedDetailToken(TokenJson);Terminal:=ReadRuneIntegratedDetailTerminal(TerminalIdentityJson);
  if not Terminal.Token.Matches(Token)or(ReadIntegratedDetailState(Reply)<>RUNE_OK)then Exit;
  State:=ReadRuneIntegratedDetailRegistry(Reply);
  if not State.MatchesTerminal(Token)or not State.Terminal.Matches(Terminal)or not State.TerminalAcknowledged then Exit;
  // Clear only this actual positively acknowledged native terminal. Newer
  // ignored detail/header events never invalidate the positive old release.
  FIntegratedDetailTokenJson:='';Result:=True;
  try
    if not DrainIgnoredDetails or not DrainIgnoredHeaders then
      if Assigned(FErrorSignal)then FErrorSignal(Self)
  except
    try Capture(FIntegratedHeaderNode,'ignored integrated detail settlement',ExceptObject)except FlagFailure end
  end
end;


// Held C2 exact root receiver. This transport is inert until the matched
// renderer capability and generated shared contract actually admit Enable.
procedure TRuneHostController.RegisterIntegratedDetailTreeV2Transport(Receiver:TComponent;const ExpectedPairJson:string;Capture:TRuneHostEventHandler);
var Reply:string;S:TRuneDetailTreeV2StableFamily;C1:TRuneIntegratedDetailRegistryRead;
begin
 OwnerOnly('register integrated detail tree');
 if not IntegratedHeaderTransportCurrent(Receiver)or not Assigned(Capture)or(TMethod(Capture).Data<>Pointer(Receiver))or
  FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown or FIntegratedDetailRegistered or IntegratedDetailDebt or
  FIntegratedPagedOwnerAck.Armed or FIntegratedPagedOwnerUnboundUnknown or FIntegratedPagedOwnerAckInFlight or FIntegratedPagedOwnerDispatchUnknown or
  FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt or
  not FIntegratedHeaderNativeBound or not FIntegratedHeaderPairObserved or(ExpectedPairJson='')or
  (FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld or(Length(FIntegratedHeaderIgnored)<>0)or
  (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or
  RuneHostCallbackActive or FTransition or FRunning or((FManagedMenus<>nil)and FManagedMenus.Active)or
  ((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then Busy('register integrated detail tree','exact exclusive idle root required');
 CheckRune('read disabled C1 registry',ReadIntegratedDetailState(Reply));C1:=ReadRuneIntegratedDetailRegistry(Reply);
 if C1.Enabled or C1.HasPending or C1.HasMounted or(C1.HasTerminal and not C1.TerminalAcknowledged)then Busy('register integrated detail tree','C1 registry still active');
 CheckRune('read disabled C2 V2 family',ReadIntegratedDetailTreeV2StableRaw(S));
 if S.Enabled or(Length(S.Mounted)<>0)or(S.Actual.ToJson<>ExpectedPairJson)then
  Busy('register integrated detail tree','exact disabled current pair required');
 FIntegratedDetailTreePairJson:=ExpectedPairJson;FIntegratedDetailTreeRegistry:=0;FIntegratedDetailTreeCapture:=Capture;FIntegratedDetailTreeV2Mode:=True;FIntegratedDetailTreeRegistered:=True
end;
procedure TRuneHostController.UnregisterIntegratedDetailTreeV2Transport(Receiver:TComponent);
var S:TRuneDetailTreeV2StableFamily;
begin
 OwnerOnly('unregister integrated C2 V2');
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeV2EventJson<>'')or
  (FIntegratedDetailTreeV2LoadJson<>'')or(FIntegratedDetailTreeV2LeafJson<>'')or(FIntegratedDetailTreeV2IgnoredJson<>'')or(FIntegratedDetailTreeV2AckJson<>'')then
  Busy('unregister C2 V2','exact local custody remains');
 CheckRune('read disabled C2 V2 family',ReadIntegratedDetailTreeV2StableRaw(S));
 if S.Enabled or(Length(S.Mounted)<>0)or(S.Registry<>0)then Busy('unregister C2 V2','actual disabled root required');
 FIntegratedDetailTreeRegistered:=False;FIntegratedDetailTreeV2Mode:=False;FIntegratedDetailTreeCapture:=nil;
 FIntegratedDetailTreePairJson:='';FIntegratedDetailTreeRegistry:=0
end;
function TRuneHostController.ReadIntegratedDetailTreeV2FamilyRaw(out State:TRuneDetailTreeV2FamilyState):Integer;
var D:TRuneBindingJson;Scope:TRuneIntegratedScope;Reply:string;
begin
 State:=Default(TRuneDetailTreeV2FamilyState);D:=TRuneBindingJson.Create(IntegratedDetailScopeJson);
 try Scope:=ReadRuneIntegratedRootScopeValue(D.Root)finally D.Free end;
 Result:=ReadIntegratedHeaderRaw(RuneDetailTreeV2StateJson(Scope),Reply);if Result<>RUNE_OK then Exit;
 State:=ReadRuneDetailTreeV2FamilyState(Reply);
 if not State.Scope.Matches(Scope)or((FIntegratedDetailTreePairJson<>'')and(State.Actual.ToJson<>FIntegratedDetailTreePairJson))then
  raise ERuneProtocolError.Create('C2 V2 family scope/pair changed');
 if FIntegratedDetailTreeRegistered and FIntegratedDetailTreeV2Mode and State.Enabled then begin
  if(FIntegratedDetailTreeRegistry<>0)and(FIntegratedDetailTreeRegistry<>State.Registry)then raise ERuneProtocolError.Create('C2 V2 registry changed');
  FIntegratedDetailTreeRegistry:=State.Registry
 end
end;
function TRuneHostController.IntegratedDetailTreeV2LocalLoad(const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin
 Result:=(FIntegratedDetailTreeV2LoadJson<>'')and(FIntegratedDetailTreeV2LeafJson='')and Token.Valid and
 (Token.Root.ToJson=IntegratedDetailScopeJson)and(Token.Registry=FIntegratedDetailTreeRegistry)and
 ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2LoadJson).Matches(Token)
end;
function TRuneHostController.BeginIntegratedDetailTreeV2LoadCapture(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken):Boolean;
begin
 OwnerOnly('reserve exact C2 V2 load callback');Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or not RuneHostCallbackActive or(FIntegratedDetailTreeV2EventKind<>'table_detail_tree_v2_load')or
  (FIntegratedDetailTreeV2EventJson='')or(FIntegratedDetailTreeV2LoadJson<>'')or(FIntegratedDetailTreeV2LeafJson<>'')or
  (FIntegratedDetailTreeV2IgnoredJson<>'')or(FIntegratedDetailTreeV2AckJson<>'')or(FIntegratedDetailTreeRegistry=0)then Exit;
 if not Token.Valid or(Token.Root.ToJson<>IntegratedDetailScopeJson)or(Token.Registry<>FIntegratedDetailTreeRegistry)or
  not ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2EventJson).Matches(Token)then Exit;
 FIntegratedDetailTreeV2LoadJson:=FIntegratedDetailTreeV2EventJson;FIntegratedDetailTreeV2Negative:=False;Result:=True
end;
function TRuneHostController.PeekIntegratedDetailTreeV2IgnoredLoad(Receiver:TComponent;out Token:TRuneIntegratedDetailTreeToken):Boolean;
begin
 OwnerOnly('peek exact C2 V2 ignored load');Token:=Default(TRuneIntegratedDetailTreeToken);
 Result:=IntegratedDetailTreeV2TransportCurrent(Receiver)and not RuneHostCallbackActive and(FIntegratedDetailTreeV2LoadJson='')and(FIntegratedDetailTreeV2LeafJson='')and
  (FIntegratedDetailTreeV2AckJson='')and(FIntegratedDetailTreeV2IgnoredKind='table_detail_tree_v2_load')and(FIntegratedDetailTreeV2IgnoredJson<>'');
 if Result then Token:=ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2IgnoredJson)
end;
function TRuneHostController.BeginIntegratedDetailTreeV2IgnoredLoad(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken):Boolean;
var E:TRuneIntegratedDetailTreeToken;
begin
 Result:=False;if not PeekIntegratedDetailTreeV2IgnoredLoad(Receiver,E)or not E.Matches(Token)or
  (Token.Root.ToJson<>IntegratedDetailScopeJson)or(Token.Registry<>FIntegratedDetailTreeRegistry)then Exit;
 FIntegratedDetailTreeV2LoadJson:=FIntegratedDetailTreeV2IgnoredJson;FIntegratedDetailTreeV2Negative:=True;Result:=True
end;
function TRuneHostController.IntegratedDetailTreeV2FamilyState(Receiver:TComponent;out State:TRuneDetailTreeV2FamilyState):Boolean;
begin
 OwnerOnly('C2 V2 family state');State:=Default(TRuneDetailTreeV2FamilyState);Result:=IntegratedDetailTreeV2TransportCurrent(Receiver)and not RuneHostCallbackActive and
 (ReadIntegratedDetailTreeV2FamilyRaw(State)=RUNE_OK)
end;
function TRuneHostController.IntegratedDetailTreeV2ReadChild(Receiver:TComponent;const Token:TRuneIntegratedDetailTreeToken;out Child:TRuneDetailTreeV2MountedChild):Boolean;
var R:TRuneDetailTreeV2ReadRequest;Reply:string;
begin
 OwnerOnly('C2 V2 load child');Child:=Default(TRuneDetailTreeV2MountedChild);Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or not IntegratedDetailTreeV2LocalLoad(Token)then Exit;
 R:=Default(TRuneDetailTreeV2ReadRequest);R.Kind:=rdv2roChild;R.Token:=Token;if ReadIntegratedHeaderRaw(R.ToJson,Reply)<>RUNE_OK then Exit;
 Child:=ReadRuneDetailTreeV2MountedChild(Reply);Result:=Child.Mount.Token.Matches(Token)
end;
function TRuneHostController.IntegratedDetailTreeV2ReadStatus(Receiver:TComponent;const Request:TRuneDetailTreeV2ReadRequest):Integer;
var R:TRuneDetailTreeV2ReadRequest;S:TRuneDetailTreeV2FamilyState;C:TRuneDetailTreeV2MountedChild;Allowed,Local,NoLocal:Boolean;I,J:Integer;
begin
 OwnerOnly('C2 V2 family status');Result:=RUNE_BUSY;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeV2AckJson<>'')or(FIntegratedDetailTreeV2LeafJson<>'')then Exit;
 R:=ReadRuneDetailTreeV2ReadRequest(Request.ToJson);if R.ReadOnly or not (R.RootScope.ToJson=IntegratedDetailScopeJson)then Exit(RUNE_BAD_ARGUMENT);
 // No new root writer: rebind requires a separately admitted actual paired original publisher. Held here.
 if R.Kind=rdv2roRebind then Exit(RUNE_BUSY);
 if not IntegratedDetailTreeV2FamilyState(Receiver,S)then Exit;
 NoLocal:=(FIntegratedDetailTreeV2LoadJson='')and(FIntegratedDetailTreeV2IgnoredJson='');
 Local:=(S.Debt.Kind=rdv2fuRead)and IntegratedDetailTreeV2LocalLoad(S.Debt.Read.Token);
 Allowed:=False;
 case R.Kind of
 rdv2roEnable:Allowed:=NoLocal and not S.Enabled and S.Idle and(Length(S.Mounted)=0)and(S.Actual.ToJson=FIntegratedDetailTreePairJson)and R.Expected.Matches(S.Actual);
 rdv2roDisable:Allowed:=NoLocal and S.Enabled and S.Idle and(Length(S.Mounted)=0)and(R.Registry=S.Registry);
 rdv2roBegin:Allowed:=Local and not FIntegratedDetailTreeV2Negative and R.Token.Matches(S.Debt.Read.Token)and(S.Debt.Read.Phase=ridtrpDelivered)and not S.Debt.Read.Cancel;
 rdv2roReturned:Allowed:=Local and R.Token.Matches(S.Debt.Read.Token)and(S.Debt.Read.Phase=ridtrpBorrowed);
 rdv2roResolve:Allowed:=Local and not FIntegratedDetailTreeV2Negative and R.Token.Matches(S.Debt.Read.Token)and(S.Debt.Read.Phase=ridtrpReturned)and not S.Debt.Read.Cancel;
 rdv2roReject:Allowed:=Local and R.Token.Matches(S.Debt.Read.Token)and(S.Debt.Read.Phase=ridtrpReturned)and not S.Debt.Read.Cancel;
 rdv2roCancel:Allowed:=Local and R.Token.Matches(S.Debt.Read.Token)and(S.Debt.Read.Phase in[ridtrpIssued,ridtrpDelivered,ridtrpBorrowed,ridtrpReturned])and not S.Debt.Read.Cancel;
 rdv2roAdopt,rdv2roDiscard:begin
  Allowed:=Local and(S.Debt.Read.Phase=ridtrpStaged)and S.Debt.Read.HasPublication and R.Publication.Matches(S.Debt.Read.Publication);
  if Allowed and(R.Kind=rdv2roAdopt)then Allowed:=not FIntegratedDetailTreeV2Negative and IntegratedDetailTreeV2ReadChild(Receiver,R.Publication.Token,C)and
   (C.Role=rdv2crLoadStaged)and C.Mount.Matches(R.Publication)and C.Pair.Matches(R.Publication.Pair)and C.Payload.Witness.Matches(R.Witness)
 end;
 rdv2roCollapse:begin
  Allowed:=NoLocal and S.Enabled and S.Idle;I:=S.MountIndex(R.Branch);
  Allowed:=Allowed and(I>=0)and S.Mounted[I].Stable and S.Mounted[I].Publication.Matches(R.Publication)and S.Mounted[I].Actual.Matches(R.Expected);
  if Allowed then for J:=0 to High(S.Mounted)do if S.Mounted[J].Publication.Scope.Under(R.Branch)then Allowed:=False
 end;
 rdv2roAck:begin
  Allowed:=S.Terminal.Matches(R.Terminal)and(R.Terminal.Kind=rdv2fuRead);
  if Allowed then begin
   if R.Terminal.Read.Kind=ridttkCollapsed then Allowed:=FIntegratedDetailTreeV2LoadJson=''
   else Allowed:=IntegratedDetailTreeV2LocalLoad(R.Terminal.Read.Token);
   if Allowed and(R.Terminal.Read.Kind=ridttkMounted)then begin
    I:=S.MountIndex(R.Terminal.Read.Publication.Scope);
    Allowed:=not FIntegratedDetailTreeV2Negative and(I>=0)and S.Mounted[I].Stable and
     S.Mounted[I].Publication.Matches(R.Terminal.Read.Publication)and S.Mounted[I].Actual.Matches(R.Terminal.Read.Actual)and S.Mounted[I].Witness.Matches(R.Witness)
   end
  end
 end;
 end;
 if not Allowed then Exit;
 if R.Kind=rdv2roAck then FIntegratedDetailTreeV2AckJson:=R.ToJson;
 Result:=HeaderStatusRaw(R.ToJson)
end;
function TRuneHostController.EndIntegratedDetailTreeV2ReadTerminal(Receiver:TComponent;const Terminal:TRuneDetailTreeV2FamilyTerminal;CapturedLoad:Boolean):Boolean;
var R:TRuneDetailTreeV2ReadRequest;S:TRuneDetailTreeV2FamilyState;T:TRuneIntegratedDetailTreeToken;
begin
 OwnerOnly('finish exact C2 V2 read terminal locally');Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeV2AckJson='')or
  (FIntegratedDetailTreeV2LeafJson<>'')then Exit;
 R:=ReadRuneDetailTreeV2ReadRequest(FIntegratedDetailTreeV2AckJson);
 if(R.Kind<>rdv2roAck)or not R.Terminal.Matches(Terminal)or not IntegratedDetailTreeV2FamilyState(Receiver,S)or not S.Acknowledged(Terminal)then Exit;
 T:=Terminal.Read.Token;
 if CapturedLoad then begin
  if(Terminal.Read.Kind=ridttkCollapsed)or not IntegratedDetailTreeV2LocalLoad(T)then Exit;
  if FIntegratedDetailTreeV2Negative then begin
   if(FIntegratedDetailTreeV2IgnoredKind<>'table_detail_tree_v2_load')or(FIntegratedDetailTreeV2IgnoredJson='')or
    not ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2IgnoredJson).Matches(T)then Exit;
   FIntegratedDetailTreeV2IgnoredJson:='';FIntegratedDetailTreeV2IgnoredKind:=''
  end;
  FIntegratedDetailTreeV2LoadJson:='';FIntegratedDetailTreeV2Negative:=False
 end else if(Terminal.Read.Kind<>ridttkCollapsed)or(FIntegratedDetailTreeV2LoadJson<>'')then Exit;
 FIntegratedDetailTreeV2AckJson:='';Result:=True
end;

function TRuneHostController.IntegratedDetailTreeV2TransportCurrent(Receiver:TComponent):Boolean;
begin Result:=IntegratedDetailTreeTransportModeCurrent(Receiver,True)end;
function TRuneHostController.ReadIntegratedDetailTreeV2StableRaw(out State:TRuneDetailTreeV2StableFamily):Integer;
var D:TRuneBindingJson;Scope:TRuneIntegratedScope;Reply:string;
begin
 State:=Default(TRuneDetailTreeV2StableFamily);D:=TRuneBindingJson.Create(IntegratedDetailScopeJson);
 try Scope:=ReadRuneIntegratedRootScopeValue(D.Root)finally D.Free end;
 Result:=ReadIntegratedHeaderRaw(RuneDetailTreeV2StateJson(Scope),Reply);if Result<>RUNE_OK then Exit;
 State:=ReadRuneDetailTreeV2StableFamily(Reply);
 if not State.Scope.Matches(Scope)or((FIntegratedDetailTreePairJson<>'')and(State.Actual.ToJson<>FIntegratedDetailTreePairJson))then
  raise ERuneProtocolError.Create('C2 V2 family scope/pair changed');
 if FIntegratedDetailTreeRegistered and FIntegratedDetailTreeV2Mode and State.Enabled then begin
  if (FIntegratedDetailTreeRegistry<>0)and(FIntegratedDetailTreeRegistry<>State.Registry)then raise ERuneProtocolError.Create('C2 V2 registry changed');
  FIntegratedDetailTreeRegistry:=State.Registry
 end
end;
procedure TRuneHostController.RouteIntegratedDetailTreeV2(const Event:TRuneHostEvent);
var R,Old:TRuneDetailTreeV2Receipt;T,OldT:TRuneIntegratedDetailTreeToken;Foreign:Boolean;
begin
 if not IntegratedDetailTreeV2TransportCurrent(FIntegratedHeaderReceiver)or(Event.ControlId<>FIntegratedHeaderNode)or not RuneHostCallbackActive then begin
  FIntegratedDetailTreeUnknown:=True;raise ERuneProtocolError.Create('Lost or foreign C2 V2 receiver')end;
 if FIntegratedDetailTreeV2EventJson<>''then begin FIntegratedDetailTreeUnknown:=True;raise ERuneProtocolError.Create('Reentrant C2 V2 receiver')end;
 try
  if Event.Kind='table_detail_tree_leaf_offer'then begin
   R:=ReadRuneDetailTreeV2LeafEvent(Event.Payload);Foreign:=(R.Root.ToJson<>IntegratedDetailScopeJson)or(R.Registry<>FIntegratedDetailTreeRegistry)
  end else begin
   T:=ReadRuneDetailTreeV2LoadEvent(Event.Payload);Foreign:=(T.Root.ToJson<>IntegratedDetailScopeJson)or(T.Registry<>FIntegratedDetailTreeRegistry)
  end;
  if Foreign or((Event.Kind='table_detail_tree_leaf_offer')and(FIntegratedDetailTreeV2LoadJson<>''))or
   ((Event.Kind='table_detail_tree_v2_load')and(FIntegratedDetailTreeV2LeafJson<>''))then raise ERuneProtocolError.Create('Foreign or competing C2 V2 event identity');
 except FIntegratedDetailTreeUnknown:=True;raise end;
 FIntegratedDetailTreeV2EventJson:=Event.Payload;FIntegratedDetailTreeV2EventKind:=Event.Kind;
 try
  try FIntegratedDetailTreeCapture(Self,Event)
  finally
   if Event.Kind='table_detail_tree_leaf_offer'then begin
    if FIntegratedDetailTreeV2LeafJson<>''then begin
     Old:=ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2LeafJson);
     if not Old.Matches(R)then FIntegratedDetailTreeUnknown:=True
    end else if FIntegratedDetailTreeV2IgnoredJson=''then begin
     FIntegratedDetailTreeV2IgnoredJson:=Event.Payload;FIntegratedDetailTreeV2IgnoredKind:=Event.Kind
    end else if(FIntegratedDetailTreeV2IgnoredKind<>Event.Kind)or not ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2IgnoredJson).Matches(R)then FIntegratedDetailTreeUnknown:=True
   end else begin
    if FIntegratedDetailTreeV2LoadJson<>''then begin
     OldT:=ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2LoadJson);if not OldT.Matches(T)then FIntegratedDetailTreeUnknown:=True
    end else if FIntegratedDetailTreeV2IgnoredJson=''then begin FIntegratedDetailTreeV2IgnoredJson:=Event.Payload;FIntegratedDetailTreeV2IgnoredKind:=Event.Kind end
    else if(FIntegratedDetailTreeV2IgnoredKind<>Event.Kind)or not ReadRuneDetailTreeV2LoadEvent(FIntegratedDetailTreeV2IgnoredJson).Matches(T)then FIntegratedDetailTreeUnknown:=True
   end
  end
 finally FIntegratedDetailTreeV2EventJson:='';FIntegratedDetailTreeV2EventKind:=''end
end;
function TRuneHostController.IntegratedDetailTreeV2LocalLeaf(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 Result:=(FIntegratedDetailTreeV2LeafJson<>'')and(FIntegratedDetailTreeV2LoadJson='')and Receipt.Valid and (Receipt.Root.ToJson=IntegratedDetailScopeJson)and
 (Receipt.Registry=FIntegratedDetailTreeRegistry)and ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2LeafJson).Matches(Receipt)
end;
function TRuneHostController.BeginIntegratedDetailTreeV2LeafCapture(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 OwnerOnly('reserve exact C2 V2 leaf callback');Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or not RuneHostCallbackActive or(FIntegratedDetailTreeV2EventKind<>'table_detail_tree_leaf_offer')or
  (FIntegratedDetailTreeV2EventJson='')or(FIntegratedDetailTreeV2LoadJson<>'')or(FIntegratedDetailTreeV2LeafJson<>'')or(FIntegratedDetailTreeV2IgnoredJson<>'')or
  (FIntegratedDetailTreeV2AckJson<>'')or(FIntegratedDetailTreeRegistry=0)then Exit;
 if not Receipt.Valid or(Receipt.Root.ToJson<>IntegratedDetailScopeJson)or(Receipt.Registry<>FIntegratedDetailTreeRegistry)or
  not ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2EventJson).Matches(Receipt)then Exit;
 FIntegratedDetailTreeV2LeafJson:=FIntegratedDetailTreeV2EventJson;FIntegratedDetailTreeV2Negative:=False;Result:=True
end;
function TRuneHostController.PeekIntegratedDetailTreeV2IgnoredLeaf(Receiver:TComponent;out Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 OwnerOnly('peek exact C2 V2 ignored leaf');Receipt:=Default(TRuneDetailTreeV2Receipt);
 Result:=IntegratedDetailTreeV2TransportCurrent(Receiver)and not RuneHostCallbackActive and(FIntegratedDetailTreeV2LoadJson='')and(FIntegratedDetailTreeV2LeafJson='')and
  (FIntegratedDetailTreeV2AckJson='')and(FIntegratedDetailTreeV2IgnoredKind='table_detail_tree_leaf_offer')and(FIntegratedDetailTreeV2IgnoredJson<>'');
 if Result then Receipt:=ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2IgnoredJson)
end;
function TRuneHostController.BeginIntegratedDetailTreeV2IgnoredLeaf(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt):Boolean;
var E:TRuneDetailTreeV2Receipt;
begin
 Result:=False;if not PeekIntegratedDetailTreeV2IgnoredLeaf(Receiver,E)or not E.Matches(Receipt)or
  (Receipt.Root.ToJson<>IntegratedDetailScopeJson)or(Receipt.Registry<>FIntegratedDetailTreeRegistry)then Exit;
 FIntegratedDetailTreeV2LeafJson:=FIntegratedDetailTreeV2IgnoredJson;FIntegratedDetailTreeV2Negative:=True;Result:=True
end;
function TRuneHostController.ReadIntegratedDetailTreeV2LeafStateRaw(const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Integer;
var R:TRuneDetailTreeV2LeafRequest;Reply:string;
begin
 State:=Default(TRuneDetailTreeV2LeafState);R:=Default(TRuneDetailTreeV2LeafRequest);R.Kind:=rdv2loState;R.Receipt:=Receipt;
 Result:=ReadIntegratedHeaderRaw(R.ToJson,Reply);if Result<>RUNE_OK then Exit;
 State:=ReadRuneDetailTreeV2LeafState(Reply);if not State.Receipt.Matches(Receipt)then raise ERuneProtocolError.Create('C2 V2 leaf state mismatch')
end;
function TRuneHostController.IntegratedDetailTreeV2LeafState(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt;out State:TRuneDetailTreeV2LeafState):Boolean;
begin
 OwnerOnly('C2 V2 leaf state');State:=Default(TRuneDetailTreeV2LeafState);Result:=IntegratedDetailTreeV2TransportCurrent(Receiver)and not RuneHostCallbackActive and
 IntegratedDetailTreeV2LocalLeaf(Receipt)and(ReadIntegratedDetailTreeV2LeafStateRaw(Receipt,State)=RUNE_OK)
end;
function TRuneHostController.IntegratedDetailTreeV2LeafChild(Receiver:TComponent;const Receipt:TRuneDetailTreeV2Receipt;out Child:TRuneDetailTreeV2LeafChild):Boolean;
var R:TRuneDetailTreeV2LeafRequest;Reply:string;
begin
 OwnerOnly('C2 V2 leaf child');Child:=Default(TRuneDetailTreeV2LeafChild);Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or not IntegratedDetailTreeV2LocalLeaf(Receipt)then Exit;
 R:=Default(TRuneDetailTreeV2LeafRequest);R.Kind:=rdv2loChild;R.Receipt:=Receipt;if ReadIntegratedHeaderRaw(R.ToJson,Reply)<>RUNE_OK then Exit;
 Child:=ReadRuneDetailTreeV2LeafChild(Reply);Result:=Child.Receipt.Matches(Receipt)
end;
function TRuneHostController.IntegratedDetailTreeV2LeafStatus(Receiver:TComponent;const Request:TRuneDetailTreeV2LeafRequest):Integer;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;Allowed:Boolean;
begin
 OwnerOnly('C2 V2 leaf status');Result:=RUNE_BUSY;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeV2AckJson<>'')or
  not IntegratedDetailTreeV2LocalLeaf(Request.Receipt)then Exit;
 // Reparse the exact version-specific, closed field-mask packet. No V1 or generic raw bypass.
 R:=ReadRuneDetailTreeV2LeafRequest(Request.ToJson);if R.ReadOnly then Exit(RUNE_BAD_ARGUMENT);
 if not IntegratedDetailTreeV2LeafState(Receiver,R.Receipt,S)then Exit;
 Allowed:=False;
 case R.Kind of
 rdv2loDecline:Allowed:=S.DebtMatches(R.Receipt,rdv2pDelivered,False,rdv2eUnknown,False,R.Witness,0);
 rdv2loBegin:Allowed:=not FIntegratedDetailTreeV2Negative and S.DebtMatches(R.Receipt,rdv2pDelivered,False,rdv2eUnknown,False,R.Witness,0);
 rdv2loEffect:Allowed:=not FIntegratedDetailTreeV2Negative and(S.Phase=rdv2pBorrowed)and not S.HasEffect and not S.Returned and(S.BorrowId=R.BorrowId);
 rdv2loReturned:Allowed:=not FIntegratedDetailTreeV2Negative and(S.Phase=rdv2pBorrowed)and S.HasEffect and not S.Returned and
  (S.Effect<>rdv2eUnknown)and(S.BorrowId=R.BorrowId)and
  (((S.Effect=rdv2eCommitted)and R.Witness.Advances(S.Witness))or((S.Effect<>rdv2eCommitted)and R.Witness.Matches(S.Witness)));
 rdv2loResolve:Allowed:=not FIntegratedDetailTreeV2Negative and S.DebtMatches(R.Receipt,rdv2pReturned,True,R.Effect,True,R.Witness,R.BorrowId);
 rdv2loAdopt:Allowed:=not FIntegratedDetailTreeV2Negative and S.DebtMatches(R.Receipt,rdv2pStaged,True,rdv2eCommitted,True,R.Witness,R.BorrowId);
 rdv2loAck:Allowed:=S.TerminalMatches(R.Terminal,False,R.Witness,R.BorrowId)and(not FIntegratedDetailTreeV2Negative or(R.Terminal.Outcome=rdv2oCancelled))
 end;
 if not Allowed then Exit;
 if R.Kind=rdv2loAck then FIntegratedDetailTreeV2AckJson:=R.ToJson;
 Result:=HeaderStatusRaw(R.ToJson)
end;
function TRuneHostController.IntegratedDetailTreeV2StableMount(Receiver:TComponent;const Publication:TRuneIntegratedDetailTreePublication;
 const Pair:TRuneIntegratedPairStamp;const Expected:TRuneDetailTreeV2Snapshot):Boolean;
var S:TRuneDetailTreeV2StableFamily;C:TRuneDetailTreeV2MountedChild;Reply:string;
begin
 OwnerOnly('C2 V2 stable mount observation');Result:=False;if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or
  (Publication.Scope.Root.ToJson<>IntegratedDetailScopeJson)or(ReadIntegratedDetailTreeV2StableRaw(S)<>RUNE_OK)or
  not S.MatchesMount(Publication,Pair,Expected.Witness)then Exit;
 if ReadIntegratedHeaderRaw(RuneDetailTreeV2ChildCurrentJson(Publication,Pair),Reply)<>RUNE_OK then Exit;
 C:=ReadRuneDetailTreeV2MountedChild(Reply);Result:=C.Matches(Publication,Pair,Expected)
end;
function TRuneHostController.IntegratedDetailTreeV2CollapsedMount(Receiver:TComponent;const Publication:TRuneIntegratedDetailTreePublication;
 const Pair:TRuneIntegratedPairStamp):Boolean;
var S:TRuneDetailTreeV2StableFamily;I:Integer;
begin
 OwnerOnly('C2 V2 collapsed mount observation');Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(ReadIntegratedDetailTreeV2StableRaw(S)<>RUNE_OK)or
  not S.HasLastAck or S.LastLeaf or(S.LastAckRead.Kind<>ridttkCollapsed)or not S.LastAckRead.Publication.Matches(Publication)or
  not S.LastAckRead.Actual.Matches(Pair)then Exit;
 for I:=0 to High(S.Mounted)do if S.Mounted[I].Publication.Scope.Path.Matches(Publication.Scope.Path)then Exit;
 Result:=True
end;
function TRuneHostController.EndIntegratedDetailTreeV2LeafTerminal(Receiver:TComponent;const Terminal:TRuneDetailTreeV2Terminal):Boolean;
var R:TRuneDetailTreeV2LeafRequest;S:TRuneDetailTreeV2LeafState;
begin
 OwnerOnly('finish exact C2 V2 leaf terminal locally');Result:=False;
 if not IntegratedDetailTreeV2TransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeV2AckJson='')or
 not IntegratedDetailTreeV2LocalLeaf(Terminal.Receipt)then Exit;
 R:=ReadRuneDetailTreeV2LeafRequest(FIntegratedDetailTreeV2AckJson);
 if(R.Kind<>rdv2loAck)or not R.Terminal.Matches(Terminal)or not IntegratedDetailTreeV2LeafState(Receiver,Terminal.Receipt,S)or
  not S.TerminalMatches(Terminal,True,R.Witness,R.BorrowId)then Exit;
 if FIntegratedDetailTreeV2Negative then begin
  if(FIntegratedDetailTreeV2IgnoredKind<>'table_detail_tree_leaf_offer')or(FIntegratedDetailTreeV2IgnoredJson='')or
   not ReadRuneDetailTreeV2LeafEvent(FIntegratedDetailTreeV2IgnoredJson).Matches(Terminal.Receipt)then Exit;
  FIntegratedDetailTreeV2IgnoredJson:='';FIntegratedDetailTreeV2IgnoredKind:=''
 end;
 FIntegratedDetailTreeV2Negative:=False;FIntegratedDetailTreeV2LeafJson:='';FIntegratedDetailTreeV2AckJson:='';Result:=True
end;

function TRuneHostController.IntegratedDetailTreeTransportCurrent(Receiver:TComponent):Boolean;
begin Result:=IntegratedDetailTreeTransportModeCurrent(Receiver,False)end;
function TRuneHostController.IntegratedDetailTreeTransportModeCurrent(Receiver:TComponent;V2:Boolean):Boolean;
begin
 OwnerOnly('integrated detail tree transport');Result:=FIntegratedDetailTreeRegistered and(FIntegratedDetailTreeV2Mode=V2)and not FIntegratedDetailTreeUnknown and
  not FIntegratedPagedOwnerAck.Armed and not FIntegratedPagedOwnerUnboundUnknown and not FIntegratedPagedOwnerAckInFlight and not FIntegratedPagedOwnerDispatchUnknown and
  IntegratedHeaderTransportCurrent(Receiver)and FIntegratedHeaderNativeBound and Assigned(FIntegratedDetailTreeCapture)and
  (TMethod(FIntegratedDetailTreeCapture).Data=Pointer(Receiver))
end;
function RuneIntegratedDetailTreeLocalCustody(Registered,Unknown,TransportCurrent,HasEvent,HasToken,HasAck,HasIgnored:Boolean):Boolean;
begin Result:=Unknown or HasEvent or HasToken or HasAck or HasIgnored or(Registered and not TransportCurrent)end;
function TRuneHostController.IntegratedDetailTreeLocalDebt(Receiver:TComponent):Boolean;
begin
 OwnerOnly('observe integrated detail tree local custody');
 Result:=RuneIntegratedDetailTreeLocalCustody(FIntegratedDetailTreeRegistered,FIntegratedDetailTreeUnknown,IntegratedDetailTreeTransportModeCurrent(Receiver,FIntegratedDetailTreeV2Mode),
  (FIntegratedDetailTreeEventJson<>'')or(FIntegratedDetailTreeV2EventJson<>''),(FIntegratedDetailTreeTokenJson<>'')or(FIntegratedDetailTreeV2LoadJson<>'')or(FIntegratedDetailTreeV2LeafJson<>''),
  (FIntegratedDetailTreeAckJson<>'')or(FIntegratedDetailTreeV2AckJson<>''),(Length(FIntegratedDetailTreeIgnored)<>0)or(FIntegratedDetailTreeV2IgnoredJson<>''))
end;
function TRuneHostController.ReadIntegratedDetailTreeStateRaw(out Reply:string):Integer;
var Req:TRuneIntegratedDetailTreeRequest;D:TRuneBindingJson;S:TRuneIntegratedDetailTreeState;
begin
 Req:=Default(TRuneIntegratedDetailTreeRequest);Req.Kind:=ridtrokState;D:=TRuneBindingJson.Create(IntegratedDetailScopeJson);
 try Req.Scope:=ReadRuneIntegratedRootScopeValue(D.Root)finally D.Free end;
 Result:=ReadIntegratedHeaderRaw(Req.ToJson,Reply);if Result<>RUNE_OK then Exit;
 S:=ReadRuneIntegratedDetailTreeState(Reply);
 if(S.Scope.ToJson<>IntegratedDetailScopeJson)or((FIntegratedDetailTreePairJson<>'')and(S.Actual.ToJson<>FIntegratedDetailTreePairJson))then
  raise ERuneProtocolError.Create('Integrated detail tree root/pair changed');
 if FIntegratedDetailTreeRegistered then begin
  if S.Enabled then begin if(FIntegratedDetailTreeRegistry<>0)and(FIntegratedDetailTreeRegistry<>S.Registry)then
   raise ERuneProtocolError.Create('Integrated detail tree registry changed');FIntegratedDetailTreeRegistry:=S.Registry end
 end
end;
procedure TRuneHostController.RegisterIntegratedDetailTreeTransport(Receiver:TComponent;const ExpectedPairJson:string;Capture:TRuneHostEventHandler);
var Reply:string;S:TRuneIntegratedDetailTreeState;C1:TRuneIntegratedDetailRegistryRead;
begin
 OwnerOnly('register integrated detail tree');
 if not IntegratedHeaderTransportCurrent(Receiver)or not Assigned(Capture)or(TMethod(Capture).Data<>Pointer(Receiver))or
  FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown or FIntegratedDetailRegistered or IntegratedDetailDebt or
  FIntegratedPagedOwnerAck.Armed or FIntegratedPagedOwnerUnboundUnknown or FIntegratedPagedOwnerAckInFlight or FIntegratedPagedOwnerDispatchUnknown or
  FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt or
  not FIntegratedHeaderNativeBound or not FIntegratedHeaderPairObserved or(ExpectedPairJson='')or
  (FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld or(Length(FIntegratedHeaderIgnored)<>0)or
  (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or
  RuneHostCallbackActive or FTransition or FRunning or((FManagedMenus<>nil)and FManagedMenus.Active)or
  ((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then Busy('register integrated detail tree','exact exclusive idle root required');
 CheckRune('read disabled C1 registry',ReadIntegratedDetailState(Reply));C1:=ReadRuneIntegratedDetailRegistry(Reply);
 if C1.Enabled or C1.HasPending or C1.HasMounted or(C1.HasTerminal and not C1.TerminalAcknowledged)then Busy('register integrated detail tree','C1 registry still active');
 CheckRune('read disabled C2 family',ReadIntegratedDetailTreeStateRaw(Reply));S:=ReadRuneIntegratedDetailTreeState(Reply);
 if S.Enabled or S.HasPending or S.HasTerminal or(Length(S.Mounted)<>0)or(S.Actual.ToJson<>ExpectedPairJson)then
  Busy('register integrated detail tree','exact disabled current pair required');
 FIntegratedDetailTreePairJson:=ExpectedPairJson;FIntegratedDetailTreeRegistry:=0;FIntegratedDetailTreeCapture:=Capture;FIntegratedDetailTreeRegistered:=True
end;
procedure TRuneHostController.UnregisterIntegratedDetailTreeTransport(Receiver:TComponent);
var Reply:string;S:TRuneIntegratedDetailTreeState;
begin
 OwnerOnly('unregister integrated detail tree');
 if not IntegratedDetailTreeTransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeEventJson<>'')or
  (FIntegratedDetailTreeTokenJson<>'')or(Length(FIntegratedDetailTreeIgnored)<>0)or(FIntegratedDetailTreeAckJson<>'')then
  Busy('unregister integrated detail tree','exact native/local C2 debt remains');
 CheckRune('read disabled C2 family',ReadIntegratedDetailTreeStateRaw(Reply));S:=ReadRuneIntegratedDetailTreeState(Reply);
 if S.Enabled or S.HasPending or S.HasTerminal or(Length(S.Mounted)<>0)or(S.Registry<>0)then Busy('unregister integrated detail tree','actual disabled root required');
 FIntegratedDetailTreeRegistered:=False;FIntegratedDetailTreeCapture:=nil;FIntegratedDetailTreePairJson:='';FIntegratedDetailTreeRegistry:=0
end;
procedure TRuneHostController.RememberIgnoredDetailTree(const TokenJson:string);
var T:TRuneIntegratedDetailTreeToken;I:Integer;
begin
 T:=ReadRuneIntegratedDetailTreeToken(TokenJson);
 if T.Root.ToJson<>IntegratedDetailScopeJson then begin FIntegratedDetailTreeUnknown:=True;raise ERuneProtocolError.Create('Foreign ignored C2 token')end;
 if(FIntegratedDetailTreeTokenJson<>'')and T.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeTokenJson))then Exit;
 for I:=0 to High(FIntegratedDetailTreeIgnored)do if T.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeIgnored[I]))then Exit;
 I:=Length(FIntegratedDetailTreeIgnored);if I>=16 then begin FIntegratedDetailTreeUnknown:=True;raise ERuneProtocolError.Create('C2 ignored token bound')end;
 SetLength(FIntegratedDetailTreeIgnored,I+1);FIntegratedDetailTreeIgnored[I]:=TokenJson
end;
function TRuneHostController.BeginIntegratedDetailTreeCapture(Receiver:TComponent;const TokenJson:string):Boolean;
var T,E:TRuneIntegratedDetailTreeToken;
begin
 OwnerOnly('reserve exact C2 callback');Result:=False;
 if not IntegratedDetailTreeTransportCurrent(Receiver)or not RuneHostCallbackActive or(FIntegratedDetailTreeEventJson='')or
  (FIntegratedDetailTreeTokenJson<>'')or(Length(FIntegratedDetailTreeIgnored)<>0)or(FIntegratedDetailTreeAckJson<>'')or(FIntegratedDetailTreeRegistry=0)then Exit;
 T:=ReadRuneIntegratedDetailTreeToken(TokenJson);E:=ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeEventJson);
 if not T.Matches(E)or(T.Root.ToJson<>IntegratedDetailScopeJson)or(T.Registry<>FIntegratedDetailTreeRegistry)then Exit;
 FIntegratedDetailTreeTokenJson:=FIntegratedDetailTreeEventJson;FIntegratedDetailTreeNegative:=False;Result:=True
end;
procedure TRuneHostController.AbandonIntegratedDetailTreeCapture(Receiver:TComponent;const TokenJson:string);
var T:TRuneIntegratedDetailTreeToken;Raw:string;
begin
 OwnerOnly('retain unhanded C2 callback');if not IntegratedDetailTreeTransportCurrent(Receiver)or not RuneHostCallbackActive or
  (FIntegratedDetailTreeEventJson='')or(FIntegratedDetailTreeTokenJson='')then Exit;
 T:=ReadRuneIntegratedDetailTreeToken(TokenJson);
 if not T.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeEventJson))or not T.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeTokenJson))then Exit;
 // No posted status can have run in the current native callback. Retain
 // the same actual event as ignored before clearing its local handoff.
 Raw:=FIntegratedDetailTreeTokenJson;FIntegratedDetailTreeTokenJson:='';FIntegratedDetailTreeNegative:=False;
 try RememberIgnoredDetailTree(Raw)except FIntegratedDetailTreeTokenJson:=Raw;FIntegratedDetailTreeUnknown:=True;raise end
end;
function TRuneHostController.PeekIntegratedDetailTreeIgnored(Receiver:TComponent;out TokenJson:string):Boolean;
begin OwnerOnly('peek exact C2 ignored callback');TokenJson:='';Result:=IntegratedDetailTreeTransportCurrent(Receiver)and not RuneHostCallbackActive and
 (FIntegratedDetailTreeTokenJson='')and(FIntegratedDetailTreeAckJson='')and(Length(FIntegratedDetailTreeIgnored)<>0);
 if Result then TokenJson:=FIntegratedDetailTreeIgnored[0]
end;
function TRuneHostController.BeginIntegratedDetailTreeIgnored(Receiver:TComponent;const TokenJson:string):Boolean;
var Raw:string;T,E:TRuneIntegratedDetailTreeToken;
begin
 Result:=False;if not PeekIntegratedDetailTreeIgnored(Receiver,Raw)then Exit;
 T:=ReadRuneIntegratedDetailTreeToken(TokenJson);E:=ReadRuneIntegratedDetailTreeToken(Raw);
 if not T.Matches(E)or(T.Root.ToJson<>IntegratedDetailScopeJson)or(T.Registry<>FIntegratedDetailTreeRegistry)then Exit;
 FIntegratedDetailTreeTokenJson:=Raw;FIntegratedDetailTreeNegative:=True;Result:=True
end;
function TRuneHostController.DetailTreeRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
var R:TRuneIntegratedDetailTreeRequest;S:TRuneIntegratedDetailTreeState;Reply:string;T:TRuneIntegratedDetailTreeToken;I:Integer;LocalToken:Boolean;
begin
 Result:=RUNE_BAD_ARGUMENT;R:=ReadRuneIntegratedDetailTreeRequest(Request);
 if(R.RootScope.ToJson<>IntegratedDetailScopeJson)or(R.ReadOnly<>ReadOnly)then Exit;
 if R.Kind=ridtrokState then Exit(RUNE_OK);
 Result:=ReadIntegratedDetailTreeStateRaw(Reply);if Result<>RUNE_OK then Exit;S:=ReadRuneIntegratedDetailTreeState(Reply);Result:=RUNE_BUSY;
 T:=Default(TRuneIntegratedDetailTreeToken);LocalToken:=FIntegratedDetailTreeTokenJson<>'';if LocalToken then T:=ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeTokenJson);
 if R.Kind=ridtrokEnable then begin
  if S.Enabled or S.HasPending or S.HasTerminal or(Length(S.Mounted)<>0)or LocalToken or(Length(FIntegratedDetailTreeIgnored)<>0)or
   (FIntegratedDetailTreeAckJson<>'')or(R.Expected.ToJson<>FIntegratedDetailTreePairJson)then Exit;
  Exit(RUNE_OK)
 end;
 if R.Kind=ridtrokRebind then Exit(RUNE_BAD_ARGUMENT); // first C2 slice is exclusive until exact disable
 if not S.Enabled or(S.Registry<>FIntegratedDetailTreeRegistry)then Exit;
 case R.Kind of
 ridtrokChild:begin
  if LocalToken and R.Token.Matches(T)then Exit(RUNE_OK);
  for I:=0 to High(S.Mounted)do if R.Token.Matches(S.Mounted[I].Publication.Token)then Exit(RUNE_OK)
 end;
 ridtrokBeginRead:if LocalToken and not FIntegratedDetailTreeNegative and S.HasPending and S.Pending.Token.Matches(T)and R.Token.Matches(T)and
  (S.Pending.Phase=ridtrpDelivered)and not S.Pending.Cancel then Exit(RUNE_OK);
 ridtrokReturned:if LocalToken and not FIntegratedDetailTreeNegative and S.HasPending and S.Pending.Token.Matches(T)and R.Token.Matches(T)and
  (S.Pending.Phase=ridtrpBorrowed)then Exit(RUNE_OK);
 ridtrokResolve,ridtrokReject:if LocalToken and not FIntegratedDetailTreeNegative and S.HasPending and S.Pending.Token.Matches(T)and R.Token.Matches(T)and
  (S.Pending.Phase=ridtrpReturned)and not S.Pending.Cancel then Exit(RUNE_OK);
 ridtrokCancel:if LocalToken and S.HasPending and S.Pending.Token.Matches(T)and R.Token.Matches(T)and
  (S.Pending.Phase in[ridtrpIssued,ridtrpDelivered,ridtrpBorrowed,ridtrpReturned])then Exit(RUNE_OK);
 ridtrokAdopt,ridtrokDiscard:if LocalToken and not FIntegratedDetailTreeNegative and S.HasPending and S.Pending.Token.Matches(T)and
  (S.Pending.Phase=ridtrpStaged)and S.Pending.HasPublication and R.Publication.Matches(S.Pending.Publication)then Exit(RUNE_OK);
 ridtrokCollapse:begin
  if LocalToken or S.HasPending or S.HasTerminal or(FIntegratedDetailTreeAckJson<>'')or(Length(FIntegratedDetailTreeIgnored)<>0)then Exit;
  I:=S.MountIndex(R.Branch);if(I>=0)and S.Mounted[I].Publication.Matches(R.Publication)and S.Mounted[I].Actual.Matches(R.Expected)then Exit(RUNE_OK)
 end;
 ridtrokDisable:if not LocalToken and not S.HasPending and not S.HasTerminal and(Length(S.Mounted)=0)and(R.Registry=S.Registry)and
  (FIntegratedDetailTreeAckJson='')and(Length(FIntegratedDetailTreeIgnored)=0)then Exit(RUNE_OK);
 ridtrokAck:begin
  if not S.HasTerminal or not S.Terminal.Matches(R.Terminal)or(FIntegratedDetailTreeAckJson<>'')then Exit;
  if LocalToken then begin if not R.Terminal.Token.Matches(T)or(R.Terminal.Kind=ridttkCollapsed)then Exit end
  else if R.Terminal.Kind<>ridttkCollapsed then Exit;
  Exit(RUNE_OK)
 end
 end
end;
function TRuneHostController.IntegratedDetailTreeRead(Receiver:TComponent;const Request:string):string;
var R:TRuneIntegratedDetailTreeRequest;C:TRuneIntegratedDetailTreeChild;
begin
 OwnerOnly('read integrated detail tree');if not IntegratedDetailTreeTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated detail tree','exact owner turn required');
 CheckRune('C2 read admission',DetailTreeRequestAdmission(Request,True));R:=ReadRuneIntegratedDetailTreeRequest(Request);
 if R.Kind=ridtrokState then CheckRune('read C2 state',ReadIntegratedDetailTreeStateRaw(Result))
 else begin CheckRune('read C2 child',ReadIntegratedHeaderRaw(Request,Result));C:=ReadRuneIntegratedDetailTreeChild(Result);
  if not C.Publication.Token.Matches(R.Token)then raise ERuneProtocolError.Create('Foreign C2 child readback')end
end;
function TRuneHostController.IntegratedDetailTreeStatus(Receiver:TComponent;const Request:string):Integer;
var R:TRuneIntegratedDetailTreeRequest;
begin
 OwnerOnly('integrated detail tree status');if not IntegratedDetailTreeTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
 Result:=DetailTreeRequestAdmission(Request,False);if Result<>RUNE_OK then Exit;
 R:=ReadRuneIntegratedDetailTreeRequest(Request);if R.Kind=ridtrokAck then FIntegratedDetailTreeAckJson:=R.Terminal.ToJson;
 Result:=HeaderStatusRaw(Request)
end;
function TRuneHostController.EndIntegratedDetailTreeTerminal(Receiver:TComponent;const TerminalJson:string;CapturedLoad:Boolean):Boolean;
var T,L:TRuneIntegratedDetailTreeTerminal;S:TRuneIntegratedDetailTreeState;Reply:string;I:Integer;Token:TRuneIntegratedDetailTreeToken;
begin
 OwnerOnly('end exact integrated detail tree terminal');Result:=False;
 if not IntegratedDetailTreeTransportCurrent(Receiver)or RuneHostCallbackActive or(FIntegratedDetailTreeAckJson='')then Exit;
 T:=ReadRuneIntegratedDetailTreeTerminal(TerminalJson);L:=ReadRuneIntegratedDetailTreeTerminal(FIntegratedDetailTreeAckJson);if not T.Matches(L)then Exit;
 if CapturedLoad then begin
  if(FIntegratedDetailTreeTokenJson='')or(T.Kind=ridttkCollapsed)then Exit;Token:=ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeTokenJson);
  if not T.Token.Matches(Token)then Exit;
  if FIntegratedDetailTreeNegative and((Length(FIntegratedDetailTreeIgnored)=0)or not Token.Matches(ReadRuneIntegratedDetailTreeToken(FIntegratedDetailTreeIgnored[0])))then Exit
 end else if(FIntegratedDetailTreeTokenJson<>'')or(T.Kind<>ridttkCollapsed)then Exit;
 if ReadIntegratedDetailTreeStateRaw(Reply)<>RUNE_OK then Exit;S:=ReadRuneIntegratedDetailTreeState(Reply);if not S.Acknowledged(T)then Exit;
 // Historical exact ACK may coexist with a newer ignored token; release
 // only this captured token and this exact terminal identity.
 if CapturedLoad then begin
  if FIntegratedDetailTreeNegative then begin for I:=0 to High(FIntegratedDetailTreeIgnored)-1 do FIntegratedDetailTreeIgnored[I]:=FIntegratedDetailTreeIgnored[I+1];SetLength(FIntegratedDetailTreeIgnored,Length(FIntegratedDetailTreeIgnored)-1)end;
  FIntegratedDetailTreeTokenJson:='';FIntegratedDetailTreeNegative:=False
 end;
 FIntegratedDetailTreeAckJson:='';Result:=True
end;

function TRuneHostController.IntegratedFacetHeld:Boolean;
begin Result:=FIntegratedFacetUnknown or(FIntegratedFacetTokenJson<>'') end;

function TRuneHostController.IntegratedFacetDebt:Boolean;
begin Result:=IntegratedFacetHeld or(Length(FIntegratedFacetIgnored)<>0) end;

function TRuneHostController.ReadIntegratedFacetState(out Reply:string):Integer;
var State:TRuneIntegratedFacetRegistryRead;
begin
  Result:=ReadIntegratedHeaderRaw('{"op":"facet","facet":{"kind":"state","scope":'+IntegratedDetailScopeJson+'}}',Reply);
  if Result<>RUNE_OK then Exit;
  State:=ReadRuneIntegratedFacetState(Reply);
  if State.Scope.ToJson<>IntegratedDetailScopeJson then
    raise ERuneProtocolError.Create('Integrated facet native root scope changed')
end;


function TRuneHostController.FacetTerminalRetireAllowed(const Request:string):Boolean;
var Reply:string;State:TRuneIntegratedFacetRegistryRead;
begin
  Result:=False;
  if not FIntegratedFacetRegistered or IntegratedFacetDebt or
    (FIntegratedHeaderSerial=0)or(FIntegratedHeaderReceiptJson='')or RuneHostCallbackActive then Exit;
  if ReadIntegratedFacetState(Reply)<>RUNE_OK then Exit;
  State:=ReadRuneIntegratedFacetState(Reply);
  // Only our exact current registered pair and canonical typed RetireAt
  // request. Never turn the exception into a broad idle retirement.
  if (State.PendingPhase<>rifppNone)or State.HasTerminal or
    (Request<>RuneIntegratedRetireAtJson(State.Scope,State.Pair))then Exit;
  // Existing helper proves native definite transaction terminal and makes
  // the exact idempotent Finish ACK. It does NOT clear local root reservation.
  if not IntegratedHeaderTerminal(FIntegratedHeaderSerial)then Exit;
  if ReadIntegratedFacetState(Reply)<>RUNE_OK then Exit;
  State:=ReadRuneIntegratedFacetState(Reply);
  if (State.PendingPhase<>rifppNone)or State.HasTerminal or
    ((State.PublicationPhase<>rifpubNone)and not State.MatchesReadyPage(State.Publication))then Exit;
  Result:=not IntegratedFacetDebt and(Request=RuneIntegratedRetireAtJson(State.Scope,State.Pair))
  // The registered facet receiver remains until EndIntegratedHeaderReceipt
  // then explicit unregister; native Book separately vetoes any read debt.
end;

procedure TRuneHostController.RegisterIntegratedFacetTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
var Reply:string;State:TRuneIntegratedFacetRegistryRead;
begin
  OwnerOnly('register integrated facet');
  if not IntegratedHeaderTransportCurrent(Receiver)or not Assigned(Capture)or
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt or
    not FIntegratedHeaderNativeBound or ((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or(Length(FIntegratedHeaderIgnored)<>0)or IntegratedDetailDebt or
    (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or
    RuneHostCallbackActive or FTransition or FRunning or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
    raise ERuneProtocolError.Create('Exact same idle registered root receiver required for integrated facet');
  // Prefer registration before installing a facet-enabled pair, so the
  // first genuine native event always has its exact reserved receiver.
  if FIntegratedHeaderPairObserved then
  begin
    CheckRune('read idle facet registry',ReadIntegratedFacetState(Reply));
    State:=ReadRuneIntegratedFacetState(Reply);
    if (State.PendingPhase<>rifppNone)or(State.PublicationPhase<>rifpubNone)or State.HasTerminal then
      Busy('register integrated facet','foreign or outstanding native facet scope')
  end
  else if not FIntegratedHeaderProvisionalProof then
    Busy('register integrated facet','exact provisional root readback required');
  FIntegratedFacetCapture:=Capture;FIntegratedFacetRegistered:=True
end;

function TRuneHostController.IntegratedFacetTransportCurrent(Receiver:TComponent):Boolean;
begin
  OwnerOnly('integrated facet transport');
  Result:=FIntegratedFacetRegistered and IntegratedHeaderTransportCurrent(Receiver)and
    FIntegratedHeaderNativeBound and Assigned(FIntegratedFacetCapture)and
    (TMethod(FIntegratedFacetCapture).Data=Pointer(Receiver))
end;

procedure TRuneHostController.UnregisterIntegratedFacetTransport(Receiver:TComponent);
var Reply:string;State:TRuneIntegratedFacetRegistryRead;
begin
  OwnerOnly('unregister integrated facet');
  if not IntegratedFacetTransportCurrent(Receiver)then
    raise ERuneProtocolError.Create('Wrong or lost integrated facet receiver');
  if RuneHostCallbackActive or IntegratedFacetHeld or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)then
    Busy('unregister integrated facet','exact accepted facet read/root receipt cleanup owed');
  if not DrainIgnoredFacets then Busy('unregister integrated facet','exact ignored native facet token cleanup owed');
  if FIntegratedHeaderPairObserved then
  begin
    CheckRune('read idle facet registry',ReadIntegratedFacetState(Reply));
    State:=ReadRuneIntegratedFacetState(Reply);
    if (State.PendingPhase<>rifppNone)or State.HasTerminal or
      ((State.PublicationPhase<>rifpubNone)and not State.MatchesReadyPage(State.Publication))then
      Busy('unregister integrated facet','positive exact native read/terminal ACK required');
    // A known, acknowledged adopted page has no source or read debt and is
    // retired atomically by the immediately following exact root RetireAt.
  end else
  begin
    Reply:=IntegratedHeaderRead(Receiver,'{"op":"get","instance":{"root":'+RuneBindingQuote(FIntegratedHeaderNode)+',"path":[]}}');
    if FIntegratedHeaderPairObserved or not FIntegratedHeaderProvisionalProof then
      Busy('unregister integrated facet','exact pre-publication root required')
  end;
  FIntegratedFacetRegistered:=False;FIntegratedFacetCapture:=nil;FIntegratedFacetEventJson:=''
end;

function TRuneHostController.BeginIntegratedFacetReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
begin
  OwnerOnly('reserve integrated facet read');
  Result:=IntegratedFacetTransportCurrent(Receiver)and RuneHostCallbackActive and(TokenJson<>'')and
    (TokenJson=FIntegratedFacetEventJson)and not IntegratedFacetDebt and not IntegratedPagedFacetDebt and(FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and
    (Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt and(FCellClaimId=0)and not FCellClaimBlocked and
    (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not TreePageBusy;
  if Result then FIntegratedFacetTokenJson:=TokenJson
end;

function TRuneHostController.FacetRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
var D:TRuneBindingJson;Op,F,K:TRuneJsonValue;Kind:string;
  Token,Current:TRuneIntegratedFacetToken;Publication:TRuneIntegratedFacetPublicationId;
  Terminal:TRuneIntegratedFacetTerminal;Scope:TRuneIntegratedScope;RootReceipt:TRuneIntegratedReceipt;BodyReceipt:TRuneIntegratedBodyReceipt;
begin
  Result:=RUNE_BAD_ARGUMENT;D:=TRuneBindingJson.Create(Request);
  try
    if(D.Root.Kind<>jkObject)or(D.Root.Count<>2)then Exit;
    Op:=D.Root.Field('op');F:=D.Root.Field('facet');
    if(Op=nil)or(Op.Kind<>jkString)or(Op.Text<>'facet')or(F=nil)or(F.Kind<>jkObject)then Exit;
    K:=F.Field('kind');if(K=nil)or(K.Kind<>jkString)then Exit;Kind:=K.Text;
    if Kind='state' then
    begin
      if not ReadOnly or(F.Count<>2)then Exit;
      Scope:=ReadRuneIntegratedRootScopeValue(F.Field('scope'));
      if Scope.ToJson=IntegratedDetailScopeJson then Result:=RUNE_OK;
      Exit
    end;
    if ReadOnly<>(Kind='page')then Exit;
    if FIntegratedFacetUnknown then Exit(RUNE_BUSY);
    // A fresh source receipt can read the exact immutable previously adopted
    // page it cites after the old local read ACK was released. No provider call.
    if(FIntegratedFacetTokenJson='')and(Kind='page')and(FIntegratedHeaderReceiptJson<>'')then
    begin
      if F.Count<>2 then Exit;
      Publication:=ReadRuneIntegratedFacetPublicationValue(F.Field('publication'));
      if LocalIntegratedBodyReceipt(FIntegratedHeaderReceiptJson,BodyReceipt)then Exit(RUNE_BUSY);
      RootReceipt:=ReadRuneIntegratedReceipt(FIntegratedHeaderReceiptJson,True);
      if RootReceipt.FacetWitness.Present and Publication.Matches(RootReceipt.FacetWitness.Publication)then Result:=RUNE_OK;
      Exit
    end;
    if FIntegratedFacetTokenJson='' then Exit(RUNE_BUSY);
    Current:=ReadRuneIntegratedFacetToken(FIntegratedFacetTokenJson);
    if Kind='ack' then
    begin
      if(F.Count<>2)or ReadOnly then Exit;
      Terminal:=ReadRuneIntegratedFacetTerminalValue(F.Field('terminal'));
      if Terminal.Token.Matches(Current)then Result:=RUNE_OK;
      Exit
    end;
    if(Kind='page')or(Kind='adopt')then
    begin
      if F.Count<>2 then Exit;
      Publication:=ReadRuneIntegratedFacetPublicationValue(F.Field('publication'));
      if Publication.Token.Matches(Current)then Result:=RUNE_OK;
      Exit
    end;
    if(Kind='begin')or(Kind='cancel')or(Kind='reject')then begin if F.Count<>2 then Exit end
    else if Kind='resolve' then begin if(F.Count<>3)or(F.Field('page')=nil)then Exit end
    else Exit;
    Token:=ReadRuneIntegratedFacetTokenValue(F.Field('token'));
    if Token.Matches(Current)then Result:=RUNE_OK
    // Exact native worker validates current scope, pair, publication and
    // complete page. No other local root writer is acquired here.
  finally D.Free end
end;

function TRuneHostController.IntegratedFacetRead(Receiver:TComponent;const Request:string):string;
begin
  OwnerOnly('read integrated facet');
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated facet','owner turn required');
  CheckRune('integrated facet read admission',FacetRequestAdmission(Request,True));
  CheckRune('read integrated facet',ReadIntegratedHeaderRaw(Request,Result))
end;

function TRuneHostController.IntegratedFacetStatus(Receiver:TComponent;const Request:string):Integer;
begin
  OwnerOnly('integrated facet status');
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold or not IntegratedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
  Result:=FacetRequestAdmission(Request,False);if Result<>RUNE_OK then Exit;
  Result:=HeaderStatusRaw(Request)
end;

procedure TRuneHostController.RememberIgnoredFacet(const TokenJson:string);
var Token:TRuneIntegratedFacetToken;
begin
  Token:=ReadRuneIntegratedFacetToken(TokenJson);
  if(FIntegratedFacetTokenJson<>'')and Token.Matches(ReadRuneIntegratedFacetToken(FIntegratedFacetTokenJson))then Exit;
  if Length(FIntegratedFacetIgnored)<>0 then
  begin
    if Token.Matches(ReadRuneIntegratedFacetToken(FIntegratedFacetIgnored[0]))then Exit;
    FIntegratedFacetUnknown:=True;raise ERuneProtocolError.Create('Integrated facet ignored token bound')
  end;
  SetLength(FIntegratedFacetIgnored,1);FIntegratedFacetIgnored[0]:=TokenJson;
  if not FQueuedDeferred then begin FQueuedDeferred:=True;FDeferredNext:=DeferredHead;DeferredHead:=Self end
end;

function TRuneHostController.DrainIgnoredFacets:Boolean;
var Reply:string;State:TRuneIntegratedFacetRegistryRead;Token:TRuneIntegratedFacetToken;Terminal:TRuneIntegratedFacetTerminal;
  function ReadState:Boolean;
  begin
    Result:=ReadIntegratedFacetState(Reply)=RUNE_OK;
    if Result then State:=ReadRuneIntegratedFacetState(Reply)
  end;
begin
  Result:=Length(FIntegratedFacetIgnored)=0;if Result then Exit;
  if IntegratedPagedOwnerNativeBlocked or CustodialPagedDeniedNoHold then Exit;
  if FIntegratedFacetDraining or IntegratedFacetHeld or RuneHostCallbackActive or
    not IntegratedFacetTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  FIntegratedFacetDraining:=True;
  try
    Token:=ReadRuneIntegratedFacetToken(FIntegratedFacetIgnored[0]);
    if not ReadState then Exit;
    if State.MatchesPending(Token)then
    begin
      // Never read ignored token, only exact native cancellation.
      if State.PendingPhase<>rifppOffered then Exit;
      HeaderStatusRaw('{"op":"facet","facet":{"kind":"cancel","token":'+Token.ToJson+'}}');
      if not ReadState then Exit
    end;
    if State.HasTerminal and State.Terminal.Token.Matches(Token)then
    begin
      Terminal:=State.Terminal;
      if Terminal.HasPublication then Exit;
      HeaderStatusRaw('{"op":"facet","facet":{"kind":"ack","terminal":'+Terminal.ToJson+'}}');
      if not ReadState or not State.HasLastAck or not State.LastAck.Matches(Terminal)then Exit
    end
    else if not State.HasLastAck or not State.LastAck.Token.Matches(Token)or State.LastAck.HasPublication then Exit;
    SetLength(FIntegratedFacetIgnored,0);Result:=True
  finally FIntegratedFacetDraining:=False end
end;

function TRuneHostController.RetryIntegratedFacetIgnored(Receiver:TComponent):Boolean;
begin
  OwnerOnly('retry ignored integrated facet token');
  Result:=IntegratedFacetTransportCurrent(Receiver)and not RuneHostCallbackActive and not IntegratedFacetHeld;
  if Result then Result:=DrainIgnoredFacets
end;

function TRuneHostController.EndIntegratedFacetReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
var Token:TRuneIntegratedFacetToken;Terminal:TRuneIntegratedFacetTerminal;
  State:TRuneIntegratedFacetRegistryRead;Reply:string;
begin
  OwnerOnly('release integrated facet token');Result:=False;
  if not IntegratedFacetTransportCurrent(Receiver)or RuneHostCallbackActive or FIntegratedFacetUnknown or
    (TokenJson='')or(TokenJson<>FIntegratedFacetTokenJson)then Exit;
  Token:=ReadRuneIntegratedFacetToken(TokenJson);Terminal:=ReadRuneIntegratedFacetTerminal(TerminalIdentityJson);
  if not Terminal.Token.Matches(Token)or(ReadIntegratedFacetState(Reply)<>RUNE_OK)then Exit;
  State:=ReadRuneIntegratedFacetState(Reply);
  if not State.HasLastAck or not State.LastAck.Matches(Terminal)then Exit;
  // This is native presentation terminal only; typed GridController owns
  // independent actual provider call lifetime and must verify natural return.
  FIntegratedFacetTokenJson:='';Result:=True;
  try
    if not DrainIgnoredFacets then if Assigned(FErrorSignal)then FErrorSignal(Self)
  except
    try Capture(FIntegratedHeaderNode,'ignored integrated facet settlement',ExceptObject)except FlagFailure end
  end
end;

procedure TRuneHostController.RegisterOwnerWindowTransport(Receiver:TRuneOwnerWindowScope;const Id:string;Capture:TRuneHostEventHandler;Wake:TNotifyEvent);
begin OwnerOnly('window transport registration');RequireTree;Lifecycle('window transport registration');WireName(Id);
 if(Receiver=nil)or(csDestroying in Receiver.ComponentState)or not Assigned(Capture)or not Assigned(Wake)or(TMethod(Capture).Data<>Pointer(Receiver))or(TMethod(Wake).Data<>Pointer(Receiver))or(FWindowReadReceiver<>nil)then
  raise ERuneProtocolError.Create('One exact owner window transport required');
 if FWindowRegistrationSerial=High(UInt64)then raise ERuneProtocolError.Create('Window registration exhausted');
 Inc(FWindowRegistrationSerial);Receiver.BindWindowRegistration(FWindowRegistrationSerial,Generation);
 try Receiver.FreeNotification(Self)except Receiver.RetireWindowRegistration(FWindowRegistrationSerial,Generation);raise end;
 FWindowReadReceiver:=Receiver;FWindowReadNode:=Id;FWindowReadGeneration:=Generation;FWindowReadCapture:=Capture;FWindowReadWake:=Wake
end;
procedure TRuneHostController.UnregisterOwnerWindowTransport(Receiver:TRuneOwnerWindowScope);
begin OwnerOnly('window transport unregister');if Receiver<>FWindowReadReceiver then Exit;if(FWindowReadDebt<>0)or(FWindowReadTurn<>0)then Busy('window transport unregister','exact read cleanup owed');ClearWindowReadTransport end;
procedure TRuneHostController.DeferOwnerWindowWake(Receiver:TComponent);
begin OwnerOnly('window deferred wake');if(Receiver=nil)or(Receiver<>FWindowReadReceiver)or not RuneHostCallbackActive then Exit;
 FWindowWakeDeferred:=True;if not FQueuedDeferred then begin FQueuedDeferred:=True;FDeferredNext:=DeferredHead;DeferredHead:=Self end
end;
function TRuneHostController.OwnerWindowNewBusinessBlocked:Boolean;
begin OwnerOnly('window source guard');Result:=CallbackActive or FTransition or FRunning or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or TreePageBusy end;
procedure TRuneHostController.InstallOwnerWindow(const Id:string;ExpectedGeneration:UInt64;const Expected:TRuneWindowVersion;const Order:TRuneWindowOrder;const Range:TRuneWindowRange;const Anchor:TRuneWindowAnchor);
begin OwnerOnly('install owner window');RequireTree;Lifecycle('install owner window');if(ExpectedGeneration=0)or(ExpectedGeneration<>Generation)or Attached then Busy('install owner window','exact prebind document required');CheckCallbackError;
 CheckRune('install owner window',RuneWindowMutation(FHost,RuneWindowInstallJson(Id,Expected,Order,Range,Anchor)));FHasOwnerCells:=True end;
function TRuneHostController.ReadOwnerWindow(const Id:string;ExpectedGeneration:UInt64):TRuneWindowState;
begin OwnerOnly('read owner window');RequireTree;if(ExpectedGeneration=0)or(ExpectedGeneration<>Generation)then raise ERuneBridgeInputError.CreateStatus('window read',RUNE_STALE,'document retired');Result:=RuneWindowRead(FHost,Id)end;
function TRuneHostController.ClaimOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
var FinishText,ClaimText:string;
begin OwnerOnly('claim owner window');RequireTree;if not SpendWindowPermit(Receiver,rwrkClaim,R,Permit)then Exit(RUNE_BAD_ARGUMENT);
 if OwnerWindowNewBusinessBlocked then Exit(RUNE_BUSY);CheckCallbackError;
 FinishText:=RuneWindowFinishJson(FWindowReadNode,R);ClaimText:=RuneWindowClaimJson(FWindowReadNode,R);
 Result:=RuneWindowMutation(FHost,ClaimText);if Result=RUNE_OK then begin FWindowReadReceipt:=R;FWindowReadFinishJson:=FinishText;FWindowReadDebt:=R.Serial end
end;
function TRuneHostController.BeginOwnerWindowReadTurn(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
begin OwnerOnly('begin window read');Result:=SpendWindowPermit(Receiver,rwrkBegin,R,Permit)and(FWindowReadDebt=R.Serial)and(FWindowReadTurn=0)and FWindowReadReceipt.Matches(R)and
 not RuneHostCallbackActive and not FTransition and not FRunning and(FCellSourceTurnId=0)and((FManagedMenus=nil)or not FManagedMenus.Active)and((FRibbonSources=nil)or not FRibbonSources.Active)and not TreePageBusy;
 if Result then FWindowReadTurn:=R.Serial end;
procedure TRuneHostController.EndOwnerWindowReadTurn(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit);
begin OwnerOnly('end window read');if not SpendWindowPermit(Receiver,rwrkEnd,R,Permit)or(FWindowReadTurn<>R.Serial)then Exit;FWindowReadTurn:=0;
 // Post only the existing exact queued offer if a nested loop saw Busy.
 if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except try FlagFailure except end end;
 if FManagedMenus<>nil then try FManagedMenus.Wake except end;if FRibbonSources<>nil then try FRibbonSources.Wake except end
end;
function TRuneHostController.PublishOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit;const Data:TRuneTableSnapshot;const Presentation:TRuneTableCellPresentation):Integer;
begin OwnerOnly('publish owner window');if not SpendWindowPermit(Receiver,rwrkPublish,R,Permit)or(FWindowReadDebt<>R.Serial)or(FWindowReadTurn<>R.Serial)or not FWindowReadReceipt.Matches(R)then Exit(RUNE_BAD_ARGUMENT);
 Result:=RuneWindowMutation(FHost,RuneWindowPublishJson(FWindowReadNode,R,Data,Presentation));if Result=RUNE_OK then begin FWindowReadDebt:=0;FWindowReadReceipt:=Default(TRuneWindowReceipt);FWindowReadFinishJson:=''end
end;
function TRuneHostController.FinishOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
begin OwnerOnly('finish owner window');if not SpendWindowPermit(Receiver,rwrkFinish,R,Permit)or(FWindowReadDebt<>R.Serial)or not FWindowReadReceipt.Matches(R)then Exit(RUNE_BAD_ARGUMENT);
 // Only this exact host-owned debt may resolve raw STALE as absent actor
 // debt. A local forged/mismatched Finish never clears the stored receipt.
 Result:=RuneWindowMutation(FHost,FWindowReadFinishJson);if RuneWindowExactFinishSettled(Result)then begin FWindowReadDebt:=0;FWindowReadReceipt:=Default(TRuneWindowReceipt);FWindowReadFinishJson:='';
   if FWindowReadTurn=0 then begin if FManagedMenus<>nil then try FManagedMenus.Wake except end;if FRibbonSources<>nil then try FRibbonSources.Wake except end end;
   if Assigned(FWindowReadWake)then try FWindowReadWake(Self)except end
 end
end;
function TRuneHostController.DeclineOwnerWindow(Receiver:TRuneOwnerWindowScope;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Integer;
begin OwnerOnly('decline owner window');if not SpendWindowPermit(Receiver,rwrkDecline,R,Permit)then Exit(RUNE_BAD_ARGUMENT);Result:=RuneWindowMutation(FHost,RuneWindowDeclineJson(FWindowReadNode,R))end;
procedure TRuneHostController.RetireOwnerWindow(const Id:string;ExpectedGeneration:UInt64;const Expected:TRuneWindowVersion);
begin OwnerOnly('retire owner window');RequireTree;if(ExpectedGeneration=0)or(ExpectedGeneration<>Generation)then raise ERuneBridgeInputError.CreateStatus('retire window',RUNE_STALE,'document retired');CheckRune('retire owner window',RuneWindowMutation(FHost,RuneWindowRetireJson(Id,Expected)))end;

procedure TRuneHostController.PatchTableCellJson(const Id,Patch:string;out Generation,Revision:UInt64);
var N,P:UTF8String;G,R:UInt64;
begin
  Generation:=0;Revision:=0;OwnerOnly('patch owner cell');RequireTree;
  if((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt or(FIntegratedHeaderRegistered and(Id=FIntegratedHeaderNode))then Busy('patch owner cell','integrated header owns the exact pair');
  if not FHasOwnerCells and (FTicket<>0) then Busy('enable owner cell','enable cell mode before binding the VCL surface');
  if NativeCallbackDepth=0 then CheckCallbackError;
  N:=WireName(Id);P:=WireEncode(Patch);G:=0;R:=0;
  CheckRune('patch owner cell',rune_bridge_table_cell_patch_v1(FHost,PAnsiChar(N),PAnsiChar(P),@G,@R));
  Generation:=G;Revision:=R;FHasOwnerCells:=True
end;

function TRuneHostController.ClaimTableCellRaw(const Id:string;Serial,ExpectedGeneration,ExpectedRevision,ExpectedSource:UInt64;out Claim:TRuneTableCellClaimV1):Boolean;
var N:UTF8String;Code:Integer;
begin
  OwnerOnly('claim owner cell');RequireTree;
  if CallbackActive then Busy('claim owner cell','defer until the current owner/native callback returns');
  CheckCallbackError;N:=WireName(Id);Claim:=Default(TRuneTableCellClaimV1);
  Code:=rune_bridge_table_cell_claim_v1(FHost,PAnsiChar(N),Serial,ExpectedGeneration,ExpectedRevision,ExpectedSource,@Claim,SizeOf(Claim));
  if Code=RUNE_STALE then Exit(False);
  CheckRune('claim owner cell',Code);
  if Claim.ClaimId=0 then begin FCellClaimBlocked:=True;raise ERuneProtocolError.Create('Native claim did not return a valid identity') end;
  FCellClaimId:=Claim.ClaimId;FCellClaimNode:=Id;Result:=True
end;

procedure TRuneHostController.ReplyTableCellRaw(const Id:string;ClaimId:UInt64;const Json:string;out Reply:TRuneTableCellReplyV1);
var N,P:UTF8String;
begin
  OwnerOnly('reply owner cell');
  if RuneHostCallbackActive then Busy('reply owner cell','defer until native callback returns');
  if (FHost=nil) or (ClaimId=0) or (FCellClaimId<>ClaimId) or (FCellClaimNode<>Id) then
    raise ERuneBridgeError.CreateStatus('reply owner cell',RUNE_STALE,'wrong or retired claim');
  N:=WireName(Id);P:=WireEncode(Json);Reply:=Default(TRuneTableCellReplyV1);
  CheckRune('reply owner cell',rune_bridge_table_cell_reply_v1(FHost,PAnsiChar(N),ClaimId,PAnsiChar(P),@Reply,SizeOf(Reply)));
  if Reply.Terminal<>0 then begin FCellClaimId:=0;FCellClaimNode:='' end
end;

procedure TRuneHostController.PatchButtonFaces(const Patches: TRuneButtonFacePatches);
begin
  PatchButtonFacesAt(Generation, Patches)
end;

procedure TRuneHostController.PatchButtonFacesAt(ExpectedGeneration: UInt64; const Patches: TRuneButtonFacePatches);
var P: UTF8String;
begin
  RequireTree;
  if (ExpectedGeneration = 0) or (ExpectedGeneration <> Generation) then
    raise ERuneBridgeInputError.CreateStatus('patch button faces', RUNE_STALE, 'retired tree generation');
  // Resolve any *previous* deferred callback error before a mutation. This
  // quiet native write never generates a callback, so its returned status
  // alone describes whether it committed; do not surface an unrelated past
  // callback failure after a successful assignment and invite a replay.
  if NativeCallbackDepth = 0 then CheckCallbackError;
  P := WireEncode(RuneButtonFacesPatchJson(Patches));
  if (Length(P) = 0) or (Length(P) > RuneButtonFaceMaxPatchBytes) then
    raise ERuneProtocolError.Create('Button face patch UTF-8 length outside 1..2097152 bytes');
  if ExpectedGeneration <> Generation then
    raise ERuneBridgeInputError.CreateStatus('patch button faces', RUNE_STALE, 'retired tree generation');
  // The raw symbol and contract are generated with the paired native wave.
  // Owner-thread, no message pumping between exact generation and FIFO call.
  CheckRune('patch button faces', rune_bridge_patch_button_faces_v1(FHost, PByte(PAnsiChar(P)), NativeUInt(Length(P))));
end;

procedure TRuneHostController.SetButtonFace(const Id: string; const Face: TRuneButtonFace);
var P: TRuneButtonFacePatches;
begin
  SetLength(P, 1); P[0] := TRuneButtonFacePatch.SetFace(Id, Face);
  PatchButtonFaces(P)
end;

procedure TRuneHostController.PatchEditJson(const Id, Patch: string);
var
  N, P: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  P := WireEncode(Patch);
  if (Length(P) = 0) or (Length(P) > MaxBytes) then
    raise ERuneProtocolError.Create('Edit patch UTF-8 length is outside 1..16777216 bytes');
  ValidateResult('patch edit', rune_bridge_patch_edit(FHost, PAnsiChar(N), PAnsiChar(P)));
end;

procedure TRuneHostController.PatchListItemsJson(const Id, Json: string);
var
  N, P: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  P := WireEncode(Json);
  if (Length(P) = 0) or (Length(P) > MaxBytes) then
    raise ERuneProtocolError.Create('List patch UTF-8 length is outside 1..16777216 bytes');
  ValidateResult('patch list items', rune_bridge_patch_list_items(FHost, PAnsiChar(N), PAnsiChar(P)));
end;

procedure TRuneHostController.PatchInputJson(const Id, Json: string);
var
  N, P: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  P := WireEncode(Json);
  if (Length(P) = 0) or (Length(P) > MaxBytes) then
    raise ERuneProtocolError.Create('Input patch UTF-8 length is outside 1..16777216 bytes');
  ValidateResult('patch input', rune_bridge_patch_input(FHost, PAnsiChar(N), PAnsiChar(P)));
end;

procedure TRuneHostController.SetImagePng(const Id: string; const Bytes: TBytes);
const
  MaxPngBytes = 2 * 1024 * 1024;
var
  N: UTF8String;
  Data: PByte;
begin
  RequireTree;
  N := WireName(Id);
  if Length(Bytes) > MaxPngBytes then
    raise ERuneBridgeInputError.CreateStatus('set image PNG', RUNE_BAD_RANGE, 'encoded PNG exceeds 2 MiB');
  if NativeCallbackDepth = 0 then
    CheckCallbackError;
  Data := nil;
  if Length(Bytes) <> 0 then
    Data := @Bytes[0];
  CheckRune('set image PNG', rune_bridge_set_image_png(FHost, PAnsiChar(N), Data, NativeUInt(Length(Bytes))))
end;

procedure TRuneHostController.ClearImage(const Id: string);
begin
  SetImagePng(Id, nil)
end;

procedure TRuneHostController.SetText(const Id, Value: string);
var
  N, V: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  V := WireEncode(Value);
  ValidateResult('set text', rune_bridge_push_text(FHost, PAnsiChar(N), TextOrEmpty(V)))
end;

procedure TRuneHostController.SetValue(const Id: string; Value: Single);
var
  N: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  ValidateResult('set value', rune_bridge_set_value(FHost, PAnsiChar(N), Value))
end;

procedure TRuneHostController.SetChecked(const Id: string; Value: Boolean);
var
  N: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  ValidateResult('set checked', rune_bridge_set_value(FHost, PAnsiChar(N), Ord(Value)))
end;

procedure TRuneHostController.SetEnabled(const Id: string; Value: Boolean);
var
  N: UTF8String;
begin
  RequireTree;
  N := WireName(Id);
  ValidateResult('set enabled', rune_bridge_set_enabled(FHost, PAnsiChar(N), Ord(Value)))
end;

function JsonName(const S: string): string;
const
  HexDigits = '0123456789ABCDEF';
var
  I, J, N: Integer;
  C: Char;
begin
  WireName(S);
  N := 2;
  for I := 1 to Length(S) do
  begin
    case S[I] of
      '"', '\':
        Inc(N, 2);
      #0 .. #31:
        Inc(N, 6);
    else
      Inc(N)
    end;
    if N > MaxBytes then
      raise ERuneProtocolError.Create('Escaped identifier exceeds the native UTF-8 limit')
  end;
  SetLength(Result, N);
  J := 1;
  Result[J] := '"';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '"', '\':
        begin
          Inc(J);
          Result[J] := '\';
          Inc(J);
          Result[J] := C
        end;
      #0 .. #31:
        begin
          Inc(J);
          Result[J] := '\';
          Inc(J);
          Result[J] := 'u';
          Inc(J);
          Result[J] := '0';
          Inc(J);
          Result[J] := '0';
          Inc(J);
          Result[J] := HexDigits[1 + (Ord(C) shr 4)];
          Inc(J);
          Result[J] := HexDigits[1 + (Ord(C) and 15)]
        end;
    else
      Inc(J);
      Result[J] := C
    end;
  end;
  Result[N] := '"';
end;

procedure TRuneHostController.SetVisible(const Id: string; Value: Boolean);
var
  J: UTF8String;
  Flag: string;
begin
  RequireTree;
  if Value then
    Flag := 'true'
  else
    Flag := 'false';
  J := WireEncode('[{"name":' + JsonName(Id) + ',"visible":' + Flag + '}]');
  ValidateResult('set visible', rune_bridge_patch_visibility(FHost, PAnsiChar(J)))
end;

procedure TRuneHostController.SetVisibilityBatch(const Patch: array of TRuneNodeVisibility);
var
  Chunks: array of UTF8String;
  Bytes: UTF8String;
  Flag: string;
  I, N, At, Size: Integer;
begin
  RequireTree;
  if Length(Patch) > 32768 then
    raise ERuneProtocolError.Create('Visibility batch exceeds 32768 entries');
  if Length(Patch) = 0 then
    Exit;
  SetLength(Chunks, Length(Patch));
  N := 2;
  for I := 0 to High(Patch) do
  begin
    WireName(Patch[I].Id);
    if Patch[I].Visible then
      Flag := 'true'
    else
      Flag := 'false';
    Chunks[I] := WireEncode('{"name":' + JsonName(Patch[I].Id) + ',"visible":' + Flag + '}');
    if I <> 0 then
      Inc(N);
    Size := Length(Chunks[I]);
    if Size > MaxBytes - N then
      raise ERuneProtocolError.Create('Visibility batch exceeds the UTF-8 byte limit');
    Inc(N, Size)
  end;
  SetLength(Bytes, N);
  Bytes[1] := '[';
  At := 2;
  for I := 0 to High(Chunks) do
  begin
    if I <> 0 then
    begin
      Bytes[At] := ',';
      Inc(At)
    end;
    Size := Length(Chunks[I]);
    Move(Chunks[I][1], Bytes[At], Size);
    Inc(At, Size)
  end;
  Bytes[At] := ']';
  ValidateResult('set visibility batch', rune_bridge_patch_visibility(FHost, PAnsiChar(Bytes)))
end;

procedure TRuneHostController.SetTheme(Value: TRuneThemeMode);
begin
  SetRuneTheme(NeedHost, Value);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

function TRuneHostController.Theme: TRuneThemeState;
begin
  Result := GetRuneTheme(NeedHost);
  if NativeCallbackDepth = 0 then
    CheckCallbackError
end;

procedure TRuneHostController.RenderHeadlessPng(const FileName: string; Width, Height: Cardinal);
var
  P: UTF8String;
  Code: Integer;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}Env: TRuneFpcFloatEnvironment; {$ENDIF}
begin
  RequireTree;
  P := WireName(FileName);
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  Env := EnterRuneFpcFloatEnvironment;
  try
{$ENDIF}
    Code := rune_bridge_render_headless_png(FHost, Width, Height, PAnsiChar(P));
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  finally
    LeaveRuneFpcFloatEnvironment(Env)
  end;
{$ENDIF}
  ValidateResult('render headless PNG', Code);
end;

procedure TRuneHostController.Press(const Id: string);
var
  N: UTF8String;
begin
  RequireTree;
  if (NativeCallbackDepth <> 0) or (ProjectionRefreshDepth <> 0) then
    Busy('press', 'do not initiate application events during dispatch or projection refresh');
  CheckCallbackError;
  N := WireName(Id);
  ValidateResult('press', rune_bridge_press(FHost, PAnsiChar(N)));
end;

function TRuneHostController.BeginAttach(out Lease: TRuneHostLease): PRuneHost;
begin
  Lifecycle('begin attach');
  RequireTree;
  if FTicket <> 0 then
    Busy('begin attach', 'this controller already has a toolkit lease');
  CheckCallbackError;
  TicketLock.Acquire;
  try
    if LastTicket = High(UInt64) then
      raise ERuneError.Create('Native attachment identity exhausted');
    Inc(LastTicket);
    FTicket := LastTicket
  finally
    TicketLock.Release
  end;
  Lease.FOwner := Self;
  Lease.FTicket := FTicket;
  Result := FHost;
end;

procedure TRuneHostController.ValidateLease(const Op: string; const Lease: TRuneHostLease);
begin
  OwnerOnly(Op);
  if (FTicket = 0) or (Lease.FOwner <> Self) or (FTicket <> Lease.FTicket) then
    raise ERuneBridgeInputError.CreateStatus(Op, RUNE_BAD_TARGET, 'stale or foreign toolkit lease');
end;

procedure TRuneHostController.CheckCanEndAttach(const Lease:TRuneHostLease);
begin
  ValidateLease('end attach',Lease);
  if FIntegratedDetailRegistered or FIntegratedDetailTreeRegistered or FIntegratedDetailTreeUnknown then Busy('end attach','close integrated detail owner before detaching');
  if FIntegratedFacetRegistered or IntegratedFacetDebt or FIntegratedPagedFacetRegistered or IntegratedPagedFacetDebt then Busy('end attach','close the integrated facet owner before this operation');
  if FIntegratedHeaderRegistered then Busy('end attach','close integrated header owner before detaching');
  if (NativeCallbackDepth <> 0) or (ProjectionRefreshDepth <> 0) or FRunning or TreePageBusy or
    RuneOwnerActualTurnBlocksDetach(FWindowReadTurn<>0,(FCellSourceTurnId<>0)or((FIntegratedHeaderSerial<>0)or IntegratedHeaderProgrammaticHeld)or IntegratedDetailDebt or IntegratedFacetDebt or IntegratedPagedFacetDebt,
      (FManagedMenus<>nil)and FManagedMenus.Active,(FRibbonSources<>nil)and FRibbonSources.Active)then
    Busy('end attach', 'defer until the current callback, refresh or actual source turn')
end;

procedure TRuneHostController.EndAttach(var Lease: TRuneHostLease);
begin
  CheckCanEndAttach(Lease);
  FGuard.Acquire;
  try
    FErrorSignal := nil
  finally
    FGuard.Release
  end;
  UnlinkDeferred;
  FDetachHandler := nil;
  FTicket := 0;
  Lease := Default (TRuneHostLease);
  RetireTreePageScopes; // actual native surface already successfully closed
end;

procedure TRuneHostController.SetDeferredErrorSignal(const Lease: TRuneHostLease; Signal: TNotifyEvent);
var
  Pending, Changed: Boolean;
begin
  ValidateLease('set deferred error signal', Lease);
  if NativeCallbackDepth <> 0 then
    Busy('set deferred error signal', 'configure the transport outside dispatch');
  Watch(TMethod(Signal));
  FGuard.Acquire;
  try
    Changed := (TMethod(FErrorSignal).Code <> TMethod(Signal).Code) or (TMethod(FErrorSignal).Data <> TMethod(Signal).Data);
    FErrorSignal := Signal;
    Pending := Changed and ((FPending <> nil) or FFatalPending)
  finally
    FGuard.Release
  end;
  if Pending and Assigned(Signal) then
  begin
    Inc(NativeCallbackDepth);
    try
      try
        Signal(Self)
      except
      end
    finally
      LeaveCallback
    end
  end;
end;

procedure TRuneHostController.DeferErrorSignal(const Lease: TRuneHostLease);
var
  Pending: Boolean;
begin
  ValidateLease('defer error signal', Lease);
  if not RuneHostCallbackActive then
    Exit;
  if FQueuedDeferred then
    Exit;
  FGuard.Acquire;
  try
    Pending := (FPending <> nil) or FFatalPending or ((FIntegratedHeaderSerial=0)and not IntegratedHeaderProgrammaticHeld and(Length(FIntegratedHeaderIgnored)<>0))or
      ((FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0))or
      ((FIntegratedFacetTokenJson='')and(Length(FIntegratedFacetIgnored)<>0))or
      ((FIntegratedPagedFacetTokenJson='')and(Length(FIntegratedPagedFacetIgnored)<>0))
  finally
    FGuard.Release
  end;
  if Pending then
  begin
    FDeferredNext := DeferredHead;
    DeferredHead := Self;
    FQueuedDeferred := True
  end;
end;

procedure TRuneHostController.SetDetachHandler(const Lease: TRuneHostLease; Detach: TNotifyEvent);
begin
  ValidateLease('set detach handler', Lease);
  Watch(TMethod(Detach));
  FDetachHandler := Detach
end;

procedure TRuneHostController.RunStandalone(const Title: string; Width, Height: Cardinal);
var
  S: UTF8String;
  Code: Integer;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  Env: TRuneFpcFloatEnvironment;
{$ENDIF}
begin
  Lifecycle('run window');
  RequireTree;
  if Attached or (StandaloneDepth <> 0) then
    Busy('run window', 'already attached or running a standalone window on this thread');
  CheckCallbackError;
  S := WireEncode(Title);
  FRunning := True;
  Inc(StandaloneDepth);
  try
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    Env := EnterRuneFpcFloatEnvironment;
    try
{$ENDIF}
      Code := rune_bridge_run_window_checked(FHost, TextOrEmpty(S), Width, Height, @QueryNative, Self);
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    finally
      LeaveRuneFpcFloatEnvironment(Env)
    end;
{$ENDIF}
  finally
    Dec(StandaloneDepth);
    FRunning := False
  end;
  if Code=RUNE_OK then RetireTreePageScopes; // standalone window terminal success
  CheckCallbackError;
  CheckRuneWindow(Code);
end;

initialization

TicketLock := {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF}.Create;

finalization

TicketLock.Free;

end.
