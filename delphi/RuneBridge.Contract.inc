// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Internal preflight common to runtime discovery and direct OS imports.
type
  TNativeSdkContract = function(ABuffer: PByte; ACapacity: Cardinal): Integer; cdecl;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  PRuneLinkMap = ^TRuneLinkMap;

  // The public initial fields of the glibc link_map (link.h).
  TRuneLinkMap = record
    Address: NativeUInt;
    FileName: PAnsiChar;
  end;

  TRuneDlInfo = record
    FileName: PAnsiChar;
    BaseAddress: Pointer;
    SymbolName: PAnsiChar;
    SymbolAddress: Pointer;
  end;
{$ENDIF}
{$IF DEFINED(MSWINDOWS)}

const
  RuneModuleFromAddress = $00000004;
  RuneModuleDontAddReference = $00000002;
function RuneGetModuleFromAddress(Flags: DWORD; Address: Pointer; out Module: HMODULE): BOOL; stdcall; external 'kernel32' name 'GetModuleHandleExW';
{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
// glibc >= 2.34 supplies dl* from libc; older glibc still needs libdl.
// A plain FPC console program need not link libc for any other reason.
{$linklib c}

// Resolve relocations now, so a failed dependency cannot terminate a later ABI call.
// On Linux RTLD_LOCAL is zero; do not make a bridge's symbols global.
const
  RuneRtldNowLocal = 2;
  RuneRtldDiLinkMap = 2;
  RuneRtldDlLinkMap = 2;

function RuneDlopen(AFile: PAnsiChar; AFlags: LongInt): Pointer; cdecl; external 'dl' name 'dlopen';
function RuneDlsym(AModule: Pointer; AName: PAnsiChar): Pointer; cdecl; external 'dl' name 'dlsym';
function RuneDlclose(AModule: Pointer): LongInt; cdecl; external 'dl' name 'dlclose';
function RuneDlerror: PAnsiChar; cdecl; external 'dl' name 'dlerror';
function RuneDlinfo(AModule: Pointer; ARequest: LongInt; AResult: Pointer): LongInt; cdecl; external 'dl' name 'dlinfo';
function RuneDladdr1(AAddress: Pointer; out AInfo: TRuneDlInfo; out ALinkMap: Pointer; ARequest: LongInt): LongInt; cdecl; external 'dl' name 'dladdr1';
{$ENDIF}

function NativeBridgeExport(AModule: TBridgeModule; AName: PAnsiChar): Pointer;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := Pointer(GetProcAddress(HMODULE(AModule), AName));
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  Result := RuneDlsym(Pointer(AModule), AName);
{$ELSE}
  Result := nil;
{$ENDIF}
end;

function NativeBridgeOwnsExport(AOwner, AExport: Pointer): Boolean;
{$IF DEFINED(MSWINDOWS)}
var
  Module: HMODULE;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
var
  Info: TRuneDlInfo;
  LinkMap: Pointer;
{$ENDIF}
begin
  Result := False;
  if (AOwner = nil) or (AExport = nil) then
    Exit;
{$IF DEFINED(MSWINDOWS)}
  Module := 0;
  Result := RuneGetModuleFromAddress(RuneModuleFromAddress or RuneModuleDontAddReference, AExport, Module) and (Pointer(Module) = AOwner);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  LinkMap := nil;
  // dlsym(handle, name) can also return a dependency's symbol. Require the exact link map.
  Result := (RuneDladdr1(AExport, Info, LinkMap, RuneRtldDlLinkMap) <> 0) and (LinkMap = AOwner);
{$ENDIF}
end;

function ResolveSdkContract(Module: TBridgeModule; Owner: Pointer; DirectStamp: TNativeSdkContract; out Table: TBridgeProcs; out Detail: string): Integer;
var
  S: TBridgeSymbol;
  Proc: TNativeSdkContract;
  Stamp: array [0 .. RUNE_SDK_CONTRACT_SIZE - 1] of Byte;
  RC, I: Integer;
  Match: Boolean;
  Actual: string;
const
  Digits: string = '0123456789abcdef';
begin
  Detail := '';
  for S := Low(TBridgeSymbol) to High(TBridgeSymbol) do
  begin
    Table[S] := NativeBridgeExport(Module, BridgeExport[S]);
    if not NativeBridgeOwnsExport(Owner, Table[S]) then
    begin
      Detail := 'missing required native export ' + UnicodeString(AnsiString(BridgeExport[S]));
      Exit(RUNE_LOAD_MISSING_EXPORT);
    end;
    // The pinned, side-effect-free bootstrap is the first target. No app entry is called.
    if S <> rbSdkContractV1 then
      Continue;
    if Assigned(DirectStamp) then
      Proc := DirectStamp
    else
      Proc := TNativeSdkContract(Table[S]);
    for I := Low(Stamp) to High(Stamp) do
      Stamp[I] := RUNE_SDK_CONTRACT_V1[I] xor $ff;
    RC := Proc(@Stamp[0], SizeOf(Stamp));
    if RC <> RUNE_OK then
    begin
      Detail := 'SDK contract bootstrap failed with status ' + string(IntToStr(RC)) + '; expected SHA-256 ' + RUNE_SDK_CONTRACT_HEX;
      Exit(RUNE_LOAD_CONTRACT_MISMATCH)
    end;
    Match := True;
    for I := Low(Stamp) to High(Stamp) do
      if Stamp[I] <> RUNE_SDK_CONTRACT_V1[I] then
        Match := False;
    if not Match then
    begin
      SetLength(Actual, 2 * Length(Stamp));
      for I := Low(Stamp) to High(Stamp) do
      begin
        Actual[2 * I + 1] := Digits[(Stamp[I] shr 4) + 1];
        Actual[2 * I + 2] := Digits[(Stamp[I] and 15) + 1]
      end;
      Detail := 'SDK contract mismatch: expected ' + RUNE_SDK_CONTRACT_HEX + ', actual ' + Actual;
      Exit(RUNE_LOAD_CONTRACT_MISMATCH)
    end;
  end;
  Result := RUNE_OK
end;

{$IFDEF RUNE_BRIDGE_STATIC}
function DirectSdkContract(ABuffer: PByte; ACapacity: Cardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_sdk_contract_v1';

{$IFDEF MSWINDOWS}

// Delphi's startup handler can collapse an initialization exception to "runtime error 217".
// Report the original error without a dialog or opening any output destination.
// A reporting failure must never replace the original loader exception.
procedure ReportDirectContractFailure(const Failure: EBridgeLoadError);
var
  Msg: UnicodeString;
  Bytes: UTF8String;
  Err: THandle;
  Written: DWORD;
begin
  try
    Msg := 'Rune bridge: ' + UnicodeString(Failure.Message) + #13#10;
    Err := GetStdHandle(STD_ERROR_HANDLE);
    if (Err <> 0) and (Err <> INVALID_HANDLE_VALUE) then
    begin
      Bytes := UTF8Encode(Msg);
      if Length(Bytes) <> 0 then
        WriteFile(Err, Bytes[1], Length(Bytes), Written, nil);
    end;
    OutputDebugStringW(PWideChar(Msg));
  except
    { Preserve the precise EBridgeLoadError raised by the preflight. }
  end;
end;
{$ENDIF}

// Fail before application code can call even a host-free ABI operation.
// Validate the already imported module. Never select or load a fallback file.
procedure CheckDirectBridgeContract;
var
  Module: TBridgeModule;
  Owner: Pointer;
  Code: Integer;
  Detail: string;
  Table: TBridgeProcs;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
const
  RtldNoLoad = 4;
var
  LinkMap: PRuneLinkMap;
{$ENDIF}
begin
{$IF DEFINED(MSWINDOWS)}
  Module := TBridgeModule(GetModuleHandleW(PWideChar(UnicodeString(RUNE_BRIDGE_FILE_NAME))));
  Owner := Pointer(Module);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  Owner := nil;
  Module := TBridgeModule(RuneDlopen('librune_bridge.so', RuneRtldNowLocal or RtldNoLoad));
  LinkMap := nil;
  if (Module <> 0) and (RuneDlinfo(Pointer(Module), RuneRtldDiLinkMap, @LinkMap) = 0) then
    Owner := Pointer(LinkMap);
{$ELSE}
  Module := 0;
  Owner := nil;
{$ENDIF}
  try
    if Owner = nil then
      raise EBridgeLoadError.CreateStatus('validate imported Rune bridge', RUNE_LOAD_OPEN_FAILED, 'cannot identify the native library already imported by the operating system');
    Code := ResolveSdkContract(Module, Owner, DirectSdkContract, Table, Detail);
    if Code <> RUNE_OK then
      raise EBridgeLoadError.CreateStatus('validate imported Rune bridge', Code, Detail)
  finally
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
    if Module <> 0 then
      RuneDlclose(Pointer(Module)); // release the NOLOAD reference only
{$ENDIF}
  end
end;
{$ENDIF}
