// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program AnimationX11;

{$mode delphiunicode}{$codepage utf8}

uses
  cthreads, cwstring, SysUtils, Math, RuneBridge, RuneErrors;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","w":360,"h":130,"fill":"#ffffff","children":[' +
    '{"kind":"rect","name":"Marker","x":10,"y":13,"w":17,"h":20,"fill":"#ff0000","event_graphics":{"motion":[120,0],"opacity_motion":[1,0.5]}},' +
    '{"kind":"button","name":"Play","x":4,"y":60,"w":62,"h":38,"text":"Play"},' + '{"kind":"button","name":"Pause","x":74,"y":60,"w":62,"h":38,"text":"Pause"},' +
    '{"kind":"button","name":"Seek","x":144,"y":60,"w":62,"h":38,"text":"Seek"},' + '{"kind":"button","name":"Resume","x":214,"y":60,"w":62,"h":38,"text":"Resume"},' +
    '{"kind":"button","name":"Stop","x":284,"y":60,"w":62,"h":38,"text":"Stop"}]}';

var
  Marker: TRuneAnimation;
  CallbackFailed: Boolean;

procedure ObserveButton(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  ID: UTF8String;
  S: TRuneAnimationState;
begin
  try
    if UTF8String(Kind) <> 'press' then
      Exit;
    ID := UTF8String(Name);
    if ID = 'Play' then
      Marker.PlayTo(1, 2700)
    else if ID = 'Pause' then
      Marker.Pause
    else if ID = 'Seek' then
      Marker.Seek(0.5)
    else if ID = 'Resume' then
      Marker.Resume
    else if ID = 'Stop' then
      Marker.Stop
    else
      Exit;
    S := Marker.ReadState;
    WriteLn(ID, ':', Ord(S.Phase), ':', S.Position:0:5);
    Flush(Output);
  except
    on E: Exception do
    begin
      CallbackFailed := True;
      WriteLn('FAIL: ', E.ClassName, ': ', E.Message);
      Flush(Output);
    end;
  end;
end;

procedure Run;
var
  H: PRuneHost;
  SavedMask: TFPUExceptionMask;
begin
  if ParamCount <> 1 then
    raise Exception.Create('Usage: AnimationX11 <absolute SO path>');
  SavedMask := EnterRuneFpcFloatScope;
  try
    LoadBridgeLib(UTF8Decode(UTF8String(System.ParamStr(1))));
    H := rune_host_create(@ObserveButton, nil);
    if H = nil then
      raise Exception.Create('Host creation failed');
    try
      Marker := TRuneAnimation.Bind(H, 'Marker');
      CheckRune('load', rune_bridge_load_tree(H, PAnsiChar(Scene)));
      CheckRuneWindow(rune_bridge_run_window_checked(H, 'Rune managed animation FPC X11', 360, 130, nil, nil));
    finally
      rune_host_destroy(H);
    end;
  finally
    LeaveRuneFpcFloatScope(SavedMask);
  end;
  if CallbackFailed then
    raise Exception.Create('A Delphi/Pascal callback failed');
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      WriteLn(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end;

end.
