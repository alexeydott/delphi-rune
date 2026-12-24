// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionSyncTests;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}
  Interfaces, Forms, StdCtrls, Controls, ExtCtrls, Classes, SysUtils, LclToRuneJson,
{$ELSE}
  System.SysUtils, System.Classes, Winapi.Windows, Vcl.Forms, Vcl.StdCtrls, Vcl.Controls, Vcl.ExtCtrls, VclToRuneJson,
{$ENDIF}
  RuneBridge, RuneProjection, RuneHostController, RuneErrors;

type
  TFixture = class(TComponent)
  public
    Blueprint: TForm;
    Draft, Status: TEdit;
    Button, Target: TButton;
    CaptionLabel: TLabel;
    Flag: TCheckBox;
    Doc: TRuneHostController;
    Calls, Edits, OverrideCalls: Integer;
    Correcting, Protect, RetireSibling, ManualRefresh: Boolean;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Clicked(Sender: TObject);
    procedure Changed(Sender: TObject);
    procedure OverridePress(Sender: TObject; const Event: TRuneHostEvent);
    procedure Load(Mode: TRuneProjectionSyncMode);
    procedure Input(const Text: UTF8String; Caret: Cardinal);
  end;

var
  Checks: Integer;

procedure Need(Test: Boolean; const MessageText: string);
begin
  Inc(Checks);
  if not Test then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(MessageText){$ELSE}MessageText{$ENDIF})
end;

constructor TFixture.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'Blueprint';
  Blueprint.ClientWidth := 400;
  Blueprint.ClientHeight := 240;
  Draft := TEdit.Create(Blueprint);
  Draft.Parent := Blueprint;
  Draft.Name := 'Draft';
  Draft.AutoSize := False;
  Draft.SetBounds(12, 12, 140, 30);
  Draft.Text := 'stable';
  Draft.OnChange := Changed;
  Status := TEdit.Create(Blueprint);
  Status.Parent := Blueprint;
  Status.Name := 'Status';
  Status.AutoSize := False;
  Status.SetBounds(12, 48, 140, 30);
  Status.Text := 'old';
  Button := TButton.Create(Blueprint);
  Button.Parent := Blueprint;
  Button.Name := 'Apply';
  Button.SetBounds(12, 84, 120, 30);
  Button.Caption := 'Apply';
  Button.OnClick := Clicked;
  Target := TButton.Create(Blueprint);
  Target.Parent := Blueprint;
  Target.Name := 'Target';
  Target.SetBounds(160, 84, 120, 30);
  Target.Caption := 'Target';
  CaptionLabel := TLabel.Create(Blueprint);
  CaptionLabel.Parent := Blueprint;
  CaptionLabel.Name := 'CaptionLabel';
  CaptionLabel.AutoSize := False;
  CaptionLabel.SetBounds(12, 120, 140, 30);
  CaptionLabel.Caption := 'old';
  Flag := TCheckBox.Create(Blueprint);
  Flag.Parent := Blueprint;
  Flag.Name := 'Flag';
  Flag.SetBounds(12, 156, 160, 30);
  Flag.Caption := 'Flag';
  Doc := TRuneHostController.Create(nil);
end;

destructor TFixture.Destroy;
begin
  Doc.Free;
  Blueprint.Free;
  inherited
end;

procedure TFixture.Clicked(Sender: TObject);
begin
  Inc(Calls);
  if Protect then
  begin
    Status.Text := 'secret';
    Status.PasswordChar := '*';
    Draft.Text := 'no partial refresh';
    Exit
  end;
  if RetireSibling then
  begin
    FreeAndNil(Status);
    Exit
  end;
  if ManualRefresh then
    Doc.RefreshProjection;
  Status.Text := 'new';
  CaptionLabel.Caption := 'new && label';
  Flag.Checked := True;
  Target.Visible := False;
  Target.Enabled := False
end;

procedure TFixture.Changed(Sender: TObject);
begin
  if Correcting then
    Exit;
  Inc(Edits);
  if {$IFDEF FPC}UTF8Decode(UTF8String(Draft.Text)) = 'bad'{$ELSE}Draft.Text = 'bad'{$ENDIF} then
  begin
    Correcting := True;
    try
      Draft.Text := 'stable'
    finally
      Correcting := False
    end
  end
end;

procedure TFixture.OverridePress(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(OverrideCalls)
end;

procedure TFixture.Load(Mode: TRuneProjectionSyncMode);
begin
{$IFDEF FPC}LoadLclForm(Doc, Blueprint, '', rpmFixed, Mode); {$ELSE}LoadVclForm(Doc, Blueprint, '', rpmFixed, Mode); {$ENDIF}
end;

procedure TFixture.Input(const Text: UTF8String; Caret: Cardinal);
var
  Host: PRuneHost;
  Lease: TRuneHostLease;
begin
  Host := Doc.BeginAttach(Lease);
  try
    CheckRune('input', rune_bridge_edit_input(Host, 'Draft', PAnsiChar(Text), Caret));
    Doc.CheckCallbackError
  finally
    Doc.EndAttach(Lease)
  end
end;

function MoonText: UTF8String;
begin
  SetLength(Result, 5);
  Result[1] := AnsiChar($F0);
  Result[2] := AnsiChar($9F);
  Result[3] := AnsiChar($8C);
  Result[4] := AnsiChar($99);
  Result[5] := AnsiChar(65)
end;

procedure CheckCase(Mode: TRuneProjectionSyncMode);
var
  F: TFixture;
  Before, After: string;
  Rejected: Boolean;
begin
  F := TFixture.Create(nil);
  try
    F.Load(Mode);
    if Mode = psAfterSourceEvent then
    begin
      F.Doc.SetText('Status', 'raw unrelated');
      F.Doc.Press('Target');
      Need(Pos('"text":"raw unrelated"', F.Doc.ReadEditJson('Status')) > 0, 'automatic no-op leaves unrelated raw override untouched');
      F.Doc.RefreshProjection;
      Need(Pos('"text":"old"', F.Doc.ReadEditJson('Status')) > 0, 'explicit refresh reconciles unrelated raw override');
      F.Doc.SetText('Status', 'raw again');
      F.Status.Text := 'owner change';
      F.Doc.Press('Target');
      Need(Pos('"text":"owner change"', F.Doc.ReadEditJson('Status')) > 0, 'source delta reconciles raw override')
    end;
    F.Doc.RegisterHandler('Apply', 'press', F.OverridePress);
    F.Doc.Press('Apply');
    Need((F.OverrideCalls = 1) and (F.Calls = 0), 'explicit route retains precedence');
    F.Doc.Unregister('Apply', 'press');
    F.Doc.Press('Apply');
    Need(F.Calls = 1, 'native click exactly once');
    Need({$IFDEF FPC}UTF8Decode(UTF8String(F.Status.Text)) = 'new'{$ELSE}F.Status.Text = 'new'{$ENDIF}, 'source sibling changed');
    if Mode = psExplicit then
    begin
      Need(Pos('"text":"old"', F.Doc.ReadEditJson('Status')) > 0, 'legacy explicit default must not auto refresh');
      F.Doc.RefreshProjection
    end;
    Need(Pos('"text":"new"', F.Doc.ReadEditJson('Status')) > 0, 'sibling edit mirrored');
    F.Status.Text := 'before';
    F.Doc.RefreshProjection;
    F.ManualRefresh := True;
    F.Doc.Press('Apply');
    F.ManualRefresh := False;
    Need(Pos('"text":"new"', F.Doc.ReadEditJson('Status')) > 0, 'refresh requested inside handler uses final source values');
    Rejected := False;
    try
      F.Doc.Press('Target')
    except
      on ERuneBridgeError do
        Rejected := True
    end;
    Need(Rejected, 'disabled hidden target cannot be pressed');
    F.Target.Visible := True;
    F.Target.Enabled := True;
    F.Doc.RefreshProjection;
    F.Doc.Press('Target');
    Before := F.Doc.ReadEditJson('Draft');
    F.Doc.RefreshProjection;
    After := F.Doc.ReadEditJson('Draft');
    Need(Before = After, 'equal refresh never changes edit revision or caret');
    F.Input('bad', 3);
    Need(F.Edits = 1, 'authored input business logic exactly once');
    if Mode = psExplicit then
      F.Doc.RefreshProjection;
    Need(Pos('"text":"stable"', F.Doc.ReadEditJson('Draft')) > 0, 'normalization back to previous text mirrored');
    // UTF-8 supplementary character + ASCII: caret is a scalar offset, not UTF-16 units.
    F.Input(MoonText, 2);
    if Mode = psExplicit then
      F.Doc.RefreshProjection;
    Before := F.Doc.ReadEditJson('Draft');
    F.Doc.RefreshProjection;
    Need(F.Doc.ReadEditJson('Draft') = Before, 'equal refresh preserves supplementary edit revision/caret');
    F.Protect := True;
    Rejected := False;
    Before := F.Doc.ReadEditJson('Draft');
    try
      F.Doc.Press('Apply');
      if Mode = psExplicit then
        F.Doc.RefreshProjection
    except
      on E: ERuneError do
      begin
        Rejected := True;
        if Mode = psAfterSourceEvent then
        begin
          Need(E is ERuneDispatchError, 'post-event refresh error retained by callback boundary');
          Need(Pos('Source event completed; projection refresh failed:', ERuneDispatchError(E).CauseMessage) > 0, 'post-event error warns against repeating action');
          Need(Pos('secret', ERuneDispatchError(E).CauseMessage) = 0, 'diagnostic does not expose protected text');
        end
      end
    end;
    Need(Rejected, 'protected sibling fails refresh');
    Need(F.Doc.ReadEditJson('Draft') = Before, 'no patch before preflight succeeds');
    F.Status.PasswordChar := #0;
    F.Status.Text := 'safe';
    F.Doc.RefreshProjection;
    Need(Pos('"text":"safe"', F.Doc.ReadEditJson('Status')) > 0, 'explicit recovery after source protection removed');
    F.Protect := False;
    F.RetireSibling := True;
    Rejected := False;
    try
      F.Doc.Press('Apply');
      if Mode = psExplicit then
        F.Doc.RefreshProjection
    except
      on ERuneError do
        Rejected := True
    end;
    Need(Rejected, 'retired sibling invalidates refresh without dereference');
  finally
    F.Free
  end
end;

procedure CheckResponsiveDock;
var
  F: TForm;
  TopDock, Body: TPanel;
  E: TEdit;
  Doc: TRuneHostController;
  Before: string;
  G: UInt64;
begin
  F := TForm.CreateNew(nil);
  Doc := TRuneHostController.Create(nil);
  try
    F.Name := 'Blueprint';
    F.AutoScroll := False;
    F.ClientWidth := 420;
    F.ClientHeight := 240;
    TopDock := TPanel.Create(F);
    TopDock.Parent := F;
    TopDock.Name := 'Docked';
    TopDock.Caption := '';
    TopDock.BevelInner := bvNone;
    TopDock.BevelOuter := bvNone;
    TopDock.SetBounds(0, 0, 420, 40);
    TopDock.Align := alTop;
    TopDock.Anchors := [akLeft, akTop, akRight];
    Body := TPanel.Create(F);
    Body.Parent := F;
    Body.Name := 'Body';
    Body.Caption := '';
    Body.BevelInner := bvNone;
    Body.BevelOuter := bvNone;
    Body.SetBounds(0, 40, 420, 200);
    Body.Align := alClient;
    Body.Anchors := [akLeft, akTop, akRight, akBottom];
    E := TEdit.Create(F);
    E.Parent := Body;
    E.Name := 'Draft';
    E.AutoSize := False;
    E.SetBounds(12, 12, 180, 28);
    E.Text := 'old';
{$IFDEF FPC}LoadLclForm(Doc, F, '', rpmResponsive); {$ELSE}PrepareVclProjectionLayout(F);
    LoadVclForm(Doc, F, '', rpmResponsive); {$ENDIF}
    G := Doc.Generation;
    TopDock.Visible := False;
    E.Text := 'changed';
    Doc.RefreshProjection;
    Need(Pos('"text":"changed"', Doc.ReadEditJson('Draft')) > 0, 'responsive dock hide also synchronizes compatible scalar changes');
    Before := Doc.ReadEditJson('Draft');
    TopDock.Visible := True;
    Doc.RefreshProjection;
    Need(Doc.ReadEditJson('Draft') = Before, 'dock restore leaves already synchronized edit revision and caret untouched');
    Need(Doc.Generation = G, 'dock hide and restore preserve the same generation')
  finally
    Doc.Free;
    F.Free
  end
end;

procedure Bench;
const
  Repeats = 20;
var
  F: TForm;
  Doc: TRuneHostController;
  B: TButton;
  E: TEdit;
  I, Pass: Integer;
  Start: UInt64;
begin
  F := TForm.CreateNew(nil);
  Doc := TRuneHostController.Create(nil);
  try
    F.Name := 'Blueprint';
    F.ClientWidth := 400;
    F.ClientHeight := 240;
    B := TButton.Create(F);
    B.Name := 'Apply';
    B.Parent := F;
    B.Caption := 'Apply';
    B.SetBounds(0, 0, 100, 30);
    for I := 1 to 1000 do
    begin
      E := TEdit.Create(F);
      E.Name := {$IFDEF FPC}UTF8Encode('E' + IntToStr(I)){$ELSE}'E' + IntToStr(I){$ENDIF};
      E.Parent := F;
      E.AutoSize := False;
      E.SetBounds(0, 40, 100, 24);
      E.Text := 'same'
    end;
{$IFDEF FPC}LoadLclForm(Doc, F, '', rpmFixed, psAfterSourceEvent); {$ELSE}LoadVclForm(Doc, F, '', rpmFixed, psAfterSourceEvent); {$ENDIF}
    for I := 1 to 3 do
      Doc.Press('Apply');
    for Pass := 1 to 3 do
    begin
      Start := GetTickCount64;
      for I := 1 to Repeats do
        Doc.Press('Apply');
      Writeln('1000 unchanged edits: ', (GetTickCount64 - Start) / Repeats:0:3, ' ms/event')
    end
  finally
    Doc.Free;
    F.Free
  end
end;

begin
  try
    Application.Initialize;
    if ParamStr(1) = '--bench' then
    begin
      Bench;
      Halt(0)
    end;
    CheckCase(psExplicit);
    CheckCase(psAfterSourceEvent);
    CheckResponsiveDock;
    Writeln('projection sync checks: ', Checks)
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
