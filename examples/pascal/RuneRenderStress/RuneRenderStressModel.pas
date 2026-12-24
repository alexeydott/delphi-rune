// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRenderStressModel;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.SysUtils, System.Types, System.UITypes, RuneDemoRenderMode;

const
  StressWidth = 1080;
  StressHeight = 680;
  StressMinWidth = 320;
  StressMinHeight = 240;
  StressCompactWidth = 810;
  StressRowPitch = 19;
  StressCellHeight = 15;
  StressMargin = 14;
  StressRowMargin = 6;
  StressBackground = TAlphaColor($FF182C3F);
  StressColors: array [0 .. 3] of TAlphaColor = ($FF294562, $FF39516C, $FF36564C, $FF39485E);
  StressUsage = 'RuneRenderStress.exe [--fmx | --rune] [--rows N] [--cols N] ' + '[--load] [--cpu | --gpu | --auto] [--bridge ABSOLUTE_DLL] [--trace NEW_FILE.csv]' + sLineBreak +
    'Rows and columns are positive decimal UInt32 values. Default: 240 x 48.';

type
  /// <summary>The selected native window and rendering implementation.</summary>
  TStressMode = (smChoose, smFmx, smRune);

  /// <summary>Stable toolbar control identifiers shared by both modes.</summary>
  TStressAction = (saRowsMinus, saRowsPlus, saColsMinus, saColsPlus, saLoad, saSummary, saCpu, saAuto, saRowsLabel, saRowsValue, saColsLabel, saColsValue, saApply);

  /// <summary>Logical dimensions, independent of any materialized viewport geometry.</summary>
  TStressGrid = record
    Rows, Cols: Cardinal;
    /// <summary>Return the unchanged 240-by-48 default configuration.</summary>
    class function Defaults: TStressGrid; static;
    /// <summary>Check that both dimensions are positive.</summary>
    function Valid: Boolean;
    /// <summary>Exact logical total. Even two UInt32 maxima fit into UInt64.</summary>
    function Cells: UInt64;
    /// <summary>Human-readable dimensions and total; compact hides duplicate dimensions.</summary>
    function Caption(Compact: Boolean = False): string;
    /// <summary>Apply a signed step, saturating at the representational bounds.</summary>
    function Adjust(Action: TStressAction): TStressGrid;
  end;

  /// <summary>Standalone command-line configuration; FMX never uses BridgePath.</summary>
  TStressOptions = record
    Mode: TStressMode;
    Grid: TStressGrid;
    Load, Help: Boolean;
    Renderer: TDemoRenderer;
    BridgePath, TracePath: string;
    /// <summary>Parse the whole command line without creating a native window.</summary>
    class function Parse(const Args: TArray<string>): TStressOptions; static;
  end;

  /// <summary>Accept only a nonzero base-10 value representable by the native UInt32 ABI.</summary>
function TryStressDimension(const S: string; out N: Cardinal): Boolean;
/// <summary>Blueprint name shared with the Rune native stress bridge.</summary>
function StressControlName(Action: TStressAction): string;
/// <summary>Return the visible toolbar label for one shared control.</summary>
function StressCaption(Action: TStressAction; Loading: Boolean): string;
/// <summary>Compute the toolbar position in logical device-independent pixels.</summary>
function StressControlRect(Action: TStressAction; Width: Single): TRectF;
/// <summary>Top of the scroll area in either toolbar arrangement.</summary>
function StressScrollTop(Width: Single): Single;
/// <summary>Color of a cell during a shared four-step load cycle, without index overflow.</summary>
function StressColor(Row, Col: UInt64; Phase: Integer): TAlphaColor;
/// <summary>Build a bounded initial Rune toolbar and viewport from the Delphi configuration.</summary>
function BuildStressScene(const Grid: TStressGrid): UTF8String;

implementation

uses
  System.Math, System.Classes, System.IOUtils;

const
  Names: array [TStressAction] of string = ('StressRowsMinus', 'StressRowsPlus', 'StressColsMinus', 'StressColsPlus', 'StressLoad', 'StressGridInfo', 'StressRendererCPU', 'StressRendererAuto',
    'StressRowsLabel', 'StressRowsValue', 'StressColsLabel', 'StressColsValue', 'StressApply');
  Captions: array [TStressAction] of string = ('Rows -', 'Rows +', 'Cols -', 'Cols +', 'Start load', '', 'CPU', 'Auto', 'Rows', '', 'Cols', '', 'Apply');

class function TStressGrid.Defaults: TStressGrid;
begin
  Result.Rows := 240;
  Result.Cols := 48;
end;

function TStressGrid.Valid: Boolean;
begin
  Result := (Rows > 0) and (Cols > 0);
end;

function TStressGrid.Cells: UInt64;
begin
  Result := UInt64(Rows) * UInt64(Cols);
end;

function TStressGrid.Caption(Compact: Boolean): string;
begin
  Result := UIntToStr(Cells) + ' cells';
  if not Compact then
    Result := UIntToStr(Rows) + ' ' + #$00D7 + ' ' + UIntToStr(Cols) + ' ' + #$00B7 + ' ' + Result;
end;

function Increase(Value, Step: Cardinal): Cardinal; inline;
begin
  if Value > High(Cardinal) - Step then
    Result := High(Cardinal)
  else
    Result := Value + Step;
end;

function Decrease(Value, Step: Cardinal): Cardinal; inline;
begin
  if Value <= Step then
    Result := 1
  else
    Result := Value - Step;
end;

function TStressGrid.Adjust(Action: TStressAction): TStressGrid;
begin
  Result := Self;
  case Action of
    saRowsMinus:
      Result.Rows := Decrease(Rows, 40);
    saRowsPlus:
      Result.Rows := Increase(Rows, 40);
    saColsMinus:
      Result.Cols := Decrease(Cols, 12);
    saColsPlus:
      Result.Cols := Increase(Cols, 12);
  end;
end;

function TryStressDimension(const S: string; out N: Cardinal): Boolean;
var
  C: Char;
  D: Cardinal;
begin
  N := 0;
  if (Length(S) = 0) or (Length(S) > 10) then
    Exit(False);
  for C in S do
  begin
    if not CharInSet(C, ['0' .. '9']) then
      Exit(False);
    D := Ord(C) - Ord('0');
    if N > (High(Cardinal) - D) div 10 then
      Exit(False);
    N := N * 10 + D;
  end;
  Result := N <> 0;
end;

class function TStressOptions.Parse(const Args: TArray<string>): TStressOptions;
var
  I: Integer;
  Arg: string;
  NewMode: TStressMode;

  function TakeValue: string;
  begin
    Inc(I);
    if I >= Length(Args) then
      raise EArgumentException.Create(Arg + ' requires a value');
    Result := Args[I];
    if (Result = '') or Result.StartsWith('-') then
      raise EArgumentException.Create(Arg + ' requires a value');
  end;

begin
  Result := Default (TStressOptions);
  Result.Grid := TStressGrid.Defaults;
  I := 0;
  while I < Length(Args) do
  begin
    Arg := Args[I];
    if (Arg = '--help') or (Arg = '-h') then
      Result.Help := True
    else if (Arg = '--fmx') or (Arg = '--rune') then
    begin
      if Arg = '--fmx' then
        NewMode := smFmx
      else
        NewMode := smRune;
      if (Result.Mode <> smChoose) and (Result.Mode <> NewMode) then
        raise EArgumentException.Create('Choose either --fmx or --rune');
      Result.Mode := NewMode;
    end
    else if Arg = '--rows' then
    begin
      if not TryStressDimension(TakeValue, Result.Grid.Rows) then
        raise EArgumentException.Create('--rows must be a positive decimal UInt32 (1..4294967295)');
    end
    else if Arg = '--cols' then
    begin
      if not TryStressDimension(TakeValue, Result.Grid.Cols) then
        raise EArgumentException.Create('--cols must be a positive decimal UInt32 (1..4294967295)');
    end
    else if Arg = '--load' then
      Result.Load := True
    else if TryRendererSwitch(Arg, Result.Renderer) then
    begin
    end
    else if Arg = '--trace' then
    begin
      if Result.TracePath <> '' then
        raise EArgumentException.Create('--trace may be specified once');
      Result.TracePath := TakeValue;
    end
    else if Arg = '--bridge' then
    begin
      if Result.BridgePath <> '' then
        raise EArgumentException.Create('--bridge may be specified once');
      Result.BridgePath := TakeValue;
      if not TPath.IsPathRooted(Result.BridgePath) or ((Copy(Result.BridgePath, 1, 2) <> '\\') and ((Length(Result.BridgePath) < 3) or (Result.BridgePath[2] <> ':') or
        not CharInSet(Result.BridgePath[3], ['\', '/']))) then
        raise EArgumentException.Create('--bridge requires an absolute path');
    end
    else
      raise EArgumentException.Create('Unknown argument: ' + Arg);
    Inc(I);
  end;
  if Result.Renderer = drDefault then
    Result.Renderer := drAuto;
  if Result.BridgePath <> '' then
  begin
    if Result.Mode = smFmx then
      raise EArgumentException.Create('Bridge library selection is Rune-only');
    Result.Mode := smRune;
  end;
end;

function StressControlName(Action: TStressAction): string;
begin
  Result := Names[Action];
end;

function StressCaption(Action: TStressAction; Loading: Boolean): string;
begin
  if (Action = saLoad) and Loading then
    Result := 'Stop load'
  else
    Result := Captions[Action];
end;

function StressControlRect(Action: TStressAction; Width: Single): TRectF;
const
  WideX: array [TStressAction] of Integer = (14, 96, 178, 260, 342, 410, 638, 718, 14, 57, 163, 208, 313);
  WideW: array [TStressAction] of Integer = (76, 76, 76, 76, 110, 0, 72, 76, 42, 96, 40, 96, 83);
var
  X, Y, W: Single;
begin
  X := WideX[Action];
  W := WideW[Action];
  Y := 12;
  if (Action = saSummary) or (Action >= saRowsLabel) then
  begin
    Y := 48;
    if Action = saSummary then
      W := Max(1, Width - X - StressMargin);
  end;
  if Width < StressCompactWidth then
    case Action of
      saRowsMinus .. saColsPlus:
        begin
          W := Max(1, (Width - 2 * StressMargin - 18) / 4);
          X := StressMargin + Ord(Action) * (W + 6);
        end;
      saLoad:
        begin
          X := 14;
          Y := 48;
        end;
      saSummary:
        begin
          X := 14;
          Y := 82;
          W := Max(1, Width - 28);
        end;
      saCpu:
        begin
          X := 130;
          Y := 48;
          W := 58;
        end;
      saAuto:
        begin
          X := 194;
          Y := 48;
          W := 58;
        end;
      saRowsLabel:
        begin
          X := 14;
          Y := 114;
          W := 37;
        end;
      saRowsValue:
        begin
          X := 51;
          Y := 114;
          W := 80;
        end;
      saColsLabel:
        begin
          X := 139;
          Y := 114;
          W := 33;
        end;
      saColsValue:
        begin
          X := 173;
          Y := 114;
          W := 78;
        end;
      saApply:
        begin
          X := 256;
          Y := 114;
          W := 50;
        end;
    end;
  Result := TRectF.Create(X, Y, X + W, Y + 32);
end;

function StressScrollTop(Width: Single): Single;
begin
  if Width < StressCompactWidth then
    Result := 170
  else
    Result := 106;
end;

function StressColor(Row, Col: UInt64; Phase: Integer): TAlphaColor;
begin
  Result := StressColors[((Row and 3) + (Col and 3) + UInt64(Phase and 3)) and 3];
end;

function BuildStressScene(const Grid: TStressGrid): UTF8String;
var
  B: TStringBuilder;
  FS: TFormatSettings;
  A: TStressAction;
  R: TRectF;

  procedure AddNumber(const Key: string; Value: Single);
  begin
    B.Append(',"').Append(Key).Append('":').Append(FloatToStr(Value, FS));
  end;

begin
  if not Grid.Valid then
    raise EArgumentException.Create('Invalid stress grid');
  FS := TFormatSettings.Invariant;
  B := TStringBuilder.Create(4096);
  try
    B.Append('{"name":"Stress","kind":"form","w":1080,"h":680,"fmx_layout":true,"children":[');
    for A := Low(TStressAction) to High(TStressAction) do
    begin
      if A <> Low(TStressAction) then
        B.Append(',');
      R := StressControlRect(A, StressWidth);
      B.Append('{"name":"').Append(StressControlName(A)).Append('","kind":"');
      if A in [saSummary, saRowsLabel, saColsLabel] then
        B.Append('label')
      else if A in [saRowsValue, saColsValue] then
        B.Append('edit')
      else
        B.Append('button');
      B.Append('"');
      AddNumber('x', R.Left);
      AddNumber('y', R.Top);
      AddNumber('w', R.Width);
      AddNumber('h', R.Height);
      B.Append(',"text":"');
      case A of
        saSummary:
          B.Append(Grid.Caption);
        saRowsValue:
          B.Append(UIntToStr(Grid.Rows));
        saColsValue:
          B.Append(UIntToStr(Grid.Cols));
      else
        B.Append(StressCaption(A, False));
      end;
      B.Append('"');
      if A in [saSummary, saRowsLabel, saColsLabel] then
        B.Append(',"font_size":13');
      if A = saRowsValue then
        B.Append(',"font_size":12,"placeholder":"Rows"');
      if A = saColsValue then
        B.Append(',"font_size":12,"placeholder":"Cols"');
      if A = saCpu then
        B.Append(',"event_graphics":{"shortcuts":["F6"]}');
      if A = saAuto then
        B.Append(',"event_graphics":{"shortcuts":["F7"]}');
      B.Append('}');
    end;
    B.Append(',{"name":"Scroll","kind":"scroll","x":14,"y":106,');
    B.Append('"w":1052,"h":554,"axis":"y","fill":"#182c3f","stretch_scroll_width":true,');
    B.Append('"anchors":{"left":true,"top":true,"right":true,"bottom":true},"children":[]}]}');
    Result := UTF8String(B.ToString);
  finally
    B.Free;
  end;
end;

end.
