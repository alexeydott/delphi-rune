// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerCellVclTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses Winapi.Windows, Winapi.Messages, Winapi.CommCtrl, System.Classes, System.SysUtils,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls,
  RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel,
  RuneTableCellController, RuneTableCellPresentation, RuneRibbon, RuneEmbeddedVcl, RuneControllerVcl, RuneControllerBinding
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

const
  Tree = '{"kind":"form","name":"root","w":560,"h":300,"children":['+
    '{"kind":"table","name":"cells","x":0,"y":0,"w":560,"h":257,"data_nav":{"empty_view":true}},'+
    '{"kind":"button","name":"stock","x":8,"y":264,"w":130,"h":30,"text":"Stock action"}]}';
type
  TProvider = class(TRuneTableCellProvider)
  public
    Doc: TRuneHostController;
    Table: TRuneTableCellController;
    SourceEpoch, LastSerial: UInt64;
    Selections, Presses, IconPresses, Doubles, Enters, Copies, Accepts: Integer;
    LastCell, LastAction: string;
    Mode: Integer;
    function Accept(const Proposal:TRuneTableCellProposal;const Current:TRuneTableCellState):Boolean;override;
    procedure Deliver(Command:TRuneTableCellCommand;const Current:TRuneTableCellState);override;
  end;

  TStrictFixtureSlot = class(TRuneVclHost)
  private FFocusHook:TNotifyEvent;
  protected
    procedure WMSetFocus(var Message:TWMSetFocus);message WM_SETFOCUS;
  public property FocusHook:TNotifyEvent read FFocusHook write FFocusHook;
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
    FDrainAllowed,FStealCapture,FPresentationMode:Boolean;
    FRebinds,FNativeDowns,FNativeDoubles,FNativeUps:Integer;
    FTraceChild:HWND;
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
    function GetPresentation:string;
    procedure SetClearPresentation(Value:Boolean);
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
    property DiagnosticPresentation:string read GetPresentation;
    property DiagnosticClearPresentation:Boolean read GetFalse write SetClearPresentation;
    property DiagnosticNativeDowns:Integer read FNativeDowns;
    property DiagnosticNativeDoubles:Integer read FNativeDoubles;
    property DiagnosticNativeUps:Integer read FNativeUps;
    property DiagnosticOutcome:string read FLastOutcome;
    property DiagnosticError:string read FLastError;
  public
    constructor Create(AOwner:TComponent);override;
    destructor Destroy;override;
  end;

function FirstData(Epoch:UInt64; Presented:Boolean=False):TRuneTableSnapshot;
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
  if Presented then
    Result.Rows[2].Cells[1]:='First line of a deliberately long source-owned caption. Second line wraps inside the explicit height.';
  Result.Selection:=TRuneTableSelection.Clear;
  Result.Sort:=TRuneTableSort.None
end;

function FirstPresentation(const Data:TRuneTableSnapshot;Epoch:UInt64):TRuneTableCellPresentation;
var Mark:TRuneTableKey;Assets:TRuneTableCellAssets;Heights:TRuneTableCellRowHeights;Cells:TRuneTableCellDecorations;
begin
  Mark:=TRuneTableKey.Text('synthetic-mark');
  SetLength(Assets,1);
  Assets[0]:=TRuneTableCellAsset.Make(Mark,TRuneRibbonIcon.Svg(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect x="1" y="1" width="22" height="22" rx="2" fill="#11cc77"/><path d="M6 12 L10 16 L18 7" stroke="#ffffff" stroke-width="2" fill="none"/></svg>'));
  SetLength(Heights,4);
  Heights[0]:=TRuneTableCellRowHeight.Make(Data.Rows[0].Key,48+Single(Epoch mod 2)*8);
  Heights[1]:=TRuneTableCellRowHeight.Make(Data.Rows[1].Key,40);
  Heights[2]:=TRuneTableCellRowHeight.Make(Data.Rows[2].Key,84);
  Heights[3]:=TRuneTableCellRowHeight.Make(Data.Rows[63].Key,52);
  SetLength(Cells,5);
  Cells[0]:=TRuneTableCellDecoration.IconText(Data.Rows[0].Key,Data.Columns[0].Key,Mark,24,4)
    .WithHint('Passive icon hint'+#10+'No source callback',rtchrIcon).WithIconAction;
  Cells[1]:=TRuneTableCellDecoration.IconOnly(Data.Rows[1].Key,Data.Columns[0].Key,Mark,'Second visible icon',20).WithIconAction;
  Cells[2]:=TRuneTableCellDecoration.Text(Data.Rows[0].Key,Data.Columns[1].Key).WithHint('Passive cell hint');
  Cells[3]:=TRuneTableCellDecoration.Text(Data.Rows[2].Key,Data.Columns[1].Key,True);
  Cells[4]:=TRuneTableCellDecoration.IconText(Data.Rows[63].Key,Data.Columns[3].Key,Mark,24,4).WithIconAction;
  Result:=TRuneTableCellPresentation.Make(Assets,Heights,Cells);
  Result.ValidateFor(Data,True)
end;

function PresentationRequested:Boolean;
var I:Integer;
begin
  for I:=1 to ParamCount do if ParamStr(I)='--presentation' then Exit(True);
  Result:=False
end;

function TProvider.Accept(const Proposal:TRuneTableCellProposal;const Current:TRuneTableCellState):Boolean;
var G,R:UInt64;A:TRuneTableActiveCell;D:TRuneTableCellDecoration;Allowed:Boolean;
begin
  if RuneHostCallbackActive or not Doc.CallbackActive then
    raise Exception.Create('Owner validation is not in a claimed deferred turn');
  Inc(Accepts);
  Result:=(Mode<>1) and Proposal.Stamp.Matches(Current.Stamp) and
    (Proposal.Stamp.SourceEpoch=SourceEpoch) and (Proposal.Serial>LastSerial) and
    (Current.Data.RowIndex(Proposal.Cell.RowKey)>=0) and
    (Current.Data.ColumnIndex(Proposal.Cell.ColumnKey)>=0);
  if Result and (Proposal.Action=rtcPressIcon) then
  begin
    Allowed:=False;
    for D in Current.Presentation.Cells do
      if D.IconAction and D.RowKey.Matches(Proposal.Cell.RowKey) and D.ColumnKey.Matches(Proposal.Cell.ColumnKey) then Allowed:=True;
    Result:=Allowed
  end;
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
    rtcPressIcon:Inc(IconPresses);
    rtcActivateDouble:Inc(Doubles);
    rtcActivateEnter:Inc(Enters);
    rtcCopy:Inc(Copies); // authorization receipt only; never touch system clipboard in fixture
  end;
  if Mode=2 then raise Exception.Create('Source effect outcome intentionally unmarked');
  // Actual deferred owner command, showing uncertainty without simulated
  // exception, sticky through conflicting intent and local invalidation.
  if Mode=7 then begin Command.ReportIndeterminate;Command.AcceptSelection;Command.AcknowledgeCommand;Command.Reject;Exit end;
  if Mode=8 then begin Command.ReportIndeterminate;Table.InvalidateReceipts;Exit end;
  if Mode=9 then begin Command.MarkSourceCommitted;Command.ReportIndeterminate;Exit end;
  if Mode=10 then begin Command.ReportIndeterminate;Command.MarkSourceCommitted;Command.AcknowledgeCommand;Exit end;
  Command.MarkSourceCommitted;
  if Mode=3 then
  begin
    // Legitimate modal/source retirement; a nested drain must remain inert.
    Table.InvalidateReceipts;
    Application.ProcessMessages;
  end;
  if P.Action in [rtcSelectCell,rtcPress,rtcPressIcon] then Command.AcceptSelection
  else Command.AcknowledgeCommand
end;

procedure TStrictFixtureSlot.WMSetFocus(var Message:TWMSetFocus);
begin
  inherited;
  if Assigned(FFocusHook) then FFocusHook(Self)
end;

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
  Panel:TPanel;B:TButton;
begin
  inherited CreateNew(AOwner);
  Name:='OwnerCellFixture';Caption:='Rune owner-cell actual fixture';
  // VCL may realize the root on the first ClientWidth assignment. Establish
  // the actual monitor DPI before applying either authored logical dimension.
  Position:=poScreenCenter;HandleNeeded;
  ClientWidth:=Px(560);ClientHeight:=Px(350);
  Panel:=TPanel.Create(Self);Panel.Parent:=Self;Panel.Align:=alBottom;Panel.Height:=Px(50);
  B:=TButton.Create(Self);B.Name:='NativeStock';B.Parent:=Panel;B.SetBounds(Px(8),Px(6),Px(96),Px(28));B.Caption:='Native sibling';B.OnClick:=NativeClick;FNativeButton:=B;
  B:=TButton.Create(Self);B.Name:='ReplacePage';B.Parent:=Panel;B.SetBounds(Px(110),Px(6),Px(100),Px(28));B.Caption:='Replace page';B.OnClick:=ReplacePage;
  FStatus:=TLabel.Create(Self);FStatus.Parent:=Panel;FStatus.SetBounds(Px(220),Px(6),Px(330),Px(35));FStatus.Caption:='Waiting';
  FSlot:=TStrictFixtureSlot.Create(Self);FSlot.FocusHook:=StealOnFocus;FSlot.Name:='RuneSurface';FSlot.Parent:=Self;FSlot.Align:=alClient;FSlot.TabStop:=True;FSlot.OnSurfaceError:=SurfaceError;
  FDoc:=TRuneHostController.Create(Self);FDoc.LoadTree(Tree);
  FProvider:=TProvider.Create(Self);FProvider.Doc:=FDoc;FProvider.SourceEpoch:=1;
  FCells:=TRuneTableCellController.Create(Self);FProvider.Table:=FCells;FCells.Attach(FDoc,'cells',FProvider);
  FPresentationMode:=PresentationRequested;Data:=FirstData(1,FPresentationMode);
  FDoc.PatchTableJson('cells',RuneTableInstallJson(Data),V.Generation,V.Revision);
  Caps:=TRuneTableCellCapabilities.ReadOnlyPress;Caps.DoubleClick:=True;Caps.Enter:=True;Caps.CopyCell:=True;
  if FPresentationMode then
    FCells.EnablePresented(V,1,Caps,TRuneTableActiveCell.None,FirstPresentation(Data,1))
  else FCells.Enable(V,1,Caps,TRuneTableActiveCell.None);
  FDoc.RegisterHandler('cells','table_cell_proposal',CellEvent);
  FDoc.RegisterHandler('stock','press',StockEvent);
  FDoc.OnControlEvent:=Fallback;
  FBinding:=BindRuneVcl(FDoc,FSlot);
  AttachTrace;
  FDrainAllowed:=True;FTimer:=TTimer.Create(Self);FTimer.Interval:=15;FTimer.OnTimer:=Drain;FTimer.Enabled:=True;
end;

destructor TFixture.Destroy;
begin
  if FTimer<>nil then FTimer.Enabled:=False;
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
  if FCells.Active or not FDrainAllowed then Exit;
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
begin
  if not Value then Exit;
  FCells.InvalidateReceipts;
  DetachTrace;
  FBinding.Close;FreeAndNil(FBinding);
  FBinding:=BindRuneVcl(FDoc,FSlot);AttachTrace;Inc(FRebinds)
end;
function TFixture.GetBinding:string;
begin
  Result:='hwnd='+UIntToStr(NativeUInt(FSlot.Handle))+' rebinds='+IntToStr(FRebinds);
  if FSlot.Session<>nil then Result:=Result+' session='+UIntToStr(FSlot.Session.SessionId)+' generation='+UIntToStr(FSlot.Session.Generation)
end;

procedure TFixture.ReplacePage(Sender:TObject);
var S:TRuneTableCellState;D:TRuneTableSnapshot;
begin
  S:=FCells.ReadState;Inc(FProvider.SourceEpoch);
  D:=FirstData(FProvider.SourceEpoch,FPresentationMode);
  if FPresentationMode then FCells.ReplacePresentedAt(S.Stamp.Version,FProvider.SourceEpoch,D,TRuneTableActiveCell.None,FirstPresentation(D,FProvider.SourceEpoch))
  else FCells.ReplaceAt(S.Stamp.Version,FProvider.SourceEpoch,D,TRuneTableActiveCell.None)
end;

procedure TFixture.SetClearPresentation(Value:Boolean);
var S:TRuneTableCellState;
begin
  if not Value or not FPresentationMode then Exit;
  S:=FCells.ReadState;Inc(FProvider.SourceEpoch);
  FCells.ReplaceAt(S.Stamp.Version,FProvider.SourceEpoch,FirstData(FProvider.SourceEpoch,True),TRuneTableActiveCell.None)
end;

function TFixture.GetPresentation:string;
var S:TRuneTableCellState;H:TRuneTableCellRowHeights;
begin
  S:=FCells.ReadState;H:=S.Presentation.RowHeights;
  Result:=Format('present=%d assets=%d heights=%d cells=%d',[Ord(S.Presentation.Present),Length(S.Presentation.Assets),Length(H),Length(S.Presentation.Cells)]);
  if Length(H)>0 then Result:=Result+' first_height='+IntToStr(Round(H[0].HeightDIP))
end;

function TFixture.GetReady:Boolean;
begin Result:=(FSlot<>nil) and FSlot.HasDrawnCurrentSurface and (FErrors=0) end;
function TFixture.GetCounters:string;
begin
  Result:=Format('queued=%d rejected=%d delivered=%d accepts=%d select=%d press=%d double=%d enter=%d copy=%d stock=%d native=%d fallback=%d errors=%d last=%s action=%s icon=%d',
    [FQueued,FRejected,FDelivered,FProvider.Accepts,FProvider.Selections,FProvider.Presses,FProvider.Doubles,FProvider.Enters,FProvider.Copies,FStock,FNative,FFallback,FErrors,FProvider.LastCell,FProvider.LastAction,FProvider.IconPresses])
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
begin if (Value<0) or (Value>10) then raise Exception.Create('Invalid fixture mode');FProvider.Mode:=Value end;

var Fixture:TFixture;
begin
  Application.Initialize;Application.MainFormOnTaskbar:=True;
  Application.CreateForm(TFixture,Fixture);
{$IFDEF AUTOPILOT}Autopilot.Bridge.Vcl.StartBridge;try{$ENDIF}
  Application.Run;
{$IFDEF AUTOPILOT}finally Autopilot.Bridge.Vcl.StopBridge end;{$ENDIF}
end.
