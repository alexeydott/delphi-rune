// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTreePagesTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}

uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneErrors, RuneTreeModel, RuneTreePages;

type
  TWorkState = record
    Count: Integer;
    Last: TRuneTreePageReceipt;
    BusySeen, ReentryRejected, DestroyRejected: Boolean;
    ReleaseCount: Integer;
    ReleaseBusySeen, ReleaseReentryRejected, ReleaseDestroyRejected: Boolean;
  end;
  PWorkState = ^TWorkState;

  TWork = class(TInterfacedObject, IRuneTreePageCancellation)
  private
    FState: PWorkState;
    FRegistry: TRuneTreePageRegistry;
    FFail, FReenter, FReleaseProbe, FThrowRelease: Boolean;
  public
    constructor Create(State: PWorkState; Registry: TRuneTreePageRegistry;
      FailCancel, Reenter: Boolean; ReleaseProbe: Boolean = False;
      ThrowRelease: Boolean = False);
    destructor Destroy; override;
    procedure Cancel(const Receipt: TRuneTreePageReceipt);
  end;

  // Actual custom refcount implementation with deliberately uncertain
  // acquisition, not a fake registry callback. Test owns object memory.
  TAddRefFault = class(TObject, IRuneTreePageCancellation)
  public
    Registry: TRuneTreePageRegistry;
    Armed, IncreaseBeforeThrow, BusySeen, ReentryRejected, DestroyRejected: Boolean;
    RefCount, AddCalls, ReleaseCalls, CancelCalls: Integer;
    function QueryInterface({$IFDEF FPC}constref{$ELSE}const{$ENDIF} IID: TGUID; out Obj): HResult;
      {$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    function _AddRef: Integer; {$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    function _Release: Integer; {$IFDEF MSWINDOWS}stdcall{$ELSE}{$IFDEF FPC}cdecl{$ELSE}stdcall{$ENDIF}{$ENDIF};
    procedure Cancel(const Receipt: TRuneTreePageReceipt);
  end;

var Pass: Integer;

procedure Check(Condition: Boolean; const Name: string);
begin
  if not Condition then raise ERuneError.Create(Name);
  Inc(Pass)
end;

function TAddRefFault.QueryInterface({$IFDEF FPC}constref{$ELSE}const{$ENDIF} IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID,Obj) then Result:=0 else Result:=HResult($80004002)
end;

function TAddRefFault._AddRef: Integer;
var Retired: TRuneTreePageRetirements;
begin
  Inc(AddCalls);
  if Armed then
  begin
    BusySeen:=Registry.Busy;
    try Registry.Retire(Registry.Attachment,Retired)
    except on ERuneError do ReentryRejected:=True end;
    try Registry.Free
    except on ERuneError do DestroyRejected:=True end;
    if IncreaseBeforeThrow then Inc(RefCount);
    raise ERuneError.Create('Neutral AddRef effect uncertain')
  end;
  Inc(RefCount); Result:=RefCount
end;

function TAddRefFault._Release: Integer;
begin
  Inc(ReleaseCalls); Dec(RefCount); Result:=RefCount
end;

procedure TAddRefFault.Cancel(const Receipt: TRuneTreePageReceipt);
begin Inc(CancelCalls) end;

function Bind(Reg: TRuneTreePageRegistry; Attachment: UInt64;
  const Receipt: TRuneTreePageReceipt; const Work: IRuneTreePageCancellation): Boolean;
var Retired: TRuneTreePageRetirements; ErrorClass: string; Outcome: TRuneTreeWorkBindResult;
begin
  Outcome:=Reg.BindWork(Attachment,Receipt,Work,Retired,ErrorClass);
  if (Outcome=rtwUncertain) or (Length(Retired)<>0) or (ErrorClass<>'') then
    raise ERuneError.Create('Unexpected neutral ordinary bind uncertainty');
  Result:=Outcome=rtwBound
end;

constructor TWork.Create(State: PWorkState; Registry: TRuneTreePageRegistry;
  FailCancel, Reenter, ReleaseProbe, ThrowRelease: Boolean);
begin
  inherited Create;
  FState := State; FRegistry := Registry; FFail := FailCancel; FReenter := Reenter;
  FReleaseProbe := ReleaseProbe; FThrowRelease := ThrowRelease
end;

destructor TWork.Destroy;
var Retired: TRuneTreePageRetirements;
begin
  try
    if FReleaseProbe then
    begin
      Inc(FState^.ReleaseCount);
      FState^.ReleaseBusySeen := FRegistry.Busy;
      try FRegistry.Retire(FRegistry.Attachment, Retired)
      except on ERuneError do FState^.ReleaseReentryRejected := True end;
      try FRegistry.Free
      except on ERuneError do FState^.ReleaseDestroyRejected := True end;
      if FThrowRelease then raise ERuneError.Create('Neutral final release failure')
    end
  finally inherited Destroy end
end;

procedure TWork.Cancel(const Receipt: TRuneTreePageReceipt);
var Retired: TRuneTreePageRetirements;
begin
  Inc(FState^.Count);
  FState^.Last := Receipt;
  FState^.BusySeen := FRegistry.Busy;
  if FReenter then
  begin
    try FRegistry.Retire(FRegistry.Attachment, Retired)
    except on ERuneError do FState^.ReentryRejected := True end;
    try FRegistry.Free
    except on ERuneError do FState^.DestroyRejected := True end
  end;
  if FFail then raise ERuneError.Create('Neutral cancellation failure')
end;

function V(G,R:UInt64):TRuneTreeVersion;
begin
  Result.Generation := G; Result.Revision := R
end;

function R(G, Rev: UInt64; const Parent, Request: string): TRuneTreePageReceipt;
begin
  Result := Default(TRuneTreePageReceipt);
  Result.Expected := V(G,Rev);
  Result.ParentKey := TRuneTreeKey.FromWire(Parent);
  Result.Request := TRuneTreeKey.FromWire(Request)
end;

function P(G, Rev: UInt64; const Old, New: array of TRuneTreePageReceipt): TRuneTreePublication;
var I: Integer;
begin
  Result := Default(TRuneTreePublication);
  Result.Version := V(G, Rev);
  SetLength(Result.Retired, Length(Old));
  for I := 0 to High(Old) do Result.Retired[I] := Old[I];
  SetLength(Result.Current, Length(New));
  for I := 0 to High(New) do Result.Current[I] := New[I]
end;

procedure SafeFree(var Reg: TRuneTreePageRegistry);
var Retired: TRuneTreePageRetirements;
begin
  if Reg <> nil then
  begin
    if Reg.Attachment <> 0 then Reg.Retire(Reg.Attachment, Retired);
    FreeAndNil(Reg)
  end
end;

procedure TestExact;
var Reg:TRuneTreePageRegistry; OldB,OldA,NewA,NewC,Alien:TRuneTreePageReceipt;
  WB,WA,WN,WC:IRuneTreePageCancellation;
  SB,SA,SN,SC:TWorkState;
  Ret:TRuneTreePageRetirements; Current:TRuneTreePageReceipts; Failed:Boolean;
begin
  Reg := TRuneTreePageRegistry.Create;
  try
    SB:=Default(TWorkState);SA:=Default(TWorkState);SN:=Default(TWorkState);SC:=Default(TWorkState);
    Reg.Attach(10);
    Check(Reg.CanInstall(10),'fresh exact install');
    Check(not Reg.CanInstall(11),'alien install preflight');
    OldB:=R(High(UInt64),1,'branch.b','old.b');
    OldA:=R(High(UInt64),1,'branch.a','old.a');
    NewA:=R(High(UInt64),2,'branch.a','new.a');
    NewC:=R(High(UInt64),3,'branch.c','new.c');
    Check(Reg.AcceptInstall(10,P(High(UInt64),1,[],[OldB,OldA]),Ret)=rtrAccepted,'accepted install');
    Check(Length(Ret)=0,'install no old retirement');
    Current:=Reg.Current(10);
    Check((Length(Current)=2) and Current[0].Matches(OldB) and Current[1].Matches(OldA),'ordered full current');
    Current[0]:=NewA;
    Current:=Reg.Current(10);
    Check(Current[0].Matches(OldB),'detached current list');
    WB:=TWork.Create(@SB,Reg,False,False);
    WA:=TWork.Create(@SA,Reg,False,True);
    Check(Bind(Reg,10,OldB,WB),'bind exact B');
    Check(not Bind(Reg,10,OldB,WB),'duplicate same receipt rejected');
    Check(not Bind(Reg,10,OldA,WB),'same live handle cannot bind another receipt');
    Check(Bind(Reg,10,OldA,WA),'bind exact A');
    Check(not Bind(Reg,11,OldA,WA),'alien attachment nonmutating');
    Check(Reg.CanComplete(10,OldB),'exact complete preflight');
    Alien:=OldB; Alien.Request:=TRuneTreeKey.FromWire('alien');
    Check(not Reg.CanComplete(10,Alien),'alien complete preflight');
    Check(Reg.AcceptComplete(10,Alien,P(High(UInt64),2,[OldA],[NewA]),Ret)=rtrStale,'alien completion nonmutating');
    Check((Length(Ret)=0) and (SB.Count=0) and (SA.Count=0),'no alien cancellation');
    Check(Reg.LoseAccepted(10,V(High(UInt64),1),True,Alien,Ret)=rtrStale,'alien completed loss nonmutating');
    Check(Reg.AcceptComplete(10,OldB,P(High(UInt64),2,[OldA],[NewA]),Ret)=rtrAccepted,'exact page accepted');
    Check((Length(Ret)=2) and Ret[0].Receipt.Matches(OldB) and (Ret[0].Kind=rprCompleted),'completed work not canceled');
    Check(Ret[1].Receipt.Matches(OldA) and (Ret[1].Kind=rprCanceled),'other exact work canceled');
    Check((SB.Count=0) and (SA.Count=1) and SA.Last.Matches(OldA),'one actual cancel');
    Check(SA.BusySeen and SA.ReentryRejected and SA.DestroyRejected,'cancel reentry/destruction rejected');
    Check(not Reg.CanComplete(10,OldB),'old consumed receipt stale');
    Check(not Bind(Reg,10,OldA,WA),'old receipt cannot bind');
    WN:=TWork.Create(@SN,Reg,False,False);
    Check(Bind(Reg,10,NewA,WN),'new exact work binding');
    Check(Reg.AcceptReplace(11,V(High(UInt64),2),P(High(UInt64),3,[NewA],[NewC]),Ret)=rtrStale,'alien replacement no mutation');
    Check(SN.Count=0,'alien replacement no cancel');
    Check(Reg.AcceptReplace(10,V(High(UInt64),2),P(High(UInt64),3,[NewA],[NewC]),Ret)=rtrAccepted,'exact replacement');
    Check((Length(Ret)=1) and (SN.Count=1) and SN.Last.Matches(NewA),'exact replacement retirement once');
    Check(Reg.Version.Matches(V(High(UInt64),3)),'exact new version');
    WC:=TWork.Create(@SC,Reg,False,False);
    Check(Bind(Reg,10,NewC,WC),'new C work');
    Check(Reg.Retire(10,Ret),'exact attachment retire');
    Check((Length(Ret)=1) and (Ret[0].Kind=rprCanceled) and (SC.Count=1),'ordinary retire cancels once');
    Check(not Reg.Retire(10,Ret),'repeat stale retire');
    Check(SC.Count=1,'no duplicate cancel');
    Failed:=False;
    try Reg.Attach(10) except on ERuneError do Failed:=True end;
    Check(Failed,'attachment ABA rejected');
    Reg.Attach(11);
    Check(Reg.CanInstall(11),'monotone fresh attachment');
    Check(Reg.Retire(11,Ret) and (Length(Ret)=0),'empty attachment ordinary retire')
  finally SafeFree(Reg) end
end;

procedure TestBadPrior;
var Reg:TRuneTreePageRegistry; B,A,N:TRuneTreePageReceipt;
  WB,WA:IRuneTreePageCancellation; SB,SA:TWorkState;
  Ret:TRuneTreePageRetirements;
begin
  Reg:=TRuneTreePageRegistry.Create;
  try
    SB:=Default(TWorkState);SA:=Default(TWorkState);
    Reg.Attach(1);
    B:=R(100,1,'b','old.b');A:=R(100,1,'a','old.a');N:=R(100,2,'n','new');
    Check(Reg.AcceptInstall(1,P(100,1,[],[B,A]),Ret)=rtrAccepted,'bad-prior setup');
    WB:=TWork.Create(@SB,Reg,True,False);
    WA:=TWork.Create(@SA,Reg,False,False);
    Check(Bind(Reg,1,B,WB) and Bind(Reg,1,A,WA),'bind independent jobs');
    Check(Reg.AcceptReplace(1,V(100,1),P(100,2,[A,B],[N]),Ret)=rtrUncertain,'wrong retirement order is uncertain accepted response');
    Check((Length(Ret)=2) and Ret[0].Receipt.Matches(B) and Ret[1].Receipt.Matches(A),'known prior order retained');
    Check((Ret[0].Kind=rprCancelFailed) and (Ret[0].ErrorClass<>'') and (SB.Count=1),'cancel failure reported once');
    Check((Ret[1].Kind=rprCanceled) and (SA.Count=1),'later exact job still canceled');
    Check((Reg.Attachment=0) and not Reg.Version.Valid,'uncertain retires attachment');
    Check(not Bind(Reg,1,N,WA),'uncertain no new job authority');
    Check(not Reg.Retire(1,Ret) and (SA.Count=1) and (SB.Count=1),'no replay after failure');
    Reg.Attach(2);
    B:=R(101,1,'b','old.b'); A:=R(101,1,'a','old.a'); N:=R(101,2,'n','old.a');
    Check(Reg.AcceptInstall(2,P(101,1,[],[B,A]),Ret)=rtrAccepted,'fresh after explicit retire');
    Check(Reg.AcceptReplace(2,V(101,1),P(101,2,[B,A],[N]),Ret)=rtrUncertain,'old pending token cannot reissue');
    Check((Length(Ret)=2) and (Ret[0].Kind=rprNoWork) and (Ret[1].Kind=rprNoWork),'no invented work cancellation');
    Reg.Attach(3);
    B:=R(102,1,'b','again.b'); A:=R(102,1,'a','again.a'); N:=R(102,2,'n','new');
    Check(Reg.AcceptInstall(3,P(102,1,[],[B,A]),Ret)=rtrAccepted,'missing-list setup');
    Check(Reg.AcceptReplace(3,V(102,1),P(102,2,[B],[N]),Ret)=rtrUncertain,'missing retired identity never accepted');
    Check((Length(Ret)=2) and (Reg.Attachment=0),'all known old receipts represented')
  finally SafeFree(Reg) end
end;

procedure TestLostOutput;
var Reg:TRuneTreePageRegistry; B,A:TRuneTreePageReceipt; WB,WA:IRuneTreePageCancellation;
  SB,SA:TWorkState; Ret:TRuneTreePageRetirements;
begin
  Reg:=TRuneTreePageRegistry.Create;
  try
    SB:=Default(TWorkState);SA:=Default(TWorkState);
    Reg.Attach(1);
    B:=R(200,1,'b','old.b');A:=R(200,1,'a','old.a');
    Check(Reg.AcceptInstall(1,P(200,1,[],[B,A]),Ret)=rtrAccepted,'lost output setup');
    WB:=TWork.Create(@SB,Reg,False,False);WA:=TWork.Create(@SA,Reg,False,False);
    Check(Bind(Reg,1,B,WB) and Bind(Reg,1,A,WA),'bind before source work');
    Check(Reg.LoseAccepted(2,V(200,1),True,B,Ret)=rtrStale,'alien accepted loss nonmutating');
    Check(Reg.LoseAccepted(1,V(200,2),True,B,Ret)=rtrStale,'wrong prior version nonmutating');
    Check((SB.Count=0) and (SA.Count=0),'no wrong-source cancel');
    Check(Reg.LoseAccepted(1,V(200,1),True,B,Ret)=rtrUncertain,'exact native completion accepted but output lost');
    Check((Length(Ret)=2) and (Ret[0].Kind=rprCompleted) and (SB.Count=0),'known completed excludes cancel');
    Check((Ret[1].Kind=rprCanceled) and (SA.Count=1),'other known work canceled');
    Check((Reg.Attachment=0) and not Reg.Version.Valid,'lost response retires exact binding');
    Reg.Attach(2);
    Check(Reg.LoseAccepted(2,V(50,0),False,B,Ret)=rtrStale,'partial invalid install version rejected');
    Check(Reg.LoseAccepted(2,Default(TRuneTreeVersion),False,B,Ret)=rtrUncertain,'exact accepted fresh install response lost');
    Check(Length(Ret)=0,'no invented work for lost install')
  finally SafeFree(Reg) end
end;

procedure TestFinalRelease(CompletedFirst: Boolean);
var Reg: TRuneTreePageRegistry; A,B,C: TRuneTreePageReceipt;
  WA,WB,WC: IRuneTreePageCancellation; SA,SB,SC: TWorkState;
  Ret: TRuneTreePageRetirements;
begin
  Reg := TRuneTreePageRegistry.Create;
  try
    SA := Default(TWorkState); SB := Default(TWorkState); SC := Default(TWorkState);
    Reg.Attach(1);
    A := R(300,1,'a','old.a'); B := R(300,1,'b','old.b'); C := R(300,1,'c','old.c');
    Check(Reg.AcceptInstall(1,P(300,1,[],[A,B,C]),Ret)=rtrAccepted,'release setup');
    WA := TWork.Create(@SA,Reg,False,False,True,True);
    WB := TWork.Create(@SB,Reg,True,False,True,False);
    WC := TWork.Create(@SC,Reg,False,False,True,False);
    Check(Bind(Reg,1,A,WA) and Bind(Reg,1,B,WB) and Bind(Reg,1,C,WC),'release bind');
    // Only the exact registry holds each reference during actual final release.
    WA := nil; WB := nil; WC := nil;
    Check((SA.ReleaseCount=0) and (SB.ReleaseCount=0) and (SC.ReleaseCount=0),'registry owns sole references');
    if CompletedFirst then
      Check(Reg.AcceptComplete(1,A,P(300,2,[B,C],[]),Ret)=rtrAccepted,'complete with final release fault')
    else
      Check(Reg.Retire(1,Ret),'retire with final release fault');
    Check((Length(Ret)=3) and Ret[0].Receipt.Matches(A) and Ret[1].Receipt.Matches(B) and
      Ret[2].Receipt.Matches(C),'all old receipts survive fault in original order');
    Check((SA.ReleaseCount=1) and (SB.ReleaseCount=1) and (SC.ReleaseCount=1),'all final releases exactly once');
    Check(SA.ReleaseBusySeen and SA.ReleaseReentryRejected and SA.ReleaseDestroyRejected and
      SB.ReleaseBusySeen and SB.ReleaseReentryRejected and SB.ReleaseDestroyRejected and
      SC.ReleaseBusySeen and SC.ReleaseReentryRejected and SC.ReleaseDestroyRejected,'final release reentry and destroy guarded');
    Check(Ret[0].ReleaseFailed and (Ret[0].ReleaseErrorClass<>'') and
      not Ret[1].ReleaseFailed and not Ret[2].ReleaseFailed,'release failure independently reported');
    if CompletedFirst then
      Check((Ret[0].Kind=rprCompleted) and (SA.Count=0),'completed excludes cancel even with release fault')
    else
      Check((Ret[0].Kind=rprCanceled) and (SA.Count=1),'successful cancel not misreported as release fault');
    Check((Ret[1].Kind=rprCancelFailed) and (SB.Count=1) and (Ret[1].ErrorClass<>''),'later independent cancel failure recorded');
    Check((Ret[2].Kind=rprCanceled) and (SC.Count=1),'final later exact job still canceled');
    Check(not Reg.Busy,'retirement completed leaves registry idle');
    if CompletedFirst then
      Check(Reg.Retire(1,Ret) and (Length(Ret)=0),'retire empty replacement without replay')
    else
      Check(not Reg.Retire(1,Ret),'repeat retired attachment rejected');
    Check((SA.ReleaseCount=1) and (SB.ReleaseCount=1) and (SC.ReleaseCount=1) and
      (SB.Count=1) and (SC.Count=1),'no repeated release or cancellation')
  finally SafeFree(Reg) end
end;

procedure TestNativeTurn;
var Reg,Other: TRuneTreePageRegistry; A,B: TRuneTreePageReceipt; WA,WB: IRuneTreePageCancellation;
  SA,SB: TWorkState; T,Alien,Old: TRuneTreePublicationTurn; Ret: TRuneTreePageRetirements;
  Pub: TRuneTreePublication; Failed: Boolean;
begin
  Reg:=TRuneTreePageRegistry.Create; Other:=TRuneTreePageRegistry.Create;
  try
    SA:=Default(TWorkState); SB:=Default(TWorkState);
    Reg.Attach(1); Other.Attach(1);
    A:=R(400,1,'a','old.a'); B:=R(400,1,'b','old.b');
    Check(Reg.AcceptInstall(1,P(400,1,[],[A,B]),Ret)=rtrAccepted,'native turn setup');
    Check(Other.AcceptInstall(1,P(400,1,[],[A,B]),Ret)=rtrAccepted,'alien equal attachment/version');
    WA:=TWork.Create(@SA,Reg,False,False); WB:=TWork.Create(@SB,Reg,False,False);
    Check(Bind(Reg,1,A,WA) and Bind(Reg,1,B,WB),'bind exact old work');
    Check(Reg.BeginPublication(1,rtpkComplete,A.Expected,A,T),'preallocate before exact raw complete');
    Check(Other.BeginPublication(1,rtpkComplete,A.Expected,A,Alien),'alien same local operation');
    Check(Reg.Busy and Other.Busy,'native turns locked');
    Check(Reg.FinishPublication(Alien,rtnAcceptedOutputLost,Default(TRuneTreePublication),Ret)=rtrStale,'foreign exact-looking turn nonmutating');
    Check(Reg.Busy and (Length(Ret)=0) and (SA.Count=0) and (SB.Count=0),'alien preserves prior debt');
    Failed:=False; try Reg.Retire(1,Ret) except on ERuneError do Failed:=True end;
    Check(Failed,'reentrant retirement blocked during raw/decode');
    Failed:=False; try Reg.Free except on ERuneError do Failed:=True end;
    Check(Failed,'destruction blocked during raw/decode');
    Check(Reg.FinishPublication(T,rtnKnownNoEffect,Default(TRuneTreePublication),Ret)=rtrNoEffect,'known native short/no-effect');
    Check((Length(Ret)=0) and not Reg.Busy and Reg.CanComplete(1,A) and (SA.Count=0) and (SB.Count=0),'short unchanged exact work');
    Check(Other.FinishPublication(Alien,rtnKnownNoEffect,Default(TRuneTreePublication),Ret)=rtrNoEffect,'other exact short');
    Old:=T;
    Check(Reg.BeginPublication(1,rtpkComplete,A.Expected,A,T),'new independent attempt after known short');
    Check(Reg.FinishPublication(Old,rtnAcceptedOutputLost,Default(TRuneTreePublication),Ret)=rtrStale,'spent old turn cannot retire new');
    // Genuine strict decoder error after externally classified native OK.
    Failed:=False;
    try Pub:=ReadRuneTreePublication('{"version":null}')
    except
      on ERuneError do
      begin
        Failed:=True;
        Check(Reg.FinishPublication(T,rtnAcceptedOutputLost,Default(TRuneTreePublication),Ret)=rtrUncertain,'accepted decoder fault retires prior reserve')
      end
    end;
    Check(Failed and (Length(Ret)=2) and Ret[0].Receipt.Matches(A) and Ret[1].Receipt.Matches(B),'preallocated exact debt output');
    Check((Ret[0].Kind=rprCompleted) and (SA.Count=0) and (Ret[1].Kind=rprCanceled) and (SB.Count=1),'known complete excludes work exactly');
    Check((Reg.Attachment=0) and not Reg.Busy and not Reg.Version.Valid,'no authority after accepted unreadable output');
    Check(Reg.FinishPublication(T,rtnAccepted,Pub,Ret)=rtrStale,'consumed accepted turn cannot replay');
    Check(Reg.Retire(1,Ret)=False,'retired old attachment no replay');
    Reg.Attach(2);
    A:=R(401,1,'a','u.a');B:=R(401,1,'b','u.b');
    Check(Reg.AcceptInstall(2,P(401,1,[],[A,B]),Ret)=rtrAccepted,'new exact authority');
    SA:=Default(TWorkState);SB:=Default(TWorkState);
    WA:=TWork.Create(@SA,Reg,False,False);WB:=TWork.Create(@SB,Reg,False,False);
    Check(Bind(Reg,2,A,WA) and Bind(Reg,2,B,WB),'new exact work');
    Check(Reg.BeginPublication(2,rtpkComplete,A.Expected,A,T),'unknown complete begin');
    Check(Reg.FinishPublication(T,rtnUnknown,Default(TRuneTreePublication),Ret)=rtrUncertain,'unknown native effect retires all prior');
    Check((Length(Ret)=2) and (Ret[0].Kind=rprCanceled) and (Ret[1].Kind=rprCanceled) and
      (SA.Count=1) and (SB.Count=1),'unknown effect cannot assume completed source');
    Check(not Reg.Busy and (Reg.Attachment=0),'unknown retires exact attachment')
  finally SafeFree(Other); SafeFree(Reg) end
end;

procedure TestAddRefFault(IncreaseBeforeThrow: Boolean);
var Reg:TRuneTreePageRegistry; A,B,C:TRuneTreePageReceipt; WA,WB,WC:IRuneTreePageCancellation;
  SA,SC:TWorkState; Bad:TAddRefFault; Ret:TRuneTreePageRetirements; ErrorClass:string;
  BeforeAdd,BeforeRelease,BeforeRef:Integer;
begin
  Reg:=TRuneTreePageRegistry.Create; Bad:=TAddRefFault.Create;
  try
    SA:=Default(TWorkState);SC:=Default(TWorkState);Reg.Attach(1);
    A:=R(500,1,'a','r.a');B:=R(500,1,'b','r.b');C:=R(500,1,'c','r.c');
    Check(Reg.AcceptInstall(1,P(500,1,[],[A,B,C]),Ret)=rtrAccepted,'AddRef setup');
    WA:=TWork.Create(@SA,Reg,False,False);WC:=TWork.Create(@SC,Reg,False,False);
    Check(Bind(Reg,1,A,WA) and Bind(Reg,1,C,WC),'prior known jobs');
    WB:=Bad;Bad.Registry:=Reg;Bad.IncreaseBeforeThrow:=IncreaseBeforeThrow;Bad.Armed:=True;
    BeforeAdd:=Bad.AddCalls;BeforeRelease:=Bad.ReleaseCalls;BeforeRef:=Bad.RefCount;
    Check(BeforeRef=1,'one actual caller interface reference');
    Check(Reg.BindWork(1,B,WB,Ret,ErrorClass)=rtwUncertain,'real throwing AddRef rejects authority');
    Check((ErrorClass<>'') and (Bad.AddCalls=BeforeAdd+1) and (Bad.ReleaseCalls=BeforeRelease),'exact failed acquisition no implicit Release');
    Check(Bad.BusySeen and Bad.ReentryRejected and Bad.DestroyRejected,'AddRef callback cannot reenter/destroy');
    Check((Length(Ret)=3) and Ret[0].Receipt.Matches(A) and Ret[1].Receipt.Matches(B) and Ret[2].Receipt.Matches(C),'preallocated old ordered result');
    Check((Ret[0].Kind=rprCanceled) and (Ret[1].Kind=rprNoWork) and (Ret[2].Kind=rprCanceled) and
      (SA.Count=1) and (SC.Count=1) and (Bad.CancelCalls=0),'prior exact jobs once, failed new job never canceled');
    Check((Reg.Attachment=0) and not Reg.Busy and not Reg.CanInstall(1),'uncertain acquisition retires owner');
    Check(Reg.BindWork(1,B,WB,Ret,ErrorClass)=rtwRejected,'no AddRef retry after uncertainty');
    Check((Bad.AddCalls=BeforeAdd+1) and (Bad.ReleaseCalls=BeforeRelease) and (Bad.CancelCalls=0),'spent failed bind no source replay');
    Bad.Armed:=False;WB:=nil;
    Check((Bad.ReleaseCalls=BeforeRelease+1) and (Bad.RefCount=Ord(IncreaseBeforeThrow)),'caller releases its own reference only')
    // Test independently owns object memory, so it can release the synthetic
    // uncertain acquired allocation without guessing or calling _Release again.
  finally WB:=nil;SafeFree(Reg);Bad.Free end
end;

begin
  try
    TestExact;
    TestBadPrior;
    TestLostOutput;
    TestFinalRelease(False);
    TestFinalRelease(True);
    TestNativeTurn;
    TestAddRefFault(False);
    TestAddRefFault(True);
    Writeln('RuneTreePages tests PASS ',Pass)
  except
    on E:Exception do begin Writeln('FAIL: ',E.ClassName,': ',E.Message); Halt(1) end
  end
end.
