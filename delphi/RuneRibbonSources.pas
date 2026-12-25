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
  /// <summary>Application-owned live source provider. No callbacks from drawing or native source-offer collection.</summary>
  /// <remarks>Eligibility is pure, no message pump or business. DeliverDate runs once outside native callbacks after
  /// consuming an exact receipt. It may invoke the original source setter and return authoritative typed readback.</remarks>
  TRuneRibbonSourceProvider = class abstract(TComponent)
  public
    /// <summary>Verify the exact source component/token, current business permission and current source value.</summary>
    function DateEligible(Source: TComponent; const Offer: TRuneRibbonSourceDateOffer): Boolean; virtual; abstract;
    /// <summary>Execute the original source action once and return only post-action authoritative values.</summary>
    function DeliverDate(Source:TComponent;const Offer:TRuneRibbonSourceDateOffer;out Readback:TRuneRibbonSourceDateReadbacks):TRuneRibbonSourceOutcome;virtual;abstract;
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
  TRuneEditorSourceCapture = function(out Witness:TRuneOwnerEditorNativeWitness):Boolean of object;
  TRuneEditorSourceCurrent = function(const Witness:TRuneOwnerEditorNativeWitness):Boolean of object;
  /// <summary>Controller-owned bounded dispatcher for one exact Ribbon mount and provider.</summary>
  /// <remarks>Native worker owns receipt, actual input, expiry, terminal mailbox and authorization.
  /// This SDK wrapper adds weak owner checks and a deferred transport; no second actor or raw fallback.</remarks>
  TRuneRibbonSources = class(TComponent)
  private type
    TRegistration=record
      Id,Callback:string;
      Generation,SourceToken,Serial,Occurrence:UInt64;
      Source:TComponent;
    end;
    TRegistrations=array of TRegistration;
    TScheduled=record
      Offer:TRuneRibbonSourceDateOffer;
      Editor:TRuneOwnerEditorOffer;
      Kind:Cardinal; // distinct Date / ordinary Editor, no fake Date offer
      EditorWitness:TRuneOwnerEditorNativeWitness;
      Receiver,Serial,RouteSerial,NativeToken,TransportSerial:UInt64;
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
    FRouteSerial,FTransportSerial,FRegisteredGeneration:UInt64;
    FRoutes:TRegistrations;
    FPending,FFinishItem:TScheduled;
    FHasPending,FPosted,FReceiving,FActive,FHasFinishDebt,FTransportRetired:Boolean;
    FFinishAttempts:Integer;
    procedure OwnerOnly;
    function FindRoute(const Id:string):Integer;
    function RouteLive(const Item:TScheduled;out R:TRegistration):Boolean;
    function ItemId(const Item:TScheduled):string;
    function CaptureCurrent(const Item:TScheduled):Boolean;
    function DrainEditorItem(const Item:TScheduled):TRuneRibbonSourceDrain;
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
    procedure RegisterEditorAt(DocumentEpoch:UInt64;Source:TComponent;SourceToken:UInt64);
    procedure AttachEditorTransport(Receiver:TComponent;Post:TNotifyEvent;Capture:TRuneEditorSourceCapture;Current:TRuneEditorSourceCurrent);
    property EditorProvider:TRuneOwnerEditorProvider read FEditorProvider;
    /// <summary>Reject destruction during native capture or owner delivery.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Unregister weak references and exact idle receipt; never destroy the host.</summary>
    destructor Destroy;override;
    /// <summary>Register one current source-owned DateField at its actual native generation and source incarnation.</summary>
    procedure RegisterDateAt(Generation:UInt64;const Id:string;Source:TComponent;SourceToken:UInt64);
    /// <summary>Retire an exact date registration; pending business against it cannot execute.</summary>
    procedure UnregisterDate(const Id:string);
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
    /// <summary>Exact Ribbon mount ID.</summary>
    property Mount:string read FMount;
    /// <summary>Weak source provider; nil when destroyed.</summary>
    property Provider:TRuneRibbonSourceProvider read FProvider;
    /// <summary>Native capture or owner delivery in progress.</summary>
    property Active:Boolean read GetActive;
    /// <summary>Exact consumed receipt still owes native Finish; no new source business may be admitted.</summary>
    property HasFinishDebt:Boolean read FHasFinishDebt;
  end;
implementation
uses
{$IF DEFINED(MSWINDOWS)} {$IFDEF FPC} Windows, {$ELSE} Winapi.Windows, {$ENDIF}{$ENDIF}
  RuneBindingJson,RuneWireUtf8;

const MaxRegistrations=4096;
  SourceReserve=1;SourcePosted=2;SourceConsume=3;SourceCancel=4;SourceFinish=5;SourceDateKind=1;SourceEditorKind=5;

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
  if AComponent=FTransport then begin FTransportRetired:=True;FTransport:=nil;FPost:=nil;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil end;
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
  Old:=FRoutes;FRoutes:=nil;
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
    if (FRoutes[I].Generation=Generation) and(FRoutes[I].Source=Source) and(FRoutes[I].SourceToken=SourceToken) and(FRoutes[I].Callback=C.Callbacks.OnChange) then Exit;
    Old:=FRoutes[I].Source
  end else begin
    if Length(FRoutes)>=MaxRegistrations then Invalid('registration budget');
    I:=Length(FRoutes)
  end;
  Advance(FRouteSerial);
  if not OtherWatch(Source) then Source.FreeNotification(Self);
  if I=Length(FRoutes) then
    try SetLength(FRoutes,I+1) except Unwatch(Source);raise end;
  FRoutes[I].Id:=Id;FRoutes[I].Callback:=C.Callbacks.OnChange;FRoutes[I].Generation:=Generation;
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
  FRoutes[0].Id:=FMount;FRoutes[0].Generation:=S.Group.Generation;FRoutes[0].Occurrence:=S.Group.Fields[0].Occurrence;
  FRoutes[0].Source:=Source;FRoutes[0].SourceToken:=SourceToken;FRoutes[0].Serial:=FRouteSerial;
  FRegisteredGeneration:=S.Group.Generation;FEditorEpoch:=DocumentEpoch
end;
procedure TRuneRibbonSources.UnregisterDate(const Id:string);
var I,J:Integer;Old:TComponent;
begin
  OwnerOnly;if FEditorMode then Invalid('Date unregister on editor dispatcher');if FReceiving or not Assigned(FBlocked) or FBlocked() then raise ERuneBridgeBusyError.CreateStatus('unregister Ribbon date source',RUNE_BUSY);
  I:=FindRoute(Id);if I<0 then Exit;Old:=FRoutes[I].Source;
  for J:=I to High(FRoutes)-1 do FRoutes[J]:=FRoutes[J+1];
  SetLength(FRoutes,Length(FRoutes)-1);Unwatch(Old)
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
  FTransportRetired:=True;FTransport:=nil;FPost:=nil;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil;Unwatch(Receiver);CancelPending;
  // An already executing command's cleanup is separate from transport.
  // One remaining exact retry is permitted; retain debt on failure for
  // explicit owner drain or terminal host destruction.
  if FHasFinishDebt and(FFinishAttempts<2) then begin FActive:=True;try FinishDebt finally FActive:=False end end
end;
procedure TRuneRibbonSources.RetireTransportAuthority(Receiver:TComponent);
begin
  OwnerOnly;if (Receiver=nil) or(Receiver<>FTransport) then Exit;
  FTransportRetired:=True;FCapture:=nil;FCurrent:=nil;FCaptureEditor:=nil;FCurrentEditor:=nil
  // Do not cancel here: presenter may be in component destruction or a
  // native stack. Keep the post-only transport for exact deferred cleanup.
end;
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
function TRuneRibbonSources.Decode(const Payload:string;out Item:TScheduled):Boolean;
var D:TRuneBindingJson;R,V,Receipt:TRuneJsonValue;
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
    V:=R.Field('kind');if (V=nil) or(V.Kind<>jkString) or(V.Text<>'dateField') then Exit;
    Item.Offer.Change:=ReadRuneRibbonDateProposal(Payload);
    Item.Offer.Id:=Str('id',False);Item.Offer.Callback:=Str('callback',True);Item.Offer.Tag:=Str('tag',True);
    Item.Offer.Version.Generation:=RuneBindingUInt(Need('generation'));Item.Offer.Version.Revision:=RuneBindingUInt(Need('revision'));
    Receipt:=Need('source_receipt');Item.Receiver:=RuneBindingUInt(Receipt.Field('receiver'));Item.Serial:=RuneBindingUInt(Receipt.Field('serial'));
    Result:=True
  finally D.Free end
end;
function TRuneRibbonSources.ItemId(const Item:TScheduled):string;
begin if Item.Kind=SourceEditorKind then Result:=Item.Editor.Id else Result:=Item.Offer.Id end;

function TRuneRibbonSources.CaptureCurrent(const Item:TScheduled):Boolean;
begin
  if Item.Kind=SourceEditorKind then Result:=Assigned(FCurrentEditor)and FCurrentEditor(Item.EditorWitness)
  else Result:=Assigned(FCurrent)and FCurrent(Item.NativeToken,Item.Witness)
end;

function TRuneRibbonSources.RouteLive(const Item:TScheduled;out R:TRegistration):Boolean;
var I:Integer;
begin
  R:=Default(TRegistration);I:=FindRoute(ItemId(Item));
  if I<0 then Exit(False);R:=FRoutes[I];
  if Item.Kind=SourceEditorKind then Exit(FEditorMode and Live(FEditorProvider)and Live(R.Source)and
    (R.Serial=Item.RouteSerial)and(R.SourceToken=Item.Editor.SourceToken)and
    (R.Generation=Item.Editor.Generation)and(R.Occurrence=Item.Editor.Occurrence));
  if FEditorMode or not Live(FProvider)then Exit(False);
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
  else Item.Offer.SourceToken:=FRoutes[I].SourceToken;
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
  if FHasPending and FPosted and not FReceiving and Live(FTransport) and Assigned(FPost) then
    try FPost(Self) except try CancelPending except end;raise end
end;
procedure TRuneRibbonSources.DeclinePending;
begin
  OwnerOnly;if Active then raise ERuneBridgeBusyError.CreateStatus('decline Ribbon source receipt',RUNE_BUSY);
  CancelPending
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
    if (K<0) or not Live(FRoutes[K].Source) or(FRoutes[K].Generation<>Item.Offer.Version.Generation) or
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

function TRuneRibbonSources.DrainOne:TRuneRibbonSourceDrain;
var Item:TScheduled;R:TRegistration;P:TRuneRibbonSourceProvider;S:TRuneRibbonSnapshot;C:TRuneRibbonControl;
  Before:TRegistrations;Readback:TRuneRibbonSourceDateReadbacks;Delta:TRuneRibbonModelDelta;
  OK:Boolean;Code:Integer;Outcome:TRuneRibbonSourceOutcome;
begin
  OwnerOnly;
  if FHasFinishDebt then begin
    if Active or not Assigned(FBlocked) or FBlocked() then Exit(rsdBusy);
    if FFinishAttempts>=2 then Exit(rsdIdle); // explicit unresolved debt blocks admission, not other controls
    FActive:=True;try FinishDebt finally FActive:=False end;
    Exit(rsdProcessed)
  end;
  if not FHasPending then Exit(rsdIdle);
  if Active or not Assigned(FBlocked) or FBlocked() or not FPosted then Exit(rsdBusy);
  Item:=FPending;FActive:=True;
  try
    try
      if FEditorMode then begin
        if DrainEditorItem(Item)=rsdBusy then Exit(rsdBusy)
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
  FHost:=nil;ClearPending;ClearFinishDebt
end;
end.
