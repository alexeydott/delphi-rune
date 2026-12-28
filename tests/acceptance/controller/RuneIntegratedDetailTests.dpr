// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedDetailTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}
uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
 RuneErrors,RuneBindingJson,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,
 RuneIntegratedHeaderModel,RuneIntegratedGridController;
type
 TPassiveProvider=class(TRuneIntegratedGridProvider)
 public
  Calls:Integer;
  function Current(const Expected:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
 end;
function TPassiveProvider.Current(const Expected:TRuneHeaderStamp):Boolean;
begin Inc(Calls);Result:=False end;
function TPassiveProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TPassiveProvider.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;
begin Inc(Calls);Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TPassiveProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
function TPassiveProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;
begin Inc(Calls);Result:=False end;
procedure TPassiveProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin Inc(Calls);Reply.MarkRejected end;
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText) end;
function TokenRejected(const J:string):Boolean;
var T:TRuneIntegratedDetailLoadToken;
begin Result:=False;try T:=ReadRuneIntegratedDetailToken(J);if T.Valid then Exit(False) except on ERuneError do Result:=True end end;
function RootRejected(const J:string):Boolean;
var D:TRuneBindingJson;S:TRuneIntegratedScope;
begin
 Result:=False;D:=TRuneBindingJson.Create(J);try try S:=ReadRuneIntegratedRootScopeValue(D.Root);if S.Valid then Exit(False) except on ERuneError do Result:=True end finally D.Free end
end;
function RegistryRejected(const J:string):Boolean;
var S:TRuneIntegratedDetailRegistryRead;
begin Result:=False;try S:=ReadRuneIntegratedDetailRegistry(J);if S.Scope.Valid then Exit(False) except on ERuneError do Result:=True end end;
function ChildRejected(const J:string):Boolean;
var C:TRuneIntegratedDetailChildRead;
begin Result:=False;try C:=ReadRuneIntegratedDetailChild(J);if C.Scope.Valid then Exit(False) except on ERuneError do Result:=True end end;
function TerminalRejected(const J:string):Boolean;
var T:TRuneIntegratedDetailTerminal;
begin Result:=False;try T:=ReadRuneIntegratedDetailTerminal(J);if T.Valid then Exit(False) except on ERuneError do Result:=True end end;
function RelationsOK(const R:TRuneIntegratedDetailRelations;const Body:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedDetailRelations(R,Body);Result:=True except on ERuneError do Result:=False end end;
function DetailBodyOK(const H:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedDetailBody(H,Body);Result:=True except on ERuneError do Result:=False end end;
procedure Run;
var H,H2,B1Header:TRuneHeaderSnapshot;Body,Body2:TRuneIntegratedBodyValue;K:TRuneTableKey;S:TRuneIntegratedScope;Pair,OldPair:TRuneIntegratedPairStamp;
 Profile,Profile2:TRuneIntegratedFilterProfile;
 Rels,Rels2:TRuneIntegratedDetailRelations;T,T2,Next:TRuneIntegratedDetailLoadToken;ChildScope:TRuneIntegratedDetailScope;
 P,P2:TRuneIntegratedDetailPublicationId;Terminal,Terminal2:TRuneIntegratedDetailTerminal;R,R2:TRuneIntegratedDetailRegistryRead;
 C:TRuneIntegratedDetailChildRead;J,ChildJson,BodyJson,PendingJson,MountedJson,TerminalJson,Req:string;D:TRuneBindingJson;V:TRuneJsonValue;
 Provider:TPassiveProvider;Grid:TRuneIntegratedGridController;
 function StateJson(const Pending,Mounted,Term:string):string;
 begin Result:='{"scope":'+S.ToJson+',"enabled":true,"parent_pair":'+Pair.ToJson+',"registry_incarnation":44,"pending":'+Pending+',"mounted":'+Mounted+',"terminal":'+Term+'}' end;
 function TermJson(const Ident:TRuneIntegratedDetailTerminal;Ack:Boolean):string;
 begin Result:='{"identity":'+Ident.ToJson+',"acknowledged":';if Ack then Result:=Result+'true}' else Result:=Result+'false}' end;
 function MayRead(const State:TRuneIntegratedDetailRegistryRead;Already,Closing:Boolean):Boolean;
 begin Result:=RuneIntegratedDetailMayReadProvider(T,State,S,Pair,44,Rels,Already,Closing) end;
begin
 H:=Default(TRuneHeaderSnapshot);H2:=Default(TRuneHeaderSnapshot);T2:=Default(TRuneIntegratedDetailLoadToken);
 Provider:=TPassiveProvider.Create(nil);try Grid:=TRuneIntegratedGridController.Create(nil);try
  Check(not Provider.ReadDetailRelations(H,Rels2) and not Provider.ReadDetail(T2,H,H2,Body2) and (Provider.Calls=0) and not Grid.DetailTracking and not Grid.DetailMounted,'detail opt-in default passive provider and controller');
 finally Grid.Free end finally Provider.Free end;
 K:=TRuneTableKey.Unsigned(1);H:=Default(TRuneHeaderSnapshot);H.Stamp.Source:=91;H.Stamp.Columns:=11;H.Stamp.Filters:=12;H.Stamp.Order:=13;H.Stamp.Choices:=14;
 H.SourceTotal:=1;H.AllowZeroVisible:=True;SetLength(H.Columns,1);H.Columns[0].Key:=K;H.Columns[0].Caption:='Text';H.Columns[0].Visible:=True;
 H.Columns[0].MinWidth:=28;H.Columns[0].MaxWidth:=4096;H.Columns[0].EffectiveWidth:=112;SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=K;
 Body:=Default(TRuneIntegratedBodyValue);Body.Data.Selection:=TRuneTableSelection.Clear;Body.Data.Sort:=TRuneTableSort.None;
 SetLength(Body.Data.Columns,1);Body.Data.Columns[0]:=TRuneTableColumn.Make(K,'Text',112);
 SetLength(Body.Data.Rows,1);Body.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(5),['parent']);Body.ValidateFor(H);
 Pair.Header:=H.Stamp;Pair.Body.Version.Generation:=3;Pair.Body.Version.Revision:=5;Pair.Body.DataEpoch:=7;Pair.Body.SourceEpoch:=9;
 S.Root:='neutral_detail';S.Lease:=20;S.OwnerIncarnation:=9;S.Attachment:=21;S.DocumentGeneration:=22;
 SetLength(Rels,1);Rels[0].Occurrence:=Body.Data.Rows[0].Key.Wire;Rels[0].Slot:='related';Rels[0].Revision:=9;
 Check(RelationsOK(Rels,Body),'catalogue exact displayed parent occurrence');
 Rels2:=Copy(Rels);SetLength(Rels2,2);Rels2[1]:=Rels[0];Rels2[1].Slot:='other';Check(not RelationsOK(Rels2,Body),'C1 one relation per occurrence');
 Rels2:=Copy(Rels);Rels2[0].Occurrence:='u:6';Check(not RelationsOK(Rels2,Body),'foreign occurrence does not authorize detail');
 Rels2:=Copy(Rels);Rels2[0].Slot:=' '+#$00A0;Check(not RelationsOK(Rels2,Body),'whitespace-only opaque slot rejected');
 Rels2:=Copy(Rels);Rels2[0].Slot:='x'+#$0085;Check(not RelationsOK(Rels2,Body),'control scalar slot rejected');
 Req:=RuneIntegratedDetailCatalogueJson(ridcoEnable,S,Pair,Rels,Body);Check((Pos('"op":"detail"',Req)=2) and (Pos('"kind":"enable"',Req)>0),'catalogue uses distinct detail namespace');
 T:=Default(TRuneIntegratedDetailLoadToken);T.Parent:=S;T.ParentPair:=Pair;T.Instance.Root:=S.Root;T.Instance.MasterOccurrence:=Rels[0].Occurrence;T.Instance.Relation:=Rels[0].Slot;T.RelationRevision:=9;T.RegistryIncarnation:=44;T.Nonce:=High(UInt64)-1;
 J:=T.ToJson;T2:=ReadRuneIntegratedDetailToken(J);Check(T2.Matches(T),'exact depth-one token preserves UInt64 nonce');
 Check(TokenRejected(StringReplace(J,'"path":[{"master_occurrence":"u:5","relation":"related"}]','"path":[]',[])),'detail token cannot be root-only instance');
 Check(TokenRejected(StringReplace(J,'"relation_revision":9','"relation_revision":0',[])),'zero relation revision rejected');
 Check(TokenRejected(Copy(J,1,Length(J)-1)+',"nonce":1}'),'duplicate detail token key rejected');
 PendingJson:=StateJson(J,'null','null');R:=ReadRuneIntegratedDetailRegistry(PendingJson);Check(MayRead(R,False,False),'current exact pending token eligible for sole owner read');
 Check(not MayRead(R,True,False) and not MayRead(R,False,True),'already-read or close-requested token cannot read');
 Profile:=Default(TRuneIntegratedFilterProfile);Profile2:=Default(TRuneIntegratedFilterProfile);H2:=H.Clone;Body2:=Body.Clone;
 Check(RuneIntegratedDetailParentContentCurrent(H,H2,Body,Body2,False,Profile,Profile2),'complete parent content exact before relation callback');
 Body2.Data.Rows[0].Cells[0]:='same stamp owner drift during relation callback';
 Check(H2.Stamp.Matches(H.Stamp) and not RuneIntegratedDetailParentContentCurrent(H,H2,Body,Body2,False,Profile,Profile2),'same-stamp changed row after relation callback denies owner detail read');
 B1Header:=H.Clone;B1Header.Columns[0].Eligible:=True;B1Header.Columns[0].Capabilities:=[rhcVisibility,rhcFilter];
 B1Header.Columns[0].Operators:=[rhoContains];B1Header.Columns[0].ValueKinds:=[rhsText];B1Header.Columns[0].EntryMode:=rheOwnerDelayed;B1Header.Columns[0].DelayMs:=200;
 Profile.Enabled:=True;SetLength(Profile.Columns,1);Profile.Columns[0].Column:=K;Profile.Columns[0].HasPolicy:=True;
 Profile.Columns[0].Policy.Editor:=rifeText;Profile.Columns[0].Policy.Operators:=[rhoContains];Profile.Columns[0].Policy.ValueKinds:=[rhsText];
 Profile.Columns[0].Policy.EntryMode:=rheOwnerDelayed;Profile.Columns[0].Policy.DelayMs:=200;Profile.Columns[0].Policy.EmptyPolicy:=rifepLiteral;
 Profile2:=Profile.Clone;Check(RuneIntegratedDetailParentContentCurrent(B1Header,B1Header,Body,Body,True,Profile,Profile2),'complete B1 parent profile exact before relation callback');
 Profile2.Columns[0].Policy.EmptyPolicy:=rifepReject;
 Check(not RuneIntegratedDetailParentContentCurrent(B1Header,B1Header,Body,Body,True,Profile,Profile2),'same stamp profile drift after relation callback denies owner detail read');
 Check(RuneIntegratedDetailReadWithinAge(100,30099,1000) and not RuneIntegratedDetailReadWithinAge(100,30100,1000),'callback-local exact 30 second age boundary');
 Check(not RuneIntegratedDetailReadWithinAge(100,99,1000) and not RuneIntegratedDetailReadWithinAge(0,100,1000) and not RuneIntegratedDetailReadWithinAge(100,101,0),'retrograde or missing monotonic observation denies detail read');
 Check(MayRead(R,False,False) and not RuneIntegratedDetailReadWithinAge(100,30200,1000),'valid pending token expires during slow preflight before provider read');
 T2:=T;Inc(T2.RelationRevision);Check(not RuneIntegratedDetailMayReadProvider(T2,R,S,Pair,44,Rels,False,False),'changed relation revision denied');
 T2:=T;Inc(T2.ParentPair.Body.Version.Revision);Check(not RuneIntegratedDetailMayReadProvider(T2,R,S,Pair,44,Rels,False,False),'same header changed parent body pair denies detail');
 R2:=R;R2.HasPending:=False;Check(not MayRead(R2,False,False),'native pending absence never authorizes child read');
 Check(RegistryRejected(StateJson(J,J,'null')),'pending and mounted cannot coexist');
 R2:=ReadRuneIntegratedDetailRegistry('{"scope":'+S.ToJson+',"enabled":false,"parent_pair":null,"registry_incarnation":null,"pending":null,"mounted":null,"terminal":null}');
 Check(not R2.Enabled and R2.Scope.Matches(S) and not R2.HasTerminal,'exact disabled registry state explicit null');
 Check(RegistryRejected(StringReplace(StateJson('null','null','null'),'"registry_incarnation":44','"registry_incarnation":0',[])),'enabled idle registry cannot have zero incarnation');
 ChildScope:=Default(TRuneIntegratedDetailScope);ChildScope.Instance:=T.Instance;ChildScope.Lease:=101;ChildScope.OwnerIncarnation:=99;ChildScope.Attachment:=S.Attachment;ChildScope.DocumentGeneration:=S.DocumentGeneration;
 Check(ChildScope.MatchesToken(T) and RootRejected(ChildScope.ToJson) and not RootRejected(S.ToJson),'child scope separate root depth-zero parser');
 Body2:=Body.Clone;Body2.Data.Rows[0].Cells[0]:='child';ValidateRuneIntegratedDetailBody(H,Body2);
 H2:=H.Clone;H2.Columns[0].Eligible:=True;H2.Columns[0].Capabilities:=[rhcVisibility];Check(not DetailBodyOK(H2,Body2),'child mutable header capability rejected');
 H2:=H.Clone;H2.Columns[0].Eligible:=True;Check(not DetailBodyOK(H2,Body2),'child column chooser eligibility itself forbidden');
 H2:=H.Clone;H2.AllowMultiSort:=True;Check(not DetailBodyOK(H2,Body2),'child multi-sort flag must describe actual committed sort');
 Req:=RuneIntegratedDetailResolveJson(T,H,Body2);D:=TRuneBindingJson.Create(Req);try V:=D.Root.Field('detail').Field('snapshot');
  Check((V.Count=4) and (V.Field('active').Kind=jkNull) and (V.Field('source_epoch')=nil) and (V.Field('expected')=nil),'resolve detached snapshot no caller body version or input')
 finally D.Free end;
 P:=Default(TRuneIntegratedDetailPublicationId);P.Serial:=High(UInt64);P.Scope:=ChildScope;P.Actual.Header:=H.Stamp;P.Actual.Body.Version.Generation:=4;P.Actual.Body.Version.Revision:=2;P.Actual.Body.DataEpoch:=2;P.Actual.Body.SourceEpoch:=99;
 P.PriorBody:=P.Actual.Body;Dec(P.PriorBody.Version.Revision);Dec(P.PriorBody.DataEpoch);Check(P.Valid and P.MatchesToken(T),'actual child install successor distinct parent incarnation');
 P2:=P;Inc(P2.Scope.Attachment);Check(not P2.MatchesToken(T),'foreign child attachment not publication authority');
 BodyJson:='{"snapshot":'+RuneTableCellDataJson(Body2.Data,Default(TRuneTableKey),Default(TRuneTableKey),False)+',"capabilities":{"press":false,"double":false,"enter":false,"copy":false}}';
 ChildJson:='{"scope":'+ChildScope.ToJson+',"actual":'+P.Actual.ToJson+',"body":'+P.Actual.Body.ToJson+',"body_value":'+BodyJson+',"header":'+RuneIntegratedHeaderJson(H)+
  ',"transaction":null,"publication":{"identity":'+P.ToJson+',"phase":"pending_adoption"},"source_uncertain":false,"retired":false,"presented":false,"enabled":false}';
 C:=ReadRuneIntegratedDetailChild(ChildJson);Check(C.MatchesResolved(T,H,Body2) and C.Publication.Matches(P),'actual detached child exact content before adopt');
 Check(not C.MatchesResolved(T,H,Body),'same stamp changed child cell cannot adopt');
 Check(ChildRejected(StringReplace(ChildJson,'"kind":"install"','"kind":"refresh"',[])),'detail publication install-only parser');
 Check(ChildRejected(StringReplace(ChildJson,'"enabled":false','"enabled":true',[])),'read-only child rejects native input authority');
 Check(ChildRejected(StringReplace(ChildJson,'"press":false','"press":true',[])),'read-only child rejects body action capability');
 MountedJson:=StateJson('null',J,'null');R2:=ReadRuneIntegratedDetailRegistry(MountedJson);Check(R2.MatchesMounted(T) and not MayRead(R2,False,False),'mounted token cannot repeat provider read');
 Terminal:=Default(TRuneIntegratedDetailTerminal);Terminal.Token:=T;Terminal.Kind:=ridtCancelled;
 Check(RuneIntegratedDetailMayAcceptTerminal(Terminal,T,Default(TRuneIntegratedDetailPublicationId),False,False,False),'exact canceled pending token terminal no publication');
 Check(not RuneIntegratedDetailMayAcceptTerminal(Terminal,T,P,True,False,False),'known issued child publication cannot infer canceled absence');
 Terminal.Kind:=ridtCollapsed;Terminal.HasPublication:=True;Terminal.Publication:=P;Terminal2:=ReadRuneIntegratedDetailTerminal(Terminal.ToJson);
 Check(Terminal2.Matches(Terminal),'exact collapsed terminal identity and publication');
 Check(not RuneIntegratedDetailMayAcceptTerminal(Terminal,T,Default(TRuneIntegratedDetailPublicationId),False,False,False),'foreign install terminal before any resolve attempt denied');
 Check(not RuneIntegratedDetailMayAcceptTerminal(Terminal,T,P,True,False,False),'collapse without actual adopt or collapse attempt denied');
 Check(RuneIntegratedDetailMayAcceptTerminal(Terminal,T,P,True,True,False),'adopted actual child native collapse settles exact cleanup');
 Terminal2:=Terminal;Terminal2.Publication.Serial:=1;
 Check(not RuneIntegratedDetailMayAcceptTerminal(Terminal2,T,P,True,True,False),'changed publication cannot settle cleanup');
 Check(TerminalRejected(StringReplace(Terminal.ToJson,'"kind":"collapsed"','"kind":"cancelled"',[])),'cancel terminal cannot carry install publication');
 TerminalJson:=TermJson(Terminal,False);R2:=ReadRuneIntegratedDetailRegistry(StateJson('null','null',TerminalJson));
 Check(R2.MatchesTerminal(T) and not RuneIntegratedDetailTerminalAcknowledged(R2,Terminal,True),'unacknowledged terminal not released');
 Check(RegistryRejected(StateJson(J,'null',TerminalJson)),'unacknowledged exact terminal blocks new token');
 TerminalJson:=TermJson(Terminal,True);R2:=ReadRuneIntegratedDetailRegistry(StateJson('null','null',TerminalJson));
 Check(not RuneIntegratedDetailTerminalAcknowledged(R2,Terminal,False) and RuneIntegratedDetailTerminalAcknowledged(R2,Terminal,True),'exact positive terminal ACK after actual attempt only');
 Terminal2:=Terminal;Inc(Terminal2.Token.RegistryIncarnation);
 Check(RegistryRejected(StateJson('null','null',TermJson(Terminal2,True))),'acknowledged terminal from foreign registry incarnation rejected');
 OldPair:=Pair;Inc(Pair.Body.Version.Revision);Inc(Pair.Body.DataEpoch);R2:=ReadRuneIntegratedDetailRegistry(StateJson('null','null',TerminalJson));
 Check(R2.ParentPair.Matches(Pair) and RuneIntegratedDetailTerminalAcknowledged(R2,Terminal,True),'acknowledged old parent pair remains valid across same registry rebind');Pair:=OldPair;
 Next:=T;Inc(Next.Nonce);R2:=ReadRuneIntegratedDetailRegistry(StateJson(Next.ToJson,'null',TerminalJson));
 Check(R2.MatchesPending(Next) and RuneIntegratedDetailTerminalAcknowledged(R2,Terminal,True),'acknowledged old terminal retained through new distinct token');
 Check(RegistryRejected(StateJson(J,'null',TerminalJson)),'exact retired token may not be reused');
 Req:=RuneIntegratedDetailAckJson(Terminal);Check((Pos('"kind":"ack"',Req)>0) and (Pos(Terminal.ToJson,Req)>0),'ACK carries exact terminal identity no retry');
end;
begin
 try Run;Writeln('PASS total ',Checks) except on E:Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
