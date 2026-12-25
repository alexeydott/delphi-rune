// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonDateWireTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneBridge,RuneControls,RuneRibbonDates,RuneRibbon,RuneErrors;
const Prefix='{"id":"day","kind":"dateField","tag":null,"callback":"SetDay","on_change":"SetDay","generation":9007199254740993,"revision":1,';
  Commit=Prefix+'"phase":"commit","date_value":"2024-02-29","date_intent":"typed","date_changed":false}';
  Proposal=Prefix+'"phase":"request","date_value":"2024-02-29","date_intent":"calendar","candidate_differs":false,"previous_date_value":"2024-02-29","source_receipt":{"receiver":1,"serial":2,"kind":"date"}}';
type
  TProbe=class
    Calls:Integer;
    Last:TRuneRibbonEvent;
    procedure Event(const E:TRuneRibbonEvent);
  end;
var D:TRuneRibbonDateDelta;S:TRuneRibbonDateState;C:TRuneRibbonDateChange;Checks:Integer;Raised:Boolean;
  Probe:TProbe;Ribbon:TRuneRibbon;J,K:string;
procedure TProbe.Event(const E:TRuneRibbonEvent);
begin Inc(Calls);Last:=E end;
procedure Need(B:Boolean;const Name:string);
begin if not B then raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});Inc(Checks) end;
function ReplaceOnce(const S,A,B:string):string;
var I:Integer;
begin
 I:=Pos(A,S);if I=0 then raise Exception.Create('test replacement missing');
 Result:=Copy(S,1,I-1)+B+Copy(S,I+Length(A),MaxInt)
end;
procedure Bad(const J:string;SourceOwned:Boolean);
begin
 try if SourceOwned then C:=ReadRuneRibbonDateProposal(J) else C:=ReadRuneRibbonDateCommit(J)
 except on ERuneError do begin Inc(Checks);Exit end end;
 raise Exception.Create('invalid date wire accepted')
end;
procedure BadRoute(const Kind,Payload:string);
begin
 try Ribbon.HandleEvent('ribbon',Kind,Payload)
 except on ERuneError do begin Inc(Checks);Exit end end;
 raise Exception.Create('invalid DateField wrapper route accepted')
end;
begin
 try
  Need(Ord(rekFont)=4,'existing editor ordinals unchanged');
  Need(Ord(rekDate)=5,'DateField appended');
  D:=TRuneRibbonDateDelta.SetValue(TRuneCivil.Date(2024,2,29));
  Need(RuneRibbonDateDeltaJson(D)='{"value":"2024-02-29"}','exact canonical date');
  D:=TRuneRibbonDateDelta.SetValue(TRuneCivil.Empty);
  Need(RuneRibbonDateDeltaJson(D)='{"value":null}','explicit null');
  D.Fields:=[rdfValue,rdfMinimum,rdfMaximum,rdfToday,rdfLocale,rdfAllowEmpty,rdfReadOnly,rdfShowToday];
  D.Locale:='ru-RU';D.AllowEmpty:=True;D.ReadOnly:=False;D.ShowToday:=True;
  Need(RuneRibbonDateDeltaJson(D)='{"value":null,"min":null,"max":null,"today":null,"locale":"ru-RU","allow_empty":true,"read_only":false,"show_today":true}','all typed fields');
  D.Fields:=[rdfLocale];D.Locale:='';Need(RuneRibbonDateDeltaJson(D)='{"locale":null}','clear locale override');
  D.Locale:='ru_RU';Raised:=False;try D.Validate except on ERuneError do Raised:=True end;Need(Raised,'reject unsupported locale syntax');
  Raised:=False;try D:=TRuneRibbonDateDelta.SetValue(TRuneCivil.DateTime(2024,2,29,12,34,56)) except on ERuneError do Raised:=True end;Need(Raised,'no hidden time transport');
  D:=Default(TRuneRibbonDateDelta);D.Fields:=[rdfMinimum,rdfMaximum];D.Minimum:=TRuneCivil.Date(2025,1,1);D.Maximum:=TRuneCivil.Date(2024,1,1);
  Raised:=False;try D.Validate except on ERuneError do Raised:=True end;Need(Raised,'inverted bounds rejected');
  S:=Default(TRuneRibbonDateState);S.AllowEmpty:=True;S.Locale:='ru-RU';S.ShowToday:=True;S.Validate;Inc(Checks);
  S.Getter:='bad name';Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'getter ASCII space rejected');
  S.Getter:='name'+Char($00A0);Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'getter Unicode whitespace rejected');
  S.Getter:='name'+Char($009F);Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'getter Unicode control rejected');
  S.Getter:='bad/name';Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'getter ASCII punctuation rejected');
  K:=Char($0416)+Char($6C34)+Char($D801)+Char($DC00)+'-_:1.';S.Getter:=K;S.Validate;Inc(Checks);
  S.Getter:=UnicodeString(StringOfChar('a',257));Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'getter byte limit');
  S.Getter:='';
  S.AllowEmpty:=False;Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'null policy');
  S.Value:=TRuneCivil.Date(2024,2,29);S.Minimum:=TRuneCivil.Date(2024,3,1);
  Raised:=False;try S.Validate except on ERuneError do Raised:=True end;Need(Raised,'value outside current bound');
  C:=ReadRuneRibbonDateCommit(Commit);
  Need((C.Intent=rdiTyped) and not C.Changed and not C.HasPrevious and (C.Value.Text='2024-02-29'),'same displayed date explicit native commit');
  C:=ReadRuneRibbonDateProposal(Proposal);
  Need((C.Intent=rdiCalendar) and not C.Changed and C.HasPrevious and (C.Previous.Text=C.Value.Text),'same-day owner proposal separate from accepted state');
  Bad(ReplaceOnce(Commit,'2024-02-29','2024/02/29'),False);
  Bad(ReplaceOnce(Commit,'2024-02-29','2023-02-29'),False);
  Bad(ReplaceOnce(Commit,'"revision":1','"revision":1.0'),False);
  Bad(ReplaceOnce(Commit,'"revision":1','"revision":1,"revision":1'),False);
  Bad(ReplaceOnce(Commit,'"phase":"commit"','"phase":"request"'),False);
  Bad(ReplaceOnce(Commit,'"date_intent":"typed"','"date_intent":"clear"'),False);
  Bad(ReplaceOnce(Commit,'"date_value":"2024-02-29"','"date_value":null'),False);
  Bad(ReplaceOnce(Commit,'"date_changed":false','"date_changed":false,"alien":true'),False);
  Bad(ReplaceOnce(Commit,'"on_change":"SetDay"','"on_change":"Other"'),False);
  Bad(ReplaceOnce(Proposal,'"candidate_differs":false','"candidate_differs":true'),True);
  Bad(ReplaceOnce(Proposal,'"source_receipt":{','"bad_receipt":{'),True);
  Bad(ReplaceOnce(Proposal,'"receiver":1','"receiver":0'),True);
  Bad(ReplaceOnce(Proposal,'"serial":2','"serial":2.0'),True);
  Bad(ReplaceOnce(Proposal,'"kind":"date"','"kind":"search_submit"'),True);
  Bad(ReplaceOnce(Proposal,'"serial":2','"serial":2,"serial":2'),True);
  Bad(ReplaceOnce(Proposal,'"serial":2','"serial":2,"alien":1'),True);
  Bad(ReplaceOnce(Commit,'"id":"day"','"id":"day name"'),False);
  Bad(ReplaceOnce(Commit,'"id":"day"','"id":"day/name"'),False);
  Bad(ReplaceOnce(Commit,'"id":"day"','"id":"day\u0085"'),False);
  J:=ReplaceOnce(Commit,'"id":"day"','"id":"'+K+'"');
  C:=ReadRuneRibbonDateCommit(J);Need(C.Value.Text='2024-02-29','Unicode symbol preflight preserves native identities');
  J:=ReplaceOnce(Commit,'"callback":"SetDay"','"callback":"bad/name"');
  J:=ReplaceOnce(J,'"on_change":"SetDay"','"on_change":"bad/name"');Bad(J,False);
  Bad(Proposal,False);Bad(Commit,True);
  // Real wrapper parser/callback routing, borrowed opaque sentinel never used
  // by any native call. This test must not load a DLL/shared library.
  Probe:=TProbe.Create;
  try
    Ribbon:=TRuneRibbon.Create(PRuneHost(1),'ribbon');
    try
      Ribbon.OnAction:=Probe.Event;Ribbon.OnChange:=Probe.Event;
      Ribbon.OnNavigation:=Probe.Event;Ribbon.OnPreview:=Probe.Event;
      Need(Ribbon.HandleEvent('ribbon','ribbon_change',Commit),'native-local wrapper recognized');
      Need((Probe.Calls=1) and Probe.Last.HasDate and (Probe.Last.DateChange.Intent=rdiTyped) and
        (Probe.Last.Generation=UInt64(9007199254740993)) and (Probe.Last.DateChange.Value.Text='2024-02-29'),'exact typed wrapper callback once');
      Need(Ribbon.HandleEvent('ribbon','ribbon_source_offer',Proposal),'source offer consumed by legacy wrapper');
      Need(Probe.Calls=1,'bare source offer never dispatches or leaks fallback');
      J:=ReplaceOnce(Commit,'"phase":"commit",','');
      BadRoute('ribbon_action',J);BadRoute('ribbon_select_tab',J);BadRoute('ribbon_navigation',Commit);BadRoute('ribbon_preview',Commit);
      Need(Probe.Calls=1,'wrong Date routes never dispatch');
      Need(Ribbon.HandleEvent('ribbon','ribbon_action','{"id":"ordinary","kind":"button","generation":1,"revision":1}'),'existing phase-less ordinary action remains supported');
      Need((Probe.Calls=2) and not Probe.Last.HasDate,'ordinary action unchanged');
    finally Ribbon.Free end
  finally Probe.Free end;
  Need(RuneBridgeLoadedPath='','pure structural test never loaded native bridge');
  Writeln('PASS ',Checks,' typed Ribbon date structural checks; no native DLL or source business')
 except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);Halt(1) end end
end.
