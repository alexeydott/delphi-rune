// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxDrawing;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Types, System.UITypes, FMX.Types, FMX.Graphics, RuneSignCatalog;

type
  /// <summary>Result of painting the actual ligature and PUA through the active FMX font renderer.</summary>
  TSignPaintCheck = record
    SameInk, HasInk, HasColor: Boolean;
    InkPixels, ColorPixels, DifferentPixels: Integer;
  end;

  /// <summary>Paint live Unicode text with the private face. In ligature mode the caller supplies the original code, never a pre-mapped glyph.</summary>
procedure PaintSign(Canvas: TCanvas; const Bounds: TRectF; const Family, Text: string; Size: Single; Wrap: Boolean = False; Align: TTextAlign = TTextAlign.Center; VisibleStart: Single = 0;
  VisibleWidth: Single = 0);
/// <summary>Compare two native FMX renderings at the same origin. Table presence alone is not proof of colour or shaping.</summary>
function CheckSignPaint(const Catalog: TRuneSignCatalog; Index: Integer): TSignPaintCheck;

implementation

uses System.SysUtils, System.Math, FMX.TextLayout, RuSignsFmxPrivateFace;

procedure PaintSign(Canvas: TCanvas; const Bounds: TRectF; const Family, Text: string; Size: Single; Wrap: Boolean; Align: TTextAlign; VisibleStart, VisibleWidth: Single);
var
  L: TTextLayout;
begin
  if Text.IsEmpty or Bounds.IsEmpty then
    Exit;
  if ExplicitPrivateFace then
  begin
    PaintPrivateFace(Canvas, Bounds, Text, Size, Align, VisibleStart, VisibleWidth);
    Exit
  end;
  L := TTextLayoutManager.TextLayoutByCanvas(Canvas.ClassType).Create(Canvas);
  try
    L.BeginUpdate;
    try
      L.TopLeft := Bounds.TopLeft;
      L.MaxSize := PointF(Bounds.Width, Bounds.Height);
      L.Font.Family := Family;
      L.Font.Size := Size;
      L.Color := $FF17202F;
      L.HorizontalAlign := Align;
      L.VerticalAlign := TTextAlign.Center;
      L.Trimming := TTextTrimming.None;
      L.WordWrap := Wrap;
      L.Text := Text;
    finally
      L.EndUpdate
    end;
    L.RenderLayout(Canvas);
  finally
    L.Free
  end;
end;

function CheckSignPaint(const Catalog: TRuneSignCatalog; Index: Integer): TSignPaintCheck;
const
  Side = 120;
var
  A, B: TBitmap;
  MA, MB: TBitmapData;
  X, Y, Lo, Hi: Integer;
  P, Q: TAlphaColorRec;
  Code: string;
  procedure Render(Bmp: TBitmap; const S: string);
  begin
    if not Bmp.Canvas.BeginScene then
      raise EInvalidOpException.Create('FMX cannot start font probe');
    try
      Bmp.Canvas.Clear(TAlphaColors.White);
      PaintSign(Bmp.Canvas, RectF(0, 0, Side, Side), Catalog.Family, S, 64);
    finally
      Bmp.Canvas.EndScene
    end;
  end;

begin
  Result := Default (TSignPaintCheck);
  Code := Catalog[Index].Code;
  A := TBitmap.Create(Side, Side);
  try
    B := TBitmap.Create(Side, Side);
    try
      Render(A, Code);
      Render(B, Catalog.PuaText(Code));
      if not A.Map(TMapAccess.Read, MA) then
        raise EInvalidOpException.Create('Cannot map ligature probe');
      try
        if not B.Map(TMapAccess.Read, MB) then
          raise EInvalidOpException.Create('Cannot map PUA probe');
        try
          for Y := 0 to Side - 1 do
            for X := 0 to Side - 1 do
            begin
              P.Color := MA.GetPixel(X, Y);
              Q.Color := MB.GetPixel(X, Y);
              if P.Color <> Q.Color then
                Inc(Result.DifferentPixels);
              Lo := Min(P.R, Min(P.G, P.B));
              Hi := Max(P.R, Max(P.G, P.B));
              if Lo < 225 then
                Inc(Result.InkPixels);
              { Text ink itself has 24 units of chroma. Demand much more to avoid false colour from antialiasing. }
              if (Hi - Lo > 68) and (Lo < 190) then
                Inc(Result.ColorPixels);
            end;
        finally
          B.Unmap(MB)
        end;
      finally
        A.Unmap(MA)
      end;
    finally
      B.Free
    end;
  finally
    A.Free
  end;
  Result.HasInk := Result.InkPixels > 30;
  Result.HasColor := Result.ColorPixels > 18;
  Result.SameInk := Result.HasInk and (Result.DifferentPixels = 0);
end;

end.
