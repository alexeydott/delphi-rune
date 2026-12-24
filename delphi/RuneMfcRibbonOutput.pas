// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcRibbonOutput;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

// Internal output structures shared by the Pascal MFC converter. The XML writer
// only emits known RibbonX kinds/attributes. It is not an XML parser.
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, Classes, Generics.Collections, RuneErrors;
{$ELSE} System.SysUtils, System.Classes, System.Generics.Collections, RuneErrors;
{$ENDIF}

const
  MfcMaxInput = 4 * 1024 * 1024;
  MfcMaxXml = 1024 * 1024;
  MfcMaxReport = 64 * 1024 * 1024;

type
  /// <summary>A bounded MFC input or generated RibbonX document cannot be represented.</summary>
  EMfcConversionError = class(ERuneError);

  /// <summary>One ordered RibbonX attribute; element/attribute names are generated internally.</summary>
  TMfcAttr = record
    Name, Value: UnicodeString end;
    /// <summary>Ordered, value-semantic attribute list; replacing an attribute retains its serialization order.</summary>
    TMfcAttrs = record Pairs: array of TMfcAttr;
    procedure Put(const Name, Value: UnicodeString);
    function Get(const Name: UnicodeString): UnicodeString;
    procedure Merge(const Other: TMfcAttrs);
  end;

  /// <summary>Bounded UTF-8 output; capacity grows geometrically and text is never locale-converted.</summary>
  TMfcBuffer = class
  private
    FData: TMemoryStream;
    FLimit: Integer;
  public
    constructor Create(ALimit: Integer);
    destructor Destroy; override;
    procedure Append(const S: UTF8String);
    function Bytes: UTF8String;
    function Size: Integer;
  end;

  /// <summary>Owned subtree for serializing the projected RibbonX grammar; never parses external markup.</summary>
  TMfcOut = class
  private
    FChildren: TObjectList<TMfcOut>;
    function Child(I: Integer): TMfcOut;
    function GetCount: Integer;
  public
    Kind: UnicodeString;
    Attrs: TMfcAttrs;
    constructor Create(const AKind: UnicodeString);
    destructor Destroy; override;
    function Append(const AKind: UnicodeString): TMfcOut;
    procedure WriteXml(B: TMfcBuffer; Depth: Integer);
    property Count: Integer read GetCount;
    property Children[I: Integer]: TMfcOut read Child; default;
  end;

function Cat8(const Parts: array of UTF8String): UTF8String;
function JsonQuote(const S: UnicodeString): UTF8String;
function JsonNullable(const S: UnicodeString): UTF8String;
function JsonBool(V: Boolean): UTF8String;
function Utf8Bytes(const S: UTF8String): TBytes;
function Num(I: Integer): UnicodeString;
function Num8(I: Integer): UTF8String;
function Spaces(N: Integer): UTF8String;
procedure JField(var Obj: UTF8String; const Key: UTF8String; const EncValue: UTF8String; Depth: Integer);
function JObject(const Fields: UTF8String; Depth: Integer): UTF8String;
function White(C: WideChar): Boolean;
function Strip(const S: UnicodeString): UnicodeString;
function FoldSpace(const S: UnicodeString): UnicodeString;
function Caption(const Raw, Fallback: UnicodeString): UnicodeString;
function SafeLabel(const S, Field: UnicodeString): UnicodeString;
function Keytip(const Raw: UnicodeString): UnicodeString;

implementation

uses {$IFDEF FPC} Character {$ELSE} System.Character {$ENDIF};

function Num(I: Integer): UnicodeString;
begin
  Result := UnicodeString(IntToStr(I))
end;

function Num8(I: Integer): UTF8String;
begin
  Result := UTF8Encode(Num(I))
end;

function Spaces(N: Integer): UTF8String;
begin
  Result := UTF8String(StringOfChar(' ', N))
end;

function Utf8Bytes(const S: UTF8String): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) <> 0 then
    Move(S[1], Result[0], Length(S));
end;

function JsonBool(V: Boolean): UTF8String;
begin
  if V then
    Result := 'true'
  else
    Result := 'false'
end;

function JsonNullable(const S: UnicodeString): UTF8String;
begin
  if S = '' then
    Result := 'null'
  else
    Result := JsonQuote(S)
end;

function Cat8(const Parts: array of UTF8String): UTF8String;
var
  I, N, L: Integer;
begin
  N := 0;
  for I := 0 to High(Parts) do
  begin
    L := Length(Parts[I]);
    if L > MfcMaxReport - N then
      raise EMfcConversionError.Create('Generated UTF-8 output exceeds 64 MiB');
    Inc(N, L)
  end;
  SetLength(Result, N);
  N := 0;
  for I := 0 to High(Parts) do
  begin
    L := Length(Parts[I]);
    if L <> 0 then
    begin
      Move(Parts[I][1], Result[N + 1], L);
      Inc(N, L)
    end
  end;
end;

function JsonQuote(const S: UnicodeString): UTF8String;
const
  Hex: AnsiString = '0123456789abcdef';
var
  Src: UTF8String;
  I, J, C, L: Integer;
  procedure Esc(B: AnsiChar);
  begin
    Result[J] := '\';
    Result[J + 1] := B;
    Inc(J, 2)
  end;

begin
  Src := UTF8Encode(S);
  L := Length(Src) + 2;
  for I := 1 to Length(Src) do
    case Ord(Src[I]) of
      8 .. 10, 12, 13, 34, 92:
        Inc(L);
      0 .. 7, 11, 14 .. 31:
        Inc(L, 5)
    end;
  SetLength(Result, L);
  Result[1] := '"';
  J := 2;
  for I := 1 to Length(Src) do
  begin
    C := Ord(Src[I]);
    case C of
      34:
        Esc('"');
      92:
        Esc('\');
      8:
        Esc('b');
      9:
        Esc('t');
      10:
        Esc('n');
      12:
        Esc('f');
      13:
        Esc('r');
      0 .. 7, 11, 14 .. 31:
        begin
          Esc('u');
          Result[J] := '0';
          Result[J + 1] := '0';
          Result[J + 2] := Hex[(C shr 4) + 1];
          Result[J + 3] := Hex[(C and 15) + 1];
          Inc(J, 4)
        end;
    else
      Result[J] := Src[I];
      Inc(J)
    end;
  end;
  Result[J] := '"';
  SetLength(Result, J);
end;

procedure JField(var Obj: UTF8String; const Key, EncValue: UTF8String; Depth: Integer);
begin
  if Length(Obj) > 0 then
    Obj := Cat8([Obj, ',' + #10, Spaces(2 * (Depth + 1)), '"', Key, '": ', EncValue])
  else
    Obj := Cat8([Spaces(2 * (Depth + 1)), '"', Key, '": ', EncValue]);
end;

function JObject(const Fields: UTF8String; Depth: Integer): UTF8String;
begin
  if Length(Fields) = 0 then
    Result := '{}'
  else
    Result := Cat8(['{' + #10, Fields, #10, Spaces(2 * Depth), '}'])
end;

procedure TMfcAttrs.Put(const Name, Value: UnicodeString);
var
  I, N: Integer;
begin
  N := Length(Pairs);
  for I := 0 to N - 1 do
    if Pairs[I].Name = Name then
    begin
      // Dynamic arrays are not copy-on-write in either compiler.
      if Pairs[I].Value <> Value then
      begin
        Pairs := Copy(Pairs, 0, N);
        Pairs[I].Value := Value
      end;
      Exit
    end;
  SetLength(Pairs, N + 1);
  Pairs[N].Name := Name;
  Pairs[N].Value := Value;
end;

function TMfcAttrs.Get(const Name: UnicodeString): UnicodeString;
var
  I: Integer;
begin
  for I := 0 to High(Pairs) do
    if Pairs[I].Name = Name then
      Exit(Pairs[I].Value);
  Result := ''
end;

procedure TMfcAttrs.Merge(const Other: TMfcAttrs);
var
  I: Integer;
begin
  for I := 0 to High(Other.Pairs) do
    Put(Other.Pairs[I].Name, Other.Pairs[I].Value)
end;

constructor TMfcBuffer.Create(ALimit: Integer);
begin
  inherited Create;
  FLimit := ALimit;
  FData := TMemoryStream.Create
end;

destructor TMfcBuffer.Destroy;
begin
  FData.Free;
  inherited
end;

procedure TMfcBuffer.Append(const S: UTF8String);
begin
  if Length(S) > FLimit - FData.Size then
    raise EMfcConversionError.CreateFmt('Generated output exceeds the %d-byte limit', [FLimit]);
  if Length(S) > 0 then
    FData.WriteBuffer(S[1], Length(S));
end;

function TMfcBuffer.Size: Integer;
begin
  Result := Integer(FData.Size)
end;

function TMfcBuffer.Bytes: UTF8String;
begin
  SetLength(Result, Size);
  if Size > 0 then
    Move(FData.Memory^, Result[1], Size)
end;

constructor TMfcOut.Create(const AKind: UnicodeString);
begin
  inherited Create;
  Kind := AKind;
  FChildren := TObjectList<TMfcOut>.Create(True)
end;

destructor TMfcOut.Destroy;
begin
  FChildren.Free;
  inherited
end;

function TMfcOut.GetCount: Integer;
begin
  Result := FChildren.Count
end;

function TMfcOut.Child(I: Integer): TMfcOut;
begin
  Result := FChildren[I]
end;

function TMfcOut.Append(const AKind: UnicodeString): TMfcOut;
begin
  Result := TMfcOut.Create(AKind);
  try
    FChildren.Add(Result)
  except
    Result.Free;
    raise
  end
end;

function XmlEscape(const S: UnicodeString): UTF8String;
var
  I, J: Integer;
  B: TMfcBuffer;
  Ch: AnsiChar;
  A, E: UTF8String;
begin
  A := UTF8Encode(S);
  B := TMfcBuffer.Create(MfcMaxXml);
  try
    J := 1;
    for I := 1 to Length(A) do
    begin
      Ch := A[I];
      case Ch of
        '&':
          E := '&amp;';
        '<':
          E := '&lt;';
        '>':
          E := '&gt;';
        '"':
          E := '&quot;';
        #9:
          E := '&#09;';
        #10:
          E := '&#10;';
        #13:
          E := '&#13;';
      else
        Continue
      end;
      B.Append(Copy(A, J, I - J));
      B.Append(E);
      J := I + 1
    end;
    B.Append(Copy(A, J, MaxInt));
    Result := B.Bytes;
  finally
    B.Free
  end
end;

procedure TMfcOut.WriteXml(B: TMfcBuffer; Depth: Integer);
var
  I: Integer;
begin
  // Depth from the first tab is one; dropDown items are not structural controls.
  if (Depth > 34) and (Kind <> 'item') then
    raise EMfcConversionError.Create('Generated Ribbon controls exceed Rune''s 32-level depth limit');
  B.Append(Cat8([Spaces(Depth * 2), '<', UTF8Encode(Kind)]));
  for I := 0 to High(Attrs.Pairs) do
    B.Append(Cat8([' ', UTF8Encode(Attrs.Pairs[I].Name), '="', XmlEscape(Attrs.Pairs[I].Value), '"']));
  if Count = 0 then
  begin
    B.Append(' />' + #10);
    Exit
  end;
  B.Append('>' + #10);
  for I := 0 to Count - 1 do
    Children[I].WriteXml(B, Depth + 1);
  B.Append(Cat8([Spaces(Depth * 2), '</', UTF8Encode(Kind), '>' + #10]));
end;

function White(C: WideChar): Boolean;
begin
  case Ord(C) of
    9 .. 13, 28 .. 32, $85, $A0, $1680, $2000 .. $200A, $2028, $2029, $202F, $205F, $3000:
      Result := True;
  else
    Result := False
  end
end;

function Strip(const S: UnicodeString): UnicodeString;
var
  I, J: Integer;
begin
  I := 1;
  J := Length(S);
  while (I <= J) and White(S[I]) do
    Inc(I);
  while (J >= I) and White(S[J]) do
    Dec(J);
  Result := Copy(S, I, J - I + 1)
end;

function FoldSpace(const S: UnicodeString): UnicodeString;
var
  I, J: Integer;
  Gap: Boolean;
begin
  SetLength(Result, Length(S));
  J := 0;
  Gap := False;
  for I := 1 to Length(S) do
    if White(S[I]) then
      Gap := J <> 0
    else
    begin
      if Gap then
      begin
        Inc(J);
        Result[J] := ' ';
        Gap := False
      end;
      Inc(J);
      Result[J] := S[I]
    end;
  SetLength(Result, J)
end;

function ScalarWidth(const S: UnicodeString; I: Integer): Integer;
begin
  if (I <= Length(S) - 1) and (Ord(S[I]) >= $D800) and (Ord(S[I]) <= $DBFF) and (Ord(S[I + 1]) >= $DC00) and (Ord(S[I + 1]) <= $DFFF) then
    Result := 2
  else
    Result := 1;
end;

function Caption(const Raw, Fallback: UnicodeString): UnicodeString;
var
  S, T: UnicodeString;
  I, J, N, K: Integer;
begin
  SetLength(S, Length(Raw));
  I := 1;
  J := 0;
  while I <= Length(Raw) do
  begin
    if (I + 3 <= Length(Raw)) and (Raw[I] = '(') and (Raw[I + 1] = '&') and (Raw[I + 2] <> '&') and (Raw[I + 2] <> '(') and (Raw[I + 2] <> ')') and not White(Raw[I + 2]) then
    begin
      K := I + 2 + ScalarWidth(Raw, I + 2);
      if (K <= Length(Raw)) and (Raw[K] = ')') then
      begin
        while (J > 0) and White(S[J]) do
          Dec(J);
        I := K + 1;
        Continue
      end
    end;
    Inc(J);
    S[J] := Raw[I];
    Inc(I)
  end;
  SetLength(S, J);
  S := Strip(S);
  SetLength(T, Length(S));
  I := 1;
  J := 0;
  N := Length(S);
  while I <= N do
  begin
    if (S[I] = '&') and (I < N) then
    begin
      if S[I + 1] = '&' then
        Inc(I)
      else if not White(S[I + 1]) then
      begin
        Inc(I);
        Continue
      end
    end;
    Inc(J);
    T[J] := S[I];
    Inc(I)
  end;
  SetLength(T, J);
  if T = '' then
    T := Fallback;
  Result := FoldSpace(T)
end;

function SafeLabel(const S, Field: UnicodeString): UnicodeString;
var
  I, C: Integer;
begin
  if Length(UTF8Encode(S)) <= 2048 then
  begin
    for I := 1 to Length(S) do
    begin
      C := Ord(S[I]);
      if (C < 32) or ((C >= 127) and (C <= 159)) then
        raise EMfcConversionError.Create(Field + ' contains a control character')
    end;
    Exit(S)
  end;
  raise EMfcConversionError.Create(Field + ' cannot be represented in Rune''s 2048-byte text field');
end;

function Keytip(const Raw: UnicodeString): UnicodeString;
var
  I, N, W: Integer;
  Part: UnicodeString;
begin
  if (Length(Raw) = 0) or (Length(Raw) > 6) then
    Exit('');
  Result := '';
  I := 1;
  while I <= Length(Raw) do
  begin
    W := ScalarWidth(Raw, I);
    case Ord(Raw[I]) of
{$I RuneMfcUpperSpecial.inc}
    else
{$IFDEF FPC} Part := TCharacter.ToUpper(Copy(Raw, I, W))
{$ELSE} Part := Char.ToUpper(Copy(Raw, I, W))
{$ENDIF}
    end;
    Result := Result + Part;
    Inc(I, W)
  end;
  I := 1;
  N := 0;
  while I <= Length(Result) do
  begin
{$IFDEF FPC}
    if not(TCharacter.IsLetterOrDigit(Result, I) or TCharacter.IsNumber(Result, I)) then
      Exit('');
{$ELSE}
    // RTL TCharHelper uses 0-based string indices; FPC TCharacter above uses 1-based.
    if not(Char.IsLetterOrDigit(Result, I - 1) or Char.IsNumber(Result, I - 1)) then
      Exit('');
{$ENDIF}
    Inc(N);
    if N > 3 then
      Exit('');
    Inc(I, ScalarWidth(Result, I))
  end;
end;

end.
