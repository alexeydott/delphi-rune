unit RuneMfcRibbonImport;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneMfcRibbonOutput;

type
  /// <summary>A completed local projection; UTF-8 output uses LF and contains no BOM.</summary>
  TMfcRibbonResult = record
    /// <summary>Rune-compatible RibbonX XML ready for TRuneRibbon.LoadXml.</summary>
    RibbonXml: UTF8String;
    /// <summary>JSON mapping of occurrences, original command IDs, native input fields and conversion losses. Check ribbonx_sha256 against the paired XML; initial combo selections are already encoded in RibbonXml.</summary>
    ReportJson: UTF8String;
    /// <summary>Human-readable notices, one line per mapping warning.</summary>
    WarningText: UTF8String;
    /// <summary>Source categories/panels, exported nodes including items, and mapping notices.</summary>
    Categories, Panels, Nodes, WarningCount: Integer;
  end;

  /// <summary>Invalid input or an output that cannot meet the bounded Rune contract.</summary>
  EMfcRibbonError = class(EMfcConversionError);

/// <summary>Convert original local resource bytes, preserving their XML encoding/BOM and SHA-256. Context tabs start hidden unless gallery preview is explicitly requested.</summary>
function ConvertMfcRibbonBytes(const Data: TBytes; ShowContexts: Boolean = False): TMfcRibbonResult;
/// <summary>Consume from the caller's current position to EOF without seeking, taking ownership, or resolving any external reference. Accepts at most 4 MiB.</summary>
function ConvertMfcRibbonStream(Input: TStream; ShowContexts: Boolean = False): TMfcRibbonResult;
/// <summary>Convert already-decoded Unicode text. The source hash identifies its canonical UTF-8 serialization; use the byte/stream overload to preserve an original file hash.</summary>
function ConvertMfcRibbonText(const Xml: UnicodeString; ShowContexts: Boolean = False): TMfcRibbonResult;

implementation

uses
{$IFDEF FPC} Generics.Collections, {$ELSE} System.Generics.Collections, {$ENDIF}
  RuneMfcXml, RuneMfcDigest;

const
  NS = 'http://schemas.microsoft.com/office/2009/07/customui';
  ControlKinds: array[0..17] of UnicodeString = ('button','comboBox','dropDown','editBox','fontComboBox','group','hyperlink','item','label','menu','menuSeparator','progress','separator','slider','spinBox','splitButton','tab','toggleButton');
  StandardNames: array[0..12] of UnicodeString =
   ('ID_EDIT_PASTE','ID_EDIT_COPY','ID_EDIT_CUT','ID_EDIT_SELECT_ALL','ID_EDIT_UNDO','ID_EDIT_REDO',
    'ID_FILE_NEW','ID_FILE_OPEN','ID_FILE_SAVE','ID_FILE_SAVE_AS','ID_FILE_PRINT','ID_FILE_PRINT_DIRECT','ID_FILE_PRINT_PREVIEW');
  StandardImages: array[0..12] of UnicodeString =
   ('Paste','Copy','Cut','SelectAll','Undo','Redo','FileNew','FileOpen','FileSave','FileSaveAs','FilePrint','FilePrintQuick','FilePrintPreview');

type
  TNodeArray = array of TMfcNode;

  TProjector = class
  private
    FSrc,FBar: TMfcNode; // borrowed
    FRoot,FTabs: TMfcOut;
    FShow, FImageIndex: Boolean;
    FCount: array[Low(ControlKinds)..High(ControlKinds)] of Integer;
    FControls,FItems,FWarnings,FCategories,FPanels,FReportBytes,FExpansionSteps: Integer;
    FById: TDictionary<UnicodeString,TMfcNode>;
    FUsed, FWarned: TDictionary<UnicodeString,Byte>;
    FNodes, FResources, FNotices, FLog: TMfcBuffer;
    procedure Row(B: TMfcBuffer; const Fields: UTF8String; Depth: Integer);
    procedure Scan(S: TMfcNode; Index, InBar: Boolean);
    procedure Warn(const Code: UTF8String; S: TMfcNode; const Detail: UnicodeString);
    function Add(P: TMfcOut; const Kind,Id: UnicodeString; S: TMfcNode;
      const L: UnicodeString; const A: TMfcAttrs; const Role: UnicodeString = '';
      Origin: TMfcNode = nil; Context: TMfcNode = nil): TMfcOut;
    function State(S: TMfcNode; Size: Boolean=False; Interactive: Boolean=True): TMfcAttrs;
    procedure EmitValue(P:TMfcOut; S:TMfcNode; const Id,L,Typ:UnicodeString; Origin:TMfcNode);
    procedure Command(S: TMfcNode; var A: TMfcAttrs; Route: Boolean; Radio: Boolean=False);
    procedure Emit(P: TMfcOut; S: TMfcNode; const Id: UnicodeString; Origin: TMfcNode=nil);
    procedure EmitInput(P: TMfcOut; S: TMfcNode; const Id,Typ: UnicodeString; Origin: TMfcNode);
    procedure Category(S: TMfcNode; const Id: UnicodeString; Context: TMfcNode=nil);
    procedure Extras;
  public
    constructor Create(S: TMfcNode; Show: Boolean);
    destructor Destroy; override;
    function Run(const SrcHash: UnicodeString): TMfcRibbonResult;
  end;

function Any(const S:UnicodeString; const Options:array of UnicodeString):Boolean;
var I:Integer;
begin for I:=0 to High(Options) do if S=Options[I] then Exit(True); Result:=False end;
function UpperAscii(const S:UnicodeString):UnicodeString;
var I:Integer;
begin Result:=S; for I:=1 to Length(Result) do if (Result[I]>='a') and (Result[I]<='z') then Result[I]:=WideChar(Ord(Result[I])-32) end;
function IsTrue(const S:UnicodeString):Boolean;
begin Result:=Any(UpperAscii(S),['TRUE','1']) end;
function First(const A,B:UnicodeString):UnicodeString;
begin if A<>'' then Result:=A else Result:=B end;
function EmptyAttrs:TMfcAttrs;
begin Result.Pairs:=nil end;

function Collect(S: TMfcNode; const Path:UnicodeString; Elements: Boolean=False):TNodeArray;
var N: Integer; OutNodes:TNodeArray;
  procedure Gather(P:TMfcNode; const Key:UnicodeString);
  var I,Slash:Integer; Head,Tail:UnicodeString; C:TMfcNode;
  begin
    if P=nil then Exit;
    Slash:=Pos('/',Key); if Slash<>0 then begin Head:=Copy(Key,1,Slash-1); Tail:=Copy(Key,Slash+1,MaxInt) end
    else begin Head:=Key; Tail:='' end;
    for I:=0 to P.Count-1 do begin C:=P.Children[I]; if C.Name<>Head then Continue;
      if Tail<>'' then Gather(C,Tail) else begin
        if N=Length(OutNodes) then SetLength(OutNodes,N*2+8);
        OutNodes[N]:=C; Inc(N)
      end
    end
  end;
begin
  N:=0; OutNodes:=nil;
  if Elements then begin Gather(S,'ELEMENTS/ELEMENT'); Gather(S,'SUBITEMS/ELEMENT') end
  else Gather(S,Path);
  SetLength(OutNodes,N); Result:=OutNodes;
end;
function ChildrenOf(S:TMfcNode):TNodeArray;
begin Result:=Collect(S,'',True) end;

function AsArray(B:TMfcBuffer; Depth:Integer):UTF8String;
begin if B.Size=0 then Result:='[]' else Result:=Cat8(['['+#10,B.Bytes,#10,Spaces(Depth*2),']']) end;

constructor TProjector.Create(S:TMfcNode; Show:Boolean);
begin
  inherited Create;
  FSrc:=S; FBar:=S.Find('RIBBON_BAR'); FShow:=Show;
  FById:=TDictionary<UnicodeString,TMfcNode>.Create;
  FUsed:=TDictionary<UnicodeString,Byte>.Create; FWarned:=TDictionary<UnicodeString,Byte>.Create;
  FNodes:=TMfcBuffer.Create(MfcMaxReport);
  FResources:=TMfcBuffer.Create(MfcMaxReport); FNotices:=TMfcBuffer.Create(MfcMaxReport); FLog:=TMfcBuffer.Create(MfcMaxReport);
  FRoot:=TMfcOut.Create('customUI'); FRoot.Attrs.Put('xmlns',NS); FTabs:=FRoot.Append('ribbon').Append('tabs');
  Scan(FSrc,True,False)
end;
destructor TProjector.Destroy;
begin FRoot.Free; FById.Free; FUsed.Free; FWarned.Free; FNodes.Free;
  FResources.Free; FNotices.Free; FLog.Free; inherited end;

procedure TProjector.Row(B:TMfcBuffer; const Fields:UTF8String; Depth:Integer);
var R: UTF8String;
begin
  R:=Cat8([Spaces(Depth*2),JObject(Fields,Depth)]); if B.Size<>0 then R:=Cat8([','+#10,R]);
  if Length(R)>MfcMaxReport-FReportBytes then raise EMfcRibbonError.Create('Generated mapping report exceeds 64 MiB');
  Inc(FReportBytes,Length(R)); B.Append(R);
end;

procedure TProjector.Warn(const Code:UTF8String; S:TMfcNode; const Detail:UnicodeString);
var A,Name,Number,Key:UnicodeString; J:UTF8String;
begin
  A:=S.Location; Key:=UTF8ToString(Code)+#0+A+#0+Detail;
  if FWarned.ContainsKey(Key) then Exit;
  if FWarnings>=8192 then raise EMfcRibbonError.Create('Too many mapping notices (maximum 8192)');
  FWarned.Add(Key,0); Inc(FWarnings); Name:=S.Value('ID/NAME'); Number:=S.Value('ID/VALUE');
  J:=''; JField(J,'code',JsonQuote(UTF8ToString(Code)),2); JField(J,'at',JsonQuote(A),2); JField(J,'detail',JsonQuote(Detail),2);
  if Name<>'' then JField(J,'mfc_id_name',JsonQuote(Name),2);
  if Number<>'' then JField(J,'mfc_id_value',JsonQuote(Number),2);
  Row(FNotices,J,2); FLog.Append(Cat8([Code,': ',UTF8Encode(A),': ',UTF8Encode(Detail),#10]));
end;

procedure TProjector.Scan(S:TMfcNode; Index,InBar:Boolean);
var I:Integer; Cmd,Value,Typ:UnicodeString; J: UTF8String;
begin
  InBar:=InBar or (S=FBar);
  if Index then begin
    if S.Name='ELEMENT' then begin Typ:=S.Value('ELEMENT_NAME');
      if Any(Typ,['Button','Button_Main_Panel','Button_Launch','Button_Check','Button_Radio','Edit','ComboBox','ComboBox_Font','FontComboBox','Slider','Button_LinkCtrl']) then begin
        Cmd:=S.Value('ID/NAME'); Value:=S.Value('ID/VALUE');
        if (Cmd<>'') and not FById.ContainsKey('n:'+Cmd) then FById.Add('n:'+Cmd,S);
        if (Value<>'') and not FById.ContainsKey('v:'+Value) then FById.Add('v:'+Value,S)
      end
    end
  end else begin
    if Any(S.Name,['IMAGE','IMAGE_SMALL','IMAGE_LARGE','IMAGE_HOT','IMAGE_HC']) then begin
      Cmd:=S.Value('ID/NAME'); Value:=S.Value('ID/VALUE');
      if (Cmd<>'') or (Value<>'') then begin
        J:=''; JField(J,'source',JsonQuote(S.Location),2); JField(J,'mfc_id_name',JsonNullable(Cmd),2);
        JField(J,'mfc_id_value',JsonNullable(Value),2); Row(FResources,J,2);
        Warn('bitmap-resource',S,'MFC bitmap strip not embedded; supply an appropriate Rune icon or render the control without it')
      end
    end;
    if (S.Name='RECENT_FILE_LIST') and IsTrue(S.Value('ENABLE')) then
      Warn('recent-files',S,'Recent files are populated by the MFC application, not stored in the markup');
    if InBar and Any(S.Name,['INDEX_SMALL','INDEX_LARGE']) and not Any(Strip(S.Text),['','-1']) then FImageIndex:=True;
  end;
  for I:=0 to S.Count-1 do Scan(S.Children[I],Index,InBar)
end;

function InputSourceFields(S:TMfcNode):UTF8String;
const Keys:array[0..17] of UnicodeString=('ELEMENT_NAME','EDIT_BOX','SPIN_BUTTONS','DROPDOWN_LIST',
  'DROPDOWN_LIST_RESIZE','WIDTH','WIDTH_FLOATY','STYLE','VALUE','MIN','MAX','STEP','FONT_TYPE',
  'CHAR_SET','PITCH_AND_FAMILY','MAX_LENGTH','READ_ONLY','ALWAYS_LARGE');
var I:Integer; N:TMfcNode;
begin
  Result:='';
  for I:=Low(Keys) to High(Keys) do begin
    N:=S.Find(Keys[I]); if N<>nil then
      JField(Result,UTF8Encode(Keys[I]),JsonQuote(N.Text),3);
  end;
  Result:=JObject(Result,3);
end;

function TProjector.Add(P:TMfcOut; const Kind,Id:UnicodeString; S:TMfcNode; const L:UnicodeString;
  const A:TMfcAttrs; const Role:UnicodeString; Origin,Context:TMfcNode):TMfcOut;
var I:Integer; Src,Name,Number,Img,X:UnicodeString; J:UTF8String;
begin
  if Kind='item' then begin Inc(FItems); if FItems>4096 then raise EMfcRibbonError.Create('Generated dropdown items exceed Rune''s 4096-item limit') end
  else begin Inc(FControls); if FControls>4096 then raise EMfcRibbonError.Create('Generated controls exceed Rune''s 4096-control limit') end;
  if (Length(Id)>256) or FUsed.ContainsKey(Id) then raise EMfcRibbonError.Create('Generated ID collision/length overflow: '+Id);
  FUsed.Add(Id,0); Result:=P.Append(Kind); Result.Attrs.Put('id',Id);
  Src:=S.Location; if L<>'' then Result.Attrs.Put('label',SafeLabel(L,Src+' label')); Result.Attrs.Merge(A);
  Name:=S.Value('ID/NAME'); Number:=S.Value('ID/VALUE'); Img:='';
  if (Role<>'split-menu') and Any(Kind,['button','toggleButton','menu','splitButton']) then
    for I:=0 to High(StandardNames) do if Name=StandardNames[I] then begin Img:=StandardImages[I]; Break end;
  J:=''; JField(J,'id',JsonQuote(Id),2); JField(J,'kind',JsonQuote(Kind),2); JField(J,'source',JsonQuote(Src),2);
  JField(J,'role',JsonQuote(First(Role,Kind)),2); JField(J,'mfc_id_name',JsonNullable(Name),2); JField(J,'mfc_id_value',JsonNullable(Number),2);
  if Img<>'' then begin Result.Attrs.Put('imageMso',Img); JField(J,'semantic_icon',JsonQuote(Img),2) end;
  X:=S.Value('INDEX_SMALL'); if not Any(X,['','-1']) then JField(J,'mfc_index_small',JsonQuote(X),2);
  X:=S.Value('INDEX_LARGE'); if not Any(X,['','-1']) then JField(J,'mfc_index_large',JsonQuote(X),2);
  if Origin<>nil then begin JField(J,'occurrence_source',JsonQuote(Origin.Location),2);
    JField(J,'occurrence_mfc_id_name',JsonNullable(Origin.Value('ID/NAME')),2);
    JField(J,'occurrence_mfc_id_value',JsonNullable(Origin.Value('ID/VALUE')),2)
  end;
  if Context<>nil then begin JField(J,'context_source',JsonQuote(Context.Location),2);
    JField(J,'context_id_name',JsonNullable(Context.Value('ID/NAME')),2); JField(J,'context_id_value',JsonNullable(Context.Value('ID/VALUE')),2);
    JField(J,'context_label',JsonQuote(Context.Value('TEXT',Context.Value('NAME'))),2)
  end;
  if Any(Kind,['editBox','spinBox','comboBox','fontComboBox']) then
    JField(J,'mfc_input',InputSourceFields(S),2);
  Row(FNodes,J,2);
  for I:=0 to High(ControlKinds) do if Kind=ControlKinds[I] then begin Inc(FCount[I]); Exit end;
  raise EMfcRibbonError.Create('Internal: unexpected generated kind '+Kind)
end;

function PyRepr(const S:UnicodeString):UnicodeString;
var I,J:Integer; Q,C:WideChar;
begin
  Q:=''''; if (Pos('''',S)>0) and (Pos('"',S)=0) then Q:='"';
  SetLength(Result,2*Length(S)+2); Result[1]:=Q; J:=2;
  for I:=1 to Length(S) do begin
    C:=S[I];
    if (C=Q) or (C='\') or (C=#9) or (C=#10) or (C=#13) then begin
      Result[J]:='\'; Inc(J);
      case Ord(C) of 9:C:='t'; 10:C:='n'; 13:C:='r' end
    end;
    Result[J]:=C; Inc(J);
  end;
  Result[J]:=Q; SetLength(Result,J)
end;
function TProjector.State(S:TMfcNode; Size,Interactive:Boolean):TMfcAttrs;
var K,Raw:UnicodeString;
  procedure Opt(const Fields,Attr:UnicodeString);
  var V,U:UnicodeString;
  begin V:=S.Value(Fields); U:=UpperAscii(V); if V='' then Exit;
    if Any(U,['TRUE','1']) then Result.Put(Attr,'true')
    else if Any(U,['FALSE','0']) then Result.Put(Attr,'false')
    else Warn('invalid-state',S,Fields+'='+PyRepr(V)+' ignored')
  end;
begin
  Result:=EmptyAttrs; Opt('ENABLED','enabled'); Opt('VISIBLE','visible');
  Raw:=S.Value('KEYS'); if (Raw<>'') and not Interactive then
    Warn('passive-keytip',S,'Passive label/progress has no keyboard action; MFC KEYS not bound')
  else if Raw<>'' then begin K:=Keytip(Raw);
    if K<>'' then Result.Put('keytip',K) else Warn('unrepresentable-keytip',S,'MFC KEYS is not a 1..3 character Rune keytip')
  end;
  if Size and IsTrue(S.Value('ALWAYS_LARGE')) then Result.Put('size','large')
end;
procedure TProjector.Command(S:TMfcNode; var A:TMfcAttrs; Route,Radio:Boolean);
var Id:UnicodeString;
begin
  Id:=S.Value('ID/NAME',S.Value('ID/VALUE'));
  if Id<>'' then begin A.Put('tag',SafeLabel(Id,'original command tag')); if Route then A.Put('onAction','MfcCommand') end
  else if Route then begin A.Put('enabled','false'); Warn('unbound-command',S,'No original command ID; displayed without an action') end;
  if Radio then Warn('projected-radio',S,'Radio is projected to a toggle; the owner must enforce mutual exclusion')
end;
// MFC positions are signed 32-bit decimal. Reject malformed, out-of-range and
// off-lattice source data rather than importing a different command value.
function MfcRangeInt(S:TMfcNode; const Field:UnicodeString; Default:Integer):Integer;
var V:UnicodeString; I,D:Integer; N,Bound:Int64; Negative:Boolean;
  procedure Invalid;
  begin raise EMfcRibbonError.Create('Invalid signed 32-bit '+Field+' at '+S.Location) end;
begin
  if S.Find(Field)=nil then Exit(Default);
  V:=S.Value(Field); if V='' then Invalid;
  I:=1; Negative:=V[I]='-'; if Negative or (V[I]='+') then Inc(I);
  if I>Length(V) then Invalid;
  Bound:=High(Integer); if Negative then Inc(Bound);
  N:=0;
  while I<=Length(V) do begin
    if (V[I]<'0') or (V[I]>'9') then Invalid;
    D:=Ord(V[I])-Ord('0');
    // N never exceeds Int32 magnitude: even on arbitrarily long text, the
    // intermediate remains representable before the next digit is examined.
    N:=N*10+D; if N>Bound then Invalid;
    Inc(I)
  end;
  if Negative then N:=-N;
  Result:=Integer(N)
end;

function MfcRangeBool(S:TMfcNode; const Field:UnicodeString):Boolean;
var V:UnicodeString;
begin
  if S.Find(Field)=nil then Exit(False);
  V:=UpperAscii(S.Value(Field)); if Any(V,['TRUE','1']) then Exit(True);
  if Any(V,['FALSE','0']) then Exit(False);
  raise EMfcRibbonError.Create('Invalid Boolean '+Field+' at '+S.Location);
end;

function RawInputValue(S: TMfcNode; const Key: UnicodeString): UnicodeString;
var N: TMfcNode;
begin
  N:=S.Find(Key);
  if N=nil then Exit('');
  if N.Count<>0 then raise EMfcRibbonError.Create('Expected scalar '+Key+' at '+N.Location);
  Result:=N.Text; // Unlike Value(), do not strip the user's edit buffer.
end;

function InputTextScalars(const V,At: UnicodeString): Integer;
var I,C: Integer;
begin
  Result:=0;
  for I:=1 to Length(V) do begin
    C:=Ord(V[I]);
    if (C<32) or ((C>=127) and (C<=159)) or (C=$2028) or (C=$2029) then
      raise EMfcRibbonError.Create('Expected single-line input text at '+At);
    // The XML reader has already rejected unpaired UTF-16 surrogates.
    if (C<$DC00) or (C>$DFFF) then Inc(Result);
  end;
  if Result>4096 then raise EMfcRibbonError.Create('Edit text exceeds 4096 Unicode characters at '+At);
end;

procedure TProjector.EmitInput(P:TMfcOut; S:TMfcNode; const Id,Typ:UnicodeString; Origin:TMfcNode);
var A,Choice,St:TMfcAttrs; D:TMfcOut; Arr:TNodeArray; It:TMfcNode;
    K,CaptionText,Tip,Detail,Initial,Raw,ItemId,MatchId,At:UnicodeString;
    Font,Combo,Editable,Spin,HasValue,HasPopup,Resizable,ReadOnlyMode,Selected:Boolean;
    Width,FloatWidth,LowV,HighV,Step,PosV,Limit,Count,I,Matches:Integer;
begin
  if P.Kind<>'group' then begin
    Warn('unsupported-placement',S,Typ+' needs a Ribbon group, not '+P.Kind+'; no substitute command is executed');
    Exit
  end;
  At:=S.Location; Font:=Any(Typ,['ComboBox_Font','FontComboBox']);
  Combo:=Font or (Typ='ComboBox'); Spin:=MfcRangeBool(S,'SPIN_BUTTONS');
  Arr:=Collect(S,'ITEMS/ITEM');
  if (Length(Arr)>0) and (not Combo or Font) then
    raise EMfcRibbonError.Create('Cannot preserve static ITEMS in a plain edit, spin or system-font picker at '+At);
  if Combo and Spin then
    Warn('native-input-hints',S,'Combined MFC combo/spin is not a Rune control. The combo and its choices are retained; SPIN_BUTTONS is in the report');
  if Combo then begin
    if S.Find('EDIT_BOX')<>nil then Editable:=MfcRangeBool(S,'EDIT_BOX')
    else begin
      Editable:=Font;
      Warn('unspecified-edit-mode',S,'MFC EDIT_BOX is absent; the font picker is editable, an ordinary combo is selection-only');
    end;
    HasPopup:=(S.Find('DROPDOWN_LIST')=nil) or MfcRangeBool(S,'DROPDOWN_LIST');
    if not HasPopup then begin
      if not Editable or Font or (Length(Arr)<>0) then
        raise EMfcRibbonError.Create('Cannot preserve DROPDOWN_LIST=FALSE with choices, a font picker or a noneditable input at '+At);
      K:='editBox';
      Warn('list-disabled',S,'DROPDOWN_LIST=FALSE with no choices is projected as a real text editor without a popup');
    end else if Font then begin
      K:='fontComboBox';
      if not Editable then Warn('native-input-hints',S,'MFC noneditable font mode is not represented by the editable local font picker');
    end else K:='comboBox'
  end else begin
    Editable:=True;
    if Spin then K:='spinBox' else K:='editBox';
  end;
  A:=State(S); Command(S,A,False);
  if A.Get('tag')<>'' then A.Put('onChange','MfcCommand')
  else begin A.Put('enabled','false'); Warn('unbound-command',S,'No original command ID; displayed without an action') end;
  CaptionText:=Caption(S.Value('TEXT',S.Value('NAME')),'');
  if CaptionText='' then A.Put('label',''); // an absent native caption is not a displayed command number
  Tip:=FoldSpace(S.Value('TOOLTIP')); Detail:=FoldSpace(S.Value('DESCRIPTION'));
  if (Detail<>'') and (Detail<>Tip) then begin if Tip<>'' then Tip:=Tip+' - '; Tip:=Tip+Detail end;
  if Tip<>'' then A.Put('tooltip',SafeLabel(Tip,At+' tooltip'));
  Width:=MfcRangeInt(S,'WIDTH',0); FloatWidth:=MfcRangeInt(S,'WIDTH_FLOATY',0);
  Resizable:=MfcRangeBool(S,'DROPDOWN_LIST_RESIZE');
  ReadOnlyMode:=MfcRangeBool(S,'READ_ONLY');
  if (Width>=24) and (Width<=2048) then A.Put('width',Num(Width))
  else if Width<>0 then Warn('input-width',S,'Native WIDTH is outside the 24..2048 Rune width-hint range; uses intrinsic width');
  if (FloatWidth<>0) or Resizable or not Any(S.Value('STYLE'),['','0']) or ReadOnlyMode then
    Warn('native-input-hints',S,'Native floaty width, resizable popup, style or read-only flag is retained in nodes[].mfc_input; it is not implemented by the Rune control');
  if MfcRangeBool(S,'ALWAYS_LARGE') then
    Warn('responsive-layout',S,'Native ALWAYS_LARGE edit presentation is retained in nodes[].mfc_input; Rune uses the responsive width hint');
  if Font and ((S.Find('FONT_TYPE')<>nil) or (S.Find('CHAR_SET')<>nil) or (S.Find('PITCH_AND_FAMILY')<>nil)) then
    Warn('native-font-filter',S,'Rune enumerates actual local font families; native FONT_TYPE, CHAR_SET and PITCH_AND_FAMILY filters are preserved in nodes[].mfc_input, not applied');
  HasValue:=S.Find('VALUE')<>nil; Initial:=RawInputValue(S,'VALUE');
  if K='spinBox' then begin
    LowV:=MfcRangeInt(S,'MIN',0); HighV:=MfcRangeInt(S,'MAX',100); Step:=MfcRangeInt(S,'STEP',1);
    PosV:=MfcRangeInt(S,'VALUE',LowV);
    if (LowV>=HighV) or (Step<=0) or (PosV<LowV) or (PosV>HighV) then
      raise EMfcRibbonError.Create('Inconsistent spin MIN/MAX/STEP/VALUE at '+At);
    if (PosV<>HighV) and ((Int64(PosV)-Int64(LowV)) mod Step<>0) then
      raise EMfcRibbonError.Create('Spin VALUE is not on its STEP lattice at '+At);
    if (S.Find('MIN')=nil) or (S.Find('MAX')=nil) then
      Warn('default-spin-range',S,'Missing MFC bound uses the documented Rune default range; no original bound is inferred');
    A.Put('min',Num(LowV)); A.Put('max',Num(HighV)); A.Put('step',Num(Step)); A.Put('value',Num(PosV));
    Add(P,K,Id,S,CaptionText,A,'',Origin); Exit
  end;
  Count:=InputTextScalars(Initial,At+' VALUE');
  if K='comboBox' then begin if Editable then A.Put('editable','true') else A.Put('editable','false') end;
  if K='fontComboBox' then begin
    // Markup supplies a requested family, never an invented installation or fake static item.
    if HasValue then A.Put('text',Initial)
  end else if (K='editBox') and HasValue then A.Put('text',Initial);
  D:=Add(P,K,Id,S,CaptionText,A,'',Origin);
  Matches:=0; MatchId:='';
  for I:=0 to High(Arr) do begin
    It:=Arr[I];
    if It.Find('TEXT')<>nil then Raw:=RawInputValue(It,'TEXT')
    else if It.Find('LABEL')<>nil then Raw:=RawInputValue(It,'LABEL')
    else Raw:=It.Text;
    if Raw='' then raise EMfcRibbonError.Create('Combo item has no representable text at '+It.Location);
    Choice:=EmptyAttrs; St:=State(It);
    if St.Get('enabled')<>'' then Choice.Put('enabled',St.Get('enabled'));
    if St.Get('visible')<>'' then Choice.Put('visible',St.Get('visible'));
    Limit:=InputTextScalars(Raw,It.Location); if Limit>Count then Count:=Limit;
    ItemId:=Id+'_i'+Num(I+1); Add(D,'item',ItemId,It,Raw,Choice,'',Origin);
    if HasValue and (Raw=Initial) and (Choice.Get('enabled')<>'false') and (Choice.Get('visible')<>'false') then
      begin Inc(Matches); MatchId:=ItemId end
  end;
  if K='comboBox' then begin
    if Length(Arr)=0 then Warn('runtime-items',S,'No static items in the resource; the owner can supply the actual choices with SetItems');
    Selected:=HasValue and (Matches=1);
    if Selected then D.Attrs.Put('selectedId',MatchId)
    else if HasValue then begin
      if Editable then D.Attrs.Put('text',Initial);
      if (Matches>1) or (not Editable and (Initial<>'')) then
        Warn('unresolved-selection',S,'VALUE has no unique enabled visible static choice; no item ID was inferred (source retained in report)');
    end
  end;
  if S.Find('MAX_LENGTH')<>nil then begin
    Limit:=MfcRangeInt(S,'MAX_LENGTH',256);
    if (Limit<1) or (Limit>4096) or (Limit<Count) then
      raise EMfcRibbonError.Create('Inconsistent MAX_LENGTH for input text/choices at '+At);
    D.Attrs.Put('maxLength',Num(Limit));
  end else if Count>256 then D.Attrs.Put('maxLength','4096');
end;

procedure TProjector.EmitValue(P:TMfcOut; S:TMfcNode; const Id,L,Typ:UnicodeString; Origin:TMfcNode);
var A:TMfcAttrs; K,Tip,Detail,Target,LabelText:UnicodeString; LowV,HighV,PosV,Step:Integer;
begin
  if (Typ='Slider') or (Typ='Progress') then begin
    if P.Kind<>'group' then begin
      Warn('unsupported-placement',S,Typ+' is supported in a Ribbon group, not '+P.Kind+'; no substitute command is executed');
      Exit
    end
  end;
  A:=State(S,False,(Typ='Slider') or (Typ='Button_LinkCtrl'));
  Command(S,A,(Typ='Slider') or (Typ='Button_LinkCtrl'));
  Tip:=FoldSpace(S.Value('TOOLTIP')); Detail:=FoldSpace(S.Value('DESCRIPTION'));
  if (Detail<>'') and (Detail<>Tip) then begin if Tip<>'' then Tip:=Tip+' - '; Tip:=Tip+Detail end;
  if Tip<>'' then A.Put('tooltip',SafeLabel(Tip,S.Location+' tooltip'));
  LabelText:=L;
  if Typ='Label' then begin
    K:='label';
    if IsTrue(S.Value('ALWAYS_LARGE')) then Warn('responsive-layout',S,'MFC large/multiline label uses the available Rune layout, not its fixed pixel size')
  end else if Typ='Button_LinkCtrl' then begin
    K:='hyperlink'; Target:=S.Value('LINK');
    if Target='' then raise EMfcRibbonError.Create('Missing hyperlink LINK at '+S.Location);
    A.Put('href',SafeLabel(Target,S.Location+' hyperlink target'));
  end else begin
    LowV:=MfcRangeInt(S,'MIN',0); HighV:=MfcRangeInt(S,'MAX',100); PosV:=MfcRangeInt(S,'POS',LowV);
    if (LowV>=HighV) or (PosV<LowV) or (PosV>HighV) then
      raise EMfcRibbonError.Create('Inconsistent '+Typ+' MIN/MAX/POS at '+S.Location);
    A.Put('min',Num(LowV)); A.Put('max',Num(HighV)); A.Put('value',Num(PosV));
    if Typ='Slider' then begin
      K:='slider'; Step:=MfcRangeInt(S,'STEP',1);
      if Step<=0 then raise EMfcRibbonError.Create('Nonpositive Slider STEP at '+S.Location);
      if (PosV<>HighV) and (((Int64(PosV)-Int64(LowV)) mod Step)<>0) then
        raise EMfcRibbonError.Create('Slider POS is not on its STEP lattice at '+S.Location);
      A.Put('step',Num(Step));
      if MfcRangeBool(S,'ZOOM_BUTTONS') then A.Put('zoomButtons','true') else A.Put('zoomButtons','false');
      if A.Get('onAction')<>'' then A.Put('onPreview','MfcPreview');
      if not Any(S.Value('STYLE'),['','0']) then Warn('unsupported-style',S,'MFC native slider STYLE is not reproduced');
    end else begin
      K:='progress';
      if MfcRangeBool(S,'INFINITE') then A.Put('indeterminate','true') else A.Put('indeterminate','false')
    end;
    // Unlabelled MFC ranges already have a separate neighbouring label. Give the
    // accessible fallback a control kind rather than showing a raw numeric command.
    if (S.Value('TEXT')='') and (S.Value('NAME')='') then LabelText:=Typ;
    if (S.Find('WIDTH')<>nil) or (S.Find('HEIGHT')<>nil) then
      Warn('responsive-layout',S,'MFC WIDTH/HEIGHT are native layout hints; Rune uses responsive control metrics');
  end;
  Add(P,K,Id,S,LabelText,A,'',Origin);
end;

procedure TProjector.Emit(P:TMfcOut; S:TMfcNode; const Id:UnicodeString; Origin:TMfcNode);
var T,L,Name,Number,Kind,V,Arrow:UnicodeString; Kids:TNodeArray; A,Primary,MA:TMfcAttrs; M,Split,N:TMfcOut; I,Start:Integer;
  procedure Pressed(var X:TMfcAttrs);
  begin if (Kind='toggleButton') and IsTrue(S.Value('CHECKED')) then X.Put('pressed','true') end;
  procedure AddKids(Target:TMfcOut);
  var J:Integer;
  begin for J:=0 to High(Kids) do Emit(Target,Kids[J],Id+'_e'+Num(J+1),Origin) end;
begin
  // A QAT reference may point repeatedly to a large tree whose unsupported
  // descendants emit no controls. The generated control limit alone cannot bound that work.
  Inc(FExpansionSteps);
  if FExpansionSteps>160000 then raise EMfcRibbonError.Create('MFC occurrence expansion exceeds 160000 steps');
  T:=S.Value('ELEMENT_NAME'); Kids:=ChildrenOf(S); Name:=S.Value('ID/NAME'); Number:=S.Value('ID/VALUE');
  L:=Caption(S.Value('TEXT',S.Value('NAME')),First(Name,First(Number,First(T,'Unnamed'))));
  if T='Group' then begin
    Warn('flattened-group',S,'MFC element group is flattened into its parent, preserving order');
    if Any(UpperAscii(S.Value('VISIBLE','TRUE')),['FALSE','0']) or Any(UpperAscii(S.Value('ENABLED','TRUE')),['FALSE','0']) then
      Warn('group-state',S,'Group-level visibility/enabled state is inherited by the flattened children');
    A:=State(S); Start:=P.Count; AddKids(P);
    for I:=Start to P.Count-1 do begin N:=P[I]; if A.Get('visible')='false' then N.Attrs.Put('visible','false');
      if (A.Get('enabled')='false') and not Any(N.Kind,['separator','menuSeparator']) then N.Attrs.Put('enabled','false')
    end; Exit
  end;
  if T='Separator' then begin if P.Kind='menu' then Kind:='menuSeparator' else Kind:='separator';
    Add(P,Kind,Id,S,'',State(S),'',Origin); Exit
  end;
  if Any(T,['Edit','ComboBox','ComboBox_Font','FontComboBox']) then begin
    EmitInput(P,S,Id,T,Origin);
    if Length(Kids)>0 then begin
      Warn('preserved-children',S,'Children of an input are projected alongside the field; it cannot contain a control subtree');
      AddKids(P)
    end; Exit
  end;
  if Any(T,['Label','Slider','Progress','Button_LinkCtrl']) then begin
    EmitValue(P,S,Id,L,T,Origin);
    if Length(Kids)>0 then begin
      Warn('preserved-children',S,'Children of a passive/value/link widget are projected alongside the leaf; it cannot contain a subtree');
      AddKids(P)
    end; Exit
  end;
  if not Any(T,['Button','Button_Main_Panel','Button_Launch','Button_Check','Button_Radio']) then begin
    Warn('unsupported-control',S,First(T,'(missing ELEMENT_NAME)')+' widget is not implemented; no substitute command is executed');
    if Length(Kids)>0 then begin Warn('preserved-children',S,'Children of an unsupported widget are preserved in an ordinary menu');
      A:=State(S); Command(S,A,False); M:=Add(P,'menu',Id,S,L,A,'',Origin); AddKids(M)
    end; Exit
  end;
  if Any(T,['Button_Check','Button_Radio']) then Kind:='toggleButton' else Kind:='button';
  A:=State(S,True);
  if Length(Kids)>0 then begin
    V:=UpperAscii(S.Value('DEFAULT_COMMAND','TRUE')); if not Any(V,['TRUE','FALSE','0','1']) then
      raise EMfcRibbonError.Create('Invalid DEFAULT_COMMAND at '+S.Location);
    if ((Name<>'') or (Number<>'')) and IsTrue(V) then begin
      Command(S,A,False); Split:=Add(P,'splitButton',Id,S,L,A,'',Origin);
      Primary:=EmptyAttrs; Command(S,Primary,True,T='Button_Radio'); Pressed(Primary);
      Add(Split,Kind,Id+'_action',S,L,Primary,'split-command',Origin);
      MA:=EmptyAttrs; Arrow:=Keytip(S.Value('MENU_KEYS')); if Arrow<>'' then MA.Put('keytip',Arrow);
      M:=Add(Split,'menu',Id+'_menu',S,L,MA,'split-menu',Origin)
    end else begin Command(S,A,False); M:=Add(P,'menu',Id,S,L,A,'',Origin) end;
    AddKids(M); Exit
  end;
  Command(S,A,True,T='Button_Radio'); Pressed(A); Add(P,Kind,Id,S,L,A,'',Origin);
end;

procedure TProjector.Category(S:TMfcNode; const Id:UnicodeString; Context:TMfcNode);
const Launchers:array[0..1] of UnicodeString=('LAUNCH_BUTTON','BUTTON_LAUNCH');
const LowerLaunchers:array[0..1] of UnicodeString=('launch_button','button_launch');
var L,Role,Gid:UnicodeString; A:TMfcAttrs; Tab,G:TMfcOut; Panels,Kids,Launch:TNodeArray; P,N:TMfcNode; I,J,K,H:Integer;
begin
  Inc(FCategories); L:=Caption(S.Value('NAME',S.Value('TEXT')),'Tab '+Num(FCategories)); Role:='category';
  if Context<>nil then begin
    Role:='context-category'; L:=Caption(Context.Value('TEXT',Context.Value('NAME')),'Context')+': '+L;
    if FShow then Warn('context-as-tab',S,'Contextual category shown as an ordinary tab by explicit --show-contexts preview')
    else Warn('context-as-tab',S,'Contextual category starts hidden. Delphi must activate the proper context with SetVisible')
  end;
  A:=State(S); if (Context<>nil) and not FShow then A.Put('visible','false');
  Tab:=Add(FTabs,'tab',Id,S,L,A,Role,nil,Context); Panels:=Collect(S,'PANELS/PANEL');
  for I:=0 to High(Panels) do begin
    P:=Panels[I]; Inc(FPanels); Gid:=Id+'_p'+Num(I+1); G:=Add(Tab,'group',Gid,P,Caption(P.Value('NAME'),'Panel '+Num(I+1)),State(P),'panel');
    Kids:=ChildrenOf(P); for J:=0 to High(Kids) do Emit(G,Kids[J],Gid+'_e'+Num(J+1));
    for K:=0 to High(Launchers) do begin Launch:=Collect(P,Launchers[K]);
      for H:=0 to High(Launch) do begin
        N:=Launch[H].Find('ELEMENT'); if N=nil then N:=Launch[H];
        if (N.Value('ID/NAME')<>'') or (N.Value('ID/VALUE')<>'') then begin
          Warn('panel-launcher',Launch[H],'Dialog launcher is shown as an ordinary command');
          Emit(G,N,Gid+'_'+LowerLaunchers[K]+Num(H+1))
        end
      end
    end;
    if G.Count=0 then Warn('empty-panel',P,'No supported visible widget was projected; this panel has no executable replacement')
  end;
  Kids:=ChildrenOf(S); if Length(Kids)>0 then begin
    Warn('category-hidden',S,'Category-level hidden/customization commands are kept in a hidden group, not promoted to visible commands');
    A:=EmptyAttrs; A.Put('visible','false'); G:=Add(Tab,'group',Id+'_hidden',S,'Additional commands',A,'hidden-category-commands');
    for I:=0 to High(Kids) do Emit(G,Kids[I],Id+'_h'+Num(I+1))
  end
end;

procedure TProjector.Extras;
var Main,Qt,Te,Ref,Def:TMfcNode; M,Q,T:TNodeArray; Id,Name,Number:UnicodeString; A,Override:TMfcAttrs; Tab,G:TMfcOut; I,J,Start:Integer;
begin
  Main:=FBar.Find('CATEGORY_MAIN'); Qt:=FBar.Find('QAT_ELEMENTS'); Te:=FBar.Find('TAB_ELEMENTS');
  M:=ChildrenOf(Main); Q:=Collect(Qt,'ITEMS/ITEM'); T:=ChildrenOf(Te);
  if (Length(M)=0) and (Length(Q)=0) and (Length(T)=0) then Exit;
  Tab:=Add(FTabs,'tab','mfc_aux',FBar,'Application',EmptyAttrs,'projected-auxiliary-tab');
  if Length(M)>0 then begin
    Warn('file-as-group',Main,'Application/File menu commands projected to an ordinary group; no native backstage or recent-files service');
    G:=Add(Tab,'group','mfc_aux_file',Main,Caption(Main.Value('NAME'),'File'),EmptyAttrs,'application-menu');
    for I:=0 to High(M) do Emit(G,M[I],'mfc_aux_f'+Num(I+1))
  end;
  if Length(Q)>0 then begin
    Warn('qat-as-group',Qt,'Quick Access is an ordinary group; repeated command state must be synchronized by the Delphi owner via original ID');
    G:=Add(Tab,'group','mfc_aux_qat',Qt,'Quick Access',EmptyAttrs,'qat');
    for I:=0 to High(Q) do begin Ref:=Q[I]; Id:='mfc_aux_q'+Num(I+1);
      Name:=Ref.Value('ID/NAME'); Number:=Ref.Value('ID/VALUE'); Def:=nil;
      if Name<>'' then FById.TryGetValue('n:'+Name,Def);
      if (Def=nil) and (Number<>'') then FById.TryGetValue('v:'+Number,Def);
      if Def=nil then begin Warn('unresolved-qat',Ref,'No control definition matched this Quick Access command; using original ID as its caption');
        A:=State(Ref); Command(Ref,A,True); Add(G,'button',Id,Ref,First(Name,First(Number,'Unknown')),A,'qat-reference')
      end else begin
        Start:=G.Count; Emit(G,Def,Id,Ref); if Start<G.Count then begin
          Override:=State(Ref);
          for J:=Start to G.Count-1 do begin
            if Override.Get('enabled')<>'' then G[J].Attrs.Put('enabled',Override.Get('enabled'));
            if Override.Get('visible')<>'' then G[J].Attrs.Put('visible',Override.Get('visible'))
          end
        end
      end
    end
  end;
  if Length(T)>0 then begin
    Warn('tab-elements-as-group',Te,'Tab-row controls are projected to an ordinary group');
    G:=Add(Tab,'group','mfc_aux_tabs',Te,'Tab commands',EmptyAttrs,'tab-elements');
    for I:=0 to High(T) do Emit(G,T[I],'mfc_aux_t'+Num(I+1))
  end
end;

function TProjector.Run(const SrcHash:UnicodeString):TMfcRibbonResult;
var Cats,Contexts:TNodeArray; I,J:Integer; Ver:UnicodeString; N:TMfcNode; B:TMfcBuffer; R,Counts,Initial:UTF8String;
begin
  Ver:=FSrc.Value('HEADER/VERSION');
  if (Ver<>'') and (Ver<>'1') then Warn('resource-version',FSrc,'Unrecognized MFC resource version: projecting only recognized structures');
  Cats:=Collect(FBar,'CATEGORIES/CATEGORY'); for I:=0 to High(Cats) do Category(Cats[I],'mfc_c'+Num(I+1));
  Contexts:=Collect(FBar,'CONTEXTS/CONTEXT'); for I:=0 to High(Contexts) do begin Cats:=Collect(Contexts[I],'CATEGORIES/CATEGORY');
    for J:=0 to High(Cats) do Category(Cats[J],'mfc_x'+Num(I+1)+'_c'+Num(J+1),Contexts[I])
  end;
  Extras; if FTabs.Count=0 then raise EMfcRibbonError.Create('No supported MFC categories, main menu, QAT or tab-row controls');
  Scan(FSrc,False,False);
  if FImageIndex then Warn('image-indices',FBar,'Image-strip indices cannot be resolved from the XML alone; any imageMso assigned uses an exact standard command NAME, not the bitmap index');
  for I:=0 to FBar.Count-1 do begin
    N:=FBar.Children[I]; if not Any(N.Name,['ELEMENT_NAME','ENABLE_TOOLTIPS','ENABLE_TOOLTIPS_DESCRIPTION','ENABLE_KEYS',
      'ENABLE_PRINTPREVIEW','ENABLE_DRAWUSINGFONT','IMAGE','BUTTON_MAIN','CATEGORY_MAIN','QAT_ELEMENTS','TAB_ELEMENTS','CATEGORIES','CONTEXTS']) then
      Warn('unknown-ribbon-section',N,'Ribbon-level section '+N.Name+' is not projected')
  end;
  if FSrc.Find('STATUS_BAR')<>nil then Warn('status-bar',FSrc,'MFC status bar is outside the Ribbon container');
  B:=TMfcBuffer.Create(MfcMaxXml);
  try B.Append('<?xml version=''1.0'' encoding=''utf-8''?>'+#10); FRoot.WriteXml(B,0); Result.RibbonXml:=B.Bytes finally B.Free end;
  Counts:=''; for I:=0 to High(ControlKinds) do if FCount[I]>0 then JField(Counts,UTF8Encode(ControlKinds[I]),Num8(FCount[I]),1);
  // Retain the report shape for older hosts. Editor selection now travels in RibbonX.
  Initial:=''; JField(Initial,'controls','[]',1);
  R:=''; JField(R,'schema','1',0); JField(R,'source_format','"AFX_RIBBON"',0);
  JField(R,'source_version',JsonNullable(Ver),0); JField(R,'target_namespace',JsonQuote(NS),0);
  JField(R,'counts',JObject(Counts,1),0); JField(R,'source_categories',Num8(FCategories),0); JField(R,'source_panels',Num8(FPanels),0);
  JField(R,'show_contexts',JsonBool(FShow),0); JField(R,'on_action','"MfcCommand"',0);
  JField(R,'initial_patch',JObject(Initial,1),0); JField(R,'nodes',AsArray(FNodes,1),0);
  JField(R,'bitmap_resources',AsArray(FResources,1),0); JField(R,'warnings',AsArray(FNotices,1),0);
  JField(R,'source_sha256',JsonQuote(SrcHash),0); JField(R,'ribbonx_sha256',JsonQuote(MfcSHA256(Utf8Bytes(Result.RibbonXml))),0);
  Result.ReportJson:=Cat8([JObject(R,0),#10]); if Length(Result.ReportJson)>MfcMaxReport then raise EMfcRibbonError.Create('Generated mapping report exceeds 64 MiB');
  Result.Categories:=FCategories; Result.Panels:=FPanels; Result.Nodes:=FControls+FItems;
  Result.WarningCount:=FWarnings; Result.WarningText:=FLog.Bytes;
end;

function ConvertMfcRibbonBytes(const Data:TBytes; ShowContexts:Boolean):TMfcRibbonResult;
var Source:TMfcNode; Projection:TProjector;
begin
  try
    Source:=ParseMfcBytes(Data);
    try
      Projection:=TProjector.Create(Source,ShowContexts);
      try Result:=Projection.Run(MfcSHA256(Data)) finally Projection.Free end
    finally Source.Free end
  except
    on E:EMfcRibbonError do raise;
    on E:EMfcConversionError do raise EMfcRibbonError.Create(UnicodeString(E.Message));
    on E:EMfcXmlError do raise EMfcRibbonError.Create(UnicodeString(E.Message));
    on E:EMfcDigestError do raise EMfcRibbonError.Create(UnicodeString(E.Message))
  end
end;

function ConvertMfcRibbonStream(Input:TStream; ShowContexts:Boolean):TMfcRibbonResult;
var Data:TBytes; Buf:array[0..16383] of Byte; N,Total,Want:Integer; M:TMemoryStream;
begin
  if Input=nil then raise EMfcRibbonError.Create('Input stream must not be nil');
  M:=TMemoryStream.Create;
  try
    Total:=0;
    repeat
      Want:=SizeOf(Buf); if Want>MfcMaxInput+1-Total then Want:=MfcMaxInput+1-Total;
      try
        N:=Input.Read(Buf[0],Want);
      except
        on E:EStreamError do raise EMfcRibbonError.Create('Reading MFC input stream: '+UnicodeString(E.Message))
      end;
      if (N<0) or (N>Want) then raise EMfcRibbonError.Create('Invalid read count from MFC input stream');
      if N=0 then Break;
      Inc(Total,N); if Total>MfcMaxInput then raise EMfcRibbonError.Create('Input exceeds the 4 MiB limit');
      M.WriteBuffer(Buf[0],N);
    until False;
    SetLength(Data,Total); if Total>0 then Move(M.Memory^,Data[0],Total)
  finally M.Free end;
  Result:=ConvertMfcRibbonBytes(Data,ShowContexts)
end;

function CanonicalText(const Xml:UnicodeString):UnicodeString;
var I,J,K,N,Start:Integer; Quote:WideChar; Name:UnicodeString;
  function XmlSpace(C:WideChar):Boolean;
  begin Result:=(C=' ') or (C=#9) or (C=#10) or (C=#13) end;
begin
  N:=Length(Xml); if N>MfcMaxInput then raise EMfcRibbonError.Create('Unicode text exceeds the 4 MiB UTF-8 input limit');
  I:=1; while I<=N do begin
    if (Ord(Xml[I])>=$D800) and (Ord(Xml[I])<=$DBFF) then begin
      Inc(I); if (I>N) or (Ord(Xml[I])<$DC00) or (Ord(Xml[I])>$DFFF) then raise EMfcRibbonError.Create('Unpaired UTF-16 high surrogate')
    end else if (Ord(Xml[I])>=$DC00) and (Ord(Xml[I])<=$DFFF) then raise EMfcRibbonError.Create('Unpaired UTF-16 low surrogate');
    Inc(I)
  end;
  Result:=Xml; I:=1; if (N>0) and (Xml[1]=#$FEFF) then Inc(I);
  if (Copy(Xml,I,5)<>'<?xml') or (I+5>N) or not XmlSpace(Xml[I+5]) then Exit;
  Inc(I,5);
  // Only rewrite a quoted encoding pseudo-attribute in the actual declaration;
  // the platform XML reader is still responsible for grammar and ordering.
  while I<=N do begin
    while (I<=N) and XmlSpace(Xml[I]) do Inc(I);
    J:=I; while (I<=N) and (Xml[I]>='a') and (Xml[I]<='z') do Inc(I);
    if I=J then Exit; Name:=Copy(Xml,J,I-J);
    while (I<=N) and XmlSpace(Xml[I]) do Inc(I);
    if (I>N) or (Xml[I]<>'=') then Exit; Inc(I);
    while (I<=N) and XmlSpace(Xml[I]) do Inc(I);
    if (I>N) or not ((Xml[I]='''') or (Xml[I]='"')) then Exit;
    Quote:=Xml[I]; Inc(I); Start:=I; while (I<=N) and (Xml[I]<>Quote) do Inc(I); if I>N then Exit;
    if Name='encoding' then begin
      if Start=I then Exit;
      for K:=Start to I-1 do
        if not (((Xml[K]>='A') and (Xml[K]<='Z')) or ((Xml[K]>='a') and (Xml[K]<='z')) or
          ((K>Start) and (((Xml[K]>='0') and (Xml[K]<='9')) or (Xml[K]='.') or (Xml[K]='_') or (Xml[K]='-')))) then Exit;
      Result:=Copy(Xml,1,Start-1)+'utf-8'+Copy(Xml,I,MaxInt); Exit
    end; Inc(I)
  end
end;

function ConvertMfcRibbonText(const Xml:UnicodeString; ShowContexts:Boolean):TMfcRibbonResult;
begin Result:=ConvertMfcRibbonBytes(Utf8Bytes(UTF8Encode(CanonicalText(Xml))),ShowContexts) end;

end.
