// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneFpcMinimalClient;
{$mode delphiunicode}{$codepage utf8}{$B-}

{ Deliberately do not add cthreads, cwstring, DynLibs or a linker flag here.
  This single-threaded external client only loads the SDK and reads a document.
  Thread-owning GUI applications have a different setup. }
uses SysUtils, RuneBridge, RuneRibbon;

procedure Require(Value: Boolean; const Detail: string);
begin
  if not Value then
    raise Exception.Create(UTF8Encode(Detail))
end;

type
  TProbe = class
    Calls: Integer;
    Tag: string;
    procedure Event(const E: TRuneRibbonEvent);
  end;

procedure TProbe.Event(const E: TRuneRibbonEvent);
begin
  Inc(Calls);
  Tag := E.Tag
end;

procedure CheckJson(R: TRuneRibbon; const Symbols: string);
const
  Prefix = '{"id":"b","kind":"button","generation":1,"revision":0,"tag":"';
var
  P: TProbe;
  Expected: string;
  procedure Good(const Wire, Want: string);
  var
    N: Integer;
  begin
    N := P.Calls;
    Require(R.HandleEvent('tools', 'ribbon_action', Prefix + Wire + '"}'), 'event not handled');
    Require(P.Calls = N + 1, 'JSON event did not reach owner');
    if P.Tag <> Want then
    begin
      for N := 1 to Length(Want) do
        if (N > Length(P.Tag)) or (Want[N] <> P.Tag[N]) then
          raise Exception.CreateFmt('JSON mismatch at UTF-16 unit %d (expected %s; length %d versus %d)', [N, IntToHex(Ord(Want[N]), 4), Length(Want), Length(P.Tag)]);
      raise Exception.Create('unexpected trailing UTF-16 units');
    end
  end;
  procedure Bad(const Wire: string);
  var
    Failed: Boolean;
    N: Integer;
  begin
    N := P.Calls;
    Failed := False;
    try
      R.HandleEvent('tools', 'ribbon_action', Prefix + Wire + '"}')
    except
      on E: Exception do
        Failed := E.ClassName = 'ERuneProtocolError'
    end;
    Require(Failed and (P.Calls = N), 'invalid JSON escaped surrogate reached owner')
  end;

begin
  P := TProbe.Create;
  try
    R.OnAction := P.Event;
    Good(Symbols, Symbols);
    Good('\u03C2\u0416\uD83D\uDE42', Symbols);
    Good('\\u03C2', '\u03C2');
    Expected := '"' + WideChar(92) + #10 + #9 + #0 + #1 + #2 + #31;
    Good('\u0022\u005C\u000a\u0009\u0000\u0001\u0002\u001F', Expected);
    Good('\"\\\n\t', '"' + WideChar(92) + #10 + #9);
    Bad('\uD83D');
    Bad('\uDE42');
    Bad('\uD83D\u03C2');
    Bad('\u00G0');
    Bad('\u123');
    R.OnAction := nil;
  finally
    P.Free
  end;
end;

procedure Main;
var
  H: PRuneHost;
  R: TRuneRibbon;
  S: TRuneRibbonSnapshot;
  Arg, Symbols, Xml, LabelText, OwnerText: string;
  Failure: Boolean;
begin
  Require(ParamCount = 1, 'usage: RuneFpcMinimalClient ABSOLUTE-BRIDGE | --missing');
  Arg := UTF8Decode(UTF8String(ParamStr(1)));
  if Arg = '--missing' then
  begin
    Failure := False;
    try
      LoadBridgeLib
    except
      on E: EBridgeLoadError do
        Failure := (E.ErrorCode <> 0) and (E.Message <> '')
    end;
    Require(Failure and (RuneBridgeLoadedPath = ''), 'missing library was loaded or did not return EBridgeLoadError');
    Writeln('PASS minimal FPC missing library error');
    Exit
  end;
  Require((Arg <> '') and (Arg[1] = '/'), 'explicit absolute bridge path required');
  Require(LoadBridgeLib(Arg) = 0, 'cannot load bridge');
  Require(RuneBridgeLoadedPath = Arg, 'unexpected loaded library path');
  Symbols := WideChar($03C2) + UnicodeString(WideChar($0416)) + WideChar($D83D) + WideChar($DE42);
  LabelText := 'Sign ' + Symbols;
  OwnerText := 'Owner ' + Symbols;
  H := rune_host_create(nil, nil);
  Require(H <> nil, 'null native host');
  try
    TRuneRibbon.PrepareStandalone(H, 'tools');
    R := TRuneRibbon.Create(H, 'tools');
    try
      Xml := '<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g"><button id="b" label="';
      R.LoadXml(Xml + LabelText + '"/></group></tab></tabs></ribbon></customUI>');
      S := R.ReadState;
      Require((S.ActiveTab = 'home') and (S.Control('b').LabelText = LabelText), 'wrong UTF-8/Unicode readback');
      R.SetLabel('b', OwnerText);
      Require(R.ReadControl('b').LabelText = OwnerText, 'quiet owner patch lost Unicode');
      CheckJson(R, Symbols);
    finally
      R.Free
    end;
  finally
    rune_host_destroy(H)
  end;
  Writeln('PASS minimal FPC real ELF load and Unicode snapshot');
end;

begin
  try
    Main
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end

end.
