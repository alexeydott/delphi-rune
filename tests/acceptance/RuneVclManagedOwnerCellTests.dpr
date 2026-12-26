// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneVclManagedOwnerCellTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses Winapi.Windows, Winapi.Messages, Winapi.CommCtrl, System.Classes, System.SysUtils, System.Types,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls,
  RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel,
  RuneTableCellController, RuneEmbeddedVcl, RuneControllerVcl, RuneControllerBinding,
  RuneRibbon, RuneManagedMenus
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

const
  Tree = '{"kind":"form","name":"root","w":560,"h":432,"children":['+
    '{"kind":"ribbon","name":"Ribbon","x":0,"y":0,"w":560,"h":132},'+
    '{"kind":"table","name":"cells","x":0,"y":132,"w":560,"h":257,"data_nav":{"empty_view":true}},'+
    '{"kind":"button","name":"stock","x":8,"y":396,"w":130,"h":30,"text":"Stock action"}]}';
  RibbonXml='<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="tools" label="Tools">'+
    '<menu id="rootmenu" label="Checked menu" keytip="M" size="large"/></group></tab></tabs></ribbon></customUI>';
type
  TProvider = class(TRuneTableCellProvider)
  public
    Doc: TRuneHostController;
    Table: TRuneTableCellController;
    SourceEpoch, LastSerial: UInt64;
    Selections, Presses, Doubles, Enters, Copies, Accepts: Integer;
    LastCell, LastAction: string;
    Mode: Integer;
    function Accept(const Proposal:TRuneTableCellProposal;const Current:TRuneTableCellState):Boolean;override;
    procedure Deliver(Command:TRuneTableCellCommand;const Current:TRuneTableCellState);override;
  end;

  TMenuProvider = class(TRuneManagedMenuProvider)
  public
    Doc:TRuneHostController;
    Requests,Opens,Closes,Actions,Commits,Legacy:Integer;
    SourceRevision,LastTicket:UInt64;
    Checked:Boolean;
    function AcceptOffer(const Offer:TRuneManagedMenuOffer):Boolean;override;
    function Deliver(const Offer:TRuneManagedMenuOffer;out Reply:TRuneManagedMenuReply):Boolean;override;
    procedure LegacyAction(const Event:TRuneRibbonEvent);
  end;

  TStrictFixtureSlot = class(TRuneVclHost)
  private FFocusHook:TNotifyEvent;
  protected
    procedure WMSetFocus(var Message:TWMSetFocus);message WM_SETFOCUS;
  public
    property FocusHook:TNotifyEvent read FFocusHook write FFocusHook;
    procedure ObserveClosedMenuDraws;
    function ExactClosedMenuDraw(const S:TRuneEmbedPopupSnapshotV1):Boolean;
  end;

  TFixture = class(TForm)
  private
    FDoc: TRuneHostController;
    FCells: TRuneTableCellController;
    FProvider: TProvider;
    FSlot: TStrictFixtureSlot;
    FNativeButton:TButton;
    FBinding: TRuneVclBinding;
    FTimer: TTimer;
    FStatus: TLabel;
    FStock, FNative, FQueued, FRejected, FFallback, FDelivered, FErrors: Integer;
    FLastOutcome, FLastError: string;
    FDrainAllowed,FStealCapture:Boolean;
    FRebinds,FNativeDowns,FNativeDoubles,FNativeUps:Integer;
    FTraceChild:HWND;
    FMenus:TRuneManagedMenus;
    FMenuProvider:TMenuProvider;
    FMenuWake,FGeometryEnabled:Boolean;
    FMenuRetiring,FMenuReleased,FMenuReleaseFrameRequested,FMenuClosePending,FMenuRearmPending,FMenuVirginRelease:Boolean;
    FMenuReleaseSession,FMenuReleaseAttachment:UInt64;
    FMenuReleaseGeneration:Cardinal;
    FMenuReleaseWnd:HWND;
    FRunTimer:TTimer;
    FChecks:Integer;
    FLastInput:DWORD;
    procedure MenuWake(Sender:TObject);
    procedure StartManualMenuTransport;
    function CurrentClosedMenuFrame(RequireDraw:Boolean=True):Boolean;
    function ExactMenuReleaseScope:Boolean;
    function ReleaseSettledMenuTransport:Boolean;
    procedure MenuCloseVote(Sender:TObject;var CanClose:Boolean);
    function MenuPresented(const Offer:TRuneManagedMenuOffer):Boolean;
    procedure RunTimer(Sender:TObject);
    procedure RunCross;
    procedure Pump;
    procedure Check(Value:Boolean;const Detail:string);
    procedure RememberInput;
    function QuietInput:Boolean;
    procedure Tap(X,Y:Integer);
    procedure KeyTap(Key:Word);
    procedure WaitPresses(N:Integer);
    procedure WaitDouble(N:Integer);
    procedure CheckExactCell(const S:TRuneTableCellState);
    function WaitMenu(N:Integer):TRuneEmbedPopupSnapshotV1;
    procedure WaitMenuClosed(N:Integer);
    procedure Witness(const Phase:string);
    procedure AttachTrace;
    procedure DetachTrace;
    class function TraceWindow(Wnd:HWND;Msg:UINT;W:WPARAM;L:LPARAM;Id:UINT_PTR;Data:DWORD_PTR):LRESULT;stdcall;static;
    procedure Drain(Sender:TObject);
    procedure CellEvent(Sender:TObject; const Event:TRuneHostEvent);
    procedure StockEvent(Sender:TObject; const Event:TRuneHostEvent);
    procedure Fallback(Sender:TObject; const Event:TRuneHostEvent);
    procedure NativeClick(Sender:TObject);
    procedure SurfaceError(Sender:TObject; const Detail:string);
    function GetReady:Boolean;
    function GetCounters:string;
    function GetState:string;
    function GetMode:Integer;
    procedure SetMode(Value:Integer);
    procedure ReplacePage(Sender:TObject);
    procedure StealOnFocus(Sender:TObject);
    procedure SetStealCapture(Value:Boolean);
    function GetForeignCapture:Boolean;
    function GetFalse:Boolean;
    procedure SetFarAnchor(Value:Boolean);
    procedure SetNearAnchor(Value:Boolean);
    procedure SetRebind(Value:Boolean);
    function GetBinding:string;
    function Px(Dips:Integer):Integer;
  published
    property DiagnosticReady:Boolean read GetReady;
    property DiagnosticCounters:string read GetCounters;
    property DiagnosticState:string read GetState;
    property DiagnosticMode:Integer read GetMode write SetMode;
    property DiagnosticDrainAllowed:Boolean read FDrainAllowed write FDrainAllowed;
    property DiagnosticStealCapture:Boolean read FStealCapture write SetStealCapture;
    property DiagnosticForeignCapture:Boolean read GetForeignCapture;
    property DiagnosticFarAnchor:Boolean read GetFalse write SetFarAnchor;
    property DiagnosticNearAnchor:Boolean read GetFalse write SetNearAnchor;
    property DiagnosticRebind:Boolean read GetFalse write SetRebind;
    property DiagnosticBinding:string read GetBinding;
    property DiagnosticNativeDowns:Integer read FNativeDowns;
    property DiagnosticNativeDoubles:Integer read FNativeDoubles;
    property DiagnosticNativeUps:Integer read FNativeUps;
    property DiagnosticOutcome:string read FLastOutcome;
    property DiagnosticError:string read FLastError;
  public
    constructor Create(AOwner:TComponent);override;
    procedure BeforeDestruction;override;
    destructor Destroy;override;
  end;

function FirstData(Epoch:UInt64):TRuneTableSnapshot;
var I:Integer;
begin
  Result:=Default(TRuneTableSnapshot);
  SetLength(Result.Columns,4);
  Result.Columns[0]:=TRuneTableColumn.Make(TRuneTableKey.Text('title'),'Name',150,False);
  Result.Columns[1]:=TRuneTableColumn.Make(TRuneTableKey.Text('code'),'Code',230,False);
  Result.Columns[2]:=TRuneTableColumn.Make(TRuneTableKey.Text('detail'),'Detail',300,False);
  Result.Columns[3]:=TRuneTableColumn.Make(TRuneTableKey.Text('tail'),'Tail',230,False);
  SetLength(Result.Rows,64);
  for I:=0 to High(Result.Rows) do
    Result.Rows[I]:=TRuneTableRow.Make(TRuneTableKey.Signed(9007199254740993+I),
      ['Item '+IntToStr(I),'Code '+IntToStr(I),'Page '+UIntToStr(Epoch)+' / '+IntToStr(I),'Tail '+IntToStr(I)]);
  Result.Selection:=TRuneTableSelection.Clear;
  Result.Sort:=TRuneTableSort.None
end;

function TProvider.Accept(const Proposal:TRuneTableCellProposal;const Current:TRuneTableCellState):Boolean;
var G,R:UInt64;A:TRuneTableActiveCell;
begin
  if RuneHostCallbackActive or not Doc.CallbackActive then
    raise Exception.Create('Owner validation is not in a claimed deferred turn');
  Inc(Accepts);
  Result:=(Mode<>1) and Proposal.Stamp.Matches(Current.Stamp) and
    (Proposal.Stamp.SourceEpoch=SourceEpoch) and (Proposal.Serial>LastSerial) and
    (Current.Data.RowIndex(Proposal.Cell.RowKey)>=0) and
    (Current.Data.ColumnIndex(Proposal.Cell.ColumnKey)>=0);
  if Result and (Mode=4) then
  begin
    // An adversarial predicate mutates the raw source selection, which must
    // invalidate the claimed stamp before any source action is invoked.
    A:=TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(Current.Data.Rows[1].Key,Current.Data.Columns[2].Key));
    if Current.Active.Present and A.Cell.Matches(Current.Active.Cell) then
      A:=TRuneTableActiveCell.None;
    Doc.PatchTableCellJson('cells',RuneTableCellSelectJson(Current.Stamp.Version,A),G,R)
  end;
  if Result and (Mode=5) then
  begin
    try Table.Free;raise Exception.Create('Active controller disposal was accepted')
    except on ERuneBridgeBusyError do ;end;
  end;
  if Result and (Mode=6) then begin Table.InvalidateReceipts;Application.ProcessMessages end
end;

procedure TProvider.Deliver(Command:TRuneTableCellCommand;const Current:TRuneTableCellState);
var P:TRuneTableCellProposal;
begin
  P:=Command.Proposal;
  if RuneHostCallbackActive or not Doc.CallbackActive or (P.Serial<=LastSerial) then
    raise Exception.Create('Source action is reentrant or replayed');
  LastSerial:=P.Serial;
  LastCell:=P.Cell.RowKey.Wire+'/'+P.Cell.ColumnKey.Wire;
  LastAction:=IntToStr(Ord(P.Action)+1);
  case P.Action of
    rtcSelectCell:Inc(Selections);
    rtcPress:Inc(Presses);
    rtcActivateDouble:Inc(Doubles);
    rtcActivateEnter:Inc(Enters);
    rtcCopy:Inc(Copies); // authorization receipt only; never touch system clipboard in fixture
  end;
  if Mode=2 then raise Exception.Create('Source effect outcome intentionally unmarked');
  Command.MarkSourceCommitted;
  if Mode=3 then
  begin
    // Legitimate modal/source retirement; a nested drain must remain inert.
    Table.InvalidateReceipts;
    Application.ProcessMessages;
  end;
  if P.Action in [rtcSelectCell,rtcPress] then Command.AcceptSelection
  else Command.AcknowledgeCommand
end;

function TMenuProvider.AcceptOffer(const Offer:TRuneManagedMenuOffer):Boolean;
begin
  if RuneHostCallbackActive then raise Exception.Create('Managed predicate inside native callback');
  Result:=(Offer.Mount='Ribbon') and (Offer.Profile=rmpPersistentChecked) and
    (Offer.Provider=77) and (Offer.Ticket>LastTicket) and (Length(Offer.Path)=1) and
    (Offer.Path[0]='rootmenu');
end;

function TMenuProvider.Deliver(const Offer:TRuneManagedMenuOffer;out Reply:TRuneManagedMenuReply):Boolean;
var Flag:string;
  procedure CheckSelection;
  begin
    if (Offer.SourceRevision<>SourceRevision) or (Length(Offer.CheckedState)<>1) or
      (Offer.CheckedState[0].Id<>'check') or (Offer.CheckedState[0].Pressed<>Checked) then
      raise Exception.Create('Exact checked source readback mismatch')
  end;
begin
  Reply:=Default(TRuneManagedMenuReply);
  if RuneHostCallbackActive or not Doc.CallbackActive or (Offer.Ticket<=LastTicket) then raise Exception.Create('Managed callback replay/reentry');
  LastTicket:=Offer.Ticket;
  case Offer.Kind of
    rmmRequested:
      begin
        Inc(Requests);Inc(SourceRevision);
        if Checked then Flag:='true' else Flag:='false';
        Reply.ContentsXml:='<menuContents sourceRevision="'+UIntToStr(SourceRevision)+'"><toggleButton id="check" label="Checkable" pressed="'+Flag+'"/></menuContents>';
      end;
    rmmOpened:
      begin
        CheckSelection;
        if not Offer.Presented or not Offer.HasNativeWitness then raise Exception.Create('Missing actual full-child menu presentation');
        Inc(Opens);
      end;
    rmmAction:
      begin
        CheckSelection;
        if (Offer.Leaf<>'check') or not Offer.HasPressed or (Offer.Pressed=Checked) then raise Exception.Create('Wrong checked action');
        Checked:=Offer.Pressed;Inc(Actions);Inc(SourceRevision);
        Reply.SelectionRevision:=SourceRevision;
        SetLength(Reply.Selection,1);Reply.Selection[0].Id:='check';Reply.Selection[0].Pressed:=Checked;
      end;
    rmmClosed:
      begin
        CheckSelection;
        if not Offer.Presented then raise Exception.Create('Unpresented actual menu close');
        Inc(Closes);
        if Offer.Commit then Inc(Commits);
      end;
  end;
  Result:=True
end;

procedure TMenuProvider.LegacyAction(const Event:TRuneRibbonEvent);
begin
  if Event.Id<>'home' then Inc(Legacy)
end;

procedure TStrictFixtureSlot.WMSetFocus(var Message:TWMSetFocus);
begin
  inherited;
  if Assigned(FFocusHook) then FFocusHook(Self)
end;
procedure TStrictFixtureSlot.ObserveClosedMenuDraws;
begin WatchClosedPopupDraws(True) end;
function TStrictFixtureSlot.ExactClosedMenuDraw(const S:TRuneEmbedPopupSnapshotV1):Boolean;
begin Result:=MatchesClosedPopupDraw(S)end;

function TFixture.Px(Dips:Integer):Integer;
var Dpi:Cardinal;
begin
  Dpi:=CurrentPPI;
  if HandleAllocated then Dpi:=GetDpiForWindow(Handle);
  if Dpi=0 then raise Exception.Create('Fixture window DPI is unavailable');
  Result:=MulDiv(Dips,Dpi,96)
end;

constructor TFixture.Create(AOwner:TComponent);
var Data:TRuneTableSnapshot;V:TRuneTableVersion;Caps:TRuneTableCellCapabilities;
  Panel:TPanel;B:TButton;S:TRuneRibbonSnapshot;D:TRuneManagedMenuDeclarations;
begin
  inherited CreateNew(AOwner);
  Name:='ManagedOwnerCellFixture';Caption:='Rune managed owner-cell boundary fixture';
  // VCL may realize the root on the first ClientWidth assignment. Establish
  // the actual monitor DPI before applying either authored logical dimension.
  Position:=poScreenCenter;HandleNeeded;
  ClientWidth:=Px(560);ClientHeight:=Px(482);
  Panel:=TPanel.Create(Self);Panel.Parent:=Self;Panel.Align:=alBottom;Panel.Height:=Px(50);
  B:=TButton.Create(Self);B.Name:='NativeStock';B.Parent:=Panel;B.SetBounds(Px(8),Px(6),Px(96),Px(28));B.Caption:='Native sibling';B.OnClick:=NativeClick;FNativeButton:=B;
  B:=TButton.Create(Self);B.Name:='ReplacePage';B.Parent:=Panel;B.SetBounds(Px(110),Px(6),Px(100),Px(28));B.Caption:='Replace page';B.OnClick:=ReplacePage;
  FStatus:=TLabel.Create(Self);FStatus.Parent:=Panel;FStatus.SetBounds(Px(220),Px(6),Px(330),Px(35));FStatus.Caption:='Waiting';
  FSlot:=TStrictFixtureSlot.Create(Self);FSlot.FocusHook:=StealOnFocus;FSlot.Name:='RuneSurface';FSlot.Parent:=Self;FSlot.Align:=alClient;FSlot.TabStop:=True;FSlot.OnSurfaceError:=SurfaceError;
  FDoc:=TRuneHostController.Create(Self);FDoc.LoadTree(Tree);
  FDoc.Ribbon('Ribbon').LoadXml(RibbonXml);
  FMenuProvider:=TMenuProvider.Create(Self);FMenuProvider.Doc:=FDoc;
  FDoc.Ribbon('Ribbon').OnAction:=FMenuProvider.LegacyAction;
  FMenus:=FDoc.ManagedMenus('Ribbon',FMenuProvider);
  StartManualMenuTransport;
  SetLength(D,1);D[0].Id:='rootmenu';D[0].Provider:=77;D[0].Profile:=rmpPersistentChecked;
  S:=FDoc.Ribbon('Ribbon').ReadState;FMenus.RegisterAt(S.Generation,S.Revision,D);
  FProvider:=TProvider.Create(Self);FProvider.Doc:=FDoc;FProvider.SourceEpoch:=1;
  FCells:=TRuneTableCellController.Create(Self);FProvider.Table:=FCells;FCells.Attach(FDoc,'cells',FProvider);
  Data:=FirstData(1);
  FDoc.PatchTableJson('cells',RuneTableInstallJson(Data),V.Generation,V.Revision);
  Caps:=TRuneTableCellCapabilities.ReadOnlyPress;Caps.DoubleClick:=True;Caps.Enter:=True;Caps.CopyCell:=True;
  FCells.Enable(V,1,Caps,TRuneTableActiveCell.None);
  FDoc.RegisterHandler('cells','table_cell_proposal',CellEvent);
  FDoc.RegisterHandler('stock','press',StockEvent);
  FDoc.OnControlEvent:=Fallback;
  FBinding:=BindRuneVcl(FDoc,FSlot);
  FSlot.ObserveClosedMenuDraws;
  AttachTrace;
  OnCloseQuery:=MenuCloseVote;
  FDrainAllowed:=True;FTimer:=TTimer.Create(Self);FTimer.Interval:=15;FTimer.OnTimer:=Drain;FTimer.Enabled:=True;
  FRunTimer:=TTimer.Create(Self);FRunTimer.Interval:=500;FRunTimer.OnTimer:=RunTimer;
  FRunTimer.Enabled:=FindCmdLineSwitch('self-test');
end;

procedure TFixture.BeforeDestruction;
begin
  // Veto before inherited destruction while the original native slot and
  // transport are still owned. Never clear callbacks after a detached actor.
  if not ReleaseSettledMenuTransport then
    raise ERuneBridgeBusyError.CreateStatus('release manual managed fixture',RUNE_BUSY);
  inherited;
end;

destructor TFixture.Destroy;
begin
  if FTimer<>nil then FTimer.Enabled:=False;
  if FRunTimer<>nil then FRunTimer.Enabled:=False;
  // Exact paired terminal transport was released before destruction.
  SetStealCapture(False);
  DetachTrace;
  if FCells<>nil then FCells.Detach;
  FreeAndNil(FCells);
  if FBinding<>nil then FBinding.Close;
  FreeAndNil(FBinding);
  if FDoc<>nil then FDoc.Close;
  inherited
end;

procedure TFixture.CellEvent(Sender:TObject;const Event:TRuneHostEvent);
begin
  case FCells.CaptureEvent(Event) of
    rpdHandled:Inc(FQueued);
    rpdRejected:Inc(FRejected);
  else raise Exception.Create('Exact owner-cell route unexpectedly unclaimed')
  end
end;

procedure TFixture.StockEvent(Sender:TObject;const Event:TRuneHostEvent);
begin Inc(FStock) end;
procedure TFixture.Fallback(Sender:TObject;const Event:TRuneHostEvent);
begin Inc(FFallback) end;
procedure TFixture.NativeClick(Sender:TObject);
begin Inc(FNative) end;
procedure TFixture.SurfaceError(Sender:TObject;const Detail:string);
begin Inc(FErrors);FLastError:=Detail end;

procedure TFixture.Drain(Sender:TObject);
var O:TRuneTableCellOutcome;R:TRuneTableCellDrainResult;
begin
  if FCells.Active or FDoc.CallbackActive or FSlot.CallbackActive or not FDrainAllowed then Exit;
  if not FGeometryEnabled and (FSlot.Session<>nil) and FSlot.HasDrawnCurrentSurface then
  begin
    FSlot.ObserveClosedMenuDraws;
    FSlot.Session.EnablePopupGeometry(True);FGeometryEnabled:=True;FSlot.RequestFrame
  end;
  if FMenuRetiring then
  begin
    if not FMenuReleased and FMenuWake and not FMenus.Active then
      FMenuWake:=FMenus.DrainOne<>rmdIdle;
    if FMenuClosePending and ReleaseSettledMenuTransport then
    begin
      FMenuClosePending:=False;
      PostMessage(Handle,WM_CLOSE,0,0); // one later ordinary vote after exact settlement
    end;
    Exit
  end;
  if FMenuRearmPending then
  begin
    if not CurrentClosedMenuFrame then Exit;
    FMenuRearmPending:=False;FSlot.Enabled:=True
  end;
  if FMenuWake and not FMenus.Active then
  begin
    FMenuWake:=FMenus.DrainOne<>rmdIdle;
  end;
  try
    R:=FCells.DispatchPending(O);
    if R in [rtcdDelivered,rtcdRejected] then
    begin
      if R=rtcdDelivered then Inc(FDelivered);
      FLastOutcome:=Format('%d/%d/%d',[Ord(O.Terminal),Ord(O.SourceStatus),Ord(O.ViewStatus)]);
    end;
  except
    on E:ERuneTableCellCommandError do
    begin
      Inc(FErrors);FLastError:=E.Message;O:=E.Outcome;
      FLastOutcome:=Format('%d/%d/%d',[Ord(O.Terminal),Ord(O.SourceStatus),Ord(O.ViewStatus)])
    end;
    on E:Exception do begin Inc(FErrors);FLastError:=E.Message end
  end;
  FStatus.Caption:=Format('Press %d   Double %d   Enter %d   Copy %d',[FProvider.Presses,FProvider.Doubles,FProvider.Enters,FProvider.Copies])
end;

procedure TFixture.StealOnFocus(Sender:TObject);
begin
  if FStealCapture and (FNativeButton<>nil) then Winapi.Windows.SetCapture(FNativeButton.Handle)
end;
procedure TFixture.SetStealCapture(Value:Boolean);
begin
  FStealCapture:=Value;
  if not Value and (FNativeButton<>nil) and (GetCapture=FNativeButton.Handle) then ReleaseCapture
end;
function TFixture.GetForeignCapture:Boolean;
begin Result:=(FNativeButton<>nil) and (GetCapture=FNativeButton.Handle) end;
function TFixture.GetFalse:Boolean;
begin Result:=False end;
procedure TFixture.SetFarAnchor(Value:Boolean);
var S:TRuneTableCellState;A:TRuneTableActiveCell;
begin
  if not Value then Exit;
  S:=FCells.ReadState;
  A:=TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(S.Data.Rows[High(S.Data.Rows)].Key,S.Data.Columns[High(S.Data.Columns)].Key));
  FCells.SelectAt(S.Stamp.Version,A)
end;
class function TFixture.TraceWindow(Wnd:HWND;Msg:UINT;W:WPARAM;L:LPARAM;Id:UINT_PTR;Data:DWORD_PTR):LRESULT;
var F:TFixture;
begin
  F:=TFixture(Pointer(Data));
  if F<>nil then case Msg of
    WM_LBUTTONDOWN:Inc(F.FNativeDowns);
    WM_LBUTTONDBLCLK:Inc(F.FNativeDoubles);
    WM_LBUTTONUP:Inc(F.FNativeUps);
  end;
  Result:=DefSubclassProc(Wnd,Msg,W,L)
end;
procedure TFixture.AttachTrace;
begin
  FTraceChild:=FSlot.Handle;
  if not SetWindowSubclass(FTraceChild,@TraceWindow,UINT_PTR(Self),DWORD_PTR(Self)) then
    raise Exception.Create('Failed to attach nonmutating fixture native message witness')
end;
procedure TFixture.DetachTrace;
begin
  if (FTraceChild<>0) and IsWindow(FTraceChild) then RemoveWindowSubclass(FTraceChild,@TraceWindow,UINT_PTR(Self));
  FTraceChild:=0
end;
procedure TFixture.SetNearAnchor(Value:Boolean);
var S:TRuneTableCellState;A:TRuneTableActiveCell;
begin
  if not Value then Exit;
  S:=FCells.ReadState;
  A:=TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(S.Data.Rows[0].Key,S.Data.Columns[0].Key));
  FCells.SelectAt(S.Stamp.Version,A)
end;
procedure TFixture.SetRebind(Value:Boolean);
var S:TRuneRibbonSnapshot;D:TRuneManagedMenuDeclarations;
begin
  if not Value then Exit;
  if not ReleaseSettledMenuTransport then
    raise ERuneBridgeBusyError.CreateStatus('rebind manual managed fixture',RUNE_BUSY);
  FCells.InvalidateReceipts;
  DetachTrace;
  FBinding.Close;FreeAndNil(FBinding);
  FBinding:=BindRuneVcl(FDoc,FSlot);AttachTrace;Inc(FRebinds);
  FSlot.ObserveClosedMenuDraws;
  FGeometryEnabled:=False;
  StartManualMenuTransport;
  S:=FDoc.Ribbon('Ribbon').ReadState;
  SetLength(D,1);D[0].Id:='rootmenu';D[0].Provider:=77;D[0].Profile:=rmpPersistentChecked;
  FMenus.RegisterAt(S.Generation,S.Revision,D);
  FMenuRearmPending:=True // actual new closed Drawn, then normal input rearm
end;
function TFixture.GetBinding:string;
begin
  Result:='hwnd='+UIntToStr(NativeUInt(FSlot.Handle))+' rebinds='+IntToStr(FRebinds);
  if FSlot.Session<>nil then Result:=Result+' session='+UIntToStr(FSlot.Session.SessionId)+' generation='+UIntToStr(FSlot.Session.Generation)
end;

procedure TFixture.ReplacePage(Sender:TObject);
var S:TRuneTableCellState;
begin
  S:=FCells.ReadState;Inc(FProvider.SourceEpoch);
  FCells.ReplaceAt(S.Stamp.Version,FProvider.SourceEpoch,FirstData(FProvider.SourceEpoch),TRuneTableActiveCell.None)
end;

function TFixture.GetReady:Boolean;
begin Result:=(FSlot<>nil) and FSlot.Enabled and not FMenuRearmPending and FSlot.HasDrawnCurrentSurface and (FErrors=0) end;
function TFixture.GetCounters:string;
begin
  Result:=Format('queued=%d rejected=%d delivered=%d accepts=%d select=%d press=%d double=%d enter=%d copy=%d stock=%d native=%d fallback=%d errors=%d last=%s action=%s',
    [FQueued,FRejected,FDelivered,FProvider.Accepts,FProvider.Selections,FProvider.Presses,FProvider.Doubles,FProvider.Enters,FProvider.Copies,FStock,FNative,FFallback,FErrors,FProvider.LastCell,FProvider.LastAction])
end;
function TFixture.GetState:string;
var S:TRuneTableCellState;
begin
  S:=FCells.ReadState;
  Result:=Format('rev=%s data=%s scope=%s geometry=%s attach=%s focus=%s source=%s interactive=%d presented=%d busy=%d pending=%s',
    [UIntToStr(S.Stamp.Version.Revision),UIntToStr(S.Stamp.DataEpoch),UIntToStr(S.Stamp.ScopeEpoch),UIntToStr(S.Stamp.GeometryEpoch),UIntToStr(S.Stamp.Attachment),UIntToStr(S.Stamp.FocusEpoch),UIntToStr(S.Stamp.SourceEpoch),Ord(S.Interactive),Ord(S.Presented),Ord(S.Busy),UIntToStr(S.PendingSerial)]);
  if S.Active.Present then Result:=Result+' active='+S.Active.Cell.RowKey.Wire+'/'+S.Active.Cell.ColumnKey.Wire
end;
function TFixture.GetMode:Integer;
begin Result:=FProvider.Mode end;
procedure TFixture.SetMode(Value:Integer);
begin if (Value<0) or (Value>6) then raise Exception.Create('Invalid fixture mode');FProvider.Mode:=Value end;

procedure TFixture.StartManualMenuTransport;
begin
  FMenus.StartTransport;
  FMenuRetiring:=False;FMenuReleased:=False;FMenuReleaseFrameRequested:=False;FMenuVirginRelease:=False;
  FMenuReleaseSession:=0;FMenuReleaseAttachment:=0;FMenuReleaseGeneration:=0;FMenuReleaseWnd:=0;
  FMenuWake:=False;
  FMenus.OnWake:=MenuWake;FMenus.PresentationCheck:=MenuPresented
end;

function TFixture.CurrentClosedMenuFrame(RequireDraw:Boolean):Boolean;
var S:TRuneEmbedPopupSnapshotV1;R:TRect;Dpi:Cardinal;
begin
  Result:=False;
  if (FSlot=nil)or(FSlot.Session=nil)or not FSlot.HandleAllocated or
    not FSlot.Showing or not FSlot.HasDrawnCurrentSurface or FSlot.CallbackActive or
    (FDoc=nil)or FDoc.CallbackActive or RuneHostCallbackActive or
    not IsWindowVisible(FSlot.Handle)or (GetAncestor(FSlot.Handle,GA_ROOT)<>Handle)or
    not Winapi.Windows.GetClientRect(FSlot.Handle,R)then Exit;
  Dpi:=GetDpiForWindow(FSlot.Handle);
  if (Dpi=0)or(GetDpiForWindow(Handle)<>Dpi)or(R.Left<>0)or(R.Top<>0)or
    (R.Right<=0)or(R.Bottom<=0)then Exit;
  S:=FSlot.Session.ReadPopupGeometry;
  // This fixture is the actual full rectangular Rune host, not a masked
  // Ribbon strip. Require the closed geometry observed on its actual DREW.
  Result:=(S.Status=RUNE_EMBED_POPUP_CLOSED)and(S.Popup=0)and(S.RectCount=0)and
    (S.Session=FSlot.Session.SessionId)and(S.Generation=FSlot.Session.Generation)and
    (S.Viewport<>0)and(S.Frame<>0)and(S.WidthPx=Cardinal(R.Right))and
    (S.HeightPx=Cardinal(R.Bottom))and(Abs(S.Scale-Dpi/96.0)<=0.0001)and
    (not RequireDraw or FSlot.ExactClosedMenuDraw(S))
end;

function TFixture.ExactMenuReleaseScope:Boolean;
begin
  Result:=FMenuRetiring and not FMenuReleased and(FDoc<>nil)and FDoc.Attached and
    (FMenus<>nil)and(FMenuProvider<>nil)and(FMenus.Provider=FMenuProvider)and
    (FSlot<>nil)and(FSlot.Session<>nil)and FSlot.HandleAllocated and
    (FSlot.Handle=FMenuReleaseWnd)and(FSlot.Session.SessionId=FMenuReleaseSession)and
    (FSlot.Session.Generation=FMenuReleaseGeneration)and
    (FSlot.AttachmentSerial=FMenuReleaseAttachment)
end;

function TFixture.ReleaseSettledMenuTransport:Boolean;
begin
  Result:=False;
  if (FMenus=nil)or FMenuReleased then Exit(True);
  if (FDoc=nil)or(FMenuProvider=nil)or(FMenus.Provider<>FMenuProvider)or
    FMenus.Active or FDoc.CallbackActive or(FMenus.OutstandingCloses<>0)or
    not FMenus.NoPendingOffer then Exit;
  if not FMenuRetiring then
  begin
    FMenuVirginRelease:=not FMenus.HasServedRequest;
    if (FSlot=nil)or(FSlot.Session=nil)then
    begin
      // A virgin unbound fixture never had a drawable or earned close.
      if not FMenuVirginRelease then Exit;
      FMenuRetiring:=True;
      FMenus.BeginTerminalDrain(MenuPresented,nil)
    end
    else
    begin
      // A logical Closed can start disarming, never authorize detachment.
      // The later exact at-DREW comparison remains mandatory.
      if not FMenuVirginRelease and not CurrentClosedMenuFrame(False)then Exit;
      FMenuReleaseWnd:=FSlot.Handle;FMenuReleaseSession:=FSlot.Session.SessionId;
      FMenuReleaseGeneration:=FSlot.Session.Generation;FMenuReleaseAttachment:=FSlot.AttachmentSerial;
      FMenuRetiring:=True;
      FMenus.BeginTerminalDrain(MenuPresented,ExactMenuReleaseScope);
      FSlot.Enabled:=False // no new input; full surface stays drawable
    end
  end;
  if FMenuReleaseSession<>0 then
  begin
    if not ExactMenuReleaseScope or FSlot.Enabled then Exit;
    if not FMenuVirginRelease and not CurrentClosedMenuFrame then
    begin
      if not FMenuReleaseFrameRequested then
      begin FMenuReleaseFrameRequested:=True;FSlot.RequestFrame end;
      Exit
    end
  end;
  if (FMenus.OutstandingCloses<>0)or not FMenus.NoPendingOffer or
    (FMenuVirginRelease and FMenus.HasServedRequest)then Exit;
  FMenus.ReleaseTransport(MenuWake,MenuPresented);
  Result:=not Assigned(FMenus.OnWake)and not Assigned(FMenus.PresentationCheck);
  if Result then begin FMenuReleased:=True;FMenuWake:=False end
end;

procedure TFixture.MenuCloseVote(Sender:TObject;var CanClose:Boolean);
begin
  if not CanClose then Exit;
  CanClose:=ReleaseSettledMenuTransport;
  if not CanClose and FMenuRetiring then FMenuClosePending:=True
end;

procedure TFixture.MenuWake(Sender:TObject);
begin
  FMenuWake:=True
end;

function TFixture.MenuPresented(const Offer:TRuneManagedMenuOffer):Boolean;
var S:TRuneEmbedPopupSnapshotV1;R:TRect;P:TPoint;
begin
  Result:=False;
  if (FSlot.Session=nil) or not FSlot.HasDrawnCurrentSurface or not FSlot.Visible or
    not FSlot.Enabled or not Offer.HasNativeWitness then Exit;
  S:=FSlot.Session.ReadPopupGeometry;
  if (S.Status<>RUNE_EMBED_POPUP_PRESENTED) or (S.Session<>Offer.NativeSession) or
    (S.Generation<>Offer.NativeBinding) or (S.Viewport<>Offer.NativeViewport) or
    (S.Popup<>Offer.NativePopup) or (S.Frame<Offer.NativeFrame) or (S.RectCount<>1) then Exit;
  if not Winapi.Windows.GetClientRect(FSlot.Handle,R) then Exit;
  if (S.Rects[0].Right>Cardinal(R.Right)) or (S.Rects[0].Bottom>Cardinal(R.Bottom)) then Exit;
  P:=Point((S.Rects[0].Left+S.Rects[0].Right) div 2,(S.Rects[0].Top+S.Rects[0].Bottom) div 2);
  Result:=Winapi.Windows.ClientToScreen(FSlot.Handle,P) and (WindowFromPoint(P)=FSlot.Handle);
end;

procedure TFixture.Check(Value:Boolean;const Detail:string);
begin
  Inc(FChecks);if not Value then raise Exception.Create(Detail)
end;

procedure TFixture.Pump;
begin
  Application.ProcessMessages;
  if not FDoc.CallbackActive and not FSlot.CallbackActive then CheckSynchronize(0);
  FDoc.CheckCallbackError;
  if FErrors<>0 then raise Exception.Create(FLastError);
  Sleep(1)
end;

procedure TFixture.RememberInput;
var I:TLastInputInfo;
begin
  I:=Default(TLastInputInfo);I.cbSize:=SizeOf(I);
  Check(GetLastInputInfo(I),'Cannot read LastInput');FLastInput:=I.dwTime
end;
function TFixture.QuietInput:Boolean;
var I:TLastInputInfo;
begin
  I:=Default(TLastInputInfo);I.cbSize:=SizeOf(I);
  Result:=GetLastInputInfo(I) and (I.dwTime=FLastInput)
end;

procedure TFixture.Tap(X,Y:Integer);
var P,Q:TPoint;I:TInput;W:HWND;
begin
  Check(QuietInput and (GetForegroundWindow=Handle),'Unexpected input/foreground before owned tap');
  W:=FSlot.Handle;P:=Point(X,Y);
  Check(Winapi.Windows.ClientToScreen(W,P) and (WindowFromPoint(P)=W),'Owned Rune hit missing');
  Check(SetCursorPos(P.X,P.Y),'Cannot set exact cursor');Pump;RememberInput;
  Check((GetForegroundWindow=Handle) and GetCursorPos(Q) and (Q.X=P.X) and (Q.Y=P.Y) and
    (WindowFromPoint(P)=W) and QuietInput,'Owned physical point changed');
  I:=Default(TInput);I.Itype:=INPUT_MOUSE;I.mi.dwFlags:=MOUSEEVENTF_LEFTDOWN;
  Check(SendInput(1,I,SizeOf(I))=1,'Actual primary down');
  try
    Pump;RememberInput;Check((GetCapture=W) and (GetFocus=W) and (GetForegroundWindow=Handle),'Owned capture/focus lost');
  finally
    // Only the already successful test-owned physical down is balanced here,
    // including guard failure; no subsequent gesture is allowed on takeover.
    I.mi.dwFlags:=MOUSEEVENTF_LEFTUP;Check(SendInput(1,I,SizeOf(I))=1,'Actual primary up');
  end;
  Pump;RememberInput
end;

procedure TFixture.KeyTap(Key:Word);
var I:TInput;
begin
  Check(QuietInput and (GetForegroundWindow=Handle) and (GetFocus=FSlot.Handle),'Owned key focus or input guard');
  Check(GetAsyncKeyState(Key)>=0,'Unexpected held physical key');
  I:=Default(TInput);I.Itype:=INPUT_KEYBOARD;I.ki.wVk:=Key;
  Check(SendInput(1,I,SizeOf(I))=1,'Actual key down');
  try Pump;RememberInput finally I.ki.dwFlags:=KEYEVENTF_KEYUP;Check(SendInput(1,I,SizeOf(I))=1,'Actual key up') end;
  Pump;RememberInput
end;

procedure TFixture.CheckExactCell(const S:TRuneTableCellState);
var A:TRuneTableCellAddress;
begin
  A:=TRuneTableCellAddress.Make(TRuneTableKey.Signed(9007199254740993),TRuneTableKey.Text('title'));
  Check(S.Active.Present and S.Active.Cell.Matches(A),'Actual accepted active cell is not stable row0/title');
  Check(FProvider.LastCell=A.RowKey.Wire+'/'+A.ColumnKey.Wire,'Owner source callback stable cell mismatch');
  Check(S.Stamp.SourceEpoch=FProvider.SourceEpoch,'Actual source incarnation changed');
end;

procedure TFixture.WaitPresses(N:Integer);
var Stop:UInt64;S:TRuneTableCellState;
begin
  Stop:=GetTickCount64+4000;
  repeat Pump;S:=FCells.ReadState until ((FProvider.Presses>=N) and not S.Busy and S.Presented) or (GetTickCount64>=Stop);
  Check((FProvider.Presses=N) and not S.Busy and S.Presented,'Exact fresh press/actual cell presentation missing');
  CheckExactCell(S);
end;

procedure TFixture.WaitDouble(N:Integer);
var Stop:UInt64;
begin
  Stop:=GetTickCount64+4000;
  repeat Pump until (FProvider.Doubles>=N) or (GetTickCount64>=Stop);
  Check(FProvider.Doubles=N,'Exact fresh native double missing');
  CheckExactCell(FCells.ReadState);
end;

function TFixture.WaitMenu(N:Integer):TRuneEmbedPopupSnapshotV1;
var Stop:UInt64;
begin
  Stop:=GetTickCount64+4000;
  repeat Pump;Result:=FSlot.Session.ReadPopupGeometry until
    ((FMenuProvider.Opens>=N) and (Result.Status=RUNE_EMBED_POPUP_PRESENTED)) or (GetTickCount64>=Stop);
  Check((FMenuProvider.Opens=N) and (Result.Status=RUNE_EMBED_POPUP_PRESENTED) and (Result.RectCount=1),'Exact actual checked popup presentation missing')
end;

procedure TFixture.WaitMenuClosed(N:Integer);
var Stop:UInt64;S:TRuneEmbedPopupSnapshotV1;
begin
  Stop:=GetTickCount64+4000;
  repeat Pump;S:=FSlot.Session.ReadPopupGeometry until
    ((FMenuProvider.Closes>=N) and (S.Status=RUNE_EMBED_POPUP_CLOSED)) or (GetTickCount64>=Stop);
  Check((FMenuProvider.Closes=N) and (S.Status=RUNE_EMBED_POPUP_CLOSED),'Exact checked popup close missing')
end;

procedure TFixture.Witness(const Phase:string);
var Stop:UInt64;
begin
  Writeln('WITNESS ',Phase,' press=',FProvider.Presses,' double=',FProvider.Doubles,
    ' menuAction=',FMenuProvider.Actions,' checked=',Ord(FMenuProvider.Checked));
  Flush(Output);
  if FindCmdLineSwitch('visual-witness') then
  begin Stop:=GetTickCount64+1600;repeat Pump until GetTickCount64>=Stop end
end;

procedure TFixture.RunCross;
var Stop,FirstTick:UInt64; BeforeRaw:Integer;S:TRuneEmbedPopupSnapshotV1;Ready:Boolean;
begin
  Stop:=GetTickCount64+5000;
  repeat Pump until (GetReady and FGeometryEnabled) or (GetTickCount64>=Stop);
  Check(GetReady and FGeometryEnabled,'Actual full embedded child not drawn');
  // Freeze first physical cell pair. Genuine keyboard keytips open checked
  // menu without moving cursor or starting another mouse double-click pair.
  FirstTick:=GetTickCount64;Tap(Px(42),Px(174));WaitPresses(1);
  Check(FProvider.Doubles=0,'Initial cell incorrectly double');
  BeforeRaw:=FNativeDoubles;
  Writeln('CELL BEFORE ',GetState);Flush(Output);
  KeyTap(VK_F10);KeyTap(Ord('H'));KeyTap(Ord('M'));
  S:=WaitMenu(1);
  Check(not ((Px(42)>=Integer(S.Rects[0].Left)) and (Px(42)<Integer(S.Rects[0].Right)) and
    (Px(174)>=Integer(S.Rects[0].Top)) and (Px(174)<Integer(S.Rects[0].Bottom))),'Checked popup overlaps physical cell used for old pair');
  Writeln('POPUP RECT ',S.Rects[0].Left,',',S.Rects[0].Top,',',S.Rects[0].Right,',',S.Rects[0].Bottom);
  KeyTap(VK_ESCAPE);WaitMenuClosed(1);
  Writeln('CELL AFTER ESCAPE ',GetState);Flush(Output);
  Check((FMenuProvider.Actions=0) and (FMenuProvider.Commits=0),'Escape replayed a source action');
  Check(GetTickCount64-FirstTick<GetDoubleClickTime,Format('Actual old-pair interval expired: elapsed=%d allowed=%d; no double-edge proof',[GetTickCount64-FirstTick,GetDoubleClickTime]));
  Tap(Px(42),Px(174));WaitPresses(2);
  Check(FNativeDoubles=BeforeRaw+1,'Expected genuine OS WM_LBUTTONDBLCLK after checked Escape');
  Check(FProvider.Doubles=0,'Stale owner pair incorrectly activated after Escape');
  Writeln('CROSS fresh press after old physical dbl edge, elapsed=',GetTickCount64-FirstTick);
  // A later genuine pair can still perform its own new double.
  Stop:=GetTickCount64+GetDoubleClickTime+30;
  repeat Pump until GetTickCount64>=Stop;
  BeforeRaw:=FNativeDoubles;Tap(Px(42),Px(174));WaitPresses(3);
  Tap(Px(42),Px(174));WaitDouble(1);
  Check(FNativeDoubles=BeforeRaw+1,'Fresh pair lacks actual native double edge');
  Check(FProvider.Presses=3,'Fresh double replayed generic press');
  // Separate actual checked=true visual witness. Full Rune surface remains
  // in a native host with the real sibling button below, never fake glyphs.
  Tap(Px(45),Px(64));S:=WaitMenu(2);
  Tap((S.Rects[0].Left+S.Rects[0].Right) div 2,(S.Rects[0].Top+S.Rects[0].Bottom) div 2);
  Stop:=GetTickCount64+3000;repeat Pump until (FMenuProvider.Actions>=1) or (GetTickCount64>=Stop);
  Check((FMenuProvider.Actions=1) and FMenuProvider.Checked,'Actual checked=true source state missing');
  S:=WaitMenu(2);Witness('checked-true-open');
  KeyTap(VK_ESCAPE);WaitMenuClosed(2);
  Check((FMenuProvider.Commits=1) and (FMenuProvider.Legacy=0),'Managed commit/legacy parity mismatch');
  Check((FProvider.Presses=3) and (FProvider.Doubles=1) and (FStock=0) and (FFallback=0),'No cross-route replay');
  Witness('checked-closed');
  // Existing real served-menu sequence must release while its exact native
  // session still exists, not by dropping callbacks after detaching the slot.
  Stop:=GetTickCount64+5000;
  repeat
    Ready:=ReleaseSettledMenuTransport;
    if not Ready then Pump
  until Ready or(GetTickCount64>=Stop);
  Check(Ready and FMenuReleased and(FSlot.Session<>nil)and not FSlot.Enabled and
    (FMenus.OutstandingCloses=0)and not Assigned(FMenus.OnWake)and not Assigned(FMenus.PresentationCheck),
    'Actual paired manual terminal release before native detach');
  FMenus.CheckCanRetire;
  Check((FMenuProvider.Requests=2)and(FMenuProvider.Opens=2)and(FMenuProvider.Closes=2)and
    (FMenuProvider.Actions=1)and(FMenuProvider.Commits=1),'Manual release must not replay provider actions or closes')
end;

procedure TFixture.RunTimer(Sender:TObject);
var CursorBefore:TPoint;HaveCursor:Boolean;
begin
  FRunTimer.Enabled:=False;HaveCursor:=GetCursorPos(CursorBefore);
  try
    Check(GetForegroundWindow=Handle,'Owned cross fixture not foreground');RememberInput;RunCross;
    Writeln('PASS combined owner-cell checked boundary checks=',FChecks,' press=',FProvider.Presses,' double=',FProvider.Doubles,
      ' rawDouble=',FNativeDoubles,' managed=',FMenuProvider.Actions,' commits=',FMenuProvider.Commits);
  except on E:Exception do begin Writeln('FAIL ',E.ClassName,': ',E.Message);ExitCode:=1 end end;
  if HaveCursor and (GetForegroundWindow=Handle) and QuietInput then SetCursorPos(CursorBefore.X,CursorBefore.Y);
  Close
end;

var Fixture:TFixture;
begin
  Application.Initialize;Application.MainFormOnTaskbar:=True;
  Application.CreateForm(TFixture,Fixture);
{$IFDEF AUTOPILOT}Autopilot.Bridge.Vcl.StartBridge;try{$ENDIF}
  Application.Run;
{$IFDEF AUTOPILOT}finally Autopilot.Bridge.Vcl.StopBridge end;{$ENDIF}
end.
