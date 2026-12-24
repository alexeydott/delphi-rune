// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneSignWindow;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Generics.Collections, System.JSON,
  RuneBridge, RuneSignCatalog;

type
  /// <summary>Delphi-owned specimen state and interaction for one native Rune window.</summary>
  /// <remarks>Each card shapes the real dotted code and an independently addressed PUA scalar with a process-private face.</remarks>
  TRuneSignWindow = class
  private
    FCatalog: TRuneSignCatalog;
    FHost: PRuneHost;
    FSize: Integer;
    FInput, FFilter, FLastError: string;
    FShown: TArray<Integer>;
    FRenderedCodes: TArray<string>;
    procedure BuildTree;
    procedure ChangeSize(NewSize: Integer);
    procedure SetText(const Id, V: string);
    procedure RefreshPreview;
    procedure RefreshGrid;
    procedure Handle(const Id, Kind, Payload: string);
    procedure PreviewParts(out Codes: TArray<string>; out Diagnostic: string);
    function GridStatus(N: Integer): string;
    class procedure Event(Data: Pointer; Id, Kind, Payload: PAnsiChar); cdecl; static;
  public
    /// <summary>Verify the catalog/font asset pair and register the exact TrueType bytes before any Rune window is opened.</summary>
    constructor Create(const AssetDir: string);
    /// <summary>Close the host, then release the Delphi catalog. OS font registration is never performed.</summary>
    destructor Destroy; override;
    /// <summary>Show the interactive, scrollable GSUB/PUA grid. The call returns when the user closes the window.</summary>
    procedure Run;
  end;

implementation

uses System.IOUtils, System.Math, System.StrUtils, RuneDemoAppearance;

// The catalog has no valid code shorter than three characters (e.g. 1.1).
// At most 128 whitespace-separated codes fit into the 512 UTF-16-unit native edit.
const
  W = 1040;
  H = 730;
  MaxInput = 512;
  MaxPreviewTokens = (MaxInput + 1) div 4;
  Ink = '@ink';
  Muted = '@muted';
  GlyphInk = '#17202fff';
  GlyphPaper = '#ffffffff';

function Box(const Id, Kind: string; X, Y, Width, Height: Integer; Parent: TJSONArray = nil): TJSONObject;
begin
  Result := TJSONObject.Create;
  if Assigned(Parent) then
    Parent.AddElement(Result);
  Result.AddPair('name', Id);
  Result.AddPair('kind', Kind);
  Result.AddPair('x', TJSONNumber.Create(X));
  Result.AddPair('y', TJSONNumber.Create(Y));
  Result.AddPair('w', TJSONNumber.Create(Width));
  Result.AddPair('h', TJSONNumber.Create(Height));
end;

function AddChildren(Node: TJSONObject): TJSONArray;
begin
  Result := TJSONArray.Create;
  Node.AddPair('children', Result)
end;

procedure Styled(Node: TJSONObject; const S: string; Size: Integer; const Colour: string; const Family: string = 'Inter');
begin
  Node.AddPair('text', S);
  Node.AddPair('font_size', TJSONNumber.Create(Size));
  Node.AddPair('text_color', Colour);
  Node.AddPair('font_family', Family)
end;

function LabelNode(Parent: TJSONArray; const Id, S: string; X, Y, Width, Height, FontSize: Integer; const Colour: string; const Family: string = 'Inter'): TJSONObject;
begin
  Result := Box(Id, 'label', X, Y, Width, Height, Parent);
  Styled(Result, S, FontSize, Colour, Family)
end;

procedure Anchored(Node: TJSONObject; L, T, R, B: Boolean);
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  Node.AddPair('anchors', O);
  O.AddPair('left', TJSONBool.Create(L));
  O.AddPair('top', TJSONBool.Create(T));
  O.AddPair('right', TJSONBool.Create(R));
  O.AddPair('bottom', TJSONBool.Create(B))
end;

function Slot(const Prefix: string; I: Integer): string;
begin
  Result := Prefix + IntToStr(I)
end;

function PuaName(P: Cardinal): string;
begin
  Result := 'U+' + IntToHex(P, 4)
end;

// Authored geometry for the initial tree and the retained update must be identical.
// Native flow/anchor projection still adapts these reference coordinates to the real client.
type
  TZoomPart = (zpPreviews, zpRawScroll, zpDirectScroll, zpRawToken, zpPuaToken, zpValidation, zpSignGrid, zpCard, zpCellCode, zpCellPua, zpCellLiga, zpCellDirect, zpHintLiga, zpHintPua);

  TSignBounds = record
    X, Y, W, H, Pt: Integer end;
    TSignZoom = record Size, PreviewPt, PreviewH, GridTop, CellW, CellH, GlyphH, Cols: Integer;
    class function At(AValue: Integer): TSignZoom; static;
    function Bounds(Part: TZoomPart; I: Integer): TSignBounds;
  end;

function PartId(Part: TZoomPart; I: Integer): string;
const
  Id: array [TZoomPart] of string = ('Previews', 'RawScroll', 'DirectScroll', 'RawToken', 'PuaToken', 'Validation', 'SignGrid', 'Card', 'CellCode', 'CellPua', 'CellLiga', 'CellDirect', 'HintLiga',
    'HintPua');
begin
  case Part of
    zpRawToken, zpPuaToken, zpCard .. zpHintPua:
      Result := Slot(Id[Part], I);
  else
    Result := Id[Part]
  end;
end;

function SignBounds(X, Y, W, H, Pt: Integer): TSignBounds; inline;
begin
  Result.X := X;
  Result.Y := Y;
  Result.W := W;
  Result.H := H;
  Result.Pt := Pt
end;

class function TSignZoom.At(AValue: Integer): TSignZoom;
begin
  Result.Size := AValue;
  Result.PreviewPt := Min(AValue, 80);
  Result.GlyphH := Ceil(AValue * 1.6) + 8;
  Result.PreviewH := Ceil(Result.PreviewPt * 1.6) + 8;
  Result.GridTop := 175 + Result.PreviewH;
  Result.CellW := Max(140, 2 * AValue + 30);
  Result.CellH := Result.GlyphH + 44;
  Result.Cols := Max(1, (W - 48) div (Result.CellW + 6));
end;

function TSignZoom.Bounds(Part: TZoomPart; I: Integer): TSignBounds;
var
  Mid, Advance: Integer;
begin
  Mid := CellW div 2;
  Advance := PreviewPt + PreviewPt div 2;
  case Part of
    zpPreviews:
      Result := SignBounds(0, 132, W, PreviewH, 0);
    zpRawScroll:
      Result := SignBounds(76, 0, 410, PreviewH, 0);
    zpDirectScroll:
      Result := SignBounds(556, 0, 410, PreviewH, 0);
    zpRawToken, zpPuaToken:
      Result := SignBounds(I * Advance, 0, PreviewPt + 1, PreviewH, PreviewPt);
    zpValidation:
      Result := SignBounds(20, 134 + PreviewH, W - 40, 28, 14);
    zpSignGrid:
      Result := SignBounds(16, GridTop, W - 32, H - GridTop - 14, 0);
    zpCard:
      Result := SignBounds(8 + (I mod Cols) * (CellW + 6), 6 + (I div Cols) * (CellH + 6), CellW, CellH, 13);
    zpCellCode:
      Result := SignBounds(8, 2, Mid - 8, 20, 13);
    zpCellPua:
      Result := SignBounds(Mid, 2, Mid - 4, 20, 11);
    zpCellLiga:
      Result := SignBounds(8, 23, Mid - 8, GlyphH, Size);
    zpCellDirect:
      Result := SignBounds(Mid, 23, Mid - 4, GlyphH, Size);
    zpHintLiga:
      Result := SignBounds(8, CellH - 20, Mid - 8, 16, 10);
    zpHintPua:
      Result := SignBounds(Mid, CellH - 20, Mid - 4, 16, 10);
  else
    raise ERangeError.Create('Unknown sign layout part')
  end;
end;

constructor TRuneSignWindow.Create(const AssetDir: string);
var
  Bytes: TBytes;
  Family: UTF8String;
  Rc: Integer;
begin
  inherited Create;
  FCatalog := TRuneSignCatalog.Create(AssetDir);
  FSize := 64;
  FInput := '1.1';
  Bytes := FCatalog.FontBytes; // exact immutable snapshot validated against the pinned digest
  Family := UTF8String(FCatalog.Family);
  Rc := rune_bridge_register_font_v1(@Bytes[0], Length(Bytes), PAnsiChar(Family));
  CheckRune('register ' + FCatalog.Family, Rc);
  FHost := rune_host_create(@TRuneSignWindow.Event, Self);
  if FHost = nil then
    raise EInvalidOpException.Create('Cannot create a Rune host');
end;

destructor TRuneSignWindow.Destroy;
begin
  if FHost <> nil then
    rune_host_destroy(FHost);
  FCatalog.Free;
  inherited
end;

procedure TRuneSignWindow.PreviewParts(out Codes: TArray<string>; out Diagnostic: string);
var
  Bad: TArray<string>;
begin
  FCatalog.Validate(FInput, Codes, Bad);
  if Length(Codes) > MaxPreviewTokens then
    raise ERangeError.Create('Too many valid signs');
  if Length(Bad) = 0 then
    Diagnostic := ''
  else
    Diagnostic := 'Неизвестный код: ' + string.Join(', ', Bad) + '. Эти знаки не показаны.';
end;

function TRuneSignWindow.GridStatus(N: Integer): string;
begin
  Result := Format('Показано %d из %d', [N, FCatalog.Count])
end;

procedure TRuneSignWindow.BuildTree;
var
  Root, Card, Scroll: TJSONObject;
  Nodes, Grid, C, Preview: TJSONArray;
  J: UTF8String;
  I, K: Integer;
  Layout: TSignZoom;
  Match: TArray<Integer>;
  E: TRuneSignEntry;
  Codes: TArray<string>;
  PuaTxt, Diag, Key, PU: string;
  procedure Edit(const Id, V, Accessible: string; X, Y, Width: Integer);
  var
    O: TJSONObject;
  begin
    O := Box(Id, 'edit', X, Y, Width, 34, Nodes);
    Styled(O, V, 16, Ink);
    O.AddPair('fill', '@field');
    O.AddPair('input_label', Accessible);
    O.AddPair('max_length', TJSONNumber.Create(MaxInput));
    if Id = 'CodeEdit' then
      Anchored(O, True, True, True, False)
    else
      Anchored(O, False, True, True, False)
  end;
  procedure Button(const Id, V: string; X, Y, BW: Integer; BH: Integer = 34; Pt: Integer = 15);
  var
    O: TJSONObject;
  begin
    O := Box(Id, 'button', X, Y, BW, BH, Nodes);
    Styled(O, V, Pt, '@button_ink');
    O.AddPair('fill', '@button');
    Anchored(O, False, True, True, False)
  end;
  function ZoomBox(Arr: TJSONArray; Part: TZoomPart; Ix: Integer; const Kind: string): TJSONObject;
  var
    B: TSignBounds;
  begin
    B := Layout.Bounds(Part, Ix);
    Result := Box(PartId(Part, Ix), Kind, B.X, B.Y, B.W, B.H, Arr)
  end;
  function ZoomLabel(Arr: TJSONArray; Part: TZoomPart; Ix: Integer; const V, Colour: string; const Family: string = 'Inter'): TJSONObject;
  var
    B: TSignBounds;
  begin
    B := Layout.Bounds(Part, Ix);
    Result := LabelNode(Arr, PartId(Part, Ix), V, B.X, B.Y, B.W, B.H, B.Pt, Colour, Family)
  end;
  function Glyph(Arr: TJSONArray; Part: TZoomPart; Ix: Integer; const V: string; Liga: Boolean): TJSONObject;
  begin
    Result := ZoomLabel(Arr, Part, Ix, V, GlyphInk, FCatalog.Family);
    Result.AddPair('fill', GlyphPaper);
    Result.AddPair('ligatures', TJSONBool.Create(Liga))
  end;
  procedure PreviewStrip(OuterPart, TokenPart: TZoomPart; Liga: Boolean);
  var
    Outer, Node: TJSONObject;
    Children: TJSONArray;
    I: Integer;
    V: string;
  begin
    Outer := ZoomBox(Preview, OuterPart, 0, 'scroll');
    Outer.AddPair('align', 'scale');
    Outer.AddPair('axis', 'x');
    Outer.AddPair('fill', '@window');
    Children := AddChildren(Outer);
    for I := 0 to MaxPreviewTokens - 1 do
    begin
      V := '';
      if I < Length(Codes) then
        if Liga then
          V := Codes[I]
        else
          V := FCatalog.PuaText(Codes[I]);
      Node := Glyph(Children, TokenPart, I, V, Liga);
      Node.AddPair('visible', TJSONBool.Create(I < Length(Codes)));
    end;
  end;

begin
  Match := FCatalog.Filter(FFilter);
  SetLength(FShown, FCatalog.Count);
  PreviewParts(Codes, Diag);
  FRenderedCodes := Copy(Codes);
  // The input preview stays in view while the independently scrollable gallery changes size.
  Layout := TSignZoom.At(FSize);
  Root := Box('SignsForm', 'form', 0, 0, W, H);
  try
    Root.AddPair('fill', '@window');
    Root.AddPair('fmx_layout', TJSONBool.Create(True));
    Nodes := AddChildren(Root);
    Anchored(LabelNode(Nodes, 'Title', 'Дорожные знаки · RuSignsFont', 20, 8, W - 262, 38, 26, Ink), True, True, True, False);
    Button('ThemeSystem', 'System', W - 230, 10, 72, 30, 13);
    Button('ThemeLight', 'Light', W - 152, 10, 64, 30, 13);
    Button('ThemeDark', 'Dark', W - 82, 10, 62, 30, 13);
    LabelNode(Nodes, 'FamilyLabel', Format('%s · %d знака · локальный TrueType, без установки', [FCatalog.Family, FCatalog.Count]), 20, 45, 970, 24, 14, Muted);
    LabelNode(Nodes, 'CodeTitle', 'Коды знаков (через пробел)', 20, 74, 340, 20, 13, Muted);
    Anchored(LabelNode(Nodes, 'FilterTitle', 'Фильтр по коду', 680, 74, 162, 20, 13, Muted), False, True, True, False);
    Edit('CodeEdit', FInput, 'Коды знаков', 20, 96, 644);
    Edit('FilterEdit', FFilter, 'Фильтр по коду', 680, 96, 155);
    Button('SizeDown', '−', 850, 96, 44);
    Button('SizeUp', '+', 903, 96, 44);
    Anchored(LabelNode(Nodes, 'SizeLabel', IntToStr(FSize) + ' px', 958, 96, 70, 34, 16, Ink), False, True, True, False);
    Anchored(LabelNode(Nodes, 'CountLabel', GridStatus(Length(Match)), 848, 72, 187, 24, 14, Muted), False, True, True, False);
    Card := ZoomBox(Nodes, zpPreviews, 0, 'layout');
    Anchored(Card, True, True, True, False);
    Preview := AddChildren(Card);
    LabelNode(Preview, 'RawTitle', 'GSUB', 20, 4, 54, 22, 12, Muted).AddPair('align', 'scale');
    PreviewStrip(zpRawScroll, zpRawToken, True);
    LabelNode(Preview, 'PuaTitle', 'PUA', 510, 4, 44, 22, 12, Muted).AddPair('align', 'scale');
    PreviewStrip(zpDirectScroll, zpPuaToken, False);
    ZoomLabel(Nodes, zpValidation, 0, Diag, '@error');
    Scroll := ZoomBox(Nodes, zpSignGrid, 0, 'scroll');
    Anchored(Scroll, True, True, True, True);
    Scroll.AddPair('axis', 'xy');
    Scroll.AddPair('layout_children', 'flow');
    Scroll.AddPair('padding', TJSONObject.Create.AddPair('left', TJSONNumber.Create(8)).AddPair('top', TJSONNumber.Create(6)).AddPair('right', TJSONNumber.Create(8)));
    Scroll.AddPair('fill', '@panel');
    Grid := AddChildren(Scroll);
    for I := 0 to FCatalog.Count - 1 do
    begin
      if I < Length(Match) then
        K := Match[I]
      else
        K := -1;
      FShown[I] := K;
      Key := '';
      PU := '';
      if K >= 0 then
      begin
        E := FCatalog.Items[K];
        Key := E.Code;
        PU := FCatalog.PuaText(Key)
      end;
      Card := ZoomBox(Grid, zpCard, I, 'button');
      // Catalog tiles are interactive without a hover/press tint, as in the native Rune specimen.
      // Keep the normal button role, focus ring, cursor, click and keyboard activation.
      Card.AddPair('button_feedback', TJSONBool.Create(False));
      Card.AddPair('fill', '@row');
      Card.AddPair('radius', TJSONNumber.Create(0));
      Styled(Card, Key, 13, '#00000000');
      Card.AddPair('margins', TJSONObject.Create.AddPair('right', TJSONNumber.Create(6)).AddPair('bottom', TJSONNumber.Create(6)));
      Card.AddPair('visible', TJSONBool.Create(K >= 0));
      C := AddChildren(Card);
      if K >= 0 then
        PuaTxt := PuaName(E.Codepoint)
      else
        PuaTxt := '';
      ZoomLabel(C, zpCellCode, I, Key, Ink);
      ZoomLabel(C, zpCellPua, I, PuaTxt, Muted);
      Glyph(C, zpCellLiga, I, Key, True);
      Glyph(C, zpCellDirect, I, PU, False);
      ZoomLabel(C, zpHintLiga, I, 'лига', Muted);
      ZoomLabel(C, zpHintPua, I, 'PUA', Muted);
    end;
    J := UTF8String(Root.ToJSON);
    CheckRune('load specimen layout', rune_bridge_load_tree(FHost, PAnsiChar(J)));
    SyncDemoThemeButtons(FHost);
  finally
    Root.Free
  end;
end;

procedure TRuneSignWindow.ChangeSize(NewSize: Integer);
var
  OldLayout, NewLayout: TSignZoom;
  A: TJSONArray;
  J: UTF8String;
  I: Integer;
  P: TZoomPart;
  procedure Diff(Part: TZoomPart; Ix: Integer);
  var
    OldB, NewB: TSignBounds;
    O: TJSONObject;
    procedure Number(const Key: string; Before, After: Integer);
    begin
      if Before = After then
        Exit;
      if O = nil then
      begin
        O := TJSONObject.Create;
        A.AddElement(O);
        O.AddPair('name', PartId(Part, Ix))
      end;
      O.AddPair(Key, TJSONNumber.Create(After));
    end;

  begin
    O := nil;
    OldB := OldLayout.Bounds(Part, Ix);
    NewB := NewLayout.Bounds(Part, Ix);
    Number('x', OldB.X, NewB.X);
    Number('y', OldB.Y, NewB.Y);
    Number('w', OldB.W, NewB.W);
    Number('h', OldB.H, NewB.H);
    Number('font_size', OldB.Pt, NewB.Pt);
  end;

begin
  if NewSize = FSize then
    Exit;
  OldLayout := TSignZoom.At(FSize);
  NewLayout := TSignZoom.At(NewSize);
  A := TJSONArray.Create;
  try
    Diff(zpPreviews, 0);
    Diff(zpRawScroll, 0);
    Diff(zpDirectScroll, 0);
    Diff(zpValidation, 0);
    Diff(zpSignGrid, 0);
    for I := 0 to MaxPreviewTokens - 1 do
    begin
      Diff(zpRawToken, I);
      Diff(zpPuaToken, I)
    end;
    // Include filtered-out slots: their next visibility change must reveal the new geometry.
    for I := 0 to FCatalog.Count - 1 do
      for P := zpCard to zpHintPua do
        Diff(P, I);
    A.AddElement(TJSONObject.Create.AddPair('name', 'SizeLabel').AddPair('text', IntToStr(NewSize) + ' px'));
    J := UTF8String(A.ToJSON);
    CheckRune('resize sign gallery in place', rune_bridge_patch_layout_v1(FHost, PAnsiChar(J)));
    FSize := NewSize; // Advance Delphi state only after the native transaction succeeds.
  finally
    A.Free
  end;
end;

procedure TRuneSignWindow.SetText(const Id, V: string);
var
  N, S: UTF8String;
begin
  N := UTF8String(Id);
  S := UTF8String(V);
  if S = '' then
    CheckRune(Id, rune_bridge_push_text(FHost, PAnsiChar(N), PAnsiChar(AnsiString(#0))))
  else
    CheckRune(Id, rune_bridge_push_text(FHost, PAnsiChar(N), PAnsiChar(S)))
end;

procedure TRuneSignWindow.RefreshPreview;
var
  Codes: TArray<string>;
  Err: string;
  I: Integer;
  Vis: TJSONArray;
  J: UTF8String;
  procedure Visible(const Id: string; V: Boolean);
  begin
    Vis.AddElement(TJSONObject.Create.AddPair('name', Id).AddPair('visible', TJSONBool.Create(V)));
  end;

begin
  PreviewParts(Codes, Err);
  Vis := TJSONArray.Create;
  try
    for I := 0 to Max(Length(FRenderedCodes), Length(Codes)) - 1 do
    begin
      if I < Length(Codes) then
      begin
        if (I < Length(FRenderedCodes)) and (FRenderedCodes[I] = Codes[I]) then
          Continue;
        SetText(Slot('RawToken', I), Codes[I]); // literal code reaches Rune shaping
        SetText(Slot('PuaToken', I), FCatalog.PuaText(Codes[I]));
      end;
      if (I < Length(Codes)) <> (I < Length(FRenderedCodes)) then
      begin
        Visible(Slot('RawToken', I), I < Length(Codes));
        Visible(Slot('PuaToken', I), I < Length(Codes));
      end;
    end;
    // At most two visibility flags per token: the bridge accepts 256 per atomic batch.
    if Vis.Count <> 0 then
    begin
      J := UTF8String(Vis.ToJSON);
      CheckRune('resize sign previews', rune_bridge_patch_visibility(FHost, PAnsiChar(J)));
    end;
    FRenderedCodes := Copy(Codes);
    SetText('Validation', Err);
  finally
    Vis.Free
  end;
end;

procedure TRuneSignWindow.RefreshGrid;
var
  Matches: TArray<Integer>;
  I, Ix, Old: Integer;
  Batch: TJSONArray;
  O: TJSONObject;
  E: TRuneSignEntry;
  J: UTF8String;
  procedure Flush;
  begin
    if Batch.Count = 0 then
      Exit;
    J := UTF8String(Batch.ToJSON);
    CheckRune('change visible gallery cards', rune_bridge_patch_visibility(FHost, PAnsiChar(J)));
    Batch.Free;
    Batch := nil;
    Batch := TJSONArray.Create
  end;

begin
  Matches := FCatalog.Filter(FFilter);
  Batch := TJSONArray.Create;
  try
    for I := 0 to High(FShown) do
    begin
      if I < Length(Matches) then
        Ix := Matches[I]
      else
        Ix := -1;
      Old := FShown[I];
      if Old = Ix then
        Continue;
      if Ix >= 0 then
      begin
        E := FCatalog.Items[Ix];
        SetText(Slot('Card', I), E.Code);
        SetText(Slot('CellCode', I), E.Code);
        SetText(Slot('CellPua', I), PuaName(E.Codepoint));
        SetText(Slot('CellLiga', I), E.Code);
        SetText(Slot('CellDirect', I), FCatalog.PuaText(E.Code))
      end;
      if (Ix < 0) <> (Old < 0) then
      begin
        O := TJSONObject.Create;
        Batch.AddElement(O);
        O.AddPair('name', Slot('Card', I));
        O.AddPair('visible', TJSONBool.Create(Ix >= 0));
        if Batch.Count = 240 then
          Flush
      end;
      FShown[I] := Ix;
    end;
    Flush;
    SetText('CountLabel', GridStatus(Length(Matches)));
  finally
    Batch.Free
  end;
end;

procedure TRuneSignWindow.Handle(const Id, Kind, Payload: string);
var
  V: TJSONValue;
  J: TJSONObject;
  S: string;
  SlotIndex, CatalogIndex: Integer;
begin
  if HandleDemoTheme(FHost, Id, Kind) then
    Exit;
  if (Kind = 'change') and ((Id = 'CodeEdit') or (Id = 'FilterEdit')) then
  begin
    V := TJSONObject.ParseJSONValue(Payload);
    try
      if not(V is TJSONObject) then
        Exit;
      J := TJSONObject(V);
      if not J.TryGetValue<string>('text', S) then
        Exit;
      if Id = 'CodeEdit' then
      begin
        FInput := S;
        RefreshPreview
      end
      else
      begin
        FFilter := S;
        RefreshGrid
      end;
    finally
      V.Free
    end;
  end
  else if (Kind = 'press') and ((Id = 'SizeUp') or (Id = 'SizeDown')) then
  begin
    if Id = 'SizeUp' then
      ChangeSize(Min(256, FSize + 8))
    else
      ChangeSize(Max(16, FSize - 8));
  end
  else if (Kind = 'press') and Id.StartsWith('Card') then
  begin
    if not TryStrToInt(Id.Substring(4), SlotIndex) then
      Exit;
    if (SlotIndex < 0) or (SlotIndex >= Length(FShown)) then
      Exit;
    CatalogIndex := FShown[SlotIndex];
    if (CatalogIndex < 0) or (CatalogIndex >= FCatalog.Count) then
      Exit;
    FInput := FCatalog.Items[CatalogIndex].Code;
    SetText('CodeEdit', FInput);
    RefreshPreview;
  end;
end;

class procedure TRuneSignWindow.Event(Data: Pointer; Id, Kind, Payload: PAnsiChar); cdecl;
var
  S: TRuneSignWindow;
begin
  if Data = nil then
    Exit;
  S := TRuneSignWindow(Data);
  try
    S.Handle(UTF8ToString(Id), UTF8ToString(Kind), UTF8ToString(Payload))
  except
    on E: Exception do
    begin
      S.FLastError := E.ClassName + ': ' + E.Message;
      try
        S.SetText('Validation', S.FLastError)
      except
      end;
    end
  end;
end;

procedure TRuneSignWindow.Run;
var
  T: UTF8String;
begin
  BuildTree;
  T := 'Road Signs - Rune Bridge';
  CheckRune('show native Rune specimen', rune_bridge_run_window(FHost, PAnsiChar(T), W, H));
  if FLastError <> '' then
    raise EInvalidOpException.Create(FLastError)
end;

end.
