// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneHeaderModelFixtureTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
{$R-} // malformed ordinal negative tests; validated by model, not compiler runtime
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}Classes,{$ELSE}System.Classes,{$ENDIF}
  RuneTableHeaderModel;
function RunRuneHeaderModelFixtureTests(Report:TStrings):Integer;
function RunRuneHeaderProgrammaticViewFixtureTests(Report:TStrings):Integer;
function RunRuneHeaderRetainedChoicePageFixtureTests(Report:TStrings):Integer;
implementation
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneTableModel,RuneTableHeaderController;
var N:Integer;Sink:TStrings;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise ERuneHeaderError.Create('FAIL '+LabelText);Inc(N);
  if Sink<>nil then Sink.Add('PASS '+LabelText) end;
function Key(N:Integer):TRuneTableKey;begin Result:=TRuneTableKey.Signed(N) end;
type
  TProvider=class(TRuneHeaderProvider)
  public
    State:TRuneHeaderSnapshot;
    Checked:TRuneHeaderKeys;
    Applies,Settles,Publishes,Retires,Reads,OptionsReads,CurrentCalls,ReadsAtDestroy,CurrentAtDestroy:Integer;
    Deny,FailSettle,FailPublish,FailRetire,FailAfterCommit,Stale,RejectAfterSettle,
      UnknownAfterApply,ReadFail,CallbackBusy,DenyAfterSettle,DriftAfterReject,DriftAfterUnchanged,DestroyInApply,UnchangedAfterSettle:Boolean;
    Controller:TRuneTableHeaderController;
    procedure Init;
    procedure VisibleOrder;
    function Current(const Expected:TRuneHeaderStamp):Boolean;override;
    function ReadState(out S:TRuneHeaderSnapshot):Boolean;override;
    function ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;
      const Search:string;Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;override;
    function AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
      const S:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;override;
    function CanApply(const Action:TRuneHeaderAction;const S:TRuneHeaderSnapshot):Boolean;override;
    function SettleAndDisarm(const Action:TRuneHeaderAction;const S:TRuneHeaderSnapshot):Boolean;override;
    procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
    function Publish(const Previous:TRuneHeaderStamp;const S:TRuneHeaderSnapshot):Boolean;override;
    function Retire(const Previous:TRuneHeaderStamp):Boolean;override;
  end;
type
  TForeign=class(TThread)
  public Controller:TRuneTableHeaderController;Denied:Boolean;
  protected procedure Execute;override;
  end;
procedure TForeign.Execute;
var S:TRuneHeaderSnapshot;
begin
  try S:=Controller.Snapshot;Denied:=not S.Stamp.Valid
  except on ERuneHeaderError do Denied:=True end
end;
function HasKey(const A:TRuneHeaderKeys;const K:TRuneTableKey):Boolean;
var V:TRuneTableKey;
begin for V in A do if V.Matches(K) then Exit(True);Result:=False end;
procedure TProvider.Init;
var I:Integer;
begin
  State.Stamp.Source:=1;State.Stamp.Columns:=1;State.Stamp.Filters:=1;State.Stamp.Order:=1;State.Stamp.Choices:=1;
  State.AllowZeroVisible:=True;State.AllowMultiSort:=True;State.SourceTotal:=3;
  SetLength(State.Columns,3);
  for I:=0 to 2 do begin
    State.Columns[I].Key:=Key(10+I);State.Columns[I].Caption:='duplicate';
    State.Columns[I].Eligible:=True;State.Columns[I].Visible:=I<>2;
    State.Columns[I].Capabilities:=[rhcVisibility,rhcMove,rhcResize,rhcAutoFit,rhcSort,rhcFilter,rhcReadChoices];
    State.Columns[I].MinWidth:=28;State.Columns[I].MaxWidth:=4096;State.Columns[I].EffectiveWidth:=200;
    State.Columns[I].HasAssignedWidth:=True;State.Columns[I].AssignedWidth:=25;
    State.Columns[I].Operators:=[rhoEqual,rhoIn,rhoBlanks,rhoOwnerRaw];
    State.Columns[I].ValueKinds:=[rhsNull,rhsText,rhsBoolean,rhsSigned,rhsUnsigned,rhsDecimal,rhsBinary64,rhsDate,rhsOwnerToken]
  end;
  State.Columns[0].EntryMode:=rheOwnerDelayed;State.Columns[0].DelayMs:=200;
  State.Columns[0].ChoiceImmediate:=True;State.Columns[0].FilterActive:=True;State.Columns[0].FilterSummary:='owner checked values';
  SetLength(State.Presets,1);State.Presets[0].Key:=Key(77);State.Presets[0].Caption:='Default';State.Presets[0].Enabled:=True;
  SetLength(Checked,1);Checked[0]:=Key(103);
  VisibleOrder;State.Validate
end;
procedure TProvider.VisibleOrder;
var I,K:Integer;
begin
  SetLength(State.VisibleOrder,0);
  for I:=0 to High(State.Columns) do if State.Columns[I].Visible then begin
    K:=Length(State.VisibleOrder);SetLength(State.VisibleOrder,K+1);State.VisibleOrder[K]:=State.Columns[I].Key
  end
end;
function TProvider.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Inc(CurrentCalls);Result:=not Stale and State.Stamp.Matches(Expected) end;
function TProvider.ReadState(out S:TRuneHeaderSnapshot):Boolean;
begin Inc(Reads);Result:=not ReadFail;S:=State.Clone end;
function TProvider.ReadChoices(const Expected:TRuneHeaderStamp;const Column:TRuneTableKey;
 const Search:string;Offset:UInt64;Limit:Cardinal;out Page:TRuneHeaderOptionPage):Boolean;
var I,Count:Integer;
begin
  Inc(OptionsReads);Page:=Default(TRuneHeaderOptionPage);Result:=Current(Expected);
  if not Result then Exit;
  Page.Stamp:=State.Stamp;Page.Column:=Column;Page.SearchText:=Search;Page.Offset:=Offset;Page.Total:=4;
  if Offset>4 then Exit(False);
  Count:=Integer(4-Offset);if Count>Integer(Limit) then Count:=Integer(Limit);
  SetLength(Page.Choices,Count);Page.CommittedKeys:=Copy(Checked);
  Page.Complete:=(Offset=0) and (Count=4) and (Search='');
  for I:=0 to Count-1 do begin
    Page.Choices[I].Key:=Key(100+Integer(Offset)+I);
    Page.Choices[I].Caption:='same visible value';Page.Choices[I].Enabled:=True;
    Page.Choices[I].Value:=TRuneHeaderScalar.Signed(9007199254740993+Int64(Offset)+I);
    Page.Choices[I].Checked:=HasKey(Checked,Page.Choices[I].Key)
  end
end;
function TProvider.AcceptIngress(const Witness:TRuneHeaderIngress;const Action:TRuneHeaderAction;
  const S:TRuneHeaderSnapshot;Dispatching:Boolean):Boolean;
begin
  // This is an explicitly programmatic neutral fixture, NOT simulated physical authority.
  Result:=Witness.Valid and (Witness.Origin=rhoExplicitProgrammatic) and (Witness.Scope=71) and
    (Witness.Generation=1) and Current(S.Stamp)
end;
function TProvider.CanApply(const Action:TRuneHeaderAction;const S:TRuneHeaderSnapshot):Boolean;
begin Result:=not Deny and Current(S.Stamp) end;
function TProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const S:TRuneHeaderSnapshot):Boolean;
begin Inc(Settles);Result:=not FailSettle and Current(S.Stamp);if DenyAfterSettle then Deny:=True end;
procedure TProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
var I,K:Integer; R:TRuneHeaderReceipt;
begin
  Inc(Applies);
  if CallbackBusy then begin
    // Source callback attempting nested business must fail before mutation.
    try Controller.CaptureProgrammatic(Action,Default(TRuneHeaderIngress),R);raise Exception.Create('nested capture allowed')
    except on E:ERuneHeaderError do ;end
  end;
  if RejectAfterSettle then begin
    if DriftAfterReject then State.Columns[0].Caption:='same-stamp drift';Reply.MarkRejected;Exit
  end;
  if DriftAfterUnchanged then begin State.Columns[0].Caption:='same-stamp drift';Reply.MarkUnchanged;Exit end;
  if UnchangedAfterSettle then begin Reply.MarkUnchanged;Exit end;
  if UnknownAfterApply then begin Inc(State.Stamp.Filters);Exit end;
  case Action.Kind of
    rhaSetColumnVisible:begin I:=State.ColumnIndex(Action.Column);State.Columns[I].Visible:=Action.Flag;VisibleOrder;Inc(State.Stamp.Columns) end;
    rhaSetEligibleVisibility:begin
      for I:=0 to High(State.Columns) do if State.Columns[I].Eligible and not State.Columns[I].Mandatory then State.Columns[I].Visible:=Action.Flag;
      VisibleOrder;Inc(State.Stamp.Columns)
    end;
    rhaMoveColumn:begin State.VisibleOrder:=Copy(Action.Order);Inc(State.Stamp.Columns) end;
    rhaSetWidth:begin I:=State.ColumnIndex(Action.Column);State.Columns[I].AssignedWidth:=Action.Width;Inc(State.Stamp.Columns) end;
    rhaAutoFit:begin I:=State.ColumnIndex(Action.Column);State.Columns[I].AssignedWidth:=250;Inc(State.Stamp.Columns) end;
    rhaSetSort:begin State.Sort:=Copy(Action.Sort);Inc(State.Stamp.Order) end;
    rhaApplyFilter:begin SetLength(State.Criteria,1);State.Criteria[0]:=Action.Criterion.Clone;
      State.Columns[State.ColumnIndex(Action.Column)].FilterActive:=True;Inc(State.Stamp.Filters);Inc(State.Stamp.Choices) end;
    rhaClearFilter:begin SetLength(State.Criteria,0);SetLength(Checked,0);
      State.Columns[State.ColumnIndex(Action.Column)].FilterActive:=False;Inc(State.Stamp.Filters);Inc(State.Stamp.Choices) end;
    rhaChoiceDelta:begin
      if Action.Flag then begin K:=Length(Checked);SetLength(Checked,K+1);Checked[K]:=Action.Key end
      else begin
        for I:=0 to High(Checked) do if Checked[I].Matches(Action.Key) then begin
          for K:=I to High(Checked)-1 do Checked[K]:=Checked[K+1];SetLength(Checked,Length(Checked)-1);Break
        end
      end;
      State.Columns[State.ColumnIndex(Action.Column)].FilterActive:=Length(Checked)>0;
      Inc(State.Stamp.Filters);Inc(State.Stamp.Choices)
    end;
    rhaApplyPreset:begin
      State.Columns[0].Visible:=True;State.Columns[1].Visible:=True;State.Columns[2].Visible:=False;
      VisibleOrder;State.Columns[0].AssignedWidth:=25;SetLength(State.Sort,0);SetLength(State.Criteria,0);
      SetLength(Checked,0);for I:=0 to High(State.Columns) do State.Columns[I].FilterActive:=False;
      Inc(State.Stamp.Columns);Inc(State.Stamp.Filters);Inc(State.Stamp.Order);Inc(State.Stamp.Choices)
    end
  end;
  Reply.MarkSourceCommitted;
  if DestroyInApply then begin ReadsAtDestroy:=Reads;CurrentAtDestroy:=CurrentCalls;Destroying end;
  if FailAfterCommit then raise Exception.Create('synthetic postcommit failure')
end;
function TProvider.Publish(const Previous:TRuneHeaderStamp;const S:TRuneHeaderSnapshot):Boolean;
begin Inc(Publishes);Result:=not FailPublish and Current(S.Stamp) end;
function TProvider.Retire(const Previous:TRuneHeaderStamp):Boolean;
begin Inc(Retires);Result:=not FailRetire and Previous.Valid end;
function W(C:TRuneTableHeaderController;Serial:UInt64;Origin:TRuneHeaderOrigin=rhoExplicitProgrammatic):TRuneHeaderIngress;
begin Result.Origin:=Origin;Result.Attachment:=C.Attachment;Result.Scope:=71;Result.Generation:=1;Result.Serial:=Serial end;
function A(Kind:TRuneHeaderActionKind):TRuneHeaderAction;
begin Result:=Default(TRuneHeaderAction);Result.Kind:=Kind end;
procedure Run;
var P,Q:TProvider;C,D:TRuneTableHeaderController;S:TRuneHeaderSnapshot;Page:TRuneHeaderOptionPage;
  Action:TRuneHeaderAction;R,Other:TRuneHeaderReceipt;ResultCode:TRuneHeaderResult;
  Invalid:Boolean;Serial:UInt64;OldCount,I:Integer;Foreign:TForeign;OldWitness:TRuneHeaderIngress;OldPage:TRuneHeaderOptionPage;Scalar:TRuneHeaderScalar;
  function Execute(const Request:TRuneHeaderAction):TRuneHeaderResult;
  begin
    Inc(Serial);if not C.CaptureProgrammatic(Request,W(C,Serial),R) then raise Exception.Create('capture failed');
    Result:=C.Dispatch(R)
  end;
  procedure Reset;
  begin P.FailRetire:=False;if not C.Close then raise Exception.Create('close failed');
    P.Free;P:=TProvider.Create(nil);P.Init;P.Controller:=C;C.Attach(P);Serial:=0 end;
begin
  Check(TRuneHeaderScalar.Null.Kind<>TRuneHeaderScalar.Text('').Kind,'null distinct from empty text');
  Check(TRuneHeaderScalar.Signed(9007199254740993).SignedValue=9007199254740993,'exact signed key-sized operand');
  Check(TRuneHeaderScalar.Unsigned(High(UInt64)).UnsignedValue=High(UInt64),'exact unsigned operand');
  Check(TRuneHeaderScalar.Binary64(UInt64($8000000000000000)).UnsignedValue=UInt64($8000000000000000),'exact negative-zero binary64 bits');
  Check(TRuneHeaderScalar.Decimal('1234567890123456789012345678.010').TextValue='1234567890123456789012345678.010','decimal preserved without float conversion');
  Check(TRuneHeaderScalar.Date('2024-02-29').TextValue='2024-02-29','valid actual date');
  Invalid:=False;try TRuneHeaderScalar.Binary64(UInt64($7FF0000000000000)) except on ERuneHeaderError do Invalid:=True end;
  Check(Invalid,'nonfinite binary64 denied');
  Invalid:=False;try TRuneHeaderScalar.Date('2023-02-29') except on ERuneHeaderError do Invalid:=True end;
  Check(Invalid,'invalid date denied');
  Scalar:=TRuneHeaderScalar.Null;I:=255;Scalar.Kind:=TRuneHeaderScalarKind(I);Invalid:=False;
  try Scalar.Validate except on ERuneHeaderError do Invalid:=True end;
  Check(Invalid,'invalid scalar ordinal denied');
  P:=TProvider.Create(nil);Q:=TProvider.Create(nil);C:=TRuneTableHeaderController.Create(nil);D:=TRuneTableHeaderController.Create(nil);
  try
    P.Init;P.Controller:=C;Q.Init;Q.Controller:=D;C.Attach(P);D.Attach(Q);Serial:=0;
    Foreign:=TForeign.Create(True);
    try Foreign.FreeOnTerminate:=False;Foreign.Controller:=C;Foreign.Start;Foreign.WaitFor;
      Check(Foreign.Denied,'foreign worker cannot read attached controller')
    finally Foreign.Free end;
    S:=C.Snapshot;S.Columns[0].Caption:='changed';
    Check(C.Snapshot.Columns[0].Caption='duplicate','detached snapshot arrays');
    Action:=A(rhaSetColumnVisible);I:=255;Action.Kind:=TRuneHeaderActionKind(I);Invalid:=False;
    try Action.ValidateFor(C.Snapshot,Default(TRuneHeaderOptionPage)) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid,'invalid action ordinal denied');
    Action:=A(rhaSetColumnVisible);Action.Column:=Key(11);Action.Flag:=False;
    Check(not C.Capture(Action,W(C,1,rhoPresentedNative),R),'programmatic fixture never grants physical route');
    Check(not C.CaptureProgrammatic(Action,W(C,2,rhoPresentedNative),R),'programmatic entry does not accept native origin');
    Inc(Serial);Check(C.CaptureProgrammatic(Action,W(C,Serial),R),'exact typed deferred proposal');
    Check(D.CaptureProgrammatic(Action,W(D,Serial),Other),'distinct controller colliding local serial');
    ResultCode:=D.Dispatch(R);Check((ResultCode.Effect=rheRejected) and (Q.Applies=0),'foreign receipt never consumes other controller');
    Check(D.Cancel(Other),'exact other cancellation');
    Check(not C.CaptureProgrammatic(Action,W(C,Serial+1),Other),'one pending action');
    Check(C.Cancel(R) and (P.Applies=0),'cancel zero source effect');
    Check(not C.CaptureProgrammatic(Action,W(C,Serial),R),'canceled original cannot be recaptured');
    P.Deny:=True;Inc(Serial);
    Check(not C.CaptureProgrammatic(Action,W(C,Serial),R) and (P.Applies=0),'pure veto zero commit');
    P.Deny:=False;
    Check(not C.CaptureProgrammatic(Action,W(C,Serial),R),'vetoed witnessed serial spent');
    P.CallbackBusy:=True;ResultCode:=Execute(Action);P.CallbackBusy:=False;
    Check((ResultCode.Effect=rheCommitted) and (ResultCode.View=rhvPublished) and (P.Applies=1),'one exact settled owner action and publication');
    ResultCode:=C.Dispatch(R);Check((ResultCode.Effect=rheRejected) and (P.Applies=1),'receipt replay rejected');
    S:=C.Snapshot;Check((S.EligibleCount(False)=3) and (S.EligibleCount(True)=1) and S.Columns[0].Visible and not S.Columns[1].Visible,'duplicate caption exact key and eligibility summary');
    Action:=A(rhaSetEligibleVisibility);Action.Flag:=False;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheCommitted) and not C.Snapshot.HasVisibleBody and (C.Snapshot.SourceTotal=3),'zero visible model retains owner total');
    Action.Flag:=True;ResultCode:=Execute(Action);
    Check((ResultCode.View=rhvPublished) and (C.Snapshot.EligibleCount(True)=3),'independent controller recovers all eligible');
    Action:=A(rhaSetWidth);Action.Column:=Key(10);Action.Width:=170;ResultCode:=Execute(Action);
    S:=C.Snapshot;Check((S.Columns[0].AssignedWidth=170) and (S.Columns[0].EffectiveWidth=200),'assigned width not overwritten by effective minimum');
    Action:=A(rhaSetSort);SetLength(Action.Sort,2);Action.Sort[0]:=TRuneHeaderSortTerm.Make(Key(11),True);
    Action.Sort[1]:=TRuneHeaderSortTerm.Make(Key(10),False);ResultCode:=Execute(Action);
    S:=C.Snapshot;Check((Length(S.Sort)=2) and S.Sort[0].Column.Matches(Key(11)) and S.Sort[0].Descending,'stable ordered multi-sort terms');
    Check(C.LoadChoices(Key(10),'query',0,2,Page) and not Page.Complete and
      HasKey(Page.CommittedKeys,Key(103)),'partial options retain offpage committed key');
    S:=C.Snapshot;Page.Complete:=True;Invalid:=False;
    try Page.ValidateFor(S) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid,'partial result cannot assert global completeness');
    OldPage:=Page;Check(C.LoadChoices(Key(10),'new search',0,2,Page) and (Page.PageToken<>OldPage.PageToken),'nonrecycled current option page token');
    Action:=A(rhaChoiceDelta);Action.Column:=Key(10);Action.Key:=Key(101);Action.Flag:=True;Action.ChoicePageToken:=OldPage.PageToken;
    Invalid:=False;try Inc(Serial);C.CaptureProgrammatic(Action,W(C,Serial),Other) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid,'old page token denied even with same choice and source stamp');
    Action.ChoicePageToken:=Page.PageToken;
    ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheCommitted) and HasKey(P.Checked,Key(101)) and HasKey(P.Checked,Key(103)),'exact choice delta preserves offpage selection');
    Invalid:=False;try Inc(Serial);C.CaptureProgrammatic(Action,W(C,Serial),Other) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid,'old option page cannot authorize next delta');
    Action:=A(rhaApplyFilter);Action.Column:=Key(10);Action.Criterion.Column:=Key(10);
    Action.Criterion.OperatorKind:=rhoOwnerRaw;SetLength(Action.Criterion.Values,1);
    Action.Criterion.Values[0]:=TRuneHeaderScalar.Text('owner;raw_%');ResultCode:=Execute(Action);
    S:=C.Snapshot;Check(S.Criteria[0].Values[0].TextValue='owner;raw_%','owner raw grammar passed unchanged');
    Action:=A(rhaClearFilter);Action.Column:=Key(10);ResultCode:=Execute(Action);
    Check((Length(C.Snapshot.Criteria)=0) and (Length(P.Checked)=0),'clear entire criterion not just visible page');
    Action:=A(rhaApplyPreset);Action.Key:=Key(77);ResultCode:=Execute(Action);
    S:=C.Snapshot;Check((Length(S.Sort)=0) and (S.Columns[0].AssignedWidth=25) and (S.EligibleCount(True)=2),'owner preset actual composite result');
    Action:=A(rhaSetColumnVisible);Action.Column:=Key(10);Action.Flag:=False;P.RejectAfterSettle:=True;
    ResultCode:=Execute(Action);P.RejectAfterSettle:=False;
    Check((ResultCode.Effect=rheRejected) and (ResultCode.View=rhvPublished) and C.Snapshot.Columns[0].Visible,'known rejected source readback after settlement');
    Inc(Serial);Check(C.CaptureProgrammatic(Action,W(C,Serial),R),'capture before stale owner');
    P.Stale:=True;OldCount:=P.Applies;ResultCode:=C.Dispatch(R);
    Check((ResultCode.Effect=rheRejected) and (ResultCode.View=rhvRetired) and not C.Active and (P.Applies=OldCount),'stale same attachment retires without source action');
    Reset;P.FailAfterCommit:=True;P.FailRetire:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheCommitted) and (ResultCode.View=rhvCleanupPending) and C.CleanupPending and not C.Active,'known commit survives transport exception and retains cleanup debt');
    OldCount:=P.Applies;ResultCode:=C.Dispatch(R);
    Check((ResultCode.Effect=rheRejected) and (P.Applies=OldCount) and not C.Close,'no replay or destruction while cleanup pending');
    P.FailRetire:=False;Check(C.RetryCleanup and (P.Applies=OldCount),'explicit cleanup never replays source');
    Reset;P.DenyAfterSettle:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheRejected) and (ResultCode.View=rhvRetired) and (P.Applies=0),'permission revoked during settlement blocks Apply');
    Reset;P.RejectAfterSettle:=True;P.DriftAfterReject:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheRejected) and (ResultCode.View=rhvRetired) and not C.Active,'same-stamp rejected readback drift retires');
    Reset;P.DriftAfterUnchanged:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheUnchanged) and (ResultCode.View=rhvRetired) and not C.Active,'same-stamp no-effect readback drift retires');
    Reset;P.DestroyInApply:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheCommitted) and (ResultCode.View=rhvRetired) and (P.Applies=1) and
      (P.Reads= P.ReadsAtDestroy) and (P.CurrentCalls=P.CurrentAtDestroy) and (P.Publishes=0),
      'destroying during committed Apply admits exact cleanup only and no semantic read');
    Reset;P.FailPublish:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheCommitted) and (ResultCode.View=rhvRetired) and not C.Active and (P.Applies=1),'known commit failed publication retires exact old view');
    Reset;P.UnknownAfterApply:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheIndeterminate) and (ResultCode.View=rhvRetired) and not C.Active,'unknown effect retires old view');
    Reset;P.FailSettle:=True;ResultCode:=Execute(Action);
    Check((ResultCode.Effect=rheRejected) and (ResultCode.View=rhvRetired) and (P.Applies=0),'all-affected settlement denial blocks owner mutation');
    Reset;Inc(Serial);Check(C.CaptureProgrammatic(Action,W(C,Serial),R),'capture old incarnation');
    OldWitness:=W(C,Serial+100);Check(C.Close,'explicit controller close');
    C.Attach(P);
    Check(not C.CaptureProgrammatic(Action,OldWitness,Other),'old uncaptured ingress cannot acquire fresh attachment');
    Inc(Serial);Check(C.CaptureProgrammatic(Action,W(C,Serial),Other),'reattach new receipt');
    ResultCode:=C.Dispatch(R);Check((ResultCode.Effect=rheRejected) and (P.Applies=0),'old attachment receipt cannot consume new');
    Check(C.Cancel(Other),'fresh pending canceled');
    Check(C.Close,'close before bounded schema fixture');
    SetLength(P.State.Columns,65);for I:=3 to 64 do begin P.State.Columns[I]:=P.State.Columns[0];P.State.Columns[I].Key:=Key(1000+I) end;
    for I:=0 to 64 do P.State.Columns[I].Visible:=I<64;
    P.VisibleOrder;P.State.Validate;C.Attach(P);
    Action:=A(rhaSetColumnVisible);Action.Column:=Key(1064);Action.Flag:=True;
    Invalid:=False;try Inc(Serial);C.CaptureProgrammatic(Action,W(C,Serial),Other) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid and (P.Applies=0),'65th visible predenied before source');
    Action:=A(rhaSetEligibleVisibility);Action.Flag:=True;
    Invalid:=False;try Inc(Serial);C.CaptureProgrammatic(Action,W(C,Serial),Other) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid and (P.Applies=0),'all eligible beyond visible cap predenied before source');
    SetLength(P.Checked,RuneHeaderMaxSelection);for I:=0 to High(P.Checked) do P.Checked[I]:=Key(10000+I);
    Check(C.LoadChoices(Key(10),'',0,2,Page),'bounded global checked keys page');
    Action:=A(rhaChoiceDelta);Action.Column:=Key(10);Action.Key:=Key(100);Action.Flag:=True;Action.ChoicePageToken:=Page.PageToken;
    Invalid:=False;try Inc(Serial);C.CaptureProgrammatic(Action,W(C,Serial),Other) except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid and (P.Applies=0),'4097th choice predenied before source');
    S:=C.Snapshot;S.Columns[0].Capabilities:=[];S.Columns[0].Operators:=[];S.Columns[0].ValueKinds:=[];
    S.Columns[0].EntryMode:=rheExplicit;S.Columns[0].DelayMs:=0;S.Columns[0].ChoiceImmediate:=False;
    S.Columns[0].FilterActive:=True;S.Columns[0].FilterSummary:='owner external filter';S.Validate;
    Check(S.Columns[0].FilterActive and not (rhcFilter in S.Columns[0].Capabilities),'read-only committed filter indicator no mutation permission');
    // Synthetic API boundary only: the test does not manufacture native input
    // or claim a source operation. No provider call may be made by reservation.
    Reset;Action:=A(rhaSetColumnVisible);Action.Column:=Key(10);Action.Flag:=False;
    OldCount:=P.CurrentCalls;OldWitness:=W(C,10,rhoPresentedNative);
    Check(C.ReserveNativeViewIngress(OldWitness) and not C.Pending and
      (P.CurrentCalls=OldCount) and (P.Applies=0) and (P.Settles=0),'local layout gesture shares serial without provider');
    Check(not C.ReserveNativeViewIngress(OldWitness) and
      not C.Capture(Action,OldWitness,Other) and (P.CurrentCalls=OldCount),'spent layout gesture cannot become source receipt');
    Check(not C.ReserveNativeViewIngress(W(C,9,rhoPresentedNative)) and
      not C.ReserveNativeViewIngress(W(C,11)),'rewind and programmatic pane reservation denied');
    Check(C.CaptureProgrammatic(Action,W(C,1),Other),'business pending independent origin');
    Check(not C.ReserveNativeViewIngress(W(C,11,rhoPresentedNative)) and C.Pending,
      'pending source receipt prevents local layout reservation');
    Check(C.Cancel(Other) and C.ReserveNativeViewIngress(W(C,11,rhoPresentedNative)),
      'fresh later native serial after ordinary settlement');
    Check(C.Close,'close exact incarnation with no layout business debt');C.Attach(P);
    Check(not C.ReserveNativeViewIngress(OldWitness) and
      C.ReserveNativeViewIngress(W(C,1,rhoPresentedNative)),'fresh attachment rejects old unconsumed ingress');
    Q.Destroying;Action:=A(rhaSetColumnVisible);Action.Column:=Key(10);Action.Flag:=False;
    Check(not D.CaptureProgrammatic(Action,W(D,100),Other) and (Q.Applies=0) and D.CleanupPending,'destroying provider denies action leaves exact cleanup');
    Invalid:=False;try P.Free except on ERuneHeaderError do Invalid:=True end;
    Check(Invalid,'provider disposal veto while controller attached');
    Check(C.Close and D.Close,'normal exact cleanup and detach')
  finally
    if C<>nil then begin C.Close;C.Free end;
    if D<>nil then begin D.Close;D.Free end;
    P.Free;Q.Free
  end
end;
function RunRuneHeaderProgrammaticViewFixtureTests(Report:TStrings):Integer;
var P,Q:TProvider;C,D:TRuneTableHeaderController;S:TRuneHeaderSnapshot;
  Action:TRuneHeaderAction;R:TRuneHeaderReceipt;Old:TRuneHeaderIngress;Scope1,Scope2:UInt64;
begin
  N:=0;Sink:=Report;P:=TProvider.Create(nil);Q:=TProvider.Create(nil);
  C:=TRuneTableHeaderController.Create(nil);D:=TRuneTableHeaderController.Create(nil);
  try
    P.Init;P.Controller:=C;Q.Init;Q.Controller:=D;C.Attach(P);D.Attach(Q);S:=C.Snapshot;
    Scope1:=C.NewProgrammaticViewScope;Scope2:=C.NewProgrammaticViewScope;
    Check((Scope1<>0) and (Scope2>Scope1),'nonrecycled identity-only companion scopes on same borrowed controller');
    Check(D.NewProgrammaticViewScope>Scope2,'distinct companion scopes across controllers');
    Check(not C.ReserveProgrammaticViewIngress(W(C,1,rhoPresentedNative),S.Stamp),'native witness is not programmatic');
    Check(not C.ReserveProgrammaticViewIngress(W(D,1),S.Stamp),'other attachment denied');
    Check(C.ReserveProgrammaticViewIngress(W(C,1),S.Stamp),'exact programmatic view reservation');
    Check(not C.ReserveProgrammaticViewIngress(W(C,1),S.Stamp),'programmatic view replay denied');
    Action:=A(rhaSetColumnVisible);Action.Column:=Key(11);Action.Flag:=False;
    Check(not C.CaptureProgrammatic(Action,W(C,1),R),'view serial shared with programmatic business ingress');
    Check(C.ReserveNativeViewIngress(W(C,1,rhoPresentedNative)),'native high-water independent');
    Check(C.CaptureProgrammatic(Action,W(C,2),R),'next programmatic business proposal');
    Check(not C.ReserveProgrammaticViewIngress(W(C,3),S.Stamp),'business pending denies local semantic reservation');
    Check(C.Cancel(R),'cancel pending business proposal');
    Check(not C.ReserveProgrammaticViewIngress(W(C,2),S.Stamp),'business serial shared with semantic view ingress');
    Check(C.ReserveProgrammaticViewIngress(W(C,4),S.Stamp),'fresh semantic serial after cancellation');
    Check((P.Applies=0) and (P.Settles=0) and (P.Publishes=0) and not C.Pending and C.Snapshot.SameState(S),'no business effect or receipt');
    Old:=W(C,5);Check(C.Close,'close exact old controller attachment');C.Attach(P);S:=C.Snapshot;
    Check(not C.ReserveProgrammaticViewIngress(Old,S.Stamp),'old semantic attachment cannot revive');
    P.Stale:=True;Check(not C.ReserveProgrammaticViewIngress(W(C,6),S.Stamp) and not C.Active,'actual stale source denies and retires local admission');
    Check((P.Applies=0) and (P.Settles=0) and (P.Publishes=0),'stale semantic reservation still no business effect');
    P.Stale:=False;Check(C.Close and D.Close,'exact old fixture cleanup');Result:=N
  finally C.Free;D.Free;P.Free;Q.Free;Sink:=nil end
end;
function RunRuneHeaderRetainedChoicePageFixtureTests(Report:TStrings):Integer;
var P,Q:TProvider;C,D:TRuneTableHeaderController;S:TRuneHeaderSnapshot;
  Old,Fresh,Alien:TRuneHeaderOptionPage;Attachment:UInt64;Action:TRuneHeaderAction;
  R:TRuneHeaderReceipt;Outcome:TRuneHeaderResult;ReadCount,CurrentCount:Integer;
  function NoRead:Boolean;
  begin Result:=(P.OptionsReads=ReadCount) and (P.CurrentCalls=CurrentCount) end;
  procedure RememberCounts;
  begin ReadCount:=P.OptionsReads;CurrentCount:=P.CurrentCalls end;
begin
  N:=0;Sink:=Report;P:=TProvider.Create(nil);Q:=TProvider.Create(nil);
  C:=TRuneTableHeaderController.Create(nil);D:=TRuneTableHeaderController.Create(nil);
  try
    P.Init;P.Controller:=C;Q.Init;Q.Controller:=D;C.Attach(P);D.Attach(Q);
    S:=C.Snapshot;Attachment:=C.Attachment;
    Check(C.LoadChoices(Key(10),'',0,2,Old),'actual neutral current choice page');RememberCounts;
    Check(C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'retained page exact no provider reads');
    Check(not C.RetainedChoicePageCurrent(D.Attachment,Old) and NoRead,'alien attachment denied');
    Alien:=Old.Clone;Alien.Choices[0].Caption:='different detached caption';
    Check(not C.RetainedChoicePageCurrent(Attachment,Alien) and NoRead,'same token mutated detached page denied');
    Check(C.LoadChoices(Key(10),'',0,2,Fresh) and (Fresh.PageToken<>Old.PageToken),'same key same stamp new page token');RememberCounts;
    Check(C.Snapshot.SameState(S) and not C.RetainedChoicePageCurrent(Attachment,Old) and
      C.RetainedChoicePageCurrent(Attachment,Fresh) and NoRead,'old token denied despite same stamp no new read');
    Old:=Fresh;Check(C.LoadChoices(Key(11),'query',0,2,Fresh),'different column current choice page');RememberCounts;
    Check(C.Snapshot.SameState(S) and not C.RetainedChoicePageCurrent(Attachment,Old) and
      C.RetainedChoicePageCurrent(Attachment,Fresh) and NoRead,'different current page retires exact old page');
    Old:=Fresh;Check(not C.LoadChoices(Key(999),'',0,2,Alien) and C.Active and not C.Pending,'denied unknown key clears retained page');RememberCounts;
    Check(C.Snapshot.SameState(S) and not C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'same stamp denial has no retained old token');
    Check(C.LoadChoices(Key(10),'',0,2,Old),'fresh page before provider denial');
    Check(not C.LoadChoices(Key(10),'',5,2,Alien) and C.Active and not C.Pending,'actual neutral provider denial current owner');RememberCounts;
    Check(C.Snapshot.SameState(S) and not C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'same stamp provider denial clears old token');
    Check(C.LoadChoices(Key(10),'',0,2,Old),'fresh page before explicit synthetic unchanged action');
    Action:=A(rhaSetColumnVisible);Action.Column:=Key(11);Action.Flag:=True;
    Check(C.CaptureProgrammatic(Action,W(C,1),R),'synthetic pending independent action');RememberCounts;
    Check(not C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'pending independent action denies retention');
    Check(C.Cancel(R),'cancel pending independent action');RememberCounts;
    Check(C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'cancel did not change exact current retained page');
    P.UnchangedAfterSettle:=True;Check(C.CaptureProgrammatic(Action,W(C,2),R),'explicit synthetic unchanged action');
    Outcome:=C.Dispatch(R);Check((Outcome.Effect=rheUnchanged) and (Outcome.View=rhvPublished) and C.Active and not C.Pending and
      C.Snapshot.SameState(S) and (P.Applies=1),'actual neutral same-stamp unchanged publication');RememberCounts;
    Check(not C.RetainedChoicePageCurrent(Attachment,Old) and NoRead,'same stamp unchanged dispatch cleared old page');
    Check(C.Close and D.Close,'exact neutral owner cleanup');Result:=N
  finally C.Free;D.Free;P.Free;Q.Free;Sink:=nil end
end;
function RunRuneHeaderModelFixtureTests(Report:TStrings):Integer;
begin
  N:=0;Sink:=Report;
  try Run;Result:=N finally Sink:=nil end
end;
end.
