// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonUtilitiesTests;

{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneBridge, RuneRibbon, RuneTheme, RuneErrors;

const
  Legacy = '<customUI><ribbon><tabs><tab id="t"><group id="g"><button id="b"/></group></tab></tabs></ribbon></customUI>';

procedure Check(Value: Boolean; const Msg: string);
begin
  if not Value then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF});
end;

type
  TConsumer = class
    Host: PRuneHost;
    Ribbon: TRuneRibbon;
    Count: Integer;
    Last: TRuneRibbonEvent;
    BindTheme: Boolean;
    procedure Action(const E: TRuneRibbonEvent);
  end;

procedure TConsumer.Action(const E: TRuneRibbonEvent);
const
  Names: array [TRuneThemeMode] of string = ('systemPolicy', 'lightPolicy', 'darkPolicy');
var
  Mode, M: TRuneThemeMode;
  State: TRuneThemeState;
  D: TRuneRibbonModelDelta;
begin
  Inc(Count);
  Last := E;
  if not BindTheme then
    Exit;
  Check((E.Id = 'darkPolicy') and (E.SourceId = 'useDark') and (E.Callback = 'ChoosePolicy') and (E.Tag = 'dark') and (E.Source = rsoUtilities) and E.HasPressed, 'utility event identity');
  Mode := rtmDark;
  SetRuneTheme(Host, Mode);
  State := GetRuneTheme(Host);
  Check((State.Requested = Mode) and (State.Effective = retDark) and (State.Source = rtsExplicit), 'explicit theme identity');
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, 3);
  for M := Low(TRuneThemeMode) to High(TRuneThemeMode) do
  begin
    D.Controls[Ord(M)].Id := Names[M];
    D.Controls[Ord(M)].Delta.Fields := [rrPressed];
    D.Controls[Ord(M)].Delta.Pressed := M = State.Requested; { not Effective }
  end;
  Ribbon.ApplyModelAt(D, E.Version);
end;

procedure NativeEvent(Ctx: Pointer; Node, Kind, Payload: PAnsiChar); cdecl;
begin
  if Ctx <> nil then
    Inc(PInteger(Ctx)^); { no exception across the ABI }
end;

procedure RejectedRoute(R: TRuneRibbon; O: TConsumer; const Payload: string);
var
  Failed: Boolean;
  Before: Integer;
begin
  Before := O.Count;
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', Payload)
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Count = Before), 'invalid utility event reached the owner');
end;

procedure Routes(R: TRuneRibbon; O: TConsumer);
const
  H = '{"id":"cmd","generation":1,"revision":0,"source":"utilities",';
begin
  Check(R.HandleEvent('r', 'ribbon_action', H + '"kind":"toggleButton","source_id":"mark","phase":"commit","pressed":false,"callback":"Original"}'), 'utility not routed');
  Check((O.Last.Source = rsoUtilities) and (O.Last.SourceName = 'utilities') and (O.Last.Id = 'cmd') and (O.Last.SourceId = 'mark') and (O.Last.Phase = repCommit) and O.Last.HasPressed and
    not O.Last.Pressed and (O.Last.Callback = 'Original'), 'toggle route');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"hyperlink","source_id":"h","phase":"commit","href":"app:help"}');
  Check((O.Last.Href = 'app:help') and (O.Last.SourceId = 'h'), 'inert link');
  RejectedRoute(R, O, H + '"kind":"button","source_id":"alias"}');
  RejectedRoute(R, O, H + '"kind":"button","phase":"commit"}');
  RejectedRoute(R, O, H + '"kind":"button","source_id":"cmd","phase":"commit"}');
  RejectedRoute(R, O, H + '"kind":"toggleButton","source_id":"alias","phase":"commit"}');
  RejectedRoute(R, O, H + '"kind":"gallery","source_id":"alias","phase":"commit","action":"apply_current"}');
  RejectedRoute(R, O, H + '"kind":"button","source_id":"alias","phase":"cancel"}');
  RejectedRoute(R, O, H + '"kind":"hyperlink","source_id":"alias","phase":"commit"}');
  R.HandleEvent('r', 'ribbon_action', '{"id":"cmd","kind":"button","generation":1,"revision":0,"source":"qat","source_id":"pin","phase":"commit"}');
  Check((O.Last.Source = rsoQuickAccess) and (Ord(rsoOther) = 4), 'existing source enum or QAT regression');
end;

function Same(const A, B: TRuneRibbonVersion): Boolean;
begin
  Result := (A.Generation = B.Generation) and (A.Revision = B.Revision)
end;

procedure BadXml(R: TRuneRibbon; const Items: string);
var
  V: TRuneRibbonVersion;
  Failed: Boolean;
begin
  V := R.ReadState.Version;
  Failed := False;
  try
    R.LoadXml('<customUI><ribbon><commands><button id="a"/></commands><utilities id="u" label="Tools">' + Items +
      '</utilities><tabs><tab id="t"><group id="g"><label id="l" label="Label"/></group></tab></tabs></ribbon></customUI>')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed and Same(V, R.ReadState.Version) and (R.ReadState.Utilities.Id = 'policyMenu'), 'invalid import replaced good model');
end;

procedure BadPatch(R: TRuneRibbon; const Patch: string);
var
  V: TRuneRibbonVersion;
  Failed: Boolean;
begin
  V := R.ReadState.Version;
  Failed := False;
  try
    R.ApplyJson(Patch)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed and Same(V, R.ReadState.Version) and R.ReadControl('systemPolicy').Enabled, 'bad patch applied the valid half or advanced the revision');
end;

function DarkEvent(const V: TRuneRibbonVersion; Pressed: Boolean): string;
var
  Value: string;
begin
  if Pressed then
    Value := 'true'
  else
    Value := 'false';
  Result := '{"id":"darkPolicy","kind":"toggleButton","callback":"ChoosePolicy","tag":"dark","source":"utilities",' + '"source_id":"useDark","phase":"commit","pressed":' + Value + ',"generation":' +
    string(UIntToStr(V.Generation)) + ',"revision":' + string(UIntToStr(V.Revision)) + '}';
end;

procedure Actual(R: TRuneRibbon; O: TConsumer; const Filename: string; var Calls: Integer);
var
  F: TFileStream;
  S, A: TRuneRibbonSnapshot;
  T: TRuneThemeState;
  C: TRuneRibbonControl;
  D: TRuneRibbonModelDelta;
  V: TRuneRibbonVersion;
  Before, OwnerEvents: Integer;
  Failed: Boolean;
  P: string;
begin
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(Filename){$ELSE}Filename{$ENDIF}, fmOpenRead);
  try
    R.LoadXml(F)
  finally
    F.Free
  end;
  S := R.ReadState;
  Before := Calls;
  Check(S.Utilities.Present and S.Utilities.Visible and (S.Utilities.Id = 'policyMenu') and (S.Utilities.LabelText = 'Appearance') and (S.Utilities.Keytip = 'U') and (Length(S.Utilities.Items) = 6),
    'utility metadata');
  Check((S.Utilities.PlacementIndex('useLight') = 1) and (S.Utilities.PlacementIndex('UseLight') = -1) and (S.Qat.PlacementIndex('pinSystem') = 0) and
    (S.Qat.Items[0].CommandId = S.Utilities.Items[0].CommandId), 'fixed aliases, independent QAT');
  Check(S.TryUtilityTarget('useSystem', C) and C.Enabled and C.Pressed and (C.Id = 'systemPolicy'), 'canonical state');
  Check(S.TryUtilityTarget('off', C) and not C.Enabled and S.TryUtilityTarget('away', C) and not C.Visible, 'disabled/hidden commands');
  Check(not S.TryUtilityTarget('unknown', C) and (C.Id = '') and (C.SelectedIndex = -1), 'missing placement did not clear value');
  BadXml(R, '<item id="occ" ref="missing"/>');
  BadXml(R, '<item id="occ" ref="l"/>');
  BadXml(R, '<item id="x" ref="a"/><item id="y" ref="a"/>');
  BadXml(R, '<item id="a" ref="a"/>');
  BadXml(R, '<item id="x" ref="a" pinned="true"/>');
  BadXml(R, '');
  BadPatch(R, '{"controls":[{"id":"systemPolicy","enabled":false}],"utilities":{"items":[]}}');
  BadPatch(R, '{"controls":[{"id":"systemPolicy","enabled":false}],"utilities":{"visible":null}}');
  BadPatch(R, '{"controls":[{"id":"systemPolicy","enabled":false}],"utilities":{"keytip":"!"}}');
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfUtilitiesLabel, rmfUtilitiesKeytip, rmfUtilitiesVisible, rmfControls];
  D.UtilitiesLabel := 'Tools';
  D.UtilitiesKeytip := '';
  D.UtilitiesVisible := False;
  SetLength(D.Controls, 1);
  D.Controls[0].Id := 'lightPolicy';
  D.Controls[0].Delta.Fields := [rrEnabled, rrVisible];
  D.Controls[0].Delta.Enabled := False;
  D.Controls[0].Delta.Visible := True;
  R.ApplyModelAt(D, S.Version);
  A := R.ReadState;
  Check((A.Revision = S.Revision + 1) and not A.Utilities.Visible and (A.Utilities.Keytip = '') and (A.Utilities.LabelText = 'Tools') and A.TryUtilityTarget('useLight', C) and not C.Enabled and
    C.Visible and A.Qat.Visible and A.Qat.Items[0].Pinned, 'mixed owner batch did not remain atomic');
  Failed := False;
  try
    R.ApplyModelAt(D, S.Version)
  except
    on ERuneRibbonStaleError do
      Failed := True
  end;
  Check(Failed and Same(A.Version, R.ReadState.Version), 'stale owner patch changed state');
  R.SetUtilitiesVisible(True);
  S := R.ReadState;
  Check(S.Utilities.Visible and (Length(S.Utilities.Items) = 6), 'show discarded placements');
  SetRuneTheme(O.Host, rtmLight);
  T := GetRuneTheme(O.Host);
  Check((T.Requested = rtmLight) and (T.Effective = retLight) and (T.Source = rtsExplicit), 'explicit light');
  SetRuneTheme(O.Host, rtmSystem);
  T := GetRuneTheme(O.Host);
  Check((T.Requested = rtmSystem) and (T.Source in [rtsSystem, rtsFallback]) and ((T.Source <> rtsFallback) or (T.Effective = retDark)), 'system policy vs. realized palette');
  { Explicit dispatch tests our callback ABI decoder plus a reentrant real native
    patch. A separate UI test, not this constructed packet, proves native input. }
  V := S.Version;
  O.BindTheme := True;
  OwnerEvents := O.Count;
  P := DarkEvent(V, True);
  R.HandleEvent('r', 'ribbon_action', P);
  O.BindTheme := False;
  A := R.ReadState;
  Check((O.Count = OwnerEvents + 1) and A.Control('darkPolicy').Pressed and not A.Control('systemPolicy').Pressed and not A.Control('lightPolicy').Pressed and (A.Revision = V.Revision + 1),
    'reentrant guarded owner election');
  { A radio-like policy does not use a toggle's proposed false as a new mode.
    Recreate its post-click checked state before testing the reentrant decoder. }
  R.SetPressed('darkPolicy', False);
  V := R.ReadState.Version;
  O.BindTheme := True;
  R.HandleEvent('r', 'ribbon_action', DarkEvent(V, False));
  O.BindTheme := False;
  Check((O.Count = OwnerEvents + 2) and R.ReadControl('darkPolicy').Pressed and (GetRuneTheme(O.Host).Requested = rtmDark), 'repeat active choice lost current policy');
  Check((Calls = Before), 'native callback echo from owner patch or theme');
  R.LoadXml(Legacy);
  A := R.ReadState;
  Check(not A.Utilities.Present and (Length(A.Utilities.Items) = 0), 'absent group on reload');
end;

procedure Main;
var
  H: PRuneHost;
  R: TRuneRibbon;
  O: TConsumer;
  Calls: Integer;
  Arg: string;
  C: TRuneRibbonControl;
begin
  Check(ParamCount <= 1, 'usage: RuneRibbonUtilitiesTests [fixture.xml|--legacy]');
  Calls := 0;
  if ParamCount = 0 then
    Arg := 'tests/acceptance/RibbonUtilitiesConsumer.xml'
  else
    Arg := string(ParamStr(1));
  H := rune_host_create(@NativeEvent, @Calls);
  Check(H <> nil, 'null host');
  try
    TRuneRibbon.PrepareStandalone(H, 'r');
    R := TRuneRibbon.Create(H, 'r');
    try
      O := TConsumer.Create;
      try
        O.Host := H;
        O.Ribbon := R;
        R.OnAction := O.Action;
        Routes(R, O);
        if Arg = '--legacy' then
        begin
          R.LoadXml(Legacy);
          Check(not R.ReadState.Utilities.Present and not R.ReadState.TryUtilityTarget('any', C) and (C.SelectedIndex = -1), 'older missing export data');
        end
        else
          Actual(R, O, Arg, Calls);
      finally
        R.OnAction := nil;
        O.Free
      end;
    finally
      R.Free
    end;
  finally
    rune_host_destroy(H)
  end;
end;

begin
  try
    Main;
    Writeln('PASS typed fixed Ribbon utilities and theme contract')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end

end.
