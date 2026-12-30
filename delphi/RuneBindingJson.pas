// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneBindingJson;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, Generics.Collections, {$ELSE}System.Classes, System.SysUtils, System.Generics.Collections, {$ENDIF}
  RuneErrors;

type
  /// <summary>Internal bounded UTF-16 output buffer; never converts through the process locale.</summary>
  TRuneJsonBuilder = class
  private
    FBuffer: string;
    FLength: Integer;
  public
    /// <summary>Append Unicode units and fail before exceeding the document budget.</summary>
    procedure Append(const Value: string);
    /// <summary>Return exactly the written prefix.</summary>
    function Value: string;
    /// <summary>Number of written UTF-16 code units.</summary>
    property Length: Integer read FLength;
  end;

  /// <summary>Strict JSON token categories used by the binding preflight.</summary>
  TRuneJsonKind = (jkObject, jkArray, jkString, jkNumber, jkBoolean, jkNull);

  /// <summary>Bounded parsed value. Its document owns all child values.</summary>
  TRuneJsonValue = class
  private
    FChildren: TObjectList<TRuneJsonValue>;
    FFields: TDictionary<string, TRuneJsonValue>;
    FName, FText, FReplacement: string;
    FStart, FEnd: Integer;
    FKind: TRuneJsonKind;
    procedure Add(Child: TRuneJsonValue);
    procedure SetScalar(const Name, Encoded: string);
    procedure Emit(const Source: string; B: TRuneJsonBuilder);
    function OwnedTreeBytes: Int64;
  public
    /// <summary>Free owned child nodes and the field index.</summary>
    destructor Destroy; override;
    /// <summary>Find an exactly spelled object field, or nil when absent.</summary>
    function Field(const Name: string): TRuneJsonValue;
    /// <summary>Return a borrowed array element/object member by insertion order.</summary>
    function Child(Index: Integer): TRuneJsonValue;
    /// <summary>Number of array elements/object members.</summary>
    function Count: Integer;
    /// <summary>Set a string field; validates Unicode and quotes it without changing unrelated fields.</summary>
    procedure SetString(const Name, Value: string);
    /// <summary>Set a Boolean field.</summary>
    procedure SetFlag(const Name: string; Value: Boolean);
    /// <summary>Set a 0/1 numeric field as used by Rune checkboxes.</summary>
    procedure SetBit(const Name: string; Value: Boolean);
    /// <summary>Set a signed integer field without locale conversion.</summary>
    procedure SetInteger(const Name: string; Value: Integer);
    /// <summary>Set a Unicode string, or JSON null when Value is empty.</summary>
    procedure SetNullableString(const Name, Value: string);
    /// <summary>Replace a field with a complete strict JSON array; invalid or non-array input fails before replacement.</summary>
    procedure SetArrayJson(const Name, Encoded: string);
    /// <summary>JSON token type before scalar overlays.</summary>
    property Kind: TRuneJsonKind read FKind;
    /// <summary>Decoded string, Boolean spelling or original numeric lexeme.</summary>
    property Text: string read FText;
  end;

  /// <summary>Strict duplicate-rejecting document with bounded nesting and no number coercion.</summary>
  TRuneBindingJson = class
  private
    FSource, FBoundedArrayName: string;
    FPos, FNodes, FBoundedArrayLimit: Integer;
    FHasBoundedArray: Boolean;
    FRoot: TRuneJsonValue;
    procedure SkipWS;
    function StrToken: string;
    function NumberToken: string;
    procedure Take(C: Char);
    function ParseValue(Depth: Integer; ArrayLimit: Integer = -1): TRuneJsonValue;
  public
    /// <summary>Read strictly bounded JSON, preserving untouched token data and rejecting duplicate object keys; an explicit named array limit is checked before decoding each additional element.</summary>
    constructor Create(const Source: string; const BoundedArrayName: string = ''; BoundedArrayLimit: Integer = 0);
    /// <summary>Return a conservative owned document descriptor, decoded strings and collection slot budget.</summary>
    function OwnedDocumentBytes: Int64;
    /// <summary>Return that budget when the opt-in bounded field actually occurred; otherwise zero.</summary>
    function BoundedDocumentBytes: Int64;
    /// <summary>Dispose the parsed document and all borrowed values.</summary>
    destructor Destroy; override;
    /// <summary>Serialize the document without any floating-point round trips.</summary>
    function Encode: string;
    /// <summary>Borrow the root value until document destruction.</summary>
    property Root: TRuneJsonValue read FRoot;
  end;

  /// <summary>Count the bytes in a quoted UTF-8 scalar, including escaping, without first allocating an encoding.</summary>
function RuneBindingQuotedBytes(const S: string): Integer;
/// <summary>Encode one well-formed Unicode string as a JSON literal; rejects NUL.</summary>
function RuneBindingQuote(const S: string): string;
/// <summary>Read a nonnegative JSON integer without signed or floating-point conversion.</summary>
function RuneBindingUInt(V: TRuneJsonValue): UInt64;

implementation

uses RuneWireUtf8;

procedure Invalid;
begin
  raise ERuneProtocolError.Create('Invalid binding JSON syntax, duplicate field, or resource limit')
end;

procedure TRuneJsonBuilder.Append(const Value: string);
var
  N, Needed, Capacity: Integer;
begin
  N := System.Length(Value);
  if N = 0 then
    Exit;
  if N > 16 * 1024 * 1024 - FLength then
    Invalid;
  Needed := FLength + N;
  if Needed > System.Length(FBuffer) then
  begin
    Capacity := System.Length(FBuffer) * 2;
    if Capacity < 64 then
      Capacity := 64;
    if Capacity < Needed then
      Capacity := Needed;
    if Capacity > 16 * 1024 * 1024 then
      Capacity := 16 * 1024 * 1024;
    SetLength(FBuffer, Capacity)
  end;
  Move(Value[1], FBuffer[FLength + 1], N * SizeOf(Char));
  FLength := Needed
end;

function TRuneJsonBuilder.Value: string;
begin
  Result := Copy(FBuffer, 1, FLength)
end;

/// <summary>Count UTF-8 bytes of a quoted scalar before allocating its encoded text.</summary>
function RuneBindingQuotedBytes(const S: string): Integer;
var
  I, N: Integer;
begin
  Result := 2;
  I := 1;
  while I <= Length(S) do
  begin
    N := Ord(S[I]);
    Inc(I);
    case N of
      0:
        Invalid;
      1 .. 31:
        Inc(Result, 6);
      34, 92:
        Inc(Result, 2);
      $D800 .. $DBFF:
        begin
          if (I > Length(S)) or (Ord(S[I]) < $DC00) or (Ord(S[I]) > $DFFF) then
            Invalid;
          Inc(I);
          Inc(Result, 4)
        end;
      $DC00 .. $DFFF:
        Invalid;
    else
      if N < 128 then
        Inc(Result)
      else if N < $800 then
        Inc(Result, 2)
      else
        Inc(Result, 3)
    end;
    if Result > 16 * 1024 * 1024 then
      Invalid
  end
end;

function RuneBindingQuote(const S: string): string;
const
  Hex = '0123456789ABCDEF';
var
  B: TRuneJsonBuilder;
  I, N, Start: Integer;
  C: Char;
begin
  RuneBindingQuotedBytes(S);
  B := TRuneJsonBuilder.Create;
  try
    B.Append('"');
    Start := 1;
    for I := 1 to Length(S) do
    begin
      C := S[I];
      N := Ord(C);
      if (N >= 32) and (C <> '"') and (C <> '\') then
        Continue;
      B.Append(Copy(S, Start, I - Start));
      if N >= 32 then
      begin
        B.Append('\');
        B.Append(C)
      end
      else
      begin
        B.Append('\u00');
        B.Append(WideChar(Hex[(N shr 4) + 1]));
        B.Append(WideChar(Hex[(N and $F) + 1]))
      end;
      Start := I + 1
    end;
    B.Append(Copy(S, Start, Length(S) - Start + 1));
    B.Append('"');
    Result := B.Value
  finally
    B.Free
  end
end;

function RuneBindingUInt(V: TRuneJsonValue): UInt64;
var
  I, D: Integer;
begin
  if (V = nil) or (V.Kind <> jkNumber) or (V.Text = '') then
    Invalid;
  Result := 0;
  for I := 1 to Length(V.Text) do
  begin
    if (V.Text[I] < '0') or (V.Text[I] > '9') then
      Invalid;
    D := Ord(V.Text[I]) - Ord('0');
    if Result > (High(UInt64) - UInt64(D)) div 10 then
      Invalid;
    Result := Result * 10 + UInt64(D);
  end
end;

destructor TRuneJsonValue.Destroy;
begin
  FFields.Free;
  FChildren.Free;
  inherited
end;

procedure TRuneJsonValue.Add(Child: TRuneJsonValue);
begin
  if FChildren = nil then
    FChildren := TObjectList<TRuneJsonValue>.Create(True);
  if Kind = jkObject then
  begin
    if FFields = nil then
      FFields := TDictionary<string, TRuneJsonValue>.Create;
    if FFields.ContainsKey(Child.FName) then
      Invalid;
    FFields.Add(Child.FName, Child);
  end;
  FChildren.Add(Child)
end;

function TRuneJsonValue.Count: Integer;
begin
  if FChildren = nil then
    Result := 0
  else
    Result := FChildren.Count
end;

function TRuneJsonValue.Child(Index: Integer): TRuneJsonValue;
begin
  if (Index < 0) or (Index >= Count) then
    raise EListError.Create('Invalid binding JSON child index');
  Result := FChildren[Index]
end;

function TRuneJsonValue.Field(const Name: string): TRuneJsonValue;
begin
  if (FFields = nil) or not FFields.TryGetValue(Name, Result) then
    Result := nil
end;

procedure TRuneJsonValue.SetScalar(const Name, Encoded: string);
var
  V: TRuneJsonValue;
begin
  if (Kind <> jkObject) or (Encoded = '') then
    Invalid;
  V := Field(Name);
  if V = nil then
  begin
    V := TRuneJsonValue.Create;
    try
      V.FName := Name;
      Add(V)
    except
      V.Free;
      raise
    end;
  end;
  V.FReplacement := Encoded;
end;

procedure TRuneJsonValue.SetString(const Name, Value: string);
begin
  SetScalar(Name, RuneBindingQuote(Value))
end;

procedure TRuneJsonValue.SetFlag(const Name: string; Value: Boolean);
begin
  if Value then
    SetScalar(Name, 'true')
  else
    SetScalar(Name, 'false')
end;

procedure TRuneJsonValue.SetBit(const Name: string; Value: Boolean);
begin
  if Value then
    SetScalar(Name, '1')
  else
    SetScalar(Name, '0')
end;

procedure TRuneJsonValue.SetInteger(const Name: string; Value: Integer);
begin
  SetScalar(Name, string(IntToStr(Value)))
end;

procedure TRuneJsonValue.SetNullableString(const Name, Value: string);
begin
  if Value = '' then
    SetScalar(Name, 'null')
  else
    SetString(Name, Value)
end;

procedure TRuneJsonValue.SetArrayJson(const Name, Encoded: string);
var
  J: TRuneBindingJson;
begin
  J := TRuneBindingJson.Create(Encoded);
  try
    if J.Root.Kind <> jkArray then
      Invalid;
    SetScalar(Name, Encoded)
  finally
    J.Free
  end
end;

procedure TRuneJsonValue.Emit(const Source: string; B: TRuneJsonBuilder);
var
  I: Integer;
  V: TRuneJsonValue;
begin
  if B.Length > 16 * 1024 * 1024 then
    Invalid;
  if FReplacement <> '' then
  begin
    B.Append(FReplacement);
    Exit
  end;
  case Kind of
    jkObject, jkArray:
      begin
        if Kind = jkObject then
          B.Append('{')
        else
          B.Append('[');
        for I := 0 to Count - 1 do
        begin
          if I > 0 then
            B.Append(',');
          V := Child(I);
          if Kind = jkObject then
          begin
            B.Append(RuneBindingQuote(V.FName));
            B.Append(':')
          end;
          V.Emit(Source, B)
        end;
        if Kind = jkObject then
          B.Append('}')
        else
          B.Append(']')
      end;
  else
    B.Append(Copy(Source, FStart, FEnd - FStart))
  end
end;

constructor TRuneBindingJson.Create(const Source: string; const BoundedArrayName: string; BoundedArrayLimit: Integer);
begin
  inherited Create;
  if ((BoundedArrayName = '') <> (BoundedArrayLimit = 0)) or (BoundedArrayLimit < 0) or (BoundedArrayLimit > 1048576) then
    Invalid;
  FBoundedArrayName := BoundedArrayName;
  FBoundedArrayLimit := BoundedArrayLimit;
  if (Length(Source) = 0) or (Length(Source) > 16 * 1024 * 1024) or (Length(WireEncode(Source)) > 16 * 1024 * 1024) then
    Invalid;
  FSource := Source;
  FPos := 1;
  FRoot := ParseValue(1);
  SkipWS;
  if FPos <= Length(FSource) then
    Invalid;
  if FHasBoundedArray and (BoundedDocumentBytes > 16 * 1024 * 1024) then Invalid
end;

// Payload reservation for each actual dictionary slot: the key/value descriptors,
 // plus space for the hash and index metadata used by the collection. This is
 // deliberately a conservative slot budget, not a measurement of allocator overhead.
type
  TRuneJsonDictionarySlotBudget = record
    Key: string;
    Value: TRuneJsonValue;
    Hash, Index: NativeInt;
  end;

function TRuneJsonValue.OwnedTreeBytes: Int64;
var I: Integer;
begin
  Result := InstanceSize;
  // FFields references the same FName string as its owning child; count its
  // UTF-16 storage once, and count the separate key pointer in the slot budget.
  if FName <> '' then Inc(Result, Int64(System.Length(FName)+1)*SizeOf(Char));
  if FText <> '' then Inc(Result, Int64(System.Length(FText)+1)*SizeOf(Char));
  if FReplacement <> '' then Inc(Result, Int64(System.Length(FReplacement)+1)*SizeOf(Char));
  if FChildren <> nil then begin
    Inc(Result,FChildren.InstanceSize+Int64(FChildren.Capacity)*SizeOf(TRuneJsonValue));
    for I:=0 to FChildren.Count-1 do Inc(Result,FChildren[I].OwnedTreeBytes)
  end;
  if FFields <> nil then Inc(Result,FFields.InstanceSize+Int64(FFields.Capacity)*SizeOf(TRuneJsonDictionarySlotBudget));
end;

function TRuneBindingJson.OwnedDocumentBytes: Int64;
begin
  Result:=InstanceSize+Int64(System.Length(FSource)+1)*SizeOf(Char)+
    Int64(System.Length(FBoundedArrayName)+1)*SizeOf(Char);
  if FRoot<>nil then Inc(Result,FRoot.OwnedTreeBytes)
end;

function TRuneBindingJson.BoundedDocumentBytes: Int64;
begin
  if FHasBoundedArray then Result:=OwnedDocumentBytes else Result:=0
end;

destructor TRuneBindingJson.Destroy;
begin
  FRoot.Free;
  inherited
end;

function TRuneBindingJson.Encode: string;
var
  B: TRuneJsonBuilder;
begin
  B := TRuneJsonBuilder.Create;
  try
    FRoot.Emit(FSource, B);
    Result := B.Value
  finally
    B.Free
  end;
  if Length(WireEncode(Result)) > 16 * 1024 * 1024 then
    Invalid
end;

procedure TRuneBindingJson.SkipWS;
begin
  while (FPos <= Length(FSource)) and (Ord(FSource[FPos]) in [9, 10, 13, 32]) do
    Inc(FPos)
end;

procedure TRuneBindingJson.Take(C: Char);
begin
  if (FPos > Length(FSource)) or (FSource[FPos] <> C) then
    Invalid;
  Inc(FPos)
end;

function TRuneBindingJson.StrToken: string;
var
  B: TRuneJsonBuilder;
  Start, I, V, D: Integer;
  C: Char;
begin
  Take('"');
  Start := FPos;
  B := nil;
  try
    while FPos <= Length(FSource) do
    begin
      C := FSource[FPos];
      if C = '"' then
      begin
        if B = nil then
          Result := Copy(FSource, Start, FPos - Start)
        else
        begin
          B.Append(Copy(FSource, Start, FPos - Start));
          Result := B.Value
        end;
        Inc(FPos);
        WireEncode(Result);
        Exit
      end;
      if Ord(C) < 32 then
        Invalid;
      if C <> '\' then
      begin
        Inc(FPos);
        Continue
      end;
      if B = nil then
        B := TRuneJsonBuilder.Create;
      B.Append(Copy(FSource, Start, FPos - Start));
      Inc(FPos);
      if FPos > Length(FSource) then
        Invalid;
      C := FSource[FPos];
      Inc(FPos);
      case C of
        '"', '\', '/':
          B.Append(C);
        'b':
          B.Append(#8);
        'f':
          B.Append(#12);
        'n':
          B.Append(#10);
        'r':
          B.Append(#13);
        't':
          B.Append(#9);
        'u':
          begin
            V := 0;
            for I := 1 to 4 do
            begin
              if FPos > Length(FSource) then
                Invalid;
              C := FSource[FPos];
              Inc(FPos);
              case C of
                '0' .. '9':
                  D := Ord(C) - 48;
                'A' .. 'F':
                  D := Ord(C) - 55;
                'a' .. 'f':
                  D := Ord(C) - 87;
              else
                Invalid;
                D := 0
              end;
              V := V * 16 + D
            end;
            B.Append(Char(V))
          end;
      else
        Invalid
      end;
      Start := FPos
    end;
    Invalid;
    Result := ''
  finally
    B.Free
  end
end;

function TRuneBindingJson.NumberToken: string;
var
  Start: Integer;
  function Digit: Boolean;
  begin
    Result := (FPos <= Length(FSource)) and (FSource[FPos] >= '0') and (FSource[FPos] <= '9')
  end;
  procedure Digits;
  begin
    if not Digit then
      Invalid;
    while Digit do
      Inc(FPos)
  end;

begin
  Start := FPos;
  if FSource[FPos] = '-' then
    Inc(FPos);
  if not Digit then
    Invalid;
  if FSource[FPos] = '0' then
    Inc(FPos)
  else
    Digits;
  if (FPos <= Length(FSource)) and (FSource[FPos] = '.') then
  begin
    Inc(FPos);
    Digits
  end;
  if (FPos <= Length(FSource)) and ((FSource[FPos] = 'e') or (FSource[FPos] = 'E')) then
  begin
    Inc(FPos);
    if (FPos <= Length(FSource)) and ((FSource[FPos] = '-') or (FSource[FPos] = '+')) then
      Inc(FPos);
    Digits
  end;
  Result := Copy(FSource, Start, FPos - Start)
end;

function TRuneBindingJson.ParseValue(Depth: Integer; ArrayLimit: Integer): TRuneJsonValue;
var
  K, LiteralValue: string;
  Close, C: Char;
  ChildNode: TRuneJsonValue;
  ChildLimit: Integer;
begin
  SkipWS;
  Inc(FNodes);
  if (Depth > 128) or (FNodes > 1048576) or (FPos > Length(FSource)) then
    Invalid;
  Result := TRuneJsonValue.Create;
  try
    Result.FStart := FPos;
    C := FSource[FPos];
    if (ArrayLimit >= 0) and (C <> '[') then Invalid;
    case C of
      '{', '[':
        begin
          if C = '{' then
          begin
            Result.FKind := jkObject;
            Close := '}'
          end
          else
          begin
            Result.FKind := jkArray;
            Close := ']'
          end;
          Inc(FPos);
          SkipWS;
          if (FPos > Length(FSource)) or (FSource[FPos] <> Close) then
            repeat
              ChildLimit := -1;
              if Result.Kind = jkObject then
              begin
                K := StrToken;
                SkipWS;
                Take(':');
                if (FBoundedArrayName <> '') and (K = FBoundedArrayName) then begin
                  FHasBoundedArray := True;
                  ChildLimit := FBoundedArrayLimit
                end
              end
              else if (ArrayLimit >= 0) and (Result.Count >= ArrayLimit) then Invalid;
              // This guard is before the recursive value decoder and its allocation.
              ChildNode := ParseValue(Depth + 1, ChildLimit);
              try
                ChildNode.FName := K;
                Result.Add(ChildNode)
              except
                ChildNode.Free;
                raise
              end;
              SkipWS;
              if (FPos <= Length(FSource)) and (FSource[FPos] = Close) then
                Break;
              Take(',');
              SkipWS;
            until False;
          Take(Close)
        end;
      '"':
        begin
          Result.FKind := jkString;
          Result.FText := StrToken
        end;
      '-', '0' .. '9':
        begin
          Result.FKind := jkNumber;
          Result.FText := NumberToken
        end;
      't', 'f', 'n':
        begin
          case C of
            't':
              LiteralValue := 'true';
            'f':
              LiteralValue := 'false';
          else
            LiteralValue := 'null'
          end;
          if Copy(FSource, FPos, Length(LiteralValue)) <> LiteralValue then
            Invalid;
          Inc(FPos, Length(LiteralValue));
          Result.FText := LiteralValue;
          if C = 'n' then
            Result.FKind := jkNull
          else
            Result.FKind := jkBoolean
        end;
    else
      Invalid
    end;
    Result.FEnd := FPos
  except
    Result.Free;
    raise
  end
end;

end.