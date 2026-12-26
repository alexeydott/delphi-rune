// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbonSources;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} Classes, SysUtils, {$ELSE} System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneErrors, RuneRibbon, RuneRibbonDates, RuneControls, RuneEmbedded, RuneOwnerEditors;

type
  /// <summary>Typed DateField proposal, not accepted state or a bearer receipt.</summary>
  /// <remarks>SourceToken is the application's nonrecycled source incarnation. Version is the original native model generation/revision.</remarks>
  TRuneRibbonSourceDateOffer = record
    /// <summary>Exact authored DateField control ID.</summary>
    Id: string;
    /// <summary>Authored symbolic change route, not a method name for invocation.</summary>
    Callback: string;
    /// <summary>Inert optional application tag.</summary>
    Tag: string;
    /// <summary>Exact native document generation and original revision.</summary>
    Version: TRuneRibbonVersion;
    /// <summary>Owner-registered nonrecycled source incarnation.</summary>
    SourceToken: UInt64;
    /// <summary>Proposed civil candidate, prior day and explicit intent; not source acceptance.</summary>
    Change: TRuneRibbonDateChange;
  end;
  /// <summary>One authoritative civil date after source action; SourceToken must identify the original registered source.</summary>
  TRuneRibbonSourceDateReadback = record
    /// <summary>Exact registered DateField ID.</summary>
    Id: string;
    /// <summary>Original owner registration token, not a new or recycled source identity.</summary>
    SourceToken: UInt64;
    /// <summary>Authoritative civil day or explicit empty value read from the live source after action.</summary>
    Value: TRuneCivil;
  end;
  /// <summary>Authoritative acted-on date and optionally other registered dates in the same exact document.</summary>
  TRuneRibbonSourceDateReadbacks = array of TRuneRibbonSourceDateReadback;
  /// <summary>Declined means no source mutation; Indeterminate never authorizes model acceptance or replay.</summary>
  TRuneRibbonSourceOutcome = (rsoDeclined, rsoApplied, rsoIndeterminate);
  /// <summary>Explicit source search request from the exact native SearchSubmit receipt.</summary>
  TRuneRibbonSourceSearchOffer=record
    /// <summary>Exact SearchBox ID, authored submit callback and inert application tag.</summary>
    Id,Callback,Tag:string;
    /// <summary>Native document generation and original revision.</summary>
    Version:TRuneRibbonVersion;
    /// <summary>Exact nonrecycled owner source token registered before the offer.</summary>
    SourceToken:UInt64;
    /// <summary>Proposed explicit submit value and previous authoritative model value.</summary>
    Value,Previous:TRuneRibbonSearchValue;
    /// <summary>Actual declared Enter, Shift+Enter or glyph submit trigger.</summary>
    Trigger:TRuneRibbonSearchTrigger;
  end;
  /// <summary>Authoritative readback after one source search; no replay on failure.</summary>
  TRuneRibbonSourceSearchReadback=record
    /// <summary>Exact acted-on SearchBox ID.</summary>
    Id:string;
    /// <summary>Original live source registration token, not a new identity.</summary>
    SourceToken:UInt64;
    /// <summary>Read authoritative typed value only after the actual source action.</summary>
    Value:TRuneRibbonSearchValue;
  end;
  /// <summary>Presentation-only completed edit or clear, not a source command or receipt.</summary>
  TRuneRibbonSourceSearchLocal=record
    /// <summary>Exact SearchBox ID, authored local callback and inert application tag.</summary>
    Id,Callback,Tag:string;
    /// <summary>Original native document generation and revision.</summary>
    Version:TRuneRibbonVersion;
    /// <summary>Exact weak source registration, local occurrence and nonrecycled observed sequence.</summary>
    SourceToken,Occurrence,Sequence:UInt64;
    /// <summary>Presentation-only Draft or Clear kind, never a source receipt.</summary>
    Kind:TRuneRibbonSearchLocalKind;
    /// <summary>Local presented draft or Clear Null, and previous authoritative model value.</summary>
    Value,Previous:TRuneRibbonSearchValue;
  end;
  /// <summary>Presentation handoff evidence only; never grants a source receipt or reads a renderer draft.</summary>
  /// <remarks>A completed local callback needs the owner's exact acknowledgement sequence.
  /// An actual successful authoritative Submit publication can settle the same observed epoch.</remarks>
  TRuneRibbonSearchAck=record
  private
    FObservation,FSeen,FCompleted,FCommitted:UInt64;
    FUnknown,FExhausted:Boolean;
    function Advance:Boolean;
  public
    /// <summary>Observe one nonrecycled raw local sequence before permission; return its new observation or zero.</summary>
    function Observe(Sequence:UInt64):UInt64;
    /// <summary>Retire the current proof after uncertain ingress or scope loss; never reauthorize an older observation.</summary>
    procedure Unknown;
    /// <summary>Retire uncommitted local draft proof; an exact committed baseline is not a draft.</summary>
    procedure RetireDraft;
    /// <summary>Record only completion of the exact currently observed local event; owner sequence is still required.</summary>
    procedure Complete(Observation,Sequence:UInt64);
    /// <summary>Settle only the same observation after successful authoritative model publication.</summary>
    procedure Commit(Observation:UInt64);
    /// <summary>Pure presentation proof for the current observation and actual owner sequence, never business authority.</summary>
    function Acknowledged(OwnerSequence:UInt64):Boolean;
    /// <summary>Opaque current observation; never synthesize or reuse it across registration lifetime.</summary>
    property Observation:UInt64 read FObservation;
    /// <summary>Last exact raw local sequence observed by this registration.</summary>
    property SeenSequence:UInt64 read FSeen;
  end;
  /// <summary>Application-owned live source provider. No callbacks from drawing or native source-offer collection.</summary>
  /// <remarks>Eligibility is pure, no message pump or business. DeliverDate runs once outside native callbacks after
  /// consuming an exact receipt. It may invoke the original source setter and return authoritative typed readback.</remarks>
  TRuneRibbonSourceProvider = class abstract(TComponent)
  public
    /// <summary>Verify the exact source component/token, current business permission and current source value.</summary>
    function DateEligible(Source: TComponent; const Offer: TRuneRibbonSourceDateOffer): Boolean; virtual; abstract;
    /// <summary>Execute the original source action once and return only post-action authoritative values.</summary>
    function DeliverDate(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer;out Readback:TRuneRibbonSourceDateReadbacks):TRuneRibbonSourceOutcome;virtual;abstract;
    /// <summary>Optional exact current search permission. Default deny; no business or message pumping.</summary>
    function SearchEligible(Source:TComponent;const Offer:TRuneRibbonSourceSearchOffer):Boolean;virtual;
    /// <summary>Optional source search once, only after exact native Consume on deferred owner turn.</summary>
    function DeliverSearch(Source:TComponent;const Offer:TRuneRibbonSourceSearchOffer;out Readback:TRuneRibbonSourceSearchReadback):TRuneRibbonSourceOutcome;virtual;
    /// <summary>Presentation-only local text/null update on the deferred owner turn. Do not query, run business, pump messages, or mutate this model in this callback.</summary>
    procedure SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);virtual;
  end;
  /// <summary>Convenient search-only provider; unused date routes default deny. Mixed providers may override both on the common base.</summary>
  TRuneRibbonSearchSourceProvider=class abstract(TRuneRibbonSourceProvider)
  public
    /// <summary>Search-only provider declines all date offers.</summary>
    function DateEligible(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer):Boolean;override;
    /// <summary>Search-only provider never executes a date action.</summary>
    function DeliverDate(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer;out Readback:TRuneRibbonSourceDateReadbacks):TRuneRibbonSourceOutcome;override;
  end;
  /// <summary>Source applied, but authoritative model write failed; do not repeat source business.</summary>
  ERuneRibbonSourceViewError = class(ERuneError);
  /// <summary>Source outcome uncertain; no inferred acceptance or retry.</summary>
  ERuneRibbonSourceOutcomeError = class(ERuneError);
  /// <summary>Exact source lifetime Finish is still owed. Never replay the already consumed business action.</summary>
  ERuneRibbonSourceFinishError = class(ERuneError);
  /// <summary>Pure controller native/callback/lifecycle guard.</summary>
  TRuneRibbonSourceBlocked = function:Boolean of object;
  /// <summary>Capture actual native authority in the original callback without entering Rust.</summary>
  TRuneRibbonSourceCapture = function(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean of object;
  /// <summary>Revalidate that exact captured authority on the owner turn without a message pump.</summary>
  TRuneRibbonSourceCurrent = function(Token:UInt64;const Witness:TRuneAppliedRibbonMask):Boolean of object;
  /// <summary>One bounded deferred delivery result, not a source retry.</summary>
  TRuneRibbonSourceDrain = (rsdIdle,rsdBusy,rsdProcessed);
  /// <summary>Capture the actual ordinary owner-editor native witness without entering Rust.</summary>
  TRuneEditorSourceCapture = function(out Witness:TRuneOwnerEditorNativeWitness):Boolean of object;
  /// <summary>Revalidate the exact ordinary owner-editor native witness on the deferred owner turn.</summary>
  TRuneEditorSourceCurrent = function(const Witness:TRuneOwnerEditorNativeWitness):Boolean of object;
  /// <summary>Controller-owned bounded dispatcher for one exact Ribbon mount and provider.</summary>
  /// <remarks>Native worker owns receipt, actual input, expiry, terminal mailbox and authorization.
  /// This SDK wrapper adds weak owner checks and a deferred transport; no second actor or raw fallback.</remarks>
  TRuneRibbonSources = class(TComponent)
  private type
    TRegistration=record
      Id,Callback,DraftCallback,ClearCallback:string;
      Kind:Cardinal;
      Generation,SourceToken,Serial,Occurrence,LocalSequence:UInt64;
      SearchAckTransport:UInt64;
      SearchAck:TRuneRibbonSearchAck;
      Source:TComponent;
    end;
    TRegistrations=array of TRegistration;
    TScheduledLocal=record
      Change:TRuneRibbonSourceSearchLocal;
      RouteSerial,TransportSerial,NativeToken,SearchObservation:UInt64;
      Witness:TRuneAppliedRibbonMask;
    end;
    TLocalQueue=array of TScheduledLocal;
    TScheduled=record
      Offer:TRuneRibbonSourceDateOffer;
      Search:TRuneRibbonSourceSearchOffer;
      Editor:TRuneOwnerEditorOffer;
      Kind:Cardinal; // distinct Date / Search / ordinary Editor, no fake Date offer
      EditorWitness:TRuneOwnerEditorNativeWitness;
      Receiver,Serial,RouteSerial,NativeToken,TransportSerial,SearchObservation:UInt64;
      Witness:TRuneAppliedRibbonMask;
    end;
  private
    FHost:PRuneHost;
    FMount:string;
    FModel:TRuneRibbon;
    FProvider:TRuneRibbonSourceProvider;
    FEditorProvider:TRuneOwnerEditorProvider;
    FEditorMode:Boolean;
    FEditorEpoch:UInt64;
    FCaptureEditor:TRuneEditorSourceCapture;
    FCurrentEditor:TRuneEditorSourceCurrent;
    FController,FTransport:TComponent;
    FBlocked,FBusinessBlocked:TRuneRibbonSourceBlocked;
    FCapture:TRuneRibbonSourceCapture;
    FCurrent:TRuneRibbonSourceCurrent;
    FPost:TNotifyEvent;
    FThread:NativeUInt;
    FRouteSerial,FTransportSerial,FRegisteredGeneration,FRetiredSearchGeneration:UInt64;
    FRawSearchHighwater:UInt64; // native NEXT_LOCAL is nonrecycled for this host/controller lifetime
    FRoutes:TRegistrations;
    FPending,FFinishItem:TScheduled;
    FLocalQueue:TLocalQueue;
    FHasPending,FPosted,FReceiving,FActive,FHasFinishDebt,FTransportRetired:Boolean;
    FFinishAttempts:Integer;
    procedure OwnerOnly;
    function FindRoute(const Id:string):Integer;
    function RouteLive(const Item:TScheduled;out R:TRegistration):Boolean;
    function ItemId(const Item:TScheduled):string;
    function CaptureCurrent(const Item:TScheduled):Boolean;
    function DrainEditorItem(const Item:TScheduled):TRuneRibbonSourceDrain;
    function DrainSearchItem(const Item:TScheduled):TRuneRibbonSourceDrain;
    procedure DrainSearchLocalItem(const Item:TScheduledLocal);
    procedure ClearLocalPending;
    function OtherWatch(Component:TComponent):Boolean;
    procedure Unwatch(Component:TComponent);
    procedure ClearRoutes;
    procedure ClearPending;
    function Claim(const Item:TScheduled;Op:Cardinal;Permission:Boolean):Integer;
    procedure CancelPending;
    procedure ClearFinishDebt;
    procedure FinishDebt;
    function ModelSnapshot:TRuneRibbonSnapshot;
    procedure Publish(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion);
    function GetActive:Boolean;
    function Decode(const Payload:string;out Item:TScheduled):Boolean;
    function BuildReadback(const Item:TScheduled;const Readback:TRuneRibbonSourceDateReadbacks;const Before:array of TRegistration):TRuneRibbonModelDelta;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Internal controller constructor. Borrowed host outlives dispatcher; weak owner/provider references.</summary>
    constructor Create(AController:TComponent;AHost:PRuneHost;const AMount:string;AProvider:TRuneRibbonSourceProvider;ABlocked,ABusinessBlocked:TRuneRibbonSourceBlocked);reintroduce;
    /// <summary>One distinct ordinary editor mode on the existing dispatcher; no new actor or queue.</summary>
    constructor CreateEditor(AController:TComponent;AHost:PRuneHost;const Target:string;
      AProvider:TRuneOwnerEditorProvider;ABlocked,ABusinessBlocked:TRuneRibbonSourceBlocked);
    /// <summary>Register the exact current owner editor document and source identity on the editor-only dispatcher.</summary>
    procedure RegisterEditorAt(DocumentEpoch:UInt64;Source:TComponent;SourceToken:UInt64);
    /// <summary>Install one weak post-only ordinary owner-editor native binding, distinct from a Ribbon mask.</summary>
    procedure AttachEditorTransport(Receiver:TComponent;Post:TNotifyEvent;Capture:TRuneEditorSourceCapture;Current:TRuneEditorSourceCurrent);
    /// <summary>Weak ordinary editor provider for editor-only mode; never a Ribbon date or Search provider.</summary>
    property EditorProvider:TRuneOwnerEditorProvider read FEditorProvider;
    /// <summary>Reject destruction during native capture or owner delivery.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Unregister weak references and exact idle receipt; never destroy the host.</summary>
    destructor Destroy;override;
    /// <summary>Register one current source-owned DateField at its actual native generation and source incarnation.</summary>
    procedure RegisterDateAt(Generation:UInt64;const Id:string;Source:TComponent;SourceToken:UInt64);
    /// <summary>Retire an exact date registration; pending business against it cannot execute.</summary>
    procedure UnregisterDate(const Id:string);
    /// <summary>Register exact current source-owned SearchBox on this same dispatcher.</summary>
    procedure RegisterSearchAt(Generation:UInt64;const Id:string;Source:TComponent;SourceToken:UInt64);
    /// <summary>Retire one exact Search registration, its local handoff proof and any replay authority.</summary>
    procedure UnregisterSearch(const Id:string);
    /// <summary>Capture typed local presentation event only; exact owner readback/delivery is deferred, never a source receipt.</summary>
    procedure CaptureSearchLocal(const EventKind,Payload:string);
    /// <summary>Install one post-only toolkit binding. All methods belong to the same live weak component.</summary>
    procedure AttachTransport(Receiver:TComponent;Post:TNotifyEvent;Capture:TRuneRibbonSourceCapture;Current:TRuneRibbonSourceCurrent);
    /// <summary>Detach only matching toolkit binding, cancel pending nonexecuting exact work.</summary>
    procedure DetachTransport(Receiver:TComponent);
    /// <summary>Field-only native presenter retirement: no new capture/business, keep post-only cleanup until exact terminal.</summary>
    procedure RetireTransportAuthority(Receiver:TComponent);
    /// <summary>Native callback: typed decode, reserve exact receipt, post then acknowledge. No source business.</summary>
    procedure CaptureOffer(const Payload:string);
    /// <summary>Post exact pending owner work after a nested early queue delivery unwinds.</summary>
    procedure Wake;
    /// <summary>Decline exact pending nonexecuting work outside native callback; no business replay.</summary>
    procedure DeclinePending;
    /// <summary>Process at most one exact deferred source offer; stale or declined work never executes source.</summary>
    function DrainOne:TRuneRibbonSourceDrain;
    /// <summary>Forget host or document already terminally destroyed/replaced. No native call.</summary>
    procedure Retire(HostDestroyed:Boolean);
    /// <summary>Pure exact idle presentation handoff proof for one current Search registration.</summary>
    /// <remarks>OwnerSequence is the actual last delivered local sequence recorded by the owner.
    /// Caller independently reattests actual current model generation and owner/native scope.
    /// This field-only query does not return/validate renderer draft or authoritative model text and never enables source business.</remarks>
    function SearchDraftAcknowledged(Generation:UInt64;const Id:string;Source:TComponent;
      Provider:TRuneRibbonSourceProvider;SourceToken,OwnerSequence:UInt64):Boolean;
    /// <summary>Retire uncommitted local acknowledgement on a real owner/native-scope loss. Field-only.</summary>
    procedure RetireSearchDraftAcknowledgments;
    /// <summary>Exact Ribbon mount ID.</summary>
    property Mount:string read FMount;
    /// <summary>Weak source provider; nil when destroyed.</summary>
    property Provider:TRuneRibbonSourceProvider read FProvider;
    /// <summary>Native capture or owner delivery in progress.</summary>
    property Active:Boolean read GetActive;
    /// <summary>Exact consumed receipt still owes native Finish; no new source business may be admitted.</summary>
    property HasFinishDebt:Boolean read FHasFinishDebt;
  end;
/// <summary>Pure current model identity gate for the exact deferred local search turn.</summary>
function RuneRibbonSearchLocalMatches(const Change:TRuneRibbonSourceSearchLocal;const Snapshot:TRuneRibbonSnapshot):Boolean;
/// <summary>Pure checked local presentation event decode; no source token or receipt granted.</summary>
function RuneRibbonSearchLocalDecode(const EventKind,Payload:string;out Change:TRuneRibbonSourceSearchLocal):Boolean;
implementation
uses
{$IF DEFINED(MSWINDOWS)} {$IFDEF FPC} Windows, {$ELSE} Winapi.Windows, {$ENDIF}{$ENDIF}
  RuneBindingJson,RuneWireUtf8;

const MaxRegistrations=4096;MaxLocalQueue=32;
  SourceReserve=1;SourcePosted=2;SourceConsume=3;SourceCancel=4;SourceFinish=5;SourceDateKind=1;SourceSearchKind=2;SourceEditorKind=5;

function TRuneRibbonSearchAck.Advance:Boolean;
begin
  if FExhausted or(FObservation=High(UInt64))then begin FExhausted:=True;FUnknown:=True;Exit(False)end;
  Inc(FObservation);Result:=True
end;
function TRuneRibbonSearchAck.Observe(Sequence:UInt64):UInt64;
begin
  Result:=0;if(Sequence=0)or(Sequence<=FSeen)or not Advance then Exit;
  FSeen:=Sequence;FUnknown:=True;Result:=FObservation
end;
procedure TRuneRibbonSearchAck.Unknown;
begin Advance;FUnknown:=True end;
procedure TRuneRibbonSearchAck.RetireDraft;
begin
  // No dirty/unknown local data after an exact initial or committed baseline.
  // A locally acknowledged but uncommitted draft does not survive an
  // unobserved owner/native-scope change as proven current renderer data.
  if FUnknown or(FCommitted<>FObservation)then Unknown
end;
procedure TRuneRibbonSearchAck.Complete(Observation,Sequence:UInt64);
begin
  if not FExhausted and(Observation<>0)and(Observation=FObservation)and(Sequence=FSeen)then
  begin FCompleted:=Observation;FUnknown:=False end
end;
procedure TRuneRibbonSearchAck.Commit(Observation:UInt64);
begin
  if not FExhausted and(Observation=FObservation)then begin FCommitted:=Observation;FUnknown:=False end
end;
function TRuneRibbonSearchAck.Acknowledged(OwnerSequence:UInt64):Boolean;
begin
  Result:=not FExhausted and not FUnknown and
    (((FObservation=0)and(OwnerSequence=0))or((FObservation<>0)and(FCommitted=FObservation))or
     ((FCompleted=FObservation)and(FSeen<>0)and(OwnerSequence=FSeen)))
end;

function TRuneRibbonSourceProvider.SearchEligible(Source:TComponent;const Offer:TRuneRibbonSourceSearchOffer):Boolean;
begin Result:=False end;
function TRuneRibbonSourceProvider.DeliverSearch(Source:TComponent;const Offer:TRuneRibbonSourceSearchOffer;out Readback:TRuneRibbonSourceSearchReadback):TRuneRibbonSourceOutcome;
begin Readback:=Default(TRuneRibbonSourceSearchReadback);Result:=rsoDeclined end;
procedure TRuneRibbonSourceProvider.SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);
begin end;

function TRuneRibbonSearchSourceProvider.DateEligible(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer):Boolean;
begin Result:=False end;
function TRuneRibbonSearchSourceProvider.DeliverDate(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer;out Readback:TRuneRibbonSourceDateReadbacks):TRuneRibbonSourceOutcome;
begin Readback:=nil;Result:=rsoDeclined end;

function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}
  Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}
  Result:=System.GetCurrentThreadID
{$ELSE}
  Result:=TThread.CurrentThread.ThreadID
{$ENDIF}
end;
procedure Invalid(const Detail:string);
begin raise ERuneProtocolError.Create('Ribbon source dispatcher: '+Detail) end;
function Live(Component:TComponent):Boolean;
begin Result:=(Component<>nil) and not(csDestroying in Component.ComponentState) end;
procedure Advance(var Serial:UInt64);
begin if Serial=High(UInt64) then Invalid('registration incarnation exhausted');Inc(Serial) end;
function SameVersion(const A,B:TRuneRibbonVersion):Boolean;
begin Result:=(A.Generation=B.Generation) and(A.Revision=B.Revision) end;
function RuneRibbonSearchLocalMatches(const Change:TRuneRibbonSourceSearchLocal;const Snapshot:TRuneRibbonSnapshot):Boolean;
var C:TRuneRibbonControl;
begin
  Result:=(Change.Occurrence<>0)and(Change.Sequence<>0)and(Change.SourceToken<>0)and(Change.Id<>'')and(Change.Callback<>'')and
    SameVersion(Change.Version,Snapshot.Version)and Snapshot.TryControl(Change.Id,C)and C.HasSearch and C.Enabled and C.Visible and
    (C.SearchState.Value.Kind=Change.Previous.Kind)and(C.SearchState.Value.Text=Change.Previous.Text)and
    (((Change.Kind=rslDraft)and(Change.Value.Kind=rsvText)and(Change.Callback=C.SearchState.OnDraft))or
     ((Change.Kind=rslClear)and(Change.Value.Kind=rsvNull)and(Change.Value.Text='')and C.SearchState.Composite and(Change.Callback=C.SearchState.OnClear)))
end;

constructor TRuneRibbonSources.Create(AController:TComponent;AHost:PRuneHost;const AMount:string;
  AProvider:TRuneRibbonSourceProvider;ABlocked,ABusinessBlocked:TRuneRibbonSourceBlocked);
begin
  // Ownerless dispatcher: Delphi can omit same-owner FreeNotification.
  // Controller explicitly owns and retires this borrowed-host instance.
  inherited Create(nil);FThread:=ThreadNow;
  if (AHost=nil) or (AMount='') or not Live(AController) or not Live(AProvider) or not Assigned(ABlocked) or
    (TMethod(ABlocked).Data<>Pointer(AController)) or not Assigned(ABusinessBlocked) or
    (TMethod(ABusinessBlocked).Data<>Pointer(AController)) then Invalid('live controller/provider required');
  FHost:=AHost;FMount:=AMount;FProvider:=AProvider;FController:=AController;FBlocked:=ABlocked;FBusinessBlocked:=ABusinessBlocked;
  FModel:=TRuneRibbon.Create(AHost,AMount);FController.FreeNotification(Self);
  if FProvider<>FController then FProvider.FreeNotification(Self)
end;
constructor TRuneRibbonSources.CreateEditor(AController:TComponent;AHost:PRuneHost;const Target:string;
  AProvider:TRuneOwnerEditorProvider;ABlocked,ABusinessBlocked:TRuneRibbonSourceBlocked);
begin
  FThread:=ThreadNow;inherited Create(nil);
  if(AHost=nil)or(Target='')or not Live(AController)or(AProvider=nil)or not Assigned(ABlocked)or
    (TMethod(ABlocked).Data<>Pointer(AController))or not Assigned(ABusinessBlocked)or
    (TMethod(ABusinessBlocked).Data<>Pointer(AController))then Invalid('live editor controller/provider required');
  // Before registering any weak notification or publishing this dispatcher.
  AProvider.RequireCreatorThread;
  if not Live(AProvider)then Invalid('live editor provider required');
  FEditorMode:=True;FHost:=AHost;FMount:=Target;FEditorProvider:=AProvider;FController:=AController;
  FBlocked:=ABlocked;FBusinessBlocked:=ABusinessBlocked;
  FController.FreeNotification(Self);if FEditorProvider<>FController then FEditorProvider.FreeNotification(Self)
end;
procedure TRuneRibbonSources.OwnerOnly;
begin if FThread<>ThreadNow then raise ERuneBridgeThreadError.CreateStatus('Ribbon source dispatcher',RUNE_WRONG_THREAD) end;
function TRuneRibbonSources.GetActive:Boolean;
begin Result:=FActive or FReceiving end;
procedure TRuneRibbonSources.BeforeDestruction;
begin
  OwnerOnly;
  if Active or ((FHost<>nil) and FHasFinishDebt) then
    raise ERuneBridgeBusyError.CreateStatus('Ribbon source dispatcher destruction',RUNE_BUSY);
  inherited
end;
destructor TRuneRibbonSources.Destroy;
var I:Integer;
begin
  if (FHost<>nil) and FHasPending and Assigned(FBlocked) and not FBlocked() then try CancelPending except end;
  if FController<>nil then FController.RemoveFreeNotification(Self);
  if (FProvider<>nil) and(FProvider<>FController) then FProvider.RemoveFreeNotification(Self);
  if (FEditorProvider<>nil)and(FEditorProvider<>FController)then FEditorProvider.RemoveFreeNotification(Self);
  if (FTransport<>nil) and(FTransport<>FController) and(FTransport<>FProvider)and(FTransport<>FEditorProvider) then FTransport.RemoveFreeNotification(Self);
  for I:=0 to High(FRoutes) do
    if (FRoutes[I].Source<>nil) and(FRoutes[I].Source<>FProvider)and(FRoutes[I].Source<>FEditorProvider) and(FRoutes[I].Source<>FController) and(FRoutes[I].Source<>FTransport) then
      FRoutes[I].Source.RemoveFreeNotification(Self);
  FModel.Free;FHost:=nil;FProvider:=nil;FEditorProvider:=nil;FController:=nil;FTransport:=nil;FPost:=nil;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil;
  inherited
end;
procedure TRuneRibbonSources.Notification(AComponent:TComponent;Operation:TOperation);
var I:Integer;
begin
  inherited;if Operation<>opRemove then Exit;
  if AComponent=FController then begin FController:=nil;FHost:=nil;FBlocked:=nil;FBusinessBlocked:=nil;ClearPending;ClearFinishDebt end;
  if AComponent=FProvider then FProvider:=nil;
  if AComponent=FEditorProvider then FEditorProvider:=nil;
  if AComponent=FTransport then begin ClearLocalPending;FTransportRetired:=True;FTransport:=nil;FPost:=nil;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil end;
  for I:=0 to High(FRoutes) do if FRoutes[I].Source=AComponent then FRoutes[I].Source:=nil
  // No native call in destruction notification. Exact pending turn declines.
end;
function TRuneRibbonSources.FindRoute(const Id:string):Integer;
var I:Integer;
begin for I:=0 to High(FRoutes) do if FRoutes[I].Id=Id then Exit(I);Result:=-1 end;
function TRuneRibbonSources.OtherWatch(Component:TComponent):Boolean;
var I:Integer;
begin
  if (Component=nil) or(Component=FProvider)or(Component=FEditorProvider) or(Component=FController) or(Component=FTransport) then Exit(True);
  for I:=0 to High(FRoutes) do if FRoutes[I].Source=Component then Exit(True);
  Result:=False
end;
procedure TRuneRibbonSources.Unwatch(Component:TComponent);
begin if not OtherWatch(Component) then Component.RemoveFreeNotification(Self) end;
procedure TRuneRibbonSources.ClearRoutes;
var Old:TRegistrations;I:Integer;
begin
  ClearLocalPending;Old:=FRoutes;FRoutes:=nil;
  for I:=0 to High(Old) do Unwatch(Old[I].Source);
  FRegisteredGeneration:=0;FEditorEpoch:=0
end;
function TRuneRibbonSources.ModelSnapshot:TRuneRibbonSnapshot;
begin
  Result:=FModel.ReadState
end;
procedure TRuneRibbonSources.Publish(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion);
begin
  FModel.ApplyModelAt(Delta,Expected)
end;
procedure TRuneRibbonSources.RegisterDateAt(Generation:UInt64;const Id:string;Source:TComponent;SourceToken:UInt64);
var S:TRuneRibbonSnapshot;C:TRuneRibbonControl;I:Integer;Old:TComponent;
begin
  OwnerOnly;if FEditorMode then Invalid('Date registration on editor dispatcher');
  if (FHost=nil) or FHasFinishDebt or not Assigned(FBlocked) or FBlocked() or FReceiving then raise ERuneBridgeBusyError.CreateStatus('register Ribbon date source',RUNE_BUSY);
  if (Generation=0) or(SourceToken=0) or(Id='') or(Length(WireEncode(Id))>256) or not Live(Source) or not Live(FProvider) then Invalid('source identity');
  S:=ModelSnapshot;
  if (S.Generation<>Generation) or not S.TryControl(Id,C) or not C.HasDate or not C.DateState.SourceOwned then Invalid('current source-owned DateField required');
  if FRegisteredGeneration<>Generation then
  begin
    // Reimport changes the native document; old route/watch storage must
    // not accumulate or be relabeled with a new source generation.
    CancelPending;ClearRoutes;FRegisteredGeneration:=Generation
  end;
  I:=FindRoute(Id);Old:=nil;
  if I>=0 then begin
    if (FRoutes[I].Kind=SourceDateKind)and(FRoutes[I].Generation=Generation) and(FRoutes[I].Source=Source) and(FRoutes[I].SourceToken=SourceToken) and(FRoutes[I].Callback=C.Callbacks.OnChange) then Exit;
    if FRoutes[I].Kind=SourceSearchKind then FRetiredSearchGeneration:=Generation;
    Old:=FRoutes[I].Source
  end else begin
    if Length(FRoutes)>=MaxRegistrations then Invalid('registration budget');
    I:=Length(FRoutes)
  end;
  Advance(FRouteSerial);
  if not OtherWatch(Source) then Source.FreeNotification(Self);
  if I=Length(FRoutes) then
    try SetLength(FRoutes,I+1) except Unwatch(Source);raise end;
  FRoutes[I].Id:=Id;FRoutes[I].Kind:=SourceDateKind;FRoutes[I].SearchAck:=Default(TRuneRibbonSearchAck);FRoutes[I].SearchAckTransport:=0;FRoutes[I].LocalSequence:=0;FRoutes[I].DraftCallback:='';FRoutes[I].ClearCallback:='';FRoutes[I].Callback:=C.Callbacks.OnChange;FRoutes[I].Generation:=Generation;
  FRoutes[I].Source:=Source;FRoutes[I].SourceToken:=SourceToken;FRoutes[I].Serial:=FRouteSerial;Unwatch(Old)
end;
procedure TRuneRibbonSources.RegisterEditorAt(DocumentEpoch:UInt64;Source:TComponent;SourceToken:UInt64);
var S:TRuneOwnerEditorSnapshot;
begin
  OwnerOnly;
  if not FEditorMode or(FHost=nil)or Active or FHasFinishDebt or not Assigned(FBlocked)or FBlocked()then
    raise ERuneBridgeBusyError.CreateStatus('register owner editor source',RUNE_BUSY);
  if(DocumentEpoch=0)or(SourceToken=0)or not Live(Source)or not Live(FEditorProvider)then Invalid('editor identity');
  S:=RuneOwnerEditorGet(FHost,FMount,DocumentEpoch);
  if not S.HasGroup or S.Retired or(S.Group.Fields[0].Name<>FMount)then Invalid('current owner editor group required');
  if Length(FRoutes)>0 then Invalid('one exact editor route per document');
  Advance(FRouteSerial);if not OtherWatch(Source)then Source.FreeNotification(Self);
  try SetLength(FRoutes,1)except Unwatch(Source);raise end;
  FRoutes[0].Id:=FMount;FRoutes[0].Kind:=SourceEditorKind;FRoutes[0].Generation:=S.Group.Generation;FRoutes[0].Occurrence:=S.Group.Fields[0].Occurrence;
  FRoutes[0].Source:=Source;FRoutes[0].SourceToken:=SourceToken;FRoutes[0].Serial:=FRouteSerial;
  FRegisteredGeneration:=S.Group.Generation;FEditorEpoch:=DocumentEpoch
end;
procedure TRuneRibbonSources.UnregisterDate(const Id:string);
var I,J:Integer;Old:TComponent;
begin
  OwnerOnly;if FEditorMode then Invalid('Date unregister on editor dispatcher');if FReceiving or not Assigned(FBlocked) or FBlocked() then raise ERuneBridgeBusyError.CreateStatus('unregister Ribbon date source',RUNE_BUSY);
  I:=FindRoute(Id);if (I<0)or(FRoutes[I].Kind<>SourceDateKind)then Exit;Old:=FRoutes[I].Source;
  for J:=I to High(FRoutes)-1 do FRoutes[J]:=FRoutes[J+1];
  SetLength(FRoutes,Length(FRoutes)-1);Unwatch(Old)
end;
procedure TRuneRibbonSources.RegisterSearchAt(Generation:UInt64;const Id:string;Source:TComponent;SourceToken:UInt64);
var S:TRuneRibbonSnapshot;C:TRuneRibbonControl;I:Integer;Old:TComponent;
begin
  OwnerOnly;if FEditorMode then Invalid('Search registration on editor dispatcher');
  if(FHost=nil)or Active or FHasFinishDebt or not Assigned(FBlocked)or FBlocked()then raise ERuneBridgeBusyError.CreateStatus('register Ribbon search source',RUNE_BUSY);
  if(Generation=0)or(SourceToken=0)or(Id='')or(Length(WireEncode(Id))>256)or not Live(Source)or not Live(FProvider)then Invalid('search identity');
  S:=ModelSnapshot;
  if(S.Generation<>Generation)or not S.TryControl(Id,C)or not C.HasSearch then Invalid('current SearchBox required');
  if FRegisteredGeneration<>Generation then begin CancelPending;ClearRoutes;FRegisteredGeneration:=Generation end;
  I:=FindRoute(Id);Old:=nil;
  if I>=0 then begin
    if(FRoutes[I].Kind=SourceSearchKind)and(FRoutes[I].Generation=Generation)and(FRoutes[I].Source=Source)and
      (FRoutes[I].SourceToken=SourceToken)and(FRoutes[I].Callback=C.SearchState.OnSubmit)and
      (FRoutes[I].DraftCallback=C.SearchState.OnDraft)and(FRoutes[I].ClearCallback=C.SearchState.OnClear)then Exit;
    // A replacement within the same current native generation cannot
    // prove its old retained renderer draft was discarded.
    FRetiredSearchGeneration:=Generation;Old:=FRoutes[I].Source
  end else begin if Length(FRoutes)>=MaxRegistrations then Invalid('registration budget');I:=Length(FRoutes) end;
  Advance(FRouteSerial);if not OtherWatch(Source)then Source.FreeNotification(Self);
  if I=Length(FRoutes)then try SetLength(FRoutes,I+1)except Unwatch(Source);raise end;
  FRoutes[I].Id:=Id;FRoutes[I].Kind:=SourceSearchKind;FRoutes[I].LocalSequence:=0;FRoutes[I].Generation:=Generation;
  FRoutes[I].SearchAck:=Default(TRuneRibbonSearchAck);FRoutes[I].SearchAckTransport:=FTransportSerial;
  if FRetiredSearchGeneration=Generation then FRoutes[I].SearchAck.Unknown;
  FRoutes[I].Callback:=C.SearchState.OnSubmit;FRoutes[I].DraftCallback:=C.SearchState.OnDraft;FRoutes[I].ClearCallback:=C.SearchState.OnClear;
  FRoutes[I].Source:=Source;FRoutes[I].SourceToken:=SourceToken;FRoutes[I].Serial:=FRouteSerial;Unwatch(Old)
end;
function TRuneRibbonSources.SearchDraftAcknowledged(Generation:UInt64;const Id:string;Source:TComponent;
  Provider:TRuneRibbonSourceProvider;SourceToken,OwnerSequence:UInt64):Boolean;
var I:Integer;
begin
  OwnerOnly;Result:=False;
  if FEditorMode or(FHost=nil)or not Live(Self)or not Live(FController)or Active or FHasPending or FHasFinishDebt or
    (Length(FLocalQueue)<>0)or FTransportRetired or not Live(FTransport)or not Live(FProvider)or
    (FProvider<>Provider)or not Live(Source)or(Generation<>FRegisteredGeneration)then Exit;
  I:=FindRoute(Id);if I<0 then Exit;
  Result:=(FRoutes[I].Kind=SourceSearchKind)and(FRoutes[I].Generation=Generation)and
    (FRoutes[I].Source=Source)and(FRoutes[I].SourceToken=SourceToken)and
    (FRoutes[I].SearchAckTransport=FTransportSerial)and(FTransportSerial<>0)and
    FRoutes[I].SearchAck.Acknowledged(OwnerSequence)
end;
procedure TRuneRibbonSources.RetireSearchDraftAcknowledgments;
var I:Integer;
begin
  OwnerOnly;for I:=0 to High(FRoutes)do if FRoutes[I].Kind=SourceSearchKind then FRoutes[I].SearchAck.RetireDraft
end;
procedure TRuneRibbonSources.UnregisterSearch(const Id:string);
var I,J:Integer;Old:TComponent;
begin
  OwnerOnly;if FEditorMode then Invalid('Search unregister on editor dispatcher');
  if FReceiving or not Assigned(FBlocked)or FBlocked()then raise ERuneBridgeBusyError.CreateStatus('unregister Ribbon search source',RUNE_BUSY);
  I:=FindRoute(Id);if(I<0)or(FRoutes[I].Kind<>SourceSearchKind)then Exit;
  FRetiredSearchGeneration:=FRoutes[I].Generation;Old:=FRoutes[I].Source;
  for J:=I to High(FRoutes)-1 do FRoutes[J]:=FRoutes[J+1];SetLength(FRoutes,Length(FRoutes)-1);Unwatch(Old)
end;
procedure TRuneRibbonSources.AttachTransport(Receiver:TComponent;Post:TNotifyEvent;Capture:TRuneRibbonSourceCapture;Current:TRuneRibbonSourceCurrent);
begin
  OwnerOnly;if FEditorMode then Invalid('masked transport on editor dispatcher');
  if (FHost=nil) or Active or not Assigned(FBlocked) or FBlocked() then raise ERuneBridgeBusyError.CreateStatus('attach Ribbon source transport',RUNE_BUSY);
  if (FTransport<>nil) or not Live(Receiver) or not Assigned(Post) or not Assigned(Capture) or not Assigned(Current) or
    (TMethod(Post).Data<>Pointer(Receiver)) or(TMethod(Capture).Data<>Pointer(Receiver)) or(TMethod(Current).Data<>Pointer(Receiver)) then Invalid('one exact transport required');
  Advance(FTransportSerial);if not OtherWatch(Receiver) then Receiver.FreeNotification(Self);
  FTransport:=Receiver;FTransportRetired:=False;FPost:=Post;FCapture:=Capture;FCurrent:=Current
end;
procedure TRuneRibbonSources.AttachEditorTransport(Receiver:TComponent;Post:TNotifyEvent;
  Capture:TRuneEditorSourceCapture;Current:TRuneEditorSourceCurrent);
begin
  OwnerOnly;
  if not FEditorMode or(FHost=nil)or Active or not Assigned(FBlocked)or FBlocked()then
    raise ERuneBridgeBusyError.CreateStatus('attach owner editor transport',RUNE_BUSY);
  if(FTransport<>nil)or not Live(Receiver)or not Assigned(Post)or not Assigned(Capture)or not Assigned(Current)or
    (TMethod(Post).Data<>Pointer(Receiver))or(TMethod(Capture).Data<>Pointer(Receiver))or(TMethod(Current).Data<>Pointer(Receiver))then Invalid('one exact editor transport required');
  Advance(FTransportSerial);if not OtherWatch(Receiver)then Receiver.FreeNotification(Self);
  FTransport:=Receiver;FTransportRetired:=False;FPost:=Post;FCaptureEditor:=Capture;FCurrentEditor:=Current
end;
procedure TRuneRibbonSources.DetachTransport(Receiver:TComponent);
begin
  OwnerOnly;if (Receiver=nil) or(Receiver<>FTransport) then Exit;
  if Active or not Assigned(FBlocked) or FBlocked() then raise ERuneBridgeBusyError.CreateStatus('detach Ribbon source transport',RUNE_BUSY);
  ClearLocalPending;FTransportRetired:=True;FTransport:=nil;FPost:=nil;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil;Unwatch(Receiver);CancelPending;
  // An already executing command's cleanup is separate from transport.
  // One remaining exact retry is permitted; retain debt on failure for
  // explicit owner drain or terminal host destruction.
  if FHasFinishDebt and(FFinishAttempts<2) then begin FActive:=True;try FinishDebt finally FActive:=False end end
end;
procedure TRuneRibbonSources.RetireTransportAuthority(Receiver:TComponent);
begin
  OwnerOnly;if (Receiver=nil) or(Receiver<>FTransport) then Exit;
  RetireSearchDraftAcknowledgments;ClearLocalPending;FTransportRetired:=True;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil
  // Do not cancel here: presenter may be in component destruction or a
  // native stack. Keep the post-only transport for exact deferred cleanup.
end;
procedure TRuneRibbonSources.ClearLocalPending;
begin SetLength(FLocalQueue,0) end;
procedure TRuneRibbonSources.ClearPending;
begin FPending:=Default(TScheduled);FHasPending:=False;FPosted:=False end;
procedure TRuneRibbonSources.ClearFinishDebt;
begin FFinishItem:=Default(TScheduled);FHasFinishDebt:=False;FFinishAttempts:=0 end;
procedure TRuneRibbonSources.FinishDebt;
var Code:Integer;
begin
  if not FHasFinishDebt then Exit;
  if FFinishAttempts>=2 then Exit; // bounded automatic/exact retry; close host if unresolved
  Inc(FFinishAttempts);
  try
    Code:=Claim(FFinishItem,SourceFinish,False);
    // STALE means the exact executing receipt is no longer present in this
    // host/receiver. Never clear debt for BUSY or an indeterminate bridge error.
    if (Code=RUNE_OK) or(Code=RUNE_STALE) then begin ClearFinishDebt;Exit end;
    CheckRune('finish Ribbon source receipt',Code)
  except
    on E:Exception do
      raise ERuneRibbonSourceFinishError.Create('Consumed Ribbon source receipt still owes Finish; never replay source: '+{$IFDEF FPC}UTF8Decode(E.Message){$ELSE}E.Message{$ENDIF})
  end
end;
function TRuneRibbonSources.Claim(const Item:TScheduled;Op:Cardinal;Permission:Boolean):Integer;
var R:TRuneRibbonSourceClaimV1;
begin
  if FHost=nil then Exit(RUNE_STALE);
  R:=Default(TRuneRibbonSourceClaimV1);R.StructSize:=SizeOf(R);R.Operation:=Op;R.Kind:=Item.Kind;
  R.Permission:=Ord(Permission);R.Receiver:=Item.Receiver;R.Serial:=Item.Serial;
  Result:=rune_bridge_ribbon_claim_event_v1(FHost,@R)
end;
procedure TRuneRibbonSources.CancelPending;
var Item:TScheduled;Code:Integer;
begin
  if not FHasPending then Exit;Item:=FPending;ClearPending;
  Code:=Claim(Item,SourceCancel,False);
  if (Code<>RUNE_OK) and(Code<>RUNE_STALE) then CheckRune('cancel Ribbon source receipt',Code)
end;
function SearchJsonValue(const State,Text:string):TRuneRibbonSearchValue;
var K:TRuneRibbonSearchValueKind;
begin
  if State='text'then K:=rsvText else if State='null'then K:=rsvNull else if State='unset'then K:=rsvUnset
  else begin K:=rsvText;Invalid('search state') end;
  Result:=TRuneRibbonSearchValue.Make(K,Text)
end;
function TRuneRibbonSources.Decode(const Payload:string;out Item:TScheduled):Boolean;
var D:TRuneBindingJson;R,V,Receipt:TRuneJsonValue;Trigger:string;Differs:Boolean;
  function Need(const Key:string):TRuneJsonValue;
  begin Result:=R.Field(Key);if Result=nil then Invalid('missing source metadata') end;
  function Str(const Key:string;Nullable:Boolean):string;
  var N:TRuneJsonValue;
  begin N:=Need(Key);if Nullable and(N.Kind=jkNull) then Exit('');if N.Kind<>jkString then Invalid('source metadata type');Result:=N.Text end;
begin
  Result:=False;Item:=Default(TScheduled);
  if FEditorMode then begin
    Item.Kind:=SourceEditorKind;Item.Editor:=ReadRuneOwnerEditorOffer(FMount,Payload);
    Item.Receiver:=Item.Editor.Receiver;Item.Serial:=Item.Editor.Serial;Exit(True)
  end;
  Item.Kind:=SourceDateKind;
  if (Length(Payload)>256*1024) or(Length(WireEncode(Payload))>256*1024) then Exit;
  D:=TRuneBindingJson.Create(Payload);
  try
    R:=D.Root;if R.Kind<>jkObject then Exit;
    V:=R.Field('kind');if(V=nil)or(V.Kind<>jkString)then Exit;
    if V.Text='searchBox' then begin
      Item.Kind:=SourceSearchKind;
      if Str('phase',False)<>'request' then Exit;
      Item.Search.Id:=Str('id',False);Item.Search.Callback:=Str('callback',False);Item.Search.Tag:=Str('tag',True);
      Item.Search.Version.Generation:=RuneBindingUInt(Need('generation'));Item.Search.Version.Revision:=RuneBindingUInt(Need('revision'));
      Item.Search.Value:=SearchJsonValue(Str('search_value_state',False),Str('search_text',False));
      Item.Search.Previous:=SearchJsonValue(Str('previous_search_value_state',False),Str('previous_search_text',False));
      Trigger:=Str('search_trigger',False);
      if Trigger='enter'then Item.Search.Trigger:=rstEnter else if Trigger='shift_enter'then Item.Search.Trigger:=rstShiftEnter
      else if Trigger='glyph'then Item.Search.Trigger:=rstGlyph else Exit;
      Differs:=(Item.Search.Value.Kind<>Item.Search.Previous.Kind)or(Item.Search.Value.Text<>Item.Search.Previous.Text);
      V:=Need('candidate_differs');if(V.Kind<>jkBoolean)or((V.Text='true')<>Differs)then Exit;
      Receipt:=Need('source_receipt');if Receipt.Kind<>jkObject then Exit;
      V:=Receipt.Field('kind');if(V=nil)or(V.Kind<>jkString)or(V.Text<>'search_submit')then Exit;
      Item.Receiver:=RuneBindingUInt(Receipt.Field('receiver'));Item.Serial:=RuneBindingUInt(Receipt.Field('serial'));
      Exit((Item.Receiver<>0)and(Item.Serial<>0)and(Item.Search.Id<>'')and(Item.Search.Callback<>''))
    end;
    if V.Text<>'dateField'then Exit;
    Item.Offer.Change:=ReadRuneRibbonDateProposal(Payload);
    Item.Offer.Id:=Str('id',False);Item.Offer.Callback:=Str('callback',True);Item.Offer.Tag:=Str('tag',True);
    Item.Offer.Version.Generation:=RuneBindingUInt(Need('generation'));Item.Offer.Version.Revision:=RuneBindingUInt(Need('revision'));
    Receipt:=Need('source_receipt');Item.Receiver:=RuneBindingUInt(Receipt.Field('receiver'));Item.Serial:=RuneBindingUInt(Receipt.Field('serial'));
    Result:=True
  finally D.Free end
end;
function TRuneRibbonSources.ItemId(const Item:TScheduled):string;
begin if Item.Kind=SourceEditorKind then Result:=Item.Editor.Id else if Item.Kind=SourceSearchKind then Result:=Item.Search.Id else Result:=Item.Offer.Id end;

function TRuneRibbonSources.CaptureCurrent(const Item:TScheduled):Boolean;
begin
  if Item.Kind=SourceEditorKind then Result:=Assigned(FCurrentEditor)and FCurrentEditor(Item.EditorWitness)
  else Result:=Assigned(FCurrent)and FCurrent(Item.NativeToken,Item.Witness)
end;

function TRuneRibbonSources.RouteLive(const Item:TScheduled;out R:TRegistration):Boolean;
var I:Integer;
begin
  R:=Default(TRegistration);I:=FindRoute(ItemId(Item));
  if I<0 then Exit(False);R:=FRoutes[I];if R.Kind<>Item.Kind then Exit(False);
  if Item.Kind=SourceEditorKind then Exit(FEditorMode and Live(FEditorProvider)and Live(R.Source)and
    (R.Serial=Item.RouteSerial)and(R.SourceToken=Item.Editor.SourceToken)and
    (R.Generation=Item.Editor.Generation)and(R.Occurrence=Item.Editor.Occurrence));
  if FEditorMode or not Live(FProvider)then Exit(False);
  if Item.Kind=SourceSearchKind then Exit(Live(R.Source)and(R.Serial=Item.RouteSerial)and
    (R.SourceToken=Item.Search.SourceToken)and(R.Generation=Item.Search.Version.Generation)and(R.Callback=Item.Search.Callback));
  Result:=Live(R.Source) and(R.Serial=Item.RouteSerial) and(R.SourceToken=Item.Offer.SourceToken) and
    (R.Generation=Item.Offer.Version.Generation) and(R.Callback=Item.Offer.Callback)
end;
procedure TRuneRibbonSources.CaptureOffer(const Payload:string);
var Item:TScheduled;I,Code:Integer;R:TRegistration;
begin
  OwnerOnly;
  if(FHost=nil)or FHasFinishDebt or FTransportRetired or Active or not Live(FTransport)or not Assigned(FPost)then Exit;
  if FEditorMode then begin
    if not Live(FEditorProvider)or not Assigned(FCaptureEditor)or not Assigned(FCurrentEditor)then Exit
  end else if not Live(FProvider)or not Assigned(FCapture)or not Assigned(FCurrent)then Exit;
  try if not Decode(Payload,Item) then Exit except on ERuneError do Exit end;
  if FHasPending and (FPending.Receiver=Item.Receiver) and (FPending.Serial=Item.Serial) then Exit;
  I:=FindRoute(ItemId(Item));if I<0 then Exit;
  Item.RouteSerial:=FRoutes[I].Serial;Item.TransportSerial:=FTransportSerial;
  if FEditorMode then Item.Editor.SourceToken:=FRoutes[I].SourceToken
  else if Item.Kind=SourceSearchKind then begin
    Item.Search.SourceToken:=FRoutes[I].SourceToken;Item.SearchObservation:=FRoutes[I].SearchAck.Observation
  end else Item.Offer.SourceToken:=FRoutes[I].SourceToken;
  if not RouteLive(Item,R) then Exit;
  FReceiving:=True;
  try
    if FEditorMode then begin
      if not FCaptureEditor(Item.EditorWitness)or(Item.EditorWitness.InputEpoch=0)or(Item.EditorWitness.Drawn=0)then Exit
    end else if not FCapture(Item.NativeToken,Item.Witness)or(Item.NativeToken=0)or(Item.Witness.Incarnation=0)then Exit;
    if not RouteLive(Item,R) or(Item.TransportSerial<>FTransportSerial) or FTransportRetired or not Live(FTransport) then Exit;
    Code:=Claim(Item,SourceReserve,False);if Code=RUNE_STALE then Exit;CheckRune('reserve Ribbon source receipt',Code);
    // Only a successfully reserved NEW exact TLS receipt can replace an old
    // locally retained slot. Worker one-pending invariant proves old retirement.
    // An alien event failing Reserve leaves the older local slot untouched.
    FPending:=Item;FHasPending:=True;FPosted:=False;
    try
      // A nested queued delivery before ACK observes FReceiving and cannot execute.
      FPost(Self);
      if (Item.TransportSerial<>FTransportSerial) or FTransportRetired or not Live(FTransport) or not RouteLive(Item,R) then begin CancelPending;Exit end;
      Code:=Claim(Item,SourcePosted,False);
      if Code=RUNE_STALE then begin ClearPending;Exit end;
      CheckRune('acknowledge posted Ribbon source receipt',Code);FPosted:=True
    except try CancelPending except end;raise end
  finally FReceiving:=False end
end;
procedure TRuneRibbonSources.Wake;
begin
  OwnerOnly;
  if FHasFinishDebt then begin
    if (FFinishAttempts<2) and not Active and Live(FTransport) and Assigned(FPost) then
    begin
      FPost(Self) // debt remains if posting fails; manual drain or host close, no business
    end;
    Exit
  end;
  if ((FHasPending and FPosted)or(Length(FLocalQueue)>0))and not Active and Live(FTransport) and Assigned(FPost) then
    try FPost(Self) except ClearLocalPending;try CancelPending except end;raise end
end;
procedure TRuneRibbonSources.DeclinePending;
begin
  OwnerOnly;if Active then raise ERuneBridgeBusyError.CreateStatus('decline Ribbon source receipt',RUNE_BUSY);
  ClearLocalPending;CancelPending
end;
function TRuneRibbonSources.BuildReadback(const Item:TScheduled;const Readback:TRuneRibbonSourceDateReadbacks;
  const Before:array of TRegistration):TRuneRibbonModelDelta;
var I,J,K,N:Integer;Found,Acted:Boolean;
begin
  Result:=Default(TRuneRibbonModelDelta);N:=Length(Readback);
  if (N=0) or(N>Length(Before)) then Invalid('authoritative readback count');
  Result.Fields:=[rmfControls];SetLength(Result.Controls,N);Acted:=False;
  for I:=0 to N-1 do
  begin
    K:=FindRoute(Readback[I].Id);Found:=False;
    if (K<0) or(FRoutes[K].Kind<>SourceDateKind)or not Live(FRoutes[K].Source) or(FRoutes[K].Generation<>Item.Offer.Version.Generation) or
      (Readback[I].SourceToken<>FRoutes[K].SourceToken) then Invalid('retired date readback route');
    for J:=0 to High(Before) do if (Before[J].Id=Readback[I].Id) and(Before[J].Serial=FRoutes[K].Serial) then begin Found:=True;Break end;
    if not Found then Invalid('replaced date readback route');
    for J:=0 to I-1 do if Readback[J].Id=Readback[I].Id then Invalid('duplicate date readback');
    if Readback[I].Id=Item.Offer.Id then Acted:=True;
    Result.Controls[I].Id:=Readback[I].Id;Result.Controls[I].Delta.Fields:=[rrDate];
    Result.Controls[I].Delta.DateDelta:=TRuneRibbonDateDelta.SetValue(Readback[I].Value)
  end;
  if not Acted then Invalid('missing acted-on date readback')
end;
function TRuneRibbonSources.DrainEditorItem(const Item:TScheduled):TRuneRibbonSourceDrain;
var P:TRuneOwnerEditorProvider;R:TRegistration;S:TRuneOwnerEditorSnapshot;G:TRuneOwnerEditorGroup;
  OK:Boolean;Code:Integer;Outcome:TRuneOwnerEditorOutcome;
  function ExactLocal:Boolean;
  begin
    Result:=(FHost<>nil)and(P=FEditorProvider)and Live(P)and(Item.TransportSerial=FTransportSerial)and
      Live(FTransport)and not FTransportRetired and RouteLive(Item,R)
  end;
begin
  P:=FEditorProvider;OK:=False;G:=Default(TRuneOwnerEditorGroup);
  if ExactLocal and Assigned(FBusinessBlocked)and not FBusinessBlocked()and ExactLocal then
  begin
    S:=RuneOwnerEditorGet(FHost,FMount,FEditorEpoch);
    OK:=RuneOwnerEditorExactOffer(S,Item.Editor)and ExactLocal and CaptureCurrent(Item)and ExactLocal;
    if OK then OK:=P.InvokeEligible(R.Source,Item.Editor);
    // Each potentially foreign call is followed by the exact weak registration
    // and transport check before the next borrowed call or one-shot Consume.
    OK:=OK and ExactLocal and Assigned(FBusinessBlocked)and not FBusinessBlocked()and ExactLocal and
      CaptureCurrent(Item)and ExactLocal
  end;
  Code:=Claim(Item,SourceConsume,OK);
  if Code=RUNE_BUSY then Exit(rsdBusy);
  ClearPending;if Code=RUNE_STALE then Exit(rsdProcessed);
  CheckRune('consume owner editor receipt',Code);
  FFinishItem:=Item;FHasFinishDebt:=True;FFinishAttempts:=0; // SAME common debt before source
  if OK and ExactLocal then
  begin
    Outcome:=P.InvokeDeliver(R.Source,Item.Editor,G);
    // Once original source executed, preserve the existing exact source
    // readback/Finish policy even if the transport retired during its turn.
    if(FHost=nil)or(P<>FEditorProvider)or not RouteLive(Item,R)then
      raise ERuneRibbonSourceViewError.Create('Owner editor source retired after execution; never retry');
    try RuneOwnerEditorReply(FHost,Item.Editor,Outcome,G)
    except on E:Exception do raise ERuneRibbonSourceViewError.Create('Owner editor authoritative source update failed; never retry: '+{$IFDEF FPC}UTF8Decode(E.Message){$ELSE}E.Message{$ENDIF}) end;
    if Outcome=reoIndeterminate then raise ERuneRibbonSourceOutcomeError.Create('Owner editor source outcome uncertain; never retry')
  end;
  Result:=rsdProcessed
end;

function RuneRibbonSearchLocalDecode(const EventKind,Payload:string;out Change:TRuneRibbonSourceSearchLocal):Boolean;
var D:TRuneBindingJson;O:TRuneJsonValue;
  function Str(const Key:string;Nullable:Boolean=False):string;
  var N:TRuneJsonValue;
  begin
    N:=O.Field(Key);if N=nil then Invalid('missing search local metadata');
    if Nullable and(N.Kind=jkNull)then Exit('');
    if N.Kind<>jkString then Invalid('search local metadata');Result:=N.Text
  end;
begin
  Result:=False;Change:=Default(TRuneRibbonSourceSearchLocal);
  try
    if(Length(Payload)>256*1024)or(Length(WireEncode(Payload))>256*1024)then Exit;
    D:=TRuneBindingJson.Create(Payload);
    try
      O:=D.Root;if(O.Kind<>jkObject)or(Str('kind')<>'searchBox')or(O.Field('source_receipt')<>nil)or(O.Field('search_trigger')<>nil)then Exit;
      if(EventKind='ribbon_search_draft')and(Str('phase')='draft')then Change.Kind:=rslDraft
      else if(EventKind='ribbon_search_clear')and(Str('phase')='clear')then Change.Kind:=rslClear else Exit;
      Change.Id:=Str('id');Change.Callback:=Str('callback');Change.Tag:=Str('tag',True);
      Change.Version.Generation:=RuneBindingUInt(O.Field('generation'));Change.Version.Revision:=RuneBindingUInt(O.Field('revision'));
      Change.Occurrence:=RuneBindingUInt(O.Field('search_occurrence'));Change.Sequence:=RuneBindingUInt(O.Field('search_local_sequence'));
      Change.Value:=SearchJsonValue(Str('search_value_state'),Str('search_text'));
      Change.Previous:=SearchJsonValue(Str('previous_search_value_state'),Str('previous_search_text'));
      Result:=(Change.Id<>'')and(Change.Callback<>'')and(Change.Version.Generation<>0)and(Change.Version.Revision<>0)and
        (Change.Occurrence<>0)and(Change.Sequence<>0)and(((Change.Kind=rslDraft)and(Change.Value.Kind=rsvText))or
        ((Change.Kind=rslClear)and(Change.Value.Kind=rsvNull)))
    finally D.Free end
  except on ERuneError do begin Change:=Default(TRuneRibbonSourceSearchLocal);Result:=False end end
end;
procedure TRuneRibbonSources.CaptureSearchLocal(const EventKind,Payload:string);
var Item:TScheduledLocal;I,N:Integer;R:TRegistration;
  function ExactLocal:Boolean;
  begin
    I:=FindRoute(Item.Change.Id);Result:=(I>=0)and(FRoutes[I].Kind=SourceSearchKind)and(FRoutes[I].Serial=R.Serial)and
      (FRoutes[I].Source=R.Source)and(FRoutes[I].SourceToken=R.SourceToken)and(FRoutes[I].Generation=Item.Change.Version.Generation)and
      (Item.Change.Sequence>FRoutes[I].LocalSequence)and Live(R.Source)and Live(FProvider)and Live(FTransport)and
      not FTransportRetired and(Item.TransportSerial=FTransportSerial)
  end;
begin
  OwnerOnly;if FEditorMode or(FHost=nil)then Exit;
  // Observe raw exact local ingress before every permission/queue denial.
  // No owner callback, native read, business authority or replay here.
  Item:=Default(TScheduledLocal);
  if not RuneRibbonSearchLocalDecode(EventKind,Payload,Item.Change)then begin
    for I:=0 to High(FRoutes)do if FRoutes[I].Kind=SourceSearchKind then FRoutes[I].SearchAck.Unknown;
    Exit
  end;
  I:=FindRoute(Item.Change.Id);if I<0 then Exit;R:=FRoutes[I];
  if(R.Kind<>SourceSearchKind)or(R.Generation<>Item.Change.Version.Generation)then Exit;
  // The actual native NEXT_LOCAL is global monotone and nonrecycled across
  // local occurrences. Preserve this dispatcher floor across route removal,
  // replacement and generation changes, before every permission denial.
  if Item.Change.Sequence<=FRawSearchHighwater then begin
    if Item.Change.Sequence>FRoutes[I].SearchAck.SeenSequence then FRoutes[I].SearchAck.Unknown;
    Exit
  end;
  FRawSearchHighwater:=Item.Change.Sequence;
  if(R.SearchAckTransport<>FTransportSerial)or(Item.Change.Callback='')or
    ((Item.Change.Kind=rslDraft)and(Item.Change.Callback<>R.DraftCallback))or
    ((Item.Change.Kind=rslClear)and(Item.Change.Callback<>R.ClearCallback))then begin FRoutes[I].SearchAck.Unknown;Exit end;
  Item.SearchObservation:=FRoutes[I].SearchAck.Observe(Item.Change.Sequence);
  if Item.SearchObservation=0 then Exit;
  if Active or FHasFinishDebt or FHasPending or FTransportRetired or
    not Live(FTransport)or not Live(FProvider)or not Assigned(FCapture)or not Assigned(FPost)then Exit;
  Item.Change.SourceToken:=R.SourceToken;Item.RouteSerial:=R.Serial;Item.TransportSerial:=FTransportSerial;
    if not ExactLocal or(Item.Change.Callback='')or((Item.Change.Kind=rslDraft)and(Item.Change.Callback<>R.DraftCallback))or
      ((Item.Change.Kind=rslClear)and(Item.Change.Callback<>R.ClearCallback))then Exit;
    FReceiving:=True;
    try
      if not FCapture(Item.NativeToken,Item.Witness)or(Item.NativeToken=0)or(Item.Witness.Incarnation=0)or not ExactLocal then Exit;
      // Coalesce only consecutive completed text drafts for the same exact
      // registered occurrence, revision, and native transport scope. Clear
      // remains its own ordered event. No native receipt and no raw model read.
      N:=Length(FLocalQueue);
      if(N>0)and(Item.Change.Kind=rslDraft)and(FLocalQueue[N-1].Change.Kind=rslDraft)and
        (FLocalQueue[N-1].RouteSerial=Item.RouteSerial)and(FLocalQueue[N-1].TransportSerial=Item.TransportSerial)and
        (FLocalQueue[N-1].Change.Occurrence=Item.Change.Occurrence)and(FLocalQueue[N-1].NativeToken=Item.NativeToken)and
        SameVersion(FLocalQueue[N-1].Change.Version,Item.Change.Version)then FLocalQueue[N-1]:=Item
      else begin
        if N>=MaxLocalQueue then begin
          ClearLocalPending;FRoutes[I].LocalSequence:=Item.Change.Sequence;Invalid('local search presentation queue exhausted')
        end;
        SetLength(FLocalQueue,N+1);FLocalQueue[N]:=Item
      end;
      FRoutes[I].LocalSequence:=Item.Change.Sequence; // nonreplay, independent of eventual delivery
      try FPost(Self)except ClearLocalPending;raise end
    finally FReceiving:=False end
end;
procedure TRuneRibbonSources.DrainSearchLocalItem(const Item:TScheduledLocal);
var R:TRegistration;P:TRuneRibbonSourceProvider;S:TRuneRibbonSnapshot;I:Integer;
  function ExactLocal:Boolean;
  begin
    I:=FindRoute(Item.Change.Id);
    Result:=(FHost<>nil)and(I>=0)and(P=FProvider)and Live(P)and Live(FTransport)and not FTransportRetired and
      (Item.TransportSerial=FTransportSerial)and(FRoutes[I].Kind=SourceSearchKind)and(FRoutes[I].Serial=Item.RouteSerial)and
      (FRoutes[I].SourceToken=Item.Change.SourceToken)and(FRoutes[I].Generation=Item.Change.Version.Generation)and Live(FRoutes[I].Source)and
      (((Item.Change.Kind=rslDraft)and(Item.Change.Callback=FRoutes[I].DraftCallback))or
       ((Item.Change.Kind=rslClear)and(Item.Change.Callback=FRoutes[I].ClearCallback)));
    if Result then R:=FRoutes[I]
  end;
begin
  P:=FProvider;if not ExactLocal or not Assigned(FBusinessBlocked)or FBusinessBlocked()or not ExactLocal then Exit;
  S:=ModelSnapshot;
  if not RuneRibbonSearchLocalMatches(Item.Change,S)or not ExactLocal or not Assigned(FCurrent)or
    not FCurrent(Item.NativeToken,Item.Witness)or not ExactLocal then Exit;
  // Actual source readback is current before delivery. No submission, native
  // claim, or subsequent borrowed owner call from the local callback.
  P.SearchLocal(R.Source,Item.Change);
  // Record only exact completed current callback. The application still
  // supplies its actual applied local sequence for a positive handoff.
  if ExactLocal then FRoutes[I].SearchAck.Complete(Item.SearchObservation,Item.Change.Sequence)
end;

function TRuneRibbonSources.DrainSearchItem(const Item:TScheduled):TRuneRibbonSourceDrain;
var P:TRuneRibbonSourceProvider;R:TRegistration;S:TRuneRibbonSnapshot;C:TRuneRibbonControl;D:TRuneRibbonModelDelta;
  Readback:TRuneRibbonSourceSearchReadback;OK:Boolean;Code,I:Integer;Outcome:TRuneRibbonSourceOutcome;
  function ExactLocal:Boolean;
  begin Result:=(FHost<>nil)and(P=FProvider)and Live(P)and(Item.TransportSerial=FTransportSerial)and
    Live(FTransport)and not FTransportRetired and RouteLive(Item,R) end;
begin
  P:=FProvider;OK:=False;Readback:=Default(TRuneRibbonSourceSearchReadback);
  if ExactLocal and Assigned(FBusinessBlocked)and not FBusinessBlocked()and ExactLocal then begin
    S:=ModelSnapshot;
    OK:=SameVersion(S.Version,Item.Search.Version)and S.TryControl(Item.Search.Id,C)and C.HasSearch and
      (C.SearchState.OnSubmit=Item.Search.Callback)and(C.SearchState.Value.Kind=Item.Search.Previous.Kind)and
      (C.SearchState.Value.Text=Item.Search.Previous.Text)and((Item.Search.Trigger<>rstShiftEnter)or C.SearchState.ShiftEnter)and
      ((Item.Search.Trigger<>rstGlyph)or C.SearchState.Composite)and ExactLocal and CaptureCurrent(Item)and ExactLocal;
    if OK then OK:=P.SearchEligible(R.Source,Item.Search);
    OK:=OK and ExactLocal and Assigned(FBusinessBlocked)and not FBusinessBlocked()and ExactLocal and CaptureCurrent(Item)and ExactLocal
  end;
  Code:=Claim(Item,SourceConsume,OK);if Code=RUNE_BUSY then Exit(rsdBusy);
  ClearPending;if Code=RUNE_STALE then Exit(rsdProcessed);CheckRune('consume Ribbon search receipt',Code);
  FFinishItem:=Item;FHasFinishDebt:=True;FFinishAttempts:=0;
  if OK and ExactLocal then begin
    Outcome:=P.DeliverSearch(R.Source,Item.Search,Readback);
    if Outcome=rsoIndeterminate then raise ERuneRibbonSourceOutcomeError.Create('Ribbon search outcome uncertain; never retry');
    if Outcome=rsoApplied then try
      if(FHost=nil)or(P<>FProvider)or not RouteLive(Item,R)or(Readback.Id<>Item.Search.Id)or
        (Readback.SourceToken<>Item.Search.SourceToken)then Invalid('retired search readback');
      Readback.Value.Validate;D:=Default(TRuneRibbonModelDelta);D.Fields:=[rmfControls];SetLength(D.Controls,1);
      D.Controls[0].Id:=Readback.Id;D.Controls[0].Delta.Fields:=[rrSearch];D.Controls[0].Delta.SearchDelta:=TRuneRibbonSearchDelta.SetValue(Readback.Value);
      Publish(D,Item.Search.Version);
      // Actual successful authoritative Submit publication only. Do not
      // settle any newer observation, retired scope or replaced route.
      if ExactLocal then begin I:=FindRoute(Item.Search.Id);if I>=0 then
        FRoutes[I].SearchAck.Commit(Item.SearchObservation) end
    except on E:Exception do raise ERuneRibbonSourceViewError.Create('Ribbon search applied, but authoritative view update failed; never retry: '+{$IFDEF FPC}UTF8Decode(E.Message){$ELSE}E.Message{$ENDIF}) end
  end;
  Result:=rsdProcessed
end;

function TRuneRibbonSources.DrainOne:TRuneRibbonSourceDrain;
var Item:TScheduled;R:TRegistration;P:TRuneRibbonSourceProvider;S:TRuneRibbonSnapshot;C:TRuneRibbonControl;
  Before:TRegistrations;Readback:TRuneRibbonSourceDateReadbacks;Delta:TRuneRibbonModelDelta;
  OK:Boolean;Code:Integer;Outcome:TRuneRibbonSourceOutcome;LocalItem:TScheduledLocal;I:Integer;
begin
  OwnerOnly;
  if FHasFinishDebt then begin
    if Active or not Assigned(FBlocked) or FBlocked() then Exit(rsdBusy);
    if FFinishAttempts>=2 then Exit(rsdIdle); // explicit unresolved debt blocks admission, not other controls
    FActive:=True;try FinishDebt finally FActive:=False end;
    Exit(rsdProcessed)
  end;
  if Length(FLocalQueue)>0 then begin
    if Active or not Assigned(FBlocked)or FBlocked()then Exit(rsdBusy);
    LocalItem:=FLocalQueue[0];for I:=0 to High(FLocalQueue)-1 do FLocalQueue[I]:=FLocalQueue[I+1];SetLength(FLocalQueue,Length(FLocalQueue)-1);
    FActive:=True;
    try
      try DrainSearchLocalItem(LocalItem)
      except ClearLocalPending;if FHasPending then try CancelPending except end;raise end
    finally FActive:=False end;
    if(Length(FLocalQueue)>0)or(FHasPending and FPosted)then Wake;
    Exit(rsdProcessed)
  end;
  if not FHasPending then Exit(rsdIdle);
  if Active or not Assigned(FBlocked) or FBlocked() or not FPosted then Exit(rsdBusy);
  Item:=FPending;FActive:=True;
  try
    try
      if FEditorMode then begin
        if DrainEditorItem(Item)=rsdBusy then Exit(rsdBusy)
      end else if Item.Kind=SourceSearchKind then begin
        if DrainSearchItem(Item)=rsdBusy then Exit(rsdBusy)
      end else begin
      P:=FProvider;OK:=False;
      if Live(P) and Live(FTransport) and not FTransportRetired and(Item.TransportSerial=FTransportSerial) and
        Assigned(FBusinessBlocked) and not FBusinessBlocked() and Assigned(FCurrent) and RouteLive(Item,R) then
      begin
        S:=ModelSnapshot;
        OK:=SameVersion(S.Version,Item.Offer.Version) and S.TryControl(Item.Offer.Id,C) and C.HasDate and
          C.DateState.SourceOwned and not C.DateState.ReadOnly and(C.Callbacks.OnChange=Item.Offer.Callback);
        if OK then OK:=(C.DateState.Value.Kind=Item.Offer.Change.Previous.Kind) and(C.DateState.Value.Text=Item.Offer.Change.Previous.Text);
        if OK then OK:=FCurrent(Item.NativeToken,Item.Witness);
        if OK then OK:=P.DateEligible(R.Source,Item.Offer);
        OK:=OK and(P=FProvider) and(Item.TransportSerial=FTransportSerial) and Live(FTransport) and not FTransportRetired and RouteLive(Item,R) and
          Assigned(FBusinessBlocked) and not FBusinessBlocked() and Assigned(FCurrent) and FCurrent(Item.NativeToken,Item.Witness)
      end;
      if OK then Before:=Copy(FRoutes);
      Code:=Claim(Item,SourceConsume,OK);
      if Code=RUNE_BUSY then Exit(rsdBusy); // exact slot stays pending; only callback unwind may rearm
      ClearPending;
      if Code=RUNE_STALE then Exit(rsdProcessed);
      CheckRune('consume Ribbon source receipt',Code);
      // Record exact owed cleanup BEFORE calling any business. It survives
      // source exceptions, replacement, detach, and failed native Finish.
      FFinishItem:=Item;FHasFinishDebt:=True;FFinishAttempts:=0;
      // No callback or pump between the worker's one-shot linearization and
      // final field-only exact source check. Finish remains owed even if retired.
      if OK and(P=FProvider) and(Item.TransportSerial=FTransportSerial) and not FTransportRetired and RouteLive(Item,R) then
      begin
        Outcome:=P.DeliverDate(R.Source,Item.Offer,Readback);
        if Outcome=rsoIndeterminate then raise ERuneRibbonSourceOutcomeError.Create('Ribbon date source outcome is uncertain; no retry');
        if Outcome=rsoApplied then
        begin
          try
            if (P<>FProvider) or not RouteLive(Item,R) then Invalid('source retired after execution');
            Delta:=BuildReadback(Item,Readback,Before);Publish(Delta,Item.Offer.Version)
          except
            on E:Exception do raise ERuneRibbonSourceViewError.Create('Ribbon date source applied, but authoritative view update failed: '+{$IFDEF FPC}UTF8Decode(E.Message){$ELSE}E.Message{$ENDIF})
          end
        end
      end
      end // existing exact Date branch
    except
      if FHasFinishDebt then try FinishDebt except end // retain debt, preserve original exception
      else if FHasPending then try CancelPending except end;
      raise
    end;
    FinishDebt;
    Result:=rsdProcessed
  finally FActive:=False end
end;
procedure TRuneRibbonSources.Retire(HostDestroyed:Boolean);
begin
  OwnerOnly;if Active or (FHasFinishDebt and not HostDestroyed) then raise ERuneBridgeBusyError.CreateStatus('retire Ribbon source dispatcher',RUNE_BUSY);
  // Called only after actual native terminal host/tree retirement. Controller
  // forbids replacing a live tree with an unresolved consumed receipt.
  FHost:=nil;ClearLocalPending;ClearPending;ClearFinishDebt
end;
end.
