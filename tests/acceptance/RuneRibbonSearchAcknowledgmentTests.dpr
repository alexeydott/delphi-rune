// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonSearchAcknowledgmentTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneBridge,RuneErrors,RuneRibbon,RuneEmbedded,RuneHostController,RuneRibbonSources,RuneOwnerEditors;
type
  TProvider=class(TRuneRibbonSearchSourceProvider)
  public
    Locals:Integer;
    procedure SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);override;
  end;
  TTransport=class(TComponent)
  public
    Captures:Integer;
    procedure Post(Sender:TObject);
    function Capture(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean;
    function Current(Token:UInt64;const Witness:TRuneAppliedRibbonMask):Boolean;
  end;
  TEditorProvider=class(TRuneOwnerEditorProvider)
  public
    Calls:Integer;
    function EditorEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;override;
    function DeliverEditor(Source:TComponent;const Offer:TRuneOwnerEditorOffer;out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;override;
  end;
  TEditorTransport=class(TComponent)
  public
    Captures:Integer;
    procedure Post(Sender:TObject);
    function Capture(out Witness:TRuneOwnerEditorNativeWitness):Boolean;
    function Current(const Witness:TRuneOwnerEditorNativeWitness):Boolean;
  end;
function TEditorProvider.EditorEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;
begin Inc(Calls);Result:=False end;
function TEditorProvider.DeliverEditor(Source:TComponent;const Offer:TRuneOwnerEditorOffer;out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;
begin Inc(Calls);Group:=Default(TRuneOwnerEditorGroup);Result:=reoKnownNoEffect end;
procedure TEditorTransport.Post(Sender:TObject);
begin raise Exception.Create('No editor source work expected')end;
function TEditorTransport.Capture(out Witness:TRuneOwnerEditorNativeWitness):Boolean;
begin Inc(Captures);Witness:=Default(TRuneOwnerEditorNativeWitness);Result:=False end;
function TEditorTransport.Current(const Witness:TRuneOwnerEditorNativeWitness):Boolean;
begin Result:=False end;
procedure TProvider.SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);
begin Inc(Locals)end;
procedure TTransport.Post(Sender:TObject);
begin raise Exception.Create('No source work expected')end;
function TTransport.Capture(out Token:UInt64;out Witness:TRuneAppliedRibbonMask):Boolean;
begin Inc(Captures);Token:=0;Witness:=Default(TRuneAppliedRibbonMask);Result:=False end;
function TTransport.Current(Token:UInt64;const Witness:TRuneAppliedRibbonMask):Boolean;
begin Result:=False end;
var N:Integer;Path,Err:string;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create(LabelText);Inc(N);Writeln('PASS ',LabelText)end;
procedure ProbePure;
var A:TRuneRibbonSearchAck;X,Y:UInt64;
begin
  A:=Default(TRuneRibbonSearchAck);
  Check(A.Acknowledged(0)and not A.Acknowledged(11),'initial exact pristine owner');
  X:=A.Observe(10);Check((X<>0)and not A.Acknowledged(0),'raw ingress before permission blocks handoff');
  Check(A.Observe(10)=0,'duplicate raw sequence never reopens');
  A.Complete(X,10);Check(not A.Acknowledged(0)and A.Acknowledged(10),'owner exact current acknowledged sequence');
  Y:=A.Observe(11);A.Complete(X,10);Check((Y>X)and not A.Acknowledged(10),'new raw event retires prior callback');
  A.Complete(Y,11);Check(A.Acknowledged(11),'current callback plus owner receipt');
  A.RetireDraft;Check(not A.Acknowledged(11),'deactivation retires uncommitted acknowledged draft');
  A.Complete(Y,11);Check(not A.Acknowledged(11),'old completion cannot repair retired epoch');
  X:=A.Observe(12);A.Complete(X,12);Check(A.Acknowledged(12),'new exact local callback may establish current draft');
  A.Unknown;A.Commit(X);Check(not A.Acknowledged(12),'malformed or uncertain ingress cannot be covered by old Submit');
  X:=A.Observation;A.Commit(X);Check(A.Acknowledged(12),'same observation successful authoritative publication');
  A.RetireDraft;Check(A.Acknowledged(12),'committed model baseline is not unsent local draft');
  X:=A.Observe(13);Y:=A.Observe(14);A.Commit(X);Check((Y>X)and not A.Acknowledged(13),'older successful publish cannot settle newer raw occurrence');
  A.Complete(Y,14);Check(A.Acknowledged(14),'current latest completed and owner exact');
  A:=Default(TRuneRibbonSearchAck);Check(A.Acknowledged(0)and not A.Acknowledged(14),'new registration no old owner sequence reuse');
end;
procedure Probe(ControllerTerminal:Boolean);
const Tree='{"kind":"form","name":"Root","w":900,"h":142,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":900,"h":142}]}';
  Face='<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Search"><searchBox id="q" label="Search" presentation="editorOnly" text="seed" onDraft="Draft" onSubmit="Submit"/></group></tab></tabs></ribbon></customUI>';
var H:TRuneHostController;P:TProvider;T:TTransport;S:TComponent;A:TRuneRibbonSources;R:TRuneRibbonSnapshot;
begin
  H:=nil;P:=nil;T:=nil;S:=nil;
  try
    H:=TRuneHostController.Create(nil);P:=TProvider.Create(nil);T:=TTransport.Create(nil);S:=TComponent.Create(nil);
    H.LoadTree(Tree);H.Ribbon('Ribbon').LoadXml(Face);R:=H.Ribbon('Ribbon').ReadState;
    A:=H.RibbonSources('Ribbon',P);A.AttachTransport(T,T.Post,T.Capture,T.Current);A.RegisterSearchAt(R.Generation,'q',S,101);
    Check(A.SearchDraftAcknowledged(R.Generation,'q',S,P,101,0),'actual exact pristine registration');
    if ControllerTerminal then begin H.Destroying;Check(csDestroying in H.ComponentState,'actual controller terminal mark') end
    else begin A.Destroying;Check(csDestroying in A.ComponentState,'actual dispatcher terminal mark') end;
    Check(not(csDestroying in P.ComponentState)and not(csDestroying in S.ComponentState)and not(csDestroying in T.ComponentState),'external exact weak endpoints still live');
    Check(not A.SearchDraftAcknowledged(R.Generation,'q',S,P,101,0),'terminal metadata cannot serve handoff')
  finally H.Free;T.Free;S.Free;P.Free end
end;
procedure ProbeIngress;
const Tree='{"kind":"form","name":"Root","w":900,"h":142,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":900,"h":142}]}';
  Face='<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Search"><searchBox id="q" label="Search" presentation="editorOnly" text="seed" onDraft="Draft" onSubmit="Submit"/></group></tab></tabs></ribbon></customUI>';
var H:TRuneHostController;P:TProvider;T:TTransport;S:TComponent;A:TRuneRibbonSources;R:TRuneRibbonSnapshot;
  function Payload(Generation,Sequence:UInt64;const Callback:string):string;
  begin Result:='{"kind":"searchBox","phase":"draft","id":"q","callback":"'+Callback+'","tag":"",'+
    '"generation":'+UIntToStr(Generation)+',"revision":'+UIntToStr(R.Revision)+
    ',"search_occurrence":77,"search_local_sequence":'+UIntToStr(Sequence)+
    ',"search_text":"draft","search_value_state":"text","previous_search_text":"seed","previous_search_value_state":"text"}' end;
  function Known(OwnerSeq:UInt64):Boolean;
  begin Result:=A.SearchDraftAcknowledged(R.Generation,'q',S,P,101,OwnerSeq)end;
begin
  H:=nil;P:=nil;T:=nil;S:=nil;
  try
    H:=TRuneHostController.Create(nil);P:=TProvider.Create(nil);T:=TTransport.Create(nil);S:=TComponent.Create(nil);
    H.LoadTree(Tree);H.Ribbon('Ribbon').LoadXml(Face);R:=H.Ribbon('Ribbon').ReadState;
    A:=H.RibbonSources('Ribbon',P);A.AttachTransport(T,T.Post,T.Capture,T.Current);A.RegisterSearchAt(R.Generation,'q',S,101);
    Check(Known(0),'ingress initial pristine actual native registration');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation+1,10,'Draft'));
    Check(Known(0)and(T.Captures=0),'synthetic foreign generation does not touch current handoff');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,10,'Draft'));
    Check(not Known(0)and(T.Captures=1)and(P.Locals=0),'synthetic current ingress observed before native capture veto');
    Check(not Known(10),'owner sequence alone cannot acknowledge denied local ingress');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,10,'Draft'));
    Check((T.Captures=1)and not Known(10),'same raw sequence no replay or false ack');
    A.RetireSearchDraftAcknowledgments;
    Check(not Known(10),'scope retirement preserves unknown handoff');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,11,'Draft'));
    Check((T.Captures=2)and(P.Locals=0)and not Known(11),'new exact observed ingress still native denied');
    A.UnregisterSearch('q');Check(not Known(0),'unregistered route cannot handoff');
    A.RegisterSearchAt(R.Generation,'q',S,101);
    Check(not Known(0),'same native generation registration cannot claim pristine after retirement');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,11,'Draft'));
    Check((T.Captures=2)and not Known(11),'same-generation retired raw sequence replay cannot reach native capture');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,12,'Draft'));
    Check((T.Captures=3)and(P.Locals=0)and not Known(12),'genuinely newer ingress reaches native veto but cannot reauthorize');
    A.DetachTransport(T);A.AttachTransport(T,T.Post,T.Capture,T.Current);
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,13,'Draft'));
    Check((T.Captures=3)and not Known(13),'current raw ingress retires even when exact old transport no longer current');
    A.UnregisterSearch('q');A.RegisterSearchAt(R.Generation,'q',S,101);
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,13,'Draft'));
    Check((T.Captures=3)and not Known(13),'transport-denied sequence cannot replay after same-generation re-registration');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,14,'Draft'));
    Check((T.Captures=4)and(P.Locals=0)and not Known(14),'newer after transport retirement reaches native veto without handoff');
    H.Ribbon('Ribbon').LoadXml(Face);R:=H.Ribbon('Ribbon').ReadState;A.RegisterSearchAt(R.Generation,'q',S,101);
    Check(Known(0),'actual fresh native document generation admits fresh owner baseline');
    A.CaptureSearchLocal('ribbon_search_draft',Payload(R.Generation,15,'Wrong'));
    Check(not Known(0)and(T.Captures=4)and(P.Locals=0),'current mismatched symbolic callback unknown without native capture');
  finally H.Free;T.Free;S.Free;P.Free end
end;
// Raw payload below exercises only wrapper-mode denial, never a real gesture.
procedure ProbeEditorModeIsolation;
const Tree='{"kind":"form","name":"Root","w":100,"h":100,"children":[]}';
var H:TRuneHostController;E:TEditorProvider;T:TEditorTransport;P:TProvider;S:TComponent;
  A:TRuneRibbonSources;Denied:Boolean;
begin
  H:=nil;E:=nil;T:=nil;P:=nil;S:=nil;
  try
    H:=TRuneHostController.Create(nil);E:=TEditorProvider.Create(nil);
    T:=TEditorTransport.Create(nil);P:=TProvider.Create(nil);S:=TComponent.Create(nil);
    H.LoadTree(Tree);A:=H.OwnerEditorSources('Root',E);
    A.AttachEditorTransport(T,T.Post,T.Capture,T.Current);
    Check((A.EditorProvider=E)and(A.Provider=nil),'actual ordinary editor dispatcher distinct provider');
    A.CaptureSearchLocal('ribbon_search_draft','{"kind":"searchBox","phase":"draft"}');
    A.RetireSearchDraftAcknowledgments;
    Check(not A.SearchDraftAcknowledged(1,'q',S,P,101,0)and(T.Captures=0)and(E.Calls=0)and
      (P.Locals=0)and not A.Active and not A.HasFinishDebt,'synthetic Search ingress on editor dispatcher is inert');
    Denied:=False;
    try A.RegisterSearchAt(1,'q',S,101)except on ERuneError do Denied:=True end;
    Check(Denied and(A.EditorProvider=E)and(E.Calls=0),'editor dispatcher denies Search registration');
  finally H.Free;T.Free;S.Free;P.Free;E.Free end
end;
begin
  if ParamCount<>1 then Halt(2);Path:=ParamStr(1);
  if(Path='')or not FileExists(Path)then Halt(2);
{$IFDEF MSWINDOWS}
  if(ExtractFileDrive(Path)='')or not SameText(ExpandFileName(Path),Path)then Halt(2);
  if not TryLoadRuneBridge(Path,Err)or not SameText(ExpandFileName(RuneBridgeLoadedPath),Path)then Halt(2);
{$ELSE}
  if(Path[1]<>'/')or(ExpandFileName(Path)<>Path)then Halt(2);
  if not TryLoadRuneBridge(Path,Err)or(ExpandFileName(RuneBridgeLoadedPath)<>Path)then Halt(2);
{$ENDIF}
  Writeln('EXACT MODULE ',RuneBridgeLoadedPath);ProbePure;Probe(True);Probe(False);ProbeIngress;ProbeEditorModeIsolation;Writeln('PASS ',N,' TOTAL SEARCH ACK CHECKS')
end.
