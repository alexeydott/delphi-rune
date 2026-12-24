// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuSignsFmxView;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, System.Types, System.UITypes, System.Generics.Collections,
  FMX.Types, FMX.Forms, FMX.Controls, FMX.Graphics, FMX.StdCtrls, FMX.Edit, FMX.Layouts, RuneSignCatalog, System.Messaging, RuSignsFmxAppearance;

type
  /// <summary>Windows FMX specimen with a searchable, keyboard-accessible two-glyph gallery and independently scrollable GSUB and PUA previews.</summary>
  /// <remarks>The catalog and private UI face must remain alive while this form is shown. No Rune DLL is used.</remarks>
  TRuSignsFmxForm = class(TForm)
  private
    FCatalog: TRuneSignCatalog;
    FUiFamily: string;
    FCodes, FFilter: TEdit;
    FDown, FUp: TButton;
    FThemeButtons: array [TSignThemeMode] of TButton;
    FMode: TSignThemeMode;
    FDark, FSubscribed: Boolean;
    FColors: TSignColors;
    FSubscription: TMessageSubscriptionId;
    FTitle, FFamily, FCodeLabel, FFilterLabel, FErrors, FSizeText, FCount, FRawTitle, FDirectTitle: TLabel;
    FView: TScrollBox;
    FRaw, FDirect: THorzScrollBox;
    FGrid, FRawRun, FDirectRun: TControl;
    FCodesValid: TArray<string>;
    FIndices: TArray<Integer>;
    FSelection, FColumns, FCellW, FCellH, FSize, FGlyphH, FPreviewH, FPreviewEm: Integer;
    FBusy: Boolean;
    FTimer: TTimer;
    FRecent: TQueue<Int64>;
    FTotal: UInt64;
    FWithinPaint, FSawPaint: Boolean;
    procedure ApplyAppearance(Mode: TSignThemeMode);
    procedure ThemeClicked(Sender: TObject);
    procedure ThemeChanged(const Sender: TObject; const M: TMessage);
    procedure ScrollStyled(Sender: TObject);
    function LabelControl(const Id, Text: string; Size: Single; Color: TAlphaColor): TLabel;
    function Field(const Id: string): TEdit;
    function StepButton(const Id, Text: string; Delta: Integer): TButton;
    procedure StyleControls;
    procedure TextChanged(Sender: TObject);
    procedure FilterChanged(Sender: TObject);
    procedure SizeChanged(Sender: TObject);
    procedure Relayout(Sender: TObject);
    procedure ViewChanged(Sender: TObject; const A, B: TPointF; const SizeChanged: Boolean);
    procedure UpdateGridExtent;
    procedure UpdatePreviewExtent;
    procedure PaintGrid(ACanvas: TCanvas);
    procedure PaintStrip(ACanvas: TCanvas; Direct: Boolean);
    procedure SelectCell(Index: Integer);
    procedure Pick(Index: Integer);
    procedure MoveSelection(var Key: Word);
    procedure PruneFrames(Now: Int64);
    procedure PublishFrames(Sender: TObject);
  protected
    /// <summary>Record that a display canvas entered drawing; offscreen screenshots are explicitly excluded.</summary>
    procedure DoPaint(const ACanvas: TCanvas; const ARect: TRectF); override;
    /// <summary>Count a frame only after the actual display canvas completed FMX EndScene, not on invalidation.</summary>
    procedure PaintRects(const UpdateRects: array of TRectF); override;
  public
    /// <summary>Build the shared 1040x730 specimen layout with real FMX input and the caller's verified private UI typeface.</summary>
    constructor CreateSpecimen(AOwner: TComponent; ACatalog: TRuneSignCatalog; const UiFamily: string);
    destructor Destroy; override;
  end;

implementation

uses System.Math, System.Diagnostics, FMX.Objects, FMX.Ani, FMX.Platform, RuSignsFmxDrawing;

const

  DesignWidth = 1040;
  DesignHeight = 730;
  MaxInput = 512;

type
  TPart = (ptGrid, ptRaw, ptDirect);

  TSignSurface = class(TControl)
  private
    Host: TRuSignsFmxForm;
    Part: TPart;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single); override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar; Shift: TShiftState); override;
  end;

procedure TSignSurface.Paint;
begin
  if Host = nil then
    Exit;
  case Part of
    ptGrid:
      Host.PaintGrid(Canvas);
    ptRaw:
      Host.PaintStrip(Canvas, False);
    ptDirect:
      Host.PaintStrip(Canvas, True)
  end
end;

procedure TSignSurface.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Id, Col, Row: Integer;
begin
  inherited;
  if (Part <> ptGrid) or (Button <> TMouseButton.mbLeft) or (Host.FCellW <= 0) or (Host.FCellH <= 0) then
    Exit;
  X := X - 8;
  Y := Y - 6;
  if (X < 0) or (Y < 0) then
    Exit;
  Col := Floor(X / (Host.FCellW + 6));
  Row := Floor(Y / (Host.FCellH + 6));
  if (Col >= Host.FColumns) or (X - Col * (Host.FCellW + 6) >= Host.FCellW) or (Y - Row * (Host.FCellH + 6) >= Host.FCellH) then
    Exit;
  Id := Row * Host.FColumns + Col;
  if Id < Length(Host.FIndices) then
  begin
    SetFocus;
    Host.Pick(Id)
  end
end;

procedure TSignSurface.KeyDown(var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
var
  Box: THorzScrollBox;
  MaxX, Next: Single;
begin
  inherited;
  if Part = ptGrid then
    Host.MoveSelection(Key)
  else
  begin
    if Part = ptRaw then
      Box := Host.FRaw
    else
      Box := Host.FDirect;
    MaxX := Max(0, Width - Box.Width + 2);
    Next := Box.ViewportPosition.X;
    case Key of
      vkLeft:
        Next := Next - Host.FPreviewEm;
      vkRight:
        Next := Next + Host.FPreviewEm;
      vkHome:
        Next := 0;
      vkEnd:
        Next := MaxX;
    else
      Exit;
    end;
    Box.ViewportPosition := PointF(EnsureRange(Next, 0.0, Double(MaxX)), 0);
    Key := 0;
  end;
end;

function TRuSignsFmxForm.LabelControl(const Id, Text: string; Size: Single; Color: TAlphaColor): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Name := Id;
  Result.Parent := Self;
  Result.Text := Text;
  Result.StyledSettings := [];
  Result.TextSettings.Font.Family := FUiFamily;
  Result.TextSettings.Font.Size := Size;
  Result.TextSettings.FontColor := Color;
  Result.TextSettings.VertAlign := TTextAlign.Center;
  Result.HitTest := False;
end;

function ThemeKey(Dark: Boolean): string;
begin
  if Dark then
    Result := 'dark'
  else
    Result := 'light'
end;

procedure TRuSignsFmxForm.StyleControls;
var
  B: TStyleBook;
  Root, Content: TLayout;
  Back: TRectangle;
  Txt: TText;
  procedure Basic(const Key: string; Col: TAlphaColor);
  begin
    Root := TLayout.Create(B);
    Root.StyleName := Key;
    Root.Parent := B.Style;
    Root.Width := 120;
    Root.Height := 34;
    Back := TRectangle.Create(Root);
    Back.Parent := Root;
    Back.HitTest := False;
    Back.Align := TAlignLayout.Contents;
    Back.Fill.Color := Col;
    Back.Stroke.Kind := TBrushKind.None;
    Back.XRadius := 5;
    Back.YRadius := 5;
  end;
  procedure AddStyles(Dark: Boolean);
  var
    P: TSignColors;
    S: string;
    Thumb: TThumb;
    Track: TTrack;
    procedure AddTrack(const Name: string; Orientation: TOrientation);
    begin
      Track := TTrack.Create(Root);
      Track.StyleName := Name;
      Track.Orientation := Orientation;
      Track.Parent := Root;
      Track.Align := TAlignLayout.Contents;
      Track.CanFocus := False;
      Track.StyleLookup := 'rusignsscrolltrack' + S;
    end;

  begin
    P := SignColors(Dark);
    S := ThemeKey(Dark);
    Basic('rusignscodeedit' + S, P.Field);
    Back.Stroke.Kind := TBrushKind.Solid;
    Back.Stroke.Color := P.Edge;
    Content := TLayout.Create(Root);
    Content.StyleName := 'content';
    Content.Parent := Root;
    Content.Align := TAlignLayout.Client;
    Content.Margins.Rect := RectF(9, 1, 7, 1);
    Content.HitTest := False;
    Content.ClipChildren := True;
    Basic('rusignsstepbutton' + S, P.Button);
    Txt := TText.Create(Root);
    Txt.Parent := Root;
    Txt.StyleName := 'text';
    Txt.Align := TAlignLayout.Contents;
    Txt.HitTest := False;
    Txt.Color := P.ButtonInk;
    Txt.TextSettings.Font.Family := FUiFamily;
    Txt.TextSettings.Font.Size := 15;

    // Real TScrollBar/TTrack/TThumb keep ordinary drag, on-change and keyboard semantics.
    Basic('rusignsscrollthumb' + S, P.Edge);
    Basic('rusignsscrolltrack' + S, P.Track);
    Back.StyleName := 'track';
    Back.XRadius := 0;
    Back.YRadius := 0;
    Thumb := TThumb.Create(Root);
    Thumb.StyleName := 'thumb';
    Thumb.Parent := Root;
    Thumb.StyleLookup := 'rusignsscrollthumb' + S;
    Thumb.CanFocus := False;
    Basic('rusignsscrollbar' + S, P.Track);
    AddTrack('htrack', TOrientation.Horizontal);
    AddTrack('vtrack', TOrientation.Vertical);
  end;

begin
  B := TStyleBook.Create(Self);
  AddStyles(False);
  AddStyles(True);
  StyleBook := B;
end;

procedure TRuSignsFmxForm.ScrollStyled(Sender: TObject);
var
  Box: TCustomScrollBox;
  Bar: TScrollBar;
  procedure Style(const Id: string);
  begin
    if Box.FindStyleResource<TScrollBar>(Id, Bar) then
      Bar.StyleLookup := 'rusignsscrollbar' + ThemeKey(FDark);
  end;

begin
  if not(Sender is TCustomScrollBox) then
    Exit;
  Box := TCustomScrollBox(Sender);
  Style('hscrollbar');
  Style('vscrollbar');
  Style('hsmallscrollbar');
  Style('vsmallscrollbar');
end;

procedure TRuSignsFmxForm.ThemeChanged(const Sender: TObject; const M: TMessage);
begin
  if (not FBusy) and (FMode = stmSystem) then
    ApplyAppearance(stmSystem)
end;

procedure TRuSignsFmxForm.ThemeClicked(Sender: TObject);
begin
  if not(Sender is TButton) then
    Exit;
  ApplyAppearance(TSignThemeMode(TButton(Sender).Tag));
end;

procedure TRuSignsFmxForm.ApplyAppearance(Mode: TSignThemeMode);
var
  NewDark: Boolean;
  M: TSignThemeMode;
  Suffix: string;
  procedure EditStyle(E: TEdit);
  var
    SavedStart, SavedLength, Caret: Integer;
  begin
    // A style replacement can recreate the presentation. Keep selection direction/caret and text.
    SavedStart := E.SelStart;
    SavedLength := E.SelLength;
    Caret := E.CaretPosition;
    E.StyleLookup := 'rusignscodeedit' + Suffix;
    E.TextSettings.FontColor := FColors.Ink;
    E.CaretPosition := Caret;
    E.SelStart := SavedStart;
    E.SelLength := SavedLength;
  end;
  procedure ButtonStyle(B: TButton);
  begin
    B.StyleLookup := 'rusignsstepbutton' + Suffix;
    B.TextSettings.FontColor := FColors.ButtonInk
  end;

begin
  NewDark := SignIsDark(Mode);
  FMode := Mode;
  for M := Low(M) to High(M) do
    FThemeButtons[M].Enabled := M <> Mode;
  if NewDark = FDark then
    Exit;
  FDark := NewDark;
  FColors := SignColors(FDark);
  Suffix := ThemeKey(FDark);
  Fill.Color := FColors.Window;
  FTitle.TextSettings.FontColor := FColors.Ink;
  FSizeText.TextSettings.FontColor := FColors.Ink;
  FFamily.TextSettings.FontColor := FColors.Muted;
  FCodeLabel.TextSettings.FontColor := FColors.Muted;
  FFilterLabel.TextSettings.FontColor := FColors.Muted;
  FCount.TextSettings.FontColor := FColors.Muted;
  FRawTitle.TextSettings.FontColor := FColors.Muted;
  FDirectTitle.TextSettings.FontColor := FColors.Muted;
  FErrors.TextSettings.FontColor := FColors.Error;
  EditStyle(FCodes);
  EditStyle(FFilter);
  ButtonStyle(FDown);
  ButtonStyle(FUp);
  for M := Low(M) to High(M) do
    ButtonStyle(FThemeButtons[M]);
  ScrollStyled(FView);
  ScrollStyled(FRaw);
  ScrollStyled(FDirect);
  FGrid.Repaint;
  FRawRun.Repaint;
  FDirectRun.Repaint;
end;

function TRuSignsFmxForm.Field(const Id: string): TEdit;
begin
  Result := TEdit.Create(Self);
  Result.Name := Id;
  Result.Parent := Self;
  Result.StyleLookup := 'rusignscodeedit' + ThemeKey(FDark);
  Result.MaxLength := MaxInput;
  Result.StyledSettings := [];
  Result.TextSettings.Font.Family := FUiFamily;
  Result.TextSettings.Font.Size := 16;
  Result.TextSettings.FontColor := FColors.Ink;
  Result.TextSettings.VertAlign := TTextAlign.Center;
end;

function TRuSignsFmxForm.StepButton(const Id, Text: string; Delta: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Name := Id;
  Result.Parent := Self;
  Result.StyleLookup := 'rusignsstepbutton' + ThemeKey(FDark);
  Result.Text := Text;
  Result.StyledSettings := [];
  Result.TextSettings.Font.Family := FUiFamily;
  Result.TextSettings.Font.Size := 15;
  Result.TextSettings.FontColor := FColors.ButtonInk;
  Result.Tag := Delta;
  Result.OnClick := SizeChanged;
  Result.CanFocus := True;
  if Delta < 0 then
    Result.Hint := 'Уменьшить знаки'
  else
    Result.Hint := 'Увеличить знаки';
  Result.ShowHint := True;
end;

constructor TRuSignsFmxForm.CreateSpecimen(AOwner: TComponent; ACatalog: TRuneSignCatalog; const UiFamily: string);
var
  Mode: TSignThemeMode;
  function SignObject(Container: TFmxObject; const Id: string; Part: TPart): TSignSurface;
  begin
    Result := TSignSurface.Create(Self);
    Result.Name := Id;
    Result.Host := Self;
    Result.Part := Part;
    Result.Parent := Container;
    Result.HitTest := True;
    Result.CanFocus := True;
    Result.TabStop := True;
  end;
  function Strip(const Id: string): THorzScrollBox;
  begin
    Result := THorzScrollBox.Create(Self);
    Result.Name := Id;
    Result.Parent := Self;
    Result.ClipChildren := True;
    Result.ShowScrollBars := True;
    Result.OnViewportPositionChange := ViewChanged;
    Result.OnApplyStyleLookup := ScrollStyled
  end;

begin
  inherited CreateNew(AOwner);
  FBusy := True;
  FCatalog := ACatalog;
  FUiFamily := UiFamily;
  FSelection := -1;
  FSize := 64;
  FMode := stmSystem;
  FDark := SignIsDark(FMode);
  FColors := SignColors(FDark);
  Name := 'RuSignsFmx';
  Caption := 'Road Signs - FMX';
  Position := TFormPosition.ScreenCenter;
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := FColors.Window;
  ClientWidth := DesignWidth;
  ClientHeight := DesignHeight;
  Constraints.MinWidth := 550;
  Constraints.MinHeight := 360;
  StyleControls;
  FTitle := LabelControl('Heading', 'Дорожные знаки · RuSignsFont', 26, FColors.Ink);
  FFamily := LabelControl('FontStatus', Format('%s · %d знака · локальный TrueType, без установки', [FCatalog.Family, FCatalog.Count]), 14, FColors.Muted);
  FCodeLabel := LabelControl('CodeLabel', 'Коды знаков (через пробел)', 13, FColors.Muted);
  FFilterLabel := LabelControl('FilterLabel', 'Фильтр по коду', 13, FColors.Muted);
  FCodes := Field('CodeInput');
  FCodes.Text := '1.1';
  FCodes.OnChangeTracking := TextChanged;
  FFilter := Field('CodeFilter');
  FFilter.OnChangeTracking := FilterChanged;
  FDown := StepButton('SizeDown', '−', -8);
  FUp := StepButton('SizeUp', '+', 8);
  for Mode := Low(Mode) to High(Mode) do
  begin
    FThemeButtons[Mode] := StepButton('Theme' + SignThemeNames[Mode], SignThemeNames[Mode], 0);
    FThemeButtons[Mode].TextSettings.Font.Size := 13;
    FThemeButtons[Mode].Tag := Ord(Mode);
    FThemeButtons[Mode].OnClick := ThemeClicked;
    FThemeButtons[Mode].ShowHint := False;
    FThemeButtons[Mode].Enabled := Mode <> FMode;
  end;
  FSizeText := LabelControl('SizeLabel', '64 px', 16, FColors.Ink);
  FCount := LabelControl('ShownCount', '', 14, FColors.Muted);
  FRawTitle := LabelControl('RawTitle', 'GSUB', 12, FColors.Muted);
  FDirectTitle := LabelControl('DirectTitle', 'PUA', 12, FColors.Muted);
  FRaw := Strip('RawScroll');
  FDirect := Strip('DirectScroll');
  FRawRun := SignObject(FRaw, 'LigaturePreview', ptRaw);
  FDirectRun := SignObject(FDirect, 'PuaPreview', ptDirect);
  FErrors := LabelControl('Validation', '', 14, FColors.Error);
  FErrors.ShowHint := True;
  FErrors.HitTest := True;
  FView := TScrollBox.Create(Self);
  FView.Name := 'GridViewport';
  FView.Parent := Self;
  FView.ClipChildren := True;
  FView.OnViewportPositionChange := ViewChanged;
  FView.ShowScrollBars := True;
  FView.OnApplyStyleLookup := ScrollStyled;
  FGrid := SignObject(FView, 'SignGrid', ptGrid);
  FRecent := TQueue<Int64>.Create;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 250;
  FTimer.OnTimer := PublishFrames;
  FSubscription := TMessageManager.DefaultManager.SubscribeToMessage(TSystemAppearanceChangedMessage, ThemeChanged);
  FSubscribed := True;
  FBusy := False;
  OnResize := Relayout;
  Relayout(Self);
  FilterChanged(Self);
  TextChanged(Self);
  FTimer.Enabled := True;
end;

destructor TRuSignsFmxForm.Destroy;
begin
  FBusy := True;
  if FSubscribed then
    TMessageManager.DefaultManager.Unsubscribe(TSystemAppearanceChangedMessage, FSubscription);
  if FTimer <> nil then
    FTimer.Enabled := False;
  FreeAndNil(FRecent);
  inherited
end;

procedure TRuSignsFmxForm.TextChanged(Sender: TObject);
var
  Bad: TArray<string>;
begin
  if FBusy then
    Exit;
  FCatalog.Validate(FCodes.Text, FCodesValid, Bad);
  if Length(Bad) > 0 then
    FErrors.Text := 'Неизвестный код: ' + string.Join(', ', Bad) + '. Эти знаки не показаны.'
  else
    FErrors.Text := '';
  FErrors.Hint := FErrors.Text;
  UpdatePreviewExtent;
  FRawRun.Repaint;
  FDirectRun.Repaint;
end;

procedure TRuSignsFmxForm.FilterChanged(Sender: TObject);
begin
  if FBusy then
    Exit;
  FIndices := FCatalog.Filter(FFilter.Text);
  FSelection := -1;
  FCount.Text := Format('Показано %d из %d', [Length(FIndices), FCatalog.Count]);
  FView.ViewportPosition := PointF(0, 0);
  UpdateGridExtent;
  FGrid.Repaint;
end;

procedure TRuSignsFmxForm.SizeChanged(Sender: TObject);
var
  Sz: Integer;
begin
  if FBusy then
    Exit;
  Sz := EnsureRange(FSize + TButton(Sender).Tag, 16, 256);
  if Sz = FSize then
    Exit;
  FSize := Sz;
  FSizeText.Text := IntToStr(FSize) + ' px';
  Relayout(Self);
  if FSelection >= 0 then
    SelectCell(FSelection);
  FGrid.Repaint;
  FRawRun.Repaint;
  FDirectRun.Repaint;
end;

procedure TRuSignsFmxForm.UpdatePreviewExtent;
var
  Advance, Actual: Integer;
  procedure SizeStrip(Box: THorzScrollBox; Run: TControl);
  begin
    Run.SetBounds(0, 0, Max(Trunc(Box.Width) - 2, Actual), FPreviewH);
    Box.RealignContent;
  end;

begin
  if FPreviewEm <= 0 then
    Exit;
  Advance := FPreviewEm + FPreviewEm div 2;
  if Length(FCodesValid) = 0 then
    Actual := 0
  else
    Actual := (Length(FCodesValid) - 1) * Advance + FPreviewEm + 1;
  SizeStrip(FRaw, FRawRun);
  SizeStrip(FDirect, FDirectRun);
end;

procedure TRuSignsFmxForm.UpdateGridExtent;
var
  W, N: Integer;
begin
  if (FGrid = nil) or (FCellW <= 0) then
    Exit;
  { Reserve 16 DIP of padding; the scrollbar may overlay the last empty gutter. }
  W := Max(1, Trunc(FView.Width) - 16);
  FColumns := Max(1, W div (FCellW + 6));
  N := (Length(FIndices) + FColumns - 1) div FColumns;
  FGrid.SetBounds(0, 0, Max(W, 8 + FColumns * (FCellW + 6) - 6), Max(Trunc(FView.Height) - 4, 6 + N * (FCellH + 6)));
  FView.RealignContent;
end;

procedure TRuSignsFmxForm.Relayout(Sender: TObject);
var
  W, H, TabY, Anchor: Single;
begin
  if FBusy or (FGrid = nil) then
    Exit;
  W := ClientWidth;
  H := ClientHeight;
  Anchor := W - DesignWidth;
  FThemeButtons[stmSystem].SetBounds(W - 230, 10, 72, 30);
  FThemeButtons[stmLight].SetBounds(W - 152, 10, 64, 30);
  FThemeButtons[stmDark].SetBounds(W - 82, 10, 62, 30);
  FTitle.SetBounds(20, 8, Max(0.0, W - 262), 38);
  FFamily.SetBounds(20, 45, W - 40, 24);
  FCodeLabel.SetBounds(20, 74, Min(340.0, Max(60.0, 644 + Anchor)), 20);
  FCodes.SetBounds(20, 96, Max(60, 644 + Anchor), 34);
  FFilterLabel.SetBounds(680 + Anchor, 74, 162, 20);
  FFilter.SetBounds(680 + Anchor, 96, 155, 34);
  FDown.SetBounds(850 + Anchor, 96, 44, 34);
  FUp.SetBounds(903 + Anchor, 96, 44, 34);
  FSizeText.SetBounds(958 + Anchor, 96, 72, 34);
  FCount.SetBounds(848 + Anchor, 72, 188, 24);
  FPreviewEm := Min(FSize, 80);
  FPreviewH := Ceil(FPreviewEm * 1.6) + 8;
  FGlyphH := Ceil(FSize * 1.6) + 8;
  FRawTitle.SetBounds(Round(W * 20 / DesignWidth), 136, Max(49.0, W * 54 / DesignWidth), 22);
  FRaw.SetBounds(W * 76 / DesignWidth, 132, W * 410 / DesignWidth, FPreviewH);
  FDirectTitle.SetBounds(Round(W * 510 / DesignWidth), 136, Max(34.0, W * 44 / DesignWidth), 22);
  FDirect.SetBounds(W * 556 / DesignWidth, 132, W * 410 / DesignWidth, FPreviewH);
  FErrors.SetBounds(20, 134 + FPreviewH, W - 40, 28);
  TabY := 175 + FPreviewH;
  FView.SetBounds(16, TabY, W - 32, Max(24, H - TabY - 14));
  FCellW := Max(140, 2 * FSize + 30);
  FCellH := FGlyphH + 44;
  UpdatePreviewExtent;
  UpdateGridExtent;
end;

procedure TRuSignsFmxForm.ViewChanged(Sender: TObject; const A, B: TPointF; const SizeChanged: Boolean);
begin
  if FBusy then
    Exit;
  if Sender = FView then
  begin
    if FGrid <> nil then
      FGrid.Repaint
  end
  else if Sender = FRaw then
  begin
    if FRawRun <> nil then
      FRawRun.Repaint
  end
  else if Sender = FDirect then
  begin
    if FDirectRun <> nil then
      FDirectRun.Repaint
  end
end;

procedure TRuSignsFmxForm.SelectCell(Index: Integer);
var
  Top, Y: Single;
begin
  if (Index < 0) or (Index >= Length(FIndices)) then
    Exit;
  FSelection := Index;
  Top := 6 + (Index div FColumns) * (FCellH + 6);
  Y := FView.ViewportPosition.Y;
  if Top < Y then
    Y := Top
  else if Top + FCellH > Y + FView.Height - 8 then
    Y := Top + FCellH - FView.Height + 8;
  FView.ViewportPosition := PointF(FView.ViewportPosition.X, Max(0, Y));
  FGrid.Repaint;
end;

procedure TRuSignsFmxForm.Pick(Index: Integer);
begin
  if (Index < 0) or (Index >= Length(FIndices)) then
    Exit;
  SelectCell(Index);
  FCodes.Text := FCatalog[FIndices[Index]].Code;
end;

procedure TRuSignsFmxForm.MoveSelection(var Key: Word);
var
  N: Integer;
begin
  if Length(FIndices) = 0 then
    Exit;
  N := FSelection;
  case Key of
    vkLeft:
      Dec(N);
    vkRight:
      Inc(N);
    vkUp:
      Dec(N, FColumns);
    vkDown:
      Inc(N, FColumns);
    vkHome:
      N := 0;
    vkEnd:
      N := High(FIndices);
    vkPrior:
      Dec(N, FColumns * Max(1, Trunc(FView.Height / (FCellH + 6))));
    vkNext:
      Inc(N, FColumns * Max(1, Trunc(FView.Height / (FCellH + 6))));
    vkReturn:
      begin
        Pick(Max(0, N));
        Key := 0;
        Exit
      end;
  else
    Exit;
  end;
  SelectCell(EnsureRange(N, 0, High(FIndices)));
  Key := 0;
end;

procedure TRuSignsFmxForm.PaintStrip(ACanvas: TCanvas; Direct: Boolean);
var
  Box: THorzScrollBox;
  Run: TControl;
  I, Start, Stop, Advance: Integer;
  S: string;
begin
  if Direct then
  begin
    Box := FDirect;
    Run := FDirectRun
  end
  else
  begin
    Box := FRaw;
    Run := FRawRun
  end;
  if (Run = nil) or (FPreviewEm <= 0) then
    Exit;
  ACanvas.Fill.Kind := TBrushKind.Solid;
  ACanvas.Fill.Color := FColors.Window;
  ACanvas.FillRect(Run.LocalRect, 1);
  Advance := FPreviewEm + FPreviewEm div 2;
  Start := Max(0, Floor(Box.ViewportPosition.X / Advance));
  Stop := Min(High(FCodesValid), Ceil((Box.ViewportPosition.X + Box.Width) / Advance));
  for I := Start to Stop do
  begin
    S := FCodesValid[I];
    if Direct then
      S := FCatalog.PuaText(S);
    ACanvas.Fill.Color := SignGlyphPaper;
    ACanvas.FillRect(RectF(I * Advance, 0, I * Advance + FPreviewEm + 1, FPreviewH), 1);
    PaintSign(ACanvas, RectF(I * Advance, 0, I * Advance + FPreviewEm + 1, FPreviewH), FCatalog.Family, S, FPreviewEm, False, TTextAlign.Leading);
  end;
end;

procedure TRuSignsFmxForm.PaintGrid(ACanvas: TCanvas);
var
  Id, First, Last, X, Y, Half: Integer;
  E: TRuneSignEntry;
  B: TRectF;
  procedure DrawText(const Str: string; Left, Top, W, H, Size: Integer; Color: TAlphaColor);
  begin
    ACanvas.Fill.Kind := TBrushKind.Solid;
    ACanvas.Fill.Color := Color;
    ACanvas.Font.Family := FUiFamily;
    ACanvas.Font.Size := Size;
    ACanvas.Font.Style := [];
    ACanvas.FillText(RectF(X + Left, Y + Top, X + Left + W, Y + Top + H), Str, False, 1, [], TTextAlign.Leading, TTextAlign.Center)
  end;

begin
  if (FCellH <= 0) or (FColumns <= 0) then
    Exit;
  ACanvas.Fill.Kind := TBrushKind.Solid;
  ACanvas.Fill.Color := FColors.Panel;
  ACanvas.FillRect(FGrid.LocalRect, 1);
  First := Max(0, Floor((FView.ViewportPosition.Y - 6) / (FCellH + 6)) - 1) * FColumns;
  Last := Min(High(FIndices), (Ceil((FView.ViewportPosition.Y + FView.Height + 4) / (FCellH + 6)) + 1) * FColumns - 1);
  Half := FCellW div 2;
  for Id := First to Last do
  begin
    E := FCatalog[FIndices[Id]];
    X := 8 + (Id mod FColumns) * (FCellW + 6);
    Y := 6 + (Id div FColumns) * (FCellH + 6);
    B := RectF(X, Y, X + FCellW, Y + FCellH);
    ACanvas.Fill.Color := FColors.Row;
    ACanvas.FillRect(B, 1);
    if Id = FSelection then
    begin
      ACanvas.Stroke.Kind := TBrushKind.Solid;
      ACanvas.Stroke.Color := FColors.Focus;
      ACanvas.Stroke.Thickness := 1;
      ACanvas.DrawRect(B, 1)
    end;
    DrawText(E.Code, 8, 2, Half - 8, 20, 13, FColors.Ink);
    DrawText('U+' + IntToHex(E.Codepoint, 4), Half, 2, Half - 4, 20, 11, FColors.Muted);
    ACanvas.Fill.Color := SignGlyphPaper;
    ACanvas.FillRect(RectF(X + 8, Y + 23, X + FCellW - 4, Y + 23 + FGlyphH), 1);
    PaintSign(ACanvas, RectF(X + 8, Y + 23, X + Half, Y + 23 + FGlyphH), FCatalog.Family, E.Code, FSize, False, TTextAlign.Leading);
    PaintSign(ACanvas, RectF(X + Half, Y + 23, X + FCellW - 4, Y + 23 + FGlyphH), FCatalog.Family, FCatalog.PuaText(E.Code), FSize, False, TTextAlign.Leading);
    DrawText('лига', 8, FCellH - 20, Half - 8, 16, 10, FColors.Muted);
    DrawText('PUA', Half, FCellH - 20, Half - 4, 16, 10, FColors.Muted);
  end;
end;

procedure TRuSignsFmxForm.PruneFrames(Now: Int64);
begin
  while (FRecent.Count <> 0) and (FRecent.Peek <= Now - TStopwatch.Frequency) do
    FRecent.Dequeue;
end;

procedure TRuSignsFmxForm.DoPaint(const ACanvas: TCanvas; const ARect: TRectF);
begin
  inherited;
  if FWithinPaint and (ACanvas <> nil) and (ACanvas.Bitmap = nil) then
    FSawPaint := True;
end;

procedure TRuSignsFmxForm.PaintRects(const UpdateRects: array of TRectF);
var
  Now: Int64;
begin
  if FWithinPaint or (FRecent = nil) then
  begin
    inherited;
    Exit
  end;
  FWithinPaint := True;
  FSawPaint := False;
  try
    inherited;
    if FSawPaint then
    begin
      Now := TStopwatch.GetTimeStamp;
      PruneFrames(Now);
      FRecent.Enqueue(Now);
      Inc(FTotal)
    end;
  finally
    FWithinPaint := False
  end;
end;

procedure TRuSignsFmxForm.PublishFrames(Sender: TObject);
var
  NewTitle, Backend: string;
begin
  if FRecent = nil then
    Exit;
  PruneFrames(TStopwatch.GetTimeStamp);
  if Canvas = nil then
    Backend := 'pending'
  else if SameText(Canvas.ClassName, 'TCanvasD2D') then
    Backend := 'Direct2D'
  else if SameText(Canvas.ClassName, 'TCanvasGdiPlus') then
    Backend := 'GDI+'
  else
    Backend := Canvas.ClassName;
  NewTitle := Format('Road Signs - FMX | %s | FPS (painted): %d | frames: %s', [Backend, FRecent.Count, UIntToStr(FTotal)]);
  if Caption <> NewTitle then
    Caption := NewTitle;
end;

end.
