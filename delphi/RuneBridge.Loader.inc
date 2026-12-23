// Path selection and ABI resolution are private to RuneBridge.
type
  TBridgePathKind = (bpkMissing, bpkFile, bpkDirectory);
  TBridgeCandidate = (bcMissing, bcLoaded, bcFailed);
  TBridgeFileIdentity = record
    Volume: UInt64;
    FileId: array[0..15] of Byte;
  end;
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

const
  BridgeEnvName = 'RUNE_BRIDGE_LIB_PATH';
{$IF DEFINED(MSWINDOWS)}
  BridgePathListSeparator = ';';
  // Fixed Win32 values, also available when building against older Pascal Windows units.
  RuneSearchDllLoadDir = $00000100;
  RuneSearchDefaultDirs = $00001000;
  RuneFileIdInfo = 18;
  RuneModuleFromAddress = $00000004;
  RuneModuleDontAddReference = $00000002;
{$ELSE}
  BridgePathListSeparator = ':';
{$ENDIF}

{$IF DEFINED(MSWINDOWS)}
function RuneGetFileId(Handle: THandle; InfoClass: Integer; Buffer: Pointer;
  Size: DWORD): BOOL; stdcall; external 'kernel32' name 'GetFileInformationByHandleEx';
function RuneGetModuleFromAddress(Flags: DWORD; Address: Pointer;
  out Module: HMODULE): BOOL; stdcall; external 'kernel32' name 'GetModuleHandleExW';
{$ENDIF}

var
  BridgeLock: TCriticalSection;
  BridgeLoading: Boolean;
  BridgeModule: TBridgeModule;
  BridgeFile: string;
  BridgeFileIdentity: TBridgeFileIdentity;
  BridgeFileIdentified: Boolean;
  BridgeApi: TBridgeProcs;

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
function RuneDlinfo(AModule: Pointer; ARequest: LongInt; AResult: Pointer): LongInt; cdecl;
  external 'dl' name 'dlinfo';
function RuneDladdr1(AAddress: Pointer; out AInfo: TRuneDlInfo; out ALinkMap: Pointer;
  ARequest: LongInt): LongInt; cdecl; external 'dl' name 'dladdr1';
{$ENDIF}

function NormalizeBridgePath(const AValue: string): string;
{$IF DEFINED(MSWINDOWS)}
var
  Value: string;
  I, PartStart: Integer;
  Extended, ExtendedUNC: Boolean;
{$ENDIF}
begin
  Result := '';
  if (AValue = '') or (Pos(#0, AValue) <> 0) then Exit;
{$IF DEFINED(MSWINDOWS)}
  // Win32 extended paths bypass DOS normalization. Permit only drive/UNC forms,
  // keep their length-enabling prefix, and reject device namespaces and dot segments.
  Extended := Copy(AValue, 1, 4) = '\\?\';
  ExtendedUNC := Extended and SameText(Copy(AValue, 1, 8), '\\?\UNC\');
  if Extended then
  begin
    if Pos('/', AValue) <> 0 then Exit;
    if ExtendedUNC then
      Value := '\\' + Copy(AValue, 9, MaxInt)
    else
      Value := Copy(AValue, 5, MaxInt);
  end
  else
    Value := StringReplace(AValue, '/', '\', [rfReplaceAll]);
  // Reject drive-relative, root-relative, device names, and a bare UNC server.
  if (Length(Value) >= 3) and CharInSet(Value[1], ['A'..'Z', 'a'..'z']) and
    (Value[2] = ':') and (Value[3] = '\') then
  begin
    if Pos(':', Copy(Value, 3, MaxInt)) <> 0 then Exit;
  end
  else
  begin
    if (Extended and not ExtendedUNC) or (Length(Value) < 5) or
       (Copy(Value, 1, 2) <> '\\') or CharInSet(Value[3], ['.', '?', '\']) or
       (Pos(':', Value) <> 0) then Exit;
    I := 3;
    while (I <= Length(Value)) and (Value[I] <> '\') do Inc(I);
    if (I >= Length(Value)) or (Value[I + 1] = '\') then Exit;
  end;
  if Extended then
  begin
    PartStart := 1;
    for I := 1 to Length(Value) + 1 do
      if (I > Length(Value)) or (Value[I] = '\') then
      begin
        if (Copy(Value, PartStart, I - PartStart) = '.') or
           (Copy(Value, PartStart, I - PartStart) = '..') then Exit;
        PartStart := I + 1;
      end;
    if ExtendedUNC then Result := '\\?\UNC\' + Copy(Value, 3, MaxInt)
    else Result := '\\?\' + Value;
  end
  else
    Result := ExpandFileName(Value);
{$ELSE}
  // On POSIX, the kernel resolves '..' after following a preceding symlink.
  // Lexically collapsing it could silently select a different native library.
  if AValue[1] = '/' then Result := AValue;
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
    if Count = 0 then Break;
    if Count < DWORD(Capacity) then
    begin
      SetLength(Result, Count);
      Exit;
    end;
    if Capacity = 32768 then Break;
    Capacity := Capacity * 2;
    if Capacity > 32768 then Capacity := 32768;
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
  if Result = '' then Result := ExtractFileDir(NormalizeBridgePath(ParamStr(0)));
  {$ENDIF}
{$ENDIF}
end;

function ProbeRuneFile(const AFile: string; out AKind: TBridgePathKind;
  out ADetail: string): Integer;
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
    ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_INVALID_DRIVE,
    ERROR_INVALID_NAME, ERROR_BAD_NETPATH, ERROR_BAD_NET_NAME: Exit;
  end;
  Result := Integer(Code);
  if Result = 0 then Result := RUNE_LOAD_OPEN_FAILED;
  ADetail := SysErrorMessage(Result);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  NativePath := UTF8Encode(AFile);
  if fpStat(PAnsiChar(NativePath), Info) = 0 then
  begin
    if fpS_ISREG(Info.st_mode) then AKind := bpkFile
    else if fpS_ISDIR(Info.st_mode) then AKind := bpkDirectory
    else
    begin
      Result := RUNE_LOAD_OPEN_FAILED;
      ADetail := 'not a regular library file';
    end;
    Exit;
  end;
  Code := fpGetErrno;
  if (Code = ESysENOENT) or (Code = ESysENOTDIR) then Exit;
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
  Handle := CreateFileW(PWideChar(AFile), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if Handle = INVALID_HANDLE_VALUE then Exit;
  try
    if not RuneGetFileId(Handle, RuneFileIdInfo, @AId, SizeOf(AId)) then Exit;
    for I := Low(AId.FileId) to High(AId.FileId) do
      if AId.FileId[I] <> 0 then Exit(True);
  finally
    CloseHandle(Handle);
  end;
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  NativePath := UTF8Encode(AFile);
  if fpStat(PAnsiChar(NativePath), Info) <> 0 then Exit;
  AId.Volume := UInt64(Info.st_dev);
  Inode := UInt64(Info.st_ino);
  Move(Inode, AId.FileId[0], SizeOf(Inode));
  Result := Inode <> 0;
{$ENDIF}
end;

function MatchesBridgeFile(const AFile, AKnownPath: string;
  const AKnownId: TBridgeFileIdentity; AKnownIdentified: Boolean): Boolean;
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

function OpenNativeBridge(const AFile: string; const AId: TBridgeFileIdentity;
  AIdentified: Boolean; out AModule: TBridgeModule; out AOwner: Pointer;
  out ADetail: string): Integer;
{$IF DEFINED(MSWINDOWS)}
var
  ActualFile: string;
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
  AModule := TBridgeModule(LoadLibraryExW(PWideChar(AFile), 0,
    RuneSearchDllLoadDir or RuneSearchDefaultDirs));
  if AModule = 0 then
  begin
    Result := Integer(GetLastError);
    if Result = 0 then Result := RUNE_LOAD_OPEN_FAILED;
    ADetail := SysErrorMessage(Result);
  end
  else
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
    if ErrorText <> nil then ADetail := UTF8Decode(RawByteString(ErrorText))
    else ADetail := 'dlopen could not open the library';
  end
  else
  begin
    LinkMap := nil;
    if (RuneDlinfo(Pointer(AModule), RuneRtldDiLinkMap, @LinkMap) <> 0) or
       (LinkMap = nil) or (LinkMap^.FileName = nil) then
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

function IsOptionalBridgeSymbol(S:TBridgeSymbol):Boolean;
begin
  Result := S in [rbAnimationV1, rbPatchFill, rbRegisterFontV1, rbPatchLayoutV1, rbRibbonLoadV1, rbRibbonPatchV1, rbRibbonGetV1,
    rbThemeSetV1, rbThemeGetV1, rbControlPatchV1, rbControlGetV1];
end;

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
  if (AOwner = nil) or (AExport = nil) then Exit;
{$IF DEFINED(MSWINDOWS)}
  Module := 0;
  Result := RuneGetModuleFromAddress(RuneModuleFromAddress or RuneModuleDontAddReference,
    AExport, Module) and (Pointer(Module) = AOwner);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  LinkMap := nil;
  // dlsym(handle, name) can also return a dependency's symbol. Require the exact link map.
  Result := (RuneDladdr1(AExport, Info, LinkMap, RuneRtldDlLinkMap) <> 0) and
    (LinkMap = AOwner);
{$ENDIF}
end;

procedure ReleaseUnpublishedBridge(AModule: TBridgeModule);
begin
  if AModule = 0 then Exit;
{$IF DEFINED(MSWINDOWS)}
  FreeLibrary(HMODULE(AModule));
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  RuneDlclose(Pointer(AModule));
{$ENDIF}
end;

function TryBridgeCandidate(const AOrigin, AValue: string; AAllowDirectory: Boolean;
  out ACode: Integer; out ADetail: string): TBridgeCandidate;
var
  Candidate, ErrorText, OriginText: string;
  Kind: TBridgePathKind;
  Resolved: TBridgeProcs;
  Module: TBridgeModule;
  Owner: Pointer;
  Identity: TBridgeFileIdentity;
  Identified: Boolean;
  ExportId: TBridgeSymbol;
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
    for ExportId := Low(TBridgeSymbol) to High(TBridgeSymbol) do
    begin
      Resolved[ExportId] := NativeBridgeExport(Module, BridgeExport[ExportId]);
      // Optional v1 extension: an older bridge (or a foreign dependency with a same-name
      // export) still supports every original operation, but never exposes this capability.
      if IsOptionalBridgeSymbol(ExportId) then
      begin
        if Resolved[ExportId] <> nil then
          if not NativeBridgeOwnsExport(Owner, Resolved[ExportId]) then
            Resolved[ExportId] := nil;
        Continue;
      end;
      if Resolved[ExportId] = nil then
      begin
        ACode := RUNE_LOAD_MISSING_EXPORT;
        ADetail := OriginText + ' does not export ' + UnicodeString(AnsiString(BridgeExport[ExportId]));
        Exit;
      end;
      if not NativeBridgeOwnsExport(Owner, Resolved[ExportId]) then
      begin
        ACode := RUNE_LOAD_MISSING_EXPORT;
        ADetail := OriginText + ' does not export ' + UnicodeString(AnsiString(BridgeExport[ExportId])) +
          ' itself; the symbol belongs to another native module';
        Exit;
      end;
    end;
    // A partial extension must not mutate a host whose state cannot also be read back.
    if (Resolved[rbRibbonLoadV1] = nil) or (Resolved[rbRibbonPatchV1] = nil) or
       (Resolved[rbRibbonGetV1] = nil) then
    begin
      Resolved[rbRibbonLoadV1] := nil;
      Resolved[rbRibbonPatchV1] := nil;
      Resolved[rbRibbonGetV1] := nil;
    end;
    // A partially available theme API must not mutate unobservable state.
    if (Resolved[rbThemeSetV1] = nil) or (Resolved[rbThemeGetV1] = nil) then
    begin
      Resolved[rbThemeSetV1] := nil;
      Resolved[rbThemeGetV1] := nil;
    end;
    // A control mutation is available only together with an observable versioned snapshot.
    if (Resolved[rbControlPatchV1] = nil) or (Resolved[rbControlGetV1] = nil) then
    begin
      Resolved[rbControlPatchV1] := nil;
      Resolved[rbControlGetV1] := nil;
    end;
    // Publication is one locked transaction. No bridge function runs while the lock is held.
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

function FindAndLoadBridge(const APath: string; out AError: string): Integer;
var
  ExplicitFailure, EnvFailure, EnvPath, PathList, Entry, ProgramDir: string;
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
    if Result then CandidateCode := Code;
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
    if Attempt('explicit path', APath, True) then Exit(CandidateCode);
    ExplicitFailure := AError;
  end;
  EnvPath := GetEnvironmentVariable(BridgeEnvName);
  if EnvPath <> '' then
  begin
    if Attempt(BridgeEnvName, EnvPath, True) then Exit(CandidateCode);
    EnvFailure := AError;
  end;
  // Never ask dlopen/LoadLibrary to resolve a bare filename; never reinterpret an empty
  // or relative PATH element as the caller's current working directory.
  PathList := GetEnvironmentVariable('PATH');
  Start := 1;
  Index := 1;
{$IF DEFINED(MSWINDOWS)}
  Quoted := False;
{$ENDIF}
  while Index <= Length(PathList) + 1 do
  begin
{$IF DEFINED(MSWINDOWS)}
    if (Index <= Length(PathList)) and (PathList[Index] = '"') then Quoted := not Quoted;
    if (Index > Length(PathList)) or ((PathList[Index] = BridgePathListSeparator) and not Quoted) then
{$ELSE}
    if (Index > Length(PathList)) or (PathList[Index] = BridgePathListSeparator) then
{$ENDIF}
    begin
      Entry := Copy(PathList, Start, Index - Start);
{$IF DEFINED(MSWINDOWS)}
      Entry := Trim(Entry);
      if (Length(Entry) >= 2) and (Entry[1] = '"') and (Entry[Length(Entry)] = '"') then
        Entry := Copy(Entry, 2, Length(Entry) - 2);
{$ENDIF}
      if AttemptDir('PATH entry', Entry) then Exit(CandidateCode);
      Start := Index + 1;
    end;
    Inc(Index);
  end;
  ProgramDir := ExecutableRuneDirectory;
  if AttemptDir('executable directory', ProgramDir) then Exit(CandidateCode);
{$IF DEFINED(MSWINDOWS)}
  if AttemptDir('system directory', SystemRuneDirectory) then Exit(CandidateCode);
{$ELSEIF DEFINED(FPC) AND DEFINED(LINUX)}
  if AttemptDir('system library directory', '/usr/local/lib') or
     AttemptDir('system library directory', '/lib') or
     AttemptDir('system library directory', '/usr/lib') or
     AttemptDir('system library directory', '/lib64') or
     AttemptDir('system library directory', '/usr/lib64') then Exit(CandidateCode);
  {$IFDEF CPUX86_64}
  if AttemptDir('system library directory', '/lib/x86_64-linux-gnu') or
     AttemptDir('system library directory', '/usr/lib/x86_64-linux-gnu') then Exit(CandidateCode);
  {$ENDIF}
{$ENDIF}
  AError := 'could not find ' + RUNE_BRIDGE_FILE_NAME +
    ' in absolute PATH entries, the executable directory, or the system library directories';
  if ProgramDir <> '' then AError := AError + ' (executable directory "' + ProgramDir + '")';
  if ExplicitFailure <> '' then AError := ExplicitFailure + '; ' + AError;
  if EnvFailure <> '' then AError := EnvFailure + '; ' + AError;
end;

function DoLoadBridge(const APath: string; out AError: string): Integer;
begin
  AError := '';
  BridgeLock.Acquire;
  try
    if (APath = '') and (BridgeModule <> 0) then Exit(0);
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
