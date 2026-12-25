// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableCellModelTests;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneBridge, RuneErrors, RuneHostController, RuneTableModel, RuneTableCellModel, RuneTableCellController, RuneTableCellPresentation, RuneRibbon, RuneBindingJson, RuneWireUtf8, RuneEmbedded;
var P:TRuneTableCellProposal; R:TRuneTableCellClaimV1; O:TRuneTableCellReplyV1;
 S:TRuneTableCellState; Data:TRuneTableSnapshot; Active:TRuneTableActiveCell; C:TRuneTableCellController;
 A:TRuneTableCellOutcome; I,Checks:Integer; T:UTF8String; J:string;
procedure Check(Cond:Boolean; const Name:string);
begin if not Cond then raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});Inc(Checks) end;
function ReplaceOnce(const Source,Before,After:string):string;
var I:Integer;
begin
  I:=Pos(Before,Source);if I=0 then raise Exception.Create('Test replacement anchor absent');
  Result:=Copy(Source,1,I-1)+After+Copy(Source,I+Length(Before),MaxInt)
end;
procedure Reject(const Json:string);
begin
  try P:=ReadRuneTableCellProposal(Json);raise Exception.Create({$IFDEF FPC}UTF8Encode('malformed proposal accepted: '+Json){$ELSE}'malformed proposal accepted: '+Json{$ENDIF})
  except on ERuneProtocolError do Inc(Checks) end
end;
const
 Receipt='{"receipt":{"serial":18446744073709551615,"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"action":{"op":"press","row":"i:9007199254740993","column":"s:YWJj"}}';
 StateJson='{"stamp":{"generation":9007199254740993,"revision":1,"data_epoch":2,"scope_epoch":3,"geometry_epoch":4,"attachment":5,"focus_epoch":6,"source_epoch":7},"active":{"row":"i:9007199254740993","column":"s:YWJj"},"capabilities":{"press":true,"double":true,"enter":false,"copy":true},"interactive":true,"presented":true,"accepted_first":null,"pending":null,"busy":false,"columns":[{"key":"s:YWJj","label":"Column","width":80,"editable":false}],"rows":[{"key":"i:9007199254740993","cells":["Value"]}],"sort":null}';
procedure PresentationTests;
var K,Row,Col:TRuneTableKey;Assets:TRuneTableCellAssets;Heights:TRuneTableCellRowHeights;
  Ds,CopyDs:TRuneTableCellDecorations;CopyAssets:TRuneTableCellAssets;Bytes:TBytes;
  V,ReadBack:TRuneTableCellPresentation;D:TRuneBindingJson;Wire,Hint,Name,Plain:string;
  Caps:TRuneTableCellCapabilities;PageCopy:TRuneTableSnapshot;Proposal:TRuneTableCellProposal;U:UTF8String;
{$IFDEF FPC}OldCP:TSystemCodePage;{$ENDIF}
  procedure RejectState(const Text:string);
  begin
    try ReadRuneTableCellState(Text);raise Exception.Create('malformed presentation accepted')
    except on ERuneProtocolError do Inc(Checks) end
  end;
begin
  Check(not S.Presentation.Present,'legacy state lacks explicit presentation');
  Row:=S.Active.Cell.RowKey;Col:=S.Active.Cell.ColumnKey;K:=TRuneTableKey.Text('art');
  SetLength(Bytes,3);Bytes[0]:=1;Bytes[1]:=2;Bytes[2]:=3;
  SetLength(Assets,1);Assets[0]:=TRuneTableCellAsset.Make(K,TRuneRibbonIcon.Png(Bytes));
  SetLength(Heights,1);Heights[0]:=TRuneTableCellRowHeight.Make(Row,44.5);
  SetLength(Ds,1);SetLength(Hint,6);Hint[1]:=WideChar($0422);Hint[2]:=WideChar($4E2D);
  Hint[3]:=#13;Hint[4]:=#10;Hint[5]:=WideChar($D801);Hint[6]:=WideChar($DC00);
  SetLength(Name,2);Name[1]:=WideChar($0418);Name[2]:=WideChar($4E2D);
  Ds[0]:=TRuneTableCellDecoration.IconText(Row,Col,K,16,4,True).WithAccessibleName(Name).WithHint(Hint,rtchrIcon).WithIconAction;
  V:=TRuneTableCellPresentation.Make(Assets,Heights,Ds);
  V.ValidateFor(S.Data,True);
  Bytes[0]:=9;Assets[0].Icon.PngBytes[1]:=9;Ds[0].HintText:='mutated';Heights[0].HeightDIP:=90;
  CopyAssets:=V.Assets;CopyAssets[0].Icon.PngBytes[2]:=9;CopyDs:=V.Cells;CopyDs[0].AccessibleName:='mutated';
  Check(V.Assets[0].Icon.PngBytes[0]=1,'immutable input PNG first byte');
  Check(V.Assets[0].Icon.PngBytes[1]=2,'immutable catalogue PNG');
  Check(V.Assets[0].Icon.PngBytes[2]=3,'independent readback PNG');
  Check(V.RowHeights[0].HeightDIP=44.5,'immutable row height');
  Check(V.Cells[0].AccessibleName=Name,'immutable cell name');
  Check(V.Cells[0].HintText=ReplaceOnce(Hint,#13#10,#10),'canonical LF hint');
{$IFDEF FPC}
  OldCP:=DefaultSystemCodePage;SetMultiByteConversionCodePage(1252);
  try
{$ENDIF}
    Wire:=V.ToJson;
    Check(Pos('"height_dip":44.5',Wire)>0,'invariant finite row height');
    Check(Pos('"png":"010203"',Wire)>0,'exact immutable artwork wire');
    D:=TRuneBindingJson.Create(Wire);
    try ReadBack:=ReadRuneTableCellPresentation(D.Root);Check(ReadBack.ToJson=Wire,'exact typed presentation JSON roundtrip')
    finally D.Free end;
    ReadBack.ValidateFor(S.Data,True);
    Check(ReadBack.Cells[0].AccessibleName=Name,'Unicode source name roundtrip');
    Check(ReadBack.Cells[0].HintText=V.Cells[0].HintText,'Cyrillic CJK supplementary hint roundtrip');
    U:=WireEncode(ReadBack.Cells[0].HintText);
    Check((Length(U)=10) and (Ord(U[1])=$D0) and (Ord(U[2])=$A2) and
      (Ord(U[3])=$E4) and (Ord(U[4])=$B8) and (Ord(U[5])=$AD) and (Ord(U[6])=10) and
      (Ord(U[7])=$F0) and (Ord(U[8])=$90) and (Ord(U[9])=$90) and (Ord(U[10])=$80),
      'exact UTF-8 independent of process code page');
    Plain:=UnicodeString(StateJson);
    S:=ReadRuneTableCellState(Copy(Plain,1,Length(Plain)-1)+',"presentation":'+Wire+'}');
    Check(S.Presentation.Present and S.Presentation.Cells[0].IconAction,'strict optional native readback');
    RejectState(Copy(Plain,1,Length(Plain)-1)+',"presentation":null}');
    RejectState(Copy(Plain,1,Length(Plain)-1)+',"presentation":'+ReplaceOnce(Wire,'"icon_size":16','"icon_size":0')+'}');
    RejectState(Copy(Plain,1,Length(Plain)-1)+',"presentation":'+ReplaceOnce(Wire,'"mode":"icon_text"','"mode":"text"')+'}');
    RejectState(Copy(Plain,1,Length(Plain)-1)+',"presentation":'+ReplaceOnce(Wire,'"height_dip":44.5','"height_dip":513')+'}');
    RejectState(Copy(Plain,1,Length(Plain)-1)+',"presentation":'+ReplaceOnce(Wire,'"icon_action":true','"icon_action":null')+'}');
    Caps:=S.Capabilities;
    Wire:=RuneTableCellEnablePresentedJson(S.Stamp.Version,S.Stamp.SourceEpoch,Caps,Active,V);
    D:=TRuneBindingJson.Create(Wire);try Check(D.Root.Field('presentation')<>nil,'explicit enable object') finally D.Free end;
    Wire:=RuneTableCellReplacePresentedJson(S.Stamp.Version,S.Stamp.SourceEpoch,Data,Active,V);
    D:=TRuneBindingJson.Create(Wire);try Check((D.Root.Field('presentation')=nil) and (D.Root.Field('snapshot').Field('presentation')<>nil),'replacement nested object') finally D.Free end;
    Check(RuneTableCellReplacePresentedJson(S.Stamp.Version,S.Stamp.SourceEpoch,Data,Active,TRuneTableCellPresentation.None)=
      RuneTableCellReplaceJson(S.Stamp.Version,S.Stamp.SourceEpoch,Data,Active),'omission byte-identical clear');
    PageCopy:=Data.Clone;PageCopy.Rows[0].Cells[0]:=WideChar($A0);
    Ds[0]:=TRuneTableCellDecoration.IconText(Row,Col,K);
    V:=TRuneTableCellPresentation.Make(Copy(V.Assets,0,1),V.RowHeights,Ds);
    try V.ValidateFor(PageCopy,True);raise Exception.Create('blank source icon has no name')
    except on ERuneProtocolError do Inc(Checks) end;
    Ds[0]:=Ds[0].WithAccessibleName(Name).WithIconAction;
    V:=TRuneTableCellPresentation.Make(V.Assets,V.RowHeights,Ds);
    V.ValidateFor(PageCopy,True);Inc(Checks);
    try V.ValidateFor(PageCopy,False);raise Exception.Create('disabled press capability accepted')
    except on ERuneProtocolError do Inc(Checks) end;
    try TRuneTableCellPresentation.Make(V.Assets,V.RowHeights,[Ds[0],Ds[0]]);raise Exception.Create('duplicate decoration accepted')
    except on ERuneProtocolError do Inc(Checks) end;
    try TRuneTableCellPresentation.Make(V.Assets,V.RowHeights,[]);raise Exception.Create('orphan artwork accepted')
    except on ERuneProtocolError do Inc(Checks) end;
    Ds[0].RowKey:=TRuneTableKey.Signed(-9);
    V:=TRuneTableCellPresentation.Make(V.Assets,V.RowHeights,Ds);
    try V.ValidateFor(PageCopy,True);raise Exception.Create('missing decorated row accepted')
    except on ERuneProtocolError do Inc(Checks) end;
    Proposal:=ReadRuneTableCellProposal(ReplaceOnce(UnicodeString(Receipt),'"op":"press"','"op":"press_icon"'));
    Check(Proposal.Action=rtcPressIcon,'exclusive icon-release opcode');
    R.Row[255]:=0;R.Action:=6;VerifyRuneTableCellClaim(R,Proposal);Inc(Checks);
    Check(Pos('"op":"accept_selection"',RuneTableCellAcceptJson(Proposal))>0,'exact icon selection acknowledgement');
{$IFDEF FPC}
  finally SetMultiByteConversionCodePage(OldCP) end;
{$ENDIF}
end;
procedure A2PresentationTests;
var Local:TRuneTableCellState;Row,Col,K:TRuneTableKey;D,Blank:TRuneTableCellDecoration;
  P0,P1:TRuneTableCellPresentation;Art:TRuneTableCellAsset;B,Selected:TRuneTableCellColorRole;
  J,Wire,Name,OldText:string;Proposal:TRuneTableCellProposal;
  procedure RejectPresentation(const Text:string);
  var Parser:TRuneBindingJson;
  begin
   Parser:=nil;
   try
    try Parser:=TRuneBindingJson.Create(Text);ReadRuneTableCellPresentation(Parser.Root);raise Exception.Create('malformed A2 presentation accepted')
    except on ERuneProtocolError do Inc(Checks) end
   finally Parser.Free end
  end;
  procedure RejectBlank(const Text:string);
  begin try TRuneTableCellDecoration.Blank(Row,Col,Text);raise Exception.Create('nameless blank accepted')
   except on ERuneProtocolError do Inc(Checks) end
  end;
begin
 Local:=ReadRuneTableCellState(StateJson);Row:=Local.Active.Cell.RowKey;Col:=Local.Active.Cell.ColumnKey;K:=TRuneTableKey.Text('mark');
 OldText:=Local.Data.Rows[0].Cells[0];
 RejectBlank('');RejectBlank('   ');RejectBlank(string(WideChar($200B)));RejectBlank(string(WideChar($E000)));RejectBlank('-');
 SetLength(Name,3);Name[1]:=WideChar($4E2D);Name[2]:=WideChar($D801);Name[3]:=WideChar($DC00);
 Blank:=TRuneTableCellDecoration.Blank(Row,Col,Name).WithCenteredHint('Passive'+#13#10+'hint',20,16);
 B:=TRuneTableCellColorRole.Make(True,$112233,True,$445566);Selected:=TRuneTableCellColorRole.Make(True,$AABBCC,False,0);
 Blank:=Blank.WithColors(B,Selected,rtccsActiveRow);
 P0:=TRuneTableCellPresentation.Make([],[],[Blank]);P0.ValidateFor(Local.Data,False);
 Wire:=P0.ToJson;Check(Pos('"mode":"blank"',Wire)>0,'explicit blank mode');Check(Pos('"icon":',Wire)=0,'blank has no invented art');
 Check(Pos('"region":"leading_center"',Wire)>0,'independent passive centered hint');
 Check(Pos('"background":"#112233"',Wire)>0,'normal source color canonical');
 Check(Pos('"selected":{"background":"#aabbcc"}',Wire)>0,'selected final source color canonical');
 Check(Pos('"selected_scope":"active_row"',Wire)>0,'explicit active row paint scope');
 J:=UnicodeString(StateJson);P1:=ReadRuneTableCellState(Copy(J,1,Length(J)-1)+',"presentation":'+Wire+'}').Presentation;
 Check(P1.ToJson=Wire,'exact A2 blank/hint/style typed roundtrip');
 Check((P1.Cells[0].AccessibleName=Name) and (Local.Data.Rows[0].Cells[0]=OldText),'explicit accessible name independent of source');
 Check((P1.Cells[0].BaseColors.Foreground=$445566) and not P1.Cells[0].SelectedColors.HasForeground and (P1.Cells[0].SelectedColorScope=rtccsActiveRow),'independent omitted selected ink and explicit row scope');
 RejectPresentation(ReplaceOnce(Wire,'"width_dip":20','"width_dip":null'));
 RejectPresentation(ReplaceOnce(Wire,'"height_dip":16','"height_dip":3'));
 RejectPresentation(ReplaceOnce(Wire,'"leading_center"','"cell"'));
 RejectPresentation(ReplaceOnce(Wire,'"#112233"','"#ff112233"'));
 RejectPresentation(ReplaceOnce(Wire,'"#112233"','null'));
 RejectPresentation(ReplaceOnce(Wire,'"background":"#112233"','"unknown":"#112233"'));
 RejectPresentation(ReplaceOnce(Wire,'"selected":{"background":"#aabbcc"}','"selected":{}'));
 RejectPresentation(ReplaceOnce(Wire,'"active_row"','null'));
 RejectPresentation(ReplaceOnce(Wire,'"active_row"','"unknown"'));
 P1:=ReadRuneTableCellState(Copy(J,1,Length(J)-1)+',"presentation":'+ReplaceOnce(Wire,'"active_row"','"active_cell"')+'}').Presentation;
 Check((P1.Cells[0].SelectedColorScope=rtccsActiveCell) and (Pos('"selected_scope"',P1.ToJson)=0),'default cell scope canonical omission');
 try Blank.WithLeadingBand(24,False);raise Exception.Create('unmeasured artless band accepted') except on ERuneProtocolError do Inc(Checks) end;
 try TRuneTableCellColorRole.Make(False,1,False,0);raise Exception.Create('hidden color accepted') except on ERuneProtocolError do Inc(Checks) end;
 try TRuneTableCellColorRole.Make(True,$FF123456,False,0);raise Exception.Create('alpha color accepted') except on ERuneProtocolError do Inc(Checks) end;
 D:=TRuneTableCellDecoration.IconText(Row,Col,K).WithLeadingBand(24);
 Art:=TRuneTableCellAsset.Make(K,TRuneRibbonIcon.Svg('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><rect width="16" height="16"/></svg>'));
 try TRuneTableCellPresentation.Make([TRuneTableCellAsset.Make(K,TRuneRibbonIcon.Font('Neutral Font','X'))],[],[D]);raise Exception.Create('font band accepted without actual glyph proof') except on ERuneProtocolError do Inc(Checks) end;
 P0:=TRuneTableCellPresentation.Make([Art],[],[D]);P0.ValidateFor(Local.Data,True);
 Wire:=P0.ToJson;
 Check(Pos('"action_region":{"kind":"leading_band","width_dip":24,"requires_art":true}',Wire)>0,'exclusive region canonical wire');
 Check(Pos('"icon_action":false',Wire)>0,'region not old icon action');
 P1:=ReadRuneTableCellState(Copy(J,1,Length(J)-1)+',"presentation":'+Wire+'}').Presentation;
 Check((P1.ToJson=Wire) and P1.Cells[0].BandAction and not P1.Cells[0].IconAction,'exact action7 region model roundtrip');
 RejectPresentation(ReplaceOnce(Wire,'"requires_art":true','"requires_art":false'));
 RejectPresentation(ReplaceOnce(Wire,'"requires_art":true','"requires_art":null'));
 RejectPresentation(ReplaceOnce(Wire,'"icon_action":false','"icon_action":true'));
 RejectPresentation(ReplaceOnce(Wire,'"leading_band"','"icon"'));
 try D.WithIconAction;raise Exception.Create('dual region/icon action accepted') except on ERuneProtocolError do Inc(Checks) end;
 try P0.ValidateFor(Local.Data,False);raise Exception.Create('region without press capability accepted') except on ERuneProtocolError do Inc(Checks) end;
 D:=TRuneTableCellDecoration.IconText(Row,Col,K).WithLeadingBand(20);
 P0:=TRuneTableCellPresentation.Make([Art],[],[D]);
 try P0.ValidateFor(Local.Data,True);raise Exception.Create('art extent exceeds source band') except on ERuneProtocolError do Inc(Checks) end;
 D:=TRuneTableCellDecoration.IconText(Row,Col,K,24).WithLeadingBand(24);
 P0:=TRuneTableCellPresentation.Make([Art],[],[D]);
 try P0.ValidateFor(Local.Data,True);raise Exception.Create('oversized artwork accepted by band') except on ERuneProtocolError do Inc(Checks) end;
 Proposal:=ReadRuneTableCellProposal(ReplaceOnce(UnicodeString(Receipt),'"op":"press"','"op":"press_region"'));
 Check(Proposal.Action=rtcPressRegion,'distinct source region action7');
 R.Action:=7;VerifyRuneTableCellClaim(R,Proposal);Inc(Checks);
 R.Action:=6;try VerifyRuneTableCellClaim(R,Proposal);raise Exception.Create('old icon claim accepted for region') except on ERuneProtocolError do Inc(Checks) end;
 Check(Pos('"op":"accept_selection"',RuneTableCellAcceptJson(Proposal))>0,'exact region selection acknowledgement');
end;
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
  Reject(ReplaceOnce(UnicodeString(Receipt),'"revision":1','"revision":1.0'));
  Reject(ReplaceOnce(UnicodeString(Receipt),'"serial":18446744073709551615','"serial":18446744073709551616'));
  Reject(ReplaceOnce(UnicodeString(Receipt),'"focus_epoch":6','"focus_epoch":0'));
  Reject(ReplaceOnce(UnicodeString(Receipt),'"op":"press"','"op":"sort"'));
  Reject(ReplaceOnce(UnicodeString(Receipt),'"row":"i:9007199254740993"','"row":" "'));
  S:=ReadRuneTableCellState(StateJson);Check(S.Active.Present and S.Presented and S.Interactive,'read active state');
  Data:=S.Data;Active:=S.Active;J:=RuneTableCellReplaceJson(S.Stamp.Version,S.Stamp.SourceEpoch,Data,Active);
  Check(Pos('"active":{"row":"i:9007199254740993","column":"s:YWJj"}',J)>0,'exact active cell on replace');
  Check(Pos('"selection":',J)=0,'not row-only wire');
  C:=TRuneTableCellController.Create(nil);try Check(not C.Active,'no native load from controller create') finally C.Free end;
  PresentationTests;
  A2PresentationTests;
  Writeln('PASS ',Checks,' structural typed owner-cell checks; no production DLL or GUI');
end.
