// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOwnerWindowModel;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses {$IFDEF FPC}SysUtils,Math,{$ELSE}System.SysUtils,System.Math,{$ENDIF}
  RuneBridge,RuneErrors,RuneBindingJson,RuneWireUtf8,RuneTableModel,RuneTableCellModel,RuneTableCellPresentation;
type
  /// <summary>Window coordinate mode: pixel geometry or local intrinsic ordinal position.</summary>
  TRuneWindowMode=(rwmPixel,rwmIntrinsicOrdinal);
  /// <summary>Explicit uniform pixel, complete measured pixel or local intrinsic ordinal extent profile.</summary>
  TRuneWindowProfile=(rwpUniform,rwpMeasured,rwpIntrinsicOrdinal);
  /// <summary>Owner source, order, content and extent epochs for the exact window state.</summary>
  TRuneWindowStamp=record
    SourceEpoch,OrderEpoch,ContentRevision,ExtentEpoch:UInt64;
    /// <summary>Compare every owner window epoch for exact equality.</summary>
    function Matches(const B:TRuneWindowStamp):Boolean;
  end;
  /// <summary>Exact table version and data epoch of the currently published page.</summary>
  TRuneWindowVersion=record
    Version:TRuneTableVersion;DataEpoch:UInt64;
    /// <summary>Compare the full table version and data epoch.</summary>
    function Matches(const B:TRuneWindowVersion):Boolean;
  end;
  /// <summary>Zero-based absolute source range and bounded loaded record count.</summary>
  TRuneWindowRange=record
    Start:UInt64;Count:Cardinal;
    /// <summary>Compare the zero-based range start and loaded count.</summary>
    function Matches(const B:TRuneWindowRange):Boolean;
  end;
  /// <summary>Exact source cell/absolute occurrence, including a valid anchor outside the loaded page.</summary>
  TRuneWindowAnchor=record
    Present:Boolean;Cell:TRuneTableCellAddress;Index,OrderEpoch:UInt64;
  end;
  /// <summary>Exact one-use native Drawn read offer; not an application-authored action token.</summary>
  TRuneWindowReceipt=record
    Serial:UInt64;Mode:TRuneWindowMode;Order:TRuneWindowStamp;Page:TRuneWindowVersion;Range:TRuneWindowRange;
    SessionId,Attachment,Activation,ViewportEpoch,InputEpoch,FocusEpoch,Frame:UInt64;
    /// <summary>Check bounded nonzero receipt identity, version and required native scope fields; not a native claim.</summary>
    function Valid:Boolean;
    /// <summary>Require two valid receipts with every source, page, range and native scope field equal.</summary>
    function Matches(const B:TRuneWindowReceipt):Boolean;
  end;
  /// <summary>Run of consecutive source rows with a common measured height in owner extent units.</summary>
  TRuneWindowHeightRun=record Count,HeightUnits:Cardinal end;
  /// <summary>Supported intrinsic row font profile, including an explicit named Rune fallback.</summary>
  TRuneWindowFont=(rwfRuneSans,rwfRuneMono,rwfNamedRuneFallback);
  /// <summary>Explicit intrinsic row text style used when measuring the owner-supplied layout.</summary>
  TRuneWindowStyle=record Size:Single;Bold,Italic,Wrap:Boolean;Family:TRuneWindowFont;Name:string end;
  /// <summary>Source-owned order, total count, capacity, column identity and explicit extent/layout attestation.</summary>
  TRuneWindowOrder=record
    Stamp:TRuneWindowStamp;Total:UInt64;Capacity:Cardinal;Profile:TRuneWindowProfile;
    Height:Cardinal;LayoutEpoch:UInt64;Numerator,Denominator:Cardinal;
    Runs:array of TRuneWindowHeightRun;Styles:array of TRuneWindowStyle;
    Columns:TRuneTableColumns;Sort:TRuneTableSort;
  end;
  /// <summary>Canonical detached bounded page and distinct source anchor. No source action is implied by readback.</summary>
  TRuneWindowState=record
    Order:TRuneWindowStamp;Page:TRuneWindowVersion;Range:TRuneWindowRange;Anchor:TRuneWindowAnchor;
    Total:UInt64;Capacity:Cardinal;Profile:TRuneWindowProfile;LayoutEpoch:UInt64;
    Cells:TRuneTableCellState;
  end;
/// <summary>Decode and validate the exact bounded native window receipt.</summary>
function ReadRuneWindowReceipt(const Json:string):TRuneWindowReceipt;
/// <summary>Decode the canonical detached page, source order, range, anchor and extent state.</summary>
function ReadRuneWindowState(const Json:string):TRuneWindowState;
/// <summary>Build the named owner-window read request without a source action.</summary>
function RuneWindowGetJson(const Name:string):string;
/// <summary>Encode the exact initial page version, source order, loaded range and anchor for window installation.</summary>
function RuneWindowInstallJson(const Name:string;const Expected:TRuneWindowVersion;const Order:TRuneWindowOrder;const Range:TRuneWindowRange;const Anchor:TRuneWindowAnchor):string;
/// <summary>Encode all fields of a validated exact native owner-window receipt.</summary>
function RuneWindowReceiptJson(const R:TRuneWindowReceipt):string;
/// <summary>Build a claim request for the specified named native window receipt; serialization does not claim it.</summary>
function RuneWindowClaimJson(const Name:string;const R:TRuneWindowReceipt):string;
/// <summary>Build a decline request for the exact named native window receipt.</summary>
function RuneWindowDeclineJson(const Name:string;const R:TRuneWindowReceipt):string;
/// <summary>Build the finish-without-publication request for the exact native receipt.</summary>
function RuneWindowFinishJson(const Name:string;const R:TRuneWindowReceipt):string;
// Only after the host's exact local receipt match. Local alien preflight
// returns BAD_ARGUMENT, not raw STALE (known absent exact actor debt).
/// <summary>Recognize OK or STALE as settled only after the host has matched the exact owed receipt; alien preflight is not STALE.</summary>
function RuneWindowExactFinishSettled(Code:Integer):Boolean;
/// <summary>Build an exact-version request to retire the current owner window before source mutation.</summary>
function RuneWindowRetireJson(const Name:string;const Expected:TRuneWindowVersion):string;
/// <summary>Encode the receipt-bound detached plain-text page; reject incompatible row counts or unsupported presentation.</summary>
function RuneWindowPublishJson(const Name:string;const R:TRuneWindowReceipt;const Data:TRuneTableSnapshot;const Presentation:TRuneTableCellPresentation):string;
// Matched owner-data transport only. No alternate or legacy fallback.
/// <summary>Send the bounded mutation JSON through the matched owner-window raw bridge and return the actual status code.</summary>
function RuneWindowMutation(Host:PRuneHost;const Json:string):Integer;
/// <summary>Read and validate the exact named owner window through bounded two-step matched bridge readback.</summary>
function RuneWindowRead(Host:PRuneHost;const Name:string):TRuneWindowState;
implementation
const MaxWire=16*1024*1024;
procedure Bad(const S:string);begin raise ERuneProtocolError.Create('Owner window: '+S)end;
function U(V:UInt64):string;begin Result:=string(UIntToStr(V))end;
function B(V:Boolean):string;begin if V then Result:='true' else Result:='false'end;
function Q(const S:string):string;begin Result:=RuneBindingQuote(S)end;
procedure Shape(N:TRuneJsonValue;K:TRuneJsonKind;Count:Integer=-1);
begin if(N=nil)or(N.Kind<>K)or((Count>=0)and(N.Count<>Count))then Bad('shape')end;
function Need(N:TRuneJsonValue;const K:string):TRuneJsonValue;
begin Shape(N,jkObject);Result:=N.Field(K);if Result=nil then Bad('missing '+K)end;
function Num(N:TRuneJsonValue;const K:string):UInt64;begin Result:=RuneBindingUInt(Need(N,K))end;
function SNum(N:TRuneJsonValue;const K:string;Maximum:UInt64):Cardinal;
var V:UInt64;begin V:=Num(N,K);if V>Maximum then Bad('numeric bound');Result:=Cardinal(V)end;
function Str(N:TRuneJsonValue;const K:string):string;
var V:TRuneJsonValue;begin V:=Need(N,K);Shape(V,jkString);Result:=V.Text end;
function Flag(N:TRuneJsonValue;const K:string):Boolean;
var V:TRuneJsonValue;begin V:=Need(N,K);Shape(V,jkBoolean);Result:=V.Text='true'end;
function FiniteFloat(V:Single):string;
var F:TFormatSettings;
begin if IsNan(V)or IsInfinite(V)then Bad('nonfinite');{$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}F.DecimalSeparator:='.';Result:=string(FloatToStrF(V,ffGeneral,9,0,F))end;
function ReadFloat(N:TRuneJsonValue;const K:string;MinValue,MaxValue:Single):Single;
var F:TFormatSettings;V:Double;X:TRuneJsonValue;
begin X:=Need(N,K);Shape(X,jkNumber);{$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}F.DecimalSeparator:='.';
 if not TryStrToFloat(X.Text,V,F)or IsNan(V)or IsInfinite(V)or(V<MinValue)or(V>MaxValue)then Bad('float bound');Result:=V end;
function CheckedName(const Name:string):string;
begin if not TRuneTableKey.FromWire(Name).Valid then Bad('name');Result:=Q(Name)end;
procedure CheckWire(const S:string);
begin if(Length(S)>MaxWire)or(Length(WireEncode(S))>MaxWire)then Bad('wire bound')end;
function TRuneWindowStamp.Matches(const B:TRuneWindowStamp):Boolean;
begin Result:=(SourceEpoch=B.SourceEpoch)and(OrderEpoch=B.OrderEpoch)and(ContentRevision=B.ContentRevision)and(ExtentEpoch=B.ExtentEpoch)end;
function TRuneWindowVersion.Matches(const B:TRuneWindowVersion):Boolean;
begin Result:=Version.Matches(B.Version)and(DataEpoch=B.DataEpoch)end;
function TRuneWindowRange.Matches(const B:TRuneWindowRange):Boolean;
begin Result:=(Start=B.Start)and(Count=B.Count)end;
function TRuneWindowReceipt.Valid:Boolean;
begin Result:=(Serial<>0)and(Order.SourceEpoch<>0)and(Order.OrderEpoch<>0)and(Order.ContentRevision<>0)and(Order.ExtentEpoch<>0)and
  Page.Version.Valid and(Page.DataEpoch<>0)and(Range.Count<>0)and(Range.Count<=4096)and(Range.Start<=High(UInt64)-Range.Count)and
  (SessionId<>0)and(Attachment<>0)and(Activation<>0)and(ViewportEpoch<>0)and(FocusEpoch<>0)and(Frame<>0)and((Mode=rwmPixel)or(InputEpoch<>0))end;
function TRuneWindowReceipt.Matches(const B:TRuneWindowReceipt):Boolean;
begin Result:=Valid and B.Valid and(Serial=B.Serial)and(Mode=B.Mode)and Order.Matches(B.Order)and Page.Matches(B.Page)and Range.Matches(B.Range)and
  (SessionId=B.SessionId)and(Attachment=B.Attachment)and(Activation=B.Activation)and(ViewportEpoch=B.ViewportEpoch)and(InputEpoch=B.InputEpoch)and(FocusEpoch=B.FocusEpoch)and(Frame=B.Frame)end;
function ReadStamp(N:TRuneJsonValue):TRuneWindowStamp;
begin Result.SourceEpoch:=Num(N,'source_epoch');Result.OrderEpoch:=Num(N,'order_epoch');Result.ContentRevision:=Num(N,'content_revision');Result.ExtentEpoch:=Num(N,'extent_epoch');
 if(Result.SourceEpoch=0)or(Result.OrderEpoch=0)or(Result.ContentRevision=0)or(Result.ExtentEpoch=0)then Bad('zero source epoch')end;
function StampJson(const S:TRuneWindowStamp):string;
begin Result:='{"source_epoch":'+U(S.SourceEpoch)+',"order_epoch":'+U(S.OrderEpoch)+',"content_revision":'+U(S.ContentRevision)+',"extent_epoch":'+U(S.ExtentEpoch)+'}'end;
function PageJson(const V:TRuneWindowVersion):string;
begin if not V.Version.Valid or(V.DataEpoch=0)then Bad('page version');Result:='{"generation":'+U(V.Version.Generation)+',"revision":'+U(V.Version.Revision)+',"data_epoch":'+U(V.DataEpoch)+'}'end;
function ReadRuneWindowReceipt(const Json:string):TRuneWindowReceipt;
var D:TRuneBindingJson;N:TRuneJsonValue;M:string;
begin CheckWire(Json);D:=TRuneBindingJson.Create(Json);try N:=D.Root;Shape(N,jkObject,18);
  Result:=Default(TRuneWindowReceipt);Result.Serial:=Num(N,'serial');M:=Str(N,'mode');if M='pixel'then Result.Mode:=rwmPixel else if M='intrinsic_ordinal'then Result.Mode:=rwmIntrinsicOrdinal else Bad('mode');
  Result.Order:=ReadStamp(N);Result.Page.Version.Generation:=Num(N,'generation');Result.Page.Version.Revision:=Num(N,'revision');Result.Page.DataEpoch:=Num(N,'data_epoch');
  Result.Range.Start:=Num(N,'start');Result.Range.Count:=SNum(N,'count',4096);Result.SessionId:=Num(N,'session');Result.Attachment:=Num(N,'attachment');Result.Activation:=Num(N,'activation');
  Result.ViewportEpoch:=Num(N,'viewport_epoch');Result.InputEpoch:=Num(N,'input_epoch');Result.FocusEpoch:=Num(N,'focus_epoch');Result.Frame:=Num(N,'frame');if not Result.Valid then Bad('receipt');
 finally D.Free end end;
function RuneWindowReceiptJson(const R:TRuneWindowReceipt):string;
var M:string;
begin if not R.Valid then Bad('receipt');if R.Mode=rwmPixel then M:='pixel' else M:='intrinsic_ordinal';
 Result:='{"serial":'+U(R.Serial)+',"mode":'+Q(M)+',"source_epoch":'+U(R.Order.SourceEpoch)+',"order_epoch":'+U(R.Order.OrderEpoch)+',"content_revision":'+U(R.Order.ContentRevision)+',"extent_epoch":'+U(R.Order.ExtentEpoch)+
 ',"generation":'+U(R.Page.Version.Generation)+',"revision":'+U(R.Page.Version.Revision)+',"data_epoch":'+U(R.Page.DataEpoch)+',"start":'+U(R.Range.Start)+',"count":'+U(R.Range.Count)+
 ',"session":'+U(R.SessionId)+',"attachment":'+U(R.Attachment)+',"activation":'+U(R.Activation)+',"viewport_epoch":'+U(R.ViewportEpoch)+',"input_epoch":'+U(R.InputEpoch)+',"focus_epoch":'+U(R.FocusEpoch)+',"frame":'+U(R.Frame)+'}'end;
function Op(const Operation,Name:string;const R:TRuneWindowReceipt):string;
begin Result:='{"op":'+Q(Operation)+',"name":'+CheckedName(Name)+',"receipt":'+RuneWindowReceiptJson(R)+'}'end;
function RuneWindowGetJson(const Name:string):string;begin Result:='{"op":"get","name":'+CheckedName(Name)+'}'end;
function RuneWindowClaimJson(const Name:string;const R:TRuneWindowReceipt):string;begin Result:=Op('claim',Name,R)end;
function RuneWindowDeclineJson(const Name:string;const R:TRuneWindowReceipt):string;begin Result:=Op('decline',Name,R)end;
function RuneWindowFinishJson(const Name:string;const R:TRuneWindowReceipt):string;begin Result:=Op('finish_without_publish',Name,R)end;
function RuneWindowExactFinishSettled(Code:Integer):Boolean;
begin Result:=(Code=RUNE_OK)or(Code=RUNE_STALE)end;
function RuneWindowRetireJson(const Name:string;const Expected:TRuneWindowVersion):string;
begin Result:='{"op":"retire_at","name":'+CheckedName(Name)+',"expected":'+PageJson(Expected)+'}'end;
function RuneWindowInstallJson(const Name:string;const Expected:TRuneWindowVersion;const Order:TRuneWindowOrder;const Range:TRuneWindowRange;const Anchor:TRuneWindowAnchor):string;
var W:TRuneJsonBuilder;I:Integer;C:TRuneTableColumn;R:TRuneWindowHeightRun;S:TRuneWindowStyle;M:string;
begin
 if(Order.Capacity=0)or(Order.Capacity>4096)or(Length(Order.Columns)>64)or(Range.Count>Order.Capacity)or(Range.Start>Order.Total)or(UInt64(Range.Count)>Order.Total-Range.Start)then Bad('range');
 W:=TRuneJsonBuilder.Create;try
 W.Append('{"op":"install_at","name":'+CheckedName(Name)+',"expected":'+PageJson(Expected)+',"order":{"stamp":'+StampJson(Order.Stamp)+',"total":'+U(Order.Total)+',"capacity":'+U(Order.Capacity)+',"profile":');
 case Order.Profile of
  rwpUniform:W.Append('{"kind":"uniform","height":'+U(Order.Height)+'}');
  rwpMeasured:begin if Length(Order.Runs)>87379 then Bad('extent bound');W.Append('{"kind":"measured","layout_epoch":'+U(Order.LayoutEpoch)+',"numerator":'+U(Order.Numerator)+',"denominator":'+U(Order.Denominator)+',"runs":[');for I:=0 to High(Order.Runs)do begin if I>0 then W.Append(',');R:=Order.Runs[I];W.Append('{"count":'+U(R.Count)+',"height_units":'+U(R.HeightUnits)+'}')end;W.Append(']}')end;
  rwpIntrinsicOrdinal:begin if Length(Order.Styles)<>Length(Order.Columns)then Bad('style count');W.Append('{"kind":"intrinsic_ordinal","layout_epoch":'+U(Order.LayoutEpoch)+',"styles":[');for I:=0 to High(Order.Styles)do begin if I>0 then W.Append(',');S:=Order.Styles[I];case S.Family of rwfRuneSans:M:='rune_sans';rwfRuneMono:M:='rune_mono';rwfNamedRuneFallback:M:='named_rune_fallback'end;
    W.Append('{"size":'+FiniteFloat(S.Size)+',"bold":'+B(S.Bold)+',"italic":'+B(S.Italic)+',"wrap":'+B(S.Wrap)+',"family":'+Q(M));if S.Family=rwfNamedRuneFallback then W.Append(',"name":'+Q(S.Name));W.Append('}')end;W.Append(']}')end;
 end;
 W.Append(',"columns":[');for I:=0 to High(Order.Columns)do begin C:=Order.Columns[I];if not C.Key.Valid or C.Editable then Bad('column');if I>0 then W.Append(',');W.Append('{"key":'+Q(C.Key.Wire)+',"label":'+Q(C.Caption)+',"width":'+FiniteFloat(C.Width)+',"editable":false}')end;
 W.Append('],"sort":');if Order.Sort.Present then W.Append('{"key":'+Q(Order.Sort.Key.Wire)+',"descending":'+B(Order.Sort.Descending)+'}')else W.Append('null');
 W.Append('},"range":{"start":'+U(Range.Start)+',"count":'+U(Range.Count)+'},"anchor":');if Anchor.Present then begin if not Anchor.Cell.Valid then Bad('anchor');W.Append('{"row":'+Q(Anchor.Cell.RowKey.Wire)+',"column":'+Q(Anchor.Cell.ColumnKey.Wire)+',"index":'+U(Anchor.Index)+',"order_epoch":'+U(Anchor.OrderEpoch)+'}')end else W.Append('null');W.Append('}');Result:=W.Value;CheckWire(Result)
 finally W.Free end
end;
function RuneWindowPublishJson(const Name:string;const R:TRuneWindowReceipt;const Data:TRuneTableSnapshot;const Presentation:TRuneTableCellPresentation):string;
var W:TRuneJsonBuilder;I,J:Integer;Row:TRuneTableRow;
begin if Cardinal(Length(Data.Rows))<>R.Range.Count then Bad('exact row count');if Presentation.Present then Bad('first external provider is plain text');
 W:=TRuneJsonBuilder.Create;try W.Append('{"op":"publish","name":'+CheckedName(Name)+',"receipt":'+RuneWindowReceiptJson(R)+',"rows":[');
 for I:=0 to High(Data.Rows)do begin Row:=Data.Rows[I];if not Row.Key.Valid or(Length(Row.Cells)<>Length(Data.Columns))or(Length(Row.Cells)>64)then Bad('row shape');if I>0 then W.Append(',');W.Append('{"key":'+Q(Row.Key.Wire)+',"cells":[');
 for J:=0 to High(Row.Cells)do begin if J>0 then W.Append(',');if Length(WireEncode(Row.Cells[J]))>4096 then Bad('cell bound');W.Append(Q(Row.Cells[J]))end;W.Append(']}')end;
 W.Append(']');if Presentation.Present then begin Presentation.ValidateFor(Data,False);W.Append(',"presentation":'+Presentation.ToJson)end;W.Append('}');Result:=W.Value;CheckWire(Result)finally W.Free end
end;
function ReadRuneWindowState(const Json:string):TRuneWindowState;
var D:TRuneBindingJson;N,W,O,V,S,A,C,E,L,Item,Fam:TRuneJsonValue;I:Integer;Col:TRuneTableColumn;
  Height,Count,Numerator,Denominator,Previous:Cardinal;SumRows,SumUnits,TotalUnits,Z:UInt64;LayoutStamp:TRuneWindowStamp;Family:string;
begin Result:=Default(TRuneWindowState);CheckWire(Json);D:=TRuneBindingJson.Create(Json);try N:=D.Root;Result.Cells:=ReadRuneTableCellWindowStateNode(N);W:=Need(N,'window');Shape(W,jkObject,4);O:=Need(W,'order');Shape(O,jkObject,6);S:=Need(O,'stamp');Shape(S,jkObject,4);Result.Order:=ReadStamp(S);
 Result.Total:=Num(O,'total');Result.Capacity:=SNum(O,'capacity',4096);if Result.Capacity=0 then Bad('capacity');
 L:=Need(O,'columns');Shape(L,jkArray,Length(Result.Cells.Data.Columns));for I:=0 to L.Count-1 do begin Item:=L.Child(I);Shape(Item,jkObject,4);Col:=Result.Cells.Data.Columns[I];
  if(Str(Item,'key')<>Col.Key.Wire)or(Str(Item,'label')<>Col.Caption)or(ReadFloat(Item,'width',28,4096)<>Col.Width)or Flag(Item,'editable')or Col.Editable then Bad('order columns')end;
 L:=Need(O,'sort');if Result.Cells.Data.Sort.Present then begin Shape(L,jkArray,2);Shape(L.Child(0),jkString);Shape(L.Child(1),jkBoolean);if(L.Child(0).Text<>Result.Cells.Data.Sort.Key.Wire)or((L.Child(1).Text='true')<>Result.Cells.Data.Sort.Descending)then Bad('order sort')end else Shape(L,jkNull);
 E:=Need(O,'extents');Shape(E,jkObject,1);
 if E.Field('Uniform')<>nil then begin Result.Profile:=rwpUniform;Z:=RuneBindingUInt(E.Field('Uniform'));if(Z<12)or(Z>512)or(Result.Total>(1048576-28)div Z)then Bad('height')end
 else if E.Field('Measured')<>nil then begin Result.Profile:=rwpMeasured;C:=Need(E,'Measured');Shape(C,jkObject,6);Result.LayoutEpoch:=Num(C,'layout_epoch');S:=Need(C,'stamp');Shape(S,jkObject,4);LayoutStamp:=ReadStamp(S);if not LayoutStamp.Matches(Result.Order)or(Num(C,'rows')<>Result.Total)then Bad('extent source');
  S:=Need(C,'quantum');Shape(S,jkObject,2);Numerator:=SNum(S,'numerator',65536);Denominator:=SNum(S,'denominator',65536);if(Numerator=0)or(Denominator=0)then Bad('quantum');
  TotalUnits:=Num(C,'total_units');L:=Need(C,'runs');Shape(L,jkArray);if L.Count>87379 then Bad('extent run bound');SumRows:=0;SumUnits:=0;Previous:=0;
  for I:=0 to L.Count-1 do begin Item:=L.Child(I);Shape(Item,jkObject,4);if(Num(Item,'start')<>SumRows)or(Num(Item,'prefix_units')<>SumUnits)then Bad('extent prefix');Count:=SNum(Item,'len',High(Cardinal));Height:=SNum(Item,'height',High(Cardinal));
   if(Count=0)or(Height=Previous)or(UInt64(Height)*Numerator<UInt64(12)*Denominator)or(UInt64(Height)*Numerator>UInt64(512)*Denominator)or(UInt64(Count)>Result.Total-SumRows)then Bad('extent run');
   Z:=UInt64(Count)*Height;if(Z>TotalUnits-SumUnits)then Bad('extent sum');Inc(SumUnits,Z);Inc(SumRows,Count);Previous:=Height end;
  if(SumRows<>Result.Total)or(SumUnits<>TotalUnits)or(TotalUnits>(UInt64(1048576-28)*Denominator)div Numerator)then Bad('extent total')
 end else if E.Field('IntrinsicOrdinal')<>nil then begin Result.Profile:=rwpIntrinsicOrdinal;C:=Need(E,'IntrinsicOrdinal');Shape(C,jkObject,2);Result.LayoutEpoch:=Num(C,'layout_epoch');L:=Need(C,'columns');Shape(L,jkArray,Length(Result.Cells.Data.Columns));
  for I:=0 to L.Count-1 do begin Item:=L.Child(I);Shape(Item,jkObject,5);ReadFloat(Item,'size',4,128);Flag(Item,'bold');Flag(Item,'italic');Flag(Item,'wrap');Fam:=Need(Item,'family');
   if Fam.Kind=jkString then begin Family:=Fam.Text;if(Family<>'RuneSans')and(Family<>'RuneMono')then Bad('font family')end else begin Shape(Fam,jkObject,1);Family:=Str(Fam,'NamedRuneFallback');if(Trim(Family)='')or(Length(WireEncode(Family))>512)then Bad('font fallback')end end
 end else Bad('extent profile');
 if(Result.Profile<>rwpUniform)and(Result.LayoutEpoch=0)then Bad('layout epoch');
 V:=Need(W,'version');Shape(V,jkObject,2);C:=Need(V,'version');Shape(C,jkObject,2);Result.Page.Version.Generation:=Num(C,'generation');Result.Page.Version.Revision:=Num(C,'revision');Result.Page.DataEpoch:=Num(V,'data_epoch');
 S:=Need(W,'range');Shape(S,jkObject,2);Result.Range.Start:=Num(S,'start');Result.Range.Count:=SNum(S,'count',4096);
 if not Result.Page.Version.Matches(Result.Cells.Stamp.Version)or(Result.Page.DataEpoch<>Result.Cells.Stamp.DataEpoch)or(Result.Order.SourceEpoch<>Result.Cells.Stamp.SourceEpoch)or(Result.Range.Count<>Cardinal(Length(Result.Cells.Data.Rows)))or(Result.Range.Count>Result.Capacity)or(Result.Range.Start>Result.Total)or(UInt64(Result.Range.Count)>Result.Total-Result.Range.Start)then Bad('canonical page');
 if Result.Profile=rwpIntrinsicOrdinal then begin Z:=Result.Total-Result.Range.Start;if Z>Result.Capacity then Z:=Result.Capacity;if((Result.Total>0)and(Result.Range.Start=Result.Total))or(UInt64(Result.Range.Count)<>Z)then Bad('ordinal range')end;
 A:=Need(W,'anchor');Result.Anchor.Present:=A.Kind<>jkNull;if Result.Anchor.Present then begin Shape(A,jkObject,3);C:=Need(A,'cell');Shape(C,jkObject,2);Result.Anchor.Cell:=TRuneTableCellAddress.Make(TRuneTableKey.FromWire(Str(C,'row')),TRuneTableKey.FromWire(Str(C,'column')));Result.Anchor.Index:=Num(A,'index');Result.Anchor.OrderEpoch:=Num(A,'order_epoch');
 if(Result.Anchor.Index>=Result.Total)or(Result.Anchor.OrderEpoch<>Result.Order.OrderEpoch)or(Result.Cells.Data.ColumnIndex(Result.Anchor.Cell.ColumnKey)<0)then Bad('anchor');if(Result.Anchor.Index>=Result.Range.Start)and(Result.Anchor.Index-Result.Range.Start<Result.Range.Count)then begin I:=Integer(Result.Anchor.Index-Result.Range.Start);if(Result.Cells.Data.Rows[I].Key.Wire<>Result.Anchor.Cell.RowKey.Wire)or not Result.Cells.Active.Present or not Result.Cells.Active.Cell.Matches(Result.Anchor.Cell)then Bad('active key')end else if Result.Cells.Active.Present then Bad('offwindow active')end else if Result.Cells.Active.Present then Bad('absent anchor');
 if Result.Cells.Capabilities.Press or Result.Cells.Capabilities.DoubleClick or Result.Cells.Capabilities.Enter or Result.Cells.Capabilities.CopyCell or Result.Cells.Presented then Bad('unsupported window business authority');
 if Result.Cells.Presentation.Present then Bad('external provider artwork unsupported');
 finally D.Free end end;
function RuneWindowMutation(Host:PRuneHost;const Json:string):Integer;
var P:UTF8String;begin CheckWire(Json);P:=WireEncode(Json);Result:=rune_bridge_owner_window_v1(Host,PByte(PAnsiChar(P)),Cardinal(Length(P)),nil,0,nil)end;
function RuneWindowRead(Host:PRuneHost;const Name:string):TRuneWindowState;
var P,Bytes:UTF8String;N,A:Cardinal;S:string;
begin P:=WireEncode(RuneWindowGetJson(Name));N:=0;CheckRune('read owner window size',rune_bridge_owner_window_v1(Host,PByte(PAnsiChar(P)),Cardinal(Length(P)),nil,0,@N));if(N=0)or(N>=MaxWire)then Bad('readback bound');SetLength(Bytes,N);A:=0;CheckRune('read exact owner window',rune_bridge_owner_window_v1(Host,PByte(PAnsiChar(P)),Cardinal(Length(P)),PByte(PAnsiChar(Bytes)),N,@A));if A<>N then Bad('readback size changed');
{$IFDEF FPC}S:=UTF8Decode(Bytes);{$ELSE}S:=UTF8ToString(Bytes);{$ENDIF}
if WireEncode(S)<>Bytes then Bad('readback UTF8');Result:=ReadRuneWindowState(S)end;
end.
