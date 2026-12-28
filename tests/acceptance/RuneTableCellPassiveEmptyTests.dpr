// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableCellPassiveEmptyTests;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,Classes,{$ELSE}System.SysUtils,System.Classes,{$ENDIF}
  RuneTableModel, RuneTableCellModel, RuneTableCellController, RuneTableCellPresentation, RuneRibbon, RuneErrors, RuneEmbedded;
const
  EmptyState='{"stamp":{"generation":9007199254740993,"revision":4,"data_epoch":7,"scope_epoch":0,"geometry_epoch":0,"attachment":0,"focus_epoch":0,"source_epoch":11},'+
  '"active":null,"capabilities":{"press":true,"double":false,"enter":false,"copy":false},"interactive":false,"presented":false,'+
  '"accepted_first":null,"pending":null,"busy":false,"columns":[],"rows":[],"sort":null}';
var Base,S,Readback:TRuneTableCellState;E:TRuneTableVersion;Checks:Integer;
  Controller:TRuneTableCellController;Asset:TRuneTableCellAsset;Row,Col:TRuneTableKey;Bytes:TBytes;
procedure Check(OK:Boolean;const Name:string);
begin
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});
  Inc(Checks);Writeln('OK ',Name)
end;
function Matches(const Candidate:TRuneTableCellState):Boolean;
begin Result:=RuneTableCellPassiveEmptyMatches(Candidate,Base.Stamp.Version,Base.Stamp.DataEpoch,Base.Stamp.SourceEpoch) end;
procedure NoRowsTests;
const
  HeaderState='{"stamp":{"generation":9007199254740993,"revision":8,"data_epoch":13,"scope_epoch":0,"geometry_epoch":0,"attachment":0,"focus_epoch":0,"source_epoch":17},'+
  '"active":null,"capabilities":{"press":true,"double":false,"enter":false,"copy":false},"interactive":false,"presented":false,"accepted_first":null,"pending":null,"busy":false,'+
  '"columns":[{"key":"s:YQ","label":"Same","width":80,"editable":false},{"key":"s:Yg","label":"Same","width":120,"editable":false}],"rows":[],"sort":{"key":"s:Yg","descending":true}}';
var Header,Candidate,OutState:TRuneTableCellState;D,W:TRuneTableSnapshot;T:TRuneTableColumn;C:TRuneTableCellController;
  function Accepts(const State:TRuneTableCellState;const ExpectedData:TRuneTableSnapshot):Boolean;
  begin Result:=RuneTableCellPassiveNoRowsMatches(State,Header.Stamp.Version,Header.Stamp.DataEpoch,Header.Stamp.SourceEpoch,ExpectedData) end;
begin
  Header:=ReadRuneTableCellState(HeaderState);D:=Header.Data.Clone;
  Check(Accepts(Header,D),'no rows exact two duplicate captions distinct ordered keys and sort');
  Candidate:=Header;Candidate.Presentation:=TRuneTableCellPresentation.None.WithHeaderFilters([
    TRuneTableCellHeaderFilter.Make(D.Columns[0].Key,True,'Filter first active')]);
  Check(not Accepts(Candidate,D),'actionable header metadata is not passive no-row evidence');
  Check(not RuneTableCellPassiveEmptyMatches(Header,Header.Stamp.Version,13,17),'no-row proof distinct from zero-visible');
  W:=D.Clone;W.Columns:=nil;Check(not Accepts(Header,W),'no-row expected schema cannot be empty');
  W:=D.Clone;SetLength(W.Rows,1);Check(not Accepts(Header,W),'no-row expected rows must be empty');
  W:=D.Clone;T:=W.Columns[0];W.Columns[0]:=W.Columns[1];W.Columns[1]:=T;
  Check(not Accepts(Header,W),'duplicate-caption reordered keys denied');
  W:=D.Clone;W.Columns[0].Caption:='Changed';Check(not Accepts(Header,W),'stale column caption denied');
  W:=D.Clone;W.Columns[0].Width:=81;Check(not Accepts(Header,W),'stale column width denied');
  W:=D.Clone;W.Columns[0].Editable:=True;Check(not Accepts(Header,W),'editable expected column denied');
  W:=D.Clone;W.Sort.Descending:=False;Check(not Accepts(Header,W),'stale sort direction denied');
  W:=D.Clone;W.Sort:=TRuneTableSort.ByColumn(W.Columns[0].Key,True);Check(not Accepts(Header,W),'stale sort key denied');
  W:=D.Clone;W.Sort:=TRuneTableSort.None;Check(not Accepts(Header,W),'stale absent sort denied');
  W:=D.Clone;Candidate:=Header;Candidate.Data:=W;
  Check(Accepts(Candidate,W),'exact current no-sort schema allowed');
  W:=D.Clone;W.Selection:=TRuneTableSelection.Keep;Check(not Accepts(Header,W),'no-row expected selection must be clear');
  W:=D.Clone;W.Columns[1]:=W.Columns[0];W.Sort:=TRuneTableSort.None;
  Candidate:=Header;Candidate.Data:=W;Check(not Accepts(Candidate,W),'forged duplicate key schema denied');
  W:=D.Clone;W.Columns[0].Width:=0;Candidate:=Header;Candidate.Data:=W;
  Check(not Accepts(Candidate,W),'forged out-of-range column width denied');
  Candidate:=Header;Candidate.PendingSerial:=1;Check(not Accepts(Candidate,D),'no-row pending receipt denied');
  Candidate:=Header;Inc(Candidate.Stamp.SourceEpoch);Check(not Accepts(Candidate,D),'no-row stale source epoch denied');
  C:=TRuneTableCellController.Create(nil);
  try
    OutState:=Header;
    Check(not C.TryReadPassiveNoRowsAt(nil,Header.Stamp.Version,13,17,D,OutState),'unattached no-row controller denied');
    Check(not OutState.Stamp.Version.Valid,'unattached no-row clears output')
  finally C.Free end;
end;
type
  THeaderGuardProbe=class(TComponent)
  public
    function Capture(out W:TRuneHeaderFilterNativeWitness):Boolean;
    function CaptureOther(out W:TRuneHeaderFilterNativeWitness):Boolean;
    function Current(const W:TRuneHeaderFilterNativeWitness):Boolean;
    function CurrentOther(const W:TRuneHeaderFilterNativeWitness):Boolean;
  end;
function THeaderGuardProbe.Capture(out W:TRuneHeaderFilterNativeWitness):Boolean;
begin W:=Default(TRuneHeaderFilterNativeWitness);Result:=False end;
function THeaderGuardProbe.CaptureOther(out W:TRuneHeaderFilterNativeWitness):Boolean;
begin W:=Default(TRuneHeaderFilterNativeWitness);Result:=True end;
function THeaderGuardProbe.Current(const W:TRuneHeaderFilterNativeWitness):Boolean;
begin Result:=W.Epoch<>0 end;
function THeaderGuardProbe.CurrentOther(const W:TRuneHeaderFilterNativeWitness):Boolean;
begin Result:=W.Epoch=0 end;
procedure HeaderGuardTests;
var A,B:THeaderGuardProbe;C:TRuneTableCellController;
begin
  A:=THeaderGuardProbe.Create(nil);B:=THeaderGuardProbe.Create(nil);C:=TRuneTableCellController.Create(nil);
  try
    Check(RuneHeaderFilterGuardMethodsMatch(A,A,A.Capture,A.Capture,A.Current,A.Current),'exact same weak receiver and exact method identities');
    Check(not RuneHeaderFilterGuardMethodsMatch(A,B,A.Capture,B.Capture,A.Current,B.Current),'same method body on distinct receiver denied');
    Check(not RuneHeaderFilterGuardMethodsMatch(A,A,A.Capture,B.Capture,A.Current,A.Current),'wrong receiver alias in capture method data denied');
    Check(not RuneHeaderFilterGuardMethodsMatch(A,A,A.Capture,A.CaptureOther,A.Current,A.Current),'same receiver alternate capture method denied');
    Check(not RuneHeaderFilterGuardMethodsMatch(A,A,A.Capture,A.Capture,A.Current,A.CurrentOther),'same receiver alternate current method denied');
    Check(not RuneHeaderFilterGuardMethodsMatch(A,A,A.Capture,nil,A.Current,A.Current),'missing method denied');
    Check(not C.HeaderFilterGuardMatches(A,A.Capture,A.Current),'unattached controller cannot attest weak native readiness')
  finally C.Free;B.Free;A.Free end
end;
procedure HeaderOnlyTests;
const
  Current='{"stamp":{"generation":91,"revision":5,"data_epoch":8,"scope_epoch":4,"geometry_epoch":6,"attachment":2,"focus_epoch":7,"source_epoch":9},'+
  '"active":null,"capabilities":{"press":false,"double":false,"enter":false,"copy":false},"interactive":true,"presented":true,"busy":false,"pending":null,"accepted_first":null,'+
  '"columns":[{"key":"s:YQ","label":"Same","width":80,"editable":false},{"key":"s:Yg","label":"Same","width":120,"editable":false}],"rows":[],"sort":{"key":"s:Yg","descending":true},'+
  '"presentation":{"assets":[],"row_heights":[],"cells":[],"header_filters":[{"column":"s:YQ","active":true,"accessible_name":"Filter first active"},{"column":"s:Yg","active":false,"accessible_name":"Filter second"}]},'+
  '"header_filter_presented":["s:YQ"]}';
var H,Q:TRuneTableCellState;D:TRuneTableSnapshot;Caps:TRuneTableCellCapabilities;Wire:string;
  function Denied(const Text:string):Boolean;
  begin Result:=False;try ReadRuneTableCellState(Text) except on ERuneProtocolError do Result:=True end end;
  function Match(const V:TRuneTableCellState):Boolean;
  begin Result:=RuneTableCellHeaderOnlyMatches(V,H.Stamp.Version,8,9,D) end;
begin
  H:=ReadRuneTableCellState(Current);D:=H.Data.Clone;
  Check(Match(H),'actual presented header keys support current idle zero-row header-only model');
  Check(not RuneTableCellPassiveNoRowsMatches(H,H.Stamp.Version,8,9,D),'header-only proof is distinct from old passive blank proof');
  Check(RuneTableCellHasPresentedHeaderFilter(H,D.Columns[0].Key) and
    not RuneTableCellHasPresentedHeaderFilter(H,D.Columns[1].Key),'only genuine drawn named glyph not metadata-only clipped sibling');
  Q:=H;Q.HeaderFilterPresented:=nil;Check(not Match(Q),'true generic presented flag alone is not a header Drawn witness');
  Q:=H;Q.Capabilities.Press:=True;Check(not Match(Q),'header-only denies residual body row capability');
  Q:=H;Q.Busy:=True;Check(not Match(Q),'header-only denies active claimed work');
  Q:=H;Q.Interactive:=False;Check(not Match(Q),'header-only denies noninteractive state');
  Q:=H;Inc(Q.Stamp.DataEpoch);Check(not Match(Q),'header-only denies stale data identity');
  Check(Denied(StringReplace(Current,'"header_filter_presented":["s:YQ"]','"header_filter_presented":[]',[])),'explicit empty header Drawn vector rejected');
  Check(Denied(StringReplace(Current,'"header_filter_presented":["s:YQ"]','"header_filter_presented":["s:YQ","s:YQ"]',[])),'duplicate actual header Drawn key rejected');
  Check(Denied(StringReplace(Current,'"header_filter_presented":["s:YQ"]','"header_filter_presented":["s:Yg","s:YQ"]',[])),'header Drawn vector must follow stable visible order');
  Check(Denied(StringReplace(Current,'"header_filter_presented":["s:YQ"]','"header_filter_presented":["s:Yw"]',[])),'unknown actual header Drawn key rejected');
  Caps:=Default(TRuneTableCellCapabilities);
  Wire:=RuneTableCellReplacePresentedJson(H.Stamp.Version,10,D,TRuneTableActiveCell.None,H.Presentation);
  Check(Pos('"capabilities"',Wire)=0,'legacy full page replacement omits capability mask');
  Wire:=RuneTableCellReplacePresentedCapabilitiesJson(H.Stamp.Version,10,D,TRuneTableActiveCell.None,H.Presentation,Caps);
  Check(Pos('"capabilities":{"press":false,"double":false,"enter":false,"copy":false}',Wire)>0,'explicit zero-row replacement writes full disabled row capability mask');
  Caps:=TRuneTableCellCapabilities.ReadOnlyPress;Wire:=RuneTableCellReplaceCapabilitiesJson(H.Stamp.Version,11,D,TRuneTableActiveCell.None,Caps);
  Check(Pos('"capabilities":{"press":true,"double":false,"enter":false,"copy":false}',Wire)>0,'explicit restore writes row capability mask atomically in replacement')
end;
begin
  Base:=ReadRuneTableCellState(EmptyState);E:=Base.Stamp.Version;
  Check(E.Generation=UInt64(9007199254740993),'exact large owner generation');
  Check(not Base.Stamp.NativeValid,'detached model has no native receipt');
  Check(Matches(Base),'strict detached 0/0 none matches');
  S:=Base;S.Presentation:=TRuneTableCellPresentation.Make([],[],[]);
  Check(Matches(S),'explicit empty presentation permitted');
  S:=Base;S.Presentation:=TRuneTableCellPresentation.None.WithHeaderFilters([
    TRuneTableCellHeaderFilter.Make(TRuneTableKey.Signed(1),False,'Filter')]);
  Check(not Matches(S),'forged header metadata is not passive zero-visible evidence');
  S:=Base;Inc(S.Stamp.Version.Revision);Check(not Matches(S),'stale revision denied');
  S:=Base;Inc(S.Stamp.Version.Generation);Check(not Matches(S),'stale owner generation denied');
  S:=Base;Inc(S.Stamp.SourceEpoch);Check(not Matches(S),'stale source epoch denied');
  S:=Base;Inc(S.Stamp.DataEpoch);Check(not Matches(S),'stale data epoch denied');
  Check(not RuneTableCellPassiveEmptyMatches(Base,Default(TRuneTableVersion),7,11),'invalid expected version denied');
  Check(not RuneTableCellPassiveEmptyMatches(Base,E,0,11),'zero expected data denied');
  Check(not RuneTableCellPassiveEmptyMatches(Base,E,7,0),'zero expected source denied');
  Row:=TRuneTableKey.Signed(1);Col:=TRuneTableKey.Text('a');
  S:=Base;S.Active:=TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(Row,Col));
  Check(not Matches(S),'active cell denied even with zero rows');
  S:=Base;S.Active.Cell.RowKey:=Row;Check(not Matches(S),'noncanonical inactive row denied');
  S:=Base;S.Active.Cell.ColumnKey:=Col;Check(not Matches(S),'noncanonical inactive column denied');
  S:=Base;S.Data.Selection:=TRuneTableSelection.Select(Row);Check(not Matches(S),'selected row denied');
  S:=Base;S.Data.Selection:=TRuneTableSelection.Keep;Check(not Matches(S),'keep selection denied');
  S:=Base;SetLength(S.Data.Columns,1);S.Data.Columns[0]:=TRuneTableColumn.Make(Col,'Header',80,False);
  Check(not Matches(S),'headers-only not zero-visible body');
  S:=Base;SetLength(S.Data.Rows,1);S.Data.Rows[0].Key:=Row;Check(not Matches(S),'nonempty rows denied');
  S:=Base;S.Data.Sort:=TRuneTableSort.ByColumn(Col,False);Check(not Matches(S),'source header sort denied in zero-visible body');
  S:=Base;S.Busy:=True;Check(not Matches(S),'busy source denied');
  S:=Base;S.Interactive:=True;Check(not Matches(S),'interactive body denied');
  S:=Base;S.Presented:=True;Check(not Matches(S),'presented body denied');
  S:=Base;S.PendingSerial:=8;Check(not Matches(S),'pending receipt denied');
  S:=Base;S.AcceptedFirst:=9;Check(not Matches(S),'accepted first receipt denied');
  SetLength(Bytes,3);Bytes[0]:=1;Bytes[1]:=2;Bytes[2]:=3;Asset:=TRuneTableCellAsset.Make(TRuneTableKey.Text('art'),TRuneRibbonIcon.Png(Bytes));
  S:=Base;S.Presentation:=TRuneTableCellPresentation.Make([Asset],[],[TRuneTableCellDecoration.IconText(Row,Col,Asset.Key)]);Check(not Matches(S),'retained artwork denied');
  S:=Base;S.Presentation:=TRuneTableCellPresentation.Make([],[TRuneTableCellRowHeight.Make(Row,30)],[]);Check(not Matches(S),'retained row height denied');
  S:=Base;S.Presentation:=TRuneTableCellPresentation.Make([],[],[TRuneTableCellDecoration.Text(Row,Col)]);Check(not Matches(S),'retained decoration denied');
  S:=Base;S.Stamp.ScopeEpoch:=13;S.Stamp.GeometryEpoch:=14;S.Stamp.Attachment:=15;S.Stamp.FocusEpoch:=16;
  Check(S.Stamp.NativeValid and Matches(S),'native scope alone does not make passive model an input receipt');
  Controller:=TRuneTableCellController.Create(nil);
  try
    Readback:=Base;
    Check(not Controller.TryReadPassiveEmptyAt(nil,E,7,11,Readback),'unattached controller denies without DLL');
    Check(not Readback.Stamp.Version.Valid,'failed controller proof clears output')
  finally Controller.Free end;
  NoRowsTests;HeaderOnlyTests;HeaderGuardTests;
  if Checks<>73 then raise Exception.Create('unexpected passive and header-only model check count');
  Writeln('PASS ',Checks,' exact passive-empty/no-row/header-only model checks; no native surface proof, DLL or GUI')
end.
