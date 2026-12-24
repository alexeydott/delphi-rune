// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneGuiBlueprintProbe;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON, System.Types, System.UITypes,
  FMX.Types, FMX.Forms, FMX.Controls, FMX.Edit, FMX.Objects, FMX.StdCtrls,
  RuneBridge in '..\..\delphi\RuneBridge.pas',
  FmxToRuneJson in '..\..\delphi\FmxToRuneJson.pas',
  RuneEventDispatch in '..\..\delphi\RuneEventDispatch.pas',
  RuneErrors in '..\..\delphi\RuneErrors.pas',
  RuneIdentity in '..\..\delphi\RuneIdentity.pas';

const
  Title = 'Rune FMX - independent blueprint';
  CanvasW = 750;
  CanvasH = 460;

type
  TFixture = class(TForm)
  private
    FHost: PRuneHost;
    FDispatcher: TRuneDispatcher;
    FLabel: TLabel;
    FEdit: TEdit;
    FPressCount, FChangeCount: Integer;
    FOffset: Integer;
    FChanges: TArray<string>;
    procedure Pressed(Sender: TObject);
    procedure Changed(const Payload: string);
  public
    procedure BuildFromDelphi(Offset: Integer);
    procedure Run(const ReportPath: string);
  end;

procedure TFixture.Pressed(Sender: TObject);
begin
  if not(Sender is TButton) or (TButton(Sender).Name <> 'ArbitraryAction') then
    raise Exception.Create('Wrong live FMX sender for generic Rune press');
  Inc(FPressCount);
  FLabel.Text := Format('Handled by Delphi %d', [FPressCount]);
  CheckRune('owner label patch', rune_bridge_push_text(FHost, 'ArbitraryLabel', PAnsiChar(UTF8String(FLabel.Text))));
end;

procedure TFixture.Changed(const Payload: string);
var
  Parsed: TJSONValue;
begin
  Parsed := TJSONObject.ParseJSONValue(Payload);
  try
    if not(Parsed is TJSONObject) then
      raise Exception.Create('Bad change payload');
    Inc(FChangeCount);
    FEdit.Text := TJSONObject(Parsed).GetValue<string>('text');
    SetLength(FChanges, FChangeCount);
    FChanges[FChangeCount - 1] := FEdit.Text;
  finally
    Parsed.Free;
  end;
end;

procedure TFixture.BuildFromDelphi(Offset: Integer);
var
  Marker: TRectangle;
  Btn: TButton;
begin
  FOffset := Offset;
  Name := 'IndependentForm';
  ClientWidth := CanvasW;
  ClientHeight := CanvasH;

  Marker := TRectangle.Create(Self);
  Marker.Parent := Self;
  Marker.Name := 'UniqueDesignMarker';
  Marker.Fill.Color := TAlphaColor($FFC8246E);
  Marker.SetBounds(30 + Offset, 25, 30, 20);

  FLabel := TLabel.Create(Self);
  FLabel.Parent := Self;
  FLabel.Name := 'ArbitraryLabel';
  FLabel.Text := 'Authored in Delphi';
  FLabel.SetBounds(30 + Offset, 56, 240, 26);

  FEdit := TEdit.Create(Self);
  FEdit.Parent := Self;
  FEdit.Name := 'ArbitraryDraft';
  FEdit.SetBounds(30 + Offset, 91, 220, 34);

  Btn := TButton.Create(Self);
  Btn.Parent := Self;
  Btn.Name := 'ArbitraryAction';
  Btn.Text := 'Apply blueprint';
  Btn.SetBounds(30 + Offset, 145, 145, 34);
  Btn.OnClick := Pressed;
end;

procedure TFixture.Run(const ReportPath: string);
var
  Tree, Caption: UTF8String;
  Report: TJSONObject;
  Changes: TJSONArray;
  Value: string;
begin
  FDispatcher := TRuneDispatcher.Create(Self);
  try
    FDispatcher.RegisterHandler('ArbitraryDraft', 'change', Changed);
    FHost := rune_host_create(@RuneEventTrampoline, FDispatcher);
    if not Assigned(FHost) then
      raise Exception.Create('Host creation failed');
    try
      Tree := UTF8String(SerializeFormToRuneJson(Self));
      CheckRune('load independent Delphi blueprint', rune_bridge_load_tree(FHost, PAnsiChar(Tree)));
      Caption := UTF8String(Title);
      CheckRune('run native window', rune_bridge_run_window(FHost, PAnsiChar(Caption), CanvasW, CanvasH));
      FDispatcher.CheckCallbackError;
    finally
      rune_host_destroy(FHost);
    end;
  finally
    FDispatcher.Free;
  end;
  Report := TJSONObject.Create;
  try
    Report.AddPair('blueprint_offset', TJSONNumber.Create(FOffset));
    Report.AddPair('button_presses', TJSONNumber.Create(FPressCount));
    Report.AddPair('edit_changes', TJSONNumber.Create(FChangeCount));
    Report.AddPair('label', FLabel.Text);
    Report.AddPair('edit_text', FEdit.Text);
    Changes := TJSONArray.Create;
    Report.AddPair('observed_edits', Changes);
    for Value in FChanges do
      Changes.Add(Value);
    TFile.WriteAllText(ReportPath, Report.ToJSON, TEncoding.UTF8);
  finally
    Report.Free;
  end;
end;

var
  Fixture: TFixture;
  Offset: Integer;

begin
  try
    if ParamCount <> 2 then
      raise EArgumentException.Create('Usage: RuneGuiBlueprintProbe base|moved report.json');
    if SameText(ParamStr(1), 'base') then
      Offset := 0
    else if SameText(ParamStr(1), 'moved') then
      Offset := 135
    else
      raise EArgumentException.Create('Expected base or moved Delphi blueprint');
    Application.Initialize;
    Fixture := TFixture.CreateNew(nil);
    try
      Fixture.BuildFromDelphi(Offset);
      Fixture.Run(ParamStr(2));
    finally
      Fixture.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;

end.
