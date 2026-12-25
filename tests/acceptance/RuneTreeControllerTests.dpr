// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTreeControllerTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads,{$ENDIF}
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneErrors,RuneBridge,RuneHostController,RuneTreeModel,RuneTreePages,RuneTreeController,RuneTreePageScope,RuneWireUtf8;

const Tree='{"kind":"form","name":"Root","w":480,"h":340,"children":['+
  '{"kind":"tree","name":"First","x":4,"y":4,"w":220,"h":320,"data_nav":{"title":"First"}},'+
  '{"kind":"tree","name":"Second","x":230,"y":4,"w":220,"h":320,"data_nav":{"title":"Second"}}]}';
var Checks:Integer;

type
  TJobState=record
    Calls:Integer;
    Receipt:TRuneTreePageReceipt;
    CloseBlocked,DestroyBlocked,ReadBlocked,RawPatchDenied,RawGetDenied:Boolean;
  end;
  PJobState=^TJobState;
  TJob=class(TInterfacedObject,IRuneTreePageCancellation)
  private
    FState:PJobState;
    FDoc:TRuneHostController;
    FScope:TRuneTreeController;
  public
    constructor Create(S:PJobState;Doc:TRuneHostController;Scope:TRuneTreeController);
    procedure Cancel(const Receipt:TRuneTreePageReceipt);
  end;
  TOwner=class(TComponent)
  public
    Events:Integer;
    procedure Observe(Sender:TObject;const E:TRuneHostEvent);
  end;
  TRefProbe=class(TObject,IRuneTreePageCancellation)
  public
    Doc:TRuneHostController;
    Scope:TRuneTreeController;
    Armed,PatchDenied,GetDenied:Boolean;
    Refs,Adds,Releases,Cancels:Integer;
    function QueryInterface({$IFDEF FPC}constref{$ELSE}const{$ENDIF} IID:TGUID;out Obj):HResult;
      {$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    function _AddRef:Integer;{$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    function _Release:Integer;{$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    procedure Cancel(const Receipt:TRuneTreePageReceipt);
  end;

procedure Need(Condition:Boolean;const Name:string);
begin
  if not Condition then raise ERuneError.Create(Name);
  Inc(Checks)
end;

constructor TJob.Create(S:PJobState;Doc:TRuneHostController;Scope:TRuneTreeController);
begin inherited Create;FState:=S;FDoc:=Doc;FScope:=Scope end;

procedure TJob.Cancel(const Receipt:TRuneTreePageReceipt);
var Required:Cardinal;Entered:Boolean;Code:Integer;Data:array[0..4095]of Byte;
  Patch:UTF8String;
begin
  Inc(FState^.Calls);FState^.Receipt:=Receipt;
  try FDoc.Close except on ERuneBridgeBusyError do FState^.CloseBlocked:=True end;
  try FScope.Free except on ERuneError do FState^.DestroyBlocked:=True end;
  try FDoc.ReadControl('First') except on ERuneBridgeBusyError do FState^.ReadBlocked:=True end;
  // Actual callback executes during registry Finish/cancel, when Scope.Busy
  // is true; neither raw API may enter native with a forged/unissued permit.
  Patch:=WireEncode('{"op":"install","snapshot":{"nodes":[],"selection":"clear"}}');
  Code:=FDoc.OwnerTreeRawPatch(FScope,FScope.Attachment,Default(TRuneTreeRawPermit),Patch,
    PAnsiChar(@Data[0]),Length(Data),Required,Entered);
  FState^.RawPatchDenied:=(Code=RUNE_STALE)and not Entered and(Required=0);
  Code:=FDoc.OwnerTreeRawGet(FScope,FScope.Attachment,Default(TRuneTreeRawPermit),PAnsiChar(@Data[0]),Length(Data),Required);
  FState^.RawGetDenied:=(Code=RUNE_STALE)and(Required=0)
end;

procedure TOwner.Observe(Sender:TObject;const E:TRuneHostEvent);
begin Inc(Events) end;

function TRefProbe.QueryInterface({$IFDEF FPC}constref{$ELSE}const{$ENDIF} IID:TGUID;out Obj):HResult;
begin if GetInterface(IID,Obj)then Result:=0 else Result:=HResult($80004002) end;

function TRefProbe._AddRef:Integer;
var Required:Cardinal;Entered:Boolean;Code:Integer;Patch:UTF8String;
begin
  Inc(Adds);
  if Armed then
  begin
    Patch:=WireEncode('{"op":"install","snapshot":{"nodes":[],"selection":"clear"}}');
    Code:=Doc.OwnerTreeRawPatch(Scope,Scope.Attachment,Default(TRuneTreeRawPermit),Patch,nil,0,Required,Entered);
    PatchDenied:=(Code=RUNE_STALE)and not Entered and(Required=0);
    Code:=Doc.OwnerTreeRawGet(Scope,Scope.Attachment,Default(TRuneTreeRawPermit),nil,0,Required);
    GetDenied:=(Code=RUNE_STALE)and(Required=0);
    raise ERuneError.Create('Neutral AddRef failure during actual typed bind')
  end;
  Inc(Refs);Result:=Refs
end;

function TRefProbe._Release:Integer;
begin Inc(Releases);Dec(Refs);Result:=Refs end;
procedure TRefProbe.Cancel(const Receipt:TRuneTreePageReceipt);
begin Inc(Cancels) end;

function Key(const S:string):TRuneTreeKey;
begin Result:=TRuneTreeKey.FromWire(S) end;

function Outline(const ReqA,ReqB:string):TRuneTreeSnapshot;
var Children:TRuneTreeChildren;
begin
  Result:=Default(TRuneTreeSnapshot);SetLength(Result.Nodes,2);
  if ReqA=''then Children:=TRuneTreeChildren.Complete else Children:=TRuneTreeChildren.Loading(Key(ReqA));
  Result.Nodes[0]:=TRuneTreeNode.Root(Key('branch.a'),'Repeated',Children);
  if ReqB=''then Children:=TRuneTreeChildren.Complete else Children:=TRuneTreeChildren.Loading(Key(ReqB));
  Result.Nodes[1]:=TRuneTreeNode.Root(Key('branch.b'),'Repeated',Children);
  Result.Selection:=TRuneTreeSelection.Clear
end;

procedure Run;
var D:TRuneHostController;A,B,C,Q:TRuneTreeController;Owner:TOwner;Fault:TRefProbe;
  PubA,PubB,P:TRuneTreePublishResult;S:TRuneTreeReadResult;
  OldA,OldB,NewB,Other,Fresh,QOld,QFault:TRuneTreePageReceipt;
  SA,SB,SN,SO,SF,SQ:TJobState;WA,WB,WN,WO,WF,WQ,WBad:IRuneTreePageCancellation;
  Debt:TRuneTreePageRetirements;Failed:Boolean;V:TRuneTreeVersion;BindResult:TRuneTreeBindResult;
begin
  D:=TRuneHostController.Create(nil);Owner:=TOwner.Create(nil);A:=nil;B:=nil;C:=nil;Q:=nil;Fault:=nil;
  try
    SA:=Default(TJobState);SB:=Default(TJobState);SN:=Default(TJobState);SO:=Default(TJobState);SF:=Default(TJobState);
    D.LoadTree(Tree);D.OnControlEvent:=Owner.Observe;
    A:=TRuneTreeController.Create(D,'First');B:=TRuneTreeController.Create(D,'Second');
    Failed:=False;try C:=TRuneTreeController.Create(D,'First')except on ERuneError do Failed:=True end;
    Need(Failed and(C=nil),'duplicate exact document mount refused');
    PubA:=A.Install(Outline('request.a','request.b'));
    PubB:=B.Install(Outline('other.a',''));
    Need((PubA.Outcome=rtrAccepted)and(PubB.Outcome=rtrAccepted),'real actual native installs');
    Need((Length(PubA.Publication.Current)=2)and(Length(PubB.Publication.Current)=1),'full ordered actual pending reports');
    OldA:=PubA.Publication.Current[0];OldB:=PubA.Publication.Current[1];Other:=PubB.Publication.Current[0];
    Need(OldA.ParentKey.Wire='branch.a','actual first ordered identity');
    WA:=TJob.Create(@SA,D,A);WB:=TJob.Create(@SB,D,A);WO:=TJob.Create(@SO,D,B);
    Need(A.BindPageWork(OldA,WA).Outcome=rtwBound,'bind actual first job before start');
    Need(A.BindPageWork(OldB,WB).Outcome=rtwBound,'bind actual second job');
    Need(B.BindPageWork(Other,WO).Outcome=rtwBound,'independent exact second mount job');
    Need(A.BindPageWork(Other,WO).Outcome=rtwRejected,'alien receipt no work');
    S:=A.ReadState;Need((S.Outcome=rtrAccepted)and not S.State.Interactive and
      S.State.Version.Matches(PubA.Publication.Version),'actual native passive state exact');
    V:=PubA.Publication.Version;Inc(V.Revision);
    P:=A.ReplaceAt(V,Outline('alien',''));
    Need((P.Outcome=rtrStale)and(SA.Calls=0)and(SB.Calls=0),'stale exact turn no call/cancel');
    P:=A.CompletePage(OldA,Outline('','request.next.b'));
    Need((P.Outcome=rtrAccepted)and(Length(P.Retired)=2),'actual complete retires exact old list');
    Need((P.Retired[0].Kind=rprCompleted)and(P.Retired[1].Kind=rprCanceled)and
      (SA.Calls=0)and(SB.Calls=1)and SB.Receipt.Matches(OldB),'actual complete excludes completed job');
    Need(SB.CloseBlocked and SB.DestroyBlocked and SB.ReadBlocked and SB.RawPatchDenied and SB.RawGetDenied,'real old cancellation cannot reenter host lifecycle/read/raw');
    Need(SO.Calls=0,'independent mount not canceled by first replacement');
    NewB:=P.Publication.Current[0];WN:=TJob.Create(@SN,D,A);
    Need(A.BindPageWork(NewB,WN).Outcome=rtwBound,'bind new exact request');
    Need(A.CompletePage(OldA,Outline('','')).Outcome=rtrStale,'spent prior completion not replayed');
    Failed:=False;try D.LoadTree('{')except on ERuneError do Failed:=True end;
    Need(Failed,'native rejected replacement');S:=A.ReadState;
    Need((S.Outcome=rtrAccepted)and S.State.Version.Matches(P.Publication.Version)and
      (SN.Calls=0)and(SO.Calls=0),'rejected native load preserves both source registries');
    D.LoadTree(Tree); // actual accepted document replacement, no fake lifecycle notification
    Debt:=A.TakeRetiredPages;
    Need((Length(Debt)=1)and Debt[0].Receipt.Matches(NewB)and(SN.Calls=1),'accepted load retires exact first scope');
    Need(SN.CloseBlocked and SN.DestroyBlocked and SN.ReadBlocked and SN.RawPatchDenied and SN.RawGetDenied,'terminal first scope cancellation guarded');
    Debt:=B.TakeRetiredPages;
    Need((Length(Debt)=1)and Debt[0].Receipt.Matches(Other)and(SO.Calls=1),'accepted load retires exact second scope');
    Need((Length(A.TakeRetiredPages)=0)and(A.ReadState.Outcome=rtrStale),'retired scope cannot revive or replay');
    C:=TRuneTreeController.Create(D,'First');P:=C.Install(Outline('fresh.a',''));
    Need((P.Outcome=rtrAccepted)and(P.Publication.Version.Generation<>PubA.Publication.Version.Generation),'fresh native owner generation');
    Fresh:=P.Publication.Current[0];WF:=TJob.Create(@SF,D,C);
    Need(C.BindPageWork(Fresh,WF).Outcome=rtwBound,'fresh exact source job');
    Q:=TRuneTreeController.Create(D,'Second');P:=Q.Install(Outline('prior.q','fault.q'));
    Need(P.Outcome=rtrAccepted,'independent actual typed AddRef fixture install: outcome='+
      IntToStr(Ord(P.Outcome))+', native='+IntToStr(P.NativeStatus)+', error='+P.ErrorClass);
    // This real fresh-process sequence crosses the global native generation
    // decimal width at Q's Install between its size probe and commit.
    // No fabricated generation, counter override or extra native query.
    Need(Length(UIntToStr(P.Publication.Version.Generation))>
      Length(UIntToStr(Fresh.Expected.Generation)), 'actual generation width boundary crossed');
    Writeln('PASS owner tree generation width ',Length(UIntToStr(Fresh.Expected.Generation)),
      ' -> ',Length(UIntToStr(P.Publication.Version.Generation)));
    QOld:=P.Publication.Current[0];QFault:=P.Publication.Current[1];SQ:=Default(TJobState);
    WQ:=TJob.Create(@SQ,D,Q);Need(Q.BindPageWork(QOld,WQ).Outcome=rtwBound,'prior actual source job');
    Fault:=TRefProbe.Create;Fault.Doc:=D;Fault.Scope:=Q;WBad:=Fault;Fault.Armed:=True;
    BindResult:=Q.BindPageWork(QFault,WBad);
    Need((BindResult.Outcome=rtwUncertain)and(Length(BindResult.Retired)=2)and
      (BindResult.Retired[0].Kind=rprCanceled)and(BindResult.Retired[1].Kind=rprNoWork),'actual uncertain bind retires exact known old only');
    Need(Fault.PatchDenied and Fault.GetDenied and(Fault.Releases=0)and(Fault.Cancels=0)and(SQ.Calls=1),
      'actual AddRef reentry cannot gain raw authority or speculative release/cancel');
    Need((Q.ReadState.Outcome=rtrStale)and(SF.Calls=0),'failed exact scope retires, independent scope survives');
    Fault.Armed:=False;WBad:=nil;Need(Fault.Releases=1,'caller releases only its own interface');
    D.Close;Debt:=C.TakeRetiredPages;
    Need((Length(Debt)=1)and Debt[0].Receipt.Matches(Fresh)and(SF.Calls=1),'actual host close retires exact job');
    Need(SF.CloseBlocked and SF.DestroyBlocked and SF.ReadBlocked and SF.RawPatchDenied and SF.RawGetDenied,'actual host-close cleanup reentry guarded');
    Need((C.ReadState.Outcome=rtrStale)and(Owner.Events=0),'no passive stock or source callback emitted');
    Need((SA.Calls=0)and(SB.Calls=1)and(SN.Calls=1)and(SO.Calls=1)and(SF.Calls=1),'no inferred or duplicated old source work')
  finally WBad:=nil;Q.Free;C.Free;B.Free;A.Free;D.Free;Owner.Free;Fault.Free end
end;

begin
  try Run;Writeln('PASS owner tree controller ',Checks,' checks')
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
