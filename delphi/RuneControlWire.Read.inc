// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
type
{$IFDEF FPC}TWireNode = TJSONData; {$ELSE}TWireNode = TJSONValue; {$ENDIF}

function ParseObject(const Text: string): TWireNode;
begin
  if (Length(Text) = 0) or (Length(Text) > JsonLimit) then
    Protocol('empty/oversized payload');
  try
{$IFDEF FPC}Result := GetJSON(WireJsonUtf8(Text), False);
{$ELSE}Result := TJSONObject.ParseJSONValue(Text, True); {$ENDIF}
  except
    on E: Exception do
      raise ERuneProtocolError.Create('Invalid control v1 JSON: ' + string(E.Message))
  end;
  if not(Result is TJSONObject) then
  begin
    Result.Free;
    Protocol('object required')
  end;
end;

function Field(N: TWireNode; const Key: string): TWireNode;
begin
  if not(N is TJSONObject) then
    Protocol(Key + ' requires an object');
{$IFDEF FPC}Result := TJSONObject(N).Find(UTF8Encode(Key)); {$ELSE}Result := TJSONObject(N).GetValue(Key); {$ENDIF}
end;

function NullNode(N: TWireNode): Boolean;
begin {$IFDEF FPC}Result := (N <> nil) and (N.JSONType = jtNull); {$ELSE}Result := N is TJSONNull; {$ENDIF} end;

function SValue(N: TWireNode; const K: string; Opt: Boolean = False; const Fallback: string = ''): string;
var
  V: TWireNode;
  U: UTF8String;
begin
  V := Field(N, K);
  if (V = nil) and Opt then
    Exit(Fallback);
  if not(V is TJSONString) then
    Protocol(K + ' requires a string');
{$IFDEF FPC}Result := WireJsonString(UTF8String(V.AsString)); {$ELSE}Result := V.Value; {$ENDIF}
  U := WireEncode(Result);
  if Length(U) > JsonLimit then
    Protocol('oversized ' + K);
end;

function NullText(N: TWireNode; const K: string; MissingOK: Boolean): string;
var
  V: TWireNode;
begin
  V := Field(N, K);
  if NullNode(V) or ((V = nil) and MissingOK) then
    Exit('');
  Result := SValue(N, K);
  if Result = '' then
    Protocol(K + ' requires a nonempty string or null')
end;

function BoolValue(N: TWireNode; const K: string; DefaultValue: Boolean; Optional: Boolean = True): Boolean;
var
  V: TWireNode;
begin
  V := Field(N, K);
  if (V = nil) and Optional then
    Exit(DefaultValue);
{$IFDEF FPC} if (V = nil) or (V.JSONType <> jtBoolean) then
    Protocol(K + ' requires a boolean');
  Result := V.AsBoolean;
{$ELSE} if not(V is TJSONBool) then
    Protocol(K + ' requires a boolean');
  Result := TJSONBool(V).AsBoolean; {$ENDIF}
end;

function NumText(N: TWireNode; const K: string): string;
var
  V: TWireNode;
begin
  V := Field(N, K);
{$IFDEF FPC} if (V = nil) or (V.JSONType <> jtNumber) then
    Protocol(K + ' requires a number');
  Result := UTF8Decode(UTF8String(V.AsString));
{$ELSE} if not(V is TJSONNumber) then
    Protocol(K + ' requires a number');
  Result := V.Value; {$ENDIF}
end;

function UIntField(N: TWireNode; const K: string): UInt64;
var
  S: string;
  I: Integer;
begin
  S := NumText(N, K);
  if S = '' then
    Protocol(K);
  for I := 1 to Length(S) do
    if (S[I] < '0') or (S[I] > '9') then
      Protocol(K + ' requires unsigned integer');
  if not TryStrToUInt64({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF}, Result) then
    Protocol('unsigned range ' + K);
end;

function RealField(N: TWireNode; const K: string): Double;
var
  S: string;
  F: TFormatSettings;
begin
  S := NumText(N, K); {$IFDEF FPC}F := DefaultFormatSettings; {$ELSE}F := TFormatSettings.Invariant; {$ENDIF}F.DecimalSeparator := '.';
  if not TryStrToFloat({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF}, Result, F) or IsNan(Result) or IsInfinite(Result) then
    Protocol(K + ' requires a finite number');
end;

function EnumOf(const Names: array of string; const S, K: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Names) do
    if Names[I] = S then
      Exit(I);
  Protocol('Unknown ' + K + ': ' + S);
  Result := 0
end;

procedure ReadVersion(N: TWireNode; out V: TRuneControlVersion);
begin
  if UIntField(N, 'version') <> 1 then
    Protocol('unsupported protocol version');
  V.Generation := UIntField(N, 'generation');
  V.Revision := UIntField(N, 'revision');
  if (V.Generation = 0) or (V.Revision = 0) then
    Protocol('zero generation or revision');
end;
