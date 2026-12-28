// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableHeaderCompanion;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}Classes,SysUtils,Math,{$ELSE}System.Classes,System.SysUtils,System.Math,{$ENDIF}
  RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneHostController;

type
  /// <summary>Owner adapter certifies an actual current native event for this exact action.
  /// No default and never invoked by a synthetic or programmatic source workflow.</summary>
  TRuneHeaderNativeWitness=function(const Event:TRuneHostEvent;const Action:TRuneHeaderAction;
    const Attachment,TreeGeneration:UInt64;out Witness:TRuneHeaderIngress):Boolean of object;
  /// <summary>Monotone owner clock in milliseconds, used only for delayed-entry scheduling.</summary>
  TRuneHeaderClock=function:UInt64 of object;
  /// <summary>Owner-defined comparison for the local checklist labels, not a row comparator.</summary>
  TRuneHeaderCaptionCompare=function(const A,B:TRuneHeaderColumn):Integer of object;
  /// <summary>Result of a later owner turn. PaneDetached offers a one-use local
  /// layout request; RebuildDetached is the existing ordinary settings rebuild.</summary>
  TRuneHeaderCompanionTurn=(rhctIdle,rhctWait,rhctRebuildDetached,rhctRetired,rhctPaneDetached);
  /// <summary>Local visual mode, not a native Drawn or input-eligibility receipt.</summary>
  TRuneHeaderPaneMode=(rhpmCollapsed,rhpmExpanded);
  /// <summary>Read-only expected identity for one explicit semantic local
  /// pane request. Private fields are minted only by the companion. This is
  /// not a native or owner authority witness, nor a rendered-state assertion.</summary>
  TRuneHeaderProgrammaticPaneTarget=record
  private
    FViewScope,FAttachment,FGeneration,FReceiverSerial,FEpoch,FLastPaneToken:UInt64;
    FMode:TRuneHeaderPaneMode;
    FStamp:TRuneHeaderStamp;
    function Matches(const Other:TRuneHeaderProgrammaticPaneTarget):Boolean;
  public
    /// <summary>Expected source header controller attachment; this value alone does not authorize a request.</summary>
    property Attachment:UInt64 read FAttachment;
    /// <summary>Expected generation of the dedicated header document.</summary>
    property Generation:UInt64 read FGeneration;
    /// <summary>Expected immutable header receiver serial.</summary>
    property ReceiverSerial:UInt64 read FReceiverSerial;
    /// <summary>Local programmatic pane target epoch; an invalidated epoch cannot identify the current target.</summary>
    property Epoch:UInt64 read FEpoch;
    /// <summary>Committed local pane mode when this expected target was captured.</summary>
    property Mode:TRuneHeaderPaneMode read FMode;
    /// <summary>Expected detached owner header stamp, not a native Drawn receipt.</summary>
    property OwnerStamp:TRuneHeaderStamp read FStamp;
  end;
  /// <summary>Queued means a deferred layout request only. AlreadyCurrent
  /// means the live owner independently certified the same current mode.
  /// Neither is a physical click, a source commit, or a fresh Drawn result.</summary>
  TRuneHeaderProgrammaticPaneResult=(rhprRejected,rhprAlreadyCurrent,rhprQueued);
  /// <summary>Explicit, default-off owner certification on the owner UI turn,
  /// outside native callbacks. Read-only: prove current clean owner, actual
  /// attached visible header/body and current Drawn, no unresolved edit/input,
  /// modal or other action; mint a distinct monotone rhoExplicitProgrammatic
  /// witness. Never focus, dispatch, change source or pump messages.</summary>
  TRuneHeaderProgrammaticPaneWitness=function(const Target:TRuneHeaderProgrammaticPaneTarget;
    Requested:TRuneHeaderPaneMode;out Witness:TRuneHeaderIngress):Boolean of object;
  /// <summary>Post-only existing owner wake; no immediate Pump, source call,
  /// nested message loop or focus change. Same weakly live owner as witness.</summary>
  TRuneHeaderProgrammaticPaneWake=procedure of object;
  /// <summary>Separate explicit local Settings intent for an exact eligible
  /// visible column. The same-mode case is a fresh header rebuild, not a
  /// native toggle or a business action.</summary>
  TRuneHeaderPaneIntent=(rhpiMode,rhpiColumnSettings);
  /// <summary>Default-off column-specific owner witness on a later owner turn.
  /// Certify/consume the exact completed local column command independently
  /// of the header target; no focus, source action, pumping or native callback.
  /// Return its own monotone explicit-programmatic ingress, not a native hit.</summary>
  TRuneHeaderProgrammaticColumnWitness=function(const Target:TRuneHeaderProgrammaticPaneTarget;
    const Column:TRuneTableKey;out Witness:TRuneHeaderIngress):Boolean of object;
  /// <summary>Owner proof phase: exact old scope, fresh new header/body Drawn,
  /// or fresh unchanged old-mode scope before any placement effect.</summary>
  TRuneHeaderPanePhase=(rhppBeforeDetach,rhppFreshDrawn,rhppCancelFreshOld);
  /// <summary>Single-use local layout identity bound to the exact claimed
  /// receiver, header attachment, source stamp and separately certified origin. Not a source
  /// action, business receipt, proof of a body hit, or layout completion.</summary>
  TRuneHeaderPaneRequest=record
  private
    FToken,FAttachment,FTreeGeneration,FReceiverSerial:UInt64;
    FFromMode,FToMode:TRuneHeaderPaneMode;
    FIntent:TRuneHeaderPaneIntent;
    FColumn:TRuneTableKey;
    FOwnerStamp:TRuneHeaderStamp;
    FIngress:TRuneHeaderIngress;
    function Matches(const Other:TRuneHeaderPaneRequest):Boolean;
  public
    /// <summary>Exact nonrecycled local request serial.</summary>
    property Token:UInt64 read FToken;
    /// <summary>Exact source header controller attachment at capture.</summary>
    property Attachment:UInt64 read FAttachment;
    /// <summary>Exact old dedicated header document generation.</summary>
    property TreeGeneration:UInt64 read FTreeGeneration;
    /// <summary>Exact old immutable claimed header receiver serial.</summary>
    property ReceiverSerial:UInt64 read FReceiverSerial;
    /// <summary>Committed local pane mode when the request was captured.</summary>
    property FromMode:TRuneHeaderPaneMode read FFromMode;
    /// <summary>Requested opposite local visual mode.</summary>
    property ToMode:TRuneHeaderPaneMode read FToMode;
    /// <summary>Mode-only or explicit column Settings. The latter may keep
    /// the same expanded mode and geometry but still needs fresh Drawn.</summary>
    property Intent:TRuneHeaderPaneIntent read FIntent;
    /// <summary>Exact source typed column key for Settings; invalid for mode-only.</summary>
    property Column:TRuneTableKey read FColumn;
    /// <summary>Exact detached owner settings stamp at capture.</summary>
    property OwnerStamp:TRuneHeaderStamp read FOwnerStamp;
    /// <summary>Exact owner-certified native or explicit programmatic ingress; origins never interchangeable.</summary>
    property Ingress:TRuneHeaderIngress read FIngress;
  end;
  /// <summary>Certify this exact genuine current native button event only.
  /// Programmatic origin is not eligible. No placement, source effect or focus
  /// change may occur here; use an exact current cached frame witness if native
  /// dispatch prohibits querying Drawn directly.</summary>
  TRuneHeaderPaneWitness=function(const Event:TRuneHostEvent;const Requested:TRuneHeaderPaneMode;
    const Attachment,TreeGeneration:UInt64;out Witness:TRuneHeaderIngress):Boolean of object;
  /// <summary>Source-read-only owner validation of the exact local request.
  /// Before detaching, prove the same live source/model and actual old native
  /// owner, attachment, geometry and eligibility. For fresh or cancelled layout
  /// prove independent header/body current scope and newer Drawn; a programmatic
  /// request must be explicitly permitted for its own origin at every phase,
  /// never be treated as a native gesture or inherit its focus/input receipt.
  /// The body's
  /// attachment is not the header ticket. May be repeated, never apply work.</summary>
  TRuneHeaderPaneValidate=function(const Request:TRuneHeaderPaneRequest;Phase:TRuneHeaderPanePhase;
    NewTreeGeneration:UInt64):Boolean of object;
  /// <summary>Internal state of the one pending local pane request; not an input permission.</summary>
  TRuneHeaderPaneState=(rhpsIdle,rhpsCaptured,rhpsOffered,rhpsTaken,rhpsCommitted,rhpsAwaitDrawn);
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
  // Neutral fixture-only numeric diagnostic surface, not a business API.
  /// <summary>Test-only counters for the strict stock edit event and state decoder path.</summary>
  TRuneHeaderEditDiagnostics=record
    Events,EventDecoded,StateDecoded,Matched:Integer;
  end;
{$ENDIF}
  /// <summary>Dedicated stock header companion; forward declaration.</summary>
  TRuneHeaderCompanion=class;
  /// <summary>Internal claimed stock control route identifiers, including separate local pane actions.</summary>
  TRuneHeaderRouteKind=(hrrColumnCheck,hrrAll,hrrNone,hrrSorted,hrrPreset,hrrSelectColumn,hrrBack,
    hrrEarlier,hrrLater,hrrFilterEdit,hrrApplyFilter,hrrCancelFilter,hrrClearFilter,hrrBlanks,hrrNonBlanks,
    hrrSearchEdit,hrrSearch,hrrPrevious,hrrNext,hrrChoiceCheck,hrrBoolTrue,hrrBoolFalse,hrrSortAsc,hrrSortDesc,hrrSortRemove,
    hrrSortEarlier,hrrSortLater,hrrSortOnlyAsc,hrrSortOnlyDesc,hrrWidthEdit,hrrSetWidth,hrrAutoFit,hrrPaneExpand,hrrPaneCollapse);
  /// <summary>Internal immutable control identifier, event kind and optional exact column key.</summary>
  TRuneHeaderRoute=record
    Id,EventKind:string;
    Kind:TRuneHeaderRouteKind;
    Key:TRuneTableKey;
  end;
  /// <summary>Internal detached claimed stock-control route roster.</summary>
  TRuneHeaderRoutes=array of TRuneHeaderRoute;
  /// <summary>Internal unambiguous supported typed entry control mode.</summary>
  TRuneHeaderTextMode=(htmNone,htmOwnerRaw,htmText,htmSigned,htmUnsigned,htmDecimal,htmDate,htmBoolean);
  // The dedicated Doc owns each immutable claim receiver after LoadClaimedTree.
  /// <summary>Internal document-owned immutable weak receiver of the exact claimed route roster.</summary>
  TRuneHeaderClaimReceiver=class(TComponent)
  private
    FCompanion:TRuneHeaderCompanion;
    FSerial,FGeneration:UInt64;
    FRoutes:TRuneHeaderRoutes;
    function Handle(const Event:TRuneHostEvent):TRuneProjectionDecision;
  protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Release the internal companion weak-notification relation.</summary>
    destructor Destroy;override;
  end;
  /// <summary>Internal ownerless weak dependency notification receiver for the companion.</summary>
  TRuneHeaderCompanionWatch=class(TComponent)
  private FCompanion:TRuneHeaderCompanion;
  protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  end;
  /// <summary>Visible existing-bridge finite header companion, noncollapsible
  /// by default. Use a dedicated Rune document,
  /// never the body or a borrowed live document. Owner detaches binding before rebuild.</summary>
  /// <remarks>Call Pump on a later owner UI turn, not a native callback. RebuildDetached
  /// needs actual binding.Close then InstallDetached and fresh binding/Drawn. The view
  /// does not allocate a native window or synthesize native input. Close only disarms
  /// view routes; enclosing owner closes binding/document and header controller explicitly.</remarks>
  TRuneHeaderCompanion=class(TComponent)
  private
    FDoc:TRuneHostController;FHeader:TRuneTableHeaderController;FAuthority:TComponent;
    FBuildingReceiver:TRuneHeaderClaimReceiver;
    FWitness:TRuneHeaderNativeWitness;FClock:TRuneHeaderClock;FCompare:TRuneHeaderCaptionCompare;FWatch:TRuneHeaderCompanionWatch;
    FThread:NativeUInt;FSerial,FGeneration,FDeadline,FLastClock:UInt64;
    FSelected:TRuneTableKey;FState:TRuneHeaderSnapshot;FPage:TRuneHeaderOptionPage;
    FSearch,FTextDraft,FWidthDraft:string;
    FOffset:UInt64;
    FEnabled,FHandling,FBuilding,FTurning,FDependencyLost,FSorted,FNeedRebuild,FReceiptPending,FTextPending,FRefreshDraft,FCompact,FSettingsView:Boolean;
    FReceipt:TRuneHeaderReceipt;
    FCollapsibleToolbar,FPaneTerminal:Boolean;
    FPaneMode:TRuneHeaderPaneMode;FPaneState:TRuneHeaderPaneState;
    FPaneToken:UInt64;FPaneRequest:TRuneHeaderPaneRequest;
    FPaneConfigAuthority:TComponent; // weak before Attach, then FAuthority owns the watch
    FPaneWitness:TRuneHeaderPaneWitness;FPaneValidate:TRuneHeaderPaneValidate;
    FProgrammaticPaneWitness:TRuneHeaderProgrammaticPaneWitness;FProgrammaticPaneWake:TRuneHeaderProgrammaticPaneWake;
    FProgrammaticColumnWitness:TRuneHeaderProgrammaticColumnWitness;
    FProgrammaticPaneScope,FProgrammaticPaneEpoch:UInt64;
    FProgrammaticPaneDraftDirty:Boolean;
    // Exact eligible filter-only draft and positive owner publication proof.
    // A proof never itself authorizes a native input or an arbitrary pane.
    FProgrammaticFilterProofScope,FProgrammaticFilterProofEpoch,FProgrammaticFilterProofAttachment,
      FProgrammaticFilterProofGeneration,FProgrammaticFilterProofSerial:UInt64;
    FProgrammaticFilterProofBefore,FProgrammaticFilterProofPublished:TRuneHeaderStamp;
    FProgrammaticFilterProofCriterion:TRuneHeaderCriterion;
    FProgrammaticFilterProofText:string;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
    FEditDiagnostics:TRuneHeaderEditDiagnostics;
{$ENDIF}
    procedure OwnerOnly;
    function SameLive(Doc:TRuneHostController;Header:TRuneTableHeaderController;Authority:TComponent):Boolean;
    function CompareLive(const A,B:TRuneHeaderColumn):Integer;
    procedure SetCompact(Value:Boolean);
    procedure SetCollapsibleToolbar(Value:Boolean);
    procedure ClearPaneConfiguration;
    function PaneClosedForConfig:Boolean;
    function PaneSourceCurrent:Boolean;
    function PaneOldCurrent(RequireAttached:Boolean):Boolean;
    function PaneNewCurrent:Boolean;
    function ValidatePane(Phase:TRuneHeaderPanePhase):Boolean;
    function CapturePane(const Event:TRuneHostEvent;Requested:TRuneHeaderPaneMode):Boolean;
    function ProgrammaticPaneDraftClean:Boolean;
    procedure InvalidateProgrammaticPaneTarget(ActualEditorDraft:Boolean);
    procedure RejectCurrentProgrammaticDraft;
    procedure ForgetProgrammaticFilterProof;
    function CanTrackProgrammaticFilterDraft:Boolean;
    procedure RememberProgrammaticFilterProof(const Action:TRuneHeaderAction);
    function ProgrammaticFilterProofCurrent:Boolean;
    procedure CompleteProgrammaticFilterRebuild;
    function ProgrammaticPaneCurrent(const Target:TRuneHeaderProgrammaticPaneTarget;Epoch:UInt64):Boolean;
    function FilterColumnIndex(const Column:TRuneTableKey):Integer;
    function ColumnSettingsIntentCurrent(const Request:TRuneHeaderPaneRequest):Boolean;
    procedure SelectDetachedSettingsColumn(const Request:TRuneHeaderPaneRequest);
    function ColumnSettingsLocalMatches(const Request:TRuneHeaderPaneRequest):Boolean;
    function ColumnSettingsInstalled(const Request:TRuneHeaderPaneRequest):Boolean;
    procedure ClearPane;
    procedure DependencyLost(AComponent:TComponent);
    procedure CancelPending;
    function RouteEvent(Receiver:TRuneHeaderClaimReceiver;const Event:TRuneHostEvent):TRuneProjectionDecision;
    function TextAction(out Action:TRuneHeaderAction):Boolean;
    function CaptureAction(const Event:TRuneHostEvent;const Action:TRuneHeaderAction;Delay:Cardinal):Boolean;
    function BuildTree(out Routes:TRuneHeaderRoutes;out Claims:TRuneRouteKeys):string;
  public
    /// <summary>Create the companion and its ownerless weak notification receiver on the UI thread.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Release the weak receiver after exact companion close and pane settlement.</summary>
    destructor Destroy;override;
    /// <summary>Reject destruction during callback, deferred turn, live attachment or unsettled layout.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Borrow the exact detached dedicated document, active header controller and live owner Authority.</summary>
    procedure Attach(Doc:TRuneHostController;Header:TRuneTableHeaderController;Authority:TComponent;
      Witness:TRuneHeaderNativeWitness;Clock:TRuneHeaderClock;Compare:TRuneHeaderCaptionCompare);
    /// <summary>Build stock controls into a genuinely detached dedicated doc.
    /// In opt-in collapsed mode the tree contains only the toolbar action and
    /// no detached choice-page read. Rebind after installing; an outstanding
    /// pane transition remains disarmed until ConfirmPaneDrawn.</summary>
    procedure InstallDetached;
    /// <summary>Opt in while explicitly closed, before Attach; initial mode
    /// is collapsed. Both callbacks must belong to the same independently
    /// live, weakly watched Authority as ordinary native Witness.</summary>
    procedure ConfigureCollapsibleToolbar(Authority:TComponent;Witness:TRuneHeaderPaneWitness;Validate:TRuneHeaderPaneValidate);
    /// <summary>Optional semantic local pane entry. Configure only after
    /// ConfigureCollapsibleToolbar, while explicitly closed, using the same
    /// weakly watched authority. Existing pane validation must recognize and
    /// explicitly admit the programmatic origin; default is off.</summary>
    procedure ConfigureProgrammaticPane(Authority:TComponent;Witness:TRuneHeaderProgrammaticPaneWitness;Wake:TRuneHeaderProgrammaticPaneWake);
    /// <summary>Read an expected local target only, with no owner call, native
    /// action, data values or focus change. Request separately certifies actual
    /// source/Drawn/owner current state.</summary>
    function TryReadProgrammaticPane(out Target:TRuneHeaderProgrammaticPaneTarget):Boolean;
    /// <summary>Read-only diagnostic for an opt-in profile held by a real
    /// validated local editor draft. No draft text, mutation or authority.</summary>
    function ProgrammaticPaneDraftHeld:Boolean;
    /// <summary>One exact expected-target attempt on the owner UI turn. Retire
    /// that target epoch before any owner call. Queue only the existing local
    /// layout transition; never fabricate native callbacks or user input.</summary>
    function RequestProgrammaticPane(const Target:TRuneHeaderProgrammaticPaneTarget;
      Requested:TRuneHeaderPaneMode;out Request:TRuneHeaderPaneRequest):TRuneHeaderProgrammaticPaneResult;
    /// <summary>Optional exact-column local Settings profile, off by default.
    /// While explicitly closed, opt into Compact and the existing programmatic
    /// pane first; supply a separate column-specific method of the same weak
    /// authority. Its body command must already be terminal before requesting.</summary>
    procedure ConfigureProgrammaticColumnSettings(Authority:TComponent;Witness:TRuneHeaderProgrammaticColumnWitness);
    /// <summary>Request the current typed column Settings with one exact target
    /// attempt, without a synthetic header event, source receipt or business
    /// action. Both collapsed and already-expanded requests use the existing
    /// deferred pane lifecycle. Only after actual detached placement is the
    /// selected key changed; same-mode owner proof must retain geometry.</summary>
    function RequestProgrammaticColumnSettings(const Target:TRuneHeaderProgrammaticPaneTarget;
      const Column:TRuneTableKey;out Request:TRuneHeaderPaneRequest):TRuneHeaderProgrammaticPaneResult;
    /// <summary>False by default; disabling while closed clears pane callbacks.
    /// Configure the exact owner witnesses before attaching an enabled toolbar.</summary>
    property CollapsibleToolbar:Boolean read FCollapsibleToolbar write SetCollapsibleToolbar;
    /// <summary>Current local mode; not an actual native readiness claim.</summary>
    property PaneMode:TRuneHeaderPaneMode read FPaneMode;
    /// <summary>Read the current local identity for exact cleanup or later
    /// retry of that same offered take only. Does not authorize placement.</summary>
    function TryReadPaneRequest(out Request:TRuneHeaderPaneRequest):Boolean;
    /// <summary>Reattest and take the offered request once on a later current
    /// owner turn outside native dispatch. False does not create a new offer.</summary>
    function TryTakePaneRequest(out Request:TRuneHeaderPaneRequest):Boolean;
    /// <summary>After exact header detachment and verified actual host placement,
    /// commit local mode, then InstallDetached and bind a fresh current header.
    /// Keep the body input independently disarmed and the source attachment
    /// intact until exact fresh confirmation; no provider action is needed.</summary>
    procedure CommitPaneDetached(const Request:TRuneHeaderPaneRequest);
    /// <summary>Before actual detachment or placement only. Requires unchanged
    /// old binding/geometry and independently fresh old-mode header/body scope
    /// and Drawn, not an old input receipt. Denial leaves the request disarmed.</summary>
    procedure CancelPaneRequest(const Request:TRuneHeaderPaneRequest);
    /// <summary>Reopen local routes only after exact new generation and owner
    /// proof of independently fresh current header/body Drawn. Preserve exact
    /// body source/model identity and version (owner-cell data/source epochs);
    /// new geometry, scope and focus can differ. This never enables the
    /// body's separate native input gate or grants a body hit.</summary>
    function ConfirmPaneDrawn(const Request:TRuneHeaderPaneRequest):Boolean;
    /// <summary>Explicit terminal cleanup only: enclosing owner has settled its
    /// placement, disarmed body and detached header. Never reopens routes.</summary>
    procedure RetirePaneDetached(const Request:TRuneHeaderPaneRequest);
    /// <summary>Run on a later owner UI turn outside native dispatch. A pane
    /// offer is returned once and is not a provider receipt or source effect.</summary>
    function Pump:TRuneHeaderCompanionTurn;
    /// <summary>Disarm view routes and weak callbacks after the exact outstanding
    /// pane request settles. An unresolved request must not be destroyed.</summary>
    procedure Close;
    /// <summary>Pending deferred work indicator, not input permission. A taken
    /// or already offered pane can require owner progress even when false.</summary>
    function NeedsTurn:Boolean;
    /// <summary>One-column Settings/Back workflow for narrow owner panel; set before Attach.</summary>
    property Compact:Boolean read FCompact write SetCompact;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
    /// <summary>Named test-only counters, never a business or physical acceptance receipt.</summary>
    property EditDiagnostics:TRuneHeaderEditDiagnostics read FEditDiagnostics;
{$ENDIF}
  end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
/// <summary>Test-only pure strict stock edit event and state decoder assertions.</summary>
function RunRuneHeaderCompanionEditDecoderSelfTests:Integer;
/// <summary>Test-only pure pane tree, weak owner and one-use local request assertions.</summary>
function RunRuneHeaderCompanionPaneSelfTests:Integer;
/// <summary>Test-only programmatic target identity and default-off weak configuration.</summary>
function RunRuneHeaderProgrammaticPaneSelfTests:Integer;
/// <summary>Test-only pure column Settings intent, eligibility and detached local selection assertions.</summary>
function RunRuneHeaderProgrammaticColumnSettingsSelfTests:Integer;
/// <summary>Test-only exact owner-published filter draft settlement and negative lifecycle.</summary>
function RunRuneHeaderProgrammaticFilterSettlementSelfTests:Integer;
{$ENDIF}
implementation
{$IF DEFINED(MSWINDOWS)}uses {$IFDEF FPC}Windows,{$ELSE}Winapi.Windows,{$ENDIF}RuneBindingJson,RuneErrors;
{$ELSE}uses RuneBindingJson,RuneErrors;{$ENDIF}
function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;
procedure Bad(const S:string);begin raise ERuneHeaderError.Create('Header companion: '+S) end;
function B(Value:Boolean):string;begin if Value then Result:='true' else Result:='false' end;
function TRuneHeaderProgrammaticPaneTarget.Matches(const Other:TRuneHeaderProgrammaticPaneTarget):Boolean;
begin
  Result:=(FViewScope<>0) and (FViewScope=Other.FViewScope) and (FEpoch<>0) and (FEpoch=Other.FEpoch) and (FAttachment<>0) and
    (FAttachment=Other.FAttachment) and (FGeneration<>0) and (FGeneration=Other.FGeneration) and
    (FReceiverSerial<>0) and (FReceiverSerial=Other.FReceiverSerial) and
    (FLastPaneToken=Other.FLastPaneToken) and (FMode=Other.FMode) and FStamp.Matches(Other.FStamp)
end;
function TRuneHeaderPaneRequest.Matches(const Other:TRuneHeaderPaneRequest):Boolean;
begin
  Result:=(FToken<>0) and (FToken=Other.FToken) and (FAttachment=Other.FAttachment) and
    (FTreeGeneration=Other.FTreeGeneration) and (FReceiverSerial=Other.FReceiverSerial) and
    (FFromMode=Other.FFromMode) and (FToMode=Other.FToMode) and (FIntent=Other.FIntent) and
    FColumn.Matches(Other.FColumn) and FOwnerStamp.Matches(Other.FOwnerStamp) and
    (FIngress.Origin=Other.FIngress.Origin) and (FIngress.Attachment=Other.FIngress.Attachment) and
    (FIngress.Scope=Other.FIngress.Scope) and (FIngress.Generation=Other.FIngress.Generation) and
    (FIngress.Serial=Other.FIngress.Serial)
end;
function TextMode(const Col:TRuneHeaderColumn):TRuneHeaderTextMode;
var Kinds:TRuneHeaderScalarKinds;
begin
  Result:=htmNone;if not (rhcFilter in Col.Capabilities) then Exit;
  if (rhoOwnerRaw in Col.Operators) and (rhsText in Col.ValueKinds) then Exit(htmOwnerRaw);
  if not (rhoEqual in Col.Operators) then Exit;
  // A single unambiguous literal kind. Null and opaque/exact binary tokens
  // are separate typed value choice/operator capabilities, never caption parsing.
  Kinds:=Col.ValueKinds-[rhsNull];
  if Kinds=[rhsText] then Result:=htmText
  else if Kinds=[rhsSigned] then Result:=htmSigned
  else if Kinds=[rhsUnsigned] then Result:=htmUnsigned
  else if Kinds=[rhsDecimal] then Result:=htmDecimal
  else if Kinds=[rhsDate] then Result:=htmDate
  else if Kinds=[rhsBoolean] then Result:=htmBoolean
end;
function ModeCaption(M:TRuneHeaderTextMode):string;
begin
  case M of
    htmOwnerRaw:Result:='Owner input grammar';
    htmText:Result:='Text';
    htmSigned:Result:='Signed 64-bit integer';
    htmUnsigned:Result:='Unsigned 64-bit integer';
    htmDecimal:Result:='Exact decimal';
    htmDate:Result:='Date YYYY-MM-DD';
    htmBoolean:Result:='Boolean';
  else Result:='Choose typed values or owner operation' end
end;
function ExactUnsigned(const S:string;AllowMinus:Boolean;out Negative:Boolean;out N:UInt64):Boolean;
var I,First:Integer;Digit:Cardinal;
begin
  Result:=False;N:=0;Negative:=False;First:=1;
  if (Length(S)=0) or (Length(S)>21) then Exit;
  if S[1]='-' then begin if not AllowMinus then Exit;Negative:=True;First:=2 end;
  if First>Length(S) then Exit;
  if (S[First]='0') and (First<Length(S)) then Exit;
  for I:=First to Length(S) do begin
    if (S[I]<'0') or (S[I]>'9') then Exit;
    Digit:=Ord(S[I])-Ord('0');
    if N>(High(UInt64)-Digit) div 10 then Exit;
    N:=N*10+Digit
  end;
  if Negative and (N=0) then Exit;Result:=True
end;

function CheckedPayload(const Payload:string;out Value:Boolean):Boolean;
var J:TRuneBindingJson;F:TRuneJsonValue;
begin
  Result:=False;Value:=False;J:=TRuneBindingJson.Create(Payload);
  try
    if (J.Root.Kind<>jkObject) or (J.Root.Count<>1) then Exit;
    F:=J.Root.Field('checked');if (F=nil) or (F.Kind<>jkBoolean) then Exit;
    Value:=F.Text='true';Result:=True
  finally J.Free end
end;
function EditScalarCount(const Text:string;out Count:UInt64):Boolean;
var I,U,V:Integer;
begin
  Count:=0;Result:=False;
  if Length(Text)>RuneHeaderMaxText then Exit;
  I:=1;while I<=Length(Text) do begin
    U:=Ord(Text[I]);Inc(I);
    if (U>=$D800) and (U<=$DBFF) then begin
      if I>Length(Text) then Exit;
      V:=Ord(Text[I]);if (V<$DC00) or (V>$DFFF) then Exit;Inc(I)
    end else if (U>=$DC00) and (U<=$DFFF) then Exit;
    Inc(Count)
  end;
  Result:=True
end;
function EditPayloadCore(N:TRuneJsonValue;out Value:string;out Rev,Caret:UInt64):Boolean;
var F:TRuneJsonValue;Count:UInt64;
begin
  Result:=False;Value:='';Rev:=0;Caret:=0;
  if (N=nil) or (N.Kind<>jkObject) then Exit;
  F:=N.Field('text');if (F=nil) or (F.Kind<>jkString) then Exit;
  Value:=F.Text;if not EditScalarCount(Value,Count) then Exit;
  Rev:=RuneBindingUInt(N.Field('rev'));Caret:=RuneBindingUInt(N.Field('caret'));
  Result:=(Rev<>High(UInt64)) and (Caret<=Count)
end;
function ReadEditEventPayload(const Payload:string;out Value:string;out Rev,Caret:UInt64):Boolean;
var J:TRuneBindingJson;
begin
  Result:=False;Value:='';Rev:=0;Caret:=0;
  try
    J:=TRuneBindingJson.Create(Payload);
    try
      // Exact native EditChangePayload: rev, text, Unicode-scalar caret.
      if (J.Root.Kind<>jkObject) or (J.Root.Count<>3) then Exit;
      Result:=EditPayloadCore(J.Root,Value,Rev,Caret) and (Rev<>0)
    finally J.Free end
  except on ERuneProtocolError do Result:=False end
end;
function ReadEditStatePayload(const Payload:string;out Value:string;out Rev,Caret:UInt64;out HasError:Boolean):Boolean;
var J:TRuneBindingJson;ErrorField:TRuneJsonValue;
begin
  Result:=False;Value:='';Rev:=0;Caret:=0;HasError:=False;
  try
    J:=TRuneBindingJson.Create(Payload);
    try
      // Exact authoritative edit get: rev, text, scalar caret, nullable error.
      if (J.Root.Kind<>jkObject) or (J.Root.Count<>4) then Exit;
      ErrorField:=J.Root.Field('error');if ErrorField=nil then Exit;
      if ErrorField.Kind=jkString then HasError:=True
      else if ErrorField.Kind<>jkNull then Exit;
      Result:=EditPayloadCore(J.Root,Value,Rev,Caret)
    finally J.Free end
  except on ERuneProtocolError do Result:=False end
end;
function CurrentEditMatches(const EventText,CurrentText:string;EventRev,CurrentRev,EventCaret,CurrentCaret:UInt64;
  HasError:Boolean):Boolean;
begin
  // A genuine local edit clears its error in the worker before emitting.
  // A subsequent owner/error change must not be admitted as the captured edit.
  Result:=not HasError and (EventRev=CurrentRev) and (EventCaret=CurrentCaret) and (EventText=CurrentText)
end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
function RunRuneHeaderCompanionEditDecoderSelfTests:Integer;
const E='{"rev":1,"text":"Alpha","caret":5}';
  S='{"rev":1,"text":"Alpha","caret":5,"error":null}';
var T,U:string;R,Q,C,D:UInt64;Error:Boolean;Passed:Integer;
  procedure Check(OK:Boolean);
  begin if not OK then Bad('neutral edit decoder selftest '+IntToStr(Passed+1));Inc(Passed) end;
begin
  Passed:=0;
  Check(ReadEditEventPayload(E,T,R,C) and (T='Alpha') and (R=1) and (C=5));
  Check(ReadEditStatePayload(S,U,Q,D,Error) and not Error and CurrentEditMatches(T,U,R,Q,C,D,Error));
  Check(not ReadEditEventPayload(S,T,R,C));
  Check(not ReadEditStatePayload(E,U,Q,D,Error));
  Check(ReadEditStatePayload('{"rev":1,"text":"Alpha","caret":5,"error":"owner error"}',U,Q,D,Error) and Error);
  Check(not CurrentEditMatches('Alpha',U,1,Q,5,D,Error));
  Check(not ReadEditStatePayload('{"rev":1,"text":"Alpha","caret":5,"error":1}',U,Q,D,Error));
  Check(not ReadEditEventPayload('{"rev":1.0,"text":"Alpha","caret":5}',T,R,C));
  Check(not ReadEditEventPayload('{"rev":0,"text":"Alpha","caret":5}',T,R,C));
  Check(ReadEditEventPayload('{"rev":9007199254740993,"text":"A'+#92+'uD83D'+#92+'uDE00","caret":2}',T,R,C) and
    (R=UInt64(9007199254740993)) and (Length(T)=3) and (C=2));
  Check(not ReadEditEventPayload('{"rev":1,"text":"A'+#92+'uD83D'+#92+'uDE00","caret":3}',T,R,C));
  Check(not ReadEditEventPayload('{"rev":1,"text":"A'+#92+'uD83D","caret":1}',T,R,C));
  Check(not ReadEditEventPayload('{"rev":18446744073709551615,"text":"","caret":0}',T,R,C));
  Check(not ReadEditEventPayload('{"rev":1,"text":"Alpha","caret":5,"extra":0}',T,R,C));
  Check(not CurrentEditMatches('Alpha','Alpha',1,2,5,5,False));
  Check(not CurrentEditMatches('Alpha','Beta',1,1,5,5,False));
  Check(not CurrentEditMatches('Alpha','Alpha',1,1,5,4,False));
  Result:=Passed
end;
{$ENDIF}
function PressPayload(const Payload:string):Boolean;
var J:TRuneBindingJson;
begin J:=TRuneBindingJson.Create(Payload);try Result:=(J.Root.Kind=jkObject) and (J.Root.Count=0) finally J.Free end end;
procedure TRuneHeaderClaimReceiver.Notification(AComponent:TComponent;Operation:TOperation);
begin if (Operation=opRemove) and (AComponent=FCompanion) then FCompanion:=nil;inherited end;
destructor TRuneHeaderClaimReceiver.Destroy;
begin if FCompanion<>nil then FCompanion.RemoveFreeNotification(Self);inherited end;
function TRuneHeaderClaimReceiver.Handle(const Event:TRuneHostEvent):TRuneProjectionDecision;
begin
  Result:=rpdRejected;if FCompanion<>nil then Result:=FCompanion.RouteEvent(Self,Event)
end;
procedure TRuneHeaderCompanionWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin if (Operation=opRemove) and (FCompanion<>nil) then FCompanion.DependencyLost(AComponent);inherited end;
constructor TRuneHeaderCompanion.Create(AOwner:TComponent);
begin
  FThread:=ThreadNow;inherited Create(AOwner);FProgrammaticPaneEpoch:=1;FWatch:=TRuneHeaderCompanionWatch.Create(nil);FWatch.FCompanion:=Self
end;
procedure TRuneHeaderCompanion.OwnerOnly;
begin if FThread<>ThreadNow then Bad('owner thread required') end;
function TRuneHeaderCompanion.SameLive(Doc:TRuneHostController;Header:TRuneTableHeaderController;Authority:TComponent):Boolean;
begin Result:=(Doc<>nil) and (Header<>nil) and (Authority<>nil) and (FDoc=Doc) and (FHeader=Header) and
  (FAuthority=Authority) and not FDependencyLost and not (csDestroying in ComponentState) and
  not (csDestroying in Doc.ComponentState) and not (csDestroying in Header.ComponentState) and
  not (csDestroying in Authority.ComponentState) end;
function TRuneHeaderCompanion.CompareLive(const A,B:TRuneHeaderColumn):Integer;
var D:TRuneHostController;H:TRuneTableHeaderController;X:TComponent;
begin
  D:=FDoc;H:=FHeader;X:=FAuthority;
  if not SameLive(D,H,X) or not Assigned(FCompare) then Bad('owner lost before checklist sort');
  Result:=FCompare(A,B);
  if not SameLive(D,H,X) then Bad('owner lost during checklist sort')
end;
procedure TRuneHeaderCompanion.SetCompact(Value:Boolean);
begin OwnerOnly;if (FDoc<>nil) or FHandling or FBuilding or FTurning then Bad('set compact layout before attaching');FCompact:=Value end;
function TRuneHeaderCompanion.PaneClosedForConfig:Boolean;
begin
  Result:=(FDoc=nil) and (FHeader=nil) and (FAuthority=nil) and (FBuildingReceiver=nil) and
    not FHandling and not FBuilding and not FTurning and not FEnabled and not FNeedRebuild and
    not FReceiptPending and not FDependencyLost and (FPaneState=rhpsIdle) and
    not FPaneTerminal and not (csDestroying in ComponentState)
end;
procedure TRuneHeaderCompanion.ClearPaneConfiguration;
begin
  if FPaneConfigAuthority<>nil then FPaneConfigAuthority.RemoveFreeNotification(FWatch);
  FPaneConfigAuthority:=nil;FPaneWitness:=nil;FPaneValidate:=nil;FProgrammaticPaneWitness:=nil;FProgrammaticPaneWake:=nil;FProgrammaticColumnWitness:=nil;FProgrammaticPaneScope:=0;FProgrammaticPaneDraftDirty:=False;
  ForgetProgrammaticFilterProof
end;
procedure TRuneHeaderCompanion.SetCollapsibleToolbar(Value:Boolean);
begin OwnerOnly;if not PaneClosedForConfig then Bad('configure toolbar while explicitly closed');
  if not Value then ClearPaneConfiguration;
  FCollapsibleToolbar:=Value;FPaneMode:=rhpmCollapsed end;
procedure TRuneHeaderCompanion.ConfigureCollapsibleToolbar(Authority:TComponent;Witness:TRuneHeaderPaneWitness;Validate:TRuneHeaderPaneValidate);
begin
  OwnerOnly;if not PaneClosedForConfig or (Authority=nil) or (Authority=Self) or
    (csDestroying in Authority.ComponentState) or not Assigned(Witness) or not Assigned(Validate) or
    (TMethod(Witness).Data<>Pointer(Authority)) or (TMethod(Validate).Data<>Pointer(Authority)) then
    Bad('closed toolbar and exact live owner methods required');
  ClearPaneConfiguration;
  FPaneConfigAuthority:=Authority;Authority.FreeNotification(FWatch);
  FPaneWitness:=Witness;FPaneValidate:=Validate;FCollapsibleToolbar:=True;FPaneMode:=rhpmCollapsed
end;
procedure TRuneHeaderCompanion.ConfigureProgrammaticPane(Authority:TComponent;Witness:TRuneHeaderProgrammaticPaneWitness;Wake:TRuneHeaderProgrammaticPaneWake);
begin
  OwnerOnly;
  if not PaneClosedForConfig or not FCollapsibleToolbar or (Authority=nil) or
    (FPaneConfigAuthority<>Authority) or (csDestroying in Authority.ComponentState) or
    not Assigned(Witness) or (TMethod(Witness).Data<>Pointer(Authority)) or
    not Assigned(Wake) or (TMethod(Wake).Data<>Pointer(Authority)) then
    Bad('closed same live pane authority required for programmatic opt-in');
  FProgrammaticPaneWitness:=Witness;FProgrammaticPaneWake:=Wake;FProgrammaticColumnWitness:=nil
end;
procedure TRuneHeaderCompanion.ConfigureProgrammaticColumnSettings(Authority:TComponent;Witness:TRuneHeaderProgrammaticColumnWitness);
begin
  OwnerOnly;
  if not PaneClosedForConfig or not FCompact or not FCollapsibleToolbar or (Authority=nil) or
    (FPaneConfigAuthority<>Authority) or (csDestroying in Authority.ComponentState) or
    not Assigned(FProgrammaticPaneWitness) or not Assigned(FProgrammaticPaneWake) or
    (TMethod(FProgrammaticPaneWitness).Data<>Pointer(Authority)) or
    (TMethod(FProgrammaticPaneWake).Data<>Pointer(Authority)) or not Assigned(Witness) or
    (TMethod(Witness).Data<>Pointer(Authority)) then Bad('closed compact same live column Settings authority required');
  FProgrammaticColumnWitness:=Witness
end;
function TRuneHeaderCompanion.ProgrammaticPaneDraftHeld:Boolean;
begin OwnerOnly;Result:=Assigned(FProgrammaticPaneWitness) and FProgrammaticPaneDraftDirty end;
function TRuneHeaderCompanion.ProgrammaticPaneDraftClean:Boolean;
begin
  Result:=Assigned(FProgrammaticPaneWitness) and Assigned(FProgrammaticPaneWake) and
    not FProgrammaticPaneDraftDirty and (FProgrammaticPaneEpoch<High(UInt64))
end;
procedure TRuneHeaderCompanion.InvalidateProgrammaticPaneTarget(ActualEditorDraft:Boolean);
begin
  // Only negative semantic authority: actual validated local/native routes
  // invalidate a prior target without replacing the existing route. An
  // editor may retain an uncommitted draft even when no receipt is pending.
  // A draft remains held unless the exact filter-only captured receipt
  // receives authoritative committed publication and a fresh exact rebuild.
  // Unrelated actions, unknown/invalid/abandoned edits and stale proofs do
  // not authorize clearing the negative draft fence.
  if not Assigned(FProgrammaticPaneWitness) then Exit;
  ForgetProgrammaticFilterProof;
  if FProgrammaticPaneEpoch<High(UInt64) then Inc(FProgrammaticPaneEpoch);
  if ActualEditorDraft then FProgrammaticPaneDraftDirty:=True
end;
procedure TRuneHeaderCompanion.RejectCurrentProgrammaticDraft;
begin
  // A recognized current native edit may already have changed the stock
  // editor before our pending/decoder/state gate refused its event. This is
  // negative authority only: retire positive proof, keep the dirty fence,
  // do not admit the edit or cancel/replay an earlier owner receipt.
  InvalidateProgrammaticPaneTarget(True)
end;
procedure TRuneHeaderCompanion.ForgetProgrammaticFilterProof;
begin
  FProgrammaticFilterProofScope:=0;FProgrammaticFilterProofEpoch:=0;
  FProgrammaticFilterProofAttachment:=0;FProgrammaticFilterProofGeneration:=0;FProgrammaticFilterProofSerial:=0;
  FProgrammaticFilterProofBefore:=Default(TRuneHeaderStamp);FProgrammaticFilterProofPublished:=Default(TRuneHeaderStamp);
  FProgrammaticFilterProofCriterion:=Default(TRuneHeaderCriterion);FProgrammaticFilterProofText:=''
end;
function TRuneHeaderCompanion.ProgrammaticFilterProofCurrent:Boolean;
begin
  Result:=Assigned(FProgrammaticColumnWitness) and FProgrammaticPaneDraftDirty and
    (FProgrammaticFilterProofScope<>0) and (FProgrammaticFilterProofScope=FProgrammaticPaneScope) and
    (FProgrammaticFilterProofEpoch=FProgrammaticPaneEpoch) and (FProgrammaticPaneEpoch<High(UInt64)) and
    SameLive(FDoc,FHeader,FAuthority) and FHeader.Active and
    not FHeader.CleanupPending and (FHeader.Attachment=FProgrammaticFilterProofAttachment) and
    (FGeneration=FProgrammaticFilterProofGeneration) and (FSerial=FProgrammaticFilterProofSerial) and
    (FDoc.Generation=FGeneration) and FState.Stamp.Matches(FProgrammaticFilterProofBefore) and
    FSelected.Matches(FProgrammaticFilterProofCriterion.Column) and (FTextDraft=FProgrammaticFilterProofText)
end;
function TRuneHeaderCompanion.CanTrackProgrammaticFilterDraft:Boolean;
begin
  // Other editor drafts, failed captures and non-filter routes never lend a
  // filter edit authority to discard them. A newer actual edit may replace
  // only the exact still-pending same-column filter receipt.
  Result:=Assigned(FProgrammaticColumnWitness) and FSelected.Valid and
    (FProgrammaticPaneScope<>0) and (FProgrammaticPaneEpoch<High(UInt64)) and
    (not FProgrammaticPaneDraftDirty or
       (FReceiptPending and FTextPending and ProgrammaticFilterProofCurrent and FHeader.Pending))
end;
procedure TRuneHeaderCompanion.RememberProgrammaticFilterProof(const Action:TRuneHeaderAction);
begin
  if not (Assigned(FProgrammaticColumnWitness) and FProgrammaticPaneDraftDirty and
    (FProgrammaticPaneScope<>0) and (FProgrammaticPaneEpoch<High(UInt64)) and
    FReceiptPending and FTextPending and SameLive(FDoc,FHeader,FAuthority) and FHeader.Pending and
    (Action.Kind=rhaApplyFilter) and FSelected.Matches(Action.Column) and
    FSelected.Matches(Action.Criterion.Column)) then Exit;
  FProgrammaticFilterProofScope:=FProgrammaticPaneScope;FProgrammaticFilterProofEpoch:=FProgrammaticPaneEpoch;
  FProgrammaticFilterProofAttachment:=FHeader.Attachment;FProgrammaticFilterProofGeneration:=FGeneration;
  FProgrammaticFilterProofSerial:=FSerial;FProgrammaticFilterProofBefore:=FState.Stamp;
  FProgrammaticFilterProofCriterion:=Action.Criterion.Clone;FProgrammaticFilterProofText:=FTextDraft
end;
function ExactSettledFilterCriterion(const State:TRuneHeaderSnapshot;const Criterion:TRuneHeaderCriterion):Boolean;
var K,I,N:Integer;
begin
  Result:=False;if not State.Stamp.Valid or not Criterion.Column.Valid then Exit;
  K:=State.ColumnIndex(Criterion.Column);
  if (K<0) or not State.Columns[K].Eligible or not State.Columns[K].Visible or
    not State.Columns[K].FilterActive or not (rhcFilter in State.Columns[K].Capabilities) then Exit;
  N:=0;for I:=0 to High(State.Criteria) do if State.Criteria[I].Column.Matches(Criterion.Column) then begin
    if not State.Criteria[I].Matches(Criterion) then Exit;
    Inc(N)
  end;
  Result:=N=1
end;
function ExactPublishedFilterSettlement(const Outcome:TRuneHeaderResult;const Before:TRuneHeaderStamp;
  const State:TRuneHeaderSnapshot;const Criterion:TRuneHeaderCriterion):Boolean;
begin
  // Dispatch only publishes Unchanged after authoritative readback matched
  // the entire old State; require the exact old stamp and typed criterion,
  // never merely an unchanged row count or owner-supplied display text.
  Result:=(Outcome.View=rhvPublished) and Before.Valid and
    (((Outcome.Effect=rheCommitted) and (State.Stamp.Source=Before.Source) and (State.Stamp.Filters>Before.Filters)) or
     ((Outcome.Effect=rheUnchanged) and State.Stamp.Matches(Before))) and
    ExactSettledFilterCriterion(State,Criterion)
end;
function ExactRebuiltFilterDraft(const Published:TRuneHeaderStamp;const State:TRuneHeaderSnapshot;
  const Criterion:TRuneHeaderCriterion;const DraftText,RebuiltText:string;
  const OldGeneration,NewGeneration,OldSerial,NewSerial:UInt64):Boolean;
begin
  Result:=Published.Valid and State.Stamp.Matches(Published) and (OldGeneration<>0) and
    (NewGeneration>OldGeneration) and (OldSerial<>0) and (NewSerial>OldSerial) and
    (DraftText=RebuiltText) and ExactSettledFilterCriterion(State,Criterion)
end;
procedure TRuneHeaderCompanion.CompleteProgrammaticFilterRebuild;
begin
  try
    if FProgrammaticFilterProofPublished.Valid and FProgrammaticPaneDraftDirty and
      Assigned(FProgrammaticColumnWitness) and (FProgrammaticFilterProofScope<>0) and
      (FProgrammaticFilterProofScope=FProgrammaticPaneScope) and (FProgrammaticFilterProofEpoch<>0) and
      (FProgrammaticFilterProofEpoch=FProgrammaticPaneEpoch) and (FProgrammaticPaneEpoch<High(UInt64)) and
      SameLive(FDoc,FHeader,FAuthority) and FHeader.Active and not FHeader.Pending and not FHeader.CleanupPending and
      (FHeader.Attachment=FProgrammaticFilterProofAttachment) and not FReceiptPending and not FTextPending and
      not FRefreshDraft and not FNeedRebuild and (FPaneState=rhpsIdle) and not FPaneTerminal and
      FSelected.Matches(FProgrammaticFilterProofCriterion.Column) and (FDoc.Generation=FGeneration) and
      FHeader.Snapshot.SameState(FState) and ExactRebuiltFilterDraft(FProgrammaticFilterProofPublished,FState,
        FProgrammaticFilterProofCriterion,FProgrammaticFilterProofText,FTextDraft,
        FProgrammaticFilterProofGeneration,FGeneration,FProgrammaticFilterProofSerial,FSerial) then
      FProgrammaticPaneDraftDirty:=False
  finally
    // A failed/unknown rebuild can never reuse an earlier positive grant.
    ForgetProgrammaticFilterProof
  end
end;
function TRuneHeaderCompanion.ProgrammaticPaneCurrent(const Target:TRuneHeaderProgrammaticPaneTarget;Epoch:UInt64):Boolean;
begin
  Result:=FCollapsibleToolbar and Assigned(FProgrammaticPaneWitness) and Assigned(FProgrammaticPaneWake) and
    not FProgrammaticPaneDraftDirty and
    SameLive(FDoc,FHeader,FAuthority) and
    (TMethod(FProgrammaticPaneWitness).Data=Pointer(FAuthority)) and (TMethod(FProgrammaticPaneWake).Data=Pointer(FAuthority)) and
    FHeader.Active and not FHeader.Pending and not FHeader.CleanupPending and
    not FHandling and not FBuilding and not FReceiptPending and not FTextPending and
    not FNeedRebuild and FEnabled and (FPaneState=rhpsIdle) and not FPaneTerminal and
    (FProgrammaticPaneScope<>0) and (Target.FViewScope=FProgrammaticPaneScope) and
    (FProgrammaticPaneEpoch=Epoch) and (Target.FAttachment<>0) and
    (FHeader.Attachment=Target.FAttachment) and (Target.FGeneration<>0) and
    (FDoc.Generation=Target.FGeneration) and (FGeneration=Target.FGeneration) and
    (Target.FReceiverSerial<>0) and (FSerial=Target.FReceiverSerial) and
    (FPaneToken=Target.FLastPaneToken) and (FPaneMode=Target.FMode) and FDoc.HasTree and FDoc.Attached and not FDoc.CallbackActive and
    Target.FStamp.Valid and Target.FStamp.Matches(FState.Stamp) and FHeader.Snapshot.SameState(FState)
end;
function TRuneHeaderCompanion.TryReadProgrammaticPane(out Target:TRuneHeaderProgrammaticPaneTarget):Boolean;
var T:TRuneHeaderProgrammaticPaneTarget;
begin
  OwnerOnly;Target:=Default(TRuneHeaderProgrammaticPaneTarget);Result:=False;
  if FTurning or not ProgrammaticPaneDraftClean or not FCollapsibleToolbar or
    not SameLive(FDoc,FHeader,FAuthority) then Exit;
  T:=Default(TRuneHeaderProgrammaticPaneTarget);T.FViewScope:=FProgrammaticPaneScope;T.FAttachment:=FHeader.Attachment;
  T.FGeneration:=FGeneration;T.FReceiverSerial:=FSerial;T.FEpoch:=FProgrammaticPaneEpoch;
  T.FLastPaneToken:=FPaneToken;T.FMode:=FPaneMode;T.FStamp:=FState.Stamp;
  if not ProgrammaticPaneCurrent(T,T.FEpoch) then Exit;
  Target:=T;Result:=True
end;
function TRuneHeaderCompanion.RequestProgrammaticPane(const Target:TRuneHeaderProgrammaticPaneTarget;
  Requested:TRuneHeaderPaneMode;out Request:TRuneHeaderPaneRequest):TRuneHeaderProgrammaticPaneResult;
var T:TRuneHeaderProgrammaticPaneTarget;W:TRuneHeaderIngress;
  D:TRuneHostController;H:TRuneTableHeaderController;A:TComponent;Epoch:UInt64;
  function Current:Boolean;
  begin Result:=SameLive(D,H,A) and ProgrammaticPaneCurrent(T,Epoch) end;
begin
  OwnerOnly;Request:=Default(TRuneHeaderPaneRequest);Result:=rhprRejected;
  if (Ord(Requested)<Ord(Low(TRuneHeaderPaneMode))) or (Ord(Requested)>Ord(High(TRuneHeaderPaneMode))) or
    not TryReadProgrammaticPane(T) or not Target.Matches(T) or (FPaneToken=High(UInt64)) then Exit;
  D:=FDoc;H:=FHeader;A:=FAuthority;
  // One exact target attempt, including veto or exception. No retry can
  // use that old target even when the source and local mode are unchanged.
  Inc(FProgrammaticPaneEpoch);Epoch:=FProgrammaticPaneEpoch;FTurning:=True;
  try
    if not Current then Exit;
    W:=Default(TRuneHeaderIngress);
    if not FProgrammaticPaneWitness(T,Requested,W) or not Current or not W.Valid or
      (W.Origin<>rhoExplicitProgrammatic) or (W.Attachment<>T.FAttachment) or
      (W.Generation<>T.FGeneration) then Exit;
    try
      if not H.ReserveProgrammaticViewIngress(W,T.FStamp) or not Current then Exit
    finally
      // A failed actual CurrentLive may have retired the controller. Close
      // local ingress and let existing NeedsTurn/Pump report retirement;
      // never leave an apparently current idle companion or retry source.
      if SameLive(D,H,A) and not H.Active then begin
        FEnabled:=False;FNeedRebuild:=True
      end
    end;
    if Requested=FPaneMode then Exit(rhprAlreadyCurrent);
    // Same existing pane settlement/take/detach/rebuild/Drawn pipeline. The
    // separately certified semantic witness is never a native event or tail.
    Inc(FPaneToken);FPaneRequest.FToken:=FPaneToken;FPaneRequest.FAttachment:=T.FAttachment;
    FPaneRequest.FTreeGeneration:=T.FGeneration;FPaneRequest.FReceiverSerial:=T.FReceiverSerial;
    FPaneRequest.FFromMode:=FPaneMode;FPaneRequest.FToMode:=Requested;
    FPaneRequest.FOwnerStamp:=T.FStamp;FPaneRequest.FIngress:=W;
    FPaneState:=rhpsCaptured;FEnabled:=False;Request:=FPaneRequest;Result:=rhprQueued;
    // The exact request is already represented in the companion.
    // A throwing wake cannot turn this into a retry; owner must settle it.
    FProgrammaticPaneWake()
  finally FTurning:=False end
end;
function TRuneHeaderCompanion.FilterColumnIndex(const Column:TRuneTableKey):Integer;
var K,I,N:Integer;
begin
  Result:=-1;if not Column.Valid then Exit;
  K:=FState.ColumnIndex(Column);if K<0 then Exit;
  // Eligible means visibility-toggle permission, not filter eligibility.
  // Mandatory visible columns can legitimately have rhcFilter as well.
  if not FState.Columns[K].Visible or not (rhcFilter in FState.Columns[K].Capabilities) then Exit;
  N:=0;for I:=0 to High(FState.VisibleOrder) do
    if FState.VisibleOrder[I].Matches(Column) then Inc(N);
  if N=1 then Result:=K
end;
function TRuneHeaderCompanion.ColumnSettingsIntentCurrent(const Request:TRuneHeaderPaneRequest):Boolean;
begin
  Result:=(Request.Intent=rhpiColumnSettings) and (Request.ToMode=rhpmExpanded) and
    (Request.Ingress.Origin=rhoExplicitProgrammatic) and FCompact and
    // Epoch exhaustion denies the next target, not settlement of an already
    // captured last valid request. Do not require a future serial here.
    not FProgrammaticPaneDraftDirty and Assigned(FProgrammaticPaneWitness) and Assigned(FProgrammaticPaneWake) and
    Assigned(FProgrammaticColumnWitness) and (TMethod(FProgrammaticColumnWitness).Data=Pointer(FAuthority)) and
    (FilterColumnIndex(Request.Column)>=0)
end;
procedure TRuneHeaderCompanion.SelectDetachedSettingsColumn(const Request:TRuneHeaderPaneRequest);
begin
  if not ColumnSettingsIntentCurrent(Request) then Bad('exact current column Settings required');
  // Called only after the taken request's exact detached host placement. No
  // selection on capture, denial or cancel, no owner-data effect or callback.
  FSelected:=Request.Column;FSettingsView:=True;FSearch:='';FTextDraft:='';FWidthDraft:='';
  FOffset:=0;FRefreshDraft:=True;FPage:=Default(TRuneHeaderOptionPage)
end;
function TRuneHeaderCompanion.ColumnSettingsLocalMatches(const Request:TRuneHeaderPaneRequest):Boolean;
var K:Integer;
begin
  Result:=False;
  if not ColumnSettingsIntentCurrent(Request) or not FSettingsView or
    not FSelected.Matches(Request.Column) or (FSearch<>'') or (FOffset<>0) or FRefreshDraft then Exit;
  K:=FilterColumnIndex(Request.Column);if K<0 then Exit;
  if rhcReadChoices in FState.Columns[K].Capabilities then
    Result:=(FPage.PageToken<>0) and FPage.Stamp.Matches(FState.Stamp) and
      FPage.Column.Matches(Request.Column) and (FPage.SearchText='') and (FPage.Offset=0)
  else Result:=FPage.PageToken=0
end;
function TRuneHeaderCompanion.ColumnSettingsInstalled(const Request:TRuneHeaderPaneRequest):Boolean;
var K:Integer;
begin
  Result:=False;
  if not SameLive(FDoc,FHeader,FAuthority) or not ColumnSettingsLocalMatches(Request) then Exit;
  K:=FilterColumnIndex(Request.Column);if K<0 then Exit;
  // Same source stamp is insufficient: another public LoadChoices or
  // dispatch can replace/clear the controller token during a later turn.
  // Require the actual retained page, not merely our detached local copy.
  Result:=not (rhcReadChoices in FState.Columns[K].Capabilities) or
    FHeader.RetainedChoicePageCurrent(Request.Attachment,FPage)
end;
function TRuneHeaderCompanion.RequestProgrammaticColumnSettings(const Target:TRuneHeaderProgrammaticPaneTarget;
  const Column:TRuneTableKey;out Request:TRuneHeaderPaneRequest):TRuneHeaderProgrammaticPaneResult;
var T:TRuneHeaderProgrammaticPaneTarget;W:TRuneHeaderIngress;Key:TRuneTableKey;
  D:TRuneHostController;H:TRuneTableHeaderController;A:TComponent;Epoch:UInt64;
  function Current:Boolean;
  begin Result:=SameLive(D,H,A) and ProgrammaticPaneCurrent(T,Epoch) and FCompact and
    Assigned(FProgrammaticColumnWitness) and (TMethod(FProgrammaticColumnWitness).Data=Pointer(A)) and
    (FilterColumnIndex(Key)>=0) end;
begin
  OwnerOnly;Request:=Default(TRuneHeaderPaneRequest);Result:=rhprRejected;
  if not FCompact or not Assigned(FProgrammaticColumnWitness) or not TryReadProgrammaticPane(T) or
    not Target.Matches(T) or (FPaneToken=High(UInt64)) then Exit;
  // Local immutable copies survive a fallible owner certification. Even a
  // wrong key/veto consumes this exact expected target; it cannot be reused.
  Key:=Column;D:=FDoc;H:=FHeader;A:=FAuthority;
  Inc(FProgrammaticPaneEpoch);Epoch:=FProgrammaticPaneEpoch;FTurning:=True;
  try
    if not Current then Exit;
    W:=Default(TRuneHeaderIngress);
    if not FProgrammaticColumnWitness(T,Key,W) or not Current or not W.Valid or
      (W.Origin<>rhoExplicitProgrammatic) or (W.Attachment<>T.FAttachment) or
      (W.Generation<>T.FGeneration) then Exit;
    try
      if not H.ReserveProgrammaticViewIngress(W,T.FStamp) or not Current then Exit
    finally
      if SameLive(D,H,A) and not H.Active then begin FEnabled:=False;FNeedRebuild:=True end
    end;
    // Always one new local pane request, including already-expanded mode.
    // No owner data receipt, no body or header fake gesture, no provider Apply.
    Inc(FPaneToken);FPaneRequest.FToken:=FPaneToken;FPaneRequest.FAttachment:=T.FAttachment;
    FPaneRequest.FTreeGeneration:=T.FGeneration;FPaneRequest.FReceiverSerial:=T.FReceiverSerial;
    FPaneRequest.FFromMode:=FPaneMode;FPaneRequest.FToMode:=rhpmExpanded;
    FPaneRequest.FIntent:=rhpiColumnSettings;FPaneRequest.FColumn:=Key;
    FPaneRequest.FOwnerStamp:=T.FStamp;FPaneRequest.FIngress:=W;
    FPaneState:=rhpsCaptured;FEnabled:=False;Request:=FPaneRequest;Result:=rhprQueued;
    FProgrammaticPaneWake()
  finally FTurning:=False end
end;
function TRuneHeaderCompanion.PaneSourceCurrent:Boolean;
begin
  Result:=SameLive(FDoc,FHeader,FAuthority) and FHeader.Active and
    not FHeader.Pending and not FHeader.CleanupPending and not FReceiptPending and not FTextPending and
    (FHeader.Attachment=FPaneRequest.Attachment) and FPaneRequest.OwnerStamp.Matches(FState.Stamp) and
    FHeader.Snapshot.SameState(FState);
  if Result and (FPaneRequest.Intent=rhpiColumnSettings) then Result:=ColumnSettingsIntentCurrent(FPaneRequest)
end;
function TRuneHeaderCompanion.PaneOldCurrent(RequireAttached:Boolean):Boolean;
begin
  Result:=PaneSourceCurrent and FDoc.HasTree and not FDoc.CallbackActive and (FDoc.Attached=RequireAttached) and
    (FDoc.Generation=FPaneRequest.TreeGeneration) and (FGeneration=FPaneRequest.TreeGeneration) and
    (FSerial=FPaneRequest.ReceiverSerial) and (FPaneMode=FPaneRequest.FromMode)
end;
function TRuneHeaderCompanion.PaneNewCurrent:Boolean;
begin
  Result:=PaneSourceCurrent and FDoc.HasTree and not FDoc.CallbackActive and FDoc.Attached and
    (FDoc.Generation=FGeneration) and (FGeneration>FPaneRequest.TreeGeneration) and
    (FSerial>FPaneRequest.ReceiverSerial) and (FPaneMode=FPaneRequest.ToMode);
  if Result and (FPaneRequest.Intent=rhpiColumnSettings) then Result:=ColumnSettingsInstalled(FPaneRequest)
end;
function TRuneHeaderCompanion.ValidatePane(Phase:TRuneHeaderPanePhase):Boolean;
var D:TRuneHostController;H:TRuneTableHeaderController;A:TComponent;R:TRuneHeaderPaneRequest;G:UInt64;
  function Current:Boolean;
  begin
    Result:=SameLive(D,H,A) and FPaneRequest.Matches(R) and
      (D.Generation=G) and ((Phase=rhppFreshDrawn) and PaneNewCurrent or
      (Phase<>rhppFreshDrawn) and PaneOldCurrent(True))
  end;
begin
  Result:=False;D:=FDoc;H:=FHeader;A:=FAuthority;R:=FPaneRequest;
  if not FTurning or FPaneTerminal or not SameLive(D,H,A) or not Assigned(FPaneValidate) then Exit;
  G:=D.Generation;
  if not Current then Exit;
  if not FPaneValidate(R,Phase,G) then Exit;
  Result:=Current
end;
procedure TRuneHeaderCompanion.ClearPane;
begin FPaneRequest:=Default(TRuneHeaderPaneRequest);FPaneState:=rhpsIdle end;
function TRuneHeaderCompanion.CapturePane(const Event:TRuneHostEvent;Requested:TRuneHeaderPaneMode):Boolean;
var D:TRuneHostController;H:TRuneTableHeaderController;A:TComponent;W:TRuneHeaderIngress;Attachment,G,S:UInt64;
  function Current:Boolean;
  begin Result:=SameLive(D,H,A) and H.Active and not H.Pending and not H.CleanupPending and
    not FReceiptPending and not FTextPending and not FNeedRebuild and FEnabled and
    (FPaneState=rhpsIdle) and not FPaneTerminal and (Requested<>FPaneMode) and
    (H.Attachment=Attachment) and H.Snapshot.SameState(FState) and D.CallbackActive and D.Attached and
    (D.Generation=G) and (FGeneration=G) and (FSerial=S) end;
begin
  Result:=False;D:=FDoc;H:=FHeader;A:=FAuthority;
  if not FCollapsibleToolbar or not Assigned(FPaneWitness) or not FHandling or
    not SameLive(D,H,A) or (FPaneToken=High(UInt64)) then Exit;
  Attachment:=H.Attachment;G:=FGeneration;S:=FSerial;
  if not Current then Exit;
  W:=Default(TRuneHeaderIngress);
  if not FPaneWitness(Event,Requested,Attachment,G,W) or not W.Valid or
    (W.Origin<>rhoPresentedNative) or (W.Attachment<>Attachment) or (W.Generation<>G) or not Current then Exit;
  // Share the controller's actual native serial high-water; no provider call.
  if not H.ReserveNativeViewIngress(W) then Exit;
  Inc(FPaneToken);FPaneRequest.FToken:=FPaneToken;FPaneRequest.FAttachment:=Attachment;
  FPaneRequest.FTreeGeneration:=G;FPaneRequest.FReceiverSerial:=S;
  FPaneRequest.FFromMode:=FPaneMode;FPaneRequest.FToMode:=Requested;
  FPaneRequest.FOwnerStamp:=FState.Stamp;FPaneRequest.FIngress:=W;
  FPaneState:=rhpsCaptured;FEnabled:=False;Result:=True
end;
function TRuneHeaderCompanion.TryReadPaneRequest(out Request:TRuneHeaderPaneRequest):Boolean;
begin
  OwnerOnly;Request:=Default(TRuneHeaderPaneRequest);
  Result:=(FPaneState<>rhpsIdle) and (FPaneRequest.Token<>0);
  if Result then Request:=FPaneRequest
end;
function TRuneHeaderCompanion.TryTakePaneRequest(out Request:TRuneHeaderPaneRequest):Boolean;
begin
  OwnerOnly;Request:=Default(TRuneHeaderPaneRequest);Result:=False;
  if FHandling or FBuilding or FTurning or (FPaneState<>rhpsOffered) then Exit;
  FTurning:=True;
  try
    if not ValidatePane(rhppBeforeDetach) then Exit;
    FPaneState:=rhpsTaken;Request:=FPaneRequest;Result:=True
  finally FTurning:=False end
end;
procedure TRuneHeaderCompanion.CommitPaneDetached(const Request:TRuneHeaderPaneRequest);
begin
  OwnerOnly;if FHandling or FBuilding or FTurning or FPaneTerminal or (FPaneState<>rhpsTaken) or
    not FPaneRequest.Matches(Request) or not PaneOldCurrent(False) then Bad('exact taken detached pane required');
  if Request.Intent=rhpiColumnSettings then SelectDetachedSettingsColumn(Request);
  FPaneMode:=Request.ToMode;FPaneState:=rhpsCommitted;FNeedRebuild:=True
end;
procedure TRuneHeaderCompanion.CancelPaneRequest(const Request:TRuneHeaderPaneRequest);
begin
  OwnerOnly;if FHandling or FBuilding or FTurning or
    not (FPaneState in [rhpsCaptured,rhpsOffered,rhpsTaken]) or not FPaneRequest.Matches(Request) then
    Bad('exact pre-effect pane request required');
  FTurning:=True;
  try
    if not ValidatePane(rhppCancelFreshOld) then Bad('fresh unchanged old pane required for cancel');
    ClearPane;FEnabled:=True
  finally FTurning:=False end
end;
function TRuneHeaderCompanion.ConfirmPaneDrawn(const Request:TRuneHeaderPaneRequest):Boolean;
begin
  OwnerOnly;Result:=False;
  if FHandling or FBuilding or FTurning or (FPaneState<>rhpsAwaitDrawn) or
    not FPaneRequest.Matches(Request) then Exit;
  FTurning:=True;
  try
    if not ValidatePane(rhppFreshDrawn) then Exit;
    ClearPane;FEnabled:=True;Result:=True
  finally FTurning:=False end
end;
procedure TRuneHeaderCompanion.RetirePaneDetached(const Request:TRuneHeaderPaneRequest);
begin
  OwnerOnly;if FHandling or FBuilding or FTurning or (FPaneState=rhpsIdle) or
    not FPaneRequest.Matches(Request) or ((FDoc<>nil) and (FDoc.Attached or FDoc.CallbackActive)) then
    Bad('exact terminal detached pane cleanup required');
  FEnabled:=False;FNeedRebuild:=False;FPaneTerminal:=True;ClearPane
end;
procedure TRuneHeaderCompanion.DependencyLost(AComponent:TComponent);
begin
  OwnerOnly;
  if AComponent=FPaneConfigAuthority then begin
    FPaneConfigAuthority:=nil;FPaneWitness:=nil;FPaneValidate:=nil;FProgrammaticPaneWitness:=nil;FProgrammaticPaneWake:=nil;FProgrammaticColumnWitness:=nil;Exit
  end;
  if AComponent=FDoc then FDoc:=nil
  else if AComponent=FHeader then FHeader:=nil
  else if AComponent=FBuildingReceiver then FBuildingReceiver:=nil
  else if AComponent=FAuthority then begin FAuthority:=nil;FWitness:=nil;FClock:=nil;FCompare:=nil;
    FPaneWitness:=nil;FPaneValidate:=nil;FProgrammaticPaneWitness:=nil;FProgrammaticPaneWake:=nil;FProgrammaticColumnWitness:=nil end
  else Exit;
  ForgetProgrammaticFilterProof;
  FEnabled:=False;FNeedRebuild:=False;FDependencyLost:=True // deferred exact receipt cleanup only, no source work in notification
end;
procedure TRuneHeaderCompanion.Attach(Doc:TRuneHostController;Header:TRuneTableHeaderController;
  Authority:TComponent;Witness:TRuneHeaderNativeWitness;Clock:TRuneHeaderClock;Compare:TRuneHeaderCaptionCompare);
begin
  OwnerOnly;
  if (FDoc<>nil) or (FHeader<>nil) or (FAuthority<>nil) or (FBuildingReceiver<>nil) or
    FHandling or FBuilding or FTurning or FReceiptPending or FDependencyLost or FNeedRebuild or FEnabled or
    (FPaneState<>rhpsIdle) or FPaneTerminal or
    (FCollapsibleToolbar and ((FPaneConfigAuthority<>Authority) or not Assigned(FPaneWitness) or not Assigned(FPaneValidate) or
      (TMethod(FPaneWitness).Data<>Pointer(Authority)) or (TMethod(FPaneValidate).Data<>Pointer(Authority)))) or
    (Assigned(FProgrammaticPaneWitness)<>Assigned(FProgrammaticPaneWake)) or
    (Assigned(FProgrammaticPaneWitness) and ((TMethod(FProgrammaticPaneWitness).Data<>Pointer(Authority)) or (TMethod(FProgrammaticPaneWake).Data<>Pointer(Authority)))) or
    (Assigned(FProgrammaticColumnWitness) and (not FCompact or not Assigned(FProgrammaticPaneWitness) or
      (TMethod(FProgrammaticColumnWitness).Data<>Pointer(Authority)))) or
    (csDestroying in ComponentState) or (Doc=nil) or (Header=nil) or (Authority=nil) or
    (csDestroying in Doc.ComponentState) or (csDestroying in Header.ComponentState) or (csDestroying in Authority.ComponentState) or
    not Assigned(Witness) or not Assigned(Clock) or not Assigned(Compare) or (TMethod(Witness).Data<>Pointer(Authority)) or
    (TMethod(Clock).Data<>Pointer(Authority)) or (TMethod(Compare).Data<>Pointer(Authority)) or (Doc.HasTree) or Doc.Attached or
    (Doc=Authority) or (Header=Authority) or not Header.Active then Bad('explicitly closed dedicated live unattached companion required');
  // A borrowed Header cannot make two companion target records interchangeable.
  // Existing controller identity allocator issues only a nonrecycled local
  // scope; it does not certify a target or create owner/input authority.
  if Assigned(FProgrammaticPaneWitness) then FProgrammaticPaneScope:=Header.NewProgrammaticViewScope;
  FDoc:=Doc;FHeader:=Header;FAuthority:=Authority;FWitness:=Witness;FClock:=Clock;FCompare:=Compare;
  Doc.FreeNotification(FWatch);Header.FreeNotification(FWatch);Authority.FreeNotification(FWatch);
  // Same exact already watched component. No stale preattach method may survive.
  FPaneConfigAuthority:=nil;
  FNeedRebuild:=True;FRefreshDraft:=True;FLastClock:=0;FDependencyLost:=False;
  FPaneMode:=rhpmCollapsed
end;
procedure TRuneHeaderCompanion.CancelPending;
begin
  if FReceiptPending and (FHeader<>nil) then FHeader.Cancel(FReceipt);
  FReceipt:=Default(TRuneHeaderReceipt);FReceiptPending:=False;FTextPending:=False;FDeadline:=0;
  ForgetProgrammaticFilterProof
end;
procedure TRuneHeaderCompanion.Close;
begin
  OwnerOnly;if FHandling or FBuilding or FTurning or (FPaneState<>rhpsIdle) or
    ((FDoc<>nil) and FDoc.CallbackActive) then Bad('defer companion close or settle exact pane first');
  FEnabled:=False;CancelPending;FNeedRebuild:=False;FDependencyLost:=False;
  if FDoc<>nil then FDoc.RemoveFreeNotification(FWatch);
  if FHeader<>nil then FHeader.RemoveFreeNotification(FWatch);
  if FAuthority<>nil then FAuthority.RemoveFreeNotification(FWatch);
  FDoc:=nil;FHeader:=nil;FAuthority:=nil;FWitness:=nil;FClock:=nil;FCompare:=nil;
  FState:=Default(TRuneHeaderSnapshot);FPage:=Default(TRuneHeaderOptionPage);
  ClearPaneConfiguration;FPaneTerminal:=False;FPaneMode:=rhpmCollapsed
end;
procedure TRuneHeaderCompanion.BeforeDestruction;
begin OwnerOnly;if FHandling or FBuilding or FTurning or (FDoc<>nil) or (FHeader<>nil) or (FAuthority<>nil) or FReceiptPending or (FPaneState<>rhpsIdle) then Bad('close companion before destruction');inherited end;
destructor TRuneHeaderCompanion.Destroy;
begin if FWatch<>nil then begin ClearPaneConfiguration;FWatch.FCompanion:=nil;FWatch.Free end;inherited end;
function TRuneHeaderCompanion.BuildTree(out Routes:TRuneHeaderRoutes;out Claims:TRuneRouteKeys):string;
var J:TRuneJsonBuilder;Ix:array of Integer;I,K,M,X,Wid,ColCount,ChoiceCount,TextW,ChoiceW,AllCount,NoneCount,LayoutW,Shift,SavedShift:Integer;
  Col:TRuneHeaderColumn;Prefix,Summary,LabelText:string;First,CanText:Boolean;Temp:Integer;Mode:TRuneHeaderTextMode;
  function AddNode(const Kind,Text:string;X,Y,W,H:Integer;Enabled:Boolean;RouteKind:TRuneHeaderRouteKind;
    const Key:TRuneTableKey;const EventKind:string;Value:Integer=-1):string;
  var N:Integer;
  begin
    N:=Length(Routes);Result:=Prefix+IntToStr(N);
    if EventKind='' then Result:=Prefix+'Label'+IntToStr(J.Length);
    if not First then J.Append(',');First:=False;
    J.Append('{"kind":'+RuneBindingQuote(Kind)+',"name":'+RuneBindingQuote(Result)+
      ',"x":'+IntToStr(X+Shift)+',"y":'+IntToStr(Y)+',"w":'+IntToStr(W)+',"h":'+IntToStr(H)+
      ',"text":'+RuneBindingQuote(Text)+',"enabled":'+B(Enabled));
    if Value>=0 then J.Append(',"value":'+IntToStr(Value));
    J.Append('}');
    if EventKind<>'' then begin
      SetLength(Routes,N+1);SetLength(Claims,N+1);
      Routes[N].Id:=Result;Routes[N].EventKind:=EventKind;Routes[N].Kind:=RouteKind;Routes[N].Key:=Key;
      Claims[N].ControlId:=Result;Claims[N].Kind:=EventKind
    end
  end;
  procedure Button(const Text:string;X,Y,W:Integer;Enabled:Boolean;Kind:TRuneHeaderRouteKind;const Key:TRuneTableKey);
  begin AddNode('button',Text,X,Y,W,30,Enabled,Kind,Key,'press') end;
  procedure LabelNode(const Text:string;X,Y,W:Integer);
  begin AddNode('label',Text,X,Y,W,28,True,hrrAll,Default(TRuneTableKey),'') end;
  procedure CheckNode(const Text:string;X,Y,W:Integer;Enabled,Checked:Boolean;
    Kind:TRuneHeaderRouteKind;const Key:TRuneTableKey);
  begin AddNode('checkbox',Text,X,Y,W,30,Enabled,Kind,Key,'change',Ord(Checked)) end;
  procedure EditNode(const Text:string;X,Y,W:Integer;Enabled:Boolean;Kind:TRuneHeaderRouteKind);
  begin AddNode('edit',Text,X,Y,W,30,Enabled,Kind,Default(TRuneTableKey),'change') end;
  procedure BeginScroll(const Name:string;X,Y,W,H,CW,CH:Integer);
  begin
    if not First then J.Append(',');First:=False;
    J.Append('{"kind":"scroll","name":'+RuneBindingQuote(Prefix+Name)+',"axis":"both","x":'+IntToStr(X+Shift)+
      ',"y":'+IntToStr(Y)+',"w":'+IntToStr(W)+',"h":'+IntToStr(H)+',"children":[{"kind":"layout","name":'+
      RuneBindingQuote(Prefix+Name+'Canvas')+',"x":0,"y":0,"w":'+IntToStr(CW)+',"h":'+IntToStr(CH)+',"children":[');
    SavedShift:=Shift;Shift:=0;First:=True
  end;
  procedure EndScroll;begin J.Append(']}]}');Shift:=SavedShift;First:=False end;
begin
  Routes:=nil;Claims:=nil;J:=TRuneJsonBuilder.Create;
  try
    Prefix:='Header'+IntToHex(FSerial,16)+'_';First:=True;Shift:=0;
    if FCompact then LayoutW:=530 else LayoutW:=1024;
    // An actual outer scroll viewport keeps controls reachable in a smaller native slot.
    if FCollapsibleToolbar then begin
      if FPaneMode=rhpmCollapsed then begin
        J.Append('{"kind":"form","name":'+RuneBindingQuote(Prefix+'Root')+',"w":'+IntToStr(LayoutW)+
          ',"h":34,"fmx_layout":true,"children":[');
        ColCount:=0;K:=0;
        for I:=0 to High(FState.Columns) do if FState.Columns[I].Eligible then begin
          Inc(ColCount);if FState.Columns[I].Visible then Inc(K)
        end;
        Button('Columns '+IntToStr(K)+'/'+IntToStr(ColCount),4,2,166,True,hrrPaneExpand,Default(TRuneTableKey));
        J.Append(']}');Exit(J.Value)
      end;
      J.Append('{"kind":"form","name":'+RuneBindingQuote(Prefix+'Root')+',"w":'+IntToStr(LayoutW)+
        ',"h":684,"fmx_layout":true,"children":[{"kind":"layout","name":'+RuneBindingQuote(Prefix+'Toolbar')+
        ',"align":"top","x":0,"y":0,"w":'+IntToStr(LayoutW)+',"h":34,"children":[');
      Button('Collapse',4,2,166,True,hrrPaneCollapse,Default(TRuneTableKey));
      J.Append(']},');First:=True
    end else
      J.Append('{"kind":"form","name":'+RuneBindingQuote(Prefix+'Root')+',"w":'+IntToStr(LayoutW)+',"h":650,"fmx_layout":true,"children":[');
    J.Append('{"kind":"scroll","name":'+RuneBindingQuote(Prefix+'Outer')+',"align":"client","axis":"both","x":0,"y":0,"w":'+
      IntToStr(LayoutW)+',"h":650,"children":[{"kind":"layout","name":'+RuneBindingQuote(Prefix+'OuterCanvas')+
      ',"x":0,"y":0,"w":'+IntToStr(LayoutW)+',"h":650,"children":[');
    if not FCompact or not FSettingsView then begin
    ColCount:=0;K:=0;
    for I:=0 to High(FState.Columns) do if FState.Columns[I].Eligible then begin
      Inc(ColCount);if FState.Columns[I].Visible then Inc(K)
    end;
    if K=0 then Summary:='None' else if K=ColCount then Summary:='All' else Summary:='Mixed';
    LabelNode('Columns: '+Summary+' '+IntToStr(K)+'/'+IntToStr(ColCount),10,8,450);
    AllCount:=0;NoneCount:=0;
    for I:=0 to High(FState.Columns) do begin
      Col:=FState.Columns[I];
      if Col.Eligible and (rhcVisibility in Col.Capabilities) and not Col.Mandatory then Inc(AllCount)
      else if Col.Visible then begin Inc(AllCount);Inc(NoneCount) end
    end;
    Button('All',10,40,80,(FState.EligibleCount(False)>0) and (AllCount<=RuneHeaderMaxVisible),hrrAll,Default(TRuneTableKey));
    Button('None',96,40,80,(FState.EligibleCount(False)>0) and ((NoneCount>0) or FState.AllowZeroVisible),hrrNone,Default(TRuneTableKey));
    CheckNode('Sorted list',182,40,145,True,FSorted,hrrSorted,Default(TRuneTableKey));
    X:=333;
    for I:=0 to High(FState.Presets) do begin
      // All named presets remain available inside scroll area below; first one also handy.
      if I=0 then Button(FState.Presets[I].Caption,X,40,145,FState.Presets[I].Enabled,hrrPreset,FState.Presets[I].Key)
    end;
    // Catalog order is owner order; Sorted changes only this display index.
    SetLength(Ix,0);TextW:=280;
    for I:=0 to High(FState.Columns) do if FState.Columns[I].Eligible or
      (rhcFilter in FState.Columns[I].Capabilities) or (rhcSort in FState.Columns[I].Capabilities) or
      (rhcResize in FState.Columns[I].Capabilities) then begin
      K:=Length(Ix);SetLength(Ix,K+1);Ix[K]:=I;TextW:=Max(TextW,Min(4096,Length(FState.Columns[I].Caption)*14+44))
    end;
    if FSorted then for I:=1 to High(Ix) do begin
      K:=I;while (K>0) and (CompareLive(FState.Columns[Ix[K-1]],FState.Columns[Ix[K]])>0) do begin
        Temp:=Ix[K];Ix[K]:=Ix[K-1];Ix[K-1]:=Temp;Dec(K)
      end
    end;
    Wid:=Max(470,TextW+170);
    BeginScroll('ColumnScroll',10,78,470,560,Wid,Max(30,Length(Ix)*36+Length(FState.Presets)*36));
    for M:=0 to High(Ix) do begin
      Col:=FState.Columns[Ix[M]];LabelText:=Col.Caption;
      if Col.FilterActive then LabelText:=LabelText+' [filter]';
      if Col.Eligible then
        CheckNode(LabelText,4,M*36,TextW,not Col.Mandatory and (rhcVisibility in Col.Capabilities) and
          (Col.Visible or (Length(FState.VisibleOrder)<RuneHeaderMaxVisible)),Col.Visible,hrrColumnCheck,Col.Key)
      else LabelNode(LabelText,4,M*36,TextW);
      Button('Settings',TextW+8,M*36,78,True,hrrSelectColumn,Col.Key);
      Button('Up',TextW+90,M*36,32,not FSorted and Col.Visible and (rhcMove in Col.Capabilities),hrrEarlier,Col.Key);
      Button('Down',TextW+125,M*36,40,not FSorted and Col.Visible and (rhcMove in Col.Capabilities),hrrLater,Col.Key)
    end;
    for I:=0 to High(FState.Presets) do Button(FState.Presets[I].Caption,4,(Length(Ix)+I)*36,TextW,
      FState.Presets[I].Enabled,hrrPreset,FState.Presets[I].Key);
    EndScroll;
    end;
    if not FCompact or FSettingsView then begin
    if FCompact then Shift:=-485;
    K:=FState.ColumnIndex(FSelected);
    if K<0 then LabelNode('Choose a column',495,10,510)
    else begin
      Col:=FState.Columns[K];
      if FCompact then begin Button('Back',495,8,70,True,hrrBack,Default(TRuneTableKey));LabelNode(Col.Caption,574,10,430) end
      else LabelNode(Col.Caption,495,10,510);
      Mode:=TextMode(Col);CanText:=Mode in [htmOwnerRaw,htmText,htmSigned,htmUnsigned,htmDecimal,htmDate];
      LabelNode(Col.FilterSummary+' | '+ModeCaption(Mode),495,38,510);
      if Mode=htmBoolean then begin
        Button('True',495,72,145,True,hrrBoolTrue,Col.Key);
        Button('False',646,72,145,True,hrrBoolFalse,Col.Key)
      end else EditNode(FTextDraft,495,72,510,CanText,hrrFilterEdit);
      Button('Apply',495,108,78,CanText,hrrApplyFilter,Col.Key);
      Button('Clear',578,108,78,rhcFilter in Col.Capabilities,hrrClearFilter,Col.Key);
      Button('Cancel draft',661,108,110,True,hrrCancelFilter,Col.Key);
      Button('Blanks',776,108,100,rhoBlanks in Col.Operators,hrrBlanks,Col.Key);
      Button('Nonblanks',881,108,124,rhoNonBlanks in Col.Operators,hrrNonBlanks,Col.Key);
      EditNode(FSearch,495,148,302,rhcReadChoices in Col.Capabilities,hrrSearchEdit);
      Button('Find values',802,148,203,rhcReadChoices in Col.Capabilities,hrrSearch,Col.Key);
      Button('Previous',495,185,110,FOffset>0,hrrPrevious,Col.Key);
      ChoiceCount:=Length(FPage.Choices);
      Button('Next',611,185,110,(FPage.PageToken<>0) and (FOffset<FPage.Total) and (UInt64(ChoiceCount)<FPage.Total-FOffset),hrrNext,Col.Key);
      LabelNode(IntToStr(Length(FPage.CommittedKeys))+' checked',730,185,275);
      ChoiceW:=495;for I:=0 to High(FPage.Choices) do ChoiceW:=Max(ChoiceW,Min(4096,Length(FPage.Choices[I].Caption)*14+44));
      BeginScroll('Choices',495,221,510,238,ChoiceW,Max(30,ChoiceCount*34));
      for I:=0 to High(FPage.Choices) do
        CheckNode(FPage.Choices[I].Caption,4,I*34,ChoiceW-8,FPage.Choices[I].Enabled and Col.ChoiceImmediate and
          (FPage.Choices[I].Checked or (Length(FPage.CommittedKeys)<RuneHeaderMaxSelection)),
          FPage.Choices[I].Checked,hrrChoiceCheck,FPage.Choices[I].Key);
      EndScroll;
      // Sort terms are current actual source order, not local alphabetic list order.
      Summary:='Sort: none';
      for I:=0 to High(FState.Sort) do if FState.Sort[I].Column.Matches(Col.Key) then begin
        if FState.Sort[I].Descending then Summary:='Sort: descending ' else Summary:='Sort: ascending ';
        Summary:=Summary+'#'+IntToStr(I+1)
      end;
      LabelNode(Summary,495,464,510);
      Button('Ascending',495,495,100,rhcSort in Col.Capabilities,hrrSortAsc,Col.Key);
      Button('Descending',600,495,105,rhcSort in Col.Capabilities,hrrSortDesc,Col.Key);
      Button('Remove',710,495,85,rhcSort in Col.Capabilities,hrrSortRemove,Col.Key);
      Button('Priority up',800,495,100,Col.Visible and (rhcSort in Col.Capabilities),hrrSortEarlier,Col.Key);
      Button('Down',905,495,100,Col.Visible and (rhcSort in Col.Capabilities),hrrSortLater,Col.Key);
      if Col.HasAssignedWidth then Summary:='Assigned '+FloatToStr(Col.AssignedWidth) else Summary:='Assigned: owner default';
      Button('Only ascending',495,530,170,rhcSort in Col.Capabilities,hrrSortOnlyAsc,Col.Key);
      Button('Only descending',670,530,170,rhcSort in Col.Capabilities,hrrSortOnlyDesc,Col.Key);
      LabelNode(Summary+' / effective '+FloatToStr(Col.EffectiveWidth)+' DIP',495,568,510);
      EditNode(FWidthDraft,495,598,158,rhcResize in Col.Capabilities,hrrWidthEdit);
      Button('Set width',659,598,165,rhcResize in Col.Capabilities,hrrSetWidth,Col.Key);
      Button('Auto fit',830,598,175,rhcAutoFit in Col.Capabilities,hrrAutoFit,Col.Key)
    end;
    end;
    J.Append(']}]}]}');Result:=J.Value
  finally J.Free end
end;
procedure TRuneHeaderCompanion.InstallDetached;
var Receiver:TRuneHeaderClaimReceiver;Routes:TRuneHeaderRoutes;Claims:TRuneRouteKeys;Json:string;K,I:Integer;
  Doc:TRuneHostController;Header:TRuneTableHeaderController;Authority:TComponent;LayoutOnly,ColumnSettings:Boolean;
begin
  OwnerOnly;LayoutOnly:=FPaneState=rhpsCommitted;
  ColumnSettings:=LayoutOnly and (FPaneRequest.Intent=rhpiColumnSettings);
  if FHandling or FBuilding or FTurning or FReceiptPending or FPaneTerminal or
    ((FPaneState<>rhpsIdle) and not LayoutOnly) or not SameLive(FDoc,FHeader,FAuthority) or
    FDoc.CallbackActive or FDoc.Attached or not FHeader.Active or
    (FDoc.HasTree and (FDoc.Generation<>FGeneration)) or
    (LayoutOnly and (not FDoc.HasTree or not PaneSourceCurrent or
      (FDoc.Generation<>FPaneRequest.TreeGeneration) or (FGeneration<>FPaneRequest.TreeGeneration) or
      (FSerial<>FPaneRequest.ReceiverSerial) or (FPaneMode<>FPaneRequest.ToMode))) then Bad('detach exact dedicated document first');
  FEnabled:=False;FBuilding:=True;Doc:=FDoc;Header:=FHeader;Authority:=FAuthority;
  try
    try
    FState:=FHeader.Snapshot;K:=FState.ColumnIndex(FSelected);
    if ColumnSettings and (not ColumnSettingsIntentCurrent(FPaneRequest) or not FSelected.Matches(FPaneRequest.Column) or
      not FSettingsView or (K<0) or (FSearch<>'') or (FOffset<>0) or not FRefreshDraft) then
      Bad('exact detached Settings key retired');
    if K<0 then begin
      FSelected:=Default(TRuneTableKey);FSearch:='';FTextDraft:='';FOffset:=0;FRefreshDraft:=True;
      if Length(FState.Columns)>0 then begin FSelected:=FState.Columns[0].Key;K:=0 end
    end;
    FPage:=Default(TRuneHeaderOptionPage);
    if K>=0 then begin
      if FRefreshDraft then begin
        FTextDraft:='';for I:=0 to High(FState.Criteria) do if FState.Criteria[I].Column.Matches(FSelected) and
          (FState.Criteria[I].OperatorKind in [rhoOwnerRaw,rhoEqual]) and (Length(FState.Criteria[I].Values)=1) then
          case FState.Criteria[I].Values[0].Kind of
            rhsText,rhsDecimal,rhsDate:FTextDraft:=FState.Criteria[I].Values[0].TextValue;
            rhsSigned:FTextDraft:=IntToStr(FState.Criteria[I].Values[0].SignedValue);
            rhsUnsigned:FTextDraft:=UIntToStr(FState.Criteria[I].Values[0].UnsignedValue)
          end;
        FRefreshDraft:=False
      end;
      if not LayoutOnly or ColumnSettings then begin
        if FState.Columns[K].HasAssignedWidth then FWidthDraft:=IntToStr(Trunc(FState.Columns[K].AssignedWidth))
        else FWidthDraft:=IntToStr(Trunc(FState.Columns[K].EffectiveWidth))
      end;
      if (not FCollapsibleToolbar or (FPaneMode=rhpmExpanded)) and
        (rhcReadChoices in FState.Columns[K].Capabilities) then begin
        if not FHeader.LoadChoices(FSelected,FSearch,FOffset,64,FPage) then begin
          if not SameLive(Doc,Header,Authority) or not Header.Active then Bad('owner lost during choice read');
          if ColumnSettings then Bad('exact current Settings choice page unavailable');
          if FOffset<>0 then begin
            FOffset:=0;if not Header.LoadChoices(FSelected,FSearch,FOffset,64,FPage) then FPage:=Default(TRuneHeaderOptionPage)
          end
        end
      end
    end;
    if not SameLive(Doc,Header,Authority) or not Header.Active then Bad('source retired during option read');
    if ColumnSettings and (not PaneSourceCurrent or not ColumnSettingsInstalled(FPaneRequest)) then
      Bad('exact Settings owner or option page retired');
    if FSerial=High(UInt64) then Bad('view serial exhausted');Inc(FSerial);
    Json:=BuildTree(Routes,Claims);
    if not SameLive(Doc,Header,Authority) or not Header.Active or
      not Header.Snapshot.SameState(FState) or Doc.Attached or
      (ColumnSettings and (not PaneSourceCurrent or not ColumnSettingsInstalled(FPaneRequest))) or
      (Doc.HasTree and (Doc.Generation<>FGeneration)) then Bad('owner changed while building companion');
    Receiver:=TRuneHeaderClaimReceiver.Create(nil);
    Receiver.FCompanion:=Self;Self.FreeNotification(Receiver);Receiver.FSerial:=FSerial;Receiver.FRoutes:=Routes;
    FBuildingReceiver:=Receiver;Receiver.FreeNotification(FWatch);
    try
      Doc.LoadClaimedTree(Json,Receiver,Receiver.Handle,Claims);
      if (FBuildingReceiver<>Receiver) or not SameLive(Doc,Header,Authority) or not Header.Active then Bad('owner lost during claimed load');
      if ColumnSettings and (not PaneSourceCurrent or not ColumnSettingsInstalled(FPaneRequest)) then
        Bad('exact Settings owner or retained choice page retired during claimed load');
      FGeneration:=Doc.Generation;Receiver.FGeneration:=FGeneration;
      FNeedRebuild:=False;
      if LayoutOnly then begin
        if (FGeneration<=FPaneRequest.TreeGeneration) or (FSerial<=FPaneRequest.ReceiverSerial) then
          Bad('fresh pane generation required');
        FPaneState:=rhpsAwaitDrawn;FEnabled:=False
      end else FEnabled:=True
    finally
      if FBuildingReceiver=Receiver then begin
        Receiver.RemoveFreeNotification(FWatch);FBuildingReceiver:=nil;
        if Receiver.Owner=nil then Receiver.Free
      end
    end;
    // Only after the entire claimed-tree install and receiver cleanup
    // succeeded may an exact authoritative draft settlement be released.
    if not LayoutOnly then CompleteProgrammaticFilterRebuild
    except
      ForgetProgrammaticFilterProof;
      if LayoutOnly then begin FPaneTerminal:=True;FEnabled:=False;FNeedRebuild:=False end;
      raise
    end
  finally FBuilding:=False end
end;
function TRuneHeaderCompanion.TextAction(out Action:TRuneHeaderAction):Boolean;
var K:Integer;C:TRuneHeaderColumn;M:TRuneHeaderTextMode;N:UInt64;Negative:Boolean;SignedValue:Int64;
begin
  Action:=Default(TRuneHeaderAction);Result:=False;K:=FState.ColumnIndex(FSelected);if K<0 then Exit;
  C:=FState.Columns[K];M:=TextMode(C);if not (M in [htmOwnerRaw,htmText,htmSigned,htmUnsigned,htmDecimal,htmDate]) then Exit;
  Action.Kind:=rhaApplyFilter;Action.Column:=C.Key;Action.Criterion.Column:=C.Key;
  if M=htmOwnerRaw then Action.Criterion.OperatorKind:=rhoOwnerRaw else Action.Criterion.OperatorKind:=rhoEqual;
  SetLength(Action.Criterion.Values,1);
  try
    case M of
      htmOwnerRaw,htmText:Action.Criterion.Values[0]:=TRuneHeaderScalar.Text(FTextDraft);
      htmSigned:begin
        if not ExactUnsigned(FTextDraft,True,Negative,N) then Exit;
        if Negative then begin
          if N=UInt64(High(Int64))+1 then SignedValue:=Low(Int64)
          else begin if N>UInt64(High(Int64)) then Exit;SignedValue:=-Int64(N) end
        end else begin if N>UInt64(High(Int64)) then Exit;SignedValue:=Int64(N) end;
        Action.Criterion.Values[0]:=TRuneHeaderScalar.Signed(SignedValue)
      end;
      htmUnsigned:begin
        if not ExactUnsigned(FTextDraft,False,Negative,N) then Exit;
        Action.Criterion.Values[0]:=TRuneHeaderScalar.Unsigned(N)
      end;
      htmDecimal:Action.Criterion.Values[0]:=TRuneHeaderScalar.Decimal(FTextDraft);
      htmDate:Action.Criterion.Values[0]:=TRuneHeaderScalar.Date(FTextDraft)
    end;
    Result:=True
  except on ERuneHeaderError do Result:=False end
end;
function TRuneHeaderCompanion.CaptureAction(const Event:TRuneHostEvent;const Action:TRuneHeaderAction;Delay:Cardinal):Boolean;
var W:TRuneHeaderIngress;NowMs:UInt64;Header:TRuneTableHeaderController;Authority:TComponent;Doc:TRuneHostController;
begin
  Result:=False;if not SameLive(FDoc,FHeader,FAuthority) or not Assigned(FWitness) or not Assigned(FClock) then Exit;
  Doc:=FDoc;Header:=FHeader;Authority:=FAuthority;NowMs:=FClock();
  if not SameLive(Doc,Header,Authority) or (NowMs<FLastClock) then Exit;FLastClock:=NowMs;
  W:=Default(TRuneHeaderIngress);
  if not FWitness(Event,Action,Header.Attachment,FGeneration,W) or (W.Origin<>rhoPresentedNative) then Exit;
  if not SameLive(Doc,Header,Authority) or not Header.Active or not Header.Snapshot.SameState(FState) or
     not Doc.CallbackActive or (Doc.Generation<>FGeneration) then Exit;
  if not Header.Capture(Action,W,FReceipt) then Exit;
  FReceiptPending:=True;
  if not SameLive(Doc,Header,Authority) or not Header.Active then begin CancelPending;Exit end;
  if UInt64(Delay)>High(UInt64)-NowMs then begin CancelPending;Exit end;
  FDeadline:=NowMs+Delay;Result:=True
end;
function TRuneHeaderCompanion.RouteEvent(Receiver:TRuneHeaderClaimReceiver;const Event:TRuneHostEvent):TRuneProjectionDecision;
var I,J,K,N,At:Integer;R:TRuneHeaderRoute;Action:TRuneHeaderAction;Flag,Local,IsEdit,HasEditError,TrackFilterDraft:Boolean;
  Text,CurrentText:string;Rev,Caret,CurrentRev,CurrentCaret,Delta:UInt64;Term:TRuneHeaderSortTerm;Key:TRuneTableKey;
begin
  Result:=rpdRejected;OwnerOnly;
  if not FEnabled or (FPaneState<>rhpsIdle) or FPaneTerminal or FHandling or FBuilding or FTurning or not SameLive(FDoc,FHeader,FAuthority) or
     not FDoc.CallbackActive or not FDoc.Attached or
     (FDoc.Generation<>FGeneration) or (Receiver.FGeneration<>FGeneration) or (Receiver.FSerial<>FSerial) or
     not FHeader.Active or FNeedRebuild or not FHeader.Snapshot.SameState(FState) then Exit;
  I:=0;while (I<Length(Receiver.FRoutes)) and ((Receiver.FRoutes[I].Id<>Event.ControlId) or
    (Receiver.FRoutes[I].EventKind<>Event.Kind)) do Inc(I);
  if I>=Length(Receiver.FRoutes) then Exit;
  R:=Receiver.FRoutes[I];IsEdit:=R.Kind in [hrrFilterEdit,hrrSearchEdit,hrrWidthEdit];
  if FReceiptPending and not (FTextPending and (R.Kind in [hrrFilterEdit,hrrApplyFilter,hrrCancelFilter])) then begin
    if IsEdit then RejectCurrentProgrammaticDraft;
    Exit
  end;
  FHandling:=True;
  try
    try
    Action:=Default(TRuneHeaderAction);Local:=False;Flag:=False;Delta:=0;
    if IsEdit then begin
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
      Inc(FEditDiagnostics.Events);
{$ENDIF}
      try
        if not ReadEditEventPayload(Event.Payload,Text,Rev,Caret) then begin RejectCurrentProgrammaticDraft;Exit end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
        Inc(FEditDiagnostics.EventDecoded);
{$ENDIF}
        if not ReadEditStatePayload(FDoc.ReadEditJson(Event.ControlId),CurrentText,CurrentRev,CurrentCaret,HasEditError) then begin
          RejectCurrentProgrammaticDraft;Exit
        end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
        Inc(FEditDiagnostics.StateDecoded);
{$ENDIF}
        if not CurrentEditMatches(Text,CurrentText,Rev,CurrentRev,Caret,CurrentCaret,HasEditError) then begin
          RejectCurrentProgrammaticDraft;Exit
        end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
        Inc(FEditDiagnostics.Matched);
{$ENDIF}
      except
        RejectCurrentProgrammaticDraft;raise
      end;
    end else if R.EventKind='change' then begin if not CheckedPayload(Event.Payload,Flag) then Exit end
    else if not PressPayload(Event.Payload) then Exit;
    // Actual current receiver and payload have now been validated. Retire
    // any issued semantic target before native/local effects. Even explicit
    // filter/search/width drafts that have no business receipt stay held.
    TrackFilterDraft:=(R.Kind=hrrFilterEdit) and CanTrackProgrammaticFilterDraft;
    InvalidateProgrammaticPaneTarget(IsEdit);
    K:=FState.ColumnIndex(FSelected);
    case R.Kind of
      hrrPaneExpand,hrrPaneCollapse:begin
        if R.Kind=hrrPaneExpand then begin
          if CapturePane(Event,rhpmExpanded) then Result:=rpdHandled
        end else if CapturePane(Event,rhpmCollapsed) then Result:=rpdHandled;
        Exit
      end;
      hrrColumnCheck:begin Action.Kind:=rhaSetColumnVisible;Action.Column:=R.Key;Action.Flag:=Flag end;
      hrrAll,hrrNone:begin Action.Kind:=rhaSetEligibleVisibility;Action.Flag:=R.Kind=hrrAll end;
      hrrSorted:begin FSorted:=Flag;FNeedRebuild:=True;Local:=True end;
      hrrPreset:begin Action.Kind:=rhaApplyPreset;Action.Key:=R.Key end;
      hrrSelectColumn:begin FSelected:=R.Key;FTextDraft:='';FSearch:='';FOffset:=0;FSettingsView:=True;FRefreshDraft:=True;FNeedRebuild:=True;Local:=True end;
      hrrBack:begin FSettingsView:=False;FNeedRebuild:=True;Local:=True end;
      hrrEarlier,hrrLater:begin
        if FSorted then Exit;Action.Kind:=rhaMoveColumn;Action.Order:=Copy(FState.VisibleOrder);At:=-1;
        for I:=0 to High(Action.Order) do if Action.Order[I].Matches(R.Key) then At:=I;
        J:=At;if R.Kind=hrrEarlier then Dec(J) else Inc(J);
        if (At<0) or (J<0) or (J>High(Action.Order)) then Exit;
        Key:=Action.Order[At];Action.Order[At]:=Action.Order[J];Action.Order[J]:=Key
      end;
      hrrFilterEdit:begin
        FTextDraft:=Text;if FReceiptPending then CancelPending;
        if (K>=0) and (FState.Columns[K].EntryMode in [rheOwnerDelayed,rheImmediate]) and TextAction(Action) then begin
          if FState.Columns[K].EntryMode=rheOwnerDelayed then Delta:=FState.Columns[K].DelayMs
        end else Local:=True
      end;
      hrrApplyFilter:begin if FReceiptPending then CancelPending;if not TextAction(Action) then Exit end;
      hrrCancelFilter:begin if FReceiptPending then CancelPending;FTextDraft:='';FRefreshDraft:=True;FNeedRebuild:=True;Local:=True end;
      hrrClearFilter:begin Action.Kind:=rhaClearFilter;Action.Column:=R.Key end;
      hrrBlanks,hrrNonBlanks:begin
        Action.Kind:=rhaApplyFilter;Action.Column:=R.Key;Action.Criterion.Column:=R.Key;
        if R.Kind=hrrBlanks then Action.Criterion.OperatorKind:=rhoBlanks else Action.Criterion.OperatorKind:=rhoNonBlanks
      end;
      hrrBoolTrue,hrrBoolFalse:begin
        if (K<0) or not R.Key.Matches(FSelected) or (TextMode(FState.Columns[K])<>htmBoolean) then Exit;
        Action.Kind:=rhaApplyFilter;Action.Column:=R.Key;Action.Criterion.Column:=R.Key;Action.Criterion.OperatorKind:=rhoEqual;
        SetLength(Action.Criterion.Values,1);Action.Criterion.Values[0]:=TRuneHeaderScalar.BooleanValue(R.Kind=hrrBoolTrue)
      end;
      hrrSearchEdit:begin FSearch:=Text;Local:=True end;
      hrrSearch:begin FOffset:=0;FNeedRebuild:=True;Local:=True end;
      hrrPrevious:begin if FOffset>=64 then Dec(FOffset,64) else FOffset:=0;FNeedRebuild:=True;Local:=True end;
      hrrNext:begin if (Length(FPage.Choices)=0) or (FOffset>High(UInt64)-UInt64(Length(FPage.Choices))) then Exit;
        Inc(FOffset,UInt64(Length(FPage.Choices)));FNeedRebuild:=True;Local:=True end;
      hrrChoiceCheck:begin
        if (K<0) or (FPage.PageToken=0) or (FPage.SearchText<>FSearch) or not FState.Columns[K].ChoiceImmediate then Exit;
        Action.Kind:=rhaChoiceDelta;Action.Column:=FSelected;Action.Key:=R.Key;Action.Flag:=Flag;Action.ChoicePageToken:=FPage.PageToken
      end;
      hrrSortAsc,hrrSortDesc,hrrSortRemove,hrrSortEarlier,hrrSortLater,hrrSortOnlyAsc,hrrSortOnlyDesc:begin
        Action.Kind:=rhaSetSort;Action.Sort:=Copy(FState.Sort);At:=-1;
        for I:=0 to High(Action.Sort) do if Action.Sort[I].Column.Matches(R.Key) then At:=I;
        case R.Kind of
          hrrSortOnlyAsc,hrrSortOnlyDesc:begin
            SetLength(Action.Sort,1);Action.Sort[0]:=TRuneHeaderSortTerm.Make(R.Key,R.Kind=hrrSortOnlyDesc)
          end;
          hrrSortAsc,hrrSortDesc:begin
            if not FState.AllowMultiSort then begin SetLength(Action.Sort,1);At:=0 end
            else if At<0 then begin At:=Length(Action.Sort);SetLength(Action.Sort,At+1) end;
            Action.Sort[At]:=TRuneHeaderSortTerm.Make(R.Key,R.Kind=hrrSortDesc)
          end;
          hrrSortRemove:begin
            if At<0 then Exit;for I:=At to High(Action.Sort)-1 do Action.Sort[I]:=Action.Sort[I+1];SetLength(Action.Sort,Length(Action.Sort)-1)
          end;
          hrrSortEarlier,hrrSortLater:begin
            J:=At;if R.Kind=hrrSortEarlier then Dec(J) else Inc(J);
            if (At<0) or (J<0) or (J>High(Action.Sort)) then Exit;
            Term:=Action.Sort[At];Action.Sort[At]:=Action.Sort[J];Action.Sort[J]:=Term
          end
        end
      end;
      hrrWidthEdit:begin FWidthDraft:=Text;Local:=True end;
      hrrSetWidth:begin
        if (FWidthDraft='') or (Length(FWidthDraft)>4) then Exit;
        for N:=1 to Length(FWidthDraft) do if (FWidthDraft[N]<'0') or (FWidthDraft[N]>'9') then Exit;
        if not TryStrToInt(FWidthDraft,N) then Exit;
        Action.Kind:=rhaSetWidth;Action.Column:=R.Key;Action.Width:=N
      end;
      hrrAutoFit:begin Action.Kind:=rhaAutoFit;Action.Column:=R.Key end
    end;
    if Local then Result:=rpdHandled
    else if CaptureAction(Event,Action,Cardinal(Delta)) then begin
      FTextPending:=R.Kind=hrrFilterEdit;
      if TrackFilterDraft then RememberProgrammaticFilterProof(Action);
      Result:=rpdHandled end
    else FNeedRebuild:=True // restore actual committed check state; no owner operation
  except
    on ERuneHeaderError do FNeedRebuild:=True;
    on ERuneProtocolError do FNeedRebuild:=True
    end
  finally FHandling:=False end
end;
function TRuneHeaderCompanion.Pump:TRuneHeaderCompanionTurn;
var R:TRuneHeaderResult;NowMs:UInt64;D:TRuneHostController;H:TRuneTableHeaderController;A:TComponent;Receipt:TRuneHeaderReceipt;
  TrackFilterDraft:Boolean;Fresh:TRuneHeaderSnapshot;
  procedure Retired;
  begin
    CancelPending;FEnabled:=False;FDependencyLost:=False;FNeedRebuild:=False;
    if FPaneState<>rhpsIdle then FPaneTerminal:=True;
    Result:=rhctRetired
  end;
begin
  OwnerOnly;Result:=rhctIdle;
  if FHandling or FBuilding or FTurning then Exit;
  if (FDoc<>nil) and FDoc.CallbackActive then Exit;
  FTurning:=True;
  try
    D:=FDoc;H:=FHeader;A:=FAuthority;
    if not SameLive(D,H,A) or not H.Active then begin Retired;Exit end;
    if FPaneTerminal then Exit(rhctRetired);
    case FPaneState of
      rhpsCaptured:begin
        if not ValidatePane(rhppBeforeDetach) then Exit(rhctWait);
        FPaneState:=rhpsOffered;Exit(rhctPaneDetached)
      end;
      rhpsOffered,rhpsTaken,rhpsCommitted,rhpsAwaitDrawn:Exit(rhctWait)
    end;
    if FReceiptPending then begin
      if not D.Attached or (D.Generation<>FGeneration) or not Assigned(FClock) then begin Retired;Exit end;
      NowMs:=FClock();
      if not SameLive(D,H,A) or not D.Attached or (D.Generation<>FGeneration) or
        not H.Active or (NowMs<FLastClock) then begin Retired;Exit end;
      FLastClock:=NowMs;if NowMs<FDeadline then Exit(rhctWait);
      TrackFilterDraft:=FTextPending and ProgrammaticFilterProofCurrent;
      Receipt:=FReceipt;FReceiptPending:=False;FTextPending:=False;
      FReceipt:=Default(TRuneHeaderReceipt);FDeadline:=0;
      try R:=H.Dispatch(Receipt) except ForgetProgrammaticFilterProof;raise end;
      if not SameLive(D,H,A) or not D.Attached or (D.Generation<>FGeneration) or
        (R.View in [rhvRetired,rhvCleanupPending]) or not H.Active then begin Retired;Exit end;
      // The controller already consumed the exact receipt and published the
      // authoritative state once. Stage only a complete matching committed
      // or proven unchanged filter; remain dirty until exact fresh rebuild.
      if TrackFilterDraft then begin
        try
          Fresh:=H.Snapshot;
          if ExactPublishedFilterSettlement(R,FProgrammaticFilterProofBefore,Fresh,FProgrammaticFilterProofCriterion) then
            FProgrammaticFilterProofPublished:=Fresh.Stamp
          else ForgetProgrammaticFilterProof
        except ForgetProgrammaticFilterProof;raise end
      end else ForgetProgrammaticFilterProof;
      FNeedRebuild:=True;FRefreshDraft:=True;FOffset:=0
    end;
    if FNeedRebuild then begin FEnabled:=False;Result:=rhctRebuildDetached end
  finally FTurning:=False end
end;
function TRuneHeaderCompanion.NeedsTurn:Boolean;
begin OwnerOnly;Result:=not FTurning and (FReceiptPending or FNeedRebuild or FDependencyLost or
  ((FPaneState=rhpsCaptured) and not FPaneTerminal)) end;
{$IFDEF RUNE_HEADER_COMPANION_SELFTEST}
type
  TPaneConfigProbe=class(TComponent)
  public
    SemanticCalls,WakeCalls,ColumnCalls:Integer;
    function Witness(const Event:TRuneHostEvent;const Requested:TRuneHeaderPaneMode;
      const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
    function Validate(const Request:TRuneHeaderPaneRequest;Phase:TRuneHeaderPanePhase;
      NewTreeGeneration:UInt64):Boolean;
    function SemanticWitness(const Target:TRuneHeaderProgrammaticPaneTarget;
      Requested:TRuneHeaderPaneMode;out W:TRuneHeaderIngress):Boolean;
    procedure WakeSemantic;
    function ColumnWitness(const Target:TRuneHeaderProgrammaticPaneTarget;
      const Column:TRuneTableKey;out W:TRuneHeaderIngress):Boolean;
  end;
function TPaneConfigProbe.Witness(const Event:TRuneHostEvent;const Requested:TRuneHeaderPaneMode;
  const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
begin W:=Default(TRuneHeaderIngress);Result:=False end;
function TPaneConfigProbe.Validate(const Request:TRuneHeaderPaneRequest;Phase:TRuneHeaderPanePhase;
  NewTreeGeneration:UInt64):Boolean;
begin Result:=False end;
function TPaneConfigProbe.SemanticWitness(const Target:TRuneHeaderProgrammaticPaneTarget;
  Requested:TRuneHeaderPaneMode;out W:TRuneHeaderIngress):Boolean;
begin Inc(SemanticCalls);W:=Default(TRuneHeaderIngress);Result:=False end;
procedure TPaneConfigProbe.WakeSemantic;
begin Inc(WakeCalls) end;
function TPaneConfigProbe.ColumnWitness(const Target:TRuneHeaderProgrammaticPaneTarget;
  const Column:TRuneTableKey;out W:TRuneHeaderIngress):Boolean;
begin Inc(ColumnCalls);W:=Default(TRuneHeaderIngress);Result:=False end;
function RunRuneHeaderProgrammaticPaneSelfTests:Integer;
var C:TRuneHeaderCompanion;A,B:TPaneConfigProbe;T,U:TRuneHeaderProgrammaticPaneTarget;
  R:TRuneHeaderPaneRequest;N:Integer;Denied:Boolean;
  procedure Check(OK:Boolean);
  begin if not OK then Bad('neutral programmatic pane identity '+IntToStr(N+1));Inc(N) end;
begin
  N:=0;C:=TRuneHeaderCompanion.Create(nil);A:=TPaneConfigProbe.Create(nil);B:=TPaneConfigProbe.Create(nil);
  try
    Check(not C.TryReadProgrammaticPane(T) and not Assigned(C.FProgrammaticPaneWitness));
    Check(C.RequestProgrammaticPane(T,rhpmExpanded,R)=rhprRejected);
    Denied:=False;try C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic) except on ERuneHeaderError do Denied:=True end;
    Check(Denied);
    C.ConfigureCollapsibleToolbar(A,A.Witness,A.Validate);
    Denied:=False;try C.ConfigureProgrammaticPane(A,B.SemanticWitness,A.WakeSemantic) except on ERuneHeaderError do Denied:=True end;
    Check(Denied);
    Denied:=False;try C.ConfigureProgrammaticPane(A,A.SemanticWitness,B.WakeSemantic) except on ERuneHeaderError do Denied:=True end;
    Check(Denied);
    C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic);
    Check(Assigned(C.FProgrammaticPaneWitness) and Assigned(C.FProgrammaticPaneWake));
    Check(not C.TryReadProgrammaticPane(T) and (C.RequestProgrammaticPane(T,rhpmCollapsed,R)=rhprRejected));
    Check((A.SemanticCalls=0) and (A.WakeCalls=0));
    Check(C.ProgrammaticPaneDraftClean);
    // This exact negative-only helper is used only after real receiver and
    // edit/state payload validation in RouteEvent. Test the pure state
    // transition, not a fabricated native callback.
    T.FEpoch:=C.FProgrammaticPaneEpoch;C.InvalidateProgrammaticPaneTarget(False);
    Check((C.FProgrammaticPaneEpoch>T.FEpoch) and C.ProgrammaticPaneDraftClean);
    T.FEpoch:=C.FProgrammaticPaneEpoch;C.InvalidateProgrammaticPaneTarget(True);
    Check((C.FProgrammaticPaneEpoch>T.FEpoch) and not C.ProgrammaticPaneDraftClean and C.ProgrammaticPaneDraftHeld);
    C.InvalidateProgrammaticPaneTarget(False);
    Check(not C.ProgrammaticPaneDraftClean);
    C.CollapsibleToolbar:=False;
    Check(not Assigned(C.FProgrammaticPaneWitness) and not Assigned(C.FProgrammaticPaneWake));
    C.ConfigureCollapsibleToolbar(A,A.Witness,A.Validate);C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic);
    Check(C.ProgrammaticPaneDraftClean and not C.ProgrammaticPaneDraftHeld);
    C.FProgrammaticPaneEpoch:=High(UInt64);C.InvalidateProgrammaticPaneTarget(False);
    Check((C.FProgrammaticPaneEpoch=High(UInt64)) and not C.ProgrammaticPaneDraftClean);
    A.Free;A:=nil;
    Check((C.FPaneConfigAuthority=nil) and not Assigned(C.FProgrammaticPaneWitness) and not Assigned(C.FProgrammaticPaneWake));
    C.CollapsibleToolbar:=False;
    T:=Default(TRuneHeaderProgrammaticPaneTarget);Check(not T.Matches(T));
    T.FViewScope:=2;T.FAttachment:=3;T.FGeneration:=4;T.FReceiverSerial:=5;T.FEpoch:=6;T.FMode:=rhpmCollapsed;
    T.FStamp.Source:=7;T.FStamp.Columns:=8;T.FStamp.Filters:=9;T.FStamp.Order:=10;T.FStamp.Choices:=11;
    U:=T;Check(T.Matches(U));Inc(U.FViewScope);Check(not T.Matches(U));
    U:=T;Inc(U.FAttachment);Check(not T.Matches(U));
    U:=T;Inc(U.FGeneration);Check(not T.Matches(U));U:=T;Inc(U.FReceiverSerial);Check(not T.Matches(U));
    U:=T;Inc(U.FEpoch);Check(not T.Matches(U));U:=T;Inc(U.FLastPaneToken);Check(not T.Matches(U));
    U:=T;U.FMode:=rhpmExpanded;Check(not T.Matches(U));
    U:=T;Inc(U.FStamp.Source);Check(not T.Matches(U));
    Check(C.RequestProgrammaticPane(T,rhpmExpanded,R)=rhprRejected);
    Check(not C.TryReadPaneRequest(R) and (C.PaneMode=rhpmCollapsed));
    C.Close
  finally B.Free;A.Free;C.Free end;
  Result:=N
end;
function RunRuneHeaderProgrammaticColumnSettingsSelfTests:Integer;
var C:TRuneHeaderCompanion;A,B:TPaneConfigProbe;T:TRuneHeaderProgrammaticPaneTarget;
  R,Q:TRuneHeaderPaneRequest;Key,Other:TRuneTableKey;Old:TRuneHeaderSnapshot;
  Routes:TRuneHeaderRoutes;Claims:TRuneRouteKeys;J:string;N,I,FilterCount:Integer;Denied:Boolean;
  procedure Check(OK:Boolean);
  begin if not OK then Bad('neutral column Settings '+IntToStr(N+1));Inc(N) end;
  procedure Configure;
  begin
    C.Compact:=True;C.ConfigureCollapsibleToolbar(A,A.Witness,A.Validate);
    C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic)
  end;
begin
  N:=0;C:=TRuneHeaderCompanion.Create(nil);A:=TPaneConfigProbe.Create(nil);B:=TPaneConfigProbe.Create(nil);
  try
    T:=Default(TRuneHeaderProgrammaticPaneTarget);Key:=TRuneTableKey.Unsigned(High(UInt64));
    Other:=TRuneTableKey.Signed(Low(Int64));
    Check(C.RequestProgrammaticColumnSettings(T,Key,R)=rhprRejected);
    Denied:=False;try C.ConfigureProgrammaticColumnSettings(A,A.ColumnWitness) except on ERuneHeaderError do Denied:=True end;
    Check(Denied);Configure;
    Check(not Assigned(C.FProgrammaticColumnWitness));
    Denied:=False;try C.ConfigureProgrammaticColumnSettings(A,B.ColumnWitness) except on ERuneHeaderError do Denied:=True end;
    Check(Denied);C.ConfigureProgrammaticColumnSettings(A,A.ColumnWitness);
    Check(Assigned(C.FProgrammaticColumnWitness));
    Check((C.RequestProgrammaticColumnSettings(T,Key,R)=rhprRejected) and (A.ColumnCalls=0) and (A.WakeCalls=0));
    SetLength(C.FState.Columns,3);SetLength(C.FState.VisibleOrder,2);
    C.FState.Columns[0].Key:=Other;C.FState.Columns[1].Key:=Key;C.FState.Columns[2].Key:=TRuneTableKey.Text('third');
    for I:=0 to 2 do begin
      C.FState.Columns[I].Caption:='Column '+IntToStr(I+1);C.FState.Columns[I].Eligible:=True;
      C.FState.Columns[I].Visible:=I<2;C.FState.Columns[I].Capabilities:=[rhcFilter];
      C.FState.Columns[I].Operators:=[rhoEqual];C.FState.Columns[I].ValueKinds:=[rhsText];
      C.FState.Columns[I].MinWidth:=28;C.FState.Columns[I].MaxWidth:=4096;C.FState.Columns[I].EffectiveWidth:=100
    end;
    C.FState.VisibleOrder[0]:=Other;C.FState.VisibleOrder[1]:=Key;
    C.FState.Stamp.Source:=1;C.FState.Stamp.Columns:=2;C.FState.Stamp.Filters:=3;C.FState.Stamp.Order:=4;C.FState.Stamp.Choices:=5;
    C.FState.AllowZeroVisible:=True;C.FState.Validate;
    Check((C.FState.SourceTotal=0) and (C.FilterColumnIndex(Key)=1) and (C.FilterColumnIndex(Other)=0));
    Check((C.FilterColumnIndex(C.FState.Columns[2].Key)<0) and (C.FilterColumnIndex(TRuneTableKey.Text('missing'))<0));
    C.FState.Columns[1].Eligible:=False;C.FState.Columns[1].Mandatory:=True;
    Check(C.FilterColumnIndex(Key)=1);C.FState.Columns[1].Eligible:=True;C.FState.Columns[1].Mandatory:=False;
    C.FState.Columns[1].Capabilities:=[];Check(C.FilterColumnIndex(Key)<0);C.FState.Columns[1].Capabilities:=[rhcFilter];
    C.FState.VisibleOrder[1]:=Other;Check(C.FilterColumnIndex(Key)<0);C.FState.VisibleOrder[1]:=Key;
    C.FState.Columns[1].Visible:=False;Check(C.FilterColumnIndex(Key)<0);C.FState.Columns[1].Visible:=True;
    Check(C.FilterColumnIndex(Default(TRuneTableKey))<0);
    // Pure immutable request identity, not an owner/native receipt. No live
    // attach or owner callback is fabricated to claim a positive action.
    R:=Default(TRuneHeaderPaneRequest);R.FToken:=1;R.FAttachment:=2;R.FTreeGeneration:=3;R.FReceiverSerial:=4;
    R.FFromMode:=rhpmCollapsed;R.FToMode:=rhpmExpanded;R.FIntent:=rhpiColumnSettings;R.FColumn:=Key;
    R.FOwnerStamp:=C.FState.Stamp;R.FIngress.Origin:=rhoExplicitProgrammatic;
    R.FIngress.Attachment:=2;R.FIngress.Scope:=3;R.FIngress.Generation:=3;R.FIngress.Serial:=4;
    Q:=R;Check(R.Matches(Q));Q.FColumn:=Other;Check(not R.Matches(Q));
    Q:=R;Q.FIntent:=rhpiMode;Check(not R.Matches(Q));Q:=R;Q.FFromMode:=rhpmExpanded;Check(not R.Matches(Q));
    Q:=R;Q.FIngress.Origin:=rhoPresentedNative;Check(not R.Matches(Q));Q:=R;Inc(Q.FOwnerStamp.Source);Check(not R.Matches(Q));
    // Test the actual detached local helper with a synthetic weak method
    // pointer only. No live authority/Drawn/native behavior claimed.
    C.FAuthority:=A;
    Check(C.ColumnSettingsIntentCurrent(R));Q:=R;Q.FFromMode:=rhpmExpanded;Check(C.ColumnSettingsIntentCurrent(Q));
    C.FProgrammaticPaneEpoch:=High(UInt64);Check(C.ColumnSettingsIntentCurrent(Q) and not C.ProgrammaticPaneDraftClean);
    C.FProgrammaticPaneEpoch:=1;
    Q:=R;Q.FToMode:=rhpmCollapsed;Check(not C.ColumnSettingsIntentCurrent(Q));
    C.FSelected:=Other;C.FSearch:='old search';C.FTextDraft:='old filter';C.FWidthDraft:='old width';C.FOffset:=9;
    C.FPage.PageToken:=9;Old:=C.FState.Clone;
    C.SelectDetachedSettingsColumn(R);
    Check(C.FSelected.Matches(Key) and C.FSettingsView and C.FRefreshDraft);
    Check((C.FSearch='') and (C.FTextDraft='') and (C.FWidthDraft='') and (C.FOffset=0) and (C.FPage.PageToken=0));
    Check(C.FState.SameState(Old) and (A.ColumnCalls=0) and (A.SemanticCalls=0));
    Check(not C.ColumnSettingsLocalMatches(R));C.FRefreshDraft:=False;
    Check(C.ColumnSettingsLocalMatches(R));C.FState.Columns[1].Capabilities:=[rhcFilter,rhcReadChoices];
    Check(not C.ColumnSettingsLocalMatches(R));C.FPage.PageToken:=8;C.FPage.Column:=Other;C.FPage.Stamp:=C.FState.Stamp;
    Check(not C.ColumnSettingsLocalMatches(R));C.FPage.Column:=Key;Check(C.ColumnSettingsLocalMatches(R));
    Check(not C.ColumnSettingsInstalled(R)); // a synthetic detached cache is not the live controller
    C.FPage.Offset:=1;Check(not C.ColumnSettingsLocalMatches(R));C.FPage.Offset:=0;
    C.FPaneMode:=rhpmExpanded;C.FSerial:=1;J:=C.BuildTree(Routes,Claims);FilterCount:=0;
    for I:=0 to High(Routes) do if Routes[I].Kind=hrrApplyFilter then begin
      Inc(FilterCount);Check(Routes[I].Key.Matches(Key)) end;
    Check((FilterCount=1) and (Pos('Column 2',J)>0));
    C.InvalidateProgrammaticPaneTarget(True);Check(not C.ColumnSettingsIntentCurrent(R) and not C.ColumnSettingsLocalMatches(R));
    C.FAuthority:=nil;C.Close;
    Check(not Assigned(C.FProgrammaticColumnWitness));Configure;C.ConfigureProgrammaticColumnSettings(A,A.ColumnWitness);
    C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic);Check(not Assigned(C.FProgrammaticColumnWitness));
    C.ConfigureProgrammaticColumnSettings(A,A.ColumnWitness);A.Free;A:=nil;
    Check(not Assigned(C.FProgrammaticColumnWitness));C.Close
  finally
    C.FAuthority:=nil;C.Close;B.Free;A.Free;C.Free
  end;
  Result:=N
end;
function RunRuneHeaderCompanionPaneSelfTests:Integer;
var C:TRuneHeaderCompanion;Probe:TPaneConfigProbe;Routes,OldRoutes:TRuneHeaderRoutes;Claims:TRuneRouteKeys;
  Json,OldJson:string;J:TRuneBindingJson;N,V:TRuneJsonValue;R,Q:TRuneHeaderPaneRequest;
  Passed,I:Integer;Denied:Boolean;
  procedure Check(OK:Boolean);
  begin if not OK then Bad('neutral pane selftest '+IntToStr(Passed+1));Inc(Passed) end;
begin
  Passed:=0;C:=TRuneHeaderCompanion.Create(nil);
  try
    Check(not C.CollapsibleToolbar and (C.PaneMode=rhpmCollapsed) and (Ord(rhctRetired)=3));
    Check(Ord(hrrPaneExpand)=Ord(hrrAutoFit)+1);
    Probe:=TPaneConfigProbe.Create(nil);
    try
      C.ConfigureCollapsibleToolbar(Probe,Probe.Witness,Probe.Validate);
      Check(C.CollapsibleToolbar and (C.FPaneConfigAuthority=Probe) and Assigned(C.FPaneWitness));
      C.CollapsibleToolbar:=False;
      Check((C.FPaneConfigAuthority=nil) and not Assigned(C.FPaneWitness) and not Assigned(C.FPaneValidate));
      C.ConfigureCollapsibleToolbar(Probe,Probe.Witness,Probe.Validate)
    finally Probe.Free end;
    Check((C.FPaneConfigAuthority=nil) and not Assigned(C.FPaneWitness) and not Assigned(C.FPaneValidate));
    C.CollapsibleToolbar:=False;
    C.FSerial:=9;C.FState.AllowZeroVisible:=True;
    SetLength(C.FState.Columns,2);
    for I:=0 to 1 do begin
      C.FState.Columns[I].Key:=TRuneTableKey.Signed(I+1);
      C.FState.Columns[I].Caption:='Column '+IntToStr(I+1);
      C.FState.Columns[I].Eligible:=True;C.FState.Columns[I].Visible:=I=0;
      C.FState.Columns[I].Capabilities:=[rhcVisibility]
    end;
    OldJson:=C.BuildTree(OldRoutes,Claims);C.CollapsibleToolbar:=False;
    Json:=C.BuildTree(Routes,Claims);
    Check((OldJson=Json) and (Length(Routes)=Length(OldRoutes)));
    for I:=0 to High(Routes) do
      if (Routes[I].Id<>OldRoutes[I].Id) or (Routes[I].Kind<>OldRoutes[I].Kind) or
        (Routes[I].EventKind<>OldRoutes[I].EventKind) then Bad('default route byte regression');
    Check(Pos('"align":"client"',Json)>0);
    C.CollapsibleToolbar:=True;C.FTextDraft:='unsubmitted';C.FSearch:='search';C.FWidthDraft:='199';
    Json:=C.BuildTree(Routes,Claims);
    Check((Length(Routes)=1) and (Length(Claims)=1) and (Routes[0].Kind=hrrPaneExpand));
    Check((Pos('"text":"Columns 1/2"',Json)>0) and (Pos('"h":34',Json)>0) and (Pos('"kind":"scroll"',Json)=0));
    C.FState.Columns[0].Visible:=False;Json:=C.BuildTree(Routes,Claims);
    Check((Length(Routes)=1) and (Pos('"text":"Columns 0/2"',Json)>0));
    C.FPaneMode:=rhpmExpanded;C.Compact:=True;Json:=C.BuildTree(Routes,Claims);
    Check((Length(Routes)>1) and (Routes[0].Kind=hrrPaneCollapse));
    J:=TRuneBindingJson.Create(Json);
    try
      N:=J.Root.Field('children');
      Check((N<>nil) and (N.Count=2));
      V:=N.Child(0).Field('align');Check((V<>nil) and (V.Text='top'));
      V:=N.Child(1).Field('align');Check((V<>nil) and (V.Text='client'))
    finally J.Free end;
    Check((C.FTextDraft='unsubmitted') and (C.FSearch='search') and (C.FWidthDraft='199'));
    Check(not C.TryReadPaneRequest(R) and not C.TryTakePaneRequest(R) and not C.ConfirmPaneDrawn(R));
    // Test-only local pending identity, never an owner/native witness or source receipt.
    C.FPaneToken:=7;C.FPaneRequest.FToken:=7;C.FPaneRequest.FAttachment:=21;
    C.FPaneRequest.FTreeGeneration:=4;C.FPaneRequest.FReceiverSerial:=9;
    C.FPaneRequest.FFromMode:=rhpmExpanded;C.FPaneRequest.FToMode:=rhpmCollapsed;
    C.FPaneState:=rhpsTaken;
    Check(C.TryReadPaneRequest(R) and (R.Token=7) and (R.ToMode=rhpmCollapsed));
    Check(not C.TryTakePaneRequest(Q) and not C.ConfirmPaneDrawn(R));
    Q:=R;Inc(Q.FToken);Denied:=False;
    try C.RetirePaneDetached(Q) except on ERuneHeaderError do Denied:=True end;
    Check(Denied and C.TryReadPaneRequest(Q) and (Q.Token=R.Token));
    Denied:=False;try C.CancelPaneRequest(R) except on ERuneHeaderError do Denied:=True end;
    Check(Denied and C.TryReadPaneRequest(Q) and not C.FEnabled);
    Denied:=False;try C.Close except on ERuneHeaderError do Denied:=True end;Check(Denied);
    Denied:=False;try C.CommitPaneDetached(R) except on ERuneHeaderError do Denied:=True end;
    Check(Denied and C.TryReadPaneRequest(Q) and (C.PaneMode=rhpmExpanded));
    C.RetirePaneDetached(R);
    Check(not C.TryReadPaneRequest(Q) and C.FPaneTerminal and not C.FEnabled);
    C.Close;
    Check((C.PaneMode=rhpmCollapsed) and (C.FPaneToken=7) and not C.FPaneTerminal)
  finally C.Free end;
  Result:=Passed
end;
function RunRuneHeaderProgrammaticFilterSettlementSelfTests:Integer;
var C:TRuneHeaderCompanion;A:TPaneConfigProbe;S,T:TRuneHeaderSnapshot;Old:TRuneHeaderStamp;
  Criterion,Other:TRuneHeaderCriterion;Outcome:TRuneHeaderResult;N:Integer;
  procedure Check(OK:Boolean);
  begin if not OK then Bad('programmatic filter settlement '+IntToStr(N+1));Inc(N) end;
begin
  N:=0;C:=TRuneHeaderCompanion.Create(nil);A:=TPaneConfigProbe.Create(nil);
  try
    C.Compact:=True;C.ConfigureCollapsibleToolbar(A,A.Witness,A.Validate);
    C.ConfigureProgrammaticPane(A,A.SemanticWitness,A.WakeSemantic);C.ConfigureProgrammaticColumnSettings(A,A.ColumnWitness);
    C.InvalidateProgrammaticPaneTarget(True);Check(C.ProgrammaticPaneDraftHeld);
    Old:=Default(TRuneHeaderStamp);Old.Source:=7;Old.Columns:=2;Old.Filters:=3;Old.Order:=4;Old.Choices:=5;
    S:=Default(TRuneHeaderSnapshot);S.Stamp:=Old;Inc(S.Stamp.Filters);
    SetLength(S.Columns,2);S.Columns[0].Key:=TRuneTableKey.Signed(1);S.Columns[1].Key:=TRuneTableKey.Unsigned(1);
    S.Columns[1].Eligible:=True;S.Columns[1].Visible:=True;S.Columns[1].FilterActive:=True;
    S.Columns[1].Capabilities:=[rhcFilter];Criterion:=Default(TRuneHeaderCriterion);Criterion.Column:=S.Columns[1].Key;
    Criterion.OperatorKind:=rhoOwnerRaw;SetLength(Criterion.Values,1);Criterion.Values[0]:=TRuneHeaderScalar.Text('absent');
    SetLength(S.Criteria,1);S.Criteria[0]:=Criterion.Clone;
    Outcome.Effect:=rheCommitted;Outcome.View:=rhvPublished;
    Check(ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    // Source effect alone never grants a fresh target; new tree and same
    // authoritative criterion/text must both be proven before clean.
    Check(C.ProgrammaticPaneDraftHeld);
    Check(ExactRebuiltFilterDraft(S.Stamp,S,Criterion,'absent','absent',9,10,4,5));
    Check(not ExactRebuiltFilterDraft(S.Stamp,S,Criterion,'absent','other',9,10,4,5));
    Check(not ExactRebuiltFilterDraft(S.Stamp,S,Criterion,'absent','absent',9,9,4,5));
    Check(not ExactRebuiltFilterDraft(S.Stamp,S,Criterion,'absent','absent',9,10,4,4));
    T:=S.Clone;Inc(T.Stamp.Choices);
    Check(not ExactRebuiltFilterDraft(S.Stamp,T,Criterion,'absent','absent',9,10,4,5));
    Other:=Criterion.Clone;Other.Column:=S.Columns[0].Key;
    Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Other));
    Other:=Criterion.Clone;Other.Values[0]:=TRuneHeaderScalar.Text('changed');
    Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Other));
    T:=S.Clone;T.Columns[1].Visible:=False;Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    T:=S.Clone;T.Columns[1].FilterActive:=False;Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    T:=S.Clone;T.Stamp:=Old;Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    Outcome.Effect:=rheIndeterminate;Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    Outcome.Effect:=rheRejected;Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    Outcome.Effect:=rheUnchanged;Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    T:=S.Clone;T.Stamp:=Old;Check(ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    Check(ExactRebuiltFilterDraft(T.Stamp,T,Criterion,'absent','absent',9,10,4,5));
    Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Other));
    T.Criteria[0].Values[0]:=TRuneHeaderScalar.Text('changed');
    Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    T:=S.Clone;T.Stamp:=Old;Outcome.View:=rhvCurrent;
    Check(not ExactPublishedFilterSettlement(Outcome,Old,T,Criterion));
    Outcome.Effect:=rheCommitted;Outcome.View:=rhvRetired;Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    Outcome.View:=rhvCleanupPending;Check(not ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    // No live captured receipt/owner/attached rebuilt tree: even with an
    // asserted local clean-looking snapshot the hold must not be cleared.
    C.FProgrammaticFilterProofPublished:=S.Stamp;C.FProgrammaticFilterProofCriterion:=Criterion.Clone;
    C.CompleteProgrammaticFilterRebuild;
    Check(C.ProgrammaticPaneDraftHeld and not C.FProgrammaticFilterProofPublished.Valid);
    C.InvalidateProgrammaticPaneTarget(False);Check(C.ProgrammaticPaneDraftHeld);
    // Pure local lifecycle: a known current rejected Search/Width/invalid
    // edit while the preceding filter is pending must only retire proof.
    // Never fabricate a controller receipt/native gesture or dispatch it.
    C.FProgrammaticFilterProofPublished:=S.Stamp;C.FProgrammaticFilterProofCriterion:=Criterion.Clone;
    C.FReceiptPending:=True;C.FTextPending:=True;C.FProgrammaticPaneEpoch:=10;
    C.RejectCurrentProgrammaticDraft;
    Check(C.FReceiptPending and C.FTextPending);
    Check(C.ProgrammaticPaneDraftHeld and not C.FProgrammaticFilterProofPublished.Valid and
      not C.FProgrammaticFilterProofCriterion.Column.Valid);
    Check(C.FProgrammaticPaneEpoch=11);
    Outcome.Effect:=rheCommitted;Outcome.View:=rhvPublished;
    Check(ExactPublishedFilterSettlement(Outcome,Old,S,Criterion));
    C.FReceiptPending:=False;C.FTextPending:=False;
    C.CompleteProgrammaticFilterRebuild;Check(C.ProgrammaticPaneDraftHeld);
    C.CollapsibleToolbar:=False
  finally A.Free;C.Free end;
  Result:=N
end;
{$ENDIF}
end.
