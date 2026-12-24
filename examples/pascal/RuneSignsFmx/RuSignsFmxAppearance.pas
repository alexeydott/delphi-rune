// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxAppearance;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.UITypes;

type
  /// <summary>Per-window modes for the standalone FMX catalogue; no Rune library is linked.</summary>
  TSignThemeMode = (stmSystem, stmLight, stmDark);

  /// <summary>Exact opaque sRGB chrome colours shared with the bridge and native specimens.</summary>
  TSignColors = record
    Window, Panel, Field, Row, Ink, Muted, Button, ButtonInk, Edge, Focus, Error, Track: TAlphaColor;
  end;

const
  SignThemeNames: array [TSignThemeMode] of string = ('System', 'Light', 'Dark');
  /// <summary>The typeface is a specimen: neither its original COLR layers nor its monochrome foreground/paper adapt to the shell.</summary>
  SignGlyphInk = $FF17202F;
  SignGlyphPaper = $FFFFFFFF;

  /// <summary>Return the per-host resolved colours from the current Rune palette without loading its DLL.</summary>
function SignColors(Dark: Boolean): TSignColors;
/// <summary>Read the actual Windows app preference using the FMX platform service; never changes the desktop.</summary>
function SignIsDark(Mode: TSignThemeMode): Boolean;

implementation

uses FMX.Platform;

function SignColors(Dark: Boolean): TSignColors;
const
  Light: TSignColors = (Window: $FFF7F8FB; Panel: $FFF0F3F8; Field: $FFFFFFFF; Row: $FFFFFFFF; Ink: $FF172B42; Muted: $FF475C73; Button: $FF22599C; ButtonInk: $FFFFFFFF; Edge: $FF8190A3;
    Focus: $FF155696; Error: $FFB32137; Track: $FFC8D4E4);
  Night: TSignColors = (Window: $FF151A22; Panel: $FF202936; Field: $FF253241; Row: $FF26354A; Ink: $FFF3F6FA; Muted: $FFB9C6D6; Button: $FF315EAB; ButtonInk: $FFFFFFFF; Edge: $FF65768B;
    Focus: $FF81B6FF; Error: $FFFA8590; Track: $FF324359);
begin
  if Dark then
    Result := Night
  else
    Result := Light;
end;

function SignIsDark(Mode: TSignThemeMode): Boolean;
var
  Appearance: IFMXSystemAppearanceService;
begin
  case Mode of
    stmLight:
      Exit(False);
    stmDark:
      Exit(True);
  end;
  if TPlatformServices.Current.SupportsPlatformService(IFMXSystemAppearanceService, Appearance) then
    Result := Appearance.ThemeKind <> TSystemThemeKind.Light
  else
    Result := True;
end;

end.
