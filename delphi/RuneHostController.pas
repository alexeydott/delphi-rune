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
  RuneBridge, RuneErrors, RuneRibbon, RuneControls, RuneRichControls, RuneTheme, RuneManagedMenus, RuneButtonFaces, RuneRibbonSources, RuneOwnerWindowModel, RuneOwnerWindowScope, RuneTableModel, RuneTableCellPresentation, RuneOwnerEditors, RuneTreePageScope;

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
      FIntegratedHeaderIgnored:array of string; // exact delivered, never owner-admitted receipts (bounded by native 16)
      FIntegratedHeaderDraining:Boolean;
      // C1 borrows the same registered root receiver. Its read-only detail
      // token is not a root header receipt or an ordinary cell source turn.
      FIntegratedDetailRegistered,FIntegratedDetailUnknown,FIntegratedDetailDraining:Boolean;
      FIntegratedDetailCapture:TRuneHostEventHandler;
      FIntegratedDetailEventJson,FIntegratedDetailTokenJson:string;
      FIntegratedDetailIgnored:array of string; // delivered, never owner-read tokens; bounded
      FIntegratedFacetRegistered,FIntegratedFacetUnknown,FIntegratedFacetDraining:Boolean;
      FIntegratedFacetCapture:TRuneHostEventHandler;
      FIntegratedFacetEventJson,FIntegratedFacetTokenJson:string;
      FIntegratedFacetIgnored:array of string; // one exact delivered, never-read token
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
      function HeaderStatusRaw(const Request:string):Integer;
      procedure RememberIgnoredHeader(const Receipt:string);
      function DrainIgnoredHeaders:Boolean;
      function IntegratedDetailHeld:Boolean;
      function IntegratedDetailDebt:Boolean;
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
      /// <summary>Unregister the exact integrated header receiver only after actual owed root receipt and publication cleanup.</summary>
      procedure UnregisterIntegratedHeaderTransport(Receiver:TComponent);
      /// <summary>Report whether the exact registered integrated root receiver and attachment remain current.</summary>
      function IntegratedHeaderTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Locally reserve only the exact receipt from the current native callback.</summary>
      function BeginIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Release only after the controller observed exact terminal or no-effect decline.</summary>
      function EndIntegratedHeaderReceipt(Receiver:TComponent;Serial:UInt64):Boolean;
      /// <summary>Read native integrated root state on the owner turn for the exact receiver; no new business effect.</summary>
      function IntegratedHeaderRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Submit a tagged root lifecycle status operation for the exact registered receiver; use controller transport only.</summary>
      function IntegratedHeaderStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Internal opt-in detail receiver on the already registered exact root owner.</summary>
      procedure RegisterIntegratedDetailTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact detail receiver only after positively acknowledged child cleanup.</summary>
      procedure UnregisterIntegratedDetailTransport(Receiver:TComponent);
      /// <summary>Report whether the exact registered detail transport remains current.</summary>
      function IntegratedDetailTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Reserve only this current native callback token; no root claim or inline provider read.</summary>
      function BeginIntegratedDetailReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Release only after actual same terminal identity and its explicit native acknowledgement.</summary>
      function EndIntegratedDetailReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
      /// <summary>Read exact native detail registry or child publication on the owner turn; not a provider read.</summary>
      function IntegratedDetailRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Submit a tagged detail lifecycle operation for the exact registered receiver.</summary>
      function IntegratedDetailStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Explicit owner-turn retry of exact never-read ignored detail tokens before disable/close.</summary>
      function RetryIntegratedDetailIgnored(Receiver:TComponent):Boolean;
      /// <summary>Same root receiver, before first facet-enabled pair is installed. Separate read lane, no root source claim.</summary>
      procedure RegisterIntegratedFacetTransport(Receiver:TComponent;Capture:TRuneHostEventHandler);
      /// <summary>Unregister the exact facet receiver only after the native read terminal and retained cleanup settle.</summary>
      procedure UnregisterIntegratedFacetTransport(Receiver:TComponent);
      /// <summary>Report whether the exact registered facet transport remains current.</summary>
      function IntegratedFacetTransportCurrent(Receiver:TComponent):Boolean;
      /// <summary>Reserve only the exact delivered native facet read token during its callback, not a root mutation claim.</summary>
      function BeginIntegratedFacetReceipt(Receiver:TComponent;const TokenJson:string):Boolean;
      /// <summary>Release the local read token only after exact terminal identity and positive native acknowledgement.</summary>
      function EndIntegratedFacetReceipt(Receiver:TComponent;const TokenJson,TerminalIdentityJson:string):Boolean;
      /// <summary>Read exact facet registry or issued page on the owner turn; no provider read is invoked here.</summary>
      function IntegratedFacetRead(Receiver:TComponent;const Request:string):string;
      /// <summary>Submit a tagged facet read lifecycle operation for the exact registered receiver.</summary>
      function IntegratedFacetStatus(Receiver:TComponent;const Request:string):Integer;
      /// <summary>Retry only exact ignored never-read facet cleanup before close; no new source read or Apply.</summary>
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

implementation

uses RuneWireUtf8, RuneBindingJson, RuneIntegratedHeaderModel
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
    ((FManagedMenus <> nil) and FManagedMenus.Active) or ((FRibbonSources<>nil) and FRibbonSources.Active) or(FWindowReadDebt<>0)or(FWindowReadTurn<>0)or(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt or TreePageBusy then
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
  Result := RuneHostCallbackActive or ((FManagedMenus<>nil) and FManagedMenus.Active) or ((FRibbonSources<>nil) and FRibbonSources.Active) or (FCellClaimId<>0) or FCellClaimBlocked or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FWindowReadDebt<>0)or(FIntegratedHeaderSerial<>0)or IntegratedDetailHeld or IntegratedFacetHeld or TreePageBusy
end;

function TRuneHostController.ManagedMenuCallbackBlocked: Boolean;
begin
  OwnerOnly('managed menu callback state');
  // The dispatcher's own Active guard is separate; validation/claim may read
  // the applied toolkit witness, but native callback and transition reentry is forbidden.
  Result := RuneHostCallbackActive or FTransition or FRunning or ((FRibbonSources<>nil) and FRibbonSources.Active) or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt or TreePageBusy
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
    ((FManagedMenus<>nil) and FManagedMenus.Active) or (FCellSourceTurnId<>0)or(FWindowReadTurn<>0)or(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt or TreePageBusy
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
    if FIntegratedDetailRegistered then Busy('destroy controller','close the integrated detail owner before the host');
    if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('destroy controller','close the integrated facet owner before this operation');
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
  if FIntegratedDetailRegistered then Busy('close controller','close the integrated detail owner before the host');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('close controller','close the integrated facet owner before this operation');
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
  if FIntegratedDetailRegistered then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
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
  if FIntegratedDetailRegistered then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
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
  if FIntegratedDetailRegistered then Busy('load tree','close the integrated detail owner before replacing the document');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('load tree','close the integrated facet owner before this operation');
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
  PriorHeaderJson,PriorDetailJson,PriorFacetJson:string;
  DetailToken:TRuneIntegratedDetailLoadToken;
  FacetToken:TRuneIntegratedFacetToken;
  TypedHeaderReceipt:TRuneIntegratedReceipt;
begin
  OwnerOnly('dispatch event');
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
        if not IntegratedFacetDebt and not IntegratedDetailDebt and(FIntegratedHeaderSerial=0)and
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
          if not IntegratedDetailDebt and(FIntegratedHeaderSerial=0)and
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
        if HeaderReceipt.Root.Count=5 then
        begin
          // A fifth member is exclusively the exact typed native facet
          // witness. Legacy four-member receipts retain their earlier path.
          TypedHeaderReceipt:=ReadRuneIntegratedReceipt(Event.Payload,True);
          if not TypedHeaderReceipt.FacetWitness.Present or not FIntegratedFacetRegistered or FIntegratedFacetUnknown then
            raise ERuneProtocolError.Create('Unregistered or invalid integrated facet source receipt')
        end;
        FIntegratedHeaderEventSerial:=RuneBindingUInt(HeaderReceipt.Root.Field('serial'));
        if FIntegratedHeaderEventSerial=0 then raise ERuneProtocolError.Create('Invalid native header serial');
        FIntegratedHeaderEventJson:=Event.Payload;
        try
          if(FIntegratedHeaderSerial=0)and(Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt then FIntegratedHeaderCapture(Self,Event)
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
          if (C.FPending <> nil) or C.FFatalPending or
            ((C.FIntegratedHeaderSerial=0)and(Length(C.FIntegratedHeaderIgnored)<>0))or
            ((C.FIntegratedDetailTokenJson='')and(Length(C.FIntegratedDetailIgnored)<>0))or
            ((C.FIntegratedFacetTokenJson='')and(Length(C.FIntegratedFacetIgnored)<>0)) then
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
  if(FIntegratedHeaderSerial=0)and(Length(FIntegratedHeaderIgnored)<>0)and not FIntegratedHeaderDraining then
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
  Result:=(ClaimId<>0) and(FCellClaimId=ClaimId) and(FCellClaimNode=Id) and(FCellSourceTurnId=0) and(FIntegratedHeaderSerial=0)and not IntegratedDetailDebt and not IntegratedFacetDebt and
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
function TRuneHostController.SpendWindowPermit(Receiver:TRuneOwnerWindowScope;Kind:TRuneWindowRawKind;const R:TRuneWindowReceipt;const Permit:TRuneWindowRawPermit):Boolean;
begin Result:=(Receiver<>nil)and(Receiver=FWindowReadReceiver)and(FWindowReadGeneration=Generation)and
 Receiver.ConsumeRawCall(FWindowRegistrationSerial,FWindowReadGeneration,Kind,R,Permit)end;

procedure TRuneHostController.RegisterIntegratedHeaderTransport(Receiver:TComponent;const Id:string;Capture:TRuneHostEventHandler);
begin
  OwnerOnly('register integrated header');RequireTree;
  if(Receiver=nil)or(csDestroying in Receiver.ComponentState)or(Id='')or not Assigned(Capture)or
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedHeaderRegistered or(FIntegratedHeaderSerial<>0)or
    (FWindowReadReceiver<>nil)or(FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or
    (FWindowReadTurn<>0)or(FWindowReadDebt<>0)or RuneHostCallbackActive or FTransition or FRunning or not Attached or not FHasOwnerCells or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
    raise ERuneProtocolError.Create('An exact idle attached owner is required for integrated headers');
  Receiver.FreeNotification(Self);FIntegratedHeaderReceiver:=Receiver;FIntegratedHeaderNode:=Id;
  FIntegratedHeaderGeneration:=Generation;FIntegratedHeaderCapture:=Capture;FIntegratedHeaderRegistered:=True;
  FIntegratedHeaderNativeBound:=False;FIntegratedHeaderNativeLease:=0;FIntegratedHeaderNativeIncarnation:=0;
  FIntegratedHeaderNativeAttachment:=0;FIntegratedHeaderNativeDocument:=0;FIntegratedHeaderReceiptJson:='';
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
  if FIntegratedDetailRegistered then Busy('unregister integrated header','close the integrated detail owner first');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('unregister integrated header','close the integrated facet owner before this operation');
  if(FIntegratedHeaderSerial<>0)or RuneHostCallbackActive then Busy('unregister integrated header','exact header receipt cleanup owed');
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
    (Serial=FIntegratedHeaderEventSerial)and(FIntegratedHeaderSerial=0)and(Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt and(FCellClaimId=0)and not FCellClaimBlocked and
    (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not FTransition and not FRunning and
    ((FManagedMenus=nil)or not FManagedMenus.Active)and((FRibbonSources=nil)or not FRibbonSources.Active)and not TreePageBusy;
  if Result then begin FIntegratedHeaderSerial:=Serial;FIntegratedHeaderReceiptJson:=FIntegratedHeaderEventJson end
end;

function TRuneHostController.ReadIntegratedHeaderRaw(const Request:string;out Reply:string):Integer;
var P,B:UTF8String;N,A:Cardinal;
begin
  Reply:='';P:=WireEncode(Request);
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
  Result:=False;Retired:=False;D:=TRuneBindingJson.Create(Reply);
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

function TRuneHostController.DrainIgnoredHeaders:Boolean;
var Receipt,Reply,Phase:string;D:TRuneBindingJson;T,V:TRuneJsonValue;I:Integer;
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
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)then
    if not DrainIgnoredDetails then begin Result:=False;Exit end;
  if IntegratedDetailDebt then begin Result:=False;Exit end;
  if FIntegratedHeaderDraining or(FIntegratedHeaderSerial<>0)or RuneHostCallbackActive or
     not IntegratedHeaderTransportCurrent(FIntegratedHeaderReceiver)then Exit;
  FIntegratedHeaderDraining:=True;
  try
    while Length(FIntegratedHeaderIgnored)<>0 do
    begin
      Receipt:=FIntegratedHeaderIgnored[0];
      if not ReadPhase then Exit;
      if Phase<>'terminal' then
      begin
        // Only unspent exact receipt. Read back even if its status was lost;
        // never treat a failed decline as proof, nor retry a source operation.
        HeaderStatusRaw('{"op":"decline","receipt":'+Receipt+'}');
        if not ReadPhase or(Phase<>'terminal')then Exit
      end;
      if HeaderStatusRaw('{"op":"finish","receipt":'+Receipt+',"effect":"rejected","view":"current"}')<>RUNE_OK then Exit;
      for I:=0 to High(FIntegratedHeaderIgnored)-1 do FIntegratedHeaderIgnored[I]:=FIntegratedHeaderIgnored[I+1];
      SetLength(FIntegratedHeaderIgnored,Length(FIntegratedHeaderIgnored)-1)
    end;
    Result:=True
  finally FIntegratedHeaderDraining:=False end
end;

function TRuneHostController.IntegratedHeaderTerminal(Serial:UInt64):Boolean;
var Reply,Effect,View:string;D:TRuneBindingJson;T,R,V:TRuneJsonValue;Retired:Boolean;
begin
  Result:=False;
  if(FIntegratedHeaderReceiptJson='')or(Serial=0)or not FIntegratedHeaderNativeBound then Exit;
  if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)then
    if not DrainIgnoredDetails then Exit;
  if IntegratedDetailDebt then Exit;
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
      if not DrainIgnoredHeaders or not DrainIgnoredFacets then
        if Assigned(FErrorSignal)then FErrorSignal(Self)
    except
      try Capture(FIntegratedHeaderNode,'ignored integrated header/facet settlement',ExceptObject)except FlagFailure end
    end
  end
end;

function TRuneHostController.IntegratedHeaderRead(Receiver:TComponent;const Request:string):string;
var D:TRuneBindingJson;V:TRuneJsonValue;Retired:Boolean;
  function NullField(const Name:string):Boolean;
  var N:TRuneJsonValue;
  begin N:=D.Root.Field(Name);Result:=(N<>nil)and(N.Kind=jkNull) end;
  function FalseField(const Name:string):Boolean;
  var N:TRuneJsonValue;
  begin N:=D.Root.Field(Name);Result:=(N<>nil)and(N.Kind=jkBoolean)and(N.Text='false') end;
begin
  OwnerOnly('read integrated header');
  if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated header','owner turn required');
  D:=TRuneBindingJson.Create(Request);
  try
    V:=D.Root.Field('op');
    if(V<>nil)and(V.Kind=jkString)and((V.Text='detail')or(V.Text='facet'))then
      raise ERuneProtocolError.Create('Use the dedicated registered integrated read transport');
  finally D.Free end;
  CheckRune('read integrated header',ReadIntegratedHeaderRaw(Request,Result));
  D:=TRuneBindingJson.Create(Result);
  try
    if D.Root.Field('scope')<>nil then
    begin
      if not MatchIntegratedHeaderScope(Result,True,Retired)then raise ERuneProtocolError.Create('Integrated header native scope changed');
      V:=D.Root.Field('actual');
      // Only exact observed native readback can prove an attempted install
      // did not publish. Once any pair/publication was observed, never learn
      // provisional status again or infer retirement from missing get.
      if((V<>nil)and(V.Kind<>jkNull))or
        ((D.Root.Field('publication')<>nil)and(D.Root.Field('publication').Kind<>jkNull))then
        FIntegratedHeaderPairObserved:=True;
      FIntegratedHeaderProvisionalProof:=not FIntegratedHeaderPairObserved and not Retired and
        NullField('actual')and NullField('publication')and NullField('transaction')and
        NullField('header')and NullField('body_value')and FalseField('source_uncertain')and
        FalseField('presented')and FalseField('enabled');
      if not FIntegratedHeaderProvisionalProof then FIntegratedHeaderAbortAttempted:=False;
      if FIntegratedHeaderPairObserved or not FIntegratedHeaderProvisionalProof then FIntegratedHeaderPairPossible:=True
    end
  finally D.Free end
end;

function TRuneHostController.IntegratedHeaderStatus(Receiver:TComponent;const Request:string):Integer;
var D:TRuneBindingJson;V:TRuneJsonValue;Retired:Boolean;
begin
  OwnerOnly('integrated header status');
  if not IntegratedHeaderTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
  D:=TRuneBindingJson.Create(Request);
  try
    V:=D.Root.Field('op');
    if(V<>nil)and(V.Kind=jkString)and((V.Text='detail')or(V.Text='facet'))then Exit(RUNE_BAD_ARGUMENT);
    if(FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0)and not DrainIgnoredDetails then Exit(RUNE_BUSY);
    if IntegratedDetailDebt then Exit(RUNE_BUSY);
    if(FIntegratedHeaderSerial=0)and(Length(FIntegratedHeaderIgnored)<>0)and not DrainIgnoredHeaders then Exit(RUNE_BUSY);
    if(V<>nil)and(V.Kind=jkString)then
    begin
      if FIntegratedDetailRegistered and((V.Text='retire_at')or(V.Text='retire_publication')or(V.Text='abort_registration'))then Exit(RUNE_BUSY);
      if (FIntegratedFacetRegistered or FIntegratedFacetUnknown)and
        ((V.Text='retire_at')or(V.Text='retire_publication')or(V.Text='abort_registration'))then
      begin
        // Exact root terminal cleanup may need RetireAt before local End.
        // Positive native terminal ACK first; no idle wrong-order retirement.
        if(V.Text<>'retire_at')or not FacetTerminalRetireAllowed(Request)then Exit(RUNE_BUSY)
      end;
      if(V.Text='install_at')or(V.Text='refresh_at')or(V.Text='publish_pair')then
      begin
        FIntegratedHeaderPairPossible:=True;FIntegratedHeaderProvisionalProof:=False;FIntegratedHeaderAbortAttempted:=False
      end
      else if(V.Text='abort_registration')and not FIntegratedHeaderPairObserved and
          FIntegratedHeaderProvisionalProof and MatchIntegratedHeaderScope(Request,False,Retired,True)then
        FIntegratedHeaderAbortAttempted:=True
    end
  finally D.Free end;
  Result:=HeaderStatusRaw(Request)
end;

function TRuneHostController.IntegratedDetailHeld:Boolean;
begin
  Result:=FIntegratedDetailUnknown or(FIntegratedDetailTokenJson<>'')
end;

function TRuneHostController.IntegratedDetailDebt:Boolean;
begin
  Result:=IntegratedDetailHeld or(Length(FIntegratedDetailIgnored)<>0)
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
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedDetailRegistered or IntegratedDetailDebt or
    not FIntegratedHeaderNativeBound or not FIntegratedHeaderPairObserved or
    (FIntegratedHeaderSerial<>0)or(Length(FIntegratedHeaderIgnored)<>0)or
    (FCellClaimId<>0)or FCellClaimBlocked or(FCellSourceTurnId<>0)or
    (FWindowReadTurn<>0)or(FWindowReadDebt<>0)or RuneHostCallbackActive or FTransition or FRunning or
    ((FManagedMenus<>nil)and FManagedMenus.Active)or((FRibbonSources<>nil)and FRibbonSources.Active)or TreePageBusy then
    raise ERuneProtocolError.Create('An exact idle registered root owner is required for integrated detail');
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
    (TokenJson=FIntegratedDetailEventJson)and not IntegratedDetailDebt and(FIntegratedHeaderSerial=0)and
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
        (FIntegratedHeaderSerial<>0)or(Length(FIntegratedHeaderIgnored)<>0)then Result:=RUNE_BUSY
      else Result:=RUNE_OK;
      Exit
    end;
    if ReadOnly<>(Kind='child')then Exit;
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
  if not IntegratedDetailTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated detail','owner turn required');
  CheckRune('integrated detail read admission',DetailRequestAdmission(Request,True));
  CheckRune('read integrated detail',ReadIntegratedHeaderRaw(Request,Result))
end;

function TRuneHostController.IntegratedDetailStatus(Receiver:TComponent;const Request:string):Integer;
begin
  OwnerOnly('integrated detail status');
  if not IntegratedDetailTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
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
    (TMethod(Capture).Data<>Pointer(Receiver))or FIntegratedFacetRegistered or IntegratedFacetDebt or
    not FIntegratedHeaderNativeBound or (FIntegratedHeaderSerial<>0)or(Length(FIntegratedHeaderIgnored)<>0)or IntegratedDetailDebt or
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
  if RuneHostCallbackActive or IntegratedFacetHeld or(FIntegratedHeaderSerial<>0)then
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
    (TokenJson=FIntegratedFacetEventJson)and not IntegratedFacetDebt and(FIntegratedHeaderSerial=0)and
    (Length(FIntegratedHeaderIgnored)=0)and not IntegratedDetailDebt and(FCellClaimId=0)and not FCellClaimBlocked and
    (FCellSourceTurnId=0)and(FWindowReadTurn=0)and(FWindowReadDebt=0)and not TreePageBusy;
  if Result then FIntegratedFacetTokenJson:=TokenJson
end;

function TRuneHostController.FacetRequestAdmission(const Request:string;ReadOnly:Boolean):Integer;
var D:TRuneBindingJson;Op,F,K:TRuneJsonValue;Kind:string;
  Token,Current:TRuneIntegratedFacetToken;Publication:TRuneIntegratedFacetPublicationId;
  Terminal:TRuneIntegratedFacetTerminal;Scope:TRuneIntegratedScope;RootReceipt:TRuneIntegratedReceipt;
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
  if not IntegratedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Busy('read integrated facet','owner turn required');
  CheckRune('integrated facet read admission',FacetRequestAdmission(Request,True));
  CheckRune('read integrated facet',ReadIntegratedHeaderRaw(Request,Result))
end;

function TRuneHostController.IntegratedFacetStatus(Receiver:TComponent;const Request:string):Integer;
begin
  OwnerOnly('integrated facet status');
  if not IntegratedFacetTransportCurrent(Receiver)or RuneHostCallbackActive then Exit(RUNE_BUSY);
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
begin OwnerOnly('window source guard');Result:=CallbackActive or FTransition or FRunning or(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt or TreePageBusy end;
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
  if(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt or(FIntegratedHeaderRegistered and(Id=FIntegratedHeaderNode))then Busy('patch owner cell','integrated header owns the exact pair');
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
  if FIntegratedDetailRegistered then Busy('end attach','close integrated detail owner before detaching');
  if FIntegratedFacetRegistered or IntegratedFacetDebt then Busy('end attach','close the integrated facet owner before this operation');
  if FIntegratedHeaderRegistered then Busy('end attach','close integrated header owner before detaching');
  if (NativeCallbackDepth <> 0) or (ProjectionRefreshDepth <> 0) or FRunning or TreePageBusy or
    RuneOwnerActualTurnBlocksDetach(FWindowReadTurn<>0,(FCellSourceTurnId<>0)or(FIntegratedHeaderSerial<>0)or IntegratedDetailDebt or IntegratedFacetDebt,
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
    Pending := (FPending <> nil) or FFatalPending or ((FIntegratedHeaderSerial=0)and(Length(FIntegratedHeaderIgnored)<>0))or
      ((FIntegratedDetailTokenJson='')and(Length(FIntegratedDetailIgnored)<>0))or
      ((FIntegratedFacetTokenJson='')and(Length(FIntegratedFacetIgnored)<>0))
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
