// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedFlatFacetOwnerGateTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneIntegratedHeaderModel,RuneIntegratedGridController;
type
 TPassiveProvider=class(TRuneIntegratedGridProvider)
 public
  function Current(const Expected:TRuneHeaderStamp):Boolean;override;
  function ReadState(out State:TRuneHeaderSnapshot):Boolean;override;
  function ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;override;
  function CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  function SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;override;
  procedure Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);override;
 end;
function TPassiveProvider.Current(const Expected:TRuneHeaderStamp):Boolean;begin Result:=False end;
function TPassiveProvider.ReadState(out State:TRuneHeaderSnapshot):Boolean;begin State:=Default(TRuneHeaderSnapshot);Result:=False end;
function TPassiveProvider.ReadBody(const Expected:TRuneHeaderStamp;out Body:TRuneIntegratedBodyValue):Boolean;begin Body:=Default(TRuneIntegratedBodyValue);Result:=False end;
function TPassiveProvider.CanApply(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;begin Result:=False end;
function TPassiveProvider.SettleAndDisarm(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot):Boolean;begin Result:=False end;
procedure TPassiveProvider.Apply(const Action:TRuneHeaderAction;const BeforeState:TRuneHeaderSnapshot;var Reply:TRuneHeaderReply);
begin raise Exception.Create('pure gate must never call Apply') end;
var Count:Integer;
procedure Check(Value:Boolean;const Name:string);
begin if not Value then raise Exception.Create(Name);Inc(Count);WriteLn('PASS '+Name) end;
procedure Run;
var T,U:TRuneIntegratedFacetToken;N:TRuneIntegratedFacetRegistryRead;Id,Other,Empty:TRuneIntegratedFacetPublicationId;
 Term:TRuneIntegratedFacetTerminal;Provider:TPassiveProvider;Header:TRuneHeaderSnapshot;Body:TRuneIntegratedBodyValue;Page:TRuneIntegratedFacetPage;
 Receipt:TRuneIntegratedReceipt;Tx:TRuneIntegratedTransaction;
 function CanRead(Begun,Read,InFlight,Closing:Boolean):Boolean;
 begin Result:=RuneIntegratedFacetMayReadProvider(T,N,T.Scope,T.Pair,Begun,Read,InFlight,Closing) end;
 function CanEnd(const Pub:TRuneIntegratedFacetPublicationId;Read,InFlight,Resolve,Adopt,Reject:Boolean):Boolean;
 begin Result:=RuneIntegratedFacetMayAcceptTerminal(Term,T,Pub,Read,InFlight,Resolve,Adopt,Reject) end;
begin
 T:=Default(TRuneIntegratedFacetToken);T.Scope.Root:='neutral';T.Scope.Lease:=1;T.Scope.Attachment:=2;T.Scope.DocumentGeneration:=3;T.Scope.OwnerIncarnation:=4;
 T.Pair.Header.Source:=1;T.Pair.Header.Columns:=1;T.Pair.Header.Filters:=1;T.Pair.Header.Order:=1;T.Pair.Header.Choices:=1;
 T.Pair.Body.Version.Generation:=1;T.Pair.Body.Version.Revision:=1;T.Pair.Body.SourceEpoch:=4;T.Pair.Body.DataEpoch:=1;
 T.Column:=TRuneTableKey.Signed(1);T.GroupingId:=TRuneTableKey.Text('group');T.CatalogRevision:=1;T.CatalogFingerprint:=string(StringOfChar('a',64));T.Nonce:=1;
 N:=Default(TRuneIntegratedFacetRegistryRead);N.Scope:=T.Scope;N.Pair:=T.Pair;N.Pending:=T;N.PendingPhase:=rifppOffered;
 Check(not CanRead(False,False,False,False) and not CanRead(True,False,False,False),'offered never borrows provider');
 N.PendingPhase:=rifppExecuting;Check(CanRead(True,False,False,False) and not CanRead(False,False,False,False),'actual Begin permits exactly one provider borrow');
 Check(not CanRead(True,True,False,False) and not CanRead(True,False,True,False) and not CanRead(True,False,False,True),'read attempted borrowed lifetime and close block new read');
 U:=T;Inc(U.Nonce);N.Pending:=U;Check(not CanRead(True,False,False,False),'foreign later token cannot borrow');N.Pending:=T;
 Inc(N.Pair.Body.Version.Revision);Check(not CanRead(True,False,False,False),'native body pair drift denies borrow');N.Pair:=T.Pair;
 N.PendingPhase:=rifppNone;Check(not CanRead(True,False,False,False),'missing native pending not permission');
 Id.Token:=T;Id.Serial:=2;Other:=Id;Inc(Other.Serial);Empty:=Default(TRuneIntegratedFacetPublicationId);
 Term:=Default(TRuneIntegratedFacetTerminal);Term.Token:=T;Term.Kind:=riftermCancelled;
 Check(CanEnd(Empty,False,False,False,False,False) and not CanEnd(Empty,True,True,False,False,False),'cancel ACK cannot replace natural provider return');
 Check(not CanEnd(Id,True,False,True,False,False),'cancel cannot erase known issued publication');
 Term.Kind:=riftermRejected;Check(not CanEnd(Empty,True,False,False,False,False) and CanEnd(Empty,True,False,False,False,True),'rejection exact actual attempted action only');
 Term.Kind:=riftermDiscarded;Term.HasPublication:=True;Term.Publication:=Id;
 Check(CanEnd(Empty,True,False,True,False,False) and CanEnd(Id,True,False,True,True,False) and not CanEnd(Other,True,False,True,True,False),'discard exact lost resolve identity cleanup only');
 Check(not CanEnd(Empty,True,False,False,False,False),'discard without actual resolve attempt denied');
 Term.Kind:=riftermResolved;Check(not CanEnd(Empty,True,False,True,True,False) and not CanEnd(Id,True,False,True,False,False) and CanEnd(Id,True,False,True,True,False),'resolved requires observed exact publication and actual adopt attempt');
 Check(not CanEnd(Id,True,True,True,True,False),'positive native terminal cannot release active provider lifetime');
 Term.Token:=U;Term.Publication.Token:=U;Check(not CanEnd(Id,True,False,True,True,False),'foreign terminal cannot acknowledge old token');
 Term.Token:=T;Term.Publication:=Id;N:=Default(TRuneIntegratedFacetRegistryRead);N.Scope:=T.Scope;N.Pair:=T.Pair;
 Inc(N.Pair.Body.Version.Revision);Inc(N.Pair.Body.DataEpoch);Inc(N.Pair.Header.Filters);N.PublicationPhase:=rifpubAdopted;N.Publication:=Id;N.HasLastAck:=True;N.LastAck:=Term;
 Receipt:=Default(TRuneIntegratedReceipt);Receipt.Serial:=9;Receipt.Scope:=T.Scope;Receipt.Expected:=T.Pair;
 Receipt.Action.Kind:=rhaClearFilter;Receipt.Action.Column:=T.Column;Receipt.FacetWitness.Present:=True;
 Receipt.FacetWitness.Publication:=Id;Receipt.FacetWitness.DraftRevision:=1;Receipt.FacetWitness.Intent:=rifiClear;
 Tx:=Default(TRuneIntegratedTransaction);Tx.Receipt:=Receipt;Tx.Phase:=ritTerminal;Tx.HasEffect:=True;Tx.Effect:=rheCommitted;
 Tx.HasView:=True;Tx.View:=rhvPublished;Tx.HasActual:=True;Tx.Actual:=N.Pair;
 Check(not N.MatchesReadyPage(Id) and RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'old held witness after successor pair is cleanup only');
 Inc(N.Pair.Header.Choices);Check(not RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'unrelated same scope pair denies held cleanup');N.Pair:=Tx.Actual;
 Tx.HasActual:=False;Tx.Phase:=ritExecuting;Tx.HasEffect:=False;Tx.HasView:=False;
 Check(not RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'no actual cannot authorize successor pair cleanup');
 N.Pair:=Receipt.Expected;Check(RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'exact old pair and no actual may settle dispatched cleanup');
 Tx.HasActual:=True;Tx.Phase:=ritTerminal;Tx.HasEffect:=True;Tx.HasView:=True;
 Check(not RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'published actual cannot authorize stale expected pair cleanup');N.Pair:=Tx.Actual;
 Check(not RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,False) and not RuneIntegratedFacetHeldPageForCleanup(N,Other,Receipt,Tx,True),'no new dispatch or foreign page under cleanup exception');
 Tx.Receipt.Serial:=10;Check(not RuneIntegratedFacetHeldPageForCleanup(N,Id,Receipt,Tx,True),'other root terminal cannot release held witness');
 Check(RuneIntegratedDetailReadWithinAge(1,30000,1000) and not RuneIntegratedDetailReadWithinAge(1,30001,1000),'monotonic read bound no expired borrow');
 Provider:=TPassiveProvider.Create(nil);
 try Header:=Default(TRuneHeaderSnapshot);Body:=Default(TRuneIntegratedBodyValue);Page:=Default(TRuneIntegratedFacetPage);Page.Total:=7;
  Check(not Provider.ReadFilterFacet(T,Header,Body,Page) and not Page.Complete and (Page.Total=0),'default provider denies detached facet read')
 finally Provider.Free end
end;
begin
 try Run;WriteLn('PASS integrated flat facet owner gates=',Count)
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
