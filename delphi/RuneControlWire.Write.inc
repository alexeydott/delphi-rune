// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
type
  TWireBuilder = record
    Buf: string;
    Used: Integer;
    procedure Put(const S: string);
    function Done: string;
  end;

procedure TWireBuilder.Put(const S: string);
var
  Cap, N: Integer;
begin
  N := Length(S);
  if N = 0 then
    Exit;
  if N > JsonLimit - Used then
    Bad('Control JSON exceeds size limit');
  if Used + N > Length(Buf) then
  begin
    Cap := Length(Buf) * 2;
    if Cap < 64 then
      Cap := 64;
    if Cap < Used + N then
      Cap := Used + N;
    if Cap > JsonLimit then
      Cap := JsonLimit;
    SetLength(Buf, Cap);
  end;
  Move(S[1], Buf[Used + 1], N * SizeOf(Char));
  Inc(Used, N);
end;

function TWireBuilder.Done: string;
begin
  Result := Copy(Buf, 1, Used)
end;

function InputUtf8(const S: string): UTF8String;
begin
  if Pos(#0, S) <> 0 then
    raise ERuneBridgeInputError.CreateStatus('encode control text', RUNE_BAD_ARGUMENT, 'NUL is not allowed in control wire text');
  try
    Result := WireEncode(S)
  except
    on E: ERuneProtocolError do
      raise ERuneBridgeInputError.CreateStatus('encode control text', RUNE_BAD_UTF8, string(E.Message))
  end;
end;

function Quoted(const S: string; MaxBytes: Integer = JsonLimit): string;
var
  B: TWireBuilder;
  I, Start, Ch: Integer;
  E: string;
  U: UTF8String;
begin
  if Length(S) > MaxBytes then
    Bad('Control text too long');
  U := InputUtf8(S);
  if Length(U) > MaxBytes then
    Bad('Control text is too long in UTF-8 bytes');
  B := Default (TWireBuilder);
  B.Put('"');
  Start := 1;
  for I := 1 to Length(S) do
  begin
    Ch := Ord(S[I]);
    case Ch of
      8:
        E := '\b';
      9:
        E := '\t';
      10:
        E := '\n';
      12:
        E := '\f';
      13:
        E := '\r';
      34:
        E := '\"';
      92:
        E := '\\';
    else
      if Ch < 32 then
        E := '\u00' + string(IntToHex(Ch, 2))
      else
        Continue
    end;
    B.Put(Copy(S, Start, I - Start));
    B.Put(E);
    Start := I + 1;
  end;
  B.Put(Copy(S, Start, MaxInt));
  B.Put('"');
  Result := B.Done;
end;

procedure NeedLine(const S, Name: string);
var
  I, C: Integer;
  HasText: Boolean;
begin
  HasText := False;
  for I := 1 to Length(S) do
  begin
    C := Ord(S[I]);
    if not(((C >= 9) and (C <= 13)) or (C = 32) or (C = $85) or (C = $A0) or (C = $1680) or ((C >= $2000) and (C <= $200A)) or (C = $2028) or (C = $2029) or (C = $202F) or (C = $205F) or (C = $3000))
    then
    begin
      HasText := True;
      Break
    end;
  end;
  if not HasText or (Pos(#10, S) <> 0) or (Pos(#13, S) <> 0) or (Pos(WideChar($85), S) <> 0) or (Pos(WideChar($2028), S) <> 0) or (Pos(WideChar($2029), S) <> 0) then
    Bad(Name + ' must be nonempty and single-line');
end;

function Flag(B: Boolean): string;
begin
  if B then
    Result := 'true'
  else
    Result := 'false'
end;

function Decimal(D: Double): string;
var
  F: TFormatSettings;
begin
  if IsNan(D) or IsInfinite(D) then
    Bad('Expected a finite number');
{$IFDEF FPC}F := DefaultFormatSettings; {$ELSE}F := TFormatSettings.Invariant; {$ENDIF}
  F.DecimalSeparator := '.';
  Result := string(FloatToStr(D, F));
end;

function Nullable(const S: string): string;
begin
  if S = '' then
    Result := 'null'
  else
    Result := Quoted(S)
end;
