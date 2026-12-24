// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHybridLclVisibility;
{$mode objfpc}{$H+}

uses cthreads, Interfaces, Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls,
  RuneControllerLcl, RuneEmbeddedLcl, RuneHybridDemoShared;

type
  TProbe = class(TForm)
  private
    FLog: TFileStream;
    Other: TForm;
    PanelA, PanelB: TPanel;
    TitleA, TitleB: TEdit;
    Activity: TTimer;
    ActivityStart: QWord;
    TickCount: Integer;
    Surface: TRuneEmbeddedLclControl;
    Binding: TRuneLclBinding;
    Model: THybridDemoModel;
    procedure Log(const S: string);
    function Side: string;
    procedure OnFrame(Sender: TObject);
    procedure Changed(Sender: TObject);
    procedure Failed(Sender: TObject; const Detail: string);
    procedure Toggle(Sender: TObject);
    procedure MoveSurface(Sender: TObject);
    procedure ResetTitle(Sender: TObject);
    procedure BeginActivity(Sender: TObject);
    procedure Tick(Sender: TObject);
    function MakePanel(F: TForm): TPanel;
    procedure MakeButton(F: TForm; X: Integer; const S: string; Handler: TNotifyEvent);
    function MakeEdit(F: TForm): TEdit;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Main: TProbe;

procedure TProbe.Log(const S: string);
var
  U: RawByteString;
begin
  if FLog <> nil then
  begin
    U := RawByteString(S + #10);
    FLog.WriteBuffer(U[1], Length(U))
  end
end;

function TProbe.Side: string;
begin
  if Surface.Parent = PanelA then
    Result := 'A'
  else if Surface.Parent = PanelB then
    Result := 'B'
  else
    Result := 'none'
end;

function TProbe.MakePanel(F: TForm): TPanel;
begin
  Result := TPanel.Create(F);
  Result.Parent := F;
  Result.BevelOuter := bvNone;
  Result.SetBounds(8, 8, 640, 240)
end;

procedure TProbe.MakeButton(F: TForm; X: Integer; const S: string; Handler: TNotifyEvent);
var
  B: TButton;
begin
  B := TButton.Create(F);
  B.Parent := F;
  B.Caption := S;
  B.SetBounds(X, 264, 163, 36);
  B.OnClick := Handler
end;

function TProbe.MakeEdit(F: TForm): TEdit;
begin
  Result := TEdit.Create(F);
  Result.Parent := F;
  Result.SetBounds(18, 325, 465, 32)
end;

constructor TProbe.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner, 1);
  if (ParamCount <> 2) or (ParamStr(1) <> '--trace') or FileExists(ParamStr(2)) then
    raise Exception.Create('Usage: RuneHybridLclVisibility --trace NEW_FILE');
  FLog := TFileStream.Create(ParamStr(2), fmCreate or fmShareDenyNone);
  Caption := 'Rune ancestor fixture A';
  Position := poDesigned;
  SetBounds(30, 40, 680, 400);
  Other := TForm.CreateNew(Self, 1);
  Other.Caption := 'Rune ancestor fixture B';
  Other.Position := poDesigned;
  Other.SetBounds(800, 40, 680, 400);
  PanelA := MakePanel(Self);
  PanelB := MakePanel(Other);
  TitleA := MakeEdit(Self);
  TitleB := MakeEdit(Other);
  MakeButton(Self, 18, 'Toggle panel', @Toggle);
  MakeButton(Self, 199, 'Move slot', @MoveSurface);
  MakeButton(Other, 18, 'Toggle panel', @Toggle);
  MakeButton(Other, 199, 'Move slot', @MoveSurface);
  MakeButton(Other, 380, 'Reset native title', @ResetTitle);
  MakeButton(Self, 550, 'Start activity', @BeginActivity);
  MakeButton(Other, 550, 'Start activity', @BeginActivity);
  Activity := TTimer.Create(Self);
  Activity.Enabled := False;
  Activity.Interval := 20;
  Activity.OnTimer := @Tick;
  Surface := TRuneEmbeddedLclControl.Create(Self);
  Surface.Parent := PanelA;
  Surface.Align := alClient;
  Surface.OnFrame := @OnFrame;
  Surface.OnSurfaceError := @Failed;
  Model := THybridDemoModel.Create(Self);
  Model.OnChanged := @Changed;
  Changed(Self);
  Binding := BindRuneLcl(Model.Document, Surface);
  Other.Show;
  Log('ready')
end;

destructor TProbe.Destroy;
begin
  if Activity <> nil then
    Activity.Enabled := False;
  if Model <> nil then
    Model.OnChanged := nil;
  if Surface <> nil then
  begin
    Surface.OnFrame := nil;
    Surface.OnSurfaceError := nil
  end;
  FreeAndNil(Binding);
  FreeAndNil(Model);
  Log('closed');
  FreeAndNil(FLog);
  inherited Destroy
end;

procedure TProbe.OnFrame(Sender: TObject);
begin
  Log(Format('frame %s id=%d gen=%d drawn=%d', [Side, Surface.SessionId, Surface.Generation, Surface.DrawnFrames]))
end;

procedure TProbe.Changed(Sender: TObject);
begin
  TitleA.Text := UTF8Encode(Model.Title);
  TitleB.Text := UTF8Encode(Model.Title);
  Log(Format('model %d status=%s title=%s', [Model.EventCount, Model.Status, Model.Title]))
end;

procedure TProbe.Failed(Sender: TObject; const Detail: string);
begin
  Log('error ' + Detail)
end;

procedure TProbe.Toggle(Sender: TObject);
var
  P: TPanel;
begin
  P := TPanel(Surface.Parent);
  P.Visible := not P.Visible;
  Log(Format('panel %s visible=%d child_own_visible=%d', [Side, Ord(P.Visible), Ord(Surface.Visible)]))
end;

procedure TProbe.MoveSurface(Sender: TObject);
begin
  if Surface.Parent = PanelA then
    Surface.Parent := PanelB
  else
    Surface.Parent := PanelA;
  Log(Format('move %s id=%d gen=%d', [Side, Surface.SessionId, Surface.Generation]))
end;

procedure TProbe.ResetTitle(Sender: TObject);
begin
  Model.SetTitle('Native reset before actual Ribbon click')
end;

procedure TProbe.BeginActivity(Sender: TObject);
begin
  TickCount := 0;
  ActivityStart := GetTickCount64;
  Activity.Enabled := True;
  Log('activity start')
end;

procedure TProbe.Tick(Sender: TObject);
begin
  if GetTickCount64 - ActivityStart >= 1000 then
  begin
    Activity.Enabled := False;
    Log('activity done');
    Exit
  end;
  Inc(TickCount);
  Model.SetTitle('Test model update ' + UnicodeString(IntToStr(TickCount)))
end;

begin
  Application.Initialize;
  Application.CreateForm(TProbe, Main);
  Application.Run

end.
