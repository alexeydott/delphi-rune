// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneSignCatalog;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, System.Generics.Collections;

type
  /// <summary>A specimen asset or font does not match the verified snapshot.</summary>
  ERuneSignAssetError = class(Exception);

  /// <summary>One numeric ligature code, its direct Unicode private-use slot and verified target glyph.</summary>
  TRuneSignEntry = record
    Code: string;
    Codepoint: Cardinal;
    Glyph: string;
  end;

  /// <summary>Read-only catalog shared by independent FMX and Rune applications. It never installs fonts.</summary>
  TRuneSignCatalog = class
  private
    FItems: TArray<TRuneSignEntry>;
    FFontData: TBytes;
    FByCode: TDictionary<string, Integer>;
    FAssetDir, FFontPath, FFamily: string;
    procedure LoadAssets(const AFontPath, ACatalogPath: string);
    function GetCount: Integer;
    function GetItem(Index: Integer): TRuneSignEntry;
  public
    /// <summary>Validate the matched local TTF and generated catalog, checking unique code and PUA bindings.</summary>
    constructor Create(const AAssetDir: string); overload;
    /// <summary>Open a specifically named TTF and catalog; digest and binding validation still apply.</summary>
    constructor Create(const AFontPath, ACatalogPath: string); overload;
    destructor Destroy; override;
    /// <summary>Return the zero-based catalog index of an exact dotted code; no fuzzy/number coercion.</summary>
    function IndexOfCode(const Code: string): Integer;
    /// <summary>Filter by trimmed literal substring, preserving numeric segment ordering.</summary>
    function Filter(const Query: string): TArray<Integer>;
    /// <summary>Tokenize Unicode whitespace, preserving repetitions and order. Invalid tokens are reported separately.</summary>
    function Validate(const Input: string; out ValidCodes, InvalidCodes: TArray<string>): Boolean;
    /// <summary>Return the actual direct Unicode glyph text for a catalog entry; unknown codes yield empty text.</summary>
    function PuaText(const Code: string): string;
    /// <summary>Copy of the exact TTF bytes verified by this catalog. Give these to the native renderer; do not reopen FontPath.</summary>
    function FontBytes: TBytes;
    /// <summary>Number of road signs, not the total number of glyphs including donor text.</summary>
    property Count: Integer read GetCount;
    /// <summary>A sign from the numeric-order catalog (zero based).</summary>
    property Items[Index: Integer]: TRuneSignEntry read GetItem; default;
    /// <summary>Absolute directory containing the catalog.</summary>
    property AssetDir: string read FAssetDir;
    /// <summary>Verified regular TTF used by the private process-local font collection.</summary>
    property FontPath: string read FFontPath;
    /// <summary>Internal typographic family, not the filename.</summary>
    property Family: string read FFamily;
  end;

  /// <summary>Resolve the specimen directory beside the executable, independent of the working directory.</summary>
function DefaultSignAssetDir: string;

implementation

uses System.IOUtils, System.JSON, System.Hash, System.Character,
  System.Generics.Defaults;

const
  ExpectedFontSha = '236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12';
  { SHA-256 of sorted ASCII "code:decimalPua:glyph" + LF per sign;
    formatting/ordering the JSON does not change this manifest binding. }
  ExpectedBindingSha = '702e55e1ec0c15d618060195d5323479c5d08d87b81978de277c57adb1b512db';
  ExpectedCount = 332;
  ExpectedFontBytes = 2285192;

function DefaultSignAssetDir: string;
begin
  Result := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), 'ru-signs-font'))
end;

function IsCode(const S: string): Boolean;
var
  I: Integer;
  NeedDigit: Boolean;
begin
  NeedDigit := True;
  for I := 1 to Length(S) do
    if CharInSet(S[I], ['0' .. '9']) then
      NeedDigit := False
    else if (S[I] = '.') and not NeedDigit then
      NeedDigit := True
    else
      Exit(False);
  Result := not NeedDigit;
end;

function NumericCompare(const A, B: string): Integer;
var
  ASeg, BSeg: TArray<string>;
  I, N, StartA, StartB, DigitsA, DigitsB, Cmp: Integer;
  LeftPart, RightPart: string;
begin
  ASeg := A.Split(['.']);
  BSeg := B.Split(['.']);
  N := Length(ASeg);
  if Length(BSeg) < N then
    N := Length(BSeg);
  for I := 0 to N - 1 do
  begin
    LeftPart := ASeg[I];
    RightPart := BSeg[I];
    StartA := 1;
    StartB := 1;
    while (StartA < Length(LeftPart)) and (LeftPart[StartA] = '0') do
      Inc(StartA);
    while (StartB < Length(RightPart)) and (RightPart[StartB] = '0') do
      Inc(StartB);
    DigitsA := Length(LeftPart) - StartA + 1;
    DigitsB := Length(RightPart) - StartB + 1;
    if DigitsA < DigitsB then
      Exit(-1);
    if DigitsA > DigitsB then
      Exit(1);
    Cmp := CompareStr(Copy(LeftPart, StartA, DigitsA), Copy(RightPart, StartB, DigitsB));
    if Cmp <> 0 then
      Exit(Cmp);
  end;
  if Length(ASeg) < Length(BSeg) then
    Exit(-1);
  if Length(ASeg) > Length(BSeg) then
    Exit(1);
  Result := CompareStr(A, B);
end;

constructor TRuneSignCatalog.Create(const AAssetDir: string);
begin
  inherited Create;
  LoadAssets(TPath.Combine(AAssetDir, 'RuSignsFont-Regular.ttf'), TPath.Combine(AAssetDir, 'signs-catalog.json'))
end;

constructor TRuneSignCatalog.Create(const AFontPath, ACatalogPath: string);
begin
  inherited Create;
  LoadAssets(AFontPath, ACatalogPath)
end;

procedure TRuneSignCatalog.LoadAssets(const AFontPath, ACatalogPath: string);
var
  Root: TJSONValue;
  J: TJSONObject;
  A: TJSONArray;
  Row: TJSONValue;
  I, Cp: Integer;
  Seen: TDictionary<Integer, Boolean>;
  CatPath: string;
  Item: TRuneSignEntry;
  Lines: TStringBuilder;
  FS: TFileStream;
  FontSnapshot: TBytesStream;
  CatBytes: TBytes;
begin
  FByCode := TDictionary<string, Integer>.Create(TStringComparer.Ordinal);
  FFontPath := TPath.GetFullPath(AFontPath);
  CatPath := TPath.GetFullPath(ACatalogPath);
  FAssetDir := ExtractFileDir(CatPath);
  if not TFile.Exists(CatPath) then
    raise ERuneSignAssetError.Create('Missing catalog: ' + CatPath);
  if not TFile.Exists(FFontPath) then
    raise ERuneSignAssetError.Create('Missing font: ' + FFontPath);
  FS := TFileStream.Create(FFontPath, fmOpenRead or fmShareDenyWrite);
  try
    if FS.Size <> ExpectedFontBytes then
      raise ERuneSignAssetError.Create('Unexpected TTF size: ' + FFontPath);
    SetLength(FFontData, ExpectedFontBytes);
    FS.ReadBuffer(FFontData[0], Length(FFontData));
  finally
    FS.Free
  end;
  FontSnapshot := TBytesStream.Create(FFontData);
  try
    if not SameText(ExpectedFontSha, THashSHA2.GetHashString(FontSnapshot)) then
      raise ERuneSignAssetError.Create('This TTF does not match the verified specimen snapshot: ' + FFontPath);
  finally
    FontSnapshot.Free
  end;
  FS := TFileStream.Create(CatPath, fmOpenRead or fmShareDenyWrite);
  try
    if (FS.Size <= 0) or (FS.Size > 1048576) then
      raise ERuneSignAssetError.Create('Unexpected catalog size: ' + CatPath);
    SetLength(CatBytes, Integer(FS.Size));
    FS.ReadBuffer(CatBytes[0], Length(CatBytes));
  finally
    FS.Free
  end;
  Root := TJSONObject.ParseJSONValue(CatBytes, 0);
  try
    if not(Root is TJSONObject) then
      raise ERuneSignAssetError.Create('Invalid specimen JSON');
    J := TJSONObject(Root);
    if not SameText(J.GetValue<string>('ttf_sha256'), ExpectedFontSha) or (J.GetValue<Integer>('catalog_version') <> 1) or (J.GetValue<Integer>('sign_count') <> ExpectedCount) then
      raise ERuneSignAssetError.Create('Catalog and font metadata do not match');
    FFamily := J.GetValue<string>('ttf_family');
    if (FFamily <> 'RuSignsFont Hybrid') or (J.GetValue<string>('font_style') <> 'Regular') then
      raise ERuneSignAssetError.Create('Unexpected font family/style');
    A := J.GetValue<TJSONArray>('signs');
    if A.Count <> ExpectedCount then
      raise ERuneSignAssetError.Create('Incomplete road-sign catalog');
    SetLength(FItems, A.Count);
    Seen := TDictionary<Integer, Boolean>.Create;
    try
      for I := 0 to A.Count - 1 do
      begin
        Row := A.Items[I];
        Item.Code := Row.GetValue<string>('code');
        Cp := Row.GetValue<Integer>('pua');
        Item.Glyph := Row.GetValue<string>('glyph');
        Item.Codepoint := Cp;
        if (Length(Item.Code) > 64) or not IsCode(Item.Code) or (Item.Glyph <> 'sign_' + Item.Code) or (Cp < $E000) or (Cp > $E14B) or Seen.ContainsKey(Cp) then
          raise ERuneSignAssetError.CreateFmt('Invalid sign binding at row %d', [I]);
        Seen.Add(Cp, True);
        FItems[I] := Item;
      end;
    finally
      Seen.Free
    end;
    TArray.Sort<TRuneSignEntry>(FItems, TComparer<TRuneSignEntry>.Construct(
      function(const Left, Right: TRuneSignEntry): Integer
      begin
        Result := NumericCompare(Left.Code, Right.Code)
      end));
    Lines := TStringBuilder.Create;
    try
      for I := 0 to High(FItems) do
      begin
        if FByCode.ContainsKey(FItems[I].Code) then
          raise ERuneSignAssetError.Create('Duplicate sign code: ' + FItems[I].Code);
        FByCode.Add(FItems[I].Code, I);
        Lines.Append(FItems[I].Code).Append(':').Append(IntToStr(FItems[I].Codepoint)).Append(':').Append(FItems[I].Glyph).Append(#10);
      end;
      if not SameText(ExpectedBindingSha, THashSHA2.GetHashString(Lines.ToString)) then
        raise ERuneSignAssetError.Create('Catalog bindings do not match the verified specimen');
    finally
      Lines.Free
    end;
  finally
    Root.Free
  end;
end;

destructor TRuneSignCatalog.Destroy;
begin
  FByCode.Free;
  inherited
end;

function TRuneSignCatalog.GetCount: Integer;
begin
  Result := Length(FItems)
end;

function TRuneSignCatalog.GetItem(Index: Integer): TRuneSignEntry;
begin
  if (Index < 0) or (Index >= Length(FItems)) then
    raise EArgumentOutOfRangeException.Create('Sign index out of bounds');
  Result := FItems[Index];
end;

function TRuneSignCatalog.IndexOfCode(const Code: string): Integer;
begin
  if not FByCode.TryGetValue(Code, Result) then
    Result := -1
end;

{ Match ECMAScript String.trim and /\s/ in the specimen. Notably U+FEFF is
  whitespace there, while U+0085 is not. }
function SpecimenSpace(C: Char): Boolean;
begin
  case Ord(C) of
    9 .. 13, $20, $A0, $1680, $2000 .. $200A, $2028, $2029, $202F, $205F, $3000, $FEFF:
      Exit(True);
  end;
  Result := False;
end;

function TRuneSignCatalog.Filter(const Query: string): TArray<Integer>;
var
  I, N, First, Last: Integer;
  Q: string;
begin
  First := 1;
  Last := Length(Query);
  while (First <= Last) and SpecimenSpace(Query[First]) do
    Inc(First);
  while (Last >= First) and SpecimenSpace(Query[Last]) do
    Dec(Last);
  Result := nil;
  Q := Copy(Query, First, Last - First + 1);
  SetLength(Result, Count);
  N := 0;
  for I := 0 to Count - 1 do
    if (Q = '') or FItems[I].Code.Contains(Q) then
    begin
      Result[N] := I;
      Inc(N)
    end;
  SetLength(Result, N);
end;

function TRuneSignCatalog.Validate(const Input: string; out ValidCodes, InvalidCodes: TArray<string>): Boolean;
var
  A, B: TList<string>;
  I, Start: Integer;
  Tok: string;
begin
  A := TList<string>.Create;
  try
    B := TList<string>.Create;
    try
      I := 1;
      while I <= Length(Input) do
      begin
        while (I <= Length(Input)) and SpecimenSpace(Input[I]) do
          Inc(I);
        Start := I;
        while (I <= Length(Input)) and not SpecimenSpace(Input[I]) do
          Inc(I);
        if I > Start then
        begin
          Tok := Copy(Input, Start, I - Start);
          if IsCode(Tok) and (IndexOfCode(Tok) >= 0) then
            A.Add(Tok)
          else
            B.Add(Tok);
        end;
      end;
      ValidCodes := A.ToArray;
      InvalidCodes := B.ToArray;
      Result := B.Count = 0;
    finally
      B.Free
    end;
  finally
    A.Free
  end;
end;

function TRuneSignCatalog.PuaText(const Code: string): string;
var
  I: Integer;
begin
  I := IndexOfCode(Code);
  if I < 0 then
    Result := ''
  else
    Result := Char(FItems[I].Codepoint)
end;

function TRuneSignCatalog.FontBytes: TBytes;
begin
  Result := Copy(FFontData)
end;

end.
