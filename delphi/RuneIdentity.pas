// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneIdentity;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Build a locale-independent Delphi lookup key for a Rune ID.</summary>
/// <remarks>Only invariant Windows case is folded. Punctuation and spacing remain
/// significant. This legacy text-folding helper is not a wire-identity key. Keep the original ID for the
/// native C ABI, whose tree lookups are case-sensitive.</remarks>
function RuneIdKey(const AValue: string): string;

/// <summary>Build a Delphi event/blueprint key. ASCII A-Z are aliases; every other UTF-16 code unit is exact.</summary>
/// <remarks>This never merges distinct Unicode IDs admitted by Rune. Do not normalize non-ASCII text or use locale collation.</remarks>
function RuneControlKey(const AValue: string): string;

implementation

uses
  System.SysUtils, Winapi.Windows, RuneErrors;

function RuneControlKey(const AValue: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := AValue;
  for I := 1 to Length(AValue) do
  begin
    Ch := AValue[I];
    if (Ch >= 'A') and (Ch <= 'Z') then
      Result[I] := Char(Ord(Ch) + 32);
  end;
end;

function RuneIdKey(const AValue: string): string;
var
  C: Char;
  NeedUnicode: Boolean;
  Size: Integer;
  InvariantLocale: WideChar;
begin
  NeedUnicode := False;
  for C in AValue do
    if Ord(C) > 127 then
    begin
      NeedUnicode := True;
      Break;
    end;
  if not NeedUnicode then
    Exit(LowerCase(AValue));
  // An explicit NUL string selects the invariant locale; a nil pointer
  // would select the user's current locale.
  InvariantLocale := #0;
  Size := LCMapStringEx(@InvariantLocale, LCMAP_LOWERCASE, PWideChar(AValue), Length(AValue), nil, 0, nil, nil, 0);
  if Size <= 0 then
    raise ERuneProtocolError.Create('Could not fold the Rune identifier');
  SetLength(Result, Size);
  if LCMapStringEx(@InvariantLocale, LCMAP_LOWERCASE, PWideChar(AValue), Length(AValue), PWideChar(Result), Size, nil, nil, 0) <> Size then
    raise ERuneProtocolError.Create('Could not fold the Rune identifier');
end;

end.
