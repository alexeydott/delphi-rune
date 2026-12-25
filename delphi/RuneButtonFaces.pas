// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneButtonFaces;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils,
{$ELSE}
  System.SysUtils,
{$ENDIF}
  RuneRibbon;

type
  /// <summary>Physical placement of caller-owned artwork relative to the caption.</summary>
  TRuneButtonIconPosition = (rbipLeft, rbipRight, rbipTop, rbipBottom);
  /// <summary>One stock button face. It adds no nested interactive controls or event routes.</summary>
  TRuneButtonFace = record
  private
    FPresent: Boolean;
    FIcon, FDisabledIcon: TRuneRibbonIcon;
    FSize, FGap: Integer;
    FPosition: TRuneButtonIconPosition;
    FCaptionVisible: Boolean;
    FAccessibleName: string;
  public
    /// <summary>No artwork (omit button_face in authored trees; null in a visual patch).</summary>
    class function None: TRuneButtonFace; static;
    /// <summary>Artwork in logical pixels, optional caption and optional nonempty accessible name.
    /// If the native caption is empty, provide an accessible name, even for icon-only buttons.</summary>
    class function Make(const Icon: TRuneRibbonIcon; Size: Integer = 16; Gap: Integer = 4;
      Position: TRuneButtonIconPosition = rbipLeft; CaptionVisible: Boolean = True;
      const AccessibleName: string = ''): TRuneButtonFace; static;
    /// <summary>Return the same face with a separately supplied original disabled icon.
    /// rikNone removes that variant. Disabled controls still use the normal theme opacity.</summary>
    function WithDisabledIcon(const Icon: TRuneRibbonIcon): TRuneButtonFace;
    /// <summary>Validate the current caption together with this optional face. No text is read from a toolkit control.</summary>
    procedure ValidateCaption(const Caption: string);
    /// <summary>Encode as a button_face object or null; no file is opened.</summary>
    function ToJson: string;
    /// <summary>True for actual artwork; false for the original caption-only face.</summary>
    property Present: Boolean read FPresent;
  end;

  /// <summary>One exact ordinary button ID and complete replacement face. An optional caption
  /// is applied in the same transaction, including an explicit empty caption.</summary>
  TRuneButtonFacePatch = record
    /// <summary>Exact ordinary button ID in the current controller generation.</summary>
    Id: string;
    /// <summary>Complete replacement artwork, or None to restore the caption-only face.</summary>
    Face: TRuneButtonFace;
    /// <summary>True to update the caption in the same atomic patch.</summary>
    HasText: Boolean;
    /// <summary>Explicit new caption, including empty text. Ignored when HasText is false.</summary>
    Text: string;
    /// <summary>Construct a face-only patch retaining the current caption.</summary>
    class function SetFace(const Id: string; const Face: TRuneButtonFace): TRuneButtonFacePatch; static;
    /// <summary>Construct one atomic artwork and caption replacement, including artwork removal.</summary>
    /// <remarks>The supplied caption remains bounded to 4096 UTF-8 bytes of single-line plain text when clearing artwork.</remarks>
    class function SetFaceAndText(const Id: string; const Face: TRuneButtonFace;
      const Text: string): TRuneButtonFacePatch; static;
  end;
  /// <summary>Complete atomic batch of at most 4096 ordinary button assignments.</summary>
  TRuneButtonFacePatches = array of TRuneButtonFacePatch;

const
  /// <summary>Maximum UTF-8 bytes of the complete encoded atomic patch, including JSON syntax.</summary>
  RuneButtonFaceMaxPatchBytes = 2 * 1024 * 1024;

/// <summary>Build a bounded atomic patch (up to 4096 entries). Duplicate, unknown or non-button IDs
/// are rejected by the native worker before any change. Never compete with a bound owner facet.
/// Optional captions always use the bounded face-patch wire, including when artwork is cleared.</summary>
function RuneButtonFacesPatchJson(const Patches: TRuneButtonFacePatches): string;

implementation

uses RuneWireUtf8, RuneErrors;

procedure Bad(const Detail: string);
begin
  raise ERuneProtocolError.Create('Button face: ' + Detail)
end;

function Meaningful(const Value: string): Boolean;
var
  I, Ch: Integer;
begin
  // Match Rust char::is_whitespace (Unicode White_Space), not SysUtils.Trim.
  // All members are BMP. WireEncode independently validates surrogate pairs.
  for I := 1 to Length(Value) do
  begin
    Ch := Ord(Value[I]);
    if not ((Ch >= 9) and (Ch <= 13)) and (Ch <> $20) and (Ch <> $85) and
      (Ch <> $A0) and (Ch <> $1680) and not ((Ch >= $2000) and (Ch <= $200A)) and
      (Ch <> $2028) and (Ch <> $2029) and (Ch <> $202F) and (Ch <> $205F) and
      (Ch <> $3000) then Exit(True);
  end;
  Result := False
end;

procedure Plain(const Value: string; MaxBytes: Integer; NonEmpty: Boolean);
var
  I, Ch: Integer;
begin
  if Length(Value) > MaxBytes then Bad('Text exceeds its UTF-8 bound');
  if NonEmpty and not Meaningful(Value) then Bad('Nonempty text required');
  for I := 1 to Length(Value) do
  begin
    Ch := Ord(Value[I]);
    if (Ch < 32) or ((Ch >= 127) and (Ch <= 159)) or
      (Ch = $2028) or (Ch = $2029) then Bad('Single-line plain text required');
  end;
  // Validate surrogate pairs independently of the process codepage.
  if Length(WireEncode(Value)) > MaxBytes then Bad('Text exceeds its UTF-8 bound');
end;

function Quote(const Value: string): string;
var
  I, N: Integer;
begin
  // Only used for already checked single-line plain text, not SVG markup.
  SetLength(Result, 2 * Length(Value) + 2);
  N := 1; Result[N] := '"';
  for I := 1 to Length(Value) do
  begin
    if (Value[I] = '"') or (Value[I] = '\') then
    begin Inc(N); Result[N] := '\' end;
    Inc(N); Result[N] := Value[I];
  end;
  Inc(N); Result[N] := '"';
  SetLength(Result, N)
end;

function CopyIcon(const Icon: TRuneRibbonIcon): TRuneRibbonIcon;
begin
  // Copy only the active variant. A caller-created record may contain huge
  // irrelevant fields; those must never be copied or serialized.
  Result := Default(TRuneRibbonIcon);
  Result.Kind := Icon.Kind;
  case Icon.Kind of
    rikFont: begin Result.FontFamily := Icon.FontFamily; Result.GlyphText := Icon.GlyphText end;
    rikSvg: Result.SvgText := Icon.SvgText;
    rikPng: Result.PngBytes := Copy(Icon.PngBytes, 0, Length(Icon.PngBytes));
  end
end;

procedure CheckIcon(const Icon: TRuneRibbonIcon; Optional: Boolean);
begin
  case Icon.Kind of
    rikNone:
      if not Optional then Bad('Artwork is required');
    rikFont:
      begin Plain(Icon.FontFamily, 256, True); Plain(Icon.GlyphText, 96, True) end;
    rikSvg:
      begin
        if (Length(Icon.SvgText) = 0) or (Length(Icon.SvgText) > 65536) then Bad('SVG exceeds its bound');
        if Length(WireEncode(Icon.SvgText)) > 65536 then Bad('SVG exceeds its UTF-8 bound')
      end;
    rikPng:
      if (Length(Icon.PngBytes) = 0) or (Length(Icon.PngBytes) > 65536) then Bad('PNG exceeds its bound');
  else
    Bad('Unknown artwork type');
  end;
end;

class function TRuneButtonFace.None: TRuneButtonFace;
begin
  Result := Default(TRuneButtonFace)
end;

class function TRuneButtonFace.Make(const Icon: TRuneRibbonIcon; Size, Gap: Integer;
  Position: TRuneButtonIconPosition; CaptionVisible: Boolean; const AccessibleName: string): TRuneButtonFace;
begin
  CheckIcon(Icon, False);
  if (Size < 4) or (Size > 96) or (Gap < 0) or (Gap > 32) then Bad('Invalid logical size/gap');
  if AccessibleName <> '' then Plain(AccessibleName, 2048, True);
  Result := Default(TRuneButtonFace);
  Result.FPresent := True;
  Result.FIcon := CopyIcon(Icon);
  Result.FSize := Size; Result.FGap := Gap; Result.FPosition := Position;
  Result.FCaptionVisible := CaptionVisible; Result.FAccessibleName := AccessibleName
end;

function TRuneButtonFace.WithDisabledIcon(const Icon: TRuneRibbonIcon): TRuneButtonFace;
begin
  if not FPresent then Bad('No face to modify');
  CheckIcon(Icon, True);
  Result := Self;
  Result.FDisabledIcon := CopyIcon(Icon)
end;

procedure TRuneButtonFace.ValidateCaption(const Caption: string);
begin
  if not FPresent then Exit;
  Plain(Caption, 4096, False);
  if not Meaningful(Caption) and (FAccessibleName = '') then Bad('Caption or accessible name is required');
end;

function TRuneButtonFace.ToJson: string;
var PosText, VisibleText: string;
begin
  if not FPresent then Exit('null');
  case FPosition of
    rbipLeft: PosText := 'left';
    rbipRight: PosText := 'right';
    rbipTop: PosText := 'top';
    rbipBottom: PosText := 'bottom';
  else
    Bad('Invalid position'); PosText := '';
  end;
  if FCaptionVisible then VisibleText := 'true' else VisibleText := 'false';
  Result := '{"icon":' + RuneRibbonIconJson(FIcon);
  if FDisabledIcon.Kind <> rikNone then Result := Result + ',"disabled_icon":' + RuneRibbonIconJson(FDisabledIcon);
  Result := Result + ',"size":' + string(IntToStr(FSize)) + ',"gap":' + string(IntToStr(FGap)) +
    ',"position":"' + PosText + '","caption_visible":' + VisibleText;
  if FAccessibleName <> '' then Result := Result + ',"accessible_name":' + Quote(FAccessibleName);
  Result := Result + '}'
end;

class function TRuneButtonFacePatch.SetFace(const Id: string; const Face: TRuneButtonFace): TRuneButtonFacePatch;
begin
  Result := Default(TRuneButtonFacePatch);
  Result.Id := Id; Result.Face := Face
end;

class function TRuneButtonFacePatch.SetFaceAndText(const Id: string; const Face: TRuneButtonFace;
  const Text: string): TRuneButtonFacePatch;
begin
  Result := SetFace(Id, Face); Result.HasText := True; Result.Text := Text
end;

function RuneButtonFacesPatchJson(const Patches: TRuneButtonFacePatches): string;
var
  Parts: array of string;
  Part: string;
  I, N, Units, Bytes, AtPos: Integer;
begin
  if Length(Patches) > 4096 then Bad('Too many assignments');
  SetLength(Parts, Length(Patches) + 2);
  Parts[0] := '{"buttons":[';
  Parts[High(Parts)] := ']}';
  Units := Length(Parts[0]) + 2; Bytes := Units;
  for I := 0 to High(Patches) do
  begin
    Plain(Patches[I].Id, 256, True);
    Part := '{"id":' + Quote(Patches[I].Id) + ',"face":' + Patches[I].Face.ToJson;
    if Patches[I].HasText then
    begin Plain(Patches[I].Text, 4096, False); Part := Part + ',"text":' + Quote(Patches[I].Text) end;
    Part := Part + '}';
    if I <> 0 then Part := ',' + Part;
    N := Length(WireEncode(Part));
    if N > RuneButtonFaceMaxPatchBytes - Bytes then Bad('Patch exceeds 2 MiB');
    Inc(Bytes, N); Inc(Units, Length(Part)); Parts[I + 1] := Part;
  end;
  // Allocate the final Unicode result once; preserve surrogate pairs on FPC.
  SetLength(Result, Units); AtPos := 1;
  for I := 0 to High(Parts) do
  begin
    N := Length(Parts[I]);
    if N <> 0 then Move(Parts[I][1], Result[AtPos], N * SizeOf(Char));
    Inc(AtPos, N);
  end;
end;

end.
