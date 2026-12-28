// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneNativeImeFenceTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneNativeImeFence,RuneEmbedded
 {$IFNDEF FPC},RuneEmbeddedWin{$ENDIF};
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText) end;
procedure Run;
var F:TRuneB1ImeFence;P:TRuneB1RejectedPointerTail;S,Other:TRuneB1ImeScope;A,B,T:UnicodeString;I:Integer;Matched,Handled:Boolean;
 Admission:TRuneNativeInputAdmission;
begin
 Check(RuneDecodeNativeInputResult(False,0,Handled,Admission) and not Handled and (Admission=niaNone),'legacy default fallback remains zero');
 Check(RuneDecodeNativeInputResult(False,1,Handled,Admission) and Handled and (Admission=niaNone),'legacy default handled remains one');
 Check(not RuneDecodeNativeInputResult(False,2,Handled,Admission) and not Handled and (Admission=niaNone),'unrequested admission rejected');
 Check(not RuneDecodeNativeInputResult(False,4,Handled,Admission) and not Handled and (Admission=niaNone),'unrequested ordinary boundary rejected');
 Check(RuneDecodeNativeInputResult(True,2,Handled,Admission) and not Handled and (Admission=niaB1),'accepted printable B1 retains toolkit fallback with positive admission');
 Check(RuneDecodeNativeInputResult(True,1,Handled,Admission) and Handled and (Admission=niaNone),'consumed denial is not B1 admission');
 Check(RuneDecodeNativeInputResult(True,3,Handled,Admission) and Handled and (Admission=niaB1),'admitted handled B1 result or End');
 Check(RuneDecodeNativeInputResult(True,4,Handled,Admission) and not Handled and (Admission=niaOrdinaryBoundary),'ordinary focus boundary distinct from B1 and fallback');
 Check(RuneDecodeNativeInputResult(True,5,Handled,Admission) and Handled and (Admission=niaOrdinaryBoundary),'ordinary handled boundary is not B1 edit admission');
 Check(not RuneDecodeNativeInputResult(True,6,Handled,Admission) and not RuneDecodeNativeInputResult(True,7,Handled,Admission),'mutually exclusive detail cannot be combined');
 Check(not RuneDecodeNativeInputResult(True,8,Handled,Admission) and not Handled and (Admission=niaNone),'unknown detailed result bits rejected');
 S:=Default(TRuneB1ImeScope);S.Session:=44;S.Generation:=3;S.Epoch:=7;S.Child:=12;S.Dpi:=144;
 S.Left:=10;S.Top:=20;S.Right:=730;S.Bottom:=620;S.ClientWidth:=720;S.ClientHeight:=600;
 Check(S.Valid and S.Matches(S),'complete local scope valid');
 F:=Default(TRuneB1ImeFence);
 Check(not F.HasContext and not F.ResultAck(S,'a',1) and not F.SuppressDuplicate(S,ritcChar,'a',1),'no local ACK no result or suppression');
 Other:=S;Other.ClientWidth:=0;Check(not F.StartAck(Other) and not F.HasActive,'invalid geometry cannot own start');
 Check(F.StartAck(S) and F.ActiveFor(S),'local exact positive start observation');
 A:=#$044F#$D83D#$DE03;B:='next';
 Check(RuneB1ImeTextValid(A) and not RuneB1ImeTextValid(#$D83D) and not RuneB1ImeTextValid('a'#$0009),'Unicode exact surrogate and control validation');
 Check(F.BeginResult(S,A,100) and F.ResultAck(S,A,100),'one actual nonempty result segment ACK');
 Check(F.DuplicateResult(S,A) and not F.BeginResult(S,A,101) and not F.ResultAck(S,A,101),'same segment result never forwarded twice');
 Check(F.PreeditAck(S,'') and not F.BeginResult(S,B,102),'empty preedit never rearms result');
 Check(F.PreeditAck(S,'continuing') and F.BeginResult(S,B,103) and F.ResultAck(S,B,103),'nonempty actual continuation rearms next result');
 Check(F.EndObserved(S) and not F.HasActive and F.HasContext and not F.EndObserved(S),'actual End once retains only duplicate tail');
 T:=A+B;Matched:=True;for I:=1 to Length(T) do Matched:=F.SuppressDuplicate(S,ritcImeChar,T[I],50000) and Matched;
 Check(Matched,'late exact IME_CHAR aggregate tail suppressed without timeout');
 Matched:=True;for I:=1 to Length(T) do Matched:=F.SuppressDuplicate(S,ritcChar,T[I],60000) and Matched;
 Check(Matched and F.HasContext and F.HasEndedCharFence and not F.SuppressDuplicate(S,ritcChar,A[1],60001),'converted WM_CHAR exact once, then ambiguous extra remains denied');
 F.ObserveOrdinaryBoundary(False,True,True,True);
 Check(F.HasEndedCharFence,'stale ordinary repeat cannot release ended character fence');
 F.ObserveOrdinaryBoundary(True,False,True,True);
 Check(F.HasEndedCharFence,'unrepresented logical key cannot release ended character fence');
 F.ObserveOrdinaryBoundary(True,True,False,True);
 Check(F.HasEndedCharFence,'denied raw key cannot release ended character fence');
 F.ObserveOrdinaryBoundary(True,True,True,False);
 Check(F.HasEndedCharFence,'changed exact actual scope cannot release ended character fence');
 Check(RuneDecodeNativeInputResult(True,1,Handled,Admission) and Handled and (Admission=niaNone),'actual consumed denial cannot become a boundary');
 F.ObserveOrdinaryBoundary(True,True,Admission<>niaNone,True);
 Check(F.HasEndedCharFence,'handled-only denial preserves old ended ambiguity');
 Check(RuneDecodeNativeInputResult(True,2,Handled,Admission) and not Handled and (Admission=niaB1),'actual printable fallback carries proven admission');
 F.ObserveOrdinaryBoundary(True,True,Admission<>niaNone,True);
 Check(not F.HasContext and not F.SuppressDuplicate(S,ritcChar,A[1],60002),'genuine fresh admitted key allows identical subsequent ordinary char');
 Check(F.StartAck(S) and F.BeginResult(S,'ab',200) and F.ResultAck(S,'ab',200) and F.EndObserved(S),'second local composition');
 Check(not F.SuppressDuplicate(S,ritcChar,'x',201) and not F.SuppressDuplicate(S,ritcChar,'a',202) and F.HasEndedCharFence,'mismatch drops exact comparison but retains ambiguous fence');
 Check(F.StartAck(S) and F.BeginResult(S,'a',300) and F.ResultAck(S,'a',300) and F.EndObserved(S),'acknowledged result before ordinary new key');
 F.ObserveOrdinaryBoundary(True,True,True,True);
 Check(not F.SuppressDuplicate(S,ritcChar,'a',301) and not F.HasContext,'new actual ordinary key does not swallow identical character');
 Check(F.StartAck(S) and F.BeginResult(S,'a',400) and F.ResultAck(S,'a',400),'active local result before scope loss');
 Other:=S;Inc(Other.ClientWidth);Inc(Other.Epoch);
 Check(not F.ActiveFor(Other) and not F.SuppressDuplicate(Other,ritcImeChar,'a',401),'different actual geometry and epoch cannot use result');
 F.Abandon;
 Check(not F.HasActive and F.CancelledFor(Other) and F.CancelledCharFor(Other),'scope cut keeps only stale old composition and char fence');
 Other.Session:=45;Check(not F.CancelledFor(Other) and not F.CancelledCharFor(Other),'replacement session cannot inherit tombstone');
 Other:=S;Inc(Other.Epoch);F.EndCancelled(Other);
 Check(F.CancelledFor(Other) and F.CancelledCharFor(Other) and not F.HasContext,'old End keeps exact same attachment late converted char denied');
 F.ObserveOrdinaryBoundary(False,True,True,True);
 Check(F.CancelledCharFor(Other),'stale repeat after old End preserves canceled same attachment char fence');
 Check(RuneDecodeNativeInputResult(True,4,Handled,Admission) and not Handled and (Admission=niaOrdinaryBoundary),'actual ordinary focus replacement boundary is distinct positive detail');
 F.ObserveOrdinaryBoundary(True,True,Admission<>niaNone,True);
 Check(not F.CancelledCharFor(Other) and not F.CancelledFor(Other),'genuine new ordinary key allows even identical char after old End');
 F.RejectAckedStart(S);Check(F.CancelledFor(S) and F.CancelledCharFor(S) and not F.HasActive and not F.SuppressDuplicate(S,ritcChar,'a',999),'lost local scope after raw ACK never creates ownership');
 F.ObserveOrdinaryBoundary(True,True,True,True);Check(F.CancelledFor(S) and not F.CancelledCharFor(S),'genuine ordinary input releases ambiguous char but not unsettled old composition');
 F.EndCancelled(S);Check(not F.CancelledFor(S),'actual End clears cancelled composition once new boundary observed');
 Check(F.StartAck(S) and F.BeginResult(S,'a',450) and F.ResultAck(S,'a',450) and F.EndObserved(S),'already ended exact ACK still has late tail');
 F.Abandon;Other:=S;Inc(Other.Epoch);
 Check(F.CancelledCharFor(Other) and not F.HasActive,'ended tail cut denies late independent char after focus or geometry epoch loss');
 F.ObserveOrdinaryBoundary(True,True,True,True);Check(not F.CancelledCharFor(Other),'new ordinary scalar boundary clears ended canceled tail');
 F.RejectAckedStart(S);Other:=S;Other.Session:=45;
 Check(F.StartAck(Other) and F.ActiveFor(Other) and not F.CancelledCharFor(S),'positive replacement START cannot inherit old attachment char fence');
 F.Clear;F.Abandon;Check(not F.CancelledCharFor(S),'ordinary unowned cancellation never creates char suppression');
 Check(F.StartAck(S) and F.BeginResult(S,'',500) and not F.ResultAck(S,'',500) and F.EndObserved(S) and F.HasEndedCharFence and not F.SuppressDuplicate(S,ritcChar,'x',501),'empty latest result creates no duplicate text but retains scoped ambiguity');
 A:=StringOfChar('a',RuneB1ImeMaxUnits);
 Check(F.StartAck(S) and F.BeginResult(S,A,600) and F.ResultAck(S,A,600),'bounded actual result tail at capacity');
 Check(F.PreeditAck(S,'new segment') and not F.BeginResult(S,'b',601),'aggregate duplicate tail bound fails closed');
 F.Abandon;
 Check(F.StartAck(S) and F.BeginResult(S,'a',700) and F.ResultAck(S,'a',700) and F.EndObserved(S),'actual result timestamp retained');
 Check(not F.SuppressDuplicate(S,ritcChar,'a',699) and not F.SuppressDuplicate(S,ritcChar,'a',701) and F.HasEndedCharFence,'clock regression cannot preserve exact comparison but remains denied');
 Check(F.StartAck(S) and not F.BeginResult(S,StringOfChar('x',RuneB1ImeMaxUnits+1),800),'oversized result rejected');
 F.Clear;Check(not F.HasContext and not F.CancelledFor(S),'exact local destruction clears fence');
 P:=Default(TRuneB1RejectedPointerTail);
 Check(not P.ConsumeUp(S,ribPrimary),'unowned ordinary Up not suppressed');
 P.Mark(S,ribPrimary);Other:=S;Inc(Other.Epoch);
 Check(not P.ConsumeUp(Other,ribSecondary) and P.ConsumeUp(Other,ribPrimary) and not P.ConsumeUp(Other,ribPrimary),'only exact consumed old primary Down owns one matching Up through local cancel epoch');
 P.Mark(S,ribSecondary);P.Mark(S,ribMiddle);P.Mark(S,ribX1);P.Mark(S,ribX2);
 Check(P.ConsumeUp(S,ribX1) and not P.ConsumeUp(S,ribX1) and P.ConsumeUp(S,ribSecondary) and P.ConsumeUp(S,ribMiddle) and P.ConsumeUp(S,ribX2),'unsupported button tails are exact independent and once');
 P.Mark(S,ribPrimary);P.ObserveDown(S,ribSecondary);
 Check(P.ConsumeUp(S,ribPrimary),'different new button cannot release old exact button tail');
 P.Mark(S,ribPrimary);P.ObserveDown(S,ribPrimary);
 Check(not P.ConsumeUp(S,ribPrimary),'fresh same-button Down releases prior tail');
 P.Mark(S,ribNone);Check(not P.ConsumeUp(S,ribNone) and not P.ConsumeUp(S,ribPrimary),'wheel creates no pointer tail');
 P.Mark(S,ribPrimary);Other:=S;Inc(Other.Session);
 Check(not P.ConsumeUp(Other,ribPrimary) and not P.ConsumeUp(S,ribPrimary),'replacement attachment cannot inherit old pointer tail');
 P.Mark(S,ribPrimary);P.Clear;Check(not P.ConsumeUp(S,ribPrimary),'exact adapter destruction clears pointer tail');
end;
begin
 try Run;Writeln('PASS total ',Checks) except on E:Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
