program RuneHeadlessDemo;

{$APPTYPE CONSOLE}

{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils,
  RuneBridge in '..\RuneBridge.pas',
  FmxToRuneJson in '..\FmxToRuneJson.pas',
  RuneEventDispatch in '..\RuneEventDispatch.pas',
  RuneErrors in '..\RuneErrors.pas',
  RuneIdentity in '..\RuneIdentity.pas',
  RuneDemoScenario in 'RuneDemoScenario.pas';

begin
  try
    if ParamCount = 0 then RunHeadlessDemo
    else if (ParamCount = 1) and SameText(ParamStr(1), '--fmx') then RunFmxDemo
    else if (ParamCount = 1) and SameText(ParamStr(1), '--help') then
      Writeln('RuneHeadlessDemo [--fmx]  (PNG is saved in the current directory)')
    else
      raise EArgumentException.Create('Usage: RuneHeadlessDemo [--fmx]');
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
