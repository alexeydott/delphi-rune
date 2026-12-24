// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControlsInteractionProbe;
{$mode delphiunicode}{$codepage utf8}

{ Linux/X11 test fixture; real native window, no event injection. }
uses cthreads, SysUtils, RuneBridge, RuneControls, RuneFpcFloatEnv, RuneWireUtf8;

var
  H: PRuneHost;
  OutputLog: Text;
  Failed: Boolean;
  Tick: Integer;

procedure Require(OK: Boolean; const MessageText: string);
begin
  if not OK then
    raise Exception.Create(UTF8Encode(MessageText))
end;

procedure Log(const S: string);
begin
  Writeln(OutputLog, UTF8Encode(S));
  Flush(OutputLog)
end;

function U(P: PAnsiChar): string;
begin
  if P = nil then
    Exit('');
  Result := UTF8Decode(UTF8String(P))
end;

procedure Event(Context: Pointer; Name, EventKind, Payload: PAnsiChar); cdecl;
var
  Id, K: string;
  E: TRuneControlEvent;
  R, T: TRuneControlState;
  N: Integer;
begin
  try
    Id := U(Name);
    K := U(EventKind);
    if not TRuneControl.IsEvent(K) then
    begin
      if (K = 'press') and ((Id = 'DrawerSave') or (Id = 'SheetSave')) then
        Log('child ' + Id);
      Exit;
    end;
    E := TRuneControl.DecodeEvent(Id, K, U(Payload));
    R := TRuneControl.ReadState(H, Id);
    Require((R.Id = E.TargetId) and (R.Version.Generation = E.Version.Generation) and (R.Version.Revision = E.Version.Revision), 'snapshot must match the genuine callback');
    case E.Kind of
      rckLink:
        begin
          Require(E.Href = 'app:offline', 'wrong URI token');
          Inc(Tick);
          T := TRuneControl.ReadState(H, 'badge');
          T.Widget.LabelText := 'Handled link ' + string(IntToStr(Tick));
          TRuneControl.ApplyAt(H, T, [rcfLabel]);
          T := TRuneControl.ReadState(H, 'badge');
          Require(T.Widget.LabelText = 'Handled link ' + string(IntToStr(Tick)), 'quiet reentrant owner update failed');
          Log('action ' + Id + ' ' + RuneControlActionName(E.Action) + ' ' + E.Href + ' ' + string(UIntToStr(E.Version.Revision)));
        end;
      rckSegmented:
        begin
          Require(E.Key = R.Widget.SelectedKey, 'segment was not committed before callback');
          Log('select ' + Id + ' ' + E.Key + ' ' + string(UIntToStr(E.Version.Revision)));
        end;
      rckAccordion:
        begin
          N := 0;
          while (N < Length(R.Widget.Sections)) and (R.Widget.Sections[N].Key <> E.Key) do
            Inc(N);
          Require((N < Length(R.Widget.Sections)) and (R.Widget.Sections[N].Expanded = E.Expanded), 'section snapshot/commit differs');
          Log('toggle ' + Id + ' ' + E.Key + ' ' + string(IntToStr(Ord(E.Expanded))));
        end;
      rckHoverCard, rckDrawer, rckSheet:
        begin
          Require(E.IsOpen = R.Widget.IsOpen, 'panel snapshot/commit differs');
          Log('panel ' + Id + ' ' + RuneControlActionName(E.Action) + ' ' + RuneControlReasonName(E.Reason) + ' ' + string(UIntToStr(E.Version.Revision)));
        end;
    end;
  except
    on X: Exception do
    begin
      Failed := True;
      Log('ERROR: ' + string(X.Message));
    end
  end;
end;

function Scene: string;
var
  Nodes: string;
  procedure Add(const S: string);
  begin
    if Nodes <> '' then
      Nodes := Nodes + ',';
    Nodes := Nodes + S
  end;
  procedure Mount(const Id: string; const Spec: TRuneControlSpec; X, Y, W, Height: Integer; const Child: string = '');
  var
    N: string;
  begin
    N := Spec.ToNodeJson(Id, X, Y, W, Height);
    if Child <> '' then
    begin
      Delete(N, Length(N), 1);
      N := N + ',"children":[' + Child + ']}'
    end;
    Add(N)
  end;

begin
  Nodes := '';
  Mount('link', TRuneControlSpec.Link('Notes', 'app:offline'), 20, 16, 165, 44);
  Mount('badge', TRuneControlSpec.Badge('Ready', rbtSuccess), 205, 16, 145, 44);
  Mount('mode', TRuneControlSpec.Segmented('Mode', [TRuneControlChoice.Make('one', 'One'), TRuneControlChoice.Make('two', 'Two'), TRuneControlChoice.Make('three', 'Three', False)], 'one'), 20,
    72, 360, 40);
  Mount('hover', TRuneControlSpec.HoverCard('Help', 'Keyboard help', 'A local informational panel'), 20, 145, 160, 40);
  Mount('drawer', TRuneControlSpec.Drawer('Inspector', 'Inspector', 'Real left drawer', rdeLeft), 235, 145, 170, 40,
    '{"name":"DrawerSave","kind":"button","text":"Apply local changes","x":16,"y":12,"w":175,"h":40}');
  Mount('sheet', TRuneControlSpec.Sheet('Notes', 'Document notes', 'A real bottom sheet'), 450, 145, 160, 40,
    '{"name":"SheetSave","kind":"button","text":"Save local notes","x":16,"y":12,"w":175,"h":40}');
  Mount('acc', TRuneControlSpec.Accordion('Sections', False, [TRuneControlSection.Make('s', 'Section', 'sectionBody')]), 20, 265, 280, 125,
    '{"name":"sectionBody","kind":"label","text":"Real child"}');
  Result := '{"name":"root","kind":"form","w":660,"h":500,"children":[' + Nodes + ']}';
end;

procedure RealWindow;
var
  Guard: TRuneFpcFloatEnvironment;
  J: UTF8String;
begin
  Guard := EnterRuneFpcFloatEnvironment;
  try
    H := rune_host_create(@Event, nil);
    Require(H <> nil, 'missing native host');
    try
      J := WireEncode(Scene);
      CheckRune('load test window', rune_bridge_load_tree(H, PAnsiChar(J)));
      Log('ready');
      CheckRuneWindow(rune_bridge_run_window(H, 'Standalone Fields - SDK Probe', 660, 500));
      Require(not Failed, 'callback error');
    finally
      rune_host_destroy(H);
      H := nil
    end;
  finally
    LeaveRuneFpcFloatEnvironment(Guard)
  end;
end;

begin
  try
    Require((ParamCount = 2) and (ParamStr(1) = '--trace'), 'test fixture expects --trace FILE');
    AssignFile(OutputLog, ParamStr(2));
    Rewrite(OutputLog);
    try
      RealWindow;
      Log('closed')
    finally
      CloseFile(OutputLog)
    end;
  except
    on X: Exception do
    begin
      Writeln(X.ClassName, ': ', X.Message);
      Halt(1)
    end
  end;

end.
