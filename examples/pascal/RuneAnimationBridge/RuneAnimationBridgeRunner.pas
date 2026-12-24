// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAnimationBridgeRunner;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Run the actual public bridge transport on an N by N scene (20..160). Geometry is scaled into the same client at every density.</summary>
procedure RunAnimationBridge;

implementation

uses System.SysUtils, System.Classes, System.IOUtils, Winapi.Windows, Winapi.Messages,
  RuneBridge, RuneTheme, RuneErrors, RuneAnimationBridgeTrace, RuneDemoRenderMode;

const
  BaseTitle = 'Rune Animation - Bridge';

type
  PNativeWindow = ^HWND;
  TStatsFn = function(Total: PUInt64; Backend: PAnsiChar; Capacity: Cardinal; Needed: PCardinal): Integer; cdecl;

  TOptions = record
    Grid, Total, Count: Integer;
    Renderer: TDemoRenderer;
    Load: Boolean;
    Path, Dll: string end;

    TReadyPhase = (rpReady, rpAwaitTree, rpAwaitToolbar, rpAwaitReset);
    TDriver = class private O: TOptions;
    T: TAnimationBridgeTrace;
    H: PRuneHost;
    Items: TArray<TRuneAnimation>;
    GetStats: TStatsFn;
    Win: HWND;
    MeterTimer, LegTimer: UINT_PTR;
    ShowHook, MinHook: THandle;
    CurrentRun, NextLeg, ShareNum, ShareDen: Integer;
    Running, AutoStart, Hooked, Hidden, Closing: Boolean;
    Due, LastSample: Int64;
    PrevDrawn: UInt64;
    LastTitle, LastBackend, RateCaption, Failure: string;
    ShownTotal: UInt64;
    Configuring: Boolean;
    Phase: TReadyPhase;
    AfterDrawn, RunDrawnBase: UInt64;
    PendingOrigin: TAnimationControlOrigin;
    procedure FindWindow;
    procedure EnsureWindowHook;
    procedure SyncVisibility;
    procedure ArmMeter;
    procedure CancelMeter;
    function ReadMeter(out Total: UInt64; out Backend: string): Boolean;
    function CurrentDrawn: UInt64;
    procedure TitleSample;
    procedure PublishTitle;
    procedure BindTargets(N: Integer);
    procedure RefreshConfigButtons(LockAll: Boolean = False);
    procedure Reconfigure(Grid, Active: Integer);
    procedure SubmitLeg;
    procedure ArmLeg;
    procedure CancelLeg;
    procedure Start(Origin: TAnimationControlOrigin);
    procedure Stop(Origin: TAnimationControlOrigin);
    procedure RecordFailure(const S: string);
  public
    constructor Create(const Opt: TOptions; Trace: TAnimationBridgeTrace);
    procedure Run;
    procedure Tick(ID: UINT_PTR);
    procedure Press(const Target: UTF8String);
    procedure Close;
  end;

var
  Driver: TDriver;

function ClockMs(Ms: Integer; Freq: Int64): Int64;
begin
  Result := Int64(Ms) * Freq div 1000
end;

function FullPath(const Value: string): string;
begin
  if (Length(Value) < 3) or not(((Length(Value) >= 3) and (Value[2] = ':') and CharInSet(Value[3], ['\', '/'])) or Value.StartsWith('\\')) then
    raise EArgumentException.Create('A fully qualified path is required: ' + Value);
  Result := TPath.GetFullPath(Value);
end;

function ReadDecimal(const Token, Opt: string; Lo, Hi: Integer): Integer;
var
  C: Char;
begin
  if Token = '' then
    raise EArgumentException.Create('Missing value for ' + Opt);
  for C in Token do
    if not CharInSet(C, ['0' .. '9']) then
      raise EArgumentException.Create('Positive decimal expected for ' + Opt);
  if not TryStrToInt(Token, Result) or (Result < Lo) or (Result > Hi) then
    raise EArgumentOutOfRangeException.CreateFmt('%s must be in %d..%d', [Opt, Lo, Hi]);
end;

function ReadOptions: TOptions;
var
  I: Integer;
  S: string;
  HaveCount, HaveGrid: Boolean;
  function Value: string;
  begin
    Inc(I);
    if (I > ParamCount) or ParamStr(I).StartsWith('--') then
      raise EArgumentException.Create('Missing value for ' + S);
    Result := ParamStr(I)
  end;

begin
  Result := Default (TOptions);
  Result.Grid := 20;
  HaveGrid := False;
  HaveCount := False;
  I := 1;
  while I <= ParamCount do
  begin
    S := ParamStr(I);
    if S = '--grid' then
    begin
      if HaveGrid then
        raise EArgumentException.Create('Duplicate --grid');
      HaveGrid := True;
      Result.Grid := ReadDecimal(Value, '--grid', 20, 160)
    end
    else if S = '--count' then
    begin
      if HaveCount then
        raise EArgumentException.Create('Duplicate --count');
      HaveCount := True;
      Result.Count := ReadDecimal(Value, '--count', 1, 160 * 160)
    end
    else if S = '--trace' then
    begin
      if Result.Path <> '' then
        raise EArgumentException.Create('Duplicate --trace');
      Result.Path := FullPath(Value)
    end
    else if S = '--bridge-dll' then
    begin
      if Result.Dll <> '' then
        raise EArgumentException.Create('Duplicate --bridge-dll');
      Result.Dll := FullPath(Value)
    end
    else if S = '--load' then
    begin
      if Result.Load then
        raise EArgumentException.Create('Duplicate --load');
      Result.Load := True
    end
    else if not TryRendererSwitch(S, Result.Renderer) then
      raise EArgumentException.Create('Unknown switch: ' + S);
    Inc(I);
  end;
  Result.Total := Result.Grid * Result.Grid;
  if not HaveCount then
    Result.Count := Result.Total
  else if Result.Count > Result.Total then
    raise EArgumentOutOfRangeException.CreateFmt('--count cannot exceed %d cells in this grid', [Result.Total]);
  if Result.Renderer = drDefault then
    Result.Renderer := drAuto;
  if Result.Dll = '' then
    Result.Dll := TPath.Combine(ExtractFilePath(ParamStr(0)), 'rune_bridge.dll');
end;

function CellName(I: Integer): string;
begin
  Result := 'Cell' + IntToStr(I)
end;

// Each cell remains a real independent Rune rect, even at grid 160 (25,600 rects).
// Precompute the N column/row coordinates and three common extents outside the
// N? writer; canonical decimal point is independent of the current Delphi locale.
function Scene(Grid: Integer; FixedTrial: Boolean; Replacing: Boolean = False): UTF8String;
var
  B: TStringBuilder;
  I: Integer;
  Scale: Double;
  X, Y: TArray<string>;
  W, H, Motion: string;
  FS: TFormatSettings;
  function Number(V: Double): string;
  begin
    Result := FormatFloat('0.############', V, FS)
  end;
  procedure ConfigButton(const Name, Caption: string; X, Width: Integer; Available: Boolean = True);
  begin
    B.Append(',{"kind":"button","name":"').Append(Name).Append('","text":"').Append(Caption);
    B.Append('","x":').Append(X).Append(',"y":16,"w":').Append(Width).Append(',"h":40,"enabled":');
    if Available and not FixedTrial then
      B.Append('true}')
    else
      B.Append('false}');
  end;

begin
  FS := TFormatSettings.Invariant;
  Scale := 20.0 / Grid;
  SetLength(X, Grid);
  SetLength(Y, Grid);
  for I := 0 to Grid - 1 do
  begin
    X[I] := Number(30.0 + 44.0 * Scale * I);
    Y[I] := Number(90.0 + 24.0 * Scale * I)
  end;
  W := Number(18.0 * Scale);
  H := Number(12.0 * Scale);
  Motion := Number(20.0 * Scale);
  B := TStringBuilder.Create(Grid * Grid * 210 + 350);
  try
    B.Append('{"name":"RuneAnimationBridge","kind":"form","w":960,"h":600,"fill":"#151A22","children":[');
    B.Append('{"name":"AnimStart","kind":"button","text":"Start","x":20,"y":16,"w":112,"h":40,"enabled":');
    if Replacing then
      B.Append('false},')
    else
      B.Append('true},');
    B.Append('{"name":"AnimStop","kind":"button","text":"Stop","x":148,"y":16,"w":112,"h":40,"enabled":');
    if Replacing then
      B.Append('false}')
    else
      B.Append('true}');
    ConfigButton('GridMinus', '−', 280, 40, Grid > 20);
    B.Append(',{"kind":"label","name":"GridSize","text":"').Append(Grid).Append('×').Append(Grid).Append('","x":326,"y":16,"w":108,"h":40}');
    ConfigButton('GridPlus', '+', 440, 40, Grid < 160);
    ConfigButton('Active1', '1%', 500, 60);
    ConfigButton('Active10', '10%', 566, 60);
    ConfigButton('Active100', '100%', 632, 70);
    for I := 0 to Grid * Grid - 1 do
    begin
      B.Append(',{"kind":"rect","name":"').Append(CellName(I)).Append('","x":').Append(X[I mod Grid]);
      B.Append(',"y":').Append(Y[I div Grid]).Append(',"w":').Append(W).Append(',"h":').Append(H);
      B.Append(',"radius":0,"fill":"#58B6C7","event_graphics":{"motion":[').Append(Motion).Append(',0],"opacity_motion":[1,0.35]}}');
    end;
    B.Append(']}');
    Result := UTF8Encode(B.ToString)
  finally
    B.Free
  end;
end;

procedure SetEnv(const Key, Value: string);
begin
  if Value = '' then
  begin
    if not Winapi.Windows.SetEnvironmentVariable(PChar(Key), nil) and (GetLastError <> ERROR_ENVVAR_NOT_FOUND) then
      RaiseLastOSError
  end
  else if not Winapi.Windows.SetEnvironmentVariable(PChar(Key), PChar(Value)) then
    RaiseLastOSError
end;

function FindOwn(W: HWND; Context: LPARAM): BOOL; stdcall;
var
  Title: array [0 .. 255] of Char;
  N: Integer;
  P: Cardinal;
  S: string;
begin
  Result := True;
  GetWindowThreadProcessId(W, @P);
  if P <> GetCurrentProcessId then
    Exit;
  N := GetWindowText(W, Title, Length(Title));
  SetString(S, PChar(@Title[0]), N);
  if (S = BaseTitle) or S.StartsWith(BaseTitle + ' | ') then
  begin
    PNativeWindow(Context)^ := W;
    Result := False
  end
end;

procedure TDriver.FindWindow;
begin
  if (Win = 0) or not IsWindow(Win) then
  begin
    Win := 0;
    EnumThreadWindows(GetCurrentThreadId, @FindOwn, LPARAM(@Win))
  end
end;

procedure TDriver.RecordFailure(const S: string);
begin
  if Failure = '' then
    Failure := S;
  FindWindow;
  if Win <> 0 then
    PostMessage(Win, WM_CLOSE, 0, 0);
end;

procedure TimerProc(W: HWND; Msg: UINT; ID: UINT_PTR; Time: DWORD); stdcall;
begin
  if Driver = nil then
    Exit;
  try
    Driver.Tick(ID)
  except
    on E: Exception do
      Driver.RecordFailure(E.ClassName + ': ' + E.Message)
  end
end;

// Re-enable work only on actual show/restore notifications. Hidden windows have
// neither Delphi timer running; no background poll, emit or catch-up burst.
procedure WatchVisibility(Hook: THandle; Ev: DWORD; W: HWND; Obj, Child: Longint; Tid, Stamp: DWORD); stdcall;
var
  D: TDriver;
begin
  D := Driver;
  if Assigned(D) and D.Hooked and (W = D.Win) and not D.Closing then
    try
      D.SyncVisibility
    except
      on E: Exception do
        D.RecordFailure(E.ClassName + ': ' + E.Message)
    end;
end;

procedure TDriver.EnsureWindowHook;
var
  TID, PID, Err: DWORD;
begin
  FindWindow;
  if (Win <> 0) and not Hooked and not Closing then
  begin
    TID := GetWindowThreadProcessId(Win, @PID);
    if (TID <> GetCurrentThreadID) or (PID <> GetCurrentProcessId) then
      raise EInvalidOpException.Create('Wrong animation window owner');
    // Out-of-context delivery to this UI thread, scoped to this process and thread only.
    // No DLL injection, global listener, Common Controls requirement, or WndProc chaining.
    ShowHook := SetWinEventHook(EVENT_OBJECT_SHOW, EVENT_OBJECT_HIDE, 0, @WatchVisibility, PID, TID, WINEVENT_OUTOFCONTEXT);
    if ShowHook = 0 then
      RaiseLastOSError;
    MinHook := SetWinEventHook(EVENT_SYSTEM_MINIMIZESTART, EVENT_SYSTEM_MINIMIZEEND, 0, @WatchVisibility, PID, TID, WINEVENT_OUTOFCONTEXT);
    if MinHook = 0 then
    begin
      Err := GetLastError;
      UnhookWinEvent(ShowHook);
      ShowHook := 0;
      RaiseLastOSError(Err)
    end;
    Hooked := True;
    SyncVisibility
  end;
end;

procedure TDriver.CancelMeter;
begin
  if MeterTimer <> 0 then
  begin
    KillTimer(0, MeterTimer);
    MeterTimer := 0
  end
end;

procedure TDriver.ArmMeter;
begin
  if (MeterTimer = 0) and not Hidden and not Closing then
  begin
    MeterTimer := SetTimer(0, 0, 250, @TimerProc);
    if MeterTimer = 0 then
      RaiseLastOSError
  end;
end;

procedure TDriver.SyncVisibility;
var
  NowHidden: Boolean;
  R: TAnimationReceipt;
begin
  if not Hooked or Closing or (Win = 0) then
    Exit;
  NowHidden := not IsWindowVisible(Win) or IsIconic(Win);
  if NowHidden = Hidden then
    Exit;
  Hidden := NowHidden;
  LastSample := 0;
  R := Default (TAnimationReceipt);
  R.Kind := arVisibility;
  R.BeginTick := AnimationClock;
  R.ForwardDir := not Hidden;
  if Running then
    R.Run := CurrentRun;
  T.Note(R);
  if Hidden then
  begin
    CancelLeg;
    CancelMeter
  end
  else
  begin
    ArmMeter;
    if Running then
      ArmLeg
  end;
end;

procedure FromRune(Ctx: Pointer; Name, Kind, Body: PAnsiChar); cdecl;
var
  D: TDriver;
begin
  D := TDriver(Ctx);
  if D = nil then
    Exit;
  try
    if (Kind <> nil) and (Name <> nil) and (UTF8String(Kind) = 'press') then
      D.Press(UTF8String(Name))
  except
    on E: Exception do
      D.RecordFailure(E.ClassName + ': ' + E.Message)
  end
end;

function AskClose(Ctx: Pointer): Integer; cdecl;
var
  D: TDriver;
begin
  Result := 1;
  D := TDriver(Ctx);
  if D = nil then
    Exit;
  try
    D.Close
  except
    on E: Exception do
      D.RecordFailure(E.ClassName + ': ' + E.Message)
  end
end;

constructor TDriver.Create(const Opt: TOptions; Trace: TAnimationBridgeTrace);
begin
  inherited Create;
  O := Opt;
  T := Trace;
  AutoStart := O.Load;
  PendingOrigin := acAuto;
  ShareNum := O.Count;
  ShareDen := O.Total
end;

procedure TDriver.CancelLeg;
begin
  if LegTimer <> 0 then
  begin
    KillTimer(0, LegTimer);
    LegTimer := 0
  end
end;

procedure TDriver.ArmLeg;
var
  Ms, Left: Int64;
begin
  CancelLeg;
  if Hidden or Closing then
    Exit;
  Left := Due - AnimationClock;
  if Left <= 0 then
    Ms := 1
  else
    Ms := (Left * 1000 + T.Frequency - 1) div T.Frequency;
  if Ms > 1001 then
    Ms := 1001;
  LegTimer := SetTimer(0, 0, UINT(Ms), @TimerProc);
  if LegTimer = 0 then
    RaiseLastOSError
end;

procedure TDriver.SubmitLeg;
var
  R: TAnimationReceipt;
  Target: Single;
  I: Integer;
begin
  R := Default (TAnimationReceipt);
  R.Kind := arLeg;
  R.Run := CurrentRun;
  R.Leg := NextLeg;
  R.Count := O.Count;
  R.ForwardDir := (R.Leg mod 2) = 0;
  if R.ForwardDir then
    Target := 1.0
  else
    Target := 0.0;
  R.BeginTick := AnimationClock;
  for I := 0 to O.Count - 1 do
  begin
    if I = O.Count - 1 then
      R.LastStart := AnimationClock;
    Items[I].PlayTo(Target, 1000);
    if I = 0 then
      R.FirstDone := AnimationClock;
  end;
  R.EndTick := AnimationClock;
  T.Note(R);
  Inc(NextLeg);
  // Start the next leg only after even the last native command could have reached its target.
  Due := R.EndTick + T.Frequency;
  ArmLeg
end;

procedure TDriver.Start(Origin: TAnimationControlOrigin);
var
  R: TAnimationReceipt;
  Backend: string;
  AtEntry: Int64;
begin
  AtEntry := AnimationClock;
  EnsureWindowHook;
  if Running or Configuring or (Phase <> rpReady) or (Win = 0) or Hidden or Closing then
    Exit;
  if not ReadMeter(RunDrawnBase, Backend) or (RunDrawnBase = 0) then
  begin
    AutoStart := True;
    PendingOrigin := Origin;
    Exit
  end;
  AutoStart := False;
  Inc(CurrentRun);
  Running := True;
  NextLeg := 0;
  R := Default (TAnimationReceipt);
  R.Kind := arStart;
  R.Run := CurrentRun;
  R.BeginTick := AtEntry;
  R.Origin := Origin;
  T.Note(R);
  RefreshConfigButtons;
  SubmitLeg;
  PublishTitle
end;

procedure TDriver.Stop(Origin: TAnimationControlOrigin);
var
  R: TAnimationReceipt;
  I: Integer;
  AtEntry: Int64;
begin
  AtEntry := AnimationClock;
  AutoStart := False;
  CancelLeg;
  if not Running then
    Exit;
  Running := False;
  R := Default (TAnimationReceipt);
  R.Kind := arStop;
  R.Run := CurrentRun;
  R.BeginTick := AtEntry;
  R.Origin := Origin;
  T.Note(R);
  if not Closing then
  begin
    AfterDrawn := CurrentDrawn;
    // If playback was stopped before *any* running frame, the base pose was last drawn.
    if AfterDrawn > RunDrawnBase then
      Phase := rpAwaitReset
    else
      Phase := rpReady;
  end;
  R.Kind := arReset;
  R.Count := O.Count;
  R.BeginTick := AnimationClock;
  for I := 0 to O.Count - 1 do
    Items[I].Stop;
  R.EndTick := AnimationClock;
  T.Note(R);
  if not Closing then
  begin
    RefreshConfigButtons;
    PublishTitle
  end
end;

procedure TDriver.BindTargets(N: Integer);
var
  I, First: Integer;
begin
  First := Length(Items);
  SetLength(Items, N);
  for I := First to N - 1 do
    Items[I] := TRuneAnimation.Bind(H, CellName(I));
end;

procedure TDriver.RefreshConfigButtons(LockAll: Boolean);
  procedure Enabled(const Name: UTF8String; Yes: Boolean);
  begin
    CheckRune('configure animation toolbar', rune_bridge_set_enabled(H, PAnsiChar(Name), Ord(Yes)))
  end;

begin
  // Traced scenes are already authored disabled and never change their epoch.
  if (O.Path <> '') or (H = nil) then
    Exit;
  if LockAll then
  begin
    Enabled('AnimStart', False);
    Enabled('AnimStop', False);
    Enabled('GridMinus', False);
    Enabled('GridPlus', False);
    Enabled('Active1', False);
    Enabled('Active10', False);
    Enabled('Active100', False);
    Exit
  end;
  Enabled('AnimStart', True);
  Enabled('AnimStop', True);
  Enabled('GridMinus', not Running and (O.Grid > 20));
  Enabled('GridPlus', not Running and (O.Grid < 160));
  Enabled('Active1', not Running);
  Enabled('Active10', not Running);
  Enabled('Active100', not Running);
end;

procedure TDriver.Reconfigure(Grid, Active: Integer);
var
  P: UTF8String;
  Code: Integer;
begin
  if Running or Configuring or (Phase <> rpReady) or Hidden or Closing or (O.Path <> '') then
    Exit;
  if (O.Grid = Grid) and (O.Count = Active) then
    Exit;
  if (Grid < 20) or (Grid > 160) or (Active < 1) or (Active > Grid * Grid) then
    raise EArgumentOutOfRangeException.Create('Invalid live grid');
  Configuring := True;
  try
    AfterDrawn := CurrentDrawn;
    Phase := rpAwaitTree;
    PublishTitle;
    if Grid <> O.Grid then
    begin
      P := Scene(Grid, True, True); // A real disabled replacement precedes the final enabled, interactive frame.
      SetLength(Items, 0);
      Code := rune_bridge_load_tree(H, PAnsiChar(P));
      P := '';
      if Code <> 0 then
      begin
        BindTargets(O.Count);
        CheckRune('replace animation grid', Code)
      end;
      O.Grid := Grid;
      O.Total := Grid * Grid;
    end
    else
      RefreshConfigButtons(True); // Count-only presses also finish their hit-test transaction before unlocking.
    BindTargets(Active);
    O.Count := Active;
    PublishTitle;
  finally
    Configuring := False
  end;
end;

procedure TDriver.Press(const Target: UTF8String);
const
  Presets: array [0 .. 3] of Integer = (20, 40, 80, 160);
var
  G, I, Pct, Active: Integer;
begin
  if Target = 'AnimStart' then
  begin
    Start(acButton);
    Exit
  end;
  if Target = 'AnimStop' then
  begin
    Stop(acButton);
    Exit
  end;
  if Running or Configuring or (Phase <> rpReady) or Hidden or Closing or (O.Path <> '') then
    Exit;
  G := O.Grid;
  Pct := 0;
  if Target = 'GridMinus' then
  begin
    for I := High(Presets) downto Low(Presets) do
      if Presets[I] < G then
      begin
        G := Presets[I];
        Break
      end;
  end
  else if Target = 'GridPlus' then
  begin
    for I := Low(Presets) to High(Presets) do
      if Presets[I] > G then
      begin
        G := Presets[I];
        Break
      end;
  end
  else if Target = 'Active1' then
    Pct := 1
  else if Target = 'Active10' then
    Pct := 10
  else if Target = 'Active100' then
    Pct := 100
  else
    Exit;
  // Preserve the intended fraction, not a repeatedly-rounded previous count.
  if Pct <> 0 then
  begin
    ShareNum := Pct;
    ShareDen := 100
  end;
  Active := (Int64(ShareNum) * G * G + (ShareDen div 2)) div ShareDen;
  if Active < 1 then
    Active := 1;
  Reconfigure(G, Active);
end;

procedure TDriver.Close;
begin
  Closing := True;
  CancelMeter;
  Hooked := False;
  if MinHook <> 0 then
  begin
    UnhookWinEvent(MinHook);
    MinHook := 0
  end;
  if ShowHook <> 0 then
  begin
    UnhookWinEvent(ShowHook);
    ShowHook := 0
  end;
  Stop(acClose)
end;

procedure TDriver.PublishTitle;
var
  S, Backend, DisplayedRate, Status: string;
begin
  if (Win = 0) or Hidden or Closing then
    Exit;
  Backend := LastBackend;
  if Backend = '' then
    Backend := 'backend pending';
  DisplayedRate := RateCaption;
  if DisplayedRate = '' then
    DisplayedRate := 'FPS pending'
  else
    DisplayedRate := DisplayedRate + ' FPS drawn';
  if Phase <> rpReady then
  begin
    if Phase = rpAwaitReset then
      Status := 'resetting'
    else
      Status := 'updating grid';
    // Never advertise a new or stopped scene before its real render completion.
    S := BaseTitle + ' | ' + Backend + ' | ' + Status + ' | ' + DisplayedRate + ' | frames ' + UIntToStr(ShownTotal)
  end
  else
  begin
    if Running then
      Status := 'running'
    else
      Status := 'idle';
    S := BaseTitle + ' | ' + Backend + ' | ' + IntToStr(O.Grid) + '×' + IntToStr(O.Grid) + ' | active ' + IntToStr(O.Count) + '/' + IntToStr(O.Total) + ' | ' + Status + ' | ' + DisplayedRate +
      ' | frames ' + UIntToStr(ShownTotal)
  end;
  if S <> LastTitle then
  begin
    SetWindowText(Win, PChar(S));
    LastTitle := S
  end;
end;

function TDriver.ReadMeter(out Total: UInt64; out Backend: string): Boolean;
var
  Need: Cardinal;
  Buf: TBytes;
  Code: Integer;
begin
  Total := 0;
  Backend := '';
  SetLength(Buf, 256);
  Code := GetStats(@Total, PAnsiChar(@Buf[0]), Length(Buf), @Need);
  if Code = 1 then
    Exit(False);
  if (Code = RUNE_BUFFER_TOO_SMALL) and (Need > Cardinal(Length(Buf))) and (Need <= 65536) then
  begin
    SetLength(Buf, Need);
    Code := GetStats(@Total, PAnsiChar(@Buf[0]), Length(Buf), @Need);
  end;
  if (Code <> 0) or (Need = 0) or (Need > Cardinal(Length(Buf))) then
    raise EInvalidOpException.Create('Invalid native frame meter');
  Backend := TEncoding.UTF8.GetString(Buf, 0, Need - 1);
  Result := True
end;

function TDriver.CurrentDrawn: UInt64;
var
  Backend: string;
begin
  if not ReadMeter(Result, Backend) then
    raise EInvalidOpException.Create('No owner-thread Rune draw counter')
end;

procedure TDriver.TitleSample;
var
  Total: UInt64;
  Now: Int64;
  Backend: string;
  Rate: Double;
begin
  EnsureWindowHook;
  if (Win = 0) or Hidden or Closing then
    Exit;
  if not ReadMeter(Total, Backend) or (Total = 0) then
    Exit;
  if (Phase <> rpReady) and (Total > AfterDrawn) then
  begin
    ShownTotal := Total;
    LastBackend := Backend;
    if Phase = rpAwaitTree then
    begin
      // The disabled replacement has reached Rune Drawn. Enable its actual controls;
      // wait for another Drawn before publishing the new usable grid in the caption.
      Phase := rpAwaitToolbar;
      AfterDrawn := Total;
      RefreshConfigButtons
    end
    else
      Phase := rpReady;
    PublishTitle
  end;
  Now := AnimationClock;
  if LastSample = 0 then
  begin
    LastSample := Now;
    PrevDrawn := Total;
    ShownTotal := Total;
    RateCaption := '';
    LastBackend := Backend;
    PublishTitle
  end
  else if Now - LastSample >= ClockMs(900, T.Frequency) then
  begin
    if Total < PrevDrawn then
      raise EInvalidOpException.Create('Draw counter moved backwards');
    Rate := (Total - PrevDrawn) * (T.Frequency / (Now - LastSample));
    RateCaption := FormatFloat('0.0', Rate, TFormatSettings.Invariant);
    ShownTotal := Total;
    LastBackend := Backend;
    PublishTitle;
    PrevDrawn := Total;
    LastSample := Now;
  end;
  if AutoStart and (Phase = rpReady) then
    Start(PendingOrigin);
end;

procedure TDriver.Tick(ID: UINT_PTR);
begin
  if (Failure <> '') or Closing then
    Exit;
  if Hooked then
    SyncVisibility;
  if Hidden then
    Exit;
  if ID = MeterTimer then
    TitleSample
  else if (ID = LegTimer) and Running then
  begin
    CancelLeg;
    if AnimationClock < Due then
      ArmLeg
    else
      SubmitLeg
  end;
end;

procedure TDriver.Run;
var
  BeginT: Int64;
  P: UTF8String;
  Code: Integer;
  M: HMODULE;
begin
  if not TFile.Exists(O.Dll) then
    raise EFileNotFoundException.Create('Missing animation benchmark bridge: ' + O.Dll);
  LoadBridgeLib(O.Dll);
  M := GetModuleHandle(PChar(RuneBridgeLoadedPath));
  if M = 0 then
    RaiseLastOSError;
  GetStats := TStatsFn(GetProcAddress(M, 'rune_bridge_animation_bench_stats_v1'));
  if not Assigned(GetStats) then
    raise EInvalidOpException.Create('Matching bench-telemetry bridge with animation frame meter required');
  SetEnv('RUNE_ANIMATION_BENCH_V1', '1');
  SetEnv('RUNE_COMPARE_INTERACTIVE', '');
  SetEnv('RUNE_COMPARE_CAPTURE_DAMAGE', '0');
  if T.Path <> '' then
    SetEnv('RUNE_COMPARE_TRACE', T.Path + '.render.csv')
  else
    SetEnv('RUNE_COMPARE_TRACE', '');
  SetEnv('RUNE_COMPARE_RENDERER', RendererName(O.Renderer));
  ConfigureRuneRenderer(O.Renderer);
  BeginT := AnimationClock;
  H := rune_host_create(@FromRune, Self);
  if H = nil then
    raise EInvalidOpException.Create('Rune host creation failed');
  try
    // Match the native and FMX benchmark palette regardless of OS appearance.
    SetRuneTheme(H, rtmDark);
    P := Scene(O.Grid, O.Path <> '');
    CheckRune('load animation scene', rune_bridge_load_tree(H, PAnsiChar(P)));
    P := '';
    BindTargets(O.Count);
    T.Build(BeginT, AnimationClock);
    ArmMeter;
    try
      Code := rune_bridge_run_window_checked(H, 'Rune Animation - Bridge', 960, 600, @AskClose, Self);
      CheckRuneWindow(Code);
      if Failure <> '' then
        raise EInvalidOpException.Create(Failure);
    finally
      Close
    end;
  finally
    SetLength(Items, 0);
    rune_host_destroy(H);
    H := nil
  end;
end;

procedure RunAnimationBridge;
var
  Opt: TOptions;
  Trace: TAnimationBridgeTrace;
  ErrorText: string;
type
  TAwareness = function(Value: DPI_AWARENESS_CONTEXT): BOOL; stdcall;
var
  SetAwareness: TAwareness;
begin
  Opt := ReadOptions;
  SetAwareness := TAwareness(GetProcAddress(GetModuleHandle('user32.dll'), 'SetProcessDpiAwarenessContext'));
  if Assigned(SetAwareness) then
    SetAwareness(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  Trace := TAnimationBridgeTrace.Create(Opt.Path, RendererName(Opt.Renderer), Opt.Count, Opt.Grid);
  try
    ErrorText := '';
    try
      Driver := TDriver.Create(Opt, Trace);
      try
        Driver.Run
      finally
        FreeAndNil(Driver)
      end;
    except
      on E: Exception do
      begin
        ErrorText := E.ClassName + ': ' + E.Message;
        raise
      end
    end;
  finally
    try
      Trace.Finish(ErrorText)
    finally
      Trace.Free
    end
  end;
end;

end.