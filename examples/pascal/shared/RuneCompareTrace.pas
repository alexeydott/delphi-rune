// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneCompareTrace;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, System.Generics.Collections, Winapi.Windows, RuneDemoRenderMode;

type
  /// <summary>Requested renderer and trace settings of a single, isolated process.</summary>
  TCompareOptions = record
    Renderer: TDemoRenderer;
    Tiles, PostedWheel, Load: Boolean;
    TracePath, BridgePath, FontPath: string;
  end;

  /// <summary>Buffer raw QPC events in RAM. The trace is an exclusive new file; data is written only on exit.</summary>
  TCompareTrace = class
  private type
    TEntry = record
      Kind: (ekBuild, ekStage, ekOp, ekFrame, ekBackend, ekScroll, ekGeometry, ekMeta, ekError);
      A, B, C, D, E, F: Int64;
      Y: Single;
      S: string;
    end;
  private
    FData: TList<TEntry>;
    FHandle: THandle;
    FMode: string;
    FFreq: Int64;
    FFlushed: Boolean;
  public
    constructor Create(const Path, Mode: string);
    destructor Destroy; override;
    procedure Build(A, B: Int64);
    procedure Stage(const Name: string; A, B: Int64);
    procedure Op(Seq, Phase, Dirty: Integer; A, B: Int64; Calls: Integer);
    procedure Frame(Seq: Integer; Time: Int64; W, H, Dpi: Integer; Y: Single);
    procedure Backend(const Value: string; Time: Int64);
    procedure Geometry(Time: Int64; W, H, Dpi: Integer);
    procedure Scroll(Time: Int64; Y: Single);
    procedure Meta(const Name, Value: string);
    procedure Error(const Msg: string);
    procedure Flush;
  end;

  /// <summary>Return the monotonic Windows performance-counter tick shared by all benchmark processes.</summary>
function CompareClock: Int64;
/// <summary>Default Auto/labels; explicit renderer switches work without tracing. When supplied, the trace path must be fresh and absolute.</summary>
function ReadCompareOptions(const Mode: string): TCompareOptions;
/// <summary>Establish per-monitor DPI awareness if not already selected by the executable manifest.</summary>
procedure EnableCompareDpi;
/// <summary>Report command line or runtime diagnostics without opening a blocking message box.</summary>
procedure CompareFailure(const Msg: string);

implementation

uses System.IOUtils;

function CompareClock: Int64;
begin
  if not QueryPerformanceCounter(Result) then
    RaiseLastOSError;
end;

procedure EnableCompareDpi;
type
  TSetDpi = function(Value: DPI_AWARENESS_CONTEXT): BOOL; stdcall;
var
  SetDpi: TSetDpi;
begin
  SetDpi := TSetDpi(GetProcAddress(GetModuleHandle('user32.dll'), 'SetProcessDpiAwarenessContext'));
  if Assigned(SetDpi) then
    SetDpi(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
end;

function ReadCompareOptions(const Mode: string): TCompareOptions;
var
  I: Integer;
  Key: string;
  ModeSeen, ProfileSeen: Boolean;
  Profile: string;
  function Value: string;
  begin
    Inc(I);
    if (I > ParamCount) or ParamStr(I).StartsWith('--') then
      raise EArgumentException.Create('Expected a value after ' + Key);
    Result := ParamStr(I);
  end;
  procedure SetPath(var Target: string; const V: string);
  begin
    if Target <> '' then
      raise EArgumentException.Create('Duplicate path: ' + Key);
    if not TPath.IsPathRooted(V) or ((ExtractFileDrive(V) = '') or ((Length(V) >= 2) and (V[2] = ':') and ((Length(V) < 3) or not CharInSet(V[3], ['\', '/'])))) then
      raise EArgumentException.Create('An absolute path is required: ' + Key);
    Target := TPath.GetFullPath(V);
  end;

begin
  Result := Default (TCompareOptions);
  ModeSeen := False;
  ProfileSeen := False;
  I := 1;
  while I <= ParamCount do
  begin
    Key := ParamStr(I);
    if (Mode = 'bridge') and ((Key = '--bridge-dll') or ((Key = '--bridge') and (I < ParamCount) and not ParamStr(I + 1).StartsWith('--'))) then
      SetPath(Result.BridgePath, Value)
    else if Key = '--' + Mode then
    begin
      if ModeSeen then
        raise EArgumentException.Create('Duplicate mode');
      ModeSeen := True;
    end
    else if (Mode = 'fmx') and (Key = '--posted-wheel') then
    begin
      if Result.PostedWheel then
        raise EArgumentException.Create('Duplicate --posted-wheel');
      Result.PostedWheel := True;
    end
    else if Key = '--profile' then
    begin
      if ProfileSeen then
        raise EArgumentException.Create('Duplicate profile');
      Profile := Value;
      if not((Profile = 'labels') or (Profile = 'tiles')) then
        raise EArgumentException.Create('Unknown profile: ' + Profile);
      Result.Tiles := Profile = 'tiles';
      ProfileSeen := True;
    end
    else if Key = '--load' then
    begin
      if Result.Load then
        raise EArgumentException.Create('Duplicate --load');
      Result.Load := True;
    end
    else if Key = '--trace' then
      SetPath(Result.TracePath, Value)
    else if Key = '--font' then
      SetPath(Result.FontPath, Value)
    else if TryRendererSwitch(Key, Result.Renderer) then
    begin
    end
    else
      raise EArgumentException.Create('Unexpected argument: ' + Key);
    Inc(I);
  end;
  if Result.Renderer = drDefault then
    Result.Renderer := drAuto;
  if Result.Load and (Result.TracePath <> '') then
    raise EArgumentException.Create('--load is interactive only; the timed driver supplies steps');
  if Result.FontPath = '' then
    Result.FontPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Inter-Regular.ttf');
end;

procedure CompareFailure(const Msg: string);
var
  H: THandle;
  S: UTF8String;
  N: DWORD;
begin
  S := UTF8String(Msg + sLineBreak);
  OutputDebugString(PChar(Msg));
  H := GetStdHandle(STD_ERROR_HANDLE);
  if (H <> 0) and (H <> INVALID_HANDLE_VALUE) and (Length(S) > 0) then
    WriteFile(H, S[1], Length(S), N, nil)
  else
    MessageBoxW(0, PChar(Msg), PChar('Rune Compare'), MB_OK or MB_ICONERROR);
end;

constructor TCompareTrace.Create(const Path, Mode: string);
begin
  inherited Create;
  FHandle := INVALID_HANDLE_VALUE;
  // Ordinary interactive use never allocates a trace buffer or opens a file.
  if Path = '' then
    Exit;
  if not QueryPerformanceFrequency(FFreq) then
    RaiseLastOSError;
  FData := TList<TEntry>.Create;
  FData.Capacity := 4096;
  FMode := Mode;
  FHandle := CreateFile(PChar(Path), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if FHandle = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
end;

destructor TCompareTrace.Destroy;
begin
  if (FHandle <> 0) and (FHandle <> INVALID_HANDLE_VALUE) then
    CloseHandle(FHandle);
  FData.Free;
  inherited;
end;

procedure TCompareTrace.Build(A, B: Int64);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekBuild;
  V.A := A;
  V.B := B;
  FData.Add(V)
end;

procedure TCompareTrace.Stage(const Name: string; A, B: Int64);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekStage;
  V.S := Name;
  V.A := A;
  V.B := B;
  FData.Add(V)
end;

procedure TCompareTrace.Op(Seq, Phase, Dirty: Integer; A, B: Int64; Calls: Integer);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekOp;
  V.A := Seq;
  V.B := Phase;
  V.C := Dirty;
  V.D := A;
  V.E := B;
  V.F := Calls;
  FData.Add(V)
end;

procedure TCompareTrace.Frame(Seq: Integer; Time: Int64; W, H, Dpi: Integer; Y: Single);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekFrame;
  V.A := Seq;
  V.B := Time;
  V.C := W;
  V.D := H;
  V.E := Dpi;
  V.Y := Y;
  FData.Add(V)
end;

procedure TCompareTrace.Backend(const Value: string; Time: Int64);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekBackend;
  V.A := Time;
  V.S := Value;
  FData.Add(V)
end;

procedure TCompareTrace.Scroll(Time: Int64; Y: Single);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekScroll;
  V.A := Time;
  V.Y := Y;
  FData.Add(V)
end;

procedure TCompareTrace.Geometry(Time: Int64; W, H, Dpi: Integer);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekGeometry;
  V.A := Time;
  V.B := W;
  V.C := H;
  V.D := Dpi;
  FData.Add(V)
end;

procedure TCompareTrace.Meta(const Name, Value: string);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekMeta;
  V.S := Name + ',' + Value;
  FData.Add(V)
end;

procedure TCompareTrace.Error(const Msg: string);
var
  V: TEntry;
begin
  if FData = nil then
    Exit;
  V := Default (TEntry);
  V.Kind := ekError;
  V.A := CompareClock;
  V.S := Msg;
  FData.Add(V)
end;

function Cell(const S: string): string;
begin
  Result := '"' + S.Replace('"', '""').Replace(#13, ' ').Replace(#10, ' ') + '"';
end;

procedure TCompareTrace.Flush;
const
  Phases: array [0 .. 3] of string = ('single', 'dirty1', 'dirty10', 'dirty100');
var
  W: TStringBuilder;
  V: TEntry;
  S: string;
  Buf: UTF8String;
  N, Done: DWORD;
  FS: TFormatSettings;
  P: Integer;
begin
  if FFlushed or (FHandle = INVALID_HANDLE_VALUE) then
    Exit;
  W := TStringBuilder.Create;
  try
    FS := TFormatSettings.Invariant;
    W.AppendLine('meta,mode,' + FMode);
    W.AppendLine('meta,qpc_frequency,' + IntToStr(FFreq));
    for V in FData do
    begin
      case V.Kind of
        ekBuild:
          S := Format('build,%d,%d,800', [V.A, V.B]);
        ekStage:
          S := Format('build_stage,%s,%d,%d', [V.S, V.A, V.B]);
        ekOp:
          S := Format('op,%d,%s,%d,%d,%d,%d', [V.A, Phases[V.B], V.C, V.D, V.E, V.F]);
        ekFrame:
          S := Format('frame,%d,painted,%d,%d,%d,%d,%s', [V.A, V.B, V.C, V.D, V.E, FloatToStr(V.Y, FS)]);
        ekBackend:
          S := 'backend,' + IntToStr(V.A) + ',' + Cell(V.S);
        ekScroll:
          S := 'scroll,' + IntToStr(V.A) + ',' + FloatToStr(V.Y, FS);
        ekGeometry:
          S := Format('geometry,%d,%d,%d,%d', [V.A, V.B, V.C, V.D]);
        ekMeta:
          begin
            P := Pos(',', V.S);
            S := 'meta,' + Copy(V.S, 1, P - 1) + ',' + Cell(Copy(V.S, P + 1, MaxInt))
          end;
        ekError:
          S := 'error,' + IntToStr(V.A) + ',' + Cell(V.S);
      end;
      W.AppendLine(S);
    end;
    Buf := UTF8String(W.ToString);
    Done := 0;
    while Done < Cardinal(Length(Buf)) do
    begin
      if not WriteFile(FHandle, Buf[Done + 1], Cardinal(Length(Buf)) - Done, N, nil) then
        RaiseLastOSError;
      if N = 0 then
        raise EWriteError.Create('Incomplete trace write');
      Inc(Done, N);
    end;
    FFlushed := True;
  finally
    W.Free
  end;
end;

end.
