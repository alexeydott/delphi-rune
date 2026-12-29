// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedD1OwnerProofTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,RuneIntegratedHeaderModel;
const
 ScopeWire='{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1}';
 PairWire='{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}}';
 CellW='{"kind":"cell","row":"u:10","column":"i:1"}';
 CellP='{"kind":"cell","row":"u:10","column":"i:2"}';
 ProfileWire='{"profile":"d1","policy_epoch":1,"selection_epoch":1,"selection_mode":"cell","selection":{"target":'+CellW+',"presented":true},'+
 '"commands":[{"key":"copy","kind":"copy","gesture":"copy_chord","selection_effect":"preserve"},{"key":"map","kind":"owner_command","gesture":"primary","selection_effect":"preserve"}],'+
 '"bindings":[{"command":"copy","target":'+CellW+',"anchor":"focused_cell"},{"command":"map","target":'+CellP+',"anchor":"cell"}],"copy_source":{"target":'+CellP+',"epoch":2}}';
var Count:Integer;
procedure Check(V:Boolean;const S:string);
begin if not V then raise Exception.Create(S);Inc(Count);WriteLn('PASS '+S)end;
function Receipt(const Action:string):TRuneIntegratedBodyReceipt;
begin Result:=ReadRuneIntegratedBodyReceipt('{"serial":9,"scope":'+ScopeWire+',"expected":'+PairWire+',"action":'+Action+'}')end;
function ProfileOK(const P:TRuneIntegratedBodyActionProfile;const H:TRuneHeaderSnapshot;const B:TRuneIntegratedBodyValue):Boolean;
begin try P.ValidateFor(H,B);Result:=True except on ERuneError do Result:=False end end;
function ActionOK(const P:TRuneIntegratedBodyActionProfile;const A:TRuneIntegratedBodyAction;const B:TRuneIntegratedBodyValue):Boolean;
begin try P.ValidateAction(A,B);Result:=True except on ERuneError do Result:=False end end;
function CurrentOK(const P:TRuneIntegratedBodyActionProfile;const A:TRuneIntegratedBodyAction;const B:TRuneIntegratedBodyValue):Boolean;
begin try P.ValidateCurrent(A,rheCommitted,B);Result:=True except on ERuneError do Result:=False end end;
function CommitOK(const P,N:TRuneIntegratedBodyActionProfile;const A:TRuneIntegratedBodyAction;const B:TRuneIntegratedBodyValue):Boolean;
begin try P.ValidateSelectionCommit(A,N,B);Result:=True except on ERuneError do Result:=False end end;
function TxOK(const Json:string):Boolean;
var T:TRuneIntegratedBodyTransaction;
begin try T:=ReadRuneIntegratedBodyTransaction(Json);Result:=T.Definite except on ERuneError do Result:=False end end;
procedure Run;
var H,H2:TRuneHeaderSnapshot;B,B2:TRuneIntegratedBodyValue;P,N:TRuneIntegratedBodyActionProfile;
 R,CopyR,MapR:TRuneIntegratedBodyReceipt;Tx:TRuneIntegratedBodyTransaction;I:Integer;J:string;
begin
 CopyR:=Receipt('{"kind":"body_invoke","command":"copy","target":'+CellW+',"gesture":"copy_chord","anchor":"focused_cell"}');
 H:=Default(TRuneHeaderSnapshot);H.Stamp:=CopyR.Expected.Header;H.SourceTotal:=2;H.AllowZeroVisible:=True;
 SetLength(H.Columns,2);SetLength(H.VisibleOrder,2);
 B:=Default(TRuneIntegratedBodyValue);B.Data.Selection:=TRuneTableSelection.Clear;B.Data.Sort:=TRuneTableSort.None;
 SetLength(B.Data.Columns,2);SetLength(B.Data.Rows,2);
 for I:=0 to 1 do begin
  H.Columns[I].Key:=TRuneTableKey.Signed(I+1);H.Columns[I].Caption:='Field '+IntToStr(I+1);
  H.Columns[I].Visible:=True;H.Columns[I].Eligible:=True;H.Columns[I].MinWidth:=28;H.Columns[I].MaxWidth:=4096;H.Columns[I].EffectiveWidth:=120;
  H.Columns[I].EntryMode:=rheExplicit;H.VisibleOrder[I]:=H.Columns[I].Key;
  B.Data.Columns[I]:=TRuneTableColumn.Make(H.Columns[I].Key,H.Columns[I].Caption,120)
 end;
 B.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(10),['trigger W','retained P']);
 B.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(20),['row2','row2b']);
 P:=ReadRuneIntegratedBodyActionProfile(ProfileWire);
 Check(ProfileOK(P,H,B)and not P.Selection.Target.Matches(P.CopySource.Target),'exact pressed source P independent of trigger W');
 N:=ReadRuneIntegratedBodyActionProfile(P.ToJson);Check(P.Matches(N),'typed D1 profile roundtrip');
 Check(ActionOK(P,CopyR.Action,B)and CurrentOK(P,CopyR.Action,B),'copy trigger W with eligible retained pressed P');
 N:=P.Clone;N.CopySource:=Default(TRuneIntegratedCopySource);Check(not ActionOK(N,CopyR.Action,B),'copy with no actual press witness denied');
 Check(CopyR.Matches(ReadRuneIntegratedBodyReceipt(CopyR.ToJson)),'same exact body receipt roundtrip');
 R:=Receipt('{"kind":"body_press","target":'+CellW+',"cell":'+CellW+'}');
 Check(ActionOK(P,R.Action,B)and not CurrentOK(P,R.Action,B),'same-selection actual press requires publication');
 N:=P.Clone;N.CopySource.Target:=R.Action.PressedCell;Inc(N.CopySource.Epoch);
 Check(CommitOK(P,N,R.Action,B)and(N.SelectionEpoch=P.SelectionEpoch),'same selected target new copy source epoch');
 N.CopySource.Epoch:=P.CopySource.Epoch;Check(not CommitOK(P,N,R.Action,B),'stale pressed source epoch denied');
 R:=Receipt('{"kind":"body_navigate","from":'+CellW+',"target":'+CellP+',"direction":"right"}');
 Check(ActionOK(P,R.Action,B)and not CurrentOK(P,R.Action,B),'actual cell navigation requires publication');
 N:=P.Clone;N.Selection.Target:=R.Action.Target;Inc(N.SelectionEpoch);
 Check(CommitOK(P,N,R.Action,B)and N.CopySource.Matches(P.CopySource),'navigation preserves prior pressed source');
 N.CopySource.Target:=R.Action.Target;Inc(N.CopySource.Epoch);Check(not CommitOK(P,N,R.Action,B),'navigation cannot refresh press epoch');
 R.Action.Direction:=ribdLeft;Check(not ActionOK(P,R.Action,B),'wrong adjacent direction denied');
 R:=Receipt('{"kind":"body_select","target":'+CellP+'}');Check(not ActionOK(P,R.Action,B),'plain pointer selection denied with copy policy');
 MapR:=Receipt('{"kind":"body_invoke","command":"map","target":'+CellP+',"gesture":"primary","anchor":"cell","pressed_cell":'+CellP+'}');
 Check(ActionOK(P,MapR.Action,B)and not CurrentOK(P,MapR.Action,B),'actual pointer command with press witness cannot finish current');
 N:=P.Clone;Inc(N.CopySource.Epoch);Check(CommitOK(P,N,MapR.Action,B),'same pressed cell command requires new owner epoch');
 R:=Receipt('{"kind":"body_invoke","command":"map","target":'+CellP+',"gesture":"primary","anchor":"cell"}');
 Check(not ActionOK(P,R.Action,B),'pointer command without required pressed cell denied');
 H2:=H.Clone;B2:=B.Clone;H2.Columns[1].Visible:=False;SetLength(H2.VisibleOrder,1);SetLength(B2.Data.Columns,1);
 for I:=0 to High(B2.Data.Rows)do SetLength(B2.Data.Rows[I].Cells,1);
 N:=P.Clone;SetLength(N.Bindings,1);Inc(N.PolicyEpoch);Check(not ProfileOK(N,H2,B2),'hidden pressed target cannot remain copy witness');
 N.CopySource:=Default(TRuneIntegratedCopySource);Check(ProfileOK(N,H2,B2),'source visibility loss omits stale pressed witness');
 J:='{"transaction":{"receipt":'+CopyR.ToJson+',"phase":"terminal","effect":"committed","view":"completed_current","actual":'+PairWire+'}}';
 Tx:=ReadRuneIntegratedBodyTransaction(J);Check(Tx.Definite and (Pos('"ack_body_transaction"',RuneIntegratedBodyAckJson(Tx))>0),'exact completed-current terminal and typed ACK');
 J:='{"transaction":{"receipt":'+MapR.ToJson+',"phase":"terminal","effect":"committed","view":"completed_current","actual":'+PairWire+'}}';
 Check(not TxOK(J),'press-bearing invocation cannot counterfeit current terminal');
 J:='{"transaction":{"receipt":'+CopyR.ToJson+',"phase":"terminal","effect":"indeterminate","view":"retired","actual":'+PairWire+'}}';
 Tx:=ReadRuneIntegratedBodyTransaction(J);Check(not Tx.Definite,'indeterminate retirement remains unacknowledgeable debt')
end;
begin
 try Run;WriteLn('PASS D1 owner proof checks='+IntToStr(Count))
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName+': '+E.Message);Halt(1)end end
end.
