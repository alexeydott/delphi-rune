// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRichInteractionProbe;
{$mode delphiunicode}{$codepage utf8}

{ Real Linux FPC window and callback; no event injection, decoder, network or file-opening actions. }
uses cthreads, SysUtils, RuneBridge, RuneControls, RuneRichControls, RuneFpcFloatEnv, RuneWireUtf8;

var
  H: PRuneHost;
  Trace: Text;
  Failed: Boolean;

procedure Must(V: Boolean; const S: string);
begin
  if not V then
    raise Exception.Create(UTF8Encode(S))
end;

procedure Log(const S: string);
begin
  Writeln(Trace, UTF8Encode(S));
  Flush(Trace)
end;

function U(P: PAnsiChar): string;
begin
  if P = nil then
    Exit('');
  Result := UTF8Decode(UTF8String(P))
end;

function OneLine(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    case S[I] of
      #13:
        Result := Result + '<CR>';
      #10:
        Result := Result + '<LF>';
    else
      Result := Result + S[I]
    end
end;

procedure Event(Context: Pointer; Name, EventKind, Payload: PAnsiChar); cdecl;
var
  Id, K: string;
  E: TRuneRichEvent;
  S, T: TRuneRichState;
begin
  try
    Id := U(Name);
    K := U(EventKind);
    if not TRuneRichControl.TryDecodeEvent(Id, K, U(Payload), E) then
    begin
      if (Id = 'Check') and (K = 'press') then
      begin
        S := TRuneRichControl.ReadState(H, 'Code');
        Log('check ' + OneLine(S.Widget.Text))
      end;
      Exit
    end;
    S := TRuneRichControl.ReadState(H, Id);
    Must((S.Version.Generation = E.Version.Generation) and (S.Version.Revision = E.Version.Revision), 'snapshot token not current during user event');
    case E.Kind of
      rrkCodeEditor:
        begin
          Must((E.Text = S.Widget.Text) and (E.Selection.Anchor = S.Widget.Selection.Anchor) and (E.Selection.Focus = S.Widget.Selection.Focus), 'partial commit');
          Log('code ' + OneLine(E.Text) + ' ' + string(UIntToStr(S.Version.Revision)))
        end;
      rrkMarkdown:
        begin
          Must(E.Href = 'app:sample/x', 'routed a foreign href');
          T := TRuneRichControl.ReadState(H, 'Chart');
          T.Widget.LabelText := 'Owner handled link';
          TRuneRichControl.ApplyAt(H, T, [rrfLabel]);
          T := TRuneRichControl.ReadState(H, 'Chart');
          Must(T.Widget.LabelText = 'Owner handled link', 'no quiet reentrant readback');
          Log('link ' + E.Href + ' ' + string(UIntToStr(S.Version.Revision)))
        end;
      rrkChart:
        begin
          Must(E.Key = S.Widget.SelectedKey, 'chart did not commit stable category');
          Log('chart ' + E.Key + ' ' + string(UIntToStr(S.Version.Revision)))
        end;
    end
  except
    on X: Exception do
    begin
      Failed := True;
      Log('ERROR:' + string(X.Message))
    end
  end
end;

function Scene: string;
var
  Ed, Doc, Ch: TRuneRichSpec;
begin
  Ed := TRuneRichSpec.CodeEditor('Source', 'base', 'plain');
  Doc := TRuneRichSpec.Markdown('Document', '[Station details](app:sample/x)');
  Ch := TRuneRichSpec.Chart('Data', rchartBar, [TRuneChartCategory.Make('first', 'same'), TRuneChartCategory.Make('last', 'same')], [TRuneChartSeries.Make('series', 'Test', [2, 4])]);
  Result := '{"kind":"form","name":"Root","w":700,"h":500,"children":[' + Ed.ToNodeJson('Code', 12, 12, 410, 142) +
    ',{"name":"Check","kind":"button","text":"Read editor","x":14,"y":170,"w":150,"h":42},' + Doc.ToNodeJson('Doc', 14, 230, 340, 100) + ',' + Ch.ToNodeJson('Chart', 372, 180, 310, 246) + ']}'
end;

procedure RealWindow;
var
  G: TRuneFpcFloatEnvironment;
  J: UTF8String;
begin
  G := EnterRuneFpcFloatEnvironment;
  try
    H := rune_host_create(@Event, nil);
    Must(H <> nil, 'missing native host');
    try
      J := WireEncode(Scene);
      CheckRune('mount actual rich widgets', rune_bridge_load_tree(H, PAnsiChar(J)));
      Log('ready');
      CheckRuneWindow(rune_bridge_run_window(H, 'Rich controls - SDK probe', 700, 500));
      Must(not Failed, 'callback error');
    finally
      rune_host_destroy(H);
      H := nil
    end
  finally
    LeaveRuneFpcFloatEnvironment(G)
  end
end;

begin
  try
    Must((ParamCount = 2) and (ParamStr(1) = '--trace'), 'test fixture expects --trace FILE');
    AssignFile(Trace, ParamStr(2));
    Rewrite(Trace);
    try
      RealWindow;
      Log('closed')
    finally
      CloseFile(Trace)
    end;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end;

end.