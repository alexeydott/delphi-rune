// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxPrivateFace;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Types, FMX.Types, FMX.Graphics;

/// <summary>Detect FMX's system-family-name collision. If needed, bind the specimen to a DirectWrite collection containing only the registered private font.</summary>
procedure ConfigurePrivateFace(const Family: string; Force: Boolean);
/// <summary>Release the process-local DirectWrite collection before FMX services shut down.</summary>
procedure ClosePrivateFace;
/// <summary>True when the usual FMX system-first family lookup must not be used.</summary>
function ExplicitPrivateFace: Boolean;
/// <summary>Measure in the same private collection that will draw the text.</summary>
function PrivateTextWidth(const Text: string; Em: Single): Single;
/// <summary>Draw live OpenType text with explicit private collection, including visible slicing for long previews.</summary>
procedure PaintPrivateFace(Canvas: TCanvas; const Bounds: TRectF; const Text: string; Em: Single; Align: TTextAlign; VisibleStart, VisibleWidth: Single);

implementation

uses System.SysUtils, System.Math, System.Win.ComObj, Winapi.Windows, Winapi.D2D1,
  Winapi.DXGIFormat, Winapi.Wincodec, FMX.Canvas.D2D, FMX.FontManager, FMX.FontManager.Win, RuneSignCatalog;

var
  Current: IDWriteFontCollection;
  Name: string;

procedure ClosePrivateFace;
begin
  Current := nil;
  Name := ''
end;

function ExplicitPrivateFace: Boolean;
begin
  Result := Current <> nil
end;

procedure ConfigurePrivateFace(const Family: string; Force: Boolean);
var
  F: IDWriteFactory;
  SystemCollection, PrivateCollection: IDWriteFontCollection;
  I: Cardinal;
  Found: BOOL;
  Provider: IFontCollectionFactoryDW;
begin
  ClosePrivateFace;
  F := TCustomCanvasD2D.SharedDWriteFactory;
  OleCheck(F.GetSystemFontCollection(SystemCollection));
  OleCheck(SystemCollection.FindFamilyName(PWideChar(Family), I, Found));
  if not(Force or Found) then
    Exit;
  if not Supports(TFontManager.Service, IFontCollectionFactoryDW, Provider) then
    raise ERuneSignAssetError.Create('Cannot isolate this privately loaded font from the installed same-name family');
  PrivateCollection := Provider.CreateCustomFontCollection;
  if PrivateCollection = nil then
    raise ERuneSignAssetError.Create('Cannot bind the private DirectWrite font collection');
  OleCheck(PrivateCollection.FindFamilyName(PWideChar(Family), I, Found));
  if not Found then
    raise ERuneSignAssetError.Create('The private DirectWrite collection does not contain ' + Family);
  Current := PrivateCollection;
  Name := Family;
end;

function MakeLayout(const Text: string; Em, W, H: Single; Align: TTextAlign): IDWriteTextLayout;
var
  F: IDWriteFactory;
  Fmt: IDWriteTextFormat;
  Typography: IDWriteTypography;
  Feature: TDwriteFontFeature;
  R: TDWriteTextRange;
  OnOff: Cardinal;
begin
  F := TCustomCanvasD2D.SharedDWriteFactory;
  OleCheck(F.CreateTextFormat(PWideChar(Name), Current, DWRITE_FONT_WEIGHT_REGULAR, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, Em, 'ru-RU', Fmt));
  OleCheck(Fmt.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP));
  if Align = TTextAlign.Center then
    OleCheck(Fmt.SetTextAlignment(DWRITE_TEXT_ALIGNMENT_CENTER))
  else
    OleCheck(Fmt.SetTextAlignment(DWRITE_TEXT_ALIGNMENT_LEADING));
  OleCheck(Fmt.SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER));
  OleCheck(F.CreateTextLayout(PWideChar(Text), Length(Text), Fmt, W, H, Result));
  if Text <> '' then
  begin
    { PUA grids contain exactly one direct character; text/code runs use GSUB. }
    OnOff := Ord(not((Length(Text) = 1) and (Ord(Text[1]) >= $E000) and (Ord(Text[1]) <= $F8FF)));
    OleCheck(F.CreateTypography(Typography));
    Feature.nameTag := DWRITE_FONT_FEATURE_TAG_STANDARD_LIGATURES;
    Feature.parameter := OnOff;
    OleCheck(Typography.AddFontFeature(Feature));
    R.startPosition := 0;
    R.length := Length(Text);
    OleCheck(Result.SetTypography(Typography, R));
  end;
end;

function PrivateTextWidth(const Text: string; Em: Single): Single;
var
  L: IDWriteTextLayout;
  M: TDwriteTextMetrics;
begin
  L := MakeLayout(Text, Em, 10000000, Em * 3, TTextAlign.Leading);
  OleCheck(L.GetMetrics(M));
  Result := M.widthIncludingTrailingWhitespace;
end;

procedure PaintPrivateFace(Canvas: TCanvas; const Bounds: TRectF; const Text: string; Em: Single; Align: TTextAlign; VisibleStart, VisibleWidth: Single);
var
  L: IDWriteTextLayout;
  Wic: IWICBitmap;
  Target: ID2D1RenderTarget;
  Brush: ID2D1SolidColorBrush;
  Props: TD2D1RenderTargetProperties;
  Origin: TD2D1Point2F;
  Ink: TD2D1ColorF;
  B: FMX.Graphics.TBitmap;
  Data: TBitmapData;
  W, H: Integer;
  K, Start, Stop, TileW: Single;
  Dest: TRectF;
begin
  if Text.IsEmpty or Bounds.IsEmpty then
    Exit;
  K := Max(1, Canvas.Scale);
  Start := EnsureRange(VisibleStart, 0.0, Double(Bounds.Width));
  if VisibleWidth > 0 then
    Stop := Min(Bounds.Width, Start + VisibleWidth)
  else
    Stop := Bounds.Width;
  if Start >= Stop then
    Exit;
  H := Max(1, Ceil(Bounds.Height * K));
  L := MakeLayout(Text, Em, Bounds.Width, Bounds.Height, Align);
  Props := D2D1RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE, D2D1PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96 * K, 96 * K);
  Ink := D2D1ColorF(23 / 255, 32 / 255, 47 / 255, 1);
  while Start < Stop - 0.01 do
  begin
    TileW := Min(Stop - Start, 1024 / K);
    W := Max(1, Ceil(TileW * K));
    OleCheck(TCustomBitmapCodecWIC.ImagingFactory.CreateBitmap(W, H, @GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnLoad, Wic));
    OleCheck(TCustomCanvasD2D.SharedFactory.CreateWicBitmapRenderTarget(Wic, Props, Target));
    OleCheck(Target.CreateSolidColorBrush(Ink, nil, Brush));
    Origin.x := -Start;
    Origin.y := 0;
    Target.BeginDraw;
    Target.Clear(D2D1ColorF(0, 0, 0, 0));
    Target.DrawTextLayout(Origin, L, Brush, D2D1_DRAW_TEXT_OPTIONS_CLIP or D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
    OleCheck(Target.EndDraw);
    Brush := nil;
    Target := nil;
    B := FMX.Graphics.TBitmap.Create(W, H);
    try
      if not B.Map(TMapAccess.Write, Data) then
        raise EInvalidOpException.Create('Cannot map private glyph surface');
      try
        if Data.PixelFormat <> TPixelFormat.BGRA then
          raise EInvalidOpException.Create('Unexpected FMX Windows bitmap pixel format');
        OleCheck(Wic.CopyPixels(nil, Data.Pitch, Data.Pitch * H, Data.Data));
      finally
        B.Unmap(Data)
      end;
      Dest := RectF(Bounds.Left + Start, Bounds.Top, Bounds.Left + Start + W / K, Bounds.Top + H / K);
      Canvas.DrawBitmap(B, RectF(0, 0, W, H), Dest, 1, True);
    finally
      B.Free;
      Wic := nil
    end;
    Start := Start + TileW;
  end;
end;

end.
