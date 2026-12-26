// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonSearchProtocolTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneErrors,RuneRibbon,RuneRibbonSources,RuneBindingJson,RuneHostController;
type
  TNeutralProvider=class(TRuneRibbonSearchSourceProvider)
  public
    LocalCalls:Integer;
    Last:TRuneRibbonSourceSearchLocal;
    procedure SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);override;
  end;
var Passed:Integer;
procedure Check(OK:Boolean;const Reason:string);
begin if not OK then raise Exception.Create('FAIL '+Reason);Inc(Passed);Writeln('PASS ',Reason) end;
procedure TNeutralProvider.SearchLocal(Source:TComponent;const Change:TRuneRibbonSourceSearchLocal);
begin if Source=nil then raise Exception.Create('missing synthetic source');Inc(LocalCalls);Last:=Change end;
function Payload(const Tag,Phase,Callback,State,Value,Revision,Sequence:string):string;
begin
  Result:='{"kind":"searchBox","id":"q","tag":'+Tag+',"callback":"'+Callback+'","phase":"'+Phase+'",'+
    '"generation":7,"revision":'+Revision+',"search_occurrence":17,"search_local_sequence":'+Sequence+','+
    '"search_text":"'+Value+'","search_value_state":"'+State+'","previous_search_text":"seed","previous_search_value_state":"text"}'
end;
procedure Run;
var P:TNeutralProvider;Source:TComponent;C,C0:TRuneRibbonSourceSearchLocal;S:TRuneRibbonSnapshot;
  V:TRuneRibbonSearchValue;O:TRuneRibbonSourceSearchOffer;R:TRuneRibbonSourceSearchReadback;
  D:TRuneRibbonModelDelta;J:TRuneBindingJson;Root,Node:TRuneJsonValue;Bad:Boolean;
  function Decode(const Raw:string;out X:TRuneRibbonSourceSearchLocal):Boolean;
  begin Result:=RuneRibbonSearchLocalDecode('ribbon_search_draft',Raw,X) end;
  procedure IfCurrent(const X:TRuneRibbonSourceSearchLocal);
  begin if RuneRibbonSearchLocalMatches(X,S)then P.SearchLocal(Source,X) end;
begin
  V:=TRuneRibbonSearchValue.Make(rsvText,'');Check((V.Kind=rsvText)and(V.Text=''),'explicit empty text distinct');
  V:=TRuneRibbonSearchValue.Make(rsvNull,'');Check(V.Kind=rsvNull,'explicit null distinct');
  V:=TRuneRibbonSearchValue.Make(rsvUnset,'');Check(V.Kind=rsvUnset,'explicit unset distinct');
  Bad:=False;try V:=TRuneRibbonSearchValue.Make(rsvNull,'x')except on ERuneError do Bad:=True end;Check(Bad,'nonempty null rejected');
  Bad:=False;try V:=TRuneRibbonSearchValue.Make(rsvText,#10)except on ERuneError do Bad:=True end;Check(Bad,'inline control rejected');
  Bad:=False;try V:=TRuneRibbonSearchValue.Make(rsvText,StringOfChar('x',4097))except on ERuneError do Bad:=True end;Check(Bad,'scalar cap checked');
  Check(Decode(Payload('""','draft','Draft','text','back','4','1'),C)and(C.Tag='')and(C.SourceToken=0)and
    (C.Occurrence=17)and(C.Sequence=1)and(C.Value.Text='back'),'untagged local carries no granted source token');
  Check(Decode(Payload('null','draft','Draft','text','back','4','2'),C)and(C.Tag=''),'only optional nullable tag accepts null');
  Check(Decode(Payload('"owner"','draft','Draft','text','back','4','3'),C)and(C.Tag='owner'),'exact string tag retained');
  Check(not Decode(Payload('42','draft','Draft','text','back','4','4'),C),'invalid tag type fails closed');
  Check(not Decode(Payload('""','draft','Draft','null','','4','4'),C),'draft cannot impersonate clear');
  Check(not Decode(Payload('""','draft','Draft','text','back','4','0'),C),'zero local sequence denied');
  Check(not Decode(Copy(Payload('""','draft','Draft','text','back','4','4'),1,12),C),'malformed local payload fails closed');
  Check(not Decode(StringReplace(Payload('""','draft','Draft','text','back','4','4'),'"kind":','"source_receipt":{},"kind":',[rfReplaceAll]),C),'local event cannot carry a source receipt');
  Check(Decode(Payload('""','draft','Draft','text','seed','4','5'),C),'actual return to owner baseline remains explicit local event');
  C.SourceToken:=9;C0:=C;
  S:=Default(TRuneRibbonSnapshot);S.Generation:=7;S.Revision:=4;SetLength(S.Controls,1);
  S.Controls[0].Id:='q';S.Controls[0].Kind:='searchBox';S.Controls[0].HasSearch:=True;S.Controls[0].Visible:=True;S.Controls[0].Enabled:=True;
  S.Controls[0].SearchState.Value:=TRuneRibbonSearchValue.Make(rsvText,'seed');S.Controls[0].SearchState.OnDraft:='Draft';
  S.Controls[0].SearchState.OnClear:='Clear';S.Controls[0].SearchState.OnSubmit:='Submit';S.Controls[0].SearchState.Composite:=True;
  P:=TNeutralProvider.Create(nil);Source:=TComponent.Create(nil);
  try
    IfCurrent(C);Check((P.LocalCalls=1)and(P.Last.Value.Text='seed'),'exact current local state reaches presentation owner once');
    S.Revision:=5;IfCurrent(C);Check(P.LocalCalls=1,'same-generation newer model denies old deferred draft');
    S.Revision:=4;S.Controls[0].SearchState.OnDraft:='Alien';IfCurrent(C);Check(P.LocalCalls=1,'changed callback cannot borrow old presentation event');
    S.Controls[0].SearchState.OnDraft:='Draft';S.Controls[0].SearchState.Value:=TRuneRibbonSearchValue.Make(rsvText,'different');IfCurrent(C);
    Check(P.LocalCalls=1,'different authoritative previous search value denies local event');
    S.Controls[0].SearchState.Value:=TRuneRibbonSearchValue.Make(rsvText,'seed');S.Controls[0].Enabled:=False;IfCurrent(C);
    Check(P.LocalCalls=1,'disabled source denies local event');S.Controls[0].Enabled:=True;S.Controls[0].Visible:=False;IfCurrent(C);
    Check(P.LocalCalls=1,'hidden source denies local event');S.Controls[0].Visible:=True;S.Generation:=8;IfCurrent(C);
    Check(P.LocalCalls=1,'reimport generation denies old local event');S.Generation:=7;
    Check(RuneRibbonSearchLocalDecode('ribbon_search_clear',Payload('""','clear','Clear','null','','4','6'),C),'typed clear local event');C.SourceToken:=9;IfCurrent(C);
    Check((P.LocalCalls=2)and(P.Last.Value.Kind=rsvNull),'exact current clear Null reaches presentation owner');
    S.Controls[0].SearchState.Composite:=False;IfCurrent(C);Check(P.LocalCalls=2,'editor-only source has no clear callback authority');
    O:=Default(TRuneRibbonSourceSearchOffer);Check(not P.SearchEligible(Source,O)and(P.DeliverSearch(Source,O,R)=rsoDeclined)and(P.LocalCalls=2),'search provider defaults deny all submission business');
    D:=Default(TRuneRibbonModelDelta);D.Fields:=[rmfControls];SetLength(D.Controls,1);D.Controls[0].Id:='q';D.Controls[0].Delta.Fields:=[rrSearch];
    D.Controls[0].Delta.SearchDelta:=TRuneRibbonSearchDelta.SetValue(TRuneRibbonSearchValue.Make(rsvNull,''));
    J:=TRuneBindingJson.Create(RuneRibbonVersionedModelPatch(D,C0.Version));
    try Root:=J.Root;Node:=Root.Field('controls').Child(0).Field('search_box');
      Check((RuneBindingUInt(Root.Field('generation'))=7)and(RuneBindingUInt(Root.Field('revision'))=4)and
        (Node.Field('text').Kind=jkString)and(Node.Field('text').Text='')and(Node.Field('value_state').Text='null'),'typed owner readback JSON carries exact generation/revision and Null')
    finally J.Free end
  finally P.Free;Source.Free end;
end;
begin try Run;Writeln('SEARCH-PROTOCOL-RESULT checks=',Passed);ExitCode:=0
except on E:Exception do begin Writeln('ERROR ',E.ClassName,': ',E.Message);ExitCode:=1 end end end.
