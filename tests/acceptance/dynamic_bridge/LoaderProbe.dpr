program LoaderProbe;
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
{$IFDEF FPC}
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} SysUtils, Classes, SyncObjs,
{$ELSE}
  System.SysUtils, System.Classes, System.SyncObjs, Winapi.Windows,
{$ENDIF}
  RuneBridge, RuneTheme, RuneErrors;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","w":180,"h":96,"children":[{"kind":"edit","name":"Entry","text":"initial","w":100,"h":33}]}';
type
  TProbeThread = class(TThread)
  private
    FPath: string;
    FReady, FStart: TEvent;
  public
    Status: Integer; Kind, Detail: string;
    constructor Create(const P: string; AStart: TEvent);
    destructor Destroy; override;
    procedure Execute; override;
  end;

function Arg(I:Integer):string;
begin
{$IFDEF FPC}
  Result:=UTF8Decode(UTF8String(System.ParamStr(I)));
{$ELSE}
  Result:=ParamStr(I);
{$ENDIF}
end;

function ExceptionText(E:Exception):string;
begin
{$IFDEF FPC} Result:=UTF8Decode(UTF8String(E.Message)); {$ELSE} Result:=E.Message; {$ENDIF}
end;

function Hex(const S:string):AnsiString;
const Table:AnsiString='0123456789abcdef';
var U:UTF8String; I:Integer; B:Byte;
begin
  U:=UTF8String(S); SetLength(Result,2*Length(U));
  for I:=1 to Length(U) do begin B:=Ord(U[I]); Result[2*I-1]:=Table[(B shr 4)+1]; Result[2*I]:=Table[(B and 15)+1]; end;
end;
procedure Show(const Name:AnsiString; const S:string);
begin Writeln(Name,'=',Hex(S)); end;
constructor TProbeThread.Create(const P:string; AStart:TEvent);
begin inherited Create(True); FreeOnTerminate:=False; FPath:=P; FStart:=AStart; FReady:=TEvent.Create(nil,True,False,''); Status:=-900000; end;
destructor TProbeThread.Destroy;
begin inherited Destroy; FReady.Free; end;
procedure TProbeThread.Execute;
var H:PRuneHost;
begin
  try
    FReady.SetEvent;
    if FStart.WaitFor(15000)<>wrSignaled then raise Exception.Create('Barrier timeout');
    if FPath='@AUTO' then begin H:=rune_host_create(nil,nil); if H=nil then raise Exception.Create('Concurrent implicit ABI returned nil'); rune_host_destroy(H); Status:=0 end else Status:=LoadBridgeLib(FPath);
  except on E:Exception do begin Kind:=UnicodeString(E.ClassName); Detail:=ExceptionText(E); if E is EBridgeLoadError then Status:=EBridgeLoadError(E).ErrorCode; end end;
end;
procedure RealCall;
var H:PRuneHost; V:string; N:UTF8String;
begin
  H:=rune_host_create(nil,nil);
  if H=nil then raise Exception.Create('Host nil');
  try
    if rune_bridge_load_tree(H,PAnsiChar(Scene))<>RUNE_OK then raise Exception.Create('Valid scene rejected');
    N:='Entry';
    if rune_bridge_push_text(H,PAnsiChar(N),'QA-canary')<>RUNE_OK then raise Exception.Create('Valid edit update failed');
    V:=ReadRuneEditJson(H,N);
    if Pos('QA-canary',V)=0 then raise ERuneError.Create('Edit did not change: '+V);
    Writeln('abi_ok=1');
  finally rune_host_destroy(H) end;
end;
// The legacy fixture contains the 23 required names only; never call its symbol-only ABI.
procedure ProbeRibbon(const P:string; IsLegacy:Boolean);
var Code:Integer; H:PRuneHost; Need:Cardinal;
begin
  if P<>'' then LoadBridgeLib(P);
  Writeln('ribbon_supported=',Ord(RuneBridgeSupportsRibbon));
  if IsLegacy then begin
    if RuneBridgeSupportsRibbon then raise Exception.Create('Incomplete ribbon exports published');
    Code:=rune_bridge_ribbon_load_v1(nil,nil,nil);
    if (Code<>RUNE_RIBBON_UNAVAILABLE) or
       (rune_bridge_ribbon_patch_v1(nil,nil,nil)<>Code) or
       (rune_bridge_ribbon_get_v1(nil,nil,nil,0,nil)<>Code) then raise Exception.Create('Partial Ribbon group exposed');
    try CheckRune('load ribbon',Code); raise Exception.Create('Expected typed ribbon error')
    except on ERuneRibbonUnavailableError do end;
  end else begin
    H:=rune_host_create(nil,nil);
    try
      CheckRune('test tree',rune_bridge_load_tree(H,'{"name":"f","kind":"form","children":[{"name":"tools","kind":"ribbon"}]}'));
      CheckRune('test XML',rune_bridge_ribbon_load_v1(H,'tools','<customUI><ribbon><tabs><tab id="t" label="T"/></tabs></ribbon></customUI>'));
      CheckRune('test patch',rune_bridge_ribbon_patch_v1(H,'tools','{"controls":[{"id":"t","label":"Edited"}]}'));
      Need:=0; Code:=rune_bridge_ribbon_get_v1(H,'tools',nil,0,@Need); CheckRune('test snapshot',Code);
      if Need<=1 then raise Exception.Create('Missing snapshot');
    finally rune_host_destroy(H) end;
  end;
  Writeln('ribbon_status=',Code);
end;
procedure ProbeMalformedTheme(const P:string);
var H:PRuneHost; S:TRuneThemeState;
begin
  LoadBridgeLib(P);
  if not RuneBridgeSupportsTheme then raise Exception.Create('Invalid fixture: missing exports');
  H:=rune_host_create(nil,nil);
  if H=nil then raise Exception.Create('Invalid fixture: no host');
  try
    try S:=GetRuneTheme(H); raise Exception.CreateFmt('Invalid theme accepted (requested %d)',[Ord(S.Requested)]);
    except on ERuneProtocolError do Writeln('protocol_error=1') end;
  finally rune_host_destroy(H) end;
end;
procedure ProbeTheme(const P:string;IsLegacy:Boolean);
var H:PRuneHost; A,B,C:Cardinal; State:TRuneThemeState; Code:Integer;
begin
  if P<>'' then LoadBridgeLib(P);
  Writeln('theme_supported=',Ord(RuneBridgeSupportsTheme));
  if IsLegacy then begin
    if RuneBridgeSupportsTheme then raise Exception.Create('Incomplete theme pair published');
    if RuneBridgeSupportsControls then raise Exception.Create('Incomplete control pair published');
    A:=31337;
    if (rune_bridge_control_get_v1(nil,nil,nil,0,@A)<>RUNE_CONTROL_UNAVAILABLE) or
       (A<>31337) or (rune_bridge_control_patch_v1(nil,nil,nil)<>RUNE_CONTROL_UNAVAILABLE) then
      raise Exception.Create('An incomplete standalone control pair dispatched or wrote output');
    A:=12; B:=34; C:=56;
    Code:=rune_bridge_set_theme_v1(nil,1);
    if (Code<>RUNE_THEME_UNAVAILABLE) or
       (rune_bridge_get_theme_v1(nil,@A,@B,@C)<>Code) or
       (A<>12) or (B<>34) or (C<>56) then raise Exception.Create('Partial theme pair exposed');
    try SetRuneTheme(nil,rtmLight); raise Exception.Create('Old setter silently succeeded')
    except on E:ERuneThemeUnavailableError do
      if E.Status<>RUNE_THEME_UNAVAILABLE then raise Exception.Create('Wrong theme status') end;
    try State:=GetRuneTheme(nil); raise Exception.CreateFmt('Old getter fabricated policy %d',[Ord(State.Requested)])
    except on E:ERuneThemeUnavailableError do
      if E.Status<>RUNE_THEME_UNAVAILABLE then raise Exception.Create('Wrong theme status') end;
  end else begin
    if not RuneBridgeSupportsTheme then raise Exception.Create('Current theme pair unavailable');
    H:=rune_host_create(nil,nil);
    if H=nil then raise Exception.Create('Host nil');
    try
      State:=GetRuneTheme(H);
      if State.Requested<>rtmSystem then raise Exception.Create('Not System by default');
      SetRuneTheme(H,rtmLight); State:=GetRuneTheme(H);
      if (State.Requested<>rtmLight) or (State.Effective<>retLight) or (State.Source<>rtsExplicit)
        then raise Exception.Create('Explicit light not observed');
      SetRuneTheme(H,rtmDark); State:=GetRuneTheme(H);
      if (State.Requested<>rtmDark) or (State.Effective<>retDark) or (State.Source<>rtsExplicit)
        then raise Exception.Create('Explicit dark not observed');
      SetRuneTheme(H,rtmSystem); Code:=rune_bridge_get_theme_v1(H,@A,@B,@C);
      CheckRune('get System',Code);
      if (A<>0) or (B<1) or (B>2) or (C<1) or (C>2) or ((C=2) and (B<>2)) then
        raise Exception.Create('System/fallback source invalid');
    finally rune_host_destroy(H) end;
  end;
  Writeln('theme_status=',Code);
end;
procedure ProbeLayout(const P:string;IsLegacy:Boolean);
var H:PRuneHost;Before:string;RC:Integer;Patch:UTF8String;
begin
  if P<>'' then LoadBridgeLib(P);
  Writeln('layout_supported=',Ord(RuneBridgeSupportsLayout));
  if IsLegacy then
  begin
    if RuneBridgeSupportsLayout then raise Exception.Create('An absent layout_v1 was published');
    RC:=rune_bridge_patch_layout_v1(nil,nil);
    if RC<>RUNE_LAYOUT_UNAVAILABLE then raise Exception.Create('Wrong status for absent extension');
    try CheckRune('probe layout',RC);raise Exception.Create('Missing typed exception')
    except on E:ERuneLayoutUnavailableError do
      if E.Status<>RUNE_LAYOUT_UNAVAILABLE then raise Exception.Create('Wrong exception status') end;
  end else
  begin
    if not RuneBridgeSupportsLayout then raise Exception.Create('Missing current layout extension');
    H:=rune_host_create(nil,nil);
    if H=nil then raise Exception.Create('Host nil');
    try
      CheckRune('scene',rune_bridge_load_tree(H,PAnsiChar(Scene)));
      CheckRune('draft',rune_bridge_push_text(H,'Entry','draft'));
      Before:=ReadRuneEditJson(H,'Entry');
      Patch:='[{"name":"Entry","x":14,"w":81}]';
      RC:=rune_bridge_patch_layout_v1(H,PAnsiChar(Patch));CheckRune('layout',RC);
      if ReadRuneEditJson(H,'Entry')<>Before then raise Exception.Create('Layout changed edit state');
    finally rune_host_destroy(H) end;
  end;
  Writeln('layout_status=',RC);
end;
procedure LoadOne(const P:string);
var R:Integer;
begin
  try R:=LoadBridgeLib(P); Writeln('code=',R);
  except on E:Exception do begin Writeln('class=',E.ClassName); if E is EBridgeLoadError then Writeln('errorcode=',EBridgeLoadError(E).ErrorCode); Show('error',ExceptionText(E)) end end;
  Show('loaded',RuneBridgeLoadedPath);
end;
procedure Mix(const A,B:string);
const N=16;
var Jobs:array[0..N-1] of TProbeThread; I:Integer; Gate:TEvent; P:string;
begin
  FillChar(Jobs,SizeOf(Jobs),0);
  Gate:=TEvent.Create(nil,True,False,'');
  try
    for I:=0 to N-1 do begin if I mod 2=0 then P:=A else P:=B; Jobs[I]:=TProbeThread.Create(P,Gate); Jobs[I].Start end;
    for I:=0 to N-1 do if Jobs[I].FReady.WaitFor(15000)<>wrSignaled then raise Exception.Create('Worker never ready');
    Gate.SetEvent;
    for I:=0 to N-1 do begin Jobs[I].WaitFor; Writeln('thread',I,'=',Jobs[I].Status,':',Jobs[I].Kind,':',Hex(Jobs[I].Detail)) end;
    Show('loaded',RuneBridgeLoadedPath); RealCall;
  finally
    Gate.SetEvent;
    for I:=0 to N-1 do if Assigned(Jobs[I]) then Jobs[I].Free;
    Gate.Free;
  end;
end;
var M,P,D:string; Fit:Boolean; EC:Integer;
begin
  try
    M:=Arg(1); P:=Arg(2);
    if M='idle' then begin rune_host_destroy(nil); Writeln('idle=1'); Show('loaded',RuneBridgeLoadedPath) end
    else if M='load' then begin LoadOne(P); if RuneBridgeLoadedPath<>'' then RealCall end
    else if M='retry' then begin LoadOne(P);
{$IFNDEF FPC} Writeln('retained=',Ord(GetModuleHandleW(PWideChar(P))<>0)); {$ENDIF}
      if RuneBridgeLoadedPath='' then begin Writeln('retrycode=',LoadBridgeLib(Arg(3))); Show('retry_path',RuneBridgeLoadedPath); RealCall end end
    else if M='first' then begin try RealCall; except on E:Exception do begin Writeln('class=',E.ClassName); if E is EBridgeLoadError then Writeln('errorcode=',EBridgeLoadError(E).ErrorCode); Show('error',ExceptionText(E)) end end; Show('loaded',RuneBridgeLoadedPath) end
    else if M='try' then begin Fit:=TryLoadRuneBridge(P,D,EC); Writeln('try=',Ord(Fit)); Writeln('errorcode=',EC); Show('error',D); Show('loaded',RuneBridgeLoadedPath) end
    else if M='replace' then
    begin
      Writeln('initial=',LoadBridgeLib(P));
      if not RenameFile(Arg(3), P) then raise Exception.Create('Cannot replace isolated library fixture');
      Fit:=TryLoadRuneBridge(P,D,EC); Writeln('try=',Ord(Fit)); Writeln('errorcode=',EC);
      Show('error',D); Show('loaded',RuneBridgeLoadedPath);
      RealCall;
    end
    else if M='mix' then Mix(P,Arg(3))
    else if M='layout-current' then ProbeLayout(P,False)
    else if M='layout-legacy' then ProbeLayout(P,True)
    else if M='theme-malformed' then ProbeMalformedTheme(P)
    else if M='theme-current' then ProbeTheme(P,False)
    else if M='theme-legacy' then ProbeTheme(P,True)
    else if M='ribbon-current' then ProbeRibbon(P,False)
    else if M='ribbon-legacy' then ProbeRibbon(P,True)
    else if M='static' then RealCall
    else raise Exception.Create('Unknown mode');
  except on E:Exception do begin Writeln('fatal=',E.ClassName); Show('fatal_detail',ExceptionText(E)); ExitCode:=2 end end;
end.
