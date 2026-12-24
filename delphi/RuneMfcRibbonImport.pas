// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcRibbonImport;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneMfcRibbonOutput, RuneMfcRibbonAssets;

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

  /// <summary>Convert original local resource bytes, preserving their XML encoding/BOM and SHA-256. Context groups start hidden unless gallery preview is requested; the optional resolver may return caller-owned image bytes for exact source identities.</summary>
function ConvertMfcRibbonBytes(const Data: TBytes; ShowContexts: Boolean = False; Resolver: TMfcRibbonAssetResolver = nil): TMfcRibbonResult;
/// <summary>Consume from the caller's current position to EOF without seeking or taking ownership (4 MiB maximum). Only an explicitly supplied resolver can provide source artwork; no files are opened by the importer.</summary>
function ConvertMfcRibbonStream(Input: TStream; ShowContexts: Boolean = False; Resolver: TMfcRibbonAssetResolver = nil): TMfcRibbonResult;
/// <summary>Convert already-decoded Unicode text. The source hash identifies its canonical UTF-8 serialization; use the byte/stream overload to preserve an original file hash when binding a resolver.</summary>
function ConvertMfcRibbonText(const Xml: UnicodeString; ShowContexts: Boolean = False; Resolver: TMfcRibbonAssetResolver = nil): TMfcRibbonResult;

implementation

uses
{$IFDEF FPC} Generics.Collections, {$ELSE} System.Generics.Collections, {$ENDIF}
  RuneMfcXml, RuneMfcDigest;

const
  NS = 'http://schemas.microsoft.com/office/2009/07/customui';
  ControlKinds: array [0 .. 25] of UnicodeString = ('backstage', 'button', 'colorPalette', 'comboBox', 'contextGroup', 'dropDown', 'editBox', 'fontComboBox', 'gallery', 'group', 'hyperlink', 'item',
    'itemGroup', 'label', 'menu', 'menuSeparator', 'page', 'progress', 'qat', 'separator', 'slider', 'spinBox', 'splitButton', 'tab', 'toggleButton', 'undoList');
  StandardNames: array [0 .. 12] of UnicodeString = ('ID_EDIT_PASTE', 'ID_EDIT_COPY', 'ID_EDIT_CUT', 'ID_EDIT_SELECT_ALL', 'ID_EDIT_UNDO', 'ID_EDIT_REDO', 'ID_FILE_NEW', 'ID_FILE_OPEN',
    'ID_FILE_SAVE', 'ID_FILE_SAVE_AS', 'ID_FILE_PRINT', 'ID_FILE_PRINT_DIRECT', 'ID_FILE_PRINT_PREVIEW');
  StandardImages: array [0 .. 12] of UnicodeString = ('Paste', 'Copy', 'Cut', 'SelectAll', 'Undo', 'Redo', 'FileNew', 'FileOpen', 'FileSave', 'FileSaveAs', 'FilePrint', 'FilePrintQuick',
    'FilePrintPreview');

type
  TNodeArray = array of TMfcNode;

  TProjector = class
  private
    FSrc, FBar: TMfcNode; // borrowed
    FRoot, FRibbon, FTabs, FCommandDefs: TMfcOut;
    FRoutes: TDictionary<TMfcNode, UnicodeString>;
    FAssetUses: TDictionary<UnicodeString, Integer>;
    FSourceSHA: UnicodeString;
    FResolver: TMfcRibbonAssetResolver;
    FAssetBudget: TMfcRibbonAssetBudget;
    FShow, FImageIndex: Boolean;
    FCount: array [Low(ControlKinds) .. High(ControlKinds)] of Integer;
    FControls, FItems, FWarnings, FCategories, FPanels, FReportBytes, FExpansionSteps: Integer;
    FById: TDictionary<UnicodeString, TMfcNode>;
    FUsed, FWarned: TDictionary<UnicodeString, Byte>;
    FNodes, FResources, FNotices, FLog: TMfcBuffer;
    procedure Row(B: TMfcBuffer; const Fields: UTF8String; Depth: Integer);
    procedure Scan(S: TMfcNode; Index, InBar: Boolean);
    procedure Warn(const Code: UTF8String; S: TMfcNode; const Detail: UnicodeString);
    function Add(P: TMfcOut; const Kind, Id: UnicodeString; S: TMfcNode; const L: UnicodeString; const A: TMfcAttrs; const Role: UnicodeString = ''; Origin: TMfcNode = nil;
      Context: TMfcNode = nil): TMfcOut;
    function State(S: TMfcNode; Size: Boolean = False; Interactive: Boolean = True): TMfcAttrs;
    procedure EmitValue(P: TMfcOut; S: TMfcNode; const Id, L, Typ: UnicodeString; Origin: TMfcNode);
    procedure Command(S: TMfcNode; var A: TMfcAttrs; Route: Boolean; Radio: Boolean = False);
    procedure Emit(P: TMfcOut; S: TMfcNode; const Id: UnicodeString; Origin: TMfcNode = nil);
    procedure EmitInput(P: TMfcOut; S: TMfcNode; const Id, Typ: UnicodeString; Origin: TMfcNode);
    procedure Category(Pages: TMfcOut; S: TMfcNode; const Id: UnicodeString; Context: TMfcNode = nil);
    procedure EmitCollection(P: TMfcOut; S: TMfcNode; const Id, L, Typ: UnicodeString; Origin: TMfcNode);
    function AssetRequest(S, Resource: TMfcNode; const Id: UnicodeString; Use: TMfcRibbonAssetUse; Index, W, H: Integer; out Assets: TMfcRibbonAssets): Boolean;
    function ResolveCommandImage(S: TMfcNode; const Id: UnicodeString; out Image, ResourceAt: UnicodeString; out Index: Integer): Boolean;
    procedure AppendGalleryAssets(D: TMfcOut; S, Resource: TMfcNode; const Id: UnicodeString; W, H: Integer);
    procedure ProjectQat(Qt: TMfcNode);
    procedure ProjectBackstage(Main: TMfcNode);
    procedure ProjectTabStrip(Te: TMfcNode);
    procedure Extras;
  public
    constructor Create(S: TMfcNode; Show: Boolean; Resolver: TMfcRibbonAssetResolver);
    destructor Destroy; override;
    function Run(const SrcHash: UnicodeString): TMfcRibbonResult;
  end;

function Any(const S: UnicodeString; const Options: array of UnicodeString): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Options) do
    if S = Options[I] then
      Exit(True);
  Result := False
end;

function UpperAscii(const S: UnicodeString): UnicodeString;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if (Result[I] >= 'a') and (Result[I] <= 'z') then
      Result[I] := WideChar(Ord(Result[I]) - 32)
end;

function IsTrue(const S: UnicodeString): Boolean;
begin
  Result := Any(UpperAscii(S), ['TRUE', '1'])
end;

function First(const A, B: UnicodeString): UnicodeString;
begin
  if A <> '' then
    Result := A
  else
    Result := B
end;

function EmptyAttrs: TMfcAttrs;
begin
  Result.Pairs := nil
end;

function Collect(S: TMfcNode; const Path: UnicodeString; Elements: Boolean = False): TNodeArray;
var
  N: Integer;
  OutNodes: TNodeArray;
  procedure Gather(P: TMfcNode; const Key: UnicodeString);
  var
    I, Slash: Integer;
    Head, Tail: UnicodeString;
    C: TMfcNode;
  begin
    if P = nil then
      Exit;
    Slash := Pos('/', Key);
    if Slash <> 0 then
    begin
      Head := Copy(Key, 1, Slash - 1);
      Tail := Copy(Key, Slash + 1, MaxInt)
    end
    else
    begin
      Head := Key;
      Tail := ''
    end;
    for I := 0 to P.Count - 1 do
    begin
      C := P.Children[I];
      if C.Name <> Head then
        Continue;
      if Tail <> '' then
        Gather(C, Tail)
      else
      begin
        if N = Length(OutNodes) then
          SetLength(OutNodes, N * 2 + 8);
        OutNodes[N] := C;
        Inc(N)
      end
    end
  end;

begin
  N := 0;
  OutNodes := nil;
  if Elements then
  begin
    Gather(S, 'ELEMENTS/ELEMENT');
    Gather(S, 'SUBITEMS/ELEMENT')
  end
  else
    Gather(S, Path);
  SetLength(OutNodes, N);
  Result := OutNodes;
end;

function ChildrenOf(S: TMfcNode): TNodeArray;
begin
  Result := Collect(S, '', True)
end;

function AsArray(B: TMfcBuffer; Depth: Integer): UTF8String;
begin
  if B.Size = 0 then
    Result := '[]'
  else
    Result := Cat8(['[' + #10, B.Bytes, #10, Spaces(Depth * 2), ']'])
end;

constructor TProjector.Create(S: TMfcNode; Show: Boolean; Resolver: TMfcRibbonAssetResolver);
begin
  inherited Create;
  FSrc := S;
  FBar := S.Find('RIBBON_BAR');
  FShow := Show;
  FResolver := Resolver;
  FRoutes := TDictionary<TMfcNode, UnicodeString>.Create;
  FAssetUses := TDictionary<UnicodeString, Integer>.Create;
  FById := TDictionary<UnicodeString, TMfcNode>.Create;
  FUsed := TDictionary<UnicodeString, Byte>.Create;
  FWarned := TDictionary<UnicodeString, Byte>.Create;
  FNodes := TMfcBuffer.Create(MfcMaxReport);
  FResources := TMfcBuffer.Create(MfcMaxReport);
  FNotices := TMfcBuffer.Create(MfcMaxReport);
  FLog := TMfcBuffer.Create(MfcMaxReport);
  FRoot := TMfcOut.Create('customUI');
  FRoot.Attrs.Put('xmlns', NS);
  FRibbon := FRoot.Append('ribbon');
  FTabs := FRibbon.Append('tabs');
  Scan(FSrc, True, False)
end;

destructor TProjector.Destroy;
begin
  FRoot.Free;
  FRoutes.Free;
  FAssetUses.Free;
  FById.Free;
  FUsed.Free;
  FWarned.Free;
  FNodes.Free;
  FResources.Free;
  FNotices.Free;
  FLog.Free;
  inherited
end;

procedure TProjector.Row(B: TMfcBuffer; const Fields: UTF8String; Depth: Integer);
var
  R: UTF8String;
begin
  R := Cat8([Spaces(Depth * 2), JObject(Fields, Depth)]);
  if B.Size <> 0 then
    R := Cat8([',' + #10, R]);
  if Length(R) > MfcMaxReport - FReportBytes then
    raise EMfcRibbonError.Create('Generated mapping report exceeds 64 MiB');
  Inc(FReportBytes, Length(R));
  B.Append(R);
end;

procedure TProjector.Warn(const Code: UTF8String; S: TMfcNode; const Detail: UnicodeString);
var
  A, Name, Number, Key: UnicodeString;
  J: UTF8String;
begin
  A := S.Location;
  Key := UTF8ToString(Code) + #0 + A + #0 + Detail;
  if FWarned.ContainsKey(Key) then
    Exit;
  if FWarnings >= 8192 then
    raise EMfcRibbonError.Create('Too many mapping notices (maximum 8192)');
  FWarned.Add(Key, 0);
  Inc(FWarnings);
  Name := S.Value('ID/NAME');
  Number := S.Value('ID/VALUE');
  J := '';
  JField(J, 'code', JsonQuote(UTF8ToString(Code)), 2);
  JField(J, 'at', JsonQuote(A), 2);
  JField(J, 'detail', JsonQuote(Detail), 2);
  if Name <> '' then
    JField(J, 'mfc_id_name', JsonQuote(Name), 2);
  if Number <> '' then
    JField(J, 'mfc_id_value', JsonQuote(Number), 2);
  Row(FNotices, J, 2);
  FLog.Append(Cat8([Code, ': ', UTF8Encode(A), ': ', UTF8Encode(Detail), #10]));
end;

procedure TProjector.Scan(S: TMfcNode; Index, InBar: Boolean);
var
  I, UsesCount: Integer;
  Cmd, Value, Typ: UnicodeString;
  J: UTF8String;
begin
  InBar := InBar or (S = FBar);
  if Index then
  begin
    if S.Name = 'ELEMENT' then
    begin
      Typ := S.Value('ELEMENT_NAME');
      if Any(Typ, ['Button', 'Button_Main_Panel', 'Button_Launch', 'Button_Check', 'Button_Radio', 'Edit', 'ComboBox', 'ComboBox_Font', 'FontComboBox', 'Slider', 'Button_LinkCtrl', 'Button_Color',
        'Button_Gallery', 'Button_Undo']) then
      begin
        Cmd := S.Value('ID/NAME');
        Value := S.Value('ID/VALUE');
        if (Cmd <> '') and not FById.ContainsKey('n:' + Cmd) then
          FById.Add('n:' + Cmd, S);
        if (Value <> '') and not FById.ContainsKey('v:' + Value) then
          FById.Add('v:' + Value, S)
      end
    end
  end
  else
  begin
    if Any(S.Name, ['IMAGE', 'IMAGE_SMALL', 'IMAGE_LARGE', 'IMAGE_HOT', 'IMAGE_HC']) then
    begin
      Cmd := S.Value('ID/NAME');
      Value := S.Value('ID/VALUE');
      if (Cmd <> '') or (Value <> '') then
      begin
        J := '';
        JField(J, 'source', JsonQuote(S.Location), 2);
        JField(J, 'mfc_id_name', JsonNullable(Cmd), 2);
        JField(J, 'mfc_id_value', JsonNullable(Value), 2);
        UsesCount := 0;
        if not MfcResourceKeyValid(Cmd, Value) then
        begin
          JField(J, 'resolution', JsonQuote('invalid-identifier'), 2);
          Warn('invalid-bitmap-ref', S, 'Native image identifier is not an opaque resource number/name; never interpreted as a file or URI')
        end
        else if FAssetUses.TryGetValue(S.Location, UsesCount) and (UsesCount > 0) then
          JField(J, 'resolution', JsonQuote('owner-supplied-uses'), 2)
        else
        begin
          JField(J, 'resolution', JsonQuote('unresolved'), 2);
          Warn('bitmap-resource', S, 'Resource ID is not artwork; no owner-supplied pixels exist for this reference')
        end;
        JField(J, 'supplied_uses', UTF8Encode(Num(UsesCount)), 2);
        Row(FResources, J, 2)
      end
    end;
    if (S.Name = 'RECENT_FILE_LIST') and IsTrue(S.Value('ENABLE')) then
      Warn('recent-files', S, 'Recent files are populated by the MFC application, not stored in the markup');
    if InBar and Any(S.Name, ['INDEX_SMALL', 'INDEX_LARGE']) and not Any(Strip(S.Text), ['', '-1']) then
      FImageIndex := True;
  end;
  for I := 0 to S.Count - 1 do
    Scan(S.Children[I], Index, InBar)
end;

function InputSourceFields(S: TMfcNode): UTF8String;
const
  Keys: array [0 .. 17] of UnicodeString = ('ELEMENT_NAME', 'EDIT_BOX', 'SPIN_BUTTONS', 'DROPDOWN_LIST', 'DROPDOWN_LIST_RESIZE', 'WIDTH', 'WIDTH_FLOATY', 'STYLE', 'VALUE', 'MIN', 'MAX', 'STEP',
    'FONT_TYPE', 'CHAR_SET', 'PITCH_AND_FAMILY', 'MAX_LENGTH', 'READ_ONLY', 'ALWAYS_LARGE');
var
  I: Integer;
  N: TMfcNode;
begin
  Result := '';
  for I := Low(Keys) to High(Keys) do
  begin
    N := S.Find(Keys[I]);
    if N <> nil then
      JField(Result, UTF8Encode(Keys[I]), JsonQuote(N.Text), 3);
  end;
  Result := JObject(Result, 3);
end;

function CollectionSourceFields(S: TMfcNode): UTF8String; forward;

function TProjector.Add(P: TMfcOut; const Kind, Id: UnicodeString; S: TMfcNode; const L: UnicodeString; const A: TMfcAttrs; const Role: UnicodeString; Origin, Context: TMfcNode): TMfcOut;
var
  I, Idx: Integer;
  Src, Name, Number, Img, X, Image, ResourceAt: UnicodeString;
  J: UTF8String;
begin
  if Kind = 'item' then
  begin
    Inc(FItems);
    if FItems > 4096 then
      raise EMfcRibbonError.Create('Generated dropdown items exceed Rune''s 4096-item limit')
  end
  else
  begin
    Inc(FControls);
    if FControls > 4096 then
      raise EMfcRibbonError.Create('Generated controls exceed Rune''s 4096-control limit')
  end;
  if (Length(Id) > 256) or FUsed.ContainsKey(Id) then
    raise EMfcRibbonError.Create('Generated ID collision/length overflow: ' + Id);
  FUsed.Add(Id, 0);
  Result := P.Append(Kind);
  Result.Attrs.Put('id', Id);
  Src := S.Location;
  if L <> '' then
    Result.Attrs.Put('label', SafeLabel(L, Src + ' label'));
  Result.Attrs.Merge(A);
  Name := S.Value('ID/NAME');
  Number := S.Value('ID/VALUE');
  Img := '';
  if (Role <> 'split-menu') and Any(Kind, ['button', 'toggleButton', 'menu', 'splitButton']) then
    for I := 0 to High(StandardNames) do
      if Name = StandardNames[I] then
      begin
        Img := StandardImages[I];
        Break
      end;
  J := '';
  JField(J, 'id', JsonQuote(Id), 2);
  JField(J, 'kind', JsonQuote(Kind), 2);
  JField(J, 'source', JsonQuote(Src), 2);
  JField(J, 'role', JsonQuote(First(Role, Kind)), 2);
  JField(J, 'mfc_id_name', JsonNullable(Name), 2);
  JField(J, 'mfc_id_value', JsonNullable(Number), 2);
  if (Role <> 'split-menu') and Any(Kind, ['button', 'toggleButton', 'menu', 'splitButton', 'dropDown']) and ResolveCommandImage(S, Id, Image, ResourceAt, Idx) then
  begin
    Result.Attrs.Put('imagePng', Image);
    JField(J, 'resolved_image_resource', JsonQuote(ResourceAt), 2);
    JField(J, 'resolved_image_index', Num8(Idx), 2)
  end
  else if Img <> '' then
  begin
    Result.Attrs.Put('imageMso', Img);
    JField(J, 'semantic_icon', JsonQuote(Img), 2)
  end;
  if (Result.Attrs.Get('onAction') <> '') or (Result.Attrs.Get('onChange') <> '') then
    if not FRoutes.ContainsKey(S) then
      FRoutes.Add(S, Id);
  X := S.Value('INDEX_SMALL');
  if not Any(X, ['', '-1']) then
    JField(J, 'mfc_index_small', JsonQuote(X), 2);
  X := S.Value('INDEX_LARGE');
  if not Any(X, ['', '-1']) then
    JField(J, 'mfc_index_large', JsonQuote(X), 2);
  if Origin <> nil then
  begin
    JField(J, 'occurrence_source', JsonQuote(Origin.Location), 2);
    JField(J, 'occurrence_mfc_id_name', JsonNullable(Origin.Value('ID/NAME')), 2);
    JField(J, 'occurrence_mfc_id_value', JsonNullable(Origin.Value('ID/VALUE')), 2)
  end;
  if Context <> nil then
  begin
    JField(J, 'context_source', JsonQuote(Context.Location), 2);
    JField(J, 'context_id_name', JsonNullable(Context.Value('ID/NAME')), 2);
    JField(J, 'context_id_value', JsonNullable(Context.Value('ID/VALUE')), 2);
    JField(J, 'context_label', JsonQuote(Context.Value('TEXT', Context.Value('NAME'))), 2)
  end;
  if Any(Kind, ['editBox', 'spinBox', 'comboBox', 'fontComboBox']) then
    JField(J, 'mfc_input', InputSourceFields(S), 2);
  if Kind = 'contextGroup' then
    JField(J, 'mfc_context_color', JsonNullable(S.Value('COLOR')), 2);
  if Any(Kind, ['colorPalette', 'gallery', 'undoList']) then
    JField(J, 'mfc_collection', CollectionSourceFields(S), 2);
  Row(FNodes, J, 2);
  for I := 0 to High(ControlKinds) do
    if Kind = ControlKinds[I] then
    begin
      Inc(FCount[I]);
      Exit
    end;
  raise EMfcRibbonError.Create('Internal: unexpected generated kind ' + Kind)
end;

function PyRepr(const S: UnicodeString): UnicodeString;
var
  I, J: Integer;
  Q, C: WideChar;
begin
  Q := '''';
  if (Pos('''', S) > 0) and (Pos('"', S) = 0) then
    Q := '"';
  SetLength(Result, 2 * Length(S) + 2);
  Result[1] := Q;
  J := 2;
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if (C = Q) or (C = '\') or (C = #9) or (C = #10) or (C = #13) then
    begin
      Result[J] := '\';
      Inc(J);
      case Ord(C) of
        9:
          C := 't';
        10:
          C := 'n';
        13:
          C := 'r'
      end
    end;
    Result[J] := C;
    Inc(J);
  end;
  Result[J] := Q;
  SetLength(Result, J)
end;

function TProjector.State(S: TMfcNode; Size, Interactive: Boolean): TMfcAttrs;
var
  K, Raw: UnicodeString;
  procedure Opt(const Fields, Attr: UnicodeString);
  var
    V, U: UnicodeString;
  begin
    V := S.Value(Fields);
    U := UpperAscii(V);
    if V = '' then
      Exit;
    if Any(U, ['TRUE', '1']) then
      Result.Put(Attr, 'true')
    else if Any(U, ['FALSE', '0']) then
      Result.Put(Attr, 'false')
    else
      Warn('invalid-state', S, Fields + '=' + PyRepr(V) + ' ignored')
  end;

begin
  Result := EmptyAttrs;
  Opt('ENABLED', 'enabled');
  Opt('VISIBLE', 'visible');
  Raw := S.Value('KEYS');
  if (Raw <> '') and not Interactive then
    Warn('passive-keytip', S, 'Passive label/progress has no keyboard action; MFC KEYS not bound')
  else if Raw <> '' then
  begin
    K := Keytip(Raw);
    if K <> '' then
      Result.Put('keytip', K)
    else
      Warn('unrepresentable-keytip', S, 'MFC KEYS is not a 1..3 character Rune keytip')
  end;
  if Size and IsTrue(S.Value('ALWAYS_LARGE')) then
    Result.Put('size', 'large')
end;

procedure TProjector.Command(S: TMfcNode; var A: TMfcAttrs; Route, Radio: Boolean);
var
  Id: UnicodeString;
begin
  Id := S.Value('ID/NAME', S.Value('ID/VALUE'));
  if Id <> '' then
  begin
    A.Put('tag', SafeLabel(Id, 'original command tag'));
    if Route then
      A.Put('onAction', 'MfcCommand')
  end
  else if Route then
  begin
    A.Put('enabled', 'false');
    Warn('unbound-command', S, 'No original command ID; displayed without an action')
  end;
  if Radio then
    Warn('projected-radio', S, 'Radio is projected to a toggle; the owner must enforce mutual exclusion')
end;

// MFC positions are signed 32-bit decimal. Reject malformed, out-of-range and
// off-lattice source data rather than importing a different command value.
function MfcRangeInt(S: TMfcNode; const Field: UnicodeString; Default: Integer): Integer;
var
  V: UnicodeString;
  I, D: Integer;
  N, Bound: Int64;
  Negative: Boolean;
  procedure Invalid;
  begin
    raise EMfcRibbonError.Create('Invalid signed 32-bit ' + Field + ' at ' + S.Location)
  end;

begin
  if S.Find(Field) = nil then
    Exit(Default);
  V := S.Value(Field);
  if V = '' then
    Invalid;
  I := 1;
  Negative := V[I] = '-';
  if Negative or (V[I] = '+') then
    Inc(I);
  if I > Length(V) then
    Invalid;
  Bound := High(Integer);
  if Negative then
    Inc(Bound);
  N := 0;
  while I <= Length(V) do
  begin
    if (V[I] < '0') or (V[I] > '9') then
      Invalid;
    D := Ord(V[I]) - Ord('0');
    // N never exceeds Int32 magnitude: even on arbitrarily long text, the
    // intermediate remains representable before the next digit is examined.
    N := N * 10 + D;
    if N > Bound then
      Invalid;
    Inc(I)
  end;
  if Negative then
    N := -N;
  Result := Integer(N)
end;

function MfcRangeBool(S: TMfcNode; const Field: UnicodeString): Boolean;
var
  V: UnicodeString;
begin
  if S.Find(Field) = nil then
    Exit(False);
  V := UpperAscii(S.Value(Field));
  if Any(V, ['TRUE', '1']) then
    Exit(True);
  if Any(V, ['FALSE', '0']) then
    Exit(False);
  raise EMfcRibbonError.Create('Invalid Boolean ' + Field + ' at ' + S.Location);
end;

function RawInputValue(S: TMfcNode; const Key: UnicodeString): UnicodeString;
var
  N: TMfcNode;
begin
  N := S.Find(Key);
  if N = nil then
    Exit('');
  if N.Count <> 0 then
    raise EMfcRibbonError.Create('Expected scalar ' + Key + ' at ' + N.Location);
  Result := N.Text; // Unlike Value(), do not strip the user's edit buffer.
end;

function InputTextScalars(const V, At: UnicodeString): Integer;
var
  I, C: Integer;
begin
  Result := 0;
  for I := 1 to Length(V) do
  begin
    C := Ord(V[I]);
    if (C < 32) or ((C >= 127) and (C <= 159)) or (C = $2028) or (C = $2029) then
      raise EMfcRibbonError.Create('Expected single-line input text at ' + At);
    // The XML reader has already rejected unpaired UTF-16 surrogates.
    if (C < $DC00) or (C > $DFFF) then
      Inc(Result);
  end;
  if Result > 4096 then
    raise EMfcRibbonError.Create('Edit text exceeds 4096 Unicode characters at ' + At);
end;

procedure TProjector.EmitInput(P: TMfcOut; S: TMfcNode; const Id, Typ: UnicodeString; Origin: TMfcNode);
var
  A, Choice, St: TMfcAttrs;
  D: TMfcOut;
  Arr: TNodeArray;
  It: TMfcNode;
  K, CaptionText, Tip, Detail, Initial, Raw, ItemId, MatchId, At: UnicodeString;
  Font, Combo, Editable, Spin, HasValue, HasPopup, Resizable, ReadOnlyMode, Selected: Boolean;
  Width, FloatWidth, LowV, HighV, Step, PosV, Limit, Count, I, Matches: Integer;
begin
  if P.Kind <> 'group' then
  begin
    Warn('unsupported-placement', S, Typ + ' needs a Ribbon group, not ' + P.Kind + '; no substitute command is executed');
    Exit
  end;
  At := S.Location;
  Font := Any(Typ, ['ComboBox_Font', 'FontComboBox']);
  Combo := Font or (Typ = 'ComboBox');
  Spin := MfcRangeBool(S, 'SPIN_BUTTONS');
  Arr := Collect(S, 'ITEMS/ITEM');
  if (Length(Arr) > 0) and (not Combo or Font) then
    raise EMfcRibbonError.Create('Cannot preserve static ITEMS in a plain edit, spin or system-font picker at ' + At);
  if Combo and Spin then
    Warn('native-input-hints', S, 'Combined MFC combo/spin is not a Rune control. The combo and its choices are retained; SPIN_BUTTONS is in the report');
  if Combo then
  begin
    if S.Find('EDIT_BOX') <> nil then
      Editable := MfcRangeBool(S, 'EDIT_BOX')
    else
    begin
      Editable := Font;
      Warn('unspecified-edit-mode', S, 'MFC EDIT_BOX is absent; the font picker is editable, an ordinary combo is selection-only');
    end;
    HasPopup := (S.Find('DROPDOWN_LIST') = nil) or MfcRangeBool(S, 'DROPDOWN_LIST');
    if not HasPopup then
    begin
      if not Editable or Font or (Length(Arr) <> 0) then
        raise EMfcRibbonError.Create('Cannot preserve DROPDOWN_LIST=FALSE with choices, a font picker or a noneditable input at ' + At);
      K := 'editBox';
      Warn('list-disabled', S, 'DROPDOWN_LIST=FALSE with no choices is projected as a real text editor without a popup');
    end
    else if Font then
    begin
      K := 'fontComboBox';
      if not Editable then
        Warn('native-input-hints', S, 'MFC noneditable font mode is not represented by the editable local font picker');
    end
    else
      K := 'comboBox'
  end
  else
  begin
    Editable := True;
    if Spin then
      K := 'spinBox'
    else
      K := 'editBox';
  end;
  A := State(S);
  Command(S, A, False);
  if A.Get('tag') <> '' then
    A.Put('onChange', 'MfcCommand')
  else
  begin
    A.Put('enabled', 'false');
    Warn('unbound-command', S, 'No original command ID; displayed without an action')
  end;
  CaptionText := Caption(S.Value('TEXT', S.Value('NAME')), '');
  if CaptionText = '' then
    A.Put('label', ''); // an absent native caption is not a displayed command number
  Tip := FoldSpace(S.Value('TOOLTIP'));
  Detail := FoldSpace(S.Value('DESCRIPTION'));
  if (Detail <> '') and (Detail <> Tip) then
  begin
    if Tip <> '' then
      Tip := Tip + ' - ';
    Tip := Tip + Detail
  end;
  if Tip <> '' then
    A.Put('tooltip', SafeLabel(Tip, At + ' tooltip'));
  Width := MfcRangeInt(S, 'WIDTH', 0);
  FloatWidth := MfcRangeInt(S, 'WIDTH_FLOATY', 0);
  Resizable := MfcRangeBool(S, 'DROPDOWN_LIST_RESIZE');
  ReadOnlyMode := MfcRangeBool(S, 'READ_ONLY');
  if (Width >= 24) and (Width <= 2048) then
    A.Put('width', Num(Width))
  else if Width <> 0 then
    Warn('input-width', S, 'Native WIDTH is outside the 24..2048 Rune width-hint range; uses intrinsic width');
  if (FloatWidth <> 0) or Resizable or not Any(S.Value('STYLE'), ['', '0']) or ReadOnlyMode then
    Warn('native-input-hints', S, 'Native floaty width, resizable popup, style or read-only flag is retained in nodes[].mfc_input; it is not implemented by the Rune control');
  if MfcRangeBool(S, 'ALWAYS_LARGE') then
    Warn('responsive-layout', S, 'Native ALWAYS_LARGE edit presentation is retained in nodes[].mfc_input; Rune uses the responsive width hint');
  if Font and ((S.Find('FONT_TYPE') <> nil) or (S.Find('CHAR_SET') <> nil) or (S.Find('PITCH_AND_FAMILY') <> nil)) then
    Warn('native-font-filter', S, 'Rune enumerates actual local font families; native FONT_TYPE, CHAR_SET and PITCH_AND_FAMILY filters are preserved in nodes[].mfc_input, not applied');
  HasValue := S.Find('VALUE') <> nil;
  Initial := RawInputValue(S, 'VALUE');
  if K = 'spinBox' then
  begin
    LowV := MfcRangeInt(S, 'MIN', 0);
    HighV := MfcRangeInt(S, 'MAX', 100);
    Step := MfcRangeInt(S, 'STEP', 1);
    PosV := MfcRangeInt(S, 'VALUE', LowV);
    if (LowV >= HighV) or (Step <= 0) or (PosV < LowV) or (PosV > HighV) then
      raise EMfcRibbonError.Create('Inconsistent spin MIN/MAX/STEP/VALUE at ' + At);
    if (PosV <> HighV) and ((Int64(PosV) - Int64(LowV)) mod Step <> 0) then
      raise EMfcRibbonError.Create('Spin VALUE is not on its STEP lattice at ' + At);
    if (S.Find('MIN') = nil) or (S.Find('MAX') = nil) then
      Warn('default-spin-range', S, 'Missing MFC bound uses the documented Rune default range; no original bound is inferred');
    A.Put('min', Num(LowV));
    A.Put('max', Num(HighV));
    A.Put('step', Num(Step));
    A.Put('value', Num(PosV));
    Add(P, K, Id, S, CaptionText, A, '', Origin);
    Exit
  end;
  Count := InputTextScalars(Initial, At + ' VALUE');
  if K = 'comboBox' then
  begin
    if Editable then
      A.Put('editable', 'true')
    else
      A.Put('editable', 'false')
  end;
  if K = 'fontComboBox' then
  begin
    // Markup supplies a requested family, never an invented installation or fake static item.
    if HasValue then
      A.Put('text', Initial)
  end
  else if (K = 'editBox') and HasValue then
    A.Put('text', Initial);
  D := Add(P, K, Id, S, CaptionText, A, '', Origin);
  Matches := 0;
  MatchId := '';
  for I := 0 to High(Arr) do
  begin
    It := Arr[I];
    if It.Find('TEXT') <> nil then
      Raw := RawInputValue(It, 'TEXT')
    else if It.Find('LABEL') <> nil then
      Raw := RawInputValue(It, 'LABEL')
    else
      Raw := It.Text;
    if Raw = '' then
      raise EMfcRibbonError.Create('Combo item has no representable text at ' + It.Location);
    Choice := EmptyAttrs;
    St := State(It);
    if St.Get('enabled') <> '' then
      Choice.Put('enabled', St.Get('enabled'));
    if St.Get('visible') <> '' then
      Choice.Put('visible', St.Get('visible'));
    Limit := InputTextScalars(Raw, It.Location);
    if Limit > Count then
      Count := Limit;
    ItemId := Id + '_i' + Num(I + 1);
    Add(D, 'item', ItemId, It, Raw, Choice, '', Origin);
    if HasValue and (Raw = Initial) and (Choice.Get('enabled') <> 'false') and (Choice.Get('visible') <> 'false') then
    begin
      Inc(Matches);
      MatchId := ItemId
    end
  end;
  if K = 'comboBox' then
  begin
    if Length(Arr) = 0 then
      Warn('runtime-items', S, 'No static items in the resource; the owner can supply the actual choices with SetItems');
    Selected := HasValue and (Matches = 1);
    if Selected then
      D.Attrs.Put('selectedId', MatchId)
    else if HasValue then
    begin
      if Editable then
        D.Attrs.Put('text', Initial);
      if (Matches > 1) or (not Editable and (Initial <> '')) then
        Warn('unresolved-selection', S, 'VALUE has no unique enabled visible static choice; no item ID was inferred (source retained in report)');
    end
  end;
  if S.Find('MAX_LENGTH') <> nil then
  begin
    Limit := MfcRangeInt(S, 'MAX_LENGTH', 256);
    if (Limit < 1) or (Limit > 4096) or (Limit < Count) then
      raise EMfcRibbonError.Create('Inconsistent MAX_LENGTH for input text/choices at ' + At);
    D.Attrs.Put('maxLength', Num(Limit));
  end
  else if Count > 256 then
    D.Attrs.Put('maxLength', '4096');
end;

// Native control values are source data, not UI defaults: never infer a palette,
// a Gallery tile count or an undo history from a bitmap resource ID.
function NativeParts(const Raw, At: UnicodeString; N, Bound: Integer; var Values: array of Integer): Boolean;
var
  I, J, K, V: Integer;
  P: UnicodeString;
begin
  Result := False;
  P := Strip(Raw);
  I := 1;
  for J := 0 to N - 1 do
  begin
    while (I <= Length(P)) and White(P[I]) do
      Inc(I);
    K := I;
    V := 0;
    while (I <= Length(P)) and (P[I] >= '0') and (P[I] <= '9') do
    begin
      V := V * 10 + Ord(P[I]) - 48;
      if V > Bound then
        Exit;
      Inc(I)
    end;
    if I = K then
      Exit;
    Values[J] := V;
    while (I <= Length(P)) and White(P[I]) do
      Inc(I);
    if J < N - 1 then
    begin
      if (I > Length(P)) or (P[I] <> ',') then
        Exit;
      Inc(I)
    end
  end;
  Result := I > Length(P)
end;

function NativeColor(const Raw, At: UnicodeString): UnicodeString;
var
  V: array [0 .. 2] of Integer;
begin
  if not NativeParts(Raw, At, 3, 255, V) then
    raise EMfcRibbonError.Create('Expected decimal R,G,B with channels 0..255 at ' + At);
  Result := '#' + UnicodeString(IntToHex(V[0], 2)) + UnicodeString(IntToHex(V[1], 2)) + UnicodeString(IntToHex(V[2], 2))
end;

function TextOn(B: Boolean): UnicodeString;
begin
  if B then
    Result := 'true'
  else
    Result := 'false'
end;

function ScalarFields(S: TMfcNode; Depth: Integer): UTF8String;
var
  I: Integer;
  C: TMfcNode;
begin
  Result := '';
  if S <> nil then
    for I := 0 to S.Count - 1 do
    begin
      C := S.Children[I];
      if (C.Count = 0) and (C.Name <> 'ELEMENTS') and (C.Name <> 'SUBITEMS') then
        JField(Result, UTF8Encode(C.Name), JsonQuote(C.Text), Depth)
    end;
  Result := JObject(Result, Depth)
end;

function CollectionSourceFields(S: TMfcNode): UTF8String;
const
  Scalars: array [0 .. 12] of UnicodeString = ('ELEMENT_NAME', 'DEFAULT_COMMAND', 'BUTTON_MODE', 'MENU_RESIZE', 'MENU_RESIZE_VERTICAL', 'ICONS_IN_ROW', 'SIZE_ICON', 'COLOR', 'SIMPLE_LOOK',
    'PALETTE_TOP', 'ALWAYS_LARGE', 'INDEX_SMALL', 'INDEX_LARGE');
var
  I: Integer;
  N: TMfcNode;
begin
  Result := '';
  for I := 0 to High(Scalars) do
  begin
    N := S.Find(Scalars[I]);
    if N <> nil then
      JField(Result, UTF8Encode(N.Name), JsonQuote(N.Text), 3)
  end;
  N := S.Find('AUTOMATIC_BTN');
  if N <> nil then
    JField(Result, 'AUTOMATIC_BTN', ScalarFields(N, 4), 3);
  N := S.Find('OTHER_BTN');
  if N <> nil then
    JField(Result, 'OTHER_BTN', ScalarFields(N, 4), 3);
  N := S.Find('IMAGE/ID');
  if N <> nil then
    JField(Result, 'IMAGE_ID', ScalarFields(N, 4), 3);
  Result := JObject(Result, 3)
end;

function TProjector.AssetRequest(S, Resource: TMfcNode; const Id: UnicodeString; Use: TMfcRibbonAssetUse; Index, W, H: Integer; out Assets: TMfcRibbonAssets): Boolean;
var
  Req: TMfcRibbonAssetRequest;
begin
  Assets := nil;
  Result := False;
  if (not Assigned(FResolver)) or (Resource = nil) then
    Exit;
  Req.ResourceName := Resource.Value('ID/NAME');
  Req.ResourceValue := Resource.Value('ID/VALUE');
  if not MfcResourceKeyValid(Req.ResourceName, Req.ResourceValue) then
    Exit;
  Req.SourceSHA256 := FSourceSHA;
  Req.Occurrence := S.Location;
  Req.ResourcePath := Resource.Location;
  Req.ControlId := Id;
  Req.Use := Use;
  Req.Index := Index;
  Req.CellWidth := W;
  Req.CellHeight := H;
  try
    Result := FResolver(Req, Assets)
  except
    on E: EOutOfMemory do
      raise;
    on E: Exception do
      raise EMfcRibbonError.Create('Owner image resolver failed at ' + S.Location + ': ' + UnicodeString(E.Message))
  end;
  if not Result then
  begin
    Assets := nil;
    Exit
  end;
  if (Length(Assets) = 0) or (Length(Assets) > 128) then
    raise EMfcRibbonError.Create('Explicit owner result requires 1..128 actual tiles at ' + S.Location)
end;

function TProjector.ResolveCommandImage(S: TMfcNode; const Id: UnicodeString; out Image, ResourceAt: UnicodeString; out Index: Integer): Boolean;
var
  C, Res: TMfcNode;
  A: TMfcRibbonAssets;
  I, Used: Integer;
  Big: Boolean;
  Use: TMfcRibbonAssetUse;
  Field: UnicodeString;
begin
  Result := False;
  Image := '';
  ResourceAt := '';
  Index := -1;
  if not Assigned(FResolver) then
    Exit;
  Big := IsTrue(S.Value('ALWAYS_LARGE'));
  for I := 0 to 1 do
  begin
    if Big then
    begin
      Use := mrauLargeCommand;
      Field := 'INDEX_LARGE'
    end
    else
    begin
      Use := mrauSmallCommand;
      Field := 'INDEX_SMALL'
    end;
    Index := MfcRangeInt(S, Field, -1);
    Res := nil;
    if Index >= 0 then
    begin
      C := S.Parent;
      while C <> nil do
      begin
        if (C.Name = 'ELEMENT') and (C.Value('ELEMENT_NAME') = 'Group') and (C.Find('IMAGE/ID') <> nil) then
        begin
          Res := C.Find('IMAGE');
          Break
        end;
        if Any(C.Name, ['CATEGORY', 'CATEGORY_MAIN']) then
        begin
          if Big then
            Res := C.Find('IMAGE_LARGE')
          else
            Res := C.Find('IMAGE_SMALL');
          Break
        end;
        if C = FBar then
        begin
          Res := C.Find('IMAGE');
          Break
        end;
        C := C.Parent
      end;
      if AssetRequest(S, Res, Id, Use, Index, 0, 0, A) then
      begin
        if Length(A) <> 1 then
          raise EMfcRibbonError.Create('A command requires exactly one PNG at ' + S.Location);
        Image := MfcPngHex(A[0].Png, FAssetBudget);
        ResourceAt := Res.Location;
        if not FAssetUses.TryGetValue(ResourceAt, Used) then
          Used := 0;
        FAssetUses.AddOrSetValue(ResourceAt, Used + 1);
        Exit(True)
      end
    end;
    Big := not Big
  end
end;

procedure TProjector.AppendGalleryAssets(D: TMfcOut; S, Resource: TMfcNode; const Id: UnicodeString; W, H: Integer);
var
  A: TMfcRibbonAssets;
  X: TMfcAttrs;
  I, Prev: Integer;
  ItemId, LastGroup, LastCaption: UnicodeString;
  Group: TMfcOut;
begin
  if not AssetRequest(S, Resource, Id, mrauGalleryTiles, -1, W, H, A) then
  begin
    Warn('owner-gallery-items', S, 'No authored tile identities/labels and no owner-supplied tiles; the real gallery is empty until populated');
    Exit
  end;
  LastGroup := '';
  LastCaption := '';
  Group := D;
  for I := 0 to High(A) do
  begin
    if (A[I].GroupKey = '') <> (A[I].GroupCaption = '') then
      raise EMfcRibbonError.Create('Owner tile group needs both key and caption at ' + S.Location);
    if A[I].GroupKey <> LastGroup then
    begin
      LastGroup := A[I].GroupKey;
      LastCaption := A[I].GroupCaption;
      Group := D;
      if LastGroup <> '' then
      begin
        if not MfcTileKeyValid(LastGroup) or (Strip(LastCaption) = '') then
          raise EMfcRibbonError.Create('Invalid owner gallery group at ' + S.Location);
        Group := Add(D, 'itemGroup', Id + '_ag_' + LastGroup, S, LastCaption, EmptyAttrs, 'owner-supplied-group')
      end
    end
    else if LastCaption <> A[I].GroupCaption then
      raise EMfcRibbonError.Create('Changing owner gallery group caption at ' + S.Location);
    if not MfcTileKeyValid(A[I].Key) or (Strip(A[I].Caption) = '') then
      raise EMfcRibbonError.Create('Explicit gallery tile needs a stable key and nonempty label at ' + S.Location);
    ItemId := Id + '_asset_' + A[I].Key;
    X := EmptyAttrs;
    X.Put('imagePng', MfcPngHex(A[I].Png, FAssetBudget));
    if A[I].Tag <> '' then
      X.Put('tag', SafeLabel(A[I].Tag, 'owner gallery tag'));
    Add(Group, 'item', ItemId, S, A[I].Caption, X, 'owner-supplied-tile')
  end;
  if not FAssetUses.TryGetValue(Resource.Location, Prev) then
    Prev := 0;
  FAssetUses.AddOrSetValue(Resource.Location, Prev + Length(A));
end;

procedure TProjector.EmitCollection(P: TMfcOut; S: TMfcNode; const Id, L, Typ: UnicodeString; Origin: TMfcNode);
var
  K, Name, Number, Txt, Tip, Detail: UnicodeString;
  A: TMfcAttrs;
  D: TMfcOut;
  Auto, Other, Resource: TMfcNode;
  Kids: TNodeArray;
  I, Cols: Integer;
  HW: array [0 .. 1] of Integer;
  Resize, Vertical: Boolean;
begin
  if not Any(P.Kind, ['group', 'page']) then
  begin
    Warn('unsupported-placement', S, Typ + ' needs a Ribbon group or backstage page; no substitute command is executed');
    Exit
  end;
  if Typ = 'Button_Color' then
    K := 'colorPalette'
  else if Typ = 'Button_Gallery' then
    K := 'gallery'
  else
    K := 'undoList';
  A := State(S, True);
  Command(S, A, True);
  if A.Get('onAction') <> '' then
    A.Put('onPreview', 'MfcPreview'); // adapter route; no native callback code is executed
  if S.Find('DEFAULT_COMMAND') <> nil then
    A.Put('defaultCommand', TextOn(MfcRangeBool(S, 'DEFAULT_COMMAND')));
  Tip := FoldSpace(S.Value('TOOLTIP'));
  Detail := FoldSpace(S.Value('DESCRIPTION'));
  if (Detail <> '') and (Detail <> Tip) then
  begin
    if Tip <> '' then
      Tip := Tip + ' - ';
    Tip := Tip + Detail
  end;
  if Tip <> '' then
    A.Put('tooltip', SafeLabel(Tip, S.Location + ' tooltip'));
  if S.Find('BUTTON_MODE') <> nil then
    A.Put('inline', TextOn(not MfcRangeBool(S, 'BUTTON_MODE')));
  Resize := MfcRangeBool(S, 'MENU_RESIZE');
  Vertical := MfcRangeBool(S, 'MENU_RESIZE_VERTICAL');
  if Vertical and not Resize then
    raise EMfcRibbonError.Create('Vertical menu resize without MENU_RESIZE at ' + S.Location);
  if Resize then
  begin
    if Vertical then
      A.Put('menuResize', 'vertical')
    else
      A.Put('menuResize', 'both')
  end
  else
    A.Put('menuResize', 'none');
  Cols := MfcRangeInt(S, 'ICONS_IN_ROW', -1);
  if (Cols < -1) or (Cols > 64) then
    raise EMfcRibbonError.Create('Unsupported ICONS_IN_ROW bound at ' + S.Location);
  if Cols < 0 then
    Cols := 0;
  A.Put('columns', Num(Cols));
  HW[0] := 0;
  HW[1] := 0;
  if S.Find('SIZE_ICON') <> nil then
  begin
    if not NativeParts(S.Value('SIZE_ICON'), S.Location, 2, 512, HW) or ((HW[0] = 0) <> (HW[1] = 0)) then
      raise EMfcRibbonError.Create('Invalid SIZE_ICON pair at ' + S.Location);
    if HW[0] > 0 then
    begin
      A.Put('itemWidth', Num(HW[0]));
      A.Put('itemHeight', Num(HW[1]))
    end
  end;
  Resource := S.Find('IMAGE');
  if Resource <> nil then
  begin
    Name := Resource.Value('ID/NAME');
    Number := Resource.Value('ID/VALUE');
    if MfcResourceKeyValid(Name, Number) then
      A.Put('resourceRef', First(Number, Name))
  end;
  if K = 'colorPalette' then
  begin
    if S.Find('COLOR') <> nil then
      A.Put('color', NativeColor(S.Value('COLOR'), S.Location));
    if S.Find('SIMPLE_LOOK') <> nil then
      A.Put('simpleLook', TextOn(MfcRangeBool(S, 'SIMPLE_LOOK')));
    Auto := S.Find('AUTOMATIC_BTN');
    Other := S.Find('OTHER_BTN');
    if (Auto <> nil) and (Auto.Value('LABEL') <> '') then
    begin
      A.Put('automaticLabel', SafeLabel(Caption(Auto.Value('LABEL'), ''), Auto.Location));
      if Auto.Find('COLOR') <> nil then
        A.Put('automaticColor', NativeColor(Auto.Value('COLOR'), Auto.Location));
      Txt := Auto.Value('TOOLTIP');
      if Txt <> '' then
        A.Put('automaticTooltip', SafeLabel(FoldSpace(Txt), Auto.Location));
      if Auto.Find('PALETTE_TOP') <> nil then
        A.Put('automaticTop', TextOn(MfcRangeBool(Auto, 'PALETTE_TOP')));
      if Auto.Find('BORDER') <> nil then
        A.Put('automaticBorder', TextOn(MfcRangeBool(Auto, 'BORDER')))
    end;
    if (Other <> nil) and (Other.Value('LABEL') <> '') then
    begin
      A.Put('otherLabel', SafeLabel(Caption(Other.Value('LABEL'), ''), Other.Location));
      Txt := Other.Value('TOOLTIP');
      if Txt <> '' then
        A.Put('otherTooltip', SafeLabel(FoldSpace(Txt), Other.Location))
    end
  end;
  D := Add(P, K, Id, S, L, A, '', Origin);
  if K = 'gallery' then
    AppendGalleryAssets(D, S, Resource, Id, HW[0], HW[1])
  else if K = 'undoList' then
    Warn('owner-undo-history', S, 'The application owns the undo history; the imported list starts empty')
  else
    Warn('owner-color-palette', S, 'The resource supplies a current color and optional commands, not a list of named swatches; the owner may supply it');
  if (S.Find('GROUPS') <> nil) or (S.Find('ITEMS') <> nil) or (S.Find('COLORS') <> nil) or (S.Find('HISTORY') <> nil) then
    Warn('collection-native-data', S, 'Unrecognized standalone native item/group data is not interpreted; provide verified owner entries');
  Kids := ChildrenOf(S);
  for I := 0 to High(Kids) do
    if (K = 'gallery') and (Kids[I].Value('ELEMENT_NAME') = 'Button') then
      Emit(D, Kids[I], Id + '_e' + Num(I + 1), Origin)
    else
    begin
      Warn('collection-child-placement', Kids[I], 'Additional source command moved beside the collection, not treated as a selectable tile');
      Emit(P, Kids[I], Id + '_e' + Num(I + 1), Origin)
    end
end;

procedure TProjector.EmitValue(P: TMfcOut; S: TMfcNode; const Id, L, Typ: UnicodeString; Origin: TMfcNode);
var
  A: TMfcAttrs;
  K, Tip, Detail, Target, LabelText: UnicodeString;
  LowV, HighV, PosV, Step: Integer;
begin
  if (Typ = 'Slider') or (Typ = 'Progress') then
  begin
    if P.Kind <> 'group' then
    begin
      Warn('unsupported-placement', S, Typ + ' is supported in a Ribbon group, not ' + P.Kind + '; no substitute command is executed');
      Exit
    end
  end;
  A := State(S, False, (Typ = 'Slider') or (Typ = 'Button_LinkCtrl'));
  Command(S, A, (Typ = 'Slider') or (Typ = 'Button_LinkCtrl'));
  Tip := FoldSpace(S.Value('TOOLTIP'));
  Detail := FoldSpace(S.Value('DESCRIPTION'));
  if (Detail <> '') and (Detail <> Tip) then
  begin
    if Tip <> '' then
      Tip := Tip + ' - ';
    Tip := Tip + Detail
  end;
  if Tip <> '' then
    A.Put('tooltip', SafeLabel(Tip, S.Location + ' tooltip'));
  LabelText := L;
  if Typ = 'Label' then
  begin
    K := 'label';
    if IsTrue(S.Value('ALWAYS_LARGE')) then
      Warn('responsive-layout', S, 'MFC large/multiline label uses the available Rune layout, not its fixed pixel size')
  end
  else if Typ = 'Button_LinkCtrl' then
  begin
    K := 'hyperlink';
    Target := S.Value('LINK');
    if Target = '' then
      raise EMfcRibbonError.Create('Missing hyperlink LINK at ' + S.Location);
    A.Put('href', SafeLabel(Target, S.Location + ' hyperlink target'));
  end
  else
  begin
    LowV := MfcRangeInt(S, 'MIN', 0);
    HighV := MfcRangeInt(S, 'MAX', 100);
    PosV := MfcRangeInt(S, 'POS', LowV);
    if (LowV >= HighV) or (PosV < LowV) or (PosV > HighV) then
      raise EMfcRibbonError.Create('Inconsistent ' + Typ + ' MIN/MAX/POS at ' + S.Location);
    A.Put('min', Num(LowV));
    A.Put('max', Num(HighV));
    A.Put('value', Num(PosV));
    if Typ = 'Slider' then
    begin
      K := 'slider';
      Step := MfcRangeInt(S, 'STEP', 1);
      if Step <= 0 then
        raise EMfcRibbonError.Create('Nonpositive Slider STEP at ' + S.Location);
      if (PosV <> HighV) and (((Int64(PosV) - Int64(LowV)) mod Step) <> 0) then
        raise EMfcRibbonError.Create('Slider POS is not on its STEP lattice at ' + S.Location);
      A.Put('step', Num(Step));
      if MfcRangeBool(S, 'ZOOM_BUTTONS') then
        A.Put('zoomButtons', 'true')
      else
        A.Put('zoomButtons', 'false');
      if A.Get('onAction') <> '' then
        A.Put('onPreview', 'MfcPreview');
      if not Any(S.Value('STYLE'), ['', '0']) then
        Warn('unsupported-style', S, 'MFC native slider STYLE is not reproduced');
    end
    else
    begin
      K := 'progress';
      if MfcRangeBool(S, 'INFINITE') then
        A.Put('indeterminate', 'true')
      else
        A.Put('indeterminate', 'false')
    end;
    // Unlabelled MFC ranges already have a separate neighbouring label. Give the
    // accessible fallback a control kind rather than showing a raw numeric command.
    if (S.Value('TEXT') = '') and (S.Value('NAME') = '') then
      LabelText := Typ;
    if (S.Find('WIDTH') <> nil) or (S.Find('HEIGHT') <> nil) then
      Warn('responsive-layout', S, 'MFC WIDTH/HEIGHT are native layout hints; Rune uses responsive control metrics');
  end;
  Add(P, K, Id, S, LabelText, A, '', Origin);
end;

procedure TProjector.Emit(P: TMfcOut; S: TMfcNode; const Id: UnicodeString; Origin: TMfcNode);
var
  T, L, Name, Number, Kind, V, Arrow: UnicodeString;
  Kids: TNodeArray;
  A, Primary, MA: TMfcAttrs;
  M, Split, N: TMfcOut;
  I, Start: Integer;
  procedure Pressed(var X: TMfcAttrs);
  begin
    if (Kind = 'toggleButton') and IsTrue(S.Value('CHECKED')) then
      X.Put('pressed', 'true')
  end;
  procedure AddKids(Target: TMfcOut);
  var
    J: Integer;
  begin
    for J := 0 to High(Kids) do
      Emit(Target, Kids[J], Id + '_e' + Num(J + 1), Origin)
  end;

begin
  // A QAT reference may point repeatedly to a large tree whose unsupported
  // descendants emit no controls. The generated control limit alone cannot bound that work.
  Inc(FExpansionSteps);
  if FExpansionSteps > 160000 then
    raise EMfcRibbonError.Create('MFC occurrence expansion exceeds 160000 steps');
  T := S.Value('ELEMENT_NAME');
  Kids := ChildrenOf(S);
  Name := S.Value('ID/NAME');
  Number := S.Value('ID/VALUE');
  L := Caption(S.Value('TEXT', S.Value('NAME')), First(Name, First(Number, First(T, 'Unnamed'))));
  if T = 'Group' then
  begin
    Warn('flattened-group', S, 'MFC element group is flattened into its parent, preserving order');
    if Any(UpperAscii(S.Value('VISIBLE', 'TRUE')), ['FALSE', '0']) or Any(UpperAscii(S.Value('ENABLED', 'TRUE')), ['FALSE', '0']) then
      Warn('group-state', S, 'Group-level visibility/enabled state is inherited by the flattened children');
    A := State(S);
    Start := P.Count;
    AddKids(P);
    for I := Start to P.Count - 1 do
    begin
      N := P[I];
      if A.Get('visible') = 'false' then
        N.Attrs.Put('visible', 'false');
      if (A.Get('enabled') = 'false') and not Any(N.Kind, ['separator', 'menuSeparator']) then
        N.Attrs.Put('enabled', 'false')
    end;
    Exit
  end;
  if T = 'Separator' then
  begin
    if P.Kind = 'menu' then
      Kind := 'menuSeparator'
    else
      Kind := 'separator';
    Add(P, Kind, Id, S, '', State(S), '', Origin);
    Exit
  end;
  if Any(T, ['Button_Color', 'Button_Gallery', 'Button_Undo']) then
  begin
    EmitCollection(P, S, Id, L, T, Origin);
    Exit
  end;
  if Any(T, ['Edit', 'ComboBox', 'ComboBox_Font', 'FontComboBox']) then
  begin
    EmitInput(P, S, Id, T, Origin);
    if Length(Kids) > 0 then
    begin
      Warn('preserved-children', S, 'Children of an input are projected alongside the field; it cannot contain a control subtree');
      AddKids(P)
    end;
    Exit
  end;
  if Any(T, ['Label', 'Slider', 'Progress', 'Button_LinkCtrl']) then
  begin
    EmitValue(P, S, Id, L, T, Origin);
    if Length(Kids) > 0 then
    begin
      Warn('preserved-children', S, 'Children of a passive/value/link widget are projected alongside the leaf; it cannot contain a subtree');
      AddKids(P)
    end;
    Exit
  end;
  if not Any(T, ['Button', 'Button_Main_Panel', 'Button_Launch', 'Button_Check', 'Button_Radio']) then
  begin
    Warn('unsupported-control', S, First(T, '(missing ELEMENT_NAME)') + ' widget is not implemented; no substitute command is executed');
    if Length(Kids) > 0 then
    begin
      Warn('preserved-children', S, 'Children of an unsupported widget are preserved in an ordinary menu');
      A := State(S);
      Command(S, A, False);
      M := Add(P, 'menu', Id, S, L, A, '', Origin);
      AddKids(M)
    end;
    Exit
  end;
  if Any(T, ['Button_Check', 'Button_Radio']) then
    Kind := 'toggleButton'
  else
    Kind := 'button';
  A := State(S, True);
  if Length(Kids) > 0 then
  begin
    V := UpperAscii(S.Value('DEFAULT_COMMAND', 'TRUE'));
    if not Any(V, ['TRUE', 'FALSE', '0', '1']) then
      raise EMfcRibbonError.Create('Invalid DEFAULT_COMMAND at ' + S.Location);
    if ((Name <> '') or (Number <> '')) and IsTrue(V) then
    begin
      Command(S, A, False);
      Split := Add(P, 'splitButton', Id, S, L, A, '', Origin);
      Primary := EmptyAttrs;
      Command(S, Primary, True, T = 'Button_Radio');
      Pressed(Primary);
      Add(Split, Kind, Id + '_action', S, L, Primary, 'split-command', Origin);
      MA := EmptyAttrs;
      Arrow := Keytip(S.Value('MENU_KEYS'));
      if Arrow <> '' then
        MA.Put('keytip', Arrow);
      M := Add(Split, 'menu', Id + '_menu', S, L, MA, 'split-menu', Origin)
    end
    else
    begin
      Command(S, A, False);
      M := Add(P, 'menu', Id, S, L, A, '', Origin)
    end;
    AddKids(M);
    Exit
  end;
  Command(S, A, True, T = 'Button_Radio');
  Pressed(A);
  Add(P, Kind, Id, S, L, A, '', Origin);
end;

procedure TProjector.Category(Pages: TMfcOut; S: TMfcNode; const Id: UnicodeString; Context: TMfcNode);
const
  Launchers: array [0 .. 1] of UnicodeString = ('LAUNCH_BUTTON', 'BUTTON_LAUNCH');
const
  LowerLaunchers: array [0 .. 1] of UnicodeString = ('launch_button', 'button_launch');
var
  L, Role, Gid: UnicodeString;
  A: TMfcAttrs;
  Tab, G: TMfcOut;
  Panels, Kids, Launch: TNodeArray;
  P, N: TMfcNode;
  I, J, K, H: Integer;
begin
  Inc(FCategories);
  L := Caption(S.Value('NAME', S.Value('TEXT')), 'Tab ' + Num(FCategories));
  Role := 'category';
  if Context <> nil then
    Role := 'context-category';
  A := State(S);
  Tab := Add(Pages, 'tab', Id, S, L, A, Role, nil, Context);
  Panels := Collect(S, 'PANELS/PANEL');
  for I := 0 to High(Panels) do
  begin
    P := Panels[I];
    Inc(FPanels);
    Gid := Id + '_p' + Num(I + 1);
    G := Add(Tab, 'group', Gid, P, Caption(P.Value('NAME'), 'Panel ' + Num(I + 1)), State(P), 'panel');
    Kids := ChildrenOf(P);
    for J := 0 to High(Kids) do
      Emit(G, Kids[J], Gid + '_e' + Num(J + 1));
    for K := 0 to High(Launchers) do
    begin
      Launch := Collect(P, Launchers[K]);
      for H := 0 to High(Launch) do
      begin
        N := Launch[H].Find('ELEMENT');
        if N = nil then
          N := Launch[H];
        if (N.Value('ID/NAME') <> '') or (N.Value('ID/VALUE') <> '') then
        begin
          Warn('panel-launcher', Launch[H], 'Dialog launcher is shown as an ordinary command');
          Emit(G, N, Gid + '_' + LowerLaunchers[K] + Num(H + 1))
        end
      end
    end;
    if G.Count = 0 then
      Warn('empty-panel', P, 'No supported visible widget was projected; this panel has no executable replacement')
  end;
  Kids := ChildrenOf(S);
  if Length(Kids) > 0 then
  begin
    Warn('category-hidden', S, 'Category-level hidden/customization commands are kept in a hidden group, not promoted to visible commands');
    A := EmptyAttrs;
    A.Put('visible', 'false');
    G := Add(Tab, 'group', Id + '_hidden', S, 'Additional commands', A, 'hidden-category-commands');
    for I := 0 to High(Kids) do
      Emit(G, Kids[I], Id + '_h' + Num(I + 1))
  end
end;

procedure TProjector.ProjectTabStrip(Te: TMfcNode);
var
  Commands: TNodeArray;
  T, G: TMfcOut;
  I: Integer;
begin
  Commands := ChildrenOf(Te);
  if Length(Commands) = 0 then
    Exit;
  Warn('tab-elements-as-group', Te, 'Tab-row controls are projected to an ordinary group');
  // Only tab-row commands remain on this compatibility tab. File and QAT are real surfaces.
  T := Add(FTabs, 'tab', 'mfc_aux', FBar, 'Application', EmptyAttrs, 'projected-auxiliary-tab');
  G := Add(T, 'group', 'mfc_aux_tabs', Te, 'Tab commands', EmptyAttrs, 'tab-elements');
  for I := 0 to High(Commands) do
    Emit(G, Commands[I], 'mfc_aux_t' + Num(I + 1))
end;

procedure TProjector.ProjectBackstage(Main: TMfcNode);
var
  Items: TNodeArray;
  A: TMfcAttrs;
  R, B: TMfcNode;
  Surface, Page: TMfcOut;
  I, W: Integer;
  L, T: UnicodeString;
begin
  if Main = nil then
    Exit;
  L := Caption(Main.Value('NAME'), 'File');
  B := FBar.Find('BUTTON_MAIN');
  if B = nil then
    A := EmptyAttrs
  else
  begin
    A := State(B);
    T := FoldSpace(B.Value('TOOLTIP'));
    if T <> '' then
      A.Put('tooltip', SafeLabel(T, B.Location));
  end;
  Surface := Add(FRibbon, 'backstage', 'mfc_aux_file', Main, L, A, 'application-menu');
  A := EmptyAttrs;
  R := Main.Find('RECENT_FILE_LIST');
  if R <> nil then
  begin
    A.Put('recent', TextOn(MfcRangeBool(R, 'ENABLE')));
    T := Caption(R.Value('LABEL'), '');
    if T <> '' then
      A.Put('recentLabel', SafeLabel(T, R.Location));
    W := MfcRangeInt(R, 'WIDTH', 0);
    if (W < 0) or (W > 2048) then
      raise EMfcRibbonError.Create('Recent files WIDTH outside 1..2048 at ' + R.Location);
    if W > 0 then
      A.Put('recentWidth', Num(W))
  end;
  Page := Add(Surface, 'page', 'mfc_aux_file_page', Main, L, A, 'application-page');
  Items := ChildrenOf(Main);
  for I := 0 to High(Items) do
    Emit(Page, Items[I], 'mfc_aux_f' + Num(I + 1))
end;

procedure TProjector.ProjectQat(Qt: TMfcNode);
var
  Items: TNodeArray;
  A: TMfcAttrs;
  Q: TMfcOut;
  S, Def, ByNumber: TMfcNode;
  I: Integer;
  Id, Name, Number, Target, Key, L: UnicodeString;
  Local: TDictionary<UnicodeString, UnicodeString>;
  Seen: TDictionary<UnicodeString, Byte>;
begin
  if Qt = nil then
    Exit;
  A := EmptyAttrs;
  if (Qt.Find('QAT_TOP') = nil) or MfcRangeBool(Qt, 'QAT_TOP') then
    A.Put('position', 'above')
  else
    A.Put('position', 'below');
  Q := Add(FRibbon, 'qat', 'mfc_aux_qat', Qt, '', A, 'qat');
  Items := Collect(Qt, 'ITEMS/ITEM');
  if Length(Items) > 256 then
    raise EMfcRibbonError.Create('Quick Access exceeds the 256-pin limit at ' + Qt.Location);
  Local := nil;
  Seen := nil;
  try
    Local := TDictionary<UnicodeString, UnicodeString>.Create;
    Seen := TDictionary<UnicodeString, Byte>.Create;
    for I := 0 to High(Items) do
    begin
      S := Items[I];
      Id := 'mfc_aux_q' + Num(I + 1);
      Name := S.Value('ID/NAME');
      Number := S.Value('ID/VALUE');
      Def := nil;
      ByNumber := nil;
      Target := '';
      if Name <> '' then
        FById.TryGetValue('n:' + Name, Def);
      if Number <> '' then
        FById.TryGetValue('v:' + Number, ByNumber);
      if (Def <> nil) and (ByNumber <> nil) and (Def <> ByNumber) then
      begin
        Warn('ambiguous-qat', S, 'Native name and number refer to different definitions; no unrelated command was pinned');
        Continue
      end;
      if Def = nil then
        Def := ByNumber;
      if Def <> nil then
      begin
        if not Any(Def.Value('ELEMENT_NAME'), ['Button', 'Button_Main_Panel', 'Button_Launch', 'Button_Check', 'Button_Radio', 'Button_LinkCtrl']) or not FRoutes.TryGetValue(Def, Target) then
        begin
          Warn('unresolved-qat', S, 'Reference has no representable command target; non-command controls are not turned into buttons');
          Continue
        end
      end
      else
      begin
        if (Name = '') and (Number = '') then
        begin
          Warn('unresolved-qat', S, 'Quick Access item has no native command ID; no command was invented');
          Continue
        end;
        if Name <> '' then
          Key := 'n:' + Name
        else
          Key := 'v:' + Number;
        if not Local.TryGetValue(Key, Target) then
        begin
          if FCommandDefs = nil then
            FCommandDefs := FRibbon.Append('commands');
          Target := Id + '_command';
          A := EmptyAttrs;
          Command(S, A, True);
          L := Caption(S.Value('TEXT'), First(Name, Number));
          Add(FCommandDefs, 'button', Target, S, L, A, 'qat-only-command');
          Local.Add(Key, Target);
          Warn('qat-only-command', S, 'No separate native definition; the command declaration retains the Quick Access original ID')
        end
      end;
      // The target graph permits one placement per command, even when both
      // entries have different occurrence IDs, or one placement is unpinned.
      if Seen.ContainsKey(Target) then
        raise EMfcRibbonError.Create('Duplicate Quick Access command ' + Target + ' at ' + S.Location);
      Seen.Add(Target, 0);
      A := EmptyAttrs;
      A.Put('ref', Target);
      A.Put('pinned', TextOn((S.Find('VISIBLE') = nil) or MfcRangeBool(S, 'VISIBLE')));
      if (S.Find('ENABLED') <> nil) and not MfcRangeBool(S, 'ENABLED') then
        Warn('qat-local-state', S, 'A Quick Access occurrence has no independent enabled state; enable or disable its owner command');
      Add(Q, 'item', Id, S, '', A, 'qat-pin')
    end
  finally
    Seen.Free;
    Local.Free
  end
end;

procedure TProjector.Extras;
begin
  ProjectTabStrip(FBar.Find('TAB_ELEMENTS'));
  ProjectBackstage(FBar.Find('CATEGORY_MAIN'));
  ProjectQat(FBar.Find('QAT_ELEMENTS'))
end;

function TProjector.Run(const SrcHash: UnicodeString): TMfcRibbonResult;
var
  Cats, Contexts: TNodeArray;
  I, J: Integer;
  Ver, C: UnicodeString;
  N: TMfcNode;
  Parent: TMfcOut;
  A: TMfcAttrs;
  B: TMfcBuffer;
  R, Counts, Initial: UTF8String;
begin
  FSourceSHA := SrcHash;
  Ver := FSrc.Value('HEADER/VERSION');
  if (Ver <> '') and (Ver <> '1') then
    Warn('resource-version', FSrc, 'Unrecognized MFC resource version: projecting only recognized structures');
  Cats := Collect(FBar, 'CATEGORIES/CATEGORY');
  for I := 0 to High(Cats) do
    Category(FTabs, Cats[I], 'mfc_c' + Num(I + 1));
  Contexts := Collect(FBar, 'CONTEXTS/CONTEXT');
  for I := 0 to High(Contexts) do
  begin
    N := Contexts[I];
    Cats := Collect(N, 'CATEGORIES/CATEGORY');
    if Length(Cats) = 0 then
    begin
      Warn('empty-context-group', N, 'Native context with no tabs is not emitted');
      Continue
    end;
    A := State(N);
    Command(N, A, False);
    A.Put('visible', TextOn(FShow and ((N.Find('VISIBLE') = nil) or MfcRangeBool(N, 'VISIBLE'))));
    C := N.Value('COLOR');
    if Pos(',', C) > 0 then
      A.Put('accent', NativeColor(C, N.Location))
    else if (C <> '') and (C <> '0') then
      Warn('context-accent-owner', N, 'Native color enumeration is not literal RGB; choose the theme accent in Delphi');
    Parent := Add(FTabs, 'contextGroup', 'mfc_x' + Num(I + 1), N, Caption(N.Value('TEXT', N.Value('NAME')), 'Context ' + Num(I + 1)), A, 'context-group', nil, N);
    for J := 0 to High(Cats) do
      Category(Parent, Cats[J], 'mfc_x' + Num(I + 1) + '_c' + Num(J + 1), N);
  end;
  Extras;
  if (FTabs.Count = 0) and (FBar.Find('CATEGORY_MAIN') = nil) and (FBar.Find('QAT_ELEMENTS') = nil) then
    raise EMfcRibbonError.Create('No supported MFC categories, main menu, QAT or tab-row controls');
  Scan(FSrc, False, False);
  if FImageIndex then
    Warn('image-indices', FBar, 'Image-strip indices cannot be resolved from the XML alone; any imageMso assigned uses an exact standard command NAME, not the bitmap index');
  for I := 0 to FBar.Count - 1 do
  begin
    N := FBar.Children[I];
    if not Any(N.Name, ['ELEMENT_NAME', 'ENABLE_TOOLTIPS', 'ENABLE_TOOLTIPS_DESCRIPTION', 'ENABLE_KEYS', 'ENABLE_PRINTPREVIEW', 'ENABLE_DRAWUSINGFONT', 'IMAGE', 'BUTTON_MAIN', 'CATEGORY_MAIN',
      'QAT_ELEMENTS', 'TAB_ELEMENTS', 'CATEGORIES', 'CONTEXTS']) then
      Warn('unknown-ribbon-section', N, 'Ribbon-level section ' + N.Name + ' is not projected')
  end;
  if FSrc.Find('STATUS_BAR') <> nil then
    Warn('status-bar', FSrc, 'MFC status bar is outside the Ribbon container');
  B := TMfcBuffer.Create(MfcMaxXml);
  try
    B.Append('<?xml version=''1.0'' encoding=''utf-8''?>' + #10);
    FRoot.WriteXml(B, 0);
    Result.RibbonXml := B.Bytes
  finally
    B.Free
  end;
  Counts := '';
  for I := 0 to High(ControlKinds) do
    if FCount[I] > 0 then
      JField(Counts, UTF8Encode(ControlKinds[I]), Num8(FCount[I]), 1);
  // Retain the report shape for older hosts. Editor selection now travels in RibbonX.
  Initial := '';
  JField(Initial, 'controls', '[]', 1);
  R := '';
  JField(R, 'schema', '1', 0);
  JField(R, 'source_format', '"AFX_RIBBON"', 0);
  JField(R, 'source_version', JsonNullable(Ver), 0);
  JField(R, 'target_namespace', JsonQuote(NS), 0);
  JField(R, 'counts', JObject(Counts, 1), 0);
  JField(R, 'source_categories', Num8(FCategories), 0);
  JField(R, 'source_panels', Num8(FPanels), 0);
  JField(R, 'show_contexts', JsonBool(FShow), 0);
  JField(R, 'on_action', '"MfcCommand"', 0);
  JField(R, 'initial_patch', JObject(Initial, 1), 0);
  JField(R, 'nodes', AsArray(FNodes, 1), 0);
  JField(R, 'bitmap_resources', AsArray(FResources, 1), 0);
  JField(R, 'warnings', AsArray(FNotices, 1), 0);
  JField(R, 'source_sha256', JsonQuote(SrcHash), 0);
  JField(R, 'ribbonx_sha256', JsonQuote(MfcSHA256(Utf8Bytes(Result.RibbonXml))), 0);
  Result.ReportJson := Cat8([JObject(R, 0), #10]);
  if Length(Result.ReportJson) > MfcMaxReport then
    raise EMfcRibbonError.Create('Generated mapping report exceeds 64 MiB');
  Result.Categories := FCategories;
  Result.Panels := FPanels;
  Result.Nodes := FControls + FItems;
  Result.WarningCount := FWarnings;
  Result.WarningText := FLog.Bytes;
end;

function ConvertMfcRibbonBytes(const Data: TBytes; ShowContexts: Boolean; Resolver: TMfcRibbonAssetResolver): TMfcRibbonResult;
var
  Source: TMfcNode;
  Projection: TProjector;
begin
  try
    Source := ParseMfcBytes(Data);
    try
      Projection := TProjector.Create(Source, ShowContexts, Resolver);
      try
        Result := Projection.Run(MfcSHA256(Data))
      finally
        Projection.Free
      end
    finally
      Source.Free
    end
  except
    on E: EMfcRibbonError do
      raise;
    on E: EMfcConversionError do
      raise EMfcRibbonError.Create(UnicodeString(E.Message));
    on E: EMfcXmlError do
      raise EMfcRibbonError.Create(UnicodeString(E.Message));
    on E: EMfcDigestError do
      raise EMfcRibbonError.Create(UnicodeString(E.Message))
  end
end;

function ConvertMfcRibbonStream(Input: TStream; ShowContexts: Boolean; Resolver: TMfcRibbonAssetResolver): TMfcRibbonResult;
var
  Data: TBytes;
  Buf: array [0 .. 16383] of Byte;
  N, Total, Want: Integer;
  M: TMemoryStream;
begin
  if Input = nil then
    raise EMfcRibbonError.Create('Input stream must not be nil');
  M := TMemoryStream.Create;
  try
    Total := 0;
    repeat
      Want := SizeOf(Buf);
      if Want > MfcMaxInput + 1 - Total then
        Want := MfcMaxInput + 1 - Total;
      try
        N := Input.Read(Buf[0], Want);
      except
        on E: EStreamError do
          raise EMfcRibbonError.Create('Reading MFC input stream: ' + UnicodeString(E.Message))
      end;
      if (N < 0) or (N > Want) then
        raise EMfcRibbonError.Create('Invalid read count from MFC input stream');
      if N = 0 then
        Break;
      Inc(Total, N);
      if Total > MfcMaxInput then
        raise EMfcRibbonError.Create('Input exceeds the 4 MiB limit');
      M.WriteBuffer(Buf[0], N);
    until False;
    SetLength(Data, Total);
    if Total > 0 then
      Move(M.Memory^, Data[0], Total)
  finally
    M.Free
  end;
  Result := ConvertMfcRibbonBytes(Data, ShowContexts, Resolver)
end;

function CanonicalText(const Xml: UnicodeString): UnicodeString;
var
  I, J, K, N, Start: Integer;
  Quote: WideChar;
  Name: UnicodeString;
  function XmlSpace(C: WideChar): Boolean;
  begin
    Result := (C = ' ') or (C = #9) or (C = #10) or (C = #13)
  end;

begin
  N := Length(Xml);
  if N > MfcMaxInput then
    raise EMfcRibbonError.Create('Unicode text exceeds the 4 MiB UTF-8 input limit');
  I := 1;
  while I <= N do
  begin
    if (Ord(Xml[I]) >= $D800) and (Ord(Xml[I]) <= $DBFF) then
    begin
      Inc(I);
      if (I > N) or (Ord(Xml[I]) < $DC00) or (Ord(Xml[I]) > $DFFF) then
        raise EMfcRibbonError.Create('Unpaired UTF-16 high surrogate')
    end
    else if (Ord(Xml[I]) >= $DC00) and (Ord(Xml[I]) <= $DFFF) then
      raise EMfcRibbonError.Create('Unpaired UTF-16 low surrogate');
    Inc(I)
  end;
  Result := Xml;
  I := 1;
  if (N > 0) and (Xml[1] = #$FEFF) then
    Inc(I);
  if (Copy(Xml, I, 5) <> '<?xml') or (I + 5 > N) or not XmlSpace(Xml[I + 5]) then
    Exit;
  Inc(I, 5);
  // Only rewrite a quoted encoding pseudo-attribute in the actual declaration;
  // the platform XML reader is still responsible for grammar and ordering.
  while I <= N do
  begin
    while (I <= N) and XmlSpace(Xml[I]) do
      Inc(I);
    J := I;
    while (I <= N) and (Xml[I] >= 'a') and (Xml[I] <= 'z') do
      Inc(I);
    if I = J then
      Exit;
    Name := Copy(Xml, J, I - J);
    while (I <= N) and XmlSpace(Xml[I]) do
      Inc(I);
    if (I > N) or (Xml[I] <> '=') then
      Exit;
    Inc(I);
    while (I <= N) and XmlSpace(Xml[I]) do
      Inc(I);
    if (I > N) or not((Xml[I] = '''') or (Xml[I] = '"')) then
      Exit;
    Quote := Xml[I];
    Inc(I);
    Start := I;
    while (I <= N) and (Xml[I] <> Quote) do
      Inc(I);
    if I > N then
      Exit;
    if Name = 'encoding' then
    begin
      if Start = I then
        Exit;
      for K := Start to I - 1 do
        if not(((Xml[K] >= 'A') and (Xml[K] <= 'Z')) or ((Xml[K] >= 'a') and (Xml[K] <= 'z')) or
          ((K > Start) and (((Xml[K] >= '0') and (Xml[K] <= '9')) or (Xml[K] = '.') or (Xml[K] = '_') or (Xml[K] = '-')))) then
          Exit;
      Result := Copy(Xml, 1, Start - 1) + 'utf-8' + Copy(Xml, I, MaxInt);
      Exit
    end;
    Inc(I)
  end
end;

function ConvertMfcRibbonText(const Xml: UnicodeString; ShowContexts: Boolean; Resolver: TMfcRibbonAssetResolver): TMfcRibbonResult;
begin
  Result := ConvertMfcRibbonBytes(Utf8Bytes(UTF8Encode(CanonicalText(Xml))), ShowContexts, Resolver)
end;

end.
