// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAnimationFmxTrace;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Generics.Collections, Winapi.Windows;

type
  /// <summary>Validated immutable scene counts, shared by the rendered scene and its trace.</summary>
  TAnimationFmxSize = record
  strict private
    FGrid, FActive, FTotal: Integer;
  public const
    DefaultGrid = 20;
    MaxGrid = 160;
    /// <summary>Validate the side before multiplying it; omitted active count selects every rectangle.</summary>
    class function Checked(AGrid, AActive: Integer; AllActive: Boolean): TAnimationFmxSize; static;
    property Grid: Integer read FGrid;
    property Active: Integer read FActive;
    property Total: Integer read FTotal;
  end;

  /// <summary>Frame trace vocabulary. A painted frame is not a displayed frame.</summary>
  TAnimRowKind = (arBuild, arFrame, arBackend, arGeometry, arStart, arStop, arSubmit, arStopSubmit, arTurn, arError, arVisibility);

  /// <summary>Buffer QPC observations on the owning UI thread; encode CSV only after the window exits.</summary>
  TAnimTrace = class
  private type
    TRow = record
      Kind: TAnimRowKind;
      A, B, C, D: Int64;
      X, Y, Z: string end;
    private
      FRows: TList<TRow>;
      FFile: THandle;
      FFreq: Int64;
      FSize: TAnimationFmxSize;
      FMode: string;
      FFull, FFlushed: Boolean;
      function GetRecording: Boolean;
    public
      /// <summary>Reserve an absolute, new CSV path. A blank path disables trace retention.</summary>
      constructor Create(const Path, Renderer: string; const ASize: TAnimationFmxSize);
      destructor Destroy; override;
      /// <summary>Append a bounded typed row, without formatting or filesystem I/O on the paint path.</summary>
      procedure Add(K: TAnimRowKind; A: Int64; B: Int64 = 0; C: Int64 = 0; D: Int64 = 0; const X: string = ''; const Y: string = ''; const Z: string = '');
      /// <summary>Persist UTF-8, report truncation or I/O failure explicitly, and never replace an existing trace.</summary>
      procedure Flush;
      /// <summary>Exact layout and animation counts, also available when file tracing is disabled.</summary>
      property Size: TAnimationFmxSize read FSize;
      /// <summary>A real trace fixes scene configuration for its entire lifetime, including before Start.</summary>
      property Recording: Boolean read GetRecording;
      property Frequency: Int64 read FFreq;
    end;

    /// <summary>Monotonic high-resolution Windows counter shared with the external sampler.</summary>
  function AnimTick: Int64;

implementation

uses System.IOUtils;

class function TAnimationFmxSize.Checked(AGrid, AActive: Integer; AllActive: Boolean): TAnimationFmxSize;
begin
  if (AGrid < DefaultGrid) or (AGrid > MaxGrid) then
    raise EArgumentOutOfRangeException.Create('--grid must be in 20..160');
  Result.FGrid := AGrid;
  Result.FTotal := AGrid * AGrid;
  if AllActive then
    AActive := Result.FTotal;
  if (AActive < 1) or (AActive > Result.FTotal) then
    raise EArgumentOutOfRangeException.CreateFmt('--count must be in 1..%d for this grid', [Result.FTotal]);
  Result.FActive := AActive;
end;

function AnimTick: Int64;
begin
  if not QueryPerformanceCounter(Result) then
    RaiseLastOSError;
end;

constructor TAnimTrace.Create(const Path, Renderer: string; const ASize: TAnimationFmxSize);
begin
  inherited Create;
  FFile := INVALID_HANDLE_VALUE;
  if not QueryPerformanceFrequency(FFreq) then
    RaiseLastOSError;
  FSize := TAnimationFmxSize.Checked(ASize.Grid, ASize.Active, False);
  FMode := Renderer;
  if Path = '' then
    Exit;
  if TPath.IsRelativePath(Path) or not((Path.StartsWith('\\')) or ((Length(Path) >= 3) and (Path[2] = ':') and CharInSet(Path[3], ['\', '/']))) then
    raise EArgumentException.Create('--trace requires an absolute new filename');
  FRows := TList<TRow>.Create;
  FRows.Capacity := 8192;
  FFile := CreateFileW(PWideChar(Path), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if FFile = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
end;

function TAnimTrace.GetRecording: Boolean;
begin
  Result := FRows <> nil
end;

destructor TAnimTrace.Destroy;
begin
  if (FFile <> 0) and (FFile <> INVALID_HANDLE_VALUE) then
    CloseHandle(FFile);
  FRows.Free;
  inherited;
end;

procedure TAnimTrace.Add(K: TAnimRowKind; A, B, C, D: Int64; const X, Y, Z: string);
var
  V: TRow;
begin
  if FRows = nil then
    Exit;
  if FRows.Count >= 1000000 then
  begin
    FFull := True;
    Exit
  end;
  V.Kind := K;
  V.A := A;
  V.B := B;
  V.C := C;
  V.D := D;
  V.X := X;
  V.Y := Y;
  V.Z := Z;
  FRows.Add(V);
end;

function Csv(const S: string): string;
begin
  Result := '"' + S.Replace('"', '""').Replace(#10, ' ').Replace(#13, ' ') + '"'
end;

procedure TAnimTrace.Flush;
var
  V: TRow;
  Buf: TStringBuilder;
  S: string;
  Chunk: UTF8String;
  P, N: Cardinal;
  procedure Drain;
  begin
    Chunk := UTF8String(Buf.ToString);
    P := 0;
    while P < Cardinal(Length(Chunk)) do
    begin
      if not WriteFile(FFile, Chunk[P + 1], Cardinal(Length(Chunk)) - P, N, nil) then
        RaiseLastOSError;
      if N = 0 then
        raise EWriteError.Create('Incomplete animation trace');
      Inc(P, N)
    end;
    Buf.Clear;
  end;

begin
  if FFlushed or (FRows = nil) then
    Exit;
  Buf := TStringBuilder.Create;
  try
    Buf.AppendLine('meta,protocol,rune-animation-1');
{$IFDEF RUNE_FMX_SKIA}
    Buf.AppendLine('meta,mode,fmx_skia');
    Buf.AppendLine('meta,skia_pascal_api,7.3.0');
    Buf.AppendLine('meta,skia_gl_swap_interval_requested,0');
{$ELSE}
    Buf.AppendLine('meta,mode,fmx');
{$ENDIF}
    Buf.AppendLine('meta,qpc_frequency,' + IntToStr(FFreq)).AppendLine('meta,count,' + IntToStr(FSize.Active));
    Buf.AppendLine('meta,grid,' + IntToStr(FSize.Grid)).AppendLine('meta,total,' + IntToStr(FSize.Total));
    Buf.AppendLine('meta,requested,' + FMode).AppendLine('meta,frame_scope,FMX scene paint after PaintRects returned');
    Buf.AppendLine('meta,attempt_hook,unavailable').AppendLine('meta,scanout,unavailable');
    Buf.AppendLine('meta,animation,FMX TFloatAnimation Loop AutoReverse Linear').AppendLine('meta,active_order,first N row-major');
    for V in FRows do
    begin
      case V.Kind of
        arBuild:
          S := Format('build,%d,%d,%d', [V.A, V.B, V.C]);
        arFrame:
          S := Format('frame,%d,painted,%d,%d', [V.A, V.B, V.C]);
        arBackend:
          S := 'backend,' + IntToStr(V.A) + ',' + Csv(V.X) + ',' + Csv(V.Y) + ',' + Csv(V.Z);
        arGeometry:
          S := Format('geometry,%d,%d,%d,%d', [V.A, V.B, V.C, V.D]);
        arStart:
          S := Format('event,%d,start,%d', [V.A, V.B]);
        arStop:
          S := Format('event,%d,stop,%d', [V.A, V.B]);
        arSubmit:
          S := Format('submission,%d,%d,%d,%d,loop', [V.A, V.B, V.C, V.D]);
        arStopSubmit:
          S := Format('stop_submission,%d,%d,%d,%d', [V.A, V.B, V.C, V.D]);
        arTurn:
          S := Format('turn,%d,%d,%s,%d', [V.A, V.B, V.X, V.C]);
        arVisibility:
          S := Format('visibility,%d,%d', [V.A, V.B]);
        arError:
          S := 'error,' + IntToStr(V.A) + ',' + Csv(V.X);
      end;
      Buf.AppendLine(S);
      // A late destructor reset must never masquerade as the user's measured Stop.
      // Both rows are projections of the same captured event and QPC, not a second clock read.
      if V.Kind = arStart then
        Buf.AppendLine(Format('control_origin,%d,start,%d,%s', [V.B, V.A, V.X]))
      else if V.Kind = arStop then
        Buf.AppendLine(Format('control_origin,%d,stop,%d,%s', [V.B, V.A, V.X]));
      if Buf.Length >= 65536 then
        Drain;
    end;
    if FFull then
      Buf.AppendLine('error,' + IntToStr(AnimTick) + ',trace capacity reached; incomplete run');
    Drain;
    FFlushed := True;
    if FFull then
      raise EWriteError.Create('Animation trace reached its safety limit; run is incomplete');
  finally
    Buf.Free
  end;
end;

end.
