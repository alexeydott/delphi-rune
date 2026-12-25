// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableCellModelTests;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel, RuneTableCellController, RuneEmbedded;
var P:TRuneTableCellProposal; R:TRuneTableCellClaimV1; O:TRuneTableCellReplyV1;
 S:TRuneTableCellState; Data:TRuneTableSnapshot; Active:TRuneTableActiveCell; C:TRuneTableCellController;
 A:TRuneTableCellOutcome; I,Checks:Integer; T:UTF8String; J:string;
procedure Check(Cond:Boolean; const Name:string);
begin if not Cond then raise Exception.Create(Name);Inc(Checks) end;
procedure Reject(const Json:string);
begin
  try P:=ReadRuneTableCellProposal(Json);raise Exception.Create('malformed proposal accepted: '+Json)
  except on ERuneProtocolError do Inc(Checks) end
end;
const
 Receipt='{"receipt":{"serial":18446744073709551615,"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"action":{"op":"press","row":"i:9007199254740993","column":"s:YWJj"}}';
 StateJson='{"stamp":{"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"active":{"row":"i:9007199254740993","column":"s:YWJj"},"capabilities":{"press":true,"double":true,"enter":false,"copy":true},"interactive":true,"presented":true,"accepted_first":null,"pending":null,"busy":false,"columns":[{"key":"s:YWJj","label":"Column","width":80,"editable":false}],"rows":[{"key":"i:9007199254740993","cells":["Value"]}],"sort":null}';
begin
  Check(RUNE_EMBED_WIN32_OWNER_CELL=4,'strict surface kind');Check(SizeOf(R)=608,'claim size');Check(SizeOf(O)=40,'reply size');
  Check(NativeUInt(@R.ClaimId)-NativeUInt(@R)=16,'claim ID offset');
  Check(NativeUInt(@R.SourceEpoch)-NativeUInt(@R)=88,'source epoch offset');
  Check(NativeUInt(@R.Row)-NativeUInt(@R)=96,'row offset');Check(NativeUInt(@R.Column)-NativeUInt(@R)=352,'column offset');
  Check(NativeUInt(@O.ClaimId)-NativeUInt(@O)=32,'reply ID offset');
  P:=ReadRuneTableCellProposal(Receipt);Check(P.Serial=High(UInt64),'exact max serial');
  Check(P.Stamp.Version.Generation=UInt64(9007199254740993),'exact version');
  Check(P.Action=rtcPress,'press action');
  Check(P.Cell.RowKey.Wire='i:9007199254740993','exact row');
  Check(P.Cell.ColumnKey.Wire='s:YWJj','exact key');
  R:=Default(TRuneTableCellClaimV1);R.Size:=608;R.ClaimId:=42;R.Serial:=P.Serial;R.Action:=2;
  R.Generation:=P.Stamp.Version.Generation;R.Revision:=P.Stamp.Version.Revision;R.DataEpoch:=P.Stamp.DataEpoch;
  R.ScopeEpoch:=P.Stamp.ScopeEpoch;R.GeometryEpoch:=P.Stamp.GeometryEpoch;R.Attachment:=P.Stamp.Attachment;R.FocusEpoch:=P.Stamp.FocusEpoch;R.SourceEpoch:=P.Stamp.SourceEpoch;
  T:=UTF8Encode(P.Cell.RowKey.Wire);R.RowLen:=Length(T);for I:=1 to Length(T) do R.Row[I-1]:=Byte(T[I]);
  T:=UTF8Encode(P.Cell.ColumnKey.Wire);R.ColumnLen:=Length(T);for I:=1 to Length(T) do R.Column[I-1]:=Byte(T[I]);
  VerifyRuneTableCellClaim(R,P);Inc(Checks);
  R.Row[255]:=1;try VerifyRuneTableCellClaim(R,P);raise Exception.Create('padding accepted') except on ERuneProtocolError do Inc(Checks) end;
  O:=Default(TRuneTableCellReplyV1);O.Size:=40;O.ClaimId:=42;O.Terminal:=1;O.SourceStatus:=1;O.ViewStatus:=2;O.Generation:=R.Generation;O.Revision:=R.Revision;
  A:=ReadRuneTableCellOutcome(O,42);Check(A.Terminal and (A.SourceStatus=rtcsCommitted) and (A.ViewStatus=rtcvRetired),'committed, retired view');
  Reject(StringReplace(UnicodeString(Receipt),'"revision":1','"revision":1.0',[]));
  Reject(StringReplace(UnicodeString(Receipt),'"serial":18446744073709551615','"serial":18446744073709551616',[]));
  Reject(StringReplace(UnicodeString(Receipt),'"focus_epoch":6','"focus_epoch":0',[]));
  Reject(StringReplace(UnicodeString(Receipt),'"op":"press"','"op":"sort"',[]));
  Reject(StringReplace(UnicodeString(Receipt),'"row":"i:9007199254740993"','"row":" "',[]));
  S:=ReadRuneTableCellState(StateJson);Check(S.Active.Present and S.Presented and S.Interactive,'read active state');
  Data:=S.Data;Active:=S.Active;J:=RuneTableCellReplaceJson(S.Stamp.Version,S.Stamp.SourceEpoch,Data,Active);
  Check(Pos('"active":{"row":"i:9007199254740993","column":"s:YWJj"}',J)>0,'exact active cell on replace');
  Check(Pos('"selection":',J)=0,'not row-only wire');
  C:=TRuneTableCellController.Create(nil);try Check(not C.Active,'no native load from controller create') finally C.Free end;
  Writeln('PASS ',Checks,' structural typed owner-cell checks; no production DLL or GUI');
end.
