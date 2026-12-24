// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAnimationBridgeTrace;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Generics.Collections, Winapi.Windows;

type
  /// <summary>Verified cause of a start or stop. Closing an active window is not a successful Stop click.</summary>
  TAnimationControlOrigin = (acButton, acAuto, acClose);

  /// <summary>Producer receipts. A leg is time-bounded by the actual first and last synchronous PlayTo calls.</summary>
  TAnimationReceipt = record
    Kind: (arStart, arStop, arLeg, arReset, arVisibility);
    Run, Leg, Count: Integer;
    Origin: TAnimationControlOrigin;
    ForwardDir: Boolean;
    BeginTick, FirstDone, LastStart, EndTick: Int64;
  end;

  /// <summary>Stores timing scalars in memory. On close, merges the native completed-frame trace in the shared QPC domain.</summary>
  TAnimationBridgeTrace = class
  private
    FPath: string;
    FFile: THandle;
    FRows: TList<TAnimationReceipt>;
    FCount, FGrid, FTotal: Integer;
    FFreq, FBuildBegin, FBuildEnd: Int64;
    FRequested: string;
    function RunAt(Tick: Int64): Integer;
  public
    /// <summary>Open a fresh immutable trial for Grid squared visible cells, of which Count are animated.</summary>
    constructor Create(const Path, Requested: string; Count: Integer; Grid: Integer = 20);
    destructor Destroy; override;
    procedure Note(const R: TAnimationReceipt);
    procedure Build(A, Z: Int64);
    procedure Finish(const PriorError: string);
    property Frequency: Int64 read FFreq;
    property Path: string read FPath;
  end;

function AnimationClock: Int64;

implementation

uses System.IOUtils, System.Math, System.StrUtils;

function AnimationClock: Int64;
begin
  if not QueryPerformanceCounter(Result) then
    RaiseLastOSError;
end;

constructor TAnimationBridgeTrace.Create(const Path, Requested: string; Count, Grid: Integer);
begin
  inherited Create;
  FFile := INVALID_HANDLE_VALUE;
  if not QueryPerformanceFrequency(FFreq) or (FFreq <= 0) then
    raise EInvalidOpException.Create('QPC unavailable');
  if (Grid < 20) or (Grid > 160) or (Count < 1) or (Count > Grid * Grid) then
    raise EArgumentOutOfRangeException.Create('Invalid grid or active count');
  FPath := Path;
  FRequested := Requested;
  FCount := Count;
  FGrid := Grid;
  FTotal := Grid * Grid;
  if Path = '' then
    Exit;
  if TFile.Exists(Path + '.render.csv') then
    raise EInOutError.Create('Render trace already exists: ' + Path + '.render.csv');
  FRows := TList<TAnimationReceipt>.Create;
  FFile := CreateFile(PChar(Path), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if FFile = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
end;

destructor TAnimationBridgeTrace.Destroy;
begin
  if (FFile <> 0) and (FFile <> INVALID_HANDLE_VALUE) then
    CloseHandle(FFile);
  FRows.Free;
  inherited;
end;

procedure TAnimationBridgeTrace.Note(const R: TAnimationReceipt);
begin
  if Assigned(FRows) then
    FRows.Add(R)
end;

procedure TAnimationBridgeTrace.Build(A, Z: Int64);
begin
  FBuildBegin := A;
  FBuildEnd := Z
end;

function TAnimationBridgeTrace.RunAt(Tick: Int64): Integer;
var
  L, H, M: Integer;
  R: TAnimationReceipt;
begin
  Result := 0;
  L := 0;
  H := FRows.Count - 1;
  while L <= H do
  begin
    M := L + (H - L) div 2;
    R := FRows[M];
    if R.BeginTick <= Tick then
    begin
      if R.Kind in [arStart, arLeg, arVisibility] then
        Result := R.Run
      else
        Result := 0;
      L := M + 1;
    end
    else
      H := M - 1;
  end;
end;

function Csv(const S: string): string;
begin
  Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
end;

// A real GPU tier can precede adapter discovery. Consume tokens without indexing
// Split(''), which returns nil in Delphi. Preserve the adapter name as-is.
procedure ParseBackend(const Desc: string; out Kind, Api, Adapter: string);
var
  P: Integer;
  Tail: string;
begin
  P := Pos(' ', Desc);
  if P = 0 then
  begin
    Kind := Desc;
    Tail := ''
  end
  else
  begin
    Kind := Copy(Desc, 1, P - 1);
    Tail := Copy(Desc, P + 1, MaxInt)
  end;
  Api := '';
  Adapter := '';
  if Kind = 'SoftwareCpu' then
  begin
    Api := 'CPU';
    Exit
  end;
  if Kind = 'Unknown' then
    Exit;
  if (Kind <> 'HardwareGpu') and (Kind <> 'SoftwareGpu') then
    raise EConvertError.Create('Unrecognized backend class: ' + Kind);
  if Tail = '' then
  begin
    Api := 'Unknown';
    Exit
  end;
  P := Pos(' ', Tail);
  if P = 0 then
    Api := Tail
  else
  begin
    Api := Copy(Tail, 1, P - 1);
    Adapter := Copy(Tail, P + 1, MaxInt)
  end;
end;

procedure TAnimationBridgeTrace.Finish(const PriorError: string);
var
  O, Parts: TStringList;
  Inp: TStreamReader;
  R: TAnimationReceipt;
  Row, Desc, ClassNameText, Api, Adapter, Dir, Why: string;
  FreqOk, HasFrame: Boolean;
  NativeFreq, Tick: Int64;
  Data: TBytes;
  K, Wrote, Offset: Cardinal;
const
  OriginName: array [TAnimationControlOrigin] of string = ('button', 'auto', 'close');
  procedure ErrorLine(const S: string);
  begin
    O.Add('error,' + Csv(S));
    if Why = '' then
      Why := S
  end;

begin
  if FFile = INVALID_HANDLE_VALUE then
    Exit;
  Why := '';
  O := TStringList.Create;
  Parts := TStringList.Create;
  try
    O.Add('meta,protocol,rune-animation-1');
    O.Add('meta,mode,bridge');
    O.Add('meta,qpc_frequency,' + IntToStr(FFreq));
    O.Add('meta,grid,' + IntToStr(FGrid));
    O.Add('meta,total,' + IntToStr(FTotal));
    O.Add('meta,count,' + IntToStr(FCount));
    O.Add('meta,requested,' + FRequested);
    O.Add('meta,selection,first-N-row-major');
    O.Add('meta,frame_meaning,Rune completed drawn outcome timestamp (encoded; not display scanout)');
    O.Add('meta,loop_owner,Delphi boundary timer; real TRuneAnimation.PlayTo per active element; no per-frame FFI');
    if FBuildEnd > 0 then
      O.Add(Format('build,%d,%d,%d', [FBuildBegin, FBuildEnd, FTotal]));
    for R in FRows do
      case R.Kind of
        arStart:
          begin
            O.Add(Format('event,%d,start,%d', [R.BeginTick, R.Run]));
            O.Add(Format('control_origin,%d,start,%d,%s', [R.Run, R.BeginTick, OriginName[R.Origin]]))
          end;
        arStop:
          begin
            O.Add(Format('event,%d,stop,%d', [R.BeginTick, R.Run]));
            O.Add(Format('control_origin,%d,stop,%d,%s', [R.Run, R.BeginTick, OriginName[R.Origin]]))
          end;
        arLeg:
          begin
            if R.ForwardDir then
              Dir := 'forward'
            else
              Dir := 'reverse';
            O.Add(Format('leg,%d,%d,%s,%d,%d,%d', [R.Run, R.Leg, Dir, R.BeginTick, R.EndTick, R.Count]));
            O.Add(Format('submit_bounds,%d,%d,%d,%d,%d,%d', [R.Run, R.Leg, R.BeginTick, R.FirstDone, R.LastStart, R.EndTick]));
          end;
        arVisibility:
          O.Add(Format('visibility,%d,%d', [R.BeginTick, Ord(R.ForwardDir)]));
        arReset:
          O.Add(Format('reset,%d,%d,%d,%d', [R.Run, R.BeginTick, R.EndTick, R.Count]));
      end;
    if PriorError <> '' then
      ErrorLine(PriorError);
    try
      FreqOk := False;
      HasFrame := False;
      Parts.StrictDelimiter := True;
      Parts.Delimiter := ',';
      Parts.QuoteChar := '"';
      Inp := TStreamReader.Create(FPath + '.render.csv', TEncoding.UTF8, True);
      try
        while not Inp.EndOfStream do
        begin
          Row := Inp.ReadLine;
          if Row = '' then
            Continue;
          Parts.DelimitedText := Row;
          if Parts.Count = 0 then
            Continue;
          if (Parts[0] = 'meta') and (Parts.Count >= 3) and (Parts[1] = 'qpc_frequency') then
          begin
            FreqOk := TryStrToInt64(Parts[2], NativeFreq) and (NativeFreq = FFreq);
            if not FreqOk then
              raise EConvertError.Create('Native and Delphi QPC frequencies differ')
          end
          else if Parts[0] = 'backend' then
          begin
            if Parts.Count <> 3 then
              raise EConvertError.Create('Malformed backend receipt');
            Desc := Parts[2];
            ParseBackend(Desc, ClassNameText, Api, Adapter);
            O.Add('backend,' + Parts[1] + ',' + Csv(ClassNameText) + ',' + Csv(Api) + ',' + Csv(Adapter));
          end
          else if Parts[0] = 'geometry' then
          begin
            if Parts.Count <> 5 then
              raise EConvertError.Create('Malformed geometry');
            O.Add(Row)
          end
          else if Parts[0] = 'frame' then
          begin
            if (Parts.Count <> 9) or (Parts[2] <> 'encoded') then
              raise EConvertError.Create('Malformed native frame receipt');
            Tick := StrToInt64(Parts[3]);
            O.Add(Format('frame,%d,encoded,%s,%d', [Tick, Parts[8], RunAt(Tick)]));
            HasFrame := True
          end
          else if Parts[0] = 'attempt' then
          begin
            if Parts.Count <> 4 then
              raise EConvertError.Create('Malformed skipped/unchanged receipt');
            Tick := StrToInt64(Parts[3]);
            O.Add(Format('attempt,%d,%s,%s,%d', [Tick, Parts[2], Parts[1], RunAt(Tick)]))
          end
          else if Parts[0] = 'error' then
            raise EConvertError.Create(Row);
        end
      finally
        Inp.Free
      end;
      if not FreqOk or not HasFrame then
        raise EConvertError.Create('Incomplete native trace: matched QPC and at least one real drawn frame required');
    except
      on E: Exception do
        ErrorLine(E.Message)
    end;
    Data := TEncoding.UTF8.GetBytes(O.Text);
    Offset := 0;
    while Offset < Cardinal(Length(Data)) do
    begin
      K := Min(Cardinal(65536), Cardinal(Length(Data)) - Offset);
      if not WriteFile(FFile, Data[Offset], K, Wrote, nil) then
        RaiseLastOSError;
      if Wrote = 0 then
        raise EInOutError.Create('No trace bytes written');
      Inc(Offset, Wrote);
    end;
  finally
    Parts.Free;
    O.Free;
    CloseHandle(FFile);
    FFile := INVALID_HANDLE_VALUE
  end;
  if (Why <> '') and (PriorError = '') then
    raise EInOutError.Create('Incomplete animation trace: ' + Why);
end;

end.