// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcRibbonFiles;

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$CODEPAGE UTF8}{$ENDIF}
{$B-} // Bounds-guarded Unicode component scans require short-circuit evaluation.

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  RuneMfcRibbonImport, RuneMfcRibbonAssets;

/// <summary>Converts one local MFC resource. The XML and optional report are staged
/// beside their destinations. Each replacement is atomic; the report is published
/// last. Ordinary publication errors roll the XML back. Consumers of the pair must
/// still verify its content hashes (two files cannot be committed atomically).</summary>
/// <remarks>Input, output and report must be distinct regular files. An output may
/// not be a symlink or another name of the input/report. Ordinary long absolute/relative Win32
/// paths are handled natively without changing the OS policy; caller-supplied device namespaces
/// and alternate streams are not accepted. No directories are created. An optional caller-supplied pixel resolver runs before staging; a rejected result leaves both previous outputs in place.</remarks>
function ConvertMfcRibbonFile(const Source, Output, Report: string; ShowContexts: Boolean = False; Resolver: TMfcRibbonAssetResolver = nil): TMfcRibbonResult;

implementation

uses
{$IFDEF FPC}
  SysUtils, Classes, {$IFDEF MSWINDOWS}Windows{$ELSE}BaseUnix, Unix{$ENDIF};
{$ELSE}
  System.SysUtils, System.Classes, Winapi.Windows;
{$ENDIF}

type
  TNativeFile = {$IFDEF MSWINDOWS}THandle{$ELSE}LongInt{$ENDIF};

  TIdentity = record
    Exists: Boolean;
    Device, Number: UInt64;
  end;

  TDestination = record
    Path, Parent, Leaf: string;
    ParentId, Original: TIdentity;
  end;

  TTempFile = record
    Path: string;
    Id: TIdentity;
  end;

const
  BadHandle: TNativeFile = {$IFDEF MSWINDOWS}INVALID_HANDLE_VALUE{$ELSE} - 1{$ENDIF};

procedure Fail(const Msg, Path: string);
begin
  raise EInOutError.Create(Msg + ': ' + Path);
end;

function OsCode: Integer; inline;
begin
{$IFDEF MSWINDOWS}
  Result := GetLastError;
{$ELSE}
  Result := fpGetErrNo;
{$ENDIF}
end;

procedure FailOS(const Stage, Path: string; Error: Integer);
begin
  Fail(Stage + ' (' + IntToStr(Error) + ', ' + SysErrorMessage(Error) + ')', Path);
end;

function SameId(const A, B: TIdentity): Boolean; inline;
begin
  Result := A.Exists and B.Exists and (A.Device = B.Device) and (A.Number = B.Number);
end;

function Identity(Device, Number: UInt64): TIdentity; inline;
begin
  Result.Exists := True;
  Result.Device := Device;
  Result.Number := Number;
end;

procedure CloseFileHandle(H: TNativeFile); inline;
begin
  if H = BadHandle then
    Exit;
{$IFDEF MSWINDOWS}
  CloseHandle(H);
{$ELSE}
  fpClose(H);
{$ENDIF}
end;

function HandleId(H: TNativeFile; const Path: string; Directory: Boolean): TIdentity;
var
{$IFDEF MSWINDOWS}
  I: TByHandleFileInformation;
{$ELSE}
  I: Stat;
{$ENDIF}
begin
{$IFDEF MSWINDOWS}
  if not GetFileInformationByHandle(H, I) then
    FailOS('Cannot identify', Path, OsCode);
  if (GetFileType(H) <> FILE_TYPE_DISK) or (Directory <> ((I.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0)) then
    Fail('Not a regular local file or directory of the required kind', Path);
  Result := Identity(I.dwVolumeSerialNumber, (UInt64(I.nFileIndexHigh) shl 32) or I.nFileIndexLow);
{$ELSE}
  if fpFStat(H, I) <> 0 then
    FailOS('Cannot identify', Path, OsCode);
  if (Directory and not fpS_ISDIR(I.st_mode)) or (not Directory and not fpS_ISREG(I.st_mode)) then
    Fail('Not a regular local file or directory of the required kind', Path);
  Result := Identity(I.st_dev, I.st_ino);
{$ENDIF}
end;

{$IFDEF MSWINDOWS}

// Internally switch to extended syntax only for ordinary, resolved long paths.
// These helpers never grant access to caller-supplied device namespaces / streams.
// Short files retain Win32's normal interpretation.
function NativeFileName(const Path: string): UnicodeString;
var
  I, First, Dot: Integer;
  Part, Stem: UnicodeString;
begin
  Result := UnicodeString(Path);
  if Length(Result) < MAX_PATH then
    Exit;
  if (Length(Result) >= 3) and (Result[2] = ':') and (Result[3] = '\') then
    First := 4
  else if Copy(Result, 1, 2) = '\\' then
  begin
    if (Copy(Result, 1, 4) = '\\?\') or (Copy(Result, 1, 4) = '\\.\') then
      Fail('Device paths are not supported', Path);
    // Skip server + share; only the remaining names are local file components.
    First := 3;
    while (First <= Length(Result)) and (Result[First] <> '\') do
      Inc(First);
    Inc(First);
    while (First <= Length(Result)) and (Result[First] <> '\') do
      Inc(First);
    Inc(First)
  end
  else
  begin
    Fail('Expected a resolved Windows path', Path);
    Exit
  end;
  I := First;
  while I <= Length(Result) + 1 do
  begin
    if (I > Length(Result)) or (Result[I] = '\') then
    begin
      Part := Copy(Result, First, I - First);
      First := I + 1;
      if Part <> '' then
      begin
        // Extended syntax does not trim names or interpret reserved devices.
        // Refuse ambiguous normal spellings rather than targeting a different file.
        if (Part[Length(Part)] = '.') or (Part[Length(Part)] = ' ') then
          Fail('Ambiguous trailing space or dot in Windows path component', Path);
        Dot := Pos('.', Part);
        if Dot <> 0 then
          Stem := Copy(Part, 1, Dot - 1)
        else
          Stem := Part;
        Stem := UpperCase(TrimRight(Stem));
        if (Stem = 'CON') or (Stem = 'NUL') or (Stem = 'PRN') or (Stem = 'AUX') or (Stem = 'CONIN$') or (Stem = 'CONOUT$') or
          ((Length(Stem) = 4) and ((Copy(Stem, 1, 3) = 'COM') or (Copy(Stem, 1, 3) = 'LPT')) and ((Stem[4] >= '1') and (Stem[4] <= '9') or (Stem[4] = #$00B9) or (Stem[4] = #$00B2) or
          (Stem[4] = #$00B3))) then
          Fail('Reserved Windows device name in long file path', Path)
      end
    end;
    Inc(I)
  end;
  if Copy(Result, 1, 2) = '\\' then
    Result := '\\?\UNC\' + Copy(Result, 3, MaxInt)
  else
    Result := '\\?\' + Result;
  if Length(Result) > 32766 then
    Fail('Windows file path exceeds the UTF-16 limit', Path);
end;
{$ENDIF}

function ParentIdentity(const Parent: string): TIdentity;
{$IFDEF MSWINDOWS}
var
  H: TNativeFile;
begin
  H := CreateFileW(PWideChar(NativeFileName(Parent)), FILE_READ_ATTRIBUTES, FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if H = BadHandle then
    FailOS('Cannot open output directory', Parent, OsCode);
  try
    Result := HandleId(H, Parent, True)
  finally
    CloseFileHandle(H)
  end;
{$ELSE}

var
  I: Stat;
begin
  if fpStat(PAnsiChar(Parent), I) <> 0 then
    FailOS('Cannot open output directory', Parent, OsCode);
  if not fpS_ISDIR(I.st_mode) then
    Fail('Not a directory', Parent);
  Result := Identity(I.st_dev, I.st_ino);
{$ENDIF}
end;

function DestinationId(const Path: string): TIdentity;
var
  Err: Integer;
{$IFDEF MSWINDOWS}
  H: TNativeFile;
  I: TByHandleFileInformation;
begin
  H := CreateFileW(PWideChar(NativeFileName(Path)), FILE_READ_ATTRIBUTES, FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
{$IFNDEF FPC}{$WARN SYMBOL_PLATFORM OFF}{$ENDIF}
    FILE_FLAG_BACKUP_SEMANTICS or FILE_FLAG_OPEN_REPARSE_POINT, 0);
{$IFNDEF FPC}{$WARN SYMBOL_PLATFORM ON}{$ENDIF}
  if H = BadHandle then
  begin
    Err := OsCode;
    if Err = ERROR_FILE_NOT_FOUND then
      Exit(Default (TIdentity));
    FailOS('Cannot inspect destination', Path, Err);
  end;
  try
    if not GetFileInformationByHandle(H, I) then
      FailOS('Cannot inspect destination', Path, OsCode);
    if I.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT <> 0 then
      Fail('Refusing to replace a reparse point', Path);
    Result := HandleId(H, Path, False);
  finally
    CloseFileHandle(H)
  end;
{$ELSE}
  I: Stat;
begin
  if fpLStat(PAnsiChar(Path), I) <> 0 then
  begin
    Err := OsCode;
    if Err = ESysENOENT then
      Exit(Default (TIdentity));
    FailOS('Cannot inspect destination', Path, Err);
  end;
  if not fpS_ISREG(I.st_mode) then
    Fail('Refusing a nonregular or symbolic-link destination', Path);
  Result := Identity(I.st_dev, I.st_ino);
{$ENDIF}
end;

function AbsolutePath(const Name: string): string;
{$IFDEF MSWINDOWS}
var
  I: Integer;
{$ENDIF}
begin
  if Name = '' then
    Fail('Empty path', Name);
  if IsPathDelimiter(Name, Length(Name)) then
    Fail('Expected a file name, not a trailing directory separator', Name);
{$IFDEF MSWINDOWS}
  Result := ExpandFileName(Name);
  // Regular Win32 files only: device names / alternate data streams do not
  // have the file-replacement semantics needed for a transactional export.
  if (Copy(Result, 1, 4) = '\\.\') or (Copy(Result, 1, 4) = '\\?\') then
    Fail('Device paths are not supported', Name);
  for I := 1 to Length(Result) do
    if (Result[I] = ':') and (I <> 2) then
      Fail('Alternate data stream is not a file destination', Name);
  if (Result[Length(Result)] = '.') or (Result[Length(Result)] = ' ') then
    Fail('Ambiguous trailing space or dot in Windows file name', Name);
{$ELSE}
  // Keep intermediate "."/".." segments: on Unix, the kernel resolves a
  // symlink before the next component. Lexical normalization may address a
  // different source/destination when the path contains "link/../file".
  if Name[1] = PathDelim then
    Result := Name
  else
    Result := IncludeTrailingPathDelimiter(GetCurrentDir) + Name;
{$ENDIF}
end;

function Destination(const Name: string): TDestination;
begin
  Result.Path := AbsolutePath(Name);
  Result.Leaf := ExtractFileName(Result.Path);
  Result.Parent := ExtractFileDir(Result.Path);
  if Result.Leaf = '' then
    Fail('Missing destination file name', Name);
  Result.ParentId := ParentIdentity(Result.Parent);
  Result.Original := DestinationId(Result.Path);
end;

function SameSlot(const A, B: TDestination): Boolean;
begin
  Result := SameId(A.Original, B.Original) or (SameId(A.ParentId, B.ParentId) and
{$IFDEF MSWINDOWS}
    SameText(A.Leaf, B.Leaf)
{$ELSE}
    (A.Leaf = B.Leaf)
{$ENDIF}
    );
end;

procedure Recheck(const Dest: TDestination);
var
  Current: TIdentity;
begin
  if not SameId(ParentIdentity(Dest.Parent), Dest.ParentId) then
    Fail('Output directory changed during conversion', Dest.Parent);
  Current := DestinationId(Dest.Path);
  if (Current.Exists <> Dest.Original.Exists) or (Current.Exists and not SameId(Current, Dest.Original)) then
    Fail('Output was replaced during conversion', Dest.Path);
end;

function OpenInput(const Source: string): TNativeFile;
begin
{$IFDEF MSWINDOWS}
  Result := CreateFileW(PWideChar(NativeFileName(Source)), GENERIC_READ, FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, 0);
{$ELSE}
  // Nonblocking open avoids waiting on a named pipe before the regular-file check.
  Result := fpOpen(PAnsiChar(Source), O_RDONLY or O_NONBLOCK);
{$ENDIF}
  if Result = BadHandle then
    FailOS('Cannot open input', Source, OsCode);
end;

function UniqueName(const Dir: string): string;
var
  G: TGUID;
begin
  if CreateGUID(G) <> 0 then
    raise EInOutError.Create('Cannot generate a staging file name');
  Result := IncludeTrailingPathDelimiter(Dir) + '.rune-ribbon-' + GUIDToString(G) + '.tmp';
end;

function AlreadyExists(Err: Integer): Boolean; inline;
begin
{$IFDEF MSWINDOWS}
  Result := (Err = ERROR_FILE_EXISTS) or (Err = ERROR_ALREADY_EXISTS);
{$ELSE}
  Result := Err = ESysEEXIST;
{$ENDIF}
end;

function NewTemp(const Dir: string; out Temp: TTempFile): TNativeFile;
var
  I, Err: Integer;
  Name: string;
begin
  Temp := Default (TTempFile);
  for I := 1 to 32 do
  begin
    Name := UniqueName(Dir);
{$IFDEF MSWINDOWS}
    Result := CreateFileW(PWideChar(NativeFileName(Name)), GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
{$ELSE}
    Result := fpOpen(PAnsiChar(Name), O_WRONLY or O_CREAT or O_EXCL, &600);
{$ENDIF}
    if Result <> BadHandle then
    begin
      Temp.Path := Name;
      try
        Temp.Id := HandleId(Result, Name, False);
      except
        CloseFileHandle(Result);
        // We created this entry exclusively; only unlink after we have its ID.
        raise;
      end;
      Exit;
    end;
    Err := OsCode;
    if not AlreadyExists(Err) then
      FailOS('Cannot create staging file', Name, Err);
  end;
  Fail('Cannot allocate a unique staging file', Dir);
  Result := BadHandle;
end;

procedure FlushData(H: TNativeFile; const Path: string);
begin
{$IFDEF MSWINDOWS}
  if not FlushFileBuffers(H) then
    FailOS('Cannot flush staging file', Path, OsCode);
{$ELSE}
  if fpFsync(H) <> 0 then
    FailOS('Cannot flush staging file', Path, OsCode);
{$ENDIF}
end;

procedure StageBytes(const Data: UTF8String; const Dir: string; out Temp: TTempFile);
var
  H: TNativeFile;
  S: THandleStream;
begin
  H := NewTemp(Dir, Temp);
  try
    S := THandleStream.Create(H);
    try
      if Length(Data) <> 0 then
        S.WriteBuffer(Data[1], Length(Data));
    finally
      S.Free
    end;
    FlushData(H, Temp.Path);
  finally
    CloseFileHandle(H)
  end;
end;

procedure UnlinkFile(const Path: string);
begin
{$IFDEF MSWINDOWS}
  if not DeleteFileW(PWideChar(NativeFileName(Path))) then
    FailOS('Cannot remove file', Path, OsCode);
{$ELSE}
  if fpUnlink(PAnsiChar(Path)) <> 0 then
    FailOS('Cannot remove file', Path, OsCode);
{$ENDIF}
end;

procedure RemoveOwned(var Temp: TTempFile);
var
  I: TIdentity;
begin
  if Temp.Path = '' then
    Exit;
  I := DestinationId(Temp.Path);
  if not I.Exists then
  begin
    Temp := Default (TTempFile);
    Exit
  end;
  if not SameId(I, Temp.Id) then
    Fail('Staging file was replaced; refusing to remove it', Temp.Path);
  UnlinkFile(Temp.Path);
  Temp := Default (TTempFile);
end;

procedure AtomicPublish(var Temp: TTempFile; const Dest: string; Replace: Boolean);
{$IFDEF MSWINDOWS}
var
  Flags: DWORD;
{$ENDIF}
begin
  if not SameId(DestinationId(Temp.Path), Temp.Id) then
    Fail('Staging file changed before publication', Temp.Path);
{$IFDEF MSWINDOWS}
  Flags := MOVEFILE_WRITE_THROUGH;
  if Replace then
    Flags := Flags or MOVEFILE_REPLACE_EXISTING;
  if not MoveFileExW(PWideChar(NativeFileName(Temp.Path)), PWideChar(NativeFileName(Dest)), Flags) then
    FailOS('Cannot publish destination', Dest, OsCode);
{$ELSE}
  if Replace then
  begin
    if fpRename(PAnsiChar(Temp.Path), PAnsiChar(Dest)) <> 0 then
      FailOS('Cannot publish destination', Dest, OsCode);
  end
  else
  begin
    // Unlike rename(), linking a freshly prepared regular file never replaces
    // a file which another process created after the preflight check.
    if fpLink(PAnsiChar(Temp.Path), PAnsiChar(Dest)) <> 0 then
      FailOS('Cannot publish new destination', Dest, OsCode);
    // Keep ownership of the extra temporary name for independent cleanup.
    Exit;
  end;
{$ENDIF}
  Temp := Default (TTempFile);
end;

procedure PrepareBackup(const Dest: TDestination; out Backup: TTempFile);
var
  HSrc, HDst: TNativeFile;
  Src, Dst: THandleStream;
  Name: string;
  I, Err: Integer;
  Succeeded: Boolean;
begin
  Backup := Default (TTempFile);
  if not Dest.Original.Exists then
    Exit;
  // A hard link is constant-space and preserves original metadata on rollback.
  // Some local volumes disallow it; copy through an exclusively created sibling
  // before making any change to the actual XML file in that case.
  for I := 1 to 32 do
  begin
    Name := UniqueName(Dest.Parent);
{$IFDEF MSWINDOWS}
    Succeeded := CreateHardLinkW(PWideChar(NativeFileName(Name)), PWideChar(NativeFileName(Dest.Path)), nil);
{$ELSE}
    Succeeded := fpLink(PAnsiChar(Dest.Path), PAnsiChar(Name)) = 0;
{$ENDIF}
    if Succeeded then
    begin
      Backup.Path := Name;
      Backup.Id := DestinationId(Name);
      if not SameId(Backup.Id, Dest.Original) then
        Fail('XML was replaced while preparing backup', Dest.Path);
      Exit;
    end;
    Err := OsCode;
    if not AlreadyExists(Err) then
      Break;
  end;
  HSrc := OpenInput(Dest.Path);
  try
    if not SameId(HandleId(HSrc, Dest.Path, False), Dest.Original) then
      Fail('XML changed before rollback copy', Dest.Path);
    HDst := NewTemp(Dest.Parent, Backup);
    try
      Src := THandleStream.Create(HSrc);
      try
        Dst := THandleStream.Create(HDst);
        try
          Dst.CopyFrom(Src, 0)
        finally
          Dst.Free
        end;
      finally
        Src.Free
      end;
      FlushData(HDst, Backup.Path);
    finally
      CloseFileHandle(HDst)
    end;
  finally
    CloseFileHandle(HSrc)
  end;
end;

function ConvertMfcRibbonFile(const Source, Output, Report: string; ShowContexts: Boolean; Resolver: TMfcRibbonAssetResolver): TMfcRibbonResult;
var
  Input: string;
  H: TNativeFile;
  Stream: THandleStream;
  SourceId, NewXml: TIdentity;
  XmlDest, JsonDest: TDestination;
  XmlTemp, JsonTemp, Backup: TTempFile;
  HasReport: Boolean;
begin
  Input := AbsolutePath(Source);
  H := OpenInput(Input);
  try
    SourceId := HandleId(H, Input, False);
    XmlDest := Destination(Output);
    HasReport := Report <> '';
    if SameId(SourceId, XmlDest.Original) then
      Fail('XML destination aliases the source', Output);
    if HasReport then
    begin
      JsonDest := Destination(Report);
      if SameId(SourceId, JsonDest.Original) or SameSlot(XmlDest, JsonDest) then
        Fail('Source, XML and report must be different files', Report);
    end;

    Stream := THandleStream.Create(H);
    try
      Result := ConvertMfcRibbonStream(Stream, ShowContexts, Resolver)
    finally
      Stream.Free
    end;

    XmlTemp := Default (TTempFile);
    JsonTemp := Default (TTempFile);
    Backup := Default (TTempFile);
    try
      StageBytes(Result.RibbonXml, XmlDest.Parent, XmlTemp);
      if HasReport then
      begin
        StageBytes(Result.ReportJson, JsonDest.Parent, JsonTemp);
        PrepareBackup(XmlDest, Backup);
        Recheck(JsonDest);
      end;
      Recheck(XmlDest);
      NewXml := XmlTemp.Id;
      AtomicPublish(XmlTemp, XmlDest.Path, XmlDest.Original.Exists);
      if HasReport then
        try
          Recheck(JsonDest);
          AtomicPublish(JsonTemp, JsonDest.Path, JsonDest.Original.Exists);
        except
          // Roll back only our own committed XML, never a later writer's result.
          try
            if not SameId(DestinationId(XmlDest.Path), NewXml) then
              Fail('XML changed after publication; rollback skipped', XmlDest.Path);
            if Backup.Path <> '' then
              AtomicPublish(Backup, XmlDest.Path, True)
            else
              UnlinkFile(XmlDest.Path);
          except
            on E: Exception do
            begin
              Input := Backup.Path;
              Backup := Default (TTempFile); // Retain original for manual recovery.
              raise EInOutError.Create('Report publication and XML rollback failed: ' + E.Message + '; original XML backup (if any): ' + Input);
            end;
          end;
          raise;
        end;
    finally
      try
        RemoveOwned(XmlTemp)
      finally
        try
          RemoveOwned(JsonTemp)
        finally
          RemoveOwned(Backup)
        end;
      end;
    end;
  finally
    CloseFileHandle(H)
  end;
end;

end.
