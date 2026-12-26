// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneVclPersistentMenuTests;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses Winapi.Windows, Winapi.Messages, System.Classes, System.SysUtils, System.Types,
  Vcl.Forms, Vcl.AppEvnts, Vcl.Controls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.StdCtrls,
  RuneBridge, RuneRibbon, RuneHostController, RuneVclRibbonOverlay,
  RuneManagedMenus, RuneVclManagedMenus
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

const
  StripDips = 132;
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">'+
        '<ribbon><tabs><tab id="tab" label="Main"><group id="group" label="Tools">'+
        '<menu id="root" label="Dynamic" size="large"/>'+
        '</group></tab></tabs></ribbon></customUI>';

type
  TFixtureProvider = class(TRuneManagedMenuProvider)
  public
    Controller: TRuneHostController;
    Requests, Opens, Closes, PresentedCloses, Actions, LegacyActions: Integer;
    LastLeaf: string;
    LastTicket, SourceRevision: UInt64;
    FirstChecked, SecondChecked: Boolean;
    Commits: Integer;
    LastDirty: Boolean;
    LastReason: TRuneManagedMenuCloseReason;
    ActivationStack: PBoolean;
    procedure VerifySelection(const Offer: TRuneManagedMenuOffer);
    procedure FillSelection(var Reply: TRuneManagedMenuReply);
    function AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean; override;
    function Deliver(const Offer: TRuneManagedMenuOffer; out Reply: TRuneManagedMenuReply): Boolean; override;
    procedure LegacyAction(const Event: TRuneRibbonEvent);
  end;

  TFixture = class(TForm)
  private
    FSlot, FBody: TPanel;
    FNative: TButton;
    FAux: TForm;
    FOldMessage: TMessageEvent;
    FActivationStack: Boolean;
    FNativeClicks: Integer;
    FLastInput:DWORD;
    FController: TRuneHostController;
    FOverlay: TRuneVclRibbonOverlay;
    FProvider: TFixtureProvider;
    FBinding: TRuneVclManagedMenuBinding;
    FCloseEvents: TApplicationEvents;
    FTimer: TTimer;
    FChecks: Integer;
    procedure Check(Condition: Boolean; const Text: string);
    procedure RequestClose(Sender: TObject; var CanClose: Boolean);
    procedure CloseWhenReady(Sender: TObject; var Done: Boolean);
    procedure ShowForm(Sender: TObject);
    procedure Timer(Sender: TObject);
    procedure Pump;
    procedure ClickAt(X,Y: Integer);
    procedure PressEscape;
    procedure RememberInput;
    function QuietInput:Boolean;
    procedure CheckQuiet;
    procedure NativeClick;
    procedure ObserveMessage(var Msg: TMsg; var Handled: Boolean);
    procedure NativeClicked(Sender: TObject);
    procedure WaitActions(Expected: Integer);
    procedure ToggleRow(Row: Integer; ExpectedActions, ExpectedOpen: Integer);
    procedure WndProc(var Message: TMessage); override;
    procedure OpenRoot;
    function WaitApplied(Count, MinOpened: Integer): TRuneEmbedPopupSnapshotV1;
    procedure WaitClosed(MinPresentedCloses, ExpectedActions: Integer);
    procedure RunChecks;
    procedure Witness(const Phase: string);
    function GetDiagnosticCounters: string;
    function GetDiagnosticPopup: string;
    function GetDiagnosticReady: Boolean;
    function GetDiagnosticInputAllowed: Boolean;
    procedure SetDiagnosticInputAllowed(Value: Boolean);
  published
    property DiagnosticCounters: string read GetDiagnosticCounters;
    property DiagnosticPopup: string read GetDiagnosticPopup;
    property DiagnosticReady: Boolean read GetDiagnosticReady;
    property DiagnosticInputAllowed: Boolean read GetDiagnosticInputAllowed write SetDiagnosticInputAllowed;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

function B(Value: Boolean): string;
begin
  if Value then Result:='true' else Result:='false';
end;

procedure TFixtureProvider.VerifySelection(const Offer: TRuneManagedMenuOffer);
begin
  if (Offer.SourceRevision<>SourceRevision) or (Length(Offer.CheckedState)<>2) or
    (Offer.CheckedState[0].Id<>'one') or (Offer.CheckedState[1].Id<>'two') or
    (Offer.CheckedState[0].Pressed<>FirstChecked) or
    (Offer.CheckedState[1].Pressed<>SecondChecked) then
    raise Exception.Create('Provider selection readback does not match exact source');
end;

procedure TFixtureProvider.FillSelection(var Reply: TRuneManagedMenuReply);
begin
  Reply.SelectionRevision:=SourceRevision;
  SetLength(Reply.Selection,2);
  Reply.Selection[0].Id:='one'; Reply.Selection[0].Pressed:=FirstChecked;
  Reply.Selection[1].Id:='two'; Reply.Selection[1].Pressed:=SecondChecked;
end;

function TFixtureProvider.AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean;
begin
  if RuneHostCallbackActive or ((ActivationStack<>nil) and ActivationStack^) then
    raise Exception.Create('Provider validation inside native/activation callback');
  Result:=(Offer.Mount='Ribbon') and (Offer.Ticket>LastTicket) and
    (Length(Offer.Path)=1) and (Offer.Path[0]='root') and
    (Offer.Provider=101) and (Offer.Profile=rmpPersistentChecked);
end;

function TFixtureProvider.Deliver(const Offer: TRuneManagedMenuOffer;
  out Reply: TRuneManagedMenuReply): Boolean;
begin
  Reply:=Default(TRuneManagedMenuReply);
  if RuneHostCallbackActive or not Controller.CallbackActive or
    ((ActivationStack<>nil) and ActivationStack^) then
    raise Exception.Create('Provider did not run outside native callback');
  if Offer.Ticket<=LastTicket then raise Exception.Create('Offer replay');
  LastTicket:=Offer.Ticket;
  case Offer.Kind of
    rmmRequested:
      begin
        Inc(Requests); Inc(SourceRevision);
        Reply.ContentsXml:='<menuContents sourceRevision="'+UIntToStr(SourceRevision)+'">'+
          '<toggleButton id="one" label="First" pressed="'+B(FirstChecked)+'"/>'+
          '<toggleButton id="two" label="Second" pressed="'+B(SecondChecked)+'"/>'+
          '</menuContents>';
      end;
    rmmOpened:
      begin
        if not Offer.Presented or not Offer.HasNativeWitness then raise Exception.Create('Opened missing actual applied mask');
        VerifySelection(Offer); Inc(Opens);
      end;
    rmmClosed:
      begin
        Inc(Closes);
        if Offer.Presented then Inc(PresentedCloses);
        if Offer.SourceRevision<>0 then VerifySelection(Offer);
        LastDirty:=Offer.Dirty; LastReason:=Offer.Reason;
        if Offer.Commit then
        begin
          if not Offer.Dirty or not Offer.Presented then raise Exception.Create('Unpresented/clean source commit');
          Inc(Commits);
        end;
      end;
    rmmAction:
      begin
        VerifySelection(Offer);
        if not Offer.Presented or not Offer.HasPressed then raise Exception.Create('Checked action missing exact witness');
        if Offer.Leaf='one' then
        begin
          if FirstChecked=Offer.Pressed then raise Exception.Create('No inverse first toggle');
          FirstChecked:=Offer.Pressed
        end
        else if Offer.Leaf='two' then
        begin
          if SecondChecked=Offer.Pressed then raise Exception.Create('No inverse second toggle');
          SecondChecked:=Offer.Pressed
        end else raise Exception.Create('Unknown source occurrence');
        Inc(Actions);Inc(SourceRevision);LastLeaf:=Offer.Leaf;
        FillSelection(Reply);
      end;
  end;
  Result:=True;
end;

procedure TFixtureProvider.LegacyAction(const Event: TRuneRibbonEvent);
begin
  if Event.Id<>'tab' then Inc(LegacyActions);
end;

constructor TFixture.Create(AOwner: TComponent);
var S: TRuneRibbonSnapshot; D: TRuneManagedMenuDeclarations;
begin
  inherited CreateNew(AOwner);
  Name:='PersistentMenuFixture';
  Caption:='Rune persistent checked native fixture';
  Position:=poScreenCenter;
  ClientWidth:=760;
  ClientHeight:=610;
  FSlot:=TPanel.Create(Self);
  FSlot.Parent:=Self;
  FSlot.Align:=alTop;
  FSlot.BevelOuter:=bvNone;
  FSlot.Height:=MulDiv(StripDips,CurrentPPI,96);
  FBody:=TPanel.Create(Self);
  FBody.Parent:=Self;
  FBody.Align:=alClient;
  FBody.Color:=clLime;
  FBody.ParentBackground:=False;
  FNative:=TButton.Create(Self); FNative.Parent:=FBody;
  FNative.SetBounds(MulDiv(260,CurrentPPI,96),MulDiv(210,CurrentPPI,96),MulDiv(150,CurrentPPI,96),MulDiv(35,CurrentPPI,96));
  FNative.Caption:='Native sibling'; FNative.OnClick:=NativeClicked;
  FAux:=TForm.CreateNew(Self); FAux.Name:='OwnedAuxiliary'; FAux.Caption:='Owned native activation fixture';
  FAux.Width:=320;FAux.Height:=220;FAux.Position:=poScreenCenter;
  FController:=TRuneHostController.Create(Self);
  FController.LoadTree(RuneRibbonOverlayTree('Ribbon',StripDips));
  FController.Ribbon('Ribbon').LoadXml(Xml);
  FProvider:=TFixtureProvider.Create(Self);
  FProvider.Controller:=FController;
  FProvider.ActivationStack:=@FActivationStack;
  FController.Ribbon('Ribbon').OnAction:=FProvider.LegacyAction;
  FOverlay:=TRuneVclRibbonOverlay.Create(Self,FSlot,FController,StripDips,True);
  FBinding:=BindRuneVclManagedMenus(Self,FController,FOverlay,'Ribbon',FProvider);
  SetLength(D,1);
  D[0].Id:='root';
  D[0].Provider:=101; D[0].Profile:=rmpPersistentChecked;
  S:=FController.Ribbon('Ribbon').ReadState;
  FBinding.Menus.RegisterAt(S.Generation,S.Revision,D);
  FTimer:=TTimer.Create(Self);
  FTimer.Enabled:=False;
  FTimer.Interval:=250;
  FTimer.OnTimer:=Timer;
  FOldMessage:=Application.OnMessage; Application.OnMessage:=ObserveMessage;
  OnCloseQuery := RequestClose;
  OnShow:=ShowForm;
end;

destructor TFixture.Destroy;
begin
  Application.OnMessage:=FOldMessage;
  FreeAndNil(FBinding);
  FreeAndNil(FOverlay);
  FreeAndNil(FController);
  FreeAndNil(FProvider);
  inherited;
end;

procedure TFixture.RequestClose(Sender: TObject; var CanClose: Boolean);
begin
  if not CanClose or (FBinding = nil) or FBinding.ReleaseReady then Exit;
  CanClose := False;
  FBinding.BeginRelease;
  if FCloseEvents = nil then FCloseEvents := TApplicationEvents.Create(Self);
  FCloseEvents.OnIdle := CloseWhenReady;
end;

procedure TFixture.CloseWhenReady(Sender: TObject; var Done: Boolean);
begin
  if (FBinding <> nil) and not FBinding.ReleaseReady then Exit;
  FCloseEvents.OnIdle := nil;
  Close;
end;

procedure TFixture.ShowForm(Sender: TObject);
var I: Integer;
begin
  FOverlay.SyncLayout;
  for I:=1 to ParamCount do
    if SameText(ParamStr(I),'--self-test') then FTimer.Enabled:=True;
end;

procedure TFixture.Check(Condition: Boolean; const Text: string);
begin
  Inc(FChecks);
  if not Condition then raise Exception.Create(Text);
end;

procedure TFixture.Pump;
begin
  Application.ProcessMessages;
  // This test runs in a Timer callback; ProcessMessages alone does not drain
  // ForceQueue as Application.Run's normal idle turn does. Dispatch real
  // queued owner work only after native and owner callbacks have unwound.
  if not FController.CallbackActive and not FOverlay.Surface.CallbackActive then
    CheckSynchronize(0);
  if FOverlay.Failed then raise Exception.Create(FOverlay.Failure);
  FController.CheckCallbackError;
  Sleep(8);
end;

function TFixture.GetDiagnosticCounters: string;
begin
  Result:=Format('%d,%d,%d,%d,%d,%d,%d,%d,%s,%s,%s,%d',[FProvider.Requests,FProvider.Opens,
    FProvider.Closes,FProvider.PresentedCloses,FProvider.Actions,FProvider.LegacyActions,FProvider.Commits,FNativeClicks,
    B(FProvider.FirstChecked),B(FProvider.SecondChecked),FProvider.LastLeaf,Ord(FProvider.LastReason)]);
end;

function TFixture.GetDiagnosticPopup: string;
var S: TRuneEmbedPopupSnapshotV1; I: Integer;
begin
  Result:='';
  if not FOverlay.TryGetAppliedPopupWitness(S) then Exit;
  Result:=Format('%d,%d,%d,%d,%d,%d',[S.Session,S.Generation,S.Viewport,S.Frame,S.Popup,S.RectCount]);
  for I:=0 to Integer(S.RectCount)-1 do
    Result:=Result+Format(';%d,%d,%d,%d',[S.Rects[I].Left,S.Rects[I].Top,S.Rects[I].Right,S.Rects[I].Bottom]);
end;

function TFixture.GetDiagnosticReady: Boolean;
begin
  Result:=not FOverlay.Failed and FOverlay.Surface.Enabled and FOverlay.Surface.HasDrawnCurrentSurface;
end;

function TFixture.GetDiagnosticInputAllowed: Boolean;
begin
  Result:=FOverlay.InputAllowed;
end;

procedure TFixture.SetDiagnosticInputAllowed(Value: Boolean);
begin
  FOverlay.InputAllowed:=Value;
end;

procedure TFixture.RememberInput;
var Info:TLastInputInfo;
begin
  Info:=Default(TLastInputInfo);Info.cbSize:=SizeOf(Info);
  Check(GetLastInputInfo(Info),'Cannot read native LastInput guard');FLastInput:=Info.dwTime;
end;

function TFixture.QuietInput:Boolean;
var Info:TLastInputInfo;
begin
  Info:=Default(TLastInputInfo);Info.cbSize:=SizeOf(Info);
  Result:=GetLastInputInfo(Info) and (Info.dwTime=FLastInput);
end;

procedure TFixture.CheckQuiet;
begin
  Check(QuietInput,'Unexpected external physical input; abort before further injection');
end;

procedure TFixture.ClickAt(X,Y: Integer);
var W: HWND; P,Actual: TPoint; Down,Up: TInput;
begin
  CheckQuiet;
  W:=FOverlay.Surface.Handle;
  P:=Point(X,Y);
  // Native Rune input provenance requires the genuine cursor and actual
  // capture sequence, not synthesizing messages into a child from elsewhere.
  Check(GetForegroundWindow=Handle,'The owned physical fixture is not foreground');
  Check(Winapi.Windows.ClientToScreen(W,P) and (WindowFromPoint(P)=W),
    'Physical click would not target the owned Rune region');
  Check(SetCursorPos(P.X,P.Y),'Cannot set the genuine test cursor');
  Pump;RememberInput;
  Check((GetForegroundWindow=Handle) and GetCursorPos(Actual) and (Actual.X=P.X) and (Actual.Y=P.Y) and
    (WindowFromPoint(P)=W),'Owned Rune point changed before physical down');
  CheckQuiet;
  Down:=Default(TInput);
  Up:=Default(TInput);
  Down.Itype:=INPUT_MOUSE;
  Up.Itype:=INPUT_MOUSE;
  Down.mi.dwFlags:=MOUSEEVENTF_LEFTDOWN;
  Up.mi.dwFlags:=MOUSEEVENTF_LEFTUP;
  Check(SendInput(1,Down,SizeOf(TInput))=1,'Physical mouse down was not admitted');
  try
    Pump;RememberInput;
    Check(GetForegroundWindow=Handle,'Unexpected foreground during owned capture');
    Writeln('NATIVE_DOWN focus=',GetFocus,' capture=',GetCapture,' target=',W);
    Flush(Output);
    Check(GetCapture=W,'Actual primary capture was not acquired');
    Check(GetFocus=W,'Actual Rune child did not receive focus');
  finally
    // Always release our actual down, even if a guard failed.
    Check(SendInput(1,Up,SizeOf(TInput))=1,'Physical mouse up was not admitted');
    Pump;RememberInput;
    Writeln('NATIVE_UP focus=',GetFocus,' capture=',GetCapture,' target=',W);
    Flush(Output);
  end;
end;

function TFixture.WaitApplied(Count, MinOpened: Integer): TRuneEmbedPopupSnapshotV1;
var Stop: UInt64; P: TPoint;
begin
  Stop:=GetTickCount64+5000;
  repeat
    Pump;
    if FOverlay.TryGetAppliedPopupWitness(Result) and
      (Result.RectCount=Cardinal(Count)) and (FProvider.Opens>=MinOpened) then
    begin
      P:=Point((Result.Rects[Count-1].Left+Result.Rects[Count-1].Right) div 2,
        (Result.Rects[Count-1].Top+Result.Rects[Count-1].Bottom) div 2);
      Winapi.Windows.ClientToScreen(FOverlay.Surface.Handle,P);
      Check(WindowFromPoint(P)=FOverlay.Surface.Handle,'Applied region is not actual HWND hit target');
      Exit;
    end;
  until GetTickCount64>=Stop;
  raise Exception.CreateFmt('Expected %d actual rectangles; requests=%d opens=%d',[Count,FProvider.Requests,FProvider.Opens]);
end;

procedure TFixture.OpenRoot;
var UntilTime: UInt64;
begin
  UntilTime:=GetTickCount64+5000;
  repeat
    Pump;
    if FOverlay.Surface.Enabled and FOverlay.Surface.HasDrawnCurrentSurface then Break;
  until GetTickCount64>=UntilTime;
  Check(FOverlay.Surface.Enabled and FOverlay.Surface.HasDrawnCurrentSurface,
    'Current strip not ready');
  // Known, actually rendered synthetic large command face at all tested DPI.
  ClickAt(MulDiv(45,CurrentPPI,96),MulDiv(64,CurrentPPI,96));
end;

procedure TFixture.WaitClosed(MinPresentedCloses,ExpectedActions: Integer);
var Stop: UInt64; S: TRuneEmbedPopupSnapshotV1;
begin
  Stop:=GetTickCount64+5000;
  repeat
    Pump;
    S:=FOverlay.Surface.Session.ReadPopupGeometry;
    if (S.Status=RUNE_EMBED_POPUP_CLOSED) and
      (FProvider.PresentedCloses>=MinPresentedCloses) and (FProvider.Actions>=ExpectedActions) then Break;
  until GetTickCount64>=Stop;
  Check(S.Status=RUNE_EMBED_POPUP_CLOSED,'Menu did not close');
  Check(FProvider.PresentedCloses>=MinPresentedCloses,'Missing acknowledged close');
  Check(FProvider.Actions=ExpectedActions,'Action was lost or repeated');
  Check(not FOverlay.TryGetAppliedPopupWitness(S),'Closed popup retained a region witness');
end;

procedure TFixture.Witness(const Phase: string);
var I: Integer; Stop: UInt64;
begin
  Writeln('WITNESS ',Phase,' requested=',FProvider.Requests,' opened=',
    FProvider.Opens,' closed=',FProvider.PresentedCloses,' actions=',FProvider.Actions);
  Flush(Output);
  for I:=1 to ParamCount do
    if SameText(ParamStr(I),'--visual-witness') then
    begin
      Stop:=GetTickCount64+1600;
      repeat Pump until GetTickCount64>=Stop;
      Break;
    end;
end;

procedure TFixture.WndProc(var Message: TMessage);
begin
  // The real form activation edge is observed before generic disarm erases
  // the applied witness. No source command is executed in this native stack.
  if (Message.Msg=WM_ACTIVATE) and (LoWord(Message.WParam)=WA_INACTIVE) and
    (FOverlay<>nil) and not FOverlay.CallbackActive and not (csDestroying in ComponentState) then
  begin
    FActivationStack:=True;
    try
      FOverlay.NotifyDeactivate;
      FOverlay.InputAllowed:=False;
    finally FActivationStack:=False end;
  end;
  inherited WndProc(Message);
end;

procedure TFixture.ObserveMessage(var Msg: TMsg; var Handled: Boolean);
begin
  if Assigned(FOldMessage) then FOldMessage(Msg,Handled);
  if not Handled and (FOverlay<>nil) then FOverlay.ObserveMessage(Msg);
end;

procedure TFixture.NativeClicked(Sender: TObject);
begin
  Inc(FNativeClicks);
end;

procedure TFixture.NativeClick;
var P,Actual:TPoint; I:TInput;
begin
  CheckQuiet;
  Check(GetForegroundWindow=Handle,'Native sibling target owner not foreground');
  P:=Point(FNative.Width div 2,FNative.Height div 2);
  Check(Winapi.Windows.ClientToScreen(FNative.Handle,P) and (WindowFromPoint(P)=FNative.Handle),'Native sibling was covered');
  Check(SetCursorPos(P.X,P.Y),'Cannot set sibling cursor');Pump;RememberInput;
  Check((GetForegroundWindow=Handle) and GetCursorPos(Actual) and (Actual.X=P.X) and (Actual.Y=P.Y) and
    (WindowFromPoint(P)=FNative.Handle),'Owned sibling point changed before physical down');
  CheckQuiet;
  I:=Default(TInput);I.Itype:=INPUT_MOUSE;I.mi.dwFlags:=MOUSEEVENTF_LEFTDOWN;
  Check(SendInput(1,I,SizeOf(I))=1,'Native sibling physical down failed');
  try Pump;RememberInput finally I.mi.dwFlags:=MOUSEEVENTF_LEFTUP;Check(SendInput(1,I,SizeOf(I))=1,'Native sibling physical up failed') end;
  Pump;RememberInput;
end;

procedure TFixture.PressEscape;
var I:TInput;
begin
  CheckQuiet;
  Check(GetForegroundWindow=Handle,'Escape owner not foreground');
  Check(GetFocus=FOverlay.Surface.Handle,'Escape did not have focused Rune child');
  Check(GetAsyncKeyState(VK_ESCAPE)>=0,'Unexpected held Escape key');
  I:=Default(TInput);I.Itype:=INPUT_KEYBOARD;I.ki.wVk:=VK_ESCAPE;
  Check(SendInput(1,I,SizeOf(I))=1,'Actual Escape down failed');
  try Pump;RememberInput finally I.ki.dwFlags:=KEYEVENTF_KEYUP;Check(SendInput(1,I,SizeOf(I))=1,'Actual Escape up failed') end;
  Pump;RememberInput;
end;

procedure TFixture.WaitActions(Expected: Integer);
var Stop:UInt64;
begin
  Stop:=GetTickCount64+5000;
  repeat Pump until (FProvider.Actions>=Expected) or (GetTickCount64>=Stop);
  Check(FProvider.Actions=Expected,'Checked action lost or repeated');
end;

procedure TFixture.ToggleRow(Row,ExpectedActions,ExpectedOpen: Integer);
var Before,After:TRuneEmbedPopupSnapshotV1;R:TRuneEmbedPopupRectV1; Y:Integer;
begin
  Before:=WaitApplied(1,ExpectedOpen);
  R:=Before.Rects[0];
  if Row=0 then Y:=Integer(R.Top)+(Integer(R.Bottom)-Integer(R.Top)) div 4
  else Y:=Integer(R.Bottom)-(Integer(R.Bottom)-Integer(R.Top)) div 4;
  ClickAt((R.Left+R.Right) div 2,Y);WaitActions(ExpectedActions);
  if Row=0 then Check(FProvider.LastLeaf='one','Incorrect first native checkbox row')
  else Check(FProvider.LastLeaf='two','Incorrect second native checkbox row');
  After:=WaitApplied(1,ExpectedOpen);
  Check(After.Popup=Before.Popup,'Checked action incorrectly closed/changed gesture');
  Check(FProvider.Opens=ExpectedOpen,'Checked action reopened provider');
end;

procedure TFixture.RunChecks;
var S:TRuneEmbedPopupSnapshotV1;
begin
  OpenRoot;S:=WaitApplied(1,1);
  ToggleRow(0,1,1);Check(FProvider.FirstChecked,'First accepted state not set');
  ToggleRow(0,2,1);Check(not FProvider.FirstChecked,'Toggle back did not preserve source equality');
  Witness('dirty-back-open');
  PressEscape;WaitClosed(1,2);
  Check((FProvider.Commits=1) and FProvider.LastDirty and (FProvider.LastReason=rmcDismissed),'Sticky dirty Escape exact commit failed');
  Witness('escape-committed');

  OpenRoot;S:=WaitApplied(1,2);PressEscape;WaitClosed(2,2);
  Check((FProvider.Commits=1) and not FProvider.LastDirty,'Clean no-op close executed source commit');

  OpenRoot;S:=WaitApplied(1,3);
  ToggleRow(1,3,3);Check(FProvider.SecondChecked,'Second accepted state not set');
  NativeClick;WaitClosed(3,3);
  Check((FProvider.Commits=2) and (FProvider.LastReason=rmcOutsideObserved) and (FNativeClicks=1),'Actual native outside close/pass-through mismatch');
  Check(GetFocus=FNative.Handle,'Outside native sibling did not retain genuine focus');
  Witness('outside-committed');

  OpenRoot;S:=WaitApplied(1,4);
  ToggleRow(0,4,4);Check(FProvider.FirstChecked,'First source update missing before activation loss');
  CheckQuiet;
  Check(GetForegroundWindow=Handle,'Owner foreground before auxiliary activation');
  FAux.Show;FAux.BringToFront;Check(SetForegroundWindow(FAux.Handle),'Cannot activate exact owned auxiliary');
  Pump;Check(GetForegroundWindow=FAux.Handle,'Auxiliary activation not genuine');
  WaitClosed(4,4);
  Check((FProvider.Commits=3) and (FProvider.LastReason=rmcOwnerDeactivated),'Actual owner deactivation did not commit accepted dirty state exactly once');
  CheckQuiet;
  FAux.Hide;Check(SetForegroundWindow(Handle),'Cannot reactivate exact owner fixture');Pump;
  FOverlay.InputAllowed:=True;FOverlay.SyncLayout;Pump;
  Witness('deactivation-committed');

  OpenRoot;S:=WaitApplied(1,5);ToggleRow(1,5,5);
  FOverlay.InputAllowed:=False;WaitClosed(5,5);
  Check((FProvider.Commits=3) and FProvider.LastDirty and (FProvider.LastReason in [rmcInvalidated,rmcDeactivated]),'Generic disarm incorrectly executed dirty source close');
  Check((FProvider.Requests=5) and (FProvider.Opens=5) and (FProvider.Closes=5) and
    (FProvider.PresentedCloses=5) and (FProvider.Actions=5) and (FProvider.LegacyActions=0),'Exact lifecycle/command count mismatch');
  Witness('invalidated-no-commit');
end;

procedure TFixture.Timer(Sender: TObject);
var CursorBefore: TPoint; HaveCursor: Boolean; Stop: UInt64;
begin
  FTimer.Enabled:=False;
  HaveCursor:=GetCursorPos(CursorBefore);
  try
    Check(GetForegroundWindow=Handle,'Owned fixture not foreground at start'); RememberInput;
    RunChecks;
    FBinding.BeginRelease;
    Stop := GetTickCount64 + 5000;
    repeat
      Pump;
    until FBinding.ReleaseReady or (GetTickCount64 >= Stop);
    Check(FBinding.ReleaseReady, 'Original persistent presenter did not complete its release');
    Writeln('PASS persistent actual checks=',FChecks,' requested=',FProvider.Requests,
      ' opened=',FProvider.Opens,' closed=',FProvider.PresentedCloses,' actions=',FProvider.Actions,
      ' legacy=',FProvider.LegacyActions,' commits=',FProvider.Commits,' native=',FNativeClicks);
  except
    on E: Exception do
    begin
      Writeln('FAIL ',E.ClassName,': ',E.Message);
      ExitCode:=1;
    end;
  end;
  if HaveCursor and (GetForegroundWindow=Handle) and QuietInput then
    SetCursorPos(CursorBefore.X,CursorBefore.Y);
  Close;
end;

var Fixture: TFixture;
begin
  Application.Initialize;
  Application.MainFormOnTaskbar:=True;
  Application.CreateForm(TFixture,Fixture);
{$IFDEF AUTOPILOT}Autopilot.Bridge.Vcl.StartBridge; try{$ENDIF}
  Application.Run;
{$IFDEF AUTOPILOT}finally Autopilot.Bridge.Vcl.StopBridge end;{$ENDIF}
end.
