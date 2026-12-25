// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTreePageScopeTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneErrors,RuneTreeModel,RuneTreePages,RuneTreePageScope;
type
  TProbe=class(TRuneTreePageScope)
  public
    procedure Start;
    procedure Stop;
    function Issue(Kind:TRuneTreeRawKind):TRuneTreeRawPermit;
    procedure Discard(const Permit:TRuneTreeRawPermit);
    function Book:TRuneTreePageRegistry;
  end;
  TWork=class(TInterfacedObject,IRuneTreePageCancellation)
  public
    Scope:TProbe;
    Spent:TRuneTreeRawPermit;
    Calls:Integer;
    PatchDenied,GetDenied,SpentDenied:Boolean;
    procedure Cancel(const Receipt:TRuneTreePageReceipt);
  end;
var Checks:Integer;

procedure Need(Condition:Boolean;const Name:string);
begin if not Condition then raise ERuneError.Create(Name);Inc(Checks) end;
procedure TProbe.Start;begin BeginOperation end;
procedure TProbe.Stop;begin EndOperation end;
function TProbe.Issue(Kind:TRuneTreeRawKind):TRuneTreeRawPermit;begin Result:=ReserveRawCall(Kind) end;
procedure TProbe.Discard(const Permit:TRuneTreeRawPermit);begin DiscardRawCall(Permit) end;
function TProbe.Book:TRuneTreePageRegistry;begin Result:=PageRegistry end;

procedure TWork.Cancel(const Receipt:TRuneTreePageReceipt);
var Ignored:TRuneTreeRawPermit;
begin
  Inc(Calls);
  try Ignored:=Scope.Issue(rtrkPatch)except on ERuneError do PatchDenied:=True end;
  try Ignored:=Scope.Issue(rtrkGet)except on ERuneError do GetDenied:=True end;
  SpentDenied:=not Scope.ConsumeRawCall(Scope.Attachment,rtrkPatch,Spent)
end;
function Receipt(Revision:UInt64;const Request:string):TRuneTreePageReceipt;
begin
  Result:=Default(TRuneTreePageReceipt);Result.Expected.Generation:=100;Result.Expected.Revision:=Revision;
  Result.ParentKey:=TRuneTreeKey.FromWire('root');Result.Request:=TRuneTreeKey.FromWire(Request)
end;
function Pub(Revision:UInt64;const Old,New:array of TRuneTreePageReceipt):TRuneTreePublication;
var I:Integer;
begin
  Result:=Default(TRuneTreePublication);Result.Version.Generation:=100;Result.Version.Revision:=Revision;
  SetLength(Result.Retired,Length(Old));SetLength(Result.Current,Length(New));
  for I:=0 to High(Old)do Result.Retired[I]:=Old[I];for I:=0 to High(New)do Result.Current[I]:=New[I]
end;

procedure Run;
var A,B:TProbe;P,Q,Old:TRuneTreeRawPermit;T:TRuneTreePublicationTurn;Ret:TRuneTreePageRetirements;
  R,Next:TRuneTreePageReceipt;W:IRuneTreePageCancellation;Job:TWork;E:string;Failed:Boolean;
begin
  A:=TProbe.Create;B:=TProbe.Create;
  try
    A.BindNativeAttachment(1);B.BindNativeAttachment(1); // colliding numeric attachment only in this pure test
    A.Start;B.Start;
    P:=A.Issue(rtrkGet);Q:=B.Issue(rtrkGet);
    Need(not A.ConsumeRawCall(1,rtrkGet,Q),'foreign scope same local numeric id rejected');
    Need(not A.ConsumeRawCall(1,rtrkPatch,P),'wrong raw kind rejected');
    Need(not A.ConsumeRawCall(2,rtrkGet,P),'alien attachment rejected');
    Need(not A.ConsumeRawCall(1,rtrkGet,Default(TRuneTreeRawPermit)),'default permit rejected');
    A.Discard(Q); // alien discard must not consume exact live P
    Need(A.ConsumeRawCall(1,rtrkGet,P),'exact same scope get permit usable once');
    Need(not A.ConsumeRawCall(1,rtrkGet,P),'spent get permit rejected');
    Need(B.ConsumeRawCall(1,rtrkGet,Q),'other exact scope remains usable');
    P:=A.Issue(rtrkGet);Old:=P;A.Discard(P);
    Need(not A.ConsumeRawCall(1,rtrkGet,Old),'explicit discard consumes unused permit');
    P:=A.Issue(rtrkGet);Need(not A.ConsumeRawCall(1,rtrkGet,Old),'old discarded serial cannot consume fresh');
    Need(A.ConsumeRawCall(1,rtrkGet,P),'fresh exact get');
    Failed:=False;try P:=A.Issue(rtrkPatch)except on ERuneError do Failed:=True end;
    Need(Failed,'busy scope alone does not authorize patch');
    B.Stop;A.Stop;
    A.Start;
    R:=Receipt(1,'old');
    Need(A.Book.BeginPublication(1,rtpkInstall,Default(TRuneTreeVersion),Default(TRuneTreePageReceipt),T),'exact prepared native turn');
    P:=A.Issue(rtrkPatch);Need(A.ConsumeRawCall(1,rtrkPatch,P),'first preflight permit');
    Failed:=False;try Q:=A.Issue(rtrkGet)except on ERuneError do Failed:=True end;
    Need(Failed,'no get while registry patch native turn active');
    Q:=A.Issue(rtrkPatch);Need(not A.ConsumeRawCall(1,rtrkPatch,P),'size permit cannot consume actual call');
    Need(A.ConsumeRawCall(1,rtrkPatch,Q),'distinct exact actual call permit');
    Need(A.Book.FinishPublication(T,rtnAccepted,Pub(1,[],[R]),Ret)=rtrAccepted,'prepared install bookkeeping');
    A.Stop;
    Job:=TWork.Create;W:=Job;Job.Scope:=A;Job.Spent:=Q;
    A.Start;Need(A.Book.BindWork(1,R,W,Ret,E)=rtwBound,'bind actual interface source');A.Stop;
    A.Start;Next:=Receipt(2,'next');
    Need(A.Book.BeginPublication(1,rtpkReplace,R.Expected,Default(TRuneTreePageReceipt),T),'replace prepared');
    P:=A.Issue(rtrkPatch);Need(A.ConsumeRawCall(1,rtrkPatch,P),'replace native permit');Job.Spent:=P;
    Need(A.Book.FinishPublication(T,rtnAccepted,Pub(2,[R],[Next]),Ret)=rtrAccepted,'replace exact completion');
    Need((Job.Calls=1)and Job.PatchDenied and Job.GetDenied and Job.SpentDenied,'actual old cancellation cannot issue/consume raw permit during Finish');
    A.Stop;
    A.RetireNativeAttachment(2);Need(A.Attachment=1,'alien terminal nonmutating');
    A.RetireNativeAttachment(1);Ret:=A.TakeRetiredPages;
    Need((Length(Ret)=1)and Ret[0].Receipt.Matches(Next)and(Ret[0].Kind=rprNoWork),'exact terminal debt detached once');
    Need(Length(A.TakeRetiredPages)=0,'terminal report one-use');
    Failed:=False;try A.BindNativeAttachment(2)except on ERuneError do Failed:=True end;
    Need(Failed,'retired scope cannot reattach');
    B.RetireNativeAttachment(1);Need(Length(B.TakeRetiredPages)=0,'other empty scope terminal');
  finally
    if A.Attachment<>0 then A.RetireNativeAttachment(A.Attachment);
    if B.Attachment<>0 then B.RetireNativeAttachment(B.Attachment);
    A.Free;B.Free
  end
end;

begin
  try Run;Writeln('PASS owner tree page scope ',Checks,' checks')
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
