// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMvvmExample;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
{$IFDEF MSWINDOWS}{$IFDEF FPC}Windows, {$ELSE}Winapi.Windows, {$ENDIF}{$ENDIF}
  RuneApplication, RuneHostController, RuneViewModel, RuneBindings, RuneBridge, RuneErrors;

const
  WindowTitle = 'Rune MVVM - Review a draft';
  Width = 540;
  Height = 506;
  Tree = '{"name":"Root","kind":"form","w":540,"h":506,"children":[' + '{"name":"Prompt","kind":"label","text":"Draft title","x":18,"y":14,"w":500,"h":26},' +
    '{"name":"TitleEdit","kind":"edit","x":18,"y":46,"w":500,"h":38},' + '{"name":"ReviewedCheck","kind":"checkbox","text":"Reviewed","x":18,"y":96,"w":200,"h":36},' +
    '{"name":"Apply","kind":"button","text":"Apply","x":354,"y":96,"w":164,"h":38},' + '{"name":"Status","kind":"label","x":18,"y":146,"w":500,"h":36},' +
    '{"name":"ReviewerPrompt","kind":"label","text":"Choose a reviewer (two share the same name)","x":18,"y":196,"w":500,"h":23},' +
    '{"name":"ReviewersList","kind":"list","x":18,"y":226,"w":280,"h":108,"item_height":34},' + '{"name":"Shuffle","kind":"button","text":"Rename / reorder","x":312,"y":226,"w":206,"h":38},' +
    '{"name":"Clear","kind":"button","text":"Clear list","x":312,"y":275,"w":206,"h":38},' +
    '{"name":"ReviewersCombo","kind":"input","x":18,"y":350,"w":500,"h":48,"input_label":"Search reviewers","input_search":"Search by name","placeholder":"Choose a reviewer","input":{"type":"combo","options":[],"selected":null}},'
    + '{"name":"ReviewerStatus","kind":"label","x":18,"y":420,"w":500,"h":60}]}';

type
  TDraft = class(TRuneViewModel)
  private
    FTitleText, FAppliedTitle, FAppliedReviewerKey: UnicodeString;
    FReviewed, FReordered: Boolean;
    FReviewers: TRuneChoiceList;
    FApplyCount: Integer;
    procedure SetTitleText(const Value: UnicodeString);
    procedure SetReviewed(Value: Boolean);
    function GetCanApply: Boolean;
    function GetStatusText: UnicodeString;
    function GetReviewerStatus: UnicodeString;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ApplyDraft(Sender: TObject);
    procedure RenameReviewers(Sender: TObject);
    procedure ClearReviewers(Sender: TObject);
    property ApplyCount: Integer read FApplyCount;
  published
    property Reviewers: TRuneChoiceList read FReviewers;
    property ReviewerStatus: UnicodeString read GetReviewerStatus;
    property TitleText: UnicodeString read FTitleText write SetTitleText;
    property Reviewed: Boolean read FReviewed write SetReviewed;
    property AppliedTitle: UnicodeString read FAppliedTitle;
    property AppliedReviewerKey: UnicodeString read FAppliedReviewerKey;
    property CanApply: Boolean read GetCanApply;
    property StatusText: UnicodeString read GetStatusText;
  end;

constructor TDraft.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FReviewers := CreateChoices('Reviewers');
  FReviewers.Replace([RuneChoice('north', 'Alex'), RuneChoice('south', 'Alex')], 'south');
  DependsOn('ReviewerStatus', ['Reviewers']);
  DependsOn('CanApply', ['TitleText', 'Reviewed', 'AppliedTitle', 'AppliedReviewerKey', 'Reviewers']);
  DependsOn('StatusText', ['TitleText', 'Reviewed', 'AppliedTitle', 'AppliedReviewerKey', 'Reviewers']);
end;

procedure TDraft.SetTitleText(const Value: UnicodeString);
begin
  SetField(FTitleText, Value, 'TitleText');
end;

procedure TDraft.SetReviewed(Value: Boolean);
begin
  SetField(FReviewed, Value, 'Reviewed');
end;

function TDraft.GetCanApply: Boolean;
begin
  Result := FReviewed and (Trim(FTitleText) <> '') and (Reviewers.SelectedKey <> '') and ((FTitleText <> FAppliedTitle) or (Reviewers.SelectedKey <> FAppliedReviewerKey));
end;

function TDraft.GetStatusText: UnicodeString;
begin
  if Trim(FTitleText) = '' then
    Result := 'Enter a draft title.'
  else if Reviewers.SelectedKey = '' then
    Result := 'Select a reviewer.'
  else if (FTitleText = FAppliedTitle) and (Reviewers.SelectedKey = FAppliedReviewerKey) then
    Result := 'Applied: ' + FAppliedTitle
  else if not FReviewed then
    Result := 'Mark the draft as reviewed.'
  else
    Result := 'Ready to apply: ' + FTitleText;
end;

function TDraft.GetReviewerStatus: UnicodeString;
begin
  if Reviewers.SelectedKey = '' then
    Result := 'No reviewer selected.'
  else
    Result := 'Selected reviewer key: ' + Reviewers.SelectedKey;
end;

procedure TDraft.RenameReviewers(Sender: TObject);
begin
  FReordered := not FReordered;
  if FReordered then
    Reviewers.Replace([RuneChoice('south', 'Alex (South)'), RuneChoice('north', 'Alex (North)')])
  else
    Reviewers.Replace([RuneChoice('north', 'Alex'), RuneChoice('south', 'Alex')]);
end;

procedure TDraft.ClearReviewers(Sender: TObject);
begin
  Reviewers.Replace([]);
end;

procedure TDraft.ApplyDraft(Sender: TObject);
begin
  if not CanApply then
    Exit;
  Inc(FApplyCount);
  BeginUpdate;
  try
    SetField(FAppliedTitle, FTitleText, 'AppliedTitle');
    SetField(FAppliedReviewerKey, Reviewers.SelectedKey, 'AppliedReviewerKey');
  finally
    EndUpdate;
  end;
end;

procedure BindDraft(Doc: TRuneHostController; Draft: TDraft);
var
  B: TRuneBindings;
begin
  B := TRuneBindings.Create(nil);
  try
    B.EditText('TitleEdit', 'TitleText');
    B.Checked('ReviewedCheck', 'Reviewed');
    B.Caption('Status', 'StatusText');
    B.Command('Apply', Draft.ApplyDraft, 'CanApply');
    B.ListChoice('ReviewersList', 'Reviewers');
    B.ComboChoice('ReviewersCombo', 'Reviewers');
    B.Caption('ReviewerStatus', 'ReviewerStatus');
    B.Command('Shuffle', Draft.RenameReviewers);
    B.Command('Clear', Draft.ClearReviewers);
    B.LoadBoundTree(Doc, Draft, Tree);
  finally
    B.Free; // the document owns the live binding session, not this recipe
  end;
end;

procedure SelfTest(Doc: TRuneHostController; Draft: TDraft);
var
  G: UInt64;
  RemovedOptionRejected: Boolean;
begin
  G := Doc.Generation;
  if Draft.CanApply then
    raise Exception.Create('An empty draft must not be applicable');
  if Draft.Reviewers.SelectedKey <> 'south' then
    raise Exception.Create('Wrong initial reviewer key');
  Doc.Press('Shuffle'); // labels and row positions changed, identities did not
  if Draft.Reviewers.SelectedKey <> 'south' then
    raise Exception.Create('Reorder changed the selection');
  Draft.BeginUpdate;
  try
    Draft.TitleText := 'Test note';
    Draft.Reviewed := True;
  finally
    Draft.EndUpdate;
  end;
  if not Draft.CanApply then
    raise Exception.Create('A reviewed draft must make Apply available');
  if Pos('Test note', Doc.ReadEditJson('TitleEdit')) = 0 then
    raise Exception.Create('The document did not receive the model edit');
  Doc.Press('Apply'); // exercise the real native press route, not a direct model call
  if (Draft.ApplyCount <> 1) or Draft.CanApply or (Draft.StatusText <> 'Applied: Test note') then
    raise Exception.Create('Apply did not update the draft exactly once');
  Doc.Press('Clear');
  // The application normally writes only the model. The headless test also
  // probes the native combo membership with a deliberately rejected patch.
  RemovedOptionRejected := False;
  try
    Doc.PatchInputJson('ReviewersCombo', '{"selected":"south"}')
  except
    on E: ERuneBridgeInputError do
      if E.Status = RUNE_BAD_RANGE then
        RemovedOptionRejected := True
      else
        raise
  end;
  if not RemovedOptionRejected then
    raise Exception.Create('Removed combo option is still selectable');
  if (Draft.Reviewers.SelectedKey <> '') or (Draft.ReviewerStatus <> 'No reviewer selected.') then
    raise Exception.Create('Clearing the reviewers left a stale selection');
  Doc.Press('Shuffle'); // repopulation must not invent a selection
  if Draft.Reviewers.SelectedKey <> '' then
    raise Exception.Create('Repopulation picked a reviewer');
  Draft.Reviewers.SelectedKey := 'north';
  // Idempotent same-key check against the new native option collection.
  Doc.PatchInputJson('ReviewersCombo', '{"selected":"north"}');
  if Doc.Generation <> G then
    raise Exception.Create('Choice updates replaced the live document');
  if not Draft.CanApply then
    raise Exception.Create('Changing only the reviewer did not enable Apply');
end;

procedure ReportMessage(const S: string; IsError: Boolean);
{$IFDEF MSWINDOWS}
var
  Handle: THandle;
  Channel, Written: DWORD;
  Bytes: UTF8String;
begin
  if IsError then
    Channel := STD_ERROR_HANDLE
  else
    Channel := STD_OUTPUT_HANDLE;
  Handle := GetStdHandle(Channel);
  if (Handle = 0) or (Handle = INVALID_HANDLE_VALUE) then
    if AttachConsole(DWORD(-1)) then
      Handle := GetStdHandle(Channel);
  if (Handle <> 0) and (Handle <> INVALID_HANDLE_VALUE) then
  begin
    Bytes := UTF8Encode(S + #13#10);
    WriteFile(Handle, Bytes[1], Length(Bytes), Written, nil);
  end;
{$ELSE}

begin
  if IsError then
    Writeln(StdErr, UTF8Encode(S))
  else
    Writeln(UTF8Encode(S));
{$ENDIF}
end;

procedure Run;
const
  Usage = 'Usage: RuneMvvmExample [--help | --selftest]';
var
  App: TRuneApplication;
  Doc: TRuneHostController;
  Draft: TDraft;
begin
  if (ParamCount = 1) and (ParamStr(1) = '--help') then
  begin
    ReportMessage(Usage, False);
    Exit;
  end;
  if (ParamCount > 1) or ((ParamCount = 1) and (ParamStr(1) <> '--selftest')) then
  begin
    ReportMessage(Usage, True);
    ExitCode := 2;
    Exit;
  end;
  App := TRuneApplication.Create(nil);
  try
    Draft := TDraft.Create(App);
    Doc := App.NewDocument;
    BindDraft(Doc, Draft);
    if ParamCount = 0 then
      App.Run(Doc, WindowTitle, Width, Height)
    else
    begin
      SelfTest(Doc, Draft);
      ReportMessage('PASS: draft model, native edit readback and native Apply command', False);
    end;
  finally
    App.Free;
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      ReportMessage(string(E.Message), True);
      ExitCode := 1
    end;
  end;

end.
