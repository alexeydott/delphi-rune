// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneLocalizedPlainKeysTests;
{$APPTYPE CONSOLE}
{$B-}
uses System.SysUtils,System.Classes,Winapi.Windows,RuneEmbeddedWin,RuneEmbeddedVcl,RuneVclRibbonOverlay;
var Passed:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise EInvalidOperation.Create(Name);Inc(Passed);Writeln('PASS ',Name) end;
function FindLoadedLayout(Lang:Word):HKL;
var Layouts:array[0..31] of HKL;I,N:Integer;
begin
 Result:=0;N:=GetKeyboardLayoutList(Length(Layouts),Layouts);
 if (N<=0) or (N>Length(Layouts)) then Exit;
 for I:=0 to N-1 do if Word(NativeUInt(Layouts[I]) and $FFFF)=Lang then Exit(Layouts[I]);
end;
procedure Run;
var Russian,Latin,Before:HKL; VK,Scan:UINT; State:TKeyboardState;Dead:Boolean; S,Pair:string;
 I,Expected:Integer;Bound,Localized,EditorTracking,RibbonTracking,ClearKeys:Boolean;
 procedure CheckKey(Layout:HKL;AK:UINT;const Expected,Name:string);
 begin
  Scan:=MapVirtualKeyEx(AK,MAPVK_VK_TO_VSC,Layout);Check(Scan<>0,Name+' exact scan');
  S:=RuneTestTranslatePlainKey(AK,Scan,State,Layout,Dead);
  Check((S=Expected) and not Dead,Name+' exact no-state Unicode');
 end;
begin
 Before:=GetKeyboardLayout(0);Check(Before<>0,'original current keyboard layout');
 Russian:=FindLoadedLayout($0419);Latin:=FindLoadedLayout($0409);
 Check((Russian<>0) and (Latin<>0) and (Russian<>Latin),'both actual loaded HKLs, no layout activation');
 State:=Default(TKeyboardState);VK:=Ord('R');
 CheckKey(Russian,VK,#$043A,'Russian physical R plain');
 CheckKey(Latin,VK,'r','Latin physical R plain');
 State[VK_SHIFT]:=$80;CheckKey(Russian,VK,#$041A,'Russian Shift R');CheckKey(Latin,VK,'R','Latin Shift R');
 State:=Default(TKeyboardState);State[VK_CAPITAL]:=1;
 CheckKey(Russian,VK,#$041A,'Russian Caps R');CheckKey(Latin,VK,'R','Latin Caps R');
 State[VK_SHIFT]:=$80;CheckKey(Russian,VK,#$043A,'Russian Shift Caps R');CheckKey(Latin,VK,'r','Latin Shift Caps R');
 State:=Default(TKeyboardState);
 CheckKey(Russian,Ord('J'),#$043E,'Russian physical J plain');
 CheckKey(Russian,Ord('H'),#$0440,'Russian physical H plain');
 CheckKey(Russian,VK_OEM_1,#$0436,'Russian actual OEM semicolon key');
 // Modifier guards do not translate physical command shortcuts/AltGr.
 Scan:=MapVirtualKeyEx(VK,MAPVK_VK_TO_VSC,Russian);State[VK_CONTROL]:=$80;
 Check((RuneTestTranslatePlainKey(VK,Scan,State,Russian,Dead)='') and not Dead,'Ctrl not translated');
 Check(RuneTestPhysicalKeyName(VK)='r','historical Ctrl physical letter name');
 State[VK_MENU]:=$80;Check((RuneTestTranslatePlainKey(VK,Scan,State,Russian,Dead)='') and not Dead,'AltGr not translated');
 State:=Default(TKeyboardState);State[VK_LWIN]:=$80;
 Check((RuneTestTranslatePlainKey(VK,Scan,State,Russian,Dead)='') and not Dead,'Meta not translated');
 State:=Default(TKeyboardState);
 Check((RuneTestTranslatePlainKey(VK,0,State,Russian,Dead)='') and not Dead,'unknown scan not fabricated');
 Pair:=#$D83D#$DE8C;
 Check(RuneTestDecodePlainScalar(Pair,2)=Pair,'valid supplementary one scalar');
 Check(RuneTestDecodePlainScalar(#$D800,1)='','dangling high surrogate rejected');
 Check(RuneTestDecodePlainScalar(#$DC00,1)='','dangling low surrogate rejected');
 Check(RuneTestDecodePlainScalar('ab',2)='','multi-scalar rejected');
 Check(RuneTestDecodePlainScalar('a',-1)='','dead result rejected');
 Check(RuneTestDecodePlainScalar('a',0)='','zero result rejected');
 Check(RuneTestDecodePlainScalar(#31,1)='','control result rejected');
 Check(RuneTestDecodePlainScalar(' ',1)='','packed literal space rejected; named Space distinct');
 Check(RuneTestLogicalEdgeContinuity(False,False,True,False,19),'fresh exact scan admissible');
 Check(RuneTestLogicalEdgeContinuity(True,True,True,True,19),'exact real repeat admissible');
 Check(RuneTestLogicalEdgeContinuity(True,True,False,False,19),'exact held Up admissible');
 Check(not RuneTestLogicalEdgeContinuity(True,True,True,False,19),'fresh Down while held retires');
 Check(not RuneTestLogicalEdgeContinuity(True,False,False,False,20),'mismatched scan Up retires');
 Check(not RuneTestLogicalEdgeContinuity(True,False,True,True,20),'mismatched scan repeat retires');
 Check(not RuneTestLogicalEdgeContinuity(False,False,True,True,19),'unknown held repeat retires');
 Check(not RuneTestLogicalEdgeContinuity(False,False,False,False,19),'unmatched Up retires');
 Check(not RuneTestLogicalEdgeContinuity(False,False,True,False,256),'absent low scan retires');
 Check(RuneTestDecodePlainScalar(#$0085,1)='','C1 control result rejected');
 // Actual nested-input plan used by RetireNestedMeaningfulInput. All
 // combinations include unbound clear-only and either exact owner lane;
 // both tracking flags are not a supported prebind profile, but even that
 // combination must never synthesize a second mask retirement.
 for I:=0 to 15 do begin
  Bound:=(I and 1)<>0;Localized:=(I and 2)<>0;
  EditorTracking:=(I and 4)<>0;RibbonTracking:=(I and 8)<>0;
  Expected:=0;
  if Bound then
   if EditorTracking then Expected:=2
   else if RibbonTracking then Expected:=3
   else if Localized then Expected:=1;
  Check(RuneTestNestedInputRetirement(Bound,Localized,EditorTracking,RibbonTracking,ClearKeys)=Expected,
    'exact nested route '+IntToStr(I));
  Check(ClearKeys=Localized,'localized key ledger clears before route '+IntToStr(I))
 end;
 Check(GetKeyboardLayout(0)=Before,'current keyboard layout unchanged');
end;
begin
 try Run;Writeln('LOCALIZED PLAIN KEY PASS ',Passed) except on E:Exception do begin Writeln('FAIL ',E.ClassName,': ',E.Message);ExitCode:=1 end end;
end.
