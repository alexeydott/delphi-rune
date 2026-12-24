// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonWaveTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads, cwstring, {$ENDIF}SysUtils, Classes, Math, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
  RuneBridge, RuneRibbon, RuneErrors;

const
  Markup = '<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Tests">' + '<labelControl id="caption" label="Heading" tooltip="Info"/>' +
    '<slider id="gain" label="Gain" min="-10" max="13" step="4" value="-2" zoomButtons="true" ' + 'onAction="Commit" onPreview="Live" getValue="ReadGain"/>' +
    '<progress id="done" label="Done" min="-5" max="20" value="0" indeterminate="true" getIndeterminate="Busy"/>' + '<hyperlink id="link" label="Demo only" href="notepad" onAction="Approve"/>' +
    '</group></tab></tabs></ribbon></customUI>';
  EditorMarkup = '<customUI><ribbon><tabs><tab id="home"><group id="g">' + '<editBox id="name" text="initial" maxLength="8" width="160" onChange="Save" getText="ReadName"/>' +
    '<comboBox id="picked" selectedId="choiceB" onChange="Pick">' + '<item id="choiceA" label="Same"/><item id="choiceB" label="Same"/></comboBox>' +
    '<comboBox id="fixed" editable="false" onChange="Pick"><item id="fixA" label="Fixed"/></comboBox>' + '<spinBox id="count" min="-10" max="9" step="4" value="-2" onChange="Count"/>' +
    '<fontComboBox id="font" text="Rune Missing Fixture 749A" onChange="Family"/>' + '</group></tab></tabs></ribbon></customUI>';
  Header = '"generation":2,"revision":11,"id":"gain","kind":"slider","tag":"x"';

type
  TObserver = class
    Previews, Changes, Actions, Providers: Integer;
    Last: TRuneRibbonEvent;
    procedure Preview(const E: TRuneRibbonEvent);
    procedure Change(const E: TRuneRibbonEvent);
    procedure Action(const E: TRuneRibbonEvent);
    procedure Provide(const C: TRuneRibbonControl; var D: TRuneRibbonDelta);
  end;

procedure Check(B: Boolean; const S: string);
begin
  if not B then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF})
end;

procedure TObserver.Preview(const E: TRuneRibbonEvent);
begin
  Inc(Previews);
  Last := E
end;

procedure TObserver.Change(const E: TRuneRibbonEvent);
begin
  Inc(Changes);
  Last := E
end;

procedure TObserver.Action(const E: TRuneRibbonEvent);
begin
  Inc(Actions);
  Last := E
end;

procedure TObserver.Provide(const C: TRuneRibbonControl; var D: TRuneRibbonDelta);
begin
  Inc(Providers);
  if C.Callbacks.GetValue = 'ReadGain' then
  begin
    D.Fields := [rrValue];
    D.Value := 2
  end
  else if C.Callbacks.GetIndeterminate = 'Busy' then
  begin
    D.Fields := [rrIndeterminate];
    D.Indeterminate := False
  end
  else if C.Callbacks.GetText = 'ReadName' then
  begin
    D.Fields := [rrText];
    D.Text := 'provider'
  end
  else
    raise Exception.Create('Provider called for passive metadata');
end;

procedure WireEvent(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
begin
  if Context <> nil then
    Inc(PInteger(Context)^)
end;

procedure Routes(R: TRuneRibbon; O: TObserver);
var
  Failed: Boolean;
begin
  R.OnAction := O.Action;
  R.OnPreview := O.Preview;
  R.OnChange := O.Change;
  Check(not R.HandleEvent('Other', 'ribbon_preview', '{}'), 'foreign node consumed');
  Check(not R.HandleEvent('r', 'change', '{}'), 'ordinary change consumed');
  Check(R.HandleEvent('r', 'ribbon_preview', '{' + Header + ',"callback":"Live","on_action":"Commit","on_preview":"Live","phase":"preview","value":-2147483648}'), 'preview ignored');
  Check((O.Previews = 1) and (O.Changes = 0) and (O.Actions = 0) and (O.Last.Phase = repPreview) and O.Last.HasValue and (O.Last.Value = Low(Integer)) and (O.Last.Callback = 'Live') and
    (O.Last.DeclaredAction = 'Commit') and (O.Last.DeclaredPreview = 'Live'), 'preview route, lower bound or legacy isolation');
  R.HandleEvent('r', 'ribbon_change', '{' + Header + ',"callback":"Commit","phase":"commit","value":2147483647}');
  Check((O.Changes = 1) and (O.Actions = 0) and (O.Last.Value = High(Integer)) and (O.Last.Phase = repCommit), 'commit route');
  R.HandleEvent('r', 'ribbon_action', '{"generation":2,"revision":11,"id":"link","kind":"hyperlink","callback":"Approve","href":"notepad"}');
  Check((O.Actions = 1) and (O.Last.Phase = repNone) and not O.Last.HasValue and (O.Last.Href = 'notepad'), 'inert hyperlink');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_change', '{' + Header + ',"phase":"commit","value":2147483648}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Changes = 1), 'out-of-range event was delivered');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_preview', '{' + Header + ',"phase":"commit","value":0}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Previews = 1), 'wrong event phase was delivered');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_change', '{' + Header + ',"phase":"commit","value":-1.5}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed, 'fraction silently rounded');
end;

procedure Integration(R: TRuneRibbon; O: TObserver; var Calls: Integer);
var
  S: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  Before: UInt64;
  Fail: Boolean;
begin
  R.LoadXml(Markup);
  S := R.ReadState;
  C := S.Control('gain');
  Check((S.Control('caption').Kind = 'label') and (S.Control('caption').Tooltip = 'Info') and not S.Control('caption').HasValue, 'passive label');
  Check((C.Kind = 'slider') and C.HasMin and C.HasMax and C.HasStep and C.HasValue and (C.Min = -10) and (C.Max = 13) and (C.Step = 4) and (C.Value = -2) and C.ZoomButtons and
    (C.Callbacks.OnPreview = 'Live') and (C.Callbacks.OnAction = 'Commit'), 'typed slider snapshot');
  C := S.Control('done');
  Check(C.HasValue and not C.HasStep and C.Indeterminate and (C.Callbacks.GetIndeterminate = 'Busy'), 'progress snapshot');
  Check(S.Control('link').Href = 'notepad', 'inert target');
  R.OnResolve := O.Provide;
  R.Refresh;
  R.OnResolve := nil;
  S := R.ReadState;
  Check((O.Providers = 2) and (S.Control('gain').Value = 2) and not S.Control('done').Indeterminate, 'numeric resolver');
  R.SetSliderRange('gain', Low(Integer), High(Integer), 4, High(Integer));
  C := R.ReadControl('gain');
  Check((C.Min = Low(Integer)) and (C.Max = High(Integer)) and (C.Value = High(Integer)), 'exact terminal off-grid value');
  R.SetValue('gain', Low(Integer));
  R.SetZoomButtons('gain', False);
  R.SetProgressRange('done', -100, 100, 0);
  R.SetIndeterminate('done', True);
  R.SetHref('link', 'literal data');
  R.SetTooltip('link', 'local information');
  R.SetTooltip('caption', '');
  S := R.ReadState;
  Check((S.Control('done').Value = 0) and S.Control('done').Indeterminate and not S.Control('gain').ZoomButtons and (S.Control('caption').Tooltip = '') and (S.Control('link').Href = 'literal data')
    and (S.Control('link').Tooltip = 'local information'), 'typed setters');
  Before := S.Revision;
  Fail := False;
  try
    R.SetValue('gain', Low(Integer) + 1)
  except
    on ERuneRibbonError do
      Fail := True
  end;
  Check(Fail, 'off-lattice owner value allowed');
  Fail := False;
  try
    R.SetSliderRange('gain', 7, 6, 0, 9)
  except
    on ERuneRibbonError do
      Fail := True
  end;
  Check(Fail, 'invalid range accepted');
  Fail := False;
  try
    R.SetHref('link', '')
  except
    on ERuneRibbonError do
      Fail := True
  end;
  Check(Fail, 'empty hyperlink accepted');
  Fail := False;
  try
    R.SetValue('caption', 0)
  except
    on ERuneRibbonError do
      Fail := True
  end;
  Check(Fail, 'passive label accepted numeric mutation');
  S := R.ReadState;
  Check((S.Revision = Before) and (S.Control('gain').Value = Low(Integer)) and (Calls = 0), 'partial failure or echo');
end;

procedure EditorRoutes(R: TRuneRibbon; O: TObserver);
const
  Head = '"id":"editor","generation":17,"revision":45,"phase":"commit",';
var
  B, P: Integer;
  Failed: Boolean;
  V: TRuneRibbonVersion;
  procedure Reject(const S: string);
  begin
    Failed := False;
    try
      R.HandleEvent('r', 'ribbon_change', '{' + Head + S + '}')
    except
      on ERuneProtocolError do
        Failed := True
    end;
    Check(Failed and (O.Changes = B), 'malformed editor event reached callback');
  end;

begin
  B := O.Changes;
  P := O.Previews;
  R.HandleEvent('r', 'ribbon_change', '{' + Head + '"kind":"editBox","callback":"Save","on_change":"Save","text":""}');
  V := O.Last.Version;
  Check((O.Changes = B + 1) and O.Last.HasText and (O.Last.Text = '') and (O.Last.DeclaredChange = 'Save') and (O.Last.Callback = 'Save') and not O.Last.HasValue and (V.Generation = 17) and
    (V.Revision = 45), 'empty edit commit');
  R.HandleEvent('r', 'ribbon_change', '{' + Head + '"kind":"comboBox","text":"Same","item_id":"two","selected_index":1}');
  Check((O.Last.ItemId = 'two') and (O.Last.SelectedIndex = 1) and (O.Last.Text = 'Same'), 'stable combo identity');
  R.HandleEvent('r', 'ribbon_change', '{' + Head + '"kind":"comboBox","text":"Same","item_id":null,"selected_index":null}');
  Check((O.Last.ItemId = '') and (O.Last.SelectedIndex = -1) and (O.Last.Text = 'Same'), 'free text vs same item label');
  R.HandleEvent('r', 'ribbon_change', '{' + Head + '"kind":"spinBox","value":-2147483648}');
  Check(O.Last.HasValue and (O.Last.Value = Low(Integer)) and not O.Last.HasText, 'spin event carried formatted text');
  R.HandleEvent('r', 'ribbon_change', '{' + Head + '"kind":"fontComboBox","text":"Private Face","font_source":"private"}');
  Check(O.Last.HasText and (O.Last.FontSource = rfsPrivate), 'font source');
  B := O.Changes;
  Reject('"kind":"editBox","text":null');
  Reject('"kind":"comboBox","text":"x","item_id":"one"');
  Reject('"kind":"spinBox","value":3.5');
  Reject('"kind":"fontComboBox","text":"Missing","font_source":null');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_preview', '{"id":"e","kind":"editBox","generation":1,"revision":1,"phase":"preview","text":"draft"}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Previews = P), 'editor draft was delivered as slider preview');
end;

function FindPrivateFixture: string;
var
  N, I: Integer;
  Base, Parent, Rel: string;
begin
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(GetEnvironmentVariable('RUNE_RIBBON_TEST_FONT')));
{$ELSE}
  Result := GetEnvironmentVariable('RUNE_RIBBON_TEST_FONT');
{$ENDIF}
  if Result <> '' then
    Exit;
  Rel := 'tests' + PathDelim + 'ru-signs-font' + PathDelim + 'RuSignsFont-Regular.ttf';
  for N := 0 to 1 do
  begin
    if N = 0 then
      Base := {$IFDEF FPC}UTF8Decode(UTF8String(GetCurrentDir)){$ELSE}GetCurrentDir{$ENDIF}
    else
      Base := ExtractFileDir(ExpandFileName(ParamStr(0)));
    for I := 0 to 12 do
    begin
      Result := IncludeTrailingPathDelimiter(Base) + Rel;
      if FileExists(Result) then
        Exit;
      Parent := ExtractFileDir(Base);
      if Parent = Base then
        Break;
      Base := Parent;
    end;
  end;
  Check(False, 'Set RUNE_RIBBON_TEST_FONT to the project-private RuSignsFont-Regular.ttf fixture');
end;

procedure RegisterFixture;
var
  F: TFileStream;
  Bytes: TBytes;
  Family: AnsiString;
begin
  Family := 'RuSignsFont Hybrid';
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FindPrivateFixture){$ELSE}FindPrivateFixture{$ENDIF}, fmOpenRead or fmShareDenyWrite);
  try
    Check((F.Size > 0) and (F.Size < 16 * 1024 * 1024), 'invalid fixture size');
    SetLength(Bytes, Integer(F.Size));
    F.ReadBuffer(Bytes[0], Length(Bytes));
  finally
    F.Free
  end;
  Check(rune_bridge_register_font_v1(@Bytes[0], Length(Bytes), PAnsiChar(Family)) = RUNE_OK, 'private font registration');
end;

// Validate the third-party owner path independently of native GUI validation.
// Use a BMP character plus a supplemental scalar; Delphi Length counts 3 UTF-16 units.
procedure ChoiceBudgets(R: TRuneRibbon);
var
  S: TRuneRibbonSnapshot;
  Before: TRuneRibbonVersion;
  C, OriginalFixed: TRuneRibbonControl;
  D: TRuneRibbonDelta;
  U: string;
  Failed, Found: Boolean;
  I: Integer;
begin
  OriginalFixed := R.ReadControl('fixed');
  U := WideChar($6F22) + WideChar($D83D) + WideChar($DE80);
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrItems, rrMaxLength];
  D.MaxLength := 2;
  SetLength(D.Items, 3);
  D.Items[0] := TRuneRibbonItem.Make('ok', U);
  D.Items[1] := TRuneRibbonItem.Make('hidden', 'later');
  D.Items[1].Visible := False;
  D.Items[2] := TRuneRibbonItem.Make('off', 'longer');
  D.Items[2].Enabled := False;
  R.Update('fixed', D);
  R.SelectItem('fixed', 'ok');
  S := R.ReadState;
  C := S.Control('fixed');
  Check((C.MaxLength = 2) and (C.Text = U) and (C.SelectedItemId = 'ok') and (Length(C.Items) = 3), 'inactive choices or Unicode scalar budget rejected');
  R.SelectItem('fixed', '');
  Before := R.ReadState.Version;
  D.Fields := [rrItems];
  D.Items[1].Visible := True;
  Failed := False;
  try
    R.UpdateAt('fixed', D, Before)
  except
    on E: ERuneRibbonError do
      Failed := E.Status < 0
  end;
  Check(Failed, 'showing an oversized selectable option succeeded');
  D.Items[1].Visible := False;
  D.Items[2].Enabled := True;
  Failed := False;
  try
    R.UpdateAt('fixed', D, Before)
  except
    on E: ERuneRibbonError do
      Failed := E.Status < 0
  end;
  Check(Failed, 'enabling an oversized selectable option succeeded');
  D.Items[2].Enabled := False;
  D.Items[0].LabelText := U + 'x';
  Failed := False;
  try
    R.UpdateAt('fixed', D, Before)
  except
    on E: ERuneRibbonError do
      Failed := E.Status < 0
  end;
  Check(Failed, 'oversized selectable option accepted despite no selected item');
  S := R.ReadState;
  C := S.Control('fixed');
  Check((S.Revision = Before.Revision) and (not C.Items[1].Visible) and (not C.Items[2].Enabled) and (C.Items[0].LabelText = U) and (C.SelectedIndex < 0),
    'invalid choices partly mutated owner state');
  // The missing authored font is preserved. Its field budget may not truncate it.
  Failed := False;
  try
    R.SetMaxLength('font', 2)
  except
    on E: ERuneRibbonError do
      Failed := E.Status < 0
  end;
  Check(Failed and (R.ReadState.Revision = Before.Revision), 'shortened existing font text without owner consent');
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrText, rrMaxLength];
  D.Text := '';
  D.MaxLength := 2;
  R.UpdateAt('font', D, Before);
  S := R.ReadState;
  C := S.Control('font');
  Found := False;
  for I := 0 to High(S.FontFamilies) do
    if (S.FontFamilies[I].Name = 'RuSignsFont Hybrid') and (S.FontFamilies[I].Source = rfsPrivate) then
      Found := True;
  Check((C.Text = '') and (C.MaxLength = 2) and Found, 'field limit filtered the shared font inventory');
  Failed := False;
  try
    R.SetFontFamily('font', 'RuSignsFont Hybrid')
  except
    on E: ERuneRibbonError do
      Failed := E.Status < 0
  end;
  Check(Failed and (R.ReadState.Revision = S.Revision), 'font exceeding its local budget selected');
  R.SetMaxLength('font', 256);
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrItems, rrSelection, rrMaxLength];
  D.Items := OriginalFixed.Items;
  D.SelectedId := OriginalFixed.SelectedItemId;
  D.MaxLength := OriginalFixed.MaxLength;
  R.Update('fixed', D);
end;

procedure EditorIntegration(R: TRuneRibbon; O: TObserver; var Calls: Integer);
const
  Missing = 'Rune Missing Fixture 749A';
var
  S, After: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  D: TRuneRibbonDelta;
  V: TRuneRibbonVersion;
  Seen, Failed: Boolean;
  I, InitialCalls, InitialGetters: Integer;
  U: string;
  Choices: TRuneRibbonItems;
begin
  InitialCalls := Calls;
  RegisterFixture;
  R.LoadXml(EditorMarkup);
  S := R.ReadState;
  C := S.Control('name');
  Check((C.EditorKind = rekEdit) and C.HasText and (C.Text = 'initial') and C.HasWidth and (C.Width = 160) and C.HasMaxLength and (C.MaxLength = 8) and not C.HasEditable and
    (C.Callbacks.OnChange = 'Save') and (C.Callbacks.GetText = 'ReadName'), 'edit snapshot');
  C := S.Control('picked');
  Check((C.EditorKind = rekCombo) and C.HasEditable and C.Editable and (C.Text = 'Same') and (C.SelectedIndex = 1) and (C.SelectedItemId = 'choiceB'), 'duplicate label stable identity');
  C := S.Control('fixed');
  Check(not C.Editable and C.HasEditable and (C.SelectedItemId = '') and (C.Text = ''), 'readonly empty');
  C := S.Control('count');
  Check((C.EditorKind = rekSpin) and C.HasStep and (C.Value = -2) and not C.HasText and not C.HasMaxLength and C.HasWidth, 'spin snapshot');
  C := S.Control('font');
  Check((C.EditorKind = rekFont) and C.HasFontAvailable and not C.FontAvailable and (C.FontSource = rfsUnavailable) and (C.Text = Missing), 'missing on import');
  Seen := False;
  for I := 0 to High(S.FontFamilies) do
  begin
    Check((S.FontFamilies[I].Name <> '') and (S.FontFamilies[I].Source in [rfsPrivate, rfsSystem]), 'untyped font membership');
    if S.FontFamilies[I].Name = 'RuSignsFont Hybrid' then
    begin
      Check(not Seen and (S.FontFamilies[I].Source = rfsPrivate), 'private provenance');
      Seen := True
    end
  end;
  Check(Seen, 'registered private face missing');
  ChoiceBudgets(R);
  R.SetFontFamily('font', 'RUSIGNSFONT HYBRID');
  C := R.ReadControl('font');
  Check(C.FontAvailable and (C.FontSource = rfsPrivate) and (C.Text = 'RuSignsFont Hybrid'), 'canonical private family');
  R.SetFontFamily('font', '');
  C := R.ReadControl('font');
  Check(C.HasText and (C.Text = '') and not C.FontAvailable, 'clear font');
  R.SetEditorText('picked', 'Same');
  C := R.ReadControl('picked');
  Check((C.SelectedIndex = -1) and (C.Text = 'Same'), 'free identical combo');
  R.SelectItem('picked', 'choiceA');
  Check(R.ReadControl('picked').SelectedItemId = 'choiceA', 'select by stable ID');
  SetLength(Choices, 2);
  Choices[0] := TRuneRibbonItem.Make('different', 'New');
  Choices[1] := TRuneRibbonItem.Make('choiceA', 'Renamed');
  R.SetItems('picked', Choices, 'choiceA');
  C := R.ReadControl('picked');
  Check((C.SelectedIndex = 1) and (C.Text = 'Renamed'), 'replace and reorder');
  R.SelectItem('fixed', 'fixA');
  Check(R.ReadControl('fixed').Text = 'Fixed', 'readonly selection');
  R.SetComboEditable('fixed', True);
  R.SetEditorText('fixed', 'Free');
  Check(R.ReadControl('fixed').SelectedIndex = -1, 'set editable');
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrEditable, rrSelection];
  D.Editable := False;
  D.SelectedId := 'fixA';
  R.Update('fixed', D);
  R.SetSpinRange('count', Low(Integer), High(Integer), 4, High(Integer));
  C := R.ReadControl('count');
  Check((C.Min = Low(Integer)) and (C.Max = High(Integer)) and (C.Value = High(Integer)), 'spin exact upper endpoint');
  R.SetValue('count', Low(Integer));
  R.SetEditorWidth('picked', 191);
  Check(R.ReadControl('picked').Width = 191, 'editor width');
  InitialGetters := O.Providers;
  R.OnResolve := O.Provide;
  R.Refresh;
  R.OnResolve := nil;
  Check((O.Providers = InitialGetters + 1) and (R.ReadControl('name').Text = 'provider'), 'explicit getText provider');
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrText, rrMaxLength, rrWidth];
  D.MaxLength := 2;
  D.Width := 203;
  U := WideChar($6F22) + WideChar($D83D) + WideChar($DE80);
  D.Text := U;
  S := R.ReadState;
  V := S.Version;
  R.UpdateAt('name', D, V);
  After := R.ReadState;
  C := After.Control('name');
  Check((C.Text = U) and (C.Width = 203) and (C.MaxLength = 2) and (After.Revision = S.Revision + 1), 'Unicode scalar atomic edit');
  Failed := False;
  try
    R.UpdateAt('name', D, V)
  except
    on E: ERuneRibbonStaleError do
      Failed := E.Status = RUNE_STALE
  end;
  Check(Failed, 'stale revision not typed');
  S := R.ReadState;
  Failed := False;
  try
    R.SetMaxLength('name', 1)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'truncated authored text');
  Failed := False;
  try
    R.SetEditorText('name', U + 'x')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'too many scalars');
  Failed := False;
  try
    R.SetEditorText('name', #10)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'multiline accepted');
  Failed := False;
  try
    R.SetEditorText('fixed', 'Fixed')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'readonly accepted text');
  Failed := False;
  try
    R.SetFontFamily('font', Missing)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'new unavailable font accepted');
  Failed := False;
  try
    R.SetFontFamily('name', '')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'font API accepted ordinary text field');
  Failed := False;
  try
    R.SetValue('count', Low(Integer) + 1)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'spin off lattice');
  D.Fields := [rrSelection, rrText];
  D.SelectedId := 'choiceA';
  D.Text := 'oops';
  Failed := False;
  try
    R.Update('picked', D)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'ambiguous patch accepted');
  After := R.ReadState;
  Check((After.Revision = S.Revision) and (After.Control('name').Text = U) and (Calls = InitialCalls), 'partial failure or echo');
  V := S.Version;
  R.LoadXml(EditorMarkup);
  D.Fields := [rrText];
  D.Text := 'retry';
  Failed := False;
  try
    R.UpdateAt('name', D, V)
  except
    on E: ERuneRibbonStaleError do
      Failed := E.Status = RUNE_STALE
  end;
  Check(Failed and (R.ReadControl('name').Text = 'initial') and (Calls = InitialCalls), 'stale generation changed reloaded editor');
end;

procedure LargeCaptionLayout(R: TRuneRibbon; var Calls: Integer);
const
  CaptionMarkup = '<customUI><ribbon><tabs><tab id="t" label="Design"><group id="g" label="Selection">' +
    '<button id="legacy" size="large" label="Prepare analysis packet for A"/>' +
    '<button id="wrapped" size="large" label="Prepare analysis packet for B" largeLabelLayout="wrap"/>' +
    '<label id="note" label="Information"/></group></tab></tabs></ribbon></customUI>';
var
  S: TRuneRibbonSnapshot;
  Before: UInt64;
  Fail: Boolean;
  InitialCalls: Integer;
begin
  InitialCalls := Calls;
  R.LoadXml(CaptionMarkup);
  S := R.ReadState;
  Check((S.Control('legacy').LargeLabelLayout = rrllSingleLine) and
    (S.Control('wrapped').LargeLabelLayout = rrllWrap) and
    (S.Control('wrapped').LabelText = 'Prepare analysis packet for B'), 'authored optional caption layout');
  Before := S.Revision;
  R.SetLargeLabelLayout('legacy', rrllWrap);
  S := R.ReadState;
  Check((S.Revision = Before + 1) and (S.Control('legacy').LargeLabelLayout = rrllWrap), 'typed opt-in update');
  Before := S.Revision;
  R.SetLargeLabelLayout('legacy', rrllWrap);
  S := R.ReadState;
  Check(S.Revision = Before, 'same caption layout is a no-op');
  R.SetSize('legacy', rrsNormal);
  S := R.ReadState;
  Check(S.Control('legacy').LargeLabelLayout = rrllWrap, 'preference persists when normal size');
  R.SetLargeLabelLayout('legacy', rrllSingleLine);
  S := R.ReadState;
  Check((S.Control('legacy').LargeLabelLayout = rrllSingleLine) and
    (S.Control('legacy').ButtonSize = rrsNormal) and
    (S.Control('legacy').LabelText = 'Prepare analysis packet for A'), 'reset caption preference only');
  Before := S.Revision;
  Fail := False;
  try
    R.SetLargeLabelLayout('note', rrllWrap)
  except
    on ERuneRibbonError do
      Fail := True
  end;
  Check(Fail, 'passive control accepted command caption layout');
  S := R.ReadState;
  Check((S.Revision = Before) and (S.Control('wrapped').LargeLabelLayout = rrllWrap) and
    (Calls = InitialCalls), 'invalid update rollback and no callback');
end;

procedure CheckboxPresentation(R: TRuneRibbon; var Calls: Integer);
const
  CheckMarkup = '<customUI><ribbon><tabs><tab id="t" label="Home"><group id="g" label="Settings">' +
    '<checkBox id="check" label="Include details" pressed="true" onAction="Toggle"/>' +
    '<toggleButton id="legacy" label="Legacy" size="large" imageMso="FileSave" largeLabelLayout="wrap"/>' +
    '<button id="plain" label="Other"/></group></tab></tabs></ribbon></customUI>';
var
  S: TRuneRibbonSnapshot;
  D: TRuneRibbonDelta;
  Before: UInt64;
  InitialCalls: Integer;
  Failed: Boolean;
begin
  InitialCalls := Calls;
  R.LoadXml(CheckMarkup);
  S := R.ReadState;
  Check((S.Control('check').Kind = 'toggleButton') and (S.Control('check').TogglePresentation = rrtpCheckbox) and
    S.Control('check').Pressed and (S.Control('check').Callbacks.OnAction = 'Toggle') and
    (S.Control('legacy').TogglePresentation = rrtpButton), 'typed checkbox alias and original toggle default');
  Before := S.Revision;
  R.SetPressed('check', False);
  S := R.ReadState;
  Check((S.Revision = Before + 1) and not S.Control('check').Pressed and
    (S.Control('check').TogglePresentation = rrtpCheckbox), 'existing typed pressed update');
  Before := S.Revision;
  Failed := False;
  try
    R.SetTogglePresentation('legacy', rrtpCheckbox)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'incompatible checkbox face accepted without explicit reset');
  S := R.ReadState;
  Check(S.Revision = Before, 'invalid presentation changes the document');
  D := Default(TRuneRibbonDelta);
  D.Fields := [rrTogglePresentation, rrSize, rrImage, rrLargeLabelLayout, rrPressed];
  D.TogglePresentation := rrtpCheckbox;
  D.Size := rrsNormal;
  D.ImageMso := '';
  D.LargeLabelLayout := rrllSingleLine;
  D.Pressed := True;
  R.Update('legacy', D);
  S := R.ReadState;
  Check((S.Revision = Before + 1) and (S.Control('legacy').TogglePresentation = rrtpCheckbox) and
    (S.Control('legacy').ButtonSize = rrsNormal) and (S.Control('legacy').ImageMso = '') and S.Control('legacy').Pressed,
    'atomic checkbox presentation and incompatible metadata reset');
  Before := S.Revision;
  R.SetTogglePresentation('legacy', rrtpCheckbox);
  S := R.ReadState;
  Check(S.Revision = Before, 'same checkbox presentation is a no-op');
  Failed := False;
  try
    R.SetTogglePresentation('plain', rrtpCheckbox)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'ordinary command accepted checkbox presentation');
  S := R.ReadState;
  Check(S.Revision = Before, 'invalid kind changed document');
  R.SetTogglePresentation('legacy', rrtpButton);
  S := R.ReadState;
  Check((S.Revision = Before + 1) and (S.Control('legacy').TogglePresentation = rrtpButton) and
    S.Control('legacy').Pressed and (Calls = InitialCalls), 'reset presentation only; no synthetic callbacks');
end;

procedure Main;
var
  H: PRuneHost;
  R: TRuneRibbon;
  O: TObserver;
  Calls: Integer;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved: TFPUExceptionMask; {$ENDIF}
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved := EnterRuneFpcFloatScope;
  try {$ENDIF}
    Calls := 0;
    H := rune_host_create(@WireEvent, @Calls);
    Check(H <> nil, 'null native host');
    try
      TRuneRibbon.PrepareStandalone(H, 'r');
      R := TRuneRibbon.Create(H, 'r');
      try
        O := TObserver.Create;
        try
          Routes(R, O);
          EditorRoutes(R, O);
          if ParamCount = 0 then
          begin
            Integration(R, O, Calls);
            EditorIntegration(R, O, Calls);
            LargeCaptionLayout(R, Calls);
            CheckboxPresentation(R, Calls)
          end
          else if (ParamCount = 1) and (ParamStr(1) = '--checkbox-only') then
            CheckboxPresentation(R, Calls)
          else if (ParamCount = 1) and (ParamStr(1) = '--large-captions-only') then
            LargeCaptionLayout(R, Calls)
          else if (ParamCount = 1) and (ParamStr(1) = '--legacy-only') then
            Integration(R, O, Calls)
          else
            Check((ParamCount = 1) and (ParamStr(1) = '--routes-only'), 'Unknown arguments');
        finally
          O.Free
        end;
      finally
        R.Free
      end;
    finally
      rune_host_destroy(H)
    end;
{$IF DEFINED(FPC) AND DEFINED(LINUX)} finally
    LeaveRuneFpcFloatScope(Saved)
  end; {$ENDIF}
end;

begin
  try
    Main;
    Writeln('PASS: Ribbon typed contract')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
