// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAutopilotHost;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$IFNDEF AUTOPILOT}
{$MESSAGE FATAL 'This test harness must be compiled with the AUTOPILOT define.'}
{$ENDIF}

uses
  System.Classes, System.JSON, Winapi.Windows, FMX.Forms;

type
  /// <summary>Test-only, never-shown owner of the scoped native Rune input command.</summary>
  TRuneAutopilotHost = class(TForm)
  private
    FTimer: UINT_PTR;
    FWheelOffset: Boolean;
    FDragHeld: Boolean;
    function Execute(const Args: TJSONObject): TJSONValue;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

implementation

uses
  RuneQAShellDrop, System.SysUtils, System.Types, Winapi.Messages, Autopilot.Bridge.Commands;

type
  PWindowHandle = ^HWND;

const
  AtlasCaption = 'Rune FMX - Field Atlas';
  CommandName = 'RuneFixture';

procedure PumpQueue(H: HWND; M: UINT; ID: UINT_PTR; Ticks: DWORD); stdcall;
begin
  // Rune owns the native message loop. The FMX bridge queues handlers on
  // the Delphi main thread; this test-only thread timer services that queue.
  CheckSynchronize(0);
end;

function FindOwnWindow(H: HWND; Context: LPARAM): BOOL; stdcall;
var
  Pid: DWORD;
  Caption, Cls: array [0 .. 127] of Char;
  R: TRect;
begin
  Result := True;
  if (GetWindowThreadProcessId(H, @Pid) <> GetCurrentThreadId) or (Pid <> GetCurrentProcessId) or not IsWindowVisible(H) then
    Exit;
  if (GetWindowText(H, Caption, Length(Caption)) = 0) or (string(Caption) <> AtlasCaption) or not GetClientRect(H, R) or R.IsEmpty then
    Exit;
  if (GetClassName(H, Cls, Length(Cls)) = 0) or (string(Cls) <> 'RuneWindow') then
    Exit;
  PWindowHandle(Context)^ := H;
  Result := False;
end;

function RuneWindow: HWND;
begin
  Result := 0;
  EnumThreadWindows(GetCurrentThreadId, @FindOwnWindow, LPARAM(@Result));
  if Result = 0 then
    raise EInvalidOpException.Create('The Rune window is not ready.');
end;

procedure PostChecked(H: HWND; Msg: UINT; W: WPARAM; L: LPARAM);
begin
  if not PostMessage(H, Msg, W, L) then
    RaiseLastOSError;
end;

function State(H: HWND): TJSONObject;
var
  R: TRect;
  Dpi: Cardinal;
  C: array [0 .. 127] of Char;
begin
  if not GetClientRect(H, R) then
    RaiseLastOSError;
  Dpi := GetDpiForWindow(H);
  if Dpi = 0 then
    RaiseLastOSError;
  if GetClassName(H, C, Length(C)) = 0 then
    RaiseLastOSError;
  Result := TJSONObject.Create;
  Result.AddPair('pid', TJSONNumber.Create(GetCurrentProcessId));
  Result.AddPair('window_class', string(C));
  Result.AddPair('dpi', TJSONNumber.Create(Dpi));
  Result.AddPair('width_px', TJSONNumber.Create(R.Width));
  Result.AddPair('height_px', TJSONNumber.Create(R.Height));
end;

function TRuneAutopilotHost.Execute(const Args: TJSONObject): TJSONValue;
var
  H: HWND;
  Op, Control, S: string;
  P: TPoint;
  I, Dpi, W, Ht, WheelDelta: Integer;
  WheelMsg, Key: UINT;
  L: LPARAM;
  Client, Outer: TRect;
  DropState: TJSONObject;
begin
  H := RuneWindow;
  Op := Args.GetValue<string>('op');
  Dpi := GetDpiForWindow(H);
  if Dpi <= 0 then
    raise EInvalidOpException.Create('Unknown window DPI.');
  if not GetClientRect(H, Client) then
    RaiseLastOSError;
  if (Op = 'click') or (Op = 'wheel') then
  begin
    // Named, bounded hit targets in designer DIPs. Neither HWND, messages nor
    // arbitrary coordinates can come from the RPC caller.
    Control := Args.GetValue<string>('control');
    if Control = 'atlasPath' then
      P := Point(165, 73)
    else if Control = 'atlasOpen' then
      P := Point(145, 111)
    else if Control = 'atlasNew' then
      P := Point(54, 111)
    else if Control = 'atlasSave' then
      P := Point(225, 111)
    else if Control = 'atlasImport' then
      P := Point(335, 111)
    else if Control = 'atlasExport' then
      P := Point(444, 111)
    else if Control = 'atlasRow2' then
      P := Point(60, 264)
    else if Control = 'atlasTitle' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 33, 218)
    else if Control = 'atlasCheck' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 145, 342)
    else if Control = 'atlasApply' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 165, 385)
    else if Control = 'atlasRibbon' then
      P := Point(450, MulDiv(Client.Height, 96, Dpi) - 32)
    else if Control = 'atlasInspector' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 104, 351)
    else if Control = 'atlasBoard' then
      P := Point(410, 300)
    else if Control = 'tabAtlas' then
      P := Point(243, 16)
    else if Control = 'tabGallery' then
      P := Point(356, 16)
    else if Control = 'tabLayout' then
      P := Point(468, 16)
    else if Control = 'layoutAccent' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 232, MulDiv(Client.Height, 96, Dpi) - 93)
    else if Control = 'galleryEdit' then
      P := Point(46, 156)
    else if Control = 'galleryApply' then
      P := Point(105, 195)
    else if Control = 'galleryDisabled' then
      P := Point(250, 195)
    else if Control = 'galleryCheck' then
      P := Point(83, 230)
    else if Control = 'galleryDunes' then
      P := Point(65, 314)
    else if Control = 'galleryTide' then
      P := Point(65, 340)
    else if Control = 'galleryLocked' then
      P := Point(65, 365)
    else if Control = 'galleryX' then
      P := Point(408, 209)
    else if Control = 'galleryY' then
      P := Point(388, 300)
    else if Control = 'galleryXY' then
      P := Point(521, 300)
    else if Control = 'galleryDragReset' then
      P := Point(MulDiv(Client.Width, 96, Dpi) - 85, 425)
    else
      raise EArgumentException.Create('Unknown fixture hit target.');
    if Op = 'wheel' then
    begin
      FWheelOffset := not FWheelOffset;
      if FWheelOffset then
        Inc(P.X);
    end;
    P.X := MulDiv(P.X, Dpi, 96);
    P.Y := MulDiv(P.Y, Dpi, 96);
    if not Client.Contains(P) then
      raise EArgumentOutOfRangeException.Create('Target outside client.');
    L := LPARAM((Cardinal(P.Y) shl 16) or Cardinal(P.X));
    PostChecked(H, WM_MOUSEMOVE, 0, L);
    if Op = 'click' then
    begin
      PostChecked(H, WM_LBUTTONDOWN, MK_LBUTTON, L);
      PostChecked(H, WM_LBUTTONUP, 0, L);
    end
    else
    begin
      S := Args.GetValue<string>('direction');
      if (S = 'down') or (S = 'up') then
        WheelMsg := WM_MOUSEWHEEL
      else if (S = 'right') or (S = 'left') then
        WheelMsg := WM_MOUSEHWHEEL
      else
        raise EArgumentException.Create('Unknown wheel direction.');
      if (S = 'left') or (S = 'down') then
        WheelDelta := -360
      else
        WheelDelta := 360;
      if not Winapi.Windows.ClientToScreen(H, P) then
        RaiseLastOSError;
      L := LPARAM((Cardinal(P.Y) shl 16) or Word(P.X));
      PostChecked(H, WheelMsg, WPARAM(Cardinal(WheelDelta) shl 16), L);
    end;
  end
  else if Op = 'drag' then
  begin
    // The test may exercise only this named card and its two known zones.
    S := Args.GetValue<string>('phase');
    Control := Args.GetValue<string>('target');
    if Control = 'source' then
      P := Point(100, 486)
    else if Control = 'mid' then
      P := Point(164, 453)
    else if Control = 'A' then
      P := Point(235, 489)
    else if Control = 'B' then
      P := Point(391, 488)
    else
      raise EArgumentException.Create('Unknown fixture drag target.');
    if S = 'down' then
    begin
      if FDragHeld or (Control <> 'source') then
        raise EArgumentException.Create('Start a new drag on the source card.');
    end
    else if ((S <> 'move') and (S <> 'up')) or not FDragHeld then
      raise EArgumentException.Create('Move or release an already held card.');
    P.X := MulDiv(P.X, Dpi, 96);
    P.Y := MulDiv(P.Y, Dpi, 96);
    if not Client.Contains(P) then
      raise EArgumentOutOfRangeException.Create('Drag point outside client.');
    L := LPARAM((Cardinal(P.Y) shl 16) or Cardinal(P.X));
    if S = 'down' then
    begin
      PostChecked(H, WM_MOUSEMOVE, 0, L);
      PostChecked(H, WM_LBUTTONDOWN, MK_LBUTTON, L);
      FDragHeld := True;
    end
    else if S = 'move' then
      PostChecked(H, WM_MOUSEMOVE, MK_LBUTTON, L)
    else
    begin
      PostChecked(H, WM_LBUTTONUP, 0, L);
      FDragHeld := False;
    end;
  end
  else if Op = 'ribbon_file_drop' then
  begin
    if Args.GetValue<string>('control') <> 'event-drop' then
      raise EArgumentException.Create('Unknown scoped test drop target.');
    if (Args.GetValue<Integer>('client_width') <> Client.Width) or (Args.GetValue<Integer>('client_height') <> Client.Height) or (Args.GetValue<Integer>('dpi') <> Dpi) then
      raise EInvalidOpException.Create('The observed drop-zone geometry is stale.');
    P := Point(Args.GetValue<Integer>('x'), Args.GetValue<Integer>('y'));
    if not Client.Contains(P) then
      raise EArgumentOutOfRangeException.Create('Drop target outside owned test window.');
    P := Point(MulDiv(P.X, 96, Dpi), MulDiv(P.Y, 96, Dpi));
    DropState := QAShellDrop(H, Args.GetValue<string>('phase'), P);
    try
      Result := State(H);
      TJSONObject(Result).AddPair('drop_effect', TJSONNumber.Create(DropState.GetValue<Integer>('effect')));
      TJSONObject(Result).AddPair('drop_format', DropState.GetValue<string>('format'));
    finally
      DropState.Free;
    end;
    Exit;
  end
  else if Op = 'ribbon_click' then
  begin
    // Unlike old coordinate tables this client point originates in a fresh
    // read-only UIA tree of our own RuneWindow. Scope remains test-only and
    // confined to one recognized Ribbon operation on this window: the caller
    // cannot supply another HWND, message, keyboard chord or a modal button.
    Control := Args.GetValue<string>('control');
    if not((Control = 'tab') or (Control = 'file') or (Control = 'page') or (Control = 'theme') or (Control = 'control')) then
      raise EArgumentException.Create('Unknown Atlas Ribbon fixture action.');
    if (Args.GetValue<Integer>('client_width') <> Client.Width) or (Args.GetValue<Integer>('client_height') <> Client.Height) or (Args.GetValue<Integer>('dpi') <> Dpi) then
      raise EInvalidOpException.Create('The observed Ribbon geometry is stale.');
    P := Point(Args.GetValue<Integer>('x'), Args.GetValue<Integer>('y'));
    if not Client.Contains(P) or (P.X > High(SmallInt)) or (P.Y > High(SmallInt)) or (P.Y > MulDiv(185, Dpi, 96)) then
      raise EArgumentOutOfRangeException.Create('Target outside the owned Ribbon header.');
    L := LPARAM((Cardinal(P.Y) shl 16) or Cardinal(P.X));
    PostChecked(H, WM_MOUSEMOVE, 0, L);
    PostChecked(H, WM_LBUTTONDOWN, MK_LBUTTON, L);
    PostChecked(H, WM_LBUTTONUP, 0, L);
  end
  else if Op = 'type' then
  begin
    S := Args.GetValue<string>('text');
    if (Length(S) < 1) or (Length(S) > 512) then
      raise EArgumentOutOfRangeException.Create('Expected 1..512 UTF-16 code units.');
    for I := 1 to Length(S) do
      if Ord(S[I]) < 32 then
        raise EArgumentException.Create('Expected printable text.');
    for I := 1 to Length(S) do
      PostChecked(H, WM_CHAR, Ord(S[I]), 1);
  end
  else if Op = 'key' then
  begin
    S := Args.GetValue<string>('key');
    if S = 'tab' then
      Key := VK_TAB
    else if S = 'enter' then
      Key := VK_RETURN
    else if S = 'escape' then
      Key := VK_ESCAPE
    else
      raise EArgumentException.Create('Unknown fixture key.');
    L := LPARAM(MapVirtualKey(Key, MAPVK_VK_TO_VSC) shl 16) or 1;
    PostChecked(H, WM_KEYDOWN, Key, L);
    PostChecked(H, WM_KEYUP, Key, L or (LPARAM(3) shl 30));
  end
  else if (Op = 'resize') or (Op = 'resize_min') or (Op = 'resize_layout_large') or (Op = 'resize_layout_reference') then
  begin
    if not GetWindowRect(H, Outer) then
      RaiseLastOSError;
    if Op = 'resize_min' then
    begin
      W := 640;
      Ht := 420
    end
    else if Op = 'resize_layout_large' then
    begin
      W := 1120;
      Ht := 700
    end
    else if Op = 'resize_layout_reference' then
    begin
      W := 940;
      Ht := 640
    end
    else
    begin
      W := 700;
      Ht := 460
    end;
    W := MulDiv(W, Dpi, 96) + Outer.Width - Client.Width;
    Ht := MulDiv(Ht, Dpi, 96) + Outer.Height - Client.Height;
    if not SetWindowPos(H, 0, 0, 0, W, Ht, SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE) then
      RaiseLastOSError;
  end
  else if (Op <> 'state') and (Op <> 'close') then
    raise EArgumentException.Create('Unsupported fixture operation.');
  Result := State(H);
  if Op = 'close' then
    PostChecked(H, WM_CLOSE, 0, 0);
end;

constructor TRuneAutopilotHost.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  RegisterAutopilotCommand(CommandName,
    'Test-only input for this process Rune window: state, click(control), wheel(control,direction), drag(phase,target), key(tab|enter|escape), type(text), resize, resize_min, resize_layout_large, resize_layout_reference, close.',
    function(AArgs: TJSONObject): TJSONValue
    begin
      Result := Execute(AArgs);
    end);
  FTimer := SetTimer(0, 0, 25, @PumpQueue);
  if FTimer = 0 then
    RaiseLastOSError;
end;

destructor TRuneAutopilotHost.Destroy;
begin
  if FTimer <> 0 then
    KillTimer(0, FTimer);
  CancelQAShellDrop;
  UnregisterAutopilotCommand(CommandName);
  inherited;
end;

end.
