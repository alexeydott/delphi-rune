// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionStandard;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  RuneProjectionFamilies;

type
  /// <summary>Explicit opt-in stock scalar adapter kinds available in this SDK.</summary>
  TRuneProjectionStandardKind = (rpsProgressBar);
  /// <summary>Set of requested standard adapters; a recipe retains only its selected exact classes.</summary>
  TRuneProjectionStandardKinds = set of TRuneProjectionStandardKind;

/// <summary>Validate a stock determinate progress range and capture its normalized fraction.</summary>
/// <remarks>The common signed 32-bit span limit also protects the GTK2 native range arithmetic.
/// No source state is read or changed here. Failure reports only the property and reason, never values.</remarks>
function CaptureRuneStandardProgress(Minimum, Maximum, Position: Integer;
  out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;

implementation

function CaptureRuneStandardProgress(Minimum, Maximum, Position: Integer;
  out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
var
  Span, Offset: Int64;
  Fraction: Single;
begin
  State := Default(TRuneProjectionFamilyState);
  Prop := '';
  Reason := '';
  Span := Int64(Maximum) - Minimum;
  if (Span <= 0) or (Span > High(Integer)) then
  begin
    Prop := 'Min/Max';
    Reason := 'Determinate progress requires a positive signed 32-bit range span';
    Exit(False);
  end;
  Offset := Int64(Position) - Minimum;
  if (Offset < 0) or (Offset > Span) then
  begin
    Prop := 'Position';
    Reason := 'Progress position must be inside its inclusive range';
    Exit(False);
  end;
  Fraction := Offset / Span;
  State := TRuneProjectionFamilyState.Progress(Fraction);
  Result := True;
end;

end.
