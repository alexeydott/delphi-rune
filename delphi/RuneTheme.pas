// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTheme;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneErrors;

type
  /// <summary>Theme policy requested for one host; System follows an available OS preference.</summary>
  TRuneThemeMode = (rtmSystem, rtmLight, rtmDark);
  /// <summary>The palette actually used to render; System is never an effective palette.</summary>
  TRuneEffectiveTheme = (retLight, retDark);
  /// <summary>Why the effective palette was selected: explicit choice, observed system preference, or fallback.</summary>
  TRuneThemeSource = (rtsExplicit, rtsSystem, rtsFallback);

  /// <summary>One atomic native snapshot. In System mode the effective palette may change while the policy remains System.</summary>
  TRuneThemeState = record
    /// <summary>Policy selected for this host.</summary>
    Requested: TRuneThemeMode;
    /// <summary>Actual rasterization palette (Light or Dark).</summary>
    Effective: TRuneEffectiveTheme;
    /// <summary>Fallback means no usable system preference was observed and the documented Dark palette is in use.</summary>
    Source: TRuneThemeSource;
  end;

  /// <summary>Change a live host's appearance without reloading its tree or emitting any application callback.</summary>
  /// <remarks>Can be called before the first tree, during an event, or while the window runs. Does not change the OS or another host.
  /// A native VCL, LCL or FMX sibling keeps its toolkit palette. In System mode, use GetRuneTheme to read the effective palette rather than inferring it from the request.</remarks>
procedure SetRuneTheme(AHost: PRuneHost; Mode: TRuneThemeMode);
/// <summary>Read the host's currently resolved palette and its provenance; does not change policy or emit an event.</summary>
/// <remarks>System theme fallback describes the OS, not the SDK version. Inconsistent native values raise ERuneProtocolError.</remarks>
function GetRuneTheme(AHost: PRuneHost): TRuneThemeState;

implementation

procedure SetRuneTheme(AHost: PRuneHost; Mode: TRuneThemeMode);
begin
  CheckRune('set_theme_v1', rune_bridge_set_theme_v1(AHost, Cardinal(Ord(Mode))));
end;

function GetRuneTheme(AHost: PRuneHost): TRuneThemeState;
var
  Requested, Effective, Source: Cardinal;
begin
  // Write into local words, not into Pascal enum storage (whose size is compiler-dependent).
  Requested := High(Cardinal);
  Effective := High(Cardinal);
  Source := High(Cardinal);
  CheckRune('get_theme_v1', rune_bridge_get_theme_v1(AHost, @Requested, @Effective, @Source));
  if (Requested > 2) or (Effective < 1) or (Effective > 2) or (Source > 2) or ((Requested = 0) and (Source = 0)) or ((Requested <> 0) and ((Source <> 0) or (Requested <> Effective))) or
    ((Source = 2) and (Effective <> 2)) then
    raise ERuneProtocolError.Create('Inconsistent theme v1 requested/effective/source');
  case Requested of
    0:
      Result.Requested := rtmSystem;
    1:
      Result.Requested := rtmLight;
  else
    Result.Requested := rtmDark
  end;
  if Effective = 1 then
    Result.Effective := retLight
  else
    Result.Effective := retDark;
  case Source of
    0:
      Result.Source := rtsExplicit;
    1:
      Result.Source := rtsSystem;
  else
    Result.Source := rtsFallback
  end;
end;

end.
