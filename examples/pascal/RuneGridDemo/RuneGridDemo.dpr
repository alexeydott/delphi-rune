// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneGridDemo;

{$APPTYPE GUI}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  System.Classes, System.SysUtils, System.Math, Winapi.Windows, Winapi.Messages,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls,
  RuneHostController, RuneEmbeddedVcl, RuneControllerVcl, RuneTheme,
  RuneTableModel, RuneTableCellModel, RuneTableCellPresentation, RuneTableHeaderModel, RuneTableHeaderController,
  RuneIntegratedHeaderModel, RuneIntegratedGridController,
  RuneGridDemoOwner in 'RuneGridDemoOwner.pas';

const
  WM_START_GRID=WM_APP+$241;
  WM_PUMP_GRID=WM_APP+$242;
  Scene='{"kind":"form","name":"InventoryWindow","w":1024,"h":520,"fmx_layout":true,'+
    '"children":[{"kind":"table","name":"Inventory","align":"client","w":1024,"h":520,"data_nav":{"empty_view":true}}]}';

type
  // TRuneVclHost intentionally keeps TWinControl.OnEnter protected.
  // This demo-only descendant exposes the genuine VCL focus event.
  TGridDemoSlot=class(TRuneVclHost)
  published
    property OnEnter;
  end;

  TGridDemoForm=class(TForm)
  private
    FDoc:TRuneHostController;
    FSlot:TGridDemoSlot;
    FBinding:TRuneVclBinding;
    FGrid:TRuneIntegratedGridController;
    FProvider:TGridDemoOwner;
    FToolbar:TPanel;
    FTheme,FColumn:TComboBox;
    FWidth:TEdit;
    FSetWidth,FExternalWidth,FRetry:TButton;
    FStatus,FTips:TLabel;
    FStartup:TTimer;
    FVersion:TRuneTableVersion;
    FStartPosted,FPumpPosted,FAttachAttempted,FAttached,FReady,FClosing,FClosed,FGridClosed,FCloseUnknown,FError:Boolean;
    FDrawnFloor,FStartupDeadline,FLastFrameRequest:UInt64;
    function Px(Value:Integer):Integer;
    function OwnFocusedSlot:Boolean;
    function CanEdit:Boolean;
    procedure InitializeRawBody;
    procedure ArmStartup(Sender:TObject);
    procedure PauseStartup(Sender:TObject);
    procedure TickStartup(Sender:TObject);
    procedure FrameReady(Sender:TObject);
    procedure QueueStart;
    procedure StartGrid(var M:TMessage);message WM_START_GRID;
    procedure GridWake(Sender:TObject);
    procedure PumpGrid(var M:TMessage);message WM_PUMP_GRID;
    procedure UnexpectedBodyEvent(Sender:TObject;const Event:TRuneHostEvent);
    procedure SurfaceError(Sender:TObject;const Detail:string);
    procedure UpdateControls;
    procedure UpdateStatus;
    procedure ThemeChanged(Sender:TObject);
    procedure ColumnChanged(Sender:TObject);
    function ReadWidth(out Key:TRuneTableKey;out DIP:Single):Boolean;
    procedure SetWidthClick(Sender:TObject);
    procedure OwnerWidthClick(Sender:TObject);
    procedure RetryCleanupClick(Sender:TObject);
    procedure Fault(const Detail:string);
    procedure QueryClose(Sender:TObject;var CanClose:Boolean);
    procedure CommitClose(Sender:TObject;var Action:TCloseAction);
    function PrepareClose:Boolean;
  public
    constructor Create(AOwner:TComponent);override;
    procedure BeforeDestruction;override;
  end;

procedure Need(Value:Boolean;const Detail:string);
begin if not Value then raise Exception.Create(Detail) end;

function TGridDemoForm.Px(Value:Integer):Integer;
begin Result:=MulDiv(Value,CurrentPPI,96) end;

constructor TGridDemoForm.Create(AOwner:TComponent);
  function Combo(X,W:Integer):TComboBox;
  begin
    Result:=TComboBox.Create(Self);Result.Parent:=FToolbar;Result.Style:=csDropDownList;
    Result.SetBounds(Px(X),Px(6),Px(W),Px(27))
  end;
  function Button(const ACaption:string;X,W:Integer;OnClick:TNotifyEvent):TButton;
  begin
    Result:=TButton.Create(Self);Result.Parent:=FToolbar;Result.Caption:=ACaption;
    Result.SetBounds(Px(X),Px(6),Px(W),Px(27));Result.OnClick:=OnClick
  end;
  function LabelAt(const ACaption:string;X,Y:Integer):TLabel;
  begin
    Result:=TLabel.Create(Self);Result.Parent:=FToolbar;Result.Caption:=ACaption;
    Result.Left:=Px(X);Result.Top:=Px(Y)
  end;
var H:TRuneHeaderSnapshot;I:Integer;
begin
  inherited CreateNew(AOwner);
  Name:='GridDemoForm';Caption:='Rune Grid Demo - owner-backed inventory';
  Position:=poScreenCenter;ClientWidth:=Px(1050);ClientHeight:=Px(600);
  Constraints.MinWidth:=Px(850);Constraints.MinHeight:=Px(300);
  FToolbar:=TPanel.Create(Self);FToolbar.Parent:=Self;FToolbar.Align:=alTop;
  FToolbar.BevelOuter:=bvNone;FToolbar.Height:=Px(78);
  LabelAt('Theme:',8,10);
  FTheme:=Combo(54,98);
  FTheme.Items.Add('System');FTheme.Items.Add('Light');FTheme.Items.Add('Dark');FTheme.ItemIndex:=0;
  LabelAt('Column:',163,10);
  FColumn:=Combo(220,145);
  LabelAt('DIP:',377,10);
  FWidth:=TEdit.Create(Self);FWidth.Parent:=FToolbar;FWidth.SetBounds(Px(410),Px(6),Px(67),Px(27));
  FSetWidth:=Button('Set width',487,90,SetWidthClick);
  FExternalWidth:=Button('Owner update + refresh',585,164,OwnerWidthClick);
  FRetry:=Button('Retry cleanup',757,95,RetryCleanupClick);
  FTips:=LabelAt('Column menu: corner  |  Drag header edges  |  Click header to sort  |  Filter row: text, quantity, date  |  Category: distinct values  |  Show Grouped date in column menu  |  Ctrl+C: copy pressed cell',8,39);
  FTips.AutoSize:=False;FTips.WordWrap:=True;FTips.Width:=Px(1000);FTips.Height:=Px(36);FTips.Anchors:=[akLeft,akTop,akRight];
  FStatus:=TLabel.Create(Self);FStatus.Parent:=Self;FStatus.Align:=alBottom;
  FStatus.AutoSize:=False;FStatus.WordWrap:=True;FStatus.Height:=Px(34);
  FStatus.Caption:='Initializing the actual Rune grid. Focus the grid surface to start.';
  FSlot:=TGridDemoSlot.Create(Self);FSlot.Parent:=Self;FSlot.Align:=alClient;
  FSlot.StrictOwnerCellInput:=True;FSlot.TabStop:=True;
  FSlot.OnSurfaceError:=SurfaceError;FSlot.OnFrameReady:=FrameReady;FSlot.OnEnter:=ArmStartup;
  FDoc:=TRuneHostController.Create(Self);
  FProvider:=TGridDemoOwner.Create(Self);FGrid:=TRuneIntegratedGridController.Create(Self);
  FGrid.OnWake:=GridWake;
  FDoc.LoadTree(Scene);FDoc.SetTheme(rtmSystem);
  FDoc.RegisterHandler(GridDemoTableId,'table_cell_proposal',UnexpectedBodyEvent);
  InitializeRawBody;
  FBinding:=BindRuneVcl(FDoc,FSlot);
  // Native owner/header attachment waits for a real focused Drawn frame.
  FStartup:=TTimer.Create(Self);FStartup.Enabled:=False;FStartup.Interval:=180;FStartup.OnTimer:=TickStartup;
  OnShow:=ArmStartup;OnActivate:=ArmStartup;OnDeactivate:=PauseStartup;
  OnCloseQuery:=QueryClose;OnClose:=CommitClose;
  ActiveControl:=FSlot;
  Need(FProvider.ReadState(H),'initial owner state');
  for I:=0 to High(H.Columns)do FColumn.Items.Add(H.Columns[I].Caption);
  FColumn.ItemIndex:=0;FWidth.Text:=FloatToStr(H.Columns[0].EffectiveWidth);
  FTheme.OnChange:=ThemeChanged;FColumn.OnChange:=ColumnChanged;
  UpdateControls
end;

procedure TGridDemoForm.InitializeRawBody;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;Next:TRuneTableVersion;
begin
  Need(FProvider.ReadState(H)and FProvider.ReadBody(H.Stamp,B),'detached owner state');B.ValidateFor(H);
  FDoc.PatchTableJson(GridDemoTableId,RuneTableInstallJson(B.Data),FVersion.Generation,FVersion.Revision);
  // Initial owner-cell projection is passive. Integrated registration owns
  // subsequent source effects; no ordinary cell proposal is installed.
  FDoc.PatchTableCellJson(GridDemoTableId,RuneTableCellEnableJson(FVersion,H.Stamp.Source,
    Default(TRuneTableCellCapabilities),TRuneTableActiveCell.None),Next.Generation,Next.Revision);
  FVersion:=Next
end;

function TGridDemoForm.OwnFocusedSlot:Boolean;
var Pid:DWORD;W:HWND;
begin
  Result:=False;
  if (FSlot=nil)or not FSlot.HandleAllocated or not HandleAllocated or(FSlot.Host=nil)then Exit;
  W:=FSlot.Handle;Pid:=0;
  Result:=(W<>0)and(GetParent(W)=Handle)and(GetWindowThreadProcessId(W,@Pid)=GetCurrentThreadId)and
    (Pid=GetCurrentProcessId)and(GetForegroundWindow=Handle)and(GetFocus=W)
end;

procedure TGridDemoForm.ArmStartup(Sender:TObject);
begin
  if (FStartup=nil)or FReady or FClosing or FClosed or FError then Exit;
  if not FStartup.Enabled then begin
    FStartupDeadline:=GetTickCount64+5000;FLastFrameRequest:=0;FStartup.Enabled:=True
  end;
  QueueStart
end;

procedure TGridDemoForm.PauseStartup(Sender:TObject);
begin if FStartup<>nil then FStartup.Enabled:=False end;

procedure TGridDemoForm.TickStartup(Sender:TObject);
var NowTick:UInt64;
begin
  if FReady or FClosing or FClosed or FError or(GetForegroundWindow<>Handle)then begin PauseStartup(Self);Exit end;
  NowTick:=GetTickCount64;
  if NowTick>=FStartupDeadline then begin
    FStatus.Caption:='Waiting for an actual focused frame. Click the grid or reactivate the window.';
    PauseStartup(Self);Exit
  end;
  if not OwnFocusedSlot then Exit;
  if not FSlot.CallbackActive and not FDoc.CallbackActive then begin
    if (FLastFrameRequest=0)or(NowTick-FLastFrameRequest>=500)then begin
      FLastFrameRequest:=NowTick;FSlot.RequestFrame
    end;
    QueueStart
  end
end;

procedure TGridDemoForm.FrameReady(Sender:TObject);
begin
  // Do not query the owner or attach in a native drawing callback.
  if Sender=FSlot then QueueStart
end;

procedure TGridDemoForm.QueueStart;
begin
  if FReady or FClosing or FClosed or FError or FStartPosted or(FStartup=nil)or
    not FStartup.Enabled or not HandleAllocated then Exit;
  FStartPosted:=True;
  if not PostMessage(Handle,WM_START_GRID,0,0)then begin FStartPosted:=False;Fault('could not post initial attach')end
end;

procedure TGridDemoForm.StartGrid(var M:TMessage);
var Raw:TRuneTableCellState;H:TRuneHeaderSnapshot;Body,RawBody:TRuneIntegratedBodyValue;
  Expected:TRuneIntegratedBodyStamp;Presented,Enabled:Boolean;
begin
  M.Result:=0;FStartPosted:=False;
  if FReady or FClosing or FClosed or FError or(FStartup=nil)or not FStartup.Enabled or
    (FBinding=nil)or not FBinding.Active or not OwnFocusedSlot or not FSlot.HasDrawnCurrentSurface or
    FSlot.CallbackActive or FDoc.CallbackActive then Exit;
  try
    if FAttached then begin
      // The exact adopted pair needs a newer real frame before user commands.
      if(FSlot.DrawnFrames<=FDrawnFloor)or not FGrid.ReadNativeReadiness(Presented,Enabled)or not(Presented and Enabled)then Exit;
      FReady:=True;PauseStartup(Self);UpdateStatus;UpdateControls;Exit
    end;
    if FAttachAttempted then Exit;
    Raw:=ReadRuneTableCellState(FDoc.ReadTableCellJson(GridDemoTableId));
    if not Raw.Interactive then Exit; // no invented frame/lane readiness
    Need(FProvider.ReadState(H)and FProvider.ReadBody(H.Stamp,Body),'initial owner state');
    Need(Raw.Stamp.Version.Matches(FVersion)and Raw.Stamp.NativeValid and(Raw.Stamp.SourceEpoch=H.Stamp.Source)and
      not Raw.Capabilities.Press and not Raw.Capabilities.DoubleClick and not Raw.Capabilities.Enter and
      not Raw.Capabilities.CopyCell and not Raw.Active.Present and not Raw.Busy and(Raw.PendingSerial=0)and
      (Raw.AcceptedFirst=0)and(Length(Raw.HeaderFilterPresented)=0),'initial passive native owner body');
    RawBody:=Default(TRuneIntegratedBodyValue);RawBody.Data:=Raw.Data;RawBody.Presentation:=Raw.Presentation;
    Need(RawBody.SameContent(Body),'actual raw/body mismatch');
    Expected:=TRuneIntegratedBodyStamp.FromCell(Raw.Stamp);Need(Expected.Valid,'initial actual body stamp');
    FAttachAttempted:=True;
    // One integrated owner for inline filters, paged category choices, and D1 cell input.
    Need(FGrid.AttachPagedFacetFilters(FDoc,GridDemoTableId,FProvider,Expected,True),'integrated grid attach failed');
    FAttached:=True;FDrawnFloor:=FSlot.DrawnFrames;FStartupDeadline:=GetTickCount64+5000;
    FStatus.Caption:='Owner installed. Waiting for the adopted pair to draw.';FSlot.RequestFrame
  except on E:Exception do Fault('Attach: '+E.Message)end
end;

procedure TGridDemoForm.GridWake(Sender:TObject);
begin
  // Native callback is ingress only; the posted owner turn does all work.
  if (Sender<>FGrid)or FClosing or FClosed or FPumpPosted or not HandleAllocated then Exit;
  FPumpPosted:=True;
  if not PostMessage(Handle,WM_PUMP_GRID,0,0)then begin FPumpPosted:=False;Fault('could not post owner pump')end
end;

procedure TGridDemoForm.PumpGrid(var M:TMessage);
var Outcome:TRuneHeaderResult;Drain:TRuneIntegratedGridDrain;
begin
  M.Result:=0;FPumpPosted:=False;
  if FClosing or FClosed or(FGrid=nil)then Exit;
  if RuneHostCallbackActive or FSlot.CallbackActive then begin GridWake(FGrid);Exit end;
  try
    Drain:=FGrid.Pump(Outcome);
    if (Drain=rigCleanupPending)or FGrid.CleanupPending then begin
      FStatus.Caption:='Owner receipt cleanup is pending. Use Retry cleanup; no source action will be replayed.';
      UpdateControls;Exit
    end;
    if Drain=rigBusy then begin UpdateControls;Exit end;
    if FReady and FGrid.Active then UpdateStatus;
    if Drain<>rigIdle then FSlot.RequestFrame;
    UpdateControls
  except on E:Exception do Fault('Owner turn: '+E.Message)end
end;

procedure TGridDemoForm.UnexpectedBodyEvent(Sender:TObject;const Event:TRuneHostEvent);
begin Fault('Unexpected ordinary owner-cell event; integrated owner is retained.') end;

procedure TGridDemoForm.SurfaceError(Sender:TObject;const Detail:string);
begin Fault('Rune surface: '+Detail) end;

function TGridDemoForm.CanEdit:Boolean;
begin
  Result:=FReady and not FClosing and not FClosed and not FError and(FGrid<>nil)and FGrid.Active and
    not FGrid.Pending and not FGrid.CleanupPending and not RuneHostCallbackActive and not FSlot.CallbackActive
end;

procedure TGridDemoForm.UpdateControls;
var Allowed:Boolean;
begin
  if FTheme=nil then Exit;
  Allowed:=CanEdit;FTheme.Enabled:=Allowed;
  FColumn.Enabled:=Allowed;FWidth.Enabled:=Allowed;FSetWidth.Enabled:=Allowed;FExternalWidth.Enabled:=Allowed;
  FRetry.Enabled:=not FClosing and not FClosed and not FCloseUnknown and(FGrid<>nil)and FGrid.CleanupPending
end;

procedure TGridDemoForm.UpdateStatus;
var H:TRuneHeaderSnapshot;B:TRuneIntegratedBodyValue;BP:TRuneIntegratedBodyActionProfile;K:Integer;Selected:string;
begin
  if not FGrid.Active or FGrid.Pending then Exit;
  // Read only the controller's adopted authoritative values, never a guessed width.
  H:=FGrid.HeaderSnapshot;B:=FGrid.BodySnapshot;BP:=FGrid.BodyActionProfileSnapshot;
  Selected:='none';
  if BP.Selection.Present then Selected:=BP.Selection.Target.Row.Wire+' / '+BP.Selection.Target.Column.Wire;
  K:=FColumn.ItemIndex;
  if (K>=0)and(K<Length(H.Columns))and not FWidth.Focused then FWidth.Text:=FloatToStr(H.Columns[K].EffectiveWidth);
  FStatus.Caption:=Format('%d source rows | %d displayed | %d/%d columns | %d filters | Cell: %s | Width commits: %d | Owner refreshes: %d',
    [H.SourceTotal,Length(B.Data.Rows),Length(H.VisibleOrder),Length(H.Columns),Length(H.Criteria),Selected,FProvider.WidthCommits,FProvider.ExternalWidthChanges])
end;

procedure TGridDemoForm.ThemeChanged(Sender:TObject);
begin
  if not CanEdit or not (FTheme.ItemIndex in [0..2])then Exit;
  try FDoc.SetTheme(TRuneThemeMode(FTheme.ItemIndex));FSlot.RequestFrame
  except on E:Exception do Fault('Theme: '+E.Message)end
end;

procedure TGridDemoForm.ColumnChanged(Sender:TObject);
begin if CanEdit then UpdateStatus end;

function TGridDemoForm.ReadWidth(out Key:TRuneTableKey;out DIP:Single):Boolean;
var H:TRuneHeaderSnapshot;Index:Integer;Value:Double;
begin
  Result:=False;Key:=Default(TRuneTableKey);DIP:=0;
  if not CanEdit then Exit;
  H:=FGrid.HeaderSnapshot;Index:=FColumn.ItemIndex;
  if(Index<0)or(Index>=Length(H.Columns))then Exit;
  Key:=H.Columns[Index].Key;
  if not TryStrToFloat(FWidth.Text,Value)or IsNan(Value)or IsInfinite(Value)or
    (Value<H.Columns[Index].MinWidth)or(Value>H.Columns[Index].MaxWidth)then begin
    FStatus.Caption:=Format('Enter a finite width between %s and %s DIP.',
      [FloatToStr(H.Columns[Index].MinWidth),FloatToStr(H.Columns[Index].MaxWidth)]);Exit
  end;
  DIP:=Single(Value);Result:=True
end;

procedure TGridDemoForm.SetWidthClick(Sender:TObject);
var Key:TRuneTableKey;DIP:Single;
begin
  if not ReadWidth(Key,DIP)then Exit;
  try
    // Actual same owner rhaSetWidth receipt as dragging the native header.
    // SDK normalizes any integer-pixel owner policy before reservation.
    if not FGrid.SetColumnWidth(Key,DIP)then begin
      FStatus.Caption:='Width was not admitted; inspect the current owner or cleanup state.';UpdateControls;Exit
    end;
    UpdateStatus;UpdateControls;FSlot.RequestFrame
  except on E:Exception do Fault('Programmatic width: '+E.Message)end
end;

procedure TGridDemoForm.OwnerWidthClick(Sender:TObject);
var Key:TRuneTableKey;DIP:Single;
begin
  if not ReadWidth(Key,DIP)then Exit;
  try
    // Alternate legitimate external owner mutation. RefreshFromOwner adopts
    // this already-authoritative state; it does not invoke Apply again.
    if not FProvider.SetExternalColumnWidth(Key,DIP)then begin UpdateStatus;Exit end;
    if not FGrid.RefreshFromOwner then begin Fault('External owner refresh requires exact cleanup');Exit end;
    UpdateStatus;UpdateControls;FSlot.RequestFrame
  except on E:Exception do Fault('Owner refresh: '+E.Message)end
end;

procedure TGridDemoForm.RetryCleanupClick(Sender:TObject);
begin
  if FClosing or FClosed or FCloseUnknown or not FGrid.CleanupPending or
    FSlot.CallbackActive or FDoc.CallbackActive then Exit;
  try
    if not FGrid.RetryCleanup then begin FStatus.Caption:='Exact cleanup remains held; no replay.';UpdateControls;Exit end;
    if FGrid.Active then begin FError:=False;FReady:=True;UpdateStatus end
    else begin FReady:=False;FStatus.Caption:='Owner retired; close the window normally.' end;
    UpdateControls;FSlot.RequestFrame
  except on E:Exception do Fault('Cleanup: '+E.Message)end
end;

procedure TGridDemoForm.Fault(const Detail:string);
begin
  FError:=True;PauseStartup(Self);if FStatus<>nil then FStatus.Caption:=Detail;
  UpdateControls
end;

procedure TGridDemoForm.QueryClose(Sender:TObject;var CanClose:Boolean);
begin
  // Availability only: VCL can call this for WM_QUERYENDSESSION.
  CanClose:=FClosed or(not FClosing and not FCloseUnknown and
    ((FSlot=nil)or not FSlot.CallbackActive)and((FDoc=nil)or not FDoc.CallbackActive)and
    ((FGrid=nil)or not FGrid.Pending))
end;

procedure TGridDemoForm.CommitClose(Sender:TObject;var Action:TCloseAction);
begin if (Action<>caNone)and not PrepareClose then Action:=caNone end;

function TGridDemoForm.PrepareClose:Boolean;
begin
  if FClosed then Exit(True);Result:=False;
  if FClosing or FCloseUnknown or((FSlot<>nil)and FSlot.CallbackActive)or
    ((FDoc<>nil)and FDoc.CallbackActive)or((FGrid<>nil)and FGrid.Pending)then Exit;
  FClosing:=True;PauseStartup(Self);
  try
    try
      if (FGrid<>nil)and not FGridClosed then begin
        if not FGrid.Close then begin Fault('Exact owner close is still owed. Use Retry cleanup.');Exit end;
        FGridClosed:=True;FGrid.OnWake:=nil
      end;
      if FSlot<>nil then FSlot.OnFrameReady:=nil;
      // Do not destroy the surface while an owner receipt owns the lane.
      // Separate native binding/document close boundaries are one-shot if unknown.
      if FBinding<>nil then begin
        FCloseUnknown:=True;FBinding.Close;FreeAndNil(FBinding);FCloseUnknown:=False
      end;
      if FDoc<>nil then begin FCloseUnknown:=True;FDoc.Close;FCloseUnknown:=False end;
      FReady:=False;FClosed:=True;Result:=True
    except on E:Exception do Fault('Exact close not complete: '+E.Message)end
  finally FClosing:=False;UpdateControls end
end;

procedure TGridDemoForm.BeforeDestruction;
begin
  if ((FDoc<>nil)or(FBinding<>nil)or(FGrid<>nil))and not PrepareClose then
    raise Exception.Create('Integrated owner must settle before destruction');
  inherited
end;

// GUI subsystem executable: WriteFile uses the actual redirected standard
// handles when the detached runner supplies them; no console window or GUI.
procedure SelfTestMessage(HandleId:DWORD;const Text:string);
var H:THandle;Bytes:UTF8String;Written:DWORD;
begin
  H:=Winapi.Windows.GetStdHandle(HandleId);
  if(H<>0)and(H<>INVALID_HANDLE_VALUE)then begin
    Bytes:=UTF8String(Text+#13#10);Written:=0;
    if Winapi.Windows.WriteFile(H,Bytes[1],DWORD(Length(Bytes)),Written,nil)and
      (Written=DWORD(Length(Bytes)))then Exit
  end;
  OutputDebugString(PChar(Text))
end;

var MainForm:TGridDemoForm;SelfTestCount:Integer;

begin
  if (ParamCount=1)and(ParamStr(1)='--selftest')then begin
    try
      SelfTestCount:=RunGridDemoOwnerSelfTest;
      Need(SelfTestCount=28,'detached owner assertion count');
      SelfTestMessage(STD_OUTPUT_HANDLE,Format('PASS %d checks',[SelfTestCount]));
      Halt(0)
    except on E:Exception do begin
      SelfTestMessage(STD_ERROR_HANDLE,'FAIL '+E.ClassName+': '+E.Message);Halt(1)
    end end
  end;
  Application.Initialize;
  Application.MainFormOnTaskbar:=True;
  Application.CreateForm(TGridDemoForm,MainForm);
  Application.Run
end.
