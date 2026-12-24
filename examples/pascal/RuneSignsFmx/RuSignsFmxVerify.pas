// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxVerify;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneSignCatalog;

/// <summary>Exercise the real private DirectWrite run plus the application's FMX pixel path for every sign; write a CSV, returning False if shaping fails.</summary>
function VerifyFmxSigns(Catalog: TRuneSignCatalog; const FileName: string): Boolean;

implementation

uses System.Classes, System.SysUtils, System.Win.ComObj, System.Generics.Collections,
  Winapi.Windows, Winapi.D2D1, FMX.Canvas.D2D, FMX.FontManager, FMX.FontManager.Win, RuSignsFmxDrawing;

function ClusterCount(const F: IDWriteFactory; const Format: IDWriteTextFormat; const Code: string; Liga: Boolean): Integer;
var
  L: IDWriteTextLayout;
  T: IDWriteTypography;
  Feature: TDWriteFontFeature;
  R: TDWriteTextRange;
  N: Cardinal;
  A: TArray<TDWriteClusterMetrics>;
begin
  OleCheck(F.CreateTextLayout(PWideChar(Code), Length(Code), Format, 1000, 120, L));
  OleCheck(F.CreateTypography(T));
  Feature.nameTag := DWRITE_FONT_FEATURE_TAG_STANDARD_LIGATURES;
  Feature.parameter := Ord(Liga);
  OleCheck(T.AddFontFeature(Feature));
  R.startPosition := 0;
  R.length := Length(Code);
  OleCheck(L.SetTypography(T, R));
  SetLength(A, Length(Code) + 1);
  N := 0;
  OleCheck(L.GetClusterMetrics(@A[0], Length(A), N));
  Result := Integer(N);
end;

function VerifyFmxSigns(Catalog: TRuneSignCatalog; const FileName: string): Boolean;
var
  I, OnClusters, OffClusters: Integer;
  P: TSignPaintCheck;
  Entry: TRuneSignEntry;
  S: TStringList;
  CollFactory: IFontCollectionFactoryDW;
  F: IDWriteFactory;
  Collection: IDWriteFontCollection;
  Format: IDWriteTextFormat;
  FileIndex: Cardinal;
  Found: BOOL;
begin
  if not Supports(TFontManager.Service, IFontCollectionFactoryDW, CollFactory) then
    raise ERuneSignAssetError.Create('Private FMX DirectWrite collection is unavailable');
  Collection := CollFactory.CreateCustomFontCollection;
  if Collection = nil then
    raise ERuneSignAssetError.Create('Missing private DirectWrite collection');
  OleCheck(Collection.FindFamilyName(PWideChar(Catalog.Family), FileIndex, Found));
  if not Found then
    raise ERuneSignAssetError.Create('Private DirectWrite family not found: ' + Catalog.Family);
  F := TCustomCanvasD2D.SharedDWriteFactory;
  OleCheck(F.CreateTextFormat(PWideChar(Catalog.Family), Collection, DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, 64, 'ru-RU', Format));
  Result := True;
  S := TStringList.Create;
  try
    S.Add('code,pua,ink_pixels,color_pixels,different_pixels,liga_on_clusters,liga_off_clusters,pass');
    for I := 0 to Catalog.Count - 1 do
    begin
      Entry := Catalog[I];
      P := CheckSignPaint(Catalog, I);
      OnClusters := ClusterCount(F, Format, Entry.Code, True);
      OffClusters := ClusterCount(F, Format, Entry.Code, False);
      S.Add(System.SysUtils.Format('%s,U+%s,%d,%d,%d,%d,%d,%s', [Entry.Code, IntToHex(Entry.Codepoint, 4), P.InkPixels, P.ColorPixels, P.DifferentPixels, OnClusters, OffClusters,
        BoolToStr(P.SameInk and (OnClusters = 1) and (OffClusters = Length(Entry.Code)), True)]));
      Result := Result and P.SameInk and (OnClusters = 1) and (OffClusters = Length(Entry.Code));
    end;
    S.SaveToFile(FileName, TEncoding.UTF8);
  finally
    S.Free
  end;
end;

end.
