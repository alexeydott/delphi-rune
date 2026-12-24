// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmGuiChoices;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils{$ELSE}System.Classes, System.SysUtils{$ENDIF},
  RuneViewModel, RuneHostController, RuneBindings;

type
  TGuiChoices = class(TRuneViewModel)
  private
    FCustomers: TRuneChoiceList;
    FNotifies, FRequests: Integer;
    FVeto: Boolean;
    procedure Observed(Sender: TObject; const PropertyName: string);
    function GetSummary: UnicodeString;
  protected
    function AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean; override;
  public
    procedure VetoNext;
    constructor Create(AOwner: TComponent); override;
    procedure Reorder;
    procedure RemoveSelected;
    procedure Load(Doc: TRuneHostController);
    property Notifies: Integer read FNotifies;
    property Requests: Integer read FRequests;
  published
    property Customers: TRuneChoiceList read FCustomers;
    property Summary: UnicodeString read GetSummary;
  end;

implementation

const
  Scene = '{"kind":"form","name":"ChoiceDocument","w":480,"h":230,"fmx_layout":true,"children":[' + '{"kind":"list","name":"Writable","x":12,"y":12,"w":215,"h":140,"item_height":39,"items":[]},' +
    '{"kind":"list","name":"ReadOnlyList","x":245,"y":12,"w":215,"h":140,"item_height":39,"items":[]},' + '{"kind":"label","name":"Status","x":12,"y":165,"w":270,"h":32,"text":"stale"},' +
    '{"kind":"button","name":"Unbound","x":325,"y":165,"w":125,"h":35,"text":"Other"}]}';

constructor TGuiChoices.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCustomers := CreateChoices('Customers');
  DependsOn('Summary', ['Customers']);
  FCustomers.Replace([RuneChoice('c1', 'Same'), RuneChoice('c2', 'Same'), RuneChoice('off', 'Unavailable', False)], 'c1');
  Subscribe(Observed);
end;

procedure TGuiChoices.Observed(Sender: TObject; const PropertyName: string);
begin
  if (Sender = Self) and (PropertyName = 'Customers') then
    Inc(FNotifies);
end;

function TGuiChoices.GetSummary: UnicodeString;
begin
  if Customers.SelectedKey = '' then
    Result := 'None selected'
  else
    Result := 'Selected key: ' + Customers.SelectedKey;
end;

procedure TGuiChoices.VetoNext;
begin
  FVeto := True
end;

function TGuiChoices.AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean;
begin
  Inc(FRequests);
  if FVeto then
  begin
    FVeto := False;
    Exit(False)
  end;
  Result := inherited AcceptChoice(PropertyName, RequestedKey, AcceptedKey);
end;

procedure TGuiChoices.Reorder;
begin
  Customers.Replace([RuneChoice('c2', 'Beta moved'), RuneChoice('off', 'Unavailable', False), RuneChoice('c1', 'Alpha moved')]);
end;

procedure TGuiChoices.RemoveSelected;
begin
  Customers.Replace([RuneChoice('c1', 'Same'), RuneChoice('off', 'Unavailable', False)]);
end;

procedure TGuiChoices.Load(Doc: TRuneHostController);
var
  B: TRuneBindings;
begin
  B := TRuneBindings.Create(nil);
  try
    B.ListChoice('Writable', 'Customers');
    B.ListChoice('ReadOnlyList', 'Customers', rbOneWay);
    B.Caption('Status', 'Summary');
    B.LoadBoundTree(Doc, Self, Scene);
  finally
    B.Free
  end;
end;

end.
