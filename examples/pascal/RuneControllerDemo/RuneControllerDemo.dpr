// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerDemo;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}SysUtils, Classes, RuneWireUtf8, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
{$IFDEF MSWINDOWS}Winapi.Windows, {$ENDIF}
  RuneApplication, RuneHostController;

const
  Tree = '{"kind":"form","name":"root","w":480,"h":160,"children":[' + '{"kind":"label","name":"Status","x":20,"y":20,"w":420,"h":42,"text":"Press the button to count"},' +
    '{"kind":"button","name":"Increment","x":20,"y":80,"w":180,"h":44,"text":"Add one"}]}';

type
  TCounter = class(TComponent)
  private
    FCount: Integer;
  public
    procedure Click(Sender: TObject; const Event: TRuneHostEvent);
  end;

procedure TCounter.Click(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(FCount);
  TRuneHostController(Sender).SetText('Status', 'Count: ' + string(IntToStr(FCount)));
end;

function OutputFilename: string;
begin
{$IF DEFINED(FPC) AND DEFINED(UNIX)}
  // POSIX argv is raw bytes, even when the process runs under the C locale.
  if not TryRuneUtf8Path(RawByteString(PAnsiChar(System.argv[2])), Result) then
    raise Exception.Create('The output filename must be valid UTF-8');
{$ELSE}
  Result := ParamStr(2);
{$ENDIF}
end;

procedure CliMessage(const S: string; IsError: Boolean);
{$IFDEF MSWINDOWS}
var
  H: THandle;
  Channel, Written: DWORD;
  Bytes: UTF8String;
begin
  // Keep the normal demo a GUI application. Redirected handles already work;
  // for command-prompt help/errors attach only to an existing parent console.
  if IsError then
    Channel := STD_ERROR_HANDLE
  else
    Channel := STD_OUTPUT_HANDLE;
  H := GetStdHandle(Channel);
  if (H = 0) or (H = INVALID_HANDLE_VALUE) then
    if AttachConsole(DWORD(-1)) then
      H := GetStdHandle(Channel);
  if (H <> 0) and (H <> INVALID_HANDLE_VALUE) then
  begin
    Bytes := UTF8Encode(S + #13#10);
    WriteFile(H, Bytes[1], Length(Bytes), Written, nil);
  end;
{$ELSE}

begin
  if IsError then
    Writeln(StdErr, UTF8Encode(S))
  else
    Writeln(UTF8Encode(S));
{$ENDIF}
end;

procedure RunCounter(const PngFile: string);
var
  App: TRuneApplication;
  Doc: TRuneHostController;
  Counter: TCounter;
begin
  App := TRuneApplication.Create(nil);
  try
    Doc := App.NewDocument(Tree);
    Counter := TCounter.Create(App);
    Doc.RegisterHandler('Increment', 'press', Counter.Click);
    if PngFile = '' then
      App.Run(Doc, 'Rune counter', 480, 160)
    else
    begin
      Doc.Press('Increment');
      Doc.RenderHeadlessPng(PngFile, 480, 160);
    end;
  finally
    App.Free
  end;
end;

procedure Main;
const
  Usage = 'Usage: RuneControllerDemo [--help | --headless-out <PNG file>]';
var
  PngFile: string;
begin
  if ParamCount = 0 then
  begin
    RunCounter('');
    Exit
  end;
  if (ParamCount = 1) and (ParamStr(1) = '--help') then
  begin
    CliMessage(Usage, False);
    Exit
  end;
  if (ParamCount <> 2) or (ParamStr(1) <> '--headless-out') then
  begin
    CliMessage(Usage, True);
    ExitCode := 2;
    Exit;
  end;
  try
    PngFile := OutputFilename;
    if (PngFile = '') or (Copy(PngFile, 1, 2) = '--') then
      raise Exception.Create('An output filename is required');
  except
    on E: Exception do
    begin
      CliMessage(string(E.Message) + '. ' + Usage, True);
      ExitCode := 2;
      Exit;
    end
  end;
  try
    RunCounter(PngFile)
  except
    on E: Exception do
    begin
      CliMessage(string(E.Message), True);
      ExitCode := 1
    end
  end;
end;

begin
  Main;

end.
