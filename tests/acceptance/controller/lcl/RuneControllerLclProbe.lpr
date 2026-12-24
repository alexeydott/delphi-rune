// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerLclProbe;
{$mode objfpc}{$H+}{$codepage utf8}{$B-}

uses cthreads, cwstring, Interfaces, Forms, Controls, Classes, SysUtils, StdCtrls, ExtCtrls, LCLType,
  Math, FPJSON, RuneBridge, RuneErrors, RuneHostController, RuneControllerLcl, RuneLclDispatchQueue,
  RuneEmbeddedLcl, RuneRibbon;

const
  Tree = '{"name":"Doc","kind":"form","w":650,"h":202,"children":[' + '{"name":"Tools","kind":"ribbon","x":0,"y":0,"w":650,"h":132},' +
    '{"name":"Fault","kind":"button","x":14,"y":155,"w":115,"h":32,"text":"Test delivery"},' + '{"name":"Guard","kind":"button","x":145,"y":155,"w":126,"h":32,"text":"Check lease"},' +
    '{"name":"Status","kind":"label","x":282,"y":155,"w":340,"h":32,"text":"Ready"}]}';
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' +
    '<tab id="home" label="Home"><group id="doc" label="Document"><button id="apply" label="Apply" size="large" imageMso="FileSave" onAction="ApplyDoc"/>' +
    '</group></tab></tabs></ribbon></customUI>';

type
  TNativeForm = class(TForm)
  private
    Host: TRuneHostController;
    Binding: TRuneLclBinding;
    Slot: TRuneEmbeddedLclControl;
    NativeEdit: TEdit;
    ApplyText, Rebind: TButton;
    Help: TLabel;
    ApplyCount, ErrorCount, GuardCount, FrameCount, NativeCount, NewBindings, ShortcutCount: Integer;
    QueueHits: Integer;
    DeliveredInside, LifeOk, Closing: Boolean;
    ErrorClass, Note: string;
    procedure ActivateRibbon(const Event: TRuneRibbonEvent);
    procedure SourceControl(Sender: TObject; const Event: TRuneHostEvent);
    procedure DeferredError(Sender: TObject; E: Exception);
    procedure Frame(Sender: TObject);
    procedure NativeChange(Sender: TObject);
    procedure NewBinding(Sender: TObject);
    procedure Shortcut(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure SurfaceError(Sender: TObject; const Detail: string);
    procedure OnClosing(Sender: TObject; var CanClose: Boolean);
    procedure QueueHit;
    procedure LifecycleTests;
    procedure Save;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Output: string;

procedure Need(C: Boolean; const S: string);
begin
  if not C then
    raise Exception.Create(S)
end;

procedure TNativeForm.QueueHit;
begin
  Inc(QueueHits)
end;

procedure TNativeForm.LifecycleTests;
var
  A, B: TRuneHostController;
  S: TRuneEmbeddedLclControl;
  L, L2: TRuneLclBinding;
  Ticket: TRuneHostLease;
  P: PRuneHost;
  Old: UInt64;
  Rejected: Boolean;
  Delivery: IRuneLclQueuedDelivery;
  Signal: TNotifyEvent;
begin
  Delivery := CreateRuneLclQueuedDelivery(@QueueHit);
  Signal := Delivery.SignalHandler;
  Signal(Self);
  Signal(Self);
  Need(QueueHits = 0, 'queue invoked user inline');
  Application.ProcessMessages;
  Need(QueueHits = 1, 'GTK delivery did not coalesce');
  Signal(Self);
  Delivery.Cancel;
  Delivery := nil;
  Signal := nil;
  Application.ProcessMessages;
  Need(QueueHits = 1, 'cancelled delivery reached receiver');
  A := nil;
  B := nil;
  S := nil;
  L := nil;
  L2 := nil;
  try
    A := TRuneHostController.Create(nil);
    B := TRuneHostController.Create(nil);
    S := TRuneEmbeddedLclControl.Create(nil);
    Rejected := False;
    try
      L := BindRuneLcl(A, S)
    except
      on ERuneBridgeInputError do
        Rejected := True
    end;
    Need(Rejected and not A.Attached and not S.HostAttached, 'failed first bind leaked native lease or raw host');
    A.LoadTree(Tree);
    B.LoadTree(Tree);
    L := BindRuneLcl(A, S);
    Old := S.AttachmentSerial;
    Rejected := False;
    try
      L2 := BindRuneLcl(B, S)
    except
      on ERuneBridgeBusyError do
        Rejected := True
    end;
    Need(Rejected and (L2 = nil) and not B.Attached and L.Active, 'busy destination stolen');
    S.DetachHost;
    P := B.BeginAttach(Ticket);
    S.AttachHost(P);
    Need(S.AttachmentSerial <> Old, 'raw replacement identity reused');
    L.Close;
    Need(S.HostAttached and B.Attached and not A.Attached, 'stale binding detached a replacement raw host');
    S.DetachHost;
    B.EndAttach(Ticket);
    FreeAndNil(L);
    L := BindRuneLcl(A, S);
    FreeAndNil(A);
    Need(not L.Active and not S.HostAttached, 'controller freed before detaching');
    FreeAndNil(L);
    L := BindRuneLcl(B, S);
    FreeAndNil(S);
    L := nil;
    Need(not B.Attached, 'slot-first destruction leaked owner lease');
    LifeOk := True;
  finally
    L2.Free;
    L.Free;
    S.Free;
    B.Free;
    A.Free
  end;
end;

constructor TNativeForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner, 1);
  Caption := 'Rune controller - Lazarus GTK2';
  SetBounds(20, 20, 650, 340);
  Position := poScreenCenter;
  LifecycleTests;
  Host := TRuneHostController.Create(Self);
  Host.LoadTree(Tree);
  Host.Ribbon('Tools').LoadXml(Xml);
  Host.SetRibbonHandler('Tools', rhAction, @ActivateRibbon);
  Host.OnControlEvent := @SourceControl;
  Slot := TRuneEmbeddedLclControl.Create(Self);
  Slot.Parent := Self;
  Slot.SetBounds(0, 0, 650, 202);
  Slot.Anchors := [akLeft, akTop, akRight];
  Slot.OnFrame := @Frame;
  Slot.OnSurfaceError := @SurfaceError;
  NativeEdit := TEdit.Create(Self);
  NativeEdit.Parent := Self;
  NativeEdit.SetBounds(14, 220, 315, 32);
  NativeEdit.Text := 'Native GTK document';
  NativeEdit.TabOrder := 1;
  ApplyText := TButton.Create(Self);
  ApplyText.Parent := Self;
  ApplyText.SetBounds(345, 220, 136, 32);
  ApplyText.Caption := 'Set Rune label';
  ApplyText.OnClick := @NativeChange;
  Rebind := TButton.Create(Self);
  Rebind.Parent := Self;
  Rebind.SetBounds(490, 220, 140, 32);
  Rebind.Caption := 'Rebind';
  Rebind.OnClick := @NewBinding;
  Help := TLabel.Create(Self);
  Help.Parent := Self;
  Help.SetBounds(14, 271, 600, 40);
  Help.Caption := 'GTK controls below, Rune Ribbon above. F6 runs a native shortcut.';
  Binding := BindRuneLcl(Host, Slot);
  Binding.WatchErrors(Self, @DeferredError);
  KeyPreview := True;
  OnKeyDown := @Shortcut;
  OnCloseQuery := @OnClosing;
  Note := 'Ready';
  Save;
end;

procedure TNativeForm.Save;
var
  J: TJSONObject;
  St: TFileStream;
  S: string;
begin
  if Output = '' then
    Exit;
  J := TJSONObject.Create(['applied', ApplyCount, 'errors', ErrorCount, 'guard', GuardCount, 'native', NativeCount, 'rebound', NewBindings, 'shortcut', ShortcutCount, 'frames', FrameCount,
    'queue_checks', QueueHits, 'error_inside_callback', DeliveredInside, 'error_class', ErrorClass, 'lifecycle', LifeOk, 'title', NativeEdit.Text, 'note', Note, 'bound', Slot.SurfaceBound, 'serial',
    Int64(Slot.AttachmentSerial), 'sid', Int64(Slot.SessionId), 'closing', Closing]);
  try
    S := J.AsJSON
  finally
    J.Free
  end;
  St := TFileStream.Create(Output + '.partial', fmCreate);
  try
    if S <> '' then
      St.WriteBuffer(S[1], Length(S))
  finally
    St.Free
  end;
  Need(RenameFile(Output + '.partial', Output), 'failed to record test state');
end;

procedure TNativeForm.ActivateRibbon(const Event: TRuneRibbonEvent);
begin
  if Event.Callback <> 'ApplyDoc' then
    Exit;
  Inc(ApplyCount);
  NativeEdit.Text := 'Written by Rune';
  Note := 'Typed Ribbon to native GTK edit';
  Host.SetText('Status', UTF8Decode(UTF8String(Note)));
  Save;
end;

procedure TNativeForm.SourceControl(Sender: TObject; const Event: TRuneHostEvent);
var
  Refused: Boolean;
begin
  if Event.Kind <> 'press' then
    Exit;
  if Event.ControlId = 'Fault' then
    raise Exception.Create('intentional local controller test');
  if Event.ControlId = 'Guard' then
  begin
    Refused := False;
    try
      Binding.Close
    except
      on ERuneBridgeBusyError do
        Refused := True
    end;
    Need(Refused and Binding.Active and Host.CallbackActive, 'lease was mutable inside a Rune callback');
    Inc(GuardCount);
    Note := 'Unsafe close rejected';
    Host.SetText('Status', 'Lease intact');
    Save;
  end;
end;

procedure TNativeForm.DeferredError(Sender: TObject; E: Exception);
begin
  Inc(ErrorCount);
  DeliveredInside := Host.CallbackActive;
  ErrorClass := E.ClassName;
  Need(not DeliveredInside and (E is ERuneDispatchError), 'exception not delivered outside the native callback');
  Note := 'Deferred handler error';
  Help.Caption := Note;
  Host.SetText('Status', 'Handled by Lazarus');
  Slot.RequestFrame;
  Save;
end;

procedure TNativeForm.NewBinding(Sender: TObject);
var
  Old: UInt64;
begin
  Old := Slot.AttachmentSerial;
  FreeAndNil(Binding);
  Need(not Host.Attached and not Slot.HostAttached, 'old binding still live');
  Binding := BindRuneLcl(Host, Slot);
  Binding.WatchErrors(Self, @DeferredError);
  Need(Slot.AttachmentSerial <> Old, 'rebinding reused a serial');
  Inc(NewBindings);
  Note := 'Reattached';
  Save;
end;

procedure TNativeForm.NativeChange(Sender: TObject);
begin
  Inc(NativeCount);
  Host.Ribbon('Tools').SetLabel('apply', UTF8Decode(UTF8String('Native: ' + Copy(NativeEdit.Text, 1, 14))));
  Slot.RequestFrame;
  Note := 'Native GTK edit to Rune';
  Save;
end;

procedure TNativeForm.Shortcut(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_F6 then
  begin
    Inc(ShortcutCount);
    Key := 0;
    Save
  end
end;

procedure TNativeForm.OnClosing(Sender: TObject; var CanClose: Boolean);
begin
  Closing := True;
  CanClose := True;
  Save
end;

procedure TNativeForm.Frame(Sender: TObject);
begin
  Inc(FrameCount);
  Save
end;

procedure TNativeForm.SurfaceError(Sender: TObject; const Detail: string);
begin
  Note := 'Surface error: ' + Detail;
  Save
end;

destructor TNativeForm.Destroy;
begin
  FreeAndNil(Binding);
  FreeAndNil(Host);
  inherited Destroy
end;

var
  F: TNativeForm;
  Mask: TFPUExceptionMask;

begin
  try
    Mask := EnterRuneFpcFloatScope;
    try
      Output := '';
      if (ParamCount = 2) and (ParamStr(1) = '--trace') then
        Output := ParamStr(2)
      else if ParamCount <> 0 then
        raise Exception.Create('Usage: RuneControllerLclProbe [--trace FILE]');
      Application.Initialize;
      Application.CreateForm(TNativeForm, F);
      Application.Run
    finally
      LeaveRuneFpcFloatScope(Mask)
    end;
  except
    on E: Exception do
    begin
      DumpExceptionBackTrace(StdErr);
      Writeln(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
