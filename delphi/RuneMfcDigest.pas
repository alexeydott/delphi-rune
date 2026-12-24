// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcDigest;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneErrors;

type
  /// <summary>The platform SHA-256 provider is unavailable or refused the operation.</summary>
  EMfcDigestError = class(ERuneError);
  /// <summary>Lowercase SHA-256 of exact input bytes, including BOM and original line endings.
  /// Delphi uses System.Hash. FPC/Linux loads system OpenSSL libcrypto 3 or 1.1 on demand; a missing provider raises EMfcDigestError.</summary>
function MfcSHA256(const Data: TBytes): string;

implementation

{$IFDEF FPC}

uses Dynlibs;

type
  TSHA256 = function(P: Pointer; Len: SizeUInt; Digest: PByte): PByte; cdecl;

function MfcSHA256(const Data: TBytes): string;
const
  Names: array [0 .. 1] of AnsiString = ('libcrypto.so.3', 'libcrypto.so.1.1');
  Hex: UnicodeString = '0123456789abcdef';
var
  Lib: TLibHandle;
  Fn: TSHA256;
  I: Integer;
  B: array [0 .. 31] of Byte;
  Empty: Byte;
  P: Pointer;
begin
  Lib := NilHandle;
  for I := Low(Names) to High(Names) do
  begin
    Lib := LoadLibrary(Names[I]);
    if Lib <> NilHandle then
      Break;
  end;
  if Lib = NilHandle then
    raise EMfcDigestError.Create('MFC digest requires system OpenSSL libcrypto 3 or 1.1');
  try
    Fn := TSHA256(GetProcedureAddress(Lib, 'SHA256'));
    if not Assigned(Fn) then
      raise EMfcDigestError.Create('System libcrypto does not export SHA256');
    Empty := 0;
    if Length(Data) = 0 then
      P := @Empty
    else
      P := @Data[0];
    if Fn(P, Length(Data), @B[0]) = nil then
      raise EMfcDigestError.Create('System SHA256 failed');
    SetLength(Result, 64);
    for I := 0 to 31 do
    begin
      Result[2 * I + 1] := Hex[(B[I] shr 4) + 1];
      Result[2 * I + 2] := Hex[(B[I] and $f) + 1];
    end;
  finally
    UnloadLibrary(Lib)
  end;
end;
{$ELSE}

uses System.Hash;

function MfcSHA256(const Data: TBytes): string;
var
  H: THashSHA2;
begin
  H := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(Data) > 0 then
    H.Update(Data);
  Result := LowerCase(H.HashAsString);
end;
{$ENDIF}

end.
