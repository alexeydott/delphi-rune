// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneIntegratedColumnWidthTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
 RuneErrors,RuneTableModel,RuneTableHeaderModel,RuneIntegratedHeaderModel;
const
 ScopeWire='{"instance":{"root":"Grid","path":[]},"lease":5,"owner_incarnation":7,"attachment":2,"document_generation":1}';
 PairWire='{"header":{"source":1,"columns":1,"filters":1,"order":1,"choices":4},"body":{"version":{"generation":1,"revision":2},"data_epoch":2,"source_epoch":7}}';
 WidthWire='{"kind":"set_column_width","column":"i:1","width_dip":160.125}';
 Prefix='{"serial":9,"scope":'+ScopeWire+',"expected":'+PairWire+',"action":';
var Count:Integer;
procedure Check(V:Boolean;const S:string);
begin if not V then raise Exception.Create(S);Inc(Count);WriteLn('PASS '+S) end;
function WidthOK(const A:TRuneHeaderAction;const H:TRuneHeaderSnapshot):Boolean;
begin try ValidateRuneIntegratedAction(A,H);Result:=True except on ERuneError do Result:=False end end;
function ActionEncodeOK(const A:TRuneHeaderAction):Boolean;
begin try Result:=RuneIntegratedActionJson(A)<>'' except on ERuneError do Result:=False end end;
function RequestEncodeOK(const S:TRuneIntegratedScope;const P:TRuneIntegratedPairStamp;const A:TRuneHeaderAction):Boolean;
begin try Result:=RuneIntegratedProgrammaticWidthJson(S,P,A)<>'' except on ERuneError do Result:=False end end;
function ReceiptOK(const Json:string):Boolean;
var R:TRuneIntegratedReceipt;
begin try R:=ReadRuneIntegratedReceipt(Json,True);Result:=R.Valid except on ERuneError do Result:=False end end;
function RequestOK(const Json:string):Boolean;
var S:TRuneIntegratedScope;P:TRuneIntegratedPairStamp;A:TRuneHeaderAction;
begin try Result:=ReadRuneIntegratedProgrammaticWidthRequest(Json,S,P,A) except on ERuneError do Result:=False end end;
function HeaderOK(const Json:string):Boolean;
var H:TRuneIntegratedFilterHeaderProjection;
begin try H:=ReadRuneIntegratedB1Header(Json);Result:=H.Base.Stamp.Valid except on ERuneError do Result:=False end end;
function CommitOK(const A:TRuneHeaderAction;const H,N:TRuneHeaderSnapshot;const P,Q:TRuneIntegratedFilterProfile;
 const B,C:TRuneIntegratedBodyValue):Boolean;
begin try ValidateRuneIntegratedWidthCommitContent(A,H,N,P,Q,B,C);Result:=True except on ERuneError do Result:=False end end;
function ColumnOK(const C:TRuneHeaderColumn):Boolean;
begin try C.Validate;Result:=True except on ERuneError do Result:=False end end;
function NormalizeOK(const C:TRuneHeaderColumn;W:Single):Boolean;
begin try RuneIntegratedNormalizeColumnWidth(C,W);Result:=True except on ERuneError do Result:=False end end;
function PixelsOK(const C:TRuneHeaderColumn;W:Single):Boolean;
begin try RuneIntegratedColumnWidthPixels(C,W);Result:=True except on ERuneError do Result:=False end end;
function TransitionOK(const H,N:TRuneHeaderSnapshot;const P:TRuneIntegratedFilterProfile):Boolean;
begin try ValidateRuneIntegratedB1HeaderTransition(H,N,P,P);Result:=True except on ERuneError do Result:=False end end;
function ProgrammaticOK(const A:TRuneHeaderAction;const S:TRuneIntegratedReadState):Boolean;
begin try ValidateRuneIntegratedProgrammaticWidthFor(A,S);Result:=True except on ERuneError do Result:=False end end;
procedure Run;
var H,N,X:TRuneHeaderSnapshot;B,C,Y:TRuneIntegratedBodyValue;P,Q:TRuneIntegratedFilterProfile;
 R,S:TRuneIntegratedReceipt;A,T:TRuneHeaderAction;Scope:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;
 J,K:string;ReadH:TRuneIntegratedFilterHeaderProjection;I:Integer;
 PC:TRuneHeaderColumn;PixelState:TRuneIntegratedReadState;W:Single;
begin
 R:=ReadRuneIntegratedReceipt(Prefix+WidthWire+'}');
 H:=Default(TRuneHeaderSnapshot);H.Stamp:=R.Expected.Header;H.SourceTotal:=2;H.AllowZeroVisible:=True;
 SetLength(H.Columns,2);SetLength(H.VisibleOrder,2);
 B:=Default(TRuneIntegratedBodyValue);B.Data.Selection:=TRuneTableSelection.Clear;B.Data.Sort:=TRuneTableSort.None;
 SetLength(B.Data.Columns,2);SetLength(B.Data.Rows,2);
 for I:=0 to 1 do begin
  H.Columns[I].Key:=TRuneTableKey.Signed(I+1);H.Columns[I].Caption:='Field '+IntToStr(I+1);
  H.Columns[I].Visible:=True;H.Columns[I].Eligible:=True;H.Columns[I].MinWidth:=28;
  H.Columns[I].MaxWidth:=4096;H.Columns[I].EffectiveWidth:=120;
  H.Columns[I].EntryMode:=rheExplicit;H.VisibleOrder[I]:=H.Columns[I].Key;
  B.Data.Columns[I]:=TRuneTableColumn.Make(H.Columns[I].Key,H.Columns[I].Caption,120)
 end;
 B.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(10),['first','second']);
 B.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(20),['other','another']);
 P:=Default(TRuneIntegratedFilterProfile);Q:=P;
 Check(Pos('"resize"',RuneIntegratedHeaderJson(H))=0,'passive legacy width omitted permission');
 Include(H.Columns[0].Capabilities,rhcResize);H.Columns[0].MinWidth:=80;H.Columns[0].MaxWidth:=300;
 H.Columns[0].HasAssignedWidth:=True;H.Columns[0].AssignedWidth:=120;
 J:=RuneIntegratedHeaderJson(H);
 Check(Pos('"resize":{"min_width_dip":80,"max_width_dip":300}',J)>0,'explicit owner resize policy min max');
 P.Enabled:=True;Q:=P;J:=RuneIntegratedB1HeaderJson(H,P);ReadH:=ReadRuneIntegratedB1Header(J);
 Check((rhcResize in ReadH.Base.Columns[0].Capabilities)and not(rhcResize in ReadH.Base.Columns[1].Capabilities)and
   (ReadH.Base.Columns[0].MinWidth=80)and(ReadH.Base.Columns[0].MaxWidth=300),'B1 exact owner resize permission roundtrip');
 Check(RuneIntegratedB1HeaderReadbackMatches(J,H,P),'canonical B1 width header readback');
 K:=StringReplace(J,'"resize":{"min_width_dip":80,"max_width_dip":300}','"resize":null',[]);
 Check(not HeaderOK(K),'null resize policy denied');
 K:=StringReplace(J,'"min_width_dip":80','"min_width_dip":301',[]);
 Check(not HeaderOK(K),'crossed resize bounds denied');
 K:=StringReplace(J,'"min_width_dip":80','"min_width_dip":121',[]);
 Check(not HeaderOK(K),'actual width outside owner policy denied');
 A:=R.Action;Check((A.Kind=rhaSetWidth)and WidthOK(A,H),'existing typed owner width action admitted');
 T:=A;T.Width:=120;Check(not WidthOK(T,H),'same effective width no offer');
 T:=A;T.Width:=79;Check(not WidthOK(T,H),'below actual owner minimum denied');
 T:=A;T.Width:=301;Check(not WidthOK(T,H),'above actual owner maximum denied');
 T:=A;T.Column:=H.Columns[1].Key;Check(not WidthOK(T,H),'passive column external width denied');
 T:=A;T.Column:=TRuneTableKey.Signed(99);Check(not WidthOK(T,H),'foreign stable key denied');
 T:=A;T.Criterion.OperatorKind:=rhoContains;
 Check(not WidthOK(T,H),'nondefault width criterion denied before owner');
 Check(not ActionEncodeOK(T)and not RequestEncodeOK(R.Scope,R.Expected,T),'nondefault width criterion denied before canonical reserve');
 S:=R;S.Action:=T;Check(not S.Valid,'nondefault width criterion invalid typed receipt');
 T:=A;T.Criterion.Facet.Present:=True;
 Check(not ActionEncodeOK(T)and not RequestEncodeOK(R.Scope,R.Expected,T),'dirty flat criterion cannot canonicalize to width');
 S:=R;S.Action:=T;Check(not S.Valid,'dirty flat criterion invalid typed width receipt');
 T:=A;T.Criterion.PagedFacet.Present:=True;
 Check(not ActionEncodeOK(T)and not RequestEncodeOK(R.Scope,R.Expected,T),'dirty paged criterion cannot canonicalize to width');
 S:=R;S.Action:=T;Check(not S.Valid,'dirty paged criterion invalid typed width receipt');
 Check(R.Origin=rihroNative,'native origin omitted default');
 S:=ReadRuneIntegratedReceipt(Prefix+WidthWire+',"origin":"programmatic_width"}');
 Check((S.Origin=rihroProgrammaticWidth)and S.Matches(ReadRuneIntegratedReceipt(S.ToJson))and not S.Matches(R),'explicit origin exact receipt identity');
 Check(not ReceiptOK(Prefix+WidthWire+',"origin":null}'),'null origin denied');
 Check(not ReceiptOK(Prefix+WidthWire+',"origin":"native"}'),'native explicit origin denied');
 Check(not ReceiptOK(Prefix+'{"kind":"set_sort","sort":[]}'+',"origin":"programmatic_width"}'),'wrong action origin denied');
 Check(not ReceiptOK(Prefix+WidthWire+',"origin":"programmatic_width","facet_witness":{}}'),'mixed authority denied');
 Check(not ReceiptOK(Prefix+'{"kind":"set_column_width","column":"i:1","width_dip":27.999999999}}'),'raw below canonical DIP lower bound denied');
 J:=RuneIntegratedProgrammaticWidthJson(S.Scope,S.Expected,S.Action);
 Check(ReadRuneIntegratedProgrammaticWidthRequest(J,Scope,Pair,T)and Scope.Matches(S.Scope)and Pair.Matches(S.Expected)and
  (RuneIntegratedActionJson(T)=RuneIntegratedActionJson(A)),'explicit width reserve exact typed roundtrip');
 Check(not RequestOK('{"op":"get","instance":{"root":"Grid","path":[]},"action":'+WidthWire+'}'),'read query cannot reserve width');
 K:=RuneIntegratedRefreshJson(R.Scope,R.Expected,H,B);Check(Pos('"op":"refresh_at"',K)>0,'external passive authoritative refresh encoded');
 K:=RuneIntegratedB1RefreshJson(R.Scope,R.Expected,H,P,B);Check(Pos('"inline_filter_profile":"b1"',K)>0,'external B1 refresh retains explicit profile');
 N:=H.Clone;Inc(N.Stamp.Columns);N.Columns[0].EffectiveWidth:=A.Width;N.Columns[0].AssignedWidth:=A.Width;
 C:=B.Clone;C.Data.Columns[0].Width:=A.Width;
 Check(CommitOK(A,H,N,P,Q,B,C),'exact owner width and columns epoch paired body successor content');
 X:=N.Clone;X.Columns[1].Caption:='different';Y:=C.Clone;Y.Data.Columns[1].Caption:='different';
 Check(not CommitOK(A,H,X,P,Q,B,Y),'unrelated header/body caption rejected');
 Y:=C.Clone;Y.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(10),['changed','second']);
 Check(not CommitOK(A,H,N,P,Q,B,Y),'unrelated row mutation rejected');
 X:=N.Clone;X.Stamp.Filters:=H.Stamp.Filters+1;Check(not CommitOK(A,H,X,P,Q,B,C),'unrelated filter epoch rejected');
 X:=N.Clone;X.Stamp.Columns:=H.Stamp.Columns;Check(not CommitOK(A,H,X,P,Q,B,C),'missing actual columns successor rejected');
 Check(not CommitOK(A,H,N,P,Q,B,B),'body/header width mismatch rejected');
 X:=N.Clone;X.Columns[0].AssignedWidth:=A.Width+1;Check(not CommitOK(A,H,X,P,Q,B,C),'assigned width drift rejected');
 Q.Enabled:=False;Check(not CommitOK(A,H,N,P,Q,B,C),'explicit filter profile drift rejected');Q:=P;
 // Physical owner lattice, exact canonical endpoint search and no post-effect rounding.
 PC:=H.Columns[0];Check(RuneIntegratedNormalizeColumnWidth(PC,160.125)=160.125,'continuous owner width request unchanged');
 Check(not PixelsOK(PC,120),'no physical reverse conversion without opted policy');
 H.Columns[0].PixelPPI:=144;PC:=H.Columns[0];Check(ColumnOK(PC),'physical PPI144 current exact width');
 W:=RuneIntegratedNormalizeColumnWidth(PC,161);
 Check(RuneIntegratedColumnWidthPixels(PC,W)=242,'144 DPI half-up tie maps to pixel242');
 Check(RuneIntegratedNormalizeColumnWidth(PC,W)=W,'canonical lattice normalization is idempotent');
 Check(RuneIntegratedNormalizeColumnWidth(PC,160.125)=160,'raw fractional DIP normalizes before receipt');
 Check(not PixelsOK(PC,160.125),'reverse rejects off-lattice physical width');
 Check(not WidthOK(A,H),'raw noncanonical action denied before provider');
 T:=A;T.Width:=W;Check(WidthOK(T,H),'canonical physical action admitted');
 J:=RuneIntegratedB1HeaderJson(H,P);ReadH:=ReadRuneIntegratedB1Header(J);
 Check((ReadH.Base.Columns[0].PixelPPI=144)and(ReadH.Base.Columns[1].PixelPPI=0)and
   RuneIntegratedB1HeaderReadbackMatches(J,H,P),'optional PPI projection canonical exact roundtrip');
 Check(not HeaderOK(StringReplace(J,'"pixel_ppi":144','"pixel_ppi":null',[])),'null physical PPI denied');
 Check(not HeaderOK(StringReplace(J,'"pixel_ppi":144','"pixel_ppi":144.0',[])),'noninteger physical PPI lexeme denied');
 Check(not HeaderOK(StringReplace(J,'"pixel_ppi":144','"pixel_ppi":"144"',[])),'text physical PPI denied');
 Check(not HeaderOK(StringReplace(J,'"pixel_ppi":144','"pixel_ppi":47',[])),'lower PPI bound denied');
 Check(not HeaderOK(StringReplace(J,'"pixel_ppi":144','"pixel_ppi":769',[])),'upper PPI bound denied');
 PC.EffectiveWidth:=120.125;Check(not ColumnOK(PC),'current effective width must be canonical');
 PC:=H.Columns[0];Exclude(PC.Capabilities,rhcResize);Check(not ColumnOK(PC),'pixel policy cannot grant resize authority');
 PC:=H.Columns[0];PC.MinWidth:=80.1;PC.MaxWidth:=80.2;Check(not NormalizeOK(PC,80.15),'empty canonical pixel interval rejected');
 PC:=H.Columns[0];PC.MinWidth:=Single(101.0*96.0/144.0);PC.MaxWidth:=Single(151.0*96.0/144.0);
 PC.EffectiveWidth:=PC.MinWidth;PC.HasAssignedWidth:=False;PC.AssignedWidth:=0;
 Check(ColumnOK(PC)and(RuneIntegratedColumnWidthPixels(PC,PC.MinWidth)=101),'rounded canonical minimum includes physical pixel101');
 Check(RuneIntegratedColumnWidthPixels(PC,RuneIntegratedNormalizeColumnWidth(PC,28))=101,'clamp to exact canonical minimum');
 Check(RuneIntegratedColumnWidthPixels(PC,RuneIntegratedNormalizeColumnWidth(PC,4096))=151,'clamp to exact canonical maximum');
 X:=H.Clone;X.Columns[0]:=PC;ReadH:=ReadRuneIntegratedB1Header(RuneIntegratedB1HeaderJson(X,P));
 Check((ReadH.Base.Columns[0].MinWidth=PC.MinWidth)and(ReadH.Base.Columns[0].MaxWidth=PC.MaxWidth)and
   (ReadH.Base.Columns[0].EffectiveWidth=PC.EffectiveWidth),'fractional canonical physical endpoints survive exact wire readback');
 X:=H.Clone;X.Columns[0].PixelPPI:=96;Check(not H.SameState(X)and not TransitionOK(H,X,P),'PPI drift is structural and unversioned denied');
 Inc(X.Stamp.Columns);Check(TransitionOK(H,X,P),'owner PPI structural columns successor accepted');
 PixelState:=Default(TRuneIntegratedReadState);PixelState.HasPair:=True;PixelState.ProjectedHeader:=J;
 Check(ProgrammaticOK(T,PixelState)and not ProgrammaticOK(A,PixelState),'Host exact projected width pre-reservation guard');
 N:=H.Clone;Inc(N.Stamp.Columns);N.Columns[0].EffectiveWidth:=T.Width;N.Columns[0].AssignedWidth:=T.Width;
 C:=B.Clone;C.Data.Columns[0].Width:=T.Width;
 Check(CommitOK(T,H,N,P,Q,B,C),'exact physical width paired committed content');
 X:=N.Clone;X.Columns[0].PixelPPI:=288;
 Check(ColumnOK(X.Columns[0])and not CommitOK(T,H,X,P,Q,B,C),'PPI change cannot piggyback width receipt');
 H.Columns[0].PixelPPI:=0;
 // Hidden external width: exact owner catalogue changes, visible body stays complete and unchanged.
 H.Columns[0].Visible:=False;SetLength(H.VisibleOrder,1);H.VisibleOrder[0]:=H.Columns[1].Key;
 B.Data.Columns[0]:=B.Data.Columns[1];SetLength(B.Data.Columns,1);
 B.Data.Rows[0]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(10),['second']);
 B.Data.Rows[1]:=TRuneTableRow.Make(TRuneTableKey.Unsigned(20),['another']);
 N:=H.Clone;Inc(N.Stamp.Columns);N.Columns[0].EffectiveWidth:=A.Width;N.Columns[0].AssignedWidth:=A.Width;
 Check(WidthOK(A,H)and CommitOK(A,H,N,P,Q,B,B),'hidden owner-origin width leaves visible body unchanged')
end;
begin
 try Run;WriteLn('PASS neutral integrated column width checks=',Count)
 except on E:Exception do begin WriteLn(ErrOutput,E.ClassName,': ',E.Message);Halt(1) end end
end.
