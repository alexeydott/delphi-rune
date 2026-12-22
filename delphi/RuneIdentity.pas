unit RuneIdentity;

interface

/// <summary>Build a locale-independent Delphi lookup key for a Rune ID.</summary>
/// <remarks>Only invariant Windows case is folded. Punctuation and spacing remain
/// significant; use exact equality on the result. Keep the original ID for the
/// native C ABI, whose tree lookups are case-sensitive.</remarks>
function RuneIdKey(const AValue: string): string;

implementation

uses
  System.SysUtils, Winapi.Windows, RuneErrors;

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
    begin NeedUnicode := True; Break; end;
  if not NeedUnicode then Exit(LowerCase(AValue));
  // An explicit NUL string selects the invariant locale; a nil pointer
  // would select the user's current locale.
  InvariantLocale := #0;
  Size := LCMapStringEx(@InvariantLocale, LCMAP_LOWERCASE,
    PWideChar(AValue), Length(AValue), nil, 0, nil, nil, 0);
  if Size <= 0 then raise ERuneProtocolError.Create('Could not fold the Rune identifier');
  SetLength(Result, Size);
  if LCMapStringEx(@InvariantLocale, LCMAP_LOWERCASE,
    PWideChar(AValue), Length(AValue), PWideChar(Result), Size, nil, nil, 0) <> Size then
    raise ERuneProtocolError.Create('Could not fold the Rune identifier');
end;

end.
