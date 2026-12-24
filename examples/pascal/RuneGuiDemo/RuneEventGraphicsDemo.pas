// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEventGraphicsDemo;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneEventDispatch;

type
  /// <summary>Delphi-owned behavior for the Events and Graphics page.</summary>
  /// <remarks>No dropped file is opened, read, written or executed. The source remains untouched.</remarks>
  TEventGraphicsDemo = class
  private
    FHost: PRuneHost;
    FMoved, FAlternate: Boolean;
    FMarker: TRuneAnimation;
    procedure DescribeMarker;
    procedure MoveMarker(const By: string);
    procedure Draw;
    procedure FilesDropped(const Payload: string);
    procedure SetLabel(const Name: UTF8String; const Caption: string);
  public
    /// <summary>Invoke an animation or canvas action from either the worksheet or Ribbon.</summary>
    procedure ExecuteCommand(const Id: string);
    /// <summary>Connect the frame to a live, initialized Rune snapshot and dispatcher.</summary>
    constructor Create(Host: PRuneHost; Dispatch: TRuneDispatcher);
  end;

implementation

uses System.SysUtils, System.JSON, System.IOUtils, System.Generics.Collections, RuneEventGraphicsView, RuneErrors;

procedure TEventGraphicsDemo.SetLabel(const Name: UTF8String; const Caption: string);
var
  U: UTF8String;
begin
  U := UTF8String(Caption);
  CheckRune(string(Name), rune_bridge_push_text(FHost, PAnsiChar(Name), PAnsiChar(U)))
end;

procedure TEventGraphicsDemo.MoveMarker(const By: string);
var
  Dest: string;
begin
  CheckRune('marker', rune_bridge_set_value(FHost, 'egMotion', Ord(not FMoved)));
  FMoved := not FMoved;
  if FMoved then
    Dest := 'on the right'
  else
    Dest := 'on the left';
  SetLabel('egActionResult', 'Marker ' + Dest + ' (' + By + ')');
end;

procedure TEventGraphicsDemo.DescribeMarker;
const
  Names: array [TRuneAnimationPhase] of string = ('Not started', 'Moving', 'Pause', 'At target', 'Stopped');
var
  State: TRuneAnimationState;
begin
  State := FMarker.ReadState;
  SetLabel('egActionResult', Format('%s: %.0f%%, target %.0f%%', [Names[State.Phase], 100 * State.Position, 100 * State.Target]));
end;

procedure TEventGraphicsDemo.Draw;
var
  U: UTF8String;
begin
  U := UTF8String(EventCanvasScene(not FAlternate));
  CheckRune('canvas', rune_bridge_patch_canvas(FHost, 'egCanvas', PAnsiChar(U)));
  FAlternate := not FAlternate;
  if FAlternate then
    SetLabel('egActionResult', 'Outline: sunset')
  else
    SetLabel('egActionResult', 'Outline: morning');
end;

procedure TEventGraphicsDemo.FilesDropped(const Payload: string);
var
  O: TJSONValue;
  A: TJSONArray;
begin
  O := TJSONObject.ParseJSONValue(Payload);
  try
    if not(O is TJSONObject) then
      Exit;
    if not TJSONObject(O).TryGetValue<TJSONArray>('paths', A) then
      Exit;
    if A.Count > 0 then
      SetLabel('egDropResult', Format('Received: %d. First file: %s', [A.Count, TPath.GetFileName(A.Items[0].Value)]));
  finally
    O.Free
  end;
end;

procedure TEventGraphicsDemo.ExecuteCommand(const Id: string);
var
  Dest: Single;
begin
  if Id = 'eventMove' then
  begin
    MoveMarker('command');
    Exit
  end;
  if Id = 'eventDraw' then
  begin
    Draw;
    Exit
  end;
  if Id = 'egPlay' then
  begin
    if FMarker.ReadState.Target >= 1 then
      Dest := 0
    else
      Dest := 1;
    FMarker.PlayTo(Dest, 2500);
    FMoved := Dest = 1
  end
  else if Id = 'egPause' then
    FMarker.Pause
  else if Id = 'egResume' then
    FMarker.Resume
  else if Id = 'egSeek' then
    FMarker.Seek(0.5)
  else if Id = 'egStop' then
  begin
    FMarker.Stop;
    FMoved := False
  end
  else if Id <> 'egPose' then
    raise ERuneProtocolError.Create('Unknown animation command: ' + Id);
  DescribeMarker;
end;

constructor TEventGraphicsDemo.Create(Host: PRuneHost; Dispatch: TRuneDispatcher);
  procedure BindMotion(const Id: string);
  var
    Stable: string;
  begin
    Stable := Id;
    Dispatch.RegisterHandler(Stable, 'press',
      procedure(const P: string)
      begin
        ExecuteCommand(Stable)
      end);
  end;

begin
  inherited Create;
  FHost := Host;
  FMarker := TRuneAnimation.Bind(Host, 'egMotion');
  BindMotion('egPlay');
  BindMotion('egPause');
  BindMotion('egResume');
  BindMotion('egSeek');
  BindMotion('egStop');
  BindMotion('egPose');
  Dispatch.RegisterHandler('egDrop', 'file_drop',
    procedure(const P: string)
    begin
      FilesDropped(P)
    end);
  Dispatch.RegisterHandler('egMove', 'press',
    procedure(const P: string)
    begin
      MoveMarker('button')
    end);
  Dispatch.RegisterHandler('egMove', 'shortcut',
    procedure(const P: string)
    var
      O: TJSONValue;
      C: string;
    begin
      O := TJSONObject.ParseJSONValue(P);
      try
        if (O is TJSONObject) and TJSONObject(O).TryGetValue<string>('chord', C) then
          MoveMarker(C)
      finally
        O.Free
      end;
    end);
  Dispatch.RegisterHandler('egDraw', 'press',
    procedure(const P: string)
    begin
      Draw
    end);
end;

end.
