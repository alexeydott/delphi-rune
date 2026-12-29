// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableHeaderController;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}Classes,SysUtils,SyncObjs,{$ELSE}System.Classes,System.SysUtils,System.SyncObjs,{$ENDIF}
  RuneTableModel,RuneTableHeaderModel;

type
  /// <summary>Explicit native versus separately authorized programmatic ingress, never interchangeable.</summary>
  TRuneHeaderOrigin=(rhoNoOrigin,rhoPresentedNative,rhoExplicitProgrammatic);
  /// <summary>Adapter-owned witness, not itself proof of a native event.</summary>
  TRuneHeaderIngress=record
    Origin:TRuneHeaderOrigin;
    Attachment,Scope,Generation,Serial:UInt64; // controller nonce, then actual native scope and monotonically increasing per-origin serial
    /// <summary>True for a supported origin and nonzero attachment, native scope, generation and serial.</summary>
    function Valid:Boolean;
  end;
  /// <summary>Owner source truth, independent of the view publication outcome.</summary>
  TRuneHeaderEffect=(rheIndeterminate,rheRejected,rheUnchanged,rheCommitted);
  /// <summary>Result of actual source-state synchronization or exact old-view retirement.</summary>
  TRuneHeaderViewResult=(rhvCurrent,rhvPublished,rhvRetired,rhvCleanupPending);
  /// <summary>Independent source effect and view-publication outcomes.</summary>
  TRuneHeaderResult=record
    Effect:TRuneHeaderEffect;
    View:TRuneHeaderViewResult;
  end;
  /// <summary>Owner records actual source truth immediately, before readback or transport.</summary>
  TRuneHeaderReply=record
  private FEffect:TRuneHeaderEffect;
    procedure Mark(Value:TRuneHeaderEffect);
  public
    /// <summary>Record a definite source rejection before any source effect; no retry of the receipt.</summary>
    procedure MarkRejected;
    /// <summary>Record that no source effect was necessary and exact owner state is unchanged.</summary>
    procedure MarkUnchanged;
    /// <summary>Record a known actual source effect immediately, before readback or transport.</summary>
    procedure MarkSourceCommitted;
    /// <summary>Current owner-reported source truth for this operation.</summary>
    property Effect:TRuneHeaderEffect read FEffect;
  end;
  /// <summary>Implement actual detached owner state/operations. No permissive defaults.</summary>
  /// <remarks>Do not pump messages, destroy/rebind actors or invoke a second SDK command
  /// during these calls. Current/AcceptIngress/CanApply/Read... must be read-only.
  /// SettleAndDisarm protects every affected body before the one Apply call.
  /// Publish must accept actual fresh owner state, not infer success or fake Drawn.
  /// Retire is exact old-scope cleanup only, idempotent; settle any provisional
  /// publication belonging to that same old transaction, never an independent newer scope.
  /// Do not replay source effects.</remarks>
  TRuneHeaderProvider=class(TComponent)
  private
    FThread:NativeUInt;
    FBound,FInCall:Boolean;
    procedure CheckThread;
    procedure EnterCall;
    procedure LeaveCall;
  public
    /// <summary>Create the source provider on its owning UI thread.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Veto disposal while a controller owns the provider or a source call is active.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Read-only exact check of the actual live source stamp.</summary>
    function Current(const Expected:TRuneHeaderStamp):Boolean;virtual;abstract;
    /// <summary>Return the actual complete detached current authoritative source state.</summary>
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;reintroduce;virtual;abstract;
    /// <summary>Return a bounded actual typed option page and global committed checked keys; no source mutation.</summary>
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;
      const Search:string;Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;virtual;abstract;
    /// <summary>Verify actual local live owner witness at capture and again at dispatch.
    /// Explicit programmatic origin is a separate intentionally authorized workflow.</summary>
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;virtual;abstract;
    /// <summary>Certify a previously published exact external owner refresh.
    /// Default denies. No action, publication or source write is performed here.</summary>
    function AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
      const State:TRuneHeaderSnapshot):Boolean;virtual;
    /// <summary>Read-only permission check against the current actual owner state and typed action.</summary>
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Settle and independently disarm every affected old view before the single source action.</summary>
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Execute the exact admitted source action once and immediately report its actual source truth.</summary>
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;
      var Reply:TRuneHeaderReply);virtual;abstract;
    /// <summary>Publish the actual freshly read committed owner state to the affected views.</summary>
    function Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;virtual;abstract;
    /// <summary>Idempotently settle the exact old view without replaying source effects or touching a newer independent view.</summary>
    function Retire(const Previous:TRuneHeaderStamp):Boolean;virtual;abstract;
  end;
  /// <summary>Opaque exact single-use controller/attachment/stamp command receipt.</summary>
  TRuneHeaderReceipt=record
  private FController,FSerial:UInt64;FStamp:TRuneHeaderStamp;
  end;
  /// <summary>Finite owner-header controller. A forward declaration of the owning controller.</summary>
  TRuneTableHeaderController=class;
  // Ownerless observer: no same-nonnil-owner FreeNotification suppression.
  /// <summary>Internal ownerless weak-notification receiver; not a separate application actor.</summary>
  TRuneHeaderWatch=class(TComponent)
  private FController:TRuneTableHeaderController;
  protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  end;
  /// <summary>Finite source-owned header controller, explicit one use and cleanup debt.</summary>
  TRuneTableHeaderController=class(TComponent)
  private
    FThread:NativeUInt;
    FIdentity,FAttachment,FSerial:UInt64;
    FProvider:TRuneHeaderProvider;
    FWatch:TRuneHeaderWatch;
    FState:TRuneHeaderSnapshot;
    FOptions:TRuneHeaderOptionPage;
    FPending:TRuneHeaderReceipt;
    FAction:TRuneHeaderAction;
    FWitness:TRuneHeaderIngress;
    FLastSerial:array[TRuneHeaderOrigin] of UInt64;
    FBusy,FActive,FDebt:Boolean;
    FRetireStamp:TRuneHeaderStamp;
    procedure CheckThread;
    procedure CheckIdle;
    function SourceLive:Boolean;
    function AdmissionReady:Boolean;
    function CurrentLive(const Stamp:TRuneHeaderStamp):Boolean;
    function AcceptLive(const W:TRuneHeaderIngress;const A:TRuneHeaderAction;Dispatching:Boolean):Boolean;
    function CanLive(const A:TRuneHeaderAction):Boolean;
    function ProviderNow:TRuneHeaderProvider;
    procedure BeginProvider;
    procedure EndProvider;
    procedure LostProvider(AComponent:TComponent);
    procedure ClearPending;
    procedure DisarmLocal(const Old:TRuneHeaderStamp);
    function CaptureInternal(const Action:TRuneHeaderAction;const Witness:TRuneHeaderIngress;
      ExpectedOrigin:TRuneHeaderOrigin;out Receipt:TRuneHeaderReceipt):Boolean;
    function RetireInside(const Old:TRuneHeaderStamp):TRuneHeaderViewResult;
  public
    /// <summary>Create a header controller confined to the creating UI thread.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Release only after the exact provider and source cleanup have settled.</summary>
    destructor Destroy;override;
    /// <summary>Reject destruction while provider, active call or cleanup debt remains.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Attach one live provider and capture its validated authoritative detached settings.</summary>
    procedure Attach(Provider:TRuneHeaderProvider);
    /// <summary>Disarm/settle old scope; only successful cleanup releases provider.</summary>
    function Close:Boolean;
    /// <summary>Read detached committed state; never authorizes an action.</summary>
    function Snapshot:TRuneHeaderSnapshot;
    /// <summary>Adopt an already owner-authorized, positively published external refresh.
    /// Does not call Apply, Publish or Retire, and never creates an input receipt.
    /// The exact old attachment and local stamp must still be idle and the live
    /// provider must independently certify the complete actual new state.</summary>
    function AdoptExternalRefresh(ExpectedAttachment:UInt64;const Previous:TRuneHeaderStamp;
      const State:TRuneHeaderSnapshot):Boolean;
    /// <summary>Read a bounded typed choice page for the current owner state.
    /// The exact page token binds later choice deltas; a partial page is not
    /// the entire committed criterion. No provider mutation is authorized.</summary>
    function LoadChoices(const Column:TRuneTableKey;const Search:string;Offset:UInt64;
      Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
    /// <summary>Read-only equality against this controller's exact retained
    /// choice page and attachment. Does not call the provider, certify the
    /// live native owner, mint a token or authorize a choice action. A later
    /// LoadChoices/Dispatch or retirement may invalidate the retained page
    /// even at the same source stamp.</summary>
    function RetainedChoicePageCurrent(ExpectedAttachment:UInt64;const Page:TRuneHeaderOptionPage):Boolean;
    /// <summary>Capture from actual current native adapter ingress; no business code.</summary>
    function Capture(const Action:TRuneHeaderAction;const Witness:TRuneHeaderIngress;
      out Receipt:TRuneHeaderReceipt):Boolean;
    /// <summary>Separate explicit programmatic workflow, never a physical proof.</summary>
    function CaptureProgrammatic(const Action:TRuneHeaderAction;const Witness:TRuneHeaderIngress;
      out Receipt:TRuneHeaderReceipt):Boolean;
    /// <summary>Spend an already owner-certified current native gesture for
    /// local layout only. Shares the native serial high-water with Capture,
    /// but creates no business receipt and never calls the provider. The
    /// caller must establish the real owner/native scope independently; this
    /// reservation is neither input eligibility nor layout permission.</summary>
    function ReserveNativeViewIngress(const Witness:TRuneHeaderIngress):Boolean;
    /// <summary>Spend an independently owner-certified explicit programmatic
    /// local-layout witness. Shares CaptureProgrammatic's serial high-water;
    /// requires exact current actual source stamp. No business receipt, provider
    /// Apply, native gesture, focus or input eligibility is created.</summary>
    function ReserveProgrammaticViewIngress(const Witness:TRuneHeaderIngress;
      const Expected:TRuneHeaderStamp):Boolean;
    /// <summary>Allocate an opaque nonrecycled local target scope from the
    /// existing controller identity sequence. This is identity only, never
    /// owner authority, a receipt, or input permission.</summary>
    function NewProgrammaticViewScope:UInt64;
    /// <summary>Consume and cancel the exact still-pending unexecuted receipt, without a source effect.</summary>
    function Cancel(const Receipt:TRuneHeaderReceipt):Boolean;
    /// <summary>Consume exact pending action once before owner operation on later owner turn.</summary>
    function Dispatch(const Receipt:TRuneHeaderReceipt):TRuneHeaderResult;reintroduce;
    /// <summary>Local input closed and exact old cleanup, not source replay.</summary>
    function Retire:Boolean;
    /// <summary>Retry only the exact unresolved old-scope cleanup, never the source action.</summary>
    function RetryCleanup:Boolean;
    /// <summary>True only for the currently active live source admission state.</summary>
    function Active:Boolean;
    /// <summary>Exact nonrecycled attachment identity for the current owner provider.</summary>
    function Attachment:UInt64;
    /// <summary>True if the controller owns an unconsumed pending business receipt.</summary>
    function Pending:Boolean;
    /// <summary>True if retirement of the exact old view still requires explicit cleanup.</summary>
    function CleanupPending:Boolean;
  end;

implementation
{$IF DEFINED(MSWINDOWS)}uses {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};{$ENDIF}
var IdentityLock:{$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF};LastIdentity:UInt64;
function ThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;
procedure Bad(const Why:string);begin raise ERuneHeaderError.Create('Owner header: '+Why) end;
function NextIdentity:UInt64;
begin IdentityLock.Acquire;try
  if LastIdentity=High(UInt64) then Bad('controller identity exhausted');
  Inc(LastIdentity);Result:=LastIdentity
finally IdentityLock.Release end end;
function TRuneHeaderIngress.Valid:Boolean;
begin Result:=(Ord(Origin)>=Ord(rhoPresentedNative)) and (Ord(Origin)<=Ord(rhoExplicitProgrammatic)) and (Attachment<>0) and (Scope<>0) and (Generation<>0) and (Serial<>0) end;
procedure TRuneHeaderReply.Mark(Value:TRuneHeaderEffect);
begin
  if FEffect<>rheIndeterminate then Bad('source effect already recorded');
  FEffect:=Value
end;
procedure TRuneHeaderReply.MarkRejected;begin Mark(rheRejected) end;
procedure TRuneHeaderReply.MarkUnchanged;begin Mark(rheUnchanged) end;
procedure TRuneHeaderReply.MarkSourceCommitted;begin Mark(rheCommitted) end;
constructor TRuneHeaderProvider.Create(AOwner:TComponent);
begin FThread:=ThreadNow;inherited Create(AOwner) end;
procedure TRuneHeaderProvider.CheckThread;
begin if FThread<>ThreadNow then Bad('provider requires creating thread') end;
procedure TRuneHeaderProvider.EnterCall;
begin CheckThread;if not FBound or FInCall then Bad('provider busy or unattached');FInCall:=True end;
procedure TRuneHeaderProvider.LeaveCall;
begin CheckThread;FInCall:=False end;
function TRuneHeaderProvider.AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
  const State:TRuneHeaderSnapshot):Boolean;
begin Result:=False end;
procedure TRuneHeaderProvider.BeforeDestruction;
begin CheckThread;if FBound or FInCall then Bad('close bound header controller first');inherited end;
procedure TRuneHeaderWatch.Notification(AComponent:TComponent;Operation:TOperation);
begin
  if (Operation=opRemove) and (FController<>nil) then FController.LostProvider(AComponent);
  inherited
end;
constructor TRuneTableHeaderController.Create(AOwner:TComponent);
begin
  FThread:=ThreadNow;inherited Create(AOwner);FIdentity:=NextIdentity;
  FWatch:=TRuneHeaderWatch.Create(nil);FWatch.FController:=Self
end;
procedure TRuneTableHeaderController.CheckThread;
begin if FThread<>ThreadNow then Bad('controller requires creating thread') end;
procedure TRuneTableHeaderController.CheckIdle;
begin CheckThread;if FBusy then Bad('controller busy') end;
function TRuneTableHeaderController.SourceLive:Boolean;
begin Result:=(FThread=ThreadNow) and (FProvider<>nil) and FProvider.FBound and (FProvider.FThread=FThread) and
  not (csDestroying in ComponentState) and not (csDestroying in FProvider.ComponentState) end;
function TRuneTableHeaderController.AdmissionReady:Boolean;
begin Result:=FActive and SourceLive end;
function TRuneTableHeaderController.CurrentLive(const Stamp:TRuneHeaderStamp):Boolean;
begin Result:=SourceLive and ProviderNow.Current(Stamp) and SourceLive end;
function TRuneTableHeaderController.AcceptLive(const W:TRuneHeaderIngress;const A:TRuneHeaderAction;Dispatching:Boolean):Boolean;
begin Result:=SourceLive and ProviderNow.AcceptIngress(W,A.Clone,FState.Clone,Dispatching) and SourceLive end;
function TRuneTableHeaderController.CanLive(const A:TRuneHeaderAction):Boolean;
begin Result:=SourceLive and ProviderNow.CanApply(A.Clone,FState.Clone) and SourceLive end;
function TRuneTableHeaderController.ProviderNow:TRuneHeaderProvider;
begin
  if FProvider=nil then Bad('provider lost; exact cleanup remains owed');Result:=FProvider
end;
procedure TRuneTableHeaderController.BeginProvider;
begin
  CheckIdle;if FProvider=nil then Bad('no bound provider');
  FProvider.EnterCall;FBusy:=True
end;
procedure TRuneTableHeaderController.EndProvider;
begin
  // Provider refuses destruction while bound and during call.
  if FProvider<>nil then FProvider.LeaveCall;FBusy:=False
end;
procedure TRuneTableHeaderController.ClearPending;
begin FPending:=Default(TRuneHeaderReceipt);FAction:=Default(TRuneHeaderAction);FWitness:=Default(TRuneHeaderIngress) end;
procedure TRuneTableHeaderController.DisarmLocal(const Old:TRuneHeaderStamp);
begin FActive:=False;FDebt:=True;FRetireStamp:=Old;ClearPending;FOptions:=Default(TRuneHeaderOptionPage) end;
procedure TRuneTableHeaderController.LostProvider(AComponent:TComponent);
begin
  CheckThread;if AComponent<>FProvider then Exit;
  // The normal provider contract vetoes destruction while bound. This is a
  // defensive weak notification fence, never a source-operation fallback.
  FProvider:=nil;DisarmLocal(FState.Stamp)
end;
procedure TRuneTableHeaderController.BeforeDestruction;
begin CheckIdle;if (FProvider<>nil) or FDebt then Bad('close header controller and settle debt before destruction');inherited end;
destructor TRuneTableHeaderController.Destroy;
begin
  if FWatch<>nil then begin FWatch.FController:=nil;FWatch.Free;FWatch:=nil end;
  inherited
end;
procedure TRuneTableHeaderController.Attach(Provider:TRuneHeaderProvider);
var S:TRuneHeaderSnapshot;
begin
  CheckIdle;
  if (Provider=nil) or (FProvider<>nil) or FDebt or (csDestroying in ComponentState) or (csDestroying in Provider.ComponentState) then Bad('invalid provider attachment');
  Provider.CheckThread;if Provider.FBound then Bad('provider already bound');
  FAttachment:=NextIdentity;
  Provider.FreeNotification(FWatch);Provider.FBound:=True;FProvider:=Provider;
  try
    BeginProvider;
    try
      if not SourceLive or not ProviderNow.ReadState(S) or not SourceLive then Bad('owner state unavailable');
      S.Validate;if not CurrentLive(S.Stamp) then Bad('owner state stale');
      FState:=S.Clone;FActive:=True;FDebt:=False;FillChar(FLastSerial,SizeOf(FLastSerial),0)
    finally EndProvider end
  except
    if FProvider=Provider then begin
      FProvider:=nil;FAttachment:=0;Provider.FBound:=False;Provider.RemoveFreeNotification(FWatch)
    end;
    FState:=Default(TRuneHeaderSnapshot);FActive:=False;raise
  end
end;
function TRuneTableHeaderController.Close:Boolean;
var P:TRuneHeaderProvider;
begin
  CheckIdle;
  if FProvider=nil then Exit(not FDebt);
  if FActive then begin if not Retire then Exit(False) end
  else if FDebt then begin if not RetryCleanup then Exit(False) end;
  P:=FProvider;P.RemoveFreeNotification(FWatch);P.FBound:=False;FProvider:=nil;FAttachment:=0;
  FState:=Default(TRuneHeaderSnapshot);FOptions:=Default(TRuneHeaderOptionPage);ClearPending;
  FillChar(FLastSerial,SizeOf(FLastSerial),0);Result:=True
end;
function TRuneTableHeaderController.Snapshot:TRuneHeaderSnapshot;
begin CheckIdle;if not AdmissionReady then Bad('no current header snapshot');Result:=FState.Clone end;
function TRuneTableHeaderController.LoadChoices(const Column:TRuneTableKey;const Search:string;
  Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
var P:TRuneHeaderOptionPage;K:Integer;
begin
  CheckIdle;Page:=Default(TRuneHeaderOptionPage);Result:=False;
  if not AdmissionReady then begin if FActive then DisarmLocal(FState.Stamp);Exit end;
  if (FPending.FSerial<>0) or (Limit=0) or (Limit>RuneHeaderMaxChoices) or
    (Length(Search)>RuneHeaderMaxText) then Exit;
  FOptions:=Default(TRuneHeaderOptionPage);
  K:=FState.ColumnIndex(Column);
  if (K<0) or not (rhcReadChoices in FState.Columns[K].Capabilities) then Exit;
  BeginProvider;
  try
    try
    if not CurrentLive(FState.Stamp) then begin DisarmLocal(FState.Stamp);Exit end;
    if not SourceLive or not ProviderNow.ReadChoices(FState.Stamp,Column,Search,Offset,Limit,P) or not SourceLive then begin
      if not CurrentLive(FState.Stamp) then DisarmLocal(FState.Stamp);Exit
    end;
    P.ValidateFor(FState);
    if P.PageToken<>0 then Bad('provider supplied option token');
    if not P.Column.Matches(Column) or (P.SearchText<>Search) or (P.Offset<>Offset) or
      (Length(P.Choices)>Integer(Limit)) then Exit;
    if not AdmissionReady or not CurrentLive(FState.Stamp) then begin DisarmLocal(FState.Stamp);Exit end;
    P.PageToken:=NextIdentity;
    FOptions:=P.Clone;Page:=FOptions.Clone;Result:=True
  except
    DisarmLocal(FState.Stamp);raise
    end
  finally EndProvider end
end;
function TRuneTableHeaderController.RetainedChoicePageCurrent(ExpectedAttachment:UInt64;const Page:TRuneHeaderOptionPage):Boolean;
var I:Integer;
begin
  CheckThread;Result:=False;
  if FBusy or FDebt or not AdmissionReady or (FPending.FSerial<>0) or
    (ExpectedAttachment=0) or (ExpectedAttachment<>FAttachment) or (Page.PageToken=0) or
    (Page.PageToken<>FOptions.PageToken) or not Page.Stamp.Matches(FState.Stamp) or
    not Page.Stamp.Matches(FOptions.Stamp) or not Page.Column.Valid or
    not Page.Column.Matches(FOptions.Column) or (Page.SearchText<>FOptions.SearchText) or
    (Page.Offset<>FOptions.Offset) or (Page.Total<>FOptions.Total) or (Page.Complete<>FOptions.Complete) or
    (Length(Page.Choices)<>Length(FOptions.Choices)) or (Length(Page.CommittedKeys)<>Length(FOptions.CommittedKeys)) then Exit;
  // Compare the detached arrays against the bounded retained controller copy.
  // No provider read, option replacement, serial consumption or action.
  for I:=0 to High(Page.Choices) do
    if not Page.Choices[I].Key.Matches(FOptions.Choices[I].Key) or
      not Page.Choices[I].Value.Matches(FOptions.Choices[I].Value) or
      (Page.Choices[I].Caption<>FOptions.Choices[I].Caption) or
      (Page.Choices[I].Enabled<>FOptions.Choices[I].Enabled) or
      (Page.Choices[I].Checked<>FOptions.Choices[I].Checked) then Exit;
  for I:=0 to High(Page.CommittedKeys) do
    if not Page.CommittedKeys[I].Matches(FOptions.CommittedKeys[I]) then Exit;
  Result:=True
end;
function TRuneTableHeaderController.CaptureInternal(const Action:TRuneHeaderAction;
  const Witness:TRuneHeaderIngress;ExpectedOrigin:TRuneHeaderOrigin;out Receipt:TRuneHeaderReceipt):Boolean;
var A:TRuneHeaderAction;
begin
  CheckIdle;Receipt:=Default(TRuneHeaderReceipt);Result:=False;
  if not AdmissionReady then begin if FActive then DisarmLocal(FState.Stamp);Exit end;
  if (FPending.FSerial<>0) or not Witness.Valid or (Witness.Origin<>ExpectedOrigin) or
    (Witness.Attachment<>FAttachment) then Exit;
  // Scope/serial reuse or rewind is not a new event. Adapter verifies actual current scope.
  if Witness.Serial<=FLastSerial[Witness.Origin] then Exit;
  Action.ValidateFor(FState,FOptions);A:=Action.Clone;
  BeginProvider;
  try
    try
    if not CurrentLive(FState.Stamp) then begin DisarmLocal(FState.Stamp);Exit end;
    if not AcceptLive(Witness,A,False) then begin
      if not CurrentLive(FState.Stamp) then DisarmLocal(FState.Stamp);Exit
    end;
    // A genuine witnessed proposal is spent even on source veto; never retry old user input.
    FLastSerial[Witness.Origin]:=Witness.Serial;
    if not CanLive(A) then begin
      if not CurrentLive(FState.Stamp) then DisarmLocal(FState.Stamp);Exit
    end;
    if not AdmissionReady or not CurrentLive(FState.Stamp) then begin DisarmLocal(FState.Stamp);Exit end;
    if FSerial=High(UInt64) then Bad('receipt serial exhausted');
    Inc(FSerial);Receipt.FController:=FIdentity;Receipt.FSerial:=FSerial;Receipt.FStamp:=FState.Stamp;
    FPending:=Receipt;FAction:=A;FWitness:=Witness;Result:=True
    except DisarmLocal(FState.Stamp);raise end
  finally EndProvider end
end;
function TRuneTableHeaderController.Capture(const Action:TRuneHeaderAction;const Witness:TRuneHeaderIngress;
  out Receipt:TRuneHeaderReceipt):Boolean;
begin Result:=CaptureInternal(Action,Witness,rhoPresentedNative,Receipt) end;
function TRuneTableHeaderController.CaptureProgrammatic(const Action:TRuneHeaderAction;const Witness:TRuneHeaderIngress;
  out Receipt:TRuneHeaderReceipt):Boolean;
begin Result:=CaptureInternal(Action,Witness,rhoExplicitProgrammatic,Receipt) end;
function TRuneTableHeaderController.ReserveNativeViewIngress(const Witness:TRuneHeaderIngress):Boolean;
begin
  CheckIdle;Result:=AdmissionReady and not FDebt and (FPending.FSerial=0) and
    Witness.Valid and (Witness.Origin=rhoPresentedNative) and
    (Witness.Attachment=FAttachment) and (Witness.Serial>FLastSerial[rhoPresentedNative]);
  if Result then FLastSerial[rhoPresentedNative]:=Witness.Serial
end;
function TRuneTableHeaderController.NewProgrammaticViewScope:UInt64;
begin
  CheckIdle;
  if not AdmissionReady or FDebt or (FPending.FSerial<>0) then Bad('no clean current programmatic view scope');
  Result:=NextIdentity
end;
function TRuneTableHeaderController.ReserveProgrammaticViewIngress(const Witness:TRuneHeaderIngress;
  const Expected:TRuneHeaderStamp):Boolean;
begin
  CheckIdle;Result:=False;
  if not AdmissionReady or FDebt or (FPending.FSerial<>0) or not Expected.Valid or
    not FState.Stamp.Matches(Expected) or not Witness.Valid or
    (Witness.Origin<>rhoExplicitProgrammatic) or (Witness.Attachment<>FAttachment) or
    (Witness.Serial<=FLastSerial[rhoExplicitProgrammatic]) then Exit;
  // Spend before a read-only source reattestation. A rejected or thrown
  // witnessed proposal is not available to a later programmatic action.
  FLastSerial[rhoExplicitProgrammatic]:=Witness.Serial;
  BeginProvider;
  try
    try
      if not CurrentLive(Expected) then begin DisarmLocal(Expected);Exit end;
      Result:=AdmissionReady and not FDebt and FState.Stamp.Matches(Expected)
    except DisarmLocal(Expected);raise end
  finally EndProvider end
end;
function TRuneTableHeaderController.Cancel(const Receipt:TRuneHeaderReceipt):Boolean;
begin
  CheckIdle;Result:=(FPending.FSerial<>0) and (Receipt.FController=FIdentity) and
    (Receipt.FSerial=FPending.FSerial) and Receipt.FStamp.Matches(FPending.FStamp);
  if Result then ClearPending
end;
function TRuneTableHeaderController.RetireInside(const Old:TRuneHeaderStamp):TRuneHeaderViewResult;
begin
  DisarmLocal(Old);
  try
    if ProviderNow.Retire(Old) then begin FDebt:=False;Result:=rhvRetired;Exit end
  except
    // Owner cleanup still owed. Never repeat Apply.
  end;
  Result:=rhvCleanupPending
end;
function StateNotOlder(const Old,Fresh:TRuneHeaderStamp):Boolean;
begin
  Result:=Fresh.Valid and (Fresh.Source>=Old.Source);
  if Result and (Fresh.Source=Old.Source) then Result:=(Fresh.Columns>=Old.Columns) and
    (Fresh.Filters>=Old.Filters) and (Fresh.Order>=Old.Order) and (Fresh.Choices>=Old.Choices)
end;
function TRuneTableHeaderController.AdoptExternalRefresh(ExpectedAttachment:UInt64;
 const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
var Fresh,Observed:TRuneHeaderSnapshot;
begin
 CheckIdle;Result:=False;
 if not AdmissionReady or FDebt or (FPending.FSerial<>0) or
   (ExpectedAttachment=0) or (ExpectedAttachment<>FAttachment) or
   not Previous.Valid or not Previous.Matches(FState.Stamp) then Exit;
 Fresh:=State.Clone;Fresh.Validate;
 if not StateNotOlder(Previous,Fresh.Stamp) or
   (Fresh.Stamp.Matches(Previous) and not FState.SameState(Fresh)) then Exit;
 BeginProvider;
 try
   if not SourceLive or not CurrentLive(Fresh.Stamp) or
     not ProviderNow.ReadState(Observed) or not SourceLive then Exit;
   Observed.Validate;
   if not Fresh.SameState(Observed) or not CurrentLive(Fresh.Stamp) then Exit;
   if not ProviderNow.AcceptExternalRefresh(Previous,Fresh.Clone) or not SourceLive or
     not CurrentLive(Fresh.Stamp) or not ProviderNow.ReadState(Observed) or not SourceLive then Exit;
   Observed.Validate;
   if not Fresh.SameState(Observed) or not CurrentLive(Fresh.Stamp) then Exit;
   // Only detached actual owner state changes here; retain all ingress serials.
   FState:=Fresh;FOptions:=Default(TRuneHeaderOptionPage);Result:=True
 finally EndProvider end
end;
function TRuneTableHeaderController.Dispatch(const Receipt:TRuneHeaderReceipt):TRuneHeaderResult;
var A:TRuneHeaderAction;W:TRuneHeaderIngress;Old:TRuneHeaderStamp;S:TRuneHeaderSnapshot;
  Reply:TRuneHeaderReply;Settling:Boolean;
begin
  CheckIdle;Result.Effect:=rheRejected;Result.View:=rhvCurrent;
  if not FActive or (FPending.FSerial=0) or (Receipt.FController<>FIdentity) or
    (Receipt.FSerial<>FPending.FSerial) or not Receipt.FStamp.Matches(FPending.FStamp) then Exit;
  A:=FAction.Clone;W:=FWitness;Old:=FPending.FStamp;ClearPending; // consume before source callback
  if not AdmissionReady or (W.Attachment<>FAttachment) then begin
    DisarmLocal(Old);Result.View:=rhvCleanupPending;Exit
  end;
  Reply:=Default(TRuneHeaderReply);Settling:=False;
  BeginProvider;
  try
    try
      if not AdmissionReady or not FState.Stamp.Matches(Old) or not CurrentLive(Old) then begin Result.View:=RetireInside(Old);Exit end;
      A.ValidateFor(FState,FOptions);
      if not AcceptLive(W,A,True) or not CanLive(A) then begin
        if not CurrentLive(Old) then Result.View:=RetireInside(Old);Exit
      end;
      if not AdmissionReady or not CurrentLive(Old) then begin Result.View:=RetireInside(Old);Exit end;
      Settling:=True;FActive:=False; // no capture/read while all affected body lanes settle
      if not SourceLive or not ProviderNow.SettleAndDisarm(A.Clone,FState.Clone) or not SourceLive then begin
        Result.View:=RetireInside(Old);Exit end;
      if not CurrentLive(Old) or not AcceptLive(W,A,True) or not CanLive(A) or not CurrentLive(Old) or not SourceLive then begin
        Result.View:=RetireInside(Old);Exit end;
      Result.Effect:=rheIndeterminate;
      ProviderNow.Apply(A.Clone,FState.Clone,Reply); // exactly once
      Result.Effect:=Reply.Effect;
      if not SourceLive then begin Result.View:=RetireInside(Old);Exit end;
      if Result.Effect=rheIndeterminate then begin Result.View:=RetireInside(Old);Exit end;
      if not SourceLive or not ProviderNow.ReadState(S) or not SourceLive then begin Result.View:=RetireInside(Old);Exit end;
      S.Validate;
      if not StateNotOlder(Old,S.Stamp) or not CurrentLive(S.Stamp) or
        ((Result.Effect=rheCommitted) and S.Stamp.Matches(Old)) or
        ((Result.Effect in [rheRejected,rheUnchanged]) and not FState.SameState(S)) then begin Result.View:=RetireInside(Old);Exit end;
      // Detach before owner publication: callback cannot mutate our retained arrays.
      S:=S.Clone;
      if not SourceLive or not ProviderNow.Publish(Old,S.Clone) or not SourceLive then begin Result.View:=RetireInside(Old);Exit end;
      if not CurrentLive(S.Stamp) or not SourceLive then begin Result.View:=RetireInside(Old);Exit end;
      FState:=S;FOptions:=Default(TRuneHeaderOptionPage);FActive:=True;FDebt:=False;
      Result.View:=rhvPublished
    except
      if Settling then begin
        // A real local committed mark survives an exception after the effect.
        // If Apply did not start the result remains Rejected.
        if Result.Effect<>rheRejected then Result.Effect:=Reply.Effect;
        Result.View:=RetireInside(Old)
      end else begin
        Result.Effect:=rheRejected;Result.View:=RetireInside(Old)
      end
    end
  finally EndProvider end
end;
function TRuneTableHeaderController.Retire:Boolean;
begin
  CheckIdle;if FDebt then Exit(RetryCleanup);if not FActive then Exit(True);
  BeginProvider;try Result:=RetireInside(FState.Stamp)=rhvRetired finally EndProvider end
end;
function TRuneTableHeaderController.RetryCleanup:Boolean;
begin
  CheckIdle;if not FDebt then Exit(True);if FProvider=nil then Exit(False);
  BeginProvider;try Result:=RetireInside(FRetireStamp)=rhvRetired finally EndProvider end
end;
function TRuneTableHeaderController.Active:Boolean;
begin CheckThread;Result:=AdmissionReady and not FBusy end;
function TRuneTableHeaderController.Attachment:UInt64;
begin CheckThread;Result:=FAttachment end;
function TRuneTableHeaderController.Pending:Boolean;
begin CheckThread;Result:=FPending.FSerial<>0 end;
function TRuneTableHeaderController.CleanupPending:Boolean;
begin CheckThread;Result:=FDebt end;
initialization
  IdentityLock:={$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF}.Create;
finalization
  IdentityLock.Free;
end.
