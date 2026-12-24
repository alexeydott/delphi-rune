// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcCollectionChecks;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Source/owner regressions for compound MFC controls, command references and explicit in-memory images. File checks use an isolated directory beside the test executable.</summary>
procedure RunMfcCollectionChecks(var Checks: Integer);

implementation

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneMfcRibbonImport, RuneMfcRibbonFiles, RuneMfcRibbonAssets, RuneMfcRibbonOutput;

const
  // Synthetic 2x1 RGBA (red + blue), generated for this regression. No original MFC artwork.
  TileHex = '89504e470d0a1a0a0000000d4948445200000002000000010806000000f4227f8a0000000e49444154789c63f8cfc00042ff010ff903fd851199760000000049454e44ae426082';
  ShortHex = '89504e470d0a1a0a0000000d4948445200000002000000010806000000f4227f8a0000000d49444154789c63f8cfc00042000bfc02fe5ddc823f0000000049454e44ae426082';
  LongHex = '89504e470d0a1a0a0000000d4948445200000002000000010806000000f4227f8a0000000f49444154789c63f8cfc00042ff0d001426042d044166d80000000049454e44ae426082';
  FilterHex = '89504e470d0a1a0a0000000d4948445200000002000000010806000000f4227f8a0000000f49444154789cfbff9f810184fe030018f004fc32b84a020000000049454e44ae426082';
  AfxOpen = '<AFX_RIBBON><RIBBON_BAR>';
  AfxClose = '</RIBBON_BAR></AFX_RIBBON>';
  CategoryHead = '<CATEGORY><NAME>Home</NAME><IMAGE_SMALL><ID><NAME>IDB_COMMAND</NAME><VALUE>17</VALUE></ID></IMAGE_SMALL><PANELS><PANEL><NAME>Tools</NAME><ELEMENTS>';
  CategoryEnd = '</ELEMENTS></PANEL></PANELS></CATEGORY>';

function HexBytes(const S: UnicodeString): TBytes;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(S) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt('$' + S[2 * I + 1] + S[2 * I + 2])
end;

function Elem(const Kind, Id, LabelText, More: UnicodeString): UnicodeString;
begin
  Result := '<ELEMENT><ELEMENT_NAME>' + Kind + '</ELEMENT_NAME><ID><VALUE>' + Id + '</VALUE></ID><TEXT>' + LabelText + '</TEXT>' + More + '</ELEMENT>'
end;

function Doc(const Children, Shell: UnicodeString): UnicodeString;
begin
  Result := AfxOpen + '<CATEGORIES>' + CategoryHead + Children + CategoryEnd + '</CATEGORIES>' + Shell + AfxClose
end;

function Gallery(const RefName, RefNum: UnicodeString): UnicodeString;
begin
  Result := Elem('Button_Gallery', '20', 'Tiles', '<DEFAULT_COMMAND>TRUE</DEFAULT_COMMAND><BUTTON_MODE>FALSE</BUTTON_MODE><ICONS_IN_ROW>3</ICONS_IN_ROW><SIZE_ICON>64,48</SIZE_ICON><IMAGE><ID><NAME>' +
    RefName + '</NAME><VALUE>' + RefNum + '</VALUE></ID></IMAGE><ELEMENTS>' + Elem('Button', '21', 'Real command', '') + '</ELEMENTS>')
end;

type
  TProbe = class
    Mode, Calls, TileCalls, CommandCalls: Integer;
    ValidGalleryRequest, ValidCommandRequest: Boolean;
    function Resolve(const Q: TMfcRibbonAssetRequest; out R: TMfcRibbonAssets): Boolean;
  end;

function TProbe.Resolve(const Q: TMfcRibbonAssetRequest; out R: TMfcRibbonAssets): Boolean;
begin
  Inc(Calls);
  R := nil;
  if Q.Use = mrauGalleryTiles then
  begin
    Inc(TileCalls);
    ValidGalleryRequest := (Q.ControlId = 'mfc_c1_p1_e1') and (Q.Index = -1) and (Q.CellWidth = 64) and (Q.CellHeight = 48) and (Q.ResourceName = 'IDB_SPRITE') and (Q.ResourceValue = '164') and
      (Length(Q.SourceSHA256) = 64) and (Pos('IMAGE[1]', Q.ResourcePath) > 0) and (Q.ResourcePath = Q.Occurrence + '/IMAGE[1]');
    if Mode = 1 then
      Exit(False);
    if Mode = 5 then
      raise Exception.Create('provider declined the erroneous mapping');
    SetLength(R, 2);
    R[0].Key := 'red';
    R[0].Caption := 'First owner tile';
    R[0].Tag := 'local-red';
    R[0].GroupKey := 'colors';
    R[0].GroupCaption := 'Owner group';
    R[0].Png := HexBytes(TileHex);
    R[1] := R[0];
    R[1].Key := 'blue';
    R[1].Caption := 'Second owner tile';
    R[1].Tag := 'local-blue';
    case Mode of
      2:
        R[1].Key := '../escape';
      3:
        R[1].Key := R[0].Key;
      4:
        R[1].Png := HexBytes(ShortHex);
      6:
        R[1].GroupCaption := 'Unrelated caption';
      7:
        R[1].Png := HexBytes(LongHex);
      8:
        R[1].Png := HexBytes(FilterHex);
      9:
        R[1].Png[30] := R[1].Png[30] xor 1
    end
  end
  else
  begin
    Inc(CommandCalls);
    ValidCommandRequest := (Q.Use = mrauSmallCommand) and (Q.Index = 0) and (Q.ResourceName = 'IDB_COMMAND') and (Q.ResourceValue = '17') and (Pos('IMAGE_SMALL[1]', Q.ResourcePath) > 0);
    if Mode = 1 then
      Exit(False);
    SetLength(R, 1);
    R[0].Png := HexBytes(TileHex)
  end;
  Result := True
end;

function ReadFile8(const Name: string): UTF8String;
var
  F: TFileStream;
begin
  F := TFileStream.Create(Name, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if Length(Result) > 0 then
      F.ReadBuffer(Result[1], Length(Result))
  finally
    F.Free
  end
end;

procedure WriteFile8(const Name: string; const Data: UTF8String);
var
  F: TFileStream;
begin
  F := TFileStream.Create(Name, fmCreate);
  try
    if Length(Data) > 0 then
      F.WriteBuffer(Data[1], Length(Data))
  finally
    F.Free
  end
end;

procedure RunMfcCollectionChecks(var Checks: Integer);
var
  P: TProbe;
  A, B: TMfcRibbonResult;
  Text, Report, Sample, V: UnicodeString;
  Failed: Boolean;
  I: Integer;
  NumChecks: Integer;
  Budget: TMfcRibbonAssetBudget;
  G: TGUID;
  Dir, Src, X, J: string;
  M: TMemoryStream;
  Bytes: TBytes;
  procedure Check(B: Boolean; const Why: string);
  begin
    Inc(NumChecks);
    if not B then
      raise Exception.Create('MFC collection check: ' + Why)
  end;
  procedure InvalidMarkup(const S, Why: UnicodeString);
  begin
    Failed := False;
    try
      ConvertMfcRibbonText(S)
    except
      on EMfcRibbonError do
        Failed := True
    end;
    Check(Failed, Why)
  end;
  procedure Decode(const R: TMfcRibbonResult);
  begin
    Text := UTF8ToString(R.RibbonXml);
    Report := UTF8ToString(R.ReportJson)
  end;

begin
  NumChecks := 0;
  Sample := Doc(Gallery('IDB_SPRITE', '164') + Elem('Button', '22', 'Paint', '<INDEX_SMALL>0</INDEX_SMALL>'), '');
  A := ConvertMfcRibbonText(Sample);
  Decode(A);
  Check(Pos('<gallery ', Text) > 0, 'typed gallery, not a menu');
  Check((Pos('defaultCommand="true"', Text) > 0) and (Pos('onPreview="MfcPreview"', Text) > 0), 'real MFC split primary and adapter-only preview route');
  Check((Pos('resourceRef="164"', Text) > 0) and (Pos('inline="true"', Text) > 0) and (Pos('itemWidth="64"', Text) > 0), 'genuine strip and cell hints');
  Check((Pos('imagePng=', Text) = 0) and (Pos('<item ', Text) = 0) and (Pos('owner-gallery-items', Report) > 0), 'no invented tile or bitmap');
  Check((Pos('id="mfc_c1_p1_e1_e1"', Text) > 0) and (Pos('tag="21"', Text) > 0), 'real gallery subcommand survives');
  Check(Pos('"resolution": "unresolved"', Report) > 0, 'unresolved strip explicitly reported');
  Budget.Count := 127;
  Budget.SourceBytes := 0;
  Budget.Pixels := 0;
  Check((MfcPngHex(HexBytes(TileHex), Budget) = TileHex) and (Budget.Count = 128) and (Budget.Pixels = 2), 'final available PNG usage charged exactly once');
  Failed := False;
  try
    MfcPngHex(HexBytes(TileHex), Budget)
  except
    on EMfcConversionError do
      Failed := True
  end;
  Check(Failed and (Budget.Count = 128), 'aggregate count overflow leaves the previous budget unchanged');
  Budget.Count := 0;
  Budget.SourceBytes := -1;
  Budget.Pixels := 0;
  Failed := False;
  try
    MfcPngHex(HexBytes(TileHex), Budget)
  except
    on EMfcConversionError do
      Failed := True
  end;
  Check(Failed and (Budget.Count = 0), 'mistaken negative public budget must not loosen limits');
  P := TProbe.Create;
  try
    B := ConvertMfcRibbonText(Sample, False, P.Resolve);
    Decode(B);
    Check(P.ValidGalleryRequest and (P.TileCalls = 1), 'owner receives exact source identity, dimensions, numeric and symbolic ID');
    Check(P.ValidCommandRequest and (P.CommandCalls = 1), 'owner receives canonical category sprite index');
    Check((Pos('<itemGroup ', Text) > 0) and (Pos('mfc_c1_p1_e1_asset_red', Text) > 0) and (Pos('First owner tile', Text) > 0), 'group and stable labelled tiles');
    Check((Pos('imagePng="' + TileHex + '"', Text) > 0) and (Pos('local-blue', Text) > 0), 'actual valid PNG bytes and entry tags');
    Check((Pos('owner-supplied-uses', Report) > 0) and (Pos('resolved_image_index', Report) > 0), 'bound usages distinguished from a raw strip ID');
    Bytes := TEncoding.UTF8.GetBytes(Sample);
    M := TMemoryStream.Create;
    try
      M.WriteBuffer(Bytes[0], Length(Bytes));
      M.Position := 0;
      B := ConvertMfcRibbonStream(M, False, P.Resolve);
      Check(M.Position = M.Size, 'borrowed stream consumed, not freed')
    finally
      M.Free
    end;
    Check(B.RibbonXml = ConvertMfcRibbonBytes(Bytes, False, P.Resolve).RibbonXml, 'bytes and streams resolve identically');
    P.Mode := 1;
    A := ConvertMfcRibbonText(Sample, False, P.Resolve);
    Check(Pos('imagePng=', UTF8ToString(A.RibbonXml)) = 0, 'False is typed empty fallback');
    for I := 2 to 9 do
    begin
      P.Mode := I;
      Failed := False;
      try
        ConvertMfcRibbonText(Sample, False, P.Resolve)
      except
        on EMfcRibbonError do
          Failed := True
      end;
      Check(Failed, 'reject invalid or failed owner result ' + IntToStr(I))
    end;
    P.Mode := 0;
    P.Calls := 0;
    A := ConvertMfcRibbonText(Doc(Gallery('../outside', '164'), ''), False, P.Resolve);
    Decode(A);
    Check((P.Calls = 0) and (Pos('invalid-bitmap-ref', Report) > 0) and (Pos('resourceRef=', Text) = 0), 'no callback, no read, no link from path-like source');
    Check(not MfcResourceKeyValid('https://host/name', '') and not MfcResourceKeyValid('IDB_OK', '65536') and MfcResourceKeyValid('IDB_OK', '123'), 'opaque resource keys, not paths');

    // A bad owner asset must not touch old XML or its report. All files are unique
    // and local to this test executable; no ambient CWD/temp path is followed.
    if CreateGUID(G) <> 0 then
      raise Exception.Create('Cannot create test directory name');
    Dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'mfc-asset-' + GUIDToString(G);
    if not CreateDir(Dir) then
      raise Exception.Create('Cannot create isolated converter test directory');
    Src := IncludeTrailingPathDelimiter(Dir) + 'source.xml';
    X := IncludeTrailingPathDelimiter(Dir) + 'out.xml';
    J := IncludeTrailingPathDelimiter(Dir) + 'out.json';
    try
      WriteFile8(Src, UTF8Encode(Sample));
      WriteFile8(X, 'previous-xml');
      WriteFile8(J, 'previous-report');
      P.Mode := 4;
      Failed := False;
      try
        ConvertMfcRibbonFile(Src, X, J, False, P.Resolve)
      except
        on EMfcRibbonError do
          Failed := True
      end;
      Check(Failed and (ReadFile8(X) = 'previous-xml') and (ReadFile8(J) = 'previous-report'), 'bad compressed owner pixels leave both prior files intact');
      P.Mode := 0;
      A := ConvertMfcRibbonFile(Src, X, J, False, P.Resolve);
      Check((A.RibbonXml = ReadFile8(X)) and (A.ReportJson = ReadFile8(J)), 'successful resource pair subsequently publishes')
    finally
      DeleteFile(J);
      DeleteFile(X);
      DeleteFile(Src);
      if not RemoveDir(Dir) then
        raise Exception.Create('Converter left temporary files')
    end
  finally
    P.Free
  end;
  A := ConvertMfcRibbonText(Doc(Elem('Button_Color', '31', 'Color',
    '<COLOR>255,16,128</COLOR><AUTOMATIC_BTN><LABEL>&amp;No Color</LABEL><COLOR>255,255,255</COLOR><TOOLTIP>Native option</TOOLTIP></AUTOMATIC_BTN><OTHER_BTN><LABEL>Other...</LABEL></OTHER_BTN>') +
    Elem('Button_Undo', '32', 'History', '<SIZE_ICON>0,0</SIZE_ICON>'), ''));
  Decode(A);
  Check((Pos('<colorPalette ', Text) > 0) and (Pos('color="#FF1080"', Text) > 0), 'literal RGB converts without BGR swapping');
  Check((Pos('automaticLabel="No Color"', Text) > 0) and (Pos('automaticColor="#FFFFFF"', Text) > 0) and (Pos('otherLabel="Other..."', Text) > 0),
    'native option caption and sample color, no invented transparency');
  Check((Pos('<undoList ', Text) > 0) and (Pos('owner-undo-history', Report) > 0) and (Pos('<item ', Text) = 0), 'owner history starts empty');
  A := ConvertMfcRibbonText(Doc(Elem('Button_Color', '31', 'Empty', '<AUTOMATIC_BTN><COLOR>0,0,0</COLOR></AUTOMATIC_BTN><OTHER_BTN/>'), ''));
  Decode(A);
  Check((Pos('automaticLabel=', Text) = 0) and (Pos('otherLabel=', Text) = 0), 'empty native option nodes do not synthesize UI');
  InvalidMarkup(Doc(Elem('Button_Color', '31', 'Bad', '<COLOR>-1,0,255</COLOR>'), ''), 'malformed native color');
  InvalidMarkup(Doc(Elem('Button_Gallery', '31', 'Bad', '<ICONS_IN_ROW>65</ICONS_IN_ROW>'), ''), 'columns limit');
  InvalidMarkup(Doc(Elem('Button_Gallery', '31', 'Bad', '<SIZE_ICON>0,64</SIZE_ICON>'), ''), 'half-empty dimensions');
  InvalidMarkup(Doc(Elem('Button_Gallery', '31', 'Bad', '<MENU_RESIZE>FALSE</MENU_RESIZE><MENU_RESIZE_VERTICAL>TRUE</MENU_RESIZE_VERTICAL>'), ''), 'contradictory resize mode');
  V := '<CATEGORY_MAIN><NAME>File</NAME><RECENT_FILE_LIST><ENABLE>TRUE</ENABLE><LABEL>Local files</LABEL><WIDTH>300</WIDTH></RECENT_FILE_LIST><ELEMENTS>' + Elem('Button', '55', 'Save', '') +
    '</ELEMENTS></CATEGORY_MAIN>' +
    '<QAT_ELEMENTS><QAT_TOP>FALSE</QAT_TOP><ITEMS><ITEM><ID><VALUE>55</VALUE></ID><VISIBLE>FALSE</VISIBLE></ITEM><ITEM><ID><VALUE>77</VALUE></ID></ITEM></ITEMS></QAT_ELEMENTS>';
  A := ConvertMfcRibbonText(AfxOpen + V + AfxClose);
  Decode(A);
  Check((Pos('<backstage ', Text) > 0) and (Pos('<page ', Text) > 0) and (Pos('recentWidth="300"', Text) > 0), 'native File surface with owner MRU');
  Check((Pos('position="below"', Text) > 0) and (Pos('ref="mfc_aux_f1" pinned="false"', Text) > 0), 'QAT references exact original and retains unpinned state');
  Check((Pos('<commands>', Text) > 0) and (Pos('qat-only-command', Report) > 0) and (Pos('ref="mfc_aux_q2_command"', Text) > 0), 'QAT-only source ID binds a real declaration, not a clone');
  Check((Pos('mfc_aux_tabs', Text) = 0) and (Pos('file-as-group', Report) = 0) and (Pos('qat-as-group', Report) = 0), 'File/QAT do not fabricate an Application tab');
  InvalidMarkup(AfxOpen + StringReplace(V, '<VALUE>77</VALUE>', '<VALUE>55</VALUE>', []) + AfxClose, 'a hidden second pin cannot alias the same original command');
  V := '';
  for I := 1 to 257 do
    V := V + '<ITEM><ID><VALUE>' + IntToStr(I) + '</VALUE></ID></ITEM>';
  InvalidMarkup(AfxOpen + '<QAT_ELEMENTS><ITEMS>' + V + '</ITEMS></QAT_ELEMENTS>' + AfxClose, '257 Quick Access placements rejected before emitting XML');
  V := '<CONTEXTS><CONTEXT><ID><NAME>CTX</NAME></ID><TEXT>Authoring</TEXT><COLOR>0</COLOR><CATEGORIES>' + CategoryHead + Elem('Button', '81', 'Clip', '') + CategoryEnd +
    '</CATEGORIES></CONTEXT></CONTEXTS>';
  A := ConvertMfcRibbonText(AfxOpen + V + AfxClose);
  B := ConvertMfcRibbonText(AfxOpen + V + AfxClose, True);
  Decode(A);
  Check((Pos('<contextGroup ', Text) > 0) and (Pos('visible="false"', Text) > 0) and (Pos('visible="true"', UTF8ToString(B.RibbonXml)) > 0), 'owner activates real context group');
  Check((Pos('Authoring: Home', Text) = 0) and (Pos('accent=', Text) = 0) and (Pos('mfc_context_color', Report) > 0), 'native child caption and no invented RGB for enum zero');
  Inc(Checks, NumChecks)
end;

end.
