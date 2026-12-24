// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneQAWinInput;
{$IFNDEF AUTOPILOT}{$MESSAGE FATAL 'Test-only private-window input'}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON, Winapi.Windows;
function QAWinInput(H: HWND; const Args: TJSONObject): TJSONObject;
procedure QAReleaseResources;

implementation

uses System.Types, System.SysUtils, Winapi.Messages, RuneQATrace, RuneQAShellDrop;

var
  Held: Boolean;
  SavedKeys: TKeyboardState;
  SavedMods: Boolean;

function NamedSite(const Name: string; W, Ht: Integer; out P: TPoint): Boolean;
begin
  Result := True;
{$I RuneQASites.inc}
else
  Result := False;
end;

procedure QAPost(H: HWND; Msg: UINT; W: WPARAM; L: LPARAM);
begin
  if not PostMessage(H, Msg, W, L) then
    RaiseLastOSError
end;

function VKey(const Name: string): Cardinal;
begin
  if Name = 'enter' then
    Result := VK_RETURN
  else if Name = 'tab' then
    Result := VK_TAB
  else if Name = 'escape' then
    Result := VK_ESCAPE
  else if Name = 'space' then
    Result := VK_SPACE
  else if Name = 'left' then
    Result := VK_LEFT
  else if Name = 'right' then
    Result := VK_RIGHT
  else if Name = 'up' then
    Result := VK_UP
  else if Name = 'down' then
    Result := VK_DOWN
  else if Name = 'home' then
    Result := VK_HOME
  else if Name = 'end' then
    Result := VK_END
  else if Name = 'back' then
    Result := VK_BACK
  else if Name = 'delete' then
    Result := VK_DELETE
  else if (Length(Name) = 1) and CharInSet(Name[1], ['A' .. 'Z', '0' .. '9']) then
    Result := Ord(Name[1])
  else if Name = 'f2' then
    Result := VK_F2
  else if Name = 'f5' then
    Result := VK_F5
  else if Name = 'f7' then
    Result := VK_F7
  else if Name = 'f10' then
    Result := VK_F10
  else
    raise EArgumentException.Create('Unknown test key');
end;

procedure PostKey(H: HWND; Vk: Cardinal; Down, IsAlt: Boolean);
var
  L: LPARAM;
  M: UINT;
begin
  L := 1 or (LPARAM(MapVirtualKey(Vk, MAPVK_VK_TO_VSC)) shl 16);
  if Vk in [VK_UP, VK_DOWN, VK_RIGHT, VK_LEFT, VK_HOME, VK_END, VK_DELETE] then
    L := L or (LPARAM(1) shl 24);
  if IsAlt then
    L := L or (LPARAM(1) shl 29);
  if Down then
  begin
    if IsAlt then
      M := WM_SYSKEYDOWN
    else
      M := WM_KEYDOWN
  end
  else
  begin
    if IsAlt then
      M := WM_SYSKEYUP
    else
      M := WM_KEYUP;
    L := L or (LPARAM(3) shl 30)
  end;
  QAPost(H, M, Vk, L);
end;

procedure RestoreKeys;
begin
  if SavedMods then
  begin
    if not SetKeyboardState(SavedKeys) then
      RaiseLastOSError;
    SavedMods := False;
  end;
end;

procedure QAReleaseResources;
begin
  try
    RestoreKeys
  finally
    CancelQAShellDrop
  end;
end;

function QAWinInput(H: HWND; const Args: TJSONObject): TJSONObject;
var
  Op, Site, Phase, Mods: string;
  C: TRect;
  Dpi, Wheel: Integer;
  P, Q: TPoint;
  PackPt: LPARAM;
  Vk: Cardinal;
  Pid: DWORD;
  Keys: TKeyboardState;
begin
  if (H = 0) or (GetWindowThreadProcessId(H, @Pid) <> GetCurrentThreadId) or (Pid <> GetCurrentProcessId) then
    raise EInvalidOpException.Create('Only this test process and UI thread are supported');
  Op := Args.GetValue<string>('op');
  if Op = 'qa_events' then
    Exit(QAEventsAfter(Args.GetValue<Int64>('since', 0)));
  if Op = 'qa_key' then
  begin
    Vk := VKey(Args.GetValue<string>('key'));
    Mods := Args.GetValue<string>('mods', '');
    if SavedMods then
      raise EInvalidOpException.Create('End previous key chord first');
    if not GetKeyboardState(SavedKeys) then
      RaiseLastOSError;
    Keys := SavedKeys;
    if (Mods <> '') and (Mods <> 'ctrl') and (Mods <> 'shift') and (Mods <> 'ctrl+shift') and (Mods <> 'alt') then
      raise EArgumentException.Create('Unsupported test modifier mask');
    Keys[VK_CONTROL] := 0;
    Keys[VK_LCONTROL] := 0;
    Keys[VK_RCONTROL] := 0;
    Keys[VK_SHIFT] := 0;
    Keys[VK_LSHIFT] := 0;
    Keys[VK_RSHIFT] := 0;
    Keys[VK_MENU] := 0;
    Keys[VK_LMENU] := 0;
    Keys[VK_RMENU] := 0;
    if Pos('ctrl', Mods) > 0 then
    begin
      Keys[VK_CONTROL] := $80;
      Keys[VK_LCONTROL] := $80
    end;
    if Pos('shift', Mods) > 0 then
    begin
      Keys[VK_SHIFT] := $80;
      Keys[VK_LSHIFT] := $80
    end;
    if Mods = 'alt' then
    begin
      Keys[VK_MENU] := $80;
      Keys[VK_LMENU] := $80
    end;
    if not SetKeyboardState(Keys) then
      RaiseLastOSError;
    SavedMods := True;
    if Pos('ctrl', Mods) > 0 then
      PostKey(H, VK_CONTROL, True, False);
    if Pos('shift', Mods) > 0 then
      PostKey(H, VK_SHIFT, True, False);
    if Mods = 'alt' then
      PostKey(H, VK_MENU, True, True);
    PostKey(H, Vk, True, Mods = 'alt');
    PostKey(H, Vk, False, Mods = 'alt');
  end
  else if Op = 'qa_key_end' then
  begin
    if not SavedMods then
      raise EInvalidOpException.Create('No active test chord');
    Mods := Args.GetValue<string>('mods', '');
    RestoreKeys;
    if Pos('shift', Mods) > 0 then
      PostKey(H, VK_SHIFT, False, False);
    if Pos('ctrl', Mods) > 0 then
      PostKey(H, VK_CONTROL, False, False);
    if Mods = 'alt' then
      PostKey(H, VK_MENU, False, True);
  end
  else
  begin
    if (Op <> 'qa_site') and (Op <> 'qa_ole') then
      raise EArgumentException.Create('Unknown scoped test operation');
    if not GetClientRect(H, C) then
      RaiseLastOSError;
    Dpi := GetDpiForWindow(H);
    if Dpi <= 0 then
      raise EInvalidOpException.Create('Cannot resolve test DPI');
    Site := Args.GetValue<string>('site');
    Phase := Args.GetValue<string>('phase');
    if not NamedSite(Site, MulDiv(C.Width, 96, Dpi), MulDiv(C.Height, 96, Dpi), P) then
      raise EArgumentException.Create('Unknown named test site');
    if Op = 'qa_ole' then
      Exit(QAShellDrop(H, Phase, P));
    Q := Point(MulDiv(P.X, Dpi, 96), MulDiv(P.Y, Dpi, 96));
    if not C.Contains(Q) then
      raise EArgumentOutOfRangeException.Create('Named site is outside visible client');
    PackPt := LPARAM((Cardinal(Q.Y) shl 16) or Word(Q.X));
    if Phase = 'click' then
    begin
      QAPost(H, WM_MOUSEMOVE, 0, PackPt);
      QAPost(H, WM_LBUTTONDOWN, MK_LBUTTON, PackPt);
      QAPost(H, WM_LBUTTONUP, 0, PackPt)
    end
    else if Phase = 'right' then
    begin
      QAPost(H, WM_MOUSEMOVE, 0, PackPt);
      QAPost(H, WM_RBUTTONDOWN, MK_RBUTTON, PackPt);
      QAPost(H, WM_RBUTTONUP, 0, PackPt)
    end
    else if Phase = 'hover' then
      QAPost(H, WM_MOUSEMOVE, 0, PackPt)
    else if Phase = 'down' then
    begin
      if Held then
        raise EInvalidOpException.Create('Duplicate drag down');
      QAPost(H, WM_MOUSEMOVE, 0, PackPt);
      QAPost(H, WM_LBUTTONDOWN, MK_LBUTTON, PackPt);
      Held := True
    end
    else if Phase = 'move' then
    begin
      if not Held then
        raise EInvalidOpException.Create('No drag held');
      QAPost(H, WM_MOUSEMOVE, MK_LBUTTON, PackPt)
    end
    else if Phase = 'up' then
    begin
      if not Held then
        raise EInvalidOpException.Create('No drag held');
      QAPost(H, WM_LBUTTONUP, 0, PackPt);
      Held := False
    end
    else if (Phase = 'wheel_down') or (Phase = 'wheel_up') then
    begin
      if Phase = 'wheel_down' then
        Wheel := -120
      else
        Wheel := 120;
      QAPost(H, WM_MOUSEMOVE, 0, PackPt);
      if not ClientToScreen(H, Q) then
        RaiseLastOSError;
      QAPost(H, WM_MOUSEWHEEL, WPARAM(Cardinal(Wheel) shl 16), LPARAM((Cardinal(Q.Y) shl 16) or Word(Q.X)));
    end
    else
      raise EArgumentException.Create('Unknown site action');
  end;
  Result := TJSONObject.Create.AddPair('pid', Int64(Pid)).AddPair('op', Op);
end;

end.