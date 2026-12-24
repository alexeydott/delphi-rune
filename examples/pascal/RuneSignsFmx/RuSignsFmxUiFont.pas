// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxUiFont;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Load the pinned Inter Regular beside the EXE, without adding it to Windows. Returns the family key to use for all UI text.</summary>
/// <remarks>Windows FMX may prefer an installed family. On collision the same verified outlines are registered under a process-local alias.</remarks>
function LoadPrivateUiFont(const FileName: string; ForceAlias: Boolean): string;

implementation

uses System.Classes, System.SysUtils, System.Hash, System.Win.ComObj, Winapi.Windows, Winapi.D2D1,
  FMX.Canvas.D2D, FMX.FontManager, FMX.FontManager.Win, RuneSignCatalog;

const
  UiHash = '40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82';
  UiBytes = 411640;

function BE16(const D: TBytes; P: Integer): Cardinal; inline;
begin
  Result := (Cardinal(D[P]) shl 8) or D[P + 1]
end;

function BE32(const D: TBytes; P: Integer): Cardinal; inline;
begin
  Result := (BE16(D, P) shl 16) or BE16(D, P + 2)
end;

procedure Write32(var D: TBytes; P: Integer; V: Cardinal); inline;
begin
  D[P] := Byte(V shr 24);
  D[P + 1] := Byte(V shr 16);
  D[P + 2] := Byte(V shr 8);
  D[P + 3] := Byte(V)
end;

function PadSum(const D: TBytes; Start, Len: Integer): Cardinal;
var
  I: Integer;
  Sum: UInt64;
begin
  Sum := 0;
  for I := 0 to Len - 1 do
    Sum := Sum + (UInt64(D[Start + I]) shl (24 - 8 * (I mod 4)));
  Result := Cardinal(Sum and UInt64($FFFFFFFF));
end;

procedure RenameKnownInter(var D: TBytes; const Alias: string);
var
  I, J, T, NameOff, HeadOff, NameDir, NameLen, Rec, Off, Len, K: Integer;
  Orig: string;
  Match: Boolean;
begin
  { Only the validated, pinned SFNT is accepted upstream. This keeps the private
    alias the same width, changing four name records, not outlines, metrics,
    cmap, GSUB or the license. Repair both sfnt-level checksums. }
  NameOff := -1;
  HeadOff := -1;
  NameDir := -1;
  NameLen := 0;
  for I := 0 to Integer(BE16(D, 4)) - 1 do
  begin
    T := 12 + I * 16;
    case BE32(D, T) of
      $68656164:
        HeadOff := Integer(BE32(D, T + 8));
      $6E616D65:
        begin
          NameDir := T;
          NameOff := Integer(BE32(D, T + 8));
          NameLen := Integer(BE32(D, T + 12))
        end;
    end;
  end;
  if (Length(Alias) <> 5) or (NameOff < 0) or (HeadOff < 0) then
    raise ERuneSignAssetError.Create('Unexpected Inter SFNT name table');
  Orig := 'Inter';
  for I := 0 to Integer(BE16(D, NameOff + 2)) - 1 do
  begin
    Rec := NameOff + 6 + I * 12;
    if (BE16(D, Rec) <> 3) or not(BE16(D, Rec + 6) in [1, 3, 4, 6, 16, 18, 21]) then
      Continue;
    Len := Integer(BE16(D, Rec + 8));
    Off := NameOff + Integer(BE16(D, NameOff + 4)) + Integer(BE16(D, Rec + 10));
    for J := 0 to Len div 2 - Length(Orig) do
    begin
      Match := True;
      for K := 1 to Length(Orig) do
        if BE16(D, Off + 2 * (J + K - 1)) <> Ord(Orig[K]) then
        begin
          Match := False;
          Break
        end;
      if Match then
        for K := 1 to Length(Alias) do
          D[Off + 2 * (J + K - 1) + 1] := Byte(Ord(Alias[K]));
    end;
  end;
  Write32(D, NameDir + 4, PadSum(D, NameOff, NameLen));
  Write32(D, HeadOff + 8, 0);
  Write32(D, HeadOff + 8, Cardinal((UInt64($1B1B0AFBA) - PadSum(D, 0, Length(D))) and UInt64($FFFFFFFF)));
end;

function LoadPrivateUiFont(const FileName: string; ForceAlias: Boolean): string;
var
  F: TFileStream;
  B: TBytes;
  S: TBytesStream;
  Factory: IDWriteFactory;
  Sys, Priv: IDWriteFontCollection;
  Provider: IFontCollectionFactoryDW;
  Ix: Cardinal;
  Found: BOOL;
  N: Integer;
  function InSystem(const AName: string): Boolean;
  begin
    OleCheck(Sys.FindFamilyName(PWideChar(AName), Ix, Found));
    Result := Found
  end;
  procedure RegisterBytes;
  begin
    S := TBytesStream.Create(B);
    try
      if not TFontManager.AddCustomFontFromStream(S) then
        raise ERuneSignAssetError.Create('Cannot register private UI font: ' + Result);
    finally
      S.Free
    end;
    Priv := Provider.CreateCustomFontCollection;
    if Priv = nil then
      raise ERuneSignAssetError.Create('Private Inter collection is unavailable');
    OleCheck(Priv.FindFamilyName(PWideChar(Result), Ix, Found));
    if not Found then
      raise ERuneSignAssetError.Create('Verified private Inter family was not registered: ' + Result);
  end;

begin
  if not FileExists(FileName) then
    raise ERuneSignAssetError.Create('Missing UI font: ' + FileName);
  F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if F.Size <> UiBytes then
      raise ERuneSignAssetError.Create('Unexpected private Inter size: ' + FileName);
    SetLength(B, UiBytes);
    F.ReadBuffer(B[0], Length(B));
  finally
    F.Free
  end;
  S := TBytesStream.Create(B);
  try
    if not SameText(UiHash, THashSHA2.GetHashString(S)) then
      raise ERuneSignAssetError.Create('Unexpected SHA-256 for private Inter: ' + FileName)
  finally
    S.Free
  end;
  if not Supports(TFontManager.Service, IFontCollectionFactoryDW, Provider) then
    raise ERuneSignAssetError.Create('Cannot isolate private Inter');
  Factory := TCustomCanvasD2D.SharedDWriteFactory;
  OleCheck(Factory.GetSystemFontCollection(Sys));
  Result := 'Inter';
  RegisterBytes;
  if not ForceAlias and not InSystem(Result) then
    Exit;
  N := 0;
  repeat
    if N >= $10000 then
      raise ERuneSignAssetError.Create('No private Inter family alias available');
    Result := 'I' + IntToHex(N, 4);
    Inc(N);
  until not InSystem(Result) and not TFontManager.HasCustomFont(Result);
  RenameKnownInter(B, Result);
  RegisterBytes;
end;

end.
