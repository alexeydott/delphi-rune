// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHeaderCompanionExample;
{$APPTYPE GUI}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
  System.SysUtils,System.Classes,System.Math,System.StrUtils,System.Types,Winapi.Windows,Vcl.Forms,Vcl.Controls,Vcl.StdCtrls,Vcl.ExtCtrls,
  RuneBridge,RuneHostController,RuneEmbeddedVcl,RuneControllerVcl,RuneTableModel,RuneTableController,
  RuneTableHeaderModel,RuneTableHeaderController,RuneTableHeaderCompanion,RuneHeaderModelFixtureTests;


type
  THeaderForm=class;
  TNeutralNativeDrawn=record
    Valid:Boolean;
    DocGeneration,ControllerAttachment,SlotAttachment,SessionId,Drawn:UInt64;
    // Header exposes its actual controller attachment. Body does not expose
    // TRuneTableController.FAttachment; use our independently owned fixture
    // attach lifetime, never the header ticket as evidence for the body.
    BodyOwnerEpoch:UInt64;
    BodyTable:TRuneTableController;
    BodyDoc:TRuneHostController;
    BodyBinding:TRuneVclBinding;
    BodySlot:TRuneVclHost;
    SessionGeneration,DPI:Cardinal;
    Child,Root:HWND;
    Viewport:TRect;
  end;
  TNeutralOwner=class(TRuneHeaderProvider)
  private
    FForm:THeaderForm;
    FState:TRuneHeaderSnapshot;
    FChecked:array[0..3] of TRuneHeaderKeys;
    FSerial:UInt64;
    FIngress:TRuneHeaderIngress;
    FAction:TRuneHeaderAction;
    FNativeSession:UInt64;FNativeGeneration:Cardinal;
    FArmedDrawn,FIngressDrawn,FPaneOldHeader,FPaneOldBody:TNeutralNativeDrawn;
    FPaneIngress:TRuneHeaderIngress;
    FPaneCaptures,FPaneConfirms,FChoiceReads:Integer;
    FArms,FWitnessAttempts,FWitnessAccepted,FCaptureAttempts,FCaptureAccepted,
      FDeferredAttempts,FDeferredAccepted,FNativeGate,FDiagSerial:Integer;
    FBodyVersion:TRuneTableVersion;
    FSettledStamp:TRuneHeaderStamp;
    FSettled,FClockProbe,FApplyProbe:Boolean;
    FCommits:Integer;
    function ReadNativeScope(out Scope:TNeutralNativeDrawn;RequireDrawn:Boolean):Boolean;
    function SameNativeScope(const A,B:TNeutralNativeDrawn):Boolean;
    function ReadBodyDrawn(out Scope:TNeutralNativeDrawn):Boolean;
    function PaneGeometry(const Header,Body:TNeutralNativeDrawn;Height:Integer):Boolean;
    procedure FrameReady(Sender:TObject);
    procedure InvalidateNativeDrawn;
    function NativeCurrent(Capture:Boolean):Boolean;
    function RowText(Row,Col:Integer):string;
    function CompareRows(Left,Right,Col:Integer):Integer;
    procedure ProbeCompanionReentry;
    function Rows:TRuneTableSnapshot;
    function MatchRow(Row:Integer):Boolean;
    procedure UpdateCriteria(const C:TRuneHeaderCriterion;Clear:Boolean);
    procedure UpdateVisible;
    procedure Bump(Kind:TRuneHeaderActionKind);
  public
    procedure Initialize(AForm:THeaderForm);
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;
      const Search:string;Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;override;
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;override;
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
    function Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;override;
    function Retire(const Previous:TRuneHeaderStamp):Boolean;override;
    function Witness(const Event:TRuneHostEvent;const Action:TRuneHeaderAction;
      const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
    function PaneWitness(const Event:TRuneHostEvent;const Requested:TRuneHeaderPaneMode;
      const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
    function ValidatePane(const Request:TRuneHeaderPaneRequest;Phase:TRuneHeaderPanePhase;
      NewTreeGeneration:UInt64):Boolean;
    function Clock:UInt64;
    function CompareCaptions(const A,B:TRuneHeaderColumn):Integer;
  end;
  THeaderForm=class(TForm)
  private
    FHeaderDoc,FBodyDoc:TRuneHostController;
    FHeaderSlot,FBodySlot:TRuneVclHost;
    FHeaderBinding,FBodyBinding:TRuneVclBinding;
    FHeader:TRuneTableHeaderController;
    FCompanion:TRuneHeaderCompanion;
    FOwnerModel:TNeutralOwner;
    FTable:TRuneTableController;
    FBodyAttachSerial,FBodyOwnerEpoch:UInt64;
    FTimer:TTimer;
    FStatus:TLabel;
    FStatusDiagSerial:Integer;
    FStatusEditEvents:Integer;
    FClosing,FBusy,FReady,FCleanupComplete,FPaneAwaitFresh,FPaneCancel:Boolean;
    FPaneRequest:TRuneHeaderPaneRequest;
    FPaneOldHeight,FPaneTargetHeight:Integer;
    FPaneChanges,FPanesCanceled:Integer;
    procedure AttachBodyTable;
    procedure DetachBodyTable;
    procedure BeginPaneTransfer;
    procedure SettlePaneTransfer;
    procedure Tick(Sender:TObject);
    procedure QueryClose(Sender:TObject;var CanClose:Boolean);
    function PrepareClose:Boolean;
    procedure UpdateStatus;
  public
    constructor Create(AOwner:TComponent);override;
    procedure BeforeDestruction;override;
  end;

var PureModelChecks,PurePaneChecks,PureEditChecks:Integer;

function K(N:Integer):TRuneTableKey;begin Result:=TRuneTableKey.Signed(N) end;
procedure Fail(const S:string);begin raise Exception.Create(S) end;
function Has(const A:TRuneHeaderKeys;const Key:TRuneTableKey):Boolean;
var V:TRuneTableKey;
begin for V in A do if V.Matches(Key) then Exit(True);Result:=False end;
function SameAction(const A,B:TRuneHeaderAction):Boolean;
var I:Integer;
begin
  Result:=(A.Kind=B.Kind) and A.Column.Matches(B.Column) and A.Key.Matches(B.Key) and
    (A.Flag=B.Flag) and (A.Width=B.Width) and (A.ChoicePageToken=B.ChoicePageToken) and
    (Length(A.Order)=Length(B.Order)) and (Length(A.Sort)=Length(B.Sort)) and A.Criterion.Matches(B.Criterion);
  if not Result then Exit;
  for I:=0 to High(A.Order) do if not A.Order[I].Matches(B.Order[I]) then Exit(False);
  for I:=0 to High(A.Sort) do if not A.Sort[I].Column.Matches(B.Sort[I].Column) or
    (A.Sort[I].Descending<>B.Sort[I].Descending) then Exit(False)
end;
constructor THeaderForm.Create(AOwner:TComponent);
  function Px(N:Integer):Integer;begin Result:=MulDiv(N,CurrentPPI,96) end;
begin
  inherited CreateNew(AOwner);
  Caption:='Rune owner table and column companion';Position:=poScreenCenter;
  ClientWidth:=Px(1024);ClientHeight:=Px(840);
  FStatus:=TLabel.Create(Self);FStatus.Parent:=Self;FStatus.AutoSize:=False;FStatus.Align:=alTop;FStatus.Height:=Px(28);
  FHeaderSlot:=TRuneVclHost.Create(Self);FHeaderSlot.Parent:=Self;FHeaderSlot.Top:=FStatus.Height;
  FHeaderSlot.Align:=alTop;FHeaderSlot.Height:=Px(34);
  FBodySlot:=TRuneVclHost.Create(Self);FBodySlot.Parent:=Self;FBodySlot.Align:=alClient;
  FBodyDoc:=TRuneHostController.Create(Self);
  FBodyDoc.LoadTree('{"kind":"form","name":"Body","w":1024,"h":160,"fmx_layout":true,"children":[{"kind":"table","name":"Rows","align":"client","x":0,"y":0,"w":1024,"h":160,"data_nav":{"empty_view":true}}]}');
  FTable:=TRuneTableController.Create(Self);AttachBodyTable;FTable.InputAllowed:=False;
  FOwnerModel:=TNeutralOwner.Create(Self);FOwnerModel.Initialize(Self);
  FOwnerModel.FBodyVersion:=FTable.Install(FOwnerModel.Rows);
  FBodyBinding:=BindRuneVcl(FBodyDoc,FBodySlot);
  FHeader:=TRuneTableHeaderController.Create(Self);FHeader.Attach(FOwnerModel);
  FHeaderDoc:=TRuneHostController.Create(Self);
  FCompanion:=TRuneHeaderCompanion.Create(Self);FCompanion.Compact:=True;
  FCompanion.ConfigureCollapsibleToolbar(FOwnerModel,FOwnerModel.PaneWitness,FOwnerModel.ValidatePane);
  FCompanion.Attach(FHeaderDoc,FHeader,FOwnerModel,FOwnerModel.Witness,FOwnerModel.Clock,FOwnerModel.CompareCaptions);
  FCompanion.InstallDetached;
  FHeaderSlot.OnFrameReady:=FOwnerModel.FrameReady;
  FHeaderBinding:=BindRuneVcl(FHeaderDoc,FHeaderSlot);
  FTimer:=TTimer.Create(Self);FTimer.Interval:=40;FTimer.OnTimer:=Tick;FTimer.Enabled:=True;
  OnCloseQuery:=QueryClose;FReady:=True;UpdateStatus
end;
procedure THeaderForm.UpdateStatus;
var S:TRuneTableState;E:TRuneHeaderEditDiagnostics;
begin
  S:=FTable.ReadState;E:=FCompanion.EditDiagnostics;
  FStatus.Caption:=Format(  'Owner %d | body %dx%d | pane %d/%d/%d/%d | choices %d | height %d/%d | arms %d | pure %d/%d/%d',
    [FOwnerModel.FCommits,Length(S.Snapshot.Columns),Length(S.Snapshot.Rows),FOwnerModel.FPaneCaptures,FPaneChanges,
      FOwnerModel.FPaneConfirms,FPanesCanceled,FOwnerModel.FChoiceReads,FHeaderSlot.Height,FBodySlot.Height,FOwnerModel.FArms,
      PureModelChecks,PurePaneChecks,PureEditChecks]);
  FStatusDiagSerial:=FOwnerModel.FDiagSerial;FStatusEditEvents:=E.Events
end;
procedure THeaderForm.AttachBodyTable;
begin
  if (FTable=nil) or (FBodyDoc=nil) or (FBodyOwnerEpoch<>0) or (FBodyAttachSerial=High(UInt64)) then
    Fail('exact neutral body owner attach lifetime required');
  // Sole actual attach site of this closed fixture. Publish the epoch only
  // after Attach succeeds; every future owner attach must use this method.
  FTable.Attach(FBodyDoc,'Rows',nil,nil);
  Inc(FBodyAttachSerial);FBodyOwnerEpoch:=FBodyAttachSerial
end;
procedure THeaderForm.DetachBodyTable;
begin
  // Disarm the fixture witness before any actual detach, even on exception.
  FBodyOwnerEpoch:=0;if FTable<>nil then FTable.Detach
end;
procedure THeaderForm.BeginPaneTransfer;
var Dpi:Cardinal;MinHeight,MaxHeight,Desired,FullHeight:Integer;
begin
  if FPaneAwaitFresh or not FCompanion.TryTakePaneRequest(FPaneRequest) then Exit;
  FPaneAwaitFresh:=True;FPaneCancel:=False;
  FPaneOldHeight:=FHeaderSlot.Height;
  // A distinct layout-only gate: no owner source settlement, no table replacement.
  FTable.InputAllowed:=False;FTable.InvalidateReceipts;
  Dpi:=GetDpiForWindow(FHeaderSlot.Handle);
  if (Dpi=0) or (Dpi<>FOwnerModel.FPaneOldHeader.DPI) then Fail('pane DPI drift');
  FullHeight:=ClientHeight-FStatus.Height;MinHeight:=MulDiv(100,Dpi,96);
  MaxHeight:=Integer(Int64(FullHeight)*2 div 5);Desired:=MulDiv(400,Dpi,96);
  if FPaneRequest.ToMode=rhpmCollapsed then FPaneTargetHeight:=MulDiv(34,Dpi,96)
  else FPaneTargetHeight:=Min(Desired,MaxHeight);
  if (FPaneTargetHeight<=0) or (FPaneTargetHeight>=FullHeight) or
    ((FPaneRequest.ToMode=rhpmExpanded) and (FPaneTargetHeight<MinHeight)) then begin
    // Layout never changed. Fresh old-mode Drawn still required before reopening.
    FPaneCancel:=True;FHeaderSlot.RequestFrame;FBodySlot.RequestFrame;Exit
  end;
  FOwnerModel.InvalidateNativeDrawn;
  FHeaderBinding.Close;FreeAndNil(FHeaderBinding);
  FHeaderSlot.Height:=FPaneTargetHeight;
  Realign;
  if (FHeaderSlot.Height<>FPaneTargetHeight) or (FBodySlot.Height<=0) or
    (FBodySlot.Top<>FHeaderSlot.Top+FHeaderSlot.Height) or
    (FHeaderSlot.Left<>FBodySlot.Left) or (FHeaderSlot.Width<>FBodySlot.Width) then
    Fail('actual owned pane layout did not settle');
  FCompanion.CommitPaneDetached(FPaneRequest);
  FCompanion.InstallDetached;FHeaderBinding:=BindRuneVcl(FHeaderDoc,FHeaderSlot);
  FHeaderSlot.RequestFrame;FBodySlot.RequestFrame
end;
procedure THeaderForm.SettlePaneTransfer;
begin
  if not FPaneAwaitFresh then Exit;
  if FPaneCancel then begin
    if not FOwnerModel.ValidatePane(FPaneRequest,rhppCancelFreshOld,FHeaderDoc.Generation) then Exit;
    FCompanion.CancelPaneRequest(FPaneRequest);Inc(FPanesCanceled)
  end else begin
    if not FCompanion.ConfirmPaneDrawn(FPaneRequest) then Exit;
    Inc(FPaneChanges);Inc(FOwnerModel.FPaneConfirms)
  end;
  FPaneAwaitFresh:=False;FPaneCancel:=False;FPaneRequest:=Default(TRuneHeaderPaneRequest);
  UpdateStatus
end;
procedure THeaderForm.Tick(Sender:TObject);
var R:TRuneHeaderCompanionTurn;E:TRuneHeaderEditDiagnostics;Outstanding:TRuneHeaderPaneRequest;
begin
  if FBusy or FClosing or not FReady or FHeaderSlot.CallbackActive or FHeaderDoc.CallbackActive then Exit;
  E:=FCompanion.EditDiagnostics;
  if (FStatusDiagSerial=FOwnerModel.FDiagSerial) and (FStatusEditEvents=E.Events) and
    not FCompanion.NeedsTurn and not FPaneAwaitFresh and not FCompanion.TryReadPaneRequest(Outstanding) then Exit;
  FBusy:=True;
  try
    try
    if (FStatusDiagSerial<>FOwnerModel.FDiagSerial) or (FStatusEditEvents<>E.Events) then UpdateStatus;
    if FPaneAwaitFresh then begin SettlePaneTransfer;Exit end;
    if not FCompanion.NeedsTurn then begin
      // Exact offered but temporarily untakeable native scope may become current.
      // No new offer/capture; only the same one-use take.
      if FCompanion.TryReadPaneRequest(Outstanding) then BeginPaneTransfer;
      Exit
    end;
    R:=FCompanion.Pump;
    case R of
      rhctRebuildDetached:begin
        FOwnerModel.InvalidateNativeDrawn;
        FHeaderBinding.Close;FreeAndNil(FHeaderBinding);
        FCompanion.InstallDetached;FHeaderBinding:=BindRuneVcl(FHeaderDoc,FHeaderSlot);
        UpdateStatus
      end;
      rhctPaneDetached:BeginPaneTransfer;
      rhctRetired:begin FTimer.Enabled:=False;FStatus.Caption:='Owner view retired; close to settle exact cleanup' end
    end
  except
    FTimer.Enabled:=False;FStatus.Caption:='Owner view unavailable; close to settle exact cleanup'
    end
  finally FBusy:=False end
end;
procedure THeaderForm.QueryClose(Sender:TObject;var CanClose:Boolean);
begin
  // Pure: actual VCL Application.Terminate invokes cancellable terminate
  // procedures AFTER CloseQuery. Do not disable/close anything at this point.
  CanClose:=not FBusy and not FClosing and
    ((FHeaderSlot=nil) or not FHeaderSlot.CallbackActive) and
    ((FBodySlot=nil) or not FBodySlot.CallbackActive) and
    ((FHeaderDoc=nil) or not FHeaderDoc.CallbackActive) and ((FBodyDoc=nil) or not FBodyDoc.CallbackActive)
end;
function THeaderForm.PrepareClose:Boolean;
var Ready:Boolean;PendingPane:TRuneHeaderPaneRequest;
begin
  if FCleanupComplete then Exit(True);
  Result:=False;QueryClose(Self,Ready);if not Ready then Exit;
  FClosing:=True;
  try
    try
      if FTimer<>nil then FTimer.Enabled:=False;
      if FOwnerModel<>nil then FOwnerModel.InvalidateNativeDrawn;
      if FHeaderSlot<>nil then FHeaderSlot.OnFrameReady:=nil;
      if (FCompanion<>nil) and FCompanion.TryReadPaneRequest(PendingPane) then begin
        // Accepted terminal main-loop exit only; no cancellation to revive old authority.
        if FTable<>nil then begin FTable.InputAllowed:=False;FTable.InvalidateReceipts end;
        if FHeaderBinding<>nil then begin FHeaderBinding.Close;FreeAndNil(FHeaderBinding) end;
        FCompanion.RetirePaneDetached(PendingPane);
        FPaneAwaitFresh:=False
      end;
      if FCompanion<>nil then FCompanion.Close;
      if FHeader<>nil then if not FHeader.Close then Exit;
      if FHeaderBinding<>nil then begin FHeaderBinding.Close;FreeAndNil(FHeaderBinding) end;
      if FBodyBinding<>nil then begin FBodyBinding.Close;FreeAndNil(FBodyBinding) end;
      DetachBodyTable;
      if FHeaderDoc<>nil then FHeaderDoc.Close;
      if FBodyDoc<>nil then FBodyDoc.Close;
      FReady:=False;FCleanupComplete:=True;Result:=True
    except
      if FStatus<>nil then FStatus.Caption:='Exact cleanup still owed; owner retained';
    end
  finally FClosing:=False end
end;
procedure THeaderForm.BeforeDestruction;
begin
  if ((FHeaderDoc<>nil) or (FBodyDoc<>nil) or (FHeader<>nil) or (FCompanion<>nil)) and
     not PrepareClose then Fail('defer owner teardown');
  inherited
end;
procedure TNeutralOwner.Initialize(AForm:THeaderForm);
var I:Integer;
begin
  FForm:=AForm;
  FState.Stamp.Source:=1;FState.Stamp.Columns:=1;FState.Stamp.Filters:=1;FState.Stamp.Order:=1;FState.Stamp.Choices:=1;
  FState.SourceTotal:=3;FState.AllowZeroVisible:=True;FState.AllowMultiSort:=True;
  SetLength(FState.Columns,4);
  for I:=0 to High(FState.Columns) do begin
    FState.Columns[I].Key:=K(I+1);FState.Columns[I].Eligible:=True;FState.Columns[I].Visible:=I<2;
    FState.Columns[I].Capabilities:=[rhcVisibility,rhcMove,rhcResize,rhcAutoFit,rhcSort,rhcFilter,rhcReadChoices];
    FState.Columns[I].Caption:='Label';FState.Columns[I].HasAssignedWidth:=True;
    FState.Columns[I].AssignedWidth:=160;FState.Columns[I].EffectiveWidth:=160;
    FState.Columns[I].MinWidth:=28;FState.Columns[I].MaxWidth:=4096;
    FState.Columns[I].ValueKinds:=[rhsText];
    FState.Columns[I].Operators:=[rhoOwnerRaw,rhoBlanks,rhoNonBlanks];FState.Columns[I].ChoiceImmediate:=True;
    FState.Columns[I].EntryMode:=rheOwnerDelayed;FState.Columns[I].DelayMs:=200
  end;
  FState.Columns[2].Caption:='Exact integer';FState.Columns[2].ValueKinds:=[rhsSigned];
  FState.Columns[2].Operators:=[rhoEqual,rhoBlanks,rhoNonBlanks];FState.Columns[2].EntryMode:=rheExplicit;FState.Columns[2].DelayMs:=0;
  FState.Columns[3].Caption:='Flag';FState.Columns[3].ValueKinds:=[rhsBoolean];FState.Columns[3].Operators:=[rhoEqual];
  FState.Columns[3].EntryMode:=rheExplicit;FState.Columns[3].DelayMs:=0;
  SetLength(FState.Presets,1);FState.Presets[0].Key:=K(99);FState.Presets[0].Caption:='Default';FState.Presets[0].Enabled:=True;
  UpdateVisible;FState.Validate
end;
procedure TNeutralOwner.UpdateVisible;
var I,N,Col:Integer;Order:TRuneHeaderKeys;
begin
  // Preserve retained manual body order when an unrelated field becomes visible/hidden.
  for I:=0 to High(FState.VisibleOrder) do begin
    Col:=FState.ColumnIndex(FState.VisibleOrder[I]);
    if (Col>=0) and FState.Columns[Col].Visible then begin
      N:=Length(Order);SetLength(Order,N+1);Order[N]:=FState.VisibleOrder[I]
    end
  end;
  for I:=0 to High(FState.Columns) do if FState.Columns[I].Visible and not Has(Order,FState.Columns[I].Key) then begin
    N:=Length(Order);SetLength(Order,N+1);Order[N]:=FState.Columns[I].Key
  end;
  FState.VisibleOrder:=Order
end;
function TNeutralOwner.ReadNativeScope(out Scope:TNeutralNativeDrawn;RequireDrawn:Boolean):Boolean;
var Child,Root:HWND;Pid,RootPid:DWORD;R:TRect;TL,BR:TPoint;
begin
  Scope:=Default(TNeutralNativeDrawn);Result:=False;
  if (FForm=nil) or FForm.FClosing or (csDestroying in FForm.ComponentState) or
    not FForm.HandleAllocated or not FForm.FHeaderSlot.HandleAllocated or not FForm.FHeaderSlot.Visible or
    (FForm.FHeaderBinding=nil) or not FForm.FHeaderBinding.Active or not FForm.FHeaderDoc.Attached or
    (FForm.FHeaderSlot.Session=nil) then Exit;
  // Only the actual frame-ready observer and the deferred turn may query this.
  // During native pointer input FInRust=True, FFrameObserver=False by design.
  if RequireDrawn then if not FForm.FHeaderSlot.HasDrawnCurrentSurface then Exit;
  Child:=FForm.FHeaderSlot.Handle;Root:=FForm.Handle;Pid:=0;RootPid:=0;
  if not IsWindowVisible(Child) or not IsWindowVisible(Root) or not IsWindowEnabled(Child) or not IsWindowEnabled(Root) or
    (GetAncestor(Child,GA_ROOT)<>Root) or IsIconic(Root) or
    (GetWindowThreadProcessId(Child,@Pid)<>GetCurrentThreadId) or (Pid<>GetCurrentProcessId) or
    (GetWindowThreadProcessId(Root,@RootPid)<>GetCurrentThreadId) or (RootPid<>Pid) then Exit;
  if not GetClientRect(Child,R) or (R.Right<=R.Left) or (R.Bottom<=R.Top) then Exit;
  TL:=System.Types.Point(R.Left,R.Top);BR:=System.Types.Point(R.Right,R.Bottom);
  if not ClientToScreen(Child,TL) or not ClientToScreen(Child,BR) then Exit;
  Scope.Viewport:=System.Types.Rect(TL.X,TL.Y,BR.X,BR.Y);
  if (Scope.Viewport.Right-Scope.Viewport.Left<>R.Right-R.Left) or
    (Scope.Viewport.Bottom-Scope.Viewport.Top<>R.Bottom-R.Top) then Exit;
  Scope.Child:=Child;Scope.Root:=Root;Scope.DPI:=GetDpiForWindow(Child);
  Scope.DocGeneration:=FForm.FHeaderDoc.Generation;Scope.ControllerAttachment:=FForm.FHeader.Attachment;
  Scope.SlotAttachment:=FForm.FHeaderSlot.AttachmentSerial;Scope.SessionId:=FForm.FHeaderSlot.Session.SessionId;
  Scope.SessionGeneration:=FForm.FHeaderSlot.Session.Generation;Scope.Drawn:=FForm.FHeaderSlot.DrawnFrames;
  Scope.Valid:=(Scope.DPI<>0) and (Scope.DocGeneration<>0) and (Scope.ControllerAttachment<>0) and
    (Scope.SlotAttachment<>0) and (Scope.SessionId<>0) and (Scope.SessionGeneration<>0) and (Scope.Drawn<>0);
  Result:=Scope.Valid
end;
function TNeutralOwner.SameNativeScope(const A,B:TNeutralNativeDrawn):Boolean;
begin
  Result:=A.Valid and B.Valid and (A.Child=B.Child) and (A.Root=B.Root) and (A.DPI=B.DPI) and
    (A.DocGeneration=B.DocGeneration) and (A.ControllerAttachment=B.ControllerAttachment) and
    (A.BodyOwnerEpoch=B.BodyOwnerEpoch) and (A.BodyTable=B.BodyTable) and (A.BodyDoc=B.BodyDoc) and
    (A.BodyBinding=B.BodyBinding) and (A.BodySlot=B.BodySlot) and
    (A.SlotAttachment=B.SlotAttachment) and (A.SessionId=B.SessionId) and (A.SessionGeneration=B.SessionGeneration) and
    (A.Viewport.Left=B.Viewport.Left) and (A.Viewport.Top=B.Viewport.Top) and
    (A.Viewport.Right=B.Viewport.Right) and (A.Viewport.Bottom=B.Viewport.Bottom)
end;
function TNeutralOwner.ReadBodyDrawn(out Scope:TNeutralNativeDrawn):Boolean;
var Child,Root:HWND;Pid,RootPid:DWORD;R:TRect;TL,BR:TPoint;Actual:TRuneTableState;
  Table:TRuneTableController;Doc:TRuneHostController;Binding:TRuneVclBinding;Slot:TRuneVclHost;Epoch:UInt64;
  function ExactOwnedBody:Boolean;
  begin
    Result:=(FForm<>nil) and not FForm.FClosing and not (csDestroying in FForm.ComponentState) and
      (Epoch<>0) and (FForm.FBodyOwnerEpoch=Epoch) and (FForm.FTable=Table) and (FForm.FBodyDoc=Doc) and
      (FForm.FBodyBinding=Binding) and (FForm.FBodySlot=Slot) and (Table<>nil) and (Doc<>nil) and
      (Binding<>nil) and (Slot<>nil) and Binding.Active and Doc.Attached and (Table.NodeId='Rows')
  end;
begin
  Scope:=Default(TNeutralNativeDrawn);Result:=False;
  if (FForm=nil) or FForm.FClosing or (csDestroying in FForm.ComponentState) or
    not FForm.HandleAllocated or not FForm.FBodySlot.HandleAllocated or not FForm.FBodySlot.Visible or
    (FForm.FBodyBinding=nil) or not FForm.FBodyBinding.Active or not FForm.FBodyDoc.Attached or
    FForm.FBodyDoc.CallbackActive or FForm.FBodySlot.CallbackActive or
    (FForm.FBodySlot.Session=nil) or not FForm.FBodySlot.HasDrawnCurrentSurface or
    (FForm.FTable=nil) or FForm.FTable.InputAllowed then Exit;
  Table:=FForm.FTable;Doc:=FForm.FBodyDoc;Binding:=FForm.FBodyBinding;Slot:=FForm.FBodySlot;
  Epoch:=FForm.FBodyOwnerEpoch;if not ExactOwnedBody then Exit;
  Actual:=Table.ReadState;
  if not ExactOwnedBody or not Actual.Version.Matches(FBodyVersion) or
    (RuneTableInstallJson(Actual.Snapshot)<>RuneTableInstallJson(Rows)) then Exit;
  Child:=FForm.FBodySlot.Handle;Root:=FForm.Handle;Pid:=0;RootPid:=0;
  if not IsWindowVisible(Child) or not IsWindowVisible(Root) or not IsWindowEnabled(Child) or not IsWindowEnabled(Root) or
    (GetAncestor(Child,GA_ROOT)<>Root) or IsIconic(Root) or
    (GetWindowThreadProcessId(Child,@Pid)<>GetCurrentThreadId) or (Pid<>GetCurrentProcessId) or
    (GetWindowThreadProcessId(Root,@RootPid)<>GetCurrentThreadId) or (RootPid<>Pid) then Exit;
  if not GetClientRect(Child,R) or (R.Right<=R.Left) or (R.Bottom<=R.Top) then Exit;
  TL:=System.Types.Point(R.Left,R.Top);BR:=System.Types.Point(R.Right,R.Bottom);
  if not ClientToScreen(Child,TL) or not ClientToScreen(Child,BR) then Exit;
  Scope.Viewport:=System.Types.Rect(TL.X,TL.Y,BR.X,BR.Y);
  if (Scope.Viewport.Right-Scope.Viewport.Left<>R.Right-R.Left) or
    (Scope.Viewport.Bottom-Scope.Viewport.Top<>R.Bottom-R.Top) then Exit;
  Scope.Child:=Child;Scope.Root:=Root;Scope.DPI:=GetDpiForWindow(Child);
  if not ExactOwnedBody or not Slot.HasDrawnCurrentSurface or (Slot.Session=nil) then Exit;
  Scope.DocGeneration:=Doc.Generation;
  Scope.BodyOwnerEpoch:=Epoch;Scope.BodyTable:=Table;Scope.BodyDoc:=Doc;Scope.BodyBinding:=Binding;Scope.BodySlot:=Slot;
  Scope.SlotAttachment:=Slot.AttachmentSerial;Scope.SessionId:=Slot.Session.SessionId;
  Scope.SessionGeneration:=Slot.Session.Generation;Scope.Drawn:=Slot.DrawnFrames;
  Scope.Valid:=ExactOwnedBody and (Scope.DPI<>0) and (Scope.DocGeneration<>0) and (Scope.BodyOwnerEpoch<>0) and
    (Scope.ControllerAttachment=0) and
    (Scope.SlotAttachment<>0) and (Scope.SessionId<>0) and (Scope.SessionGeneration<>0) and (Scope.Drawn<>0);
  Result:=Scope.Valid
end;
function TNeutralOwner.PaneGeometry(const Header,Body:TNeutralNativeDrawn;Height:Integer):Boolean;
var R:TRect;TL,BR:TPoint;
begin
  Result:=False;if not Header.Valid or not Body.Valid or (Height<=0) or (Header.Root<>Body.Root) or
    (Header.Child=Body.Child) or (Header.DPI<>Body.DPI) or not GetClientRect(Header.Root,R) then Exit;
  TL:=System.Types.Point(R.Left,R.Top);BR:=System.Types.Point(R.Right,R.Bottom);
  if not ClientToScreen(Header.Root,TL) or not ClientToScreen(Header.Root,BR) then Exit;
  Result:=(Header.Viewport.Left=TL.X) and (Header.Viewport.Right=BR.X) and
    (Header.Viewport.Top=TL.Y+FForm.FStatus.Height) and (Header.Viewport.Bottom-Header.Viewport.Top=Height) and
    (Body.Viewport.Left=TL.X) and (Body.Viewport.Right=BR.X) and
    (Body.Viewport.Top=Header.Viewport.Bottom) and (Body.Viewport.Bottom=BR.Y)
end;
procedure TNeutralOwner.InvalidateNativeDrawn;
begin FArmedDrawn:=Default(TNeutralNativeDrawn);FIngressDrawn:=Default(TNeutralNativeDrawn) end;
procedure TNeutralOwner.FrameReady(Sender:TObject);
var Scope:TNeutralNativeDrawn;
begin
  // Actual MsgFrameReady observer has native stack unwound, FFrameObserver=True.
  // No owner source, UI mutation, input or message pump in this callback.
  if (FForm=nil) or (Sender<>FForm.FHeaderSlot) then Exit;
  if not ReadNativeScope(Scope,True) then begin FArmedDrawn:=Default(TNeutralNativeDrawn);Exit end;
  if not SameNativeScope(FArmedDrawn,Scope) then begin Inc(FArms);Inc(FDiagSerial) end;
  FArmedDrawn:=Scope
end;
function TNeutralOwner.NativeCurrent(Capture:Boolean):Boolean;
var Q:TGUIThreadInfo;Scope:TNeutralNativeDrawn;
begin
  Result:=False;FNativeGate:=1;
  if not ReadNativeScope(Scope,not Capture) then Exit;
  FNativeGate:=2;
  if Capture then begin
    if not SameNativeScope(FArmedDrawn,Scope) or (Scope.Drawn<>FArmedDrawn.Drawn) then Exit
  end else if not SameNativeScope(FIngressDrawn,Scope) or (Scope.Drawn<FIngressDrawn.Drawn) then Exit;
  FNativeGate:=3;
  if GetForegroundWindow<>Scope.Root then Exit;
  FillChar(Q,SizeOf(Q),0);Q.cbSize:=SizeOf(Q);
  if not GetGUIThreadInfo(GetCurrentThreadId,Q) or (Q.hwndActive<>Scope.Root) or (Q.hwndFocus<>Scope.Child) or
    ((Q.flags and $1E)<>0) or (Q.hwndMenuOwner<>0) or ((Q.hwndCapture<>0) and (Q.hwndCapture<>Scope.Child)) then Exit;
  FNativeGate:=4;
  if Capture then begin
    if not FForm.FHeaderDoc.CallbackActive or not FForm.FHeaderSlot.CallbackActive then Exit
  end else if FForm.FHeaderDoc.CallbackActive or FForm.FHeaderSlot.CallbackActive or (Q.hwndCapture<>0) then Exit;
  FNativeGate:=0;Result:=True
end;
function TNeutralOwner.Witness(const Event:TRuneHostEvent;const Action:TRuneHeaderAction;
  const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
begin
  W:=Default(TRuneHeaderIngress);Inc(FWitnessAttempts);Inc(FDiagSerial);
  Result:=NativeCurrent(True) and (TreeGeneration=FForm.FHeaderDoc.Generation) and
    (Attachment=FForm.FHeader.Attachment) and (Event.ControlId<>'');
  if not Result then begin if FNativeGate=0 then FNativeGate:=5;Exit end;
  if FSerial=High(UInt64) then begin FNativeGate:=6;Exit(False) end;Inc(FSerial);
  FIngressDrawn:=FArmedDrawn;
  W.Origin:=rhoPresentedNative;W.Attachment:=Attachment;W.Scope:=FForm.FHeaderSlot.AttachmentSerial;
  W.Generation:=TreeGeneration;W.Serial:=FSerial;
  FNativeSession:=FForm.FHeaderSlot.Session.SessionId;FNativeGeneration:=FForm.FHeaderSlot.Session.Generation;
  FIngress:=W;FAction:=Action.Clone;
  Result:=W.Valid and (FNativeSession<>0);
  if Result then Inc(FWitnessAccepted) else FNativeGate:=6
end;
function TNeutralOwner.PaneWitness(const Event:TRuneHostEvent;const Requested:TRuneHeaderPaneMode;
  const Attachment,TreeGeneration:UInt64;out W:TRuneHeaderIngress):Boolean;
begin
  W:=Default(TRuneHeaderIngress);Result:=False;
  if not NativeCurrent(True) or (Requested=FForm.FCompanion.PaneMode) or FForm.FPaneAwaitFresh or FSettled or
    (Event.ControlId='') or (Event.Kind<>'press') or
    (Attachment<>FForm.FHeader.Attachment) or (TreeGeneration<>FForm.FHeaderDoc.Generation) or
    (FSerial=High(UInt64)) then Exit;
  // Same genuine native origin and serial namespace as business ingress.
  Inc(FSerial);FPaneOldHeader:=FArmedDrawn;FPaneOldBody:=Default(TNeutralNativeDrawn);
  W.Origin:=rhoPresentedNative;W.Attachment:=Attachment;W.Scope:=FArmedDrawn.SlotAttachment;
  W.Generation:=TreeGeneration;W.Serial:=FSerial;FPaneIngress:=W;
  Inc(FPaneCaptures);Inc(FDiagSerial);Result:=W.Valid
end;
function TNeutralOwner.ValidatePane(const Request:TRuneHeaderPaneRequest;Phase:TRuneHeaderPanePhase;
  NewTreeGeneration:UInt64):Boolean;
var H,B:TNeutralNativeDrawn;Q:TGUIThreadInfo;W:TRuneHeaderIngress;
begin
  Result:=False;W:=Request.Ingress;
  if (Request.Token=0) or not Current(Request.OwnerStamp) or FSettled or
    (W.Origin<>rhoPresentedNative) or (W.Attachment<>FPaneIngress.Attachment) or
    (W.Scope<>FPaneIngress.Scope) or (W.Generation<>FPaneIngress.Generation) or (W.Serial<>FPaneIngress.Serial) or
    (Request.TreeGeneration<>FPaneOldHeader.DocGeneration) or
    (Request.Attachment<>FPaneOldHeader.ControllerAttachment) or
    not ReadNativeScope(H,True) or not ReadBodyDrawn(B) or (H.DocGeneration<>NewTreeGeneration) or
    (H.Root<>FPaneOldHeader.Root) or (H.DPI<>FPaneOldHeader.DPI) or (GetForegroundWindow<>H.Root) then Exit;
  FillChar(Q,SizeOf(Q),0);Q.cbSize:=SizeOf(Q);
  if not GetGUIThreadInfo(GetCurrentThreadId,Q) or (Q.hwndActive<>H.Root) or
    ((Q.flags and $1E)<>0) or (Q.hwndMenuOwner<>0) or (Q.hwndCapture<>0) or
    FForm.FHeaderDoc.CallbackActive or FForm.FHeaderSlot.CallbackActive then Exit;
  case Phase of
    rhppBeforeDetach:begin
      if FForm.FPaneAwaitFresh or (Q.hwndFocus<>H.Child) or
        not SameNativeScope(FPaneOldHeader,H) or (H.Drawn<FPaneOldHeader.Drawn) or
        not PaneGeometry(H,B,FForm.FHeaderSlot.Height) then Exit;
      if FPaneOldBody.Valid and (not SameNativeScope(FPaneOldBody,B) or (B.Drawn<FPaneOldBody.Drawn)) then Exit;
      FPaneOldHeader:=H;FPaneOldBody:=B;Result:=True
    end;
    rhppCancelFreshOld:begin
      Result:=FForm.FPaneAwaitFresh and FForm.FPaneCancel and FPaneOldBody.Valid and
        SameNativeScope(FPaneOldHeader,H) and SameNativeScope(FPaneOldBody,B) and
        (H.Drawn>FPaneOldHeader.Drawn) and (B.Drawn>FPaneOldBody.Drawn) and
        ((Q.hwndFocus=H.Child) or (Q.hwndFocus=B.Child) or (Q.hwndFocus=H.Root)) and
        PaneGeometry(H,B,FForm.FPaneOldHeight)
    end;
    rhppFreshDrawn:begin
      Result:=FForm.FPaneAwaitFresh and not FForm.FPaneCancel and FPaneOldBody.Valid and
        (H.DocGeneration>FPaneOldHeader.DocGeneration) and (H.SlotAttachment<>FPaneOldHeader.SlotAttachment) and
        (H.ControllerAttachment=FPaneOldHeader.ControllerAttachment) and (H.Drawn>FPaneOldHeader.Drawn) and
        (B.Child=FPaneOldBody.Child) and (B.Root=FPaneOldBody.Root) and (B.DPI=FPaneOldBody.DPI) and
        (B.DocGeneration=FPaneOldBody.DocGeneration) and (B.BodyOwnerEpoch=FPaneOldBody.BodyOwnerEpoch) and
        (B.BodyTable=FPaneOldBody.BodyTable) and (B.BodyDoc=FPaneOldBody.BodyDoc) and
        (B.BodyBinding=FPaneOldBody.BodyBinding) and (B.BodySlot=FPaneOldBody.BodySlot) and
        (B.SlotAttachment=FPaneOldBody.SlotAttachment) and (B.SessionId=FPaneOldBody.SessionId) and
        (B.SessionGeneration=FPaneOldBody.SessionGeneration) and (B.Drawn>FPaneOldBody.Drawn) and
        ((Q.hwndFocus=H.Child) or (Q.hwndFocus=B.Child) or (Q.hwndFocus=H.Root)) and
        PaneGeometry(H,B,FForm.FPaneTargetHeight)
    end
  end;
  // Owner/source readback is exact, not a physical hit claim. The body remains
  // read-only in this neutral fixture, and business ingress still requires own focus.
  if Result and not Current(Request.OwnerStamp) then Result:=False
end;
procedure TNeutralOwner.ProbeCompanionReentry;
var Denied:Boolean;
begin
  Denied:=False;
  try FForm.FCompanion.Close except on ERuneHeaderError do Denied:=True end;
  if not Denied then Fail('owner-turn companion Close unexpectedly allowed');
  Denied:=False;
  try FForm.FCompanion.Free except on ERuneHeaderError do Denied:=True end;
  if not Denied then Fail('owner-turn companion Free unexpectedly allowed')
end;
function TNeutralOwner.Clock:UInt64;
begin
  if FForm.FBusy and not FClockProbe then begin ProbeCompanionReentry;FClockProbe:=True end;
  Result:=GetTickCount64
end;
function TNeutralOwner.CompareCaptions(const A,B:TRuneHeaderColumn):Integer;
begin Result:=CompareText(A.Caption,B.Caption) end;
function TNeutralOwner.AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
  const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;
begin
  Inc(FDiagSerial);FNativeGate:=5;
  if Dispatching then Inc(FDeferredAttempts) else Inc(FCaptureAttempts);
  Result:=Current(State.Stamp) and NativeCurrent(not Dispatching) and
    (Witness.Origin=rhoPresentedNative) and (Witness.Attachment=FIngress.Attachment) and
    (Witness.Attachment=FForm.FHeader.Attachment) and (Witness.Scope=FIngress.Scope) and
    (Witness.Scope=FForm.FHeaderSlot.AttachmentSerial) and (Witness.Generation=FIngress.Generation) and
    (Witness.Generation=FForm.FHeaderDoc.Generation) and (Witness.Serial=FIngress.Serial) and
    (FForm.FHeaderSlot.Session.SessionId=FNativeSession) and (FForm.FHeaderSlot.Session.Generation=FNativeGeneration) and
    SameAction(Action,FAction);
  if Result then begin if Dispatching then Inc(FDeferredAccepted) else Inc(FCaptureAccepted) end
  else if FNativeGate=0 then FNativeGate:=5
end;
function TNeutralOwner.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=(FForm<>nil) and not FForm.FClosing and not (csDestroying in FForm.ComponentState) and FState.Stamp.Matches(Expected) end;
function TNeutralOwner.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=FState.Clone;Result:=Current(State.Stamp) end;
function TNeutralOwner.RowText(Row,Col:Integer):string;
begin
  case Col of
    0:case Row of 0:Result:='Alpha';1:Result:='Beta';else Result:='Gamma' end;
    1:case Row of 0:Result:='blue';1:Result:='blue';else Result:='red' end;
      2:Result:=IntToStr(Int64(9007199254740993)+Row);
    3:if Row<>1 then Result:='Yes' else Result:='No';
  else Fail('unknown neutral column');Result:='' end
end;
function TNeutralOwner.CompareRows(Left,Right,Col:Integer):Integer;
var A,B:Int64;
begin
  case Col of
    2:begin A:=Int64(9007199254740993)+Left;B:=Int64(9007199254740993)+Right end;
    3:begin A:=Ord(Left<>1);B:=Ord(Right<>1) end;
  else Exit(CompareText(RowText(Left,Col),RowText(Right,Col))) end;
  if A<B then Result:=-1 else if A>B then Result:=1 else Result:=0
end;
function TNeutralOwner.ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;
 const Search:string;Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
var Col,I,N:Integer;Text:string;Candidates:TRuneHeaderChoices;
begin
  Inc(FChoiceReads);Page:=Default(TRuneHeaderOptionPage);Result:=Current(Expected);if not Result then Exit;
  Col:=FState.ColumnIndex(Column);if Col<0 then Exit(False);
  for I:=0 to 2 do begin
    Text:=RowText(I,Col);
    // Choice identities remain exact even when labels compare equal.
    if (Search<>'') and not ContainsText(Text,Search) then Continue;
    N:=Length(Candidates);SetLength(Candidates,N+1);
    Candidates[N].Key:=K(100+Col*10+I);
    case Col of
      2:Candidates[N].Value:=TRuneHeaderScalar.Signed(Int64(9007199254740993)+I);
      3:Candidates[N].Value:=TRuneHeaderScalar.BooleanValue(I<>1);
    else Candidates[N].Value:=TRuneHeaderScalar.Text(Text) end;
    Candidates[N].Caption:=Text;Candidates[N].Enabled:=True;
    Candidates[N].Checked:=Has(FChecked[Col],Candidates[N].Key)
  end;
  Page.Stamp:=Expected;Page.Column:=Column;Page.SearchText:=Search;Page.Offset:=Offset;Page.Total:=Length(Candidates);
  if Offset>Page.Total then Exit(False);
  N:=Integer(Page.Total-Offset);if N>Integer(Limit) then N:=Integer(Limit);
  Page.Choices:=Copy(Candidates,Integer(Offset),N);Page.CommittedKeys:=Copy(FChecked[Col]);
  Page.Complete:=(Offset=0) and (UInt64(N)=Page.Total) and (Search='')
end;
function TNeutralOwner.MatchRow(Row:Integer):Boolean;
var C:TRuneHeaderCriterion;I:Integer;Txt:string;
begin
  for I:=0 to High(FChecked) do if (Length(FChecked[I])>0) and not Has(FChecked[I],K(100+I*10+Row)) then Exit(False);
  for C in FState.Criteria do begin
    I:=FState.ColumnIndex(C.Column);Txt:=RowText(Row,I);
    case C.OperatorKind of
      rhoOwnerRaw:if not ContainsText(Txt,C.Values[0].TextValue) then Exit(False);
      rhoBlanks:if Txt<>'' then Exit(False);
      rhoNonBlanks:if Txt='' then Exit(False);
      rhoEqual:case C.Values[0].Kind of
        rhsSigned:if C.Values[0].SignedValue<>Int64(9007199254740993)+Row then Exit(False);
        rhsBoolean:if C.Values[0].BoolValue<>(Row<>1) then Exit(False)
      else Exit(False) end
    end
  end;
  Result:=True
end;
function TNeutralOwner.Rows:TRuneTableSnapshot;
var Order:array of Integer;I,J,K1,N,M,Temp,Compare:Integer;Cells:TArray<string>;Col:TRuneHeaderColumn;
begin
  Result:=Default(TRuneTableSnapshot);Result.Selection:=TRuneTableSelection.Clear;Result.Sort:=TRuneTableSort.None;
  SetLength(Result.Columns,Length(FState.VisibleOrder));
  for I:=0 to High(Result.Columns) do begin
    Col:=FState.Columns[FState.ColumnIndex(FState.VisibleOrder[I])];
    Result.Columns[I]:=TRuneTableColumn.Make(Col.Key,Col.Caption,Col.EffectiveWidth,False)
  end;
  if Length(Result.Columns)=0 then Exit;
  for I:=0 to 2 do if MatchRow(I) then begin N:=Length(Order);SetLength(Order,N+1);Order[N]:=I end;
  for I:=1 to High(Order) do begin
    J:=I;
    while J>0 do begin
      Compare:=0;
      for M:=0 to High(FState.Sort) do begin
        K1:=FState.ColumnIndex(FState.Sort[M].Column);
        Compare:=CompareRows(Order[J-1],Order[J],K1);
        if FState.Sort[M].Descending then Compare:=-Compare;
        if Compare<>0 then Break
      end;
      if Compare<=0 then Break;
      Temp:=Order[J];Order[J]:=Order[J-1];Order[J-1]:=Temp;Dec(J)
    end
  end;
  SetLength(Result.Rows,Length(Order));
  for I:=0 to High(Order) do begin
    SetLength(Cells,Length(Result.Columns));
    for J:=0 to High(Cells) do Cells[J]:=RowText(Order[I],FState.ColumnIndex(Result.Columns[J].Key));
    Result.Rows[I]:=TRuneTableRow.Make(K(1000+Order[I]),Cells)
  end;
  if (Length(FState.Sort)=1) and (Result.ColumnIndex(FState.Sort[0].Column)>=0) then
    Result.Sort:=TRuneTableSort.ByColumn(FState.Sort[0].Column,FState.Sort[0].Descending)
end;
function TNeutralOwner.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=Current(State.Stamp) end;
function TNeutralOwner.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin
  Result:=Current(State.Stamp) and not FSettled and FForm.FTable.ReadState.Version.Matches(FBodyVersion);
  if Result then begin FForm.FTable.InputAllowed:=False;FForm.FTable.InvalidateReceipts;FSettledStamp:=State.Stamp;FSettled:=True end
end;
procedure TNeutralOwner.UpdateCriteria(const C:TRuneHeaderCriterion;Clear:Boolean);
var I,J,N:Integer;Col:Integer;
begin
  Col:=FState.ColumnIndex(C.Column);N:=-1;
  for I:=0 to High(FState.Criteria) do if FState.Criteria[I].Column.Matches(C.Column) then N:=I;
  if Clear then begin
    if N>=0 then begin for J:=N to High(FState.Criteria)-1 do FState.Criteria[J]:=FState.Criteria[J+1];SetLength(FState.Criteria,Length(FState.Criteria)-1) end;
    SetLength(FChecked[Col],0);FState.Columns[Col].FilterActive:=False;FState.Columns[Col].FilterSummary:=''
  end else begin
    if N<0 then begin N:=Length(FState.Criteria);SetLength(FState.Criteria,N+1) end;
    FState.Criteria[N]:=C.Clone;FState.Columns[Col].FilterActive:=True;FState.Columns[Col].FilterSummary:='Owner text criterion'
  end
end;
procedure TNeutralOwner.Bump(Kind:TRuneHeaderActionKind);
begin
  // All counters are local disposable source revisions, not dataset identities.
  case Kind of
    rhaSetColumnVisible,rhaSetEligibleVisibility,rhaMoveColumn,rhaSetWidth,rhaAutoFit:Inc(FState.Stamp.Columns);
    rhaSetSort:Inc(FState.Stamp.Order);
    rhaApplyFilter,rhaClearFilter,rhaChoiceDelta:begin Inc(FState.Stamp.Filters);Inc(FState.Stamp.Choices);Inc(FState.Stamp.Order) end;
    rhaApplyPreset:begin Inc(FState.Stamp.Columns);Inc(FState.Stamp.Filters);Inc(FState.Stamp.Order);Inc(FState.Stamp.Choices) end
  end
end;
procedure TNeutralOwner.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
var I,J,N,Col:Integer;C:TRuneHeaderCriterion;
begin
  if not FSettled or not FSettledStamp.Matches(BeforeState.Stamp) or not FState.SameState(BeforeState) then begin Reply.MarkRejected;Exit end;
  if not FApplyProbe then begin ProbeCompanionReentry;FApplyProbe:=True end;
  Col:=FState.ColumnIndex(Action.Column);
  case Action.Kind of
    rhaSetColumnVisible:begin FState.Columns[Col].Visible:=Action.Flag;UpdateVisible end;
    rhaSetEligibleVisibility:begin for I:=0 to High(FState.Columns) do FState.Columns[I].Visible:=Action.Flag;UpdateVisible end;
    rhaMoveColumn:FState.VisibleOrder:=Copy(Action.Order);
    rhaSetWidth:begin FState.Columns[Col].AssignedWidth:=Action.Width;FState.Columns[Col].EffectiveWidth:=Max(120.0,Action.Width) end;
    rhaAutoFit:begin FState.Columns[Col].AssignedWidth:=200;FState.Columns[Col].EffectiveWidth:=200 end;
    rhaSetSort:FState.Sort:=Copy(Action.Sort);
    rhaApplyFilter:begin
      // Neutral owner policy only: empty declared text clears the column.
      C:=Action.Criterion;
      UpdateCriteria(C,(C.OperatorKind=rhoOwnerRaw) and (Length(C.Values)=1) and (C.Values[0].TextValue=''))
    end;
    rhaClearFilter:begin C:=Default(TRuneHeaderCriterion);C.Column:=Action.Column;UpdateCriteria(C,True) end;
    rhaChoiceDelta:begin
      if Action.Flag then begin N:=Length(FChecked[Col]);SetLength(FChecked[Col],N+1);FChecked[Col][N]:=Action.Key end
      else for I:=0 to High(FChecked[Col]) do if FChecked[Col][I].Matches(Action.Key) then begin
        for J:=I to High(FChecked[Col])-1 do FChecked[Col][J]:=FChecked[Col][J+1];SetLength(FChecked[Col],Length(FChecked[Col])-1);Break
      end;
      FState.Columns[Col].FilterActive:=(Length(FChecked[Col])>0);
      for C in FState.Criteria do if C.Column.Matches(Action.Column) then FState.Columns[Col].FilterActive:=True;
      FState.Columns[Col].FilterSummary:=IntToStr(Length(FChecked[Col]))+' checked values'
    end;
    rhaApplyPreset:begin
      for I:=0 to High(FState.Columns) do begin
        FState.Columns[I].Visible:=I<2;FState.Columns[I].AssignedWidth:=160;FState.Columns[I].EffectiveWidth:=160;
        SetLength(FChecked[I],0);FState.Columns[I].FilterActive:=False;FState.Columns[I].FilterSummary:=''
      end;
      SetLength(FState.Criteria,0);SetLength(FState.Sort,0);SetLength(FState.VisibleOrder,0);UpdateVisible
    end
  end;
  Bump(Action.Kind);Inc(FCommits);Reply.MarkSourceCommitted
end;
function TNeutralOwner.Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
var Actual:TRuneTableState;Expected:TRuneTableSnapshot;I,J:Integer;
begin
  Result:=False;if not FSettled or not FSettledStamp.Matches(Previous) or not FState.SameState(State) then Exit;
  Expected:=Rows;FBodyVersion:=FForm.FTable.ReplaceAt(FBodyVersion,Expected);Actual:=FForm.FTable.ReadState;
  if not Actual.Version.Matches(FBodyVersion) or (Length(Actual.Snapshot.Columns)<>Length(Expected.Columns)) or
    (Length(Actual.Snapshot.Rows)<>Length(Expected.Rows)) then Exit;
  for I:=0 to High(Expected.Columns) do if not Actual.Snapshot.Columns[I].Key.Matches(Expected.Columns[I].Key) or
    (Actual.Snapshot.Columns[I].Caption<>Expected.Columns[I].Caption) or
    (Actual.Snapshot.Columns[I].Width<>Expected.Columns[I].Width) then Exit;
  for I:=0 to High(Expected.Rows) do begin
    if not Actual.Snapshot.Rows[I].Key.Matches(Expected.Rows[I].Key) then Exit;
    for J:=0 to High(Expected.Rows[I].Cells) do if Actual.Snapshot.Rows[I].Cells[J]<>Expected.Rows[I].Cells[J] then Exit
  end;
  FSettled:=False;FSettledStamp:=Default(TRuneHeaderStamp);Result:=True
end;
function TNeutralOwner.Retire(const Previous:TRuneHeaderStamp):Boolean;
begin
  Result:=(FForm<>nil) and Previous.Valid and ((FSettled and FSettledStamp.Matches(Previous)) or
    (not FSettled and FState.Stamp.Matches(Previous)));
  if Result then begin FForm.FTable.InputAllowed:=False;FForm.FTable.InvalidateReceipts;FSettled:=False;FSettledStamp:=Default(TRuneHeaderStamp) end
end;
procedure RunAllPure(Report:TStrings);
begin
  PureModelChecks:=RunRuneHeaderModelFixtureTests(Report);
  if PureModelChecks<>75 then Fail('neutral exact model selfchecks');
  PurePaneChecks:=RunRuneHeaderCompanionPaneSelfTests;
  if PurePaneChecks<>24 then Fail('neutral exact pane selfchecks');
  PureEditChecks:=RunRuneHeaderCompanionEditDecoderSelfTests;
  if PureEditChecks<>17 then Fail('neutral exact edit decoder selfchecks');
  if Report<>nil then begin
    Report.Add('PASS model total '+IntToStr(PureModelChecks));
    Report.Add('PASS pane pure '+IntToStr(PurePaneChecks));
    Report.Add('PASS edit decoder '+IntToStr(PureEditChecks))
  end
end;
procedure RunPureMode(const FileName:string);
var Report:TStringList;P:string;
begin
  // Explicit isolated report target, not a bridge or any existing file.
  P:=ExpandFileName(FileName);
  if (ExtractFileDrive(FileName)='') or FileExists(P) or DirectoryExists(P) or
    not DirectoryExists(ExtractFileDir(P)) then begin ExitCode:=2;Exit end;
  Report:=TStringList.Create;
  try
    try
      if (RuneBridgeLoadedPath<>'') or (GetModuleHandle('rune_bridge.dll')<>0) then Fail('pure initial bridge already loaded');
      RunAllPure(Report);
      if (RuneBridgeLoadedPath<>'') or (GetModuleHandle('rune_bridge.dll')<>0) then Fail('pure unexpectedly loaded bridge');
      Report.Add('PURE no bridge loaded, no form created, no source native input')
    except on E:Exception do begin Report.Add('FAIL '+E.ClassName+': '+E.Message);ExitCode:=1 end end;
    Report.SaveToFile(P,TEncoding.UTF8)
  finally Report.Free end
end;
var Form:THeaderForm;Lib:string;
begin
  if (ParamCount=2) and (ParamStr(1)='--pure-selftest') then RunPureMode(ParamStr(2))
  else begin
  RunAllPure(nil);
  // Explicit matched binary supplied by test runner/user; no default or sibling fallback.
  if (ParamCount<>1) or (ExtractFileDrive(ParamStr(1))='') then Fail('expected exact absolute Rune bridge path');
  Lib:=ExpandFileName(ParamStr(1));if not FileExists(Lib) then Fail('bridge missing');
  LoadBridgeLib(Lib);
  if not SameText(ExpandFileName(RuneBridgeLoadedPath),Lib) then Fail('wrong loaded bridge');
  Application.Initialize;
  Application.MainFormOnTaskbar:=True;
  Application.CreateForm(THeaderForm,Form);
  Application.Run;
  // Only after actual accepted main loop exit. A failed release retains the
  // disarmed enclosing owner; exact remaining cleanup requires explicit Retry.
  while not Form.PrepareClose do
    MessageBox(0,'Exact cleanup is still owed. Leave this dialog open to retain the disarmed owner. OK retries cleanup only.',
      'Rune neutral owner cleanup',MB_OK or MB_ICONWARNING);
  FreeAndNil(Form)
  end
end.
