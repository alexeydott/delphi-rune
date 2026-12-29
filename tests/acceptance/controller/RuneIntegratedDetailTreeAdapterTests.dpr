// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedDetailTreeAdapterTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneErrors,RuneBridge,RuneHostController,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,
 RuneIntegratedHeaderModel,RuneIntegratedDetailTreeLane,RuneIntegratedGridController;
type
 TDefaultProvider=class(TRuneIntegratedGridProvider)
 public
  Calls:Integer;
  function Current(const Expected:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
 end;
 TReceiver=class(TComponent)
 public
  Events:Integer;
  procedure Capture(Sender:TObject;const Event:TRuneHostEvent);
 end;
function TDefaultProvider.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Inc(Calls);Result:=False end;
function TDefaultProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TDefaultProvider.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Inc(Calls);Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TDefaultProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
function TDefaultProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
procedure TDefaultProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin Inc(Calls);Reply.MarkRejected end;
procedure TReceiver.Capture(Sender:TObject;const Event:TRuneHostEvent);
begin Inc(Events)end;
var Checks:Integer;
procedure Check(OK:Boolean;const LabelText:string);
begin if not OK then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText)end;
procedure Run;
var P:TDefaultProvider;G:TRuneIntegratedGridController;H:TRuneHostController;R:TReceiver;Header,ChildHeader:TRuneHeaderSnapshot;
 Body,ChildBody:TRuneIntegratedBodyValue;Relations:TRuneIntegratedDetailRelations;T:TRuneIntegratedDetailTreeToken;J:string;Denied:Boolean;
 R2:TRuneHeaderResult;
begin
 P:=TDefaultProvider.Create(nil);G:=TRuneIntegratedGridController.Create(nil);H:=TRuneHostController.Create(nil);R:=TReceiver.Create(nil);
 try
  Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);T:=Default(TRuneIntegratedDetailTreeToken);
  Check(not P.ReadDetailTreeRelations(Header,Body,Relations)and(Length(Relations)=0),'C2 actual existing provider default root relation denies');
  Check(not P.ReadDetailTreeChild(T,Header,Body,ChildHeader,ChildBody,Relations)and not ChildHeader.Stamp.Valid and(Length(ChildBody.Data.Rows)=0)and(Length(Relations)=0),'C2 actual existing provider default child read denies');
  Check(not P.DetailTreeBranchCurrent(Default(TRuneIntegratedDetailTreeBranchScope),Header,Body,Relations)and(P.Calls=0),'C2 default independent branch current denies no original writer');
  Check(not G.EnableDetailTree and not G.DetailTreeTracking and(G.DetailTreeMountedCount=0),'C2 unbound actual controller cannot enable');
  Check(RuneIntegratedDetailTreeTransportLost(True,False),'C2 registered lost exact local transport is cleanup debt even if lane idle');
  Check(not RuneIntegratedDetailTreeTransportLost(True,True)and not RuneIntegratedDetailTreeTransportLost(False,False),'C2 exact current or unregistered local transport has no loss debt');
  Check(RuneIntegratedDetailTreeLocalCustody(True,False,True,True,False,False,False)and
   RuneIntegratedDetailTreeLocalCustody(True,False,True,False,True,False,False)and
   RuneIntegratedDetailTreeLocalCustody(True,False,True,False,False,True,False)and
   RuneIntegratedDetailTreeLocalCustody(True,False,True,False,False,False,True)and
   RuneIntegratedDetailTreeLocalCustody(False,True,False,False,False,False,False),'C2 every retained local event token ACK ignored or unknown is cleanup debt without lane activity');
  Check(not RuneIntegratedDetailTreeLocalCustody(True,False,True,False,False,False,False)and
   not RuneIntegratedDetailTreeLocalCustody(False,False,False,False,False,False,False),'C2 exact current idle or unregistered empty Host has no local custody debt');
  Check((G.PumpDetailTree=rdtdDisabled)and G.DisableDetailTree and not G.DetailTreeCleanupPending,'C2 unbound actual controller has no cleanup debt');
  Check(not G.Active and not G.Pending and not G.CleanupPending and(G.Pump(R2)=rigIdle)and(R2.Effect=rheRejected),'C2 unbound posted root unchanged');
  Check(not G.RefreshFromOwner and not G.SetColumnWidth(TRuneTableKey.Unsigned(1),112)and not G.EnableDetails,'C2 unbound no existing writer or C1 authority');
  Check(not H.IntegratedDetailTreeTransportCurrent(R)and not H.IntegratedDetailTreeLocalDebt(R)and not H.BeginIntegratedDetailTreeCapture(R,'invalid'),'C2 unbound Host no callback reservation');
  Check(not H.PeekIntegratedDetailTreeIgnored(R,J)and(J='')and not H.BeginIntegratedDetailTreeIgnored(R,'invalid'),'C2 unbound Host no ignored custody');
  Check(not H.EndIntegratedDetailTreeTerminal(R,'invalid',True),'C2 unbound Host no terminal handoff');
  Check(H.IntegratedDetailTreeStatus(R,'invalid')=RUNE_BUSY,'C2 unbound Host status denied before raw parse');
  try J:=H.IntegratedDetailTreeRead(R,'invalid');raise Exception.Create('unexpected C2 read success '+J)except on ERuneError do Denied:=True end;
  Check(Denied,'C2 unbound Host read denied before native');
  Denied:=False;try H.RegisterIntegratedDetailTreeTransport(R,'invalid',R.Capture)except on ERuneError do Denied:=True end;
  Check(Denied and not H.IntegratedDetailTreeTransportCurrent(R),'C2 unbound Host registration denied');
  Denied:=False;try H.UnregisterIntegratedDetailTreeTransport(R)except on ERuneError do Denied:=True end;
  Check(Denied and not H.CallbackActive and(R.Events=0)and(P.Calls=0),'C2 failed unbound operations retain no authority or source effects');
  Check(G.Close and not G.DetailTreeTracking,'C2 unbound exact close remains ordinary')
 finally R.Free;H.Free;G.Free;P.Free end
end;
begin
 try Run;Writeln('PASS C2 detail tree real adapter boundary checks=',Checks)
 except on E:Exception do begin Writeln(ErrOutput,E.Message);Halt(1)end end
end.
