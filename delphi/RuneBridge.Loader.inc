// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Path selection and ABI resolution are private to RuneBridge.
type
  TBridgePathKind = (bpkMissing, bpkFile, bpkDirectory);
  TBridgeCandidate = (bcMissing, bcLoaded, bcFailed);

  TBridgeFileIdentity = record
    Volume: UInt64;
    FileId: array [0 .. 15] of Byte;
  end;

const
  BridgeEnvName = 'RUNE_BRIDGE_LIB_PATH';
{$IF DEFINED(MSWINDOWS)}
  BridgePathListSeparator = ';';
  // Fixed Win32 values, also available when building against older Pascal Windows units.
  RuneSearchDllLoadDir = $00000100;
  RuneSearchDefaultDirs = $00001000;
  RuneFileIdInfo = 18;
{$ELSE}
  BridgePathListSeparator = ':';
{$ENDIF}
{$IF DEFINED(MSWINDOWS)}
function RuneGetFileId(Handle: THandle; InfoClass: Integer; Buffer: Pointer; Size: DWORD): BOOL; stdcall; external 'kernel32' name 'GetFileInformationByHandleEx';
function RuneGetThreadErrorMode: DWORD; stdcall; external 'kernel32' name 'GetThreadErrorMode';
function RuneSetThreadErrorMode(Mode: DWORD; OldMode: PDWORD): BOOL; stdcall; external 'kernel32' name 'SetThreadErrorMode';
{$ENDIF}

var
  BridgeLock: TCriticalSection;
  BridgeLoading: Boolean;
  BridgeModule: TBridgeModule;
  BridgeFile: string;
  BridgeFileIdentity: TBridgeFileIdentity;
  BridgeFileIdentified: Boolean;
  BridgeApi: TBridgeProcs;

function NormalizeBridgePath(const AValue: string): string;
{$IF DEFINED(MSWINDOWS)}
var
  Value: string;
  I, PartStart: Integer;
  Extended, ExtendedUNC: Boolean;
{$ENDIF}
begin
  Result := '';
  if (AValue = '') or (Pos(#0, AValue) <> 0) then
    Exit;
{$IF DEFINED(MSWINDOWS)}
  // Win32 extended paths bypass DOS normalization. Permit only drive/UNC forms,
  // keep their length-enabling prefix, and reject device namespaces and dot segments.
  Extended := Copy(AValue, 1, 4) = '\\?\';
  ExtendedUNC := Extended and SameText(Copy(AValue, 1, 8), '\\?\UNC\');
  if Extended then
  begin
    if Pos('/', AValue) <> 0 then
      Exit;
    if ExtendedUNC then
      Value := '\\' + Copy(AValue, 9, MaxInt)
    else
      Value := Copy(AValue, 5, MaxInt);
  end
  else
    Value := StringReplace(AValue, '/', '\', [rfReplaceAll]);
  // Reject drive-relative, root-relative, device names, and a bare UNC server.
  if (Length(Value) >= 3) and CharInSet(Value[1], ['A' .. 'Z', 'a' .. 'z']) and (Value[2] = ':') and (Value[3] = '\') then
  begin
    if Pos(':', Copy(Value, 3, MaxInt)) <> 0 then
      Exit;
  end
  else
  begin
    if (Extended and not ExtendedUNC) or (Length(Value) < 5) or (Copy(Value, 1, 2) <> '\\') or CharInSet(Value[3], ['.', '?', '\']) or (Pos(':', Value) <> 0) then
      Exit;
    I := 3;
    while (I <= Length(Value)) and (Value[I] <> '\') do
      Inc(I);
    if (I >= Length(Value)) or (Value[I + 1] = '\') then
      Exit;
  end;
  if Extended then
  begin
    PartStart := 1;
    for I := 1 to Length(Value) + 1 do
      if (I > Length(Value)) or (Value[I] = '\') then
      begin
        if (Copy(Value, PartStart, I - PartStart) = '.') or (Copy(Value, PartStart, I - PartStart) = '..') then
          Exit;
        PartStart := I + 1;
      end;
    if ExtendedUNC then
      Result := '\\?\UNC\' + Copy(Value, 3, MaxInt)
    else
      Result := '\\?\' + Value;
  end
  else
    Result := ExpandFileName(Value);
{$ELSE}
  // On POSIX, the kernel resolves '..' after following a preceding symlink.
  // Lexically collapsing it could silently select a different native library.
  if AValue[1] = '/' then
    Result := AValue;
{$ENDIF}
end;

{$IF DEFINED(MSWINDOWS)}

function WindowsModulePath(AModule: TBridgeModule): string;
var
  Capacity: Integer;
  Count: DWORD;
begin
  Capacity := 260;
  repeat
    SetLength(Result, Capacity);
    Count := GetModuleFileNameW(HMODULE(AModule), PWideChar(Result), DWORD(Capacity));
    if Count = 0 then
      Break;
    if Count < DWORD(Capacity) then
    begin
      SetLength(Result, Count);
      Exit;
    end;
    if Capacity = 32768 then
      Break;
    Capacity := Capacity * 2;
    if Capacity > 32768 then
      Capacity := 32768;
  until False;
  Result := '';
end;

function SystemRuneDirectory: string;
var
  Count: UINT;
begin
  SetLength(Result, 32768);
  Count := GetSystemDirectoryW(PWideChar(Result), UINT(Length(Result)));
  if (Count > 0) and (Count < UINT(Length(Result))) then
    SetLength(Result, Count)
  else
    Result := '';
end;
{$ENDIF}

function ExecutableRuneDirectory: string;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
var
  Buffer: RawByteString;
  Count: Integer;
{$ENDIF}
begin
{$IF DEFINED(MSWINDOWS)}
  Result := ExtractFileDir(NormalizeBridgePath(WindowsModulePath(0)));
{$ELSE}
  Result := '';
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  SetLength(Buffer, 4096);
  Count := fpReadLink(PAnsiChar('/proc/self/exe'), PAnsiChar(Buffer), Length(Buffer));
  if (Count > 0) and (Count < Length(Buffer)) then
  begin
    SetLength(Buffer, Count);
    Result := ExtractFileDir(NormalizeBridgePath(UTF8Decode(Buffer)));
  end;
  if Result = '' then
    Result := ExtractFileDir(NormalizeBridgePath(ParamStr(0)));
{$ENDIF}
{$ENDIF}
end;

function ProbeRuneFile(const AFile: string; out AKind: TBridgePathKind; out ADetail: string): Integer;
{$IF DEFINED(MSWINDOWS)}
var
  Attr, Code: DWORD;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
var
  Info: Stat;
  Code: Integer;
  NativePath: UTF8String;
{$ENDIF}
begin
  AKind := bpkMissing;
  ADetail := '';
  Result := 0;
{$IF DEFINED(MSWINDOWS)}
  Attr := GetFileAttributesW(PWideChar(AFile));
  if Attr <> INVALID_FILE_ATTRIBUTES then
  begin
    if (Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
      AKind := bpkDirectory
    else
      AKind := bpkFile;
    Exit;
  end;
  Code := GetLastError;
  case Code of
    ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_INVALID_DRIVE, ERROR_INVALID_NAME, ERROR_BAD_NETPATH, ERROR_BAD_NET_NAME:
      Exit;
  end;
  Result := Integer(Code);
  if Result = 0 then
    Result := RUNE_LOAD_OPEN_FAILED;
  ADetail := SysErrorMessage(Result);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  NativePath := UTF8Encode(AFile);
  if fpStat(PAnsiChar(NativePath), Info) = 0 then
  begin
    if fpS_ISREG(Info.st_mode) then
      AKind := bpkFile
    else if fpS_ISDIR(Info.st_mode) then
      AKind := bpkDirectory
    else
    begin
      Result := RUNE_LOAD_OPEN_FAILED;
      ADetail := 'not a regular library file';
    end;
    Exit;
  end;
  Code := fpGetErrno;
  if (Code = ESysENOENT) or (Code = ESysENOTDIR) then
    Exit;
  Result := RUNE_LOAD_OPEN_FAILED;
  ADetail := UnicodeString(SysErrorMessage(Code));
{$ELSE}
  Result := RUNE_LOAD_UNSUPPORTED;
  ADetail := 'dynamic bridge loading is not supported on this platform';
{$ENDIF}
end;

function NativeFileIdentity(const AFile: string; out AId: TBridgeFileIdentity): Boolean;
{$IF DEFINED(MSWINDOWS)}
var
  Handle: THandle;
  I: Integer;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
var
  NativePath: UTF8String;
  Info: Stat;
  Inode: UInt64;
{$ENDIF}
begin
  Result := False;
  FillChar(AId, SizeOf(AId), 0);
{$IF DEFINED(MSWINDOWS)}
  Handle := CreateFileW(PWideChar(AFile), FILE_READ_ATTRIBUTES, FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit;
  try
    if not RuneGetFileId(Handle, RuneFileIdInfo, @AId, SizeOf(AId)) then
      Exit;
    for I := Low(AId.FileId) to High(AId.FileId) do
      if AId.FileId[I] <> 0 then
        Exit(True);
  finally
    CloseHandle(Handle);
  end;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  NativePath := UTF8Encode(AFile);
  if fpStat(PAnsiChar(NativePath), Info) <> 0 then
    Exit;
  AId.Volume := UInt64(Info.st_dev);
  Inode := UInt64(Info.st_ino);
  Move(Inode, AId.FileId[0], SizeOf(Inode));
  Result := Inode <> 0;
{$ENDIF}
end;

function MatchesBridgeFile(const AFile, AKnownPath: string; const AKnownId: TBridgeFileIdentity; AKnownIdentified: Boolean): Boolean;
var
  Id: TBridgeFileIdentity;
begin
  // A pathname can be replaced while its original module remains mapped.
  // Once we know the physical file, even the same spelling must still match it.
  // Do not case-fold an unidentified path: Windows directories can be case-sensitive.
  if AKnownIdentified then
    Result := NativeFileIdentity(AFile, Id) and CompareMem(@Id, @AKnownId, SizeOf(Id))
  else
    Result := AFile = AKnownPath;
end;

function OpenNativeBridge(const AFile: string; const AId: TBridgeFileIdentity; AIdentified: Boolean; out AModule: TBridgeModule; out AOwner: Pointer; out ADetail: string): Integer;
{$IF DEFINED(MSWINDOWS)}
var
  ActualFile: string;
  OldMode, RestoreCode: DWORD;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
var
  Candidate: UTF8String;
  ErrorText: PAnsiChar;
  LinkMap: PRuneLinkMap;
  ActualFile: string;
{$ENDIF}
begin
  Result := 0;
  ADetail := '';
  AOwner := nil;
{$IF DEFINED(MSWINDOWS)}
  // A malformed image can otherwise open a system-modal Bad Image dialog.
  // Preserve the application's policy, on this thread only, even on failure.
  AModule := 0;
  OldMode := RuneGetThreadErrorMode;
  if not RuneSetThreadErrorMode(OldMode or SEM_FAILCRITICALERRORS, @OldMode) then
  begin
    Result := Integer(GetLastError);
    if Result = 0 then
      Result := RUNE_LOAD_OPEN_FAILED;
    ADetail := 'cannot set thread error mode: ' + SysErrorMessage(Result);
    Exit;
  end;
  RestoreCode := 0;
  try
    AModule := TBridgeModule(LoadLibraryExW(PWideChar(AFile), 0, RuneSearchDllLoadDir or RuneSearchDefaultDirs));
    if AModule = 0 then
    begin
      Result := Integer(GetLastError); // capture before restoring the mode
      if Result = 0 then
        Result := RUNE_LOAD_OPEN_FAILED;
    end;
  finally
    if not RuneSetThreadErrorMode(OldMode, nil) then
    begin
      RestoreCode := GetLastError;
      if RestoreCode = 0 then
        RestoreCode := ERROR_INVALID_PARAMETER;
    end;
  end;
  if Result <> 0 then
    ADetail := SysErrorMessage(Result);
  if RestoreCode <> 0 then
  begin
    if Result = 0 then
      Result := Integer(RestoreCode)
    else
      ADetail := ADetail + '; ';
    ADetail := ADetail + 'cannot restore thread error mode: ' + SysErrorMessage(Integer(RestoreCode));
    Exit;
  end;
  if AModule <> 0 then
  begin
    ActualFile := NormalizeBridgePath(WindowsModulePath(AModule));
    if not MatchesBridgeFile(ActualFile, AFile, AId, AIdentified) then
    begin
      Result := RUNE_LOAD_OPEN_FAILED;
      ADetail := 'the OS resolved a different module: "' + ActualFile + '"';
      // The caller releases this unpublished reference.
    end
    else
      AOwner := Pointer(AModule);
  end;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  Candidate := UTF8Encode(AFile);
  AModule := TBridgeModule(RuneDlopen(PAnsiChar(Candidate), RuneRtldNowLocal));
  if AModule = 0 then
  begin
    ErrorText := RuneDlerror;
    Result := RUNE_LOAD_OPEN_FAILED;
    if ErrorText <> nil then
      ADetail := UTF8Decode(RawByteString(ErrorText))
    else
      ADetail := 'dlopen could not open the library';
  end
  else
  begin
    LinkMap := nil;
    if (RuneDlinfo(Pointer(AModule), RuneRtldDiLinkMap, @LinkMap) <> 0) or (LinkMap = nil) or (LinkMap^.FileName = nil) then
    begin
      Result := RUNE_LOAD_OPEN_FAILED;
      ADetail := 'could not identify the loaded ELF module';
    end
    else
    begin
      ActualFile := NormalizeBridgePath(UTF8Decode(RawByteString(LinkMap^.FileName)));
      if not MatchesBridgeFile(ActualFile, AFile, AId, AIdentified) then
      begin
        Result := RUNE_LOAD_OPEN_FAILED;
        ADetail := 'the OS resolved a different module: "' + ActualFile + '"';
      end
      else
        AOwner := Pointer(LinkMap);
    end;
  end;
{$ELSE}
  AModule := 0;
  Result := RUNE_LOAD_UNSUPPORTED;
  ADetail := 'dynamic bridge loading is not supported on this platform';
{$ENDIF}
end;

procedure ReleaseUnpublishedBridge(AModule: TBridgeModule);
begin
  if AModule = 0 then
    Exit;
{$IF DEFINED(MSWINDOWS)}
  FreeLibrary(HMODULE(AModule));
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  RuneDlclose(Pointer(AModule));
{$ENDIF}
end;

function TryBridgeCandidate(const AOrigin, AValue: string; AAllowDirectory: Boolean; out ACode: Integer; out ADetail: string): TBridgeCandidate;
var
  Candidate, ErrorText, OriginText: string;
  Kind: TBridgePathKind;
  Resolved: TBridgeProcs;
  Module: TBridgeModule;
  Owner: Pointer;
  Identity: TBridgeFileIdentity;
  Identified: Boolean;
begin
  Result := bcMissing;
  ACode := 0;
  ADetail := '';
  Candidate := NormalizeBridgePath(AValue);
  if Candidate = '' then
  begin
    ADetail := AOrigin + ' is not an absolute library path: "' + AValue + '"';
    Exit;
  end;
  ACode := ProbeRuneFile(Candidate, Kind, ErrorText);
  if (ACode = 0) and (Kind = bpkDirectory) and AAllowDirectory then
  begin
    Candidate := IncludeTrailingPathDelimiter(Candidate) + RUNE_BRIDGE_FILE_NAME;
    ACode := ProbeRuneFile(Candidate, Kind, ErrorText);
  end;
  OriginText := AOrigin + ' "' + Candidate + '"';
  if ACode <> 0 then
  begin
    Result := bcFailed;
    ADetail := OriginText + ': ' + ErrorText;
    Exit;
  end;
  if Kind = bpkMissing then
  begin
    ADetail := OriginText + ' does not exist';
    Exit;
  end;
  Result := bcFailed;
  if Kind <> bpkFile then
  begin
    ACode := RUNE_LOAD_OPEN_FAILED;
    ADetail := OriginText + ': expected a native library file, not a directory';
    Exit;
  end;
  if BridgeModule <> 0 then
  begin
    if MatchesBridgeFile(Candidate, BridgeFile, BridgeFileIdentity, BridgeFileIdentified) then
      Result := bcLoaded
    else
    begin
      ACode := RUNE_LOAD_ALREADY_INITIALIZED;
      ADetail := OriginText + ' cannot replace the loaded library "' + BridgeFile + '"';
    end;
    Exit;
  end;
  Module := 0;
  Identified := NativeFileIdentity(Candidate, Identity);
  try
    ACode := OpenNativeBridge(Candidate, Identity, Identified, Module, Owner, ErrorText);
    if ACode <> 0 then
    begin
      ADetail := OriginText + ': ' + ErrorText;
      Exit;
    end;
    ACode := ResolveSdkContract(Module, Owner, nil, Resolved, ErrorText);
    if ACode <> 0 then
    begin
      ADetail := OriginText + ': ' + ErrorText;
      Exit
    end;
    // Publish atomically only after the bootstrap and every required owned export. No host has been created.
    BridgeFile := Candidate;
    BridgeFileIdentity := Identity;
    BridgeFileIdentified := Identified;
    BridgeApi := Resolved;
    BridgeModule := Module;
    Module := 0; // A published module is intentionally not unloaded during process life.
    Result := bcLoaded;
  finally
    ReleaseUnpublishedBridge(Module);
  end;
end;

{$IF DEFINED(FPC) AND DEFINED(LINUX)}
// POSIX supplies bytes. SysUtils.GetEnvironmentVariable may reinterpret each byte
// as an ANSI character or substitute '?' under the C locale. Copy getenv immediately.
function RuneGetenv(Name: PAnsiChar): PAnsiChar; cdecl; external 'c' name 'getenv';

function RuneEnvironmentBytes(Name: PAnsiChar): RawByteString;
var
  P: PAnsiChar;
begin
  P := RuneGetenv(Name);
  if P = nil then
    Result := ''
  else
    Result := RawByteString(P);
end;
{$ENDIF}

function FindAndLoadBridge(const APath: string; out AError: string): Integer;
var
  ExplicitFailure, EnvFailure, EnvPath, Entry, ProgramDir: string;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  PathList: RawByteString;
{$ELSE}
  PathList: string;
{$ENDIF}
  Index, Start, CandidateCode: Integer;
{$IF DEFINED(MSWINDOWS)}
  Quoted: Boolean;
{$ENDIF}
  function Attempt(const Origin, Filename: string; AllowDirectory: Boolean): Boolean;
  var
    Code: Integer;
    Detail: string;
  begin
    case TryBridgeCandidate(Origin, Filename, AllowDirectory, Code, Detail) of
      bcLoaded:
        begin
          AError := '';
          Result := True;
        end;
      bcFailed:
        begin
          AError := Detail;
          Result := True;
        end;
    else
      AError := Detail;
      Result := False;
    end;
    if Result then
      CandidateCode := Code;
  end;

  function AttemptDir(const Origin, Directory: string): Boolean;
  begin
    Result := False;
    if NormalizeBridgePath(Directory) <> '' then
      Result := Attempt(Origin, IncludeTrailingPathDelimiter(Directory) + RUNE_BRIDGE_FILE_NAME, False);
  end;

begin
  Result := RUNE_LOAD_NOT_FOUND;
  AError := '';
{$IF NOT (DEFINED(MSWINDOWS) OR (DEFINED(FPC) AND DEFINED(LINUX)))}
  Result := RUNE_LOAD_UNSUPPORTED;
  AError := 'dynamic bridge loading is supported on Windows and Linux with Free Pascal';
  Exit;
{$ENDIF}
  if APath <> '' then
  begin
    if Attempt('explicit path', APath, True) then
      Exit(CandidateCode);
    ExplicitFailure := AError;
  end;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  if not TryRuneUtf8Path(RuneEnvironmentBytes(BridgeEnvName), EnvPath) then
  begin
    AError := BridgeEnvName + ' is not valid UTF-8; refusing to select another library';
    Exit(RUNE_LOAD_OPEN_FAILED);
  end;
{$ELSE}
{$IFDEF FPC}
  EnvPath := SysUtils.GetEnvironmentVariable(UnicodeString(BridgeEnvName));
{$ELSE}
  EnvPath := GetEnvironmentVariable(BridgeEnvName);
{$ENDIF}
{$ENDIF}
  if EnvPath <> '' then
  begin
    if Attempt(BridgeEnvName, EnvPath, True) then
      Exit(CandidateCode);
    EnvFailure := AError;
  end;
  // Never ask dlopen/LoadLibrary to resolve a bare filename; never reinterpret an empty
  // or relative PATH element as the caller's current working directory.
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  PathList := RuneEnvironmentBytes('PATH');
{$ELSE}
{$IFDEF FPC}
  PathList := SysUtils.GetEnvironmentVariable(UnicodeString('PATH'));
{$ELSE}
  PathList := GetEnvironmentVariable('PATH');
{$ENDIF}
{$ENDIF}
  Start := 1;
  Index := 1;
{$IF DEFINED(MSWINDOWS)}
  Quoted := False;
{$ENDIF}
  while Index <= Length(PathList) + 1 do
  begin
{$IF DEFINED(MSWINDOWS)}
    if (Index <= Length(PathList)) and (PathList[Index] = '"') then
      Quoted := not Quoted;
    if (Index > Length(PathList)) or ((PathList[Index] = BridgePathListSeparator) and not Quoted) then
{$ELSE}
    if (Index > Length(PathList)) or (PathList[Index] = BridgePathListSeparator) then
{$ENDIF}
    begin
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
      // An unusable PATH entry is skipped, never decoded lossily or substituted for CWD.
      if not TryRuneUtf8Path(Copy(PathList, Start, Index - Start), Entry) then
        Entry := '';
{$ELSE}
      Entry := Copy(PathList, Start, Index - Start);
{$ENDIF}
{$IF DEFINED(MSWINDOWS)}
      Entry := Trim(Entry);
      if (Length(Entry) >= 2) and (Entry[1] = '"') and (Entry[Length(Entry)] = '"') then
        Entry := Copy(Entry, 2, Length(Entry) - 2);
{$ENDIF}
      if AttemptDir('PATH entry', Entry) then
        Exit(CandidateCode);
      Start := Index + 1;
    end;
    Inc(Index);
  end;
  ProgramDir := ExecutableRuneDirectory;
  if AttemptDir('executable directory', ProgramDir) then
    Exit(CandidateCode);
{$IF DEFINED(MSWINDOWS)}
  if AttemptDir('system directory', SystemRuneDirectory) then
    Exit(CandidateCode);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  if AttemptDir('system library directory', '/usr/local/lib') or AttemptDir('system library directory', '/lib') or AttemptDir('system library directory', '/usr/lib') or
    AttemptDir('system library directory', '/lib64') or AttemptDir('system library directory', '/usr/lib64') then
    Exit(CandidateCode);
{$IFDEF CPUX86_64}
  if AttemptDir('system library directory', '/lib/x86_64-linux-gnu') or AttemptDir('system library directory', '/usr/lib/x86_64-linux-gnu') then
    Exit(CandidateCode);
{$ENDIF}
{$ENDIF}
  AError := 'could not find ' + RUNE_BRIDGE_FILE_NAME + ' in absolute PATH entries, the executable directory, or the system library directories';
  if ProgramDir <> '' then
    AError := AError + ' (executable directory "' + ProgramDir + '")';
  if ExplicitFailure <> '' then
    AError := ExplicitFailure + '; ' + AError;
  if EnvFailure <> '' then
    AError := EnvFailure + '; ' + AError;
end;

function DoLoadBridge(const APath: string; out AError: string): Integer;
begin
  AError := '';
  BridgeLock.Acquire;
  try
    if (APath = '') and (BridgeModule <> 0) then
      Exit(0);
    if BridgeLoading then
    begin
      AError := 'the native bridge is already initializing on this thread';
      Exit(RUNE_LOAD_REENTRANT);
    end;
    BridgeLoading := True;
    try
      Result := FindAndLoadBridge(APath, AError);
    finally
      BridgeLoading := False;
    end;
  finally
    BridgeLock.Release;
  end;
end;

function RequireBridgeProc(AExport: TBridgeSymbol): Pointer;
begin
  // Acquire/release publishes the table before reading. It never changes after success.
  LoadBridgeLib;
  Result := BridgeApi[AExport];
end;

function RuneBridgeLoadedPath: string;
begin
  BridgeLock.Acquire;
  try
    Result := BridgeFile;
  finally
    BridgeLock.Release;
  end;
end;
