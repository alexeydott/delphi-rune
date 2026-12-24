// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneHybridFmxForm;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.Types, System.SysUtils, FMX.Types, FMX.Forms, FMX.Controls, FMX.Layouts, FMX.StdCtrls,
  FMX.Edit, FMX.Memo, FMX.ListBox, RuneEmbeddedFmx, RuneControllerFmx, RuneHybridDemoShared;

type
  /// <summary>Actual FireMonkey document controls and a Rune Ribbon hosted in one form, sharing a Pascal model.</summary>
  THybridFmxForm = class(TForm)
  private
    FModel: THybridDemoModel;
    FHost: TRuneFmxHost;
    FBinding: TRuneFmxBinding;
    FBody: TLayout;
    FHeader, FTitleLabel, FCategoryLabel, FThemeLabel, FNotesLabel, FStatus: TLabel;
    FTitle: TEdit;
    FCategory, FTheme: TComboBox;
    FNotes: TMemo;
    FIncluded: TCheckBox;
    FApply, FReset: TButton;
    FSync: Boolean;
{$IFDEF AUTOPILOT} FPaintCalls: Integer; {$ENDIF}
    procedure AddControls;
    procedure BodyResize(Sender: TObject);
    procedure ChangeModel(Sender: TObject);
    procedure UpdateControls(Sender: TObject);
    procedure ApplyNative(Sender: TObject);
    procedure ResetNative(Sender: TObject);
    procedure HostError(Sender: TObject; const Msg: string);
    procedure EventError(Sender: TObject; E: Exception);
    procedure HostRequestedClose(Sender: TObject);
{$IFDEF AUTOPILOT}
    function ProbeCanvas: string;
    function ProbeTab: string;
    function ProbeFocus: string;
    function ProbeFrames: Int64;
    function ProbeTimer: Boolean;
    function ProbeLabel: string;
{$ENDIF}
{$IFDEF AUTOPILOT}
  protected
    procedure PaintRects(const UpdateRects: array of TRectF); override;
{$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
{$IFDEF AUTOPILOT}
  published
    property ProbePaintCalls: Integer read FPaintCalls;
    property ProbeCanvasName: string read ProbeCanvas;
    property ProbeActiveTab: string read ProbeTab;
    property ProbeFmxFocus: string read ProbeFocus;
    property ProbeFrameCalls: Int64 read ProbeFrames;
    property ProbeTimerArmed: Boolean read ProbeTimer;
    property ProbeApplyLabel: string read ProbeLabel;
{$ENDIF}
  end;

implementation

uses System.Math, System.UITypes, FMX.Graphics, FMX.Edit.Win,
  RuneTheme{$IFDEF AUTOPILOT}, RuneRibbon{$ENDIF};

constructor THybridFmxForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Name := 'HybridFmxForm';
  Caption := 'Delphi / Rune | FMX hybrid document';
  ClientWidth := 900;
  ClientHeight := 620;
  FModel := THybridDemoModel.Create(Self);
  FHost := TRuneFmxHost.Create(Self);
  FHost.Name := 'RibbonHost';
  FHost.Align := TAlignLayout.Top;
  FHost.Height := 240;
  FHost.Parent := Self;
  FHost.OnHostError := HostError;
  FHost.OnCloseRequested := HostRequestedClose;
  FBody := TLayout.Create(Self);
  FBody.Align := TAlignLayout.Client;
  FBody.Parent := Self;
  AddControls;
  FBody.OnResize := BodyResize;
  BodyResize(Self);
  FModel.OnChanged := UpdateControls;
  UpdateControls(Self);
  FBinding := BindRuneFmx(FModel.Document, FHost);
  FBinding.WatchErrors(Self, EventError);
end;

destructor THybridFmxForm.Destroy;
begin
  if FModel <> nil then
    FModel.OnChanged := nil;
  FreeAndNil(FBinding);
  FreeAndNil(FModel);
  inherited;
end;

procedure THybridFmxForm.AddControls;
  function NewLabel(const ID, CaptionText: string; FontSize: Single): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Name := ID;
    Result.Parent := FBody;
    Result.Text := CaptionText;
    Result.StyledSettings := Result.StyledSettings - [TStyledSetting.Size, TStyledSetting.FontColor];
    Result.TextSettings.Font.Size := FontSize;
  end;
  function NewButton(const ID, CaptionText: string; Event: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Name := ID;
    Result.Parent := FBody;
    Result.Text := CaptionText;
    Result.OnClick := Event
  end;

begin
  FHeader := NewLabel('Heading', 'Native FireMonkey document', 22);
  FTitleLabel := NewLabel('TitleLabel', 'Title', 13);
  FCategoryLabel := NewLabel('CategoryLabel', 'Category', 13);
  FThemeLabel := NewLabel('ThemeLabel', 'Ribbon theme', 13);
  FNotesLabel := NewLabel('NotesLabel', 'Notes', 13);
  FStatus := NewLabel('Status', 'Ready', 13);
  FTitle := TEdit.Create(Self);
  FTitle.Name := 'DocumentTitle';
  FTitle.ControlType := FMX.Controls.TControlType.Platform;
  FTitle.Parent := FBody;
  FTitle.OnChangeTracking := ChangeModel;
  FCategory := TComboBox.Create(Self);
  FCategory.Name := 'Category';
  FCategory.Parent := FBody;
  FCategory.Items.Add('Draft');
  FCategory.Items.Add('Review');
  FCategory.Items.Add('Final');
  FCategory.OnChange := ChangeModel;
  FTheme := TComboBox.Create(Self);
  FTheme.Name := 'Theme';
  FTheme.Parent := FBody;
  FTheme.Items.Add('System');
  FTheme.Items.Add('Light');
  FTheme.Items.Add('Dark');
  FTheme.OnChange := ChangeModel;
  FIncluded := TCheckBox.Create(Self);
  FIncluded.Name := 'Included';
  FIncluded.Parent := FBody;
  FIncluded.Text := 'Included in report';
  FIncluded.OnChange := ChangeModel;
  FNotes := TMemo.Create(Self);
  FNotes.Name := 'Notes';
  FNotes.Parent := FBody;
  FNotes.OnChangeTracking := ChangeModel;
  FApply := NewButton('ApplyNative', 'Apply from FMX', ApplyNative);
  FReset := NewButton('ResetNative', 'Reset document', ResetNative);
end;

procedure THybridFmxForm.BodyResize(Sender: TObject);
var
  W, H, TW, CW: Single;
begin
  if FReset = nil then
    Exit;
  W := Max(100, FBody.Width - 32);
  H := FBody.Height;
  FHeader.SetBounds(16, 7, W, 32);
  TW := Max(44, W * 0.48);
  CW := Max(35, (W - TW - 20) / 2);
  FTitleLabel.SetBounds(16, 46, TW, 18);
  FTitle.SetBounds(16, 66, TW, 30);
  FCategoryLabel.SetBounds(26 + TW, 46, CW, 18);
  FCategory.SetBounds(26 + TW, 66, CW, 30);
  FThemeLabel.SetBounds(36 + TW + CW, 46, CW, 18);
  FTheme.SetBounds(36 + TW + CW, 66, CW, 30);
  FIncluded.SetBounds(16, 100, W, 28);
  FNotesLabel.SetBounds(16, 132, W, 19);
  FNotes.SetBounds(16, 154, W, Max(26, H - 240));
  FApply.SetBounds(16, Max(185, H - 73), 135, 32);
  FReset.SetBounds(162, Max(185, H - 73), 135, 32);
  FStatus.SetBounds(16, Max(221, H - 35), W, 27);
end;

procedure THybridFmxForm.ChangeModel(Sender: TObject);
begin
  if FSync or (FModel = nil) then
    Exit;
  if Sender = FTitle then
    FModel.SetTitle(FTitle.Text)
  else if Sender = FNotes then
    FModel.SetNotes(FNotes.Text)
  else if (Sender = FCategory) and (FCategory.ItemIndex >= 0) then
    FModel.SetCategory(FCategory.Items[FCategory.ItemIndex])
  else if (Sender = FTheme) and (FTheme.ItemIndex >= 0) then
    FModel.SetTheme(TRuneThemeMode(FTheme.ItemIndex))
  else if Sender = FIncluded then
    FModel.SetIncluded(FIncluded.IsChecked);
end;

procedure THybridFmxForm.UpdateControls(Sender: TObject);
var
  Dark: Boolean;
  Ink, Bg: TAlphaColor;
  LabelControl: TLabel;
  C: TControl;
begin
  if FSync or (FModel = nil) or (FTitle = nil) then
    Exit;
  FSync := True;
  try
    if FTitle.Text <> FModel.Title then
      FTitle.Text := FModel.Title;
    if FNotes.Text <> FModel.Notes then
      FNotes.Text := FModel.Notes;
    FCategory.ItemIndex := FCategory.Items.IndexOf(FModel.Category);
    FTheme.ItemIndex := Ord(FModel.Theme);
    FIncluded.IsChecked := FModel.Included;
    FStatus.Text := FModel.Status + ' | Ribbon events: ' + IntToStr(FModel.EventCount);
    Caption := 'Delphi / Rune | FMX hybrid document | ' + FStatus.Text;
    // Only this form's authored surface and labels use the application palette. Native edit chrome belongs to Windows.
    Dark := FModel.Document.Theme.Effective = retDark;
    if Dark then
    begin
      Bg := $FF1D2631;
      Ink := $FFF0F3F8
    end
    else
    begin
      Bg := $FFF5F7FA;
      Ink := $FF1A2633
    end;
    Fill.Kind := TBrushKind.Solid;
    Fill.Color := Bg;
    for C in FBody.Controls do
      if C is TLabel then
      begin
        LabelControl := TLabel(C);
        LabelControl.TextSettings.FontColor := Ink
      end;
    FIncluded.StyledSettings := FIncluded.StyledSettings - [TStyledSetting.FontColor];
    FIncluded.TextSettings.FontColor := Ink;
  finally
    FSync := False
  end;
  FHost.RequestFrame;
end;

{$IFDEF AUTOPILOT}

function THybridFmxForm.ProbeTab: string;
begin
  Result := FModel.Ribbon.ReadState.ActiveTab
end;

function THybridFmxForm.ProbeFocus: string;
begin
  if Focused = nil then
    Result := ''
  else
    Result := Focused.GetObject.Name
end;

function THybridFmxForm.ProbeCanvas: string;
begin
  if Canvas <> nil then
    Result := Canvas.ClassName
  else
    Result := 'nil'
end;

procedure THybridFmxForm.PaintRects(const UpdateRects: array of TRectF);
begin
  Inc(FPaintCalls);
  inherited
end;
{$ENDIF}

procedure THybridFmxForm.ApplyNative(Sender: TObject);
begin
  FModel.ApplyNative
end;

procedure THybridFmxForm.ResetNative(Sender: TObject);
begin
  FModel.ResetNative
end;

procedure THybridFmxForm.HostError(Sender: TObject; const Msg: string);
begin
  FStatus.Text := 'Ribbon error: ' + Msg;
  Caption := 'FMX hybrid | ' + FStatus.Text
end;

procedure THybridFmxForm.EventError(Sender: TObject; E: Exception);
begin
  HostError(Sender, E.Message)
end;

procedure THybridFmxForm.HostRequestedClose(Sender: TObject);
begin
  Close
end;

{$IFDEF AUTOPILOT}

function THybridFmxForm.ProbeFrames: Int64;
begin
  Result := -1;
  if FHost.Adapter <> nil then
    Result := FHost.Adapter.FrameCalls
end;

function THybridFmxForm.ProbeTimer: Boolean;
begin
  Result := (FHost.Adapter <> nil) and FHost.Adapter.TimerArmed
end;

function THybridFmxForm.ProbeLabel: string;
var
  S: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
begin
  S := FModel.Ribbon.ReadState;
  if S.TryControl('apply', C) then
    Result := C.LabelText
  else
    Result := ''
end;
{$ENDIF}

end.