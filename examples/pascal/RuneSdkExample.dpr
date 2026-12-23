program RuneSdkExample;

// The same portable source builds in Win64 Delphi and Linux x86-64 Free Pascal.
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}

uses
{$IFDEF FPC}
  cthreads, cwstring, SysUtils, RuneFpcFloatEnv,
{$ELSE}
  System.SysUtils, System.Math,
{$ENDIF}
  RuneBridge, RuneTheme;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","w":200,"h":80,' +
    '"children":[{"kind":"button","name":"Accept","text":"Accept","x":10,"y":12,"w":120,"h":40}]}';

type
  PObservation = ^TObservation;
  TObservation = record
    PressCount: Integer;
    CallbackFailed: Boolean;
  end;

// Native pointers are borrowed only during this call. Never unwind across C.
procedure OnEvent(Context: Pointer; Id, Kind, Payload: PAnsiChar); cdecl;
var State: PObservation;
begin
  State := PObservation(Context);
  if State = nil then Exit;
  try
    if (UTF8String(Id) = 'Accept') and (UTF8String(Kind) = 'press') then
      Inc(State^.PressCount);
  except
    State^.CallbackFailed := True;
  end;
end;

procedure Run;
var Host: PRuneHost; State: TObservation; LibraryFile: string;
begin
  if ParamCount <> 1 then
    raise Exception.Create('Usage: RuneSdkExample <absolute path to the SDK library>');
{$IFDEF FPC}
  LibraryFile := UTF8Decode(ParamStr(1));
{$ELSE}
  LibraryFile := ParamStr(1);
{$ENDIF}
  // Unlike the general SDK search policy, this example requires precisely
  // its first argument. Do not silently run an installation found on PATH.
{$IFDEF FPC}
  if (LibraryFile = '') or (LibraryFile[1] <> '/') or
    not FileExists(UTF8Encode(LibraryFile)) then
{$ELSE}
  if not (((Length(LibraryFile) >= 3) and (LibraryFile[2] = ':') and
      CharInSet(LibraryFile[3], ['/', '\'])) or (Copy(LibraryFile, 1, 2) = '\\')) or
    not FileExists(LibraryFile) then
{$ENDIF}
    raise Exception.Create('An existing absolute SDK library filename is required');
{$IFNDEF FPC}
  LibraryFile := ExpandFileName(StringReplace(LibraryFile, '/', '\', [rfReplaceAll]));
{$ENDIF}
  LoadBridgeLib(LibraryFile);
  if RuneBridgeLoadedPath <> LibraryFile then
    raise Exception.Create('The library selected by the loader differs from the requested filename');
  State.PressCount := 0;
  State.CallbackFailed := False;
  Host := rune_host_create(@OnEvent, @State);
  if Host = nil then raise Exception.Create('Cannot create a Rune host');
  try
    SetRuneTheme(Host, rtmLight);
    CheckRune('load button', rune_bridge_load_tree(Host, PAnsiChar(Scene)));
    CheckRune('press button', rune_bridge_press(Host, 'Accept'));
    if State.CallbackFailed or (State.PressCount <> 1)
      or (GetRuneTheme(Host).Requested <> rtmLight) then
      raise Exception.Create('Expected one press and the selected light theme');
    Writeln('OK: one Accept/press callback, light theme');
  finally
    CheckRune('destroy host', rune_host_destroy(Host)); // State remains alive until ownership is consumed.
  end;
end;

procedure RunWithNativeFloatEnvironment;
{$IFDEF FPC}
var Saved: TRuneFpcFloatEnvironment;
begin
  Saved := EnterRuneFpcFloatEnvironment;
  try Run finally LeaveRuneFpcFloatEnvironment(Saved) end;
{$ELSE}
var Saved: TFPUExceptionMask;
begin
  Saved := GetExceptionMask;
  SetExceptionMask([Low(TFPUException)..High(TFPUException)]);
  try Run finally SetExceptionMask(Saved) end;
{$ENDIF}
end;

begin
  try RunWithNativeFloatEnvironment;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
