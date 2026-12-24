// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHeadlessDemo;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils,
  RuneBridge in '..\..\..\delphi\RuneBridge.pas',
  FmxToRuneJson in '..\..\..\delphi\FmxToRuneJson.pas',
  RuneEventDispatch in '..\..\..\delphi\RuneEventDispatch.pas',
  RuneErrors in '..\..\..\delphi\RuneErrors.pas',
  RuneIdentity in '..\..\..\delphi\RuneIdentity.pas',
  RuneDemoScenario in 'RuneDemoScenario.pas', RuneTheme, RuneDemoAppearance;

const
  Usage = 'RuneHeadlessDemo [--fmx] [--theme system|light|dark] (writes one PNG in the current directory)';

var
  I: Integer;
  UseFmx, GotTheme: Boolean;
  Mode: TRuneThemeMode;

begin
  try
    if (ParamCount = 1) and SameText(ParamStr(1), '--help') then
      Writeln(Usage)
    else
    begin
      Mode := rtmSystem;
      UseFmx := False;
      GotTheme := False;
      I := 1;
      while I <= ParamCount do
      begin
        if SameText(ParamStr(I), '--fmx') and not UseFmx then
          UseFmx := True
        else if SameText(ParamStr(I), '--theme') and not GotTheme and (I < ParamCount) then
        begin
          Inc(I);
          Mode := ParseDemoTheme(ParamStr(I));
          GotTheme := True;
        end
        else
          raise EArgumentException.Create(Usage);
        Inc(I);
      end;
      if UseFmx then
        RunFmxDemo(Mode)
      else
        RunHeadlessDemo(Mode);
    end;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;

end.
