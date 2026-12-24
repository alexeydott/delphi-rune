// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcRibbonAssets;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneMfcRibbonOutput;

type
  /// <summary>What the converter is asking for. Command images are single pre-cropped tiles; a gallery needs labelled entries, not just its source strip.</summary>
  TMfcRibbonAssetUse = (mrauSmallCommand, mrauLargeCommand, mrauGalleryTiles);

  /// <summary>Read-only source identity, not a filename. SourceSHA256 identifies the exact input; Index is zero-based or -1 for a collection.</summary>
  TMfcRibbonAssetRequest = record
    SourceSHA256, Occurrence, ResourcePath, ResourceName, ResourceValue, ControlId: UnicodeString;
    Use: TMfcRibbonAssetUse;
    Index, CellWidth, CellHeight: Integer;
  end;

  /// <summary>An explicitly supplied PNG tile. For a gallery, Key must be stable and unique within that gallery; Caption and optional Tag come from the owner, never the bitmap pixels. Supply a stable GroupKey and GroupCaption for consecutive grouped entries.</summary>
  TMfcRibbonAsset = record
    Key, Caption, Tag, GroupKey, GroupCaption: UnicodeString;
    Png: TBytes;
  end;

  /// <summary>One image for a command, or validated labelled entries for a gallery.</summary>
  TMfcRibbonAssets = array of TMfcRibbonAsset;

  /// <summary>Optional synchronous resolver. False means not supplied. Return actual PNG bytes; no filename, network location or data URL is looked up by the converter. No ownership transfer of streams or other host objects takes place.</summary>
  TMfcRibbonAssetResolver = function(const Request: TMfcRibbonAssetRequest; out Assets: TMfcRibbonAssets): Boolean of object;

  /// <summary>Per-document accounting matching the published Ribbon PNG budgets.</summary>
  TMfcRibbonAssetBudget = record
    Count, SourceBytes, Pixels: Integer end;

    /// <summary>True for an opaque MFC numeric resource number or C identifier. Paths, URLs and traversal are not resource keys.</summary>
    function MfcResourceKeyValid(const Name, Number: UnicodeString): Boolean;
    /// <summary>True for a bounded portable owner tile key. The converter scopes it under the generated gallery occurrence ID.</summary>
    function MfcTileKeyValid(const Key: UnicodeString): Boolean;
    /// <summary>Check a bounded static PNG container (signature, dimensions, CRCs, ordering and non-animation), charge its per-document budget and encode its exact bytes as lowercase hex. The scanlines are inflated within the declared dimensions; the Rune decoder remains authoritative for final pixel rendering.</summary>
    function MfcPngHex(const Png: TBytes; var Used: TMfcRibbonAssetBudget): UnicodeString;

implementation

uses {$IFDEF FPC}Classes, ZStream{$ELSE}System.Classes, System.ZLib{$ENDIF};

function Alpha(C: WideChar): Boolean;
begin
  Result := ((C >= 'A') and (C <= 'Z')) or ((C >= 'a') and (C <= 'z'))
end;

function MfcResourceKeyValid(const Name, Number: UnicodeString): Boolean;
var
  I, Code: Integer;
begin
  Result := False;
  if (Name = '') and (Number = '') then
    Exit;
  if Name <> '' then
  begin
    if (Length(Name) > 127) or not(Alpha(Name[1]) or (Name[1] = '_')) then
      Exit;
    for I := 2 to Length(Name) do
      if not(Alpha(Name[I]) or (Name[I] = '_') or ((Name[I] >= '0') and (Name[I] <= '9'))) then
        Exit;
  end;
  if Number <> '' then
  begin
    if Length(Number) > 5 then
      Exit;
    Code := 0;
    for I := 1 to Length(Number) do
    begin
      if (Number[I] < '0') or (Number[I] > '9') then
        Exit;
      Code := Code * 10 + Ord(Number[I]) - 48
    end;
    if Code > 65535 then
      Exit
  end;
  Result := True
end;

function MfcTileKeyValid(const Key: UnicodeString): Boolean;
var
  I: Integer;
  C: WideChar;
begin
  Result := False;
  if (Key = '') or (Length(Key) > 64) then
    Exit;
  for I := 1 to Length(Key) do
  begin
    C := Key[I];
    if not(Alpha(C) or ((C >= '0') and (C <= '9')) or (C = '_') or (C = '-') or (C = '.')) then
      Exit
  end;
  Result := True
end;

function U32BE(const B: TBytes; P: Integer): Cardinal;
begin
  Result := (Cardinal(B[P]) shl 24) or (Cardinal(B[P + 1]) shl 16) or (Cardinal(B[P + 2]) shl 8) or Cardinal(B[P + 3])
end;

function ChunkCRC(const B: TBytes; P, N: Integer): Cardinal;
var
  I, J: Integer;
  V: Cardinal;
begin
  V := High(Cardinal);
  for I := P to P + N - 1 do
  begin
    V := V xor B[I];
    for J := 1 to 8 do
      if (V and 1) <> 0 then
        V := (V shr 1) xor Cardinal($EDB88320)
      else
        V := V shr 1
  end;
  Result := not V
end;

procedure CheckPngPixels(const Png: TBytes; W, H, Depth, Clr, Interlace: Integer);
type
  TInflate = {$IFDEF FPC}ZStream.TDecompressionStream{$ELSE}System.ZLib.TZDecompressionStream{$ENDIF};
const
  X0: array [0 .. 6] of Integer = (0, 4, 0, 2, 0, 1, 0);
  Y0: array [0 .. 6] of Integer = (0, 0, 4, 0, 2, 0, 1);
  DX: array [0 .. 6] of Integer = (8, 8, 4, 4, 2, 2, 1);
  DY: array [0 .. 6] of Integer = (8, 8, 8, 4, 4, 2, 2);
var
  C: TMemoryStream;
  Z: TInflate;
  Pos, N, Chan, I: Integer;
  Row: array [0 .. 2048] of Byte;
  procedure Pass(A, B, SX, SY: Integer);
  var
    PW, PH, Line, K, Used, R: Integer;
  begin
    if (W <= A) or (H <= B) then
      Exit;
    PW := (W - A + SX - 1) div SX;
    PH := (H - B + SY - 1) div SY;
    Line := 1 + (PW * Chan * Depth + 7) div 8;
    for K := 1 to PH do
    begin
      Used := 0;
      repeat
        R := Z.Read(Row[Used], Line - Used);
        if R <= 0 then
          raise EMfcConversionError.Create('Truncated owner PNG pixels');
        Inc(Used, R)
      until Used = Line;
      if Row[0] > 4 then
        raise EMfcConversionError.Create('Invalid owner PNG row filter')
    end
  end;

begin
  // At 256x256 RGBA16 we consume at most 513 KiB across all rows; never
  // expand an arbitrary compressed payload before checking its declared size.
  case Clr of
    0, 3:
      Chan := 1;
    2:
      Chan := 3;
    4:
      Chan := 2;
    6:
      Chan := 4;
  else
    raise EMfcConversionError.Create('Invalid owner PNG color type')
  end;
  C := TMemoryStream.Create;
  try
    Pos := 8;
    while Pos < Length(Png) do
    begin
      N := Integer(U32BE(Png, Pos));
      if (U32BE(Png, Pos + 4) = $49444154) and (N > 0) then
        C.WriteBuffer(Png[Pos + 8], N);
      Inc(Pos, 12 + N)
    end;
    C.Position := 0;
    try
      Z := TInflate.Create(C);
      try
        if Interlace = 0 then
          Pass(0, 0, 1, 1)
        else
          for I := 0 to 6 do
            Pass(X0[I], Y0[I], DX[I], DY[I]);
        if Z.Read(Row[0], 1) <> 0 then
          raise EMfcConversionError.Create('Owner PNG expands beyond declared dimensions')
      finally
        Z.Free
      end
    except
      on E: EOutOfMemory do
        raise;
      on E: EMfcConversionError do
        raise;
      on E: Exception do
        raise EMfcConversionError.Create('Invalid compressed owner PNG pixels')
    end
  finally
    C.Free
  end
end;

function MfcPngHex(const Png: TBytes; var Used: TMfcRibbonAssetBudget): UnicodeString;
const
  Sig: array [0 .. 7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);
  Digits: UnicodeString = '0123456789abcdef';
  MaxPixels = 1179648;
var
  L, P, N, I, W, H, Clr, Depth: Integer;
  Dim, T: Cardinal;
  Header, Idat, Ended, Palette, IdatClosed: Boolean;
  procedure Invalid(const Why: UnicodeString);
  begin
    raise EMfcConversionError.Create('Invalid owner PNG: ' + Why)
  end;
  function DepthValid: Boolean;
  begin
    case Clr of
      0:
        Result := Depth in [1, 2, 4, 8, 16];
      2, 4, 6:
        Result := Depth in [8, 16];
      3:
        Result := Depth in [1, 2, 4, 8];
    else
      Result := False
    end
  end;

begin
  L := Length(Png);
  if (L < 45) or (L > 65536) then
    Invalid('length outside static icon limit');
  for I := 0 to 7 do
    if Png[I] <> Sig[I] then
      Invalid('signature');
  P := 8;
  Header := False;
  Idat := False;
  IdatClosed := False;
  Ended := False;
  Palette := False;
  W := 0;
  H := 0;
  Clr := -1;
  Depth := 0;
  while P < L do
  begin
    if L - P < 12 then
      Invalid('truncated chunk');
    Dim := U32BE(Png, P);
    if Dim > Cardinal(L - P - 12) then
      Invalid('chunk length');
    N := Integer(Dim);
    T := U32BE(Png, P + 4);
    if not Header and (T <> $49484452) then
      Invalid('IHDR is not first');
    if U32BE(Png, P + 8 + N) <> ChunkCRC(Png, P + 4, N + 4) then
      Invalid('CRC');
    if Idat and (T <> $49444154) then
      IdatClosed := True;
    case T of
      $49484452:
        begin // IHDR
          if Header or (N <> 13) then
            Invalid('IHDR');
          Dim := U32BE(Png, P + 8);
          if (Dim < 1) or (Dim > 256) then
            Invalid('width');
          W := Integer(Dim);
          Dim := U32BE(Png, P + 12);
          if (Dim < 1) or (Dim > 256) then
            Invalid('height');
          H := Integer(Dim);
          Depth := Png[P + 16];
          Clr := Png[P + 17];
          if not DepthValid or (Png[P + 18] <> 0) or (Png[P + 19] <> 0) or (Png[P + 20] > 1) then
            Invalid('unsupported IHDR fields');
          Header := True
        end;
      $504C5445:
        begin // PLTE
          if Palette or Idat or (N = 0) or (N > 768) or (N mod 3 <> 0) or (Clr in [0, 4]) then
            Invalid('PLTE');
          if (Clr = 3) and (N div 3 > 1 shl Depth) then
            Invalid('palette exceeds index depth');
          Palette := True
        end;
      $49444154:
        begin // IDAT
          if IdatClosed or ((Clr = 3) and not Palette) then
            Invalid('IDAT ordering');
          Idat := True
        end;
      $49454E44:
        begin // IEND
          if not Idat or (N <> 0) or (P + 12 <> L) then
            Invalid('IEND');
          Ended := True
        end;
      $6163544C, $6663544C, $66644154:
        Invalid('animation is not a static icon');
    else
      begin
        for I := P + 4 to P + 7 do
          if not Alpha(WideChar(Png[I])) then
            Invalid('chunk type');
        if ((Png[P + 4] and 32) = 0) or ((Png[P + 6] and 32) <> 0) then
          Invalid('unsupported critical or reserved chunk')
      end
    end;
    Inc(P, 12 + N)
  end;
  if not Ended then
    Invalid('missing IEND');
  if (Used.Count < 0) or (Used.SourceBytes < 0) or (Used.Pixels < 0) or (Used.Count >= 128) or (Used.SourceBytes > 524288) or (Used.Pixels > MaxPixels) or (L > 524288 - Used.SourceBytes) or
    (W * H > MaxPixels - Used.Pixels) then
    raise EMfcConversionError.Create('Owner images exceed the bounded per-document PNG budget');
  CheckPngPixels(Png, W, H, Depth, Clr, Png[28]);
  SetLength(Result, 2 * L);
  for I := 0 to L - 1 do
  begin
    Result[2 * I + 1] := Digits[(Png[I] shr 4) + 1];
    Result[2 * I + 2] := Digits[(Png[I] and 15) + 1]
  end;
  Inc(Used.Count);
  Inc(Used.SourceBytes, L);
  Inc(Used.Pixels, W * H)
end;

end.
