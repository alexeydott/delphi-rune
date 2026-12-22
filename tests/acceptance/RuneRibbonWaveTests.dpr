program RuneRibbonWaveTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,cwstring,{$ENDIF}SysUtils, Math,{$ELSE}System.SysUtils,{$ENDIF}
  RuneBridge, RuneRibbon, RuneErrors;

const
  Markup='<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Tests">'+
    '<labelControl id="caption" label="Heading" tooltip="Info"/>'+
    '<slider id="gain" label="Gain" min="-10" max="13" step="4" value="-2" zoomButtons="true" '+
    'onAction="Commit" onPreview="Live" getValue="ReadGain"/>'+
    '<progress id="done" label="Done" min="-5" max="20" value="0" indeterminate="true" getIndeterminate="Busy"/>'+
    '<hyperlink id="link" label="Demo only" href="notepad" onAction="Approve"/>'+
    '</group></tab></tabs></ribbon></customUI>';
  Header='"generation":2,"revision":11,"id":"gain","kind":"slider","tag":"x"';
type
  TObserver=class
    Previews,Changes,Actions,Providers: Integer;
    Last:TRuneRibbonEvent;
    procedure Preview(const E:TRuneRibbonEvent);
    procedure Change(const E:TRuneRibbonEvent);
    procedure Action(const E:TRuneRibbonEvent);
    procedure Provide(const C:TRuneRibbonControl; var D:TRuneRibbonDelta);
  end;
procedure Check(B:Boolean;const S:string); begin if not B then raise Exception.Create({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF}) end;
procedure TObserver.Preview(const E:TRuneRibbonEvent);begin Inc(Previews);Last:=E end;
procedure TObserver.Change(const E:TRuneRibbonEvent);begin Inc(Changes);Last:=E end;
procedure TObserver.Action(const E:TRuneRibbonEvent);begin Inc(Actions);Last:=E end;
procedure TObserver.Provide(const C:TRuneRibbonControl;var D:TRuneRibbonDelta);
begin
  Inc(Providers);
  if C.Callbacks.GetValue='ReadGain' then begin D.Fields:=[rrValue];D.Value:=2 end
  else if C.Callbacks.GetIndeterminate='Busy' then begin D.Fields:=[rrIndeterminate];D.Indeterminate:=False end
  else raise Exception.Create('Provider called for passive metadata');
end;
procedure WireEvent(Context:Pointer;Name,Kind,Payload:PAnsiChar); cdecl;
begin if Context<>nil then Inc(PInteger(Context)^) end;
procedure Routes(R:TRuneRibbon; O:TObserver);
var Failed:Boolean;
begin
  R.OnAction:=O.Action; R.OnPreview:=O.Preview; R.OnChange:=O.Change;
  Check(not R.HandleEvent('Other','ribbon_preview','{}'),'foreign node consumed');
  Check(not R.HandleEvent('r','change','{}'),'ordinary change consumed');
  Check(R.HandleEvent('r','ribbon_preview','{'+Header+',"callback":"Live","on_action":"Commit","on_preview":"Live","phase":"preview","value":-2147483648}'),'preview ignored');
  Check((O.Previews=1) and (O.Changes=0) and (O.Actions=0) and (O.Last.Phase=repPreview) and O.Last.HasValue and
    (O.Last.Value=Low(Integer)) and (O.Last.Callback='Live') and (O.Last.DeclaredAction='Commit') and (O.Last.DeclaredPreview='Live'),'preview route, lower bound or legacy isolation');
  R.HandleEvent('r','ribbon_change','{'+Header+',"callback":"Commit","phase":"commit","value":2147483647}');
  Check((O.Changes=1) and (O.Actions=0) and (O.Last.Value=High(Integer)) and (O.Last.Phase=repCommit),'commit route');
  R.HandleEvent('r','ribbon_action','{"generation":2,"revision":11,"id":"link","kind":"hyperlink","callback":"Approve","href":"notepad"}');
  Check((O.Actions=1) and (O.Last.Phase=repNone) and not O.Last.HasValue and (O.Last.Href='notepad'),'inert hyperlink');
  Failed:=False;try R.HandleEvent('r','ribbon_change','{'+Header+',"phase":"commit","value":2147483648}')
    except on ERuneProtocolError do Failed:=True end;
  Check(Failed and (O.Changes=1),'out-of-range event was delivered');
  Failed:=False;try R.HandleEvent('r','ribbon_preview','{'+Header+',"phase":"commit","value":0}')
    except on ERuneProtocolError do Failed:=True end;
  Check(Failed and (O.Previews=1),'wrong event phase was delivered');
  Failed:=False;try R.HandleEvent('r','ribbon_change','{'+Header+',"phase":"commit","value":-1.5}')
    except on ERuneProtocolError do Failed:=True end;
  Check(Failed,'fraction silently rounded');
end;
procedure Integration(R:TRuneRibbon; O:TObserver; var Calls:Integer);
var S:TRuneRibbonSnapshot; C:TRuneRibbonControl; Before:UInt64; Fail:Boolean;
begin
  R.LoadXml(Markup); S:=R.ReadState; C:=S.Control('gain');
  Check((S.Control('caption').Kind='label') and (S.Control('caption').Tooltip='Info') and
    not S.Control('caption').HasValue,'passive label');
  Check((C.Kind='slider') and C.HasMin and C.HasMax and C.HasStep and C.HasValue and (C.Min=-10) and (C.Max=13)
    and (C.Step=4) and (C.Value=-2) and C.ZoomButtons and (C.Callbacks.OnPreview='Live') and (C.Callbacks.OnAction='Commit'),
    'typed slider snapshot'); C:=S.Control('done');
  Check(C.HasValue and not C.HasStep and C.Indeterminate and (C.Callbacks.GetIndeterminate='Busy'),'progress snapshot');
  Check(S.Control('link').Href='notepad','inert target');
  R.OnResolve:=O.Provide; R.Refresh; R.OnResolve:=nil; S:=R.ReadState;
  Check((O.Providers=2) and (S.Control('gain').Value=2) and not S.Control('done').Indeterminate,'numeric resolver');
  R.SetSliderRange('gain',Low(Integer),High(Integer),4,High(Integer)); C:=R.ReadControl('gain');
  Check((C.Min=Low(Integer)) and (C.Max=High(Integer)) and (C.Value=High(Integer)),'exact terminal off-grid value');
  R.SetValue('gain',Low(Integer)); R.SetZoomButtons('gain',False);
  R.SetProgressRange('done',-100,100,0);R.SetIndeterminate('done',True);
  R.SetHref('link','literal data');R.SetTooltip('link','local information');R.SetTooltip('caption','');
  S:=R.ReadState;Check((S.Control('done').Value=0) and S.Control('done').Indeterminate and
    not S.Control('gain').ZoomButtons and (S.Control('caption').Tooltip='') and (S.Control('link').Href='literal data') and
    (S.Control('link').Tooltip='local information'),'typed setters');
  Before:=S.Revision;Fail:=False;
  try R.SetValue('gain',Low(Integer)+1) except on ERuneRibbonError do Fail:=True end;
  Check(Fail,'off-lattice owner value allowed'); Fail:=False;
  try R.SetSliderRange('gain',7,6,0,9) except on ERuneRibbonError do Fail:=True end;
  Check(Fail,'invalid range accepted');Fail:=False;
  try R.SetHref('link','') except on ERuneRibbonError do Fail:=True end;
  Check(Fail,'empty hyperlink accepted');Fail:=False;
  try R.SetValue('caption',0) except on ERuneRibbonError do Fail:=True end;
  Check(Fail,'passive label accepted numeric mutation');S:=R.ReadState;
  Check((S.Revision=Before) and (S.Control('gain').Value=Low(Integer)) and (Calls=0),'partial failure or echo');
end;
procedure Main;
var H:PRuneHost; R:TRuneRibbon; O:TObserver; Calls:Integer;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved:TFPUExceptionMask;{$ENDIF}
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved:=EnterRuneFpcFloatScope;try{$ENDIF}
  Calls:=0; H:=rune_host_create(@WireEvent,@Calls);Check(H<>nil,'null native host');
  try
    TRuneRibbon.PrepareStandalone(H,'r'); R:=TRuneRibbon.Create(H,'r');
    try O:=TObserver.Create;
      try
        Routes(R,O);
        if ParamCount=0 then Integration(R,O,Calls)
        else Check((ParamCount=1) and (ParamStr(1)='--routes-only'),'Unknown arguments');
      finally O.Free end;
    finally R.Free end;
  finally rune_host_destroy(H) end;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}finally LeaveRuneFpcFloatScope(Saved) end;{$ENDIF}
end;
begin
  try Main;Writeln('PASS: Ribbon typed contract')
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);ExitCode:=1 end end;
end.
