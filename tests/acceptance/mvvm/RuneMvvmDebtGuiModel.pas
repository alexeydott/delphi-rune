// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmDebtGuiModel;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils{$ELSE}System.Classes, System.SysUtils{$ENDIF},
  RuneViewModel, RuneBindings, RuneHostController;

type
  TComboModel = class(TRuneViewModel)
  private
    FChoices: TRuneChoiceList;
    FRequests, FNotifies: Integer;
    FVeto: Boolean;
    function GetSummary: UnicodeString;
    procedure Observe(Sender: TObject; const PropertyName: string);
  protected
    function AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Load(Doc: TRuneHostController);
    procedure Reorder;
    procedure RemoveSelected;
    procedure Veto;
    property Requests: Integer read FRequests;
    property Notifies: Integer read FNotifies;
  published
    property Choices: TRuneChoiceList read FChoices;
    property Summary: UnicodeString read GetSummary;
  end;

implementation

const
  Scene = '{"kind":"form","name":"ComboDocument","w":480,"h":300,"fmx_layout":true,"children":[' +
    '{"kind":"input","name":"Writable","x":12,"y":12,"w":210,"h":42,"placeholder":"Pick a record","input":{"type":"combo","options":[],"selected":null}},' +
    '{"kind":"input","name":"ReadOnly","x":245,"y":12,"w":210,"h":42,"placeholder":"Pick a record","input":{"type":"combo","options":[],"selected":null}},' +
    '{"kind":"label","name":"Status","x":12,"y":238,"w":290,"h":35,"text":"stale"},' + '{"kind":"button","name":"Unbound","x":330,"y":238,"w":125,"h":35,"text":"Other"}]}';

constructor TComboModel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FChoices := CreateChoices('Choices');
  DependsOn('Summary', ['Choices']);
  FChoices.Replace([RuneChoice('c1', 'Same label'), RuneChoice('c2', 'Same label'), RuneChoice('off', 'Unavailable', False)], 'c1');
  Subscribe(Observe);
end;

procedure TComboModel.Observe(Sender: TObject; const PropertyName: string);
begin
  if (Sender = Self) and (PropertyName = 'Choices') then
    Inc(FNotifies)
end;

function TComboModel.GetSummary: UnicodeString;
begin
  if Choices.SelectedKey = '' then
    Result := 'No selection'
  else
    Result := 'Selected identity: ' + Choices.SelectedKey;
end;

procedure TComboModel.Veto;
begin
  FVeto := True
end;

function TComboModel.AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean;
begin
  Inc(FRequests);
  if FVeto then
  begin
    FVeto := False;
    Exit(False)
  end;
  Result := inherited AcceptChoice(PropertyName, RequestedKey, AcceptedKey);
end;

procedure TComboModel.Reorder;
begin
  Choices.Replace([RuneChoice('c2', 'Beta moved'), RuneChoice('off', 'Unavailable', False), RuneChoice('c1', 'Alpha moved')]);
end;

procedure TComboModel.RemoveSelected;
begin
  Choices.Replace([RuneChoice('c1', 'Alpha remains'), RuneChoice('off', 'Unavailable', False)]);
end;

procedure TComboModel.Load(Doc: TRuneHostController);
var
  B: TRuneBindings;
begin
  B := TRuneBindings.Create(nil);
  try
    B.ComboChoice('Writable', 'Choices');
    B.ComboChoice('ReadOnly', 'Choices', rbOneWay);
    B.Caption('Status', 'Summary');
    B.LoadBoundTree(Doc, Self, Scene);
  finally
    B.Free
  end;
end;

end.
