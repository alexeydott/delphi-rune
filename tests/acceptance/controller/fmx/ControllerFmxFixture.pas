// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ControllerFmxFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, Winapi.Messages, FMX.Forms, FMX.Types, FMX.Controls, FMX.StdCtrls, FMX.Edit,
  RuneHostController, RuneControllerFmx, RuneEmbeddedFmx, RuneRibbon;

type
  TAppObserver = class
  public
    IdleCalls, ExceptionCalls: Integer;
    LastError: string;
    InNativeError: Boolean;
    procedure Idle(Sender: TObject; var Done: Boolean);
    procedure Error(Sender: TObject; E: Exception);
    function Intact: Boolean;
  end;

  TSlotAccess = class(TRuneFmxHost)
  public
    procedure RecreateNative;
  end;

  TErrorSink = class(TComponent)
  public
    procedure Receive(S: TObject; E: Exception);
  end;

  TControllerFmxForm = class(TForm)
  private
    FHost: TRuneHostController;
    FSlot: TSlotAccess;
    FBinding: TRuneFmxBinding;
    FTitle: TEdit;
    FId, FMode, FLocalError: string;
    FClicks, FLocalErrors, FBusy, FStale, FStaleOwnerErrors: Integer;
    FInHandler, FCross, FABA, FABAReuse, FNestedWork, FNestedWrong: Boolean;
    FPostWnd: NativeUInt;
    FNestedCount: Integer;
    procedure ProbeWnd(var M: Winapi.Messages.TMessage);
    procedure RawAction(Sender: TObject; const E: TRuneHostEvent);
    procedure CheckABA;
    procedure CheckWorker;
    procedure Command(const E: TRuneRibbonEvent);
    procedure LocalError(S: TObject; E: Exception);
    procedure NativeButton(S: TObject);
    procedure ModeButton(S: TObject);
    procedure ReleaseStale;
    function Info: string;
  public
    constructor Build(const Id: string; ControllerFirst: Boolean);
    destructor Destroy; override;
    function NativeActive: Boolean;
  published
    property State: string read Info;
  end;

var
  FixtureApp: TAppObserver;
  AForm, BForm: TControllerFmxForm;

implementation

uses System.Math, Winapi.Windows, System.UITypes, FMX.Edit.Win, FMX.Controls.Presentation,
  RuneBridge, RuneEmbedded, RuneErrors;

const
  Tree = '{"kind":"form","name":"Native","w":700,"h":165,"fmx_layout":true,' +
    '"children":[{"kind":"ribbon","name":"Tools","align":"top","x":0,"y":0,"w":700,"h":132},{"kind":"button","name":"NestedPump","x":510,"y":145,"w":110,"h":15,"text":"Nested callback"}]}';
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' + '<tab id="home" label="Home"><group id="docs" label="Document">' +
    '<button id="apply" label="Apply" size="large" onAction="Apply"/>' + '</group></tab></tabs></ribbon></customUI>';

procedure TAppObserver.Idle(Sender: TObject; var Done: Boolean);
begin
  Inc(IdleCalls);
  Done := True
end;

procedure TAppObserver.Error(Sender: TObject; E: Exception);
begin
  Inc(ExceptionCalls);
  LastError := E.ClassName + ': ' + E.Message;
  InNativeError := ((AForm <> nil) and AForm.NativeActive) or ((BForm <> nil) and BForm.NativeActive);
end;

function TAppObserver.Intact: Boolean;
var
  U, V: FMX.Forms.TIdleEvent;
  M, N: FMX.Forms.TExceptionEvent;
begin
  U := Application.OnIdle;
  V := Idle;
  M := Application.OnException;
  N := Error;
  Result := (TMethod(U).Code = TMethod(V).Code) and (TMethod(U).Data = TMethod(V).Data) and (TMethod(M).Code = TMethod(N).Code) and (TMethod(M).Data = TMethod(N).Data);
end;

procedure TSlotAccess.RecreateNative;
begin
  ReloadPresentation
end;

constructor TControllerFmxForm.Build(const Id: string; ControllerFirst: Boolean);
var
  B: TButton;
  i: Integer;
const
  Actions: array [0 .. 14] of string = ('NativeUpdate', 'ArmFault', 'ArmBusy', 'Recreate', 'ArmStale', 'Detach', 'Rebind', 'FreeController', 'OwnerClose', 'NativeClose', 'ArmNested', 'RecipientGone',
    'RawABA', 'WrongThread', 'ReplaceController');
begin
  inherited CreateNew(nil);
  FId := Id;
  Name := Id + 'Form';
  Caption := 'Controller FMX ' + Id;
  ClientWidth := 740;
  ClientHeight := 420;
  if ControllerFirst then
    FHost := TRuneHostController.Create(Self);
  FSlot := TSlotAccess.Create(Self);
  FSlot.Name := 'RibbonSlot';
  FSlot.Parent := Self;
  FSlot.Align := TAlignLayout.Top;
  FSlot.Height := 165;
  if not ControllerFirst then
    FHost := TRuneHostController.Create(Self);
  FTitle := TEdit.Create(Self);
  FTitle.Name := 'NativeTitle';
  FTitle.ControlType := FMX.Controls.TControlType.Platform;
  FTitle.Parent := Self;
  FTitle.SetBounds(12, 174, 674, 30);
  FTitle.Text := 'Initial ' + Id;
  for i := Low(Actions) to High(Actions) do
  begin
    B := TButton.Create(Self);
    B.Name := Actions[i];
    B.Text := Actions[i];
    B.Parent := Self;
    B.SetBounds(12 + (i mod 4) * 172, 225 + (i div 4) * 42, 160, 31);
    if i = 0 then
      B.OnClick := NativeButton
    else
      B.OnClick := ModeButton;
  end;
  FHost.LoadTree(Tree);
  FHost.Ribbon('Tools').LoadXml(Xml);
  FHost.SetRibbonHandler('Tools', rhAction, Command);
  FHost.OnControlEvent := RawAction;
  FBinding := BindRuneFmx(FHost, FSlot);
  if Id = 'Alpha' then
  begin
    FBinding.WatchErrors(Self, LocalError);
    FPostWnd := System.Classes.AllocateHWnd(ProbeWnd);
    Winapi.Windows.SetParent(FPostWnd, HWND_MESSAGE);
  end;
end;

function TControllerFmxForm.NativeActive: Boolean;
begin
  Result := FInHandler or ((FHost <> nil) and FHost.CallbackActive)
end;

procedure TControllerFmxForm.NativeButton(S: TObject);
begin
  FHost.Ribbon('Tools').SetLabel('apply', 'From ' + FId);
  FTitle.Text := 'Native ' + FId;
end;

procedure TControllerFmxForm.Command(const E: TRuneRibbonEvent);
var
  Mode: string;
  Queued: TThreadMethod;
begin
  if E.Callback <> 'Apply' then
    Exit;
  FInHandler := True;
  try
    Inc(FClicks);
    Mode := FMode;
    FMode := '';
    if Mode = 'ArmFault' then
      raise Exception.Create('Intentional ' + FId + ' application error');
    if Mode = 'ArmNested' then
    begin
      // An already posted application message runs before FMX's ForceQueue wake posts WM_NULL.
      if not PostMessage(FPostWnd, WM_APP + 167, 0, 0) then
        RaiseLastOSError;
      raise Exception.Create('Deferred across another Rune callback');
    end;
    if Mode = 'ArmBusy' then
    begin
      try
        FBinding.Free;
        FBinding := nil
      except
        on ERuneBridgeBusyError do
          Inc(FBusy)
      end;
      if FBinding = nil then
        raise Exception.Create('Unsafe in-callback disposal was accepted');
    end;
    if Mode = 'ArmStale' then
    begin
      // Execute first within the same CheckSynchronize local batch as the pending error ticket.
      Queued := ReleaseStale;
      TThread.ForceQueue(nil, Queued);
      raise Exception.Create('Pending error during binding retirement');
    end;
    FTitle.Text := 'Ribbon ' + FId + ' ' + IntToStr(FClicks);
  finally
    FInHandler := False
  end;
end;

procedure TControllerFmxForm.LocalError(S: TObject; E: Exception);
begin
  Inc(FLocalErrors);
  FLocalError := E.Message;
  if NativeActive then
    FLocalError := 'WRONG native depth: ' + FLocalError;
end;

procedure TControllerFmxForm.ReleaseStale;
begin
  FreeAndNil(FBinding);
  try
    FHost.CheckCallbackError
  except
    on ERuneDispatchError do
      Inc(FStaleOwnerErrors)
  end;
  FBinding := BindRuneFmx(FHost, FSlot);
  FBinding.WatchErrors(Self, LocalError);
  Inc(FStale);
end;

procedure TErrorSink.Receive(S: TObject; E: Exception);
begin
  raise Exception.Create('Disposed receiver invoked')
end;

destructor TControllerFmxForm.Destroy;
begin
  if FPostWnd <> 0 then
  begin
    System.Classes.DeallocateHWnd(FPostWnd);
    FPostWnd := 0
  end;
  inherited;
end;

procedure TControllerFmxForm.ProbeWnd(var M: Winapi.Messages.TMessage);
begin
  if M.Msg = WM_APP + 167 then
  begin
    BForm.FHost.Press('NestedPump');
    M.Result := 0
  end
  else
    M.Result := DefWindowProc(FPostWnd, M.Msg, M.WParam, M.LParam);
end;

procedure TControllerFmxForm.RawAction(Sender: TObject; const E: TRuneHostEvent);
var
  Before: Integer;
begin
  if E.ControlId <> 'NestedPump' then
    Exit;
  Inc(FNestedCount);
  Before := AForm.FLocalErrors;
  FNestedWork := FHost.CallbackActive and CheckSynchronize(0);
  FNestedWrong := (AForm.FLocalErrors <> Before) or CheckSynchronize(0);
end;

procedure TControllerFmxForm.CheckABA;
var
  Other: TRuneHostController;
  L: TRuneHostLease;
  Raw: PRuneHost;
  Old, New: Pointer;
  OldSerial, NewSerial: UInt64;
begin
  Other := TRuneHostController.Create(nil);
  try
    Other.LoadTree(Tree);
    Other.Ribbon('Tools').LoadXml(Xml);
    Raw := Other.BeginAttach(L);
    try
      Old := Pointer(FSlot.Adapter);
      OldSerial := FSlot.AttachmentSerial;
      FSlot.DetachHost;
      FSlot.AttachHost(Raw);
      New := Pointer(FSlot.Adapter);
      NewSerial := FSlot.AttachmentSerial;
      FABAReuse := Old = New;
      FBinding.Close;
      FABA := (NewSerial > OldSerial) and (FSlot.AttachmentSerial = NewSerial) and (New = Pointer(FSlot.Adapter)) and not FHost.Attached;
    finally
      FSlot.DetachHost;
      Other.EndAttach(L);
    end;
  finally
    Other.Free
  end;
  FreeAndNil(FBinding);
  FBinding := BindRuneFmx(FHost, FSlot);
  FBinding.WatchErrors(Self, LocalError);
end;

procedure TControllerFmxForm.CheckWorker;
var
  W: TThread;
  N: Integer;
  Blocked: Boolean;
begin
  N := FSlot.ComponentCount;
  Blocked := False;
  W := TThread.CreateAnonymousThread(
    procedure
    var
      Temp: TRuneFmxBinding;
    begin
      try
        Temp := BindRuneFmx(FHost, FSlot);
        Temp.Free
      except
        on ERuneBridgeThreadError do
          Blocked := True
      end;
    end);
  W.FreeOnTerminate := False;
  try
    W.Start;
    W.WaitFor
  finally
    W.Free
  end;
  FCross := Blocked and (FSlot.ComponentCount = N);
end;

procedure TControllerFmxForm.ModeButton(S: TObject);
var
  N: string;
  Sink: TErrorSink;
begin
  N := TComponent(S).Name;
  if N = 'RecipientGone' then
  begin
    Sink := TErrorSink.Create(Self);
    FBinding.WatchErrors(Sink, Sink.Receive);
    Sink.Free
  end
  else if N = 'RawABA' then
    CheckABA
  else if N = 'WrongThread' then
    CheckWorker
  else if N = 'Recreate' then
    FSlot.RecreateNative
  else if N = 'Detach' then
    FBinding.Close
  else if N = 'Rebind' then
  begin
    FreeAndNil(FBinding);
    FBinding := BindRuneFmx(FHost, FSlot);
    if FId = 'Alpha' then
      FBinding.WatchErrors(Self, LocalError)
  end
  else if N = 'FreeController' then
  begin
    FHost.Free;
    FHost := nil
  end
  else if N = 'ReplaceController' then
  begin
    if FHost <> nil then
      raise Exception.Create('Close the old controller first');
    FreeAndNil(FBinding);
    FHost := TRuneHostController.Create(Self);
    FHost.LoadTree(Tree);
    FHost.Ribbon('Tools').LoadXml(Xml);
    FHost.SetRibbonHandler('Tools', rhAction, Command);
    FHost.OnControlEvent := RawAction;
    FBinding := BindRuneFmx(FHost, FSlot);
  end
  else if N = 'OwnerClose' then
  begin
    try
      FHost.Close
    except
      on ERuneBridgeBusyError do
        Inc(FBusy)
    end
  end
  else if N = 'NativeClose' then
    Close
  else
    FMode := N;
end;

function TControllerFmxForm.Info: string;
var
  Sid: UInt64;
  Gen: Cardinal;
  Frames: UInt64;
  Timer, Leased: Boolean;
  S: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  LabelText: string;
begin
  Sid := 0;
  Gen := 0;
  Frames := 0;
  Timer := False;
  Leased := False;
  LabelText := '';
  if FSlot.Adapter <> nil then
  begin
    Frames := FSlot.Adapter.FrameCalls;
    Timer := FSlot.Adapter.TimerArmed;
    if FSlot.Adapter.Session <> nil then
    begin
      Sid := FSlot.Adapter.Session.SessionId;
      Gen := FSlot.Adapter.Session.Generation
    end;
  end;
  if FHost <> nil then
  begin
    Leased := FHost.Attached;
    S := FHost.Ribbon('Tools').ReadState;
    if S.TryControl('apply', C) then
      LabelText := C.LabelText
  end;
  Result := Format('id=%s;clicks=%d;local=%d;error=%s;busy=%d;stale=%d;ownerErrors=%d;appErrors=%d;appErr=%s;appInNative=%s;' +
    'intact=%s;idle=%d;sid=%d;gen=%d;frames=%d;timer=%s;lease=%s;binding=%s;label=%s;serial=%d', [FId, FClicks, FLocalErrors, FLocalError, FBusy, FStale, FStaleOwnerErrors, FixtureApp.ExceptionCalls,
    FixtureApp.LastError, BoolToStr(FixtureApp.InNativeError, True), BoolToStr(FixtureApp.Intact, True), FixtureApp.IdleCalls, Sid, Gen, Frames, BoolToStr(Timer, True), BoolToStr(Leased, True),
    BoolToStr((FBinding <> nil) and FBinding.Active, True), LabelText, FSlot.AttachmentSerial]);
  Result := Result + ';drawn=' + UIntToStr(FSlot.DrawnFrames) + ';currentSurfaceDrawn=' + BoolToStr(FSlot.HasDrawnCurrentSurface, True);
  Result := Result + Format(';cross=%s;aba=%s;sameAddress=%s;nested=%d;nestedWorked=%s;nestedWrong=%s', [BoolToStr(FCross, True), BoolToStr(FABA, True), BoolToStr(FABAReuse, True), FNestedCount,
    BoolToStr(FNestedWork, True), BoolToStr(FNestedWrong, True)]);
end;

end.
