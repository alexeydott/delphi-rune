// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmGuiModel;
{$IFDEF FPC}{$mode delphi}{$H+}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils{$ELSE}System.Classes, System.SysUtils{$ENDIF},
  RuneViewModel, RuneBindings, RuneHostController;

const
  ProbeTree = '{"kind":"form","name":"Document","w":480,"h":230,"fmx_layout":true,"children":[' + '{"kind":"edit","name":"Field","x":12,"y":12,"w":204,"h":32,"text":"stale"},' +
    '{"kind":"label","name":"Summary","x":12,"y":55,"w":400,"h":32,"text":"stale"},' + '{"kind":"checkbox","name":"Flag","x":12,"y":102,"w":140,"h":32,"text":"Allow"},' +
    '{"kind":"button","name":"Apply","x":180,"y":101,"w":110,"h":35,"text":"Apply"},' + '{"kind":"button","name":"Unbound","x":320,"y":101,"w":125,"h":35,"text":"Other"}]}';

type
  TGuiModel = class(TRuneViewModel)
  private
    FTitle: UnicodeString;
    FAllowed, FCanToggle: Boolean;
    procedure SetTitle(const Value: UnicodeString);
    procedure SetAllowed(Value: Boolean);
    function GetCanToggle: Boolean;
    function GetCanApply: Boolean;
    function GetSummary: UnicodeString;
  public
    Calls, TitleWrites, AllowedWrites, WrongSenders: Integer;
    constructor Create(AOwner: TComponent); override;
    procedure Apply(Sender: TObject);
    procedure Batch;
  published
    property Title: UnicodeString read FTitle write SetTitle;
    property Summary: UnicodeString read GetSummary;
    property Allowed: Boolean read FAllowed write SetAllowed;
    property CanToggle: Boolean read GetCanToggle;
    property CanApply: Boolean read GetCanApply;
  end;

procedure BindModel(Doc: TRuneHostController; Model: TGuiModel);

implementation

constructor TGuiModel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTitle := 'Z';
  FCanToggle := True;
  DependsOn('Summary', ['Title', 'Allowed']);
  DependsOn('CanApply', ['Title', 'Allowed']);
end;

procedure TGuiModel.SetTitle(const Value: UnicodeString);
begin
  Inc(TitleWrites);
  // Reject and normalize optimistic UI edits without access to a widget.
  if Pos('!', Value) <> 0 then
    Exit;
  SetField(FTitle, WideUpperCase(Value), 'Title');
end;

procedure TGuiModel.SetAllowed(Value: Boolean);
begin
  Inc(AllowedWrites);
  SetField(FAllowed, Value, 'Allowed');
end;

function TGuiModel.GetCanToggle: Boolean;
begin
  Result := FCanToggle;
end;

function TGuiModel.GetCanApply: Boolean;
begin
  Result := FAllowed and (FTitle <> '');
end;

function TGuiModel.GetSummary: UnicodeString;
begin
  if FAllowed then
    Result := 'Ready: ' + FTitle
  else
    Result := 'Draft: ' + FTitle;
end;

procedure TGuiModel.Apply(Sender: TObject);
begin
  if Sender <> Self then
    Inc(WrongSenders);
  Inc(Calls);
end;

procedure TGuiModel.Batch;
begin
  BeginUpdate;
  try
    Title := 'discarded';
    Title := 'batch';
    Allowed := False;
    SetField(FCanToggle, False, 'CanToggle');
  finally
    EndUpdate;
  end;
end;

procedure BindModel(Doc: TRuneHostController; Model: TGuiModel);
var
  B: TRuneBindings;
begin
  B := TRuneBindings.Create(nil);
  try
    B.EditText('Field', 'Title');
    B.Caption('Summary', 'Summary');
    B.Checked('Flag', 'Allowed');
    B.Enabled('Flag', 'CanToggle');
    B.Command('Apply', Model.Apply, 'CanApply');
    B.LoadBoundTree(Doc, Model, ProbeTree);
  finally
    B.Free;
  end;
end;

end.
