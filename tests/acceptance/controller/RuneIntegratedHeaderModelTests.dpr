// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedHeaderModelTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneRibbon,RuneTableModel,RuneTableHeaderModel,RuneTableHeaderController,
 RuneTableCellPresentation,RuneIntegratedHeaderModel;
var Checks:Integer;
procedure Check(Value:Boolean;const LabelText:string);
begin if not Value then raise Exception.Create('FAIL '+LabelText);Inc(Checks);Writeln('PASS ',LabelText) end;
function HeaderCol(const K:TRuneTableKey;const Caption:string;Mandatory:Boolean=False):TRuneHeaderColumn;
begin Result:=Default(TRuneHeaderColumn);Result.Key:=K;Result.Caption:=Caption;Result.Visible:=True;Result.Eligible:=True;
 Result.Mandatory:=Mandatory;Result.MinWidth:=28;Result.MaxWidth:=4096;Result.EffectiveWidth:=112;
 Result.Capabilities:=[rhcVisibility,rhcSort] end;
procedure CheckRejected(const Action:TRuneHeaderAction;const H:TRuneHeaderSnapshot;const LabelText:string);
var Rejected:Boolean;
begin Rejected:=False;try ValidateRuneIntegratedAction(Action,H) except on E:ERuneError do Rejected:=True end;Check(Rejected,LabelText) end;
procedure Run;
var R1,R2,C1,C2,A1,A2:TRuneTableKey;A,B,C:TRuneIntegratedBodyValue;H,H2:TRuneHeaderSnapshot;
 Assets,ReverseAssets:TRuneTableCellAssets;Heights,ReverseHeights:TRuneTableCellRowHeights;
 Cells,ReverseCells:TRuneTableCellDecorations;X:TRuneHeaderAction;Old,Actual:TRuneIntegratedBodyStamp;
 Pair:TRuneIntegratedPairStamp;Scope:TRuneIntegratedScope;Receipt,Parsed:TRuneIntegratedReceipt;
 P:TRuneIntegratedPublicationId;Pub:TRuneIntegratedPublication;Tx:TRuneIntegratedTransaction;S:TRuneIntegratedReadState;J,Snapshot,Readback,Caps:string;Rejected,InstallAttempted,AbortAttempted:Boolean;
begin
 R1:=TRuneTableKey.Unsigned(High(UInt64));R2:=TRuneTableKey.Signed(Low(Int64));
 C1:=TRuneTableKey.Text('Road');C2:=TRuneTableKey.Text('Stop');A1:=TRuneTableKey.Text('a');A2:=TRuneTableKey.Text('z');
 H:=Default(TRuneHeaderSnapshot);H.Stamp.Source:=High(UInt64);H.Stamp.Columns:=1;H.Stamp.Filters:=2;H.Stamp.Order:=3;H.Stamp.Choices:=4;
 H.SourceTotal:=2;H.AllowZeroVisible:=True;SetLength(H.Columns,2);H.Columns[0]:=HeaderCol(C1,'Road');H.Columns[1]:=HeaderCol(C2,'Stop');
 SetLength(H.VisibleOrder,2);H.VisibleOrder[0]:=C1;H.VisibleOrder[1]:=C2;H.Validate;
 A:=Default(TRuneIntegratedBodyValue);A.Data.Selection:=TRuneTableSelection.Clear;A.Data.Sort:=TRuneTableSort.None;
 SetLength(A.Data.Columns,2);A.Data.Columns[0]:=TRuneTableColumn.Make(C1,'Road',112);A.Data.Columns[1]:=TRuneTableColumn.Make(C2,'Stop',112);
 SetLength(A.Data.Rows,2);A.Data.Rows[0]:=TRuneTableRow.Make(R1,['One','Two']);A.Data.Rows[1]:=TRuneTableRow.Make(R2,['Three','Four']);
 SetLength(Assets,2);Assets[0]:=TRuneTableCellAsset.Make(A1,TRuneRibbonIcon.Font('Segoe UI','A'));
 Assets[1]:=TRuneTableCellAsset.Make(A2,TRuneRibbonIcon.Font('Segoe UI','Z'));
 SetLength(Heights,2);Heights[0]:=TRuneTableCellRowHeight.Make(R1,32);Heights[1]:=TRuneTableCellRowHeight.Make(R2,44);
 SetLength(Cells,2);Cells[0]:=TRuneTableCellDecoration.IconText(R1,C1,A1);Cells[1]:=TRuneTableCellDecoration.IconText(R2,C2,A2);
 A.Presentation:=TRuneTableCellPresentation.Make(Assets,Heights,Cells);A.ValidateFor(H);
 ReverseAssets:=Copy(Assets);ReverseAssets[0]:=Assets[1];ReverseAssets[1]:=Assets[0];
 ReverseHeights:=Copy(Heights);ReverseHeights[0]:=Heights[1];ReverseHeights[1]:=Heights[0];
 ReverseCells:=Copy(Cells);ReverseCells[0]:=Cells[1];ReverseCells[1]:=Cells[0];
 B:=A.Clone;B.Presentation:=TRuneTableCellPresentation.Make(ReverseAssets,ReverseHeights,ReverseCells);B.ValidateFor(H);
 Check(A.SameContent(B) and B.SameContent(A),'equivalent typed artwork and decoration permutation');
 C:=B.Clone;ReverseHeights[0]:=TRuneTableCellRowHeight.Make(R2,45);C.Presentation:=TRuneTableCellPresentation.Make(ReverseAssets,ReverseHeights,ReverseCells);
 Check(not A.SameContent(C),'different exact row height rejected');
 ReverseHeights[0]:=Heights[1];ReverseAssets[0]:=TRuneTableCellAsset.Make(A2,TRuneRibbonIcon.Font('Segoe UI','X'));
 C.Presentation:=TRuneTableCellPresentation.Make(ReverseAssets,ReverseHeights,ReverseCells);Check(not A.SameContent(C),'different artwork rejected');
 ReverseAssets[0]:=Assets[1];ReverseCells[0]:=ReverseCells[0].WithHint('changed');C.Presentation:=TRuneTableCellPresentation.Make(ReverseAssets,ReverseHeights,ReverseCells);
 Check(not A.SameContent(C),'different cell decoration rejected');
 C:=B.Clone;C.Data.Rows[0].Cells[0]:='changed';Check(not A.SameContent(C),'different display body rejected');
 C:=B.Clone;C.Data.Selection:=TRuneTableSelection.Select(R1);Check(not A.SameContent(C),'selection is not readonly body');
 Check(RuneIntegratedMayAcceptRegistrationAbsence(False,False,False,False),'provisional no-publication absence');
 Check(not RuneIntegratedMayAcceptRegistrationAbsence(False,False,True,False),'lost install absence not retirement proof');
 Check(RuneIntegratedMayAcceptRegistrationAbsence(False,False,True,True),'exact empty provisional abort absence');
 Check(not RuneIntegratedMayAcceptRegistrationAbsence(True,False,True,True),'known pair absent is not retirement');
 Check(not RuneIntegratedMayAcceptRegistrationAbsence(False,True,True,True),'issued publication absent is not retirement');
 InstallAttempted:=False;AbortAttempted:=False;
 Check(not RuneIntegratedRecordStatusAttempt(False,False,risaInstall,InstallAttempted,AbortAttempted) and not InstallAttempted and not AbortAttempted,'unavailable local transport does not mark install attempt');
 Check(not RuneIntegratedRecordStatusAttempt(True,True,risaAbort,InstallAttempted,AbortAttempted) and not InstallAttempted and not AbortAttempted,'native callback guard does not mark abort attempt');
 Check(RuneIntegratedRecordStatusAttempt(True,False,risaInstall,InstallAttempted,AbortAttempted) and InstallAttempted and not AbortAttempted,'admitted transport boundary marks only install');
 Check(RuneIntegratedRecordStatusAttempt(True,False,risaAbort,InstallAttempted,AbortAttempted) and InstallAttempted and AbortAttempted,'admitted abort boundary marks exact attempt');
 X:=Default(TRuneHeaderAction);X.Kind:=rhaSetEligibleVisibility;X.Flag:=True;CheckRejected(X,H,'no-op complete All rejected');
 H2:=H.Clone;H2.Columns[0].Mandatory:=True;H2.Columns[1].Mandatory:=True;X.Flag:=False;CheckRejected(X,H2,'mandatory-only bulk rejected');
 X:=Default(TRuneHeaderAction);X.Kind:=rhaMoveColumn;CheckRejected(X,H,'movement unavailable in chooser');
 Old.Version.Generation:=12;Old.Version.Revision:=High(UInt64)-1;Old.DataEpoch:=High(UInt64)-1;Old.SourceEpoch:=9;
 Actual:=Old;Inc(Actual.Version.Revision);Inc(Actual.DataEpoch);Pair.Header:=H.Stamp;Pair.Body:=Actual;
 Scope.Root:='neutral_grid';Scope.Lease:=High(UInt64);Scope.OwnerIncarnation:=9;Scope.Attachment:=7;Scope.DocumentGeneration:=8;
 Receipt:=Default(TRuneIntegratedReceipt);
 Receipt.Serial:=High(UInt64);Receipt.Scope:=Scope;Receipt.Expected:=Pair;Receipt.Action:=Default(TRuneHeaderAction);
 Receipt.Action.Kind:=rhaSetColumnVisible;Receipt.Action.Column:=C2;Receipt.Action.Flag:=False;
 Parsed:=ReadRuneIntegratedReceipt(Receipt.ToJson);Check(Parsed.Matches(Receipt),'exact UInt64 receipt and independent source epochs');
 P:=Default(TRuneIntegratedPublicationId);P.Serial:=High(UInt64)-1;P.Kind:=ripInstall;P.Scope:=Scope;P.PriorBody:=Old;P.Actual:=Pair;
 Check(not RuneIntegratedMayLearnInstallPublication(False,Scope,Old,Pair,P),'no install attempt cannot learn same-scope publication');
 Check(RuneIntegratedMayLearnInstallPublication(True,Scope,Old,Pair,P),'attempted install exact issued publication only');
 Check(not RuneIntegratedMayLearnInstallPublication(True,Scope,Actual,Pair,P),'different prior body cannot learn publication');
 Pub:=ReadRuneIntegratedPublication('{"publication":{"identity":'+P.ToJson+',"phase":"pending_adoption"}}');
 Check((Pub.Phase=rippPendingAdoption) and Pub.Identity.Matches(P),'pending publication retains exact identity');
 Check(RuneIntegratedPublicationJson(ripoRetire,Pub.Identity)='{"op":"retire_publication","publication":'+P.ToJson+'}','pending publication retire request keeps exact identity');
 Pub:=ReadRuneIntegratedPublication('{"publication":{"identity":'+P.ToJson+',"phase":"retired"}}');
 Check((Pub.Phase=rippRetired) and Pub.Identity.Matches(P),'retired publication retains exact identity');
 Rejected:=False;
 try Pub:=ReadRuneIntegratedPublication('{"publication":{"identity":'+P.ToJson+',"phase":"cleanup_pending"}}')
 except on E:ERuneError do Rejected:=True end;
 Check(Rejected,'unreachable publication cleanup_pending rejected');
 J:='{"transaction":{"receipt":'+Receipt.ToJson+',"phase":"cleanup_pending","effect":"indeterminate","view":"cleanup_pending","actual":null}}';
 Tx:=ReadRuneIntegratedTransaction(J);
 Check((Tx.Phase=ritCleanupPending) and Tx.HasEffect and (Tx.Effect=rheIndeterminate) and Tx.HasView and (Tx.View=rhvCleanupPending) and not Tx.HasActual and Tx.Receipt.Matches(Receipt),'transaction cleanup_pending and view retained');
 J:=StringReplace(J,'"phase":"cleanup_pending"','"phase":"terminal"',[]);Rejected:=False;
 try Tx:=ReadRuneIntegratedTransaction(J) except on E:ERuneError do Rejected:=True end;
 Check(Rejected,'terminal transaction cannot disguise pending cleanup');
 Caps:='{"press":false,"double":false,"enter":false,"copy":false}';
 Snapshot:=RuneTableCellDataJson(B.Data,Default(TRuneTableKey),Default(TRuneTableKey),False);
 Snapshot:=Copy(Snapshot,1,Length(Snapshot)-1)+',"presentation":'+B.Presentation.ToJson+'}';
 Readback:='{"scope":'+Scope.ToJson+',"actual":'+Pair.ToJson+',"body":'+Actual.ToJson+',"body_value":{"snapshot":'+Snapshot+',"capabilities":'+Caps+
  '},"header":'+RuneIntegratedHeaderJson(H)+',"transaction":null,"publication":{"identity":'+P.ToJson+',"phase":"adopted"},'+
  '"source_uncertain":false,"presented":false,"enabled":false,"retired":false}';
 S:=ReadRuneIntegratedState(Readback);Check(S.HasPair and not S.Retired and not S.Enabled and S.MatchesPair(Scope,H,A),'adopted undrawn exact paired body');
 H2:=H.Clone;H2.OpaqueOwnerSummary:='wrong';Check(not S.MatchesPair(Scope,H2,A),'same stamp different header projection refused');
 J:=StringReplace(Readback,'"retired":false','"retired":true',[]);S:=ReadRuneIntegratedState(J);
 Check(S.Retired and not S.MatchesPair(Scope,H,A),'actual retired distinct from disabled');
 J:=StringReplace(Readback,'"retired":false','"retired":false,"retired":true',[]);Rejected:=False;
 try S:=ReadRuneIntegratedState(J) except on E:ERuneError do Rejected:=True end;Check(Rejected,'duplicate readback field rejected');
 H2:=H.Clone;H2.Columns[0].Visible:=False;H2.Columns[1].Visible:=False;SetLength(H2.VisibleOrder,0);
 C:=Default(TRuneIntegratedBodyValue);C.Data.Selection:=TRuneTableSelection.Clear;C.Data.Sort:=TRuneTableSort.None;
 C.ValidateFor(H2);Check((H2.SourceTotal=2)and(Length(C.Data.Rows)=0)and(Length(C.Data.Columns)=0),'logical N retained with true empty body');
end;
begin
 try Run;Writeln('PASS total ',Checks) except on E:Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message);ExitCode:=1 end end
end.
