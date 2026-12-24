// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneQAShellDrop;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Types, System.JSON, Winapi.Windows;

const
  QAFixtureDirectory = 'shell-drop-fixtures';
function QAFileName(I: Integer): string;
function QAShellDrop(H: HWND; const Phase: string; const ClientDip: TPoint): TJSONObject;
procedure CancelQAShellDrop;

implementation

uses System.SysUtils, System.Classes, System.IOUtils, Winapi.ActiveX, Winapi.ShlObj, Winapi.ShellAPI;

var
  Target: IDropTarget;
  Data: IDataObject;
  ActiveWindow: HWND;

function QAFileName(I: Integer): string;
begin
  case I of
    0:
      Result := 'drop first-' + #$0416 + #$03A9 + '.png';
    1:
      Result := 'drop second-' + #$4E8C + '.png';
  else
    raise EArgumentOutOfRangeException.Create('Two fixture files only.');
  end;
end;

procedure CheckHR(Hr: HRESULT; const Op: string);
begin
  if Failed(Hr) then
    raise EInvalidOpException.CreateFmt('%s failed: %x', [Op, Cardinal(Hr)]);
end;

function OwnTarget(H: HWND): IDropTarget;
var
  Pid, Tid: DWORD;
  Borrowed: Pointer;
begin
  Tid := GetWindowThreadProcessId(H, @Pid);
  if (H = 0) or (Pid <> GetCurrentProcessId) or (Tid <> GetCurrentThreadId) then
    raise EInvalidOpException.Create('Only the fixture-owned HWND on its own UI thread is allowed.');
  // Windows implementation detail, used only inside this disposable test process.
  // Never query other processes or their memory. Do not silently fake an IDropTarget.
  Borrowed := Pointer(GetPropW(H, 'OleDropTargetInterface'));
  if Borrowed = nil then
    raise EInvalidOpException.Create('No inspectable OLE drop target on the test HWND.');
  Result := nil;
  CheckHR(IUnknown(Borrowed).QueryInterface(IDropTarget, Result), 'Registered target QI');
end;

function ShellSelection: IDataObject;
var
  Names: array [0 .. 1] of string;
  Ids: array [0 .. 1] of PItemIDList;
  Attr: DWORD;
  Items: IShellItemArray;
  Format: TFormatEtc;
  Medium: TStgMedium;
  FileCount, Chars, ReadCount: UINT;
  Buffer: array of WideChar;
  Path: string;
  Seen: array [0 .. 1] of Boolean;
  I: Integer;
begin
  FillChar(Ids, SizeOf(Ids), 0);
  FillChar(Seen, SizeOf(Seen), 0);
  try
    for I := Low(Ids) to High(Ids) do
    begin
      Names[I] := TPath.Combine(TPath.Combine(ExtractFilePath(ParamStr(0)), QAFixtureDirectory), QAFileName(I));
      if not FileExists(Names[I]) then
        raise EFileNotFoundException.Create('Missing fixed QA fixture: ' + Names[I]);
      Attr := 0;
      CheckHR(SHParseDisplayName(PChar(Names[I]), nil, Ids[I], 0, Attr), 'SHParseDisplayName');
    end;
    CheckHR(SHCreateShellItemArrayFromIDLists(2, PCUIDLIST_ABSOLUTE_ARRAY(@Ids[0]), Items), 'Create shell selection');
    Result := nil;
    CheckHR(Items.BindToHandler(nil, BHID_DataObject, IDataObject, Result), 'Shell IDataObject');
  finally
    for I := Low(Ids) to High(Ids) do
      if Ids[I] <> nil then
        CoTaskMemFree(Ids[I]);
  end;
  FillChar(Format, SizeOf(Format), 0);
  Format.cfFormat := CF_HDROP;
  Format.dwAspect := DVASPECT_CONTENT;
  Format.lindex := -1;
  Format.tymed := TYMED_HGLOBAL;
  CheckHR(Result.QueryGetData(Format), 'CF_HDROP query');
  FillChar(Medium, SizeOf(Medium), 0);
  CheckHR(Result.GetData(Format, Medium), 'CF_HDROP read');
  try
    if (Medium.tymed <> TYMED_HGLOBAL) or (Medium.hGlobal = 0) then
      raise EInvalidOpException.Create('Missing shell HDROP');
    FileCount := DragQueryFileW(HDROP(Medium.hGlobal), High(UINT), nil, 0);
    if FileCount <> 2 then
      raise EInvalidOpException.Create('Shell did not offer exactly both fixtures');
    for I := 0 to 1 do
    begin
      Chars := DragQueryFileW(HDROP(Medium.hGlobal), I, nil, 0);
      if (Chars = 0) or (Chars > 32767) then
        raise EInvalidOpException.Create('Invalid fixture path length');
      SetLength(Buffer, Chars + 1);
      ReadCount := DragQueryFileW(HDROP(Medium.hGlobal), I, @Buffer[0], Length(Buffer));
      if ReadCount <> Chars then
        raise EInvalidOpException.Create('Truncated shell HDROP');
      SetString(Path, PWideChar(@Buffer[0]), ReadCount);
      if SameFileName(Path, Names[0]) then
        Seen[0] := True
      else if SameFileName(Path, Names[1]) then
        Seen[1] := True
      else
        raise EInvalidOpException.Create('Shell introduced an unexpected path');
    end;
    if not(Seen[0] and Seen[1]) then
      raise EInvalidOpException.Create('Wrong shell selection');
  finally
    ReleaseStgMedium(Medium);
  end;
end;

procedure CancelQAShellDrop;
begin
  try
    if Target <> nil then
      Target.DragLeave;
  finally
    Target := nil;
    Data := nil;
    ActiveWindow := 0;
  end;
end;

function QAShellDrop(H: HWND; const Phase: string; const ClientDip: TPoint): TJSONObject;
var
  Effect: Longint;
  Step: string;
  Keys: Longint;
  P: TPoint;
  R: TRect;
  Dpi: UINT;
  Pid: DWORD;
begin
  if (GetWindowThreadProcessId(H, @Pid) <> GetCurrentThreadId) or (Pid <> GetCurrentProcessId) then
    raise EInvalidOpException.Create('Window ownership mismatch');
  Dpi := GetDpiForWindow(H);
  if (Dpi = 0) or not GetClientRect(H, R) then
    raise EInvalidOpException.Create('No test HWND/DPI');
  P := Point(MulDiv(ClientDip.X, Integer(Dpi), 96), MulDiv(ClientDip.Y, Integer(Dpi), 96));
  if not R.Contains(P) then
    raise EArgumentOutOfRangeException.Create('Test point outside the client');
  if not ClientToScreen(H, P) then
    RaiseLastOSError;
  // Only test-local fixtures. Exercise modifiers and source masks through the real IDropTarget.
  Step := Phase;
  Keys := 0;
  Effect := DROPEFFECT_COPY;
  if Step.EndsWith('-move') then
  begin
    Delete(Step, Length(Step) - Length('-move') + 1, MaxInt);
    Effect := DROPEFFECT_MOVE;
    Keys := MK_SHIFT;
  end
  else if Step.EndsWith('-link') then
  begin
    Delete(Step, Length(Step) - Length('-link') + 1, MaxInt);
    Effect := DROPEFFECT_LINK;
    Keys := MK_SHIFT or MK_CONTROL;
  end
  else if Step.EndsWith('-mixed') then
  begin
    Delete(Step, Length(Step) - Length('-mixed') + 1, MaxInt);
    Effect := DROPEFFECT_COPY or DROPEFFECT_MOVE;
    Keys := MK_SHIFT;
  end;
  if Step = 'probe' then
  begin
    OwnTarget(H);
    ShellSelection;
  end
  else if Step = 'enter' then
  begin
    if Target <> nil then
      raise EInvalidOpException.Create('Previous OLE drag is still active');
    Target := OwnTarget(H);
    try
      Data := ShellSelection;
      ActiveWindow := H;
      CheckHR(Target.DragEnter(Data, MK_LBUTTON or Keys, P, Effect), 'IDropTarget.DragEnter');
    except
      CancelQAShellDrop;
      raise;
    end;
  end
  else
  begin
    if (Target = nil) or (Data = nil) or (ActiveWindow <> H) then
      raise EInvalidOpException.Create('No active OLE session on this window');
    if Step = 'over' then
      CheckHR(Target.DragOver(MK_LBUTTON or Keys, P, Effect), 'IDropTarget.DragOver')
    else if Step = 'leave' then
      CancelQAShellDrop
    else if Step = 'drop' then
    begin
      try
        CheckHR(Target.Drop(Data, Keys, P, Effect), 'IDropTarget.Drop');
      finally
        Data := nil;
        Target := nil;
        ActiveWindow := 0
      end;
    end
    else
      raise EArgumentException.Create('Unknown OLE phase');
  end;
  Result := TJSONObject.Create;
  Result.AddPair('pid', Int64(GetCurrentProcessId));
  Result.AddPair('phase', Phase);
  Result.AddPair('effect', Effect);
  Result.AddPair('dpi', Integer(Dpi));
  Result.AddPair('format', 'Shell IDataObject / CF_HDROP');
end;

end.