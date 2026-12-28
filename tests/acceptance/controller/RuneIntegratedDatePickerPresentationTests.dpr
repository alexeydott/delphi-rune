// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedDatePickerPresentationTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel;
var Count:Integer;H,Current,Large:TRuneHeaderSnapshot;P,Other:TRuneIntegratedFilterProfile;
 D,Q:TRuneIntegratedDatePickerPresentation;X:TRuneIntegratedFilterHeaderProjection;J,S:string;K:TRuneTableKey;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name) end;
function InvalidPicker(const V:TRuneIntegratedDatePickerPresentation):Boolean;
begin Result:=False;try V.Validate except on ERuneHeaderError do Result:=True;on ERuneProtocolError do Result:=True end end;
function InvalidProfile(const F:TRuneIntegratedFilterProfile;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=False;try F.ValidateFor(State) except on ERuneHeaderError do Result:=True;on ERuneProtocolError do Result:=True end end;
function InvalidHeader(const V:string):Boolean;
var R:TRuneIntegratedFilterHeaderProjection;
begin Result:=False;try R:=ReadRuneIntegratedB1Header(V);if Length(R.Columns)=0 then Exit(False) except on ERuneHeaderError do Result:=True;on ERuneProtocolError do Result:=True end end;
function InvalidProjectedHeader(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):Boolean;
var V:string;
begin Result:=False;try V:=RuneIntegratedB1HeaderJson(State,Profile);if V='' then Exit(False) except on ERuneHeaderError do Result:=True;on ERuneProtocolError do Result:=True end end;
function Allowed(const State:TRuneHeaderSnapshot;const F:TRuneIntegratedFilterProfile;const Action:TRuneHeaderAction):Boolean;
begin try ValidateRuneIntegratedFilterAction(Action,State,F);Result:=True except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end end;
function MakeAction(OperatorKind:TRuneHeaderOperator;const ISO:string):TRuneHeaderAction;
begin Result:=Default(TRuneHeaderAction);Result.Kind:=rhaApplyFilter;Result.Column:=K;Result.Criterion.Column:=K;Result.Criterion.OperatorKind:=OperatorKind;
 if not (OperatorKind in [rhoBlanks,rhoNonBlanks]) then begin SetLength(Result.Criterion.Values,1);if ISO='' then Result.Criterion.Values[0]:=TRuneHeaderScalar.Null else Result.Criterion.Values[0]:=TRuneHeaderScalar.Date(ISO) end
end;
function ClearAction:TRuneHeaderAction;
begin Result:=Default(TRuneHeaderAction);Result.Kind:=rhaClearFilter;Result.Column:=K end;
function Committed(const Initial:TRuneHeaderSnapshot;const Action:TRuneHeaderAction):TRuneHeaderSnapshot;
begin Result:=Initial.Clone;Result.Columns[0].FilterActive:=True;Result.Columns[0].FilterSummary:='owner exact';SetLength(Result.Criteria,1);Result.Criteria[0]:=Action.Criterion.Clone end;
function Swap(const Text,Old,New:string):string;
begin if Pos(Old,Text)=0 then raise Exception.Create('missing fixture replacement '+Old);Result:=StringReplace(Text,Old,New,[]) end;
function MakeLargeHeader(const Initial:TRuneHeaderSnapshot):TRuneHeaderSnapshot;
var I:Integer;
begin
 Result:=Initial.Clone;SetLength(Result.Columns,RuneHeaderMaxColumns);
 for I:=0 to High(Result.Columns) do begin
  if I>0 then begin
   Result.Columns[I].Key:=TRuneTableKey.Signed(I);Result.Columns[I].MinWidth:=28;Result.Columns[I].MaxWidth:=4096;
   Result.Columns[I].EffectiveWidth:=120;Result.Columns[I].EntryMode:=rheExplicit
  end;
  Result.Columns[I].Caption:=string(StringOfChar('x',RuneHeaderMaxText))
 end;
 Result.Validate
end;
procedure MakeBaseline;
begin
 K:=TRuneTableKey.Text('civil-date');H:=Default(TRuneHeaderSnapshot);P:=Default(TRuneIntegratedFilterProfile);
 H.Stamp.Source:=1;H.Stamp.Columns:=1;H.Stamp.Filters:=1;H.Stamp.Order:=1;H.Stamp.Choices:=1;H.SourceTotal:=3;H.AllowZeroVisible:=True;
 SetLength(H.Columns,1);SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=K;
 H.Columns[0].Key:=K;H.Columns[0].Caption:='Service date';H.Columns[0].Visible:=True;H.Columns[0].Eligible:=True;
 H.Columns[0].Capabilities:=[rhcFilter];H.Columns[0].Operators:=[rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual,rhoBlanks,rhoNonBlanks];
 H.Columns[0].ValueKinds:=[rhsDate,rhsNull];H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=120;H.Columns[0].EntryMode:=rheExplicit;
 P.Enabled:=True;SetLength(P.Columns,1);P.Columns[0].Column:=K;P.Columns[0].ClearAllowed:=True;P.Columns[0].HasPolicy:=True;
 P.Columns[0].Policy.Editor:=rifeDate;P.Columns[0].Policy.Operators:=H.Columns[0].Operators;P.Columns[0].Policy.ValueKinds:=H.Columns[0].ValueKinds;
 P.Columns[0].Policy.EntryMode:=rheExplicit;P.Columns[0].Policy.EmptyPolicy:=rifepReject;H.Validate;P.ValidateFor(H)
end;
begin
 Count:=0;MakeBaseline;
 D:=Default(TRuneIntegratedDatePickerPresentation);D.Validate;
 Check(not D.CanSelect('2026-12-27') and not D.TodaySelectable,'absent date picker has no authority');
 Q:=D;Q.ShowToday:=True;Check(InvalidPicker(Q),'absent picker payload rejected');
 D.Present:=True;D.ShowToday:=True;D.LocaleTag:='ru-RU';D.MinISO:='2024-02-29';D.MaxISO:='2026-12-31';D.Validate;
 Check(D.CanSelect('2024-02-29') and D.CanSelect('2026-12-31') and not D.TodaySelectable,'inclusive date bounds and no invented today');
 D.TodayISO:='2026-12-27';Check(D.TodaySelectable,'explicit owner today inside bounds');
 Q:=D;Q.TodayISO:='2027-01-01';Check(not Q.TodaySelectable,'owner today outside bounds disabled');
 Q:=D;Q.ShowToday:=False;Check(not Q.TodaySelectable,'hidden today not selectable');
 Check(not D.CanSelect('2024-02-28') and not D.CanSelect('2027-01-01') and not D.CanSelect('') and not D.CanSelect('2025-02-29'),'out of bounds empty and invalid date rejected');
 Q:=D;Q.MinISO:='2027-01-01';Check(InvalidPicker(Q),'reversed bounds rejected');
 Q:=D;Q.TodayISO:='2026-2-07';Check(InvalidPicker(Q),'noncanonical today rejected');
 Q:=D;Q.LocaleTag:='zh-Hant-TW';Q.Validate;Check(Q.CanSelect('2026-12-27'),'valid locale subtags');
 Q:=D;Q.LocaleTag:='zz-ZZ';Q.Validate;Check(Q.CanSelect('2026-12-27'),'unknown bounded locale accepted for resolver fallback');
 Q:=D;Q.LocaleTag:='r-RU';Check(InvalidPicker(Q),'short first locale tag rejected');
 Q:=D;Q.LocaleTag:='ru--RU';Check(InvalidPicker(Q),'empty locale subtag rejected');
 Q:=D;Q.LocaleTag:='ru-RU-';Check(InvalidPicker(Q),'trailing locale separator rejected');
 Q:=D;Q.LocaleTag:='12-RU';Check(InvalidPicker(Q),'numeric first locale tag rejected');
 Q:=D;Q.LocaleTag:='ru/ru';Check(InvalidPicker(Q),'path-like locale rejected');
 Q:=D;Q.LocaleTag:='ru-123456789';Check(InvalidPicker(Q),'oversize locale subtag rejected');
 S:=RuneIntegratedB1HeaderJson(H,P);X:=ReadRuneIntegratedB1Header(S);
 Check((Pos('date_picker',S)=0) and not X.Columns[0].DatePickerAvailable and Allowed(H,P,MakeAction(rhoBlanks,'')),'old B1 no-picker exact default and blank action');
 Check(Allowed(H,P,MakeAction(rhoEqual,'')),'old B1 explicit null action unchanged');
 P.Columns[0].DatePicker:=D;P.ValidateFor(H);J:=RuneIntegratedB1HeaderJson(H,P);X:=ReadRuneIntegratedB1Header(J);
 Check((Pos('"date_picker":',J)>0) and X.Columns[0].Profile.DatePicker.Matches(D) and X.Columns[0].DatePickerAvailable and RuneIntegratedB1HeaderReadbackMatches(J,H,P),'date picker strict wire roundtrip');
 Q:=D;Q.MinISO:='';Q.MaxISO:='';Q.TodayISO:='';Q.LocaleTag:='';Other:=P.Clone;Other.Columns[0].DatePicker:=Q;S:=RuneIntegratedB1HeaderJson(H,Other);X:=ReadRuneIntegratedB1Header(S);
 Check((Pos('"date_picker":{"show_today":true}',S)>0) and (Pos('"today":',S)=0) and not X.Columns[0].Profile.DatePicker.TodaySelectable,'optional wire fields omitted no today invented');
 Check(InvalidHeader(Swap(J,'"date_picker":{','"date_picker":null,"discarded":{')),'explicit null picker rejected');
 Check(InvalidHeader(Swap(J,'"locale":"ru-RU"','"locale":null')),'explicit null locale rejected');
 Check(InvalidHeader(Swap(J,'"locale":"ru-RU"','"locale":""')),'explicit empty locale rejected');
 Check(InvalidHeader(Swap(J,'"show_today":true,','')),'required show today rejected if absent');
 Check(InvalidHeader(Swap(J,'"show_today":true','"show_today":true,"unknown":false')),'unknown picker field rejected');
 Check(InvalidHeader(Swap(J,'"min":"2024-02-29"','"min":"2027-01-01"')),'wire reversed bounds rejected');
 Other:=P.Clone;Other.Columns[0].HasPolicy:=False;Other.Columns[0].Policy:=Default(TRuneIntegratedFilterPolicy);
 Check(InvalidProfile(Other,H),'picker without owner date policy rejected');
 Current:=H.Clone;Current.Columns[0].Operators:=[rhoEqual];Current.Columns[0].ValueKinds:=[rhsText];
 Other:=P.Clone;Other.Columns[0].Policy.Editor:=rifeText;Other.Columns[0].Policy.Operators:=[rhoEqual];Other.Columns[0].Policy.ValueKinds:=[rhsText];
 Check(InvalidProfile(Other,Current),'picker on owner text policy rejected');
 Current:=H.Clone;Current.Columns[0].Operators:=[rhoBlanks];Current.Columns[0].ValueKinds:=[rhsDate];
 Other:=P.Clone;Other.Columns[0].Policy.Operators:=[rhoBlanks];Other.Columns[0].Policy.ValueKinds:=[rhsDate];
 Check(InvalidProfile(Other,Current),'picker without date comparison operator rejected');
 Other:=P.Clone;Other.Columns[0].DatePicker.LocaleTag:='en-US';
 Check(not RuneIntegratedB1HeaderReadbackMatches(J,H,Other),'changed exact picker metadata rejects prior readback');
 Current:=H.Clone;Current.Columns[0].EntryMode:=rheOwnerDelayed;Current.Columns[0].DelayMs:=200;
 Other:=P.Clone;Other.Columns[0].Policy.EntryMode:=rheOwnerDelayed;Other.Columns[0].Policy.DelayMs:=200;Other.ValidateFor(Current);
 Check(Allowed(Current,Other,MakeAction(rhoEqual,'2026-12-27')),'explicit calendar action admitted under owner delayed typing policy');
 Current:=H.Clone;Current.Columns[0].EntryMode:=rheImmediate;Other:=P.Clone;Other.Columns[0].Policy.EntryMode:=rheImmediate;Other.ValidateFor(Current);
 Check(Allowed(Current,Other,MakeAction(rhoEqual,'2026-12-27')),'explicit calendar action admitted under immediate typing policy');
 Check(Allowed(H,P,MakeAction(rhoEqual,'2024-02-29')) and Allowed(H,P,MakeAction(rhoGreaterEqual,'2026-12-31')),'date candidate valid inclusive bounds');
 Check(not Allowed(H,P,MakeAction(rhoEqual,'2024-02-28')) and not Allowed(H,P,MakeAction(rhoEqual,'2027-01-01')),'new out of bounds date action rejected');
 Check(not Allowed(H,P,MakeAction(rhoEqual,'')) and not Allowed(H,P,MakeAction(rhoBlanks,'')),'picker only date comparison no blank or null apply');
 Current:=Committed(H,MakeAction(rhoEqual,'2023-12-31'));S:=RuneIntegratedB1HeaderJson(Current,P);X:=ReadRuneIntegratedB1Header(S);
 Check(X.Columns[0].DatePickerAvailable and (X.Columns[0].Criterion.Values[0].TextValue='2023-12-31') and RuneIntegratedB1HeaderReadbackMatches(S,Current,P),'old out of bounds date preserved exact and can open');
 Check(not Allowed(Current,P,MakeAction(rhoEqual,'2023-12-31')) and Allowed(Current,P,MakeAction(rhoEqual,'2026-12-27')) and Allowed(Current,P,ClearAction),'old out of bounds never reapplied allowed replacement or clear');
 Current:=Committed(H,MakeAction(rhoEqual,''));X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(Current,P));
 Check(not X.Columns[0].DatePickerAvailable and not Allowed(Current,P,MakeAction(rhoEqual,'2026-12-27')) and Allowed(Current,P,ClearAction),'old committed null exact clear only');
 Current:=Committed(H,MakeAction(rhoBlanks,''));X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(Current,P));
 Check(not X.Columns[0].DatePickerAvailable and not Allowed(Current,P,MakeAction(rhoEqual,'2026-12-27')) and Allowed(Current,P,ClearAction),'old committed blank exact clear only');
 Current:=H.Clone;Current.Columns[0].FilterActive:=True;Current.Columns[0].FilterSummary:='opaque owner';X:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(Current,P));
 Check((X.Columns[0].Kind=rifckOpaque) and not X.Columns[0].DatePickerAvailable and not Allowed(Current,P,MakeAction(rhoEqual,'2026-12-27')) and Allowed(Current,P,ClearAction),'opaque owner criteria remain clear only');
 Current:=H.Clone;Current.Columns[0].Visible:=False;Current.VisibleOrder:=nil;
 Check(not Allowed(Current,P,MakeAction(rhoEqual,'2026-12-27')),'hidden date picker target rejected');
 Check(not Allowed(H,P,ClearAction),'clear absent denied');
 Large:=MakeLargeHeader(H);Other:=P.Clone;Other.Columns[0].DatePicker:=Default(TRuneIntegratedDatePickerPresentation);
 S:=RuneIntegratedB1HeaderJson(Large,Other);
 Check((Pos('date_picker',S)=0) and RuneIntegratedB1HeaderReadbackMatches(S,Large,Other),'old exact projected text limit remains valid');
 Check(InvalidProjectedHeader(Large,P),'new picker text units over aggregate rejected before writer');
 Large.Columns[0].Caption:=Copy(Large.Columns[0].Caption,1,RuneHeaderMaxText-Length(D.LocaleTag)-Length(D.MinISO)-Length(D.MaxISO)-Length(D.TodayISO));
 S:=RuneIntegratedB1HeaderJson(Large,P);
 Check(RuneIntegratedB1HeaderReadbackMatches(S,Large,P),'picker metadata exact aggregate limit producer reader agree');
 WriteLn('PASS integrated date picker presentation checks=',Count)
end.
