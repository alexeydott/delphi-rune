// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMfcRibbonApiTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}

uses
{$IFDEF FPC} {$IFDEF UNIX}cwstring, {$ENDIF} SysUtils, Classes,
{$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneMfcRibbonImport, RuneMfcCollectionChecks;

type
  // Deliberately rejects seeking and Size; every Read returns a short chunk.
  TChunkStream = class(TStream)
  private
    FData: TBytes;
    FPos, FChunk: Integer;
  public
    constructor Create(const D: TBytes; StartPos, Chunk: Integer);
    function Read(var Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    property Consumed: Integer read FPos;
  end;

const
  Prefix = '<AFX_RIBBON><RIBBON_BAR><CATEGORIES><CATEGORY><NAME>Home</NAME><PANELS><PANEL><NAME>Group</NAME><ELEMENTS>';
  Suffix = '</ELEMENTS></PANEL></PANELS></CATEGORY></CATEGORIES></RIBBON_BAR></AFX_RIBBON>';

var
  Checks: Integer;

procedure Check(Test: Boolean; const Msg: UnicodeString);
begin
  Inc(Checks);
  if not Test then
    raise Exception.Create('Assertion failed: ' + Msg)
end;

function ToBytes(const S: UTF8String): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S))
end;

function B(const Caption, Key: UnicodeString): UnicodeString;
begin
  Result := '<ELEMENT><ELEMENT_NAME>Button</ELEMENT_NAME><ID><NAME>ID_FILE_SAVE</NAME></ID><TEXT>' + Caption + '</TEXT><KEYS>' + Key + '</KEYS></ELEMENT>'
end;

constructor TChunkStream.Create(const D: TBytes; StartPos, Chunk: Integer);
begin
  inherited Create;
  FData := D;
  FPos := StartPos;
  FChunk := Chunk
end;

function TChunkStream.Read(var Buffer; Count: Longint): Longint;
begin
  Result := Count;
  if Result > FChunk then
    Result := FChunk;
  if Result > Length(FData) - FPos then
    Result := Length(FData) - FPos;
  if Result > 0 then
  begin
    Move(FData[FPos], Buffer, Result);
    Inc(FPos, Result)
  end
end;

function TChunkStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  Result := -1;
  raise EStreamError.Create('Converter must not seek or request Size')
end;

function TChunkStream.Write(const Buffer; Count: Longint): Longint;
begin
  Result := 0;
  raise EStreamError.Create('Input stream is read only')
end;

procedure TestRibbonValues;
var
  R: TMfcRibbonResult;
  Text: UnicodeString;
  Failed: Boolean;
  function Elem(const Typ, Body: UnicodeString): UnicodeString;
  begin
    Result := '<ELEMENT><ELEMENT_NAME>' + Typ + '</ELEMENT_NAME>' + Body + '</ELEMENT>'
  end;
  procedure Reject(const Typ, Body: UnicodeString);
  begin
    Failed := False;
    try
      ConvertMfcRibbonText(Prefix + Elem(Typ, Body) + Suffix)
    except
      on EMfcRibbonError do
        Failed := True
    end;
    Check(Failed, 'reject malformed ' + Typ + ' ' + Body);
  end;

begin
  R := ConvertMfcRibbonText(Prefix + Elem('Label', '<TEXT>Options</TEXT><KEYS>L</KEYS><VISIBLE>FALSE</VISIBLE>') + Elem('Slider',
    '<ID><VALUE>23</VALUE></ID><MIN>-2147483648</MIN><MAX>2147483647</MAX><STEP>2147483647</STEP><POS>-1</POS><ZOOM_BUTTONS>TRUE</ZOOM_BUTTONS><TOOLTIP>Zoom</TOOLTIP><DESCRIPTION>Level</DESCRIPTION>')
    + Elem('Progress', '<ID><VALUE>27</VALUE></ID><MIN>-20</MIN><MAX>4</MAX><POS>-7</POS><INFINITE>TRUE</INFINITE>') + Elem('Button_LinkCtrl',
    '<ID><VALUE>22</VALUE></ID><TEXT>Launch Notepad</TEXT><LINK>notepad</LINK><ENABLED>FALSE</ENABLED>') + Suffix);
  Text := UTF8ToString(R.RibbonXml);
  Check(Pos('<label ', Text) > 0, 'real noninteractive label');
  Check(Pos('keytip="L"', Text) = 0, 'label has no accelerator');
  Check(Pos('visible="false"', Text) > 0, 'label retains source visibility');
  Check(Pos('passive-keytip', UTF8ToString(R.ReportJson)) > 0, 'unbound passive source accelerator diagnosed');
  Check(Pos('min="-2147483648"', Text) > 0, 'int32 minimum preserved');
  Check(Pos('value="-1"', Text) > 0, 'signed lattice point');
  Check(Pos('step="2147483647"', Text) > 0, 'int32 step preserved');
  Check(Pos('zoomButtons="true"', Text) > 0, 'MFC +/- buttons');
  Check(Pos('onPreview="MfcPreview"', Text) > 0, 'preview is not a commit');
  Check(Pos('tooltip="Zoom - Level"', Text) > 0, 'tooltip/description preserved');
  Check(Pos('indeterminate="true"', Text) > 0, 'infinite progress');
  Check(Pos('value="-7"', Text) > 0, 'progress position');
  Check(Pos('<hyperlink ', Text) > 0, 'genuine hyperlink');
  Check(Pos('href="notepad"', Text) > 0, 'inert target verbatim');
  Check(Pos('tag="22"', Text) > 0, 'original command ID');
  Check(Pos('enabled="false"', Text) > 0, 'source disabled');
  Reject('Slider', '<STEP>0</STEP>');
  Reject('Slider', '<MIN>2</MIN><MAX>2</MAX>');
  Reject('Slider', '<STEP>4</STEP><POS>3</POS>');
  Reject('Slider', '<MIN>-2147483649</MIN>');
  Reject('Slider', '<MIN>$a</MIN>');
  Reject('Slider', '<MAX></MAX>');
  Reject('Progress', '<INFINITE>perhaps</INFINITE>');
  Reject('Button_LinkCtrl', '<LINK> </LINK>');
end;

procedure TestRibbonEditors;
const
  CommandID = '<ID><VALUE>32911</VALUE></ID>';
  Spin = '<SPIN_BUTTONS>TRUE</SPIN_BUTTONS>';
  Editable = '<EDIT_BOX>TRUE</EDIT_BOX>';
  PickOnly = '<EDIT_BOX>FALSE</EDIT_BOX>';
  Choices = '<ITEMS><ITEM><TEXT>A</TEXT></ITEM><ITEM><TEXT>B</TEXT></ITEM></ITEMS>';
  Astral = #$D83D#$DE00;
var
  Xml, Report: UnicodeString;
  procedure Convert(const Kind, Fields: UnicodeString);
  var
    R: TMfcRibbonResult;
  begin
    R := ConvertMfcRibbonText(Prefix + '<ELEMENT><ELEMENT_NAME>' + Kind + '</ELEMENT_NAME>' + CommandID + Fields + '</ELEMENT>' + Suffix);
    Xml := UTF8ToString(R.RibbonXml);
    Report := UTF8ToString(R.ReportJson);
  end;
  procedure Reject(const Kind, Fields, Why: UnicodeString);
  var
    Failed: Boolean;
  begin
    Failed := False;
    try
      Convert(Kind, Fields)
    except
      on EMfcRibbonError do
        Failed := True
    end;
    Check(Failed, Why);
  end;

begin
  Convert('Edit', '<VALUE>  ' + Astral + '  </VALUE><MAX_LENGTH>5</MAX_LENGTH><WIDTH>150</WIDTH>' +
    '<VISIBLE>FALSE</VISIBLE><ENABLED>FALSE</ENABLED><TOOLTIP>Length</TOOLTIP><DESCRIPTION>cm</DESCRIPTION>');
  Check(Pos('<editBox ', Xml) > 0, 'a real edit');
  Check(Pos('text="  ' + Astral + '  "', Xml) > 0, 'non-BMP buffer and both whitespace edges preserved');
  Check(Pos('maxLength="5"', Xml) > 0, 'astral code point counts once');
  Check(Pos('width="150"', Xml) > 0, 'control width');
  Check(Pos('tooltip="Length - cm"', Xml) > 0, 'edit tooltip and description');
  Check((Pos('label=""', Xml) > 0) and (Pos('label="32911"', Xml) = 0), 'no invented visible editor label');
  Check((Pos('visible="false"', Xml) > 0) and (Pos('enabled="false"', Xml) > 0), 'editor state preserved');
  Check((Pos('onChange="MfcCommand"', Xml) > 0) and (Pos('onAction=', Xml) = 0) and (Pos('tag="32911"', Xml) > 0), 'owner receives commit metadata');
  Check(Pos('"mfc_input"', Report) > 0, 'raw input metadata retained');
  Convert('Edit', '<WIDTH>5</WIDTH><READ_ONLY>TRUE</READ_ONLY>');
  Check((Pos('width="5"', Xml) = 0) and (Pos('input-width', Report) > 0), 'nonrepresentable width reported, not clamped');
  Check((Pos('native-input-hints', Report) > 0) and (Pos('enabled="false"', Xml) = 0), 'readOnly is disclosed, not disabled');
  Convert('Edit', '<ALWAYS_LARGE>TRUE</ALWAYS_LARGE>');
  Check((Pos('responsive-layout', Report) > 0) and (Pos('size="large"', Xml) = 0), 'unsupported large editor presentation documented');
  Convert('Edit', Spin + '<MIN>-2147483648</MIN><MAX>2147483647</MAX><STEP>2147483647</STEP><VALUE>-1</VALUE>');
  Check((Pos('<spinBox ', Xml) > 0) and (Pos('min="-2147483648"', Xml) > 0) and (Pos('value="-1"', Xml) > 0), 'Int32 extreme lattice');
  Convert('Edit', Spin + '<MIN>2</MIN><MAX>8</MAX><STEP>4</STEP><VALUE>8</VALUE>');
  Check(Pos('value="8"', Xml) > 0, 'off-lattice maximum remains a valid endpoint');
  Convert('ComboBox', PickOnly + Choices + '<VALUE>B</VALUE>');
  Check((Pos('<comboBox ', Xml) > 0) and (Pos('editable="false"', Xml) > 0) and (Pos('selectedId="mfc_c1_p1_e1_i2"', Xml) > 0), 'selection-only combo preserves unique source selection');
  Check(Pos('text="B"', Xml) = 0, 'a choice is not also a free-text assignment');
  Convert('ComboBox', PickOnly + Choices + '<VALUE>unknown</VALUE>');
  Check((Pos('selectedId=', Xml) = 0) and (Pos('text="unknown"', Xml) = 0) and (Pos('unresolved-selection', Report) > 0), 'no invented selection for missing readonly value');
  Convert('ComboBox', Editable + Choices + '<VALUE> B </VALUE>');
  Check((Pos('selectedId=', Xml) = 0) and (Pos('text=" B "', Xml) > 0), 'free combo text compared exactly; no trimming');
  Convert('ComboBox', Editable + '<VALUE>A</VALUE><ITEMS><ITEM>A</ITEM><ITEM>A</ITEM></ITEMS>');
  Check((Pos('selectedId=', Xml) = 0) and (Pos('text="A"', Xml) > 0) and (Pos('unresolved-selection', Report) > 0), 'ambiguous labels remain free text');
  Convert('ComboBox', PickOnly + '<VALUE>A</VALUE><ITEMS><ITEM><TEXT>A</TEXT><ENABLED>FALSE</ENABLED></ITEM></ITEMS>');
  Check((Pos('selectedId=', Xml) = 0) and (Pos('enabled="false"', Xml) > 0), 'disabled choice not originally selected');
  Convert('ComboBox', PickOnly + '<VALUE>A</VALUE><ITEMS><ITEM><TEXT>A</TEXT><VISIBLE>FALSE</VISIBLE></ITEM></ITEMS>');
  Check((Pos('selectedId=', Xml) = 0) and (Pos('visible="false"', Xml) > 0), 'hidden choice not originally selected');
  Convert('ComboBox', PickOnly);
  Check((Pos('<comboBox ', Xml) > 0) and (Pos('<item ', Xml) = 0) and (Pos('selectedId=', Xml) = 0) and (Pos('runtime-items', Report) > 0), 'an empty runtime combo does not become an inert command');
  Convert('ComboBox_Font', Editable + '<FONT_TYPE>7</FONT_TYPE><CHAR_SET>1</CHAR_SET><PITCH_AND_FAMILY>0</PITCH_AND_FAMILY><VALUE>Missing Sample Family</VALUE>');
  Check((Pos('<fontComboBox ', Xml) > 0) and (Pos('text="Missing Sample Family"', Xml) > 0) and (Pos('<item ', Xml) = 0), 'font request is not a fabricated installed choice');
  Check((Pos('native-font-filter', Report) > 0) and (Pos('"FONT_TYPE"', Report) > 0), 'unapplied native font filters remain inspectable');
  Convert('ComboBox', Editable + '<DROPDOWN_LIST>FALSE</DROPDOWN_LIST>');
  Check((Pos('<editBox ', Xml) > 0) and (Pos('list-disabled', Report) > 0), 'no popup requested on free empty combo');
  Convert('Edit', '<VALUE>' + StringOfChar('x', 257) + '</VALUE>');
  Check(Pos('maxLength="4096"', Xml) > 0, 'long source text not silently truncated');
  Reject('Edit', Spin + '<VALUE>3</VALUE><STEP>2</STEP>', 'off-lattice spin rejects');
  Reject('Edit', Spin + '<MIN>-2147483649</MIN>', 'out-of-Int32 minimum rejects');
  Reject('Edit', Spin + '<STEP>0</STEP>', 'zero step rejects');
  Reject('Edit', '<VALUE>a&#10;b</VALUE>', 'multiline edit rejected');
  Reject('Edit', '<VALUE>a&#x2028;b</VALUE>', 'Unicode line separator rejected');
  Reject('Edit', '<VALUE>' + Astral + Astral + '</VALUE><MAX_LENGTH>1</MAX_LENGTH>', 'maxLength measured in scalars');
  Reject('Edit', '<VALUE>' + StringOfChar('x', 4097) + '</VALUE>', 'text beyond hard limit rejects');
  Reject('Edit', '<MAX_LENGTH>4097</MAX_LENGTH>', 'cap cannot be bypassed');
  Reject('Edit', '<WIDTH_FLOATY>120</WIDTH_FLOATY><READ_ONLY>typo</READ_ONLY>', 'invalid boolean never skipped by another hint');
  Reject('Edit', '<SPIN_BUTTONS>maybe</SPIN_BUTTONS>', 'invalid boolean rejected');
  Reject('ComboBox', Editable + Choices + '<DROPDOWN_LIST>FALSE</DROPDOWN_LIST>', 'unsupported popup/choice combination fails explicitly');
  Reject('ComboBox_Font', Editable + Choices, 'font choices never silently dropped');
  Reject('Edit', Choices, 'edit cannot silently erase static options');
end;

procedure Run;
const
  DecU8 = '<?xml version="1.0" encoding="UTF-8"?>';
var
  Markup, Text: UnicodeString;
  Raw: TBytes;
  Src: TChunkStream;
  A, C: TMfcRibbonResult;
  Rejected: Boolean;
  PrefixBytes: UTF8String;
  I: Integer;
begin
  Markup := Prefix + B('R&amp;&amp;D (&amp;R)&#160;' + #$4E2D#$6587#32#$D83D#$DE00, #$00DF) + B('Ligature', #$FB03) + B('Deseret', #$D801#$DC28) + B('Greek combining', #$0390) +
    B('long s', #$00DF#$00DF) + B('long ligature', #$FB03#$FB03) + Suffix;
  A := ConvertMfcRibbonText(Markup);
  Check(A.Categories = 1, 'category count');
  Check(A.Panels = 1, 'panel count');
  Check(A.Nodes = 8, 'node count');
  Check(A.WarningCount = 3, 'combining and overlength full-uppercase results are rejected');
  Text := UTF8ToString(A.RibbonXml);
  Check(Pos('keytip="SS"', Text) > 0, 'sharp-s full uppercase');
  Check(Pos('keytip="FFI"', Text) > 0, 'ligature full uppercase');
  Check(Pos('keytip="' + #$D801#$DC00 + '"', Text) > 0, 'astral letter key');
  Check(Pos('R&amp;D ' + #$4E2D#$6587#32#$D83D#$DE00, Text) > 0, 'non-ASCII caption/mnemonic');
  C := ConvertMfcRibbonBytes(ToBytes(UTF8Encode(Markup)));
  Check(A.RibbonXml = C.RibbonXml, 'bytes/text XML equivalence');
  Check(A.ReportJson = C.ReportJson, 'bytes/text report equivalence');
  PrefixBytes := 'ignored-prefix';
  Raw := ToBytes(PrefixBytes + UTF8Encode(Markup));
  Src := TChunkStream.Create(Raw, Length(PrefixBytes), 3);
  try
    C := ConvertMfcRibbonStream(Src);
    Check(Src.Consumed = Length(Raw), 'consumed short chunks to EOF');
    Check(C.RibbonXml = A.RibbonXml, 'nonseekable stream XML');
    Check(C.ReportJson = A.ReportJson, 'nonseekable stream original SHA');
  finally
    Src.Free
  end;
  C := ConvertMfcRibbonText('<?xml version="1.0" encoding="UTF-16"?>' + Markup);
  A := ConvertMfcRibbonBytes(ToBytes(UTF8Encode('<?xml version="1.0" encoding="utf-8"?>' + Markup)));
  Check(C.ReportJson = A.ReportJson, 'decoded string declaration canonicalized to UTF-8');
  SetLength(Raw, 4 * 1024 * 1024 + 10);
  for I := 0 to High(Raw) do
    Raw[I] := 32;
  Src := TChunkStream.Create(Raw, 0, 16384);
  try
    Rejected := False;
    try
      ConvertMfcRibbonStream(Src)
    except
      on EMfcRibbonError do
        Rejected := True
    end;
    Check(Rejected, 'oversized nonseekable stream rejected');
    Check(Src.Consumed = 4 * 1024 * 1024 + 1, 'never consumes more than limit + 1 byte');
  finally
    Src.Free
  end;
  Rejected := False;
  try
    ConvertMfcRibbonText(Markup + #$D800)
  except
    on EMfcRibbonError do
      Rejected := True
  end;
  Check(Rejected, 'lone surrogate rejected before encoding');
  Rejected := False;
  try
    ConvertMfcRibbonStream(nil)
  except
    on EMfcRibbonError do
      Rejected := True
  end;
  Check(Rejected, 'nil stream typed failure');
  Rejected := False;
  try
    ConvertMfcRibbonText(DecU8 + '<!DOCTYPE AFX_RIBBON>' + Markup)
  except
    on EMfcRibbonError do
      Rejected := True
  end;
  Check(Rejected, 'DTD rejected via decoded string API');
  C := ConvertMfcRibbonText(Markup);
  Check(C.Nodes = 8, 'next call succeeds after independent failures')
end;

begin
  try
    Run;
    TestRibbonValues;
    TestRibbonEditors;
    RunMfcCollectionChecks(Checks);
    WriteLn(Checks, ' Pascal MFC converter API checks passed.')
  except
    on E: Exception do
    begin
      WriteLn(ErrOutput, E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
