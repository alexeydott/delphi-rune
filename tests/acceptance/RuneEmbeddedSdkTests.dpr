// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneEmbeddedSdkTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

{ Default non-rendering owner mode accepts ONLY the dedicated embed-session fixture.
  Use --native-invalid for the genuine library: it never creates a native window and
  passes no made-up OS handle/display to a renderer. Real GUI tests are separate. }
uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}Winapi.Windows, Winapi.Messages, RuneEmbeddedWin, {$ENDIF}
{$IFDEF FPC}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
  RuneBridge, RuneEmbedded, RuneErrors;

type
  TWrongThread = class(TThread)
  public
    Target: TRuneEmbeddedSession;
    Rejected, RejectedInvalidText: Boolean;
    procedure Execute; override;
  end;

{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}
  TFrameErrorObserver = class
    Count: Integer;
    Detail: string;
    procedure Capture(Sender: TObject; const AMessage: string);
  end;
{$ENDIF}

const
  FixtureSession = UInt64($1122334455667788);

var
  S: TRuneEmbeddedSession;
  Host: PRuneHost;
  WakeCount, ReentryFlags: Cardinal;
  WakeId: UInt64;
  WakeGen: Cardinal;
  Checks, EventCount: Integer;

procedure Need(Condition: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not Condition then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF});
end;

procedure Wake(Ctx: Pointer; Id: UInt64; Generation: Cardinal); cdecl;
begin
  { The fixture delivers on this thread. Production wake callbacks only post a tagged UI wake. }
  if Ctx = @WakeCount then
  begin
    Inc(WakeCount);
    WakeId := Id;
    WakeGen := Generation
  end;
end;

procedure Event(Ctx: Pointer; Node, Kind, Payload: PAnsiChar); cdecl;
begin
  { Exercise nested calls on the user's ordinary synchronous callback, NOT on the wake. }
  try
    if Ctx <> @ReentryFlags then
      Exit;
    Inc(EventCount);
    try
      S.Close
    except
      on E: ERuneBridgeBusyError do
        if E.Status = RUNE_BUSY then
          ReentryFlags := ReentryFlags or 1
    end;
    try
      S.Free
    except
      on E: ERuneBridgeBusyError do
        if E.Status = RUNE_BUSY then
          ReentryFlags := ReentryFlags or 2
    end;
  except
    ReentryFlags := $FFFFFFFF; { never unwind through C }
  end;
end;

procedure TWrongThread.Execute;
begin
  try
    Target.Close
  except
    on E: ERuneBridgeThreadError do
      Rejected := E.Status = RUNE_WRONG_THREAD
  end;
  try
    Target.IMEPreedit('a', -7)
  except
    on E: ERuneBridgeThreadError do
      RejectedInvalidText := E.Status = RUNE_WRONG_THREAD
  end;
end;

procedure Exercise;
var
  A, B, Bad: TRuneEmbedSurfaceV1;
  Raw: TRuneEmbedInputV1;
  RawV2: TRuneEmbedInputV2;
  Stamp, OldStamp: TRuneNativeInputStamp;
  Handled: Cardinal;
  Res: TRuneEmbedFrameResult;
  T: TWrongThread;
  Rejected: Boolean;
  OldGen: Cardinal;
  Text: UnicodeString;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Need(ParamCount = 0, 'direct binding selects the sibling embed-session fixture');
{$ELSE}
  Need(ParamCount = 1, 'expected the explicit local embed-session fixture path');
{$ENDIF}
  Need(SizeOf(Pointer) = 8, 'x64 fixture only');
  Need(SizeOf(A) = 40, 'surface layout size');
  Need((NativeUInt(@A.Display) - NativeUInt(@A) = 8) and (NativeUInt(@A.Window) - NativeUInt(@A) = 16) and (NativeUInt(@A.WidthPx) - NativeUInt(@A) = 24) and
    (NativeUInt(@A.Scale) - NativeUInt(@A) = 32), 'surface layout offsets');
  Need((SizeOf(Raw) = 48) and (NativeUInt(@Raw.Text) - NativeUInt(@Raw) = 32) and (NativeUInt(@Raw.TextLen) - NativeUInt(@Raw) = 40), 'input layout');
  Need((SizeOf(RawV2) = 88) and (NativeUInt(@RawV2.Input) - NativeUInt(@RawV2) = 0) and
    (NativeUInt(@RawV2.AttachmentGeneration) - NativeUInt(@RawV2) = 48) and
    (NativeUInt(@RawV2.Origin) - NativeUInt(@RawV2) = 52) and
    (NativeUInt(@RawV2.NativeSequence) - NativeUInt(@RawV2) = 56) and
    (NativeUInt(@RawV2.NativeTimeMs) - NativeUInt(@RawV2) = 64) and
    (NativeUInt(@RawV2.PointerId) - NativeUInt(@RawV2) = 72) and
    (NativeUInt(@RawV2.Button) - NativeUInt(@RawV2) = 80) and
    (NativeUInt(@RawV2.Flags) - NativeUInt(@RawV2) = 84), 'native V2 prefix and layout');
{$IFDEF RUNE_BRIDGE_STATIC}
  LoadBridgeLib;
{$ELSE}
  LoadBridgeLib(UnicodeString(ParamStr(1)));
{$ENDIF}
  Host := rune_host_create(Event, @ReentryFlags);
  Need(Host <> nil, 'host create');
  A := RuneEmbedWin32(7, 96, 50, 1.5);
  B := RuneEmbedXlib(9, 7, 96, 50, 1.5);
  Need((A.Window = 7) and (A.Display = 0) and (A.Kind = 1) and (A.Reserved = 0) and (A.Size = 40) and (B.Kind = 2) and (B.Display = 9) and (B.Window = 7) and (B.Reserved = 0),
    'descriptor constructors');
  Bad := A;
  Bad.Kind := 3;
  Rejected := False;
  try
    S := TRuneEmbeddedSession.Create(Host, Bad, Wake, @WakeCount)
  except
    on E: ERuneBridgeUnsupportedError do
      Rejected := E.Status = RUNE_UNSUPPORTED
  end;
  Need(Rejected and (S = nil) and (WakeCount = 0), 'unsupported surface did not leak an ownership callback');
  S := TRuneEmbeddedSession.Create(Host, A, Wake, @WakeCount);
  Need((S.SessionId = FixtureSession) and (S.Generation <> 0) and (WakeId = S.SessionId) and (WakeGen = S.Generation) and (WakeCount = 1), 'full-width session and wake identity');
  OldGen := S.Generation;
  T := TWrongThread.Create(True);
  try
    T.Target := S;
    T.Start;
    T.WaitFor;
    Need(T.Rejected and (S.SessionId = FixtureSession), 'wrong-thread Close is observable and preserves ownership');
    Need(T.RejectedInvalidText, 'wrong-thread refusal precedes text preparation or IME validation');
  finally
    T.Free
  end;
  Rejected := False;
  try
    S.Bind(B, Wake, @WakeCount)
  except
    on ERuneBridgeBusyError do
      Rejected := True
  end;
  Need(Rejected and (S.Generation = OldGen), 'no rebind of a live drawable');
  S.Resize(211, 111, 1.25);
  Rejected := False;
  try
    S.Resize(111, 211, 1.25)
  except
    on E: ERuneBridgeInputError do
      Rejected := E.Status = RUNE_BAD_RANGE
  end;
  Need(Rejected and (S.Generation = OldGen), 'native status preserved');
  Res := S.Frame;
  Need((Res.Flags = (RUNE_EMBED_DREW or RUNE_EMBED_ANIMATING)) and (Res.NextMs = 17), 'both frame outputs');
  Need(S.PointerMove(1.5, 2.5, 3), 'pointer coordinates and modifiers');
  Need(S.PointerDown(1.5, 2.5, 3), 'button down');
  Need((ReentryFlags = 3) and (S.SessionId = FixtureSession) and (S.Generation = OldGen), 'reentrant Close/Free preserve wrapper');
  Need(S.PointerUp(1.5, 2.5, 3), 'button up');
  Need(S.CaptureLost and S.PointerLeave and S.Wheel(1.5, 2.5, -7.25, 11, 3), 'capture, leave and signed DIP wheel');
  Need(not S.KeyDown('Tab', RUNE_EMBED_SHIFT or RUNE_EMBED_REPEAT), 'unhandled keydown returns to toolkit');
  Need(not S.KeyUp('Tab', RUNE_EMBED_SHIFT or RUNE_EMBED_REPEAT), 'unhandled keyup');
  Text := UnicodeString('A') + #1 + #0 + #$D83D + #$DE42 + #127 + 'Z' + #13;
  Need(S.CommitText(Text), 'UTF-8 boundary, filtering C0 + DEL without losing surrogate pairs');
  Need(not S.CommitText(#0#9#13#127), 'all-control commits do not reach native input');
  Rejected := False;
  try
    S.CommitText(#$D83D#0#$DE42)
  except
    on ERuneProtocolError do
      Rejected := True
  end;
  Need(Rejected, 'control removal must not turn invalid UTF-16 into a valid scalar');
  Need(S.IMEPreedit(#$03B1) and S.IMEPreedit(#$03B1, 2) and S.IMECancel, 'IME preedit + optional byte caret and cancel');
  Rejected := False;
  try
    S.IMEPreedit(#$03B1, 1)
  except
    on E: ERuneBridgeInputError do
      Rejected := E.Status = RUNE_BAD_RANGE
  end;
  Need(Rejected, 'caret inside a continuation byte rejected');
  Need(EventCount = 1, 'legacy manual input still delivers its one press');
  Stamp := S.CaptureNativeInput(100);
  Need(S.NativePointerEvent(Stamp, 1, 1.5, 2.5, 0, 0, 3, False), 'native motion metadata');
  Stamp := S.CaptureNativeInput(100);
  Need(S.NativePointerEvent(Stamp, 2, 1.5, 2.5, 0, 0, 3, False) and (EventCount = 2), 'native press once, even with same time');
  Rejected := False;
  try
    S.NativePointerEvent(Stamp, 2, 1.5, 2.5, 0, 0, 3, False);
  except
    on E: ERuneBridgeError do Rejected := E.Status = RUNE_STALE
  end;
  Need(Rejected and (EventCount = 2), 'duplicate native stamp never dispatches or falls back');
  OldStamp := S.CaptureNativeInput(101);
  Need(S.NativePointerEvent(OldStamp, 3, 1.5, 2.5, 0, 0, 3, True), 'native captured release metadata');
  Stamp := S.CaptureNativeInput(101);
  Need(S.NativePointerEvent(Stamp, 5, 0, 0, 0, 0, 0, False), 'native explicit capture cancellation');
  Stamp := S.CaptureNativeInput(101);
  Need(not S.NativeKeyEvent(Stamp, True, 'Tab', RUNE_EMBED_SHIFT or RUNE_EMBED_REPEAT), 'unhandled observed repeat keydown');
  Stamp := S.CaptureNativeInput(101);
  Need(not S.NativeKeyEvent(Stamp, False, 'Tab', RUNE_EMBED_SHIFT), 'unhandled observed keyup');
  Stamp := S.CaptureNativeInput(101);
  Need(S.NativeCommitText(Stamp, Text, True), 'native IME text commit with same UTF-8 filtering');
  Stamp := S.CaptureNativeInput(101);
  Need(S.NativeIMEPreedit(Stamp, #$03B1, 2), 'native IME byte caret');
  Stamp := S.CaptureNativeInput(101);
  Need(S.NativeFlagEvent(Stamp, 11, 0), 'native IME cancellation');
  RawV2 := Default(TRuneEmbedInputV2);
  RawV2.Input.Size := SizeOf(RawV2);
  RawV2.Input.Kind := 2;
  RawV2.Input.Modifiers := 3;
  RawV2.Input.X := 1.5;
  RawV2.Input.Y := 2.5;
  RawV2.AttachmentGeneration := OldGen + 1;
  RawV2.Origin := 1;
  RawV2.NativeSequence := High(UInt64);
  RawV2.NativeTimeMs := 101;
  RawV2.PointerId := 1;
  RawV2.Button := 1;
  Handled := 99;
  Need((rune_bridge_embed_input_v2(S.SessionId, @RawV2, @Handled) = RUNE_STALE) and (Handled = 0) and (EventCount = 2), 'foreign attachment rejected');
  RawV2.AttachmentGeneration := OldGen;
  RawV2.Flags := 2;
  Handled := 99;
  Need((rune_bridge_embed_input_v2(S.SessionId, @RawV2, @Handled) = RUNE_BAD_ARGUMENT) and (Handled = 0), 'reserved capture bits rejected');
  Stamp := S.CaptureNativeInput(102);
  Need(S.NativeFlagEvent(Stamp, 12, 1), 'rejected foreign/malformed sequence did not consume live sequence');
  S.SetFocused(True);
  S.SetFocused(False);
  S.SystemThemeChanged(False);
  S.SystemThemeChanged(True);
  S.SetVisible(False);
  Res := S.Frame;
  Need((Res.Flags = 0) and (Res.NextMs = RUNE_EMBED_IDLE), 'hidden = idle one-shot');
  S.SetVisible(True);
  S.Unbind;
  S.Unbind;
  Need((S.Generation = 0) and (S.SessionId = FixtureSession), 'unbind fences old generation without ending session');
  Rejected := False;
  try
    S.Frame
  except
    on ERuneBridgeInputError do
      Rejected := True
  end;
  Need(Rejected, 'no frame on detached session');
  S.Bind(B, Wake, @WakeCount);
  Need((S.SessionId = FixtureSession) and (S.Generation <> OldGen) and (S.Generation = WakeGen) and (WakeCount = 2), 'rebind uses new generation and original session');
  Rejected := False;
  try
    S.NativePointerEvent(OldStamp, 3, 1.5, 2.5, 0, 0, 3, True);
  except
    on E: ERuneBridgeError do Rejected := E.Status = RUNE_STALE
  end;
  Need(Rejected and (EventCount = 2), 'old Pascal stamp cannot affect new attachment');
  Stamp := S.CaptureNativeInput(0);
  Need(S.NativePointerEvent(Stamp, 1, 1.5, 2.5, 0, 0, 3, False), 'new native attachment resets sequence and clock');
  Rejected := False;
  try
    S.Close
  except
    on E: ERuneBridgeBusyError do
      Rejected := E.Status = RUNE_BUSY
  end;
  Need(Rejected and (S.SessionId = FixtureSession) and (S.Generation = WakeGen), 'failed native Close retains ownership');
  S.Close;
  S.Close;
  Need((S.SessionId = 0) and (S.Generation = 0), 'successful close retires identity exactly once');
  Rejected := False;
  try
    S.Resize(1, 1, 1)
  except
    on ERuneBridgeInputError do
      Rejected := True
  end;
  Need(Rejected, 'use after successful close rejected');
  S.Free;
  S := nil;
  rune_host_destroy(Host);
  Host := nil;
end;

{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}
procedure TFrameErrorObserver.Capture(Sender: TObject; const AMessage: string);
begin
  Inc(Count);
  Detail := AMessage;
end;

procedure ScriptedWinFrames;
type
  TSetFrame = procedure(Status: Integer; Flags, NextMs: Cardinal); cdecl;
var
  SetFrame: TSetFrame;
  Parent, Child: HWND;
  Adapter: TRuneEmbeddedWin;
  Errors: TFrameErrorObserver;
  Msg: TMsg;
  I: Integer;
begin
  Need(ParamCount = 2, 'expected --win-frame-flags and a fixture path');
  LoadBridgeLib(ParamStr(2));
  SetFrame := TSetFrame(GetProcAddress(GetModuleHandle(PChar(ExpandFileName(ParamStr(2)))), 'qa_set_embed_frame_result'));
  Need(Assigned(SetFrame), 'Win frame scheduler test accepts only its explicit non-rendering fixture');
  SetFrame(0, 0, RUNE_EMBED_IDLE);
  Host := rune_host_create(nil, nil);
  Need(Host <> nil, 'fixture host');
  try
    { Real child HWND, nonactivating parent positioned offscreen; no desktop input or GPU. }
    Parent := CreateWindowEx(WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE, 'STATIC', nil,
      WS_POPUP or WS_VISIBLE, -30000, -30000, 100, 64, 0, 0, HInstance, nil);
    Need(Parent <> 0, 'fixture parent window');
    try
      Child := CreateWindowEx(0, 'STATIC', nil, WS_CHILD or WS_VISIBLE, 0, 0, 80, 40, Parent, 0, HInstance, nil);
      Need(Child <> 0, 'fixture child window');
      Errors := TFrameErrorObserver.Create;
      try
        Adapter := TRuneEmbeddedWin.Create(Host);
        try
          Adapter.OnError := Errors.Capture;
          Adapter.Bind(Child);
          Need((Adapter.FrameCalls = 0) and (Adapter.DrawnFrames = 0) and not Adapter.HasDrawnCurrentSurface, 'binding alone is not a draw');
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = 1) and (Adapter.DrawnFrames = 0) and not Adapter.TimerArmed and not Adapter.HasDrawnCurrentSurface, 'successful no-change frame is not a draw');
          SetFrame(0, RUNE_EMBED_ANIMATING, 50);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = 2) and (Adapter.DrawnFrames = 0) and Adapter.TimerArmed, 'scheduled animation is not a draw');
          SetFrame(0, RUNE_EMBED_DREW or RUNE_EMBED_HOST_CLOSE, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.DrawnFrames = 1) and not Adapter.TimerArmed and Adapter.HasDrawnCurrentSurface, 'draw combined with close and idle deadline counts exactly once');
          SetFrame(RUNE_BAD_RANGE, RUNE_EMBED_DREW, 5);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = 4) and (Adapter.DrawnFrames = 1) and not Adapter.TimerArmed and not Adapter.HasDrawnCurrentSurface, 'failed frame must ignore all output flags and deadline');
          Need((Errors.Count = 0) and (Adapter.LastError <> ''), 'fault notification is deferred');
          for I := 1 to 32 do
          begin
            if not PeekMessage(Msg, Child, 0, 0, PM_REMOVE) then
              Break;
            DispatchMessage(Msg);
          end;
          Need((Errors.Count = 1) and (Pos('embed frame', Errors.Detail) > 0), 'one deferred native frame error');
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = 4) and (Adapter.DrawnFrames = 1), 'faulted surface cannot manufacture another draw');
          Adapter.Unbind;
          SetFrame(0, RUNE_EMBED_DREW, RUNE_EMBED_IDLE);
          Adapter.Bind(Child);
          Need((Adapter.DrawnFrames = 1) and (Adapter.LastError = '') and not Adapter.HasDrawnCurrentSurface, 'rebind preserves history without reporting a new draw');
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = 5) and (Adapter.DrawnFrames = 2) and Adapter.HasDrawnCurrentSurface,
            'first draw after recovery advances from previous baseline');
          Need(SetWindowPos(Child, 0, 1, 1, 80, 40, SWP_NOZORDER or SWP_NOACTIVATE or SWP_NOREDRAW),
            'native child move');
          Need(Adapter.HasDrawnCurrentSurface, 'move without physical resize preserves witness');
          Need(SetWindowPos(Child, 0, 1, 1, 88, 43, SWP_NOZORDER or SWP_NOACTIVATE or SWP_NOREDRAW),
            'native child resize');
          Need(not Adapter.HasDrawnCurrentSurface, 'readiness fails immediately, before queued native synchronization');
          SetFrame(0, 0, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.DrawnFrames = 2) and not Adapter.HasDrawnCurrentSurface,
            'successful no-change paint cannot establish readiness of a resized surface');
          SetFrame(0, RUNE_EMBED_DREW, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.DrawnFrames = 3) and Adapter.HasDrawnCurrentSurface, 'resize gets its own draw witness');
          ShowWindow(Parent, SW_HIDE);
          Need(not Adapter.HasDrawnCurrentSurface, 'ancestor visibility reflected before sync');
          I := Adapter.FrameCalls;
          SendMessage(Child, WM_PAINT, 0, 0);
          Need((Adapter.FrameCalls = UInt64(I)) and not Adapter.HasDrawnCurrentSurface, 'hidden paint does not create a witness');
          SetFrame(0, 0, RUNE_EMBED_IDLE);
          ShowWindow(Parent, SW_SHOWNOACTIVATE);
          Need(not Adapter.HasDrawnCurrentSurface, 'resume after suspended surface still awaits draw');
          SetFrame(0, 0, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need(not Adapter.HasDrawnCurrentSurface, 'resume without actual draw remains unready');
          SetFrame(0, RUNE_EMBED_DREW, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need(Adapter.HasDrawnCurrentSurface and (Adapter.DrawnFrames = 4), 'resumed draw restores readiness');
          Adapter.Unbind;
          Need(not Adapter.HasDrawnCurrentSurface, 'unbind retires witness');
          DestroyWindow(Child);
          Child := CreateWindowEx(0, 'STATIC', nil, WS_CHILD or WS_VISIBLE, 0, 0, 88, 43, Parent, 0, HInstance, nil);
          Need(Child <> 0, 'replacement native child');
          Adapter.Bind(Child);
          Need(not Adapter.HasDrawnCurrentSurface and (Adapter.DrawnFrames = 4), 'recreated surface has no previous generation witness');
          SetFrame(0, 0, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need(not Adapter.HasDrawnCurrentSurface, 'first idle frame of new generation is not readiness');
          SetFrame(0, RUNE_EMBED_DREW, RUNE_EMBED_IDLE);
          SendMessage(Child, WM_PAINT, 0, 0);
          Need(Adapter.HasDrawnCurrentSurface and (Adapter.DrawnFrames = 5), 'new generation draws');
        finally
          Adapter.Free
        end;
      finally
        Errors.Free
      end;
    finally
      DestroyWindow(Parent)
    end;
  finally
    rune_host_destroy(Host);
    Host := nil
  end;
end;
{$ENDIF}

procedure ActualInvalidContracts;
var
  Bad: TRuneEmbedSurfaceV1;
  Id: UInt64;
  Gen, Flags, Next, Handled: Cardinal;
  Rejected: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Need(ParamCount = 1, 'expected --native-invalid with genuine sibling library');
  LoadBridgeLib;
{$ELSE}
  Need(ParamCount = 2, 'expected --native-invalid with explicitly selected genuine library');
  LoadBridgeLib(UnicodeString(ParamStr(2)));
{$ENDIF}
  Host := rune_host_create(nil, nil);
  Need(Host <> nil, 'genuine bridge host create');
  try
    Bad := Default (TRuneEmbedSurfaceV1);
    Bad.Size := SizeOf(Bad);
    Bad.Kind := 3;
    Bad.WidthPx := 96;
    Bad.HeightPx := 50;
    Bad.Scale := 1;
    Rejected := False;
    try
      S := TRuneEmbeddedSession.Create(Host, Bad, Wake, @WakeCount);
      S.Close;
      S.Free;
      S := nil;
    except
      on E: ERuneBridgeUnsupportedError do
        Rejected := E.Status = RUNE_UNSUPPORTED
    end;
    Need(Rejected and (WakeCount = 0) and (S = nil), 'genuine unsupported surface is explicit without a callback');
    Bad.Size := 4;
    Id := 99;
    Gen := 99;
    Need(rune_bridge_embed_open_v1(Host, @Bad, Wake, @WakeCount, @Id, @Gen) = RUNE_BAD_ARGUMENT, 'genuine short descriptor rejected');
    Need((Id = 0) and (Gen = 0) and (WakeCount = 0), 'failed native open leaves no binding');
    Gen := 99;
    Need((rune_bridge_embed_bind_v1(0, @Bad, Wake, @WakeCount, @Gen) = RUNE_STALE) and (Gen = 0), 'genuine stale bind fence');
    Need((rune_bridge_embed_unbind_v1(0) = RUNE_STALE) and (rune_bridge_embed_close_v1(0) = RUNE_STALE) and (rune_bridge_embed_resize_v1(0, 10, 10, 1) = RUNE_STALE), 'genuine stale lifecycle');
    Flags := 99;
    Next := 99;
    Need((rune_bridge_embed_frame_v1(0, @Flags, @Next) = RUNE_STALE) and (Flags = 0) and (Next = RUNE_EMBED_IDLE), 'stale native frame cannot arm timer');
    Handled := 99;
    Need((rune_bridge_embed_input_v1(0, nil, @Handled) = RUNE_STALE) and (Handled = 0), 'stale native input cannot consume a toolkit event');
    Handled := 99;
    Need((rune_bridge_embed_input_v2(0, nil, @Handled) = RUNE_STALE) and (Handled = 0), 'stale V2 observation cannot consume a toolkit event');
  finally
    rune_host_destroy(Host);
    Host := nil
  end;
end;

begin
  try
{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}
    if (ParamCount > 0) and (ParamStr(1) = '--win-frame-flags') then
      ScriptedWinFrames
    else
{$ENDIF}
    if (ParamCount > 0) and (ParamStr(1) = '--native-invalid') then
      ActualInvalidContracts
    else
      Exercise;
    WriteLn('PASS embedded Pascal ABI: ', Checks, ' assertions');
  except
    on E: Exception do
    begin
      WriteLn(ErrOutput, E.ClassName, ': ', E.Message);
      Halt(1)
    end;
  end;

end.
