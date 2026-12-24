// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneWireUtf8;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Validate a UTF-16 wire value and encode it without the process locale. Rejects NUL and unpaired surrogates.</summary>
function WireEncode(const S: UnicodeString): UTF8String;
{$IFDEF FPC}
/// <summary>Decode a POSIX filename or path-list entry from original UTF-8 bytes, independently of locale and cwstring.</summary>
/// <remarks>Empty input decodes to an empty string. NUL, malformed byte sequences and non-scalar values return False and clear Value.</remarks>
function TryRuneUtf8Path(const Bytes: RawByteString; out Value: UnicodeString): Boolean;
/// <summary>Prepare raw UTF-8 for fpjson without passing JSON Unicode escapes through a process-wide string manager.</summary>
function WireJsonUtf8(const Text: UnicodeString): UTF8String;
/// <summary>Read a prepared fpjson string, including escaped controls, literally and without a locale conversion.</summary>
function WireJsonString(const Raw: UTF8String): UnicodeString;
{$ENDIF}

implementation

uses RuneErrors;

procedure InvalidJson(const S: string);
begin
  raise ERuneProtocolError.Create('Invalid Unicode wire value: ' + S);
end;

function WireEncode(const S: UnicodeString): UTF8String;
var
  I, Ch: Integer;
begin
  I := 1;
  while I <= Length(S) do
  begin
    Ch := Ord(S[I]);
    if Ch = 0 then
      InvalidJson('embedded NUL');
    if (Ch >= $D800) and (Ch <= $DFFF) then
    begin
      if (Ch > $DBFF) or (I = Length(S)) or (Ord(S[I + 1]) < $DC00) or (Ord(S[I + 1]) > $DFFF) then
        InvalidJson('unpaired surrogate');
      Inc(I);
    end;
    Inc(I);
  end;
  Result := UTF8Encode(S);
end;

{$IFDEF FPC}

function TryRuneUtf8Path(const Bytes: RawByteString; out Value: UnicodeString): Boolean;
var
  I, J, N, More: SizeInt;
  Lead, Lo, Hi, B: Byte;
begin
  Value := '';
  I := 1;
  N := Length(Bytes);
  while I <= N do
  begin
    Lead := Byte(Bytes[I]);
    Inc(I);
    if (Lead >= 1) and (Lead <= $7F) then
      Continue;
    Lo := $80;
    Hi := $BF;
    case Lead of
      $C2 .. $DF:
        More := 1;
      $E0 .. $EF:
        begin
          More := 2;
          if Lead = $E0 then
            Lo := $A0; // overlong sequence
          if Lead = $ED then
            Hi := $9F; // UTF-16 surrogate
        end;
      $F0 .. $F4:
        begin
          More := 3;
          if Lead = $F0 then
            Lo := $90;
          if Lead = $F4 then
            Hi := $8F; // above U+10FFFF
        end;
    else
      Exit(False);
    end;
    if N - I + 1 < More then
      Exit(False);
    B := Byte(Bytes[I]);
    if (B < Lo) or (B > Hi) then
      Exit(False);
    for J := 1 to More - 1 do
      if (Byte(Bytes[I + J]) and $C0) <> $80 then
        Exit(False);
    Inc(I, More);
  end;
  Value := UTF8Decode(Bytes);
  Result := True;
end;

{ fpjson's UseUTF8=True round-trips string tokens through the process ANSI
  code page. A plain Linux program has no wide-string manager. Keep UTF-8 bytes
  in fpjson and normalize ONLY JSON Unicode escapes, including surrogate pairs.
  Structural quotes/backslashes and C0 controls must remain JSON-escaped. }
function WireJsonUtf8(const Text: UnicodeString): UTF8String;
var
  I, J, N, U, V, K: Integer;
  S: string;
  C: Char;
  InString: Boolean;
  procedure Put(Ch: Char); inline;
  begin
    if J = Length(S) then
      SetLength(S, N + N div 6 + 1);
    Inc(J);
    S[J] := Ch
  end;
  function HexWord(At: Integer): Integer;
  var
    H, D: Integer;
    Ch: Char;
  begin
    if (At < 1) or (At > N - 3) then
      InvalidJson('incomplete Unicode escape');
    Result := 0;
    for H := 0 to 3 do
    begin
      Ch := Text[At + H];
      case Ch of
        '0' .. '9':
          D := Ord(Ch) - Ord('0');
        'a' .. 'f':
          D := Ord(Ch) - Ord('a') + 10;
        'A' .. 'F':
          D := Ord(Ch) - Ord('A') + 10;
      else
        InvalidJson('invalid Unicode escape');
        D := 0
      end;
      Result := Result * 16 + D;
    end;
  end;

begin
  if Pos(#1, Text) <> 0 then
    InvalidJson('unescaped control character');
  if Pos('\u', Text) = 0 then
    Exit(WireEncode(Text));
  I := 1;
  J := 0;
  N := Length(Text);
  InString := False;
  SetLength(S, N);
  while I <= N do
  begin
    C := Text[I];
    Inc(I);
    if not InString then
    begin
      Put(C);
      InString := C = '"';
      Continue
    end;
    if C = '"' then
    begin
      Put(C);
      InString := False;
      Continue
    end;
    if C <> '\' then
    begin
      Put(C);
      Continue
    end;
    if I > N then
      InvalidJson('incomplete escape');
    C := Text[I];
    Inc(I);
    if C <> 'u' then
    begin
      if not(C in ['"', '\', '/', 'b', 'f', 'n', 'r', 't']) then
        InvalidJson('invalid escape');
      Put('\');
      Put(C);
      Continue;
    end;
    U := HexWord(I);
    Inc(I, 4);
    if (U >= $D800) and (U <= $DBFF) then
    begin
      if (I > N - 5) or (Text[I] <> '\') or (Text[I + 1] <> 'u') then
        InvalidJson('missing low surrogate');
      V := HexWord(I + 2);
      if (V < $DC00) or (V > $DFFF) then
        InvalidJson('invalid low surrogate');
      Put(Char(U));
      Put(Char(V));
      Inc(I, 6);
    end
    else if (U >= $DC00) and (U <= $DFFF) then
      InvalidJson('unexpected low surrogate')
    else if (U < 32) then
    begin
      case U of
        0, 1:
          begin
            Put('\');
            Put('u');
            Put('0');
            Put('0');
            Put('0');
            Put('1');
            Put(Char(Ord('0') + U))
          end;
        8:
          begin
            Put('\');
            Put('b')
          end;
        9:
          begin
            Put('\');
            Put('t')
          end;
        10:
          begin
            Put('\');
            Put('n')
          end;
        12:
          begin
            Put('\');
            Put('f')
          end;
        13:
          begin
            Put('\');
            Put('r')
          end;
      else
        for K := I - 6 to I - 1 do
          Put(Text[K])
      end;
    end
    else
    begin
      if (U = Ord('"')) or (U = Ord('\')) then
        Put('\');
      Put(Char(U));
    end;
  end;
  SetLength(S, J);
  Result := WireEncode(S);
end;

{ fpjson 3.2 uses zero as its pending-escape sentinel and would silently
  drop \u0000. Only its intermediate strings use #1+'0' / #1+'1'; literal
  unescaped C0 is invalid JSON. No user-visible Unicode value is reserved. }
function WireJsonString(const Raw: UTF8String): UnicodeString;
var
  I, J: Integer;
begin
  Result := UTF8Decode(Raw);
  I := Pos(#1, Result);
  if I = 0 then
    Exit;
  J := I;
  while I <= Length(Result) do
  begin
    if Result[I] = #1 then
    begin
      Inc(I);
      if (I > Length(Result)) or not(Result[I] in ['0', '1']) then
        InvalidJson('invalid control escape');
      Result[J] := Char(Ord(Result[I]) - Ord('0'));
    end
    else
      Result[J] := Result[I];
    Inc(I);
    Inc(J);
  end;
  SetLength(Result, J - 1);
end;
{$ENDIF}

end.
