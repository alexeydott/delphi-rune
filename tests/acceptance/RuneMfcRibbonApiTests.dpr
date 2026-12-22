program RuneMfcRibbonApiTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
uses
{$IFDEF FPC} {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes,
{$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneMfcRibbonImport;

type
  // Deliberately rejects seeking and Size; every Read returns a short chunk.
  TChunkStream = class(TStream)
  private
    FData: TBytes;
    FPos, FChunk: Integer;
  public
    constructor Create(const D:TBytes; StartPos,Chunk:Integer);
    function Read(var Buffer; Count:Longint):Longint; override;
    function Seek(const Offset:Int64; Origin:TSeekOrigin):Int64; override;
    function Write(const Buffer; Count:Longint):Longint; override;
    property Consumed:Integer read FPos;
  end;

const
  Prefix = '<AFX_RIBBON><RIBBON_BAR><CATEGORIES><CATEGORY><NAME>Home</NAME><PANELS><PANEL><NAME>Group</NAME><ELEMENTS>';
  Suffix = '</ELEMENTS></PANEL></PANELS></CATEGORY></CATEGORIES></RIBBON_BAR></AFX_RIBBON>';

var Checks:Integer;
procedure Check(Test:Boolean;const Msg:UnicodeString);
begin Inc(Checks); if not Test then raise Exception.Create('Assertion failed: '+Msg) end;

function ToBytes(const S:UTF8String):TBytes;
begin Result:=nil; SetLength(Result,Length(S)); if Length(S)>0 then Move(S[1],Result[0],Length(S)) end;
function B(const Caption,Key:UnicodeString):UnicodeString;
begin Result:='<ELEMENT><ELEMENT_NAME>Button</ELEMENT_NAME><ID><NAME>ID_FILE_SAVE</NAME></ID><TEXT>'+
  Caption+'</TEXT><KEYS>'+Key+'</KEYS></ELEMENT>' end;
constructor TChunkStream.Create(const D:TBytes; StartPos,Chunk:Integer);
begin inherited Create; FData:=D; FPos:=StartPos; FChunk:=Chunk end;
function TChunkStream.Read(var Buffer; Count:Longint):Longint;
begin Result:=Count; if Result>FChunk then Result:=FChunk; if Result>Length(FData)-FPos then Result:=Length(FData)-FPos;
  if Result>0 then begin Move(FData[FPos],Buffer,Result); Inc(FPos,Result) end
end;
function TChunkStream.Seek(const Offset:Int64; Origin:TSeekOrigin):Int64;
begin Result:=-1; raise EStreamError.Create('Converter must not seek or request Size') end;
function TChunkStream.Write(const Buffer; Count:Longint):Longint;
begin Result:=0; raise EStreamError.Create('Input stream is read only') end;

procedure TestRibbonValues;
var R:TMfcRibbonResult; Text:UnicodeString; Failed:Boolean;
  function Elem(const Typ,Body:UnicodeString):UnicodeString;
  begin Result:='<ELEMENT><ELEMENT_NAME>'+Typ+'</ELEMENT_NAME>'+Body+'</ELEMENT>' end;
  procedure Reject(const Typ,Body:UnicodeString);
  begin
    Failed:=False;
    try ConvertMfcRibbonText(Prefix+Elem(Typ,Body)+Suffix) except on EMfcRibbonError do Failed:=True end;
    Check(Failed,'reject malformed '+Typ+' '+Body);
  end;
begin
  R:=ConvertMfcRibbonText(Prefix+
      Elem('Label','<TEXT>Options</TEXT><KEYS>L</KEYS><VISIBLE>FALSE</VISIBLE>')+
      Elem('Slider','<ID><VALUE>23</VALUE></ID><MIN>-2147483648</MIN><MAX>2147483647</MAX><STEP>2147483647</STEP><POS>-1</POS><ZOOM_BUTTONS>TRUE</ZOOM_BUTTONS><TOOLTIP>Zoom</TOOLTIP><DESCRIPTION>Level</DESCRIPTION>')+
      Elem('Progress','<ID><VALUE>27</VALUE></ID><MIN>-20</MIN><MAX>4</MAX><POS>-7</POS><INFINITE>TRUE</INFINITE>')+
      Elem('Button_LinkCtrl','<ID><VALUE>22</VALUE></ID><TEXT>Launch Notepad</TEXT><LINK>notepad</LINK><ENABLED>FALSE</ENABLED>')+Suffix);
  Text:=UTF8ToString(R.RibbonXml);
  Check(Pos('<label ',Text)>0,'real noninteractive label'); Check(Pos('keytip="L"',Text)=0,'label has no accelerator');
  Check(Pos('visible="false"',Text)>0,'label retains source visibility'); Check(Pos('passive-keytip',UTF8ToString(R.ReportJson))>0,'unbound passive source accelerator diagnosed');
  Check(Pos('min="-2147483648"',Text)>0,'int32 minimum preserved'); Check(Pos('value="-1"',Text)>0,'signed lattice point');
  Check(Pos('step="2147483647"',Text)>0,'int32 step preserved'); Check(Pos('zoomButtons="true"',Text)>0,'MFC +/- buttons');
  Check(Pos('onPreview="MfcPreview"',Text)>0,'preview is not a commit');
  Check(Pos('tooltip="Zoom - Level"',Text)>0,'tooltip/description preserved');
  Check(Pos('indeterminate="true"',Text)>0,'infinite progress'); Check(Pos('value="-7"',Text)>0,'progress position');
  Check(Pos('<hyperlink ',Text)>0,'genuine hyperlink'); Check(Pos('href="notepad"',Text)>0,'inert target verbatim');
  Check(Pos('tag="22"',Text)>0,'original command ID'); Check(Pos('enabled="false"',Text)>0,'source disabled');
  Reject('Slider','<STEP>0</STEP>'); Reject('Slider','<MIN>2</MIN><MAX>2</MAX>');
  Reject('Slider','<STEP>4</STEP><POS>3</POS>'); Reject('Slider','<MIN>-2147483649</MIN>');
  Reject('Slider','<MIN>$a</MIN>'); Reject('Slider','<MAX></MAX>'); Reject('Progress','<INFINITE>perhaps</INFINITE>');
  Reject('Button_LinkCtrl','<LINK> </LINK>');
end;

procedure Run;
const DecU8='<?xml version="1.0" encoding="UTF-8"?>';
var Markup,Text:UnicodeString; Raw:TBytes; Src:TChunkStream; A,C:TMfcRibbonResult;
    Rejected:Boolean; PrefixBytes:UTF8String; I:Integer;
begin
  Markup:=Prefix+B('R&amp;&amp;D (&amp;R)&#160;'+#$4E2D#$6587#32#$D83D#$DE00,#$00DF)+B('Ligature',#$FB03)+
    B('Deseret',#$D801#$DC28)+B('Greek combining',#$0390)+B('long s',#$00DF#$00DF)+B('long ligature',#$FB03#$FB03)+Suffix;
  A:=ConvertMfcRibbonText(Markup);
  Check(A.Categories=1,'category count'); Check(A.Panels=1,'panel count'); Check(A.Nodes=8,'node count');
  Check(A.WarningCount=3,'combining and overlength full-uppercase results are rejected');
  Text:=UTF8ToString(A.RibbonXml);
  Check(Pos('keytip="SS"',Text)>0,'sharp-s full uppercase');
  Check(Pos('keytip="FFI"',Text)>0,'ligature full uppercase');
  Check(Pos('keytip="'+#$D801#$DC00+'"',Text)>0,'astral letter key');
  Check(Pos('R&amp;D '+#$4E2D#$6587#32#$D83D#$DE00,Text)>0,'non-ASCII caption/mnemonic');
  C:=ConvertMfcRibbonBytes(ToBytes(UTF8Encode(Markup)));
  Check(A.RibbonXml=C.RibbonXml,'bytes/text XML equivalence'); Check(A.ReportJson=C.ReportJson,'bytes/text report equivalence');
  PrefixBytes:='ignored-prefix'; Raw:=ToBytes(PrefixBytes+UTF8Encode(Markup)); Src:=TChunkStream.Create(Raw,Length(PrefixBytes),3);
  try C:=ConvertMfcRibbonStream(Src); Check(Src.Consumed=Length(Raw),'consumed short chunks to EOF');
    Check(C.RibbonXml=A.RibbonXml,'nonseekable stream XML'); Check(C.ReportJson=A.ReportJson,'nonseekable stream original SHA');
  finally Src.Free end;
  C:=ConvertMfcRibbonText('<?xml version="1.0" encoding="UTF-16"?>'+Markup);
  A:=ConvertMfcRibbonBytes(ToBytes(UTF8Encode('<?xml version="1.0" encoding="utf-8"?>'+Markup)));
  Check(C.ReportJson=A.ReportJson,'decoded string declaration canonicalized to UTF-8');
  SetLength(Raw,4*1024*1024+10); for I:=0 to High(Raw) do Raw[I]:=32;
  Src:=TChunkStream.Create(Raw,0,16384);
  try Rejected:=False; try ConvertMfcRibbonStream(Src) except on EMfcRibbonError do Rejected:=True end;
    Check(Rejected,'oversized nonseekable stream rejected'); Check(Src.Consumed=4*1024*1024+1,'never consumes more than limit + 1 byte');
  finally Src.Free end;
  Rejected:=False; try ConvertMfcRibbonText(Markup+#$D800) except on EMfcRibbonError do Rejected:=True end;
  Check(Rejected,'lone surrogate rejected before encoding');
  Rejected:=False; try ConvertMfcRibbonStream(nil) except on EMfcRibbonError do Rejected:=True end;
  Check(Rejected,'nil stream typed failure');
  Rejected:=False; try ConvertMfcRibbonText(DecU8+'<!DOCTYPE AFX_RIBBON>'+Markup) except on EMfcRibbonError do Rejected:=True end;
  Check(Rejected,'DTD rejected via decoded string API');
  C:=ConvertMfcRibbonText(Markup); Check(C.Nodes=8,'next call succeeds after independent failures')
end;
begin
  try Run; TestRibbonValues; WriteLn(Checks,' Pascal MFC converter API checks passed.')
  except on E:Exception do begin WriteLn(ErrOutput,E.ClassName,': ',E.Message); Halt(1) end end
end.
