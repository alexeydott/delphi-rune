// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRenderStressFmx;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, System.Generics.Collections, System.Types, System.UITypes,
  FMX.Controls, FMX.Edit, FMX.Forms, FMX.Graphics, FMX.Objects, FMX.StdCtrls,
  FMX.Types, RuneRenderStressModel;

type
  /// <summary>Native FireMonkey stress window; it never creates a Rune host.</summary>
  TStressFmxForm = class(TForm)
  private type
    TPaintSlot = record
      Left, Right, Radius: Single;
      Palette: Integer;
    end;
  private
    FGrid, FPending: TStressGrid;
    FFrameTimes: TQueue<Int64>;
    FControls: array [TStressAction] of TControl;
    FSummary, FStatus: TLabel;
    FBackend, FLastTitle: string;
    FRowsText, FColsText: TEdit;
    FScroll: TScrollBar;
    FGridPaint: TPaintBox;
    FLoadTimer, FSampleTimer, FCommitTimer: TTimer;
    FLoading, FUpdatingScroll: Boolean;
    FTopRow: UInt64;
    FPhase, FFps: Integer;
    FTraceFile: THandle;
    FTraceTime, FPaintSequence: Int64;
    FSlots: TArray<TPaintSlot>;
    FSlotWidth, FSlotScale: Single;
    FSlotCols: Cardinal;
    FRowLabels: TArray<string>;
    FLabelsFirst, FViewFirst, FViewEnd: UInt64;
    FViewSlots: Integer;
    FTraceViewWidth, FTraceViewHeight: Single;
    function TraceMicros(Time: Int64): Int64;
    procedure TraceLine(const Line: string; Fatal: Boolean = False);
    procedure TraceScene;
    procedure TraceView(First, EndExclusive: UInt64; Slots: Integer);
    procedure Relayout(Sender: TObject);
    procedure ActionClick(Sender: TObject);
    procedure ApplyDimensions;
    procedure InputKey(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
    procedure CommitGrid(Sender: TObject);
    procedure TickLoad(Sender: TObject);
    procedure SampleFps(Sender: TObject);
    procedure PaintGrid(Sender: TObject; Canvas: TCanvas);
    procedure PrepareSlots(Width, Scale: Single);
    procedure PrepareLabels(First, EndExclusive: UInt64);
    procedure UpdateCaption(NewFps: Integer);
    procedure UpdateGrid;
    procedure SyncScroll;
    function MaximumTop: UInt64;
    procedure SetTopRow(Row: UInt64);
    procedure MoveRows(Delta: Int64);
    procedure ScrollChange(Sender: TObject);
    procedure GridWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; var Handled: Boolean);
    procedure GridMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure GridKeys(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
    function IsShown: Boolean;
  public
    /// <summary>Construct the native UI and a viewport-sized FireMonkey paint surface.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Release accounting state after all UI timers have stopped.</summary>
    destructor Destroy; override;
    /// <summary>Install the requested dimensions and optional startup load.</summary>
    procedure Configure(const Options: TStressOptions);
  end;

  /// <summary>Run only the Delphi FireMonkey implementation.</summary>
procedure RunStressFmx(const Options: TStressOptions);

implementation

uses
  System.Math, System.SysUtils, System.Diagnostics,
  Winapi.Windows, FMX.Platform.Win, FMX.Canvas.D2D, RuneDemoFmxRenderer;

const
  LoadInterval = 7;
  IdleInterval = 250;
  ScrollWidth = 17;

constructor TStressFmxForm.Create(AOwner: TComponent);
var
  Action: TStressAction;
  Button: TButton;
  Edit: TEdit;
  LabelControl: TLabel;
begin
  inherited CreateNew(AOwner);
  FFrameTimes := TQueue<Int64>.Create;
  FGrid := TStressGrid.Defaults;
  FPending := FGrid;
  Caption := '';
  FFps := -1;
  FViewSlots := -1;
  UpdateCaption(0);
  Position := TFormPosition.ScreenCenter;
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := $FF141B26;
  ClientWidth := StressWidth;
  ClientHeight := StressHeight;
  Constraints.MinWidth := StressMinWidth + Max(0, Width - ClientWidth);
  Constraints.MinHeight := StressMinHeight + Max(0, Height - ClientHeight);

  for Action := Low(TStressAction) to High(TStressAction) do
  begin
    case Action of
      saCpu, saAuto:
        Continue;
      saSummary, saRowsLabel, saColsLabel:
        begin
          LabelControl := TLabel.Create(Self);
          LabelControl.StyledSettings := [];
          LabelControl.TextSettings.Font.Size := 13;
          LabelControl.TextSettings.FontColor := $FFE4E9EF;
          LabelControl.Text := StressCaption(Action, False);
          LabelControl.HitTest := False;
          FControls[Action] := LabelControl;
        end;
      saRowsValue, saColsValue:
        begin
          Edit := TEdit.Create(Self);
          Edit.StyledSettings := Edit.StyledSettings - [TStyledSetting.Size];
          Edit.TextSettings.Font.Size := 12;

          if Action = saRowsValue then
            Edit.TextPrompt := 'Rows'
          else
            Edit.TextPrompt := 'Cols';
          Edit.KeyboardType := TVirtualKeyboardType.NumberPad;
          Edit.OnKeyDown := InputKey;
          FControls[Action] := Edit;
        end;
    else
      Button := TButton.Create(Self);
      Button.Tag := Ord(Action);
      Button.Text := StressCaption(Action, False);
      Button.OnClick := ActionClick;
      if Action = saApply then
      begin
        Button.StyledSettings := Button.StyledSettings - [TStyledSetting.Size];
        Button.TextSettings.Font.Size := 12;
      end;
      FControls[Action] := Button;
    end;
    FControls[Action].Name := StressControlName(Action);
    FControls[Action].Parent := Self;
  end;
  FSummary := TLabel(FControls[saSummary]);
  FRowsText := TEdit(FControls[saRowsValue]);
  FColsText := TEdit(FControls[saColsValue]);
  FStatus := TLabel.Create(Self);
  FStatus.Name := 'StressBackend';
  FStatus.Parent := Self;
  FStatus.StyledSettings := [];
  FStatus.TextSettings.Font.Size := 13;
  FStatus.TextSettings.FontColor := $FFE4E9EF;
  FStatus.Text := 'Native FMX';
  FStatus.HitTest := False;

  FScroll := TScrollBar.Create(Self);
  FScroll.Name := 'StressScroll';
  FScroll.Parent := Self;
  FScroll.Orientation := TOrientation.Vertical;
  FScroll.Min := 0;
  FScroll.Max := 1;
  FScroll.ViewportSize := 0;

  FScroll.OnChange := ScrollChange;
  FScroll.OnMouseWheel := GridWheel;
  FScroll.OnKeyDown := GridKeys;
  FGridPaint := TPaintBox.Create(Self);
  FGridPaint.Name := 'StressGridPaint';
  FGridPaint.Parent := Self;
  FGridPaint.ClipChildren := True;
  FGridPaint.HitTest := True;
  FGridPaint.CanFocus := True;
  FGridPaint.OnPaint := PaintGrid;
  FGridPaint.OnMouseDown := GridMouseDown;
  FGridPaint.OnMouseWheel := GridWheel;
  FGridPaint.OnKeyDown := GridKeys;

  FLoadTimer := TTimer.Create(Self);
  FLoadTimer.Enabled := False;
  FLoadTimer.Interval := LoadInterval;
  FLoadTimer.OnTimer := TickLoad;
  FSampleTimer := TTimer.Create(Self);
  FSampleTimer.Enabled := False;
  FSampleTimer.Interval := 250;
  FSampleTimer.OnTimer := SampleFps;
  FCommitTimer := TTimer.Create(Self);
  FCommitTimer.Enabled := False;
  FCommitTimer.Interval := 180;
  FCommitTimer.OnTimer := CommitGrid;

  OnResize := Relayout;
  Relayout(Self);
  UpdateGrid;
end;

destructor TStressFmxForm.Destroy;
begin
  if Assigned(FLoadTimer) then
    FLoadTimer.Enabled := False;
  if Assigned(FSampleTimer) then
    FSampleTimer.Enabled := False;
  if Assigned(FCommitTimer) then
    FCommitTimer.Enabled := False;
  if Assigned(FGridPaint) then
    FGridPaint.OnPaint := nil;
  if Assigned(FScroll) then
    FScroll.OnChange := nil;
  OnResize := nil;
  if FTraceFile <> 0 then
    CloseHandle(FTraceFile);
  FTraceFile := 0;
  FreeAndNil(FFrameTimes);
  inherited;
end;

procedure TStressFmxForm.Configure(const Options: TStressOptions);
begin
  FGrid := Options.Grid;
  FPending := FGrid;
  FLoading := Options.Load;
  if Options.TracePath <> '' then
  begin
    FTraceFile := CreateFile(PChar(Options.TracePath), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
    if FTraceFile = INVALID_HANDLE_VALUE then
    begin
      FTraceFile := 0;
      RaiseLastOSError;
    end;
    FTraceTime := TStopwatch.GetTimeStamp;
    TraceLine('clock,monotonic_us_from_open', True);
    TraceScene;
  end;
  TButton(FControls[saLoad]).Text := StressCaption(saLoad, FLoading);
  FLoadTimer.Enabled := FLoading;
  UpdateGrid;
end;

procedure TStressFmxForm.Relayout(Sender: TObject);
var
  Action: TStressAction;
  R: TRectF;
  TopY: Single;
begin
  if not Assigned(FGridPaint) then
    Exit;
  for Action := Low(TStressAction) to High(TStressAction) do
    if FControls[Action] <> nil then
    begin
      R := StressControlRect(Action, ClientWidth);
      FControls[Action].SetBounds(R.Left, R.Top, R.Width, R.Height);
    end;
  FSummary.Text := FGrid.Caption(ClientWidth < StressCompactWidth);
  FSummary.Hint := FGrid.Caption;
  FSummary.ShowHint := True;
  TopY := StressScrollTop(ClientWidth);
  FStatus.SetBounds(StressMargin, TopY - 24, Max(1, ClientWidth - 28), 22);
  FGridPaint.SetBounds(StressMargin, TopY, Max(1, ClientWidth - 28 - ScrollWidth), Max(1, ClientHeight - TopY - 20));
  FScroll.SetBounds(ClientWidth - StressMargin - ScrollWidth, TopY, ScrollWidth, FGridPaint.Height);
  SyncScroll;
  FGridPaint.Repaint;
end;

procedure TStressFmxForm.UpdateGrid;
begin
  FRowsText.Text := UIntToStr(FGrid.Rows);
  FColsText.Text := UIntToStr(FGrid.Cols);
  FStatus.Text := 'Native FMX';
  Relayout(Self);
end;

function TStressFmxForm.MaximumTop: UInt64;
var
  CompleteRows: Integer;
begin
  CompleteRows := Max(1, Floor(FGridPaint.Height / StressRowPitch));
  if UInt64(FGrid.Rows) > UInt64(CompleteRows) then
    Result := UInt64(FGrid.Rows) - UInt64(CompleteRows)
  else
    Result := 0;
end;

procedure TStressFmxForm.SyncScroll;
var
  Limit: UInt64;
begin
  Limit := MaximumTop;
  if FTopRow > Limit then
    FTopRow := Limit;
  FUpdatingScroll := True;
  try
    FScroll.Enabled := Limit > 0;
    if Limit > 0 then
    begin
      FScroll.Value := Double(FTopRow) / Double(Limit);
    end
    else
      FScroll.Value := 0;
  finally
    FUpdatingScroll := False;
  end;
end;

procedure TStressFmxForm.SetTopRow(Row: UInt64);
var
  Limit: UInt64;
begin
  Limit := MaximumTop;
  if Row > Limit then
    Row := Limit;
  if FTopRow = Row then
    Exit;
  FTopRow := Row;
  SyncScroll;
  FGridPaint.Repaint;
end;

procedure TStressFmxForm.MoveRows(Delta: Int64);
var
  Target: Int64;
begin
  // Top row is within UInt32, whereas the input delta originates in one wheel/key event.
  Target := Int64(FTopRow) + Delta;
  SetTopRow(UInt64(Max(Int64(0), Target)));
end;

procedure TStressFmxForm.ScrollChange(Sender: TObject);
var
  Target: UInt64;
begin
  if FUpdatingScroll then
    Exit;
  Target := UInt64(Max(Int64(0), Round(Double(MaximumTop) * EnsureRange(FScroll.Value, 0.0, 1.0))));
  SetTopRow(Target);
end;

procedure TStressFmxForm.GridWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; var Handled: Boolean);
var
  Delta: Int64;
begin
  if WheelDelta = 0 then
    Exit;
  Delta := 3 * Max(Int64(1), Abs(Int64(WheelDelta)) div WHEEL_DELTA);
  if WheelDelta > 0 then
    Delta := -Delta;
  MoveRows(Delta);
  Handled := True;
end;

procedure TStressFmxForm.GridMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  FGridPaint.SetFocus;
end;

procedure TStressFmxForm.GridKeys(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
var
  Page: Integer;
begin
  Page := Max(1, Floor(FGridPaint.Height / StressRowPitch));
  case Key of
    vkHome:
      SetTopRow(0);
    vkEnd:
      SetTopRow(MaximumTop);
    vkUp:
      MoveRows(-1);
    vkDown:
      MoveRows(1);
    vkPrior:
      MoveRows(-Page);
    vkNext:
      MoveRows(Page);
  else
    Exit;
  end;
  Key := 0;
  KeyChar := #0;
end;

procedure TStressFmxForm.ActionClick(Sender: TObject);
var
  Action: TStressAction;
begin
  Action := TStressAction(TControl(Sender).Tag);
  if Action = saApply then
  begin
    ApplyDimensions;
    Exit;
  end;
  if Action = saLoad then
  begin
    FLoading := not FLoading;
    FPhase := 0;
    TButton(FControls[saLoad]).Text := StressCaption(saLoad, FLoading);
    FLoadTimer.Interval := LoadInterval;
    FLoadTimer.Enabled := FLoading;
    TraceScene;
    FGridPaint.Repaint;
    Exit;
  end;
  FPending := FPending.Adjust(Action);
  FCommitTimer.Enabled := False;
  // A repeated plus/minus pair can cancel without a visible rebuild or scroll reset.
  FCommitTimer.Enabled := (FPending.Rows <> FGrid.Rows) or (FPending.Cols <> FGrid.Cols);
end;

procedure TStressFmxForm.ApplyDimensions;
var
  Candidate: TStressGrid;
begin
  if not TryStressDimension(Trim(FRowsText.Text), Candidate.Rows) or not TryStressDimension(Trim(FColsText.Text), Candidate.Cols) then
  begin
    FStatus.Text := 'Enter positive whole numbers (UInt32).';
    Exit;
  end;
  FPending := Candidate;
  CommitGrid(Self);
end;

procedure TStressFmxForm.InputKey(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
begin
  if Key <> vkReturn then
    Exit;
  Key := 0;
  KeyChar := #0;
  ApplyDimensions;
end;

procedure TStressFmxForm.CommitGrid(Sender: TObject);
begin
  FCommitTimer.Enabled := False;
  if (FGrid.Rows <> FPending.Rows) or (FGrid.Cols <> FPending.Cols) then
  begin
    FGrid := FPending;
    TraceScene;
  end;
  UpdateGrid;
end;

function TStressFmxForm.IsShown: Boolean;
var
  Wnd: HWND;
begin
  if not Visible then
    Exit(False);
  Wnd := FmxHandleToHWND(Handle);
  Result := (Wnd <> 0) and IsWindowVisible(Wnd) and not IsIconic(Wnd);
end;

procedure TStressFmxForm.TickLoad(Sender: TObject);
begin
  if not FLoading then
    Exit;
  if not IsShown then
  begin
    if FLoadTimer.Interval <> IdleInterval then
      FLoadTimer.Interval := IdleInterval;
    Exit;
  end;
  if FLoadTimer.Interval <> LoadInterval then
    FLoadTimer.Interval := LoadInterval;
  FPhase := (FPhase + 1) mod Length(StressColors);
  FGridPaint.Repaint;
end;

procedure TStressFmxForm.UpdateCaption(NewFps: Integer);
var
  NewTitle: string;
begin
  FFps := NewFps;
  NewTitle := 'Rune Render Stress - FMX | FPS (painted): ' + IntToStr(NewFps) + ' | ' + FBackend;
  if FLastTitle = NewTitle then
    Exit;
  FLastTitle := NewTitle;
  // SetWindowText invalidates the titlebar, not the measured client workload.
  if Visible and (FmxHandleToHWND(Handle) <> 0) then
    SetWindowText(FmxHandleToHWND(Handle), PChar(NewTitle))
  else
    Caption := NewTitle;
end;

function TStressFmxForm.TraceMicros(Time: Int64): Int64;
begin
  Result := Max(Int64(0), Round((Time - FTraceTime) * (1000000.0 / TStopwatch.Frequency)));
end;

procedure TStressFmxForm.TraceLine(const Line: string; Fatal: Boolean);
var
  Bytes: UTF8String;
  Written: Cardinal;
  Failure: DWORD;
begin
  if FTraceFile = 0 then
    Exit;
  Bytes := UTF8String(Line + #10);
  if not WriteFile(FTraceFile, Bytes[1], Length(Bytes), Written, nil) then
    Failure := GetLastError
  else if Written <> Cardinal(Length(Bytes)) then
    Failure := ERROR_WRITE_FAULT
  else
    Exit;
  CloseHandle(FTraceFile);
  FTraceFile := 0;
  if Fatal then
    RaiseLastOSError(Failure);
  FStatus.Text := 'Native FMX | trace write failed: ' + SysErrorMessage(Failure);
end;

procedure TStressFmxForm.TraceScene;
begin
  if FTraceFile = 0 then
    Exit;
  TraceLine('scene,' + IntToStr(TraceMicros(TStopwatch.GetTimeStamp)) + ',' + UIntToStr(FGrid.Rows) + ',' + UIntToStr(FGrid.Cols) + ',' + UIntToStr(FGrid.Cells) + ',' +
    LowerCase(BoolToStr(FLoading, True)));
end;

procedure TStressFmxForm.TraceView(First, EndExclusive: UInt64; Slots: Integer);
begin
  if FTraceFile = 0 then
    Exit;
  if (FTraceViewWidth <> FGridPaint.Width) or (FTraceViewHeight <> FGridPaint.Height) then
  begin
    FTraceViewWidth := FGridPaint.Width;
    FTraceViewHeight := FGridPaint.Height;
    TraceLine('grid_extent,' + IntToStr(TraceMicros(TStopwatch.GetTimeStamp)) + ',' + FloatToStr(FTraceViewWidth, TFormatSettings.Invariant) + ',' + FloatToStr(FTraceViewHeight,
      TFormatSettings.Invariant));
  end;
  if (FTraceFile = 0) or ((FViewFirst = First) and (FViewEnd = EndExclusive) and (FViewSlots = Slots)) then
    Exit;
  FViewFirst := First;
  FViewEnd := EndExclusive;
  FViewSlots := Slots;
  TraceLine('grid_view,' + IntToStr(TraceMicros(TStopwatch.GetTimeStamp)) + ',' + UIntToStr(First) + ',' + UIntToStr(EndExclusive) + ',' + IntToStr(Slots));
end;

procedure TStressFmxForm.SampleFps(Sender: TObject);
var
  AtTime, WindowStart: Int64;
begin
  AtTime := TStopwatch.GetTimeStamp;
  WindowStart := AtTime - TStopwatch.Frequency;
  while (FFrameTimes.Count > 0) and (FFrameTimes.Peek <= WindowStart) do
    FFrameTimes.Dequeue;
  UpdateCaption(FFrameTimes.Count);
  if FTraceFile <> 0 then
    TraceLine(Format('fps,%d,%d,%d,%d', [TraceMicros(AtTime), TraceMicros(WindowStart), FFrameTimes.Count, FPaintSequence]));
  FSampleTimer.Enabled := FFrameTimes.Count > 0;
end;

procedure TStressFmxForm.PrepareSlots(Width, Scale: Single);
var
  Count, I: Integer;
  Logical: UInt64;
  Pitch, Gap: Single;
begin
  if (FSlotWidth = Width) and (FSlotScale = Scale) and (FSlotCols = FGrid.Cols) then
    Exit;
  FSlotWidth := Width;
  FSlotScale := Scale;
  FSlotCols := FGrid.Cols;
  // One representative logical column per addressable framebuffer stripe.
  // Never iterate all logical columns when there are fewer framebuffer pixels.
  Count := Integer(Min(UInt64(Max(1, Floor(Width * Scale))), UInt64(FGrid.Cols)));
  SetLength(FSlots, Count);
  Pitch := Width / Count;
  if Pitch * Scale < 3 then
    Gap := 0
  else
    Gap := Min(1.8, Pitch * 0.25);
  for I := 0 to Count - 1 do
  begin
    Logical := (UInt64(I) * UInt64(FGrid.Cols)) div UInt64(Count);
    FSlots[I].Palette := Integer(Logical and 3);
    FSlots[I].Left := StressRowMargin + I * Pitch;
    FSlots[I].Right := StressRowMargin + (I + 1) * Pitch - Gap;
    if Gap = 0 then
      FSlots[I].Radius := 0
    else
      FSlots[I].Radius := Min(3, (Pitch - Gap) / 2);
  end;
end;

procedure TStressFmxForm.PrepareLabels(First, EndExclusive: UInt64);
var
  Count, I: Integer;
begin
  Count := Integer(EndExclusive - First);
  if (First = FLabelsFirst) and (Count = Length(FRowLabels)) then
    Exit;
  FLabelsFirst := First;
  SetLength(FRowLabels, Count);
  for I := 0 to Count - 1 do
    FRowLabels[I] := 'Row ' + UIntToStr(First + UInt64(I)) + ' / retained surface';
end;

procedure TStressFmxForm.PaintGrid(Sender: TObject; Canvas: TCanvas);
var
  Row, SlotIndex: Integer;
  First, EndRow: UInt64;
  RowWidth, Y: Single;
  Cell, ViewRect: TRectF;
  AtTime, Start: Int64;
  Saved: TCanvasSaveState;
begin
  if not IsShown then
    Exit;
  ViewRect := TRectF.Create(0, 0, FGridPaint.Width, FGridPaint.Height);
  Saved := Canvas.SaveState;
  try
    Canvas.IntersectClipRect(ViewRect);
    Canvas.Fill.Kind := TBrushKind.Solid;
    Canvas.Fill.Color := StressBackground;
    Canvas.FillRect(ViewRect, 1);
    First := FTopRow;
    EndRow := Min(UInt64(FGrid.Rows), First + UInt64(Max(1, Ceil(ViewRect.Height / StressRowPitch))));
    RowWidth := Max(1, ViewRect.Width - 2 * StressRowMargin);
    PrepareSlots(RowWidth, Max(0.1, Canvas.Scale));
    PrepareLabels(First, EndRow);
    Canvas.Font.Size := 13;
    for Row := 0 to High(FRowLabels) do
    begin
      Y := Row * StressRowPitch;
      for SlotIndex := 0 to High(FSlots) do
      begin
        Cell := TRectF.Create(FSlots[SlotIndex].Left, Y, FSlots[SlotIndex].Right, Y + StressCellHeight);
        Canvas.Fill.Color := StressColor(First + UInt64(Row), UInt64(FSlots[SlotIndex].Palette), FPhase);
        if FSlots[SlotIndex].Radius = 0 then
          Canvas.FillRect(Cell, 1)
        else
          Canvas.FillRect(Cell, FSlots[SlotIndex].Radius, FSlots[SlotIndex].Radius, AllCorners, 1);
      end;
      Canvas.Fill.Color := $FFE4E9EF;
      Canvas.FillText(TRectF.Create(12, Y, Min(312, FGridPaint.Width), Y + 16), FRowLabels[Row], False, 1, [], TTextAlign.Leading, TTextAlign.Center);
    end;
  finally
    Canvas.RestoreState(Saved);
  end;
  if Canvas is TCustomCanvasD2D then
  begin
    if TCustomCanvasD2D.Direct3DHardware then
      FBackend := 'GPU D2D'
    else
      FBackend := 'Software GPU WARP';
  end
  else if Canvas.ClassName.ToLower.Contains('gdip') then
    FBackend := 'CPU GDI+'
  else
    FBackend := Canvas.ClassName;
  // This is a completed FMX client paint, not a timer tick or scanout estimate.
  AtTime := TStopwatch.GetTimeStamp;
  Start := AtTime - TStopwatch.Frequency;
  while (FFrameTimes.Count > 0) and (FFrameTimes.Peek <= Start) do
    FFrameTimes.Dequeue;
  FFrameTimes.Enqueue(AtTime);
  Inc(FPaintSequence);
  if FTraceFile <> 0 then
  begin
    TraceLine(Format('frame,%d,Painted,%d', [FPaintSequence, TraceMicros(AtTime)]));
    TraceView(First, EndRow, Length(FSlots));
  end;
  if not FSampleTimer.Enabled then
    FSampleTimer.Enabled := True;
end;

procedure RunStressFmx(const Options: TStressOptions);
var
  Window: TStressFmxForm;
begin
  ConfigureFmxRenderer(Options.Renderer);
  Application.Initialize;
  Window := TStressFmxForm.Create(Application);
  Application.MainForm := Window;
  Window.Configure(Options);
  Window.Show;
  Application.Run;
end;

end.
