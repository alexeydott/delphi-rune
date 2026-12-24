// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControlsConsumerTests;
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses {$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF}
  RuneBridge, RuneControls, RuneErrors, RuneWireUtf8;

procedure Check(OK: Boolean; const M: string);
begin
  if not OK then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(M){$ELSE}M{$ENDIF})
end;

var
  Calls: Integer;
  Host: PRuneHost;
  LastError: string;
  LastEvent: TRuneControlEvent;

function DecodeUtf8(P: PAnsiChar): string;
begin
  if P = nil then
    Exit(''); {$IFDEF FPC}Result := UTF8Decode(UTF8String(P)); {$ELSE}Result := UTF8ToString(UTF8String(P)); {$ENDIF} end;

procedure OnEvent(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  E: TRuneControlEvent;
  S: TRuneControlState;
begin
  try
    if not TRuneControl.IsEvent(DecodeUtf8(Kind)) then
      Exit;
    E := TRuneControl.DecodeEvent(DecodeUtf8(Name), DecodeUtf8(Kind), DecodeUtf8(Payload));
    Inc(Calls);
    LastEvent := E;
    if E.Kind = rckLink then
    begin
      S := TRuneControl.ReadState(Host, 'b');
      S.Widget.LabelText := 'Handled';
      TRuneControl.ApplyAt(Host, S, [rcfLabel]);
    end;
  except
    on X: Exception do
      LastError := string(X.Message)
  end;
end;

procedure WireCases;
const
  Head = '{"version":1,"id":"target","generation":8,"revision":12,"phase":"commit",';
var
  C: TRuneControlEvent;
  S: TRuneControlSpec;
  R: TRuneCivil;
  I: Integer;
  Failed: Boolean;
  procedure Invalid(const J: string);
  var
    Rejected: Boolean;
  begin
    Rejected := False;
    try
      TRuneControl.DecodeEvent('target', 'control_change', J)
    except
      on ERuneProtocolError do
        Rejected := True
    end;
    Check(Rejected, 'Expected typed event rejection: ' + J)
  end;

begin
  Check(TRuneCivil.Date(2000, 2, 29).Text = '2000-02-29', 'Gregorian leap day');
  Check(TRuneCivil.Date(1, 1, 1).Text = '0001-01-01', 'year one');
  Check(TRuneCivil.DateTime(9999, 12, 31, 23, 59, 59).Text = '9999-12-31T23:59:59', 'upper wall clock');
  Check(TRuneCivil.Parse(rckCivilTime, '00:00:00').Kind = rckCivilTime, 'midnight is not null');
  for I := 0 to 4 do
  begin
    Failed := False;
    try
      case I of
        0:
          R := TRuneCivil.Date(1900, 2, 29);
        1:
          R := TRuneCivil.Time(24, 0, 0);
        2:
          R := TRuneCivil.Parse(rckCivilTime, '23:59:60');
        3:
          R := TRuneCivil.Parse(rckCivilDateTime, '2000-01-01T04:30:01Z');
        4:
          R := TRuneCivil.Parse(rckCivilDate, '2024/01/01')
      end;
    except
      on ERuneBridgeInputError do
        Failed := True
    end;
    Check(Failed, 'Invalid civil case ' + string(IntToStr(I)) + ' ' + R.Text);
  end;
  C := TRuneControl.DecodeEvent('target', 'control_change', Head + '"type":"date_range","action":"commit","start":"2024-02-29","end":"2024-03-01"}');
  Check((C.StartDate.Text = '2024-02-29') and (C.EndDate.Text = '2024-03-01') and (C.Version.Revision = 12), 'canonical event');
  C := TRuneControl.DecodeEvent('target', 'control_change', Head + '"type":"segmented","action":"select","key":"A\u03C2\uD83D\uDE42"}');
  Check(C.Key = 'A' + WideChar($03C2) + WideChar($D83D) + WideChar($DE42), 'locale-free escaped Unicode');
  Invalid(Head + '"type":"date_range","action":"commit","start":"2024-02-29","end":null}');
  Invalid(Head + '"type":"date_range","action":"commit","start":"2024-03-01","end":"2024-02-29"}');
  Invalid(Head + '"type":"time","action":"commit"}');
  Invalid(Head + '"type":"badge","action":"select","key":"bad"}');
  Invalid(Head + '"type":"accordion","action":"toggle","key":"s"}');
  Invalid(Head + '"type":"segmented","action":"select","key":"ok","start":null}');
  Invalid(Head + '"type":"date_time","action":"commit","value":null,"end":"2020-05-01"}');
  C := TRuneControl.DecodeEvent('target', 'control_change', Head + '"type":"time","action":"commit","value":null,"future_metadata":false}');
  Check(C.Value.Kind = rckEmptyCivil, 'allow unrelated future metadata, preserve explicit null');
  Invalid(Head + '"type":"sheet","action":"open","open":false,"reason":"trigger"}');
  Invalid(Head + '"type":"drawer","action":"close","open":false,"reason":"invented"}');
  Invalid(Head + '"type":"segmented","action":"select","key":"\uD83D"}');
  S := TRuneControlSpec.Segmented('Mode', [TRuneControlChoice.Make('A', 'Same'), TRuneControlChoice.Make('B', 'Same')], 'B');
  Check(Pos('"selected":"B"', S.ToWidgetJson) > 0, 'stable selection');
  S := TRuneControlSpec.DateRange('Range', TRuneCivil.Date(2024, 2, 29), TRuneCivil.Empty);
  Failed := False;
  try
    S.ToWidgetJson
  except
    on ERuneBridgeInputError do
      Failed := True
  end;
  Check(Failed, 'cannot encode half range');
  S := TRuneControlSpec.Badge(WideChar($3000));
  Failed := False;
  try
    S.ToWidgetJson
  except
    on ERuneBridgeInputError do
      Failed := True
  end;
  Check(Failed, 'non-ASCII whitespace-only caption');
  S := TRuneControlSpec.Badge(string(StringOfChar('x', 4095)) + WideChar($03C2));
  Failed := False;
  try
    S.ToWidgetJson
  except
    on ERuneBridgeInputError do
      Failed := True
  end;
  Check(Failed, 'wire byte count, not character count');
  S := TRuneControlSpec.Link('label', WideChar($D83D));
  Failed := False;
  try
    S.ToWidgetJson
  except
    on ERuneBridgeInputError do
      Failed := True
  end;
  Check(Failed, 'typed malformed input unicode');
  Check(not TRuneControl.IsEvent('ribbon_change'), 'do not claim Ribbon callbacks');
  Writeln('PASS wire: 16 typed kinds, Gregorian/seconds, exact IDs, hostile/incomplete payloads, optional values and locale-free escaped Unicode.');
end;

function Scene: string;
var
  Nodes: string;
  procedure Put(const N: string);
  begin
    if Nodes <> '' then
      Nodes := Nodes + ',';
    Nodes := Nodes + N
  end;
  procedure W(const Id: string; const S: TRuneControlSpec);
  begin
    Put(S.ToNodeJson(Id, 0, 0, 220, 48))
  end;
  procedure Container(const Id: string; const S: TRuneControlSpec; const Children: string);
  begin
    Put('{"name":"' + Id + '","kind":"widget","w":220,"h":60,"widget":' + S.ToWidgetJson + ',"children":[' + Children + ']}')
  end;

var
  R: TRuneControlSpec;
begin
  Nodes := '';
  W('url', TRuneControlSpec.Link('Notes', 'app:local-only'));
  W('b', TRuneControlSpec.Badge('Ready', rbtSuccess));
  W('line', TRuneControlSpec.Divider);
  Container('card', TRuneControlSpec.Card('A card', 'Owned body', '#123456'), '{"kind":"label","name":"caption","text":"Hello"}');
  Container('acc', TRuneControlSpec.Accordion('Sections', False, [TRuneControlSection.Make('s', 'Section', 'sectionBody')]), '{"kind":"layout","name":"sectionBody"}');
  W('seg', TRuneControlSpec.Segmented('Mode', [TRuneControlChoice.Make('x', 'Same'), TRuneControlChoice.Make('y', 'Same'), TRuneControlChoice.Make('z', 'Off', False)], 'x'));
  W('spin', TRuneControlSpec.Spinner('Busy'));
  W('load', TRuneControlSpec.Loader('Loading'));
  W('skel', TRuneControlSpec.Skeleton(3));
  W('circle', TRuneControlSpec.ProgressCircle('Progress', 0.25));
  R := TRuneControlSpec.DateRange('Period', TRuneCivil.Date(2024, 2, 29), TRuneCivil.Date(2024, 3, 1));
  R.Minimum := TRuneCivil.Date(2024, 1, 1);
  W('range', R);
  W('time', TRuneControlSpec.Time('Time', TRuneCivil.Empty));
  W('stamp', TRuneControlSpec.DateTime('Stamp', TRuneCivil.DateTime(2024, 2, 29, 23, 59, 59)));
  W('hover', TRuneControlSpec.HoverCard('Help', 'Information', 'Inert help'));
  W('drawer', TRuneControlSpec.Drawer('Left', 'Notes', 'Draft', rdeRight));
  W('sheet', TRuneControlSpec.Sheet('Bottom', 'Comments', 'Details'));
  Result := '{"kind":"form","name":"root","w":960,"h":640,"children":[' + Nodes + ']}';
end;

procedure Native;
const
  Ids: array [TRuneControlKind] of string = ('url', 'b', 'line', 'card', 'acc', 'seg', 'spin', 'load', 'skel', 'circle', 'range', 'time', 'stamp', 'hover', 'drawer', 'sheet');
var
  U: UTF8String;
  S, Previous, T: TRuneControlState;
  K: TRuneControlKind;
  Code: Integer;
  Failed: Boolean;
begin
  Calls := 0;
  Host := rune_host_create(OnEvent, nil);
  Check(Host <> nil, 'real host');
  try
    U := WireEncode(Scene);
    CheckRune('snapshot', rune_bridge_load_tree(Host, PAnsiChar(U)));
    for K := Low(K) to High(K) do
    begin
      S := TRuneControl.ReadState(Host, Ids[K]);
      Check((S.Widget.Kind = K) and (S.Id = Ids[K]) and (S.Version.Revision = 1), 'actual typed read ' + Ids[K])
    end;
    S := TRuneControl.ReadState(Host, 'seg');
    Previous := S;
    Check((Length(S.Widget.Options) = 3) and not S.Widget.Options[2].Enabled, 'choice flags');
    S.Widget.SelectedKey := 'y';
    TRuneControl.ApplyAt(Host, S, [rcfSelected]);
    T := TRuneControl.ReadState(Host, 'seg');
    Check((T.Widget.SelectedKey = 'y') and (T.Version.Revision > S.Version.Revision), 'selection committed');
    TRuneControl.ApplyAt(Host, T, [rcfSelected]);
    Check(TRuneControl.ReadState(Host, 'seg').Version.Revision = T.Version.Revision, 'no-op advanced revision');
    Failed := False;
    try
      TRuneControl.ApplyAt(Host, Previous, [rcfSelected])
    except
      on E: ERuneControlStaleError do
        Failed := E.Status = RUNE_STALE
    end;
    Check(Failed, 'typed stale');
    T.Widget.SelectedKey := 'z';
    T.Widget.LabelText := 'Must not publish';
    Failed := False;
    try
      TRuneControl.ApplyAt(Host, T, [rcfSelected, rcfLabel])
    except
      on ERuneBridgeInputError do
        Failed := True
    end;
    S := TRuneControl.ReadState(Host, 'seg');
    Check(Failed and (S.Widget.LabelText = 'Mode') and (S.Widget.SelectedKey = 'y') and (S.Version.Revision = T.Version.Revision), 'invalid selection atomic rollback');
    S := TRuneControl.ReadState(Host, 'range');
    S.Widget.EndDate := TRuneCivil.Date(2023, 1, 1);
    Failed := False;
    try
      TRuneControl.ApplyAt(Host, S, [rcfEnd])
    except
      on ERuneBridgeInputError do
        Failed := True
    end;
    T := TRuneControl.ReadState(Host, 'range');
    Check(Failed and (T.Version.Revision = S.Version.Revision) and (T.Widget.EndDate.Text = '2024-03-01'), 'native range reject/rollback');
    T.Widget.StartDate := TRuneCivil.Empty;
    T.Widget.EndDate := TRuneCivil.Empty;
    TRuneControl.ApplyAt(Host, T, [rcfStart, rcfEnd]);
    S := TRuneControl.ReadState(Host, 'range');
    Check(S.Widget.StartDate.Kind = rckEmptyCivil, 'cleared range is null');
    S := TRuneControl.ReadState(Host, 'sheet');
    S.Widget.IsOpen := True;
    TRuneControl.ApplyAt(Host, S, [rcfOpen]);
    Check(TRuneControl.ReadState(Host, 'sheet').Widget.IsOpen, 'owner opens native sheet');
    S := TRuneControl.ReadState(Host, 'sheet');
    S.Widget.IsOpen := False;
    TRuneControl.ApplyAt(Host, S, [rcfOpen]);
    S := TRuneControl.ReadState(Host, 'b');
    S.Widget.LabelText := 'A' + WideChar($03C2) + WideChar($D83D) + WideChar($DE42);
    TRuneControl.ApplyAt(Host, S, [rcfLabel]);
    Check(TRuneControl.ReadState(Host, 'b').Widget.LabelText = S.Widget.LabelText, 'actual non-Latin/emoji host roundtrip');
    Check(Calls = 0, 'owner patches must not echo');
    Check(LastError = '', 'native callback error');
    S := TRuneControl.ReadState(Host, 'url');
    U := WireEncode('{"version":1,"id":"url","generation":' + string(UIntToStr(S.Version.Generation)) + ',"revision":' + string(UIntToStr(S.Version.Revision)) +
      ',"phase":"commit","type":"link","action":"activate","href":"app:local-only"}');
    // Explicit, documented test injection exercises the C callback boundary, not a physical click.
    Code := rune_bridge_emit_test_event(Host, 'url', 'control_action', PAnsiChar(U));
    CheckRune('invoke copied callback', Code);
    Check((Calls = 1) and (LastError = '') and (LastEvent.Href = 'app:local-only') and (TRuneControl.ReadState(Host, 'b').Widget.LabelText = 'Handled'), 'one reentrant callback, zero owner echo');
    S := TRuneControl.ReadState(Host, 'time');
    U := WireEncode(Scene);
    CheckRune('replace ordinary tree', rune_bridge_load_tree(Host, PAnsiChar(U)));
    S.Widget.Value := TRuneCivil.Time(0, 0, 0);
    Failed := False;
    try
      TRuneControl.ApplyAt(Host, S, [rcfValue])
    except
      on ERuneControlStaleError do
        Failed := True
    end;
    Check(Failed and (TRuneControl.ReadState(Host, 'time').Widget.Value.Kind = rckEmptyCivil), 'stale generation must not mutate replacement');
    Writeln('PASS native typed: 16 kinds, source readback, duplicate labels, disabled option, CAS/no-op/reimport/atomic rollback, date bounds, nullable time/range, sheet and silent reentrant owner updates.');
  finally
    rune_host_destroy(Host);
    Host := nil
  end;
end;

begin
  try
    WireCases;
    if ParamCount = 0 then
      raise Exception.Create('Usage: RuneControlsConsumerTests --wire | --native LIB');
    if ParamStr(1) <> '--wire' then
    begin
      if ParamCount <> 2 then
        raise Exception.Create('Need exact library path');
      LoadBridgeLib(ParamStr(2));
      if ParamStr(1) = '--native' then
        Native
      else
        raise Exception.Create('Unknown switch');
    end;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end;

end.
