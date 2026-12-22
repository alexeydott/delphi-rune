program AnimationProbe;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
{$IFDEF FPC}
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} SysUtils, {$IFDEF LINUX}Math,{$ENDIF}
{$ELSE}
  System.SysUtils,
{$ENDIF}
  RuneBridge, RuneErrors;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","w":200,"h":60,"fill":"#ffffff","children":[{"kind":"rect","name":"Marker","x":10,"y":12,"w":12,"h":12,"fill":"#ff0000","event_graphics":{"motion":[120,0],"opacity_motion":[1,0.5]}}]}';
  LegacyScene: UTF8String = '{"kind":"form","name":"Root","w":200,"h":60,"children":[{"kind":"rect","name":"Marker","x":10,"y":12,"w":12,"h":12,"event_graphics":{"motion":[120,0]}}]}';
function Arg(Index: Integer): string;
begin
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(System.ParamStr(Index)));
{$ELSE}
  Result := ParamStr(Index);
{$ENDIF}
end;

procedure Must(Value:Boolean; const MessageText:string);
begin
  if not Value then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(MessageText){$ELSE}MessageText{$ENDIF});
end;
procedure Run;
var H: PRuneHost; A:TRuneAnimation; S:TRuneAnimationState; P:UTF8String; V:Single;
begin
  if ParamCount < 1 then raise Exception.Create('Usage: AnimationProbe <absolute library> [legacy | output.png]');
{$IFNDEF RUNE_BRIDGE_STATIC}
  LoadBridgeLib(Arg(1));
{$ENDIF}
  H:=rune_host_create(nil,nil);
  Must(H<>nil,'create');
  try
    A:=TRuneAnimation.Bind(H,'Marker');
    if Arg(2)='legacy' then
    begin
      Must(not TRuneAnimation.Supported,'unexpected capability');
      CheckRune('load legacy',rune_bridge_load_tree(H,PAnsiChar(LegacyScene)));
      CheckRune('legacy spring',rune_bridge_set_value(H,'Marker',1));
      try A.PlayTo(1,1); raise Exception.Create('legacy command accepted') except
        on E:ERuneAnimationError do Must(E.Status=RUNE_ANIMATION_UNAVAILABLE,'legacy error class/status');
      end;
      Exit
    end;
    Must(TRuneAnimation.Supported,'optional capability unavailable');
    CheckRune('load',rune_bridge_load_tree(H,PAnsiChar(Scene)));
    Must(A.ReadState.Phase=rapIdle,'initial');
    A.PlayTo(1,3000); Sleep(90); A.Pause; S:=A.ReadState;
    Must((S.Phase=rapPaused) and (S.Position>0) and (S.Position<1) and (S.RemainingMs>0),'pause');
    V:=S.Position; Sleep(35); Must(A.ReadState.Position=V,'pause drift');
    A.Seek(0.5); S:=A.ReadState; Must((S.Phase=rapPaused) and (S.Position=0.5) and (S.Target=1),'paused seek');
    if ParamCount>1 then
    begin P:=UTF8Encode(Arg(2));CheckRune('image',rune_bridge_render_headless_png(H,200,60,PAnsiChar(P))); end;
    A.Resume; Sleep(40); S:=A.ReadState; Must((S.Phase=rapPlaying) and (S.Position>0.5),'resume');
    try A.Seek(2); raise Exception.Create('invalid seek accepted') except
      on E:ERuneAnimationError do Must(E.Status=RUNE_BAD_RANGE,'invalid seek status')
    end;
    A.PlayTo(0.25,0); S:=A.ReadState; Must((S.Phase=rapAtTarget) and (S.Position=0.25),'instant');
    A.Stop;S:=A.ReadState;Must((S.Phase=rapStopped) and (S.Position=0),'stop');
    CheckRune('legacy command',rune_bridge_set_value(H,'Marker',1)); S:=A.ReadState;
    Must((S.Phase=rapIdle) and (S.Position=1),'legacy takeover');
    CheckRune('replace',rune_bridge_load_tree(H,'{"kind":"form","name":"Root","w":10,"h":10}'));
    try A.ReadState;raise Exception.Create('missing accepted') except
      on E:ERuneAnimationError do Must(E.Status=RUNE_BAD_TARGET,'removed target status')
    end;
  finally rune_host_destroy(H) end;
end;

{$IF DEFINED(FPC) AND DEFINED(LINUX)}
var SavedMask: TFPUExceptionMask;
{$ENDIF}
begin
  try
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
    SavedMask := EnterRuneFpcFloatScope;
    try Run finally LeaveRuneFpcFloatScope(SavedMask) end;
{$ELSE}
    Run;
{$ENDIF}
    WriteLn('PASS animation transport')
  except on E:Exception do
    begin WriteLn(E.ClassName,': ',E.Message);Halt(1) end end;
end.
