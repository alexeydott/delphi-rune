// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerWindowHeadlessTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses System.Classes,System.SysUtils,System.SyncObjs,RuneBridge,RuneErrors,RuneHostController,RuneTableModel,RuneTableCellModel,RuneTableCellPresentation,RuneOwnerWindowModel,RuneOwnerWindowScope,RuneOwnerWindowController,RuneOwnerEditors;
type TNeutralSource=class(TRuneOwnerWindowProvider)
 public AcceptCalls,ReadCalls:Integer;Disarm:TRuneOwnerWindowController;Doc:TRuneHostController;ABA,Allow:Boolean;InlinePublish,InlineFinish:Integer;
 function Accept(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState):Boolean;override;
 function ReadPage(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState;out Data:TRuneTableSnapshot;out Presentation:TRuneTableCellPresentation):Boolean;override;
end;
type TScopeTest=class(TRuneOwnerWindowScope)
 public function Reserve(Kind:TRuneWindowRawKind;const R:TRuneWindowReceipt):TRuneWindowRawPermit;
   procedure Discard(const Permit:TRuneWindowRawPermit);
 procedure EnterProvider;procedure LeaveProvider;
end;
function TScopeTest.Reserve(Kind:TRuneWindowRawKind;const R:TRuneWindowReceipt):TRuneWindowRawPermit;
begin Result:=ReserveRawCall(Kind,R)end;
procedure TScopeTest.Discard(const Permit:TRuneWindowRawPermit);begin DiscardRawCall(Permit)end;
procedure TScopeTest.EnterProvider;begin BeginPureProvider end;
procedure TScopeTest.LeaveProvider;begin EndPureProvider end;
function TNeutralSource.Accept(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState):Boolean;
begin Inc(AcceptCalls);if Disarm<>nil then begin
 InlinePublish:=Doc.PublishOwnerWindow(Disarm,Receipt,Default(TRuneWindowRawPermit),Current.Cells.Data,TRuneTableCellPresentation.None);
 InlineFinish:=Doc.FinishOwnerWindow(Disarm,Receipt,Default(TRuneWindowRawPermit));
 Disarm.SetAllowed(False);if ABA then Disarm.SetAllowed(True);Exit(True)
end;Result:=Allow end;
function TNeutralSource.ReadPage(const Receipt:TRuneWindowReceipt;const Current:TRuneWindowState;out Data:TRuneTableSnapshot;out Presentation:TRuneTableCellPresentation):Boolean;
begin Inc(ReadCalls);Data:=Default(TRuneTableSnapshot);Presentation:=TRuneTableCellPresentation.None;Result:=False end;
type
 TEditorLifeProbe=class(TRuneOwnerEditorProvider)
 public EligibleCalls,DeliverCalls,BusyDisposals,BusyReentry:Integer;
   ThrowEligible,ThrowDeliver,ExpectDisposalDenied:Boolean;
   procedure BeforeDestruction;override;
   function EditorEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;override;
   function DeliverEditor(Source:TComponent;const Offer:TRuneOwnerEditorOffer;
      out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;override;
 end;
 TEditorWeakProbe=class(TComponent)
 public Target:TComponent;Removals:Integer;
 protected procedure Notification(AComponent:TComponent;Operation:TOperation);override;
 end;
procedure TEditorLifeProbe.BeforeDestruction;
begin
 inherited;
 // Fail safely if the production inherited guard ever regresses: do not
 // actually free an object still borrowed by this adversarial test.
 if ExpectDisposalDenied then raise Exception.Create('inherited editor disposal guard was bypassed')
end;
function TEditorLifeProbe.EditorEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;
var G:TRuneOwnerEditorGroup;
begin
 Inc(EligibleCalls);
 // This is a local lifecycle oracle only. No native claim or business.
 try Free;raise Exception.Create('active eligible disposed provider')except on ERuneBridgeBusyError do Inc(BusyDisposals)end;
 if EligibleCalls=1 then
  try InvokeDeliver(Source,Offer,G);raise Exception.Create('nested deliver entered provider')except on ERuneBridgeBusyError do Inc(BusyReentry)end;
 if ThrowEligible then raise EAbort.Create('neutral eligible exception');Result:=True
end;
function TEditorLifeProbe.DeliverEditor(Source:TComponent;const Offer:TRuneOwnerEditorOffer;
  out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;
begin
 Inc(DeliverCalls);Group:=Default(TRuneOwnerEditorGroup);
 try Free;raise Exception.Create('active delivery disposed provider')except on ERuneBridgeBusyError do Inc(BusyDisposals)end;
 if ThrowDeliver then raise EAbort.Create('neutral deliver exception');Result:=reoKnownNoEffect
end;
procedure TEditorWeakProbe.Notification(AComponent:TComponent;Operation:TOperation);
begin inherited;if(Operation=opRemove)and(AComponent=Target)then begin Inc(Removals);Target:=nil end end;
var Checks,I:Integer;Doc:TRuneHostController;Provider:TNeutralSource;Controller:TRuneOwnerWindowController;ForeignThread:TThread;ForeignDenied:Boolean;Scope,OtherScope:TScopeTest;Permit,OtherPermit,RetiredPermit:TRuneWindowRawPermit;
 Data:TRuneTableSnapshot;S:TRuneWindowState;O:TRuneWindowOrder;V:TRuneWindowVersion;R:TRuneWindowReceipt;A:TRuneWindowAnchor;Span:TRuneWindowRange;StageRejected:Boolean;
procedure Check(OK:Boolean;const Detail:string);begin if not OK then raise Exception.Create(Detail);Inc(Checks)end;
procedure RejectReceipt(const Text:string);
begin try ReadRuneWindowReceipt(Text);raise Exception.Create('invalid receipt accepted') except on ERuneProtocolError do Inc(Checks) end end;
procedure EditorProviderLifecycle;
var P:TEditorLifeProbe;W:TEditorWeakProbe;S:TComponent;T:TThread;O:TRuneOwnerEditorOffer;G:TRuneOwnerEditorGroup;
 WrongFree,WrongCall,WrongRegistration:Boolean;
begin
 P:=TEditorLifeProbe.Create(nil);W:=TEditorWeakProbe.Create(nil);S:=TComponent.Create(nil);
 try
  O:=Default(TRuneOwnerEditorOffer);W.Target:=P;P.FreeNotification(W);P.ExpectDisposalDenied:=True;
  WrongFree:=False;WrongCall:=False;WrongRegistration:=False;
  T:=TThread.CreateAnonymousThread(procedure begin
   try P.Free except on ERuneBridgeThreadError do WrongFree:=True end;
   try P.RequireCreatorThread except on ERuneBridgeThreadError do WrongRegistration:=True end;
   try P.InvokeEligible(S,O)except on ERuneBridgeThreadError do WrongCall:=True end
  end);
  T.FreeOnTerminate:=False;try T.Start;T.WaitFor finally T.Free end;
  Check(WrongFree and WrongCall and WrongRegistration and(W.Removals=0)and(P.EligibleCalls=0),'editor creator thread checked before notification or callback');
  Check(P.InvokeEligible(S,O)and(P.EligibleCalls=1)and(P.DeliverCalls=0)and(P.BusyDisposals=1)and(P.BusyReentry=1)and(W.Removals=0),'eligible callback lease prevents self-disposal and nested delivery');
  Check((P.InvokeDeliver(S,O,G)=reoKnownNoEffect)and(P.DeliverCalls=1)and(P.BusyDisposals=2)and(W.Removals=0),'delivery callback lease prevents self-disposal');
  P.ThrowEligible:=True;
  try P.InvokeEligible(S,O);raise Exception.Create('eligible exception lost')except on EAbort do Inc(Checks)end;
  P.ThrowEligible:=False;P.ThrowDeliver:=True;
  try P.InvokeDeliver(S,O,G);raise Exception.Create('deliver exception lost')except on EAbort do Inc(Checks)end;
  P.ThrowDeliver:=False;
  Check(P.InvokeEligible(S,O)and(P.InvokeDeliver(S,O,G)=reoKnownNoEffect)and(P.EligibleCalls=3)and(P.DeliverCalls=3)and(P.BusyDisposals=6),'both exception paths unwind lease exactly');
  P.ExpectDisposalDenied:=False;P.Free;P:=nil;Check(W.Removals=1,'only idle creator disposal notifies weak watcher')
 finally if P<>nil then begin P.ExpectDisposalDenied:=False;P.Free end;S.Free;W.Free end
end;
procedure EditorForeignRegistration;
var D:TRuneHostController;P:TEditorLifeProbe;T:TThread;Ready,Release:TEvent;Denied:Boolean;
begin
 D:=TRuneHostController.Create(nil);Ready:=TEvent.Create(nil,True,False,'');Release:=TEvent.Create(nil,True,False,'');P:=nil;T:=nil;
 try
  D.LoadTree('{"kind":"form","name":"Root","w":280,"h":240,"children":[{"kind":"edit","name":"Editor","x":12,"y":12,"w":120,"h":28}]}');
  T:=TThread.CreateAnonymousThread(procedure begin
   P:=TEditorLifeProbe.Create(nil);try Ready.SetEvent;Release.WaitFor(10000)finally P.Free end
  end);T.FreeOnTerminate:=False;T.Start;
  Check((Ready.WaitFor(5000)=wrSignaled)and(P<>nil),'foreign provider live on its exact creator');
  Denied:=False;try D.OwnerEditorSources('Editor',P)except on ERuneBridgeThreadError do Denied:=True end;
  Check(Denied,'actual controller registration rejects foreign editor provider before watch');
 finally
  try D.Free finally
   Release.SetEvent;
   if T<>nil then begin T.WaitFor;T.Free end;
   Release.Free;Ready.Free
  end
 end
end;
const WireReceipt='{"serial":18446744073709551615,"mode":"intrinsic_ordinal","source_epoch":1,"order_epoch":2,"content_revision":3,"extent_epoch":4,"generation":9007199254740993,"revision":2,"data_epoch":3,"start":10,"count":16,"session":1,"attachment":2,"activation":3,"viewport_epoch":4,"input_epoch":5,"focus_epoch":6,"frame":7}';
begin
 Checks:=0;EditorProviderLifecycle;R:=ReadRuneWindowReceipt(WireReceipt);Check(R.Serial=High(UInt64),'exact u64 serial');Check(R.Page.Version.Generation=9007199254740993,'no floating identity');Check(R.Matches(ReadRuneWindowReceipt(RuneWindowReceiptJson(R))),'whole descriptor roundtrip');
 RejectReceipt(StringReplace(WireReceipt,'"input_epoch":5','"input_epoch":0',[]));RejectReceipt(StringReplace(WireReceipt,'"count":16','"count":16.0',[]));RejectReceipt(StringReplace(WireReceipt,'"start":10','"start":10,"start":11',[]));RejectReceipt(StringReplace(WireReceipt,'"mode":"intrinsic_ordinal"','"mode":"other"',[]));
 Check(RuneWindowExactFinishSettled(RUNE_OK)and RuneWindowExactFinishSettled(RUNE_STALE)and not RuneWindowExactFinishSettled(RUNE_BAD_ARGUMENT)and not RuneWindowExactFinishSettled(RUNE_BUSY),'exact-terminal cleanup classifier; unknown/alien preserve debt');
 // The same pure guard used by EndAttach, not a simulated native lease.
 Check(not RuneOwnerActualTurnBlocksDetach(False,False,False,False),'idle exact cleanup not blocked by raw debt');
 Check(RuneOwnerActualTurnBlocksDetach(True,False,False,False),'actual window provider blocks detach');
 Check(RuneOwnerActualTurnBlocksDetach(False,True,False,False),'actual cell provider blocks detach');
 Check(RuneOwnerActualTurnBlocksDetach(False,False,True,False),'actual managed provider blocks detach');
 Check(RuneOwnerActualTurnBlocksDetach(False,False,False,True),'actual Ribbon source provider blocks detach');
 Scope:=TScopeTest.Create(nil);OtherScope:=TScopeTest.Create(nil);try Scope.BindWindowRegistration(11,22);OtherScope.BindWindowRegistration(11,22);
   Permit:=Scope.Reserve(rwrkPublish,R);OtherPermit:=OtherScope.Reserve(rwrkPublish,R);
   // Same registration/generation/first serial/whole receipt in two actual
   // scopes is not the same permit. Alien discard must not spend either.
   Check(not OtherScope.ConsumeRawCall(11,22,rwrkPublish,R,Permit),'alien same-number scope consume denied');
   OtherScope.Discard(Permit);
   Check(OtherScope.ConsumeRawCall(11,22,rwrkPublish,R,OtherPermit),'alien discard leaves exact other permit');
   Check(not Scope.ConsumeRawCall(11,22,rwrkPublish,R,OtherPermit),'reverse alien scope consume denied');
   RetiredPermit:=OtherPermit;
   OtherScope.RetireWindowRegistration(11,22);OtherScope.Free;OtherScope:=nil;
   OtherScope:=TScopeTest.Create(nil);OtherScope.BindWindowRegistration(11,22);
   OtherPermit:=OtherScope.Reserve(rwrkPublish,R);
   Check(not OtherScope.ConsumeRawCall(11,22,rwrkPublish,R,RetiredPermit),'retired prior scope cannot spend fresh pending permit with same local numbers');
   Check(not OtherScope.ConsumeRawCall(11,22,rwrkPublish,R,Permit),'nonrecycled scope identity after recreate');
   Check(OtherScope.ConsumeRawCall(11,22,rwrkPublish,R,OtherPermit),'fresh recreated exact permit accepted');OtherScope.RetireWindowRegistration(11,22);
   Check(not Scope.ConsumeRawCall(11,22,rwrkFinish,R,Permit),'wrong operation nonconsuming');
   Check(not Scope.ConsumeRawCall(11,22,rwrkPublish,R,Default(TRuneWindowRawPermit)),'no opaque permit no transport');
   Check(Scope.ConsumeRawCall(11,22,rwrkPublish,R,Permit),'exact opaque transport permit once');Check(not Scope.ConsumeRawCall(11,22,rwrkPublish,R,Permit),'spent permit cannot replay');
   Scope.EnterProvider;try
     try Scope.Reserve(rwrkPublish,R);raise Exception.Create('provider minted raw permission')except on ERuneProtocolError do Inc(Checks)end;
     Check(not Scope.ConsumeRawCall(11,22,rwrkPublish,R,Permit),'provider callback has no raw permit');
   finally Scope.LeaveProvider end;Scope.RetireWindowRegistration(11,22)
 finally
   if OtherScope<>nil then begin OtherScope.Discard(OtherPermit);OtherScope.Free end;
   Scope.Discard(Permit);Scope.Free
 end;
 if ParamStr(1)='--linked'then begin
  EditorForeignRegistration;
  Doc:=TRuneHostController.Create(nil);Provider:=TNeutralSource.Create(nil);Controller:=nil;
  try
   Doc.LoadTree('{"kind":"form","name":"Root","w":280,"h":240,"children":[{"kind":"table","name":"Grid","x":12,"y":12,"w":240,"h":204,"data_nav":{"empty_view":true}}]}');
   Data:=Default(TRuneTableSnapshot);SetLength(Data.Columns,2);Data.Columns[0]:=TRuneTableColumn.Make(TRuneTableKey.FromWire('name'),'Name',80);Data.Columns[1]:=TRuneTableColumn.Make(TRuneTableKey.FromWire('detail'),'Detail',160);
   SetLength(Data.Rows,16);for I:=0 to 15 do Data.Rows[I]:=TRuneTableRow.Make(TRuneTableKey.FromWire('row.'+IntToStr(I)),['duplicate','same read-only text']);Data.Selection:=TRuneTableSelection.Clear;Data.Sort:=TRuneTableSort.None;
   O:=Default(TRuneWindowOrder);O.Stamp.SourceEpoch:=1;O.Stamp.OrderEpoch:=1;O.Stamp.ContentRevision:=1;O.Stamp.ExtentEpoch:=1;O.Total:=513;O.Capacity:=16;O.Profile:=rwpIntrinsicOrdinal;O.LayoutEpoch:=1;O.Columns:=Data.Columns;O.Sort:=Data.Sort;
   SetLength(O.Styles,2);O.Styles[0].Size:=13;O.Styles[0].Family:=rwfRuneSans;O.Styles[1]:=O.Styles[0];O.Styles[1].Wrap:=True;Span.Start:=0;Span.Count:=16;
   A:=Default(TRuneWindowAnchor);A.Present:=True;A.Cell:=TRuneTableCellAddress.Make(TRuneTableKey.FromWire('row.500'),TRuneTableKey.FromWire('detail'));A.Index:=500;A.OrderEpoch:=1;
   Span.Count:=15;StageRejected:=False;
   try Controller:=TRuneOwnerWindowController.StageNew(Doc,'Grid',Provider,Data,O,Span,A)
   except on ERuneProtocolError do StageRejected:=True end;
   Check(StageRejected and(Controller=nil)and not Doc.HasOwnerCellMode,'typed first-use wrong initial count rejected before cell mode');
   Span.Count:=16;Controller:=TRuneOwnerWindowController.StageNew(Doc,'Grid',Provider,Data,O,Span,A);
   S:=Doc.ReadOwnerWindow('Grid',Doc.Generation);V:=S.Page;Check(V.Version.Valid and(V.DataEpoch<>0),'exact staged Book through typed first-use helper');
   Check(S.Page.Matches(V)and(S.Total=513)and(S.Capacity=16)and S.Range.Matches(Span),'canonical nonfake total and loaded window');Check(S.Anchor.Present and(S.Anchor.Index=500)and not S.Cells.Active.Present,'offwindow stable owner anchor');Check(not S.Cells.Presented and not S.Cells.Interactive,'headless no rendered business authority');
   Controller.SetAllowed(True);Check(Controller.DrainOne=rwIdle,'no synthetic source callback');
   Check(Doc.ClaimOwnerWindow(Controller,R,Default(TRuneWindowRawPermit))=RUNE_BAD_ARGUMENT,'no caller-generated read authority');Check((Provider.AcceptCalls=0)and(Provider.ReadCalls=0),'no source lookup without actual Drawn receipt');
   Check(Doc.FinishOwnerWindow(Controller,R,Default(TRuneWindowRawPermit))=RUNE_BAD_ARGUMENT,'alien local preflight not classified as exact absence');
   ForeignDenied:=False;ForeignThread:=TThread.CreateAnonymousThread(procedure begin try Provider.Free except on ERuneBridgeThreadError do ForeignDenied:=True end end);
   ForeignThread.FreeOnTerminate:=False;try ForeignThread.Start;ForeignThread.WaitFor finally ForeignThread.Free end;
   Check(ForeignDenied and not Controller.Retired,'foreign provider disposal denied before weak notification');
{$IFDEF RUNE_OWNER_WINDOW_FIXTURE}
   // Local pure permission callback reentrant disarm, no claim, native
   // input, detached source ReadPage, or publication in this observation.
   Provider.Disarm:=Controller;Provider.Doc:=Doc;Provider.ABA:=True;Check(not Controller.FixturePureReattestation(R,S),'away/back permission incarnation rejects even when callback returns True');
   Check((Provider.InlinePublish=RUNE_BAD_ARGUMENT)and(Provider.InlineFinish=RUNE_BAD_ARGUMENT),'public typed facade denies inline provider mutation without permit');
   Check((Provider.AcceptCalls=1)and(Provider.ReadCalls=0),'only pure permission observation');Provider.Disarm:=nil;Provider.Allow:=True;
   Check(Controller.FixturePureReattestation(R,S),'fresh local pure permission not permanently poisoned');Provider.Allow:=False;Provider.AcceptCalls:=0;Controller.SetAllowed(True);
{$ENDIF}
   Controller.RetireBeforeSourceMutation;Check(Controller.Retired,'explicit source mutation retires cache');
   try Doc.ReadOwnerWindow('Grid',Doc.Generation);raise Exception.Create('retired window read accepted')except on ERuneBridgeError do Inc(Checks)end;
   Check((Provider.AcceptCalls=0)and(Provider.ReadCalls=0),'no provider replay on retire');
  finally Controller.Free;Provider.Free;Doc.Free end
 end;
 Writeln('PASS ',Checks,' owner-window exact wire/headless assertions');
end.
