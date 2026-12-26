// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOwnerWindowController;
// First actual native provider scope RAD Delphi Windows FullChild. Pure
// RuneOwnerWindowModel is portable; no fake FPC/LCL provider activation.
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$B-}
uses System.Classes,System.SysUtils,RuneBridge,RuneErrors,RuneHostController,RuneControllerQueue,
  RuneOwnerWindowModel,RuneOwnerWindowScope,RuneTableModel,RuneTableCellPresentation;
type
  /// <summary>Owner-thread source provider for detached bounded read-only window pages; the controller owns native claims and publication.</summary>
  TRuneOwnerWindowProvider=class abstract(TComponent)
  private FActive:Boolean;FOwnerThread:NativeUInt;
  public
    /// <summary>Capture the creating thread before constructing the component.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Reject foreign-thread or active-provider disposal before component destruction.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Pure permission for the exact current source/order/content/layout and requested range.</summary>
    /// <remarks>Use stable source state; no cursor movement, query, business action, mutation or message pump.</remarks>
    function Accept(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState):Boolean;virtual;abstract;
    /// <summary>Return detached bounded typed rows for the exact accepted request.</summary>
    /// <remarks>In this plain read-only profile Presentation is none. A provider cannot publish or finish the native receipt itself.</remarks>
    function ReadPage(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState;
      out Data:TRuneTableSnapshot;out Presentation:TRuneTableCellPresentation):Boolean;virtual;abstract;
  end;
  /// <summary>Outcome of one deferred window turn, including busy, declined, published, retired or unresolved cleanup.</summary>
  TRuneOwnerWindowDrain=(rwIdle,rwBusy,rwDeclined,rwPublished,rwRetired,rwCleanupOwed);
  /// <summary>Exact registered owner-window controller for the supported Delphi Windows FullChild profile; not a portable native activation.</summary>
  TRuneOwnerWindowController=class sealed(TRuneOwnerWindowScope)
  private
    FDoc:TRuneHostController;FProvider:TRuneOwnerWindowProvider;FNode:string;FGeneration:UInt64;
    FPage:TRuneWindowVersion;FDelivery:IRuneQueuedDelivery;FPermissionEpoch,FPendingPermission:UInt64;
    FPending,FDebt:TRuneWindowReceipt;FHasPending,FHasDebt,FBusy,FRetired,FAllowed,FInstalled,FOwnerEstablished,FLastPublicationAccepted:Boolean;
    procedure OwnerOnly;
    function Live:Boolean;
    procedure Capture(Sender:TObject;const Event:TRuneHostEvent);
    procedure Post(Sender:TObject);
    procedure Drain;
    function FinishExact:Boolean;
    procedure RetireLocal;
    function Reattest(Provider:TRuneOwnerWindowProvider;const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState;Permission:UInt64):Boolean;
    function DoClaim(const R:TRuneWindowReceipt):Integer;
    function DoBegin(const R:TRuneWindowReceipt):Boolean;
    procedure DoEnd(const R:TRuneWindowReceipt);
    function DoPublish(const R:TRuneWindowReceipt;const Data:TRuneTableSnapshot;const Art:TRuneTableCellPresentation):Integer;
    function DoFinish(const R:TRuneWindowReceipt):Integer;
    function DoDecline(const R:TRuneWindowReceipt):Integer;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Stage the initial typed read-only page on a fresh unattached document and register its provider.</summary>
    /// <remarks>InitialPage uses Clear selection; Anchor supplies the exact source active cell separately.
    /// This helper performs the existing finite-table, cell-mode and external-window staging steps.
    /// On any failure discard this unattached document; never attach a partially staged model.
    /// Provider remains disarmed until explicit SetAllowed(True). Caller owns the returned controller.</remarks>
    class function StageNew(Doc:TRuneHostController;const Node:string;Provider:TRuneOwnerWindowProvider;
      const InitialPage:TRuneTableSnapshot;const Order:TRuneWindowOrder;const Range:TRuneWindowRange;
      const Anchor:TRuneWindowAnchor):TRuneOwnerWindowController;static;
    /// <summary>Register the provider on an existing exact unattached staged document; remains disarmed until explicit permission.</summary>
    constructor Create(Doc:TRuneHostController;const Node:string;Provider:TRuneOwnerWindowProvider);reintroduce;
    /// <summary>Reject destruction while the controller turn or exact finish debt is outstanding.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Cancel the owned deferred delivery, remove the exact window registration and release weak notifications.</summary>
    destructor Destroy;override;
    /// <summary>Explicit provider permission. False irrevocably revokes captured old permission.</summary>
    /// <remarks>Re-enabling permits only fresh work; it cannot revive a prior offer.</remarks>
    procedure SetAllowed(Value:Boolean);
    /// <summary>Retire the exact staged window before any source mutation. Never reuse a retired controller.</summary>
    procedure RetireBeforeSourceMutation;
    /// <summary>Process at most one copied offer outside native callbacks on the GUI owner thread.</summary>
    /// <remarks>The binding normally schedules this automatically. Does not manufacture a receipt.</remarks>
    function DrainOne:TRuneOwnerWindowDrain;
    /// <summary>Settle only the exact owed cleanup, without repeating a detached source read.</summary>
    function RetryCleanup:Boolean;
    /// <summary>Whether the controller is processing a deferred or cleanup turn.</summary>
    property Active:Boolean read FBusy;
    /// <summary>Whether this exact controller has retired and cannot accept another source read.</summary>
    property Retired:Boolean read FRetired;
    /// <summary>Whether a native finish for the exact consumed window receipt is still owed.</summary>
    property HasFinishDebt:Boolean read FHasDebt;
    /// <summary>Whether the current controller recorded acceptance of the last window publication; not an input receipt.</summary>
    property LastPublicationAccepted:Boolean read FLastPublicationAccepted;
{$IFDEF RUNE_OWNER_WINDOW_FIXTURE}
    // Local pure permission/disarm test only. No claim, source read, raw
    // publication, native input or authority can be minted by this helper.
    /// <summary>Fixture-only pure reattestation of current permission and read state; never claims, reads a page or publishes.</summary>
    function FixturePureReattestation(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState):Boolean;
{$ENDIF}
  end;
implementation
uses RuneTableCellModel;
constructor TRuneOwnerWindowProvider.Create(AOwner:TComponent);
begin FOwnerThread:=TThread.CurrentThread.ThreadID;inherited Create(AOwner)end;
procedure TRuneOwnerWindowProvider.BeforeDestruction;
begin
  if TThread.CurrentThread.ThreadID<>FOwnerThread then raise ERuneBridgeThreadError.CreateStatus('window provider disposal',RUNE_WRONG_THREAD);
  if FActive then raise ERuneBridgeBusyError.CreateStatus('window source provider disposal',RUNE_BUSY);inherited
end;
procedure TRuneOwnerWindowController.OwnerOnly;
begin if TThread.CurrentThread.ThreadID<>MainThreadID then raise ERuneBridgeThreadError.CreateStatus('owner window provider',RUNE_WRONG_THREAD)end;
function TRuneOwnerWindowController.Live:Boolean;
begin Result:=not FRetired and(FDoc<>nil)and(FProvider<>nil)and not(csDestroying in FDoc.ComponentState)and not(csDestroying in FProvider.ComponentState)and(FGeneration=FDoc.Generation)end;
function TRuneOwnerWindowController.Reattest(Provider:TRuneOwnerWindowProvider;const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState;Permission:UInt64):Boolean;
var Allowed:Boolean;
begin
  Result:=False;if not Live or not FAllowed or(Provider<>FProvider)or(Permission=0)or(Permission<>FPermissionEpoch)then Exit;
  BeginPureProvider;try Allowed:=Provider.Accept(Receipt,Current)finally EndPureProvider end;
  Result:=Allowed and Live and FAllowed and(Provider=FProvider)and(Permission=FPermissionEpoch)
end;
{$IFDEF RUNE_OWNER_WINDOW_FIXTURE}
function TRuneOwnerWindowController.FixturePureReattestation(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState):Boolean;
begin OwnerOnly;Result:=Reattest(FProvider,Receipt,Current,FPermissionEpoch)end;
{$ENDIF}
constructor TRuneOwnerWindowController.Create(Doc:TRuneHostController;const Node:string;Provider:TRuneOwnerWindowProvider);
var S:TRuneWindowState;
begin inherited Create(nil);OwnerOnly;FOwnerEstablished:=True;
  if(Doc=nil)or(Provider=nil)or(Node='')or(Provider.FOwnerThread<>MainThreadID)or Doc.Attached or(csDestroying in Doc.ComponentState)or(csDestroying in Provider.ComponentState)then raise ERuneProtocolError.Create('Exact staged owner window required');
  FDoc:=Doc;FProvider:=Provider;FNode:=Node;FGeneration:=Doc.Generation;FPermissionEpoch:=1;S:=Doc.ReadOwnerWindow(Node,FGeneration);FPage:=S.Page;
  FDelivery:=CreateRuneQueuedDelivery(Drain);Doc.FreeNotification(Self);Provider.FreeNotification(Self);
  Doc.RegisterOwnerWindowTransport(Self,Node,Capture,Post);FInstalled:=True
end;
procedure TRuneOwnerWindowController.BeforeDestruction;
begin if FOwnerEstablished then OwnerOnly;if FBusy or FHasDebt then raise ERuneBridgeBusyError.CreateStatus('dispose owner window provider',RUNE_BUSY);inherited end;
destructor TRuneOwnerWindowController.Destroy;
begin if FDelivery<>nil then FDelivery.Cancel;FDelivery:=nil;
  if FInstalled and(FDoc<>nil)then begin
    if FHasPending then try DoDecline(FPending)except end;
    FDoc.UnregisterOwnerWindowTransport(Self)
  end;
  if FProvider<>nil then FProvider.RemoveFreeNotification(Self);if FDoc<>nil then FDoc.RemoveFreeNotification(Self);
  FProvider:=nil;FDoc:=nil;inherited
end;
procedure TRuneOwnerWindowController.Notification(AComponent:TComponent;Operation:TOperation);
begin inherited;if Operation<>opRemove then Exit;
  if AComponent=FDoc then begin FDoc:=nil;RetireLocal end;
  if AComponent=FProvider then begin FProvider:=nil;RetireLocal;Post(Self)end
end;
procedure TRuneOwnerWindowController.RetireLocal;
begin FRetired:=True;FAllowed:=False end;
procedure TRuneOwnerWindowController.SetAllowed(Value:Boolean);
begin OwnerOnly;if FRetired and Value then raise ERuneProtocolError.Create('Retired owner window cannot rearm');
 if FAllowed<>Value then begin
   if FPermissionEpoch=High(UInt64)then begin RetireLocal;Post(Self);raise ERuneProtocolError.Create('Owner window permission exhausted')end;
   Inc(FPermissionEpoch);FAllowed:=Value
 end;
 // A queued token captured in the prior permission incarnation can only be
 // declined; true again never renews that old exact source authority.
 if FHasPending then Post(Self)
end;
procedure TRuneOwnerWindowController.RetireBeforeSourceMutation;
begin OwnerOnly;RetireLocal;if FDoc=nil then Exit;
  // Exact old page is permanently invalidated; source owner must return to
  // native view or independently stage a fresh document. Never a hidden fetch.
  FDoc.RetireOwnerWindow(FNode,FGeneration,FPage);Post(Self)
end;
procedure TRuneOwnerWindowController.Capture(Sender:TObject;const Event:TRuneHostEvent);
var R:TRuneWindowReceipt;
begin OwnerOnly;if(Sender<>FDoc)or(FDoc=nil)or(Event.ControlId<>FNode)or not FDoc.IsCurrentOwnerWindowEvent(Event)or(FGeneration<>FDoc.Generation)then Exit;
  R:=ReadRuneWindowReceipt(Event.Payload);if FHasPending and(R.Serial<=FPending.Serial)then Exit;
  FPending:=R;FPendingPermission:=FPermissionEpoch;FHasPending:=True;Post(Self)
end;
procedure TRuneOwnerWindowController.Post(Sender:TObject);
var Wake:TNotifyEvent;
begin OwnerOnly;if not FHasPending or(FDelivery=nil)then Exit;
  Wake:=FDelivery.SignalHandler;Wake(Self)
end;
procedure TRuneOwnerWindowController.Drain;
begin if FDoc=nil then Exit;if RuneHostCallbackActive then begin FDoc.DeferOwnerWindowWake(Self);Exit end;
  // A busy source turn is awakened only by the common actual unwind hook.
  // No repeating timer or source query, no steady-frame retry.
  DrainOne
end;
function TRuneOwnerWindowController.DoClaim(const R:TRuneWindowReceipt):Integer;
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkClaim,R);try Result:=FDoc.ClaimOwnerWindow(Self,R,P)finally DiscardRawCall(P)end end;
function TRuneOwnerWindowController.DoBegin(const R:TRuneWindowReceipt):Boolean;
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkBegin,R);try Result:=FDoc.BeginOwnerWindowReadTurn(Self,R,P)finally DiscardRawCall(P)end end;
procedure TRuneOwnerWindowController.DoEnd(const R:TRuneWindowReceipt);
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkEnd,R);try FDoc.EndOwnerWindowReadTurn(Self,R,P)finally DiscardRawCall(P)end end;
function TRuneOwnerWindowController.DoPublish(const R:TRuneWindowReceipt;const Data:TRuneTableSnapshot;const Art:TRuneTableCellPresentation):Integer;
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkPublish,R);try Result:=FDoc.PublishOwnerWindow(Self,R,P,Data,Art)finally DiscardRawCall(P)end end;
function TRuneOwnerWindowController.DoFinish(const R:TRuneWindowReceipt):Integer;
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkFinish,R);try Result:=FDoc.FinishOwnerWindow(Self,R,P)finally DiscardRawCall(P)end end;
function TRuneOwnerWindowController.DoDecline(const R:TRuneWindowReceipt):Integer;
var P:TRuneWindowRawPermit;
begin P:=ReserveRawCall(rwrkDecline,R);try Result:=FDoc.DeclineOwnerWindow(Self,R,P)finally DiscardRawCall(P)end end;
function TRuneOwnerWindowController.FinishExact:Boolean;
var Code:Integer;
begin Result:=not FHasDebt;if Result then Exit;if FDoc=nil then Exit;
  // An uncertain cleanup cannot mask the source exception or make this
  // borrowed provider execute again. Exact outstanding debt remains.
  try
    Code:=DoFinish(FDebt);if RuneWindowExactFinishSettled(Code)then begin FHasDebt:=False;FDebt:=Default(TRuneWindowReceipt);Result:=True end
  except RetireLocal;Result:=False end
end;
function TRuneOwnerWindowController.RetryCleanup:Boolean;
begin OwnerOnly;if FBusy or RuneHostCallbackActive then Exit(False);FBusy:=True;try Result:=FinishExact finally FBusy:=False end end;
function SameColumns(const A,B:TRuneTableColumns):Boolean;
var I:Integer;
begin Result:=False;if Length(A)<>Length(B)then Exit;for I:=0 to High(A)do if not A[I].Key.Matches(B[I].Key)or(A[I].Caption<>B[I].Caption)or(A[I].Width<>B[I].Width)or(A[I].Editable<>B[I].Editable)then Exit;Result:=True end;
class function TRuneOwnerWindowController.StageNew(Doc:TRuneHostController;const Node:string;
  Provider:TRuneOwnerWindowProvider;const InitialPage:TRuneTableSnapshot;const Order:TRuneWindowOrder;
  const Range:TRuneWindowRange;const Anchor:TRuneWindowAnchor):TRuneOwnerWindowController;
var G,Rev,Generation:UInt64;V:TRuneWindowVersion;State:TRuneTableCellState;
  Caps:TRuneTableCellCapabilities;Active:TRuneTableActiveCell;I:Integer;InitialJson:string;
begin
  if TThread.CurrentThread.ThreadID<>MainThreadID then
    raise ERuneBridgeThreadError.CreateStatus('stage owner window',RUNE_WRONG_THREAD);
  if(Doc=nil)or(Provider=nil)or(Node='')or(Provider.FOwnerThread<>MainThreadID)or Provider.FActive or
    (csDestroying in Doc.ComponentState)or(csDestroying in Provider.ComponentState)or
    Doc.Attached or Doc.HasOwnerCellMode or Doc.OwnerWindowNewBusinessBlocked then
    raise ERuneProtocolError.Create('Fresh unattached owner-window document required');
  Generation:=Doc.Generation;
  if(Generation=0)or(Order.Stamp.SourceEpoch=0)or(Order.Stamp.OrderEpoch=0)or
    (Order.Stamp.ContentRevision=0)or(Order.Stamp.ExtentEpoch=0)or
    (InitialPage.Selection.Kind<>rtsClear)or not SameColumns(InitialPage.Columns,Order.Columns)or
    (InitialPage.Sort.Present<>Order.Sort.Present)or
    (InitialPage.Sort.Present and(not InitialPage.Sort.Key.Matches(Order.Sort.Key)or
      (InitialPage.Sort.Descending<>Order.Sort.Descending)))or
    (Order.Capacity=0)or(Order.Capacity>4096)or(Range.Count>Order.Capacity)or
    (Range.Count<>Cardinal(Length(InitialPage.Rows)))or(Range.Start>Order.Total)or
    (UInt64(Range.Count)>Order.Total-Range.Start)then
    raise ERuneProtocolError.Create('Initial owner-window page does not match authored order');
  Active:=TRuneTableActiveCell.None;
  if Anchor.Present then begin
    if not Anchor.Cell.Valid or(Anchor.OrderEpoch<>Order.Stamp.OrderEpoch)or
      (Anchor.Index>=Order.Total)or(InitialPage.ColumnIndex(Anchor.Cell.ColumnKey)<0)then
      raise ERuneProtocolError.Create('Invalid source window anchor');
    if(Anchor.Index>=Range.Start)and(Anchor.Index-Range.Start<Range.Count)then begin
      I:=Integer(Anchor.Index-Range.Start);
      if not InitialPage.Rows[I].Key.Matches(Anchor.Cell.RowKey)then
        raise ERuneProtocolError.Create('Visible anchor does not identify its actual source row');
      Active:=TRuneTableActiveCell.Select(Anchor.Cell)
    end
  end;
  // Encode/validate the complete typed initial page before the first native
  // mutation. The subsequent exact order/extent admission stays worker-owned.
  InitialJson:=RuneTableInstallJson(InitialPage);
  Doc.PatchTableJson(Node,InitialJson,G,Rev);
  V.Version.Generation:=G;V.Version.Revision:=Rev;Caps:=Default(TRuneTableCellCapabilities);
  Doc.PatchTableCellJson(Node,RuneTableCellEnableJson(V.Version,Order.Stamp.SourceEpoch,Caps,Active),G,Rev);
  State:=ReadRuneTableCellState(Doc.ReadTableCellJson(Node));V.Version:=State.Stamp.Version;V.DataEpoch:=State.Stamp.DataEpoch;
  if not V.Version.Valid or(V.DataEpoch=0)or(V.Version.Generation<>G)or(V.Version.Revision<>Rev)or
    (State.Stamp.SourceEpoch<>Order.Stamp.SourceEpoch)or(Doc.Generation<>Generation)then
    raise ERuneProtocolError.Create('Exact staged owner-cell readback unavailable');
  Doc.InstallOwnerWindow(Node,Generation,V,Order,Range,Anchor);
  Result:=TRuneOwnerWindowController.Create(Doc,Node,Provider)
end;
function SameAnchor(const A,B:TRuneWindowAnchor):Boolean;
begin Result:=(A.Present=B.Present)and(not A.Present or((A.Index=B.Index)and(A.OrderEpoch=B.OrderEpoch)and A.Cell.Matches(B.Cell)))end;
function SameRows(const A,B:TRuneTableRows):Boolean;
var I,J:Integer;
begin Result:=False;if Length(A)<>Length(B)then Exit;for I:=0 to High(A)do begin if not A[I].Key.Matches(B[I].Key)or(Length(A[I].Cells)<>Length(B[I].Cells))then Exit;for J:=0 to High(A[I].Cells)do if A[I].Cells[J]<>B[I].Cells[J]then Exit end;Result:=True end;
function TRuneOwnerWindowController.DrainOne:TRuneOwnerWindowDrain;
var R:TRuneWindowReceipt;Doc:TRuneHostController;P:TRuneOwnerWindowProvider;C,AfterState:TRuneWindowState;Data:TRuneTableSnapshot;Art:TRuneTableCellPresentation;
  Code:Integer;Permission:UInt64;Turn,Claimed,Published,Eligible,ReadOK:Boolean;
begin OwnerOnly;Result:=rwIdle;if FHasDebt then Exit(rwCleanupOwed);if not FHasPending then Exit;
  Doc:=FDoc;if(Doc=nil)or(FGeneration<>Doc.Generation)then begin FHasPending:=False;RetireLocal;Exit(rwRetired)end;
  if FBusy or Doc.OwnerWindowNewBusinessBlocked then Exit(rwBusy);
  R:=FPending;Permission:=FPendingPermission;FPendingPermission:=0;FLastPublicationAccepted:=False;FPending:=Default(TRuneWindowReceipt);FHasPending:=False;FBusy:=True;Turn:=False;Published:=False;P:=FProvider;
  try
    try
    if not Live or not FAllowed or(Permission<>FPermissionEpoch)then begin Code:=DoDecline(R);if(Code<>RUNE_OK)and(Code<>RUNE_STALE)then CheckRune('decline owner window',Code);Exit(rwDeclined)end;
    Code:=DoClaim(R);if Code=RUNE_BUSY then begin if not FHasPending then begin FPending:=R;FPendingPermission:=Permission;FHasPending:=True end;Exit(rwBusy)end;
    if Code=RUNE_STALE then Exit(rwDeclined);CheckRune('claim owner window',Code);Claimed:=True;FHasDebt:=True;FDebt:=R;
    try
      Turn:=DoBegin(R);if not Turn then Exit(rwDeclined);
      if not Live or not FAllowed or(Permission<>FPermissionEpoch)or(P<>FProvider)or P.FActive then Exit(rwDeclined);
      P.FActive:=True;
      try
        C:=Doc.ReadOwnerWindow(FNode,FGeneration);Eligible:=C.Page.Matches(R.Page)and C.Order.Matches(R.Order)and FPage.Matches(R.Page);
        if Eligible then Eligible:=Reattest(P,R,C,Permission);
        if not Eligible or not Live or not FAllowed or(Permission<>FPermissionEpoch)or(P<>FProvider)then Exit(rwDeclined);
        BeginPureProvider;try ReadOK:=P.ReadPage(R,C,Data,Art)finally EndPureProvider end;
        if not ReadOK then Exit(rwDeclined);
        // Detached typed values only. Reattest the exact original source
        // and weak receiver without a second fetch or source query.
        Eligible:=Reattest(P,R,C,Permission);
        // Pure permission can nevertheless reentrantly disarm/retire the
        // view. Recheck exact weak owner and local authority AFTER return.
        if not Eligible or not Live or not FAllowed or(Permission<>FPermissionEpoch)or(P<>FProvider)or Art.Present or not SameColumns(Data.Columns,C.Cells.Data.Columns)then Exit(rwDeclined);
        Code:=DoPublish(R,Data,Art);if Code<>RUNE_OK then begin RetireLocal;Exit(rwRetired)end;
        Published:=True;FLastPublicationAccepted:=True;FHasDebt:=False;FDebt:=Default(TRuneWindowReceipt);
        FPage:=R.Page;Inc(FPage.Version.Revision);Inc(FPage.DataEpoch);
        AfterState:=Doc.ReadOwnerWindow(FNode,FGeneration);
        if not FPage.Matches(AfterState.Page)or not SameRows(Data.Rows,AfterState.Cells.Data.Rows)or not SameColumns(Data.Columns,AfterState.Cells.Data.Columns)or AfterState.Cells.Presentation.Present or
          (C.Total<>AfterState.Total)or(C.Capacity<>AfterState.Capacity)or(C.Profile<>AfterState.Profile)or(C.LayoutEpoch<>AfterState.LayoutEpoch)or not SameAnchor(C.Anchor,AfterState.Anchor)then begin RetireLocal;Exit(rwRetired)end;
        if not AfterState.Order.Matches(R.Order)or not AfterState.Range.Matches(R.Range)or(AfterState.Page.Version.Generation<>R.Page.Version.Generation)or
          (R.Page.Version.Revision=High(UInt64))or(AfterState.Page.Version.Revision<>R.Page.Version.Revision+1)or(R.Page.DataEpoch=High(UInt64))or(AfterState.Page.DataEpoch<>R.Page.DataEpoch+1) then begin RetireLocal;Exit(rwRetired)end;
        Result:=rwPublished
      finally P.FActive:=False end
    finally
      if Claimed and not Published and FHasDebt then if not FinishExact then begin RetireLocal;Result:=rwCleanupOwed end
    end
    except RetireLocal;raise end
  finally FBusy:=False;if Turn then DoEnd(R)end
end;
end.
