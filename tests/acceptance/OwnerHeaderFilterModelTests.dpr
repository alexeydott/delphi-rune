// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program OwnerHeaderFilterModelTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneBridge,RuneErrors,RuneWireUtf8,RuneBindingJson,RuneTableModel,
  RuneTableCellPresentation,RuneTableCellModel,RuneTableCellController,RuneEmbedded;

var Checks:Integer;
procedure Check(OK:Boolean;const Name:string);
begin
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});
  Inc(Checks);Writeln('PASS ',Name)
end;

const HeaderReceipt='{"receipt":{"serial":17,"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"action":{"op":"open_header_filter","column":"i:11"}}';
 BodyReceipt='{"receipt":{"serial":18,"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"action":{"op":"press","row":"i:9","column":"i:11"}}';

function RejectPresentation(const Data:TRuneTableSnapshot;const F:array of TRuneTableCellHeaderFilter):Boolean;
var V:TRuneTableCellPresentation;
begin
  Result:=False;try V:=TRuneTableCellPresentation.None.WithHeaderFilters(F);V.ValidateFor(Data,False)
  except on ERuneProtocolError do Result:=True end
end;
function RejectReceipt(const Text:string):Boolean;
var V:TRuneTableCellProposal;
begin
  Result:=False;try V:=ReadRuneTableCellProposal(Text)
  except on ERuneProtocolError do Result:=True end
end;
function RejectClaim(const Raw:TRuneTableCellClaimV1;const P:TRuneTableCellProposal):Boolean;
begin
  Result:=False;try VerifyRuneTableCellClaim(Raw,P)
  except on ERuneProtocolError do Result:=True end
end;
function RejectSelection(const P:TRuneTableCellProposal):Boolean;
var S:string;
begin
  Result:=False;try S:=RuneTableCellAcceptJson(P)
  except on ERuneProtocolError do Result:=True end
end;
procedure Run;
var A,B:TRuneTableKey;Data:TRuneTableSnapshot;P,Q:TRuneTableCellPresentation;
  F,CopyF:TRuneTableCellHeaderFilters;J:TRuneBindingJson;Wire:string;
  H,Body:TRuneTableCellProposal;Raw,Changed:TRuneTableCellClaimV1;U:UTF8String;I:Integer;
  Reply:TRuneTableCellReplyV1;O:TRuneTableCellOutcome;Controller:TRuneTableCellController;Fence:TRuneHeaderFilterPairFence;Admission,OtherAdmission:TRuneHeaderFilterAdmissionFence;Ticket,OldTicket:UInt64;
begin
  A:=TRuneTableKey.Signed(11);B:=TRuneTableKey.Unsigned(11);
  Data:=Default(TRuneTableSnapshot);SetLength(Data.Columns,2);
  Data.Columns[0]:=TRuneTableColumn.Make(A,'Same caption',80);
  Data.Columns[1]:=TRuneTableColumn.Make(B,'Same caption',80);
  Data.Sort:=TRuneTableSort.None;Data.Selection:=TRuneTableSelection.Clear;
  P:=TRuneTableCellPresentation.None;
  Check(not P.Present and (Length(P.HeaderFilters)=0),'omitted presentation is default-off');
  SetLength(F,1);F[0]:=TRuneTableCellHeaderFilter.Make(A,True,'Filter first, active');
  P:=P.WithHeaderFilters(F);P.ValidateFor(Data,False);
  Check(P.Present and (Length(Data.Rows)=0) and (Length(P.HeaderFilters)=1),
    'zero-row visible schema and no ordinary press capability still model column metadata');
  F[0].ColumnKey:=B;CopyF:=P.HeaderFilters;CopyF[0].Active:=False;
  Check(P.HeaderFilters[0].ColumnKey.Matches(A) and P.HeaderFilters[0].Active,
    'presentation retains immutable stable key and active flag');
  Wire:=P.ToJson;J:=TRuneBindingJson.Create(Wire);
  try Q:=ReadRuneTableCellPresentation(J.Root) finally J.Free end;
  Q.ValidateFor(Data,False);
  Check(Q.ToJson=Wire,'strict typed header presentation roundtrip');
  Q:=P.WithHeaderFilters([]);Check((Length(Q.HeaderFilters)=0) and (Pos('"header_filters"',Q.ToJson)=0),
    'complete replacement clears only optional header filters');
  Check(RejectPresentation(Data,[TRuneTableCellHeaderFilter.Make(A,False,'Filter'),
    TRuneTableCellHeaderFilter.Make(A,True,'Filter active')]),'duplicate exact key rejected');
  Check(RejectPresentation(Data,[TRuneTableCellHeaderFilter.Make(TRuneTableKey.Signed(99),False,'Unknown filter')]),
    'unknown/off-page column rejected');
  H:=ReadRuneTableCellProposal(HeaderReceipt);Body:=ReadRuneTableCellProposal(BodyReceipt);
  Check((H.Action=rtcOpenHeaderFilter) and H.HeaderColumn.Matches(A) and
    not H.Cell.RowKey.Valid and not H.Cell.ColumnKey.Valid,'column-only receipt never fabricates row or cell');
  Check((Body.Action=rtcPress) and Body.Cell.Valid and not Body.HeaderColumn.Valid,
    'existing body receipt retains its exact typed cell');
  Check(RejectReceipt(StringReplace(HeaderReceipt,'"column":"i:11"','"row":null,"column":"i:11"',[])),
    'header row null rejected rather than interpreted as absent');
  Check(RejectReceipt(StringReplace(HeaderReceipt,'"column":"i:11"','"column":null',[])),'header column null rejected');

  Raw:=Default(TRuneTableCellClaimV1);Raw.Size:=608;Raw.Action:=8;Raw.ClaimId:=31;Raw.Serial:=H.Serial;
  Raw.Generation:=H.Stamp.Version.Generation;Raw.Revision:=H.Stamp.Version.Revision;
  Raw.DataEpoch:=H.Stamp.DataEpoch;Raw.ScopeEpoch:=H.Stamp.ScopeEpoch;Raw.GeometryEpoch:=H.Stamp.GeometryEpoch;
  Raw.Attachment:=H.Stamp.Attachment;Raw.FocusEpoch:=H.Stamp.FocusEpoch;Raw.SourceEpoch:=H.Stamp.SourceEpoch;
  U:=WireEncode(H.HeaderColumn.Wire);Raw.ColumnLen:=Length(U);
  for I:=1 to Length(U) do Raw.Column[I-1]:=Byte(U[I]);
  VerifyRuneTableCellClaim(Raw,H);Check(Raw.RowLen=0,'fixed header-only claim accepts exact zero row length and padding');
  Changed:=Raw;Changed.Row[255]:=1;Check(RejectClaim(Changed,H),'nonzero unused row bytes rejected');
  Changed:=Raw;Changed.RowLen:=1;Check(RejectClaim(Changed,H),'nonzero row length rejected');
  Changed:=Raw;Changed.Column[0]:=Ord('u');Check(RejectClaim(Changed,H),'stable key namespace mismatch rejected');
  Changed:=Raw;Inc(Changed.GeometryEpoch);Check(RejectClaim(Changed,H),'stale geometry stamp rejected');
  Changed:=Raw;Changed.Action:=2;Check(RejectClaim(Changed,H),'body action cannot substitute header claim');
  Check(RejectSelection(H),'local header filter cannot acknowledge a row selection');
  Reply:=Default(TRuneTableCellReplyV1);Reply.Size:=40;Reply.ClaimId:=31;Reply.Terminal:=1;
  Reply.SourceStatus:=0;Reply.ViewStatus:=1;Reply.Generation:=Raw.Generation;Reply.Revision:=Raw.Revision;
  O:=ReadRuneTableCellOutcome(Reply,31);
  Check(O.Terminal and (O.SourceStatus=rtcsNoEffect) and (O.ViewStatus=rtcvSynchronized) and O.Version.Matches(H.Stamp.Version),
    'typed current local-view completion has no source commit and unchanged version');
  Controller:=TRuneTableCellController.Create(nil);
  try
    Check(Controller.InputAllowed and not Controller.HeaderFilterAllowed,'header local admission default-off independent of body');
    Controller.HeaderFilterAllowed:=True;Controller.InputAllowed:=False;
    Check(not Controller.HeaderFilterInputEnabled,'global native owner retirement denies new header even when opt-in remains');
    Controller.InputAllowed:=True;Check(Controller.HeaderFilterInputEnabled,'fresh local permission only is not native authority');
    OldTicket:=Controller.HeaderFilterAdmissionEpoch;
    Controller.InputAllowed:=False;Controller.InputAllowed:=True;
    Check((OldTicket<>0)and(Controller.HeaderFilterAdmissionEpoch<>OldTicket),'global false true revokes even after terminal');
    OldTicket:=Controller.HeaderFilterAdmissionEpoch;
    Controller.HeaderFilterAllowed:=False;Controller.HeaderFilterAllowed:=True;
    Check(Controller.HeaderFilterAdmissionEpoch<>OldTicket,'header permission false true revokes old local admission');
    OldTicket:=Controller.HeaderFilterAdmissionEpoch;Controller.InvalidateReceipts;
    Check(Controller.HeaderFilterAdmissionEpoch<>OldTicket,'explicit local invalidation revokes copied terminal admission')
  finally Controller.Free end;

  Admission.Cut;OldTicket:=Admission.Epoch;
  Check(Admission.Matches(OldTicket),'exact initial local admission identity');
  Admission.Cut;Check(not Admission.Matches(OldTicket),'same actual native pair cannot repair local registration change');
  OtherAdmission.Cut;Check(not OtherAdmission.Matches(OldTicket)and not OtherAdmission.Matches(Admission.Epoch),'new controller admission cannot alias old receiver registration');
  Fence.Initialize;Ticket:=Fence.BeginDown;
  Check((Ticket<>0)and Fence.DownOuter and not Fence.Capturable(Ticket)and not Fence.Current(Ticket),
    'Down outer is negative even before raw delivery');
  Fence.DownAccepted(Ticket);Fence.Finish(Ticket);
  Check(Fence.BeginUp=Ticket,'only accepted Down outer admits original Up continuity');
  Fence.RawUp(Ticket);Check(Fence.Capturable(Ticket)and not Fence.Current(Ticket),'raw Up callback only captures witness, not post authority');
  Fence.RawReturn(Ticket,True);Check(not Fence.Current(Ticket)and Fence.ExpectRelease(Ticket),'accepted Up still waits exact release');
  Check(Fence.ObserveRelease and not Fence.Current(Ticket),'own capture release still waits last outer end');
  Fence.Finish(Ticket);Check(Fence.Current(Ticket),'exact original pair settles only after full outer');
  OldTicket:=Ticket;Fence.Cut;Check(not Fence.Current(OldTicket),'newer discrete/lifecycle cut revokes old completed pair');

  Ticket:=Fence.BeginDown;Fence.Cut;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);
  Check(Fence.BeginUp=0,'nested meaningful Down cut cannot be repaired by old callback or Up');
  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);Check(Fence.BeginUp=Ticket,'fresh independent pair only');
  Fence.RawUp(Ticket);Fence.Cut;Fence.RawReturn(Ticket,True);Fence.ExpectRelease(Ticket);Fence.ObserveRelease;Fence.Finish(Ticket);
  Check(not Fence.Current(Ticket),'nested meaningful Up cut remains sticky after old release and unwind');

  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);Fence.BeginUp;
  Fence.RawUp(Ticket);Fence.RawReturn(Ticket,True);Fence.ExpectRelease(Ticket);Fence.Finish(Ticket);
  Check(not Fence.Current(Ticket),'missing actual capture release denies even after outer');
  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);Fence.BeginUp;
  Fence.RawUp(Ticket);Fence.RawReturn(Ticket,False);Fence.Finish(Ticket);
  Check(not Fence.Current(Ticket),'raw unhandled Up never settles');
  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);Fence.BeginUp;
  Fence.RawUp(Ticket);Fence.RawReturn(Ticket,True);Fence.ExpectRelease(Ticket);
  Check(Fence.ObserveRelease and not Fence.ObserveRelease,'duplicate capture release is not another valid observation');
  Fence.Cut;Fence.Finish(Ticket);Check(not Fence.Current(Ticket),'duplicate/unexpected capture loss revokes instead of reusing token');
  Check(not Fence.Capturable(OldTicket)and not Fence.Current(OldTicket),'old exact token never aliases a newer pair');
  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Cut;Fence.Finish(Ticket);
  Check(Fence.BeginUp=0,'unhandled default chain cuts before surrender of native adapter');
  Ticket:=Fence.BeginDown;Fence.DownAccepted(Ticket);Fence.Finish(Ticket);Fence.BeginUp;
  Fence.RawUp(Ticket);Fence.RawReturn(Ticket,True);Fence.ExpectRelease(Ticket);Fence.ObserveRelease;Fence.Cut;Fence.Finish(Ticket);
  Check(not Fence.Current(Ticket),'reentrant close or visibility loss before outer end stays revoked')
end;

begin
  try
    Run;
    if Checks<>45 then raise Exception.Create('unexpected owner header filter test count');
    Writeln('PASS total ',Checks)
  except on E:Exception do begin Writeln('FAIL ',E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
