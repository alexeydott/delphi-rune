// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneSdkIdentityInputs;
{$APPTYPE CONSOLE}
{$IFOPT B-}{$MESSAGE FATAL 'Build this regression with DCC_FullBooleanEvaluations=true (B+)'}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, FMX.Forms, FMX.Layouts, RuneBridge, RuneEventDispatch, RuneInputs, RuneIdentity;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","children":[' + '{"kind":"button","name":"A\u03a3"},{"kind":"button","name":"A\u03c3"},' +
    '{"kind":"button","name":"\u00c9"},{"kind":"button","name":"MiXeD"}]}';

procedure Check(B: Boolean; const Msg: string);
begin
  if not B then
    raise Exception.Create(Msg)
end;

procedure Probe;
var
  D: TRuneDispatcher;
  H: PRuneHost;
  Upper, Lower, Accent, Ascii: Integer;
  L: TLayout;
  procedure Press(const Node: string);
  var
    U: UTF8String;
  begin
    U := UTF8Encode(Node);
    CheckRune('real press', rune_bridge_press(H, PAnsiChar(U)));
    D.CheckCallbackError
  end;

begin
  L := TLayout.Create(nil);
  try
    Check(not RuneIsInputLeaf(nil), 'nil is not an input');
    Check(not RuneIsInputLeaf(L), 'untagged layout is not a special input');
    ConfigureRuneRange(L);
    Check(RuneIsInputLeaf(L), 'configured range was lost');
    ConfigureRuneRadio(L);
    Check(RuneIsInputLeaf(L), 'configured radio was lost');
  finally
    L.Free
  end;
  D := TRuneDispatcher.Create(nil);
  try
    H := rune_host_create(@RuneEventTrampoline, D);
    Check(H <> nil, 'null host');
    try
      CheckRune('install non-ASCII tree', rune_bridge_load_tree(H, PAnsiChar(Scene)));
      Upper := 0;
      Lower := 0;
      Accent := 0;
      Ascii := 0;
      D.RegisterHandler('A'#$03A3, 'press',
        procedure(const S: string)
        begin
          Inc(Upper)
        end);
      Press('A'#$03C3);
      Check(Upper = 0, 'unregistered lowercase sigma reached uppercase handler');
      Press('A'#$03A3);
      Check(Upper = 1, 'exact uppercase sigma failed');
      D.RegisterHandler('A'#$03C3, 'press',
        procedure(const S: string)
        begin
          Inc(Lower)
        end);
      Press('A'#$03A3);
      Press('A'#$03C3);
      Check((Upper = 2) and (Lower = 1), 'actual Rune IDs did not retain separate handlers');
      D.RegisterHandler('A'#$03A3, 'press', nil);
      Press('A'#$03A3);
      Press('A'#$03C3);
      Check((Upper = 2) and (Lower = 2), 'deregistering one ID corrupted its neighbor');
      D.RegisterHandler(#$00e9, 'press',
        procedure(const S: string)
        begin
          Inc(Accent)
        end);
      Press(#$00c9);
      Check(Accent = 0, 'unregistered accent case variant should not dispatch');
      D.RegisterHandler(#$00c9, 'press',
        procedure(const S: string)
        begin
          Inc(Accent)
        end);
      Press(#$00c9);
      Check(Accent = 1, 'exact accent registration missed');
      D.RegisterHandler('mixed', 'PrEsS',
        procedure(const S: string)
        begin
          Inc(Ascii)
        end);
      Press('MiXeD');
      Check(Ascii = 1, 'ASCII alias compatibility lost');
      D.RegisterHandler('MIXED', 'PRESS', nil);
      Press('MiXeD');
      Check(Ascii = 1, 'ASCII unregister failed');
    finally
      rune_host_destroy(H)
    end;
  finally
    D.Free
  end;
end;

begin
  try
    Probe;
    Writeln('PASS: actual native Unicode/ASCII event routing and B+ input classification')
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
