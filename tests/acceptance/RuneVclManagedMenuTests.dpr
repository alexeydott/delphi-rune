// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneVclManagedMenuTests;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses Winapi.Windows, Winapi.Messages, System.Classes, System.SysUtils, System.Types,
  Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.Graphics,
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
    LastTicket: UInt64;
    function AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean; override;
    function Deliver(const Offer: TRuneManagedMenuOffer; out Reply: TRuneManagedMenuReply): Boolean; override;
    procedure LegacyAction(const Event: TRuneRibbonEvent);
  end;

  TFixture = class(TForm)
  private
    FSlot, FBody: TPanel;
    FController: TRuneHostController;
    FOverlay: TRuneVclRibbonOverlay;
    FProvider: TFixtureProvider;
    FBinding: TRuneVclManagedMenuBinding;
    FTimer: TTimer;
    FChecks: Integer;
    procedure Check(Condition: Boolean; const Text: string);
    procedure ShowForm(Sender: TObject);
    procedure Timer(Sender: TObject);
    procedure Pump;
    procedure ClickAt(X,Y: Integer);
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

function TFixtureProvider.AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean;
begin
  if RuneHostCallbackActive then raise Exception.Create('Validation called inside native callback');
  Result := (Offer.Mount='Ribbon') and (Offer.Ticket>LastTicket) and
    (Length(Offer.Path)>0) and (Offer.Path[0]='root') and
    ((Offer.Provider=101) or (Offer.Provider=202));
end;

function TFixtureProvider.Deliver(const Offer: TRuneManagedMenuOffer;
  out Reply: TRuneManagedMenuReply): Boolean;
begin
  Reply:=Default(TRuneManagedMenuReply);
  if RuneHostCallbackActive or not Controller.CallbackActive then
    raise Exception.Create('Provider did not run in the managed owner turn');
  if Offer.Ticket<=LastTicket then raise Exception.Create('Offer replay');
  LastTicket:=Offer.Ticket;
  case Offer.Kind of
    rmmRequested:
      begin
        Inc(Requests);
        if Offer.Provider=101 then
        begin
          Reply.ContentsXml:='<menuContents><button id="direct" label="Direct" onAction="Do"/>'+
            '<menu id="nested" label="Nested"/></menuContents>';
          SetLength(Reply.Nested,1);
          Reply.Nested[0].Id:='nested';
          Reply.Nested[0].Provider:=202;
        end
        else
          Reply.ContentsXml:='<menuContents><button id="leaf" label="Leaf" onAction="Do"/></menuContents>';
      end;
    rmmOpened:
      begin
        if not Offer.Presented or not Offer.HasNativeWitness then
          raise Exception.Create('Opened did not have an acknowledged actual region');
        Inc(Opens);
      end;
    rmmClosed:
      begin
        Inc(Closes);
        if Offer.Presented then Inc(PresentedCloses)
      end;
    rmmAction:
      begin
        if not Offer.Presented or (Offer.Provider<>202) or (Offer.Leaf<>'leaf') then
          raise Exception.Create('Unexpected source action');
        Inc(Actions);
        LastLeaf:=Offer.Leaf;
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
  Name:='ManagedMenuFixture';
  Caption:='Rune managed menu actual fixture';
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
  FController:=TRuneHostController.Create(Self);
  FController.LoadTree(RuneRibbonOverlayTree('Ribbon',StripDips));
  FController.Ribbon('Ribbon').LoadXml(Xml);
  FProvider:=TFixtureProvider.Create(Self);
  FProvider.Controller:=FController;
  FController.Ribbon('Ribbon').OnAction:=FProvider.LegacyAction;
  FOverlay:=TRuneVclRibbonOverlay.Create(Self,FSlot,FController,StripDips,True);
  FBinding:=BindRuneVclManagedMenus(Self,FController,FOverlay,'Ribbon',FProvider);
  SetLength(D,1);
  D[0].Id:='root';
  D[0].Provider:=101;
  S:=FController.Ribbon('Ribbon').ReadState;
  FBinding.Menus.RegisterAt(S.Generation,S.Revision,D);
  FTimer:=TTimer.Create(Self);
  FTimer.Enabled:=False;
  FTimer.Interval:=250;
  FTimer.OnTimer:=Timer;
  OnShow:=ShowForm;
end;

destructor TFixture.Destroy;
begin
  FreeAndNil(FBinding);
  FreeAndNil(FOverlay);
  FreeAndNil(FController);
  FreeAndNil(FProvider);
  inherited;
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
  Result:=Format('%d,%d,%d,%d,%d,%d,%s',[FProvider.Requests,FProvider.Opens,
    FProvider.Closes,FProvider.PresentedCloses,FProvider.Actions,FProvider.LegacyActions,FProvider.LastLeaf]);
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

procedure TFixture.ClickAt(X,Y: Integer);
var W: HWND; P: TPoint; Down,Up: TInput;
begin
  W:=FOverlay.Surface.Handle;
  P:=Point(X,Y);
  // Native Rune input provenance requires the genuine cursor and actual
  // capture sequence, not synthesizing messages into a child from elsewhere.
  Check(GetForegroundWindow=Handle,'The owned physical fixture is not foreground');
  Check(Winapi.Windows.ClientToScreen(W,P) and (WindowFromPoint(P)=W),
    'Physical click would not target the owned Rune region');
  Check(SetCursorPos(P.X,P.Y),'Cannot set the genuine test cursor');
  Pump;
  Down:=Default(TInput);
  Up:=Default(TInput);
  Down.Itype:=INPUT_MOUSE;
  Up.Itype:=INPUT_MOUSE;
  Down.mi.dwFlags:=MOUSEEVENTF_LEFTDOWN;
  Up.mi.dwFlags:=MOUSEEVENTF_LEFTUP;
  Check(SendInput(1,Down,SizeOf(TInput))=1,'Physical mouse down was not admitted');
  Pump;
  Writeln('NATIVE_DOWN focus=',GetFocus,' capture=',GetCapture,' target=',W);
  Flush(Output);
  try
    Check(GetCapture=W,'Actual primary capture was not acquired');
    Check(GetFocus=W,'Actual Rune child did not receive focus');
  finally
    // Always release our actual down, even if a guard failed.
    Check(SendInput(1,Up,SizeOf(TInput))=1,'Physical mouse up was not admitted');
    Pump;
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

procedure TFixture.RunChecks;
var S,N: TRuneEmbedPopupSnapshotV1; R: TRuneEmbedPopupRectV1;
begin
  OpenRoot;
  S:=WaitApplied(1,1);
  Check(FProvider.Requests=1,'Root request was not exact once');
  Witness('root');
  R:=S.Rects[0];
  ClickAt((R.Left+R.Right) div 2,Integer(R.Bottom)-MulDiv(15,CurrentPPI,96));
  N:=WaitApplied(2,2);
  Check(FProvider.Requests=2,'Nested request was not exact once');
  Check(N.Popup=S.Popup,'Nested region changed root gesture');
  Witness('nested');
  R:=N.Rects[1];
  ClickAt((R.Left+R.Right) div 2,(R.Top+R.Bottom) div 2);
  WaitClosed(2,1);
  Witness('leaf-closed');
  Check((FProvider.LastLeaf='leaf') and (FProvider.LegacyActions=0),'Managed action leaked to legacy route');
  OpenRoot;
  S:=WaitApplied(1,3);
  Check(FProvider.Requests=3,'Reopen rendered cached rows without requesting provider');
  Witness('reopened');
  FOverlay.InputAllowed:=False;
  Check(not FOverlay.TryGetAppliedPopupWitness(N),'Disarm retained actual region authority');
  WaitClosed(3,1);
  Witness('disarmed');
  FOverlay.InputAllowed:=True;
  Check(FProvider.Actions=1,'Dismiss invoked source action');
end;

procedure TFixture.Timer(Sender: TObject);
var CursorBefore: TPoint; HaveCursor: Boolean;
begin
  FTimer.Enabled:=False;
  HaveCursor:=GetCursorPos(CursorBefore);
  try
    RunChecks;
    Writeln('PASS managed actual checks=',FChecks,' requested=',FProvider.Requests,
      ' opened=',FProvider.Opens,' closed=',FProvider.PresentedCloses,' actions=',FProvider.Actions,
      ' legacy=',FProvider.LegacyActions);
  except
    on E: Exception do
    begin
      Writeln('FAIL ',E.ClassName,': ',E.Message);
      ExitCode:=1;
    end;
  end;
  if HaveCursor and (GetForegroundWindow=Handle) then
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
