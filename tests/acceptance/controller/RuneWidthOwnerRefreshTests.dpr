// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneWidthOwnerRefreshTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneIntegratedHeaderModel,RuneIntegratedGridController;
type
  TBaseOwner=class(TRuneHeaderProvider)
  public
    OwnerState:TRuneHeaderSnapshot;
    ApplyCalls,PublishCalls,RetireCalls:Integer;
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
      Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;override;
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;override;
    function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;
      var Reply:TRuneHeaderReply);override;
    function Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;override;
    function Retire(const Previous:TRuneHeaderStamp):Boolean;override;
  end;
  TProvedOwner=class(TBaseOwner)
  public
    ProofAllowed,DriftAfterProof:Boolean;
    ProofCalls:Integer;ProofPrevious:TRuneHeaderStamp;ProofState:TRuneHeaderSnapshot;
    function AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
      const State:TRuneHeaderSnapshot):Boolean;override;
  end;
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText) end;
function TBaseOwner.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Result:=OwnerState.Stamp.Matches(Expected)end;
function TBaseOwner.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin State:=OwnerState.Clone;Result:=True end;
function TBaseOwner.ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;const Search:string;
 Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
begin Page:=Default(TRuneHeaderOptionPage);Result:=False end;
function TBaseOwner.AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;
begin Result:=OwnerState.SameState(State)end;
function TBaseOwner.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=OwnerState.SameState(State)end;
function TBaseOwner.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Result:=OwnerState.SameState(State)end;
procedure TBaseOwner.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;
 var Reply:TRuneHeaderReply);
begin Inc(ApplyCalls);Reply.MarkRejected end;
function TBaseOwner.Publish(const Previous:TRuneHeaderStamp;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(PublishCalls);Result:=False end;
function TBaseOwner.Retire(const Previous:TRuneHeaderStamp):Boolean;
begin Inc(RetireCalls);Result:=True end;
function TProvedOwner.AcceptExternalRefresh(const Previous:TRuneHeaderStamp;
 const State:TRuneHeaderSnapshot):Boolean;
begin
 Inc(ProofCalls);Result:=ProofAllowed and Previous.Matches(ProofPrevious)and State.SameState(ProofState);
 if Result and DriftAfterProof then OwnerState.Columns[0].EffectiveWidth:=177
end;
function Initial:TRuneHeaderSnapshot;
begin
 Result:=Default(TRuneHeaderSnapshot);Result.Stamp.Source:=1;Result.Stamp.Columns:=1;
 Result.Stamp.Filters:=1;Result.Stamp.Order:=1;Result.Stamp.Choices:=1;
 Result.AllowZeroVisible:=True;Result.SourceTotal:=1;SetLength(Result.Columns,1);
 Result.Columns[0].Key:=TRuneTableKey.Text('width-test');Result.Columns[0].Caption:='Width';
 Result.Columns[0].Visible:=True;Result.Columns[0].Eligible:=True;Result.Columns[0].Capabilities:=[rhcVisibility,rhcResize];
 Result.Columns[0].MinWidth:=28;Result.Columns[0].MaxWidth:=4096;Result.Columns[0].EffectiveWidth:=112;
 SetLength(Result.VisibleOrder,1);Result.VisibleOrder[0]:=Result.Columns[0].Key;Result.Validate
end;
function WidthChanged(const Before:TRuneHeaderSnapshot;Value:Single):TRuneHeaderSnapshot;
begin Result:=Before.Clone;Inc(Result.Stamp.Columns);Result.Columns[0].EffectiveWidth:=Value;Result.Validate end;
procedure DefaultDeny;
var O:TBaseOwner;C:TRuneTableHeaderController;Before,After,S:TRuneHeaderSnapshot;
begin
 O:=TBaseOwner.Create(nil);C:=TRuneTableHeaderController.Create(nil);
 try
  Before:=Initial;O.OwnerState:=Before.Clone;C.Attach(O);After:=WidthChanged(Before,144);O.OwnerState:=After.Clone;
  Check(not C.AdoptExternalRefresh(C.Attachment,Before.Stamp,After),'default provider denies externally asserted adoption');
  S:=C.Snapshot;Check(S.SameState(Before)and(O.ApplyCalls=0)and(O.PublishCalls=0)and(O.RetireCalls=0),'default denial leaves detached old state and zero effects')
 finally
  if not C.Close then raise Exception.Create('default close');C.Free;O.Free
 end
end;
procedure ExactProof;
var O:TProvedOwner;C:TRuneTableHeaderController;Before,After,S,Wrong:TRuneHeaderSnapshot;
 W:TRuneHeaderIngress;A:TRuneHeaderAction;Receipt:TRuneHeaderReceipt;AttachId:UInt64;
begin
 O:=TProvedOwner.Create(nil);C:=TRuneTableHeaderController.Create(nil);
 try
  Before:=Initial;O.OwnerState:=Before.Clone;C.Attach(O);AttachId:=C.Attachment;
  W:=Default(TRuneHeaderIngress);W.Origin:=rhoExplicitProgrammatic;W.Attachment:=AttachId;W.Scope:=1;W.Generation:=1;W.Serial:=1;
  Check(C.ReserveProgrammaticViewIngress(W,Before.Stamp),'prior programmatic serial spent in attached old view');
  After:=WidthChanged(Before,144);O.OwnerState:=After.Clone;O.ProofPrevious:=Before.Stamp;O.ProofState:=After.Clone;O.ProofAllowed:=True;
  Check(not C.AdoptExternalRefresh(AttachId+1,Before.Stamp,After)and(O.ProofCalls=0),'foreign attachment cannot adopt');
  Wrong:=Before.Clone;Inc(Wrong.Stamp.Order);
  Check(not C.AdoptExternalRefresh(AttachId,Wrong.Stamp,After)and(O.ProofCalls=0),'wrong old stamp cannot adopt');
  Wrong:=After.Clone;Wrong.Columns[0].EffectiveWidth:=145;
  Check(not C.AdoptExternalRefresh(AttachId,Before.Stamp,Wrong)and(O.ProofCalls=0),'same stamp but different actual source state cannot adopt');
  Check(C.AdoptExternalRefresh(AttachId,Before.Stamp,After),'exact current complete positively certified external adoption');
  S:=C.Snapshot;Check(S.SameState(After)and(S.Columns[0].EffectiveWidth=144)and(O.ProofCalls=1),'detached snapshot is actual new width exactly once');
  Check(not C.ReserveProgrammaticViewIngress(W,After.Stamp),'external adoption never resets ingress high-water');
  Check((O.ApplyCalls=0)and(O.PublishCalls=0)and(O.RetireCalls=0),'external adoption itself never invokes Apply Publish or Retire');
  W.Serial:=2;A:=Default(TRuneHeaderAction);A.Kind:=rhaSetWidth;A.Column:=After.Columns[0].Key;A.Width:=155;
  Check(C.CaptureProgrammatic(A,W,Receipt),'existing owner programmatic command still captures after adoption');
  Check(not C.AdoptExternalRefresh(AttachId,After.Stamp,After)and(O.ProofCalls=1),'pending business receipt fences external adoption');
  Check(C.Cancel(Receipt),'exact pending command remains cancellable');
  O.ProofPrevious:=After.Stamp;O.ProofState:=After.Clone;
  Check(C.AdoptExternalRefresh(AttachId,After.Stamp,After),'unchanged header accepted only with exact external publication proof');
  Wrong:=After.Clone;Wrong.Columns[0].EffectiveWidth:=149;O.OwnerState:=Wrong.Clone;O.ProofState:=Wrong.Clone;
  Check(not C.AdoptExternalRefresh(AttachId,After.Stamp,Wrong)and(O.ProofCalls=2),'same header stamp cannot smuggle changed header');
  Wrong:=WidthChanged(After,166);O.OwnerState:=Wrong.Clone;O.ProofState:=Wrong.Clone;O.DriftAfterProof:=True;
  Check(not C.AdoptExternalRefresh(AttachId,After.Stamp,Wrong)and(O.ProofCalls=3),'owner drift after proof vetoes final adoption');
  S:=C.Snapshot;Check(S.SameState(After)and(O.ApplyCalls=0)and(O.PublishCalls=0)and(O.RetireCalls=0),'drift cannot update detached state or create a mutation')
 finally
  if not C.Close then raise Exception.Create('proved close');C.Free;O.Free
 end
end;
procedure UnboundGrid;
var G:TRuneIntegratedGridController;
begin
 G:=TRuneIntegratedGridController.Create(nil);
 try
  Check(not G.SetColumnWidth(TRuneTableKey.Text('unbound'),144)and not G.Active and
    not G.Pending and not G.CleanupPending,'unbound explicit width cannot reserve or mutate');
  Check(not G.RefreshFromOwner and not G.Active and not G.Pending and not G.CleanupPending,
    'unbound external refresh cannot publish')
 finally G.Free end
end;
function WidthBits(Value:Single):Cardinal;
begin Move(Value,Result,SizeOf(Result))end;
function WidthFromBits(Value:Cardinal):Single;
begin Move(Value,Result,SizeOf(Result))end;
procedure PixelPreparation;
var H,N:TRuneHeaderSnapshot;A,OldAction:TRuneHeaderAction;NoChange,Rejected:Boolean;K:TRuneTableKey;
begin
 H:=Initial;K:=H.Columns[0].Key;
 Check(RuneIntegratedPrepareProgrammaticWidth(H,K,101,A,NoChange)and not NoChange and(A.Width=101),
   'continuous absent pixel policy retains exact raw DIP before reservation');
 Check(RuneIntegratedPrepareProgrammaticWidth(H,K,112,A,NoChange)and NoChange,
   'continuous exact old width is no change');
 H.Columns[0].PixelPPI:=144;H.Validate;
 Check(RuneIntegratedPrepareProgrammaticWidth(H,K,101,A,NoChange)and not NoChange and
   (WidthBits(A.Width)=$42CAAAAB)and(RuneIntegratedColumnWidthPixels(H.Columns[0],A.Width)=152),
   '144 DPI half-up prepared action is exact canonical 152 pixel width');
 OldAction:=A.Clone;N:=H.Clone;N.Columns[0].EffectiveWidth:=A.Width;Inc(N.Stamp.Columns);N.Validate;
 Check(RuneIntegratedPrepareProgrammaticWidth(N,K,101,A,NoChange)and NoChange and(WidthBits(A.Width)=$42CAAAAB),
   'normalized same width is no change before reservation');
 N:=H.Clone;N.Columns[0].MinWidth:=WidthFromBits($4286AAAB);N.Validate;
 Check(RuneIntegratedPrepareProgrammaticWidth(N,K,N.Columns[0].MinWidth,A,NoChange)and not NoChange and
   (WidthBits(A.Width)=$4286AAAB)and(RuneIntegratedColumnWidthPixels(N.Columns[0],A.Width)=101),
   'exact rounded-up canonical minimum retains legal pixel before reservation');
 Rejected:=False;
 try RuneIntegratedPrepareProgrammaticWidth(N,K,66,A,NoChange)
 except on E:ERuneError do Rejected:=True end;
 Check(Rejected and not NoChange,'raw width outside inclusive bounds denied before reservation');
 N:=H.Clone;N.Columns[0].PixelPPI:=192;Inc(N.Stamp.Columns);N.Validate;Rejected:=False;
 try ValidateRuneIntegratedAction(OldAction,N) except on E:ERuneError do Rejected:=True end;
 Check(Rejected and(WidthBits(OldAction.Width)=$42CAAAAB),
   'old exact 144 DPI width action not canonical under new 192 DPI policy')
end;
begin
 try DefaultDeny;ExactProof;UnboundGrid;PixelPreparation;Writeln('PASS ',Checks,' generic external owner refresh checks')
 except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);Halt(1)end end
end.
