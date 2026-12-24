// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program MfcRibbonToRibbonX;

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$CODEPAGE UTF8}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cwstring, {$ENDIF} SysUtils,
{$IFDEF MSWINDOWS}Windows, {$ENDIF}
{$ELSE}
  System.SysUtils, Winapi.Windows,
{$ENDIF}
  RuneMfcRibbonImport, RuneMfcRibbonFiles;

const
  UsageText = 'Usage: MfcRibbonToRibbonX INPUT -o OUTPUT [--report FILE] [--show-contexts]' + sLineBreak + 'Convert a local MFC .mfcribbon-ms resource to Rune RibbonX.' + sLineBreak +
    '  -o, --output FILE   Destination RibbonX XML (required)' + sLineBreak + '  --report FILE       JSON with command IDs, mappings and losses' + sLineBreak +
    '  --show-contexts     Show contextual tabs without an MFC document' + sLineBreak + '  --help, -h          Show this help and exit';

procedure PrintLine(const Msg: UTF8String; ToError: Boolean);
{$IFDEF MSWINDOWS}
var
  H: THandle;
  Mode, Count: DWORD;
  Wide: UnicodeString;
  Line: UTF8String;
begin
  if ToError then
    H := GetStdHandle(STD_ERROR_HANDLE)
  else
    H := GetStdHandle(STD_OUTPUT_HANDLE);
  if GetConsoleMode(H, Mode) then
  begin
    Wide := UTF8ToString(Msg) + sLineBreak;
    WriteConsoleW(H, PWideChar(Wide), Length(Wide), Count, nil);
  end
  else
  begin
    Line := Msg + UTF8String(sLineBreak);
    if Length(Line) <> 0 then
      WriteFile(H, Line[1], Length(Line), Count, nil);
  end;
{$ELSE}

begin
  if ToError then
    WriteLn(StdErr, Msg)
  else
    WriteLn(Msg);
{$ENDIF}
end;

function ToUtf8(const S: string): UTF8String;
begin
{$IFDEF FPC}
{$IFDEF UNIX}Result := UTF8String(S); {$ELSE}Result := UTF8Encode(UnicodeString(S)); {$ENDIF}
{$ELSE}
  Result := UTF8Encode(S);
{$ENDIF}
end;

function Run: Integer;
var
  Input, Output, Report, Arg, S: string;
  I: Integer;
  ShowContexts, PositionalOnly: Boolean;
  R: TMfcRibbonResult;

  procedure SetPath(var Target: string; const Option, Value: string);
  begin
    if Value = '' then
      raise EArgumentException.Create('Missing value for ' + Option);
    if Target <> '' then
      raise EArgumentException.Create('Repeated option: ' + Option);
    Target := Value;
  end;

  function NextValue(const Option: string): string;
  begin
    Inc(I);
    if I > ParamCount then
      raise EArgumentException.Create('Missing value for ' + Option);
    Result := ParamStr(I);
    if (Result = '') or (Result[1] = '-') then
      raise EArgumentException.Create('Missing value for ' + Option + ' (use --option=FILE for a file starting with -)');
  end;

begin
  Result := 2;
  Input := '';
  Output := '';
  Report := '';
  ShowContexts := False;
  PositionalOnly := False;
  I := 1;
  try
    while I <= ParamCount do
    begin
      Arg := ParamStr(I);
      if not PositionalOnly and ((Arg = '-h') or (Arg = '--help')) then
      begin
        PrintLine(ToUtf8(UsageText), False);
        Exit(0);
      end
      else if not PositionalOnly and (Arg = '--') then
        PositionalOnly := True
      else if not PositionalOnly and ((Arg = '-o') or (Arg = '--output')) then
      begin
        S := NextValue(Arg);
        SetPath(Output, Arg, S)
      end
      else if not PositionalOnly and (Copy(Arg, 1, 9) = '--output=') then
        SetPath(Output, '--output', Copy(Arg, 10, MaxInt))
      else if not PositionalOnly and (Copy(Arg, 1, 2) = '-o') and (Length(Arg) > 2) then
        SetPath(Output, '-o', Copy(Arg, 3, MaxInt))
      else if not PositionalOnly and (Arg = '--report') then
      begin
        S := NextValue(Arg);
        SetPath(Report, Arg, S)
      end
      else if not PositionalOnly and (Copy(Arg, 1, 9) = '--report=') then
        SetPath(Report, '--report', Copy(Arg, 10, MaxInt))
      else if not PositionalOnly and (Arg = '--show-contexts') then
        ShowContexts := True
      else if not PositionalOnly and (Arg <> '') and (Arg[1] = '-') then
        raise EArgumentException.Create('Unknown option: ' + Arg)
      else
        SetPath(Input, 'input', Arg);
      Inc(I);
    end;
    if (Input = '') or (Output = '') then
      raise EArgumentException.Create('An input file and --output are required');
    R := ConvertMfcRibbonFile(Input, Output, Report, ShowContexts);
    PrintLine(ToUtf8(Format('%d categories, %d panels, %d exported nodes; %d mapping notices.', [R.Categories, R.Panels, R.Nodes, R.WarningCount])), True);
    if (Report = '') and (R.WarningText <> '') then
      PrintLine(R.WarningText, True);
    Result := 0;
  except
    on E: Exception do
    begin
      PrintLine(ToUtf8('Conversion failed: ' + E.Message), True);
      if E is EArgumentException then
        PrintLine(ToUtf8(UsageText), True);
    end;
  end;
end;

begin
  ExitCode := Run;

end.
