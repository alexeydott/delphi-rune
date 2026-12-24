// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmGuiLegacy;
{$IFDEF FPC}{$mode delphi}{$H+}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, Forms, Controls, StdCtrls{$ELSE}
    System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls{$ENDIF},
  RuneHostController;

type
  TLegacyGuiSource = class
  private
    FInChange, FInToggle, FRejectToggle: Boolean;
    procedure Change(Sender: TObject);
    procedure Toggle(Sender: TObject);
    procedure Save(Sender: TObject);
  public
    Blueprint: TForm;
    Field, Spare: TEdit;
    Summary: TLabel;
    Flag: TCheckBox;
    Apply: TButton;
    Writes, Calls, WrongSenders, Toggles: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Load(Doc: TRuneHostController);
  end;

implementation

uses RuneProjection, {$IFDEF FPC}LclToRuneJson{$ELSE}VclToRuneJson{$ENDIF};

constructor TLegacyGuiSource.Create;
  function Px(N: Integer): Integer;
  begin
    Result := Round(N * Blueprint.PixelsPerInch / 96);
  end;

begin
  inherited Create;
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'Blueprint';
  Blueprint.ClientWidth := Px(480);
  Blueprint.ClientHeight := Px(230);
  Field := TEdit.Create(Blueprint);
  Field.Name := 'Field';
  Field.Parent := Blueprint;
  Field.SetBounds(Px(12), Px(12), Px(204), Px(32));
  Field.Text := 'Z';
  Summary := TLabel.Create(Blueprint);
  Summary.Name := 'Summary';
  Summary.Parent := Blueprint;
  Summary.AutoSize := False;
  Summary.SetBounds(Px(12), Px(55), Px(400), Px(32));
  Summary.Caption := 'Draft: Z';
  Flag := TCheckBox.Create(Blueprint);
  Flag.Name := 'Flag';
  Flag.Parent := Blueprint;
  Flag.SetBounds(Px(12), Px(102), Px(140), Px(32));
  Flag.Caption := 'Allow';
  Apply := TButton.Create(Blueprint);
  Apply.Name := 'Apply';
  Apply.Parent := Blueprint;
  Apply.SetBounds(Px(180), Px(101), Px(110), Px(35));
  Apply.Caption := 'Apply';
  Apply.Enabled := False;
  Spare := TEdit.Create(Blueprint);
  Spare.Name := 'Spare';
  Spare.Parent := Blueprint;
  Spare.SetBounds(Px(230), Px(12), Px(190), Px(32));
  Spare.Text := 'source-side';
  FRejectToggle := True;
  Field.OnChange := Change;
  Flag.OnClick := Toggle;
  Apply.OnClick := Save;
end;

destructor TLegacyGuiSource.Destroy;
begin
  Blueprint.Free;
  inherited Destroy;
end;

procedure TLegacyGuiSource.Change(Sender: TObject);
var
  S: string;
begin
  if FInChange then
    Exit;
  if Sender <> Field then
    Inc(WrongSenders);
  Inc(Writes);
  FInChange := True;
  try
    S := StringReplace(Field.Text, '!', '', [rfReplaceAll]);
    S := UpperCase(S);
    if Field.Text <> S then
      Field.Text := S;
    if Flag.Checked then
      Summary.Caption := 'Ready: ' + S
    else
      Summary.Caption := 'Draft: ' + S;
  finally
    FInChange := False;
  end;
end;

procedure TLegacyGuiSource.Toggle(Sender: TObject);
begin
  if FInToggle then
    Exit;
  if Sender <> Flag then
    Inc(WrongSenders);
  Inc(Toggles);
  if FRejectToggle then
  begin
    FRejectToggle := False;
    FInToggle := True;
    try
      Flag.Checked := False
    finally
      FInToggle := False
    end;
  end;
  Apply.Enabled := Flag.Checked;
  if Flag.Checked then
    Summary.Caption := 'Ready: ' + Field.Text
  else
    Summary.Caption := 'Draft: ' + Field.Text;
end;

procedure TLegacyGuiSource.Save(Sender: TObject);
begin
  if Sender <> Apply then
    Inc(WrongSenders);
  Inc(Calls);
end;

procedure TLegacyGuiSource.Load(Doc: TRuneHostController);
begin
{$IFDEF FPC}LoadLclForm{$ELSE}LoadVclForm{$ENDIF}(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent);
  // Deliberate Rune-only divergence. An unrelated source event must not reset it.
  Doc.SetText('Spare', 'rune-local');
end;

end.
