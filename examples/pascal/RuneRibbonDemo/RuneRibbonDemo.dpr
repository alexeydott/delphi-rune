// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonDemo;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cthreads, cwstring, BaseUnix, {$ENDIF} SysUtils, Classes,
{$ELSE}
  System.SysUtils, System.Classes, Winapi.Windows,
{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} RuneFpcFloatEnv, {$ENDIF}
  RuneBridge, RuneRibbon, RuneRibbonDates, RuneControls, RuneErrors, RuneTheme, RuneDemoAppearance;

const
  MarkerSvg = '<svg xmlns=''http://www.w3.org/2000/svg'' width=''24'' height=''24'' viewBox=''0 0 24 24''>' + '<path fill=''#22B8CF'' d=''M12 1L23 12L12 23L1 12Z''/></svg>';
  Tree = '{"kind":"form","name":"Document","w":920,"h":490,"fmx_layout":true,"children":[@buttons@' + '{"kind":"ribbon","name":"Tools","align":"top","x":0,"y":0,"w":920,"h":132},' +
    '{"kind":"label","name":"Status","anchors":{"left":true,"right":true,"top":true,"bottom":false},"x":22,"y":166,"w":870,"h":36,"text":"Ready: try commands, switch tabs and edit the document."},' +
    '{"kind":"edit","name":"Editor","anchors":{"left":true,"right":true,"top":true,"bottom":false},"x":22,"y":224,"w":820,"h":42,"text":"Notes stay in the document while the ribbon changes."},' +
    '{"kind":"label","name":"ScheduleHelp","anchors":{"left":true,"right":true,"top":true,"bottom":false},"x":22,"y":328,"w":870,"h":26,"text":"Schedule: edit fields, then Apply plan. Resize the window to explore adaptive groups."},' +
    '{"kind":"label","name":"ScheduleDraft","anchors":{"left":true,"right":true,"top":true,"bottom":false},"x":22,"y":360,"w":870,"h":32,"text":"Draft: not loaded"},' +
    '{"kind":"label","name":"ScheduleResult","anchors":{"left":true,"right":true,"top":true,"bottom":false},"x":22,"y":402,"w":870,"h":32,"text":"Applied plan: none"}]}';
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' + '<tab id="home" label="Home" keytip="H"><group id="document" label="Document">' +
    '<button id="save" label="Save" size="large" imageMso="FileSave" keytip="S" onAction="SaveDocument" tag="document"/>' +
    '<toggleButton id="editing" label="Read only" onAction="SetReadOnly" keytip="R"/>' + '<dropDown id="format" label="Format" onAction="PickFormat" getItemCount="FormatCount" ' +
    'getItemLabel="FormatLabel" getSelectedItemIndex="FormatSelection"/>' + '<menu id="more" label="More"><button id="rename" label="Rename Save" onAction="RenameSave"/>' +
    '<menuSeparator id="line"/><menu id="advanced" label="Advanced"><button id="reset" label="Reset label" onAction="ResetSave"/></menu></menu>' +
    '</group></tab><tab id="view" label="View" keytip="V"><group id="display" label="Display">' + '<button id="back" label="Go to Home" onAction="GoHome"/>' +
    '<separator id="divider"/><toggleButton id="showextra" label="Show export" pressed="true" onAction="ShowExtra"/>' + '</group><group id="extras" label="Export" getVisible="ExtraVisible">' +
    '<splitButton id="split" size="large"><button id="export" label="Export" imageMso="FileSave" onAction="Export"/>' +
    '<menu id="variants" label="Export as"><button id="export_copy" label="Export copy" size="small" ' +
    'imageSvg="&lt;svg xmlns=&apos;http://www.w3.org/2000/svg&apos; width=&apos;24&apos; height=&apos;24&apos; viewBox=&apos;0 0 24 24&apos;&gt;' +
    '&lt;path fill=&apos;#22B8CF&apos; d=&apos;M12 1L23 12L12 23L1 12Z&apos;/&gt;&lt;/svg&gt;" onAction="ExportCopy"/></menu></splitButton>' + '</group></tab>' +
    '<tab id="schedule" label="Schedule" keytip="P">' +
    '<group id="schedule_details" label="Plan details">' +
    '<editBox id="plan_title" label="Title" text="Weekly review" width="176" maxLength="64" keytip="T" onChange="PlanChanged"/>' +
    '<dateField id="plan_date" label="Date" dateValue="2026-07-01" dateLocale="en-GB" dateMin="2024-01-01" dateMax="2099-12-31" allowEmpty="true" showToday="true" width="188" keytip="D" onChange="PlanChanged"/>' +
    '</group><group id="schedule_options" label="Options">' +
    '<comboBox id="plan_channel" label="Format" editable="false" selectedId="brief" width="132" keytip="F" onChange="PlanChanged"><item id="brief" label="Brief"/><item id="full" label="Full agenda"/><item id="checklist" label="Checklist"/></comboBox>' +
    '<spinBox id="plan_copies" label="Copies" min="1" max="20" step="1" value="2" width="72" keytip="C" onChange="PlanChanged"/>' +
    '<checkBox id="plan_notes" label="Include notes" pressed="true" keytip="N" onAction="PlanChanged"/>' +
    '</group><group id="schedule_commands" label="Commands">' +
    '<button id="plan_apply" label="Apply plan" size="large" imageMso="FileSave" keytip="A" onAction="ApplyPlan"/>' +
    '<menu id="plan_manage" label="Manage plan" keytip="M"><button id="plan_reset" label="Reset draft" onAction="ResetPlan"/>' +
    '<button id="plan_restore" label="Restore last applied" onAction="RestorePlan"/></menu>' +
    '</group></tab></tabs></ribbon></customUI>';

type
  // An application-owned, in-memory example. Ribbon editors commit locally;
  // only the explicit Apply command changes the saved plan.
  TSchedulePlan = record
    Title, FormatId: string;
    Day: TRuneCivil;
    Copies: Integer;
    IncludeNotes: Boolean;
    class function Defaults: TSchedulePlan; static;
    function Same(const Other: TSchedulePlan): Boolean;
    function Ready: Boolean;
    function Summary: string;
  end;

  TDemo = class
  private
    Host: PRuneHost;
    Ribbon: TRuneRibbon;
    Failure: string;
    Trace: THandleStream;
    ExtraVisible: Boolean;
    SelectedFormat: string;
    ActionCount, ResolveCount, TestVisits: Integer;
    AppliedPlan: TSchedulePlan;
    HasAppliedPlan: Boolean;
    PlanApplyCount: Integer;
    procedure Initialize;
    procedure Resolve(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
    procedure UnsubscribeDuringRefresh(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
    procedure ModifyDuringRefresh(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
    procedure Action(const E: TRuneRibbonEvent);
    procedure SetStatus(const S: string);
    procedure PutText(const Id, S: string);
    function ReadPlan(const State: TRuneRibbonSnapshot): TSchedulePlan;
    procedure ShowPlan(const State: TRuneRibbonSnapshot);
    procedure SetPlan(const Value: TSchedulePlan; const Expected: TRuneRibbonVersion);
    procedure PlanAction(const E: TRuneRibbonEvent);
    procedure TestSchedule;
    procedure TraceAction(const E: TRuneRibbonEvent);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Run;
    procedure SelfTest;
    procedure OpenTrace(const FileName: string);
  end;

procedure Require(Check: Boolean; const Detail: string);
begin
  if not Check then
    raise ERuneError.Create(Detail)
end;

class function TSchedulePlan.Defaults: TSchedulePlan;
begin
  Result := Default(TSchedulePlan);
  Result.Title := 'Weekly review';
  Result.Day := TRuneCivil.Date(2026, 7, 1);
  Result.FormatId := 'brief';
  Result.Copies := 2;
  Result.IncludeNotes := True
end;

function TSchedulePlan.Same(const Other: TSchedulePlan): Boolean;
begin
  Result := (Title = Other.Title) and (Day.Kind = Other.Day.Kind) and
    (Day.Text = Other.Day.Text) and (FormatId = Other.FormatId) and
    (Copies = Other.Copies) and (IncludeNotes = Other.IncludeNotes)
end;

function TSchedulePlan.Ready: Boolean;
begin
  Result := (Trim(Title) <> '') and (Day.Kind = rckCivilDate) and
    ((FormatId = 'brief') or (FormatId = 'full') or (FormatId = 'checklist')) and
    (Copies >= 1) and (Copies <= 20)
end;

function TSchedulePlan.Summary: string;
var
  DateText, FormatText, NotesText: string;
begin
  DateText := Day.Text;
  if Day.Kind = rckEmptyCivil then
    DateText := '(no date)';
  FormatText := FormatId;
  if FormatId = 'brief' then FormatText := 'Brief'
  else if FormatId = 'full' then FormatText := 'Full agenda'
  else if FormatId = 'checklist' then FormatText := 'Checklist';
  if IncludeNotes then NotesText := 'with notes' else NotesText := 'no notes';
  Result := Title + ' | ' + DateText + ' | ' + FormatText + ' | ' +
    IntToStr(Copies) + ' copies | ' + NotesText
end;

function EventText(P: PAnsiChar): string;
begin
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(P));
{$ELSE}
  Result := UTF8ToString(P);
{$ENDIF}
end;

procedure LogLine(const S: string);
{$IFNDEF FPC}
var
  H: THandle;
  U: UTF8String;
  Written: Cardinal;
{$ENDIF}
begin
{$IFDEF FPC}
  Writeln(UTF8Encode(S));
{$ELSE}
  // GUI builds need no console. Honor redirection; no stdout is also valid.
  H := GetStdHandle(STD_OUTPUT_HANDLE);
  if (H = 0) or (H = INVALID_HANDLE_VALUE) then
    Exit;
  U := UTF8Encode(S + #13#10);
  WriteFile(H, U[1], Length(U), Written, nil);
{$ENDIF}
end;

procedure EventCallback(Ctx: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  D: TDemo;
begin
  D := TDemo(Ctx);
  // Errors stay on the caller's side of the ABI; never unwind a Pascal exception into Rust.
  try
    try
      if HandleDemoTheme(D.Host, EventText(Name), EventText(Kind)) then
        Exit;
      if D.Ribbon <> nil then
        D.Ribbon.HandleEvent(EventText(Name), EventText(Kind), EventText(Payload));
    except
      on E: Exception do
        if D.Failure = '' then
          D.Failure := string(E.Message)
    end;
  except
    ExitCode := 1;
  end;
end;

constructor TDemo.Create;
begin
  inherited Create;
  ExtraVisible := True;
  SelectedFormat := 'md';
  Host := rune_host_create(@EventCallback, Self);
  Require(Host <> nil, 'Host creation failed');
  Ribbon := TRuneRibbon.Create(Host, 'Tools');
  Ribbon.OnResolve := Resolve;
  Ribbon.OnAction := Action;
end;

destructor TDemo.Destroy;
begin
  FreeAndNil(Ribbon);
  rune_host_destroy(Host);
  if Assigned(Trace) then
  begin
    FileClose(Trace.Handle);
    Trace.Free
  end;
  inherited;
end;

procedure TDemo.Initialize;
var
  U: UTF8String;
begin
  U := UTF8Encode(WithDemoThemes(Tree, 22, 282, False));
  CheckRune('document tree', rune_bridge_load_tree(Host, PAnsiChar(U)));
  SyncDemoThemeButtons(Host);
  Ribbon.LoadXml(Xml);
  Ribbon.Refresh;
  ShowPlan(Ribbon.ReadState);
end;

procedure TDemo.PutText(const Id, S: string);
var
  N, U: UTF8String;
begin
  N := UTF8Encode(Id);
  U := UTF8Encode(S);
  CheckRune('update ' + Id, rune_bridge_push_text(Host, PAnsiChar(N), PAnsiChar(U)));
end;

procedure TDemo.SetStatus(const S: string);
begin
  PutText('Status', S)
end;

function TDemo.ReadPlan(const State: TRuneRibbonSnapshot): TSchedulePlan;
var
  C: TRuneRibbonControl;
begin
  C := State.Control('plan_title');
  Require((C.EditorKind = rekEdit) and C.HasText, 'Schedule title editor missing');
  Result.Title := C.Text;
  C := State.Control('plan_date');
  Require((C.EditorKind = rekDate) and C.HasDate, 'Schedule date editor missing');
  C.DateState.Validate;
  Result.Day := C.DateState.Value;
  C := State.Control('plan_channel');
  Require((C.EditorKind = rekCombo) and C.HasEditable and not C.Editable, 'Schedule choice editor missing');
  Result.FormatId := C.SelectedItemId;
  C := State.Control('plan_copies');
  Require((C.EditorKind = rekSpin) and C.HasValue, 'Schedule count editor missing');
  Result.Copies := C.Value;
  C := State.Control('plan_notes');
  Require(C.TogglePresentation = rrtpCheckbox, 'Schedule checkbox missing');
  Result.IncludeNotes := C.Pressed
end;

procedure TDemo.ShowPlan(const State: TRuneRibbonSnapshot);
var
  P: TSchedulePlan;
  Marker: string;
begin
  P := ReadPlan(State);
  if not P.Ready then Marker := 'Incomplete draft: '
  else if HasAppliedPlan and P.Same(AppliedPlan) then Marker := 'Draft matches applied: '
  else Marker := 'Unapplied draft: ';
  PutText('ScheduleDraft', Marker + P.Summary);
  if HasAppliedPlan then
    PutText('ScheduleResult', 'Applied plan #' + IntToStr(PlanApplyCount) + ': ' + AppliedPlan.Summary)
  else
    PutText('ScheduleResult', 'Applied plan: none. No files, reminders or messages are created.')
end;

procedure TDemo.SetPlan(const Value: TSchedulePlan; const Expected: TRuneRibbonVersion);
var
  Batch: TRuneRibbonModelDelta;
begin
  // One checked quiet transaction: no intermediate date/title/count or
  // choice state is exposed, and no editor-change events are manufactured.
  Batch := Default(TRuneRibbonModelDelta);
  Batch.Fields := [rmfControls];
  SetLength(Batch.Controls, 5);
  Batch.Controls[0].Id := 'plan_title';
  Batch.Controls[0].Delta.Fields := [rrText];
  Batch.Controls[0].Delta.Text := Value.Title;
  Batch.Controls[1].Id := 'plan_date';
  Batch.Controls[1].Delta.Fields := [rrDate];
  Batch.Controls[1].Delta.DateDelta := TRuneRibbonDateDelta.SetValue(Value.Day);
  Batch.Controls[2].Id := 'plan_channel';
  Batch.Controls[2].Delta.Fields := [rrSelection];
  Batch.Controls[2].Delta.SelectedId := Value.FormatId;
  Batch.Controls[3].Id := 'plan_copies';
  Batch.Controls[3].Delta.Fields := [rrValue];
  Batch.Controls[3].Delta.Value := Value.Copies;
  Batch.Controls[4].Id := 'plan_notes';
  Batch.Controls[4].Delta.Fields := [rrPressed];
  Batch.Controls[4].Delta.Pressed := Value.IncludeNotes;
  Ribbon.ApplyModelAt(Batch, Expected)
end;

procedure TDemo.PlanAction(const E: TRuneRibbonEvent);
var
  S: TRuneRibbonSnapshot;
  P: TSchedulePlan;
begin
  S := Ribbon.ReadState;
  // Work from the actual committed local Ribbon state, not a draft/preview
  // or a fabricated source-owner receipt.
  if (E.Generation <> S.Generation) or (E.Revision <> S.Revision) then
    Exit;
  P := ReadPlan(S);
  if E.Callback = 'PlanChanged' then
  begin
    if ((E.Id = 'plan_title') and (E.EventKind = 'ribbon_change') and E.HasText and (E.Text = P.Title)) or
       ((E.Id = 'plan_date') and (E.EventKind = 'ribbon_change') and E.HasDate and
        (E.DateChange.Value.Kind = P.Day.Kind) and (E.DateChange.Value.Text = P.Day.Text)) or
       ((E.Id = 'plan_channel') and (E.EventKind = 'ribbon_change') and E.HasText and (E.ItemId = P.FormatId)) or
       ((E.Id = 'plan_copies') and (E.EventKind = 'ribbon_change') and E.HasValue and (E.Value = P.Copies)) or
       ((E.Id = 'plan_notes') and (E.EventKind = 'ribbon_action') and E.HasPressed and (E.Pressed = P.IncludeNotes)) then
    begin
      SetStatus('Schedule draft changed. Apply plan to save it in this demo.');
      ShowPlan(S)
    end;
    Exit
  end;
  if E.EventKind <> 'ribbon_action' then Exit;
  if (E.Id = 'plan_apply') and (E.Callback = 'ApplyPlan') then
  begin
    if not P.Ready then SetStatus('Enter a title, civil date and format before applying.')
    else if HasAppliedPlan and P.Same(AppliedPlan) then SetStatus('This plan is already applied.')
    else
    begin
      AppliedPlan := P;
      HasAppliedPlan := True;
      Inc(PlanApplyCount);
      SetStatus('Plan applied in memory. No files, reminders or messages are created.')
    end
  end
  else if (E.Id = 'plan_reset') and (E.Callback = 'ResetPlan') then
  begin
    SetPlan(TSchedulePlan.Defaults, S.Version);
    SetStatus('Draft reset; last applied plan is unchanged.')
  end
  else if (E.Id = 'plan_restore') and (E.Callback = 'RestorePlan') then
  begin
    if HasAppliedPlan then
    begin
      SetPlan(AppliedPlan, S.Version);
      SetStatus('Restored last applied plan without applying again.')
    end
    else SetStatus('No plan has been applied yet.')
  end else Exit;
  ShowPlan(Ribbon.ReadState)
end;

procedure TDemo.Resolve(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
begin
  if (Current.Id = 'extras') and (Current.Callbacks.GetVisible = 'ExtraVisible') then
  begin
    Delta.Fields := [rrVisible];
    Delta.Visible := ExtraVisible;
    Exit
  end;
  if (Current.Id <> 'format') or (Current.Callbacks.GetItemCount <> 'FormatCount') then
    Exit;
  Inc(ResolveCount);
  Delta.Fields := [rrItems, rrSelection];
  SetLength(Delta.Items, 3);
  Delta.Items[0] := TRuneRibbonItem.Make('text', 'Plain text');
  Delta.Items[1] := TRuneRibbonItem.Make('md', 'Markdown');
  Delta.Items[2] := TRuneRibbonItem.Make('html', 'HTML');
  Delta.SelectedId := SelectedFormat;
end;

procedure TDemo.UnsubscribeDuringRefresh(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
begin
  Inc(TestVisits);
  Ribbon.OnResolve := nil;
end;

procedure TDemo.ModifyDuringRefresh(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
begin
  if Current.Id <> 'format' then
    Exit;
  Ribbon.SetLabel('save', 'Newer owner update');
  Delta.Fields := [rrLabel];
  Delta.LabelText := 'Must not publish stale values';
end;

procedure TDemo.Action(const E: TRuneRibbonEvent);
begin
  Inc(ActionCount);
  if E.EventKind = 'ribbon_select_tab' then
  begin
    SetStatus('Tab: ' + E.Id);
    if E.Id = 'schedule' then ShowPlan(Ribbon.ReadState)
  end
  else if (E.Callback = 'PlanChanged') or (E.Callback = 'ApplyPlan') or
          (E.Callback = 'ResetPlan') or (E.Callback = 'RestorePlan') then
    PlanAction(E)
  else if E.Callback = 'SetReadOnly' then
  begin
    CheckRune('editor enabled', rune_bridge_set_enabled(Host, 'Editor', Ord(not E.Pressed)));
    Ribbon.SetEnabled('save', not E.Pressed);
    SetStatus('Edit mode changed')
  end
  else if E.Callback = 'SaveDocument' then
    SetStatus('Save requested by ' + E.Id + '; the demo does not write files.')
  else if E.Callback = 'PickFormat' then
  begin
    SelectedFormat := E.ItemId;
    SetStatus('Document format: ' + E.ItemId)
  end
  else if E.Callback = 'RenameSave' then
  begin
    Ribbon.SetLabel('save', 'Save draft');
    SetStatus('Save command renamed by Delphi')
  end
  else if E.Callback = 'ResetSave' then
  begin
    Ribbon.SetLabel('save', 'Save');
    SetStatus('Save command restored')
  end
  else if E.Callback = 'GoHome' then
    Ribbon.SetActiveTab('home')
  else if E.Callback = 'ShowExtra' then
  begin
    ExtraVisible := E.Pressed;
    Ribbon.Refresh;
    SetStatus('Export group visibility updated')
  end
  else if (E.Callback = 'Export') or (E.Callback = 'ExportCopy') then
    SetStatus('Export action: ' + E.Id);
  if Assigned(Trace) then
    TraceAction(E);
end;

procedure TDemo.OpenTrace(const FileName: string);
var
  H: THandle;
begin
  if (FileName = '') or (ExpandFileName(FileName) <> FileName) then
    raise ERuneError.Create('Trace needs a new, absolute filename');
  // Create exclusively. Diagnostic flags must never truncate an existing trace/file.
{$IFDEF FPC}
{$IFDEF UNIX}
  H := fpOpen(PAnsiChar(UTF8Encode(FileName)), O_WrOnly or O_Creat or O_Excl, &600);
  if H < 0 then
    RaiseLastOSError;
{$ELSE}
  raise ERuneError.Create('This trace mode is supported by Linux/FPC or Windows/Delphi');
{$ENDIF}
{$ELSE}
  H := CreateFileW(PWideChar(FileName), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if H = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
{$ENDIF}
  try
    Trace := THandleStream.Create(H)
  except
    FileClose(H);
    raise
  end;
end;

procedure TDemo.TraceAction(const E: TRuneRibbonEvent);
var
  S: TRuneRibbonSnapshot;
  Bytes: UTF8String;
  Line: string;
begin
  // Write only known demo IDs, generation/revision and resolved control state.
  // Never emit arbitrary user-entered editor text, XML markup or payloads.
  S := Ribbon.ReadState;
  Line := 'event=' + E.EventKind + ' id=' + E.Id + ' callback=' + E.Callback + ' item=' + E.ItemId + ' selected=' + string(IntToStr(E.SelectedIndex)) + ' pressed=' + string(IntToStr(Ord(E.Pressed))) +
    ' event_generation=' + string(UIntToStr(E.Generation)) + ' event_revision=' + string(UIntToStr(E.Revision)) + ' active=' + S.ActiveTab + ' save_enabled=' +
    string(IntToStr(Ord(S.Control('save').Enabled))) + ' export_visible=' + string(IntToStr(Ord(S.Control('extras').Visible))) + ' save_renamed=' +
    string(IntToStr(Ord(S.Control('save').LabelText = 'Save draft'))) + ' generation=' + string(UIntToStr(S.Generation)) + ' revision=' + string(UIntToStr(S.Revision)) + #10;
  Bytes := UTF8Encode(Line);
  Trace.WriteBuffer(Bytes[1], Length(Bytes));
end;

procedure TDemo.Run;
begin
  Initialize;
  CheckRuneWindow(rune_bridge_run_window(Host, 'Ribbon UI - Delphi / Rune', 920, 490));
  if Failure <> '' then
    raise ERuneError.Create(Failure);
end;

// Read only forward, returning short chunks even when the caller provides a large buffer.
type
  TReadOnlyPipe = class(TStream)
  private
    FData: UTF8String;
    FOffset: Integer;
  public
    constructor Create(const Bytes: UTF8String);
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

constructor TReadOnlyPipe.Create(const Bytes: UTF8String);
begin
  inherited Create;
  FData := Bytes
end;

function TReadOnlyPipe.Read(var Buffer; Count: Longint): Longint;
begin
  Result := Length(FData) - FOffset;
  if Result > Count then
    Result := Count;
  if Result > 7 then
    Result := 7;
  if Result > 0 then
  begin
    Move(FData[FOffset + 1], Buffer, Result);
    Inc(FOffset, Result)
  end;
end;

function TReadOnlyPipe.Write(const Buffer; Count: Longint): Longint;
begin {$IFDEF FPC}Result := 0; {$ENDIF} raise EStreamError.Create('Read-only test pipe')
end;

function TReadOnlyPipe.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin {$IFDEF FPC}Result := 0; {$ENDIF} raise EStreamError.Create('Non-seekable test pipe')
end;

procedure TDemo.SelfTest;
var
  S, T: TRuneRibbonSnapshot;
  Items: TRuneRibbonItems;
  Pipe: TReadOnlyPipe;
  U, Prefix: UTF8String;
  Name: string;
  Failed: Boolean;
  M: TMemoryStream;
  BeforeEdit: string;
  C: TRuneRibbonControl;
  Delta: TRuneRibbonDelta;
begin
  Initialize;
  S := Ribbon.ReadState;
  BeforeEdit := ReadRuneEditJson(Host, 'Editor');
  CheckRune('appearance dark', rune_bridge_emit_test_event(Host, 'ThemeDark', 'press', '{}'));
  Require(GetRuneTheme(Host).Requested = rtmDark, 'Dark not applied');
  CheckRune('appearance light', rune_bridge_emit_test_event(Host, 'ThemeLight', 'press', '{}'));
  Require(GetRuneTheme(Host).Requested = rtmLight, 'Light not applied');
  CheckRune('appearance system', rune_bridge_emit_test_event(Host, 'ThemeSystem', 'press', '{}'));
  T := Ribbon.ReadState;
  Require((GetRuneTheme(Host).Requested = rtmSystem) and (S.Generation = T.Generation) and (S.Revision = T.Revision) and (ActionCount = 0) and (ReadRuneEditJson(Host, 'Editor') = BeforeEdit),
    'Appearance changed the ribbon, editor or owner callbacks');
  Require((S.ActiveTab = 'home') and (Length(S.Tabs) = 3) and (S.Control('schedule').LabelText = 'Schedule'), 'tab order or selection incorrect');
  C := S.Control('format');
  Require((S.Control('export_copy').Icon.Kind = rikSvg) and (S.Control('export_copy').ButtonSize = rrsSmall), 'XML SVG and small size missing');
  Require((ResolveCount = 1) and (C.SelectedIndex = 1) and (Length(C.Items) = 3), 'getter refresh or selection missing');
  Require((C.Callbacks.OnAction = 'PickFormat') and (C.Callbacks.GetItemLabel = 'FormatLabel'), 'callback metadata lost');
  Ribbon.OnResolve := UnsubscribeDuringRefresh;
  Ribbon.Refresh;
  Require((TestVisits = 2) and not Assigned(Ribbon.OnResolve), 'resolver change disrupted an in-flight batch');
  Ribbon.Refresh;
  Require(TestVisits = 2, 'unsubscribed provider was called again');
  Ribbon.OnResolve := ModifyDuringRefresh;
  Failed := False;
  try
    Ribbon.Refresh
  except
    on E: ERuneRibbonError do
      Failed := E.Status = RUNE_STALE
  end;
  Require(Failed and (Ribbon.ReadControl('save').LabelText = 'Newer owner update') and (Ribbon.ReadControl('format').LabelText = 'Format'), 'stale resolution overwrote intervening update');
  Ribbon.OnResolve := Resolve;
  BeforeEdit := ReadRuneEditJson(Host, 'Editor');
  Name := #$00E9 + #$6F22 + #$D83D + #$DE80 + ' "A\B"';
  Ribbon.SetLabel('save', Name);
  Require(Ribbon.ReadControl('save').LabelText = Name, 'Unicode, quote or slash corrupted');
  Delta := Default (TRuneRibbonDelta);
  Delta.Fields := [rrTag, rrImage, rrKeytip];
  Delta.Tag := Name;
  Delta.ImageMso := 'FileOpen';
  Delta.Keytip := 'K';
  Ribbon.Update('save', Delta);
  C := Ribbon.ReadControl('save');
  Require((C.Tag = Name) and (C.Keytip = 'K') and (C.ImageMso = 'FileOpen'), 'command metadata not updated');
  Delta.Fields := [rrImage];
  Delta.ImageMso := '';
  Ribbon.Update('save', Delta);
  Require(Ribbon.ReadControl('save').ImageMso = '', 'typed icon removal failed');
  Ribbon.SetSvgIcon('save', MarkerSvg);
  Ribbon.SetSize('save', rrsNormal);
  C := Ribbon.ReadControl('save');
  Require((C.Icon.Kind = rikSvg) and (C.Icon.SvgText <> '') and (C.ButtonSize = rrsNormal), 'SVG string and normal size missing');
  // Verify a borrowed, short-read stream (including BOM) on the same setter.
  U := UTF8Encode(MarkerSvg);
  SetLength(Prefix, 3);
  Prefix[1] := AnsiChar($EF);
  Prefix[2] := AnsiChar($BB);
  Prefix[3] := AnsiChar($BF);
  Pipe := TReadOnlyPipe.Create(Prefix + U);
  try
    Ribbon.SetSvgIcon('save', Pipe)
  finally
    Pipe.Free
  end;
  S := Ribbon.ReadState;
  SetLength(U, 1);
  U[1] := AnsiChar($FF);
  Pipe := TReadOnlyPipe.Create(U);
  try
    Failed := False;
    try
      Ribbon.SetSvgIcon('save', Pipe)
    except
      on E: ERuneRibbonError do
        Failed := True
    end;
    Require(Failed and (Ribbon.ReadState.Revision = S.Revision), 'Malformed UTF-8 SVG changed state')
  finally
    Pipe.Free
  end;
  Failed := False;
  try
    Ribbon.SetSvgIcon('save', 'not SVG')
  except
    on E: ERuneRibbonError do
      Failed := True
  end;
  Require(Failed and (Ribbon.ReadState.Revision = S.Revision), 'Invalid SVG changed state');
  Failed := False;
  try
    Ribbon.SetSize('home', rrsSmall)
  except
    on E: ERuneRibbonError do
      Failed := True
  end;
  Require(Failed and (Ribbon.ReadState.Revision = S.Revision), 'Structural size incorrectly accepted');
  Delta := Default (TRuneRibbonDelta);
  Delta.Fields := [rrImage, rrIcon];
  Delta.ImageMso := 'FileOpen';
  Delta.Icon := TRuneRibbonIcon.Svg(MarkerSvg);
  Failed := False;
  try
    Ribbon.Update('save', Delta)
  except
    on E: ERuneRibbonError do
      Failed := True
  end;
  Require(Failed and (Ribbon.ReadState.Revision = S.Revision), 'Accepted conflicting icon sources');
  Delta.Fields := [rrImage, rrSize];
  Delta.Size := rrsLarge;
  Ribbon.Update('save', Delta);
  C := Ribbon.ReadControl('save');
  Require((C.ImageMso = 'FileOpen') and (C.Icon.Kind = rikNone) and (C.ButtonSize = rrsLarge), 'Built-in did not replace SVG');
  Ribbon.ClearIcon('save');
  C := Ribbon.ReadControl('save');
  Require((C.ImageMso = '') and (C.Icon.Kind = rikNone), 'Built-in icon not cleared');
  Ribbon.SetPressed('editing', True);
  Require(Ribbon.ReadControl('editing').Pressed, 'toggle not patched');
  Ribbon.SetEnabled('save', False);
  Require(not Ribbon.ReadControl('save').Enabled, 'disable failed');
  Ribbon.SetVisible('more', False);
  Require(not Ribbon.ReadControl('more').Visible, 'visibility failed');
  Ribbon.SetActiveTab('view');
  Require(Ribbon.ReadState.ActiveTab = 'view', 'tab failed');
  SetLength(Items, 2);
  Items[0] := TRuneRibbonItem.Make('one', 'One');
  Items[1] := TRuneRibbonItem.Make('two', Name);
  Ribbon.SetItems('format', Items, 'two');
  Require(Ribbon.ReadControl('format').SelectedIndex = 1, 'items not patched atomically');
  Ribbon.SelectItem('format', '');
  Require(Ribbon.ReadControl('format').SelectedIndex = -1, 'clear selection not observed');
  S := Ribbon.ReadState;
  Failed := False;
  try
    Ribbon.ApplyJson('{"controls":[{"id":"save","label":"Wrong"},{"id":"absent","visible":false}]}')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Require(Failed and (Ribbon.ReadState.Revision = S.Revision) and (Ribbon.ReadControl('save').LabelText = Name), 'failed patch changed state');
  Failed := False;
  try
    Ribbon.LoadXml('<customUI>')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Require(Failed and (Ribbon.ReadState.Generation = S.Generation), 'invalid XML replaced document');
  Failed := False;
  try
    Ribbon.LoadXml('x'#0'y')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Require(Failed, 'accepted embedded NUL');
  Failed := False;
  try
    Ribbon.LoadXml(string(#$D800))
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Require(Failed, 'accepted invalid UTF-16');
  U := UTF8Encode(StringReplace(Xml, 'label="Save"', 'label="' + #$00E9 + #$6F22 + '"', []));
  SetLength(Prefix, 3);
  Prefix[1] := AnsiChar($EF);
  Prefix[2] := AnsiChar($BB);
  Prefix[3] := AnsiChar($BF);
  Pipe := TReadOnlyPipe.Create(Prefix + U);
  try
    Ribbon.LoadXml(Pipe)
  finally
    Pipe.Free
  end;
  T := Ribbon.ReadState;
  Require((T.Generation > S.Generation) and (T.Control('save').LabelText = #$00E9 + #$6F22), 'short-read UTF-8 stream failed');
  M := TMemoryStream.Create;
  try
    Prefix := 'not xml:';
    M.WriteBuffer(Prefix[1], Length(Prefix));
    M.WriteBuffer(U[1], Length(U));
    M.Position := Length(Prefix);
    Ribbon.LoadXml(M);
    Require(M.Position = M.Size, 'stream position or ownership was changed');
  finally
    M.Free
  end;
  SetLength(Prefix, 1);
  Prefix[1] := AnsiChar($FF);
  Pipe := TReadOnlyPipe.Create(Prefix + U);
  try
    Failed := False;
    try
      Ribbon.LoadXml(Pipe)
    except
      on ERuneRibbonError do
        Failed := True
    end;
    Require(Failed, 'accepted malformed UTF-8')
  finally
    Pipe.Free
  end;
  Require(ReadRuneEditJson(Host, 'Editor') = BeforeEdit, 'ribbon update discarded neighboring edit');
  Require(ActionCount = 0, 'programmatic commands echoed user events');
  TRuneRibbon.PrepareStandalone(Host, 'Tools');
  Ribbon.LoadXml(Xml);
  Require(Ribbon.ReadControl('save').Callbacks.OnAction = 'SaveDocument', 'standalone import failed');
  Require(not Ribbon.HandleEvent('Other', 'ribbon_action', '{}'), 'event accepted for different ribbon');
  Require(not Ribbon.HandleEvent('Tools', 'change', '{}'), 'ordinary edit event consumed by ribbon');
  Initialize;
  // Synthetic dispatch checks the ABI/Delphi handoff only, not GUI hit testing.
  S := Ribbon.ReadState;
  U := UTF8Encode('{"generation":' + string(UIntToStr(S.Generation)) + ',"revision":' + string(UIntToStr(S.Revision)) + ',"id":"rename","kind":"button","callback":"RenameSave","tag":""}');
  CheckRune('event dispatch', rune_bridge_emit_test_event(Host, 'Tools', 'ribbon_action', PAnsiChar(U)));

  Require((Failure = '') and (ActionCount = 1) and (Ribbon.ReadControl('save').LabelText = 'Save draft'), 'Delphi could not patch reentrantly');
  TestSchedule
end;

procedure TDemo.TestSchedule;
var
  S, T: TRuneRibbonSnapshot;
  P, Q: TSchedulePlan;
  BeforeCount: Integer;
  OriginalEditor: string;
  Failed: Boolean;

  procedure Click(const Id, Callback, Kind: string);
  var
    State: TRuneRibbonSnapshot;
    U: UTF8String;
  begin
    // Synthetic command handoff only, not a physical pointer/calendar test.
    State := Ribbon.ReadState;
    U := UTF8Encode('{"generation":' + UIntToStr(State.Generation) +
      ',"revision":' + UIntToStr(State.Revision) + ',"id":"' + Id +
      '","kind":"' + Kind + '","callback":"' + Callback + '","tag":""}');
    CheckRune('schedule command selftest', rune_bridge_emit_test_event(Host, 'Tools', 'ribbon_action', PAnsiChar(U)));
    Require(Failure = '', 'Schedule callback failed')
  end;

begin
  HasAppliedPlan := False;
  PlanApplyCount := 0;
  OriginalEditor := ReadRuneEditJson(Host, 'Editor');
  BeforeCount := ActionCount;
  Ribbon.SetActiveTab('schedule');
  S := Ribbon.ReadState;
  Require(S.ActiveTab = 'schedule', 'Schedule tab not active');
  P := TSchedulePlan.Defaults;
  Require(ReadPlan(S).Same(P), 'Schedule XML defaults differ');
  P.Title := 'Release review';
  P.Day := TRuneCivil.Date(2028, 2, 29);
  P.FormatId := 'checklist';
  P.Copies := 7;
  P.IncludeNotes := False;
  SetPlan(P, S.Version);
  T := Ribbon.ReadState;
  Require((T.Generation = S.Generation) and (T.Revision > S.Revision) and
    ReadPlan(T).Same(P) and (ActionCount = BeforeCount), 'Schedule checked quiet transaction failed');
  // A stale owner transaction cannot overwrite the actual draft.
  Failed := False;
  try
    SetPlan(TSchedulePlan.Defaults, S.Version)
  except
    on E: ERuneRibbonError do Failed := E.Status = RUNE_STALE
  end;
  Require(Failed and ReadPlan(Ribbon.ReadState).Same(P), 'Schedule accepted a stale batch');
  Click('plan_apply', 'ApplyPlan', 'button');
  Require(HasAppliedPlan and AppliedPlan.Same(P) and (PlanApplyCount = 1), 'Schedule apply did not save actual draft');
  Click('plan_apply', 'ApplyPlan', 'button');
  Require(PlanApplyCount = 1, 'Schedule repeated unchanged apply');
  Q := P;
  Q.Day := TRuneCivil.Empty;
  Q.Title := '';
  S := Ribbon.ReadState;
  SetPlan(Q, S.Version);
  Click('plan_apply', 'ApplyPlan', 'button');
  Require((PlanApplyCount = 1) and AppliedPlan.Same(P) and
    (ReadPlan(Ribbon.ReadState).Day.Kind = rckEmptyCivil), 'Incomplete draft changed last applied plan');
  Click('plan_restore', 'RestorePlan', 'button');
  Require(ReadPlan(Ribbon.ReadState).Same(P) and (PlanApplyCount = 1), 'Restore changed applied plan or did not restore');
  Click('plan_reset', 'ResetPlan', 'button');
  Q := TSchedulePlan.Defaults;
  Require(ReadPlan(Ribbon.ReadState).Same(Q) and AppliedPlan.Same(P) and
    (PlanApplyCount = 1), 'Reset changed saved plan');
  S := Ribbon.ReadState;
  CheckRune('appearance during schedule', rune_bridge_emit_test_event(Host, 'ThemeDark', 'press', '{}'));
  T := Ribbon.ReadState;
  Require((S.Generation = T.Generation) and (S.Revision = T.Revision) and
    ReadPlan(T).Same(Q) and (PlanApplyCount = 1) and AppliedPlan.Same(P) and
    (ReadRuneEditJson(Host, 'Editor') = OriginalEditor), 'Theme changed schedule or document');
  CheckRune('restore system appearance', rune_bridge_emit_test_event(Host, 'ThemeSystem', 'press', '{}'));
  Require((ActionCount = BeforeCount + 5) and (Failure = ''), 'Unexpected schedule action echo');
end;

var
  D: TDemo;
  IsTest: Boolean;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}SavedFloat: TRuneFpcFloatEnvironment; {$ENDIF}

begin
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}SavedFloat := EnterRuneFpcFloatEnvironment;
  try {$ENDIF}
    IsTest := ParamStr(1) = '--selftest';
    try
      D := TDemo.Create;
      try
        if (ParamCount = 2) and (ParamStr(1) = '--trace') then
          D.OpenTrace(ParamStr(2))
        else if not((ParamCount = 0) or (IsTest and (ParamCount = 1))) then
          raise ERuneError.Create('Usage: RuneRibbonDemo [--selftest | --trace <new absolute path>]');
        if IsTest then
        begin
          D.SelfTest;
          LogLine('PASS Ribbon XML/stream, typed state, transaction, provider, no echo, reentrant dispatch')
        end
        else
          D.Run;
      finally
        D.Free
      end;
    except
      on E: Exception do
      begin
{$IFNDEF FPC}
        if not IsTest then
          MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Ribbon UI', MB_OK or MB_ICONERROR)
        else
{$ENDIF}
          LogLine('FAIL ' + string(E.ClassName) + ': ' + string(E.Message));
        ExitCode := 1
      end
    end;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} finally
    LeaveRuneFpcFloatEnvironment(SavedFloat)
  end; {$ENDIF}

end.
