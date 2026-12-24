// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMvvmGuiLcl;
{$mode delphi}{$H+}{$codepage utf8}

uses cthreads, cwstring, Interfaces, Forms, Classes, Controls, SysUtils, StdCtrls, ExtCtrls,
  FPJSON, JSONParser, RuneHostController, RuneControllerLcl, RuneEmbeddedLcl,
  RuneMvvmGuiLegacy, RuneMvvmGuiModel, RuneMvvmGuiChoices, RuneBindings, RuneErrors;

type
  TGui = class(TForm)
  private
    Doc: TRuneHostController;
    Slot: TRuneEmbeddedLclControl;
    Binding: TRuneLclBinding;
    Legacy: TLegacyGuiSource;
    Model: TGuiModel;
    Choices: TGuiChoices;
    Witness: TTimer;
    Errors, Unbound, BoundFallback, Invalid, Collisions, Refused: Integer;
    LastError, StatePath, TracePath, LastJson: string;
    procedure Save(Sender: TObject);
    procedure ReceiveError(Sender: TObject; E: Exception);
    procedure Command(Sender: TObject);
    procedure CheckCandidate;
    procedure ReloadModel;
    procedure Fallback(Sender: TObject; const E: TRuneHostEvent);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

constructor TGui.Create(AOwner: TComponent);
var
  B: TButton;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  Caption := 'Rune MVVM GTK acceptance';
  ClientWidth := 480;
  ClientHeight := 288;
  Doc := TRuneHostController.Create(Self);
  Doc.OnControlEvent := Fallback;
  StatePath := ExpandFileName(ParamStr(2));
  if (ParamStr(3) <> '--trace') or (StatePath = '') then
    raise Exception.Create('Expected mode, state file and --trace path');
  TracePath := ExpandFileName(ParamStr(4));
  if ParamStr(1) = '--legacy' then
  begin
    Legacy := TLegacyGuiSource.Create;
    Legacy.Load(Doc);
  end
  else if ParamStr(1) = '--list' then
  begin
    Choices := TGuiChoices.Create(nil);
    Choices.Load(Doc);
  end
  else
  begin
    Model := TGuiModel.Create(nil);
    BindModel(Doc, Model);
    CheckCandidate;
  end;
  Slot := TRuneEmbeddedLclControl.Create(Self);
  Slot.Name := 'Surface';
  Slot.Parent := Self;
  Slot.SetBounds(0, 0, 480, 230);
  Binding := BindRuneLcl(Doc, Slot);
  Binding.WatchErrors(Self, ReceiveError);
  for I := 0 to 3 do
  begin
    B := TButton.Create(Self);
    B.Parent := Self;
    B.Tag := I;
    if Choices <> nil then
      case I of
        0:
          B.Caption := 'Reorder';
        1:
          B.Caption := 'Retire';
        2:
          B.Caption := 'Remove';
        3:
          B.Caption := 'Veto next';
      end
    else if Legacy <> nil then
      case I of
        0:
          B.Caption := 'Protect edit';
        1:
          begin
            B.Caption := 'Unused';
            B.Enabled := False
          end;
        2:
          B.Caption := 'Disable';
        3:
          B.Caption := 'Refresh source';
      end
    else
      case I of
        0:
          B.Caption := 'Batch';
        1:
          B.Caption := 'Retire';
        2:
          B.Caption := 'Reload model';
        3:
          B.Caption := 'Clear title';
      end;
    B.SetBounds(8 + I * 117, 242, 106, 32);
    B.OnClick := Command;
  end;
  Witness := TTimer.Create(Self);
  Witness.Enabled := False;
  Witness.Interval := 75;
  Witness.OnTimer := Save;
  Witness.Enabled := True;
end;

destructor TGui.Destroy;
begin
  if Witness <> nil then
    Witness.Enabled := False;
  FreeAndNil(Binding);
  FreeAndNil(Doc);
  FreeAndNil(Choices);
  FreeAndNil(Model);
  FreeAndNil(Legacy);
  inherited Destroy;
end;

procedure TGui.ReceiveError(Sender: TObject; E: Exception);
begin
  Inc(Errors);
  LastError := E.ClassName + ': ' + E.Message
end;

procedure TGui.Fallback(Sender: TObject; const E: TRuneHostEvent);
begin
  if (E.ControlId = 'Unbound') and (E.Kind = 'press') then
    Inc(Unbound)
  else if ((E.ControlId = 'Apply') and (E.Kind = 'press')) or (((E.ControlId = 'Field') or (E.ControlId = 'Flag')) and (E.Kind = 'change')) or
    (((E.ControlId = 'Writable') or (E.ControlId = 'ReadOnlyList')) and (E.Kind = 'select')) then
    Inc(BoundFallback);
end;

procedure TGui.CheckCandidate;
var
  Before: UInt64;
  Rules: TRuneBindings;
begin
  Before := Doc.Generation;
  Rules := TRuneBindings.Create(nil);
  try
    Rules.Caption('Summary', 'NoSuchPublishedProperty');
    try
      Rules.LoadBoundTree(Doc, Model, ProbeTree)
    except
      on ERuneError do
        Inc(Invalid)
    end;
  finally
    Rules.Free
  end;
  if Doc.Generation <> Before then
    raise Exception.Create('Invalid candidate changed the generation');
  try
    Doc.RegisterHandler('Apply', 'press', Fallback)
  except
    on ERuneError do
      Inc(Collisions)
  end;
end;

procedure TGui.ReloadModel;
var
  Previous: TGuiModel;
begin
  FreeAndNil(Binding);
  Previous := Model;
  Model := TGuiModel.Create(nil);
  try
    BindModel(Doc, Model);
    CheckCandidate;
    Binding := BindRuneLcl(Doc, Slot);
    Binding.WatchErrors(Self, ReceiveError);
  finally
    Previous.Free
  end;
end;

procedure TGui.Command(Sender: TObject);
begin
  if Choices <> nil then
  begin
    case TButton(Sender).Tag of
      0:
        Choices.Reorder;
      1:
        FreeAndNil(Choices);
      2:
        Choices.RemoveSelected;
      3:
        Choices.VetoNext;
    end;
    Exit;
  end;
  case TButton(Sender).Tag of
    0:
      if Model <> nil then
        Model.Batch
      else if Legacy <> nil then
      begin
        Legacy.Field.PasswordChar := '*';
        try
          Doc.RefreshProjection
        except
          on ERuneSerializationError do
            Inc(Refused)
        end;
      end;
    1:
      FreeAndNil(Model);
    2:
      if Legacy <> nil then
        Legacy.Apply.Enabled := False
      else if Model <> nil then
        ReloadModel;
    3:
      if Model <> nil then
        Model.Title := ''
      else if Legacy <> nil then
        Doc.RefreshProjection;
  end;
end;

procedure TGui.Save(Sender: TObject);
var
  State: TJSONObject;
  S: TStringList;
  Data: string;
begin
  if not FileExists(TracePath) then
  begin
    S := TStringList.Create;
    try
      S.Add('READY');
      S.SaveToFile(TracePath)
    finally
      S.Free
    end;
  end;
  State := TJSONObject.Create;
  try
    if ParamStr(1) <> '--list' then
      State.Add('edit', GetJSON(UTF8Encode(Doc.ReadEditJson('Field'))));
    if Choices <> nil then
    begin
      State.Add('selected', UTF8Encode(Choices.Customers.SelectedKey));
      State.Add('summary', UTF8Encode(Choices.Summary));
      State.Add('changes', Choices.Notifies);
      State.Add('requests', Choices.Requests);
    end;
    State.Add('generation', Int64(Doc.Generation));
    State.Add('invalid', Invalid);
    State.Add('collisions', Collisions);
    State.Add('refused', Refused);
    State.Add('bound_fallback', BoundFallback);
    State.Add('errors', Errors);
    State.Add('error', LastError);
    State.Add('unbound', Unbound);
    if Legacy <> nil then
    begin
      State.Add('spare', GetJSON(UTF8Encode(Doc.ReadEditJson('Spare'))));
      State.Add('toggles', Legacy.Toggles);
      if Legacy.Field.PasswordChar = #0 then
        State.Add('title', Legacy.Field.Text)
      else
        State.Add('protected_source', True);
      State.Add('summary', Legacy.Summary.Caption);
      State.Add('allowed', Legacy.Flag.Checked);
      State.Add('calls', Legacy.Calls);
      State.Add('writes', Legacy.Writes);
      State.Add('wrong_sender', Legacy.WrongSenders);
      State.Add('source_visible', Legacy.Blueprint.Visible);
    end
    else if Model <> nil then
    begin
      State.Add('can_apply', Model.CanApply);
      State.Add('flag_writes', Model.AllowedWrites);
      State.Add('title', UTF8Encode(Model.Title));
      State.Add('summary', UTF8Encode(Model.Summary));
      State.Add('allowed', Model.Allowed);
      State.Add('calls', Model.Calls);
      State.Add('writes', Model.TitleWrites);
      State.Add('wrong_sender', Model.WrongSenders);
    end;
    Data := State.AsJSON;
  finally
    State.Free
  end;
  if Data = LastJson then
    Exit;
  S := TStringList.Create;
  try
    S.Text := Data;
    S.SaveToFile(StatePath + '.pending');
    if not RenameFile(StatePath + '.pending', StatePath) then
      RaiseLastOSError;
    LastJson := Data;
  finally
    S.Free
  end;
end;

var
  F: TGui;

begin
  Application.Initialize;
  Application.CreateForm(TGui, F);
  Application.Run;

end.
