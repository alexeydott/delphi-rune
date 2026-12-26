// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneManagedMenus;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneErrors, RuneRibbon;

type
  /// <summary>The exact lifecycle or source action offered to a managed menu provider.</summary>
  TRuneManagedMenuKind = (rmmRequested, rmmOpened, rmmClosed, rmmAction);
  /// <summary>Logical close reason; a close without a presented witness is not a native CloseUp.</summary>
  TRuneManagedMenuCloseReason = (rmcNone, rmcDismissed, rmcReplaced, rmcBranchChanged,
    rmcInvalidated, rmcRejected, rmcDeactivated, rmcOutsideObserved, rmcOwnerDeactivated);
  /// <summary>Regular one-shot menu (default) or persistent owner-accepted checked list.</summary>
  /// <remarks>The persistent profile keeps the popup open for accepted toggles. Only complete, ordered owner
  /// acknowledgements publish checked state; there is no optimistic mutation or implicit source close commit.</remarks>
  TRuneManagedMenuProfile = (rmpRegular, rmpPersistentChecked);
  /// <summary>One authoritative source checkbox occurrence in the ordered accepted selection.</summary>
  TRuneManagedCheckedRow = record
    /// <summary>Exact occurrence ID from the authoritative opened subtree.</summary>
    Id: string;
    /// <summary>Authoritative owner checked state.</summary>
    Pressed: Boolean;
  end;
  /// <summary>Complete ordered selection including disabled and hidden source rows.</summary>
  TRuneManagedCheckedRows = array of TRuneManagedCheckedRow;

  /// <summary>Stable menu identity and nonzero application-owned provider incarnation.</summary>
  TRuneManagedMenuDeclaration = record
    /// <summary>Exact ID of an empty Menu in the current RibbonX document.</summary>
    Id: string;
    /// <summary>Nonzero provider token. Do not recycle it for a different source incarnation.</summary>
    Provider: UInt64;
    /// <summary>Explicit menu profile. Default rmpRegular preserves ordinary behavior.</summary>
    Profile: TRuneManagedMenuProfile;
  end;
  /// <summary>Bounded owner declarations, including nested menus from a requested reply.</summary>
  TRuneManagedMenuDeclarations = array of TRuneManagedMenuDeclaration;
  /// <summary>One copied, exact offer. Receipt values are protocol identities, not native object pointers.</summary>
  TRuneManagedMenuOffer = record
    /// <summary>One-use native offer ticket.</summary>
    Ticket: UInt64;
    /// <summary>Exact Ribbon model generation.</summary>
    Generation: UInt64;
    /// <summary>Exact Ribbon model revision.</summary>
    Revision: UInt64;
    /// <summary>Continuous GUI scope.</summary>
    GuiScope: UInt64;
    /// <summary>Exact native gesture identity.</summary>
    Gesture: UInt64;
    /// <summary>Exact logical branch identity.</summary>
    Branch: UInt64;
    /// <summary>Exact provider request identity.</summary>
    Request: UInt64;
    /// <summary>Non-reused source provider token.</summary>
    Provider: UInt64;
    /// <summary>Exact owner epoch.</summary>
    Epoch: UInt64;
    /// <summary>Requested, Opened, Closed, or Action.</summary>
    Kind: TRuneManagedMenuKind;
    /// <summary>Exact Ribbon mount ID.</summary>
    Mount: string;
    /// <summary>Exact action leaf ID, empty when absent.</summary>
    Leaf: string;
    /// <summary>Exact ordered nonempty menu path.</summary>
    Path: array of string;
    /// <summary>Whether the provider's presented lifecycle is acknowledged, not merely logically open.</summary>
    Presented: Boolean;
    /// <summary>Logical close reason for Closed, None otherwise.</summary>
    Reason: TRuneManagedMenuCloseReason;
    /// <summary>Whether an Action carries a desired checked state.</summary>
    HasPressed: Boolean;
    /// <summary>Desired checked state, valid only when HasPressed is True.</summary>
    Pressed: Boolean;
    /// <summary>Zero denotes an absent presentation frame.</summary>
    DrawnFrame: UInt64;
    /// <summary>Native bounded-region session, zero for full embedded mode.</summary>
    NativeSession: UInt64;
    /// <summary>Exact native viewport incarnation, zero when absent.</summary>
    NativeViewport: UInt64;
    /// <summary>Actual native presentation frame, zero when absent.</summary>
    NativeFrame: UInt64;
    /// <summary>Exact native popup token, zero when absent.</summary>
    NativePopup: UInt64;
    /// <summary>Current native binding generation for a bounded-region offer.</summary>
    NativeBinding: Cardinal;
    /// <summary>Persistent checked profile has an exact source snapshot, not an optimistic toggle.</summary>
    Profile: TRuneManagedMenuProfile;
    /// <summary>Nonzero strictly increasing owner selection revision after successful population or checked acknowledgement.</summary>
    SourceRevision: UInt64;
    /// <summary>Complete exact ordered accepted selection, including hidden or disabled checkbox rows.</summary>
    CheckedState: TRuneManagedCheckedRows;
    /// <summary>Sticky accepted owner action, even when selected values return to the initial state.</summary>
    Dirty: Boolean;
    /// <summary>Only this exact Closed offer authorizes a persistent source close commit.</summary>
    Commit: Boolean;
    /// <summary>True only after this exact claimed root-replacement Closed turn begins source execution.</summary>
    /// <remarks>This permits one explicit source patch reply, not a new source callback or commit permission.
    /// Ordinary external model patches still retire the inert next-root continuation.</remarks>
    RootSwitchSourceExecution:Boolean;
    /// <summary>True when all native region witness fields are present.</summary>
    function HasNativeWitness: Boolean;
  end;
  /// <summary>Owner reply for a Requested population or a persistent checked Action.</summary>
  /// <remarks>Requested supplies complete menuContents XML and any nested provider declarations.
  /// Persistent checked Action supplies a strictly newer SelectionRevision and the complete Selection in
  /// exactly the offered order; ContentsXml and Nested must be empty. A begun root replacement Closed source may
  /// return one explicit authoritative patch, separate from ordinary external model updates. Other offers require
  /// an empty reply. Returning False rejects the callback; no uncertain or rejected source action is retried.</remarks>
  TRuneManagedMenuReply = record
    /// <summary>Complete menuContents fragment for a Requested offer.</summary>
    ContentsXml: string;
    /// <summary>Exact explicit provider declarations for nested dynamic menus.</summary>
    Nested: TRuneManagedMenuDeclarations;
    /// <summary>New authoritative owner revision for a persistent checked Action.</summary>
    SelectionRevision: UInt64;
    /// <summary>Complete ordered post-action source readback. No optimistic or partial state.</summary>
    Selection: TRuneManagedCheckedRows;
    /// <summary>Optional typed authoritative model delta from the begun root-switch Closed source.</summary>
    /// <remarks>Only use when Offer.RootSwitchSourceExecution is True, after original source success.
    /// Build from exact current source readback. A destination/ancestry change retires continuation,
    /// not the actual source publication. An empty Fields set means no publication.</remarks>
    RootSwitchDelta:TRuneRibbonModelDelta;
    /// <summary>Exact current model generation/revision for the root-switch source delta CAS.</summary>
    /// <remarks>Zeroed unless RootSwitchDelta fields are present. Never read an unrelated/newer
    /// source model solely to rebase a stale delta.</remarks>
    RootSwitchExpected:TRuneRibbonVersion;
  end;
  /// <summary>Application supplies original live source behavior, never from inside a Rune C callback.</summary>
  /// <remarks>Use weak source identities and exact provider tokens. AcceptOffer validates the source incarnation
  /// and current permission without invoking business actions. Deliver runs after an exact native claim;
  /// it may update the owner or show a modal form, but must not destroy the borrowing controller while active.</remarks>
  TRuneManagedMenuProvider = class abstract(TComponent)
  public
    /// <summary>Check that this exact offer still belongs to the intended source and is eligible.</summary>
    function AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean; virtual; abstract;
    /// <summary>Run the original owner behavior once after a live source check and exact claim.</summary>
    /// <remarks>Requested returns a complete bounded reply. Opened follows actual presentation acknowledgement.
    /// Action is an already-consumed physical or keyboard gesture, not replayable. Persistent checked Action
    /// returns the complete ordered authoritative selection and a newer source revision; the popup remains open.
    /// Closed is durable cleanup. Presented alone is not permission to commit checked source changes:
    /// invoke the persistent source close business behavior only when Commit is True and the exact weak source
    /// incarnation and permission still agree. Unpresented, generic invalidated or uncertain closures must
    /// never synthesize a source close commitment.</remarks>
    function Deliver(const Offer: TRuneManagedMenuOffer; out Reply: TRuneManagedMenuReply): Boolean; virtual; abstract;
  end;
  /// <summary>Read-only toolkit attestation of the exact physically applied offer witness.</summary>
  TRuneMenuPresentationCheck = function(const Offer: TRuneManagedMenuOffer): Boolean of object;
  /// <summary>True while an existing native callback or guarded toolkit transition is active.</summary>
  TRuneMenuCallbackCheck = function: Boolean of object;
  /// <summary>Outcome of processing at most one owner offer.</summary>
  TRuneMenuDrainResult = (rmdIdle, rmdProcessed, rmdAwaitingPresentation, rmdBusy);

  /// <summary>Owner-thread dispatcher for one explicitly managed Ribbon mount; created by the host controller.</summary>
  /// <remarks>Dispatch one offer at a time on a deferred toolkit turn. Wake is transport only. No polling,
  /// native callback reentry, implicit source invocation, or automatic business retry. The controller owns the
  /// native host and this dispatcher. Reimport requires registering the new exact Ribbon generation; retain
  /// the same provider receiver for outstanding cleanup, and never recycle source provider tokens.</remarks>
  TRuneManagedMenus = class(TComponent)
  private
    FHost: PRuneHost;
    FMount: string;
    FProvider: TRuneManagedMenuProvider;
    FThread: NativeUInt;
    FActive, FReleaseWake, FReleaseWitness: Boolean;
    FRetiring, FServed, FPostAtIdle: Boolean;
    FTransportReleased, FReleaseProven: Boolean;
    FRetirementScope: TRuneMenuCallbackCheck;
    // Native admission allows at most 32 credited requests. These identities only guard teardown.
    FCredits: array[0..31] of record
      GuiScope, Epoch, Request, Provider: UInt64;
    end;
    FCreditCount: Integer;
    FCallbackCheck, FHostClosed: TRuneMenuCallbackCheck;
    FPresentationCheck: TRuneMenuPresentationCheck;
    FPresentationReceiver, FWakeReceiver, FCallbackReceiver: TComponent;
    FOnWake: TNotifyEvent;
    function TransportCurrent: Boolean;
    function CreditIndex(const O: TRuneManagedMenuOffer): Integer;
    procedure ForgetCredit(const O: TRuneManagedMenuOffer);
    procedure DeclineOffer(const O: TRuneManagedMenuOffer);
    function FinishOffer(const O: TRuneManagedMenuOffer; Success: Boolean): Integer;
    procedure OwnerOnly;
    procedure CompleteTransportRelease;
    function ReadOffer(out Offer: TRuneManagedMenuOffer): Boolean;
    procedure SetPresentationCheck(const Value: TRuneMenuPresentationCheck);
    procedure SetOnWake(const Value: TNotifyEvent);
    function Decline(Ticket: UInt64): Boolean;
    function CheckOpenedPresentation(const Offer: TRuneManagedMenuOffer): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Internal controller constructor. The borrowed host outlives this dispatcher.</summary>
    constructor Create(AOwner: TComponent; AHost: PRuneHost; const AMount: string;
      AProvider: TRuneManagedMenuProvider; ACallbackCheck: TRuneMenuCallbackCheck;
      AHostClosed: TRuneMenuCallbackCheck = nil); reintroduce;
    /// <summary>Prevent destruction before the exact installed transport and original close credits retire.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Veto live managed teardown while an original transport, close credit or native offer remains.</summary>
    /// <remarks>Call on the owner thread before native host destruction. Genuine weak provider removal is distinct from a lost dispatcher.</remarks>
    procedure CheckCanRetire;
    /// <summary>Release only borrowed references. Never destroys the host or invokes source handlers.</summary>
    destructor Destroy; override;
    /// <summary>Atomically opt the supplied empty menus into owner-managed dispatch at the exact native revision.</summary>
    procedure RegisterAt(Generation, Revision: UInt64; const Declarations: TRuneManagedMenuDeclarations);
    /// <summary>Schedule an owner turn through the installed transport. The transport must only post.</summary>
    procedure Wake;
    /// <summary>Start one new toolkit transport after the previous transport and its credits have retired.</summary>
    procedure StartTransport;
    /// <summary>Allow only settlement of previously claimed requests on the exact installed witness.</summary>
    procedure BeginTerminalDrain(const Witness: TRuneMenuPresentationCheck; const Scope: TRuneMenuCallbackCheck);
    /// <summary>Inspect the next native offer without claiming it or entering the provider.</summary>
    function NoPendingOffer: Boolean;
    /// <summary>Number of claimed requests whose original terminal cleanup is still outstanding.</summary>
    property OutstandingCloses: Integer read FCreditCount;
    /// <summary>True after a request was claimed during this transport lifetime.</summary>
    property HasServedRequest: Boolean read FServed;
    /// <summary>Detach only matching toolkit callbacks once the current owner turn returns.</summary>
    procedure ReleaseTransport(const WakeHandler: TNotifyEvent; const Witness: TRuneMenuPresentationCheck);
    /// <summary>Read, validate, claim, deliver and finish at most one exact offer; call outside all native callbacks.</summary>
    /// <remarks>Busy or awaiting a real applied presentation does not discard the offer; the toolkit must
    /// rearm on a later safe turn or applied frame. Declined/stale work never calls the business provider.</remarks>
    function DrainOne: TRuneMenuDrainResult;
    /// <summary>Retire the borrowed handle after successful native host destruction.</summary>
    procedure Retire;
    /// <summary>Exact managed Ribbon mount ID.</summary>
    property Mount: string read FMount;
    /// <summary>Weak provider receiver; nil when its component retires.</summary>
    property Provider: TRuneManagedMenuProvider read FProvider;
    /// <summary>True while validation, claim or delivery is in progress.</summary>
    property Active: Boolean read FActive;
    /// <summary>Must be set to a live toolkit component method that verifies actual presentation.</summary>
    property PresentationCheck: TRuneMenuPresentationCheck read FPresentationCheck write SetPresentationCheck;
    /// <summary>Nonblocking post-only callback. Unregister before releasing a noncomponent delivery ticket.</summary>
    property OnWake: TNotifyEvent read FOnWake write SetOnWake;
  end;

/// <summary>Decode one strict native offer, rejecting duplicate fields, invalid identities and wire types.</summary>
function DecodeRuneManagedMenuOffer(const Json: string): TRuneManagedMenuOffer;
/// <summary>Serialize exact bounded provider declarations without floating-point or locale conversion.</summary>
function EncodeRuneManagedMenuDeclarations(const Declarations: TRuneManagedMenuDeclarations): UTF8String;

{$IFDEF RUNE_MANAGED_MENU_WIRE_TESTS}
// Test-only declaration of the same private encoder used by DrainOne.
function EncodeCheckedAcknowledgement(const O: TRuneManagedMenuOffer;
  const Reply: TRuneManagedMenuReply): UTF8String;
function EncodeRootSwitchSourcePatch(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion):UTF8String;
{$ENDIF}

implementation

uses RuneBindingJson, RuneWireUtf8
{$IF DEFINED(MSWINDOWS)}, {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}{$ENDIF};

const
  MaxOfferBytes = 65536;
  MaxXmlBytes = 1048576;

function ThreadNow: NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetCurrentThreadId;
{$ELSEIF DEFINED(FPC)}
  Result := System.GetCurrentThreadID;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
end;

procedure Invalid(const Field: string);
begin
  raise ERuneProtocolError.Create('Invalid managed menu offer/declaration: ' + Field);
end;

function RequiredField(R: TRuneJsonValue; const Field: string): TRuneJsonValue;
begin
  Result := R.Field(Field);
  if Result = nil then Invalid(Field);
end;

function UIntField(R: TRuneJsonValue; const Field: string; Nullable: Boolean = False): UInt64;
var V: TRuneJsonValue;
begin
  V := RequiredField(R, Field);
  if Nullable and (V.Kind = jkNull) then Exit(0);
  Result := RuneBindingUInt(V);
  if Nullable and (Result = 0) then Invalid(Field);
end;

function StrField(R: TRuneJsonValue; const Field: string; Nullable: Boolean = False): string;
var V: TRuneJsonValue;
begin
  V := RequiredField(R, Field);
  if Nullable and (V.Kind = jkNull) then Exit('');
  if V.Kind <> jkString then Invalid(Field);
  Result := V.Text;
  if (Result = '') or (Length(WireEncode(Result)) > 256) then Invalid(Field);
end;

function BoolField(R: TRuneJsonValue; const Field: string): Boolean;
var V: TRuneJsonValue;
begin
  V := RequiredField(R, Field);
  if V.Kind <> jkBoolean then Invalid(Field);
  Result := V.Text = 'true';
end;

function TRuneManagedMenuOffer.HasNativeWitness: Boolean;
begin
  Result := NativeSession <> 0;
end;

function DecodeRuneManagedMenuOffer(const Json: string): TRuneManagedMenuOffer;
var D: TRuneBindingJson; R,V,C: TRuneJsonValue; S: string; I,J: Integer; N: UInt64; Found: Boolean;
begin
  Result := Default(TRuneManagedMenuOffer);
  if (Json = '') or (Length(WireEncode(Json)) >= MaxOfferBytes) then Invalid('size');
  D := TRuneBindingJson.Create(Json);
  try
    R := D.Root;
    if (R.Kind <> jkObject) or (R.Count <> 27) then Invalid('fields');
    Result.Ticket := UIntField(R,'ticket');
    Result.Generation := UIntField(R,'generation');
    Result.Revision := UIntField(R,'revision');
    Result.GuiScope := UIntField(R,'gui_scope');
    Result.Gesture := UIntField(R,'gesture');
    Result.Branch := UIntField(R,'branch');
    Result.Request := UIntField(R,'request');
    Result.Provider := UIntField(R,'provider');
    Result.Epoch := UIntField(R,'epoch');
    if (Result.Ticket=0) or (Result.Generation=0) or (Result.GuiScope=0) or
      (Result.Gesture=0) or (Result.Branch=0) or (Result.Request=0) or (Result.Provider=0) then Invalid('identity');
    S := StrField(R,'kind');
    if S='requested' then Result.Kind := rmmRequested
    else if S='opened' then Result.Kind := rmmOpened
    else if S='closed' then Result.Kind := rmmClosed
    else if S='action' then Result.Kind := rmmAction
    else Invalid('kind');
    Result.Mount := StrField(R,'mount');
    Result.Leaf := StrField(R,'leaf',True);
    Result.Presented := BoolField(R,'presented');
    S := StrField(R,'reason',True);
    if S='' then Result.Reason := rmcNone
    else if S='dismissed' then Result.Reason := rmcDismissed
    else if S='replaced' then Result.Reason := rmcReplaced
    else if S='branch_changed' then Result.Reason := rmcBranchChanged
    else if S='invalidated' then Result.Reason := rmcInvalidated
    else if S='rejected' then Result.Reason := rmcRejected
    else if S='deactivated' then Result.Reason := rmcDeactivated
    else if S='outside_observed' then Result.Reason := rmcOutsideObserved
    else if S='owner_deactivated' then Result.Reason := rmcOwnerDeactivated
    else Invalid('reason');
    V := RequiredField(R,'path');
    if (V.Kind<>jkArray) or (V.Count<1) or (V.Count>32) then Invalid('path');
    SetLength(Result.Path,V.Count);
    for I := 0 to V.Count-1 do
    begin
      C := V.Child(I);
      if (C.Kind<>jkString) or (C.Text='') or (Length(WireEncode(C.Text))>256) then Invalid('path');
      Result.Path[I] := C.Text;
    end;
    V := RequiredField(R,'pressed');
    Result.HasPressed := V.Kind<>jkNull;
    if Result.HasPressed then
    begin
      if V.Kind<>jkBoolean then Invalid('pressed');
      Result.Pressed := V.Text='true';
    end;
    Result.DrawnFrame := UIntField(R,'drawn_frame',True);
    Result.NativeSession := UIntField(R,'native_session',True);
    N := UIntField(R,'native_binding',True);
    if N>High(Cardinal) then Invalid('native_binding');
    Result.NativeBinding := Cardinal(N);
    Result.NativeViewport := UIntField(R,'native_viewport',True);
    Result.NativeFrame := UIntField(R,'native_frame',True);
    Result.NativePopup := UIntField(R,'native_popup',True);
    if Result.HasNativeWitness then
    begin
      if (Result.NativeBinding=0) or (Result.NativeViewport=0) or
        (Result.NativeFrame=0) or (Result.NativePopup=0) or (Result.DrawnFrame=0) then Invalid('native witness');
    end
    else if (Result.NativeBinding<>0) or (Result.NativeViewport<>0) or
      (Result.NativeFrame<>0) or (Result.NativePopup<>0) then Invalid('partial native witness');
    if (Result.Kind=rmmClosed) <> (Result.Reason<>rmcNone) then Invalid('close reason');
    if (Result.Kind=rmmAction) <> (Result.Leaf<>'') then Invalid('action leaf');
    if Result.HasPressed and (Result.Kind<>rmmAction) then Invalid('pressed scope');
    if (Result.Kind=rmmAction) and (not Result.Presented or (Result.DrawnFrame=0)) then Invalid('action presentation');
    if (Result.Kind=rmmOpened) and (Result.DrawnFrame=0) then Invalid('opened frame');
    S:=StrField(R,'profile');
    if S='regular' then Result.Profile:=rmpRegular
    else if S='persistent_checked' then Result.Profile:=rmpPersistentChecked
    else Invalid('profile');
    Result.SourceRevision:=UIntField(R,'source_revision',True);
    Result.Dirty:=BoolField(R,'dirty');
    Result.Commit:=BoolField(R,'commit');
    V:=RequiredField(R,'checked_state');
    if V.Kind<>jkNull then
    begin
      if (V.Kind<>jkArray) or (V.Count<1) or (V.Count>128) then Invalid('checked state');
      SetLength(Result.CheckedState,V.Count);
      for I:=0 to V.Count-1 do
      begin
        C:=V.Child(I);
        if (C.Kind<>jkObject) or (C.Count<>2) then Invalid('checked row');
        Result.CheckedState[I].Id:=StrField(C,'id');
        Result.CheckedState[I].Pressed:=BoolField(C,'pressed');
        for J:=0 to I-1 do
          if Result.CheckedState[J].Id=Result.CheckedState[I].Id then Invalid('duplicate checked row');
      end;
    end;
    if Result.Profile=rmpRegular then
    begin
      if (Result.SourceRevision<>0) or (V.Kind<>jkNull) or Result.Dirty or Result.Commit then Invalid('regular profile fields');
    end
    else
    begin
      if (Result.SourceRevision=0)<>(V.Kind=jkNull) then Invalid('source selection receipt');
      if (Result.Kind=rmmRequested) and ((Result.SourceRevision<>0) or Result.Dirty) then Invalid('requested checked state');
      if (Result.Kind in [rmmOpened,rmmAction]) and (Result.SourceRevision=0) then Invalid('missing checked snapshot');
      if Result.Dirty and (Result.SourceRevision=0) then Invalid('dirty source scope');
      if Result.Kind=rmmAction then
      begin
        if not Result.HasPressed then Invalid('checked action desired');
        Found:=False;
        for I:=0 to High(Result.CheckedState) do
          if Result.CheckedState[I].Id=Result.Leaf then
          begin
            Found:=True;
            if Result.Pressed=Result.CheckedState[I].Pressed then Invalid('checked action desired');
          end;
        if not Found then Invalid('checked leaf');
      end;
      if Result.Commit and ((Result.Kind<>rmmClosed) or not Result.Presented or not Result.Dirty or
         not (Result.Reason in [rmcDismissed,rmcOutsideObserved,rmcOwnerDeactivated,rmcReplaced,rmcBranchChanged])) then Invalid('checked close commitment');
      if Result.Commit and (Result.Reason in [rmcOutsideObserved,rmcOwnerDeactivated,rmcReplaced]) and
        not Result.HasNativeWitness then Invalid('checked native close witness');
    end;
  finally
    D.Free
  end;
end;

function EncodeRuneManagedMenuDeclarations(const Declarations: TRuneManagedMenuDeclarations): UTF8String;
var B: TRuneJsonBuilder; I: Integer; S: string;
begin
  if Length(Declarations)>4096 then Invalid('provider count');
  B := TRuneJsonBuilder.Create;
  try
    B.Append('{"providers":[');
    for I := 0 to High(Declarations) do
    begin
      if (Declarations[I].Id='') or (Length(WireEncode(Declarations[I].Id))>256) or
        (Declarations[I].Provider=0) then Invalid('provider identity');
      if I<>0 then B.Append(',');
      S := '{"id":'+RuneBindingQuote(Declarations[I].Id)+',"provider":'+UnicodeString(UIntToStr(Declarations[I].Provider));
      if Declarations[I].Profile=rmpPersistentChecked then S:=S+',"profile":"persistent_checked"';
      S:=S+'}';
      B.Append(S);
    end;
    B.Append(']}');
    Result := WireEncode(B.Value);
    if Length(Result)>MaxXmlBytes then Invalid('provider bytes');
  finally
    B.Free
  end;
end;

constructor TRuneManagedMenus.Create(AOwner: TComponent; AHost: PRuneHost; const AMount: string;
  AProvider: TRuneManagedMenuProvider; ACallbackCheck: TRuneMenuCallbackCheck;
  AHostClosed: TRuneMenuCallbackCheck);
var O: TObject;
begin
  inherited Create(AOwner);
  FThread := ThreadNow;
  if (AHost=nil) or (AMount='') or (Length(WireEncode(AMount))>256) or
    (AProvider=nil) or (csDestroying in AProvider.ComponentState) or not Assigned(ACallbackCheck) then
    raise ERuneProtocolError.Create('A live host, mount, provider and callback guard are required');
  O:=TObject(TMethod(ACallbackCheck).Data);
  if not(O is TComponent) or (csDestroying in TComponent(O).ComponentState) then
    raise ERuneProtocolError.Create('Callback guard must belong to a live component');
  if Assigned(AHostClosed) and (TMethod(AHostClosed).Data<>Pointer(O)) then
    raise ERuneProtocolError.Create('Host terminal check must belong to the original callback receiver');
  FCallbackReceiver:=TComponent(O);
  FCallbackReceiver.FreeNotification(Self);
  FHost := AHost;
  FMount := AMount;
  FProvider := AProvider;
  FCallbackCheck := ACallbackCheck;
  FHostClosed := AHostClosed;
  FProvider.FreeNotification(Self);
end;

procedure TRuneManagedMenus.OwnerOnly;
begin
  if FThread<>ThreadNow then
    raise ERuneBridgeThreadError.CreateStatus('managed menu', RUNE_WRONG_THREAD);
end;

procedure TRuneManagedMenus.CheckCanRetire;
begin
  OwnerOnly;
  if FActive then raise ERuneBridgeBusyError.CreateStatus('managed menu destruction',RUNE_BUSY);
  // A recursively marked component is not proof that the original provider
  // was removed. Only its actual weak opRemove clears FProvider and credits.
  if FProvider=nil then Exit;
  if (FCreditCount<>0) or Assigned(FOnWake) or Assigned(FPresentationCheck) or
    FReleaseWake or FReleaseWitness or FPostAtIdle then
    raise ERuneBridgeBusyError.CreateStatus('retire managed menu',RUNE_BUSY,
      'Release the original managed transport and close obligations first');
  if FHost=nil then Exit;
  // The exact matched toolkit transport already settled before detaching its
  // drawable scope. Native Next after that detach may be STALE by design.
  if FTransportReleased then Exit;
  // Only the original controller's own terminal handle witness may identify
  // a destroyed host. Never read an already freed borrowed native handle.
  if Assigned(FHostClosed) and FHostClosed() then Exit;
  if not NoPendingOffer then
    raise ERuneBridgeBusyError.CreateStatus('retire managed menu',RUNE_BUSY,
      'Settle the original pending native menu offer first');
end;

procedure TRuneManagedMenus.BeforeDestruction;
begin
  CheckCanRetire;
  inherited;
end;

destructor TRuneManagedMenus.Destroy;
begin
  if FProvider<>nil then FProvider.RemoveFreeNotification(Self);
  if (FPresentationReceiver<>nil) and (FPresentationReceiver<>FProvider) then
    FPresentationReceiver.RemoveFreeNotification(Self);
  if (FWakeReceiver<>nil) and (FWakeReceiver<>FProvider) and (FWakeReceiver<>FPresentationReceiver) then
    FWakeReceiver.RemoveFreeNotification(Self);
  if (FCallbackReceiver<>nil) and (FCallbackReceiver<>FProvider) and
    (FCallbackReceiver<>FPresentationReceiver) and (FCallbackReceiver<>FWakeReceiver) then
    FCallbackReceiver.RemoveFreeNotification(Self);
  FHost := nil;
  FProvider := nil;
  FPresentationReceiver := nil;
  FWakeReceiver := nil;
  FCallbackReceiver := nil;
  FCallbackCheck := nil;
  FHostClosed := nil;
  FPresentationCheck := nil;
  FOnWake := nil;
  inherited;
end;

procedure TRuneManagedMenus.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation<>opRemove then Exit;
  if AComponent=FProvider then
  begin
    FProvider:=nil;
    FCreditCount:=0; // the original receiver is gone; never redirect its cleanup
  end;
  if AComponent=FPresentationReceiver then
  begin
    FPresentationReceiver:=nil;
    FPresentationCheck:=nil;
    FRetirementScope:=nil;
  end;
  if AComponent=FWakeReceiver then
  begin
    FWakeReceiver:=nil;
    FOnWake:=nil;
  end;
  if AComponent=FCallbackReceiver then
  begin
    FCallbackReceiver:=nil;
    FCallbackCheck:=nil;
    FHostClosed:=nil;
  end;
end;

procedure TRuneManagedMenus.SetPresentationCheck(const Value: TRuneMenuPresentationCheck);
var Receiver, Previous: TComponent; O: TObject;
begin
  OwnerOnly;
  if FActive then raise ERuneBridgeBusyError.CreateStatus('change managed menu witness',RUNE_BUSY);
  Receiver := nil;
  if Assigned(Value) then
  begin
    O := TObject(TMethod(Value).Data);
    if not(O is TComponent) or (csDestroying in TComponent(O).ComponentState) then
      raise ERuneProtocolError.Create('Presentation witness must belong to a live component');
    Receiver := TComponent(O);
  end;
  if FRetiring and Assigned(Value) then
    raise ERuneBridgeBusyError.CreateStatus('replace retiring presentation witness', RUNE_BUSY);
  if not Assigned(Value) then FRetirementScope := nil;
  Previous:=FPresentationReceiver;
  FPresentationReceiver:=Receiver;
  if (Receiver<>nil) and (Receiver<>Previous) then Receiver.FreeNotification(Self);
  FPresentationCheck:=Value;
  if Assigned(Value) then FTransportReleased:=False;
  // TComponent deduplicates notifications. Keep the single weak watch while
  // any other role still references that same component.
  if (Previous<>nil) and (Previous<>Receiver) and (Previous<>FProvider) and
    (Previous<>FWakeReceiver) and (Previous<>FCallbackReceiver) then Previous.RemoveFreeNotification(Self);
end;

procedure TRuneManagedMenus.SetOnWake(const Value: TNotifyEvent);
var O: TObject; Receiver, Previous: TComponent;
begin
  OwnerOnly;
  if FActive then raise ERuneBridgeBusyError.CreateStatus('change managed menu transport', RUNE_BUSY);
  Receiver:=nil;
  if Assigned(Value) then
  begin
    O:=TObject(TMethod(Value).Data);
    if O is TComponent then
    begin
      if csDestroying in TComponent(O).ComponentState then
        raise ERuneProtocolError.Create('Wake receiver is being destroyed');
      Receiver:=TComponent(O);
    end;
  end;
  Previous:=FWakeReceiver;
  FWakeReceiver:=Receiver;
  if (Receiver<>nil) and (Receiver<>Previous) then Receiver.FreeNotification(Self);
  FOnWake:=Value;
  if Assigned(Value) then FTransportReleased:=False;
  if (Previous<>nil) and (Previous<>Receiver) and (Previous<>FProvider) and
    (Previous<>FPresentationReceiver) and (Previous<>FCallbackReceiver) then Previous.RemoveFreeNotification(Self);
end;

procedure TRuneManagedMenus.RegisterAt(Generation, Revision: UInt64; const Declarations: TRuneManagedMenuDeclarations);
var M,U: UTF8String;
begin
  OwnerOnly;
  if not Assigned(FCallbackCheck) then Invalid('retired callback guard');
  if FRetiring or FActive or FCallbackCheck() then raise ERuneBridgeBusyError.CreateStatus('register managed menus',RUNE_BUSY);
  if (FHost=nil) or (FProvider=nil) or (Generation=0) then Invalid('live provider/generation');
  M := WireEncode(FMount);
  U := EncodeRuneManagedMenuDeclarations(Declarations);
  CheckRune('register managed menus',rune_bridge_ribbon_menu_register_v1(FHost,PAnsiChar(M),Generation,Revision,PAnsiChar(U)));
end;

procedure TRuneManagedMenus.StartTransport;
begin
  OwnerOnly;
  if FActive or (FCreditCount <> 0) or Assigned(FOnWake) or Assigned(FPresentationCheck) then
    raise ERuneBridgeBusyError.CreateStatus('start managed transport', RUNE_BUSY);
  FRetiring := False;
  FRetirementScope := nil;
  FServed := False;
  FTransportReleased:=False;
  FReleaseProven:=False;
end;

procedure TRuneManagedMenus.BeginTerminalDrain(const Witness: TRuneMenuPresentationCheck;
  const Scope: TRuneMenuCallbackCheck);
begin
  OwnerOnly;
  if not Assigned(Witness) or (TMethod(Witness).Code <> TMethod(FPresentationCheck).Code) or
    (TMethod(Witness).Data <> TMethod(FPresentationCheck).Data) then
    raise ERuneProtocolError.Create('Managed retirement requires its original presentation transport');
  if Assigned(Scope) and (TMethod(Scope).Data <> TMethod(Witness).Data) then
    raise ERuneProtocolError.Create('Managed retirement scope must belong to its presentation receiver');
  FRetiring := True;
  FRetirementScope := Scope;
  if FActive then FPostAtIdle := True;
end;

function TRuneManagedMenus.NoPendingOffer: Boolean;
var O: TRuneManagedMenuOffer;
begin
  OwnerOnly;
  Result := False;
  if FActive or (FCreditCount <> 0) or (FHost = nil) or not Assigned(FCallbackCheck) then Exit;
  if FCallbackCheck() then Exit;
  try
    Result := not ReadOffer(O);
  except
    on E: ERuneBridgeError do
      if E.Status = RUNE_BUSY then Exit
      else if (E.Status = RUNE_STALE) or (E.Status = RUNE_BAD_TARGET) then Result := not FServed
      else raise;
  end;
end;

function TRuneManagedMenus.TransportCurrent: Boolean;
begin
  Result := not FRetiring or (Assigned(FRetirementScope) and FRetirementScope());
end;

function TRuneManagedMenus.CreditIndex(const O: TRuneManagedMenuOffer): Integer;
var I: Integer;
begin
  for I := 0 to FCreditCount - 1 do
    if (FCredits[I].GuiScope = O.GuiScope) and (FCredits[I].Epoch = O.Epoch) and
      (FCredits[I].Request = O.Request) and (FCredits[I].Provider = O.Provider) then Exit(I);
  Result := -1;
end;

procedure TRuneManagedMenus.ForgetCredit(const O: TRuneManagedMenuOffer);
var I: Integer;
begin
  if O.Kind <> rmmClosed then Exit;
  I := CreditIndex(O);
  if I < 0 then Exit;
  Dec(FCreditCount);
  FCredits[I] := FCredits[FCreditCount];
end;

procedure TRuneManagedMenus.DeclineOffer(const O: TRuneManagedMenuOffer);
begin
  if TransportCurrent and Decline(O.Ticket) then ForgetCredit(O);
end;

function TRuneManagedMenus.FinishOffer(const O: TRuneManagedMenuOffer; Success: Boolean): Integer;
begin
  Result := rune_bridge_ribbon_menu_finish_v1(FHost, O.Ticket, Ord(Success));
  if Result = RUNE_OK then ForgetCredit(O);
end;

procedure TRuneManagedMenus.CompleteTransportRelease;
begin
  if FReleaseWake then
  begin
    FReleaseWake := False;
    SetOnWake(nil);
  end;
  if FReleaseWitness then
  begin
    FReleaseWitness := False;
    SetPresentationCheck(nil);
  end;
  if FReleaseProven then
  begin
    FReleaseProven:=False;
    FTransportReleased:=FRetiring and (FCreditCount=0) and
      not Assigned(FOnWake) and not Assigned(FPresentationCheck);
  end;
end;

procedure TRuneManagedMenus.ReleaseTransport(const WakeHandler: TNotifyEvent;
  const Witness: TRuneMenuPresentationCheck);
var ExactWake,ExactWitness:Boolean;
begin
  OwnerOnly;
  ExactWake:=Assigned(WakeHandler) and (TMethod(WakeHandler).Code = TMethod(FOnWake).Code) and
    (TMethod(WakeHandler).Data = TMethod(FOnWake).Data);
  ExactWitness:=Assigned(Witness) and (TMethod(Witness).Code = TMethod(FPresentationCheck).Code) and
    (TMethod(Witness).Data = TMethod(FPresentationCheck).Data);
  if (FProvider<>nil) and (ExactWake or ExactWitness) and (FCreditCount<>0) then
    raise ERuneBridgeBusyError.CreateStatus('release managed transport',RUNE_BUSY);
  if ExactWake then FReleaseWake:=True;
  if ExactWitness then FReleaseWitness:=True;
  // Only the paired original binding's terminal release is reusable after
  // native scope detach. An individual weak callback disappearance is not.
  if ExactWake and ExactWitness and FRetiring and (FCreditCount=0) then
    FReleaseProven:=True;
  // Replacements cannot be installed during an active turn. Weak destruction can only clear a role.
  if not FActive then CompleteTransportRelease;
end;

procedure TRuneManagedMenus.Wake;
var Signal: TNotifyEvent;
begin
  OwnerOnly;
  if (FHost=nil) or not Assigned(FCallbackCheck) then Exit;
  if FRetiring and FActive then
  begin
    FPostAtIdle := True;
    Exit;
  end;
  Signal := FOnWake;
  if Assigned(Signal) then Signal(Self);
end;

function TRuneManagedMenus.ReadOffer(out Offer: TRuneManagedMenuOffer): Boolean;
var U,Roundtrip: UTF8String; N: Cardinal; S: string; Code: Integer;
begin
  Offer := Default(TRuneManagedMenuOffer);
  SetLength(U,MaxOfferBytes);
  N:=0;
  Code := rune_bridge_ribbon_menu_next_v1(FHost,PAnsiChar(U),MaxOfferBytes,@N);
  // Binding a provider precedes RegisterAt. A virgin presenter can have no native menu actor yet.
  if FRetiring and not FServed and (FCreditCount = 0) and (Code = RUNE_BAD_TARGET) then Exit(False);
  CheckRune('read managed menu offer',Code);
  if N=0 then Exit(False);
  if (N<2) or (N>MaxOfferBytes) or (U[N]<>#0) then Invalid('offer buffer');
  SetLength(U,N-1);
  if Pos(AnsiChar(#0),U)<>0 then Invalid('offer NUL');
{$IFDEF FPC}
  S:=UTF8Decode(U);
{$ELSE}
  S:=UTF8ToString(U);
{$ENDIF}
  Roundtrip:=WireEncode(S);
  if Roundtrip<>U then Invalid('offer UTF-8');
  Offer:=DecodeRuneManagedMenuOffer(S);
  Result:=True;
end;

function TRuneManagedMenus.CheckOpenedPresentation(const Offer: TRuneManagedMenuOffer): Boolean;
begin
  try
    Result := FPresentationCheck(Offer);
  except
    // This ticket is still unclaimed. Preserve the original witness error.
    try
      DeclineOffer(Offer);
    except
    end;
    raise;
  end;
end;

function TRuneManagedMenus.Decline(Ticket: UInt64): Boolean;
var Code: Integer;
begin
  Code:=rune_bridge_ribbon_menu_claim_v1(FHost,Ticket,0);
  Result := Code = RUNE_OK;
  if Code<>RUNE_STALE then CheckRune('decline managed menu',Code);
end;

function EncodeCheckedAcknowledgement(const O:TRuneManagedMenuOffer;const Reply:TRuneManagedMenuReply):UTF8String;
var I:Integer; B:UnicodeString;
  function Esc(const S:UnicodeString):UnicodeString;
  var J:Integer;
  begin
    // Work on Unicode code units throughout. Valid surrogate pairs survive
    // unchanged; WireEncode validates the final value before emitting UTF-8.
    // FPC's AnsiString StringReplace overload is locale-dependent.
    Result:='';
    for J:=1 to Length(S) do
      case S[J] of
        '&': Result:=Result+'&amp;';
        '<': Result:=Result+'&lt;';
        '"': Result:=Result+'&quot;';
      else
        Result:=Result+S[J];
      end;
  end;
begin
  if (Reply.SelectionRevision<=O.SourceRevision) or
    (Length(Reply.Selection)<>Length(O.CheckedState)) or (Length(Reply.Selection)=0) or
    (Length(Reply.Nested)<>0) or (Reply.ContentsXml<>'') then Invalid('checked acknowledgement');
  // UIntToStr emits ASCII digits only; the explicit cast is lossless.
  B:='<checkedState sourceRevision="'+UnicodeString(UIntToStr(Reply.SelectionRevision))+'">';
  for I:=0 to High(Reply.Selection) do
  begin
    if Reply.Selection[I].Id<>O.CheckedState[I].Id then Invalid('checked acknowledgement order');
    B:=B+'<item id="'+Esc(Reply.Selection[I].Id)+'" pressed="';
    if Reply.Selection[I].Pressed then B:=B+'true"/>' else B:=B+'false"/>';
  end;
  Result:=WireEncode(B+'</checkedState>');
  if Length(Result)>MaxXmlBytes then Invalid('checked acknowledgement bytes');
end;

function EncodeRootSwitchSourcePatch(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion):UTF8String;
const Prefix:UnicodeString='<rootSwitchSourcePatch>';
  Suffix:UnicodeString='</rootSwitchSourcePatch>';
var Json,B,Esc:UnicodeString; C:WideChar; I,J,K,N:Integer;
begin
  if (Expected.Generation=0) or (Expected.Revision=0) or (Delta.Fields=[]) then Invalid('source patch version/delta');
  Json:=RuneRibbonVersionedModelPatch(Delta,Expected);
  if (Json='') or (Length(Json)>MaxXmlBytes) then Invalid('source patch size');
  N:=Length(Prefix)+Length(Suffix);
  for I:=1 to Length(Json) do
  begin
    case Json[I] of '&':Inc(N,5); '<','>':Inc(N,4); else Inc(N) end;
    if N>MaxXmlBytes then Invalid('source patch XML size');
  end;
  SetLength(B,N);J:=1;
  for I:=1 to Length(Prefix) do begin B[J]:=Prefix[I];Inc(J) end;
  for I:=1 to Length(Json) do
  begin
    C:=Json[I];
    case C of '&':Esc:='&amp;'; '<':Esc:='&lt;'; '>':Esc:='&gt;';
    else begin B[J]:=C;Inc(J);Continue end end;
    for K:=1 to Length(Esc) do begin B[J]:=Esc[K];Inc(J) end;
  end;
  for I:=1 to Length(Suffix) do begin B[J]:=Suffix[I];Inc(J) end;
  if J<>N+1 then Invalid('source patch encoding size');
  Result:=WireEncode(B);
  if Length(Result)>MaxXmlBytes then Invalid('source patch UTF8 size');
end;

function TRuneManagedMenus.DrainOne: TRuneMenuDrainResult;
var O: TRuneManagedMenuOffer; Reply: TRuneManagedMenuReply; P: TRuneManagedMenuProvider;
  Code,MarkerCode: Integer; Success: Boolean; X,J: UTF8String;
begin
  OwnerOnly;
  if (FHost=nil) or not Assigned(FCallbackCheck) then Exit(rmdIdle);
  if FActive or FCallbackCheck() then Exit(rmdBusy);
  FActive:=True;
  try
    if not TransportCurrent then Exit(rmdIdle);
    if not ReadOffer(O) then Exit(rmdIdle);
    Result:=rmdProcessed;
    P:=FProvider;
    if (O.Mount<>FMount) or (P=nil) or
      (FRetiring and ((O.Kind<>rmmClosed) or (CreditIndex(O)<0))) then
    begin
      DeclineOffer(O);
      Exit;
    end;
    if O.Kind=rmmOpened then
    begin
      if not Assigned(FPresentationCheck) then
      begin
        DeclineOffer(O);
        Exit;
      end;
      if not CheckOpenedPresentation(O) then Exit(rmdAwaitingPresentation);
    end;
    if (FProvider<>P) or (csDestroying in P.ComponentState) then
    begin
      DeclineOffer(O);
      Exit;
    end;
    try
      Success:=P.AcceptOffer(O);
    except
      try DeclineOffer(O) except end;
      raise; // do not repeat a failed owner validation when the same offer is read again
    end;
    if not TransportCurrent then Exit(rmdAwaitingPresentation);
    if not Success or (FProvider<>P) then
    begin
      DeclineOffer(O);
      Exit;
    end;
    // The provider validation may have pumped the toolkit. Recheck the exact
    // physical witness immediately before the claim; never mint current tokens.
    if O.Kind=rmmOpened then
      if not Assigned(FPresentationCheck) or not CheckOpenedPresentation(O) or
        not Assigned(FPresentationCheck) then Exit(rmdAwaitingPresentation);
    // The second toolkit attestation is also foreign owner code. Never claim
    // a ticket if it retired the original weak provider meanwhile.
    if not Assigned(FCallbackCheck) then Exit(rmdIdle);
    if (FProvider<>P) or (csDestroying in P.ComponentState) then
    begin
      DeclineOffer(O);
      Exit;
    end;
    if not TransportCurrent then
      Exit(rmdAwaitingPresentation); // do not spend an owed close on a changed owner
    if FRetiring and ((O.Kind <> rmmClosed) or (CreditIndex(O) < 0)) then
    begin
      DeclineOffer(O);
      Exit;
    end;
    if (O.Kind = rmmRequested) and
      ((FCreditCount = Length(FCredits)) or (CreditIndex(O) >= 0)) then
    begin
      DeclineOffer(O);
      Invalid('managed close credit admission');
    end;
    Code:=rune_bridge_ribbon_menu_claim_v1(FHost,O.Ticket,1);
    if Code=RUNE_STALE then Exit;
    CheckRune('claim managed menu',Code);
    if O.Kind = rmmRequested then
    begin
      FCredits[FCreditCount].GuiScope := O.GuiScope;
      FCredits[FCreditCount].Epoch := O.Epoch;
      FCredits[FCreditCount].Request := O.Request;
      FCredits[FCreditCount].Provider := O.Provider;
      Inc(FCreditCount);
      FServed := True;
    end;
    Success:=False; MarkerCode:=RUNE_OK; O.RootSwitchSourceExecution:=False;
    try
      if O.Kind=rmmOpened then O.Presented:=True;
      if not FRetiring and (O.Kind=rmmClosed) and (O.Reason=rmcReplaced) and (FProvider=P) then
      begin
        // Exact claimed source execution marker immediately before the original
        // owner callback; no pump and no source invocation from Rust. A marker
        // refusal/failure never suppresses this already claimed durable cleanup.
        X:='<rootSwitchSourceBegin/>'; J:=EncodeRuneManagedMenuDeclarations(nil);
        MarkerCode:=rune_bridge_ribbon_menu_reply_v1(FHost,O.Ticket,PAnsiChar(X),PAnsiChar(J));
        O.RootSwitchSourceExecution:=MarkerCode=RUNE_OK;
      end;
      if FProvider=P then
        Success:=P.Deliver(O,Reply) and (FProvider=P);
      if Success and ((Reply.RootSwitchDelta.Fields<>[]) or (Reply.RootSwitchExpected.Generation<>0) or
        (Reply.RootSwitchExpected.Revision<>0)) then
      begin
        if not O.RootSwitchSourceExecution or (O.Kind<>rmmClosed) or (O.Reason<>rmcReplaced) or
          (Reply.ContentsXml<>'') or (Length(Reply.Nested)<>0) or (Reply.SelectionRevision<>0) or
          (Length(Reply.Selection)<>0) or (Reply.RootSwitchDelta.Fields=[]) or
          (Reply.RootSwitchExpected.Generation<>O.Generation) or (Reply.RootSwitchExpected.Revision=0) then
          Invalid('root switch source reply');
        X:=EncodeRootSwitchSourcePatch(Reply.RootSwitchDelta,Reply.RootSwitchExpected);
        J:=EncodeRuneManagedMenuDeclarations(nil);
        Code:=rune_bridge_ribbon_menu_reply_v1(FHost,O.Ticket,PAnsiChar(X),PAnsiChar(J));
        if Code=RUNE_STALE then Success:=False else CheckRune('root switch source patch',Code);
      end;
      if Success and ((O.Kind=rmmRequested) or
        ((O.Kind=rmmAction) and (O.Profile=rmpPersistentChecked))) then
      begin
        if O.Kind=rmmRequested then X:=WireEncode(Reply.ContentsXml)
        else X:=EncodeCheckedAcknowledgement(O,Reply);
        if (Length(X)=0) or (Length(X)>MaxXmlBytes) then Invalid('reply contents');
        J:=EncodeRuneManagedMenuDeclarations(Reply.Nested);
        Code:=rune_bridge_ribbon_menu_reply_v1(FHost,O.Ticket,PAnsiChar(X),PAnsiChar(J));
        // A legitimate owner callback may retire/reimport the branch. This is
        // cancellation, never permission to call the original source again.
        if Code=RUNE_STALE then Success:=False
        else CheckRune('stage managed menu reply',Code);
      end;
    except
      try
        FinishOffer(O, False);
      except
        // Preserve the original provider exception. The native ticket cannot
        // be replayed; the owner may diagnose a separate transport failure.
      end;
      raise;
    end;
    Code:=FinishOffer(O, Success);
    if Code<>RUNE_STALE then CheckRune('finish managed menu',Code);
    if (MarkerCode<>RUNE_OK) and (MarkerCode<>RUNE_NO_CALLBACK) and (MarkerCode<>RUNE_STALE) then
      CheckRune('root switch source execution marker',MarkerCode);
  finally
    FActive:=False;
    CompleteTransportRelease;
    if FPostAtIdle then
    begin
      FPostAtIdle := False;
      if ExceptObject = nil then Wake
      else
        try Wake except end; // preserve the original provider or witness exception
    end;
  end;
end;

procedure TRuneManagedMenus.Retire;
begin
  CheckCanRetire;
  FHost:=nil;
  FRetirementScope:=nil;
  FOnWake:=nil;
  FPresentationCheck:=nil;
end;

end.
