// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneVclManagedMenuTests;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses Winapi.Windows, Winapi.Messages, System.Classes, System.SysUtils, System.Types,
  Vcl.Forms, Vcl.AppEvnts, Vcl.Controls, Vcl.ExtCtrls, Vcl.Graphics,
  RuneBridge, RuneErrors, RuneRibbon, RuneHostController, RuneEmbeddedVcl, RuneVclRibbonOverlay,
  RuneManagedMenus, RuneVclManagedMenus
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Vcl{$ENDIF};

const
  StripDips = 132;
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">'+
        '<ribbon><tabs><tab id="tab" label="Main"><group id="group" label="Tools">'+
        '<menu id="root" label="Dynamic" size="large"/>'+
        '</group></tab></tabs></ribbon></customUI>';

type
  EInjectedWitness = class(Exception);
  TObservedVclHost = class(TRuneVclHost);
  // Test-only denied guard; no source or native release authorization.
  TMenuHookProbe=class(TComponent)
  public
    function DenyClose:Boolean;
    procedure AfterClose;
    procedure AfterFrame(Sender:TObject);
  end;

  TFixtureProvider = class(TRuneManagedMenuProvider)
  public
    Controller: TRuneHostController;
    Requests, Opens, Closes, PresentedCloses, Actions, LegacyActions: Integer;
    LastLeaf: string;
    LastTicket: UInt64;
    RetireOnRequest: TThreadMethod;
    OpenAccepts, NonterminalAccepts: Integer;
    RequestIDs, ClosedIDs: array[0..15] of UInt64;
    ClosedDepth: array[0..15] of Integer;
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
    FCloseEvents: TApplicationEvents;
    FTimer: TTimer;
    FChecks: Integer;
    FRealWitness: TRuneMenuPresentationCheck;
    FFaultPhase, FReadyChecks: Integer;
    FWaitingTicket, FFaultTicket: UInt64;
    procedure Check(Condition: Boolean; const Text: string);
    procedure RequestClose(Sender: TObject; var CanClose: Boolean);
    procedure CloseWhenReady(Sender: TObject; var Done: Boolean);
    procedure ShowForm(Sender: TObject);
    procedure Timer(Sender: TObject);
    procedure Pump;
    procedure ClickAt(X,Y: Integer);
    procedure OpenRoot;
    function WaitApplied(Count, MinOpened: Integer): TRuneEmbedPopupSnapshotV1;
    procedure WaitClosed(MinPresentedCloses, ExpectedActions: Integer);
    function FaultWitness(const Offer: TRuneManagedMenuOffer): Boolean;
    procedure CheckWitnessError(Phase: Integer);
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
    procedure CheckRetirement(Mode: Integer);
    procedure CheckReservedActionRemoval;
    procedure HoldOffer(AwaitOpened: Boolean);
    procedure CheckProviderLoss;
    procedure CheckUnexpectedOverlayRemoval;
    procedure CheckIndependentMenuHook;
    procedure RetireDuringValidation;
    procedure CheckFormClose;
    procedure CheckActiveRetirement;
    procedure RequireReleaseVeto;
    procedure WaitForRelease;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

function TMenuHookProbe.DenyClose:Boolean;
begin Result:=False end;
procedure TMenuHookProbe.AfterClose;
begin raise Exception.Create('Denied test hook was called for native close')end;
procedure TMenuHookProbe.AfterFrame(Sender:TObject);
begin raise Exception.Create('Retired test hook received a frame')end;

function TFixtureProvider.AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean;
begin
  if RuneHostCallbackActive then raise Exception.Create('Validation called inside native callback');
  if Offer.Kind <> rmmClosed then Inc(NonterminalAccepts);
  if (Offer.Kind = rmmRequested) and Assigned(RetireOnRequest) then RetireOnRequest();
  if Offer.Kind = rmmOpened then Inc(OpenAccepts);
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
        if Requests > High(RequestIDs) then raise Exception.Create('Unexpected request count');
        RequestIDs[Requests] := Offer.Request;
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
        if Closes > High(ClosedIDs) then raise Exception.Create('Unexpected close count');
        ClosedIDs[Closes] := Offer.Request;
        ClosedDepth[Closes] := Length(Offer.Path);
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
var S: TRuneRibbonSnapshot; D: TRuneManagedMenuDeclarations; I: Integer; RegisterDecl: Boolean;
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
  RegisterDecl := True;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--retire-unregistered') then RegisterDecl := False;
  if RegisterDecl then FBinding.Menus.RegisterAt(S.Generation,S.Revision,D);
  FTimer:=TTimer.Create(Self);
  FTimer.Enabled:=False;
  FTimer.Interval:=250;
  FTimer.OnTimer:=Timer;
  OnCloseQuery := RequestClose;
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

function TFixture.FaultWitness(const Offer: TRuneManagedMenuOffer): Boolean;
begin
  if (FFaultTicket <> 0) and (Offer.Ticket = FFaultTicket) then
    raise Exception.Create('The rejected Opened ticket was offered again');
  Result := FRealWitness(Offer);
  if not Result then Exit;
  if FWaitingTicket = 0 then
  begin
    FWaitingTicket := Offer.Ticket;
    Exit(False);
  end;
  Check(Offer.Ticket = FWaitingTicket, 'A false witness changed the ticket');
  Inc(FReadyChecks);
  if FReadyChecks = FFaultPhase then
  begin
    FFaultTicket := Offer.Ticket;
    raise EInjectedWitness.Create('opened witness probe');
  end;
end;

procedure TFixture.CheckWitnessError(Phase: Integer);
var D: TRuneMenuDrainResult; SavedWake, SavedFrame: TNotifyEvent;
  Stop, BeforeWait: UInt64; SawAwait, Caught: Boolean;
begin
  // Manually dispatch this real fixture's offers so the exception returns to this caller.
  Pump;
  SavedWake := FBinding.Menus.OnWake;
  SavedFrame := FOverlay.OnFrameSettled;
  FRealWitness := FBinding.Menus.PresentationCheck;
  FFaultPhase := Phase;
  FBinding.Menus.OnWake := nil;
  FOverlay.OnFrameSettled := nil;
  try
    FBinding.Menus.PresentationCheck := FaultWitness;
    OpenRoot;
    Stop := GetTickCount64 + 5000;
    Caught := False;
    SawAwait := False;
    repeat
      BeforeWait := FWaitingTicket;
      try
        D := FBinding.Menus.DrainOne;
        if (BeforeWait = 0) and (FWaitingTicket <> 0) then
          SawAwait := D = rmdAwaitingPresentation;
      except
        on E: EInjectedWitness do
        begin
          Check(E.Message = 'opened witness probe', 'Witness exception was replaced');
          Caught := True;
        end;
      end;
      if not Caught then Pump;
    until Caught or (GetTickCount64 >= Stop);
    Check(Caught and SawAwait and (FFaultTicket <> 0), 'Expected witnessed Opened was not reached');
    Check(FProvider.OpenAccepts = Phase - 1, 'Wrong number of Opened validations');
    Check(FProvider.Opens = 0, 'Unclaimed Opened reached Deliver');
    // No intervening pump or timeout: a still-live ticket re-enters FaultWitness here.
    D := FBinding.Menus.DrainOne;
    Check(D in [rmdProcessed, rmdIdle], 'Follow-up drain is still blocked');
    Check((FProvider.OpenAccepts = Phase - 1) and (FProvider.Opens = 0),
      'The failed Opened validation or delivery was replayed');
  finally
    FBinding.Menus.PresentationCheck := FRealWitness;
    FBinding.Menus.OnWake := SavedWake;
    FOverlay.OnFrameSettled := SavedFrame;
  end;
  // A failed attestation may still owe the non-presented close from Requested.
  // Wait for the real old popup to retract, then start an independent native gesture.
  WaitClosed(0, 0);
  OpenRoot;
  WaitApplied(1, 1);
  Check((FProvider.Requests = 2) and (FProvider.OpenAccepts = Phase) and
    (FProvider.Opens = 1) and (FProvider.LastTicket > FFaultTicket),
    'A fresh witnessed Opened did not reach its provider exactly once');
  Check((FProvider.Actions = 0) and (FProvider.LegacyActions = 0),
    'Opening the independent gesture invoked a leaf action');
  FOverlay.InputAllowed := False;
  WaitClosed(1, 0);
end;

procedure TFixture.RunChecks;
var S,N: TRuneEmbedPopupSnapshotV1; R: TRuneEmbedPopupRectV1; I: Integer;
begin
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--witness-before-provider') then
    begin
      CheckWitnessError(1);
      Exit;
    end
    else if SameText(ParamStr(I), '--witness-after-provider') then
    begin
      CheckWitnessError(2);
      Exit;
    end;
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

procedure TFixture.CheckReservedActionRemoval;
const MaxWire = 65536;
var S: TRuneEmbedPopupSnapshotV1; R: TRuneEmbedPopupRectV1;
  SavedWake, SavedFrame: TNotifyEvent; Offer: TRuneManagedMenuOffer;
  Stop: UInt64; Json: UTF8String; Bytes: Cardinal; Reserved: Boolean;
begin
  OpenRoot;
  S := WaitApplied(1, 1);
  R := S.Rects[0];
  ClickAt((R.Left + R.Right) div 2, Integer(R.Bottom) - MulDiv(15, CurrentPPI, 96));
  S := WaitApplied(2, 2);
  R := S.Rects[1];
  SavedWake := FBinding.Menus.OnWake;
  SavedFrame := FOverlay.OnFrameSettled;
  FBinding.Menus.OnWake := nil;
  FOverlay.OnFrameSettled := nil;
  try
    ClickAt((R.Left + R.Right) div 2, (R.Top + R.Bottom) div 2);
    Stop := GetTickCount64 + 3000;
    Reserved := False;
    repeat
      SetLength(Json, MaxWire);
      Bytes := 0;
      CheckRune('peek real menu offer', rune_bridge_ribbon_menu_next_v1(
        FOverlay.Surface.Host, PAnsiChar(Json), MaxWire, @Bytes));
      if Bytes > 0 then
      begin
        Check((Bytes >= 2) and (Bytes <= MaxWire) and (Json[Bytes] = #0), 'Unexpected offer size');
        SetLength(Json, Bytes - 1);
        Offer := DecodeRuneManagedMenuOffer(UTF8ToString(Json));
        case Offer.Kind of
          rmmClosed: Check(FBinding.Menus.DrainOne = rmdProcessed, 'Expected original close settlement');
          rmmAction:
            begin
              Check((Offer.Ticket > FProvider.LastTicket) and (Offer.Provider = 202) and
                (Offer.Leaf = 'leaf') and Offer.Presented, 'Unexpected reserved action');
              Reserved := True; // leave the exact native Action unclaimed
            end;
        else
          raise Exception.Create('Unexpected offer after selecting the real leaf');
        end;
      end;
      if not Reserved then Pump;
    until Reserved or (GetTickCount64 >= Stop);
    Check(Reserved and (FProvider.Actions = 0) and (FProvider.PresentedCloses = 2),
      'No real pending leaf action after the two entitled closes');
  finally
    FBinding.Menus.OnWake := SavedWake;
    FOverlay.OnFrameSettled := SavedFrame;
  end;
  // No pump between rearming the previous callbacks and retiring their presenter.
  CheckRetirement(2);
  Check((FProvider.Actions = 0) and (FProvider.LegacyActions = 0),
    'A retired native action was dispatched across presenter replacement');
end;

procedure TFixture.HoldOffer(AwaitOpened: Boolean);
const MaxWire = 65536;
var SavedWake, SavedFrame: TNotifyEvent; Stop: UInt64;
  Wire: UTF8String; N: Cardinal; O: TRuneManagedMenuOffer; Pending: Boolean;
begin
  Pump;
  SavedWake := FBinding.Menus.OnWake;
  SavedFrame := FOverlay.OnFrameSettled;
  FBinding.Menus.OnWake := nil;
  FOverlay.OnFrameSettled := nil;
  try
    OpenRoot;
    Pending := False;
    Stop := GetTickCount64 + 5000;
    repeat
      SetLength(Wire, MaxWire);
      N := 0;
      CheckRune('peek pending lifecycle offer', rune_bridge_ribbon_menu_next_v1(FOverlay.Surface.Host,
        PAnsiChar(Wire), MaxWire, @N));
      if N <> 0 then
      begin
        Check((N >= 2) and (N <= MaxWire) and (Wire[N] = #0), 'Invalid native offer length');
        SetLength(Wire, N - 1);
        O := DecodeRuneManagedMenuOffer(UTF8ToString(Wire));
        case O.Kind of
          rmmRequested:
            if AwaitOpened then Check(FBinding.Menus.DrainOne = rmdProcessed, 'Requested was not claimed')
            else Pending := True;
          rmmOpened: Pending := AwaitOpened;
        else
          raise Exception.Create('Unexpected offer before Opened');
        end;
      end;
      if not Pending then Pump;
    until Pending or (GetTickCount64 >= Stop);
    Check(Pending and (FProvider.Requests = Ord(AwaitOpened)) and (FProvider.Opens = 0) and
      (FBinding.Menus.OutstandingCloses = Ord(AwaitOpened)), 'Actual held offer and its request credit');
  finally
    FBinding.Menus.OnWake := SavedWake;
    FOverlay.OnFrameSettled := SavedFrame;
  end;
end;

procedure TFixture.RequireReleaseVeto;
var Rejected: Boolean; Session,Attachment: UInt64;
  D:TRuneManagedMenus; Credits:Integer; Wake:TNotifyEvent;
  Witness:TRuneMenuPresentationCheck;
begin
  // The dispatcher and owning controller are also public lifecycle endpoints.
  // Keep their exact original identity, provider and transport after a veto.
  D:=FBinding.Menus;Credits:=D.OutstandingCloses;
  Wake:=D.OnWake;Witness:=D.PresentationCheck;
  Session:=FOverlay.Surface.Session.SessionId;
  Attachment:=FOverlay.Surface.AttachmentSerial;
  Rejected:=False;
  try D.Retire
  except on E:ERuneBridgeBusyError do Rejected:=E.Status=RUNE_BUSY end;
  Check(Rejected and(FBinding.Menus=D)and(D.Provider=FProvider)and
    (D.OutstandingCloses=Credits)and
    (TMethod(D.OnWake).Code=TMethod(Wake).Code)and(TMethod(D.OnWake).Data=TMethod(Wake).Data)and
    (TMethod(D.PresentationCheck).Code=TMethod(Witness).Code)and
    (TMethod(D.PresentationCheck).Data=TMethod(Witness).Data),
    'Direct dispatcher Retire must preserve original pending scope');
  Rejected:=False;
  try D.Free
  except on E:ERuneBridgeBusyError do Rejected:=E.Status=RUNE_BUSY end;
  Check(Rejected and(FBinding.Menus=D)and not(csDestroying in D.ComponentState)and
    (D.Provider=FProvider)and(D.OutstandingCloses=Credits)and not FBinding.ReleaseReady,
    'Direct dispatcher Free must veto before original receipt disappears');
  Rejected:=False;
  try
    FController.Free;
    FController:=nil;
  except on E:ERuneBridgeBusyError do Rejected:=E.Status=RUNE_BUSY end;
  Check(Rejected and(FController<>nil)and not(csDestroying in FController.ComponentState)and
    (FBinding.Menus=D)and(FOverlay.Surface.Session<>nil)and
    (FOverlay.Surface.Session.SessionId=Session)and(FOverlay.Surface.AttachmentSerial=Attachment)and
    (D.OutstandingCloses=Credits)and not FBinding.ReleaseReady,
    'Controller Free must veto before attempting native detach or destroying its dispatcher');
  Rejected := False;
  try
    FBinding.Free;
    FBinding := nil; // keep a failed regression safely destructible
  except
    on E: ERuneBridgeBusyError do Rejected := E.Status = RUNE_BUSY;
  end;
  Check(Rejected and (FBinding <> nil) and not (csDestroying in FBinding.ComponentState),
    'Binding-first Free did not veto before destruction');
  Rejected := False;
  try
    FOverlay.Free;
    FOverlay := nil;
  except
    on E: ERuneBridgeBusyError do Rejected := E.Status = RUNE_BUSY;
  end;
  Check(Rejected and (FOverlay <> nil) and not (csDestroying in FOverlay.ComponentState),
    'Presenter-first Free did not veto before destroying its session');
  Session := FOverlay.Surface.Session.SessionId;
  Rejected := False;
  try
    FOverlay.Surface.Close;
  except
    on E: ERuneBridgeBusyError do Rejected := E.Status = RUNE_BUSY;
  end;
  Check(Rejected and (FOverlay.Surface.Session <> nil) and (FOverlay.Surface.Session.SessionId = Session),
    'Direct child Close lost the native session or its close credit');
  Rejected := False;
  try
    FOverlay.Surface.Free;
  except
    on E: ERuneBridgeBusyError do Rejected := E.Status = RUNE_BUSY;
  end;
  Check(Rejected and (FOverlay.Surface <> nil) and not (csDestroying in FOverlay.Surface.ComponentState) and
    (FOverlay.Surface.Session.SessionId = Session), 'Child destruction did not veto before detach');
end;

procedure TFixture.WaitForRelease;
var Stop: UInt64;
begin
  Stop := GetTickCount64 + 5000;
  repeat
    if (FOverlay <> nil) and not FOverlay.Failed and (FOverlay.Surface <> nil) then Pump
    else
    begin
      Application.ProcessMessages;
      if not FController.CallbackActive then CheckSynchronize(0);
      FController.CheckCallbackError;
      Sleep(8);
    end;
    if FBinding.ReleaseReady then Exit;
  until GetTickCount64 >= Stop;
  Check(False, 'No real closed frame and terminal settlement for the retiring presenter');
end;

procedure TFixture.RetireDuringValidation;
begin
  FProvider.RetireOnRequest := nil;
  Check(FBinding.Menus.Active, 'Expected actual provider validation');
  FBinding.BeginRelease;
  Check(not FOverlay.InputAllowed and not FBinding.ReleaseReady, 'Active release did not disarm immediately');
end;

procedure TFixture.CheckFormClose;
begin
  OpenRoot;
  WaitApplied(1, 1);
  Check(not CloseQuery and (FBinding <> nil) and not FOverlay.InputAllowed,
    'The form accepted destruction before its original close could settle');
  WaitForRelease;
  Check(CloseQuery and (FProvider.Closes = 1) and (FProvider.PresentedCloses = 1) and
    (FProvider.Actions = 0), 'The normal form-close path lost or repeated its original close');
end;

procedure TFixture.CheckActiveRetirement;
begin
  HoldOffer(False);
  FProvider.RetireOnRequest := RetireDuringValidation;
  Check(FBinding.Menus.DrainOne = rmdProcessed, 'Expected the held native request to be declined');
  WaitForRelease;
  Check((FProvider.NonterminalAccepts = 1) and (FProvider.Requests = 0) and
    (FProvider.Opens = 0) and (FProvider.Closes = 0) and (FProvider.Actions = 0),
    'A validating request was claimed or delivered after its own retirement');
end;

procedure TFixture.CheckProviderLoss;
var D: TRuneManagedMenus;
begin
  OpenRoot;
  WaitApplied(1, 1);
  D := FBinding.Menus;
  Check(D.OutstandingCloses = 1, 'Missing original provider credit');
  FBinding.BeginRelease;
  FController.Ribbon('Ribbon').OnAction := nil;
  FreeAndNil(FProvider);
  Check((D.Provider = nil) and (D.OutstandingCloses = 0) and (D.DrainOne = rmdIdle),
    'A destroyed provider retained dispatch authority');
  WaitForRelease;
  Check(not Assigned(D.OnWake) and not Assigned(D.PresentationCheck), 'Provider loss left stale hooks');
  // True original opRemove, not dispatcher loss, permits terminal retirement.
  D.CheckCanRetire;
  D.Retire;
  D.Free; // controller observes exact child removal; no provider call or replay
  Check(FBinding.ReleaseReady and(FBinding.Menus=nil),'Genuine provider removal permits final dispatcher destruction');
end;

procedure TFixture.CheckUnexpectedOverlayRemoval;
var D:TRuneManagedMenus;Rejected:Boolean;Stop:UInt64;
begin
  D:=FBinding.Menus;
  Stop:=GetTickCount64+5000;
  repeat Pump until FOverlay.HasCurrentClosedMenuFrame or(GetTickCount64>=Stop);
  Check(FOverlay.HasCurrentClosedMenuFrame and(D.OutstandingCloses=0)and D.NoPendingOffer,
    'Expected original current idle zero-credit fixture');
  // Actual owner weak removal, not the guarded overlay destructor/Close.
  // Keep the old object alive for safe cleanup after actual source loss.
  RemoveComponent(FOverlay);
  Check(FOverlay.Owner=nil,'Unexpected owner removal did not occur');
  // This is a real local retirement, not a successful native close. The
  // original former overlay is still alive and may receive owner messages.
  Application.ProcessMessages;
  if not FController.CallbackActive then CheckSynchronize(0);
  FController.CheckCallbackError;
  Check(not Assigned(FOverlay.OnFrameSettled) and not FOverlay.InputAllowed,
    'Removed but live overlay retained its old frame hook or input authority');
  Check(not FBinding.ReleaseReady,'Unknown overlay removal became successful release with a live provider');
  Rejected:=False;
  try FBinding.BeginRelease
  except on E:ERuneProtocolError do Rejected:=True end;
  Check(Rejected and not FBinding.ReleaseReady and(D.Provider=FProvider),
    'Unknown lost endpoint must retain the original living source debt');
  // Explicit source destruction is a different terminal path; never invoke
  // an invented close or restore/replace its authority.
  FController.Ribbon('Ribbon').OnAction:=nil;
  FreeAndNil(FProvider);
  WaitForRelease;
  Check(FBinding.ReleaseReady and(D.Provider=nil)and(D.OutstandingCloses=0),
    'Actual original source removal did not settle abandonment');
  // Reverse the former fixture order: the precise old overlay and native
  // child now outlive the retired binding. Never keep a method to freed data.
  FreeAndNil(FBinding);
  Check((FOverlay<>nil)and(FOverlay.Surface<>nil)and not Assigned(FOverlay.OnFrameSettled)and
    not FOverlay.InputAllowed,'Live former overlay retained destroyed binding callback');
  FOverlay.Surface.RequestFrame; // old terminal scope never rearms input
  Application.ProcessMessages; // actual ordinary message, no new source work
  Check(not Assigned(FOverlay.OnFrameSettled)and not FOverlay.InputAllowed,
    'Old frame delivery recreated a retired binding hook');
  FOverlay.Surface.Close; // ordinary borrowed session Close, no old method
  Check(FOverlay.Surface.Session=nil,'Old surface could not close independently of the freed binding');
  FreeAndNil(FOverlay)
end;

procedure TFixture.CheckIndependentMenuHook;
var Probe:TMenuHookProbe;
begin
  // Settle the real original native transport first. The following probe
  // owns no source, never grants close and exercises only weak hook lifetime.
  FBinding.BeginRelease;WaitForRelease;FreeAndNil(FBinding);
  Probe:=TMenuHookProbe.Create(Self);
  try
    Check(FOverlay.Owner=Probe.Owner,'Expected same nonnil component owner');
    FOverlay.InstallMenuReleaseGuard(Probe.DenyClose,Probe.AfterClose,Probe.AfterFrame);
    FOverlay.OnFrameSettled:=Probe.AfterFrame;
    Check(Assigned(FOverlay.OnFrameSettled),'Probe frame hook not installed');
    // The former overlay is no longer a sibling. No binding exists to
    // explicitly disconnect it. Same-owner weak-link elision must not matter.
    RemoveComponent(FOverlay);
    Check(FOverlay.Owner=nil,'Independent watch test owner removal failed');
    FreeAndNil(Probe);
    Check(not Assigned(FOverlay.OnFrameSettled)and FOverlay.Failed and not FOverlay.InputAllowed,
      'Independent actual receiver destruction left a live old guard or frame hook');
    FOverlay.Surface.RequestFrame;
    Application.ProcessMessages;
    Check(not Assigned(FOverlay.OnFrameSettled)and not FOverlay.InputAllowed,
      'Former overlay regained retired receiver frame hook');
    FOverlay.Surface.Close;
    Check(FOverlay.Surface.Session=nil,'Former overlay native close retained old denied guard');
    FreeAndNil(FOverlay)
  finally Probe.Free end
end;

procedure TFixture.CheckRetirement(Mode: Integer);
var D: TRuneManagedMenus; NewDecl: TRuneManagedMenuDeclarations; State: TRuneRibbonSnapshot;
  OldBinding: TRuneVclManagedMenuBinding; ReplacementParent: TPanel;
  S: TRuneEmbedPopupSnapshotV1; R: TRuneEmbedPopupRectV1;
  OldSession, OldAttachment, OldDraw, Stop: UInt64; OldGeneration: Cardinal;
  Wake: TNotifyEvent; WitnessHook: TRuneMenuPresentationCheck;
  BeforeCloses, BeforeOpens, BeforeRequests, BeforeAccepts, ExpectedCloses, ExpectedPresented, I: Integer;
  Rejected: Boolean;
begin
  // 0 virgin, 1 presented, 2 actual reserved action, 3 unclaimed Opened,
  // 4 nested presented roots, 5 HWND recreation and structural reparent, 6 unclaimed Requested,
  // 7 direct virgin presenter Free, 8 direct virgin child Free with a surviving presenter.
  D := FBinding.Menus;
  if Mode in [1, 4, 5] then
  begin
    OpenRoot;
    S := WaitApplied(1, 1);
    if Mode = 1 then
    begin
      // Negative comparison only. The last actual native draw contained the original visible popup.
      S.Status := RUNE_EMBED_POPUP_CLOSED;
      S.Popup := 0;
      S.RectCount := 0;
      Check(not TObservedVclHost(FOverlay.Surface).MatchesClosedPopupDraw(S),
        'A logical Closed on the same frame passed as a drawn closed popup');
    end;
    if Mode = 4 then
    begin
      R := S.Rects[0];
      ClickAt((R.Left + R.Right) div 2, Integer(R.Bottom) - MulDiv(15, CurrentPPI, 96));
      WaitApplied(2, 2);
    end;
  end
  else if Mode in [3, 6] then HoldOffer(Mode = 3);
  BeforeCloses := FProvider.Closes;
  BeforeOpens := FProvider.Opens;
  BeforeAccepts := FProvider.NonterminalAccepts;
  BeforeRequests := FProvider.Requests;
  ExpectedCloses := D.OutstandingCloses;
  ExpectedPresented := FProvider.PresentedCloses + ExpectedCloses;
  if Mode = 3 then Dec(ExpectedPresented); // Requested earned Closed, without a presented Opened
  Check(((Mode in [0, 2, 6, 7, 8]) and (ExpectedCloses = 0)) or
    ((Mode in [1, 3, 5]) and (ExpectedCloses = 1)) or ((Mode = 4) and (ExpectedCloses = 2)),
    'Initial exact native close credit count');
  if Mode = 0 then
  begin
    Stop := GetTickCount64 + 5000;
    repeat
      Pump;
      if FOverlay.HasCurrentClosedMenuFrame then Break;
    until GetTickCount64 >= Stop;
    Check(FOverlay.HasCurrentClosedMenuFrame, 'Expected the original already-closed applied Drawn');
  end;
  if FOverlay.HasCurrentClosedMenuFrame then
    Check(FOverlay.Surface.Session.ReadPopupGeometry.Frame <> 0, 'Never-drawn popup mode supplied a closed receipt');
  OldDraw := FOverlay.Surface.DrawnFrames;
  OldSession := FOverlay.Surface.Session.SessionId;
  OldAttachment := FOverlay.Surface.AttachmentSerial;
  OldGeneration := FOverlay.Surface.Session.Generation;
  if Mode in [7, 8] then
  begin
    if Mode = 7 then FreeAndNil(FOverlay) else FOverlay.Surface.Free;
    Check((D.DrainOne = rmdIdle) and (D.OutstandingCloses = 0), 'Removed surface retained authority');
    WaitForRelease;
    if Mode = 8 then Check(FOverlay.Failed and (FOverlay.Surface = nil), 'Child removal left a usable presenter');
  end
  else
  begin
    if Mode <> 0 then RequireReleaseVeto;
    Check((FOverlay.Surface.Session.SessionId = OldSession) and
      (FOverlay.Surface.AttachmentSerial = OldAttachment), 'Veto consumed the original session');
    if Mode = 5 then
    begin
      ReplacementParent := TPanel.Create(Self);
      ReplacementParent.Parent := Self;
      ReplacementParent.Visible := False;
      FSlot.Parent := ReplacementParent;
      Rejected := False;
      try
        try FBinding.BeginRelease
        except on ERuneProtocolError do Rejected := True end;
        Check(Rejected and (D.OutstandingCloses = 1), 'Reparent spent the original credit');
      finally
        FSlot.Parent := Self;
        FreeAndNil(ReplacementParent);
      end;
    end;
    FBinding.BeginRelease;
    FBinding.BeginRelease;
    Check(not FBinding.ReleaseReady and not FOverlay.InputAllowed and not FOverlay.Surface.Enabled,
      'Retirement must disarm synchronously and await an actual owner turn');
    RequireReleaseVeto;
    if Mode in [2, 3, 6] then
    begin
      D.DrainOne; // public entry point must obey the same terminal policy as the posted binding
      Check(FProvider.NonterminalAccepts = BeforeAccepts, 'Retired offer reached provider validation');
    end;
    if Mode = 5 then
    begin
      FOverlay.Surface.RecreateSurface;
      FOverlay.SyncLayout;
      Check((FOverlay.Surface.Session.SessionId = OldSession) and
        (FOverlay.Surface.AttachmentSerial = OldAttachment) and
        (FOverlay.Surface.Session.Generation <> OldGeneration) and not FOverlay.HasCurrentClosedMenuFrame,
        'A closed-frame receipt survived HWND replacement');
    end;
    WaitForRelease;
    Check(FOverlay.HasCurrentClosedMenuFrame, 'Prepared release lacks a current actual closed frame');
    S := FOverlay.Surface.Session.ReadPopupGeometry;
    Check(TObservedVclHost(FOverlay.Surface).MatchesClosedPopupDraw(S), 'Current popup disagrees with actual at-draw geometry');
    if Mode in [1, 4, 5] then
      Check(FOverlay.Surface.DrawnFrames > OldDraw, 'An idle notification was counted as a post-popup draw');
  end;
  Check((D.OutstandingCloses = 0) and not Assigned(D.OnWake) and not Assigned(D.PresentationCheck),
    'Ready lacks exact terminal cleanup');
  Check((FProvider.NonterminalAccepts = BeforeAccepts) and
    (FProvider.Requests = BeforeRequests) and (FProvider.Opens = BeforeOpens) and
    (FProvider.Actions = 0) and (FProvider.LegacyActions = 0), 'Source delivery after retirement');
  Check((FProvider.Closes = BeforeCloses + ExpectedCloses) and (FProvider.PresentedCloses = ExpectedPresented),
    'Every owed close must settle once with its original presented bit');
  for I := 0 to ExpectedCloses - 1 do
    Check((FProvider.ClosedIDs[BeforeCloses + I] = FProvider.RequestIDs[BeforeRequests - 1 - I]) and
      (FProvider.ClosedDepth[BeforeCloses + I] = ExpectedCloses - I), 'Close order or request identity');
  FBinding.BeginRelease; // already ready is idempotent
  OldBinding := FBinding;
  FBinding := nil;
  FreeAndNil(FOverlay);
  FreeAndNil(FOverlay);
  D.CheckCanRetire; // prior exact release survives actual native GUI-scope detach
  Check(D.OutstandingCloses=0,'Released dispatcher retains no debt after surface detach');
  if Mode = 5 then
  begin
    ReplacementParent := TPanel.Create(Self);
    ReplacementParent.Parent := Self;
    ReplacementParent.Align := alClient;
    FBody.Parent := ReplacementParent;
    FSlot.Parent := ReplacementParent;
  end;
  FOverlay := TRuneVclRibbonOverlay.Create(Self, FSlot, FController, StripDips, True);
  FBinding := BindRuneVclManagedMenus(Self, FController, FOverlay, 'Ribbon', FProvider);
  Check(FBinding.Menus = D, 'Successor lost the original controller/dispatcher');
  Wake := D.OnWake;
  WitnessHook := D.PresentationCheck;
  FreeAndNil(OldBinding);
  FreeAndNil(OldBinding);
  Check(Assigned(Wake) and Assigned(WitnessHook) and
    (TMethod(D.OnWake).Code = TMethod(Wake).Code) and (TMethod(D.OnWake).Data = TMethod(Wake).Data) and
    (TMethod(D.PresentationCheck).Code = TMethod(WitnessHook).Code) and
    (TMethod(D.PresentationCheck).Data = TMethod(WitnessHook).Data), 'Old Free disarmed its successor');
  State := FController.Ribbon('Ribbon').ReadState;
  SetLength(NewDecl, 1);
  NewDecl[0].Id := 'root';
  NewDecl[0].Provider := 101;
  D.RegisterAt(State.Generation, State.Revision, NewDecl);
  OpenRoot;
  WaitApplied(1, BeforeOpens + 1);
  FBinding.BeginRelease;
  WaitForRelease;
end;

procedure TFixture.Timer(Sender: TObject);
var CursorBefore: TPoint; HaveCursor: Boolean; I, TestMode: Integer;
begin
  FTimer.Enabled:=False;
  HaveCursor:=GetCursorPos(CursorBefore);
  try
    TestMode := -1;
    for I := 1 to ParamCount do
      if SameText(ParamStr(I), '--retire-idle-presenter') then TestMode := 0
      else if SameText(ParamStr(I), '--retire-open-presenter') then TestMode := 1
      else if SameText(ParamStr(I), '--retire-reserved-action') then TestMode := 2
      else if SameText(ParamStr(I), '--retire-pending-opened') then TestMode := 3
      else if SameText(ParamStr(I), '--retire-nested') then TestMode := 4
      else if SameText(ParamStr(I), '--retire-reparent') then TestMode := 5
      else if SameText(ParamStr(I), '--retire-pending-requested') then TestMode := 6
      else if SameText(ParamStr(I), '--retire-direct-presenter') then TestMode := 7
      else if SameText(ParamStr(I), '--retire-direct-child') then TestMode := 8
      else if SameText(ParamStr(I), '--retire-provider-loss') then TestMode := 9
      else if SameText(ParamStr(I), '--retire-unregistered') then TestMode := 0
      else if SameText(ParamStr(I), '--retire-during-validation') then TestMode := 10
      else if SameText(ParamStr(I), '--retire-form-close') then TestMode := 11
      else if SameText(ParamStr(I), '--retire-unexpected-overlay-removal') then TestMode := 12
      else if SameText(ParamStr(I), '--retire-independent-menu-hook') then TestMode := 13;
    if TestMode < 0 then RunChecks
    else if TestMode = 2 then CheckReservedActionRemoval
    else if TestMode = 9 then CheckProviderLoss
    else if TestMode = 10 then CheckActiveRetirement
    else if TestMode = 11 then CheckFormClose
    else if TestMode = 12 then CheckUnexpectedOverlayRemoval
    else if TestMode = 13 then CheckIndependentMenuHook
    else CheckRetirement(TestMode);
    if (FBinding<>nil)and not FBinding.ReleaseReady then
    begin
      FBinding.BeginRelease;
      WaitForRelease;
    end;
    if FProvider = nil then Writeln('PASS provider loss checks=', FChecks)
    else Writeln('PASS managed actual checks=',FChecks,' requested=',FProvider.Requests,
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
